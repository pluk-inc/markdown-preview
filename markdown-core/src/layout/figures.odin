package layout

import "core:sync"
import "../base"
import "../document"
import "../extension"
import "../svg"
import "../text"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:strings"
import "core:time"

// Figures: a fenced code block of a language that an extension draws
// (`Shape.figure`, "mermaid") shows as its figure (a diagram) in the
// place of the card of its code, as the web page shows it: a frame of
// the width of the text with a thin line around it and no background,
// and in it the drawing in the middle, at its own size, smaller when the
// frame is narrower than the drawing and its padding, never larger. The
// frame is as high as the drawing with its padding, and no higher than
// `FIGURE_MOST`. Read mode and Edit Mode show it the same; with the
// caret in its lines the block is code (`Shape.as_code`), as a block of
// HTML is its source there (a decision of the maintainer for raw HTML,
// which a diagram follows).
//
// The figure is made while its block is laid out: the extension gives its
// size at once. It is kept with the pictures of the owner (`Pictures`),
// by its language and its text: a new layout (a new width, a frame of a
// scroll) does not make it again, and two blocks with the same text are
// one figure. Its pixels are the pixels of a picture, as for an image,
// but the core makes them and not the host (`mdcore_draw_figures`). A
// figure that fails shows a message in its place, above its code, in the
// same frame (an error in the text, no text: `Picture_State.Message`), or
// leaves the block a code block (a type of diagram that the extension
// does not draw yet).
//
// The records of a figure are two decorations of its box: the first one
// is the drawing (`Decor.picture`), the second the frame: a box with an
// edge (`Decor.edge`) and a clear fill, so the line is drawn as the one
// around a code card is, in whole pixels on each side (`edged_quads`).
// It has no line of text: a caret and a selection take it as one thing,
// at its start or at its end (`figure_hit`). A message has the same
// frame first and lines of text (`place_message`): its code is code that
// a caret and a selection are in, as in a code block.
//
// The reader can zoom and move the drawing in its frame (`Zoom`), as the
// web page lets them: the frame stays, and the drawing is drawn again at
// the pixels that the frame shows, not made larger from the pixels it
// had.

// The numbers of the web page, in points of a page with no zoom.
FIGURE_PAD :: 16.0 // between the frame and the drawing (`diagramStagePadding`)
// The least scale of a drawing in its frame: one that is no size at all
// would have no part of it to show (`zoom_show` divides by its size).
FIGURE_SCALE_LEAST :: 1e-6
FIGURE_MOST :: 720.0 // the most height of a frame
FIGURE_VIEW :: 0.7 // and no more of the height of the view than this
FIGURE_RADIUS :: 15.0 // the corners of the frame
FIGURE_LINE_ALPHA :: 31 // the line of the frame (`EDGE` wide): the color of the text, 12 % of it

// A figure that a block has: the number of its picture, and its size in
// points of a page with no zoom. Or a message in its place (`failed`).
@(private)
Block_Figure :: struct {
	id:            u32,
	width, height: f32,
	failed:        bool,
	failure:       extension.Failure,
}

// The text of a message, as the web page has it (`diagramMessageCSS`):
// 0.88 of the size of the body text, in the font of code, with the
// line height of the body text, 12 points above and below and 16 at the
// sides, in the frame of a figure.
MESSAGE_SIZE :: 0.88
MESSAGE_PAD_X :: 16.0
MESSAGE_PAD_Y :: 12.0

// The key of the figure of a block in the pictures: no address of an
// image starts with a zero byte (the parser makes another character of
// one).
@(private)
figure_key :: proc(b: ^document.Block, allocator := context.temp_allocator) -> string {
	return strings.concatenate({"\x00", b.language, "\x00", string(b.text.bytes)}, allocator)
}

// The zoom of the page (`base.Style.zoom`).
@(private)
zoom_of :: proc(l: ^Layout) -> f32 {
	return l.style.zoom > 0 ? f32(l.style.zoom) : 1
}

// The figure of a block, made when it has none yet. False for a block
// that shows as code: no code block of a language that an extension
// draws (`Shape.figure`), its code at the caret, a figure that the
// extension or the SVG package does not draw, and a layout with no
// pictures.
@(private)
block_figure :: proc(l: ^Layout, b: ^document.Block) -> (figure: Block_Figure, ok: bool) {
	if l.pictures == nil || b.figure == 0 || b.as_code {
		return
	}
	record, _ := picture_record(l.pictures, figure_key(b))
	if !record.figure || record.state == .Unknown {
		figure_make(l, extension.block_numbered(b.figure), b, record)
	}
	#partial switch record.state {
	case .Sized:
		return {id = record.id, width = record.width, height = record.height}, true
	case .Message:
		return {id = record.id, failed = true, failure = record.failure}, true
	}
	return
}

// Appends the selected text of `doc` to `out` as UTF-8, as the page shows
// it: a figure that shows as a drawing as the Markdown that makes it, and
// one that failed (a message above its code, or a code block) as its code
// (`document.Figure_Shown`). A figure of a block that was not laid out
// yet is made here, as its layout would make it. The page can have no
// layout (before the first one, and after a new style): a figure is then
// made with `style`, the one that the next layout takes, so a copy shows
// what that layout will show.
selection_text :: proc(l: ^Layout, doc: ^document.Document, style: base.Style, s: document.Selection, out: ^[dynamic]u8) {
	shown :: proc(data: rawptr, b: ^document.Block) -> bool {
		figure, ok := block_figure((^Layout)(data), b)
		return ok && !figure.failed
	}
	if l.doc != doc {
		// No layout of `doc`: no records to keep, and fonts of the style.
		begin(l, nil, style, 0)
	}
	document.selection_text(doc, s, out, {shown, l})
}

