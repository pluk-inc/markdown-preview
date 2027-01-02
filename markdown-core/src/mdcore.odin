// The Markdown core: it parses a document, lays it out, and draws it. This
// file is the C API in include/mdcore.h and nothing else: it holds the state
// of one view and passes the work to the packages.
//
//   document/   the parser and the document model
//   text/       fonts, line breaking, and glyph bitmaps (CoreText)
//   layout/     the place of every block, line, and decoration; the display
//               list and the selection for the visible part
//   renderer/   draws the display list on the GPU (Metal)
//   base/       the types they share
//
// The host app owns the view, the scroll position, and the input events.
package mdcore

import "base"
import "base:runtime"
import "core:bytes"
import "core:c"
import "core:math"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:time"
import "document"
import "extension"
import "history"
import "layout"
import "renderer"
import "source"
import "svg"
import "text"

// How much of the page has quads on the GPU, in view heights around the
// scroll position.
SHOWN_ABOVE :: 2
SHOWN_BELOW :: 3
// A frame needs the records of what the view shows and half a view more
// on each side, so a part does not get its real height in the view. When
// some of that has none, it lays out more than it needs: the next frames
// of a scroll then find theirs, and a scroll lays out a few times for
// each view height, not for each frame.
LAID_ABOVE :: 1
LAID_BELOW :: 2.5
// The same margin as for the quads: the view, and that much more.
NEEDED_ABOVE :: LAID_ABOVE - SHOWN_MARGIN
NEEDED_BELOW :: LAID_BELOW - 1 - SHOWN_MARGIN
// How much of the end of the document `mdcore_layout_end` lays out, in
// view heights: the last view, and what a frame lays out above it.
LAID_AT_END :: 1 + LAID_ABOVE
// Shaped text is kept for this many view heights around the scroll
// position: the shown part, and how far the view moves in it before the
// quads are made again.
KEPT_ABOVE :: SHOWN_ABOVE + 2
KEPT_BELOW :: SHOWN_BELOW + 2
// How near to the edge of the shown part the view may come, in view
// heights, before the quads are made again.
SHOWN_MARGIN :: 0.5

Ctx :: struct {
	// One call at a time works on the state. The host can call from its
	// main thread and from a thread that draws.
	lock:            sync.Mutex,
	// Goes up with each change of the source (`mdcore_source_revision`).
	source_changes:  int,
	// Held for all of a draw, which gives `lock` free before it waits for
	// the display. A call that the frame in progress cannot live with (a
	// new size, the end of the view) takes it first.
	draw_lock:       sync.Mutex,
	// A drawable that `mdcore_wait_for_drawable` took for the next frame,
	// of the layer's size now. Under `draw_lock`.
	drawable:        renderer.Drawable,
	// Working memory of one call. The context's own is one for each
	// thread, and the threads of a host's queue come and go.
	scratch:         runtime.Default_Temp_Allocator,
	temp:            runtime.Allocator,
	doc:             document.Document,
	style:           base.Style,
	page:            layout.Layout,
	// What the host told of the pictures of the images, by address
	// (`mdcore_set_image_sizes`). The layout reads it.
	pictures:        layout.Pictures,
	address_out:     [dynamic]u8, // the last address returned to the host
	front_out:       [dynamic]u8, // the text that `mdcore_front_value_of` gave last
	front_line:      [dynamic]u8, // the line that `mdcore_front_entry_line` gave last
	// The figures that wait for their pixels, which the core makes
	// (`mdcore_draw_figures`), in the order that frames showed them.
	figure_jobs:     [dynamic]Figure_Job,
	// The time at which a figure whose draw gave no pixels is asked again
	// (`layout.figures_retry_at`): the frame at that time shows the page
	// again for it, and the host asks for that frame
	// (`mdcore_figures_retry_in`).
	figure_retry_at: time.Tick,
	figure_retry:    bool,
	// When the display list was made last: a figure whose retry time is
	// before it had its frame (`layout.figures_retry_at`).
	figure_shown_at: time.Tick,
	// Held for all of a draw of figures: one at a time, with working
	// memory of its own (`ctx.temp` is for the calls that hold the state).
	figure_lock:     sync.Mutex,
	figure_scratch:  runtime.Default_Temp_Allocator,
	figure_scratch_made: bool,
	// The parsed markup of the figures whose zooms were drawn last: a
	// step of a zoom or of a drag draws another view of the same markup,
	// with no copy and no parse of it. The draw's (`figure_lock`).
	figure_parsed:   [FIGURE_PARSED_KEPT]Parsed_Figure,
	figure_parses:   u64,
	// The words of the messages of figures that failed, from the host
	// (`mdcore_set_figure_messages`), with their bytes; the layout reads
	// them. English until the host gives others.
	words:           extension.Messages,
	words_bytes:     [dynamic]u8,
	// How the reader zoomed and moved figures (`mdcore_figure_zoom`).
	zooms:           layout.Zooms,
	// The runs of color of the code blocks that a layout showed
	// (`layout.Code_Colors`). The layout reads it.
	code_colors:     layout.Code_Colors,
	// The view goes (`mdcore_stop_figures`): a draw of figures ends after
	// the figure that it draws, so the host does not wait for all of them.
	// Atomic: set with no lock.
	figures_stop:    bool,
	cache:           text.Glyph_Cache,
	gpu:             renderer.Renderer,
	// The pages of paper of the last `mdcore_paper_pages`.
	paper_pages:     []layout.Paper_Page,
	selection:       document.Selection,
	// The code that the caret was in when the command of the reader in
	// progress started (`command`), for the rules at its end.
	code_before:    document.Code_Before,
	// The caret of an editor: where text that is typed goes. An offset
	// in the source of the document, because that is what an edit
	// changes; -1 for no caret. `caret_at` is the address in the text of
	// a block that the offset is at now, for the place on the page.
	caret:           int,
	caret_at:        document.Address,
	// Where the text of the block of the caret is in the source
	// (`document.block_map`), for the next key. Of the document as it
	// is: each change makes it again.
	caret_places:    [dynamic]document.Place,
	// The marks of the styles of that block, for an edit that takes
	// text out of it (`document.replace_range`), and for the marks that
	// show at the caret.
	caret_pairs:     [dynamic]document.Pair,
	// What `caret_places` has: for a caret in a table, the rows around it
	// (`document.caret_map`).
	caret_cover:     document.Map_Cover,
	// The marks at the caret show as text (`document.Document.reveal`,
	// `reveal_update`), but not while the view does not take the keys.
	unfocused:       bool,
	// Where a selection that the keys make started, as an offset of the
	// source: with marks that show, some offsets are one place of the
	// text with no marks, and the caret comes back to the one that it
	// had when the selection is empty again.
	select_from:     Maybe(int),
	// Where the button of the pointer went down, and if the pointer
	// went away from there since: a click is no drag. The text under
	// the pointer can be another one after the click (marks that show
	// at the caret move the text of its line), so the button that comes
	// up at the same point selects nothing.
	mouse_down:      [2]f64,
	mouse_dragged:   bool,
	// The place under the pointer at the first press of a click: a
	// double or a triple click selects there. The first click can make
	// the marks at the caret show, and they move the text.
	press:           Maybe(Press),
	// What a double or a triple click selected: a drag after it selects
	// by words or lines, and keeps it. Nil after a press of one click.
	unit:            Maybe(Unit),
	// The bytes of the source that the last delete took out
	// (`mdcore_deleted_text`).
	gone:            [dynamic]u8,
	// The changes that the reader made, for Undo and Redo. Under
	// `source_lock`.
	history:         history.History,
	// A change of Undo or Redo is in progress: it is no new step.
	replaying:       bool,
	// The last move of the caret was up in the first line or down in
	// the last one (`mdcore_caret_off_edge`).
	caret_off_edge:  bool,
	// The rows of the panel of front matter that are selected: the first
	// one and the one after the last. A drag selects whole rows, as the
	// cells of a table, with the text below them or alone. The panel is
	// no text of the document, so no address is in it.
	front_rows:      [2]int,
	// The edge of a column of a table that shows as a line.
	table_edge:      Maybe(Table_Edge_Shown),
	// The row that the button went down in, for the drag from there.
	front_press:     Maybe(int),
	// The selection changes with the rows that the drag selects.
	front_keep:      bool,
	caret_hidden:    bool, // the off half of a blink; the caret is there
	// A byte where a line of a paragraph ends and the next one starts
	// is two places on the page. The caret is at the end of the first
	// line with this, and at the start of the second one with no such.
	caret_upstream:  bool,
	// The x that a caret goes to in each line that it comes to with the
	// keys for the line above and below: the x that it had in the line
	// where those keys started. Each other move of the caret ends it.
	caret_goal:      Maybe(f32),
	// How far the last placing of the caret moved its code block
	// sideways (`layout.code_reveal`); 0 for no move.
	caret_shift:     f32,
	source_out:      [dynamic]u8, // the bytes that a call gives the host: the source (`mdcore_source`)
	text_out:        [dynamic]u8, // and each other text: a footnote, the target of a link, the text of a code block
	svg_out:         [dynamic]u8, // the SVG of a formula (`mdcore_formula_svg`): its own, so no other call ends it
	// The headings and their texts, for `mdcore_outline`.
	outline:         [dynamic]Host_Heading,
	outline_titles:  [dynamic]u8,
	// What the calls that describe the page gave last (describe.odin):
	// each has its own, so one does not end what another gave.
	describe_text:   [dynamic]u8,
	describe_items:  [dynamic]u8,
	// Held for all of a change of the source of the document, before
	// `lock`. A frame does not take it.
	source_lock:     sync.Mutex,
	// The view.
	width, height:   f32, // points
	page_width:      f32, // the part of the width that the page is laid out in; 0 for all of it
	layout_width:    f32, // the width of the layout that is there now
	scale:           f32,
	scroll:          f64, // points
	// The strip at the top of the view that the host covers (a toolbar):
	// the reader sees the page from the scroll position plus this.
	top_inset:       f64,
	header_press:    bool,
	// The place of the reader: the first line that their view shows. A
	// new layout puts it at the height it had, so the scroll position of
	// the host shows the same text. The host says its scroll position
	// when it changes (`mdcore_note_scroll`, with no wait for the state),
	// and each call that changes the layout takes the place first, from
	// the layout before the change (`take_place`). Not a frame: a new
	// layout put the place where it was, and to take it again from each
	// step of a live resize moves it by a little each time.
	place:           layout.Reader_Place,
	host_scroll:     u64, // the bits of the scroll position; read and written with no lock
	place_stale:     bool, // the host scrolled since the place was taken; with no lock too
	layout_valid:    bool,
	revision:        int, // goes up when the layout gave a place or a height to something
	// The display list: the quads of the page between shown_y0 and shown_y1.
	display_valid:   bool,
	shown_y0:        f64, // points
	shown_y1:        f64,
	// The part of the page that the display had when a full glyph atlas
	// was last emptied (`text.cache_retry_full`).
	emptied_y0:      f64,
	emptied_y1:      f64,
	origin_px:       f64, // device pixels; the y that the quads count from
	rects:           [dynamic]base.Quad,
	glyphs:          [dynamic]base.Quad,
	selection_quads: [dynamic]base.Quad,
	glyph_buffer:    text.Glyph_Buffer,
	clipboard:       [dynamic]u8,
	// The range of the source that `mdcore_selection_part` gave a tool,
	// which its edits keep (`mdcore_replace_part`).
	tool_range:      Maybe([2]int),
	// Find: what the reader looks for (as `document.find_needle` gives
	// it), each place of it in the text of the document, and the one
	// that the reader is at (-1 for none). A change of the text makes
	// the places old (`find_stale`); they are found again before they
	// are shown or stepped through, and the reader stays at the match
	// that starts at `find_at`, or at the next one.
	find_needle:     []u8,
	find_query:      []u8, // as the host gave it: the same one again is a step
	find_word_start: bool,
	find_matches:    [dynamic]document.Match,
	find_active:     int,
	find_at:         document.Address,
	find_stale:      bool,
	// Through a change of the text, the match that the reader is at is
	// known by its address while no change is in its block (the address
	// moves with the blocks, `find_moved`), and from a change in its
	// block on by where it is in the source (`find_source` to
	// `find_source_end`; -1: not taken), which a change moves by a known
	// number of bytes: an address in a block that changed is no address
	// in the new text. `find_gone`: a change took that match out, and
	// the place is where the change was. `find_unseen`: the reader is
	// then at the match after it, which they did not step to: the next
	// step forward stays at it.
	find_source:     int,
	find_source_end: int,
	// For one change: where the block of that match starts in the source
	// after it, when the change parses the block again with no edit in
	// its lines (-1: none).
	find_block_at:   int,
	find_gone:       bool,
	find_unseen:     bool,
	// The bounce of the match that the view went to (`bounce_show`): it
	// runs, from this time, and the renderer has quads of it.
	find_bounce:     bool,
	find_bounced:    time.Tick,
	bounce_shown:    bool,
	bounce_quads:    [dynamic]base.Quad,
	// The body of an alert that a click opened or closed comes into
	// view or goes out of it, in the frames from a time on
	// (`fold_frame`).
	fold_slide:      Maybe(Fold_Slide),
	// The view shows the source of the document as plain text, not the
	// page (plain.odin). `plain_valid`: it has its lines at the width
	// of the view (as `layout_valid` says of the page, which has no
	// layout meanwhile).
	plain_on:        bool,
	plain_valid:     bool,
	plain:           source.View,
	// The place of the reader in the source, as `place` is in the page.
	plain_place:     Maybe(source.Place),
	// The looks of the Markdown of the pieces of the source near the
	// view, in the order of the source (plain_colors.odin).
	plain_pieces:    [dynamic]Plain_Piece,
	// The caret of the source and the other end of its selection (the
	// same offset for nothing selected), as offsets of the source; -1
	// for no caret (plain_edit.odin). The caret of the page (`caret`) is
	// none while the source shows.
	plain_caret:     int,
	plain_anchor:    int,
	// How many brackets that close a typed bracket put after the caret
	// (`plain_typed`). None after the caret is set to a place, and
	// after each other change of the source.
	plain_closers:   int,
	// The marks of the block of the caret, for the format commands
	// (`plain_format_pairs`): made when a command reads them, and kept
	// until the source changes.
	plain_pairs:       [dynamic]document.Pair,
	plain_pairs_block: int,
	plain_pairs_cover: document.Map_Cover,
	plain_pairs_valid: bool,
	// The matches of Find in the source, as ranges of its bytes
	// (plain_find.odin), and the one that the reader is at (-1 for
	// none; a list with a match has one).
	plain_find:        [dynamic][2]i32,
	plain_find_active: int,
	// What a double or a triple click selected in the source, for the
	// drag after it.
	plain_unit:      Maybe(Plain_Unit),
}

// A word or a line (with its line break) of the source that a click
// selected.
Plain_Unit :: struct {
	first, last: int,
	lines:       bool,
}

// The slide of the body of an alert (`Ctx.fold_slide`). The alert is
// open while it runs, in its state and in the layout: the frames leave
// a part of the range of the body out, and show the page below it moved
// up by that much.
Fold_Slide :: struct {
	title:       int, // the title block of the alert
	started:     time.Tick,
	closing:     bool, // the alert closes at the end of the slide
	// How open the alert showed at the start (`fold_open`): 0 or 1, or
	// between the two for a click while the slide before it ran.
	from:        f64,
}

// A figure (a diagram) whose pixels the core makes: the number of its
// picture, how many times it was made when it was asked for
// (`layout.Picture.made`: pixels of a figure before are not taken), and
// the size of its pixels. One for each picture: a newer ask takes the
// place of one that waits (`figure_job`). The view of a zoom is the one
// of the record when the draw takes the job: the newest.
@(private)
Figure_Job :: struct {
	id:     u32,
	made:   u32,
	pixels: [2]i32,
}

// The markup of a figure, parsed, by the number of the make of that
// markup (`layout.Picture.made`, which no other markup has); `used`: the
// count of parses and finds when it was last used.
@(private)
Parsed_Figure :: struct {
	made:    u32,
	drawing: ^svg.Svg,
	used:    u64,
}

// How many parsed markups the draw keeps: the zooms of a few figures.
FIGURE_PARSED_KEPT :: 4

// The start of the runtime, one time for the process. Two threads can
// make their first view at the same time (a host warms the system on one
// thread while its main thread makes the view of a document): the second
// one waits for the start.
@(private)
runtime_started: sync.Once

// The style of a view whose host did not set one: the system fonts and the
// light palette of the app.
@(private)
default_style :: proc() -> base.Style {
	return base.Style {
		body_font = text.font_system(.Regular, 15),
		bold_font = text.font_system(.Bold, 15),
		heading_font = text.font_system(.Semibold, 15),
		code_font = text.font_system(.Mono, 15),
		body_size = 15,
		line_height = 1.6,
		column_width = 820,
		page_padding = 40,
		text = {0, 0, 0, 255},
		secondary = {0x6e, 0x6e, 0x73, 255},
		link = {0, 104, 218, 255},
		code_background = {0xf9, 0xf9, 0xf9, 255},
		code_border = {0xf0, 0xf0, 0xf0, 255},
		code_block = {0xf5, 0xf5, 0xf5, 255},
		rule = {0xdd, 0xdd, 0xe0, 255},
		quote_bar = {0xdd, 0xdd, 0xe0, 255},
		selection = {0xb3, 0xd7, 0xff, 255},
		find = {0xff, 0xd8, 0x4d, 255},
		find_active = {0xff, 0xbf, 0x00, 255},
		selection_edge = {0x00, 0x7a, 0xff, 255},
		token = {0xbf, 0xdc, 0xff, 255},
		token_hover = {0x9b, 0xc0, 0xfa, 255},
		// No colors of code (`code`): each role has the color of the
		// text until the host gives its palette.
	}
}

@(private)
style_same_fonts :: proc(a, b: base.Style) -> bool {
	return text.font_equal(a.body_font, b.body_font) && text.font_equal(a.bold_font, b.bold_font) && text.font_equal(a.heading_font, b.heading_font) && text.font_equal(a.code_font, b.code_font) && text.font_equal(a.title_font, b.title_font) && text.font_equal(a.medium_font, b.medium_font)
}

@(private)
style_release :: proc(style: ^base.Style) {
	for font in ([6]base.Font{style.body_font, style.bold_font, style.heading_font, style.code_font, style.title_font, style.medium_font}) {
		text.font_release(font)
	}
}

// Makes the quads of the part of the page around the scroll position and
// gives them to the renderer.
@(private)
show :: proc(ctx: ^Ctx) {
	height := f64(ctx.height)
	ctx.shown_y0 = max(ctx.scroll - SHOWN_ABOVE * height, ctx.plain_on ? ctx.plain.origin : ctx.page.origin)
	ctx.shown_y1 = ctx.scroll + SHOWN_BELOW * height
	// The page below the body of an alert that slides shows right below
	// its title, however high the body is (`fold_frame`).
	if _, cut, hidden, slides := fold_hidden(ctx); slides {
		ctx.shown_y1 = max(ctx.shown_y1, cut + hidden + height)
	}
	ctx.origin_px = math.floor(ctx.shown_y0 * f64(ctx.scale))
	clear(&ctx.rects)
	clear(&ctx.glyphs)
	// After new text sizes (a pinch goes through many), room for their
	// glyphs: the frame before holds no place in the atlas now.
	text.cache_prepare(&ctx.cache)
	show_quads(ctx)
	other_part := ctx.shown_y1 <= ctx.emptied_y0 || ctx.shown_y0 >= ctx.emptied_y1
	if text.cache_retry_full(&ctx.cache, other_part) {
		// Glyphs of this display had no room, and the atlas had glyphs
		// of other displays: the quads again, with the places of the
		// empty cache. One time for each set of text sizes, and for a
		// part of the page that the one that emptied it did not show.
		ctx.emptied_y0, ctx.emptied_y1 = ctx.shown_y0, ctx.shown_y1
		clear(&ctx.rects)
		clear(&ctx.glyphs)
		show_quads(ctx)
	}
	if ctx.plain_on {
		// The source has no pictures.
		renderer.set_display(&ctx.gpu, ctx.rects[:], ctx.glyphs[:], nil)
		show_selection(ctx)
		ctx.display_valid = true
		return
	}
	show_pictures(ctx)
	renderer.set_display(&ctx.gpu, ctx.rects[:], ctx.glyphs[:], ctx.page.shown[:])
	// The pixels of pictures that are far from the view go, over a limit
	// of memory: the host is asked again when the view has them again.
	evicted := make([dynamic]u32, context.temp_allocator)
	renderer.pictures_trim(&ctx.gpu, &evicted)
	for id in evicted {
		if record := layout.picture_numbered(&ctx.pictures, id); record != nil {
			record.asked = {}
		}
	}
	show_selection(ctx)
	ctx.display_valid = true
}

// The quads of the shown part: of the page, or of the source.
@(private)
show_quads :: proc(ctx: ^Ctx) {
	if ctx.plain_on {
		source.display(&ctx.plain, &ctx.cache, ctx.shown_y0, ctx.shown_y1, ctx.origin_px, &ctx.glyphs, &ctx.glyph_buffer)
	} else {
		layout.display(&ctx.page, &ctx.cache, ctx.shown_y0, ctx.shown_y1, ctx.origin_px, &ctx.rects, &ctx.glyphs, &ctx.glyph_buffer)
	}
}

// A picture of the display list with fewer pixels at the renderer than
// its place shows by this part is asked for: a window that grows a
// little shows the pixels that it has, a little larger.
PIXELS_ENOUGH :: 0.9

// For each picture of the display list: a box in its place while the
// renderer has no pixels for it, and a note for the host when it has too
// few for the size that the place shows and the host was not asked for
// that size before.
// The pixels of a figure (a diagram) are not the host's: the core makes
// them (`mdcore_draw_figures`), also when the ones that it has are of a
// theme before (`Picture.stale`), and shows those until then; a draw that
// gave none is asked again after a wait (`layout.figure_ask`).
// The picture of a zoom shows the pixels that there are (of a view
// before, or of its figure) until its own are drawn (`layout.zoom_pixels`).
@(private)
show_pictures :: proc(ctx: ^Ctx) {
	now := time.tick_now()
	for &shown in ctx.page.shown {
		wide, _, drawn := renderer.picture_size(&ctx.gpu, shown.id)
		record := layout.picture_numbered(&ctx.pictures, shown.id)
		fewer := record != nil && f32(max(i32(wide), record.asked[0])) < f32(shown.pixels[0]) * PIXELS_ENOUGH
		if record != nil && record.figure {
			if layout.figure_ask(record, fewer, shown.pixels, now) {
				figure_job(ctx, {shown.id, record.made, shown.pixels})
			}
			if record.source != 0 {
				_, _, source := renderer.picture_size(&ctx.gpu, record.source)
				drawn = layout.zoom_pixels(record, &shown, drawn, source)
			}
		}
		if !drawn {
			box := shown.quad
			box.kind = .Rect
			append(&ctx.rects, box)
		}
		if record != nil && !record.figure && fewer {
			record.asked = shown.pixels
			layout.picture_want(&ctx.pictures, record, shown.pixels)
		}
	}
}

// Asks for the pixels of a figure: in the place of an ask of the same
// picture that waits, so a drag that is faster than the draws asks for
// the newest view once.
@(private)
figure_job :: proc(ctx: ^Ctx, job: Figure_Job) {
	for &waiting in ctx.figure_jobs {
		if waiting.id == job.id {
			waiting = job
			return
		}
	}
	append(&ctx.figure_jobs, job)
}

// Release pixels and pending figure jobs before reusing picture IDs.
@(private)
free_gone :: proc(ctx: ^Ctx) {
	if len(ctx.pictures.gone) == 0 {
		return
	}
	for id in ctx.pictures.gone {
		renderer.picture_remove(&ctx.gpu, id)
		#reverse for job, i in ctx.figure_jobs {
			if job.id == id {
				ordered_remove(&ctx.figure_jobs, i)
			}
		}
	}
	clear(&ctx.pictures.gone)
	ctx.display_valid = false
}

// The lines around the scroll position keep their shaped text. The window
// covers the part that has quads wherever the view is in it, so a drag of
// the selection there shapes nothing again.
@(private)
keep_window :: proc(ctx: ^Ctx) {
	height := f64(ctx.height)
	if ctx.plain_on {
		if ctx.plain_valid {
			source.keep(&ctx.plain, ctx.scroll - KEPT_ABOVE * height, ctx.scroll + KEPT_BELOW * height)
		}
		return
	}
	layout.keep(&ctx.page, ctx.scroll - KEPT_ABOVE * height, ctx.scroll + KEPT_BELOW * height)
}

// Each other selection than the one of a drag over the panel ends the
// selection of its rows.
@(private)
front_rows_end :: proc(ctx: ^Ctx) {
	if !ctx.front_keep {
		ctx.front_rows = {}
	}
}

// True when rows of the panel are selected, and the panel has them.
@(private)
front_rows_selected :: proc(ctx: ^Ctx) -> bool {
	return ctx.front_rows[0] < ctx.front_rows[1] && ctx.front_rows[1] <= len(ctx.page.panel.rows)
}

// A drag with the pointer at (x, y). From a row of the panel: the rows
// from that one to the one at the pointer when that is another row, and
// below the panel the rows from that one down with the text from its start to the pointer. From
// the text up into the panel: the text from its start, with the rows
// from the pointer down. False for a drag that the panel has no part
// in.
@(private)
front_drag :: proc(ctx: ^Ctx, x, y: f64) -> bool {
	rows := len(ctx.page.panel.rows)
	row, in_panel := layout.panel_row_at(&ctx.page, f32(x), y, true)
	press, pressed := ctx.front_press.?
	if rows == 0 || (!pressed && !in_panel) {
		if ctx.front_rows != {} {
			ctx.front_rows = {}
			show_selection(ctx)
		}
		return false
	}
	ctx.front_keep = true
	defer ctx.front_keep = false
	if pressed && in_panel {
		// In the row of the press nothing is selected, as in the cell
		// of a table that a drag started in: a click with a pointer
		// that moves some points selects no row.
		rows_now := row == press ? [2]int{} : [2]int{min(press, row), max(press, row) + 1}
		if rows_now != ctx.front_rows || ctx.selection.active {
			ctx.selection = {}
			ctx.front_rows = rows_now
			show_selection(ctx)
		}
		return true
	}
	// The rows down to the last one, and the text from its start.
	start, _, has_text := document.text_ends(&ctx.doc)
	rows_now := [2]int{row, rows}
	anchor, focus := ctx.selection.anchor, start
	if pressed {
		rows_now[0] = min(press, rows - 1)
		pos, _, hit := layout.caret_hit(&ctx.page, f32(x), y)
		anchor, focus = start, pos
		has_text &&= hit
	} else {
		has_text &&= ctx.selection.active
	}
	// Nothing to do while the pointer is at the same place (the timer
	// of a drag).
	same_text := !has_text || (ctx.selection.active && ctx.selection.anchor == anchor && ctx.selection.focus == focus)
	if rows_now == ctx.front_rows && same_text {
		return true
	}
	ctx.front_rows = rows_now
	if has_text {
		select_between(ctx, anchor, focus)
	} else {
		show_selection(ctx)
	}
	return true
}

@(private)
show_selection :: proc(ctx: ^Ctx) {
	clear(&ctx.selection_quads)
	if ctx.plain_on {
		plain_selection_quads(ctx)
		renderer.set_selection(&ctx.gpu, ctx.selection_quads[:])
		return
	}
	// The matches of Find are under the selection.
	find_refresh(ctx)
	layout.find_quads(&ctx.page, ctx.find_matches[:], ctx.find_active, ctx.shown_y0, ctx.shown_y1, ctx.scale, ctx.origin_px, &ctx.selection_quads)
	layout.selection_quads(&ctx.page, ctx.selection, ctx.shown_y0, ctx.shown_y1, ctx.scale, ctx.origin_px, &ctx.selection_quads)
	layout.panel_rows_quad(&ctx.page, ctx.front_rows[0], ctx.front_rows[1], ctx.scale, ctx.origin_px, &ctx.selection_quads)
	if edge, shown := ctx.table_edge.?; shown && ctx.layout_valid {
		layout.table_edge_quad(&ctx.page, edge.key, edge.column, ctx.scale, ctx.origin_px, &ctx.selection_quads)
	}
	if ctx.caret >= 0 && !ctx.caret_hidden && ctx.layout_valid {
		if ctx.doc.count == 0 {
			layout.caret_quad_empty(&ctx.page, ctx.scale, ctx.origin_px, &ctx.selection_quads)
		} else {
			layout.caret_quad(&ctx.page, ctx.caret_at, ctx.caret_upstream, ctx.shown_y0, ctx.shown_y1, ctx.scale, ctx.origin_px, &ctx.selection_quads)
		}
	}
	renderer.set_selection(&ctx.gpu, ctx.selection_quads[:])
}

// Before a change of the text: where the match that the reader is at
// starts in the source, with the change in it. `edit` is the range of
// the source that gets another text and `grown` how much longer the
// source gets (none of the two for a change of what shows only: marks at
// a caret). A match after the edit is that much later; one that the edit
// has a byte of is gone, and the reader is where the edit was. After the
// change the matches are old (`find_stale`), and `find_refresh` finds
// the match of that place.
@(private)
find_keep :: proc(ctx: ^Ctx, edit: document.Edit, grown, first, count: int, shows := false, whole := false) {
	if ctx.find_active < 0 {
		return
	}
	if ctx.find_source < 0 {
		// A match in no block of the change keeps its address, with
		// the number that its block has after it (`find_moved`): no
		// look at the source, which is a parse of its block.
		at := ctx.find_at
		if at.block < first || at.block >= first + count || at.block >= ctx.doc.count {
			return
		}
		// Its block is parsed again, but the edit is after its lines:
		// the block starts where it started, and the text that it had
		// is the start of its text (a table of 2000 rows before the
		// paragraph that is typed in is parsed with it, and a look at
		// its source was two more parses of it for each key). Not so
		// for an edit before its lines: the block can be the end of the
		// block before it then. And not for a parse of all of the source
		// (`whole`): a change of the definition of a link after the
		// block changes the text of the block.
		if !shows && !whole {
			start := document.block_start(&ctx.doc, at.block)
			if edit.start >= start + int(document.block_at(&ctx.doc, at.block).lines) {
				ctx.find_block_at = start
				return
			}
		}
		start, end, ok := document.match_source(&ctx.doc, {i32(at.block), i32(at.cell), i32(at.byte), i32(at.byte + len(ctx.find_needle))})
		if !ok {
			return
		}
		ctx.find_source, ctx.find_source_end, ctx.find_gone = start, end, false
	}
	switch {
	case edit.start == edit.end && grown == 0:
	case ctx.find_source >= edit.end:
		ctx.find_source += grown
		ctx.find_source_end += grown
	case ctx.find_source_end <= edit.start:
	case:
		ctx.find_source, ctx.find_source_end, ctx.find_gone = edit.start, edit.start, true
	}
}

// After the change: the matches are of the text before it, and a match
// that is known by its address has the number that its block has now.
@(private)
find_moved :: proc(ctx: ^Ctx, change: document.Change) {
	switch {
	case ctx.find_block_at >= 0:
		if ctx.doc.count > 0 {
			ctx.find_at.block = document.block_at_offset(&ctx.doc, min(ctx.find_block_at, len(ctx.doc.source)))
		}
		ctx.find_block_at = -1
	case ctx.find_source < 0:
		ctx.find_at, _ = document.moved(change, ctx.find_at)
	}
	ctx.find_stale = true
}

