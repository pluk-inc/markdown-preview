package layout

import "core:bytes"
import "core:math"
import "core:mem"
import "core:strings"

import "../base"
import "../document"
import "../text"

// The panel of front matter at the top of the page: the keys and the
// values of the front matter of the document (`document.front_matter`),
// as the header of a message shows its fields. Rows of one line with no
// room between them: the keys with a colon, in the color of the text, in a
// column as wide as the widest key; the values beside them, soft; the items of a sequence as
// tokens, of which the one below the pointer is darker. The rows are in a card with the fill and the line of the card of a
// code block. A reader can close the
// panel to its first row (`Layout.panel_closed`).
//
// The panel is no part of the document and no block of it: its bytes are
// no Markdown (`Document.hidden`), so it has no text that a caret or a
// selection can be in: a drag selects whole rows of it (`Panel.rows`).
// It is an area of its own above the first part
// (`sum_tops`), with its own records, which keep their shaped text: it
// is a few lines. A document with front matter and no block has it too.
Panel :: struct {
	height: f32, // 0 for no panel
	texts:  [dynamic]Panel_Text,
	lines:  [dynamic]Panel_Line,
	decor:  [dynamic]Decor, // y from the top of the page
	// The values that a reader can change, in their order on the page.
	values: [dynamic]Panel_Value,
	// The items of the sequences, in their order on the page: the room
	// of the text of each, for the token below the pointer.
	items:  [dynamic]Panel_Item,
	// The rows that show, one for each entry: a drag selects whole
	// rows, as it selects whole cells of a table (`panel_row_at`).
	rows:   [dynamic]Panel_Row,
	// For the control of a host that closes the panel: the right edge
	// of the rows, the top and the height of the first row, and how
	// many entries the front matter has.
	x, top, line: f32,
	entries: int,
	// The room of the field of a key in the row of a new entry
	// (`Panel_Edit.adding`), y from the top of the page; 0 wide for none.
	new_key: [4]f32,
	// A copy of the bytes that the document hides, which the entries are
	// read from: the source of the document is other memory after each
	// change of it.
	source: []u8,
	memory: mem.Dynamic_Arena, // of that copy and of the entries
	made:   bool, // the memory is in use
}

// A value of the panel that a reader can change: its entry, and the
// room of the value in its row (y from the top of the page), where a
// host puts the field that the reader types in.
Panel_Value :: struct {
	entry:      document.Front_Entry, // its texts are memory of the panel
	number:     int, // of the entry in the front matter (`Panel_Edit.entry`)
	x, y, w, h: f32,
}

// A row of the panel: its top (from the top of the page) and its height,
// and the lines of its entry in the source of the panel.
Panel_Row :: struct {
	y, h:  f32,
	lines: [2]int,
}

// What a reader changes in the panel now. It is of the layout and not
// of the panel, which is made again with each change.
Panel_Edit :: struct {
	// A value has a field of the host over it, which shows the value:
	// the panel gives the field its room and does not draw the value.
	typing: bool,
	entry:  int, // the number of its entry
	// For a value that is no sequence, the text in the field: the row
	// is as high as its lines.
	text:   [dynamic]u8,
	// For a sequence, how high the field is with its items, in points.
	height: f32,
	// A reader adds an entry: an empty row below the entry `after`, with
	// a field of the host in the column of the keys, which shows `key`.
	// The panel gives the field its room (`Panel.new_key`), and writes
	// the entry when the reader keeps the key (`front_entry_add`).
	adding: bool,
	after:  int,
	key:    [dynamic]u8,
}

@(private)
Panel_Text :: struct {
	shaped:      ^text.Paragraph,
	color:       base.Color,
	line_height: f32,
	hidden:      bool, // it has its room and is not drawn (`Panel_Edit.typing`)
}

// The text of one item of a sequence: y from the top of the page.
Panel_Item :: struct {
	x, y, w, h: f32,
	decor:      int, // its token in the shapes of the panel
}

@(private)
Panel_Line :: struct {
	of:     int, // in the texts of the panel
	line:   text.Line,
	x, top: f32, // points; the top counts from the top of the page
}