// Makes the figure of a block, with the fonts and colors of the style.
@(private)
figure_make :: proc(l: ^Layout, maker: ^extension.Block, b: ^document.Block, record: ^Picture) {
	zoom := zoom_of(l)
	measurer := Figure_Measurer{l, context.allocator}
	look := extension.Look {
		measure = {figure_width, &measurer},
		font_size = f32(l.style.body_size) / zoom,
		font_family = text.font_family(l.style.body_font, context.temp_allocator),
		mono_family = text.font_family(l.style.code_font, context.temp_allocator),
		text = l.style.text,
		background = l.style.code_background,
		link = l.style.link,
		chart = l.style.chart,
		critical = l.style.critical,
	}
	made, result := maker.figure(b.language, string(b.text.bytes), &look, context.allocator)
	delete(record.svg)
	record.figure, record.stale = true, true
	l.pictures.made += 1
	l.pictures.figures_new = true
	record.made = l.pictures.made
	record.svg = made.svg
	record.failure = {}
	record.failures, record.retry_at = 0, {}
	// Markup that the SVG package does not read would be an empty frame
	// for ever: the block shows as code, as for a type of diagram that
	// the extension does not draw yet (`Made.Code`). Not a message: the
	// text has no error, and the web page draws it.
	if result == .Drawn {
		drawing, opened := svg.open(transmute([]u8)made.svg, empty_images = true)
		svg.close(drawing)
		if !opened {
			result = .Code
		}
	}
	if result != .Drawn || made.width <= 0 || made.height <= 0 {
		delete(record.svg)
		record.svg = ""
		record.state, record.width, record.height = .Failed, 0, 0
		if result == .Failed {
			record.state, record.failure = .Message, made.failure
		}
		// A reader of the page hears code now, not a picture.
		sync.atomic_add(&l.shape_changes, 1)
		return
	}
	record.state, record.width, record.height = .Sized, made.width, made.height
}

// The wait after the first draw of a figure that gave no pixels; it
// doubles with each one after, to the most.
FIGURE_RETRY_FIRST :: 250 * time.Millisecond
FIGURE_RETRY_MOST :: 8 * time.Second

// True when the owner draws the pixels of a figure at a size (`pixels`)
// and notes the size as asked: when the ones at the renderer are too few
// (`fewer`), or of another look, or a draw before gave none. Not while
// the wait after a draw that gave none runs: a drawing that never gives
// pixels does not cost a draw at each frame.
figure_ask :: proc(record: ^Picture, fewer: bool, pixels: [2]i32, now: time.Tick) -> bool {
	if !record.stale && !fewer {
		return false
	}
	if record.failures > 0 && time.tick_diff(now, record.retry_at) > 0 {
		return false
	}
	record.asked = pixels
	record.stale = false
	return true
}

// A draw of a figure gave no pixels (the system had no memory for them):
// the figure is asked for again after a wait (`figure_ask`). Nothing for
// a draw of a make before, or of a size that a newer ask replaced.
figure_draw_failed :: proc(record: ^Picture, made: u32, pixels: [2]i32, now: time.Tick) {
	if record.made != made || record.asked != pixels {
		return
	}
	record.asked = {}
	record.stale = true
	record.failures = min(record.failures, 254) + 1
	wait := FIGURE_RETRY_FIRST * time.Duration(1 << uint(min(record.failures - 1, 8)))
	record.retry_at = time.tick_add(now, min(wait, FIGURE_RETRY_MOST))
}

// The earliest time at which a figure whose draw gave no pixels is asked
// again (`figure_ask`): nothing changes the page then, so the owner draws
// a frame at that time for it. A figure waits until the first display
// list after its time (`shown_at`, the time of the last one): a failure
// that comes back after its time still gets that frame (its time is then
// `now`), and a figure out of the view does not ask for frames again and
// again (a display list asks only for the ones in the view). None when no
// figure waits.
figures_retry_at :: proc(p: ^Pictures, now, shown_at: time.Tick) -> (at: time.Tick, waits: bool) {
	for _, &record in p.by_address {
		if !record.figure || !record.stale || record.failures == 0 || time.tick_diff(record.retry_at, shown_at) >= 0 {
			continue
		}
		when_ := record.retry_at
		if time.tick_diff(now, when_) < 0 {
			when_ = now
		}
		if !waits || time.tick_diff(when_, at) > 0 {
			at, waits = when_, true
		}
	}
	return
}

// A draw of a figure gave its pixels, for a view of its drawing (all of
// it, or the one of a zoom, `Picture.view`): true when the owner takes
// them, which a draw of a make before is not. The next failure waits the
// shortest time again. The pixels of a zoom that are of a view before
// are taken too: the record stays stale, and the newest view is drawn
// next (`zoom_show`).
figure_drawn :: proc(record: ^Picture, made: u32, view: [4]f32) -> bool {
	if record.made != made {
		return false
	}
	record.failures, record.retry_at = 0, {}
	record.drawn = view
	return true
}

