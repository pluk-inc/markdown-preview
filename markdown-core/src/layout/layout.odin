// Layout: gives each block of a document a place on the page. It breaks the
// text into lines and records where each line and each decoration is. The
// display list (display.odin) and the selection (selection.odin) are made
// from these records, only for the part of the page that the view shows.
//
// The layout is made where the view is (`lay_out`), not from the first
// block down: a part of the document that nobody looked at has a height
// that is estimated from its text, and no records. So the first frame, a
// new width, and a jump to the end cost the work of what shows. A part
// that was laid out keeps its records; only the lines near the view keep
// their shaped text (window.odin).
//
// The records are kept for each part of the document by itself (`Part`),
// and every height in them counts from the top of that part. So the
// records of a part say nothing about the parts above it: when a block
// gets another height, only the tops of the parts below it change, not
// the records of each line of the rest of the document.
package layout

import "../base"
import "../document"
import "../extension"
import "../text"
import "core:bytes"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:unicode"
import "core:unicode/utf8"

HEADING_LINE_HEIGHT :: 1.25
CODE_LINE_HEIGHT :: 1.3
CODE_PAD :: 16.0
// The room of the card of an alert around its blocks: at its sides and
// above and below them, as the web page has it (`.markdown-alert`).
ALERT_PAD_X :: 16.0
ALERT_PAD_Y :: 12.0

// The padding of the card of a code block, in points: `CODE_PAD` with
// the zoom of the page, as a web page has it.
@(private)
code_pad :: proc(l: ^Layout) -> f32 {
	return math.round(CODE_PAD * zoom_of(l))
}

// The room of the card of an alert around its blocks and the space
// below its title, in points: `ALERT_PAD_X`, `ALERT_PAD_Y`, and
// `ALERT_TITLE_GAP` with the zoom of the page.
@(private)
alert_pad :: proc(l: ^Layout) -> (x, y, title_gap: f32) {
	zoom := zoom_of(l)
	return math.round(ALERT_PAD_X * zoom), math.round(ALERT_PAD_Y * zoom), math.round(ALERT_TITLE_GAP * zoom)
}

// The background of inline code: the same space above the tall letters
// as below the baseline, so that the text is in its middle; the low
// letters (to 0.2) stay in it. In parts of the size of the code font:
// the tall letters of the monospaced system font go up to 0.74.
CODE_SPAN_PAD :: 0.24
CODE_SPAN_ABOVE :: 0.74 + CODE_SPAN_PAD
CODE_SPAN_BELOW :: CODE_SPAN_PAD
// The radius of the corners of that background, in points.
CODE_SPAN_RADIUS :: 4.5
// The room at each side of the text of inline code, in body sizes.
CODE_SPAN_SIDE :: 0.2
// The gap between that background and the text beside it, in body sizes.
CODE_SPAN_GAP :: 0.08
// The corners of the card of a code block, as the card of the web
// renderer has them (`.md-code-wrap`).
CODE_RADIUS :: 16.0
// The room in a cell of a table around its text, in parts of the size
// of the body text: it grows with the text and the zoom.
CELL_PAD_X :: 0.75
CELL_PAD_Y :: 0.5

// The room in a cell of a table around its text, in points.
@(private)
cell_pad :: proc(l: ^Layout) -> (x, y: f32) {
	return math.round(l.m.body * CELL_PAD_X), math.round(l.m.body * CELL_PAD_Y)
}

@(rodata)
HEADING_SCALE := [7]f32{1, 2, 1.692, 1.308, 1.154, 1, 0.846}

@(private)
Font_Kind :: enum {
	Regular,
	Bold,
	Italic,
	Bold_Italic,
	Semibold,
	Mono,
	// The font of code in a run with a flag (`extension.Run_Flag`), as
	// the web page shows it: semibold (weight 600), italic, or the two.
	Mono_Semibold,
	Mono_Italic,
	Mono_Semibold_Italic,
	Title,
	Medium,
}

@(private)
Sized_Font :: struct {
	kind:   Font_Kind,
	size:   f32,
	font:   base.Font,
	// The widths of its text with no shaping, when a table asked for
	// them (`font_widths`); the layout owns them (`Layout.widths`).
	widths: ^text.Widths,
}

// One laid-out text: a paragraph, a heading, a line of a code block, a
// table cell, or a list marker.
Para :: struct {
	// nil while it is released (window.odin), for empty text, and for the
	// text of a table cell that was never shaped (tables.odin).
	handle:      ^text.Paragraph,
	src:         ^document.Text, // nil for a list marker, which cannot be selected
	// Of a text of no source (a list marker, a message), and of a line of
	// code in a card: the place in the part of the block that has its
	// text. -1 for each other text of a source.
	block:       i32,
	// How its lines stand in their room (`place_para`): a line that was
	// made with no shaping is put there again when it has the width of
	// its shaped text (`shaped_line`).
	align:       base.Align,
	// The title of an alert: the kind of the alert + 1, whose color its
	// text has (`alert_color`); 0 for each other text.
	tint:        u8,
	rtl:         bool,
	base:        int, // byte offset of the paragraph in src
	len:         int, // bytes
	using look:  Text_Look,
}

Line :: struct {
	para:   i32, // in the paragraphs of its part
	// How high the line is, in points: the line height of its paragraph
	// (`Text_Look.line_height`), or more for a line with a picture that
	// is higher than that.
	height: f32,
	line:   text.Line,
	x, top: f32, // points; the top counts from the top of its part
}

// A line is no larger for its height.
#assert(size_of(Line) == 64)

// A text is no larger for its alignment.
#assert(size_of(Para) == 56)

// The least room that a text is broken into lines for, in points: a
// narrower one has a line for each letter.
@(private)
ROOM_LEAST :: 20.0

// What a decoration is, and so which field of its two pairs it has.
Decor_Kind :: enum u8 {
	// A rectangle that is all `color`, with a line around it of the
	// color `edge` when that has an alpha (a box with an edge). A clear
	// `color` gives the line alone: the frame of a figure.
	Fill,
	Mark, // a mark that stands beside text: `to_baseline`
	Picture, // the drawing of a figure: `picture`, and no color
	// A line of the grid of a table between two rows or two columns,
	// drawn as a `Fill` with no edge; or, with a radius, the frame of the
	// table: a line of one point in the rectangle, with round corners.
	Grid,
	// The bar of a quote: a `Fill` with no edge, whose corners are round
	// only where the quote starts and ends (`corners`). Where it goes on
	// in the bar of the block before or after it, its end is square.
	Bar,
	// The slice of the card of an alert at a block: a `Fill` with the line
	// of the edge of a code card (`Style.code_border`), at its sides, and
	// at its top and bottom only where the alert starts and ends, with
	// round corners there (`corners`). The slices of an alert meet in one
	// card. The display draws them first in their box, under the other
	// records.
	Card,
	// The icon of the title of an alert (`icon`), in `color`: a shape of
	// the gray atlas (`icon_quad`).
	Icon,
}

// A background, a border, or a rule, in points. y counts from the top of
// its part. Two fields that no kind has together share their place, so a
// record is 32 bytes: there is one for each background, bar, and mark of
// the document.
Decor :: struct {
	x, y, w, h: f32,
	using _:    struct #raw_union {
		color:   base.Color,
		// The drawing of a figure (`.Picture`): the number of its
		// picture (figures.odin).
		picture: u32,
	},
	radius:     f32,
	using _:    struct #raw_union {
		// A box with an edge (`.Fill`: a code block's card, inline code,
		// the frame of a figure): the color of the line around it, out
		// of the rectangle; alpha 0 for none (`has_edge`). The display
		// makes the line from the rectangle as it is on the pixels, of
		// `EDGE` points of the page in whole pixels (`edged_quads`), and
		// not from a second, larger record: each record goes to its own
		// pixels, so at 1x the two could meet at one pixel and the fill
		// hide the line.
		edge:        base.Color,
		// A mark that stands beside text (`.Mark`, the bullet of a list
		// item): how far below y the line is that the text stands on.
		// The text is drawn from the whole pixel of that line, so the
		// mark is too: at the same distance from it in each line, and of
		// the same size, in whole pixels (`mark_quad`). From y, so a
		// record that moves down the page needs no other change.
		to_baseline: f32,
		// The bar of a quote and the slice of the card of an alert
		// (`.Bar`, `.Card`): its corners that are round.
		corners:     bit_set[Corner;u8],
		icon:        Icon, // `.Icon`
	},
	kind:       Decor_Kind,
	above:      bool, // a line through text: drawn over the selection, as the text is
	soft_done:  bool, // of text that is softer in a checked task (`done_color`)
	message:    bool, // the frame of the message of a figure that failed (`is_message`)
}

#assert(size_of(Decor) == 32)
#assert(size_of(Row) == 12)

// The place of one block and the range of its records in its part. The
// top and the bottom count from the top of the part.
Box :: struct {
	top, bottom:             f32,
	// A code block that is not wrapped: the width of its widest line of
	// text that is laid out, for how far it scrolls sideways; -1 for one
	// that is wrapped; 0 for each other block (code_blocks.odin).
	widest:                  f32,
	// A code block: how far its lines start left of their place now.
	// The box has it, and not only the state of the block by its key:
	// an edit above the block gives it another key and keeps its lines.
	// A table that is wider than the text: how far all of it is left of
	// its place (table_columns.odin).
	code_x:                  f32,
	line_first, line_end:    int,
	decor_first, decor_end:  int,
	para_first, para_end:    int,
	// A table: its rows that are laid out (`Row`). None for each other
	// block.
	row_first, row_end:      i32,
	// The block before it had empty lines when it was laid out, which
	// are the space above it (`space_above`).
	after_empty:             bool,
	across:                  u8,
	// A table on paper whose columns do not fit at their least widths:
	// how much smaller its records are than the layout made them
	// (`paper_table`). 0 for each other block.
	scale:                   f32,
}

// How large the records of a box are drawn: 1 but for a table that
// paper makes smaller (`Box.scale`).
@(private)
box_scale :: proc(box: Box) -> f32 {
	return box.scale > 0 ? box.scale : 1
}

// The first line of the cells of a table: the lines before it are of
// what stands beside the table (the number of its list item), which
// keeps its size when paper makes the table smaller.
@(private)
table_first_line :: proc(rows: []Row, box: Box) -> int {
	return box.row_end > box.row_first ? int(rows[box.row_first].line) : box.line_end
}

@(private)
line_scale :: proc(part: ^Part, box: Box, line: int) -> f32 {
	return box.scale > 0 && line >= table_first_line(part.rows[:], box) ? box.scale : 1
}

// A row of a table that is laid out (`place_table`): its top, from the
// top of its part, and its first record and first line (each row but the
// last ends with its rule, a line of the grid as wide as the frame). The
// records of the box before the first row are of its frame and of the
// mark of a list item. The rows go down the page, so a height finds its
// row with a binary search, and a row finds its records with no walk of
// the ones above it (`row_at`, `row_edge`).
Row :: struct {
	top:   f32,
	decor: i32,
	line:  i32,
}

// The records of the blocks of one part of the document
// (`document.Part`), in the order of the blocks. Part n of a layout is of
// part n of its document, and box n of a part is the place of block n of
// that part. The parts go down the page with no room between them: the
// space above a block is in the part of that block.
//
// A layout has a part for each part of its document from the start. A
// part that is not laid out has no records, and its height is estimated.
// A part can be laid out down to one of its blocks only; the rest of its
// height is then estimated. The records of a part are in one piece of
// memory of their exact size, but for the one part that the layout works
// on (`Layout.open`): its records are in arrays of the layout that grow
// (`Layout.work`), and the part shows what they have now.
//
// A record can reach out of its part by less than `OVERHANG`: above the
// top (the marker of a list item that starts with a rule stands a little
// above its block), and below the end (the check box of a task is higher
// than a line with a small line spacing).
Part :: struct {
	top:         f64, // of the part on the page, points
	height:      f32, // what is laid out, and an estimate for the rest
	paras:       []Para,
	lines:       []Line,
	decor:       []Decor,
	boxes:       []Box, // do not overlap and go down the page
	tasks:       []Task, // down the page
	rows:        []Row, // of its tables, in the order of the boxes
	memory:      rawptr, // of the records, while the layout does not work on the part
	// How far the layout of the part is.
	complete:    bool, // each block has all its records
	in_block:    bool, // the last box is of a block in progress (a long code block, a table of many rows)
	// Of that block, where it goes on: the byte offset of the next line
	// of a code block, or the next row of a table.
	next:        int,
	// Of that block, when it is a table: what each of its steps has
	// (tables.odin). The part owns it.
	table:       Table_Progress,
	figure:      Block_Figure, // of that block: the figure that failed, whose code it is
	y:           f32, // the bottom of what is laid out
	rest:        f32, // the estimated height of the blocks that have no box yet
	block_rest:  f32, // the estimated height of the block in progress, at its start
	live_first:  int, // all lines with shaped text are in [live_first, live_end)
	live_end:    int,
}

// How far out of its part a record can reach at most, in points.
OVERHANG :: 64.0