// Finds the matches of Find again after a change of the text. The reader
// stays at the match that they were at, or is at the one after it when a
// change took it out (`find_unseen`).
@(private)
find_refresh :: proc(ctx: ^Ctx) {
	if !ctx.find_stale {
		return
	}
	ctx.find_stale = false
	had, source, gone := ctx.find_active >= 0, ctx.find_source, ctx.find_gone
	clear(&ctx.find_matches)
	ctx.find_active, ctx.find_source, ctx.find_gone = -1, -1, false
	document.find_all(&ctx.doc, ctx.find_needle, ctx.find_word_start, &ctx.find_matches)
	count := len(ctx.find_matches)
	if count == 0 {
		ctx.find_unseen = false
		return
	}
	if !had {
		// The text has the needle now, and had none of it: the reader
		// is at the first match from their place, with no step to it.
		at := ctx.place.known ? ctx.place.place.at : document.Address{}
		at.empty, at.spaces = 0, 0
		find_go(ctx, document.match_from(ctx.find_matches[:], at) % count)
		ctx.find_unseen = true
		return
	}
	from := source >= 0 && ctx.doc.count > 0 ? document.address_of(&ctx.doc, min(source, len(ctx.doc.source))) : ctx.find_at
	from.empty, from.spaces = 0, 0
	at := document.match_from(ctx.find_matches[:], from)
	gone ||= at >= count || !find_starts(ctx.find_matches[at], from)
	find_go(ctx, at % count)
	ctx.find_unseen ||= gone
}

// True for a match that starts at an address.
@(private)
find_starts :: proc(m: document.Match, at: document.Address) -> bool {
	start := document.match_start(m)
	return start.block == at.block && start.cell == at.cell && start.byte == at.byte
}

// The reader is at a match.
@(private)
find_go :: proc(ctx: ^Ctx, match: int) {
	ctx.find_active, ctx.find_source = match, -1
	ctx.find_at = document.match_start(ctx.find_matches[match])
}

// After the layout gave something a place or a height: the quads are of
// the layout before it, and so is what the host has from it.
@(private)
layout_changed :: proc(ctx: ^Ctx) {
	ctx.display_valid = false
	ctx.revision += 1
}

// True when the view came near the edge of the part that has quads.
@(private)
left_shown_part :: proc(ctx: ^Ctx) -> bool {
	height := f64(ctx.height)
	margin := SHOWN_MARGIN * height
	origin := ctx.plain_on ? ctx.plain.origin : ctx.page.origin
	return (ctx.shown_y0 > origin && ctx.scroll - margin < ctx.shown_y0) || ctx.scroll + height + margin > ctx.shown_y1
}

// Starts the runtime of the core, one time for the process: each call
// that a host can make with no renderer does it first.
@(private)
start_runtime :: proc() {
	sync.once_do(&runtime_started, proc() {
		runtime._startup_runtime()
	})
}

@(export)
mdcore_set_failure_handler :: proc "c" (handler: base.Failure_Handler) {
	base.failure_handler = handler
}

@(export)
mdcore_create :: proc "c" (surface: rawptr) -> rawptr {
	context = base.core_context()
	start_runtime()
	ctx := new(Ctx)
	runtime.default_temp_allocator_init(&ctx.scratch, 64 * 1024, context.allocator)
	ctx.temp = runtime.default_temp_allocator(&ctx.scratch)
	ctx.scale = 2
	ctx.caret, ctx.plain_caret = -1, -1
	ctx.find_active, ctx.find_source, ctx.find_block_at, ctx.plain_find_active = -1, -1, -1, -1
	ctx.style = default_style()
	ctx.doc.line_breaks = !ctx.style.strict_line_breaks
	ctx.page.pictures = &ctx.pictures
	ctx.words = extension.MESSAGES
	ctx.page.words = &ctx.words
	ctx.page.zooms = &ctx.zooms
	ctx.page.colors = &ctx.code_colors
	renderer.init(&ctx.gpu, surface)
	return ctx
}

// Takes the view's state for one call and gives it back at the end of the
// caller's scope, with the working memory of the call freed.
@(private, deferred_in = release)
hold :: proc(ctx: ^Ctx) {
	sync.lock(&ctx.lock)
}

@(private)
release :: proc(ctx: ^Ctx) {
	free_all(ctx.temp)
	sync.unlock(&ctx.lock)
}

// Frees the view's state. The surface stays with the host.
@(export)
mdcore_destroy :: proc "c" (handle: rawptr) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	if ctx == nil {
		return
	}
	// After the frame, the draw of figures, and the call in progress. The
	// locks go with the state.
	sync.lock(&ctx.draw_lock)
	sync.lock(&ctx.figure_lock)
	drop_kept_drawable(ctx)
	sync.lock(&ctx.lock)
	clear_alert_titles(&ctx.page)
	delete(ctx.page.alert_titles)
	layout.destroy(&ctx.page)
	plain_end(ctx)
	delete(ctx.plain_pieces)
	delete(ctx.plain_pairs)
	delete(ctx.plain_find)
	layout.pictures_destroy(&ctx.pictures)
	layout.zooms_destroy(&ctx.zooms)
	layout.code_colors_destroy(&ctx.code_colors)
	delete(ctx.words_bytes)
	delete(ctx.address_out)
	delete(ctx.front_out)
	delete(ctx.front_line)
	delete(ctx.figure_jobs)
	for parsed in ctx.figure_parsed {
		svg.close(parsed.drawing)
	}
	if ctx.figure_scratch_made {
		runtime.default_temp_allocator_destroy(&ctx.figure_scratch)
	}
	document.destroy(&ctx.doc)
	text.cache_destroy(&ctx.cache)
	renderer.destroy(&ctx.gpu)
	style_release(&ctx.style)
	delete(ctx.rects)
	delete(ctx.glyphs)
	delete(ctx.selection_quads)
	text.glyph_buffer_destroy(&ctx.glyph_buffer)
	delete(ctx.clipboard)
	delete(ctx.find_needle)
	delete(ctx.find_query)
	delete(ctx.find_matches)
	delete(ctx.bounce_quads)
	delete(ctx.source_out)
	delete(ctx.text_out)
	delete(ctx.svg_out)
	delete(ctx.paper_pages)
	delete(ctx.outline)
	delete(ctx.outline_titles)
	delete(ctx.describe_text)
	delete(ctx.describe_items)
	delete(ctx.caret_places)
	delete(ctx.caret_pairs)
	delete(ctx.gone)
	history.destroy(&ctx.history)
	runtime.default_temp_allocator_destroy(&ctx.scratch)
	free(ctx)
}

// Takes a new style. The host calls mdcore_resize after it.
@(export)
mdcore_set_style :: proc "c" (handle: rawptr, style: ^base.Style) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	// Another rule for line breaks parses the document again: the lock of
	// the source first, as for each change of it, and the rule read under
	// it. The parse runs with no lock of the view, so frames go on.
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	breaks := !style.strict_line_breaks
	reparse := breaks != ctx.doc.line_breaks
	parsed: document.Document
	defer if reparse {
		document.destroy(&parsed)
	}
	if reparse {
		parsed = document.parse_owned(slice.clone(ctx.doc.source), ctx.doc.reveal, breaks, ctx.doc.release)
	}
	context.temp_allocator = ctx.temp
	hold(ctx)
	// The layout holds the texts and the fonts of before. It still knows
	// the place, and a missing record of it is laid out from those texts.
	take_place(ctx)
	if reparse {
		// A soft break is one byte of its text either way, a space or a
		// line break: the texts take the bytes of the new parse, and each
		// block, address, selection, match of Find, and place stays.
		if document.take_line_breaks(&ctx.doc, &parsed) {
			if len(ctx.find_needle) > 0 {
				ctx.find_stale = true
			}
		} else {
			// Other blocks (no case is known): as an edit with no change of
			// the source, as `reveal_block` makes one.
			ctx.doc.line_breaks = breaks
			same := strings.clone(string(ctx.doc.source))
			defer delete(same)
			pending := document.prepare(&ctx.doc, {0, len(ctx.doc.source), same}, ctx.doc.reveal)
			defer document.discard(&pending)
			commit_held(ctx, &pending)
			if ctx.caret >= 0 {
				caret_changed(ctx)
			}
		}
	}
	fresh := style^
	// A font the host left out falls back on another one.
	if fresh.body_font == nil {
		fresh.body_font = text.font_system(.Regular, 15)
	} else {
		text.font_retain(fresh.body_font)
	}
	if fresh.code_font == nil {
		fresh.code_font = text.font_system(.Mono, 15)
	} else {
		text.font_retain(fresh.code_font)
	}
	fresh.bold_font = text.font_retain(fresh.bold_font != nil ? fresh.bold_font : fresh.body_font)
	fresh.heading_font = text.font_retain(fresh.heading_font != nil ? fresh.heading_font : fresh.bold_font)
	fresh.title_font = text.font_retain(fresh.title_font)
	fresh.medium_font = text.font_retain(fresh.medium_font)
	layout.begin(&ctx.page, nil, fresh, 0)
	// A figure has the fonts and the colors of the style: each is made
	// again for other ones, and its pixels too. For another zoom alone it
	// is the same figure, and only gets more pixels or keeps the ones
	// that it has.
	if !layout.figure_look_same(ctx.style, fresh) {
		layout.figures_forget(&ctx.pictures)
	}
	// Other text sizes or fonts (a step of a pinch): the glyphs of the
	// old ones are not shown now, and the next display makes room.
	if fresh.body_size != ctx.style.body_size || !style_same_fonts(ctx.style, fresh) {
		text.cache_new_sizes(&ctx.cache)
	}
	style_release(&ctx.style)
	ctx.style = fresh
	ctx.layout_valid = false
	ctx.plain_valid = false
}

@(export)
mdcore_set_release_notes :: proc "c" (handle: rawptr, on: bool) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if ctx.doc.release == on {
		return
	}
	change_source_held(ctx, "")
	hold(ctx)
	ctx.doc.release = on
}

// Takes a new text of the document. See the header.
@(export)
mdcore_set_markdown :: proc "c" (handle: rawptr, utf8: [^]u8, length: c.long) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	change_source(ctx, length > 0 ? string(utf8[:length]) : "")
}

// Puts a text in the place of a range of the source. See the header.
@(export)
mdcore_replace_text :: proc "c" (handle: rawptr, start, end: c.long, utf8: [^]u8, length: c.long) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if ctx.plain_on {
		clear(&ctx.gone)
		plain_replace(ctx, int(start), int(end), length > 0 ? string(utf8[:length]) : "", .Replace)
		return
	}
	command(ctx, .Replace)
	defer command_end(ctx)
	typed(ctx, length > 0 ? string(utf8[:length]) : "", int(start), int(end))
}

// Text that a reader put in, from a key or from the host: it takes the
// place of a range of the source. The caller holds `source_lock`, and
// not the lock of the state: the text that is made here is memory of
// its own, because a frame uses the working memory of the view at the
// same time.
@(private)
typed :: proc(ctx: ^Ctx, text: string, start, end: int) {
	// Not for text that starts with a line break itself (the bytes of a
	// delete that come back): it has what makes it a paragraph of its own.
	// After front matter with no line break at its end (and no text
	// after it): a line of its own, or the text goes on the closing line.
	// Not after a byte order mark alone, and not for text that starts
	// with a line break of its own.
	if len(text) > 0 && text[0] != '\n' && text[0] != '\r' && start == end && ctx.doc.count == 0 && start == ctx.doc.hidden && start > document.bom_size(ctx.doc.source) && ctx.doc.source[start - 1] != '\n' && ctx.doc.source[start - 1] != '\r' {
		own := strings.concatenate({document.line_ending(ctx.doc.source), text})
		defer delete(own)
		change_source_held(ctx, own, [2]int{start, end})
		return
	}
	if len(text) > 0 && start == end && start == ctx.caret && ctx.doc.count > 0 {
		// The first text of code in a fence with no line of code: lines
		// of that code (`document.code_first_line`), also for text that
		// starts with a line break, or the closing fence would be at the
		// end of the text.
		if own, caret, first := document.code_first_line(&ctx.doc, ctx.caret_at, start, text); first {
			defer delete(own)
			change_source_held(ctx, own, [2]int{start, end}, start + caret)
			return
		}
	}
	change_source_held(ctx, text, [2]int{start, end})
}

// At the end of a command of the reader, the rules for a fence that it
// made or took away (`document.typed_fence`): the lines of a fence do
// not show, so the caret has no place in them. A new fence gets its
// closing fence at once, and the caret goes into its code. A closing
// fence takes the caret to an empty paragraph after the code, or, where
// none can be, back to the end of the code. The caller
// holds `source_lock`, in the command.
@(private)
typed_fence :: proc(ctx: ^Ctx, before: document.Code_Before) {
	if ctx.doc.count == 0 || ctx.caret < 0 {
		return
	}
	kind, start, end, text := document.typed_fence(&ctx.doc, before, ctx.caret_at, ctx.caret)
	defer delete(text)
	switch kind {
	case .None:
		return
	case .Opened:
		change_source_held(ctx, text, [2]int{start, end}, ctx.caret)
		// Into the code: text that is typed next is code.
		caret_to_place(ctx)
		return
	case .Closed_Twice:
		change_source_held(ctx, "", [2]int{start, end}, start)
	case .Closed:
	}
	at, paragraph, caret, leaves := document.code_exit(&ctx.doc, ctx.caret_at, ctx.caret)
	defer delete(paragraph)
	switch {
	case !leaves:
		caret_to_place(ctx)
	case len(paragraph) > 0:
		change_source_held(ctx, paragraph, [2]int{at, at}, caret)
	case:
		context.temp_allocator = ctx.temp
		// A reader of the caret holds the lock of the state.
		hold(ctx)
		ctx.caret = caret
		caret_changed(ctx)
		reveal_update(ctx)
		ctx.display_valid = false
	}
}

// The one way that the source of the document changes (but for a task
// that is set in place): `text` takes the place of a range of the source
// that is there, or, with no range, is all of the new source. The document
// changes in place: the blocks that are the same keep their records, and
// the layout makes only the parts of the others again. The first
// document and a document with no block in common are the same case.
@(private)
change_source :: proc(ctx: ^Ctx, text: string, range: Maybe([2]int) = nil) {
	// One change at a time, from its edit to its end: the edit is of the
	// source that is there, and the parse runs with no lock on the state,
	// so frames go on. Only a call that changes the source takes this
	// lock, and only such a call reads the source.
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	change_source_held(ctx, text, range)
}

// `change_source` for a caller that holds `source_lock`: one that made
// the range from the source as it is (a key at the caret).
@(private)
change_source_held :: proc(ctx: ^Ctx, text: string, range: Maybe([2]int) = nil, caret_after := -1) {
	edit: document.Edit
	if r, given := range.?; given {
		edit = {r[0], r[1], text}
	} else {
		edit = document.edit_between(ctx.doc.source, text)
	}
	// The text that the document has: a host that gets its own save
	// back, or the source after a task click.
	if document.edit_is_empty(edit) {
		return
	}
	// The range that a tool got is of the source before this change
	// (`mdcore_replace_part` gives it again after its own edit), and so
	// are the press of a click and the word of a double click.
	ctx.tool_range = nil
	ctx.press, ctx.unit = nil, nil
	sync.atomic_add(&ctx.source_changes, 1)
	if !ctx.replaying {
		if _, given := range.?; given && ctx.history.depth > 0 {
			start := clamp(edit.start, 0, len(ctx.doc.source))
			history.record(&ctx.history, start, ctx.doc.source[start:clamp(edit.end, start, len(ctx.doc.source))], edit.text, time.tick_now())
		} else {
			// Another text from the host (a file that was read again),
			// or a change of no command of the reader: the steps are of
			// a source that is no more.
			history.clear(&ctx.history)
		}
	}
	// The marks at the caret show as text: the parse of the edit makes
	// the text of its blocks with the marks of the place where the
	// caret is after it. A block with marks that the edit is not in
	// gets its text with no marks first.
	want: Maybe(int)
	after := -1
	if ctx.caret >= 0 {
		start := clamp(edit.start, 0, len(ctx.doc.source))
		end := clamp(edit.end, start, len(ctx.doc.source))
		bytes := len(edit.text) - (end - start)
		// The caret is an offset in the source: after the edit it is as
		// much later as the source is longer, and one that was in the
		// text that went is at the end of the text that came. Or the
		// caller knows a place for it in the new text.
		after = ctx.caret
		if caret_after >= 0 {
			after = caret_after
		} else if after >= end {
			after += bytes
		} else if after > start {
			after = end + bytes
		}
		after = clamp(after, 0, len(ctx.doc.source) + bytes)
		if !ctx.unfocused {
			want = after
		}
		if shown, shows := ctx.doc.reveal.?; shows && ctx.doc.count > 0 {
			block := document.block_at_offset(&ctx.doc, shown)
			if block < document.block_at_offset(&ctx.doc, start) || block > document.block_at_offset(&ctx.doc, end) {
				context.temp_allocator = ctx.temp
				hold(ctx)
				reveal_block(ctx, block, nil)
			}
		}
	}
	// All that takes time, with no change to the document: the parse of
	// the blocks around the edit, or of all of the source.
	pending := document.prepare(&ctx.doc, edit, want)
	// What is left of the two texts goes with no wait of a frame.
	defer document.discard(&pending)
	context.temp_allocator = ctx.temp
	hold(ctx)
	commit_held(ctx, &pending)
	ctx.select_from = nil
	if ctx.caret >= 0 {
		ctx.caret = after
		// Not in a character: an edit that the core found between two
		// texts can end in one.
		source := ctx.doc.source
		for ctx.caret > 0 && ctx.caret < len(source) && source[ctx.caret] & 0xc0 == 0x80 {
			ctx.caret -= 1
		}
		caret_changed(ctx)
		// An edit ends the selection, at the caret: the ends that the
		// change moved with the text are no place of the caret.
		ctx.selection = {anchor = ctx.caret_at, focus = ctx.caret_at, active = true}
		front_rows_end(ctx)
	}
	if ctx.layout_valid {
		layout.restore_place(&ctx.page, ctx.place)
		layout_changed(ctx)
	}
	reveal_update(ctx)
}

// Starts a command of the reader that changes the source: its changes
// are one step of Undo, which puts the caret and the selection back as
// they are now. With text selected it is a command of its own, of no
// kind that goes on from another one. The caller holds `source_lock`,
// and ends the command with `history.end` and the caret after all that
// the command did.
@(private)
command :: proc(ctx: ^Ctx, kind: history.Kind) {
	kind, anchor := kind, -1
	if from, to, selected := selection_offsets(ctx); selected {
		kind, anchor = .Other, ctx.caret == from ? to : from
	}
	if ctx.history.depth == 0 {
		// Of the place where the text of the command goes: with text
		// selected, the code that all of the selection is in.
		ctx.code_before = {}
		if from, to, selected := selection_offsets(ctx); selected {
			ctx.code_before = document.code_before_selection(&ctx.doc, from, to)
		} else if ctx.caret >= 0 {
			ctx.code_before = document.code_before(&ctx.doc, ctx.caret_at)
		}
	}
	// Selected cells can end in a cell that the line of its row does not
	// have, past the cell of the caret (`select_cells`).
	cell := -1
	if focus := ctx.selection.focus; anchor >= 0 && focus.block == ctx.caret_at.block && focus.cell != ctx.caret_at.cell {
		cell = focus.cell
	}
	history.begin(&ctx.history, kind, ctx.caret, anchor, ctx.caret_upstream, anchor >= 0 && ctx.selection.all, cell)
}

// A change of the source that the host makes away from the caret, in a
// control of its own on the page (the popover of an image, the list of
// the languages of a code block): `text` takes the place of a range of the
// source. One step of Undo of its own, which no command before it and
// none after it goes on in, and which puts the caret and the selection
// back. Not a command of the keys (`command`): the caret is not where
// the text goes, so it only moves with the text around it, and the
// rules of text that is typed at the caret (`typed`, `typed_fence`) are
// not for it. The caller holds `source_lock`.
@(private)
edit_away :: proc(ctx: ^Ctx, text: string, start, end: int) {
	anchor := -1
	if from, to, selected := selection_offsets(ctx); selected {
		anchor = ctx.caret == from ? to : from
	}
	history.begin(&ctx.history, .Other, ctx.caret, anchor, ctx.caret_upstream, anchor >= 0 && ctx.selection.all)
	change_source_held(ctx, text, [2]int{start, end})
	history.end(&ctx.history, ctx.caret, ctx.caret_upstream)
	if anchor < 0 {
		return
	}
	// The change ended the selection, as each change does. The text
	// that was selected is selected again: its other end moved with the
	// text around it, as the caret did.
	select_to(ctx, offset_through(anchor, start, end, len(text) - (end - start)), ctx.caret)
}

// Selects the text between two offsets of the source, with the caret
// at the second one. The caller holds `source_lock`.
@(private)
select_to :: proc(ctx: ^Ctx, anchor, caret: int) {
	context.temp_allocator = ctx.temp
	hold(ctx)
	select_held(ctx, anchor, caret)
}

// `select_to` for a caller that holds the lock of the state too.
@(private)
select_held :: proc(ctx: ^Ctx, anchor, caret: int) {
	ctx.caret = clamp(anchor, 0, len(ctx.doc.source))
	caret_changed(ctx)
	from := ctx.caret_at
	ctx.caret = clamp(caret, 0, len(ctx.doc.source))
	caret_changed(ctx)
	ctx.select_from = anchor
	ctx.selection = {anchor = from, focus = ctx.caret_at, active = true}
	front_rows_end(ctx)
	ctx.display_valid = false
	reveal_update(ctx)
}

// What a format command of the reader is for, in the view that shows:
// the page with its caret, or the source with its own
// (`plain_format_target`). The commands read this and not the caret of a
// view, so each is written one time for the two.
@(private)
Target :: struct {
	caret:       int,
	from, to:    int, // the selection, or the caret two times
	block:       int, // of the caret; 0 in a document with no block
	// The caret is in an empty paragraph (in the source: at an offset
	// that is in no block).
	empty:       bool,
	// And nothing is selected, or the document has no block: a command
	// for blocks types its mark there (`format_type`).
	in_empty:    bool,
	// A command for a style of text is for the range: it is in one text
	// of one block, which is no code.
	range:       bool,
	// The blocks of a command for blocks; none with `blocks` false.
	first, last: int,
	blocks:      bool,
}

// The target of a command. False with no caret. The caller holds
// `source_lock`.
@(private)
format_target :: proc(ctx: ^Ctx) -> (t: Target, ok: bool) {
	if ctx.plain_on {
		return plain_format_target(ctx)
	}
	if ctx.caret < 0 {
		return
	}
	first, last, selected := document.selection_range(ctx.selection)
	t.caret = ctx.caret
	t.from, t.to = format_offsets(ctx)
	if ctx.doc.count == 0 {
		t.in_empty = !selected
		return t, true
	}
	t.block = ctx.caret_at.block
	t.empty = ctx.caret_at.empty > 0
	// Not with text selected: the selection ends here, in another
	// block than it starts in, and the command is for its blocks.
	t.in_empty = t.empty && !selected
	// No style of text in an empty paragraph, for a selection over two
	// blocks or two cells of a table, and in a block whose text is code.
	t.range = !t.empty && format_styles(document.block_at(&ctx.doc, t.block)) && !(selected && (first.block != last.block || first.cell != last.cell))
	t.first, t.last, t.blocks = format_blocks(ctx, t.from)
	return t, true
}

// True for a block whose text takes the styles of text.
@(private)
format_styles :: proc(b: ^document.Block) -> bool {
	return (b.kind == .Paragraph || b.kind == .Heading || b.kind == .Table) && !b.card
}

// The marks of the block of a target with a range; none with no range.
// Not memory of the caller.
@(private)
format_pairs :: proc(ctx: ^Ctx, t: Target) -> []document.Pair {
	if !t.range {
		return nil
	}
	return ctx.plain_on ? plain_format_pairs(ctx, t) : ctx.caret_pairs[:]
}

// For a caret with a range: its word, and "the two marks of a style
// with nothing in them can go in here": after text of the line (at its
// start they can be a rule or a fence), which is no mark of the line.
@(private)
format_word :: proc(ctx: ^Ctx, t: Target) -> (word: [2]int, after_text: bool) {
	// The character before the caret, and the word, in the text as the
	// view shows it.
	start, end := t.caret - 1, t.caret
	has := start >= 0
	first, last: int
	found: bool
	if ctx.plain_on {
		first, last, found = document.word_bytes(ctx.doc.source, t.caret)
	} else {
		start, end, has = document.char_before(&ctx.doc, ctx.caret_places[:], ctx.caret_at)
		first, last, found = document.word_source(&ctx.doc, ctx.caret_places[:], ctx.caret_at)
	}
	if found && t.from == t.to {
		word = {first, last}
	}
	if !has || end > t.caret {
		return
	}
	for c in ctx.doc.source[start:t.caret] {
		if c == '\n' || c == '\r' {
			return
		}
	}
	for pair in format_pairs(ctx, t) {
		if pair.line && start >= pair.open && start < pair.open_end {
			return
		}
	}
	return word, true
}

// Sets a style for the text that is selected or for the word of the
// caret, or takes it away. See the header.
@(export)
mdcore_format_toggle :: proc "c" (handle: rawptr, format: c.int) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if format < 0 || int(format) >= len(document.Format) {
		return false
	}
	// The edit is made with working memory of this call.
	defer free_all(context.temp_allocator)
	return format_toggle(ctx, document.Format(format))
}

// `mdcore_format_toggle` for a caller that holds `source_lock`.
@(private)
format_toggle :: proc(ctx: ^Ctx, format: document.Format) -> bool {
	t := format_target(ctx) or_return
	return format_toggle_at(ctx, t, format)
}

@(private)
format_toggle_at :: proc(ctx: ^Ctx, t: Target, format: document.Format) -> bool {
	if !t.range {
		return false
	}
	word, after_text := format_word(ctx, t)
	edit, from_after, to_after := document.format_edit(ctx.doc.source, format_pairs(ctx, t), format, t.from, t.to, word, after_text) or_return
	defer delete(edit.text)
	// The marks of the edit must be marks in the text as it is then:
	// next to other marks that are text ("a**" before "__bc__"), a new
	// mark is text too. Not for the two marks with nothing between
	// them, which are text until a character is typed in them.
	if edit.start < edit.end && !document.edit_keeps_blocks(&ctx.doc, t.block, t.block, edit, depths = false) {
		return false
	}
	format_apply(ctx, t, edit, from_after, to_after)
	return true
}

// Makes the edit of a format command for a range of the source, as one
// step of Undo that selects the text of before again, and selects the
// range of after it (a caret for an empty one), with the caret at the
// end where it was. Not a command of the keys (`command`): the rules of
// a fence that was typed are not for marks that a command put in. The
// caller holds `source_lock`.
@(private)
format_apply :: proc(ctx: ^Ctx, t: Target, edit: document.Edit, from_after, to_after: int) {
	from, to := t.from, t.to
	backward := from < to && t.caret == from
	anchor := from < to ? (backward ? to : from) : -1
	anchor_after, caret_after := from_after, to_after
	if backward {
		anchor_after, caret_after = to_after, from_after
	}
	if ctx.plain_on {
		plain_apply(ctx, edit, anchor, anchor_after, caret_after)
		return
	}
	history.begin(&ctx.history, .Other, ctx.caret, anchor, ctx.caret_upstream, anchor >= 0 && ctx.selection.all)
	change_source_held(ctx, edit.text, [2]int{edit.start, edit.end}, to_after)
	history.end(&ctx.history, ctx.caret, ctx.caret_upstream)
	if from_after < to_after {
		select_to(ctx, anchor_after, caret_after)
	}
}

// Makes a heading of a level of the block of the caret, or body text.
// See the header.
@(export)
mdcore_format_heading :: proc "c" (handle: rawptr, level: c.int) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if level < 0 || level > 6 {
		return false
	}
	// The edit is made with working memory of this call.
	defer free_all(context.temp_allocator)
	t := format_target(ctx) or_return
	if t.in_empty {
		return format_type(ctx, document.heading_mark(int(level)))
	}
	block := t.block
	if !t.range {
		// A selection of the source past the text of its one block
		// (with its line break) is for that block.
		if !ctx.plain_on || !t.blocks || t.first != t.last {
			return false
		}
		block = t.first
	}
	lines := document.block_lines(&ctx.doc, block)
	defer delete(lines)
	edit, from_after, to_after := document.heading_edit(&ctx.doc, block, lines[:], int(level), t.from, t.to) or_return
	defer delete(edit.text)
	format_apply(ctx, t, edit, from_after, to_after)
	return true
}

// The mark of a command for blocks as text that is typed at the caret:
// the "#"s of a heading with no text yet, the mark of a list item, the
// fence of code. Not for a command with no mark.
format_type :: proc(ctx: ^Ctx, mark: string) -> bool {
	if mark == "" {
		return false
	}
	if ctx.plain_on {
		return plain_type_mark(ctx, mark)
	}
	// As a command of the keys: a fence that is typed gets its closing
	// fence, with the caret in its code (`typed_fence`).
	command(ctx, .Other)
	typed(ctx, mark, ctx.caret, ctx.caret)
	command_end(ctx)
	return true
}

// The blocks of a command for blocks of the page (a list, a quote): the ones that
// the selection has text of, or the block of the caret. Not for a caret
// in an empty paragraph. `from`: the offset of the start of the
// selection. For a document with a block and a caret.
format_blocks :: proc(ctx: ^Ctx, from: int) -> (first, last: int, ok: bool) {
	if a, b, active := document.selection_range(ctx.selection); active {
		// From an empty paragraph after a block, or from the end of
		// its text: no text of that block. To the start of a block:
		// no text of that block. A
		// selection of empty paragraphs only has no block.
		first = a.empty > 0 ? a.block + 1 : a.block
		// From the end of a block to a later one: no text of the
		// first block.
		if a.empty == 0 && a.block < b.block && from >= document.content_end(&ctx.doc, a.block) {
			first = a.block + 1
		}
		last = b.cell == 0 && b.byte == 0 && b.empty == 0 ? b.block - 1 : b.block
		return first, last, first <= last
	}
	if ctx.caret_at.empty > 0 {
		return
	}
	return ctx.caret_at.block, ctx.caret_at.block, true
}

// The range of the selection in the source, or the caret two times.
format_offsets :: proc(ctx: ^Ctx) -> (from, to: int) {
	if a, b, ok := selection_offsets(ctx); ok {
		return a, b
	}
	return ctx.caret, ctx.caret
}

@(export)
mdcore_format_list :: proc "c" (handle: rawptr, style: c.int, toggle: bool) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if style < 0 || style > c.int(max(document.List_Style)) {
		return false
	}
	// The edit is made with working memory of this call.
	defer free_all(context.temp_allocator)
	t := format_target(ctx) or_return
	list := document.List_Style(style)
	if t.in_empty {
		return format_type(ctx, document.list_mark(list))
	}
	if !t.blocks {
		return false
	}
	if toggle && document.list_style(document.block_at(&ctx.doc, t.first)) == list {
		list = .None
	}
	edit, from_after, to_after := document.list_edit(&ctx.doc, t.first, t.last, list, t.from, t.to) or_return
	defer delete(edit.text)
	format_apply(ctx, t, edit, from_after, to_after)
	return true
}

@(export)
mdcore_format_quote :: proc "c" (handle: rawptr) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	defer free_all(context.temp_allocator)
	t := format_target(ctx) or_return
	return format_quote(ctx, t)
}

// `mdcore_format_quote` for a caller that holds `source_lock`. With
// `on_only`, nothing for blocks that are in a quote.
@(private)
format_quote :: proc(ctx: ^Ctx, t: Target, on_only := false) -> bool {
	if t.in_empty {
		return format_type(ctx, "> ")
	}
	if !t.blocks {
		return false
	}
	on := document.block_at(&ctx.doc, t.first).quote_depth == 0
	if on_only && !on {
		return false
	}
	edit, from_after, to_after := document.quote_edit(&ctx.doc, t.first, t.last, on, t.from, t.to) or_return
	defer delete(edit.text)
	format_apply(ctx, t, edit, from_after, to_after)
	return true
}

// The styles of a block that mdcore_format_block makes: see
// `mdcore_block` of the header.
Block_Style :: enum c.int {
	None,
	Quote,
	Code,
	Plain,
	Fenced,
	Table,
}