// The data of the measurer of a figure: the layout, and the allocator of
// the layout. An extension's library can call the measurer with another
// `context.allocator` (the diagram library gives the arena of its render,
// which it empties after the render), and a size of a font that is new
// goes into the layout's list of fonts, which must not be in that arena.
@(private)
Figure_Measurer :: struct {
	l:         ^Layout,
	allocator: mem.Allocator,
}

// The width of a text of a figure, in the fonts of the page
// (`extension.Measurer`): the data is a `Figure_Measurer`.
@(private)
figure_width :: proc(data: rawptr, s: string, size: f32, style: extension.Text_Styles) -> f32 {
	m := (^Figure_Measurer)(data)
	l := m.l
	context.allocator = m.allocator
	kind: Font_Kind
	switch {
	case .Mono in style:
		kind = .Mono
	case .Bold in style && .Italic in style:
		kind = .Bold_Italic
	case .Bold in style:
		kind = .Bold
	case .Italic in style:
		kind = .Italic
	}
	return text.text_width(s, font(l, kind, size))
}

// True when a figure made with one style is the figure of another one:
// the two give an extension the same look (`extension.Look`: the faces
// of the fonts that it measures with, the size of the text of a page
// with no zoom, the colors). Another zoom alone is the same figure,
// larger: its frame is made again by the layout, and its pixels by the
// owner, which asks for more of them when the frame shows more.
figure_look_same :: proc(a, b: base.Style) -> bool {
	zoom :: proc(s: base.Style) -> f64 {
		return s.zoom > 0 ? s.zoom : 1
	}
	if a.body_size / zoom(a) != b.body_size / zoom(b) || a.text != b.text || a.code_background != b.code_background || a.link != b.link || a.chart != b.chart || a.critical != b.critical {
		return false
	}
	return text.font_same_face(a.body_font, b.body_font) && text.font_same_face(a.bold_font, b.bold_font) && text.font_same_face(a.code_font, b.code_font)
}

// Forgets how each figure was made: a new style (other fonts, other
// colors) makes each again when a layout meets it. Its pixels show until
// the new ones are there (`Picture.stale`). The owner calls it only for a
// style whose look is another one (`figure_look_same`).
figures_forget :: proc(p: ^Pictures) {
	for _, &record in p.by_address {
		if record.figure {
			// The picture of a zoom has no markup of its own: it is
			// drawn again from the new markup of its figure. A draw of
			// it that started before took the markup of the look before:
			// a new number of its make, so that draw is not taken. Its
			// pixels show until then, as a figure's do.
			if record.source != 0 {
				p.made += 1
				record.made = p.made
			} else {
				record.state = .Unknown
			}
			record.stale = true
		}
	}
}

// The height that the view gives a frame at most: the web page has
// `min(70vh, 720px)`. With no height of the view (a layout that no view
// shows), only the fixed limit. On paper, the height of a page.
@(private)
figure_most :: proc(l: ^Layout) -> f32 {
	most := FIGURE_MOST * zoom_of(l)
	if on_paper(l) {
		most = min(most, paper_height(l))
	} else if l.view_height > 0 {
		most = min(most, FIGURE_VIEW * l.view_height)
	}
	return most
}

// Frees the records of the figures that no block of the document has
// now: an edit, a reload, or a new document made other ones, and each
// record holds the text of its block (its key) and its markup. Their
// numbers stay places in `addresses` that a new picture takes
// (`FREE_SLOT`), and go to `Pictures.gone`: the owner frees their pixels. A
// figure that a block gets again is made again. Nothing to do when no
// figure was made since the last sweep: then none can be left over but
// the ones of blocks that an edit took out, which wait for the next one.
// The owner calls this after a change of the document. The picture of a
// zoom (`Zoom`) goes too when no figure has that zoom now.
figures_sweep :: proc(p: ^Pictures, doc: ^document.Document, zooms: ^Zooms = nil) {
	if !p.figures_new {
		return
	}
	p.figures_new = false
	for part in doc.parts {
		for &b in document.part_blocks(part) {
			if b.figure == 0 {
				continue
			}
			if record, has := &p.by_address[figure_key(&b)]; has {
				record.kept = true
			}
		}
	}
	if zooms != nil {
		for _, z in zooms.by_block {
			if record, has := &p.by_address[zoom_key(z)]; has {
				record.kept = true
			}
		}
	}
	for address in p.addresses {
		record, has := &p.by_address[address]
		if !has || !record.figure {
			continue
		}
		if record.kept {
			record.kept = false
			continue
		}
		picture_free(p, address)
	}
}

// Frees the record of a figure, or of the picture of a zoom, at once: its
// number is a place that a new picture takes (`FREE_SLOT`), and goes to
// `Pictures.gone`, for the owner to free its pixels.
@(private)
picture_free :: proc(p: ^Pictures, address: string) {
	record, has := p.by_address[address]
	if !has {
		return
	}
	delete(record.svg)
	key := p.addresses[record.id - 1]
	delete_key(&p.by_address, address)
	delete(key)
	p.addresses[record.id - 1] = FREE_SLOT
	append(&p.free_ids, record.id)
	append(&p.gone, record.id)
}