// The records of the part that the layout works on. They are used again
// for each part, so a part costs one allocation, not the steps of five
// arrays that grow.
@(private)
Work :: struct {
	paras: [dynamic]Para,
	lines: [dynamic]Line,
	decor: [dynamic]Decor,
	boxes: [dynamic]Box,
	tasks: [dynamic]Task,
	rows:  [dynamic]Row,
}

Layout :: struct {
	doc:            ^document.Document,
	style:          base.Style,
	m:              base.Metrics,
	// A part for each part of the document, in document order.
	parts:          [dynamic]Part,
	// The top of the page. A part above the view that gets its real
	// height moves this, and not the text that the view shows: the
	// heights of the page that a host has stay true. A new layout
	// (`begin`) keeps it too, and `restore_place` moves it for the place
	// of the reader.
	origin:         f64,
	content_height: f64,
	// The part whose records are in `work`, or -1. The four values after
	// it are of that part, and of its block in progress.
	open:           int,
	work:           Work,
	// Room for the records below a change, while the changed blocks are
	// laid out (`remake_blocks`). Empty at each other time.
	below:          Work,
	next:           int,
	in_block:       bool,
	figure:         Block_Figure,
	// The space above the block that is laid out, between it and the
	// one before it: the bars of its quotes that go on from that block
	// reach through it (`push_containers`).
	gap:            f32,
	// The steps of the icons of alerts, made the first time that each
	// shows (`alert_icon`).
	icons:          [ICONS][]base.Step,
	alert_titles:   map[string]string,
	// What the reader did to the alerts that fold, by the number of the
	// title block: open or not (folds.odin). A new layout of the same
	// document keeps it.
	folds:          map[int]bool,
	// Goes up when an alert opens or closes, or all show open (the blocks
	// that a closed alert hides are others then: `block_hidden`), and when
	// the drawing of a figure fails (it shows as code: `figure_shows`).
	// Read with no lock (`mdcore_document_revision`).
	shape_changes:   int,
	// Each alert shows open: the view is an editor.
	unfolded:       bool,
	// The chevron of one title block shows at a step of its turn
	// (`fold_turn`).
	turns:          bool,
	turn_title:     int,
	turn_icon:      Icon,
	fold_memo:      [FOLD_MEMO]Fold_Memo,
	y:              f32, // from the top of the open part
	// The range of the page that keeps its shaped text (window.odin).
	keep_y0:        f64,
	keep_y1:        f64,
	// The width of the view, and the place and the width of the text
	// in it.
	width:          f32,
	column_x:       f32,
	column:         f32,
	fonts:          [dynamic]Sized_Font,
	// The widths of text with no shaping, of the fonts that a table had
	// text in (tables.odin). A new layout keeps them: the fonts of a new
	// width are the same ones, and each pair of characters is shaped one
	// time for them.
	widths:         [dynamic]^text.Widths,
	// Which tables measure their cells with no shaping (tables.odin). A
	// test sets it, to compare the two ways for one table.
	cells:          Cell_Shaping,
	// The widths of the cells of the table that the reader types in
	// (tables.odin).
	kept:           Kept_Cells,
	// A cell of two lines or more had other lines with no shaping than
	// its shaped text has (`place_table`): each such cell is shaped,
	// for the life of the layout.
	breaks_shaped:  bool,
	panel:          Panel, // of front matter, above the first part (panel.odin)
	panel_edit:     Panel_Edit, // what a reader changes in the panel now
	// The item of a sequence of the panel that the pointer is on: its
	// number in `Panel.items` and one more, 0 for none.
	panel_hover:    int,
	// The panel shows its first row only.
	panel_closed:   bool,
	// What the owner knows of the pictures of the images (images.odin).
	// Nil: no picture has a size.
	pictures:       ^Pictures,
	// The pictures of the last display list (`display`).
	shown:          [dynamic]base.Shown_Picture,
	// The height of the view, in points: a figure is no higher than a
	// part of it (`figure_most`). 0 for no view.
	view_height:    f32,
	view_covered:   f32,
	// The words of the messages of figures that failed, the owner's
	// (`figure_message`). Nil: the English ones.
	words:          ^extension.Messages,
	// How the reader zoomed and moved figures, the owner's (`Zooms`).
	// Nil: no figure is zoomed.
	zooms:          ^Zooms,
	// The code blocks that the reader wrapped or moved sideways, and
	// the tables that the reader moved sideways (code_blocks.odin). A
	// new layout of the same document keeps them.
	code_views:     map[Code_Key]Code_View,
	// The widths that the reader gave the columns of tables
	// (table_columns.odin). A new layout of the same document keeps
	// them.
	table_views:    map[Code_Key]Table_View,
	// The layouts of the formulas of math (formulas.odin).
	formulas:       Formulas,
	// The runs of color of the code blocks, the owner's
	// (code_colors.odin). Nil: code has no colors.
	colors:         ^Code_Colors,
}

// Starts a new layout of `doc` for a view of `width` points. The records of
// the layout before it are freed.
begin :: proc(l: ^Layout, doc: ^document.Document, style: base.Style, width: f32) {
	reset(l)
	for f in l.fonts {
		text.font_release(f.font)
	}
	clear(&l.fonts)
	// Not more than a document has fonts in: a reader who changes the
	// font many times leaves the ones of before.
	if len(l.widths) > WIDTHS_MOST {
		widths_clear(l)
	}
	formulas_begin(&l.formulas)
	l.doc = doc
	l.style = style
	l.m = base.metrics(style)
	l.width = width
	// Paper has its margins at the sides: the padding of the page is
	// only the room above and below its blocks there (`part_start`).
	l.column = width - 2 * (on_paper(l) ? 0 : l.m.page_pad)
	if l.m.column > 0 {
		l.column = min(l.column, l.m.column)
	}
	l.column_x = math.floor((width - l.column) / 2)
	// The inset makes the text narrower and leaves the column where it is.
	inset := min(l.m.inset, max((l.column - 100) / 2, 0))
	l.column_x += inset
	l.column -= 2 * inset
	l.keep_y0, l.keep_y1 = 0, 1e30
	fold_memo_clear(l)
	panel_begin(l, true)
	if doc != nil {
		for _, p in doc.parts {
			append(&l.parts, part_new(l, p))
		}
	}
	sum_tops(l)
}

// The records of a part of the document that is not laid out: none, and
// a height that is estimated.
@(private)
part_new :: proc(l: ^Layout, part: int) -> Part {
	start := part_start(l, part)
	rest := estimate(l, part, 0)
	return {height = start + rest, y = start, rest = rest}
}

// After a change of the document (`document.commit`): the parts that
// were made again get parts with no records and an estimated height. The
// records of each other part stay, also of the parts below the change,
// which are at another height of the page after it. A change that made
// no part again (as many blocks as before) makes only the records of its
// blocks again (`remake_blocks`). The top of the page
// stays; the owner puts the reader's place back after it
// (`restore_place`).
apply_change :: proc(l: ^Layout, change: document.Change) {
	// Front matter that changed is another panel: the parts are at other
	// heights of the page.
	panel_changed := panel_begin(l)
	defer if panel_changed {
		sum_tops(l)
	}
	kept_change(l)
	fold_memo_clear(l)
	if change.parts_removed == 0 && change.parts_added == 0 {
		// The blocks of the range are at the places of the blocks
		// before: only their records are made again.
		was_rtl, rtl_known := false, false
		if change.added == 1 {
			was_rtl, rtl_known = block_was_rtl(l, change.first)
		}
		rows := false
		if change.added == 1 {
			p, slot := document.locate(l.doc, change.first)
			rows = remake_rows(l, p, slot, change)
		}
		if !rows {
			remake_range(l, change.first, change.added)
		}
		after := remake_after(l, change)
		dir_changed := !rtl_known || was_rtl != block_rtl(document.block_at(l.doc, change.first))
		spread := dir_changed && container_spread(l, change)
		if folds_spread(l, change) || spread || change.added > 0 || after {
			sum_tops(l)
			when ODIN_DEBUG {
				problem := check(l)
				assert(problem == "", problem)
			}
		}
		return
	}
	// The numbers of the parts are other ones after it.
	close_part(l)
	first := change.part_first
	views_renumber(&l.code_views, first, change.parts_removed, change.parts_added)
	views_renumber(&l.table_views, first, change.parts_removed, change.parts_added, proc(view: Table_View) {delete(view)})
	for &part in l.parts[first:][:change.parts_removed] {
		part_destroy(&part)
	}
	remove_range(&l.parts, first, first + change.parts_removed)
	for p in first ..< first + change.parts_added {
		inject_at(&l.parts, p, part_new(l, p))
	}
	remake_after(l, change)
	container_spread(l, change)
	folds_spread(l, change)
	sum_tops(l)
	when ODIN_DEBUG {
		problem := check(l)
		assert(problem == "", problem)
	}
}

// Some blocks of the document are laid out again, part by part
// (`remake_blocks`). The caller sums the tops again.
@(private)
remake_range :: proc(l: ^Layout, first, count: int) {
	for block := first; block < first + count; {
		p, slot := document.locate(l.doc, block)
		some := min(first + count - block, l.doc.parts[p].count - slot)
		remake_blocks(l, p, slot, some)
		block += some
	}
}

// The y that the first block of a part starts at: the page has room above
// its first block.
@(private)
part_start :: proc(l: ^Layout, part: int) -> f32 {
	return part == 0 ? page_top(l) : 0
}

TOP_PAD :: 0.6 // the room above the first block, in page paddings

// The room above the panel of front matter, or the first block when there
// is none: none on paper, whose margin is that room. Below the panel the
// room is the one of the page, on paper too (`panel_begin`). A host can
// give another room than the layout's own (`Style.page_top`): at a whole
// point, as the left edge of the column is (`column_x`), so the room of
// the sides gives the same room above at each zoom.
page_top :: proc(l: ^Layout) -> f32 {
	if on_paper(l) {
		return 0
	}
	return l.style.page_top > 0 ? math.floor(f32(l.style.page_top)) : l.m.page_pad * TOP_PAD
}

// The room below the last block: none on paper, whose margin is that room.
page_end :: proc(l: ^Layout) -> f32 {
	return on_paper(l) ? 0 : l.m.page_pad
}

// Gives each part its top from the heights of the parts above it, and
// the page its height.
@(private)
sum_tops :: proc(l: ^Layout) {
	// The panel of front matter is above the first part.
	top := l.origin + f64(l.panel.height)
	for &part in l.parts {
		part.top = top
		top += f64(part.height)
	}
	if len(l.parts) == 0 {
		top += f64(page_top(l))
		// Below a panel, the line of the caret of a document with no
		// block is in the page: a panel higher than the view would
		// leave it below the end of the page, where no scroll goes.
		if l.panel.height > 0 {
			top += f64(text_line_height(l, nil) + page_end(l))
		}
	} else {
		top += f64(page_end(l))
	}
	l.content_height = top - l.origin
}

// The part whose records are in work.
@(private)
open_part :: proc(l: ^Layout) -> ^Part {
	return &l.parts[l.open]
}

// Shows the records in work as the ones of the open part. `advance`
// calls it after each block: an array that grows moves.
@(private)
show_work :: proc(l: ^Layout) {
	part := open_part(l)
	part.paras, part.lines, part.decor = l.work.paras[:], l.work.lines[:], l.work.decor[:]
	part.boxes, part.tasks, part.rows = l.work.boxes[:], l.work.tasks[:], l.work.rows[:]
}

// Ends the work on the open part: its records go from the arrays that
// grow into one piece of memory of their exact size.
@(private)
close_part :: proc(l: ^Layout) {
	take :: proc(memory: ^[]u8, records: ^[dynamic]$T) -> []T {
		bytes := len(records) * size_of(T)
		out := mem.slice_data_cast([]T, memory[:bytes])
		copy(out, records[:])
		memory^ = memory[bytes:]
		clear(records)
		return out
	}
	if l.open < 0 {
		return
	}
	part := open_part(l)
	work := &l.work
	bytes :=
		len(work.paras) * size_of(Para) +
		len(work.lines) * size_of(Line) +
		len(work.boxes) * size_of(Box) +
		len(work.tasks) * size_of(Task) +
		len(work.rows) * size_of(Row) +
		len(work.decor) * size_of(Decor)
	// The kinds with the largest alignment first, so each kind starts at
	// an address that it can have.
	#assert(align_of(Para) == 8 && align_of(Line) == 8 && align_of(Box) == 8 && align_of(Task) == 8 && align_of(Decor) <= 8 && align_of(Row) <= align_of(Decor))
	memory, _ := mem.alloc_bytes_non_zeroed(bytes, 8)
	part.memory = raw_data(memory)
	part.paras = take(&memory, &work.paras)
	part.lines = take(&memory, &work.lines)
	part.boxes = take(&memory, &work.boxes)
	part.tasks = take(&memory, &work.tasks)
	part.decor = take(&memory, &work.decor)
	part.rows = take(&memory, &work.rows)
	l.open = -1
}

// Makes a part the open one: its records, if it has some, go into the
// arrays that grow, and the layout goes on where it was.
@(private)
open_for_work :: proc(l: ^Layout, index: int) {
	if l.open == index {
		return
	}
	close_part(l)
	l.open = index
	part := open_part(l)
	work := &l.work
	append(&work.paras, ..part.paras)
	append(&work.lines, ..part.lines)
	append(&work.boxes, ..part.boxes)
	append(&work.tasks, ..part.tasks)
	append(&work.rows, ..part.rows)
	append(&work.decor, ..part.decor)
	free(part.memory)
	part.memory = nil
	show_work(l)
	l.in_block, l.next, l.figure, l.y = part.in_block, part.next, part.figure, part.y
}