// The text of the panel is in the font and the size of code (a font of
// its own for a page with no code: each of its glyphs is made new in
// the first frame of a new process, `BENCHMARKS.md`). The room around
// it is in points, as in a view of the system, and grows
// with the zoom of the page (`zoom_of`): 8 between the keys and the
// values, and a card with 12 of room. Its corners are the ones of the card
// of a code block (`CODE_RADIUS`), which do not grow with the zoom.
//
// The height of a row of one line, in sizes of the text: 20 points for a
// text of 13, as a row of the system. In whole points (`panel_line`):
// rows at parts of a point are not all as high on a screen of one pixel
// for a point.
PANEL_LINE :: 20.0 / 13.0
PANEL_KEYS :: 0.4 // the column of the keys is not wider than this much of the width
PANEL_GAP :: 8.0 // between the widest key and the values
PANEL_PAD :: 12.0 // around the rows in the card
PANEL_CONTROL :: 24.0 // the room at the right of the rows for the control that closes the panel
// An item of a sequence is a token: the shape of the background of inline
// code (its height, its corners), in a soft blue (`Style.token`),
// with its text in the color of the text. The token below the pointer is
// darker (`Style.token_hover`).
TOKEN_INSET :: 5.0 // points at each side of its text, with the zoom of the page
TOKEN_HEIGHT :: CODE_SPAN_ABOVE + CODE_SPAN_BELOW
TOKEN_RADIUS :: 4.5 // points
TOKEN_GAP :: 4.0 // points between two tokens, with the zoom of the page

// Makes the panel of the document, when its front matter is other bytes
// than the ones of the panel that is there, or with `force` (another
// width or style). True when it made one, or took one away: the parts
// are at other heights of the page then (`sum_tops`).
@(private)
panel_begin :: proc(l: ^Layout, force := false) -> bool {
	hidden: []u8
	if l.doc != nil && !l.doc.unclosed && l.doc.hidden > 0 {
		hidden = l.doc.source[:min(l.doc.hidden, len(l.doc.source))]
	}
	if !force && bytes.equal(hidden, l.panel.source) {
		return false
	}
	had := l.panel.height > 0
	panel_destroy(l)
	if len(hidden) == 0 {
		return had
	}
	panel := &l.panel
	mem.dynamic_arena_init(&panel.memory, block_size = 4096)
	panel.made = true
	arena := mem.dynamic_arena_allocator(&panel.memory)
	panel.source = bytes.clone(hidden, arena)
	entries := document.front_matter(panel.source, len(panel.source), arena)
	if len(entries) == 0 {
		return had
	}
	size := panel_size(l)
	line := panel_line(l)
	card := page_top(l)
	zoom := zoom_of(l)
	y := card + PANEL_PAD * zoom
	left := l.column_x + PANEL_PAD * zoom
	room := max(l.column - (2 * PANEL_PAD + PANEL_CONTROL) * zoom, ROOM_LEAST)
	edit := &l.panel_edit
	panel.x, panel.top, panel.line, panel.entries = left + room + PANEL_CONTROL * zoom, y, line, len(entries)
	// The card first: it is below the token of an item.
	append(&panel.decor, Decor{x = l.column_x, y = card, w = l.column, color = l.style.code_block, radius = CODE_RADIUS, edge = l.style.code_border})
	shown := l.panel_closed ? entries[:1] : entries
	// The keys first: their column is as wide as the widest of them.
	Key :: struct {
		first, end: int, // in the lines of the panel
	}
	key_lines := make([]Key, len(shown))
	defer delete(key_lines)
	keys: f32
	for entry, e in shown {
		first := len(panel.lines)
		panel_text(l, strings.concatenate({entry.key, ":"}, arena), size, line, l.style.text, left, 0, PANEL_KEYS * room)
		key_lines[e] = {first, len(panel.lines)}
		for placed in panel.lines[first:] {
			keys = max(keys, placed.line.width)
		}
	}
	keys += PANEL_GAP * zoom
	value_x := left + keys
	value_w := max(room - keys, ROOM_LEAST)
	for entry, e in shown {
		row := y
		bottom := row + line
		for &placed, k in panel.lines[key_lines[e].first:key_lines[e].end] {
			placed.top = row + f32(k) * line
			bottom = max(bottom, placed.top + line)
		}
		// A closed panel shows its first row, and a reader changes none
		// of it.
		changes := entry.form != .Fixed && !l.panel_closed
		sequence := entry.form == .Flow || entry.form == .Block
		typed := changes && edit.typing && edit.entry == e
		switch {
		case typed && sequence:
			// The view of the host shows the items.
			bottom = max(bottom, row + max(edit.height, line))
		case typed:
			// The text in the field of the host, with its room and not
			// drawn. One line of room for no text.
			bottom = max(bottom, panel_text(l, string(edit.text[:]), size, line, l.style.secondary, value_x, row, value_w, true))
		case len(entry.items) > 0:
			bottom = max(bottom, panel_items(l, entry.items, value_x, row, value_w))
		case entry.blank:
			// A sequence with no item shows nothing, and has a line for
			// a click.
		case entry.value == "":
			bottom = max(bottom, panel_text(l, "—", size, line, l.style.secondary, value_x, row, value_w))
		case:
			bottom = max(bottom, panel_text(l, entry.value, size, line, l.style.secondary, value_x, row, value_w))
		}
		if changes {
			append(&panel.values, Panel_Value{entry, e, value_x, row, value_w, bottom - row})
		}
		append(&panel.rows, Panel_Row{row, bottom - row, entry.lines})
		y = bottom
		if edit.adding && edit.after == e && !l.panel_closed {
			// The row of the new entry: the text of its key has its room
			// and is not drawn. Its value has none yet.
			width := PANEL_KEYS * room
			bottom = panel_text(l, string(edit.key[:]), size, line, l.style.text, left, y, width, true)
			panel.new_key = {left, y, width, bottom - y}
			y = bottom
		}
	}
	y += PANEL_PAD * zoom
	panel.decor[0].h = y - card
	// The room above the first block comes after the card (`part_start`):
	// the same room as above the card, and no more. On paper the margin
	// is the room above the card, and the card has the page's room below
	// it here, as on the screen.
	if on_paper(l) {
		y += l.m.page_pad * TOP_PAD
	}
	panel.height = y
	return true
}