// Where the frame of a figure and its drawing are, in a width at x and
// from y, in points.
@(private)
figure_frame :: proc(l: ^Layout, figure: Block_Figure, x, y, width: f32) -> (frame, drawing: [4]f32) {
	zoom := zoom_of(l)
	pad := FIGURE_PAD * zoom
	w, h := figure.width * zoom, figure.height * zoom
	most := figure_most(l)
	// The web page: the frame as wide as the text, and as high as its
	// width gives for the proportions of the drawing, no higher than the
	// drawing with its padding and than its limit (of the view, and
	// fixed). The drawing fits in the frame less its padding, in the
	// middle, never larger than its size.
	high := min(width * h / w, most, h + 2 * pad)
	across := min((width - 2 * pad) / w, 1)
	// One difference, on purpose (the maintainer's choice): a drawing
	// more than about 16 times wider than high has no room in that frame
	// (its padding is all of it, and the web page draws it a few points
	// high, which no one can read). Here it gets the room that its width
	// gives it.
	// Only with room for a drawing: a need of nothing or less (a frame
	// whose padding is all of it) would make the frame less than none.
	if need := min(h * across, most - 2 * pad); need > 0 && high - 2 * pad < need / 2 {
		high = need + 2 * pad
	}
	// No floor but a point: a very high or wide drawing gets as small as
	// its frame needs (the limit of the view can make that less than a
	// hundredth), and a frame with no room in its padding shows a point,
	// never a drawing larger than it.
	scale := max(min(across, (high - 2 * pad) / h), FIGURE_SCALE_LEAST)
	dw, dh := w * scale, h * scale
	return {x, y, width, high}, {x + (width - dw) / 2, y + (high - dh) / 2, dw, dh}
}

// Lays out the figure of a block at x and y in a width: its two
// decorations, and the bars of its quotes. The bottom of its frame.
@(private)
place_figure :: proc(l: ^Layout, b: ^document.Block, figure: Block_Figure, x, y, width: f32) -> f32 {
	frame, drawing := figure_frame(l, figure, x, y, width)
	append(&l.work.decor, Decor{x = drawing[0], y = drawing[1], w = drawing[2], h = drawing[3], picture = figure.id, kind = .Picture})
	append(&l.work.decor, frame_decor(l, frame[0], frame[1], frame[2], frame[3]))
	push_containers(l, b, y, frame[3], document.nest_closes(b))
	return y + frame[3]
}

// The frame of a figure, or of the message of one that failed: a box
// with an edge in the color of the text (`FIGURE_LINE_ALPHA` of it) and
// a clear fill.
@(private)
frame_decor :: proc(l: ^Layout, x, y, w, h: f32, message := false) -> Decor {
	line := l.style.text
	line.a = FIGURE_LINE_ALPHA
	return {x = x, y = y, w = w, h = h, radius = FIGURE_RADIUS * zoom_of(l), edge = line, message = message}
}

// The look of the text of the message of a figure and of its code. The
// message of no text has the color of secondary text, as in the web
// page, and so does text in a quote (`Text_Look.quote`).
@(private)
message_look :: proc(l: ^Layout, b: ^document.Block, figure: Block_Figure) -> Text_Look {
	size := MESSAGE_SIZE * l.m.body
	return {size = size, line_height = size * l.m.line_height, mono = true, quote = quoted(b) || figure.failure.kind == .Empty}
}

// The look of the line of the message itself: a text of no source
// (`Unsourced.Message`).
@(private)
message_text_look :: proc(l: ^Layout, b: ^document.Block, figure: Block_Figure) -> Text_Look {
	look := message_look(l, b, figure)
	look.unsourced = .Message
	return look
}

// The start of the box of a message: the line of the frame, which grows
// with the lines (`message_grow`), and the bars of its quotes.
@(private)
message_begin :: proc(l: ^Layout, b: ^document.Block, x, width: f32) {
	append(&l.work.decor, frame_decor(l, x, l.y, width, 0, message = true))
	push_containers(l, b, l.y, 0, document.nest_closes(b))
}

// Lays out the message of a figure that failed and the code of its
// block, as the web page shows them: the message, an empty line, and the
// code with no empty lines at its end (none for a block with no text).
// Down to `until`, as the lines of a code block: true at the end of the
// block. The frame and the bars of its quotes are as high as the lines.
@(private)
place_message :: proc(l: ^Layout, b: ^document.Block, slot: int, figure: Block_Figure, x, width, until: f32) -> bool {
	zoom := zoom_of(l)
	pad_x, pad_y := MESSAGE_PAD_X * zoom, MESSAGE_PAD_Y * zoom
	look := message_look(l, b, figure)
	code := len(strings.trim_right_space(string(b.text.bytes)))
	box := l.work.boxes[slot]
	if l.next == 0 {
		l.y += pad_y
		// The message is a text of no source, as the number of a list
		// item is (`Para.src` nil): no caret and no selection is in it.
		message := len(figure_message(l, figure.failure))
		append(&l.work.paras, Para{block = i32(slot), len = message, look = message_text_look(l, b, figure)})
		para := len(l.work.paras) - 1
		shape_para(l, l.open, &l.work.paras[para])
		l.y = place_para(l, para, x + pad_x, l.y, width - 2 * pad_x)
		if code > 0 {
			l.y += look.line_height
		}
	}
	finished := code == 0 || place_code(l, b, x, width, until, look, pad_x, 0, code, false)
	bottom := l.y + (finished ? pad_y : 0)
	for &d in l.work.decor[box.decor_first:][:1 + document.quote_bars(b)] {
		d.h = bottom - d.y
	}
	if finished {
		l.y = bottom
	}
	return finished
}