@(private)
work_delete :: proc(work: ^Work) {
	delete(work.paras)
	delete(work.lines)
	delete(work.decor)
	delete(work.boxes)
	delete(work.tasks)
	delete(work.rows)
	work^ = {}
}

@(private)
work_clear :: proc(work: ^Work) {
	clear(&work.paras)
	clear(&work.lines)
	clear(&work.decor)
	clear(&work.boxes)
	clear(&work.tasks)
	clear(&work.rows)
}

@(private)
part_destroy :: proc(part: ^Part) {
	for line in part.lines {
		text.line_destroy(line.line)
	}
	for para in part.paras {
		text.paragraph_destroy(para.handle)
	}
	free(part.memory)
	table_progress_delete(&part.table)
}

@(private)
reset :: proc(l: ^Layout) {
	for &part in l.parts {
		// The records of the open part are in work, which is not the
		// part's to free.
		part_destroy(&part)
	}
	clear(&l.parts)
	work_clear(&l.work)
	l.open = -1
	l.content_height = 0
	// Of another layout: another width, another style.
	kept_clear(l)
}

destroy :: proc(l: ^Layout) {
	reset(l)
	panel_destroy(l)
	delete(l.panel_edit.text)
	delete(l.panel_edit.key)
	for steps in l.icons {
		delete(steps)
	}
	// Before the fonts go: it takes the widths from each of them.
	widths_clear(l)
	delete(l.widths)
	delete(l.kept.cells)
	delete(l.kept.checked)
	delete(l.kept.made)
	for f in l.fonts {
		text.font_release(f.font)
	}
	delete(l.fonts)
	formulas_destroy(&l.formulas)
	delete(l.shown)
	delete(l.code_views)
	table_views_delete(l)
	delete(l.folds)
	delete(l.parts)
	work_delete(&l.work)
	work_delete(&l.below)
	l^ = {}
}

// True when each part of the document has all its records.
done :: proc(l: ^Layout) -> bool {
	for part in l.parts {
		if !part.complete {
			return false
		}
	}
	return true
}

// The font of one kind at one size, made once for a layout.
@(private)
font :: proc(l: ^Layout, kind: Font_Kind, size: f32) -> base.Font {
	return sized_font(l, kind, size).font
}

// The record of that font. It is good until the next font is made.
@(private)
sized_font :: proc(l: ^Layout, kind: Font_Kind, size: f32) -> ^Sized_Font {
	for &f in l.fonts {
		if f.kind == kind && f.size == size {
			return &f
		}
	}
	face: base.Font
	switch kind {
	case .Regular, .Italic:
		face = l.style.body_font
	case .Bold, .Bold_Italic:
		face = l.style.bold_font
	case .Semibold:
		face = l.style.heading_font
	case .Mono, .Mono_Semibold, .Mono_Italic, .Mono_Semibold_Italic:
		face = l.style.code_font
	case .Title:
		face = l.style.title_font != nil ? l.style.title_font : l.style.heading_font
	case .Medium:
		face = l.style.medium_font != nil ? l.style.medium_font : l.style.heading_font
	}
	italic := kind == .Italic || kind == .Bold_Italic || kind == .Mono_Italic || kind == .Mono_Semibold_Italic
	sized := text.font_sized(face, size, italic, kind == .Mono_Semibold || kind == .Mono_Semibold_Italic)
	append(&l.fonts, Sized_Font{kind = kind, size = size, font = sized})
	return &l.fonts[len(l.fonts) - 1]
}

// How many fonts a layout keeps the widths of (`Layout.widths`).
@(private)
WIDTHS_MOST :: 16

@(private)
widths_clear :: proc(l: ^Layout) {
	for &f in l.fonts {
		f.widths = nil
	}
	for widths in l.widths {
		text.widths_destroy(widths)
	}
	clear(&l.widths)
}

// The widths of text in a font of the layout with no shaping
// (`text.Widths`): the ones that a layout before this one made for the
// same font, or new ones.
@(private)
font_widths :: proc(l: ^Layout, f: ^Sized_Font) -> ^text.Widths {
	if f.widths == nil {
		for widths in l.widths {
			if text.font_equal(widths.font, f.font) {
				f.widths = widths
				return widths
			}
		}
		f.widths = text.widths_create(f.font)
		append(&l.widths, f.widths)
	}
	return f.widths
}

@(private)
span_font :: proc(l: ^Layout, style: document.Inline_Set, size: f32, heading: bool) -> base.Font {
	return span_sized_font(l, style, size, heading).font
}

// The record of the font of a span (`sized_font`).
@(private)
span_sized_font :: proc(l: ^Layout, style: document.Inline_Set, size: f32, heading: bool) -> ^Sized_Font {
	size := size
	// The number of a footnote and text below or above the line are
	// small (`span_raise` puts them there); "<small>" is a little
	// smaller than the text.
	if style & {.Note, .Sub, .Super} != {} {
		size *= NOTE_SIZE
	} else if .Small in style {
		size *= SMALL_SIZE
	}
	if .Code in style {
		return sized_font(l, .Mono, size * 0.9)
	}
	if .Note in style {
		return sized_font(l, .Regular, size)
	}
	bold := .Bold in style
	italic := .Italic in style
	switch {
	case italic && (bold || heading):
		return sized_font(l, .Bold_Italic, size)
	case bold:
		return sized_font(l, .Bold, size)
	case heading:
		return sized_font(l, .Semibold, size)
	case italic:
		return sized_font(l, .Italic, size)
	}
	return sized_font(l, .Regular, size)
}

// The width that a page is laid out and drawn in, for a view of
// `view_width` whose host wants the page in its left `wanted` points
// (0: all of the view). Not wider than the view.
page_width :: proc(view_width, wanted: f32) -> f32 {
	return wanted > 0 ? min(wanted, view_width) : view_width
}

// The color of the text of a checked task: softer, with no line through
// it, so a long list stays easy to read.
done_color :: proc(l: ^Layout) -> base.Color {
	return mix(l.style.secondary, l.style.text, 0.3)
}

// The color of the text of a span. `done`: its block stands in a checked
// task item. The state is read from the document when the page is drawn,
// not kept in the layout, so a task that is checked needs no new layout.
NOTE_SIZE :: 0.72 // of the number of a footnote in the text, in sizes of the text
NOTE_RAISE :: 0.36 // how far its baseline is above the one of the text, in sizes of the text
SUB_DROP :: 0.18 // how far the baseline of text in "<sub>" is below the one of the text
SMALL_SIZE :: 0.85 // of text in "<small>"
UNDERLINE_DROP :: 0.1 // how far the top of the line under text is below its baseline, in sizes of the text
STRIKE_RISE :: 0.08 // how far the line through text is below the middle of its line, in sizes of the text

// How far the baseline of the glyphs of a span is above the one of
// its line, for text of a size: the number of a footnote and text in
// "<sup>" above, text in "<sub>" below (less than 0). The layout has
// the line of the text; the display moves the glyphs.
span_raise :: proc(style: document.Inline_Set, size: f32) -> f32 {
	switch {
	case style & {.Note, .Super} != {}:
		return NOTE_RAISE * size
	case .Sub in style:
		return -SUB_DROP * size
	}
	return 0
}

span_color :: proc(l: ^Layout, para: ^Para, style: document.Inline_Set, done: bool) -> base.Color {
	// A mark of the source that shows at the caret.
	if .Mark in style {
		return l.style.secondary
	}
	if release_of(para) == .Links {
		return release_muted(l)
	}
	if .Link in style || .Note in style {
		return l.style.link
	}
	if para.tint > 0 {
		return alert_color(l, document.Alert_Kind(para.tint - 1))
	}
	if kind := release_of(para); kind == .Date || kind == .Body {
		return release_muted(l)
	}
	if done && !para.quote {
		return done_color(l)
	}
	if para.quote {
		return l.style.secondary
	}
	return l.style.text
}

@(private)
push_decor :: proc(l: ^Layout, x, y, w, h: f32, color: base.Color, radius: f32 = 0, edge := base.Color{}) {
	append(&l.work.decor, Decor{x = x, y = y, w = w, h = h, color = color, radius = radius, edge = edge})
}

// How round the corners of the frame of a table are, in points.
TABLE_RADIUS :: 8

// A line of the grid of a table (`Decor_Kind.Grid`), or with a radius
// its frame, a ring with round corners.
@(private)
push_grid :: proc(l: ^Layout, x, y, w, h: f32, radius: f32 = 0) {
	append(&l.work.decor, Decor{x = x, y = y, w = w, h = h, color = l.style.rule, radius = radius, kind = .Grid})
}

// What a text of no source is (`Para.src` is nil): where its text comes
// from when it is shaped (`shape_para`).
Unsourced :: enum u8 {
	Marker, // the number of a list item (`shape_marker`)
	Message, // the message of a figure that failed (`shape_message`)
}

Text_Look :: struct {
	size:        f32,
	line_height: f32,
	heading:     bool, // the base weight is semibold
	mono:        bool, // a line of a code block
	quote:       bool,
	using _:     struct #raw_union {
		// Of a text of no source: what it is.
		unsourced: Unsourced,
		release:   Release_Text,
	},
	// How wide a picture in the text can be at most, in points: the
	// room of the text. 0: the column.
	limit:       f32,
}

// The place of the check box of a task item. The layout draws nothing
// there: the host puts its own control on it (`tasks_between`). The line
// of the task and its state are in the block.
Task :: struct {
	x, y:  f32, // points, y from the top of its part; the side is `task_box_size`
	block: int, // its place in the part
}

TASK_BOX :: 1.0 // side of a task box, in body sizes
TASK_GAP :: 0.4 // between the box and the text

// Makes the paragraph of the bytes [from, to) of `src` in the open part
// and returns its index in the paragraphs of that part. `shaped`: its
// shaped text, when the caller has it (a table cell that was shaped for
// the width of its column).
@(private)
make_para :: proc(l: ^Layout, src: ^document.Text, from, to: int, look: Text_Look, block: i32 = -1, shaped: ^text.Paragraph = nil) -> int {
	rtl := !look.mono && text.reads_left(string(src.bytes[from:to]))
	paras := &l.work.paras
	append(
		paras,
		Para {
			handle = shaped,
			src = src,
			block = block,
			rtl = rtl,
			base = from,
			len = to - from,
			look = look,
		},
	)
	if shaped == nil {
		shape_para(l, l.open, &paras[len(paras) - 1])
	}
	return len(paras) - 1
}

// Makes the shaped text of a paragraph of a part from its record.
@(private)
shape_para :: proc(l: ^Layout, part: int, para: ^Para) {
	if para.len == 0 {
		return
	}
	if para.src == nil {
		switch para.unsourced {
		case .Marker:
			shape_marker(l, para, marker_text(l, part, int(para.block)))
		case .Message:
			shape_message(l, part, para)
		}
		return
	}
	from, to := para.base, para.base + para.len
	runs := make([dynamic]text.Run, 0, 8, context.temp_allocator)
	if para.mono {
		append(&runs, text.Run{start = 0, end = to - from, font = font(l, .Mono, para.size)})
		// The runs of the code that are bold or italic have that font
		// (code_colors.odin). Nearly no block has one.
		if para.block >= 0 {
			block := &l.doc.parts[part].blocks[para.block]
			if code_runs, flags := code_colors_of(l.colors, l.doc.starts[part] + int(para.block), block); flags & {.Bold, .Italic} != {} {
				code_font_runs(l, para, code_runs, &runs)
			}
		}
	} else if is_pills(para) {
		pill_runs(l, para.src, from, to, para.look, &runs)
	} else {
		text_runs(l, para.src, from, to, para.look, &runs)
	}
	s := string(para.src.bytes[from:to])
	dir := text.Direction.Natural
	if para.mono {
		if text.reads_left(s) {
			dir = .LTR
		}
	} else if para.rtl {
		dir = .RTL
	}
	para.handle = shape_text(l, s, runs[:], on_paper(l) ? paper_pieces(l, part, para) : nil, dir)
}

@(private)
shape_marker :: proc(l: ^Layout, para: ^Para, label: string) {
	runs := [1]text.Run{{start = 0, end = len(label), font = font(l, para.heading ? .Semibold : .Regular, para.size)}}
	para.handle = shape_text(l, label, runs[:], dir = para.rtl ? .RTL : .Natural)
}