// The style of the block of the caret, as mdcore_format_state says it;
// `formats` are the styles of the text there (`caret_formats`). The
// caller holds `source_lock`.
@(private)
block_style :: proc(ctx: ^Ctx, t: Target, formats: document.Formats) -> Block_Style {
	if t.empty || !t.blocks {
		return .None
	}
	first, last := t.first, t.last
	b := document.block_at(&ctx.doc, first)
	if first == last && b.kind == .Table {
		return .Table
	}
	if first == last && b.kind == .Code && !b.card {
		if start, end, _, fenced := document.language_range(&ctx.doc, first); fenced && end > start {
			return .Fenced
		}
		return .Plain
	}
	if .Code in formats {
		return .Code
	}
	return b.quote_depth > 0 ? .Quote : .None
}

// The styles that all of the text of the selection has, or the text at
// the caret; none where no style command is (`format_range`).
@(private)
caret_formats :: proc(ctx: ^Ctx, t: Target) -> document.Formats {
	return t.range ? document.formats_at(format_pairs(ctx, t), t.from, t.to) : {}
}

// Gives the blocks of the selection a style. See the header.
@(export)
mdcore_format_block :: proc "c" (handle: rawptr, style: c.int, language: [^]u8, length: c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if style < 0 || style > c.int(max(Block_Style)) || length < 0 {
		return false
	}
	// The edit is made with working memory of this call.
	defer free_all(context.temp_allocator)
	t := format_target(ctx) or_return
	name := length > 0 ? string(language[:length]) : ""
	switch Block_Style(style) {
	case .None:
		#partial switch block_style(ctx, t, caret_formats(ctx, t)) {
		case .Quote:
			return format_quote(ctx, t)
		case .Code:
			return format_toggle_at(ctx, t, .Code)
		case .Plain, .Fenced:
			// The one block of the selection (`block_style`).
			edit, from_after, to_after := document.uncode_edit(&ctx.doc, t.first, t.from, t.to) or_return
			defer delete(edit.text)
			format_apply(ctx, t, edit, from_after, to_after)
			return true
		}
		return false
	case .Quote:
		return format_quote(ctx, t, true)
	case .Code:
		return .Code not_in caret_formats(ctx, t) && format_toggle_at(ctx, t, .Code)
	case .Plain, .Fenced:
		if Block_Style(style) == .Plain {
			name = ""
		}
		if t.in_empty {
			// Code with no line, with the caret in it.
			return document.language_fits(name, '`') && format_type(ctx, strings.concatenate({"```", name}, context.temp_allocator))
		}
		if !t.blocks {
			return false
		}
		edit, from_after, to_after := document.code_edit(&ctx.doc, t.first, t.last, name, t.from, t.to) or_return
		defer delete(edit.text)
		format_apply(ctx, t, edit, from_after, to_after)
		return true
	case .Table:
		return insert_table(ctx, t, document.DEFAULT_TABLE_HEADINGS)
	}
	return false
}

@(private)
insert_table :: proc(ctx: ^Ctx, t: Target, headings: [2]string) -> bool {
	// The block that an empty paragraph is after; the document can
	// have none.
	block, at := t.block, t.caret
	if !t.in_empty {
		if !t.blocks {
			return false
		}
		block = t.last
		at = document.content_end(&ctx.doc, block)
	} else if ctx.plain_on {
		// An empty line of the source can have spaces: the table
		// goes after them.
		at, _ = document.line_at(ctx.doc.source, at)
	}
	edit, from_after, to_after := document.table_edit(&ctx.doc, block, at, headings) or_return
	defer delete(edit.text)
	// The text of the first cell is selected: text that is typed
	// next takes its place.
	// Undo selects the text of before again.
	format_apply(ctx, t, edit, from_after, to_after)
	return true
}

@(export)
mdcore_insert_table :: proc "c" (handle: rawptr, first: [^]u8, first_length: c.long, second: [^]u8, second_length: c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if first_length <= 0 || second_length <= 0 || first == nil || second == nil {
		return false
	}
	defer free_all(context.temp_allocator)
	t := format_target(ctx) or_return
	return insert_table(ctx, t, {string(first[:first_length]), string(second[:second_length])})
}

// The range of a link command, and the text that it shows: see
// `mdcore_link_selection` of the header.
@(export)
mdcore_link_selection :: proc "c" (handle: rawptr, expand: bool, from, to: ^c.long, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	from^, to^, length^ = -1, -1, 0
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	context.temp_allocator = ctx.temp
	hold(ctx)
	clear(&ctx.clipboard)
	t, has_target := format_target(ctx)
	if !has_target {
		return nil
	}
	if t.in_empty {
		from^, to^ = c.long(t.caret), c.long(t.caret)
		return raw_data(ctx.clipboard)
	}
	if !t.range {
		return nil
	}
	a, b := t.from, t.to
	if link, has := document.link_around(ctx.doc.source, format_pairs(ctx, t), a, b); has && expand {
		text_from, text_to: int
		a, b, text_from, text_to = document.link_bounds(ctx.doc.source, link)
		// As a reader types it: the command puts the backslashes back.
		document.link_text(&ctx.doc, t.block, text_from, text_to, true, &ctx.clipboard)
	} else {
		document.link_text(&ctx.doc, t.block, a, b, false, &ctx.clipboard)
	}
	from^, to^, length^ = c.long(a), c.long(b), c.long(len(ctx.clipboard))
	return raw_data(ctx.clipboard)
}

@(export)
mdcore_format_link :: proc "c" (handle: rawptr, text: [^]u8, text_length: c.long, target: [^]u8, target_length: c.long, from, to: c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if text_length < 0 || target_length < 0 {
		return false
	}
	defer free_all(context.temp_allocator)
	t := format_target(ctx) or_return
	label, address := string(text[:text_length]), string(target[:target_length])
	if t.in_empty {
		// The range that the host got is the caret here.
		if int(from) != t.caret || int(to) != t.caret {
			return false
		}
		link := make([dynamic]u8, context.temp_allocator)
		document.link_source(label, address, false, &link) or_return
		return format_type(ctx, string(link[:]))
	}
	// The range is of the block of the caret, as mdcore_link_selection
	// gave it: the text can be another one since then.
	if !t.range {
		return false
	}
	range_from, range_to := t.from, t.to
	block := t.block
	start, end := document.block_start(&ctx.doc, block), document.content_end(&ctx.doc, block)
	a, b := int(from), int(to)
	if a < start || b > end || a > range_from || b < range_to {
		return false
	}
	in_table := document.block_at(&ctx.doc, block).kind == .Table
	edit, after := document.link_edit(ctx.doc.source, format_pairs(ctx, t), label, address, a, b, in_table) or_return
	defer delete(edit.text)
	// Undo selects what was selected, not all of a link that the
	// range has.
	format_apply(ctx, t, edit, after, after)
	return true
}

// What mdcore_format_state says: see `mdcore_formatting` of the header.
Formatting :: struct {
	formats: c.uint,
	heading: c.int,
	list:    c.int,
	quote:   bool,
	link:    bool,
	block:   c.int,
}

// The styles of the text at the caret and the level of its heading.
// See the header.
@(export)
mdcore_format_state :: proc "c" (handle: rawptr, state: ^Formatting) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	state^ = {}
	// A look at the source, which the range is made from.
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	context.temp_allocator = ctx.temp
	hold(ctx)
	t, has_target := format_target(ctx)
	if !has_target || ctx.doc.count == 0 {
		return false
	}
	if b := document.block_at(&ctx.doc, t.block); b.kind == .Heading && !t.empty {
		state.heading = c.int(b.level)
	}
	if t.blocks {
		b := document.block_at(&ctx.doc, t.first)
		state.list = c.int(document.list_style(b))
		state.quote = b.quote_depth > 0
	}
	formats := caret_formats(ctx, t)
	state.formats = c.uint(transmute(u8)formats)
	state.block = c.int(block_style(ctx, t, formats))
	if !t.range {
		return false
	}
	_, state.link = document.link_around(ctx.doc.source, format_pairs(ctx, t), t.from, t.to)
	return true
}

// Ends a command (`command`), with the caret after all that it did, and
// after the rules for a fence that it made (`typed_fence`).
@(private)
command_end :: proc(ctx: ^Ctx) {
	// With the changes of the command done, and in its step of Undo.
	if ctx.history.depth == 1 {
		typed_fence(ctx, ctx.code_before)
	}
	history.end(&ctx.history, ctx.caret, ctx.caret_upstream)
}

// Makes the changes of a group of the history again, or takes them
// back, and puts the caret where it was then. The caller holds
// `source_lock`.
@(private)
replay :: proc(ctx: ^Ctx, steps: []history.Step, group: history.Group, back: bool) {
	ctx.replaying = true
	defer ctx.replaying = false
	h := &ctx.history
	if back {
		#reverse for step in steps {
			change_source_held(ctx, string(history.gone_of(h, step)), [2]int{step.start, step.start + len(history.came_of(h, step))}, group.caret_before)
		}
	} else {
		for step in steps {
			change_source_held(ctx, string(history.came_of(h, step)), [2]int{step.start, step.start + len(history.gone_of(h, step))}, group.caret_after)
		}
	}
	// No caret (a task that was set in Read mode), or a view with no
	// caret now: the caret stays as the change left it.
	caret := back ? group.caret_before : group.caret_after
	if ctx.plain_on {
		plain_replayed(ctx, caret, back ? group.anchor_before : -1, back ? group.upstream_before : group.upstream_after)
		return
	}
	if caret < 0 || ctx.caret < 0 || ctx.doc.count == 0 {
		return
	}
	context.temp_allocator = ctx.temp
	hold(ctx)
	ctx.select_from = nil
	// The text that was selected before the command is selected again:
	// the caret is at the end where it was.
	anchor := back ? group.anchor_before : -1
	ctx.caret = clamp(anchor >= 0 ? anchor : caret, 0, len(ctx.doc.source))
	caret_changed(ctx)
	from := ctx.caret_at
	if anchor >= 0 {
		ctx.caret = clamp(caret, 0, len(ctx.doc.source))
		caret_changed(ctx)
		ctx.select_from = anchor
	}
	// At the end of a line that wraps, where the caret was: the offset
	// is also the start of the next line.
	if upstream := back ? group.upstream_before : group.upstream_after; upstream && ctx.caret == caret {
		ctx.caret_upstream = true
		caret_placed(ctx)
	}
	ctx.selection = {anchor = from, focus = ctx.caret_at, active = true, all = anchor >= 0 && group.all_before}
	front_rows_end(ctx)
	if anchor >= 0 && group.cell_before >= 0 && ctx.caret_at.block >= 0 && ctx.caret_at.block < ctx.doc.count {
		if b := document.block_at(&ctx.doc, ctx.caret_at.block); b.kind == .Table && group.cell_before < len(b.cells) {
			ctx.selection.focus = {block = ctx.caret_at.block, cell = group.cell_before, byte = len(b.cells[group.cell_before].bytes)}
		}
	}
	ctx.display_valid = false
	reveal_update(ctx)
}

// Takes back the last change of the reader. See the header.
@(export)
mdcore_undo :: proc "c" (handle: rawptr) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	steps, group := history.undo(&ctx.history) or_return
	replay(ctx, steps, group, true)
	return true
}

// Makes the change again that the last Undo took back. See the header.
@(export)
mdcore_redo :: proc "c" (handle: rawptr) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	steps, group := history.redo(&ctx.history) or_return
	replay(ctx, steps, group, false)
	return true
}

// See the header.
@(export)
mdcore_end_undo_group :: proc "c" (handle: rawptr) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	history.seal(&ctx.history)
}

@(export)
mdcore_set_undo_gap :: proc "c" (handle: rawptr, seconds: f64) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	ctx.history.gap = seconds
}

// See the header.
@(export)
mdcore_forget_history :: proc "c" (handle: rawptr) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	history.clear(&ctx.history)
}

// See the header.
@(export)
mdcore_can_undo :: proc "c" (handle: rawptr) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	return history.can_undo(&ctx.history)
}

// See the header.
@(export)
mdcore_can_redo :: proc "c" (handle: rawptr) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	return history.can_redo(&ctx.history)
}

// After a change of the blocks of the document: gives the change to the
// layout, and to each thing of the view that is kept by the number of a
// block. The one caller of `layout.apply_change`, since the order is a
// rule: the colors of code first (the layout asks for the colors of the
// blocks that it makes again, and must not find the ones of the blocks
// that went), then the layout, then what reads the new layout or only
// the numbers. The caller holds the two locks, took the place of the
// reader before the change (`take_place`), and gives it back after
// (`layout.restore_place`).
@(private)
change_moved :: proc(ctx: ^Ctx, change: document.Change) {
	layout.code_colors_moved(&ctx.code_colors, change)
	// Before the layout of the new blocks, which asks which alerts are
	// closed.
	layout.folds_moved(&ctx.page, change)
	// The body of an alert that slides: its range of the page is another
	// one now. The slide is over, and an alert that was closing is
	// closed, when the change left its title.
	slide, slid := fold_slide_stop(ctx)
	if ctx.layout_valid {
		layout.apply_change(&ctx.page, change)
		if title := slide.title; slid && slide.closing {
			if title >= change.first + change.removed {
				fold_close(ctx, title + change.added - change.removed)
			} else if title < change.first {
				fold_close(ctx, title)
			}
		}
	}
	find_moved(ctx, change)
	layout.zooms_moved(&ctx.zooms, change)
	// The place of the reader is at the text that it was at. One in
	// the blocks that changed is at the start of them.
	if ctx.place.known {
		same: bool
		ctx.place.place.at, same = document.moved(change, ctx.place.place.at)
		if !same {
			ctx.place.place.fraction = 0
		}
	}
}

// Makes the change of an edit that is ready, in the document and in the
// layout, and moves each address that the view holds. The caller holds
// the two locks, and gives the reader the place again after it
// (`layout.restore_place`).
@(private)
commit_held :: proc(ctx: ^Ctx, pending: ^document.Pending) {
	// From the layout of the text before.
	take_place(ctx)
	// `commit` takes the edit out of `pending`.
	edit, bytes := pending.edit, pending.bytes
	find_keep(ctx, pending.edit, pending.bytes, pending.first, pending.count, whole = pending.all)
	change := document.commit(&ctx.doc, pending)
	change_moved(ctx, change)
	// Each address that the view holds has the number that its block
	// has now. One in the blocks that changed is at the start of
	// them, so a reader who is in such a block stays there.
	ctx.selection.anchor, _ = document.moved(change, ctx.selection.anchor)
	ctx.selection.focus, _ = document.moved(change, ctx.selection.focus)
	layout.pictures_sweep(&ctx.pictures, &ctx.doc, &ctx.zooms, change.removed_picture)
	free_gone(ctx)
	if change.count == 0 {
		ctx.selection, ctx.place = {}, {}
	}
	if ctx.plain_on {
		plain_changed(ctx, edit, bytes, change)
	}
}

// True for an element with marks that has an offset of the source in it
// or at one of its ends: its marks show for a caret there.
@(private)
pair_has :: proc(pair: document.Pair, at: int) -> bool {
	return (pair.close >= 0 || pair.line) && pair.open_end > pair.open && at >= pair.from && at <= pair.to
}

// True for bytes of the source that are all in one of the two marks of
// an element.
@(private)
in_mark :: proc(pair: document.Pair, from, to: int) -> bool {
	return (from >= pair.open && to <= pair.open_end) || (pair.close >= 0 && from >= pair.close && to <= pair.close_end)
}

// Makes the text of a block again with the marks of an offset as text,
// or with none, and gives it its new layout. The addresses in that
// block are of another text then. The caller holds the two locks.
@(private)
reveal_block :: proc(ctx: ^Ctx, block: int, reveal: Maybe(int)) {
	// A line that is only a list mark is a mark that is being typed when
	// the caret is in it, and a list item when it is not (`typed_mark`):
	// another shape, which can join a list or end one, and the empty lines
	// before it are other ones. The blocks around it are parsed again, as
	// for an edit, with no change of the source.
	if start, end := document.block_source(&ctx.doc, block); start < len(ctx.doc.source) {
		line := document.block_start(&ctx.doc, block)
		line_end, _ := document.line_at(ctx.doc.source, line)
		// And a block of raw HTML is other blocks as its source (one for
		// all of it) than as what it says, and a fenced block of math
		// is a formula or its code (`Block.two_shapes`).
		if document.bare_mark_line(ctx.doc.source, line, line_end) || document.block_at(&ctx.doc, block).two_shapes {
			same := strings.clone(string(ctx.doc.source[start:end]))
			defer delete(same)
			pending := document.prepare(&ctx.doc, {start, end, same}, reveal)
			defer document.discard(&pending)
			commit_held(ctx, &pending)
			// The source did not change: a caret that came here with a
			// key up or down keeps the column that it goes on in.
			goal := ctx.caret_goal
			defer ctx.caret_goal = goal
			if ctx.caret >= 0 {
				caret_changed(ctx)
				// The empty lines before the line can be none now (in a
				// list): an offset of the caret in them is no place of a
				// text. The caret is where text that is typed at its
				// address goes, as it shows.
				if offset, moves := caret_place(ctx); moves {
					ctx.caret = offset
					caret_changed(ctx)
				}
			}
			if ctx.layout_valid {
				layout.restore_place(&ctx.page, ctx.place)
				layout_changed(ctx)
			}
			return
		}
	}
	take_place(ctx)
	pairs: [dynamic]document.Pair
	find_keep(ctx, {}, 0, block, 1, shows = true)
	places, change := document.reveal_block(&ctx.doc, block, reveal, &pairs)
	if ctx.caret >= 0 && block == ctx.caret_at.block {
		// The map of the block of the caret is of the new text.
		delete(ctx.caret_places)
		delete(ctx.caret_pairs)
		ctx.caret_places, ctx.caret_pairs, ctx.caret_cover = places, pairs, document.MAP_ALL
	} else {
		delete(places)
		delete(pairs)
	}
	// The place of the reader is at the text that it was at: marks that
	// came before it in its block make its byte another one.
	change_moved(ctx, change)
	if ctx.layout_valid {
		layout.restore_place(&ctx.page, ctx.place)
		layout_changed(ctx)
	}
}

// After the caret or the selection changed: the marks of the elements
// that the caret is in show as text, and no other marks. Nothing shows
// with text selected, with no caret, and while the view does not take
// the keys. The text of a block changes with it, so the caret and the
// ends of the selection, which are offsets of the source for this, get
// their addresses again. True when the text of a block changed. The
// caller holds the two locks.
@(private)
reveal_update :: proc(ctx: ^Ctx) -> (changed: bool) {
	folds_update(ctx)
	if ctx.doc.count == 0 {
		return
	}
	from, to, selected := selection_offsets(ctx)
	// A selection that is empty again: the caret is at the offset where
	// the selection started, when that is the same place of the text.
	if start, held := ctx.select_from.?; held && !selected && ctx.caret >= 0 && start != ctx.caret {
		if start <= len(ctx.doc.source) && document.block_at_offset(&ctx.doc, start) == ctx.caret_at.block && document.map_has_offset(ctx.caret_cover, start) && document.address_for(&ctx.doc, ctx.caret_places[:], ctx.caret_at.block, start) == ctx.caret_at {
			ctx.caret = start
		}
		ctx.select_from = nil
	}
	// A selection of only bytes of marks that show (Shift and a step
	// over a "*") is a selection of text that is there only while the
	// marks show: they stay, as with nothing selected.
	hides := selected
	if selected && ctx.caret >= 0 && ctx.doc.reveal != nil {
		only_marks := true
		for at := from; at < to && only_marks; at += 1 {
			only_marks = false
			for pair in ctx.caret_pairs {
				if in_mark(pair, at, at + 1) || (pair.whole && at >= pair.from && at < pair.to) {
					only_marks = true
					break
				}
			}
		}
		hides = !only_marks
	}
	// A selection of marks that show keeps them also while the view does
	// not take the keys: with no marks it would be a selection of
	// nothing, and it is there again when the view takes the keys.
	if selected && !hides && ctx.unfocused {
		return false
	}
	want: Maybe(int)
	count := 0
	if ctx.caret >= 0 && !ctx.unfocused && !hides {
		for pair in ctx.caret_pairs {
			count += int(pair_has(pair, ctx.caret))
		}
		if count > 0 {
			want = ctx.caret
		}
	}
	shown := -1
	if old, shows := ctx.doc.reveal.?; shows {
		shown = document.block_at_offset(&ctx.doc, old)
		// The same elements as before: the text is right as it is.
		if count > 0 && shown == ctx.caret_at.block {
			same := true
			for pair in ctx.caret_pairs {
				same &&= pair_has(pair, old) == pair_has(pair, ctx.caret)
			}
			if same {
				ctx.doc.reveal = want
				return false
			}
		}
	}
	if shown < 0 && count == 0 {
		return false
	}
	// The block that has marks gets its text with none, when it is not
	// the block that gets marks now.
	forward := ctx.selection.anchor == ctx.selection.focus || document.before(ctx.selection.anchor, ctx.selection.focus)
	if shown >= 0 && (count == 0 || shown != ctx.caret_at.block) {
		reveal_block(ctx, shown, nil)
	}
	if count > 0 && ctx.doc.count > 0 {
		reveal_block(ctx, ctx.caret_at.block, want)
	}
	if ctx.doc.count == 0 {
		return true
	}
	// The addresses of the offsets, in the text that the blocks have now.
	if ctx.caret >= 0 {
		ctx.caret_at = document.address_for(&ctx.doc, ctx.caret_places[:], ctx.caret_at.block, ctx.caret)
		// With no marks in its block, the caret is at no byte in a mark
		// that it was in: at the place where text goes for its address.
		// At an end of a mark it stays: text that is typed after "**"
		// is after it when the marks do not show too.
		if count == 0 {
			inside := false
			for pair in ctx.caret_pairs {
				// With a byte of the mark before it and one after it.
				inside ||= in_mark(pair, ctx.caret - 1, ctx.caret + 1)
			}
			if offset, placed := document.place_of(&ctx.doc, ctx.caret_places[:], ctx.caret_at); placed && inside {
				ctx.caret = offset
			}
		}
		caret_placed(ctx)
	}
	if selected {
		first := from == ctx.caret && ctx.caret >= 0 ? ctx.caret_at : document.address_of(&ctx.doc, from)
		last := to == ctx.caret && ctx.caret >= 0 ? ctx.caret_at : document.address_of(&ctx.doc, to)
		// The same selection with its ends in the text that shows now:
		// one of Select All stays one.
		ctx.selection.anchor, ctx.selection.focus = forward ? first : last, forward ? last : first
	} else if ctx.selection.active && ctx.caret >= 0 {
		ctx.selection.anchor, ctx.selection.focus = ctx.caret_at, ctx.caret_at
		ctx.selection.all = false
	}
	if ctx.display_valid {
		show_selection(ctx)
	}
	return true
}

// After the document changed, or the caret got another offset: the
// address of the caret in the text, where the text of its block is in
// the source, and the records of its block, so the caret has a place.
// The caller holds `source_lock` and the lock of the state.
@(private)
caret_changed :: proc(ctx: ^Ctx) {
	if ctx.caret < 0 || ctx.doc.count == 0 {
		return
	}
	block := document.block_at_offset(&ctx.doc, ctx.caret)
	delete(ctx.caret_places)
	clear(&ctx.caret_pairs)
	ctx.caret_places, ctx.caret_cover = document.caret_map(&ctx.doc, block, ctx.caret, &ctx.caret_pairs)
	ctx.caret_at = document.address_for(&ctx.doc, ctx.caret_places[:], block, ctx.caret)
	ctx.caret_upstream, ctx.caret_goal = false, nil
	caret_placed(ctx)
}

// After the caret got its address: the records of its block, so the
// caret has a place, and the quad of the caret.
@(private)
caret_placed :: proc(ctx: ^Ctx) {
	ctx.caret_shift = 0
	// The records of its block, when the caret has no place with the
	// ones that are there: a long code block is not laid out to its end
	// for a caret in one of its first lines.
	if ctx.layout_valid {
		if _, _, _, _, placed := layout.caret_place(&ctx.page, ctx.caret_at, ctx.caret_upstream); !placed {
			if layout.lay_out_block(&ctx.page, ctx.caret_at.block) {
				layout_changed(ctx)
			}
		}
		// A caret in a code block that is wider than its card: the
		// block moves sideways for it to show, and a goal of a move up or
		// down goes with the text (`caret_move`).
		ctx.caret_shift = layout.code_reveal(&ctx.page, ctx.caret_at, ctx.caret_upstream)
		if ctx.caret_shift != 0 {
			layout_changed(ctx)
		}
	}
	// The caret is drawn with the selection; the quads of the page are
	// as they were.
	if ctx.display_valid {
		show_selection(ctx)
	}
}

// A place that a caret can have: an address with its offset in the
// source. `places` is the map of its block; `made` when it is not the
// one of the caret's block, and then it is the caller's to delete or
// to give to `set_caret`.
@(private)
Stop :: struct {
	at:     document.Address,
	offset: int,
	places: [dynamic]document.Place,
	pairs:  [dynamic]document.Pair,
	cover:  document.Map_Cover, // of `places`
	made:   bool,
}

@(private)
stop_delete :: proc(stop: Stop) {
	if stop.made {
		delete(stop.places)
		delete(stop.pairs)
	}
}

// The stop of an address, with a map that is of its block (`found.places`
// from a look at an address of the same block before, or none). False
// for an address that the source has no room for (a table cell with no
// text); `found` then still has the map, for the next look.
@(private)
stop_look :: proc(ctx: ^Ctx, at: document.Address, held: Stop) -> (found: Stop, ok: bool) {
	found = held
	// A map of the rows around another cell of a table is of no use here.
	if found.places != nil && !document.map_has_cell(found.cover, at.cell) {
		stop_delete(found)
		found = {}
	}
	if found.places == nil {
		found.places, found.cover = ctx.caret_places, ctx.caret_cover
		if ctx.caret < 0 || at.block != ctx.caret_at.block || !document.map_has_cell(ctx.caret_cover, at.cell) {
			found.places, found.cover = document.cell_map(&ctx.doc, at.block, at.cell, &found.pairs)
			found.made = true
		}
	}
	found.offset, ok = document.place_of(&ctx.doc, found.places[:], at)
	// The address that the caret gets from that offset can be another
	// one (the two ends of one thing of the source), in the same block.
	ok &&= document.block_at_offset(&ctx.doc, found.offset) == at.block
	if ok {
		found.at = document.address_for(&ctx.doc, found.places[:], at.block, found.offset)
	}
	return
}

// The stop of an address. False for an address that is none.
@(private)
stop_at :: proc(ctx: ^Ctx, at: document.Address) -> (stop: Stop, ok: bool) {
	if stop, ok = stop_look(ctx, at, {}); !ok {
		stop_delete(stop)
		return {}, false
	}
	return
}

// The stop at an address, or the first one from there in reading order
// or against it. False when the rest of the document has none. The map
// of a block is made one time for all of its addresses.
@(private)
stop_from :: proc(ctx: ^Ctx, at: document.Address, forward: bool) -> (stop: Stop, ok: bool) {
	at := at
	for {
		if stop, ok = stop_look(ctx, at, stop); ok {
			return
		}
		next, more := document.step(&ctx.doc, at, .Character, forward)
		if !more || next.block != at.block {
			stop_delete(stop)
			stop = {}
		}
		if !more {
			return {}, false
		}
		at = next
	}
}

// Puts the caret at a stop: the one writer of the caret that is not an
// edit. The selection ends at the caret, and starts at `anchor`.
@(private)
set_caret :: proc(ctx: ^Ctx, stop: Stop, upstream: bool, anchor: document.Address) {
	if stop.made {
		delete(ctx.caret_places)
		delete(ctx.caret_pairs)
		ctx.caret_places, ctx.caret_pairs, ctx.caret_cover = stop.places, stop.pairs, stop.cover
	}
	ctx.caret, ctx.caret_at = stop.offset, stop.at
	ctx.caret_upstream, ctx.caret_goal = upstream, nil
	ctx.selection = {anchor = anchor, focus = stop.at, active = true}
	front_rows_end(ctx)
	caret_placed(ctx)
}

// The place of the press of a click, and its offset of the source when
// the caret went there (-1 before that): the address of a text that
// marks change is of no use after the change.
Press :: struct {
	at:     document.Address,
	offset: int,
}

// The word or the line that a double or a triple click selected, and
// where the pointer was at the last drag after it.
Unit :: struct {
	range: [2]document.Address,
	lines: bool,
	last:  document.Address,
}

// How far the pointer goes from the point of a click, in points, before
// it is a drag that selects.
MOUSE_SLOP :: 3

// The moves of `mdcore_caret_move`, with the numbers of the header.
Move :: enum c.int {
	Left            = 0,
	Right           = 1,
	Word_Left       = 2,
	Word_Right      = 3,
	Up              = 4,
	Down            = 5,
	Line_Start      = 6,
	Line_End        = 7,
	Document_Start  = 8,
	Document_End    = 9,
	Paragraph_Start = 10,
	Paragraph_End   = 11,
}

// The moves that go on in reading order; each other one but up and down
// goes against it.
MOVES_FORWARD :: bit_set[Move]{.Right, .Word_Right, .Line_End, .Document_End, .Paragraph_End}
MOVES_VERTICAL :: bit_set[Move]{.Up, .Down}
MOVES_TO_END :: bit_set[Move]{.Line_Start, .Line_End, .Document_Start, .Document_End, .Paragraph_Start, .Paragraph_End}

// The address that a move of the caret goes to from a place, before
// the look for a stop there. False when there is none: at an end of
// the document, in the first or the last line for up and down, and for
// a caret with no place.
@(private)
move_from :: proc(ctx: ^Ctx, at: document.Address, upstream: bool, move: Move, goal: f32) -> (next: document.Address, next_upstream: bool, ok: bool) {
	switch move {
	case .Left, .Right:
		next, ok = document.step(&ctx.doc, at, .Character, move == .Right)
	case .Word_Left, .Word_Right:
		next, ok = document.step(&ctx.doc, at, .Word, move == .Word_Right)
	case .Up, .Down:
		return layout.caret_line_step(&ctx.page, at, upstream, goal, move == .Down)
	case .Line_Start, .Line_End:
		return layout.caret_line_end(&ctx.page, at, upstream, move == .Line_End)
	case .Document_Start, .Document_End:
		first, last := document.caret_ends(&ctx.doc) or_return
		next, ok = move == .Document_Start ? first : last, true
	case .Paragraph_Start, .Paragraph_End:
		// An empty paragraph is a paragraph with one place (also one of
		// a rule, which has no text).
		if document.empty_of(&ctx.doc, at) > 0 {
			return at, false, true
		}
		src := document.text_at(&ctx.doc, at)
		if src == nil {
			return
		}
		next, ok = at, true
		next.byte, next.spaces = document.paragraph_end(src.bytes[:], at.byte, move == .Paragraph_End), 0
		if move == .Paragraph_End {
			next = document.with_end_spaces(&ctx.doc, next)
		}
	}
	return
}

// Moves the caret. See the header.
@(export)
mdcore_caret_move :: proc "c" (handle: rawptr, move: Move, extend: bool) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	// The source does not change under the look at it.
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	// A change after a move of the caret is a step of its own.
	history.seal(&ctx.history)
	ctx.caret_off_edge = false
	if ctx.plain_on {
		return move >= min(Move) && move <= max(Move) && plain_move(ctx, move, extend)
	}
	went := Move.Left
	if !extend {
		ctx.select_from = nil
	} else if _, _, selected := document.selection_range(ctx.selection); !selected && ctx.caret >= 0 {
		ctx.select_from = ctx.caret
	}
	// Where the move started, for a move up or down: the caret, or the
	// end of the selection that the move started from.
	start: Move_Start
	moved := caret_move(ctx, move, extend, &went, &start)
	goal := ctx.caret_goal
	changed := reveal_update(ctx)
	// A move to an end of a line, a paragraph, or the document that made
	// marks show there: the end is after those marks (before them, for
	// a start), so the move goes on one time in the text with the marks.
	if changed && moved && went in MOVES_TO_END {
		caret_move(ctx, went, extend)
		reveal_update(ctx)
	}
	if changed && moved && went in MOVES_VERTICAL {
		line_again(ctx, went == .Down, start.offset, start.upstream, start.y, goal.? or_else 0)
		// A block that is parsed again for its marks (raw HTML) puts
		// the caret there again, with no goal.
		ctx.caret_goal = goal
	}
	return moved
}