// The text of the message of a figure that failed, in the words of the
// host (`Layout.words`). Working memory.
@(private)
figure_message :: proc(l: ^Layout, failure: extension.Failure) -> string {
	words := l.words != nil ? l.words : &DEFAULT_WORDS
	return extension.message(words, failure)
}

@(private)
DEFAULT_WORDS := extension.MESSAGES

// The shaped text of the message of a figure (`place_message`).
@(private)
shape_message :: proc(l: ^Layout, part: int, para: ^Para) {
	figure, _ := block_figure(l, &l.doc.parts[part].blocks[para.block])
	label := figure_message(l, figure.failure)
	runs := [1]text.Run{{start = 0, end = len(label), font = font(l, .Mono, para.size)}}
	para.handle = shape_text(l, label, runs[:])
}

// True for the box of a figure: its first decoration is the drawing.
@(private)
is_figure :: proc(part: ^Part, box: Box) -> bool {
	return box.decor_end > box.decor_first && part.decor[box.decor_first].kind == .Picture
}

// True for the box of the message of a figure that failed: its first
// decoration is its frame (`message_begin`), which says so
// (`Decor.message`). Not by its colors: a host can give the card of a
// code block a clear fill and an edge too.
is_message :: proc(part: ^Part, box: Box) -> bool {
	if box.decor_end <= box.decor_first {
		return false
	}
	d := part.decor[box.decor_first]
	return d.kind == .Fill && d.message
}

// The quad of the drawing of a figure, for the display list: a picture,
// with the pixels of the size that it shows at. A box that has no pixels
// yet shows nothing (`show_pictures` of the owner). A figure that the
// reader zoomed or moved is a picture of all of its frame (`zoom_show`).
@(private)
figure_show :: proc(l: ^Layout, d, frame: Decor, block: int, scale: f32, top, origin_y: f64) {
	if l.zooms != nil {
		if z, has := &l.zooms.by_block[block]; has && !zoom_none(z^) {
			zoom_show(l, z, d, frame, scale, top, origin_y)
			return
		}
	}
	quad := rect_quad(d.x, d.y, d.w, d.h, {}, 0, scale, top, origin_y)
	quad.kind = .Picture
	append(&l.shown, base.Shown_Picture{d.picture, quad, figure_pixel_size(quad.size), base.ALL_PIXELS})
}

// The most pixels of the drawing of a figure: 32 MB of them. A figure is
// as wide as the text, and up to `FIGURE_MOST` high, both larger with the
// zoom: on a large display with a zoom, its pixels at the size that it
// shows were more than the memory of all pictures that are not in view
// (`renderer.PICTURES_KEPT`). A larger one is drawn at a smaller scale,
// with its proportions, and shown larger (as an image whose file has
// fewer pixels than its place shows, `Picture.most`).
FIGURE_PIXELS_MOST :: 8 * 1024 * 1024

// The size in pixels of the drawing of a figure that shows at a size in
// pixels: that size, or less over `FIGURE_PIXELS_MOST`.
@(private)
figure_pixel_size :: proc(size: [2]f32) -> [2]i32 {
	w, h := max(size[0], 1), max(size[1], 1)
	if area := w * h; area > FIGURE_PIXELS_MOST {
		scale := math.sqrt(FIGURE_PIXELS_MOST / area)
		w, h = w * scale, h * scale
	}
	return {max(i32(w), 1), max(i32(h), 1)}
}

// Zoom and move: the web page lets the reader make the drawing of a
// figure larger and smaller in its frame (the buttons, Command or
// Control with the wheel, a pinch, a double click) and move it (a drag),
// and keeps that for the figure (`attachZoom` in the app's
// `MarkdownHTML+Mermaid.swift`). The frame stays as it is, and what is
// out of it does not show.
//
// The state of one figure: the drawing as the frame shows it with no
// zoom, `scale` times larger from the top left of the frame, and then
// moved by `x` and `y`, in points of a page with no zoom (the web page
// keeps CSS pixels). The owner keeps it for each block by its number
// (`Zooms`); a change of the document moves the numbers
// (`zooms_moved`), and a block that changed loses its state, as a figure
// of the web page that is drawn again.
Zoom :: struct {
	scale: f32, // 1: as the frame shows it
	x, y:  f32,
	// The size of the frame that x and y are of (a page with no zoom):
	// at a scale of 1 or less the drawing stays in the middle of a frame
	// that gets another size, as the web page keeps it (`cacheRect`).
	frame: [2]f32,
	// The picture of all of the frame with the drawing at this zoom, a
	// picture of its own, one for the zoom of the block: the pixels of
	// the frame are drawn again for each zoom and move, at the size that
	// the frame shows (`zoom_show`). It is found by its key (`zoom_key`),
	// as the numbers of pictures start again when the owner forgets them
	// (`pictures_clear`). A reset frees it at once (`zoom_free`), and a
	// sweep one whose zoom went with its block (`figures_sweep`).
	key:   u32,
}

Zooms :: struct {
	by_block: map[int]Zoom,
	made:     int, // how many pictures of zooms were made, for their keys
}

zooms_destroy :: proc(z: ^Zooms) {
	delete(z.by_block)
	z^ = {}
}

// The limits of the web page, and its steps.
ZOOM_LEAST :: 0.25
ZOOM_MOST :: 8.0
ZOOM_IN :: 1.25 // a press of the button
ZOOM_OUT :: 0.8