// Breaks a paragraph of the open part into lines of `width` at (x, y).
// Returns the y below the last line.
@(private)
place_para :: proc(l: ^Layout, index: int, x, y, width: f32, align := base.Align.Left) -> f32 {
	para := &l.work.paras[index]
	if para.len == 0 {
		return y + para.line_height
	}
	y := y
	start := 0
	block := &l.doc.parts[l.open].blocks[len(l.work.boxes) - 1]
	pictured := para.src != nil && !para.mono && block.pictured
	align := align
	// A formula that stands alone is in the middle of its room; in the
	// text of a block with a marker (a list item, a task, a note, the
	// title of an alert) it stays beside the marker. Other texts of such
	// a block (the cells of a table) keep the middle.
	beside_marker := block.marker != .None && para.src == &block.text
	if pictured && !beside_marker && formula_alone(l, para) {
		align = .Center
	}
	para.align = align
	for {
		line := text.paragraph_next_line(para.handle, start, max(width, ROOM_LEAST)) or_break
		// Justified: each line but the last one, and one that ends with
		// a line break, is as wide as the room.
		justified := align == .Justified && line.end < para.len && para.src != nil && !break_before(para, line.end)
		if justified {
			text.line_justify(&line, width)
		}
		lx := x + (justified ? 0 : line_x_offset(line, align, width, para.rtl))
		// A line with a picture that is higher than the lines of the
		// paragraph is as high as it must be for the picture.
		height := para.line_height
		if pictured {
			height = max(height, math.ceil(line.ascent + line.descent))
		}
		append(&l.work.lines, Line{para = i32(index), height = height, line = line, x = lx, top = y})
		if para.src != nil && !is_pills(para) {
			// The decorations of the text are where they are in a line
			// with no picture whose text stands on the same line.
			decorate_line(l, para, line, lx, text_top(l, para, line, y, height), line_baseline(y, height, line.ascent, line.descent))
		}
		y += height
		start = line.end
	}
	// A text that ends with a line break ("<br>" at the end of a cell of
	// a table) has an empty line after it, as in an editor: the caret
	// after the break is there.
	if !para.mono && len(l.work.lines) > 0 && break_before(para, para.len) {
		last := l.work.lines[len(l.work.lines) - 1]
		if int(last.para) == index {
			if line, ok := text.paragraph_end_line(para.handle, last.line); ok {
				append(&l.work.lines, Line{para = i32(index), height = para.line_height, line = line, x = x + aligned(align, width, para.rtl), top = y})
				y += para.line_height
			}
		}
	}
	return y
}

@(private)
line_x_offset :: proc(line: text.Line, align: base.Align, width: f32, rtl: bool) -> f32 {
	if rtl && text.line_shaped(line) {
		return text.line_flush_x(line, flush_for(align, rtl), width)
	}
	return aligned(align, width - line.width, rtl)
}

@(private)
flush_for :: proc(align: base.Align, rtl := false) -> f32 {
	switch align {
	case .Left, .Force_Left:
		return 0
	case .Center:
		return 0.5
	case .Right:
		return 1
	case .Justified:
		return rtl ? 1 : 0
	}
	return 0
}

// How far right of the start of its room a line starts that is `room`
// narrower than it.
@(private)
aligned :: proc(align: base.Align, room: f32, rtl := false) -> f32 {
	switch align {
	case .Left, .Force_Left:
	case .Justified:
		return rtl ? room : 0
	case .Center:
		return room / 2
	case .Right:
		return room
	}
	return 0
}

@(private)
block_was_rtl :: proc(l: ^Layout, block: int) -> (rtl, known: bool) {
	if block < 0 || block >= l.doc.count {
		return
	}
	p, slot := document.locate(l.doc, block)
	part := &l.parts[p]
	if slot >= len(part.boxes) {
		return
	}
	box := part.boxes[slot]
	if box.row_end > box.row_first {
		return false, true
	}
	for para in part.paras[box.para_first:box.para_end] {
		if para.src != nil {
			return !para.mono && para.rtl, true
		}
	}
	return false, true
}

@(private)
block_rtl :: proc(b: ^document.Block) -> bool {
	if b == nil || (b.kind != .Paragraph && b.kind != .Heading) || b.card || b.html_source {
		return false
	}
	return text.reads_left(string(b.text.bytes))
}

// Where the lines of a paragraph or a heading stand: the reader's
// alignment (`Style.text_align`), or the block's own where a tag of HTML
// says it (`Block.aligned`) or where it shows as its source.
@(private)
block_align :: proc(l: ^Layout, b: ^document.Block, rtl := false) -> base.Align {
	if b.aligned || b.html_source {
		return b.align
	}
	return reader_align(l, rtl ? .Right : b.align)
}

// The reader's alignment of text (`Style.text_align`), or `own` for the
// document's own.
@(private)
reader_align :: proc(l: ^Layout, own: base.Align) -> base.Align {
	switch l.style.text_align {
	case .Document:
	case .Left:
		return .Left
	case .Center:
		return .Center
	case .Right:
		return .Right
	case .Justified:
		return .Justified
	}
	return own
}

// True when the text of a paragraph has a line break right before
// `end`, a byte offset of the paragraph.
@(private)
break_before :: proc(para: ^Para, end: int) -> bool {
	return para.src != nil && end > 0 && para.base + end <= len(para.src.bytes) && para.src.bytes[para.base + end - 1] == '\n'
}

// The room at each side of inline code, between its text and the edge
// of its background, in points.
@(private)
code_side :: proc(size: f32) -> f32 {
	return math.round(size * CODE_SPAN_SIDE)
}

// Inline code and the backticks right beside it that show at the caret
// (the end of a mark before it, the start of a mark after it, `.Mark`)
// are one group: one background covers it, the backticks have the font
// of the code, and the line keeps room at its sides. The bytes of the
// group of code span i.
@(private)
code_group :: proc(t: ^document.Text, i: int) -> (start, end: int) {
	first, last := i, i
	for first > 0 && code_joined(t, first) {
		first -= 1
	}
	for last + 1 < len(t.spans) && code_joined(t, last + 1) {
		last += 1
	}
	start, end = t.spans[first].start, t.spans[last].end
	for j := first - 1; j >= 0; j -= 1 {
		if t.spans[j].end > t.spans[j].start {
			if mark := t.spans[j]; .Mark in mark.style && mark.end == start {
				for start > mark.start && t.bytes[start - 1] == '`' {
					start -= 1
				}
			}
			break
		}
	}
	for j := last + 1; j < len(t.spans); j += 1 {
		if t.spans[j].end > t.spans[j].start {
			if mark := t.spans[j]; .Mark in mark.style && mark.start == end {
				for end < mark.end && t.bytes[end] == '`' {
					end += 1
				}
			}
			break
		}
	}
	return
}

// Code span i goes on from the code span before it, in one group: it
// touches it and has another style, as the text of "<kbd>A<b>B</b></kbd>"
// (a key or not, as it). Two spans of one style are two elements
// ("<kbd>A</kbd><kbd>B</kbd>"), which the parser keeps apart; so are
// "<kbd>A</kbd><kbd><b>B</b></kbd>", which this takes as one key.
@(private)
code_joined :: proc(t: ^document.Text, i: int) -> bool {
	if i == 0 {
		return false
	}
	a, b := t.spans[i - 1], t.spans[i]
	return is_code_span(a) && is_code_span(b) && a.end == b.start && a.style != b.style && (.Key in a.style) == (.Key in b.style)
}

// The empty room of the glyphs at the two edges of the group [start,
// end) in their advances, in the font of the code (which the backticks
// at the caret have too): the box is at its distance from the ink of the
// text, the same at its two sides. None for white space at an edge.
@(private)
code_group_glyph_room :: proc(l: ^Layout, t: ^document.Text, start, end: int, look: Text_Look) -> (left, right: f32) {
	if end <= start {
		return
	}
	font := span_font(l, {.Code}, look.size, look.heading)
	first, _ := utf8.decode_rune(t.bytes[start:end])
	last, _ := utf8.decode_last_rune(t.bytes[start:end])
	if !unicode.is_white_space(first) {
		left, _ = text.glyph_side_room(font, first)
	}
	if !unicode.is_white_space(last) {
		_, right = text.glyph_side_room(font, last)
	}
	return
}

// The room that the line keeps before the group [start, end) (after the
// character before it) and after it: the room of the box at its side
// and the gap to the text beside it (`CODE_SPAN_GAP`), less the empty
// room of the glyph at that edge (`code_group_glyph_room`, which it
// gives too), which is in the line already.
@(private)
code_group_room :: proc(l: ^Layout, t: ^document.Text, start, end: int, look: Text_Look) -> (before, after, left, right: f32) {
	room := code_side(look.size) + look.size * CODE_SPAN_GAP
	left, right = code_group_glyph_room(l, t, start, end, look)
	return room - left, room - right, left, right
}

// The top and the height of the background of inline code span `span`
// of a paragraph, from the line its text stands on: raised or lowered
// with its glyphs (`span_raise`).
@(private)
code_box_y :: proc(l: ^Layout, para: ^Para, span: document.Span, baseline: f32) -> (top, height: f32) {
	return text_box_y(span_sized_font(l, span.style, para.size, false).size, baseline - span_raise(span.style, para.size))
}

// The top and the height of a box round text of a size on a line: the
// space above its tall letters as below its baseline.
@(private)
text_box_y :: proc(size, baseline: f32) -> (top, height: f32) {
	return baseline - size * CODE_SPAN_ABOVE, size * (CODE_SPAN_ABOVE + CODE_SPAN_BELOW)
}

// The background of the inline code that a caret at byte `at` of a
// paragraph is in (between the two edges of its group, `code_group`):
// its top and height. The bar of the caret there is as high as it.
@(private)
caret_code_box :: proc(l: ^Layout, para: ^Para, at: int, baseline: f32) -> (top, height: f32, ok: bool) {
	src := para.src
	if src == nil || para.mono || len(src.spans) == 0 {
		return
	}
	// The group reaches over the backticks in the marks beside the code:
	// from a span before the one at the byte, to the first span after it
	// that is not a mark.
	first := document.span_index(src, max(at - 1, 0))
	for i := max(first - 2, 0); i < len(src.spans); i += 1 {
		span := src.spans[i]
		if is_code_span(span) {
			start, end := code_group(src, i)
			if start < at && at < end {
				// The size and the raise of the code before the caret: a
				// group can join code of other sizes ("<sup>" in a key).
				// The span of the group for the backticks that show.
				box := span
				if j := document.span_index(src, at - 1); j < len(src.spans) && is_code_span(src.spans[j]) && src.spans[j].start >= start && src.spans[j].end <= end {
					box = src.spans[j]
				}
				top, height = code_box_y(l, para, box, baseline)
				return top, height, true
			}
		}
		if span.start > at && .Mark not_in span.style && span.end > span.start {
			break
		}
	}
	return
}

@(private)
is_code_span :: proc(span: document.Span) -> bool {
	return .Code in span.style && .Mark not_in span.style && span.end > span.start
}

// The runs of the bytes [from, to) of a text, from `from`: one for each
// span, cut where a group of inline code starts or ends (`code_group`).
@(private)
text_runs :: proc(l: ^Layout, t: ^document.Text, from, to: int, look: Text_Look, runs: ^[dynamic]text.Run) {
	Group :: struct {
		start, end:    int,
		before, after: f32, // `code_group_room`
	}
	// Made when the text has inline code.
	groups: [dynamic]Group
	groups.allocator = context.temp_allocator
	first := document.span_index(t, from)
	for span, i in t.spans[first:] {
		if span.start >= to {
			break
		}
		// One group for the spans of a group, from the first of them.
		if span.end > from && is_code_span(span) && (len(groups) == 0 || !code_joined(t, first + i)) {
			g: Group
			g.start, g.end = code_group(t, first + i)
			g.before, g.after, _, _ = code_group_room(l, t, g.start, g.end, look)
			append(&groups, g)
		}
	}
	// The empty room of a backtick glyph at its two sides, in the font of
	// the code; found when a group has a backtick.
	tick_left, tick_right: f32
	tick_known := false
	// The groups are in text order, as the runs: the first one that does
	// not end before the run.
	gi := 0
	for span, i in t.spans[first:] {
		if span.end <= from {
			continue
		}
		if span.start >= to {
			break
		}
		lo, hi := max(span.start, from), min(span.end, to)
		at := lo
		for {
			for gi < len(groups) && groups[gi].end <= at {
				gi += 1
			}
			next := hi
			group := -1
			if gi < len(groups) {
				g := groups[gi]
				if at >= g.start {
					group = gi
					next = min(next, g.end)
				} else {
					next = min(next, g.start)
				}
			}
			style := span.style
			if group >= 0 && .Mark in style {
				style = {.Code}
			}
			r := text.Run{start = at - from, end = next - from, font = release_font(l, look, style)}
			// The reader's spacing, of all text but code (as the web page:
			// no spacing in `pre` and `code`), in parts of the size of body
			// text also in a heading: the web page sets it on `body`, and a
			// heading has the length that `body` makes of it.
			if !look.mono && .Code not_in style {
				r.letter, r.word = f32(l.style.letter_spacing) * l.m.body, f32(l.style.word_spacing) * l.m.body
				if look.release == .Title {
					r.letter -= 0.02 * look.size
				}
			}
			if document.is_object(span) {
				room := object_room(l, look, span)
				if look.release == .Shipped {
					room.width += avatar_after(t, first + i, look)
				}
				r.object = room
			}
			// The room after a group, and before one where text comes
			// before it.
			for k in gi ..< min(gi + 2, len(groups)) {
				g := groups[k]
				if next == g.end {
					r.after += g.after
				}
				if next == g.start && next > at && next < to {
					r.after += g.before
				}
			}
			// In a group, a backtick stands against the code: no empty
			// room of its glyph between them (a backtick is a narrow glyph
			// in the middle of a wide advance).
			if group >= 0 && next > at && next < groups[group].end {
				opens := t.bytes[next - 1] == '`' && t.bytes[next] != '`'
				closes := t.bytes[next - 1] != '`' && t.bytes[next] == '`'
				if (opens || closes) && !tick_known {
					tick_left, tick_right = text.glyph_side_room(span_font(l, {.Code}, look.size, look.heading), '`')
					tick_known = true
				}
				if opens {
					r.after -= tick_right
				} else if closes {
					r.after -= tick_left
				}
			}
			append(runs, r)
			at = next
			if at >= hi {
				break
			}
		}
	}
}