@(private)
panel_destroy :: proc(l: ^Layout) {
	panel := &l.panel
	for line in panel.lines {
		text.line_destroy(line.line)
	}
	for t in panel.texts {
		text.paragraph_destroy(t.shaped)
	}
	delete(panel.texts)
	delete(panel.lines)
	delete(panel.decor)
	delete(panel.values)
	delete(panel.items)
	delete(panel.rows)
	if panel.made {
		mem.dynamic_arena_destroy(&panel.memory)
	}
	panel^ = {}
}

// One text of the panel at (x, y), in lines of `width`. Returns the y
// below its last line.
@(private)
panel_text :: proc(l: ^Layout, label: string, size, line_height: f32, color: base.Color, x, y, width: f32, hidden := false) -> f32 {
	if label == "" {
		return y + line_height
	}
	panel := &l.panel
	runs := [1]text.Run{{start = 0, end = len(label), font = font(l, .Mono, size)}}
	shaped := shape_text(l, label, runs[:])
	append(&panel.texts, Panel_Text{shaped, color, line_height, hidden})
	bottom := y
	for start := 0; true; {
		broken := text.paragraph_next_line(shaped, start, max(width, ROOM_LEAST)) or_break
		append(&panel.lines, Panel_Line{len(panel.texts) - 1, broken, x, bottom})
		start = broken.end
		bottom += line_height
	}
	return bottom
}

@(private)
panel_size :: proc(l: ^Layout) -> f32 {
	return l.m.code_size
}

@(private)
panel_line :: proc(l: ^Layout) -> f32 {
	return math.round(PANEL_LINE * panel_size(l))
}

// How wide the panel makes a text, in points: for a host that shows the
// items of a sequence in a view of its own, at their places on the page.
// The width of its line, as `panel_items` takes it for the place of the
// next item (and not the width of `text.text_width`, which is another
// measure of the same text).
panel_text_width :: proc(l: ^Layout, label: string) -> f32 {
	runs := [1]text.Run{{start = 0, end = len(label), font = font(l, .Mono, panel_size(l))}}
	shaped := shape_text(l, label, runs[:])
	defer text.paragraph_destroy(shaped)
	broken := text.paragraph_next_line(shaped, 0, max(f32)) or_else text.Line{}
	return broken.width
}