// True for a zoom that shows the drawing as the frame does with none.
@(private)
zoom_none :: proc(z: Zoom) -> bool {
	return z.scale == 1 && z.x == 0 && z.y == 0
}

// The zoom with the size of the frame now: a drawing at a scale of 1 or
// less stays in the middle of a frame of another size, and one that the
// reader moved keeps that move. `size` in points of a page with no zoom.
@(private)
zoom_fit :: proc(z: ^Zoom, size: [2]f32) {
	if z.frame == size {
		return
	}
	if z.frame != {} && z.scale < 1 {
		z.x += (size[0] - z.frame[0]) * (1 - z.scale) / 2
		z.y += (size[1] - z.frame[1]) * (1 - z.scale) / 2
	}
	z.frame = size
}

// After a change of the document: each zoom of a block that the change
// did not reach is at the new number of its block; the others go.
zooms_moved :: proc(z: ^Zooms, change: document.Change) {
	if z == nil || len(z.by_block) == 0 {
		return
	}
	kept := make([dynamic]struct {
			block: int,
			zoom:  Zoom,
		}, 0, len(z.by_block), context.temp_allocator)
	for block, zoom in z.by_block {
		if block < change.first {
			append(&kept, struct {
					block: int,
					zoom:  Zoom,
				}{block, zoom})
		} else if block >= change.first + change.removed {
			append(&kept, struct {
					block: int,
					zoom:  Zoom,
				}{block + change.added - change.removed, zoom})
		}
	}
	clear(&z.by_block)
	for k in kept {
		z.by_block[k.block] = k.zoom
	}
}

// The frame of the figure of a block and its drawing, laid out for it,
// in points; y counts from the top of the page. False for a block that
// is no figure that shows its drawing.
figure_place :: proc(l: ^Layout, block: int, lay := true) -> (frame, drawing: [4]f64, ok: bool) {
	if l.doc == nil || block < 0 || block >= l.doc.count {
		return
	}
	if lay {
		lay_out_block(l, block)
	}
	p, slot := document.locate(l.doc, block)
	part := &l.parts[p]
	if slot >= len(part.boxes) || !is_figure(part, part.boxes[slot]) {
		return
	}
	box := part.boxes[slot]
	f, d := part.decor[box.decor_first + 1], part.decor[box.decor_first]
	return {f64(f.x), part.top + f64(f.y), f64(f.w), f64(f.h)}, {f64(d.x), part.top + f64(d.y), f64(d.w), f64(d.h)}, true
}

// The figure of the drawing at a point of the page: its block. False for
// a point on no figure that shows its drawing (a message is text).
figure_at :: proc(l: ^Layout, x: f32, y: f64) -> (block: int, ok: bool) {
	at := figure_hit(l, y) or_return
	// Its box is there: no layout, which this call must not make (the
	// pointer asks it for each move).
	frame, _ := figure_place(l, at.block, false) or_return
	if f64(x) < frame[0] || f64(x) >= frame[0] + frame[2] {
		return
	}
	return at.block, true
}

// The zoom of the figure of a block, with the size of its frame now: a
// drawing at a scale of 1 or less stays in the middle of a frame of
// another size, and one that the reader moved keeps that move.
@(private)
zoom_of_block :: proc(l: ^Layout, block: int, frame: [4]f64) -> Zoom {
	z := Zoom{scale = 1}
	if l.zooms != nil {
		z = l.zooms.by_block[block] or_else z
	}
	page := f64(zoom_of(l))
	zoom_fit(&z, {f32(frame[2] / page), f32(frame[3] / page)})
	return z
}

// Keeps the zoom of a block. One that shows the drawing as the frame does
// with none is no zoom: its picture goes at once (`zoom_free`).
@(private)
zoom_keep :: proc(l: ^Layout, block: int, z: Zoom) {
	if zoom_none(z) {
		figure_unzoom(l, block)
		return
	}
	z := z
	if z.key == 0 {
		l.zooms.made += 1
		z.key = u32(l.zooms.made)
		// A sweep after the next change frees the picture of a zoom
		// whose block went.
		l.pictures.figures_new = true
	}
	l.zooms.by_block[block] = z
}

// The address of the picture of a zoom: two zero bytes, which no figure
// has (its key has its language between them, `figure_key`), and no
// image.
@(private)
zoom_key :: proc(z: Zoom) -> string {
	return fmt.tprintf("\x00\x00zoom%d", z.key)
}

// The record of the picture of a zoom of the figure whose picture is
// `source`, made when it is not there.
@(private)
zoom_picture :: proc(l: ^Layout, z: Zoom, source: u32) -> ^Picture {
	record, fresh := picture_record(l.pictures, zoom_key(z))
	if fresh {
		// Its source is set below, with a new make number: a record can
		// get the id of one that a reset freed, and a draw of that one
		// that is still on its way must not pass as this one's.
		record.figure, record.state = true, .Sized
	}
	if record.source != source {
		// A new record, or pixels of another figure (the numbers of the
		// pictures started again): not taken.
		record.source = source
		l.pictures.made += 1
		record.made = l.pictures.made
		record.drawn = {}
		record.stale = true
	}
	return record
}