// The styles that `decorate_line` draws something for.
DECORATED :: document.Inline_Set{.Code, .Strike, .Underline, .Highlight}

// True for a span with a decoration that is placed from its shaped
// text: the background of code, a line through or under the text, a
// color behind it.
@(private)
span_decorated :: proc(span: document.Span) -> bool {
	return span.style & DECORATED != {}
}

// The backgrounds of inline code and of highlighted text, and the
// lines through and under text. `baseline`: the one the text of the
// line is drawn on.
@(private)
decorate_line :: proc(l: ^Layout, para: ^Para, line: text.Line, x, top, baseline: f32) {
	src := para.src
	if len(src.spans) == 0 {
		return
	}
	line_start, line_end := para.base + line.start, para.base + line.end
	// The colors behind highlighted text go after the boxes of the code
	// of the line, so they are in one order also in code and round it
	// ("<code><mark>a</mark></code>", "<mark>a<code>b</code></mark>"):
	// over the box, which shows through.
	highlights: [dynamic]Decor
	highlights.allocator = context.temp_allocator
	defer append(&l.work.decor, ..highlights[:])
	ranges: [dynamic][2]f32
	ranges.allocator = context.temp_allocator
	// Spans are in text order: start at the first one that reaches the line.
	first_span := document.span_index(src, line_start)
	for span, k in src.spans[first_span:] {
		if span.start >= line_end {
			break
		}
		if span.end <= line_start || !span_decorated(span) {
			continue
		}
		raise := span_raise(span.style, para.size)
		// One box for a group, from its first span on the line.
		if .Code in span.style && !(code_joined(src, first_span + k) && src.spans[first_span + k - 1].end > line_start) {
			// Round the text, not the full height of the line: of all
			// the spans of the group on it, which can be of other sizes
			// and raised ("<code><sup>2</sup>x</code>").
			y, h := code_box_y(l, para, span, baseline)
			for j := first_span + k + 1; j < len(src.spans) && src.spans[j].start < line_end && code_joined(src, j); j += 1 {
				jy, jh := code_box_y(l, para, src.spans[j], baseline)
				bottom := max(y + h, jy + jh)
				y = min(y, jy)
				h = bottom - y
			}
			// The box covers the backticks round the code that show at
			// the caret (`code_group`).
			start, end := code_group(src, first_span + k)
			c_from, c_to := max(start, line_start) - para.base, min(end, line_end) - para.base
			gx1, gx2 := text.line_x_directed(line, c_from, c_to)
			if gx1 == gx2 {
				text.line_x_ranges(line, c_from, c_to, &ranges)
				if len(ranges) > 0 {
					gx1, gx2 = ranges[0][0], ranges[len(ranges) - 1][1]
				}
			}
			gx1 += x
			gx2 += x
			// The room at its sides (`text_runs`) is in the line:
			// the box takes its inner part and leaves the gap to the text
			// beside it. The text system gives the place of a caret in
			// the middle of the room after a character: of the room
			// before the group where text comes before it in the line,
			// and of the room after the group.
			// A backtick at an edge of the group: the box is at the
			// distance `side` from its glyph, not from its advance.
			side := code_side(para.size)
			before, after, left_room, right_room := code_group_room(l, src, start, end, para.look)
			// On a line that a group goes on from, or on to: the glyph
			// at that edge of the line, not of the group.
			if start < line_start || end > line_end {
				line_left, line_right := code_group_glyph_room(l, src, max(start, line_start), min(end, line_end), para.look)
				if start < line_start {
					left_room = line_left
				}
				if end > line_end {
					right_room = line_right
				}
			}
			// At the end of a line the place of the caret is before the
			// room after its last character, not in its middle.
			// In text that goes from right to left the group starts at
			// its right edge: the same rooms, the other way.
			dir: f32 = gx1 <= gx2 ? 1 : -1
			start_edge := gx1 + dir * ((start > line_start ? before / 2 : 0) + left_room - side)
			end_edge := gx2 - dir * ((end < line_end ? after / 2 : 0) + right_room - side)
			left, right := min_max(start_edge, end_edge)
			// A key of a keyboard ("<kbd>") stands on a heavier edge at
			// its bottom: a box of the color of the edge, lower by a
			// line, behind the box. It has the edge too, so its bottom
			// shows below the edge of the box at each scale of the
			// pixels, also where the edge is one whole pixel.
			if .Key in span.style {
				push_decor(l, left, y + line_thickness(para.size), right - left, h, l.style.rule, CODE_SPAN_RADIUS, l.style.rule)
			}
			// The border has the color of the lines of a table.
			push_decor(l, left, y, right - left, h, l.style.code_background, CODE_SPAN_RADIUS, l.style.rule)
		}
		if .Highlight in span.style {
			// One box for the highlighted spans that touch ("<mark>a
			// <b>b</b></mark>"), from the first of them: behind the
			// glyphs, as high as a box round the text, with no room at
			// its sides (the text goes on beside it).
			i := first_span + k
			if i == 0 || .Highlight not_in src.spans[i - 1].style || src.spans[i - 1].end <= line_start {
				end := span.end
				for i + 1 < len(src.spans) && src.spans[i + 1].start < line_end && (.Highlight in src.spans[i + 1].style) {
					i += 1
					end = src.spans[i].end
				}
				text.line_x_ranges(line, max(span.start, line_start) - para.base, min(end, line_end) - para.base, &ranges)
				y, h := text_box_y(para.size, baseline)
				for r in ranges {
					append(&highlights, Decor{x = x + r[0], y = y, w = r[1] - r[0], h = h, color = highlight_color(l), radius = 2})
				}
			}
		}
		if .Underline in span.style || .Strike in span.style {
			text.line_x_ranges(line, max(span.start, line_start) - para.base, min(span.end, line_end) - para.base, &ranges)
			for r in ranges {
				if .Underline in span.style {
					push_text_line(l, para, span.style, x + r[0], x + r[1], baseline - raise + para.size * UNDERLINE_DROP)
				}
				if .Strike in span.style {
					push_text_line(l, para, span.style, x + r[0], x + r[1], top + para.line_height / 2 + para.size * STRIKE_RISE - raise)
				}
			}
		}
	}
}

// Two numbers, the smaller one first.
@(private)
min_max :: proc(a, b: f32) -> (lo, hi: f32) {
	return min(a, b), max(a, b)
}

// A line through or under the text of a span, from x1 to x2, with its
// top at y: over the selection, as the text is, in the color of the
// text. Where that is softer in a checked task, the display takes it
// from the state of the block.
@(private)
push_text_line :: proc(l: ^Layout, para: ^Para, style: document.Inline_Set, x1, x2, y: f32) {
	color := span_color(l, para, style, false)
	soft := span_color(l, para, style, true) != color
	append(&l.work.decor, Decor{x = x1, y = y, w = x2 - x1, h = line_thickness(para.size), color = color, above = true, soft_done = soft})
}

// The color behind text in "<mark>" with no color from the host: the
// one of the web page (`mark.md-highlight`).
HIGHLIGHT_COLOR :: base.Color{0xff, 0xd8, 0x4d, 140}

@(private)
highlight_color :: proc(l: ^Layout) -> base.Color {
	return l.style.highlight.a != 0 ? l.style.highlight : HIGHLIGHT_COLOR
}

// The width of a line through or under text of a size, in whole points.
@(private)
line_thickness :: proc(size: f32) -> f32 {
	return max(1, math.round(size / 14))
}

@(private)
marker_text :: proc(l: ^Layout, part, slot: int) -> string {
	b := &l.doc.parts[part].blocks[slot]
	#partial switch b.marker {
	case .Alert:
		// The title of an alert with no title of its own.
		if len(b.text.bytes) == 0 {
			return alert_default_title(l, l.doc.starts[part] + slot, b)
		}
	case .Number:
		return fmt.tprintf("%d.", b.number)
	case .Note:
		// The number of the footnote; none for a footnote that no text
		// refers to.
		if b.number > 0 {
			return fmt.tprintf("%d.", b.number)
		}
	}
	// A bullet is a circle and a task a box, with no text
	// (`place_marker`).
	return ""
}

// The circle of a bullet, in sizes of the body text: how far across it
// is (a quarter of the size of the text, as the bullet of a text font),
// and how far it stands in from the edge of the step of its list, at
// about the middle of where the "-" of a list line is drawn in an editor
// that keeps it (a step of 0.75, and half of the "-").
BULLET_SIZE :: 0.25
BULLET_IN :: 0.8
// The width that the number of an item has room in, left of its text, in
// body sizes: more than a number of many digits needs, so it is one line.
NUMBER_ROOM :: 6.0
// The room between the number of an item and its text, in body sizes.
BULLET_GAP :: 0.35
// Where the middle of a bullet or of a check box is above the line
// that the text stands on, in heights of the small letters: where the
// bullet of a font has its middle, a little above the middle of those
// letters. The middle of the line box is higher (near the middle of
// the capital letters), and a mark there looks too high beside small
// letters.
MARKER_MIDDLE :: 0.6

// The height of the middle of the mark of a list item (`MARKER_MIDDLE`)
// in a line at `y` with text of a font, and the line that the text
// stands on. With no font, the middle of the line and no line of text:
// a mark beside a block with no text (a rule).
@(private)
marker_middle :: proc(y, line_height: f32, text_font: base.Font) -> (middle, baseline: f32) {
	if text_font == nil {
		return y + line_height / 2, 0
	}
	ascent, descent, x_height := text.font_metrics(text_font)
	baseline = line_baseline(y, line_height, ascent, descent)
	return baseline - MARKER_MIDDLE * x_height, baseline
}

// The line that text stands on in a line of the page at `top`: the
// height of the font is in the middle of the height of the line.
line_baseline :: proc(top, line_height, ascent, descent: f32) -> f32 {
	return top + (line_height - (ascent + descent)) / 2 + ascent
}

// Part `t` of the way from one color to another.
@(private)
mix :: proc(a, b: base.Color, t: f32) -> base.Color {
	lerp :: proc(x, y: u8, t: f32) -> u8 {
		return u8(math.round(f32(x) + (f32(y) - f32(x)) * t))
	}
	return {lerp(a.r, b.r, t), lerp(a.g, b.g, t), lerp(a.b, b.b, t), lerp(a.a, b.a, t)}
}

@(private)
estimate_lines :: proc(length: int, size, width: f32) -> f32 {
	CHAR :: 0.5
	return max(math.ceil(f32(length) * CHAR * size / width), 1)
}

// The side of a task's check box, in points.
task_box_size :: proc(m: base.Metrics) -> f32 {
	return math.round(m.body * TASK_BOX)
}

@(private)
place_task :: proc(l: ^Layout, b: ^document.Block, x, width, y, line_height: f32, text_font: base.Font) {
	size := task_box_size(l.m)
	bx := block_rtl(b) ? math.round(x + width + l.m.body * TASK_GAP) : math.round(x - l.m.body * TASK_GAP - size)
	// Not on a whole point here: that is a point of the page, and y is
	// from the top of the part (`tasks_between`).
	middle, _ := marker_middle(y, line_height, text_font)
	by := middle - size / 2
	append(&l.work.tasks, Task{bx, by, len(l.work.boxes) - 1})
}

@(private)
place_marker :: proc(l: ^Layout, b: ^document.Block, x, width, y, line_height: f32, text_font: base.Font) {
	if b.marker == .Task_Open || b.marker == .Task_Done {
		place_task(l, b, x, width, y, line_height, text_font)
		return
	}
	// A mark that is being typed is the text of the block: no item yet.
	if b.typed {
		return
	}
	rtl := block_rtl(b)
	if b.marker == .Bullet {
		// A circle, not the bullet of the font: that one is a fifth of
		// the size of the text in the system font, and each font has
		// its own. In the color of the text of the item: softer in a
		// quote.
		across := BULLET_SIZE * l.m.body
		middle, baseline := marker_middle(y, line_height, text_font)
		top := middle - across / 2
		bx := rtl ? x + width + l.m.list_indent - BULLET_IN * l.m.body - across : x - l.m.list_indent + BULLET_IN * l.m.body
		append(&l.work.decor, Decor {
			x           = bx,
			y           = top,
			w           = across,
			h           = across,
			color       = quoted(b) ? l.style.secondary : l.style.text,
			radius      = across / 2,
			to_baseline = text_font != nil ? baseline - top : 0,
			kind        = text_font != nil ? .Mark : .Fill,
		})
		return
	}
	if b.marker == .Alert {
		// The icon; the title is laid out as the text of the block. A
		// "<details>" has none, only its chevron (`place_alert_title`).
		if kind, _ := document.alert_of(b); kind != .Details {
			place_alert_icon(l, b, x, width, y)
		}
		return
	}
	label := marker_text(l, l.open, len(l.work.boxes) - 1)
	if label == "" {
		return
	}
	paras := &l.work.paras
	append(paras, Para{block = i32(len(l.work.boxes) - 1), len = len(label), rtl = rtl, size = l.m.body, line_height = line_height, quote = quoted(b)})
	shape_marker(l, &paras[len(paras) - 1], label)
	room := NUMBER_ROOM * l.m.body
	if rtl {
		place_para(l, len(paras) - 1, x + width + BULLET_GAP * l.m.body, y, room, .Left)
	} else {
		place_para(l, len(paras) - 1, x - BULLET_GAP * l.m.body - room, y, room, .Right)
	}
}