// The items of a sequence as tokens, from (x, y) to the right and down in
// rows of `width`. An item is one piece: it goes to the next row as a
// whole. The token below the pointer (`Layout.panel_hover`) is darker.
// Returns the y below the last row.
@(private)
panel_items :: proc(l: ^Layout, items: []string, x, y, width: f32) -> f32 {
	panel := &l.panel
	size := panel_size(l)
	line := panel_line(l)
	inset := TOKEN_INSET * zoom_of(l)
	gap := TOKEN_GAP * zoom_of(l)
	out := (line - min(TOKEN_HEIGHT * size, line)) / 2 // `panel_metrics` has this height
	at_x, at_y := x, y
	for item in items {
		hovered := l.panel_hover == len(panel.items) + 1
		// The text first, at the left edge of the row: its width says if
		// the item is in this row, and it moves there.
		first := len(panel.lines)
		bottom := panel_text(l, item, size, line, l.style.text, x + inset, at_y, width - 2 * inset)
		lines := len(panel.lines) - first
		inner: f32
		for placed in panel.lines[first:] {
			inner = max(inner, placed.line.width)
		}
		wide := inner + 2 * inset
		if at_x > x && (at_x + wide > x + width || lines > 1) {
			// The next row, for an item that is too wide for the rest of
			// this one or has more than one line.
			for &placed in panel.lines[first:] {
				placed.top += line
			}
			at_x = x
			at_y += line
			bottom += line
		}
		for &placed in panel.lines[first:] {
			placed.x += at_x - x
		}
		append(&panel.items, Panel_Item{at_x + inset, at_y, inner, bottom - at_y, len(panel.decor)})
		color := hovered ? l.style.token_hover : l.style.token
		append(&panel.decor, Decor{x = at_x, y = at_y + out, w = wide, h = bottom - at_y - 2 * out, color = color, radius = TOKEN_RADIUS})
		at_x += wide + gap
		if lines > 1 {
			at_x = x
			at_y = bottom
		}
	}
	return at_x > x ? at_y + line : at_y
}

// The quads of the panel between two heights of the page, as `display`
// makes them for the parts.
@(private)
panel_display :: proc(
	l: ^Layout,
	cache: ^text.Glyph_Cache,
	y0, y1: f64,
	origin_y: f64,
	rects, glyphs: ^[dynamic]base.Quad,
	buffer: ^text.Glyph_Buffer,
) {
	panel := &l.panel
	if panel.height == 0 || l.origin + f64(panel.height) <= y0 || l.origin >= y1 {
		return
	}
	scale := cache.scale
	from, to := f32(y0 - l.origin), f32(y1 - l.origin)
	for d in panel.decor {
		if d.y + d.h >= from && d.y <= to {
			if has_edge(d) {
				quads := edged_quads(d, d.color, scale, l.origin, origin_y)
				append(rects, ..quads[:])
			} else {
				append(rects, rect_quad(d.x, d.y, d.w, d.h, d.color, d.radius, scale, l.origin, origin_y))
			}
		}
	}
	for placed in panel.lines {
		shown := &panel.texts[placed.of]
		if shown.hidden || placed.top + shown.line_height < from || placed.top > to {
			continue
		}
		baseline := line_baseline(placed.top, shown.line_height, placed.line.ascent, placed.line.descent)
		text.line_glyphs(placed.line, buffer)
		for run in buffer.runs {
			font := text.font_id(cache, run.font)
			for k in run.first ..< run.end {
				at := buffer.glyphs.at[k]
				py := f32(page_pixel(l.origin, baseline - f32(at.y), scale) - origin_y)
				if quad, ok := text.glyph_quad(cache, font, buffer.glyphs.id[k], (placed.x + f32(at.x)) * scale, py, shown.color); ok {
					append(glyphs, quad)
				}
			}
		}
	}
}

// The panel again, after a change of what a reader changes in it
// (`Panel_Edit`): the parts are at other heights of the page.
panel_remake :: proc(l: ^Layout) {
	panel_begin(l, true)
	sum_tops(l)
}

// The value of the panel that a reader can change at a point of the page
// (x in the view, y in document space): its number in `Panel.values`.
panel_value_at :: proc(l: ^Layout, x: f32, y: f64) -> (index: int, ok: bool) {
	top := f32(y - l.origin)
	for value, i in l.panel.values {
		if x >= value.x && x < value.x + value.w && top >= value.y && top < value.y + value.h {
			return i, true
		}
	}
	return
}