// Makes the drawing of the figure of a block `factor` times larger (or
// smaller) at a point of the page, within the limits, as the web page
// does (`zoomAt`): the point stays where it is, and a drawing at a scale
// of 1 or less is in the middle of its frame. True when the zoom changed.
figure_zoom :: proc(l: ^Layout, block: int, factor: f32, x: f32, y: f64) -> bool {
	if l.zooms == nil || l.pictures == nil {
		return false
	}
	frame, _ := figure_place(l, block) or_return
	z := zoom_of_block(l, block, frame)
	next := clamp(z.scale * factor, ZOOM_LEAST, ZOOM_MOST)
	page := f64(zoom_of(l))
	px, py := f32((f64(x) - frame[0]) / page), f32((y - frame[1]) / page)
	// A wheel goes in small steps: one that shows 100 % is no zoom, so
	// the picture of the zoom goes and a double click zooms in again.
	if int(next * 100 + 0.5) == 100 {
		next = 1
	}
	if next == z.scale {
		return false
	}
	ratio := next / z.scale
	z.x = px - (px - z.x) * ratio
	z.y = py - (py - z.y) * ratio
	z.scale = next
	if z.scale <= 1.001 {
		z.x = z.frame[0] * (1 - z.scale) / 2
		z.y = z.frame[1] * (1 - z.scale) / 2
	}
	zoom_keep(l, block, z)
	return true
}

// Moves the drawing of the figure of a block by a distance in points of
// the page, as a drag does on the web page (with no limit). True when it
// moved.
figure_pan :: proc(l: ^Layout, block: int, dx, dy: f32) -> bool {
	if l.zooms == nil || l.pictures == nil || (dx == 0 && dy == 0) {
		return false
	}
	frame, _ := figure_place(l, block) or_return
	z := zoom_of_block(l, block, frame)
	page := zoom_of(l)
	z.x += dx / page
	z.y += dy / page
	zoom_keep(l, block, z)
	return true
}

// The drawing of the figure of a block as the frame shows it with no
// zoom. True when it had a zoom or a move. The picture of the zoom goes
// at once (`Pictures.gone`): in Read mode no change of the document
// comes for a sweep.
figure_unzoom :: proc(l: ^Layout, block: int) -> bool {
	if l.zooms == nil {
		return false
	}
	z, had := l.zooms.by_block[block]
	delete_key(&l.zooms.by_block, block)
	if had && l.pictures != nil {
		picture_free(l.pictures, zoom_key(z))
	}
	return had
}

// The zoom of the figure of a block, in percent as the web page writes
// it (`Math.round(scale * 100)`).
figure_percent :: proc(l: ^Layout, block: int) -> int {
	if l.zooms == nil {
		return 100
	}
	z := l.zooms.by_block[block] or_else Zoom{scale = 1}
	return int(z.scale * 100 + 0.5)
}

// The quad of a figure with a zoom: all of its frame, with the round
// corners of the frame, so what is out of it does not show. Its picture
// is the drawing of the part of the drawing that the frame shows
// (`Picture.view`, in parts of the view box of the drawing), made again
// for each other part: sharp at each zoom.
@(private)
zoom_show :: proc(l: ^Layout, z: ^Zoom, d, frame: Decor, scale: f32, top, origin_y: f64) {
	page := zoom_of(l)
	zoom_fit(z, {frame.w / page, frame.h / page})
	// The drawing with the zoom, from the top left of the frame.
	zx := z.x * page + z.scale * (d.x - frame.x)
	zy := z.y * page + z.scale * (d.y - frame.y)
	zw, zh := z.scale * d.w, z.scale * d.h
	view := [4]f32{-zx / zw, -zy / zh, frame.w / zw, frame.h / zh}
	record := zoom_picture(l, z^, d.picture)
	// Another view is drawn next, with the same number of the make: the
	// pixels of a view before that a draw gives late are kept, and show
	// moved to this view until the new ones are there (`zoom_pixels`).
	if record.view != view {
		record.view = view
		record.stale = true
	}
	quad := rect_quad(frame.x, frame.y, frame.w, frame.h, {}, FIGURE_RADIUS * page, scale, top, origin_y)
	quad.kind = .Picture
	append(&l.shown, base.Shown_Picture{record.id, quad, figure_pixel_size(quad.size), base.ALL_PIXELS})
}

// What the quad of the picture of a zoom shows, the owner says: with
// `own`, the renderer has pixels of the zoom, drawn for a view before
// when the reader zoomed or moved since (a draw can be slower than the
// steps of a drag), and they show moved and scaled to where that view is
// now; with none but `source` (the first step of a zoom, pixels freed for
// memory), the pixels of the figure, its whole drawing, the same way. The
// quad is the frame, which cuts both. False when neither has pixels.
zoom_pixels :: proc(record: ^Picture, shown: ^base.Shown_Picture, own, source: bool) -> bool {
	v := record.view
	switch {
	case own && record.drawn[2] > 0 && record.drawn[3] > 0:
		d := record.drawn
		shown.view = {(v[0] - d[0]) / d[2], (v[1] - d[1]) / d[3], v[2] / d[2], v[3] / d[3]}
	case source:
		shown.id = record.source
		shown.view = v
	case:
		return false
	}
	return true
}