// `figure`: the block shows as a figure, which has the space of a table
// above it, as in the web page. None after empty lines (`follows_empty`,
// from `after_empty`): each empty line of the source is a line of the
// page (`empty_height`), and those lines are the space above the block;
// a heading has half of its size more, so it is nearer to its own text,
// but not in a list item, which has the spacing of the list.
@(private)
space_above :: proc(l: ^Layout, follows_empty: bool, b: ^document.Block, heading_size: f32, figure := false) -> f32 {
	lead := b.kind == .Heading && b.spacing == .Block ? 0.5 * heading_size : 0
	if follows_empty {
		return lead
	}
	switch b.spacing {
	case .List_Start:
		return l.m.paragraph
	case .Item:
		return l.m.list_item
	case .Continuation:
		return l.m.list_item * 2
	case .Block:
	}
	#partial switch b.kind {
	case .Heading:
		return 0.6 * l.m.body + lead
	case .Table:
		return l.m.large_block
	case .Code:
		if figure {
			return l.m.large_block
		}
	}
	return l.m.paragraph
}

// True for a block that has empty lines of the block before it above it.
// They show also after a block in a closed alert: a line with nothing in
// it ends a quote, so they are lines after the alert.
@(private)
after_empty :: proc(l: ^Layout, block: int) -> bool {
	return block > 0 && document.block_at(l.doc, block - 1).empties > 0
}

// The block after the range of a change: the empty lines above it, its
// space above, are of the last block of the range, so with none where it
// had some, or some where it had none, it is laid out again. With no
// records, its part gets another estimate (`remake_blocks`), which has
// that space too: no box says what it was. True when it was done.
@(private)
remake_after :: proc(l: ^Layout, change: document.Change) -> bool {
	next := change.first + change.added
	if next >= change.count {
		return false
	}
	p, slot := document.locate(l.doc, next)
	if slot < len(l.parts[p].boxes) && l.parts[p].boxes[slot].after_empty == after_empty(l, next) {
		return false
	}
	remake_range(l, next, 1)
	return true
}

// The room of one empty line of the source: a line of body text.
@(private)
empty_height :: proc(l: ^Layout) -> f32 {
	return math.round(l.m.body * l.m.line_height)
}

// The height of a block that is not laid out, with the space above it:
// from the size of its text, with no shaping.
@(private)
estimate_block :: proc(l: ^Layout, block: int, b: ^document.Block) -> f32 {
	if block_hidden(l, block, b) {
		return empties_height(l, block, b)
	}
	if b.release != .None {
		return estimate_release(l, block, b)
	}
	first := block == 0
	MONO_CHAR :: 0.6
	x, right := nest_x(l, b)
	width := max(l.column - x - right, ROOM_LEAST)
	size := l.m.body * HEADING_SCALE[b.kind == .Heading ? b.level : 0]
	height: f32
	switch b.kind {
	case .Paragraph, .Heading:
		line := text_line_height(l, b)
		height = estimate_lines(len(b.text.bytes), size, width) * line
		// And what its pictures are higher than a line.
		height += estimate_images(l, b, {size = size, line_height = line, limit = width})
		if b.card {
			height += 2 * code_pad(l)
		}
	case .Code:
		line := math.round(l.m.code_size * CODE_LINE_HEIGHT)
		per_line := max(width - 2 * code_pad(l), ROOM_LEAST) / (MONO_CHAR * l.m.code_size)
		// Each line of the code, found by its line break: a new layout
		// does this for all of the code of the document.
		lines: f32
		rest := b.text.bytes
		for {
			end := bytes.index_byte(rest, '\n')
			lines += max(math.ceil(f32(end < 0 ? len(rest) : end) / per_line), 1)
			if end < 0 {
				break
			}
			rest = rest[end + 1:]
		}
		height = lines * line + 2 * code_pad(l)
	case .Rule:
		height = 1
	case .Table:
		_, pad_y := cell_pad(l)
		height = f32(document.table_rows(b)) * (math.round(l.m.body * l.m.line_height) + 2 * pad_y)
	}
	// The lines of its empty paragraphs.
	height += empties_height(l, block, b)
	// The padding of the cards of the alerts that start and end at it.
	above, below := alert_room(l, b, 0, shown_closes(l, block, b))
	return height + (first ? 0 : space_above(l, after_empty(l, block), b, size)) + above + below
}

// The estimated height of the blocks of a part from one of them on.
@(private)
estimate :: proc(l: ^Layout, part, from: int) -> (height: f32) {
	blocks := document.part_blocks(l.doc.parts[part])
	for &b, slot in blocks[min(from, len(blocks)):] {
		height += estimate_block(l, l.doc.starts[part] + from + slot, &b)
	}
	return
}

// How far the text of a block stands in from the column for its lists.
// A mark that is being typed at the caret (`Shape.typed`) is no list
// item yet: it stands at the edge of the step, where its line starts, and
// moves in only at the space that makes it a list item.
list_x :: proc(l: ^Layout, b: ^document.Block) -> f32 {
	depth := b.typed ? b.list_depth - 1 : b.list_depth
	return f32(max(depth, 0)) * l.m.list_indent
}

nest_x :: proc(l: ^Layout, b: ^document.Block, block := -1) -> (left, right: f32) {
	depth := document.nest_depth(b)
	if depth == 0 {
		return
	}
	rtl := block_rtl(b)
	if block < 0 {
		if rtl {
			right = list_x(l, b)
		} else {
			left = list_x(l, b)
		}
		if document.quote_bars(b) == 0 {
			return
		}
		quotes := 0
		for level in 0 ..< depth {
			#partial switch level_kind(b, level, quotes) {
			case .Alert:
				pad, _, _ := alert_pad(l)
				left += pad
				right += pad
				quotes += 1
			case .Quote, .Html_Quote:
				if rtl {
					right += l.m.quote_indent
				} else {
					left += l.m.quote_indent
				}
				quotes += 1
			}
		}
		return
	}
	quotes, items := 0, 0
	for level in 0 ..< depth {
		#partial switch level_kind(b, level, quotes) {
		case .Item:
			if !(b.typed && items == b.list_depth - 1) {
				if container_rtl(l, block, b, level) {
					right += l.m.list_indent
				} else {
					left += l.m.list_indent
				}
			}
			items += 1
		case .Alert:
			pad, _, _ := alert_pad(l)
			left += pad
			right += pad
			quotes += 1
		case .Quote, .Html_Quote:
			if container_rtl(l, block, b, level) {
				right += l.m.quote_indent
			} else {
				left += l.m.quote_indent
			}
			quotes += 1
		}
	}
	return
}

// True for a block in a quote, whose text has the soft color of quotes;
// not for one only in alerts, which have the color of text.
quoted :: proc(b: ^document.Block) -> bool {
	if document.quote_bars(b) == 0 {
		return false
	}
	quotes := 0
	for level in 0 ..< document.nest_depth(b) {
		switch level_kind(b, level, quotes) {
		case .Quote, .Html_Quote:
			return true
		case .Alert:
			quotes += 1
		case .Item, .Details, .None:
		}
	}
	return false
}

// The space between the title of an alert and the block after it, as
// the web page has it (`.markdown-alert-title + *`).
ALERT_TITLE_GAP :: 6.0

// True when the block before a block is the title of the alert that the
// block goes on in: the block is the first one of its body.
@(private)
after_title :: proc(l: ^Layout, part, slot: int, b: ^document.Block) -> bool {
	// A list or a quote can start at the block, in the alert that goes
	// on from its title.
	if b.quote_depth == 0 {
		return false
	}
	index := l.doc.starts[part] + slot
	if index == 0 {
		return false
	}
	before := document.block_at(l.doc, index - 1)
	if before.marker != .Alert || before.closes != 0 {
		return false
	}
	// The body of a "<details>" has the space of the blocks of a page
	// below its title.
	kind, _ := document.alert_of(before)
	return kind != .Details
}

// The radius of the ends of the bar of a quote, which is 3 points wide.
QUOTE_BAR_RADIUS :: 1.5

@(private)
push_containers :: proc(l: ^Layout, b: ^document.Block, top, height: f32, closes: int) {
	if document.quote_bars(b) == 0 {
		return
	}
	block := l.doc.starts[l.open] + len(l.work.boxes) - 1
	depth := document.nest_depth(b)
	opens := depth - document.nest_opens(b)
	x := l.column_x
	right := l.column_x + l.column
	records, items := 0, 0
	for level in 0 ..< depth {
		kind := level_kind(b, level, records)
		if kind == .Item {
			if !(b.typed && items == b.list_depth - 1) {
				if container_rtl(l, block, b, level) {
					right -= l.m.list_indent
				} else {
					x += l.m.list_indent
				}
			}
			items += 1
			continue
		}
		// A "<details>" has no bar, no card, and no room.
		if kind == .Details {
			continue
		}
		records += 1
		above, _ := alert_room(l, b, level, closes)
		gap: f32
		corners: bit_set[Corner;u8]
		if level < opens {
			gap = l.gap
		} else {
			gap = above
			corners += {.Top_Left, .Top_Right}
		}
		if level >= depth - closes {
			corners += {.Bottom_Left, .Bottom_Right}
		}
		if kind == .Alert {
			append(&l.work.decor, Decor{x = x, y = top - gap, w = right - x, h = height + gap, color = l.style.code_background, radius = CODE_RADIUS, corners = corners, kind = .Card})
			pad, _, _ := alert_pad(l)
			x += pad
			right -= pad
		} else if container_rtl(l, block, b, level) {
			append(&l.work.decor, Decor{x = right - 3, y = top - gap, w = 3, h = height + gap, color = l.style.quote_bar, radius = QUOTE_BAR_RADIUS, corners = corners, kind = .Bar})
			right -= l.m.quote_indent
		} else {
			append(&l.work.decor, Decor{x = x, y = top - gap, w = 3, h = height + gap, color = l.style.quote_bar, radius = QUOTE_BAR_RADIUS, corners = corners, kind = .Bar})
			x += l.m.quote_indent
		}
	}
}

// The kind of a container of a block at a level: past the ones that the
// block knows the kinds of, a quote while it has fewer `records` (bars
// and cards) than its `document.quote_bars`.
@(private)
level_kind :: proc(b: ^document.Block, level, records: int) -> document.Nest_Kind {
	if level >= document.NEST_MOST {
		return records < document.quote_bars(b) ? .Quote : .Item
	}
	return document.nest_at(b, level)
}

// The room of the cards of the alerts at a level of a block and in it
// that start at the block (`above`) and that end at it (`below`): the
// padding of each card above its first block and below its last one.
@(private)
alert_room :: proc(l: ^Layout, b: ^document.Block, level, closes: int) -> (above, below: f32) {
	if b.quote_depth == 0 || (b.opens == 0 && closes == 0) {
		return
	}
	depth := min(document.nest_depth(b), document.NEST_MOST)
	_, pad, _ := alert_pad(l)
	for inner in level ..< depth {
		if document.nest_at(b, inner) != .Alert {
			continue
		}
		if inner >= document.nest_depth(b) - document.nest_opens(b) {
			above += pad
		}
		if inner >= document.nest_depth(b) - closes {
			below += pad
		}
	}
	return
}

// The bottoms of the records of the containers of a block that is done
// (`push_containers`), and the room below it: the cards of the alerts
// that end at it have their padding below its text (`text_bottom`), and
// its empty paragraphs are below that, in the containers that go on
// after it. A container that ends at the block ends at its padding; one
// that goes on reaches to the bottom of the box, so its record and the
// one of the next block meet. Returns the bottom of the box.
@(private)
finish_containers :: proc(l: ^Layout, block: int, b: ^document.Block, box: ^Box, text_bottom: f32, closes: int) -> f32 {
	_, closing := alert_room(l, b, 0, closes)
	bottom := text_bottom + closing + empties_height(l, block, b)
	set_container_bottoms(l, l.work.decor[box.decor_first:], b, closes, text_bottom, bottom)
	return bottom
}

// The bottoms of the records of the containers of a block in the records
// of its box: at the padding below the text for a container that ends at
// the block, at the bottom of the box for one that goes on.
@(private)
set_container_bottoms :: proc(l: ^Layout, decor: []Decor, b: ^document.Block, closes: int, text_bottom, bottom: f32) {
	if document.quote_bars(b) == 0 {
		return
	}
	depth := document.nest_depth(b)
	level, records := 0, 0
	for &d in decor {
		if d.kind != .Bar && d.kind != .Card {
			continue
		}
		// A level of a list or a "<details>" has no record.
		for level < depth {
			kind := level_kind(b, level, records)
			if kind != .Item && kind != .Details {
				break
			}
			level += 1
		}
		if level >= depth {
			break
		}
		_, below := alert_room(l, b, level, closes)
		d.h = (level >= depth - closes ? text_bottom + below : bottom) - d.y
		level += 1
		records += 1
	}
}