// The row of the panel at a point of the page (x in the view, y in
// document space). The room of the card around the rows is of the row
// next to it. With `drag`, each point above the end of the panel is in
// a row: a drag that started in the text goes on at each side of the
// card.
panel_row_at :: proc(l: ^Layout, x: f32, y: f64, drag := false) -> (row: int, ok: bool) {
	panel := &l.panel
	if len(panel.rows) == 0 || len(panel.decor) == 0 {
		return
	}
	top := f32(y - l.origin)
	card := panel.decor[0]
	if drag {
		if top >= card.y + card.h {
			return
		}
	} else if x < card.x || x >= card.x + card.w || top < card.y || top >= card.y + card.h {
		return
	}
	for r in panel.rows {
		if top < r.y + r.h {
			break
		}
		row += 1
	}
	return min(row, len(panel.rows) - 1), true
}

// How far the highlight of selected rows is out of the rows, in points
// with the zoom of the page. Its corners are the ones of the box of
// selected cells (`CELLS_RADIUS`).
PANEL_ROWS_OUTSET :: 6.0

// The highlight of the rows `first` to `end` (not with it), in the
// color of selected text, below the text of the panel.
panel_rows_quad :: proc(l: ^Layout, first, end: int, scale: f32, origin_y: f64, out: ^[dynamic]base.Quad) {
	panel := &l.panel
	if first < 0 || first >= end || end > len(panel.rows) || len(panel.decor) == 0 {
		return
	}
	zoom := zoom_of(l)
	card := panel.decor[0]
	inset := (PANEL_PAD - PANEL_ROWS_OUTSET) * zoom
	y := panel.rows[first].y
	last := panel.rows[end - 1]
	append(out, rect_quad(card.x + inset, y, card.w - 2 * inset, last.y + last.h - y, l.style.selection, CELLS_RADIUS * zoom, scale, l.origin, origin_y))
}

// The source of the rows `first` to `end` (not with it): the lines of
// their entries, and all of the front matter with its two marks when
// they are all of its entries.
panel_rows_source :: proc(l: ^Layout, first, end: int) -> []u8 {
	panel := &l.panel
	if first < 0 || first >= end || end > len(panel.rows) {
		return nil
	}
	if first == 0 && end == panel.entries {
		return panel.source[document.bom_size(panel.source):]
	}
	from, to := panel.rows[first].lines[0], panel.rows[end - 1].lines[1]
	return panel.source[clamp(from, 0, len(panel.source)):clamp(to, from, len(panel.source))]
}

// The pointer is at a point of the page (x in the view, y in document
// space), or on no part of the page: the item of a sequence below it
// has a darker token. True when it is another item than before: two
// tokens have another color, and nothing has another place.
panel_point :: proc(l: ^Layout, x: f32, y: f64, inside: bool) -> bool {
	hover := 0
	if inside && !l.panel_edit.typing {
		top := f32(y - l.origin)
		inset := TOKEN_INSET * zoom_of(l)
		for item, i in l.panel.items {
			if x >= item.x - inset && x < item.x + item.w + inset && top >= item.y && top < item.y + item.h {
				hover = i + 1
				break
			}
		}
	}
	if hover == l.panel_hover {
		return false
	}
	for now, at in ([2]int{l.panel_hover, hover}) {
		if now > 0 && now <= len(l.panel.items) {
			l.panel.decor[l.panel.items[now - 1].decor].color = at == 0 ? l.style.token : l.style.token_hover
		}
	}
	l.panel_hover = hover
	return true
}

// The numbers of the panel for a host that shows a value in a view of
// its own at the place of the page: in points, with the zoom of the
// page.
Panel_Metrics :: struct {
	size, line:                                           f32,
	token_inset, token_gap, token_height, token_radius: f32,
}

panel_metrics :: proc(l: ^Layout) -> Panel_Metrics {
	zoom := zoom_of(l)
	size := panel_size(l)
	line := panel_line(l)
	return {size, line, TOKEN_INSET * zoom, TOKEN_GAP * zoom, min(TOKEN_HEIGHT * size, line), TOKEN_RADIUS}
}