// A move up or down finds the next line in the lines that show, and the
// move changes them: the marks of the place that the caret left go and
// the ones of its new place show. So the next line is another one in
// the lines that show after the move. The lines of a paragraph break at
// other words (with the two marks of code at the start of a line gone,
// the word that the caret went down to is at the end of the line that
// it left), and a block that shows its source at the caret has other
// lines (down into a block of HTML, the line that the caret went to is
// the second line of its source). The caret goes to the line next to
// the place that it left in the lines that show now, until that is the
// place where it is: the lines do not change any more. In the same
// block it is also past the line where it showed before the move, so it
// does not stay in that line on the screen. The caller holds the two
// locks.
@(private)
line_again :: proc(ctx: ^Ctx, down: bool, from: int, from_upstream: bool, from_y: Maybe(f64), goal: f32) {
	// A change of the marks moves a line by a line or two; more steps
	// than that are a fault, and the caret stays where it is then.
	for _ in 0 ..< 4 {
		if ctx.caret < 0 || ctx.doc.count == 0 || !ctx.layout_valid || from > len(ctx.doc.source) {
			return
		}
		left := document.address_of(&ctx.doc, from)
		if _, _, _, placed := layout.caret_y(&ctx.page, left, from_upstream); !placed {
			if layout.lay_out_block(&ctx.page, left.block) {
				layout_changed(ctx)
			}
		}
		// The place that the caret left is no line now (a drawing): the
		// line that the caret is in is next to it.
		if _, _, _, placed := layout.caret_y(&ctx.page, left, from_upstream); !placed {
			return
		}
		next, next_upstream, found := line_step(ctx, left, from_upstream, goal, down)
		if !found {
			return
		}
		if before, known := from_y.?; known && next.block == left.block {
			// Past the line where the caret showed, also when that was
			// a line lower than its text is now.
			for _ in 0 ..< 2 {
				_, y, _, _ := layout.caret_y(&ctx.page, next, next_upstream)
				if down ? y > before : y < before {
					break
				}
				next, next_upstream = line_step(ctx, next, next_upstream, goal, down) or_break
			}
		}
		stop, stopped := stop_from(ctx, next, down)
		if !stopped {
			return
		}
		if stop.offset == ctx.caret {
			stop_delete(stop)
			return
		}
		anchor := ctx.selection.active && ctx.selection.focus == ctx.caret_at ? ctx.selection.anchor : stop.at
		if ctx.selection.anchor == ctx.selection.focus {
			anchor = stop.at
		}
		set_caret(ctx, stop, next_upstream && stop.at == next, anchor)
		if !reveal_update(ctx) {
			return
		}
	}
}

// See the header.
@(export)
mdcore_paragraph_below :: proc "c" (handle: rawptr) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if ctx.caret < 0 || ctx.doc.count == 0 {
		return false
	}
	start, text, caret := document.code_below(&ctx.doc, ctx.caret_at) or_return
	defer delete(text)
	command(ctx, .Other)
	defer command_end(ctx)
	change_source_held(ctx, text, [2]int{start, start}, caret)
	return true
}

// The place one line up or down from an address that has a place on
// the page, at the x `goal` (`layout.caret_line_step`). The lines around
// it get their records, farther each time, until one of them is the
// next line or the page ends there: blocks with no text (many rules)
// can be between the address and the next line. The caller holds the
// two locks.
@(private)
line_step :: proc(ctx: ^Ctx, at: document.Address, upstream: bool, goal: f32, down: bool) -> (next: document.Address, next_upstream, found: bool) {
	// From a reach that is more than nothing: a view with no height yet
	// would look at the same lines each time.
	for reach := max(f64(ctx.height), 64);; reach *= 4 {
		_, y, _, _ := layout.caret_y(&ctx.page, at, upstream)
		if !layout.laid_out(&ctx.page, y - reach, y + reach) && layout.lay_out(&ctx.page, y - reach, y + reach, y) {
			layout_changed(ctx)
			_, y, _, _ = layout.caret_y(&ctx.page, at, upstream)
		}
		next, next_upstream, found = layout.caret_line_step(&ctx.page, at, upstream, goal, down)
		if found || (down ? y + reach >= ctx.page.origin + ctx.page.content_height : y - reach <= ctx.page.origin) {
			return
		}
	}
}

// The place that a move started from (`caret_move`): the caret, or with
// text selected and no `extend`, the end of the selection in the
// direction of the move. `y` is its line on the page, for a move up or
// down.
Move_Start :: struct {
	offset:   int,
	upstream: bool,
	y:        Maybe(f64),
}

// `mdcore_caret_move`, for a caller that holds `source_lock` and the
// lock of the state. The marks at the caret are the caller's to bring
// up to date (`reveal_update`). `went`: the move that was made.
@(private)
caret_move :: proc(ctx: ^Ctx, move: Move, extend: bool, went: ^Move = nil, start: ^Move_Start = nil) -> bool {
	if ctx.caret < 0 || ctx.doc.count == 0 || move < min(Move) || move > max(Move) {
		return false
	}
	// The caret is the end of the selection that moves. With text
	// selected and no `extend`, the move starts at the end of the
	// selection that is in its direction, and a step of one character
	// goes no farther than that.
	at, upstream := ctx.caret_at, ctx.caret_upstream
	if start != nil {
		start^ = {offset = ctx.caret, upstream = upstream}
	}
	anchor := ctx.selection.active && ctx.selection.focus == at ? ctx.selection.anchor : at
	collapse := !extend && anchor != at
	if collapse {
		first, last, _ := document.selection_range({active = true, anchor = anchor, focus = at})
		side := move in MOVES_FORWARD || move == .Down ? last : first
		if side != at {
			at, upstream = side, false
			if start != nil {
				start.offset = document.source_of(&ctx.doc, side) or_else ctx.caret
			}
		}
		if move == .Left || move == .Right {
			if stop, ok := stop_from(ctx, at, move == .Right); ok {
				set_caret(ctx, stop, upstream && stop.at == at, stop.at)
				return true
			}
		}
	}
	move := move
	goal: f32
	if move in MOVES_VERTICAL || move == .Line_Start || move == .Line_End {
		// A move by lines needs the records of the line of the caret,
		// and one up or down those of the lines around it: a line with
		// none is no line that the caret can go to, and is not the end
		// of the document.
		if !ctx.layout_valid {
			return false
		}
		x, y, _, placed := layout.caret_y(&ctx.page, at, upstream)
		if !placed {
			if layout.lay_out_block(&ctx.page, at.block) {
				layout_changed(ctx)
			}
			x, y, _, placed = layout.caret_y(&ctx.page, at, upstream)
			if !placed {
				return false
			}
		}
		goal = ctx.caret_goal.? or_else x
		if start != nil {
			start.upstream, start.y = upstream, y
		}
	}
	keep_goal := move in MOVES_VERTICAL
	next: document.Address
	next_upstream, found: bool
	if move in MOVES_VERTICAL {
		next, next_upstream, found = line_step(ctx, at, upstream, goal, move == .Down)
	} else {
		next, next_upstream, found = move_from(ctx, at, upstream, move, goal)
	}
	if !found && move in MOVES_VERTICAL {
		// No line above the first line and none below the last one: to
		// that end of the document.
		ctx.caret_off_edge = true
		move = move == .Up ? .Document_Start : .Document_End
		next, next_upstream, found = move_from(ctx, at, upstream, move, goal)
	}
	// Some addresses are no place for a caret (a table cell with no
	// text), and some are one place of the source: the caret goes to
	// the first stop on from where the move went to (back into the
	// text from its end), and a step to the left or to the right goes
	// on until the caret is at another stop. A step of a word goes on
	// by words.
	forward := move in MOVES_FORWARD
	words := move == .Word_Left || move == .Word_Right
	on_from_there := bit_set[Move]{.Right, .Word_Right, .Down, .Document_Start, .Line_Start, .Paragraph_Start}
	for found {
		stop: Stop
		placed: bool
		if words {
			stop, placed = stop_at(ctx, next)
		} else {
			stop, placed = stop_from(ctx, next, move in on_from_there)
		}
		moved := false
		if placed {
			// The side is of the address that the move went to.
			next_upstream &&= stop.at == next
			switch {
			case move in MOVES_VERTICAL:
				moved = stop.at != at || next_upstream != upstream
			case forward:
				moved = document.before(at, stop.at)
			case:
				moved = document.before(stop.at, at)
			}
		}
		if moved {
			set_caret(ctx, stop, next_upstream, extend ? anchor : stop.at)
			if keep_goal {
				// Where the text of that place is now, after a code block
				// that moved sideways for the caret.
				ctx.caret_goal = goal - ctx.caret_shift
			}
			// The move that it was: up in the first line is a move to
			// the start of the document.
			if went != nil {
				went^ = move
			}
			return true
		}
		if placed {
			stop_delete(stop)
		}
		#partial switch move {
		case .Left, .Right, .Word_Left, .Word_Right:
			next, next_upstream, found = move_from(ctx, next, false, move, goal)
		case:
			found = false
		}
	}
	if collapse {
		// The caret is at an end of the document already: the selection
		// ends all the same, at its end in the direction of the move.
		if stop, ok := stop_from(ctx, at, forward); ok {
			set_caret(ctx, stop, upstream && stop.at == at, stop.at)
			return true
		}
	}
	return false
}

// Puts the caret at the text that is nearest to a point of the page.
// See the header.
@(export)
mdcore_caret_set :: proc "c" (handle: rawptr, x, y: f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	// The source does not change under the look at it.
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	history.seal(&ctx.history)
	if ctx.plain_on {
		if !ctx.plain_valid {
			return false
		}
		offset, upstream := source.offset_at(&ctx.plain, f32(x), y)
		plain_set_caret(ctx, offset, false, upstream)
		return true
	}
	if _, in_panel := layout.panel_row_at(&ctx.page, f32(x), y); in_panel && ctx.layout_valid {
		// The panel of front matter is no text of the document.
		return false
	}
	if ctx.doc.count == 0 {
		// A document with no text yet: text goes at its start, after
		// the bytes that are no Markdown (front matter, which does not
		// show).
		ctx.caret = ctx.doc.hidden
		ctx.display_valid = false
		return true
	}
	// Not at text that has no place in the source for text to go to.
	// The caret then stays, and so does the selection at it: the click
	// (`mdcore_mouse`) put the selection at the text of the point.
	stop: Stop
	at, upstream, placed := layout.caret_hit(&ctx.page, f32(x), shown_page_y(ctx, y))
	if placed {
		stop, placed = stop_at(ctx, at)
	}
	// The press of this click: its place in the source, before the marks
	// at the caret show (`mdcore_mouse` reads it for a double click).
	if press, held := ctx.press.?; held && placed && press.at == at && press.offset < 0 {
		ctx.press = Press{at, stop.offset}
	}
	if !placed {
		if ctx.caret >= 0 {
			ctx.selection = {anchor = ctx.caret_at, focus = ctx.caret_at, active = true}
			front_rows_end(ctx)
			show_selection(ctx)
			ctx.select_from = nil
			reveal_update(ctx)
		}
		return false
	}
	caret_put(ctx, stop, at, upstream)
	return true
}

// Puts the caret at a stop that was found for an address of the page.
// The selection is empty and at the caret, which can be beside the
// address (at an end of an entity that is one thing): a drag from here
// selects from this place (`mdcore_mouse`).
@(private)
caret_put :: proc(ctx: ^Ctx, stop: Stop, at: document.Address, upstream: bool) {
	ctx.select_from = nil
	set_caret(ctx, stop, upstream && stop.at == at, stop.at)
	reveal_update(ctx)
}

// See the header.
@(export)
mdcore_caret_set_in :: proc "c" (handle: rawptr, top, bottom: f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	history.seal(&ctx.history)
	if ctx.plain_on {
		return plain_caret_in(ctx, top, bottom)
	}
	if ctx.doc.count == 0 {
		// As `mdcore_caret_set`.
		ctx.caret = ctx.doc.hidden
		ctx.display_valid = false
		return true
	}
	// The text that is nearest to a point can be a line above the range
	// (the point is on a picture or in a gap): from the top edge down to
	// the first place whose line is all in the range. Nothing changes
	// until the place is found, so each look is at the same layout.
	Found :: struct {
		stop:     Stop,
		at:       document.Address,
		upstream: bool,
		ok:       bool,
	}
	first, shown: Found
	for probe := top + 1; probe < bottom && !shown.ok; {
		// To under the line that was found, so that no line is left out,
		// also one that is less high than a fixed step. Else a small
		// step, over what takes no caret.
		next := probe + 8
		if at, upstream, placed := layout.caret_hit(&ctx.page, 0, probe); placed {
			if _, y, height, has := layout.caret_y(&ctx.page, at, upstream); has {
				next = max(next, y + f64(height) + 1)
				if stop, stops := stop_at(ctx, at); stops {
					found := Found{stop, at, upstream, true}
					switch {
					case y >= top && y + f64(height) <= bottom:
						shown = found
					case !first.ok:
						first = found
					case:
						stop_delete(stop)
					}
				}
			}
		}
		probe = next
	}
	// No such place (a range with one tall thing in it): the first text
	// that was found, which the host brings into view.
	if shown.ok && first.ok {
		stop_delete(first.stop)
	}
	found := shown.ok ? shown : first
	if !found.ok {
		return false
	}
	caret_put(ctx, found.stop, found.at, found.upstream)
	return true
}

// See the header.
@(export)
mdcore_caret_clear :: proc "c" (handle: rawptr) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	// A selection with marks that show is of those marks only (text
	// that is selected shows none): it goes with them, or its ends
	// would be at other text.
	if ctx.doc.reveal != nil {
		if _, _, selected := document.selection_range(ctx.selection); selected {
			ctx.selection = {}
			front_rows_end(ctx)
		}
	}
	ctx.caret, ctx.plain_caret = -1, -1
	plain_active(ctx)
	ctx.display_valid = false
	reveal_update(ctx)
}

// See the header.
@(export)
mdcore_caret_offset :: proc "c" (handle: rawptr) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	return c.long(ctx.plain_on ? ctx.plain_caret : ctx.caret)
}

// See the header.
@(export)
mdcore_caret_show :: proc "c" (handle: rawptr, shown: bool) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if ctx.caret_hidden == shown {
		ctx.caret_hidden = !shown
		// Only the quads of the selection and the caret: the page is
		// the same.
		if ctx.display_valid {
			show_selection(ctx)
		}
	}
}

// See the header.
@(export)
mdcore_set_focused :: proc "c" (handle: rawptr, focused: bool) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	if ctx.unfocused == focused {
		ctx.unfocused = !focused
		reveal_update(ctx)
	}
}

// See the header.
@(export)
mdcore_caret_rect :: proc "c" (handle: rawptr, x, y, height: ^f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if ctx.plain_on {
		return plain_bar(ctx, ctx.plain_caret, ctx.caret_upstream, x, y, height)
	}
	if ctx.caret < 0 || !ctx.layout_valid {
		return false
	}
	// The bar that shows: as high as the text of its line, not as the
	// line (`layout.caret_bar`).
	if ctx.doc.count == 0 {
		cx, top, h := layout.caret_bar_empty(&ctx.page)
		x^, y^, height^ = f64(cx), ctx.page.origin + f64(top), f64(h)
		return true
	}
	return bar_rect(ctx, ctx.caret_at, ctx.caret_upstream, x, y, height)
}

// The bar of a caret at an address, in the space of the page.
@(private)
bar_rect :: proc(ctx: ^Ctx, at: document.Address, upstream: bool, x, y, height: ^f64) -> bool {
	cx, cy, h := layout.caret_bar_y(&ctx.page, at, upstream) or_return
	x^, y^, height^ = f64(cx), cy, f64(h)
	return true
}

// See the header.
@(export)
mdcore_selection_rect :: proc "c" (handle: rawptr, x, y, height: ^f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if ctx.plain_on {
		from, _ := plain_selected(ctx) or_return
		return plain_bar(ctx, from, false, x, y, height)
	}
	if !ctx.layout_valid {
		return false
	}
	// Where a caret at the first selected character would be.
	from, _ := document.selection_range(ctx.selection) or_return
	return bar_rect(ctx, from, false, x, y, height)
}

// See the header.
@(export)
mdcore_selection_bounds :: proc "c" (handle: rawptr, x, y, width, height: ^f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if ctx.plain_on {
		return plain_selection_bounds(ctx, x, y, width, height)
	}
	if !ctx.layout_valid {
		return false
	}
	from, to := document.selection_range(ctx.selection) or_return
	x0, y0, h0 := layout.caret_bar_y(&ctx.page, from, false) or_return
	// An end that has no layout: the line of the start.
	x1, y1, h1, laid := layout.caret_bar_y(&ctx.page, to, true)
	if !laid {
		x1, y1, h1 = x0, y0, h0
	}
	left, right := min(x0, x1), max(x0, x1)
	// Over more lines: the width of the column, where those lines are.
	if y1 != y0 {
		left, right = ctx.page.column_x, ctx.page.column_x + ctx.page.column
	}
	top := min(y0, y1)
	x^, y^ = f64(left), top
	width^, height^ = f64(max(right - left, 1)), max(y0 + f64(h0), y1 + f64(h1)) - top
	return true
}

// The offset in the source of an end of the selection: the caret's, or
// the place of its address, or of the first one from there to the
// inside of the selection.
@(private)
selection_end :: proc(ctx: ^Ctx, at: document.Address, inward: bool) -> (offset: int, ok: bool) {
	if at == ctx.caret_at {
		return ctx.caret, true
	}
	stop := stop_from(ctx, at, inward) or_return
	defer stop_delete(stop)
	return stop.offset, true
}

// The offsets in the source of the two ends of the text that is
// selected, in the order of the source. False with no text selected.
@(private)
selection_offsets :: proc(ctx: ^Ctx) -> (from, to: int, ok: bool) {
	if ctx.caret < 0 || ctx.doc.count == 0 {
		return
	}
	first, last := document.selection_range(ctx.selection) or_return
	from = selection_end(ctx, first, true) or_return
	to = selection_end(ctx, last, false) or_return
	return from, to, from < to
}

// Puts `text` in the place of the text between two offsets of the
// source that are places of a caret, and the caret after it. False for
// a range that the document has no edit for (`document.replace_range`):
// nothing changes then.
@(private)
replace_between :: proc(ctx: ^Ctx, from, to: int, text: string) -> bool {
	// The map of the block of the caret is there already.
	// The marks that show at the caret are text: one that is selected
	// goes as text does, and is not kept for the text of its style. So
	// the edit does not know the elements of the marks that go.
	pairs := ctx.caret_pairs[:]
	hidden: [dynamic]document.Pair
	defer delete(hidden)
	if shown, shows := ctx.doc.reveal.?; shows {
		for pair in ctx.caret_pairs {
			// Only the elements with a mark that the range has a byte
			// of: for each other one the edit keeps the style right, as
			// it does with no marks in the text.
			touched := pair_has(pair, shown) && ((from < pair.open_end && to > pair.open) || (pair.close >= 0 && from < pair.close_end && to > pair.close))
			if !touched {
				append(&hidden, pair)
			}
		}
		pairs = hidden[:]
	}
	held := document.Held{ctx.caret_at.block, ctx.caret_places[:], pairs, ctx.caret_cover, true}
	clear(&ctx.gone)
	edit, caret := document.replace_range(&ctx.doc, from, to, text, held, gone = &ctx.gone) or_return
	defer delete(edit.text)
	change_source_held(ctx, edit.text, [2]int{edit.start, edit.end}, caret)
	return true
}

// Puts `text` in the place of the text that is selected. `selected`:
// there was such text; with none, the caller does what it does at a
// caret. `changed` is false for a selection that has no edit.
@(private)
replace_selection :: proc(ctx: ^Ctx, text: string) -> (selected, changed: bool) {
	from, to := selection_offsets(ctx) or_return
	return true, replace_between(ctx, from, to, text)
}

// The offset where text that is typed at the address of the caret goes,
// when the caret is at another one (an offset that is no place of a
// text).
@(private)
caret_place :: proc(ctx: ^Ctx) -> (offset: int, moves: bool) {
	if ctx.caret < 0 || ctx.doc.count == 0 {
		return
	}
	placed: bool
	offset, placed = document.place_of(&ctx.doc, ctx.caret_places[:], ctx.caret_at)
	return offset, placed && offset != ctx.caret
}

// After an edit that left the caret at an offset where no text goes
// (before the marks of a line): the caret is where text that is typed
// at its address goes.
@(private)
caret_to_place :: proc(ctx: ^Ctx) {
	if offset, moves := caret_place(ctx); moves {
		context.temp_allocator = ctx.temp
		// A reader of the caret holds the lock of the state.
		hold(ctx)
		ctx.caret = offset
		reveal_update(ctx)
	}
}

// Puts text in at the caret, or in the place of the text that is
// selected. See the header.
@(export)
mdcore_insert :: proc "c" (handle: rawptr, utf8: [^]u8, length: c.long) -> bool {
	context = base.core_context()
	return insert(cast(^Ctx)handle, utf8, length, .Typing)
}

// `mdcore_insert` for the text of an input method while the reader makes
// it. See the header.
@(export)
mdcore_insert_marked :: proc "c" (handle: rawptr, utf8: [^]u8, length: c.long) -> bool {
	context = base.core_context()
	return insert(cast(^Ctx)handle, utf8, length, .Typing, false)
}

// `mdcore_insert` for text that the reader did not type: a group of its
// own for Undo. See the header.
@(export)
mdcore_paste :: proc "c" (handle: rawptr, utf8: [^]u8, length: c.long) -> bool {
	context = base.core_context()
	return insert(cast(^Ctx)handle, utf8, length, .Other)
}

@(private)
insert :: proc(ctx: ^Ctx, utf8: [^]u8, length: c.long, kind: history.Kind, pairs := true) -> bool {
	// From the look at the caret to the end of the change: no other
	// change of the source comes between.
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if ctx.plain_on {
		return length > 0 && plain_typed(ctx, string(utf8[:length]), kind, pairs)
	}
	if ctx.caret < 0 || length <= 0 {
		return false
	}
	return insert_locked(ctx, string(utf8[:length]), kind)
}

// `insert` for a caller that holds `source_lock`.
@(private)
insert_locked :: proc(ctx: ^Ctx, text: string, kind: history.Kind) -> bool {
	command(ctx, kind)
	defer command_end(ctx)
	// Text with line breaks for a cell of a table (a paste) would end
	// the row, or the table: the breaks are the ones of a cell. Not for
	// a selection over more than the cell, which takes the text as it is.
	text := text
	given := text
	defer if raw_data(text) != raw_data(given) {
		delete(text)
	}
	if ctx.doc.count > 0 && ctx.caret_at.empty == 0 && document.block_at(&ctx.doc, ctx.caret_at.block).kind == .Table {
		from, to, selected := document.selection_range(ctx.selection)
		if !selected || (from.block == to.block && from.cell == to.cell) {
			text = document.cell_text(text)
			if text == "" {
				return false
			}
		}
	}
	if selected, changed := replace_selection(ctx, text); selected {
		return changed
	}
	// A mark that is being typed (`Shape.typed`) is a list item after a
	// space: it can join the list above it.
	space := text == " " || text == "\t"
	was_mark := space && ctx.doc.count > 0 && ctx.caret_at.empty == 0 && document.block_at(&ctx.doc, ctx.caret_at.block).typed
	typed(ctx, text, ctx.caret, ctx.caret)
	// A list that the reader starts below another one, after empty
	// lines, is a list of its own: its mark is the other one, in the same
	// step of Undo.
	if was_mark && ctx.doc.count > 0 && ctx.caret_at.empty == 0 {
		if at, mark := document.new_list_mark(&ctx.doc, ctx.caret_at.block); at >= 0 {
			change_source_held(ctx, string([]u8{mark}), [2]int{at, at + 1}, ctx.caret)
		}
	}
	return true
}

// The line break that Return puts in a cell of a table.
CELL_BREAK :: document.CELL_BREAK

// Puts "<br>" at the caret in a cell of a table. In inline code it would
// be code that shows as text: the break goes before the code at its
// start, after it at its end, and in the middle between two pieces of
// it, each with the marks of the code. A piece that would start or end
// with a backtick would join it to its marks: then the break goes after
// the code. A caret in a mark of the code is at that end of the code.
// The caller holds `source_lock`, in the command.
@(private)
cell_break :: proc(ctx: ^Ctx) {
	at := ctx.caret
	for pair in ctx.caret_pairs {
		if pair.style != .Code || pair.close < 0 || at <= pair.open || at >= pair.close_end {
			continue
		}
		// In a mark of the code (its marks show at the caret): at the
		// start or the end of the code.
		if at < pair.open_end {
			at = pair.open_end
		} else if at > pair.close {
			at = pair.close
		}
		source := ctx.doc.source
		if at != pair.open_end && at != pair.close && (source[at - 1] == '`' || source[at] == '`') {
			at = pair.close
		}
		switch at {
		case pair.open_end:
			typed(ctx, CELL_BREAK, pair.open, pair.open)
		case pair.close:
			// The caret goes on to the new line after the break.
			change_source_held(ctx, CELL_BREAK, [2]int{pair.close_end, pair.close_end}, pair.close_end + len(CELL_BREAK))
		case:
			split := strings.concatenate({string(ctx.doc.source[pair.close:pair.close_end]), CELL_BREAK, string(ctx.doc.source[pair.open:pair.open_end])})
			defer delete(split)
			typed(ctx, split, at, at)
		}
		return
	}
	typed(ctx, CELL_BREAK, at, at)
}

// See the header.
@(export)
mdcore_selection_part :: proc "c" (handle: rawptr, from, to, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	first, last: int
	selected: bool
	if ctx.plain_on {
		first, last, selected = plain_selected(ctx)
	} else {
		first, last, selected = selection_offsets(ctx)
	}
	if !selected {
		ctx.tool_range = nil
		from^, to^, length^ = -1, -1, 0
		return nil
	}
	clear(&ctx.clipboard)
	append(&ctx.clipboard, ..ctx.doc.source[first:last])
	ctx.tool_range = [2]int{first, last}
	from^, to^, length^ = c.long(first), c.long(last), c.long(len(ctx.clipboard))
	return raw_data(ctx.clipboard)
}

// See the header.
@(export)
mdcore_replace_part :: proc "c" (handle: rawptr, from, to: c.long, was: [^]u8, was_length: c.long, utf8: [^]u8, length: c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	range, held := ctx.tool_range.?
	if (ctx.plain_on ? ctx.plain_caret : ctx.caret) < 0 || !held {
		return false
	}
	// Only a part of the range that the tool got, with the text that the
	// host read there: a change of that text since then refuses it.
	if from < c.long(range[0]) || to > c.long(range[1]) || from > to || int(to) > len(ctx.doc.source) || string(ctx.doc.source[from:to]) != string(was[:max(was_length, 0)]) {
		return false
	}
	if ctx.plain_on {
		// The source as it is: the new text takes the place of the
		// part, and no mark moves.
		clear(&ctx.gone)
		// (No edit for nothing in the place of nothing.)
		plain_replace(ctx, int(from), int(to), length > 0 ? string(utf8[:length]) : "", .Other) or_return
		ctx.tool_range = [2]int{range[0], range[1] + int(max(length, 0)) - int(to - from)}
		return true
	}
	// The part is the selection, as for a paste over a selection: the
	// edit reads the marks of the block of the caret. A refused edit
	// gives the reader's selection back.
	caret, anchor := ctx.caret, ctx.caret
	if first, last, selected := selection_offsets(ctx); selected {
		anchor = caret == first ? last : first
	}
	select_to(ctx, int(from), int(to))
	command(ctx, .Other)
	defer command_end(ctx)
	text := length > 0 ? string(utf8[:length]) : ""
	// The source that the tool's offsets are right for after the edit:
	// the source with only this part changed. In memory of this call: the
	// edit frees the working memory of the core.
	source := string(ctx.doc.source)
	expected := strings.concatenate({source[:from], text, source[to:]})
	defer delete(expected)
	if !replace_between(ctx, int(from), int(to), text) {
		select_to(ctx, anchor, caret)
		ctx.tool_range = range
		return false
	}
	// The range stays only when the edit made just that change: one that
	// also moved or took away marks (the core keeps a style's marks right)
	// moved the source under the offsets that the tool has.
	if string(ctx.doc.source) == expected {
		ctx.tool_range = [2]int{range[0], range[1] + len(text) - int(to - from)}
	}
	return true
}

// Return at the caret. See the header.
@(export)
mdcore_insert_break :: proc "c" (handle: rawptr) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if ctx.plain_on {
		plain_break(ctx)
		return
	}
	if ctx.caret < 0 {
		return
	}
	// Return in a cell of a table: a line break in the cell. A row of a
	// table is one line of the source, so the break is "<br>", which the
	// cell shows as a new line. It takes the place of text that is
	// selected in the cell.
	if ctx.doc.count > 0 && ctx.caret_at.empty == 0 && document.block_at(&ctx.doc, ctx.caret_at.block).kind == .Table {
		command(ctx, .Other)
		defer command_end(ctx)
		// Text selected in one cell goes first, and the break comes at
		// its place as at a caret (not in inline code). Each other
		// selection is as for typed text.
		if from, to, selected := document.selection_range(ctx.selection); selected {
			if from.block != to.block || from.cell != to.cell {
				replace_selection(ctx, CELL_BREAK)
				return
			}
			if _, changed := replace_selection(ctx, ""); !changed {
				return
			}
		}
		cell_break(ctx)
		return
	}
	command(ctx, .Other)
	defer command_end(ctx)
	// The text that is selected goes first: the line break is at the
	// place where it was. Nothing for a selection that has no edit.
	if selected, changed := replace_selection(ctx, ""); selected && !changed {
		return
	}
	if ctx.doc.count == 0 {
		// A document with no block: a line break, as each other text
		// that is typed there.
		change_source_held(ctx, document.line_ending(ctx.doc.source), [2]int{ctx.caret, ctx.caret})
		return
	}
	// The text is memory of its own: a frame uses the working memory of
	// the view at the same time.
	if start, end, text, caret, ok := document.line_break(&ctx.doc, ctx.caret_places[:], ctx.caret_at); ok {
		defer delete(text)
		change_source_held(ctx, text, [2]int{start, end}, caret)
		// The caret can be before the marks of its new line (the mark
		// of a quote): text that is typed goes where its address is.
		// Not in a document that has no block now (the item with no
		// text was all of it): the caret has no address there.
		caret_to_place(ctx)
	}
}

// Takes out the character before the caret. True when the source
// changed. The caller holds `source_lock`.
@(private)
delete_back :: proc(ctx: ^Ctx) -> bool {
	// An empty paragraph or a list item with no text goes, and the
	// caret is at the end of what is before it.
	if start, end, caret, ok := document.delete_back(&ctx.doc, ctx.caret_places[:], ctx.caret_at); ok {
		clear(&ctx.gone)
		append(&ctx.gone, ..ctx.doc.source[start:end])
		change_source_held(ctx, "", [2]int{start, end}, caret)
		// Code that went can leave the caret in a line where no text
		// goes (one empty line between two blocks): it is where text
		// that is typed at its address goes.
		caret_to_place(ctx)
		return true
	}
	// The character before the caret, with the marks of a style that
	// has no other text. After spaces at the end of a text, one of them.
	// At the start of a block, its text goes on in the block before it.
	return delete_to(ctx, .Left)
}