// How many blocks of a part have all their records.
@(private)
blocks_done :: proc(part: ^Part) -> int {
	// The block in progress has its box already.
	return part.in_block ? len(part.boxes) - 1 : len(part.boxes)
}

// Lays out blocks of a part, from where its layout is, until the part
// has records down to `until` (from its top) and for the block
// `until_slot`. Returns true when it made records. The caller sums the
// tops again.
@(private)
advance :: proc(l: ^Layout, index: int, until: f32, until_slot: int) -> bool {
	{
		// Nothing to do for a part that has what the caller wants: no
		// records are moved for it.
		part := &l.parts[index]
		if part.complete || (part.y >= until && blocks_done(part) > until_slot) {
			return false
		}
	}
	open_for_work(l, index)
	defer free_all(context.temp_allocator)
	blocks := l.doc.parts[index]
	work := &l.work
	progressed := false
	for {
		// The block in progress has its box already.
		slot := l.in_block ? len(work.boxes) - 1 : len(work.boxes)
		if slot >= blocks.count || (l.y >= until && slot > until_slot) {
			break
		}
		progressed = true
		b := &blocks.blocks[slot]
		block := l.doc.starts[index] + slot
		// A block of the body of a closed alert does not show: a box with
		// no records (folds.odin), with no height but for the empty lines
		// of the last block of the body (`shows_empties`): they show below
		// the closed alert.
		if !l.in_block && block_hidden(l, block, b) {
			// Its estimate (`estimate_block`) goes out of the rest of the
			// part, as for a block that shows.
			top := l.y
			l.y += empties_height(l, block, b)
			open_part(l).rest -= l.y - top
			append(&work.boxes, Box{top = top, bottom = l.y, line_first = len(work.lines), line_end = len(work.lines), decor_first = len(work.decor), decor_end = len(work.decor), para_first = len(work.paras), para_end = len(work.paras), row_first = i32(len(work.rows)), row_end = i32(len(work.rows)), after_empty = after_empty(l, block)})
			show_work(l)
			continue
		}
		// The containers that end at the block as it shows: the title
		// of a closed alert ends its card.
		closes := shown_closes(l, block, b)
		new_lines := len(work.lines)
		left, right := nest_x(l, b, block)
		x := l.column_x + left
		width := l.column - left - right
		heading_size := l.m.body * HEADING_SCALE[b.kind == .Heading ? b.level : 0]

		// A code block that shows as its figure (figures.odin). A figure
		// is laid out in one step; the code under the message of one that
		// failed can be in progress, as the lines of a code block, and
		// goes on with the figure that it started with: its key is a copy
		// of all of the code, too much for each step of a long one.
		figure, is_figure := Block_Figure{}, false
		if l.in_block {
			figure, is_figure = l.figure, l.figure.failed
		} else if b.kind == .Code {
			figure, is_figure = block_figure(l, b)
		}
		if !l.in_block {
			// The first block of the document has no space above it.
			follows_empty := after_empty(l, block)
			l.gap = index > 0 || slot > 0 ? space_above(l, follows_empty, b, heading_size, is_figure) : 0
			if b.release != .None {
				l.gap = release_gap(l, block, b)
			}
			// The cards of the alerts that start at the block: the space
			// of a large block above each, and their padding above it.
			// After empty lines, those lines are the space above the card,
			// as below it. The block right after the title of an alert is
			// near it.
			if above, _ := alert_room(l, b, 0, closes); above > 0 {
				l.gap = max(l.gap, (index > 0 || slot > 0) && !follows_empty ? l.m.large_block : 0) + above
			} else if after_title(l, index, slot, b) {
				_, _, l.gap = alert_pad(l)
			}
			l.y += l.gap
			// The block has a box from here on: its estimate goes out of
			// the rest of the part. The estimate of a block is made one
			// time for the first height of the part and one time here.
			part := open_part(l)
			part.block_rest = estimate_block(l, block, b)
			part.rest -= part.block_rest
			append(&work.boxes, Box{top = l.y, bottom = l.y, line_first = len(work.lines), decor_first = len(work.decor), para_first = len(work.paras), row_first = i32(len(work.rows)), after_empty = follows_empty})
			l.in_block = true
			l.next = 0
			l.figure = figure
			// The marker of a list item stands at the first line of its
			// first block, whatever the kind of the block.
			body_line := math.round(l.m.body * l.m.line_height)
			switch b.kind {
			case .Paragraph:
				place_marker(l, b, x, width, l.y, body_line, block_font(l, b))
			case .Heading:
				place_marker(l, b, x, width, l.y, text_line_height(l, b), block_font(l, b))
			case .Code:
				if is_figure && figure.failed {
					// The line of the frame first; it and the bars of the
					// quotes grow with the lines (`place_message`).
					message_begin(l, b, x, width)
					zoom := zoom_of(l)
					place_marker(l, b, x, width, l.y + MESSAGE_PAD_Y * zoom, message_look(l, b, figure).line_height, block_font(l, b))
					break
				}
				if is_figure {
					// Its two records first: the first one of the box says
					// that it is a figure (`is_figure`).
					top := l.y
					l.y = place_figure(l, b, figure, x, top, width)
					place_marker(l, b, x, width, top, body_line, block_font(l, b))
					break
				}
				// The card and the quote bars are there from the first
				// line and grow with the block: a long one can stay in
				// progress while the reader is in it. They are the first
				// records of the box, so the marker comes after them.
				push_decor(l, x, l.y, width, 0, l.style.code_block, CODE_RADIUS, l.style.code_border)
				push_containers(l, b, l.y, 0, closes)
				// The colors of its code, for the display.
				code_colors_want(l.colors, l.doc.starts[index] + slot, b)
				place_marker(l, b, x, width, l.y + code_pad(l), math.round(l.m.code_size * CODE_LINE_HEIGHT), block_font(l, b))
			case .Table:
				// The first row of a table is its header.
				_, pad_y := cell_pad(l)
				place_marker(l, b, x, width, l.y + pad_y, body_line, span_font(l, {}, l.m.body, true))
			case .Rule:
				place_marker(l, b, x, width, l.y - body_line / 2, body_line, nil)
			}
		}
		box := &work.boxes[slot]
		finished := true

		switch b.kind {
		case .Paragraph, .Heading:
			look := Text_Look {
				size        = heading_size,
				line_height = text_line_height(l, b),
				heading     = b.kind == .Heading,
				quote       = quoted(b),
				limit       = width,
			}
			if b.release != .None {
				l.y = place_release_text(l, b, x, l.y, width)
				break
			}
			if b.card {
				// The text in the card of a code block, in its font:
				// the card around all of the lines, with its padding.
				card := len(work.decor)
				top := l.y
				push_decor(l, x, top, width, 0, l.style.code_block, CODE_RADIUS, l.style.code_border)
				look.size = l.m.code_size
				look.line_height = math.round(l.m.code_size * CODE_LINE_HEIGHT)
				look.mono = true
				para := make_para(l, &b.text, 0, len(b.text.bytes), look)
				pad := code_pad(l)
				l.y = place_para(l, para, x + pad, top + pad, max(width - 2 * pad, ROOM_LEAST)) + pad
				work.decor[card].h = l.y - top
				break
			}
			if b.marker == .Alert {
				// The title of an alert, after its icon (`place_marker`),
				// in the color of its kind. The title of a "<details>" has
				// the look of the text of the page.
				// A picture or a formula in it is no wider than the room
				// of its text.
				room := alert_title_room(l, b, width)
				if alert_small_title(b) {
					look = alert_title_look(l, room)
				} else {
					look.limit = room
				}
				if len(b.text.bytes) > 0 {
					para := make_para(l, &b.text, 0, len(b.text.bytes), look)
					l.y = place_alert_title(l, block, b, para, x, l.y, width)
					break
				}
				// No title of its own: the type of its tag, as the number
				// of a list item is text of no source (`marker_text`), or
				// the word of the host for a "<details>".
				label := marker_text(l, l.open, slot)
				if label == "" {
					l.y += look.line_height
					break
				}
				append(&work.paras, Para{block = i32(slot), len = len(label), look = look})
				shape_marker(l, &work.paras[len(work.paras) - 1], label)
				l.y = place_alert_title(l, block, b, len(work.paras) - 1, x, l.y, width)
				break
			}
			para := make_para(l, &b.text, 0, len(b.text.bytes), look)
			text_lines := len(work.lines)
			l.y = place_para(l, para, x, l.y, width, block_align(l, b, work.paras[para].rtl))
			if b.pictured {
				settle_marker(l, slot, text_lines)
			}
		case .Code:
			if is_figure && figure.failed {
				finished = place_message(l, b, slot, figure, x, width, slot <= until_slot ? max(f32) : until)
				break
			}
			if is_figure {
				break
			}
			// All of a block that the caller wants to its end.
			pad := code_pad(l)
			finished = place_code(l, b, x, width, slot <= until_slot ? max(f32) : until, code_look(l, b), pad, pad, len(b.text.bytes), true)
			// Down to the padding below the last line that is there.
			bottom := l.y + pad
			for &d in work.decor[box.decor_first:][:1 + document.quote_bars(b)] {
				d.h = bottom - d.y
			}
			if finished {
				l.y = bottom
			}
		case .Rule:
			push_decor(l, x, l.y, width, 1, l.style.rule)
			l.y += 1
		case .Table:
			if document.release_grid(b) {
				place_release_grid(l, block, b, x, width)
				break
			}
			// All of a table that the caller wants to its end.
			finished = place_table(l, b, x, width, slot <= until_slot ? max(f32) : until)
		}

		if finished {
			// A code block and a table have their bars from their first
			// step on.
			if b.kind != .Code && b.kind != .Table {
				push_containers(l, b, box.top, l.y - box.top, closes)
			}
			l.in_block = false
			// Each empty paragraph after the block has a line of its
			// own at the bottom of the box of the block, where a caret
			// can be: below the padding of the cards of the alerts that
			// end at it.
			l.y = finish_containers(l, block, b, box, l.y, closes)
		}
		box.bottom = l.y
		box.line_end = len(work.lines)
		box.decor_end = len(work.decor)
		box.para_end = len(work.paras)
		box.row_end = i32(len(work.rows))
		show_work(l)
		part := open_part(l)
		// The new lines keep their shaped text only inside the window.
		if first, end := trim(l, part, new_lines, len(part.lines)); first < end {
			note_live(part, first, end)
		}
	}
	if !progressed {
		return false
	}
	end_work(l)
	return true
}

// After work on the open part: the part has how far its layout is and
// its height, and a part with all its blocks is closed.
@(private)
end_work :: proc(l: ^Layout) {
	part := open_part(l)
	blocks := l.doc.parts[l.open]
	work := &l.work
	part.y, part.in_block, part.next, part.figure = l.y, l.in_block, l.next, l.figure
	if !l.in_block && len(work.boxes) == blocks.count {
		part.height = l.y
		part.complete = true
		close_part(l)
	} else {
		// What is laid out, and an estimate for the rest: of the blocks
		// with no box, and of the block in progress.
		part.complete = false
		part.height = l.y + max(part.rest, 0)
		if l.in_block {
			part.height += in_block_rest(l, part, &blocks.blocks[len(work.boxes) - 1], work.boxes[len(work.boxes) - 1])
		}
	}
}

// The estimated height of what is left of the block that a part is laid
// out in (`Part.in_block`), below `part.y`: the part's height has it, and
// so does the frame of the block (`block_frames`).
in_block_rest :: proc(l: ^Layout, part: ^Part, b: ^document.Block, box: Box) -> f32 {
	if b.kind == .Table {
		// What is left of a table: each row that has no records is as
		// high as the rows above it are, which is its real height in a
		// table with no cell of two lines. And its empty paragraphs,
		// which come at its end.
		rest := (part.y - box.top) / f32(max(part.next, 1)) * f32(max(document.table_rows(b) - part.next, 0))
		return rest + f32(b.empties) * empty_height(l)
	}
	// What is left of a code block: of its first estimate, the share of
	// the bytes that have no line yet. No look at the bytes again: a long
	// block is laid out in many calls.
	bytes := len(b.text.bytes)
	return part.block_rest * f32(max(bytes - part.next, 0)) / f32(max(bytes, 1))
}