// The address of a figure at a point of the page: a figure is one thing
// for a caret and a selection, at its start for a point in its upper
// half and at its end for one in its lower half (of the box down to the
// bottom of its frame). False for a point on no figure, and for one in
// the empty lines below the frame, which are lines for a caret as after
// any block.
@(private)
figure_hit :: proc(l: ^Layout, y: f64) -> (at: document.Address, ok: bool) {
	p := first_part_below(l, y)
	if l.doc == nil || p >= len(l.parts) {
		return
	}
	part := &l.parts[p]
	from_top := f32(y - part.top)
	slot := first_box_below(part, from_top)
	if slot >= len(part.boxes) || from_top < part.boxes[slot].top || !is_figure(part, part.boxes[slot]) {
		return
	}
	box := part.boxes[slot]
	frame := part.decor[box.decor_first + 1]
	bottom := frame.y + frame.h
	if from_top >= bottom {
		return
	}
	b := &l.doc.parts[p].blocks[slot]
	at = {block = l.doc.starts[p] + slot}
	if from_top >= (box.top + bottom) / 2 {
		at.byte = len(b.text.bytes)
	}
	return at, true
}

// The place of a caret at a figure: the top of its frame at its start,
// the bottom at its end, in a line of code. A figure is one thing, so an
// address between its two ends (a byte of its code, where the caret was
// while the code showed, or in a window that does not have the keys) has
// no place: a move up or down that left the code finds no line next to
// it (`line_again` of the core), and no caret shows in the drawing.
@(private)
figure_caret :: proc(l: ^Layout, part: ^Part, box: Box, b: ^document.Block, at: document.Address) -> (x, top, height: f32, ok: bool) {
	if at.byte != 0 && at.byte != len(b.text.bytes) {
		return
	}
	frame := part.decor[box.decor_first + 1]
	height = text_line_height(l, b)
	top = at.byte > 0 ? frame.y + frame.h - height : frame.y
	return frame.x, top, height, true
}

// The top of the frame of a block that shows as its figure, on the page,
// and its height. False for each other block, and for one with no
// records.
figure_y :: proc(l: ^Layout, block: int) -> (y: f64, height: f32, ok: bool) {
	if l.doc == nil || block < 0 || block >= l.doc.count {
		return
	}
	p, slot := document.locate(l.doc, block)
	part := &l.parts[p]
	if slot >= blocks_done(part) || !is_figure(part, part.boxes[slot]) {
		return
	}
	frame := part.decor[part.boxes[slot].decor_first + 1]
	return part.top + f64(frame.y), frame.h, true
}

// The highlight of a figure that a selection has all of: its frame, in
// the color of the selection, under the drawing.
@(private)
figure_selected :: proc(l: ^Layout, part: ^Part, box: Box, b: ^document.Block, block: int, from, to: document.Address, scale: f32, origin_y: f64, out: ^[dynamic]base.Quad) {
	start, end := document.Address{block = block}, document.Address{block = block, byte = len(b.text.bytes)}
	if document.before(start, from) || document.before(to, end) || !document.before(from, to) {
		return
	}
	frame := part.decor[box.decor_first + 1]
	append(out, rect_quad(frame.x, frame.y, frame.w, frame.h, l.style.selection, frame.radius, scale, part.top, origin_y))
}

// A new height of the view: each figure with records whose frame gets
// another height with it (`figure_most`) is laid out again, in one pass
// of the document. True when one was; the caller puts the reader's place
// back, as after a change of the document. A figure that is lower than
// the limit of the view before and after it keeps its records, and one
// that has none yet (a part that nobody looked at) is not made here: its
// first layout uses the new height.
figures_refit :: proc(l: ^Layout, height: f32) -> (changed: bool) {
	before := l.view_height
	l.view_height = height
	if before == height || l.doc == nil || l.pictures == nil {
		return
	}
	for part, p in l.doc.parts {
		records := &l.parts[p]
		for &b, slot in document.part_blocks(part)[:min(blocks_done(records), len(part.blocks))] {
			if b.figure == 0 || !is_figure(records, records.boxes[slot]) {
				continue
			}
			figure, ok := block_figure(l, &b)
			if !ok || figure.failed {
				continue
			}
			old := records.decor[records.boxes[slot].decor_first + 1]
			new, _ := figure_frame(l, figure, old.x, 0, old.w)
			if old.h != new[3] {
				remake_blocks(l, p, slot, 1)
				changed = true
			}
		}
	}
	if changed {
		sum_tops(l)
	}
	return
}

// The markup of the figure of a block (its SVG, with the colors of the
// look), for a window of its own. Empty for a block with no figure, and
// for a figure that is not drawn yet.
figure_markup :: proc(l: ^Layout, block: int) -> string {
	if l.doc == nil || l.pictures == nil || block < 0 || block >= l.doc.count {
		return ""
	}
	b := document.block_at(l.doc, block)
	if b.figure == 0 {
		return ""
	}
	record, has := l.pictures.by_address[figure_key(b)]
	return record.svg if has && record.state == .Sized else ""
}

// The drawing of the figure of a block, and its size in points as the
// laid out page shows it: a drawing higher than the page (a long
// sequence) is fitted, as there, not its own size. False for a block
// with no figure, for a figure that is not drawn yet, and for a block
// that is not laid out.
figure_drawing :: proc(l: ^Layout, block: int) -> (markup: string, width, height: f32, ok: bool) {
	markup = figure_markup(l, block)
	if markup == "" {
		return
	}
	_, drawing := figure_place(l, block, false) or_return
	return markup, f32(drawing[2]), f32(drawing[3]), true
}