// Takes out the text from the caret to where a move of the caret goes.
// True when the source changed. The caller holds `source_lock`.
@(private)
delete_to :: proc(ctx: ^Ctx, move: Move) -> bool {
	start, was := ctx.caret, ctx.caret_at
	moved: bool
	{
		// The marks stay as they are for the selection of a moment that
		// the move makes: the text that goes is what shows now.
		context.temp_allocator = ctx.temp
		hold(ctx)
		moved = caret_move(ctx, move, true)
	}
	if !moved {
		return false
	}
	from, to := min(start, ctx.caret), max(start, ctx.caret)
	// One character of a text goes with the bytes that the source has
	// for it, and no more: between two pieces of a mark that shows
	// over two lines are a line break and the mark of a quote, which
	// are no part of the character on either side.
	if now := ctx.caret_at; (move == .Left || move == .Right) && was.block == now.block && was.cell == now.cell && was.empty == 0 && now.empty == 0 && was.spaces == 0 && now.spaces == 0 {
		earlier, later := move == .Left ? now : was, move == .Left ? was : now
		// All of the character: a letter with a mark of its own is some
		// code points, and one step. A thing that the source has in
		// another form (an entity) is one piece, which goes as a whole.
		first, last, found := document.char_source(&ctx.doc, ctx.caret_places[:], later, earlier.byte, later.byte)
		if !found {
			first, last, found = document.char_before(&ctx.doc, ctx.caret_places[:], later)
			found &&= later.byte - earlier.byte <= 4
		}
		if found && first >= from && last <= to && first < last {
			from, to = first, last
		}
	}
	if ctx.caret != start && replace_between(ctx, from, to, "") {
		return true
	}
	// No edit for that text: the caret is where it was, with nothing
	// selected.
	context.temp_allocator = ctx.temp
	hold(ctx)
	ctx.caret = start
	caret_changed(ctx)
	ctx.selection = {anchor = ctx.caret_at, focus = ctx.caret_at, active = true}
	front_rows_end(ctx)
	show_selection(ctx)
	reveal_update(ctx)
	return false
}

// Takes out the text that is selected, or the text from the caret to
// where a move goes. See the header.
@(export)
mdcore_delete :: proc "c" (handle: rawptr, move: Move) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	// The bytes of the delete before are of that delete only.
	clear(&ctx.gone)
	if ctx.plain_on {
		return move >= min(Move) && move <= max(Move) && plain_delete(ctx, move)
	}
	if ctx.caret < 0 || ctx.doc.count == 0 || move < min(Move) || move > max(Move) {
		return false
	}
	if _, _, selected := document.selection_range(ctx.selection); !selected && front_rows_selected(ctx) {
		// Rows of the panel of front matter are selected, and no text:
		// a delete (Backspace, Cut) takes nothing out at the caret, which
		// does not show. No key changes rows yet.
		return false
	}
	command(ctx, move == .Left ? .Back : move == .Right ? .Forward : .Other)
	defer command_end(ctx)
	if changed, handled := table_delete(ctx, move); handled {
		return changed
	}
	if selected, changed := replace_selection(ctx, ""); selected {
		return changed
	}
	move := move
	at := ctx.caret_at
	// In an empty paragraph (also one of a rule, which has no text), and
	// at an end of a text, a word or the rest of a paragraph is the line
	// break only: the text beside it stays.
	if document.empty_of(&ctx.doc, at) > 0 {
		#partial switch move {
		case .Word_Left, .Paragraph_Start:
			move = .Left
		case .Word_Right, .Paragraph_End:
			move = .Right
		}
	} else if text := document.text_at(&ctx.doc, at); text != nil {
		#partial switch move {
		case .Word_Left:
			move = at.byte <= 0 ? .Left : move
		case .Word_Right:
			move = at.byte >= len(text.bytes) ? .Right : move
		case .Paragraph_End:
			move = document.paragraph_end(text.bytes[:], at.byte, true) == at.byte ? .Right : move
		case .Paragraph_Start:
			move = document.paragraph_end(text.bytes[:], at.byte, false) == at.byte ? .Left : move
		}
	}
	if move == .Left {
		return delete_back(ctx)
	}
	return delete_to(ctx, move)
}

// A delete in a table, in steps, so that no row goes at once:
// Backspace at the start of a cell with no text selects its row (as
// cells), a delete over selected cells takes their text out, and one
// over whole rows with no text takes the rows out. A delete that would
// go out of a cell with no selection does nothing (it would join two
// cells or two rows). `handled` is false for each other delete, which
// goes on as in text. The caller holds `source_lock`, in the command.
@(private)
table_delete :: proc(ctx: ^Ctx, move: Move) -> (changed, handled: bool) {
	if block, cells, ok := document.copied_cells(&ctx.doc, ctx.selection); ok {
		b := document.block_at(&ctx.doc, block)
		if !document.cells_empty(&ctx.doc, block, cells) {
			start, end, text, found := document.cells_clear_edit(&ctx.doc, block, cells)
			if !found {
				return false, true
			}
			defer delete(text)
			clear(&ctx.gone)
			document.cells_source(&ctx.doc, block, cells, &ctx.gone)
			change_source_held(ctx, text, [2]int{start, end}, start)
			// The cells stay selected: the next delete takes their rows.
			select_cells(ctx, block, cells)
			return true, true
		}
		if cells.columns != {0, b.columns - 1} {
			return false, true
		}
		return delete_rows(ctx, block, cells), true
	}
	if _, _, selected := selection_offsets(ctx); selected {
		return
	}
	at := ctx.caret_at
	if at.empty > 0 || at.block < 0 || at.block >= ctx.doc.count {
		return
	}
	b := document.block_at(&ctx.doc, at.block)
	if !document.markdown_table(b) || b.columns <= 0 || at.cell >= len(b.cells) {
		return
	}
	text := len(b.cells[at.cell].bytes)
	backward := move == .Left || move == .Word_Left || move == .Line_Start || move == .Paragraph_Start
	switch {
	case move == .Left && text == 0:
		row := at.cell / b.columns
		cells := document.Cells{{row, row}, {0, b.columns - 1}}
		// One column: the box of one cell is the caret in it; the row
		// goes at once.
		if b.columns == 1 {
			return delete_rows(ctx, at.block, cells), true
		}
		select_cells(ctx, at.block, cells)
		return false, true
	case backward && at.byte <= 0, !backward && at.byte >= text:
		return false, true
	}
	return
}

// Selects cells of a table: from the first one of the rectangle to the
// end of its last one. The caret is at the end of the last one, or of
// the cell before it in its row that the source has, for a row with
// fewer cells in its line than the table has columns: the selection
// keeps all of the rectangle. With `backward`, the selection is from
// the end of the last cell back to the start of the first one, where the
// caret is then, as after a drag up the table.
@(private)
select_cells :: proc(ctx: ^Ctx, block: int, cells: document.Cells, backward := false) {
	// A rectangle that the table no longer has (an edit changed it).
	if block < 0 || block >= ctx.doc.count {
		return
	}
	b := document.block_at(&ctx.doc, block)
	if b.kind != .Table || cells.rows[1] * b.columns + cells.columns[1] >= len(b.cells) {
		return
	}
	first := document.Address{block = block, cell = cells.rows[0] * b.columns + cells.columns[0]}
	row_start := cells.rows[1] * b.columns
	last_cell := row_start + cells.columns[1]
	last := document.Address{block = block, cell = last_cell, byte = len(b.cells[last_cell].bytes)}
	context.temp_allocator = ctx.temp
	hold(ctx)
	if backward {
		if stop, ok := stop_at(ctx, first); ok {
			ctx.select_from = nil
			set_caret(ctx, stop, false, last)
			reveal_update(ctx)
			select_cells_corner(ctx, &ctx.selection.anchor, last_cell)
			return
		}
	}
	for cell := last_cell; cell >= row_start; cell -= 1 {
		if stop, ok := stop_at(ctx, {block = block, cell = cell, byte = len(b.cells[cell].bytes)}); ok {
			ctx.select_from = nil
			set_caret(ctx, stop, false, first)
			ctx.selection.focus = last
			reveal_update(ctx)
			select_cells_corner(ctx, &ctx.selection.focus, last_cell)
			return
		}
	}
}

// The end of the last cell of selected cells, after `reveal_update`: it
// makes the ends of a selection again from their offsets, and a cell
// that the line of its row does not have has no offset of its own, so
// the rectangle lost its last column. The box of the selection is the
// one of the rectangle then, also when no marks changed. The table is
// the block of the caret: the update can give the blocks before it
// other numbers (the source of HTML that shows as blocks again).
@(private)
select_cells_corner :: proc(ctx: ^Ctx, end: ^document.Address, cell: int) {
	block := ctx.caret_at.block
	if block >= 0 && block < ctx.doc.count {
		if b := document.block_at(&ctx.doc, block); b.kind == .Table && cell < len(b.cells) {
			end^ = {block = block, cell = cell, byte = len(b.cells[cell].bytes)}
		}
	}
	if ctx.display_valid {
		show_selection(ctx)
	}
}

// Takes rows of a table out (`document.rows_delete_edit`), with their
// copy as the text that went. The caret goes to the start of the row
// where they were, or to a place where the table was. The caller holds
// `source_lock`, in the command.
@(private)
delete_rows :: proc(ctx: ^Ctx, block: int, cells: document.Cells) -> bool {
	start, end, text, row, ok := document.rows_delete_edit(&ctx.doc, block, cells.rows)
	if !ok {
		return false
	}
	defer delete(text)
	clear(&ctx.gone)
	document.cells_source(&ctx.doc, block, cells, &ctx.gone)
	columns := document.block_at(&ctx.doc, block).columns
	change_source_held(ctx, text, [2]int{start, end}, start)
	if row < 0 {
		caret_to_place(ctx)
		return true
	}
	caret_to_cell(ctx, block, row * columns)
	return true
}

// Puts the caret at the start of a cell of a table. The caller holds
// `source_lock`.
@(private)
caret_to_cell :: proc(ctx: ^Ctx, block, cell: int) {
	context.temp_allocator = ctx.temp
	hold(ctx)
	if stop, placed := stop_at(ctx, {block = block, cell = cell}); placed {
		caret_put(ctx, stop, stop.at, false)
	}
}

// See the header.
@(export)
mdcore_deleted_text :: proc "c" (handle: rawptr, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	// A delete writes the bytes with this lock.
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	length^ = c.long(len(ctx.gone))
	return raw_data(ctx.gone)
}

// Takes out the lines of the source that the caret or the selection is
// in. See the header.
@(export)
mdcore_delete_lines :: proc "c" (handle: rawptr) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if ctx.plain_on {
		return plain_delete_lines(ctx)
	}
	if ctx.caret < 0 || ctx.doc.count == 0 {
		return false
	}
	from, to, selected := selection_offsets(ctx)
	if !selected {
		from, to = ctx.caret, ctx.caret
	}
	edit, caret := document.remove_lines(&ctx.doc, from, to) or_return
	defer delete(edit.text)
	command(ctx, .Other)
	defer command_end(ctx)
	change_source_held(ctx, edit.text, [2]int{edit.start, edit.end}, caret)
	caret_to_place(ctx)
	return true
}

// Changes the places of the two characters around the caret. See the
// header.
@(export)
mdcore_transpose :: proc "c" (handle: rawptr) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if ctx.caret < 0 || ctx.doc.count == 0 {
		return false
	}
	if _, _, selected := document.selection_range(ctx.selection); selected {
		return false
	}
	edit, caret := document.transpose(&ctx.doc, ctx.caret_places[:], ctx.caret_at) or_return
	defer delete(edit.text)
	command(ctx, .Other)
	defer command_end(ctx)
	change_source_held(ctx, edit.text, [2]int{edit.start, edit.end}, caret)
	return true
}

// Tab (`outdent` false) or Shift-Tab of Edit Mode for the caret or the
// selection (`document.tab_edit`), as one
// step of the history, with the selection kept at its text. See the
// header.
@(export)
mdcore_indent :: proc "c" (handle: rawptr, outdent: bool) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	// The edit is made with working memory of this call.
	defer free_all(context.temp_allocator)
	t := format_target(ctx) or_return
	if ctx.plain_on {
		return plain_indent(ctx, t, outdent)
	}
	// Not for a caret in an empty paragraph (also one after a code
	// block, whose offset is the block's): a tab there would make the
	// text typed after it code.
	if ctx.doc.count == 0 || (t.from == t.to && t.empty && !outdent) {
		return false
	}
	edit, from_after, to_after, character := document.tab_edit(&ctx.doc, t.from, t.to, outdent, context.temp_allocator) or_return
	if character {
		// A tab character, as a typed one: in a code block with no line
		// yet, it goes in a new line of the code. A step of Undo of its
		// own, as each command of the key.
		return insert_locked(ctx, "\t", .Other)
	}
	format_apply(ctx, t, edit, from_after, to_after)
	return true
}

// The source of the document as it is now. See the header.
@(export)
mdcore_source :: proc "c" (handle: rawptr, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	clear(&ctx.source_out)
	append(&ctx.source_out, ..ctx.doc.source)
	length^ = c.long(len(ctx.source_out))
	return raw_data(ctx.source_out)
}

Host_Heading :: struct {
	level, line:            c.long,
	title_start, title_end: c.long, // a range of the texts (`mdcore_outline`)
}

// The headings of the document, for an outline. See the header.
@(export)
mdcore_outline :: proc "c" (handle: rawptr, count: ^c.long, titles: ^[^]u8) -> [^]Host_Heading {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	headings := make([dynamic]document.Heading, context.temp_allocator)
	clear(&ctx.outline_titles)
	document.outline(&ctx.doc, &ctx.outline_titles, &headings)
	clear(&ctx.outline)
	for h in headings {
		append(&ctx.outline, Host_Heading{c.long(h.level), c.long(h.line), c.long(h.title[0]), c.long(h.title[1])})
	}
	count^ = c.long(len(ctx.outline))
	titles^ = raw_data(ctx.outline_titles)
	return raw_data(ctx.outline)
}

// See the header.
@(export)
mdcore_select_none :: proc "c" (handle: rawptr) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	// An edit reads the selection with this lock.
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	ctx.selection = {}
	if ctx.plain_on && ctx.plain_caret >= 0 {
		plain_set_caret(ctx, ctx.plain_caret, false, ctx.caret_upstream)
		return
	}
	front_rows_end(ctx)
	show_selection(ctx)
	reveal_update(ctx)
}

// See the header.
@(export)
mdcore_set_page_width :: proc "c" (handle: rawptr, width: f64) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	ctx.page_width = f32(max(width, 0))
}

// Sets the view size in points and the backing scale. Starts a new
// layout when the document, the style, or the width changed.
@(export)
mdcore_resize :: proc "c" (handle: rawptr, width, height, scale: f64) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	// Not in the middle of a frame, which has the old size.
	sync.lock(&ctx.draw_lock)
	defer sync.unlock(&ctx.draw_lock)
	// A drawable that waits for a frame has the old size.
	drop_kept_drawable(ctx)
	hold(ctx)
	if f32(scale) != ctx.cache.scale {
		// Every glyph bitmap has the old size.
		text.cache_set_scale(&ctx.cache, f32(scale))
		ctx.display_valid = false
	}
	ctx.width = f32(width)
	page_width := layout.page_width(ctx.width, ctx.page_width)
	if ctx.plain_on {
		plain_resize(ctx, page_width, f32(height))
	} else if !ctx.layout_valid || page_width != ctx.layout_width {
		take_place(ctx)
		ctx.layout_width = page_width
		page_begin(ctx, f32(height))
	} else {
		figures_refit(ctx, figure_view(f32(height), ctx.top_inset))
	}
	ctx.height, ctx.scale = f32(height), f32(scale)
	keep_window(ctx)
	renderer.resize(&ctx.gpu, ctx.width, ctx.height, ctx.scale, page_width)
	// No layout here: the next frame lays out what it shows, where the
	// host draws it (a place can be at another height in a new layout).
}

// Starts the layout of the page at the width of the view, with the text
// that the reader was at (`Ctx.place`) at the height it had.
@(private)
page_begin :: proc(ctx: ^Ctx, height: f32) {
	// Each call that asks the page for a thing finds none while the
	// source shows, because the page has no layout then.
	assert(!ctx.plain_on)
	ctx.page.view_height = figure_view(height, ctx.top_inset)
	layout.begin(&ctx.page, &ctx.doc, ctx.style, ctx.layout_width)
	layout.restore_place(&ctx.page, ctx.place)
	ctx.layout_valid = true
	layout_changed(ctx)
}

@(export)
mdcore_glyph_cache_empties :: proc "c" (handle: rawptr) -> c.long {
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.lock)
	defer sync.unlock(&ctx.lock)
	return c.long(ctx.cache.empties)
}

@(export)
mdcore_layout_revision :: proc "c" (handle: rawptr) -> c.long {
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.lock)
	defer sync.unlock(&ctx.lock)
	return c.long(ctx.revision)
}

// See the header.
@(export)
mdcore_layout_end :: proc "c" (handle: rawptr) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if ctx.plain_on {
		plain_layout_end(ctx)
		return
	}
	if !ctx.layout_valid {
		return
	}
	if layout.lay_out_end(&ctx.page, LAID_AT_END * f64(ctx.height), ctx.scroll) {
		layout_changed(ctx)
	}
}

// See the header.
@(export)
mdcore_paper_lay_out :: proc "c" (handle: rawptr) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return false
	}
	if layout.lay_out_all(&ctx.page) {
		layout_changed(ctx)
	}
	return !layout.pictures_waiting(&ctx.pictures)
}

// See the header.
@(export)
mdcore_paper_pages :: proc "c" (handle: rawptr) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	delete(ctx.paper_pages)
	ctx.paper_pages = nil
	if !ctx.layout_valid {
		return 0
	}
	ctx.paper_pages = layout.paper_pages(&ctx.page)
	return c.long(len(ctx.paper_pages))
}

// See the header.
@(export)
mdcore_paper_page :: proc "c" (handle: rawptr, page: c.long, top, height: ^f64) -> bool {
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.lock)
	defer sync.unlock(&ctx.lock)
	if page < 0 || int(page) >= len(ctx.paper_pages) {
		return false
	}
	p := ctx.paper_pages[page]
	top^, height^ = p.top, p.bottom - p.top
	return true
}

// The steps that draw a page of paper (`layout.paper_page_ops`), and its
// height. Under `hold`: memory of the call.
@(private)
paper_ops :: proc(ctx: ^Ctx, page: c.long) -> (ops: []layout.Paper_Op, height: f32, ok: bool) {
	if !ctx.layout_valid || page < 0 || int(page) >= len(ctx.paper_pages) {
		return
	}
	p := ctx.paper_pages[page]
	list := make([dynamic]layout.Paper_Op, context.temp_allocator)
	layout.paper_page_ops(&ctx.page, p.top, p.bottom, &list)
	return list[:], f32(p.bottom - p.top), true
}

// See the header.
@(export)
mdcore_paper_draw :: proc "c" (handle: rawptr, page: c.long, cg_context: rawptr) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if ops, height, ok := paper_ops(ctx, page); ok && cg_context != nil {
		last, room := int(page) == len(ctx.paper_pages) - 1, max(f32(ctx.page.style.zoom), 1)
		renderer.paper_draw(ops, cg_context, height, above = page == 0 ? room : 0, below = last ? room : 0)
	}
}

@(export)
mdcore_paper_draw_wide :: proc "c" (handle: rawptr, id: c.long, top, bottom: f64, cg_context: rawptr) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid || !ctx.page.style.paper_scrolls || cg_context == nil || bottom <= top {
		return false
	}
	ops := make([dynamic]layout.Paper_Op, context.temp_allocator)
	left := layout.paper_wide_ops(&ctx.page, code_key(id), f32(top), f32(bottom), &ops) or_return
	renderer.paper_draw(ops[:], cg_context, f32(bottom - top), left)
	return true
}

// A picture of a page of paper for the host (`mdcore_paper_image`).
Host_Paper_Image :: struct {
	address:          [^]u8,
	length:           c.long,
	x, y, w, h, radius: f64,
}

// The steps of one kind of a page of paper, for the host.
@(private = "file")
paper_ops_of :: proc(ctx: ^Ctx, page: c.long, $T: typeid) -> []T {
	ops, _, ok := paper_ops(ctx, page)
	if !ok {
		return nil
	}
	out := make([dynamic]T, context.temp_allocator)
	for op in ops {
		if item, is := op.(T); is {
			append(&out, item)
		}
	}
	return out[:]
}

// See the header.
@(export)
mdcore_paper_images :: proc "c" (handle: rawptr, page: c.long, out: [^]Host_Paper_Image, capacity: c.long) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	images := paper_ops_of(ctx, page, layout.Paper_Image)
	for image, n in images[:min(len(images), int(capacity))] {
		out[n] = {raw_data(image.address), c.long(len(image.address)), f64(image.x), f64(image.y), f64(image.w), f64(image.h), f64(image.radius)}
	}
	return c.long(len(images))
}

// A link of a page of paper for the host (`mdcore_paper_link`).
Host_Paper_Link :: struct {
	target:     [^]u8,
	length:     c.long,
	x, y, w, h: f64,
}

// See the header.
@(export)
mdcore_paper_links :: proc "c" (handle: rawptr, page: c.long, out: [^]Host_Paper_Link, capacity: c.long) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	links := paper_ops_of(ctx, page, layout.Paper_Link)
	for link, n in links[:min(len(links), int(capacity))] {
		target := ctx.doc.links[link.link].address
		out[n] = {raw_data(target), c.long(len(target)), f64(link.x), f64(link.y), f64(link.w), f64(link.h)}
	}
	return c.long(len(links))
}

// See the header.
@(export)
mdcore_page_area :: proc "c" (handle: rawptr, top, height: ^f64) -> c.long {
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.lock)
	defer sync.unlock(&ctx.lock)
	if ctx.plain_on {
		top^, height^ = plain_area(ctx)
	} else {
		top^, height^ = ctx.page.origin, ctx.page.content_height
	}
	return c.long(ctx.revision)
}

// See the header.
@(export)
mdcore_wait_for_drawable :: proc "c" (handle: rawptr) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	// Not with the state held: the other calls go on while this waits.
	// The layer and its size change only under `draw_lock`.
	sync.lock(&ctx.draw_lock)
	defer sync.unlock(&ctx.draw_lock)
	if ctx.drawable == nil {
		ctx.drawable = renderer.drawable_wait(&ctx.gpu)
	}
	// No size: the frame draws nothing and waits for nothing.
	return ctx.drawable != nil || !renderer.has_size(&ctx.gpu)
}

// See the header.
@(export)
mdcore_release_drawables :: proc "c" (handle: rawptr) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	// After the frame in progress, which can hold one.
	sync.lock(&ctx.draw_lock)
	defer sync.unlock(&ctx.draw_lock)
	drop_kept_drawable(ctx)
	renderer.release_drawables(&ctx.gpu)
}

// Gives back the drawable that `mdcore_wait_for_drawable` kept. Under
// `draw_lock`.
@(private)
drop_kept_drawable :: proc(ctx: ^Ctx) {
	renderer.drawable_drop(ctx.drawable)
	ctx.drawable = nil
}

@(export)
mdcore_draw :: proc "c" (handle: rawptr, scroll_y: f64) {
	context = base.core_context()
	draw(handle, scroll_y, scroll_y, false)
}

@(export)
mdcore_draw_toward :: proc "c" (handle: rawptr, scroll_y, target_y: f64) {
	context = base.core_context()
	draw(handle, scroll_y, target_y, false)
}

@(export)
mdcore_draw_with_window :: proc "c" (handle: rawptr, scroll_y: f64) {
	context = base.core_context()
	draw(handle, scroll_y, scroll_y, true)
}

// The view is at a scroll position: lays out what it shows there, and
// takes the reader's place from it. `anchor_y`: the height of the page
// whose text stays where it is when a part is laid out for it.
@(private)
scroll_to :: proc(ctx: ^Ctx, scroll_y, anchor_y: f64) {
	ctx.scroll = scroll_y
	keep_window(ctx)
	height := f64(ctx.height)
	if ctx.plain_on {
		if !source.laid_out(&ctx.plain, ctx.scroll - NEEDED_ABOVE * height, ctx.scroll + NEEDED_BELOW * height) &&
		   source.lay_out(&ctx.plain, ctx.scroll - LAID_ABOVE * height, ctx.scroll + LAID_BELOW * height, anchor_y) {
			layout_changed(ctx)
		}
		return
	}
	if !layout.laid_out(&ctx.page, ctx.scroll - NEEDED_ABOVE * height, ctx.scroll + NEEDED_BELOW * height) &&
	   layout.lay_out(&ctx.page, ctx.scroll - LAID_ABOVE * height, ctx.scroll + LAID_BELOW * height, anchor_y) {
		layout_changed(ctx)
	}
}

// Takes the reader's place from the layout that is there, when the host
// scrolled since it was taken. Each call that ends or changes the layout
// calls this first.
@(private)
take_place :: proc(ctx: ^Ctx) {
	if !(ctx.plain_on ? ctx.plain_valid : ctx.layout_valid) || !sync.atomic_load(&ctx.place_stale) {
		return
	}
	sync.atomic_store(&ctx.place_stale, false)
	if ctx.plain_on {
		plain_take_place(ctx)
		return
	}
	// Only the line of the place needs its records: the first line of
	// text at or below the height. That can be some way down (below a
	// rule, below blank lines of a code block), so the range grows until
	// it has one, or until the end of the page.
	at := view_y(ctx)
	for reach := f64(1);; reach *= 8 {
		if layout.lay_out(&ctx.page, at, at + reach, at) {
			layout_changed(ctx)
		}
		ctx.place = layout.take_place(&ctx.page, at)
		bottom := ctx.page.origin + ctx.page.content_height
		if ctx.place.known || at <= ctx.page.origin + 0.5 || at + reach >= bottom {
			break
		}
	}
}

// The height of the page that the reader's view shows first, below the
// strip that the host covers, from the scroll position that the host
// said last.
@(private)
view_y :: proc(ctx: ^Ctx) -> f64 {
	return transmute(f64)sync.atomic_load(&ctx.host_scroll) + ctx.top_inset
}

// See the header. No wait for the state of the view: the host calls this
// for each step of a scroll.
@(export)
mdcore_note_scroll :: proc "c" (handle: rawptr, scroll_y: f64) {
	ctx := cast(^Ctx)handle
	bits := transmute(u64)scroll_y
	if sync.atomic_exchange(&ctx.host_scroll, bits) != bits {
		sync.atomic_store(&ctx.place_stale, true)
	}
}

// What a frame of the page does before it is drawn: the layout of what
// the view shows, and the quads of it.
@(private)
page_frame :: proc(ctx: ^Ctx, scroll_y, anchor_y: f64) {
	// Before the layout of the frame: the last frame of a slide of
	// an alert that closes makes its blocks again.
	if s, slides := ctx.fold_slide.?; slides && fold_time(s) >= 1 {
		take_place(ctx)
		fold_slide_end(ctx)
	}
	scroll_to(ctx, scroll_y, anchor_y)
	// The chevron of an alert whose body slides turns with it: a new
	// display list for each step of the turn.
	if s, slides := ctx.fold_slide.?; slides && layout.fold_turn(&ctx.page, s.title, fold_open(s)) {
		ctx.display_valid = false
	}
	// A figure whose draw gave no pixels is asked for again now: a
	// display list that stays would not ask (`show_pictures`).
	if ctx.figure_retry && time.tick_diff(ctx.figure_retry_at, time.tick_now()) >= 0 {
		ctx.display_valid = false
	}
	if !ctx.display_valid || left_shown_part(ctx) {
		// The time before the display list: the list asks for each
		// figure in the view whose retry time is before it (it reads
		// the clock after this), so those wait no more. A figure whose
		// time comes while the list is made can be asked or not: it
		// still waits, and gets one more frame.
		before := time.tick_now()
		show(ctx)
		ctx.figure_shown_at = before
		ctx.figure_retry_at, ctx.figure_retry = layout.figures_retry_at(&ctx.pictures, time.tick_now(), before)
	}
	if ctx.find_bounce || ctx.bounce_shown {
		bounce_show(ctx)
	}
}

// `anchor_y`: the height of the page whose text stays where it is when
// this frame lays out a part.
@(private)
draw :: proc(handle: rawptr, scroll_y, anchor_y: f64, with_window: bool) {
	ctx := cast(^Ctx)handle
	// Paper has no frames (mdcore_paper_lay_out).
	if !renderer.has_surface(&ctx.gpu) {
		return
	}
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.draw_lock)
	defer sync.unlock(&ctx.draw_lock)
	frame: renderer.Frame
	{
		hold(ctx)
		if ctx.plain_on {
			if !ctx.plain_valid {
				return
			}
			scroll_to(ctx, scroll_y, anchor_y)
			if !ctx.display_valid || left_shown_part(ctx) {
				show(ctx)
			}
			// The bounce of a match of Find, as in a frame of the page:
			// it ends there too.
			if ctx.find_bounce || ctx.bounce_shown {
				bounce_show(ctx)
			}
		} else {
			if !ctx.layout_valid {
				return
			}
			page_frame(ctx, scroll_y, anchor_y)
		}
		renderer.sync_atlases(&ctx.gpu, &ctx.cache)
		frame = renderer.frame_begin(&ctx.gpu, view_top_px(ctx), fold_frame(ctx), header_frame(ctx))
	}
	// The frame can wait for the display. Other calls go on meanwhile, but
	// no other frame: the draw lock is held to its end.
	drawable := ctx.drawable
	ctx.drawable = nil
	if drawable == nil {
		drawable = renderer.drawable_wait(&ctx.gpu)
	}
	renderer.frame_draw(&frame, with_window, drawable)
}

Host_Task :: struct {
	x, y, size: f64,
	line:       c.long,
	checked:    bool,
}

@(export)
mdcore_tasks :: proc "c" (handle: rawptr, top, bottom: f64, out: [^]Host_Task, capacity: c.long) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	tasks := make([]layout.Task_Place, max(int(capacity), 0), context.temp_allocator)
	// The frames of a slide show the page below its cut higher: by the
	// height of the body at most, which is the same for each call of a
	// slide (a host that calls again has room for the same number).
	count := layout.tasks_between(&ctx.page, top, bottom + fold_body_height(ctx), tasks)
	size := f64(layout.task_box_size(ctx.page.m))
	shown := 0
	for t in tasks[:min(count, len(tasks))] {
		if y, visible := fold_shown(ctx, t.y, size); visible && y < bottom {
			out[shown] = {f64(t.x), y, size, c.long(document.task_line(&ctx.doc, t.part, t.block)), t.block.marker == .Task_Done}
			shown += 1
		}
	}
	return c.long(count > len(tasks) ? count : shown)
}

@(export)
mdcore_set_task_checked :: proc "c" (handle: rawptr, line: c.long, checked: bool) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	// The mark goes into the source too.
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	if ctx.plain_on {
		// A box of the page: the source shows none.
		return false
	}
	mark := -1
	was: u8
	if !document.set_task_done(&ctx.doc, int(line), checked, &mark, &was) {
		return false
	}
	// A change of the source in its place: the range of a tool is old,
	// and so are the press of a click and the word of a double click.
	ctx.tool_range = nil
	ctx.press, ctx.unit = nil, nil
	sync.atomic_add(&ctx.source_changes, 1)
	// A step of Undo: the one byte of the mark. Also with no caret (in
	// Read mode): it is a change of the source as each other one, and a
	// step that is not there would make the later ones wrong.
	if mark >= 0 {
		command(ctx, .Other)
		history.record(&ctx.history, mark, []u8{was}, string(ctx.doc.source[mark:mark + 1]), time.tick_now())
		command_end(ctx)
	}
	// The places are the same; only the color of the item's text changes.
	ctx.display_valid = false
	return true
}

// See the header.
@(export)
mdcore_image_wanted :: proc "c" (handle: rawptr, length, pixel_width, pixel_height: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	length^, pixel_width^, pixel_height^ = 0, 0, 0
	if len(ctx.pictures.wanted) == 0 {
		return nil
	}
	// A copy: the address is memory of the pictures, which the next
	// call can free.
	wanted := ctx.pictures.wanted[0]
	ordered_remove(&ctx.pictures.wanted, 0)
	pixel_width^, pixel_height^ = c.long(wanted.pixels[0]), c.long(wanted.pixels[1])
	return image_address_out(ctx, wanted.address, length)
}