// Some blocks of a part got other content at their place in memory
// (`document.commit`, for as many blocks as before): `count` blocks from
// the block `first` of the part on. The records of the other blocks of
// the part stay. The ones below the change move by what the new text is
// higher. The caller sums the tops again.
@(private)
remake_blocks :: proc(l: ^Layout, index, first, count: int) {
	if first >= len(l.parts[index].boxes) {
		// No records of them: the part has another estimate. Not
		// through `end_work` for a part with no records at all, which
		// stays closed.
		part := &l.parts[index]
		part.rest = estimate(l, index, len(part.boxes))
		if len(part.boxes) == 0 {
			part.height = part.y + part.rest
		} else {
			open_for_work(l, index)
			end_work(l)
		}
		return
	}
	open_for_work(l, index)
	part := open_part(l)
	work, below := &l.work, &l.below
	// The layout of the part as it was. What it keeps of a table in
	// progress is not of a changed block.
	was := part^
	part.table = {}
	a := work.boxes[first]
	above := first > 0 ? work.boxes[first - 1].bottom : part_start(l, index)
	// The records below the changed blocks stay when the layout of the
	// part was past those blocks. If not (the change is in the block
	// that the layout was at, or reaches blocks with no records), the
	// part keeps its records down to the change.
	stays := first + count <= blocks_done(part)
	b := stays ? work.boxes[first + count - 1] : work.boxes[len(work.boxes) - 1]
	// Out of the way of the layout of the changed blocks, which puts its
	// records at the end.
	rest := Cut{box = first + count, line = b.line_end, decor = b.decor_end, para = b.para_end, task = tasks_before(work, first + count), row = int(b.row_end), top = b.bottom}
	keep := Cut{box = first, line = a.line_first, decor = a.decor_first, para = a.para_first, task = tasks_before(work, first), row = int(a.row_first), top = a.top}
	cut_work(work, below, keep, rest, stays)
	show_work(l)
	l.y, l.in_block, l.next, l.figure = above, false, 0, {}
	// The lines that can have shaped text: the ones above the change now,
	// then the new ones, then the ones below.
	part.live_first, part.live_end = min(was.live_first, a.line_first), min(was.live_end, a.line_first)
	if !stays {
		// The block in progress has no records now.
		table_progress_delete(&was.table)
		part.rest = estimate(l, index, first)
		end_work(l)
		return
	}
	// The layout of the part is above the changed blocks for a moment.
	// `advance` takes each block that it lays out from the estimate of
	// what is left of the part; these were not in it.
	part.y, part.in_block, part.complete = above, false, false
	advance(l, index, 0, first + count - 1)
	if l.open != index {
		// The changed blocks were the last ones: the part is complete.
		return
	}
	part = open_part(l)
	part.rest, part.block_rest, part.table = was.rest, was.block_rest, was.table
	// The records below again, after the new ones, each as much lower
	// as the changed blocks are higher.
	down := l.y - b.bottom
	put_below(l, part, rest, down, was)
	// The layout of the part is where it was, that much lower.
	l.y, l.in_block, l.next, l.figure = was.y + down, was.in_block, was.next, was.figure
	end_work(l)
}

// Where the records of a part are cut: the first box, line, decor, text,
// task, and row of a table from there on, and the top of what is there.
@(private)
Cut :: struct {
	box, line, decor, para, task, row: int,
	top:                               f32,
}

// How many tasks of the work are of blocks before `block`: the tasks go
// down the blocks.
@(private)
tasks_before :: proc(work: ^Work, block: int) -> (tasks: int) {
	for tasks < len(work.tasks) && work.tasks[tasks].block < block {
		tasks += 1
	}
	return
}

// Takes the records of the work from `keep` on out of it: the ones
// before `rest` go, and the ones from `rest` on wait in `below`
// (`put_below`), when `stash`.
@(private)
cut_work :: proc(work, below: ^Work, keep, rest: Cut, stash: bool) {
	for line in work.lines[keep.line:rest.line] {
		text.line_destroy(line.line)
	}
	for para in work.paras[keep.para:rest.para] {
		text.paragraph_destroy(para.handle)
	}
	if stash {
		append(&below.boxes, ..work.boxes[rest.box:])
		append(&below.lines, ..work.lines[rest.line:])
		append(&below.decor, ..work.decor[rest.decor:])
		append(&below.paras, ..work.paras[rest.para:])
		append(&below.tasks, ..work.tasks[rest.task:])
		append(&below.rows, ..work.rows[rest.row:])
	}
	resize(&work.boxes, keep.box)
	resize(&work.lines, keep.line)
	resize(&work.decor, keep.decor)
	resize(&work.paras, keep.para)
	resize(&work.tasks, keep.task)
	resize(&work.rows, keep.row)
}

// The records of `below` (`cut_work`) again, after the ones of the work,
// as much lower as `down`; `rest` is where they were. Gives how many
// lines, decor, texts, and rows more are before them now.
@(private)
put_below :: proc(l: ^Layout, part: ^Part, rest: Cut, down: f32, was: Part) -> (lines, decor, paras, rows: int) {
	work, below := &l.work, &l.below
	lines, decor, paras, rows = len(work.lines) - rest.line, len(work.decor) - rest.decor, len(work.paras) - rest.para, len(work.rows) - rest.row
	boxes, lines_at, decor_at, tasks_at, rows_at := len(work.boxes), len(work.lines), len(work.decor), len(work.tasks), len(work.rows)
	append(&work.boxes, ..below.boxes[:])
	append(&work.lines, ..below.lines[:])
	append(&work.decor, ..below.decor[:])
	append(&work.paras, ..below.paras[:])
	append(&work.tasks, ..below.tasks[:])
	append(&work.rows, ..below.rows[:])
	work_clear(below)
	// Nothing to move for a change that keeps the height and the count of
	// each record, as a key in a cell of a table most often does.
	if down != 0 || lines != 0 || decor != 0 || paras != 0 || rows != 0 {
		for &box in work.boxes[boxes:] {
			box.top += down
			box.bottom += down
			box.line_first += lines
			box.line_end += lines
			box.decor_first += decor
			box.decor_end += decor
			box.para_first += paras
			box.para_end += paras
			box.row_first += i32(rows)
			box.row_end += i32(rows)
		}
		for &line in work.lines[lines_at:] {
			line.para += i32(paras)
			line.top += down
		}
		for &d in work.decor[decor_at:] {
			d.y += down
		}
		for &task in work.tasks[tasks_at:] {
			task.y += down
		}
		for &row in work.rows[rows_at:] {
			row.top += down
			row.decor += i32(decor)
			row.line += i32(lines)
		}
	}
	show_work(l)
	if was.live_end > rest.line {
		note_live(part, max(was.live_first, rest.line) + lines, was.live_end + lines)
	}
	return
}

// Lays out a part with all its blocks, or down to the block `until_slot`.
// `anchor`: the part that the view is at. The text of that part and of
// the parts below it stays where it is on the page: a part above it that
// gets another height moves the top of the page.
@(private)
lay_out_part :: proc(l: ^Layout, index, anchor: int, until_slot := max(int)) -> bool {
	part := &l.parts[index]
	before := part.height
	advance(l, index, 0, until_slot) or_return
	if index < anchor {
		l.origin -= f64(part.height) - f64(before)
	}
	sum_tops(l)
	return true
}

// The part that has a height of the page, or the nearest one. -1 for a
// layout with no part.
@(private)
part_at :: proc(l: ^Layout, y: f64) -> int {
	return min(first_part_below(l, y), len(l.parts) - 1)
}

// Lays out what the page has between two heights. `anchor_y` is the
// height that the view is at: the text there and below it stays where it
// is on the page (`lay_out_part`). Returns true when it made records.
lay_out :: proc(l: ^Layout, y0, y1, anchor_y: f64) -> (changed: bool) {
	// A document with no block has nothing to lay out.
	if len(l.parts) == 0 {
		return false
	}
	anchor := part_at(l, anchor_y)
	// From the anchor down. A part is laid out only down to the end of
	// the range, so a part with one very long block does not hold a frame.
	for p := max(part_at(l, y0), anchor); p < len(l.parts); p += 1 {
		part := &l.parts[p]
		if part.top >= y1 {
			break
		}
		if advance(l, p, f32(min(y1 - part.top, 1e30)), -1) {
			changed = true
			sum_tops(l)
		}
		if !part.complete {
			break
		}
	}
	// Then the parts above it, from the nearest one up. Each is laid out
	// with all its blocks: its real height says where its last lines are.
	for p := min(anchor - 1, part_at(l, y1)); p >= 0; p -= 1 {
		part := &l.parts[p]
		if part.top + f64(part.height) <= y0 {
			break
		}
		changed |= lay_out_part(l, p, anchor)
	}
	when ODIN_DEBUG {
		problem := check(l)
		assert(problem == "", problem)
	}
	return
}

// True when the page has its records between two heights.
laid_out :: proc(l: ^Layout, y0, y1: f64) -> bool {
	for p := first_part_below(l, y0); p < len(l.parts); p += 1 {
		part := &l.parts[p]
		if part.top >= y1 {
			break
		}
		if !part.complete && part.top + f64(part.y) < y1 {
			return false
		}
	}
	return true
}

// Lays out the last parts of the document, with all their blocks, until
// `height` points of its end have their records: the end of the page is
// then at its real height. `anchor_y` as for `lay_out`.
lay_out_end :: proc(l: ^Layout, height, anchor_y: f64) -> (changed: bool) {
	anchor := part_at(l, anchor_y)
	real: f64
	for p := len(l.parts) - 1; p >= 0 && real < height; p -= 1 {
		changed |= lay_out_part(l, p, anchor)
		real += f64(l.parts[p].height)
	}
	return
}

// Lays out a part down to one block, which a place is in
// (`restore_place`). That part is the anchor: it is where the view goes.
// With `view`, the height that the reader's view is at, the text there
// stays where it is instead: a part above it that gets its real height
// moves the top of the page and not that text (for a block that the
// view does not go to). Returns true when it made records.
lay_out_block :: proc(l: ^Layout, block: int, view: Maybe(f64) = nil) -> bool {
	if l.doc == nil || block < 0 || block >= l.doc.count {
		return false
	}
	p, slot := document.locate(l.doc, block)
	anchor := p
	if y, kept := view.?; kept {
		anchor = part_at(l, y)
	}
	return lay_out_part(l, p, anchor, slot)
}

// Lays out lines of a code block down to `until`, each as its own
// paragraph, so a very long block does not hold a frame. Returns true at
// the end of the block. `look`, the padding at the sides and above the
// first line, and the end of the code: of the card of a code block, or
// of the message of a figure (`place_message`). The code of a card is as
// the reader left it (wrapped, or moved sideways: `card`); the code under
// a message wraps in its frame, as on the web page.
@(private)
place_code :: proc(l: ^Layout, b: ^document.Block, x, width, until: f32, look: Text_Look, pad, pad_top: f32, end: int, card: bool) -> bool {
	bytes := b.text.bytes[:end]
	if l.next == 0 {
		l.y += pad_top
	}
	// A line of code is one line, as wide as its text, unless the reader
	// wrapped the block; it starts left of the card by as much as the
	// block moved sideways (code_blocks.odin).
	key := Code_Key{l.open, b.source}
	box := &l.work.boxes[len(l.work.boxes) - 1]
	view: Code_View
	if l.next == 0 {
		// A new block: the state that the reader gave it. Paper that
		// cannot scroll wraps its code.
		view = card && !fits_paper(l) ? l.code_views[key] : {wrapped = true}
		if view.table {
			// Of a table that was here before this block.
			view = {}
		}
		box.widest = view.wrapped ? -1 : 0
		box.code_x = view.x
	} else {
		// The rest of a block in progress: its lines go as its first
		// ones went, also after an edit above it gave it another key.
		view = {wrapped = box.widest < 0, x = box.code_x}
	}
	room := view.wrapped ? width - 2 * pad : UNWRAPPED
	count := 0
	for l.next <= len(bytes) {
		// Not past what the caller wants: a block can be many views long.
		if count > 0 && l.y >= until {
			code_settle(l, key, box, view.wrapped, width)
			return false
		}
		count += 1
		end := l.next
		for end < len(bytes) && bytes[end] != '\n' {
			end += 1
		}
		if end > l.next {
			// A line of the card of a code block knows its block, for the
			// fonts of its runs of color.
			para := make_para(l, &b.text, l.next, end, look, card ? i32(len(l.work.boxes) - 1) : -1)
			l.y = place_para(l, para, x + pad - view.x, l.y, room)
			if !view.wrapped {
				box.widest = max(box.widest, l.work.lines[len(l.work.lines) - 1].line.width)
			}
		} else {
			// An empty line has no paragraph, only its height.
			l.y += look.line_height
		}
		l.next = end + 1
	}
	code_settle(l, key, box, view.wrapped, width)
	return true
}

// The look of the lines of a code block.
@(private)
code_look :: proc(l: ^Layout, b: ^document.Block) -> Text_Look {
	size := l.m.code_size
	return {size = size, line_height = math.round(size * CODE_LINE_HEIGHT), mono = true, quote = quoted(b)}
}

// The lines of a code block that are laid out go no further sideways
// than its widest one of them needs (the card can be wider now, or the
// lines shorter), and not right of their place (a bounce of the host's
// scroll view): also for a block in progress, which the host has no
// scroll view for while its lines fit.
@(private)
code_settle :: proc(l: ^Layout, key: Code_Key, box: ^Box, wrapped: bool, width: f32) {
	if box.code_x == 0 {
		return
	}
	x := clamp(box.code_x, 0, code_most_x(l, box^, width))
	if x != box.code_x {
		code_lines_shift(l.work.lines[box.line_first:], l.work.paras[:], box.code_x - x)
		code_view_set(l, key, {wrapped = wrapped, x = x})
		box.code_x = x
	}
}