@(export)
mdcore_image_removed :: proc "c" (handle: rawptr, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if len(ctx.pictures.removed) == 0 {
		return nil
	}
	address := pop(&ctx.pictures.removed)
	defer delete(address)
	return image_address_out(ctx, address, length)
}

@(private)
image_address_out :: proc(ctx: ^Ctx, address: string, length: ^c.long) -> [^]u8 {
	clear(&ctx.address_out)
	append(&ctx.address_out, address)
	length^ = c.long(len(ctx.address_out))
	// An address with no byte is an address too.
	if len(ctx.address_out) == 0 {
		reserve(&ctx.address_out, 1)
	}
	return raw_data(ctx.address_out)
}

// See the header.
@(export)
mdcore_wants_images :: proc "c" (handle: rawptr) -> bool {
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.lock)
	defer sync.unlock(&ctx.lock)
	return len(ctx.pictures.wanted) > 0 || len(ctx.pictures.removed) > 0 || len(ctx.figure_jobs) > 0
}

// See the header.
@(export)
mdcore_wants_figures :: proc "c" (handle: rawptr) -> bool {
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.lock)
	defer sync.unlock(&ctx.lock)
	return len(ctx.figure_jobs) > 0
}

// See the header. The markup of each figure is taken under the lock of
// the state, and drawn with no lock but the one of this draw: a frame,
// a key, and a scroll do not wait for it. The SVG package draws with the
// platform (CoreGraphics on Apple systems), into pixels that go to the
// GPU before the state is taken again, as the pixels of an image of the
// host do.
@(export)
mdcore_draw_figures :: proc "c" (handle: rawptr) -> (gave: bool) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	if !renderer.has_surface(&ctx.gpu) {
		return false
	}
	sync.lock(&ctx.figure_lock)
	defer sync.unlock(&ctx.figure_lock)
	// Made at the first draw: a document with no figure has none.
	if !ctx.figure_scratch_made {
		runtime.default_temp_allocator_init(&ctx.figure_scratch, 64 * 1024, context.allocator)
		ctx.figure_scratch_made = true
	}
	context.temp_allocator = runtime.default_temp_allocator(&ctx.figure_scratch)
	defer free_all(context.temp_allocator)
	Taken :: struct {
		using job: Figure_Job,
		// A copy of the markup, or none for a markup that is kept parsed
		// (`figure_parsed`), and the number of its make.
		svg:       string,
		markup:    u32,
		view:      [4]f32,
		zoom:      bool,
	}
	for !sync.atomic_load(&ctx.figures_stop) {
		// What waits now, with a copy of each markup: the record can be
		// made again while this draws.
		taken: [dynamic]Taken
		defer {
			for t in taken {
				delete(t.svg)
			}
			delete(taken)
		}
		{
			sync.lock(&ctx.lock)
			defer sync.unlock(&ctx.lock)
			zooms := 0
			for job in ctx.figure_jobs {
				record := layout.picture_numbered(&ctx.pictures, job.id)
				if record == nil || record.made != job.made || record.state != .Sized {
					continue
				}
				// The picture of a figure with a zoom draws the markup of
				// its figure, the part that the frame shows now. A figure
				// that is made again now: the next frame asks for the zoom
				// again.
				markup, made, view := record.svg, record.made, base.ALL_PIXELS
				zoom := record.source != 0
				if zoom {
					source := layout.picture_numbered(&ctx.pictures, record.source)
					if source == nil || source.state != .Sized {
						record.stale = true
						continue
					}
					markup, made, view = source.svg, source.made, record.view
				}
				// A markup that the draw keeps parsed is not copied. It is
				// used now, so the parse of another one in this draw does
				// not put it out; more zooms than the draw keeps copy.
				kept := false
				if zoom && zooms < FIGURE_PARSED_KEPT {
					if parsed := parsed_find(ctx, made); parsed != nil {
						ctx.figure_parses += 1
						parsed.used = ctx.figure_parses
						kept = true
					}
				}
				zooms += int(zoom)
				append(&taken, Taken{job, kept ? "" : strings.clone(markup), made, view, zoom})
			}
			clear(&ctx.figure_jobs)
		}
		if len(taken) == 0 {
			return
		}
		// Not working memory: a draw frees all of that.
		made := make([]renderer.Picture_Texture, len(taken))
		defer delete(made)
		for t, i in taken {
			if sync.atomic_load(&ctx.figures_stop) {
				break
			}
			drawing: ^svg.Svg
			if t.zoom {
				// Kept for the next step of the zoom.
				drawing = parsed_take(ctx, t.markup, t.svg)
			} else {
				opened: bool
				drawing, opened = svg.open(transmute([]u8)t.svg, empty_images = true)
				if !opened {
					drawing = nil
				}
			}
			made[i] = figure_pixels(drawing, t.pixels, t.view)
			if !t.zoom {
				svg.close(drawing)
			}
		}
		if sync.atomic_load(&ctx.figures_stop) {
			for picture in made {
				renderer.picture_drop(picture)
			}
			return
		}
		sync.lock(&ctx.lock)
		now := time.tick_now()
		for t, i in taken {
			record := layout.picture_numbered(&ctx.pictures, t.id)
			if made[i].texture == nil {
				// The next frame that shows it asks again, after a wait.
				if record != nil {
					layout.figure_draw_failed(record, t.made, t.pixels, now)
				}
				continue
			}
			// Pixels of a view of a zoom before are taken: they show moved
			// to the view of now (`layout.zoom_pixels`).
			if record == nil || !layout.figure_drawn(record, t.made, t.view) {
				renderer.picture_drop(made[i])
				continue
			}
			// Pixels of another theme go also for fewer of them.
			renderer.picture_put(&ctx.gpu, t.id, made[i], false)
			ctx.display_valid = false
			gave = true
		}
		ctx.figure_retry_at, ctx.figure_retry = layout.figures_retry_at(&ctx.pictures, now, ctx.figure_shown_at)
		sync.unlock(&ctx.lock)
		free_all(context.temp_allocator)
	}
	return
}

// See the header.
@(export)
mdcore_figures_retry_in :: proc "c" (handle: rawptr) -> f64 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.lock)
	defer sync.unlock(&ctx.lock)
	now := time.tick_now()
	at, waits := layout.figures_retry_at(&ctx.pictures, now, ctx.figure_shown_at)
	if !waits {
		return -1
	}
	return time.duration_seconds(time.tick_diff(now, at))
}

// See the header. With no lock: a draw that runs holds the one of the
// figures for all of its work.
@(export)
mdcore_stop_figures :: proc "c" (handle: rawptr) {
	ctx := cast(^Ctx)handle
	sync.atomic_store(&ctx.figures_stop, true)
}

// The pixels of the markup of a figure at a size, on the GPU. The layout
// opened the markup when it made the figure (a figure that the SVG
// package does not read is a code block), so none only when the system
// has no memory for them.
@(private)
figure_pixels :: proc(drawing: ^svg.Svg, pixels: [2]i32, view: [4]f32) -> (picture: renderer.Picture_Texture) {
	width, height := int(pixels[0]), int(pixels[1])
	if drawing == nil || width <= 0 || height <= 0 {
		return
	}
	row := width * 4
	bytes := make([]u8, row * height)
	defer delete(bytes)
	if !svg.draw(drawing, 0, width, height, raw_data(bytes), row, {f64(view[0]), f64(view[1]), f64(view[2]), f64(view[3])}) {
		return
	}
	return renderer.picture_make(raw_data(bytes), width, height, row)
}

// The parsed markup of a make, when the draw keeps it. With the draw's
// lock.
@(private)
parsed_find :: proc(ctx: ^Ctx, made: u32) -> ^Parsed_Figure {
	for &parsed in ctx.figure_parsed {
		if parsed.drawing != nil && parsed.made == made {
			return &parsed
		}
	}
	return nil
}

// The parsed markup of a make: the one that the draw keeps, or `markup`
// parsed now, kept in the place of the one used longest ago. Nil for
// markup that does not parse. With the draw's lock.
@(private)
parsed_take :: proc(ctx: ^Ctx, made: u32, markup: string) -> ^svg.Svg {
	ctx.figure_parses += 1
	if parsed := parsed_find(ctx, made); parsed != nil {
		parsed.used = ctx.figure_parses
		return parsed.drawing
	}
	drawing, ok := svg.open(transmute([]u8)markup, empty_images = true)
	if !ok {
		return nil
	}
	oldest := &ctx.figure_parsed[0]
	for &parsed in ctx.figure_parsed[1:] {
		if parsed.used < oldest.used {
			oldest = &parsed
		}
	}
	svg.close(oldest.drawing)
	oldest^ = {made, drawing, ctx.figure_parses}
	return drawing
}

// The size of the picture of an address, from the host: the same as
// `mdcore_image_size` in the header, field by field.
Host_Image_Size :: struct {
	address:       [^]u8,
	length:        c.long,
	width, height: f64,
	pixels_wide:   c.long,
}

// See the header.
@(export)
mdcore_set_image_sizes :: proc "c" (handle: rawptr, sizes: [^]Host_Image_Size, count: c.long) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	changed := false
	for size in sizes[:max(count, 0)] {
		name := size.length > 0 ? string(size.address[:size.length]) : ""
		if record, known := &ctx.pictures.by_address[name]; known && record.state == .Sized && !record.figure {
			renderer.picture_remove(&ctx.gpu, record.id)
			record.asked = {}
			ctx.display_valid = false
		}
		if size.width > 0 && size.height > 0 {
			changed |= layout.picture_set(&ctx.pictures, name, .Sized, f32(size.width), f32(size.height), i32(max(size.pixels_wide, 0)))
		} else {
			changed |= layout.picture_set(&ctx.pictures, name, .Failed)
		}
	}
	if !changed || !ctx.layout_valid {
		return
	}
	// The blocks with these pictures get another height, in one pass
	// for all of them: the text that the reader is at stays where it is.
	take_place(ctx)
	if layout.pictures_apply(&ctx.page) {
		layout.restore_place(&ctx.page, ctx.place)
		layout_changed(ctx)
	}
}

// See the header.
@(export)
mdcore_set_image_pixels :: proc "c" (handle: rawptr, address: [^]u8, length: c.long, pixels: [^]u8, width, height, bytes_per_row: c.long) {
	context = base.core_context()
	set_image_pixels(cast(^Ctx)handle, address, length, pixels, width, height, bytes_per_row, true)
}

// See the header.
@(export)
mdcore_set_image_frame :: proc "c" (handle: rawptr, address: [^]u8, length: c.long, pixels: [^]u8, width, height, bytes_per_row: c.long) {
	context = base.core_context()
	set_image_pixels(cast(^Ctx)handle, address, length, pixels, width, height, bytes_per_row, false)
}

// `sharper_stays`: fewer pixels than the picture has are not taken.
@(private)
set_image_pixels :: proc(ctx: ^Ctx, address: [^]u8, length: c.long, pixels: [^]u8, width, height, bytes_per_row: c.long, sharper_stays: bool) {
	context.temp_allocator = ctx.temp
	// Paper has no GPU: its host draws the pictures itself.
	if !renderer.has_surface(&ctx.gpu) {
		return
	}
	// The copy of the pixels to the GPU, before the view's state is
	// taken: a frame does not wait for it.
	picture := renderer.picture_make(pixels, int(width), int(height), int(bytes_per_row))
	hold(ctx)
	// Of a picture that the core knows: pixels for an address of a
	// document before (`mdcore_forget_images`) are of no picture.
	record, known := picture_named(ctx, address, length)
	if !known || record.state != .Sized {
		renderer.picture_drop(picture)
		return
	}
	if renderer.picture_put(&ctx.gpu, record.id, picture, sharper_stays) {
		// The next frame has the picture in the place of its box. For
		// other pixels of a picture that shows, the display list is the
		// same: only what its quad draws is new.
		ctx.display_valid = false
	}
}

// The picture that the host names with an address.
@(private)
picture_named :: proc(ctx: ^Ctx, address: [^]u8, length: c.long) -> (layout.Picture, bool) {
	return ctx.pictures.by_address[length > 0 ? string(address[:length]) : ""]
}

// See the header.
@(export)
mdcore_image_shown :: proc "c" (handle: rawptr, address: [^]u8, length: c.long, pixel_width, pixel_height: ^c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	pixel_width^, pixel_height^ = 0, 0
	record, known := picture_named(ctx, address, length)
	if !known {
		return false
	}
	// The places of the last display list, also when the next frame
	// makes a new one. The view in px from the top of the display list,
	// as the quads and as a frame has it.
	top := view_top_px(ctx)
	bottom := top + ctx.height * ctx.scale
	header, pinned := header_frame(ctx).?
	header_top := top + header.y + header.shift
	for shown in ctx.page.shown {
		from, to := shown.quad.pos.y, shown.quad.pos.y + shown.quad.size.y
		in_view := from < bottom && to > top
		in_header := pinned && from < header_top + header.height && to > header_top
		if shown.id != record.id || !(in_view || in_header) {
			continue
		}
		// With more than one place in the view: the pixels of the
		// widest one.
		if c.long(shown.pixels[0]) > pixel_width^ {
			pixel_width^, pixel_height^ = c.long(shown.pixels[0]), c.long(shown.pixels[1])
		}
	}
	return pixel_width^ > 0
}

// Where the top of the view is, in px from the top of the display list.
@(private)
view_top_px :: proc(ctx: ^Ctx) -> f32 {
	return f32(math.floor(ctx.scroll * f64(ctx.scale)) - ctx.origin_px)
}

// An image of the page, for the host: the same as `mdcore_image` in the
// header, field by field.
Host_Image :: struct {
	x, y, width, height:      f64,
	source_start, source_end: c.long,
	address:                  [^]u8,
	address_length:           c.long,
	alt:                      [^]u8,
	alt_length:               c.long,
	source:                   [^]u8,
	has_address:              bool,
	html:                     bool,
}

// See the header.
@(export)
mdcore_image_at :: proc "c" (handle: rawptr, x, y: f64, out: ^Host_Image) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	// The range of the source is read from the source.
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	if !ctx.layout_valid {
		return false
	}
	page_y, on_header := header_page_y(ctx, y)
	at, left, top, width, height := layout.image_at(&ctx.page, f32(x), on_header ? page_y : fold_page_y(ctx, y)) or_return
	if on_header {
		top += y - page_y
	}
	// A host that asks only if an image is there.
	if out == nil {
		return true
	}
	start, end := document.image_source(&ctx.doc, at) or_return
	span := document.span_at(document.text_at(&ctx.doc, at), at.byte)
	target := document.image_target(&ctx.doc, span^) or_return
	parts := document.image_parts(&ctx.doc, start) or_return
	has_address := document.image_has_address(&ctx.doc, parts)
	delete(parts.title)
	// Copies: the document can have other links after the next change.
	// One piece of memory for the three texts.
	clear(&ctx.address_out)
	// The picture that the page shows (the dark one of a "<picture>" on
	// a dark page); the popover of an "<img>" does not edit it.
	shown := layout.image_address(&ctx.page, target)
	append(&ctx.address_out, shown)
	append(&ctx.address_out, target.alt)
	append(&ctx.address_out, ..ctx.doc.source[start:end])
	if len(ctx.address_out) == 0 {
		reserve(&ctx.address_out, 1)
	}
	bytes := raw_data(ctx.address_out)
	out^ = {
		x              = f64(left),
		y              = top,
		width          = f64(width),
		height         = f64(height),
		source_start   = c.long(start),
		source_end     = c.long(end),
		address        = bytes,
		address_length = c.long(len(shown)),
		alt            = bytes[len(shown):],
		alt_length     = c.long(len(target.alt)),
		source         = bytes[len(shown) + len(target.alt):],
		has_address    = has_address,
		html           = parts.html,
	}
	return true
}

// See the header.
@(export)
mdcore_set_image :: proc "c" (handle: rawptr, source_start: c.long, alt: [^]u8, alt_length: c.long, address: [^]u8, address_length: c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	defer free_all(context.temp_allocator)
	text :: proc(bytes: [^]u8, length: c.long) -> Maybe(string) {
		if length < 0 {
			return nil
		}
		return length > 0 ? string(bytes[:length]) : ""
	}
	edit, ok := document.image_edit(&ctx.doc, int(source_start), text(alt, alt_length), text(address, address_length))
	if !ok {
		return false
	}
	defer delete(edit.text)
	edit_away(ctx, edit.text, edit.start, edit.end)
	return true
}

// See the header.
@(export)
mdcore_remove_image :: proc "c" (handle: rawptr, source_start: c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	parts, ok := document.image_parts(&ctx.doc, int(source_start))
	if !ok {
		return false
	}
	delete(parts.title)
	// A tag of raw HTML is changed as text, in its source.
	if parts.html {
		return false
	}
	edit_away(ctx, "", parts.start, parts.end)
	return true
}

// A value of front matter for the host (`mdcore_front_value_of`).
Host_Front_Value :: struct {
	x, y, width, height: f64,
	text:                [^]u8,
	text_length:         c.long,
	items:               bool,
	entry:               c.long,
	quoted:              bool,
}

// See the header.
@(export)
mdcore_front_value_count :: proc "c" (handle: rawptr) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	hold(ctx)
	return ctx.layout_valid ? c.long(len(ctx.page.panel.values)) : 0
}

// See the header.
@(export)
mdcore_front_value_at :: proc "c" (handle: rawptr, x, y: f64) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	hold(ctx)
	if !ctx.layout_valid {
		return -1
	}
	index, ok := layout.panel_value_at(&ctx.page, f32(x), y)
	return ok ? c.long(index) : -1
}

// See the header.
@(export)
mdcore_front_has :: proc "c" (handle: rawptr, x, y: f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	hold(ctx)
	_, in_panel := layout.panel_row_at(&ctx.page, f32(x), y)
	return in_panel && ctx.layout_valid
}

// See the header.
@(export)
mdcore_front_value_of :: proc "c" (handle: rawptr, index: c.long, out: ^Host_Front_Value) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	hold(ctx)
	if !ctx.layout_valid || index < 0 || int(index) >= len(ctx.page.panel.values) {
		return false
	}
	value := ctx.page.panel.values[index]
	// A copy: the panel is made again after a change.
	clear(&ctx.front_out)
	append(&ctx.front_out, value.entry.value)
	if len(ctx.front_out) == 0 {
		reserve(&ctx.front_out, 1)
	}
	out^ = {
		x           = f64(value.x),
		y           = ctx.page.origin + f64(value.y),
		width       = f64(value.w),
		height      = f64(value.h),
		text        = raw_data(ctx.front_out),
		text_length = c.long(len(ctx.front_out)),
		items       = value.entry.form == .Flow || value.entry.form == .Block,
		entry       = c.long(value.number),
		quoted      = document.front_value_quoted(ctx.page.panel.source, value.entry),
	}
	return true
}

// See the header.
@(export)
mdcore_front_text_width :: proc "c" (handle: rawptr, utf8: [^]u8, length: c.long) -> f64 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	hold(ctx)
	if !ctx.layout_valid {
		return 0
	}
	return f64(layout.panel_text_width(&ctx.page, length > 0 ? string(utf8[:length]) : ""))
}

// See the header.
@(export)
mdcore_front_point :: proc "c" (handle: rawptr, x, y: f64, inside: bool) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	hold(ctx)
	if !ctx.layout_valid || !layout.panel_point(&ctx.page, f32(x), y, inside) {
		return false
	}
	// A color only: the layout is the same one for the host.
	ctx.display_valid = false
	return true
}

// See the header.
@(export)
mdcore_caret_off_edge :: proc "c" (handle: rawptr) -> bool {
	ctx := cast(^Ctx)handle
	context = base.core_context()
	hold(ctx)
	return ctx.caret_off_edge
}

// The panel of front matter for the host (`mdcore_front_panel`).
Host_Front_Panel :: struct {
	x, y, line:                                         f64,
	entries:                                            c.long,
	closed:                                             bool,
	size:                                               f64,
	token_inset, token_gap, token_height, token_radius: f64,
}

// See the header.
@(export)
mdcore_front_panel :: proc "c" (handle: rawptr, out: ^Host_Front_Panel) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	hold(ctx)
	if !ctx.layout_valid || ctx.page.panel.height == 0 {
		return false
	}
	panel := &ctx.page.panel
	out^ = {
		x       = f64(panel.x),
		y       = ctx.page.origin + f64(panel.top),
		line    = f64(panel.line),
		entries = c.long(panel.entries),
		closed  = ctx.page.panel_closed,
	}
	m := layout.panel_metrics(&ctx.page)
	out.size = f64(m.size)
	out.token_inset, out.token_gap = f64(m.token_inset), f64(m.token_gap)
	out.token_height, out.token_radius = f64(m.token_height), f64(m.token_radius)
	return true
}

// See the header.
@(export)
mdcore_set_front_closed :: proc "c" (handle: rawptr, closed: bool) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	hold(ctx)
	if ctx.page.panel_closed == closed {
		return
	}
	ctx.page.panel_closed = closed
	ctx.page.panel_hover = 0
	if ctx.layout_valid {
		layout.panel_remake(&ctx.page)
		layout_changed(ctx)
	}
}

// See the header.
@(export)
mdcore_front_typing :: proc "c" (handle: rawptr, index: c.long, utf8: [^]u8, length: c.long, height: f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	edit := &ctx.page.panel_edit
	if index < 0 {
		if !edit.typing {
			return false
		}
		edit.typing = false
		clear(&edit.text)
	} else {
		if !ctx.layout_valid || int(index) >= len(ctx.page.panel.values) {
			return false
		}
		number := ctx.page.panel.values[index].number
		typed := length > 0 ? string(utf8[:length]) : ""
		if edit.typing && edit.entry == number && edit.height == f32(height) && string(edit.text[:]) == typed {
			return false
		}
		edit.typing = true
		ctx.page.panel_hover = 0
		edit.entry = number
		edit.height = f32(height)
		clear(&edit.text)
		if length > 0 {
			append(&edit.text, ..utf8[:length])
		}
	}
	// The panel again: the page has other heights, and the host other
	// places for its field.
	if ctx.layout_valid {
		layout.panel_remake(&ctx.page)
		layout_changed(ctx)
	}
	return true
}

// See the header.
@(export)
mdcore_set_front_value :: proc "c" (handle: rawptr, index: c.long, utf8: [^]u8, length: c.long, typed: bool) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	start, end: int
	with: string
	{
		hold(ctx)
		if !ctx.layout_valid || index < 0 || int(index) >= len(ctx.page.panel.values) {
			return false
		}
		// The panel is of the front matter as the source has it now:
		// each change of it makes the panel again before the next call
		// can come (`panel_begin` compares the bytes).
		panel := &ctx.page.panel
		hidden := min(ctx.doc.hidden, len(ctx.doc.source))
		if !bytes.equal(panel.source, ctx.doc.source[:hidden]) {
			return false
		}
		entry := panel.values[index].entry
		text := length > 0 ? string(utf8[:length]) : ""
		// The same text is no change. But a typed text is another one
		// than the same text of a value that has quotes now.
		if text == entry.value && !(typed && document.front_value_quoted(ctx.doc.source, entry)) {
			return false
		}
		ok: bool
		start, end, with, ok = document.front_value_edit(ctx.doc.source, entry, text, typed = typed)
		if !ok {
			return false
		}
	}
	defer delete(with)
	if with == string(ctx.doc.source[start:end]) {
		return false
	}
	edit_away(ctx, with, start, end)
	return true
}

// See the header.
@(export)
mdcore_front_adding :: proc "c" (handle: rawptr, after: c.long, utf8: [^]u8, length: c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	edit := &ctx.page.panel_edit
	typed := length > 0 ? string(utf8[:length]) : ""
	if after < 0 {
		if !edit.adding {
			return false
		}
		edit.adding = false
		clear(&edit.key)
	} else {
		// A closed panel shows its first row only, and no new one.
		if !ctx.layout_valid || ctx.page.panel_closed || int(after) >= ctx.page.panel.entries {
			return false
		}
		if edit.adding && edit.after == int(after) && string(edit.key[:]) == typed {
			return false
		}
		edit.adding = true
		edit.after = int(after)
		ctx.page.panel_hover = 0
		clear(&edit.key)
		if length > 0 {
			append(&edit.key, ..utf8[:length])
		}
	}
	if ctx.layout_valid {
		layout.panel_remake(&ctx.page)
		layout_changed(ctx)
	}
	return true
}

// See the header.
@(export)
mdcore_front_new_key :: proc "c" (handle: rawptr, out: ^Host_Front_Value) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	hold(ctx)
	place := ctx.page.panel.new_key
	if !ctx.layout_valid || !ctx.page.panel_edit.adding || place[2] <= 0 {
		return false
	}
	out^ = {
		x      = f64(place[0]),
		y      = ctx.page.origin + f64(place[1]),
		width  = f64(place[2]),
		height = f64(place[3]),
		entry  = -1,
	}
	return true
}

// The line of a new entry with `key` below the entry `after`, and the
// offset of the source where it goes (`document.front_entry_add`). The
// caller holds the lock of the source. `with` is memory of the heap.
@(private)
front_entry_change :: proc(ctx: ^Ctx, after: c.long, utf8: [^]u8, length: c.long) -> (at: int, with: string, ok: bool) {
	hold(ctx)
	panel := &ctx.page.panel
	hidden := min(ctx.doc.hidden, len(ctx.doc.source))
	if !ctx.layout_valid || !bytes.equal(panel.source, ctx.doc.source[:hidden]) {
		return
	}
	// The entries of the source as it is now: the panel shows the
	// first one only when it is closed.
	entries := document.front_matter(ctx.doc.source, hidden, context.temp_allocator)
	return document.front_entry_add(ctx.doc.source, entries, int(after), length > 0 ? string(utf8[:length]) : "")
}

// See the header.
@(export)
mdcore_add_front_entry :: proc "c" (handle: rawptr, after: c.long, utf8: [^]u8, length: c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	at, with, ok := front_entry_change(ctx, after, utf8, length)
	if !ok {
		return false
	}
	defer delete(with)
	edit_away(ctx, with, at, at)
	return true
}

// See the header.
@(export)
mdcore_front_entry_line :: proc "c" (handle: rawptr, after: c.long, utf8: [^]u8, length: c.long, line: ^[^]u8, line_length: ^c.long) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	at, with, ok := front_entry_change(ctx, after, utf8, length)
	if !ok {
		return -1
	}
	defer delete(with)
	clear(&ctx.front_line)
	append(&ctx.front_line, with)
	line^ = raw_data(ctx.front_line)
	line_length^ = c.long(len(ctx.front_line))
	return c.long(at)
}

// See the header.
@(export)
mdcore_forget_images :: proc "c" (handle: rawptr) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	renderer.pictures_clear(&ctx.gpu)
	// The numbers of the pictures start again: a draw of a figure that
	// waits is of a number that will be another picture's. One that runs
	// now is of a make before (`Pictures.made` only grows), and its
	// pixels go.
	clear(&ctx.figure_jobs)
	ctx.display_valid = false
	if !ctx.layout_valid {
		layout.pictures_clear(&ctx.pictures)
		return
	}
	take_place(ctx)
	if layout.pictures_forget(&ctx.page) {
		layout.restore_place(&ctx.page, ctx.place)
		layout_changed(ctx)
	}
}

@(export)
mdcore_set_bottom_inset :: proc "c" (handle: rawptr, inset: f64) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	ctx.page.view_covered = f32(inset)
}

// See the header.
@(export)
mdcore_set_top_inset :: proc "c" (handle: rawptr, inset: f64) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if inset != ctx.top_inset {
		// The place was of the line below the strip before.
		take_place(ctx)
		ctx.top_inset = inset
		// Another line is the first one now.
		sync.atomic_store(&ctx.place_stale, true)
		if ctx.layout_valid {
			figures_refit(ctx, figure_view(ctx.height, inset))
		}
		if ctx.plain_valid {
			// The room below the last line is of the view below the
			// strip, so the page has another height: the host reads it.
			source.resize(&ctx.plain, ctx.layout_width, plain_past_end(ctx))
			layout_changed(ctx)
		}
	}
}

// The height of the view that a figure is no higher than a part of: the
// part that the strip at its top does not cover, as the web page counts
// the height of its view (`70vh` there is of the view below the
// toolbar, measured: 565.5 points for a window of 860 with a toolbar of
// 52).
@(private)
figure_view :: proc(height: f32, top_inset: f64) -> f32 {
	return max(height - f32(top_inset), 0)
}

// A figure is no higher than a part of the view: the ones that get
// another height with a view of another height are laid out again, and
// the text that the reader was at stays where it is.
@(private)
figures_refit :: proc(ctx: ^Ctx, view: f32) {
	if view == ctx.page.view_height {
		return
	}
	take_place(ctx)
	if layout.figures_refit(&ctx.page, view) {
		layout.restore_place(&ctx.page, ctx.place)
		layout_changed(ctx)
	}
}

// The shape of the pointer over a place of the page. The core decides
// it, because it knows what is there; the host only shows it. A link
// that opens will add a shape here.
Pointer_Shape :: enum c.int {
	Default = 0,
	Text    = 1,
	Busy    = 2, // not known now: another call works on the view
	Link    = 3, // on a link, which a click opens
	Note    = 4, // on the number of a footnote, which a click follows
	Picture = 5, // on a picture that is in a link
	Figure  = 6, // on the drawing of a figure, which a drag moves
	Column  = 7, // at the edge of a column of a table, which a drag moves
}

// The one export that does not wait for the view's state (`hold`): the
// host asks on its main thread for each move of the pointer and each step
// of a scroll, and a layout call or a frame can have the state for some
// milliseconds. It reads only; the text of a line that it shapes again
// for the place of a footnote number uses the working memory of the
// view, which the lock makes safe.
@(export)
mdcore_pointer_shape :: proc "c" (handle: rawptr, x, y: f64, note: ^c.long, edge: ^Host_Table_Edge) -> Pointer_Shape {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	if !sync.try_lock(&ctx.lock) {
		return .Busy
	}
	defer sync.unlock(&ctx.lock)
	context.temp_allocator = ctx.temp
	if ctx.plain_on {
		// The text cursor on the lines, the default one on their numbers.
		return ctx.plain_valid && f32(x) >= source.text_left(&ctx.plain) ? .Text : .Default
	}
	if ctx.layout_valid {
		y := shown_page_y(ctx, y)
		// Before the text and the links of the cells: the edge is the
		// few points beside the line between two columns.
		if found, on_edge := layout.table_edge_at(&ctx.page, f32(x), y); on_edge {
			if edge != nil {
				edge^ = host_table_edge(found)
			}
			return .Column
		}
		if number, definition, on_note := layout.note_at(&ctx.page, f32(x), y); on_note {
			// The number of a reference, for the text of its footnote
			// beside the pointer; the mark of a text has none.
			if note != nil && !definition {
				note^ = c.long(number)
			}
			return .Note
		}
		// A picture is no text: the arrow, as over a picture of a web
		// page. A picture in a link is a shape of its own, because what
		// a click on it does is the host's to say (it follows the link,
		// or it opens what changes the picture).
		_, _, _, _, _, on_image := layout.image_at(&ctx.page, f32(x), y)
		if _, on_link := layout.link_at(&ctx.page, f32(x), y); on_link {
			return on_image ? .Picture : .Link
		}
		if on_image {
			return .Default
		}
		if _, on_figure := layout.figure_at(&ctx.page, f32(x), y); on_figure {
			return .Figure
		}
		// The title of an alert that folds is what a click opens and
		// closes it with: the arrow, as over the title of the web page.
		if _, on_fold := layout.fold_at(&ctx.page, f32(x), y); on_fold {
			return .Default
		}
		if layout.text_at(&ctx.page, f32(x), y) {
			return .Text
		}
	}
	return .Default
}

// See the header.
@(export)
mdcore_link_at :: proc "c" (handle: rawptr, x, y: f64, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	length^ = 0
	if !ctx.layout_valid {
		return nil
	}
	link, on_link := layout.link_at(&ctx.page, f32(x), shown_page_y(ctx, y))
	if !on_link {
		return nil
	}
	// A copy: the document can have other links after the next change.
	clear(&ctx.text_out)
	append(&ctx.text_out, ctx.doc.links[link].address)
	length^ = c.long(len(ctx.text_out))
	return raw_data(ctx.text_out)
}

// A code block of the page, for the host: the same as
// `mdcore_code_block` in the header, field by field.
Host_Code_Block :: struct {
	x, y, width, height: f64,
	id:                  c.long,
	wrapped:             bool,
	fenced:              bool,
	language_length:     c.long,
	language:            [HOST_NAME_MOST]u8,
}

// The most bytes of the language of a code block that
// `mdcore_code_block_at` gives: a longer one is cut.
HOST_NAME_MOST :: 64

// The number of a code block for the host, and back: its part and its
// start in the part.
@(private)
code_id :: proc(key: layout.Code_Key) -> c.long {
	return c.long(key.part) << 32 | c.long(key.source)
}

@(private)
code_key :: proc(id: c.long) -> layout.Code_Key {
	return {int(id >> 32), int(id & 0xffff_ffff)}
}

// See the header. It never waits, as `mdcore_pointer_shape` does not.
@(export)
mdcore_code_block_at :: proc "c" (handle: rawptr, x, y: f64, out: ^Host_Code_Block) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	if !sync.try_lock(&ctx.lock) {
		return -1
	}
	defer release(ctx)
	context.temp_allocator = ctx.temp
	if !ctx.layout_valid {
		return -1
	}
	found, ok := layout.code_block_at(&ctx.page, f32(x), y)
	if !ok {
		return 0
	}
	out^ = {
		x       = f64(found.left),
		y       = found.top,
		width   = f64(found.width),
		height  = f64(found.height),
		id      = code_id(found.key),
		wrapped = found.wrapped,
		fenced  = found.fenced,
	}
	// A copy, in the memory of the host: the document can be another
	// one right after this call.
	out.language_length = c.long(copy_name(out.language[:], found.language))
	return 1
}

// See the header.
@(export)
mdcore_code_text :: proc "c" (handle: rawptr, id: c.long, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	length^ = 0
	code, ok := layout.code_text(&ctx.page, code_key(id))
	if !ctx.layout_valid || !ok {
		return nil
	}
	// A copy: the document can have other blocks after the next change.
	clear(&ctx.text_out)
	append(&ctx.text_out, ..code)
	if len(ctx.text_out) == 0 {
		reserve(&ctx.text_out, 1)
	}
	length^ = c.long(len(ctx.text_out))
	return raw_data(ctx.text_out)
}

// See the header.
@(export)
mdcore_table_markdown :: proc "c" (handle: rawptr, id: c.long, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	length^ = 0
	block, found := keyed_block_number(ctx, id, .Table)
	if !found {
		return nil
	}
	// All of its cells, as Copy gives selected cells: a table with no
	// marks of a quote or a list around it.
	b := document.block_at(&ctx.doc, block)
	rows := b.columns > 0 ? len(b.cells) / b.columns : 0
	if rows == 0 {
		return nil
	}
	clear(&ctx.text_out)
	// A table of raw HTML has no rows of pipes: its own HTML, which is
	// the same table where it opens.
	if !document.markdown_table(b) {
		start := document.block_start(&ctx.doc, block)
		append(&ctx.text_out, ..ctx.doc.source[start:document.block_lines_end(&ctx.doc, block)])
		table_definitions(&ctx.doc, &ctx.text_out)
		length^ = c.long(len(ctx.text_out))
		return raw_data(ctx.text_out)
	}
	document.cells_source(&ctx.doc, block, {rows = {0, rows - 1}, columns = {0, b.columns - 1}}, &ctx.text_out)
	table_definitions(&ctx.doc, &ctx.text_out)
	length^ = c.long(len(ctx.text_out))
	return raw_data(ctx.text_out)
}

// After a table alone: what its cells can use from the rest of the
// document, the definitions of links ("[x]: address") and of footnotes,
// each after an empty line, so the links and the notes of the cells
// work in a page of the table only.
@(private)
table_definitions :: proc(doc: ^document.Document, out: ^[dynamic]u8) {
	open_line :: proc(out: ^[dynamic]u8) {
		if len(out) > 0 && out[len(out) - 1] != '\n' {
			append(out, '\n')
		}
		append(out, '\n')
	}
	if len(doc.defs) > 0 {
		open_line(out)
		for def in doc.defs {
			// A definition in a quote or a list has its marks and its
			// indent at the start of its later lines: not here.
			for line, i in strings.split_lines(string(doc.source[def.start:def.end]), context.temp_allocator) {
				append(out, i == 0 ? line : strings.trim_left(line, " \t>"))
				append(out, '\n')
			}
		}
	}
	// The blocks of a definition of a footnote follow each other.
	first := true
	for i in 0 ..< doc.count {
		if !document.block_at(doc, i).noted {
			continue
		}
		if first {
			open_line(out)
			first = false
		}
		start, end := document.block_source(doc, i)
		append(out, ..doc.source[start:end])
	}
}

// The number in the document of the block of a kind (a code block, a
// table) of a number of the host.
// From the document only: for a caller that holds `source_lock` and not
// the state of the view.
@(private)
keyed_block_number :: proc(ctx: ^Ctx, id: c.long, kind: document.Block_Kind) -> (block: int, ok: bool) {
	key := code_key(id)
	if key.part < 0 || key.part >= len(ctx.doc.parts) {
		return
	}
	for &b, slot in document.part_blocks(ctx.doc.parts[key.part]) {
		if b.source == key.source {
			return ctx.doc.starts[key.part] + slot, b.kind == kind
		}
	}
	return
}

// See the header.
@(export)
mdcore_code_language_name :: proc "c" (index: c.long, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	// The extensions say their languages when the runtime starts: a
	// host can ask before it has a renderer.
	start_runtime()
	name, ok := extension.color_language(int(index))
	if !ok {
		length^ = 0
		return nil
	}
	length^ = c.long(len(name))
	return raw_data(name)
}

// See the header.
@(export)
mdcore_code_language :: proc "c" (handle: rawptr, id: c.long, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	length^ = 0
	block, found := keyed_block_number(ctx, id, .Code)
	if !found {
		return nil
	}
	start, end, _, fenced := document.language_range(&ctx.doc, block)
	if !fenced {
		return nil
	}
	// A copy: the source is another one after the next change.
	clear(&ctx.text_out)
	append(&ctx.text_out, ..ctx.doc.source[start:end])
	if len(ctx.text_out) == 0 {
		reserve(&ctx.text_out, 1)
	}
	length^ = c.long(len(ctx.text_out))
	return raw_data(ctx.text_out)
}

// See the header.
@(export)
mdcore_code_set_language :: proc "c" (handle: rawptr, id: c.long, utf8: [^]u8, length: c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	block, found := keyed_block_number(ctx, id, .Code)
	if !found {
		return false
	}
	// A copy of the name: the edit is done with the memory of the host.
	name := strings.clone(length > 0 ? string(utf8[:length]) : "")
	defer delete(name)
	edit := document.language_edit(&ctx.doc, block, name) or_return
	// The rules for a fence that was typed are not for the line of a
	// fence that was there.
	edit_away(ctx, edit.text, edit.start, edit.end)
	return true
}

// A code block that scrolls sideways, for the host: the same as
// `mdcore_scrolling_code` in the header, field by field.
Host_Scrolling_Code :: struct {
	x, y, width, height: f64,
	id:                  c.long,
	scroll_x, most_x:    f64,
	table:               bool,
}

// See the header.
@(export)
mdcore_scrolling_codes :: proc "c" (handle: rawptr, top, bottom: f64, out: [^]Host_Scrolling_Code, capacity: c.long) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return 0
	}
	blocks := make([]layout.Code_Block, max(int(capacity), 0), context.temp_allocator)
	// As `mdcore_tasks`, for the frames of a slide.
	count := layout.code_blocks_between(&ctx.page, top, bottom + fold_body_height(ctx), blocks)
	shown := 0
	for b in blocks[:min(count, len(blocks))] {
		if y, visible := fold_shown(ctx, b.top, f64(b.height)); visible && y < bottom {
			out[shown] = {f64(b.left), y, f64(b.width), f64(b.height), code_id(b.key), f64(b.x), f64(b.most_x), b.table}
			shown += 1
		}
	}
	return c.long(count > len(blocks) ? count : shown)
}

// See the header.
@(export)
mdcore_code_scroll_to :: proc "c" (handle: rawptr, id: c.long, to: f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid || !layout.code_scroll_to(&ctx.page, code_key(id), f32(to)) {
		return false
	}
	// Only the quads change: the places and the heights of the page stay,
	// so this is no new layout for the host (`ctx.revision`).
	ctx.display_valid = false
	return true
}

// See the header.
@(export)
mdcore_block_reveal_cell :: proc "c" (handle: rawptr, block, cell, from, to: c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid || layout.cell_reveal(&ctx.page, int(block), int(cell), int(from), int(to)) == 0 {
		return false
	}
	// As a scroll of the table (`mdcore_code_scroll_to`): no new layout.
	ctx.display_valid = false
	return true
}

// See the header.
@(export)
mdcore_code_set_wrapped :: proc "c" (handle: rawptr, id: c.long, wrapped: bool) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return false
	}
	// The block gets another height: the text that the reader is at
	// stays where it is.
	take_place(ctx)
	if !layout.code_set_wrapped(&ctx.page, code_key(id), wrapped) {
		return false
	}
	layout.restore_place(&ctx.page, ctx.place)
	layout_changed(ctx)
	return true
}

// The edge of a column of a table that shows as a line: the one that
// the pointer is at or drags (`mdcore_table_edge_show`).
Table_Edge_Shown :: struct {
	key:    layout.Code_Key,
	column: int,
}

// The edge of a column of a table for the host (`mdcore_table_edge`).
Host_Table_Edge :: struct {
	id, column:         c.long,
	width, least, most: f64,
}

@(private)
host_table_edge :: proc(edge: layout.Table_Edge) -> Host_Table_Edge {
	return {code_id(edge.key), c.long(edge.column), f64(edge.width), f64(edge.least), f64(edge.most)}
}

// See the header.
@(export)
mdcore_table_edge_at :: proc "c" (handle: rawptr, x, y: f64, out: ^Host_Table_Edge) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return false
	}
	edge, on_edge := layout.table_edge_at(&ctx.page, f32(x), shown_page_y(ctx, y))
	if on_edge && out != nil {
		out^ = host_table_edge(edge)
	}
	return on_edge
}

// See the header.
@(export)
mdcore_table_edge_show :: proc "c" (handle: rawptr, id, column: c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	now: Maybe(Table_Edge_Shown)
	if column >= 0 {
		now = Table_Edge_Shown{code_key(id), int(column)}
	}
	if now == ctx.table_edge {
		return false
	}
	ctx.table_edge = now
	if ctx.display_valid {
		show_selection(ctx)
	}
	return true
}

// See the header.
@(export)
mdcore_table_set_column :: proc "c" (handle: rawptr, id, column: c.long, width: f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return false
	}
	// The table gets another height: the text that the reader is at
	// stays where it is.
	take_place(ctx)
	key := code_key(id)
	if !(width > 0 ? layout.table_set_column(&ctx.page, key, int(column), f32(width)) : layout.table_fit_column(&ctx.page, key, int(column))) {
		return false
	}
	layout.restore_place(&ctx.page, ctx.place)
	layout_changed(ctx)
	return true
}

// The cell of a table at a point, for the host.
Host_Table_Cell :: struct {
	id, row, column: c.long,
	// A bit for each `document.Table_Op` that the table has at the cell.
	allowed:         c.long,
	// In points of the page.
	x, width, y, height:                              f64,
	frame_x, frame_y, frame_width, frame_height: f64,
	header: f64,
}

// The cell of a table of the layout as the host has it. The caller holds
// the view's state.
@(private)
host_table_cell :: proc(cell: layout.Table_Cell) -> (out: Host_Table_Cell) {
	out = {
		id = code_id(cell.key),
		row = c.long(cell.row),
		column = c.long(cell.column),
		x = f64(cell.x),
		width = f64(cell.width),
		y = cell.y,
		height = f64(cell.height),
		frame_x = f64(cell.frame_x),
		frame_y = cell.frame_y,
		frame_width = f64(cell.frame_width),
		frame_height = f64(cell.frame_height),
		header = f64(cell.header),
	}
	// With no row (`mdcore_table_cell_near`), only the edits of the
	// column, which are the same in each row.
	for op in document.Table_Op {
		if cell.row < 0 && op < .Column_Left {
			continue
		}
		if document.table_op_allowed(cell.table, op, max(cell.row, 0), cell.column) {
			out.allowed |= 1 << uint(op)
		}
	}
	return
}

// See the header.
@(export)
mdcore_table_cell_at :: proc "c" (handle: rawptr, x, y: f64, out: ^Host_Table_Cell) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return false
	}
	cell := layout.table_cell_at(&ctx.page, f32(x), shown_page_y(ctx, y)) or_return
	out^ = host_table_cell(cell)
	return true
}

// See the header. It never waits, as `mdcore_pointer_shape` does not.
@(export)
mdcore_table_cell_near :: proc "c" (handle: rawptr, x, y, row_band: f64, out: ^Host_Table_Cell) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	if !sync.try_lock(&ctx.lock) {
		return -1
	}
	defer release(ctx)
	context.temp_allocator = ctx.temp
	if !ctx.layout_valid {
		return -1
	}
	cell, found := layout.table_cell_at(&ctx.page, f32(x), shown_page_y(ctx, y), f32(row_band))
	if !found {
		return 0
	}
	if pin, pinned := header_pinned(ctx, view_y(ctx)); pinned && cell.key == pin.key && cell.row >= 0 {
		if cell.row == 0 {
			cell.y += pin.y - pin.top
		} else if over := pin.y + f64(pin.height) - cell.y; over > 0 && over < f64(cell.height) {
			cell.y, cell.height = cell.y + over, cell.height - f32(over)
		}
	}
	out^ = host_table_cell(cell)
	return 1
}

// See the header.
@(export)
mdcore_table_select :: proc "c" (handle: rawptr, id, row, column: c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if ctx.caret < 0 {
		return false
	}
	block := keyed_block_number(ctx, id, .Table) or_return
	b := document.block_at(&ctx.doc, block)
	rows := len(b.cells) / b.columns
	cells := document.Cells{{0, rows - 1}, {0, b.columns - 1}}
	switch {
	case row < 0 && column >= 0 && int(column) < b.columns:
		cells.columns = {int(column), int(column)}
	case column < 0 && row >= 0 && int(row) < rows:
		cells.rows = {int(row), int(row)}
	case:
		return false
	}
	// A column from its end back to the header, which is laid out and
	// has the caret then: a caret in the last row is a layout of all of
	// the rows of the table, a third of a second for 20,000 of them.
	select_cells(ctx, block, cells, cells.columns[0] == cells.columns[1])
	return true
}

// See the header.
@(export)
mdcore_table_op :: proc "c" (handle: rawptr, id, row, column: c.long, op: document.Table_Op) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if ctx.caret < 0 {
		return false
	}
	block := keyed_block_number(ctx, id, .Table) or_return
	start, end, text, to_row, to_column := document.table_op_edit(&ctx.doc, block, op, int(row), int(column)) or_return
	defer delete(text)
	command(ctx, .Other)
	defer command_end(ctx)
	change_source_held(ctx, text, [2]int{start, end}, start)
	// A table that went (its last row) has no block any more; one that
	// stays has the block number that it had.
	if to_row < 0 {
		caret_to_place(ctx)
		return true
	}
	caret_to_cell(ctx, block, to_row * document.block_at(&ctx.doc, block).columns + to_column)
	return true
}

// A view with a caret is an editor, which shows each alert open: the
// body of a closed one is text to change too (`layout.folds_show_all`).
// With each change of the caret, as the marks at it (`reveal_update`).
// The text that the reader is at stays where it is.
@(private)
folds_update :: proc(ctx: ^Ctx) {
	all := ctx.caret >= 0
	if !ctx.layout_valid {
		ctx.page.unfolded = all
		return
	}
	take_place(ctx)
	// An alert that was closing is closed, before the editor shows it
	// open: it is closed again in the reader.
	fold_slide_end(ctx)
	if layout.folds_show_all(&ctx.page, all) {
		layout.restore_place(&ctx.page, ctx.place)
		layout_changed(ctx)
	}
}

// See the header.
@(export)
mdcore_fold_toggle :: proc "c" (handle: rawptr, x, y: f64, slide: bool) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return false
	}
	title, on_title := layout.fold_at(&ctx.page, f32(x), shown_page_y(ctx, y))
	if !on_title {
		return false
	}
	fold_toggle_title(ctx, title, slide)
	return true
}

// See the header.
@(export)
mdcore_fold_toggle_block :: proc "c" (handle: rawptr, block: c.long, slide: bool) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid || block < 0 || int(block) >= ctx.doc.count || ctx.page.unfolded ||
	   !layout.folds(document.block_at(&ctx.doc, int(block))) {
		return false
	}
	fold_toggle_title(ctx, int(block), slide)
	return true
}

// Opens or closes the alert of a title block that folds, as a click on
// its title does.
@(private)
fold_toggle_title :: proc(ctx: ^Ctx, title: int, slide: bool) {
	// The alert gets another height: the text that the reader is at
	// stays where it is.
	take_place(ctx)
	// The alert is open while its body slides, in the two directions:
	// one that closes does it at the end of the slide (`fold_slide_end`).
	from: f64
	closing: bool
	if s, slides := ctx.fold_slide.?; slides && s.title == title && slide {
		// A click on the title whose alert slides: the slide goes back
		// from where it is, with no jump.
		from, closing = fold_open(s), !s.closing
	} else {
		// A slide of another alert is at its end now.
		fold_slide_end(ctx)
		closing = !layout.alert_closed(&ctx.page, title, document.block_at(&ctx.doc, title))
		from = closing ? 1 : 0
		if !closing || !slide {
			layout.fold_toggle(&ctx.page, title)
		}
	}
	if slide {
		layout.fold_body_lay(&ctx.page, title)
		if _, bottom, ok := layout.fold_body(&ctx.page, title); ok {
			ctx.fold_slide = Fold_Slide{title, time.tick_now(), closing, from}
			// The page below the body shows right below the title in
			// the frames of the slide: one height of the view of it has
			// its records, however high the body is.
			layout.lay_out(&ctx.page, bottom, bottom + f64(ctx.height), ctx.scroll)
		} else {
			// No body to slide (or too many blocks): the alert is as
			// the click asks at once.
			fold_slide_stop(ctx)
			if closing {
				fold_close(ctx, title)
			}
		}
	}
	layout.restore_place(&ctx.page, ctx.place)
	layout_changed(ctx)
}

// See the header.
@(export)
mdcore_fold_at :: proc "c" (handle: rawptr, x, y: f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return false
	}
	_, on_title := layout.fold_at(&ctx.page, f32(x), shown_page_y(ctx, y))
	return on_title
}

// How long the body of an alert takes to come into view after a click
// on its title, and to go out of view: what goes away is a little
// faster than what comes.
FOLD_OPEN_SECONDS :: 0.22
FOLD_CLOSE_SECONDS :: 0.18

// How much of the time of the slide of an alert is over, from 0 to 1.
@(private)
fold_time :: proc(s: Fold_Slide) -> f64 {
	seconds := s.closing ? FOLD_CLOSE_SECONDS : FOLD_OPEN_SECONDS
	return min(time.duration_seconds(time.tick_since(s.started)) / seconds, 1)
}

// No slide of the body of an alert from now on: the frames show the
// page as the layout has it. Gives the slide that ran.
@(private)
fold_slide_stop :: proc(ctx: ^Ctx) -> (slide: Fold_Slide, ok: bool) {
	slide, ok = ctx.fold_slide.?
	if ok {
		ctx.fold_slide = nil
		layout.fold_turn_end(&ctx.page)
		ctx.display_valid = false
	}
	return
}

// Closes the alert of a title block that is open and folds.
@(private)
fold_close :: proc(ctx: ^Ctx, title: int) {
	if title >= 0 && title < ctx.doc.count && !layout.alert_closed(&ctx.page, title, document.block_at(&ctx.doc, title)) {
		layout.fold_toggle(&ctx.page, title)
	}
}

// The slide of the body of an alert is at its end: an alert that was
// closing is closed now, with the text that the reader is at where it
// is. The caller took the reader's place. Also before the reader goes
// to a place of the page (a match of Find, a heading, a footnote),
// which can open that alert again.
@(private)
fold_slide_end :: proc(ctx: ^Ctx) {
	slide, slid := fold_slide_stop(ctx)
	if !slid {
		return
	}
	if slide.closing {
		fold_close(ctx, slide.title)
		layout.restore_place(&ctx.page, ctx.place)
	}
	// Also for an alert that opened: what the host has from the layout
	// was of a frame of the slide.
	layout_changed(ctx)
}

// How open the alert whose body slides shows now: from 0, closed, to 1,
// open. Very fast first and then slow (the fifth power: the page
// answers the click in the first frame, and comes to rest softly).
@(private)
fold_open :: proc(s: Fold_Slide) -> f64 {
	rest := 1 - fold_time(s)
	moved := 1 - rest * rest * rest * rest * rest
	target: f64 = s.closing ? 0 : 1
	return s.from + (target - s.from) * moved
}

// What a frame shows of the body of an alert that slides
// (`renderer.Slide`): the body comes into view from its top, and goes out
// of view from its end, and the page below it is right below what shows
// of it. Its text and its pictures show more as the alert opens. Nil
// for no slide. The frame after the time of the slide ends it, before
// its layout (`draw`).
@(private)
fold_frame :: proc(ctx: ^Ctx) -> Maybe(renderer.Slide) {
	top, cut, hidden, slides := fold_hidden(ctx)
	if !slides {
		return nil
	}
	scale := f64(ctx.scale)
	view := math.floor(ctx.scroll * scale)
	return renderer.Slide {
		cut = f32(math.round(cut * scale) - view),
		shift = f32(math.round(hidden * scale)),
		fade_top = f32(math.round(top * scale) - view),
		alpha = f32(fold_open(ctx.fold_slide.?)),
	}
}

// What the frames of a slide leave out of the page now: the heights
// from `cut` on, `hidden` of them. The page below that shows `hidden`
// higher. And where the body that slides starts (`top`). False with no
// slide.
@(private)
fold_hidden :: proc(ctx: ^Ctx) -> (top, cut, hidden: f64, ok: bool) {
	s := ctx.fold_slide.? or_return
	// The range of the body as the layout has it now: a frame can lay
	// out a part above it.
	bottom: f64
	top, bottom = layout.fold_body(&ctx.page, s.title) or_return
	hidden = (bottom - top) * (1 - fold_open(s))
	return top, bottom - hidden, hidden, true
}

@(private)
header_pinned :: proc(ctx: ^Ctx, y: f64) -> (pin: layout.Pinned_Header, ok: bool) {
	if ctx.plain_on || !ctx.layout_valid {
		return
	}
	pin = layout.table_pinned(&ctx.page, y) or_return
	_, cut, _, slides := fold_hidden(ctx)
	return pin, !slides || pin.y + f64(pin.height) <= cut
}

@(private)
header_frame :: proc(ctx: ^Ctx) -> Maybe(renderer.Header) {
	pin, pinned := header_pinned(ctx, ctx.scroll + ctx.top_inset)
	if !pinned {
		return nil
	}
	scale := f64(ctx.scale)
	view := math.floor(ctx.scroll * scale)
	top := math.round(pin.top * scale)
	height := math.round((pin.top + f64(pin.height)) * scale) - top
	y := math.round(ctx.top_inset * scale)
	if pin.y < ctx.scroll + ctx.top_inset {
		y = min(y, math.round((pin.y + f64(pin.height)) * scale) - view - height)
	}
	return renderer.Header{y = f32(y), height = f32(height), shift = f32(top - y - view)}
}

@(private)
header_page_y :: proc(ctx: ^Ctx, y: f64) -> (page_y: f64, on_header: bool) {
	pin, pinned := header_pinned(ctx, view_y(ctx))
	if !pinned || y < pin.y || y >= pin.y + f64(pin.height) {
		return y, false
	}
	return pin.top + y - pin.y, true
}

@(private)
shown_page_y :: proc(ctx: ^Ctx, y: f64) -> f64 {
	if at, on_header := header_page_y(ctx, y); on_header {
		return at
	}
	return fold_page_y(ctx, y)
}

@(export)
mdcore_shown_y :: proc "c" (handle: rawptr, y: f64) -> f64 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	return shown_page_y(ctx, y)
}

@(export)
mdcore_header_over :: proc "c" (handle: rawptr, y: f64) -> f64 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	pin, pinned := header_pinned(ctx, y)
	return pinned && y >= pin.top + f64(pin.height) ? f64(pin.height) : 0
}

// The height of the body that slides, 0 with no slide.
@(private)
fold_body_height :: proc(ctx: ^Ctx) -> f64 {
	top, cut, hidden, _ := fold_hidden(ctx)
	return cut + hidden - top
}

// Where the frames show something of the page that is `height` high at
// a height of the page, for a view of the host that goes with it: a
// slide moves what is below its cut. False for what the slide hides, or
// a part of it.
@(private)
fold_shown :: proc(ctx: ^Ctx, y, height: f64) -> (shown: f64, visible: bool) {
	_, cut, hidden, slides := fold_hidden(ctx)
	if !slides || y + height <= cut {
		return y, true
	}
	return y - hidden, y >= cut + hidden
}

// The height of the page that the frames show at a height of it, while a
// slide moves what is below its cut. For a pointer, `shown_page_y`.
@(private)
fold_page_y :: proc(ctx: ^Ctx, y: f64) -> f64 {
	_, cut, hidden, slides := fold_hidden(ctx)
	return slides && y >= cut ? y + hidden : y
}

// See the header.
@(export)
mdcore_caret_hidden :: proc "c" (handle: rawptr) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	return ctx.caret >= 0 && ctx.layout_valid && ctx.doc.count > 0 && layout.code_hides(&ctx.page, ctx.caret_at, ctx.caret_upstream)
}

// See the header.
@(export)
mdcore_forget_code_views :: proc "c" (handle: rawptr) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	ctx.table_edge = nil
	if !ctx.layout_valid {
		clear(&ctx.page.code_views)
		layout.table_views_clear(&ctx.page)
		return
	}
	take_place(ctx)
	if layout.code_views_forget(&ctx.page) {
		layout.restore_place(&ctx.page, ctx.place)
		layout_changed(ctx)
	}
}

// See the header. It never waits, as `mdcore_pointer_shape` does not.
@(export)
mdcore_heading_at :: proc "c" (handle: rawptr, y: f64) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	if !sync.try_lock(&ctx.lock) {
		return -2
	}
	defer sync.unlock(&ctx.lock)
	context.temp_allocator = ctx.temp
	if ctx.plain_valid {
		line, _ := source.line_at(&ctx.plain, y)
		start, _ := source.line_range(&ctx.plain, line)
		return c.long(document.heading_before(&ctx.doc, start))
	}
	// With no layout the answer is not known, as while a frame works.
	if !ctx.layout_valid {
		return -2
	}
	return c.long(layout.heading_at(&ctx.page, y))
}

// See the header.
@(export)
mdcore_heading_top :: proc "c" (handle: rawptr, index: c.long, y: ^f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if ctx.plain_on {
		y^ = plain_heading_top(ctx, int(index)) or_return
		return true
	}
	if !ctx.layout_valid {
		return false
	}
	// The reader's place, before a part gets another height.
	take_place(ctx)
	fold_slide_end(ctx)
	top, changed, ok := layout.heading_top(&ctx.page, int(index))
	if changed {
		layout_changed(ctx)
	}
	y^ = top
	return ok
}

// See the header.
@(export)
mdcore_anchor_top :: proc "c" (handle: rawptr, name: [^]u8, length: c.long, y: ^f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	name := string(name[:max(int(length), 0)])
	if ctx.plain_on {
		if !ctx.plain_valid {
			return false
		}
		tag, _ := document.named_place(&ctx.doc, name) or_return
		y^ = plain_line_top(ctx, tag)
		return true
	}
	if !ctx.layout_valid {
		return false
	}
	take_place(ctx)
	fold_slide_end(ctx)
	top, changed, ok := layout.anchor_top(&ctx.page, name)
	if changed {
		layout_changed(ctx)
	}
	y^ = top
	return ok
}

// See the header.
@(export)
mdcore_heading_tops :: proc "c" (handle: rawptr, out: [^]f64, capacity: c.long) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return 0
	}
	take_place(ctx)
	fold_slide_end(ctx)
	count, changed := layout.heading_tops(&ctx.page, out[:max(int(capacity), 0)])
	if changed {
		layout_changed(ctx)
	}
	return c.long(count)
}

// See the header.
@(export)
mdcore_note_at :: proc "c" (handle: rawptr, x, y: f64, number: ^c.long, definition: ^bool) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return false
	}
	found, is_definition := layout.note_at(&ctx.page, f32(x), shown_page_y(ctx, y)) or_return
	number^, definition^ = c.long(found), is_definition
	return true
}

// See the header.
@(export)
mdcore_note_text :: proc "c" (handle: rawptr, number: c.long, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	clear(&ctx.text_out)
	length^ = 0
	if !document.note_text(&ctx.doc, int(number), &ctx.text_out) {
		return nil
	}
	length^ = c.long(len(ctx.text_out))
	return raw_data(ctx.text_out)
}

// See the header.
@(export)
mdcore_note_top :: proc "c" (handle: rawptr, number, reference: c.long, y: ^f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return false
	}
	// The reader's place, before a part gets another height.
	take_place(ctx)
	fold_slide_end(ctx)
	top: f64
	changed, ok: bool
	if reference == 0 {
		top, changed, ok = layout.note_top(&ctx.page, int(number))
	} else {
		block := document.note_block(&ctx.doc, int(number), int(reference)) or_return
		top, changed, ok = layout.block_top(&ctx.page, block)
	}
	if changed {
		layout_changed(ctx)
	}
	y^ = top
	return ok
}

// See the header.
@(export)
mdcore_find :: proc "c" (handle: rawptr, query: [^]u8, length: c.long, word_start, backwards, bounce: bool, index, total: ^c.long, top, height: ^f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	index^, total^ = 0, 0
	asked := query[:max(int(length), 0)]
	needle := document.find_needle(asked, context.temp_allocator)
	if ctx.plain_on {
		return plain_find(ctx, asked, needle, word_start, backwards, bounce, index, total, top, height)
	}
	// The same text as it was given: one with other large letters is a
	// new text, which stays at the match that the reader is at.
	same := string(asked) == string(ctx.find_query) && word_start == ctx.find_word_start
	if same {
		// The same text again: a step from the match that the reader is
		// at. After a change that took that match away, the reader is
		// at the one after it by now.
		had := ctx.find_active >= 0
		find_refresh(ctx)
		gone := ctx.find_unseen
		ctx.find_unseen = false
		ctx.display_valid = false
		count := len(ctx.find_matches)
		if count == 0 {
			return false
		}
		if !had || ctx.find_active < 0 {
			find_go(ctx, find_first(ctx, backwards))
		} else {
			find_go(ctx, find_step(ctx.find_active, count, gone, backwards))
		}
	} else {
		// A new text. The reader stays at the match that they are at
		// when the new text is there too (one more letter is typed);
		// else the match is the first one from the top of the view.
		// That match, in the text as it is now.
		find_refresh(ctx)
		was, had := ctx.find_at, ctx.find_active >= 0
		find_set(ctx, asked, needle, word_start)
		document.find_all(&ctx.doc, ctx.find_needle, word_start, &ctx.find_matches)
		ctx.display_valid = false
		count := len(ctx.find_matches)
		if count == 0 {
			return false
		}
		stay := -1
		if had {
			if at := document.match_from(ctx.find_matches[:], was); at < count && find_starts(ctx.find_matches[at], was) {
				stay = at
			}
		}
		find_go(ctx, stay >= 0 ? stay : find_first(ctx, backwards))
	}
	m := ctx.find_matches[ctx.find_active]
	count := len(ctx.find_matches)
	index^, total^ = c.long(ctx.find_active + 1), c.long(count)
	if !ctx.layout_valid {
		return false
	}
	// The reader's place, before a part gets another height.
	take_place(ctx)
	fold_slide_end(ctx)
	// A match in the body of a closed alert: the alert opens for it.
	if layout.fold_reveal(&ctx.page, int(m.block)) {
		layout.restore_place(&ctx.page, ctx.place)
		layout_changed(ctx)
	}
	_, y, line, placed := layout.caret_y(&ctx.page, ctx.find_at, false)
	if !placed {
		if layout.lay_out_block(&ctx.page, int(m.block)) {
			layout_changed(ctx)
		}
		_, y, line, placed = layout.caret_y(&ctx.page, ctx.find_at, false)
	}
	// A match in the code of a figure (a diagram) that shows its drawing
	// has no line: the view goes to the figure.
	if !placed {
		y, line = layout.figure_y(&ctx.page, int(m.block)) or_return
	}
	top^, height^ = y, f64(line)
	// A match in a long line of code: its block moves sideways for it to
	// show, its end and then its start (the start, in a match wider than
	// the card).
	end := document.Address{block = int(m.block), cell = int(m.cell), byte = int(m.end)}
	moved := layout.code_reveal(&ctx.page, end, true)
	moved += layout.code_reveal(&ctx.page, ctx.find_at, false)
	if moved != 0 {
		layout_changed(ctx)
	}
	// A call with no bounce ends the one that runs: the next frame takes
	// its quads away.
	ctx.find_bounce = bounce
	if bounce {
		ctx.find_bounced = time.tick_now()
	}
	return true
}

// A step from the match that the reader is at, of `count` matches, and
// from the last one to the first. `gone`: a change took the match of
// the reader out, and they are at the one after it by now, which they
// did not step to: a step forward stays at it.
@(private)
find_step :: proc(active, count: int, gone, backwards: bool) -> int {
	if gone {
		return backwards ? (active + count - 1) % count : active
	}
	return (active + (backwards ? count - 1 : 1)) % count
}

// The text that Find looks for is another one: the matches of the page
// of the text of before go. The caller finds the new ones, of the view
// that shows; the switch to the other view finds the ones of that view
// (`mdcore_set_source_mode`).
@(private)
find_set :: proc(ctx: ^Ctx, asked, needle: []u8, word_start: bool) {
	delete(ctx.find_needle)
	delete(ctx.find_query)
	ctx.find_needle = slice.clone(needle)
	ctx.find_query = slice.clone(asked)
	ctx.find_word_start = word_start
	clear(&ctx.find_matches)
	if len(needle) == 0 {
		// The search is over: its list of matches goes, which can
		// be large (16 bytes for each match).
		shrink(&ctx.find_matches)
	}
	ctx.find_active, ctx.find_stale, ctx.find_source, ctx.find_gone, ctx.find_unseen = -1, false, -1, false, false
}

// The bounce of the match that the view went to, as the find indicator of
// the system has it: the match with its highlight grows to
// `BOUNCE_SCALE` of its size and comes back, in `BOUNCE_SECONDS`, over a
// small shadow. It is drawn over the page: a copy of the glyphs of the
// match, dark on the color of the match, in a list of its own for the
// frames of the bounce (`renderer.set_overlay`), so the display list is
// as it is. The host draws those frames (mdcore_animates).
BOUNCE_SECONDS :: 0.12
BOUNCE_SCALE :: 1.25
BOUNCE_MARGIN :: [2]f32{2, 1} // points: the highlight is that much larger than the text
BOUNCE_RADIUS :: 3 // points
BOUNCE_TEXT :: base.Color{0x1d, 0x1d, 0x1f, 255}
BOUNCE_SHADOW :: base.Color{0, 0, 0, 51}

@(private)
bounce_show :: proc(ctx: ^Ctx) {
	clear(&ctx.bounce_quads)
	at := f32(time.duration_seconds(time.tick_since(ctx.find_bounced)) / BOUNCE_SECONDS)
	has_match := ctx.find_active >= 0 && ctx.find_active < len(ctx.find_matches) && !ctx.find_stale
	if ctx.plain_on {
		has_match = ctx.plain_valid && ctx.plain_find_active >= 0
	}
	if !ctx.find_bounce || at >= 1 || !has_match {
		ctx.find_bounce, ctx.bounce_shown = false, false
		renderer.set_overlay(&ctx.gpu, nil)
		return
	}
	grown := 1 + (BOUNCE_SCALE - 1) * (at < 0.5 ? at * 2 : (1 - at) * 2)
	lines := make([dynamic]base.Quad, context.temp_allocator)
	if ctx.plain_on {
		source.find_quads(&ctx.plain, ctx.plain_find[ctx.plain_find_active:][:1], 0, ctx.shown_y0, ctx.shown_y1, ctx.scale, ctx.origin_px, &lines)
	} else {
		layout.find_quads(&ctx.page, ctx.find_matches[ctx.find_active:][:1], 0, ctx.shown_y0, ctx.shown_y1, ctx.scale, ctx.origin_px, &lines)
	}
	margin := BOUNCE_MARGIN * ctx.scale
	for line in lines {
		center := line.pos + line.size / 2
		scaled :: proc(q: base.Quad, center: [2]f32, by: f32) -> base.Quad {
			q := q
			q.pos = center + (q.pos - center) * by
			q.size *= by
			return q
		}
		highlight := line
		highlight.pos -= margin
		highlight.size += 2 * margin
		highlight.uv = {BOUNCE_RADIUS * ctx.scale * grown, 0}
		shadow := highlight
		shadow.pos += {-ctx.scale / 2, ctx.scale / 2}
		shadow.size += {ctx.scale, ctx.scale}
		shadow.color = BOUNCE_SHADOW
		append(&ctx.bounce_quads, scaled(shadow, center, grown), scaled(highlight, center, grown))
		for glyph in ctx.glyphs {
			middle := glyph.pos + glyph.size / 2
			if glyph.kind == .Rect || middle.x < line.pos.x || middle.x > line.pos.x + line.size.x || middle.y < line.pos.y || middle.y > line.pos.y + line.size.y {
				continue
			}
			copy := scaled(glyph, center, grown)
			if copy.kind == .Gray_Glyph {
				copy.color = BOUNCE_TEXT
			}
			append(&ctx.bounce_quads, copy)
		}
	}
	ctx.bounce_shown = true
	renderer.set_overlay(&ctx.gpu, ctx.bounce_quads[:])
}

// See the header.
@(export)
mdcore_animates :: proc "c" (handle: rawptr) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	// Only for a view that draws: with no layout no frame ends the bounce
	// or the slide.
	return (ctx.layout_valid || ctx.plain_valid) && (ctx.find_bounce || ctx.bounce_shown || ctx.fold_slide != nil)
}

// The match that a search starts at: the first one at or after the first
// line of the view, or backwards the one before it.
@(private)
find_first :: proc(ctx: ^Ctx, backwards: bool) -> int {
	take_place(ctx)
	from := ctx.place.known ? ctx.place.place.at : document.Address{}
	from.empty, from.spaces = 0, 0
	count := len(ctx.find_matches)
	next := document.match_from(ctx.find_matches[:], from)
	return (backwards ? next + count - 1 : next) % count
}

@(export)
mdcore_find_rects :: proc "c" (handle: rawptr, active: bool, top, bottom: f64, out: [^]Host_Rect, capacity: c.long) -> c.long {
	PARTS :: 8
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if ctx.plain_on || !ctx.layout_valid {
		return 0
	}
	find_refresh(ctx)
	matches := ctx.find_matches[:]
	if active {
		if ctx.find_active < 0 {
			return 0
		}
		matches = matches[ctx.find_active:][:1]
	}
	quads := make([dynamic]base.Quad, context.temp_allocator)
	from := math.floor(top)
	layout.find_quads(&ctx.page, matches, -1, top, bottom, PARTS, from * PARTS, &quads)
	for q, i in quads[:min(len(quads), max(int(capacity), 0))] {
		out[i] = {f64(q.pos.x) / PARTS, from + f64(q.pos.y) / PARTS, f64(q.size.x) / PARTS, f64(q.size.y) / PARTS}
	}
	return c.long(len(quads))
}

@(export)
mdcore_front_rows_rect :: proc "c" (handle: rawptr, out: ^Host_Rect) -> bool {
	PARTS :: 8
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	quads := make([dynamic]base.Quad, context.temp_allocator)
	if ctx.layout_valid && !ctx.plain_on {
		layout.panel_rows_quad(&ctx.page, ctx.front_rows[0], ctx.front_rows[1], PARTS, 0, &quads)
	}
	if len(quads) == 0 {
		return false
	}
	q := quads[0]
	out^ = {f64(q.pos.x) / PARTS, f64(q.pos.y) / PARTS, f64(q.size.x) / PARTS, f64(q.size.y) / PARTS}
	return true
}

// See the header.
@(export)
mdcore_find_count :: proc "c" (handle: rawptr, index, total: ^c.long) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if ctx.plain_on {
		index^, total^ = c.long(ctx.plain_find_active + 1), c.long(len(ctx.plain_find))
		return
	}
	find_refresh(ctx)
	index^, total^ = c.long(ctx.find_active + 1), c.long(len(ctx.find_matches))
}

// phase 0 = mouse down, 1 = drag. x and y are points in document space.
@(export)
mdcore_mouse :: proc "c" (handle: rawptr, x, y: f64, phase: c.int) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	// The caret goes with a drag, and its place is a look at the source.
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	history.seal(&ctx.history)
	if ctx.plain_on {
		plain_mouse(ctx, x, y, int(phase))
		return
	}
	at_y, on_header := header_page_y(ctx, y)
	if phase != 1 {
		ctx.header_press = on_header
	} else if !ctx.header_press {
		at_y = y
	}
	if phase != 1 {
		ctx.front_press = nil
		had_rows := ctx.front_rows != {}
		ctx.front_rows = {}
		if row, in_panel := layout.panel_row_at(&ctx.page, f32(x), y); in_panel && ctx.layout_valid {
			// A press in the panel of front matter: a drag from here
			// selects rows (`front_drag`), and a click selects nothing.
			ctx.front_press = row
			ctx.mouse_down, ctx.mouse_dragged = {x, y}, false
			ctx.unit, ctx.press = nil, nil
			ctx.selection = {}
			show_selection(ctx)
			reveal_update(ctx)
			return
		}
		if had_rows {
			show_selection(ctx)
		}
		// The second and the third click of a double or a triple click
		// select at the first one.
		again := phase >= 2 && abs(x - ctx.mouse_down.x) + abs(y - ctx.mouse_down.y) < MOUSE_SLOP
		ctx.mouse_down, ctx.mouse_dragged = {x, y}, false
		ctx.unit = nil
		if !again {
			ctx.press = nil
			// As a caret finds it: the empty line of a code block is that
			// line, not the nearest text (`layout.hit_test`).
			if at, _, found := layout.caret_hit(&ctx.page, f32(x), at_y); found {
				ctx.press = Press{at, -1}
			}
		}
		if phase >= 2 {
			at, found := press_address(ctx)
			if !found {
				at, _, found = layout.caret_hit(&ctx.page, f32(x), at_y)
			}
			if found {
				if first, last, selected := select_unit_at(ctx, at, phase == 3); selected {
					ctx.unit = Unit{range = {first, last}, lines = phase == 3, last = {block = -1}}
				}
			}
			return
		}
	} else if !ctx.mouse_dragged {
		if abs(x - ctx.mouse_down.x) + abs(y - ctx.mouse_down.y) < MOUSE_SLOP {
			return
		}
		ctx.mouse_dragged = true
	}
	if phase == 1 && ctx.unit == nil && front_drag(ctx, x, y) {
		return
	}
	if unit, held := ctx.unit.?; held {
		// A drag after a double or a triple click: whole words or lines
		// from the first one to the one at the pointer. Nothing to do
		// while the pointer is at the same place (the timer of a drag).
		at, _, hit := layout.caret_hit(&ctx.page, f32(x), at_y)
		if !hit || at == unit.last {
			return
		}
		unit.last = at
		ctx.unit = unit
		from, to, found := document.select_unit(&ctx.doc, at, unit.lines)
		if !found {
			from, to = at, at
		}
		switch {
		case document.before(from, unit.range[0]):
			select_between(ctx, unit.range[1], from)
		case document.before(unit.range[1], to):
			select_between(ctx, unit.range[0], to)
		case:
			select_between(ctx, unit.range[0], unit.range[1])
		}
		return
	}
	if phase != 0 && ctx.caret >= 0 {
		// The caret of an editor is the end of the selection that
		// moves: the next key goes on from there. Its place is the one
		// that a click at the point gives. Not at a place where the
		// source has no room for text; the caret then stays.
		pos, upstream, hit := layout.caret_hit(&ctx.page, f32(x), at_y)
		if !hit {
			return
		}
		if stop, placed := stop_at(ctx, pos); placed {
			upstream &&= stop.at == pos
			if stop.at != ctx.caret_at || upstream != ctx.caret_upstream || !ctx.selection.active {
				set_caret(ctx, stop, upstream, ctx.selection.active ? ctx.selection.anchor : stop.at)
				reveal_update(ctx)
			} else {
				stop_delete(stop)
			}
		}
		return
	}
	pos, ok := layout.hit_test(&ctx.page, f32(x), at_y)
	if phase == 0 && ctx.caret >= 0 {
		// In Edit Mode the start of a drag is where a click puts the
		// caret, also in a cell of a table with no text, which has no
		// line for `hit_test`.
		pos, _, ok = layout.caret_hit(&ctx.page, f32(x), at_y)
	}
	if !ok {
		return
	}
	if phase == 0 {
		ctx.selection.anchor = pos
	}
	ctx.selection.focus = pos
	ctx.selection.active = true
	ctx.selection.all = false
	show_selection(ctx)
}

// Selects the word or the line at a place (`document.select_unit`).
// With nothing there, the selection stays. The ends are the ones that
// the selection has after it: with marks that hide now, the text is
// another one.
@(private)
select_unit_at :: proc(ctx: ^Ctx, at: document.Address, lines: bool) -> (first, last: document.Address, ok: bool) {
	from, to := document.select_unit(&ctx.doc, at, lines) or_return
	select_between(ctx, from, to)
	return document.selection_range(ctx.selection)
}

// The address of the text now at the press of a click.
@(private)
press_address :: proc(ctx: ^Ctx) -> (at: document.Address, ok: bool) {
	press := ctx.press.? or_return
	offset := press.offset
	if offset < 0 {
		return press.at, true
	}
	if offset > len(ctx.doc.source) {
		return
	}
	block := document.block_at_offset(&ctx.doc, offset)
	if block < 0 || block >= ctx.doc.count {
		return
	}
	places := document.block_map(&ctx.doc, block)
	defer delete(places)
	return document.address_for(&ctx.doc, places[:], block, offset), true
}

// Selects from `anchor` to `focus`. A view with a caret has it at the
// focus, and the marks that hide with text selected hide.
@(private)
select_between :: proc(ctx: ^Ctx, anchor, focus: document.Address) {
	ctx.selection = {anchor = anchor, focus = focus, active = true}
	front_rows_end(ctx)
	// The caret of an editor is the end of the selection, so the next
	// key with the selection goes on from there.
	if ctx.caret >= 0 {
		if stop, ok := stop_from(ctx, focus, document.before(focus, anchor)); ok {
			ctx.select_from = nil
			set_caret(ctx, stop, false, anchor)
		}
	}
	reveal_update(ctx)
	show_selection(ctx)
}

// See the header.
@(export)
mdcore_select_word :: proc "c" (handle: rawptr, x, y: f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	history.seal(&ctx.history)
	if ctx.plain_on {
		return plain_select_word(ctx, x, y)
	}
	if row, in_panel := layout.panel_row_at(&ctx.page, f32(x), y); in_panel && row >= ctx.front_rows[0] && row < ctx.front_rows[1] {
		// Selected rows of the panel that have the place stay.
		return true
	}
	y := shown_page_y(ctx, y)
	at, upstream, hit := layout.caret_hit(&ctx.page, f32(x), y)
	if hit {
		// A selection that has the place stays.
		if from, to, selected := document.selection_range(ctx.selection); selected && !document.before(at, from) && !document.before(to, at) {
			return true
		}
		if from, to, on := word_under(ctx, at, x, y); on {
			select_between(ctx, from, to)
			return true
		}
	}
	// At no word and outside the selection: the selection ends, as with
	// a click there, so the menu is not for text away from the point.
	if ctx.caret < 0 {
		ctx.selection = {}
		front_rows_end(ctx)
		show_selection(ctx)
	} else if hit {
		if stop, placed := stop_at(ctx, at); placed {
			caret_put(ctx, stop, at, upstream)
		}
	}
	_, _, selected := document.selection_range(ctx.selection)
	return selected
}

// The word at a place, when the point is on it: the place nearest to a
// point after the end of a line, or below a short last line, is at a
// word too. Only a word: no space and no sign alone.
@(private)
word_under :: proc(ctx: ^Ctx, at: document.Address, x, y: f64) -> (from, to: document.Address, ok: bool) {
	from, to = document.select_unit(&ctx.doc, at, false) or_return
	_, _, word := document.word_bytes(document.text_at(&ctx.doc, at).bytes[:], at.byte)
	if !word || !ctx.layout_valid {
		return
	}
	// The point is on a character of the word beside the place: on its
	// line, between its two ends. A word can go on over two lines.
	if next, more := document.step(&ctx.doc, at, .Character, true); more && !document.before(to, next) && on_character(ctx, at, next, x, y) {
		return from, to, true
	}
	if back, more := document.step(&ctx.doc, at, .Character, false); more && !document.before(back, from) && on_character(ctx, back, at, x, y) {
		return from, to, true
	}
	return
}

// True when a point is on the character between two places of a line;
// in right-to-left text its start is its right end.
@(private)
on_character :: proc(ctx: ^Ctx, start, end: document.Address, x, y: f64) -> bool {
	sx, sy, sh, ex, ey, eh: f64
	if !bar_rect(ctx, start, false, &sx, &sy, &sh) || !bar_rect(ctx, end, true, &ex, &ey, &eh) || sy != ey {
		return false
	}
	return x >= min(sx, ex) && x <= max(sx, ex) && y >= sy && y <= sy + sh
}

// See the header.
@(export)
mdcore_has_selection :: proc "c" (handle: rawptr) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if ctx.plain_on {
		_, _, selected := plain_selected(ctx)
		return selected
	}
	_, _, selected := document.selection_range(ctx.selection)
	return selected || front_rows_selected(ctx)
}

@(export)
mdcore_select_all :: proc "c" (handle: rawptr) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	// The caret goes to the end of the selection: a look at the source.
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	if ctx.plain_on {
		// All of the text, but a byte order mark, which is no text.
		if ctx.plain_caret >= 0 {
			plain_select(ctx, document.bom_size(ctx.doc.source), len(ctx.doc.source))
		}
		return
	}
	select_all_held(ctx)
}

// Select All of the page. The caller holds the two locks.
@(private)
select_all_held :: proc(ctx: ^Ctx) {
	ctx.selection = document.select_all(&ctx.doc)
	// Its highlight is made with the next frame (`select_between` makes
	// it now: for all of a long document that is 0.7 ms more).
	ctx.display_valid = false
	if ctx.caret >= 0 && ctx.selection.active {
		// The caret of an editor is the end of the selection, so the
		// next key with the selection goes on from there.
		if stop, ok := stop_from(ctx, ctx.selection.focus, false); ok {
			set_caret(ctx, stop, false, ctx.selection.anchor)
			ctx.selection.all = true
		}
	}
	// The panel of front matter too, as a copy of all has it.
	ctx.front_rows = {0, ctx.layout_valid ? len(ctx.page.panel.rows) : 0}
	reveal_update(ctx)
}

// The selected text as UTF-8. The pointer is valid until the next call.
@(export)
mdcore_selection_text :: proc "c" (handle: rawptr, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	clear(&ctx.clipboard)
	if ctx.plain_on {
		plain_copy(ctx)
	} else {
		layout.selection_text(&ctx.page, &ctx.doc, ctx.style, ctx.selection, &ctx.clipboard)
		front_rows_copy(ctx)
	}
	length^ = c.long(len(ctx.clipboard))
	return raw_data(ctx.clipboard)
}

// The Markdown source of the selected text, for a copy in Edit Mode
// (`document.copy_range`). The pointer is valid until the next call.
@(export)
mdcore_selection_source :: proc "c" (handle: rawptr, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	return source_copy(cast(^Ctx)handle, document.selection_source, length)
}

// What a copy in Read mode gives for the selection, as the web reader
// copies (`document.reader_copy`). The pointer is valid until the next
// call.
@(export)
mdcore_selection_reader_copy :: proc "c" (handle: rawptr, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	return source_copy(cast(^Ctx)handle, document.selection_reader_copy, length)
}

// Fills the clipboard buffer with a copy of the selection that reads the
// source, and gives it to the host.
@(private = "file")
source_copy :: proc(ctx: ^Ctx, fill: proc(^document.Document, document.Selection, ^[dynamic]u8), length: ^c.long) -> [^]u8 {
	context.temp_allocator = ctx.temp
	// A look at the source.
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	clear(&ctx.clipboard)
	if ctx.plain_on {
		plain_copy(ctx)
	} else {
		fill(&ctx.doc, ctx.selection, &ctx.clipboard)
		front_rows_copy(ctx)
	}
	length^ = c.long(len(ctx.clipboard))
	return raw_data(ctx.clipboard)
}

// Puts the source of the selected rows of the panel before the copy of
// the text. A copy of all of the text has all of the front matter
// (`document.reader_copy`): the rows are in its place then, but for all
// of the rows that show (Select All, also with the panel closed).
@(private = "file")
front_rows_copy :: proc(ctx: ^Ctx) {
	rows := layout.panel_rows_source(&ctx.page, ctx.front_rows[0], ctx.front_rows[1])
	if len(rows) == 0 {
		return
	}
	panel := ctx.page.panel.source
	if all := panel[document.bom_size(panel):]; len(all) > 0 && bytes.has_prefix(ctx.clipboard[:], all) {
		if ctx.front_rows == {0, len(ctx.page.panel.rows)} {
			return
		}
		remove_range(&ctx.clipboard, 0, len(all))
	}
	inject_at(&ctx.clipboard, 0, ..rows)
}

// See the header: an SVG drawing that the core draws itself.
@(export)
mdcore_svg_open :: proc "c" (bytes: [^]u8, length: c.long) -> rawptr {
	context = base.core_context()
	if bytes == nil || length <= 0 {
		return nil
	}
	drawing, ok := svg.open(bytes[:length])
	return ok ? rawptr(drawing) : nil
}

// See the header.
@(export)
mdcore_svg_info :: proc "c" (handle: rawptr, width, height, duration: ^f64, repeats: ^bool) {
	drawing := cast(^svg.Svg)handle
	width^, height^ = drawing.size[0], drawing.size[1]
	duration^, repeats^ = drawing.duration, drawing.repeats
}

// See the header.
@(export)
mdcore_svg_draw :: proc "c" (handle: rawptr, time: f64, width, height: c.long, pixels: [^]u8, bytes_per_row: c.long) -> bool {
	context = base.core_context()
	return svg.draw(cast(^svg.Svg)handle, time, int(width), int(height), pixels, int(bytes_per_row))
}

// See the header.
@(export)
mdcore_svg_state :: proc "c" (handle: rawptr, time: f64) -> u64 {
	context = base.core_context()
	return svg.state(cast(^svg.Svg)handle, time)
}

// See the header.
@(export)
mdcore_svg_close :: proc "c" (handle: rawptr) {
	context = base.core_context()
	svg.close(cast(^svg.Svg)handle)
}

// The words of the messages of figures that failed, from the host: the
// same fields as `mdcore_figure_messages` in the header. A null one keeps
// the English words.
Host_Messages :: struct {
	other, unsupported, syntax, semantic, limit, empty: cstring,
	position:                                          cstring,
	details:                                           cstring,
}

// See the header.
@(export)
mdcore_set_figure_messages :: proc "c" (handle: rawptr, words: ^Host_Messages) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	given := [?]cstring{words.other, words.unsupported, words.syntax, words.semantic, words.limit, words.empty, words.position, words.details}
	english := extension.MESSAGES
	fallback := [?]string{english.kinds[.Other], english.kinds[.Unsupported], english.kinds[.Syntax], english.kinds[.Semantic], english.kinds[.Limit], english.kinds[.Empty], english.position, english.details}
	// All of them in one piece of memory: the strings are slices of it.
	clear(&ctx.words_bytes)
	ends: [len(given)]int
	for word, i in given {
		append(&ctx.words_bytes, word != nil ? string(word) : fallback[i])
		ends[i] = len(ctx.words_bytes)
	}
	piece :: proc(bytes: []u8, ends: []int, i: int) -> string {
		return string(bytes[i > 0 ? ends[i - 1] : 0:ends[i]])
	}
	b := ctx.words_bytes[:]
	ctx.words = {
		kinds = {.Other = piece(b, ends[:], 0), .Unsupported = piece(b, ends[:], 1), .Syntax = piece(b, ends[:], 2), .Semantic = piece(b, ends[:], 3), .Limit = piece(b, ends[:], 4), .Empty = piece(b, ends[:], 5)},
		position = piece(b, ends[:], 6),
		details = piece(b, ends[:], 7),
	}
	// The messages that show have other words: a new layout.
	take_place(ctx)
	ctx.layout_valid = false
}

@(private)
clear_alert_titles :: proc(page: ^layout.Layout) {
	for tag, title in page.alert_titles {
		delete(tag)
		delete(title)
	}
	clear(&page.alert_titles)
}

@(export)
mdcore_set_alert_titles :: proc "c" (handle: rawptr, pairs: [^]cstring, count: c.long) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	clear_alert_titles(&ctx.page)
	for i in 0 ..< count {
		tag, title := pairs[i * 2], pairs[i * 2 + 1]
		if tag != nil && title != nil {
			ctx.page.alert_titles[strings.clone(string(tag))] = strings.clone(string(title))
		}
	}
	take_place(ctx)
	ctx.layout_valid = false
}

// A figure for the host: the number of its block, its frame in the space
// of the page, and its zoom in percent.
Host_Figure :: struct {
	block:                c.long,
	x, y, width, height:  f64,
	percent:              c.long,
}

@(private)
host_figure :: proc(ctx: ^Ctx, block: int, lay: bool, out: ^Host_Figure) -> bool {
	frame, _, ok := layout.figure_place(&ctx.page, block, lay)
	if !ok {
		return false
	}
	if out != nil {
		out^ = {c.long(block), frame[0], frame[1], frame[2], frame[3], c.long(layout.figure_percent(&ctx.page, block))}
	}
	return true
}

// The records of the block of a figure, with the text at the reader's
// view kept where it is when its part gets its real height.
@(private)
figure_lay_out :: proc(ctx: ^Ctx, block: int) {
	if block < 0 || block >= ctx.doc.count {
		return
	}
	take_place(ctx)
	if layout.lay_out_block(&ctx.page, block, view_y(ctx)) {
		layout_changed(ctx)
	}
}

// See the header. It never waits, as `mdcore_code_block_at` does not.
@(export)
mdcore_figure_at :: proc "c" (handle: rawptr, x, y: f64, out: ^Host_Figure) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	if !sync.try_lock(&ctx.lock) {
		return -1
	}
	defer release(ctx)
	context.temp_allocator = ctx.temp
	if !ctx.layout_valid {
		return -1
	}
	block, on := layout.figure_at(&ctx.page, f32(x), shown_page_y(ctx, y))
	return on && host_figure(ctx, block, false, out) ? 1 : 0
}

// See the header.
@(export)
mdcore_figure_place :: proc "c" (handle: rawptr, block: c.long, out: ^Host_Figure) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return false
	}
	figure_lay_out(ctx, int(block))
	return host_figure(ctx, int(block), false, out)
}

// See the header.
@(export)
mdcore_figure_zoom :: proc "c" (handle: rawptr, block: c.long, factor, x, y: f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return false
	}
	figure_lay_out(ctx, int(block))
	changed := layout.figure_zoom(&ctx.page, int(block), f32(factor), f32(x), y)
	// A zoom back to 100 % frees its picture.
	free_gone(ctx)
	if changed {
		ctx.display_valid = false
	}
	return changed
}

// See the header.
@(export)
mdcore_figure_pan :: proc "c" (handle: rawptr, block: c.long, dx, dy: f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return false
	}
	figure_lay_out(ctx, int(block))
	moved := layout.figure_pan(&ctx.page, int(block), f32(dx), f32(dy))
	free_gone(ctx)
	if moved {
		ctx.display_valid = false
	}
	return moved
}

// See the header.
@(export)
mdcore_figure_reset :: proc "c" (handle: rawptr, block: c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !layout.figure_unzoom(&ctx.page, int(block)) {
		return false
	}
	free_gone(ctx)
	ctx.display_valid = false
	return true
}

// See the header.
@(export)
mdcore_figure_source :: proc "c" (handle: rawptr, block: c.long, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	clear(&ctx.text_out)
	if int(block) >= 0 && int(block) < ctx.doc.count {
		b := document.block_at(&ctx.doc, int(block))
		if b.kind == .Code && b.figure != 0 {
			// As the web page copies it: no white space at its end.
			append(&ctx.text_out, strings.trim_right_space(string(b.text.bytes)))
		}
	}
	return out_bytes(&ctx.text_out, length)
}

// See the header.
@(export)
mdcore_figure_markup :: proc "c" (handle: rawptr, block: c.long, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	clear(&ctx.text_out)
	append(&ctx.text_out, layout.figure_markup(&ctx.page, int(block)))
	return out_bytes(&ctx.text_out, length)
}

// See the header.
@(export)
mdcore_figure_picture :: proc "c" (handle: rawptr, block: c.long, cg: rawptr, width, height: ^f64) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	// The places of the figures are of the last layout.
	if !ctx.layout_valid {
		return false
	}
	markup, w, h, ok := layout.figure_drawing(&ctx.page, int(block))
	if !ok {
		return false
	}
	width^, height^ = f64(w), f64(h)
	return cg == nil || renderer.figure_draw(cg, {markup, 0, 0, w, h})
}

// See the header.
@(export)
mdcore_formula_svg :: proc "c" (handle: rawptr, block, cell, from: c.long, width, height, depth: ^f64, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	defer free_all(context.temp_allocator)
	clear(&ctx.svg_out)
	t := document.text_at(&ctx.doc, {block = int(block), cell = int(cell)})
	if t == nil {
		return out_bytes(&ctx.svg_out, length)
	}
	for span in t.spans {
		if span.start != int(from) {
			continue
		}
		target, is_formula := document.formula_target(&ctx.doc, span)
		ops := make([dynamic]layout.Paper_Op, context.temp_allocator)
		if !is_formula {
			break
		}
		w, h, d, ok := layout.formula_picture(&ctx.page, target, &ops)
		if !ok {
			break
		}
		em := f32(layout.PICTURE_EM)
		// Into the memory of the output, which keeps its room.
		out := strings.Builder{ctx.svg_out}
		renderer.ops_svg(ops[:], w * em, (h + d) * em, &out)
		ctx.svg_out = out.buf
		width^, height^, depth^ = f64(w), f64(h), f64(d)
		break
	}
	return out_bytes(&ctx.svg_out, length)
}

// The bytes of an output for the host, with their length; null for
// none.
@(private)
out_bytes :: proc(out: ^[dynamic]u8, length: ^c.long) -> [^]u8 {
	length^ = c.long(len(out))
	if len(out) == 0 {
		return nil
	}
	return raw_data(out^)
}
