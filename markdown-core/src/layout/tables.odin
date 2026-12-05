package layout

import "../base"
import "../document"
import "../text"
import "core:mem"
import "core:slice"
import "core:unicode"
import "core:unicode/utf8"

// Tables of many rows.
//
// Shaping the text of a cell is nearly all of the cost of a table (about
// 7 microseconds for a cell of two words), so a table shapes only the
// cells that it must:
//
// - The width of a column is the width of its widest cell. The width of
//   a cell is measured with no shaping (`cell_measure`), and only the
//   widest cells of each column are shaped, for their exact width
//   (`table_widths`).
// - A cell of plain text gets its records with no shaping
//   (`place_unshaped`): one line when its text fits in its column, and
//   the lines of its words when it does not. A line is shaped when the
//   page shows it or a caret is in it (`shaped_line`).
// - The rows are laid out down to where the caller wants them, as the
//   lines of a code block are (`place_table`): a table of 100,000 rows
//   has the records of the rows that the reader went to.
//
// A cell that is not plain text is shaped as each other text: a
// picture or a formula, text from right to left, text with a
// decoration (when its row is laid out), and text that does not fit in
// its column and has more than words (`text.widths_breaks_known`: not
// ASCII, or signs that a line can break at). A word that is not ASCII,
// or that a font shapes to other glyphs than the ones of its
// characters, is shaped one time for a font, not one time for each
// cell that has it (`text.Word`).
// So is each cell of a table of few cells (`TABLE_FEW`), which is laid
// out as each table was before this.

// Which tables measure their cells with no shaping.
Cell_Shaping :: enum u8 {
	// The tables of many cells (`TABLE_FEW`).
	Many,
	// No table: each cell is shaped, as a table of few cells is.
	Shaped,
	// Each table.
	Measured,
}

// A table with fewer cells than this has each of its cells shaped, with
// no `text.Widths`, and is laid out in one step. The widths of a font
// cost the shaping of each pair of characters that the cells have, one
// time for a layout: about 2 ms for the pairs of some hundred cells of
// words, which is more than the shaping of the cells of a small table
// (7 microseconds each). Most tables are small, and a document with
// only such tables pays nothing for the tables of many rows.
@(private)
TABLE_FEW :: 256

// The step that makes the widths of the columns keeps the shaped text
// of the first cells of the table that it shaped, as many as this at
// most, for the rows of that step: all of a table of few cells, and
// the rows of a first view. Not of each cell of a table of many rows,
// which would be all of its shaped text in memory at one time.
@(private)
TABLE_KEPT :: 1024

// A cell that was shaped for the width of its column (`table_widths`):
// which one, and the width of its shaped text on one line.
@(private)
Shaped_Cell :: struct {
	cell:  i32,
	width: f32,
}

// The cells that the step that makes the widths of the columns shaped,
// in the order of the table: working memory of that step. `texts` has
// the shaped text of the first of them, the ones below `TABLE_KEPT`,
// for the rows of that step; whoever takes one sets nil.
@(private)
Shaped_Cells :: struct {
	cells: [dynamic]Shaped_Cell,
	texts: [dynamic]^text.Paragraph,
}

// What a part keeps of its table in progress, for the next step.
@(private)
Table_Progress :: struct {
	// The widths of its columns, and after them the width of all of it
	// (`table_widths`).
	columns: []f32,
	// It is too wide for its room, and its columns are narrower than
	// their widest cells: a cell can have two lines.
	narrow:  bool,
	// Its cells that were shaped for their widths, in the order of the
	// table (text that is not ASCII, mostly): such a cell that is one
	// line gets its record with no second shaping in a later step too.
	shaped:  []Shaped_Cell,
}

@(private)
table_progress_delete :: proc(table: ^Table_Progress) {
	delete(table.columns)
	delete(table.shaped)
	table^ = {}
}

// True for a table that measures its cells with no shaping, and has
// lines that were never shaped.
@(private)
table_measured :: proc(l: ^Layout, b: ^document.Block) -> bool {
	return l.cells == .Measured || (l.cells == .Many && len(b.cells) >= TABLE_FEW)
}

// How many cells of a column are shaped for the width of the column: the
// ones with the largest widths that differ.
@(private)
TABLE_CHECKED :: 4

// How far the width of a cell with no shaping can be from the width of
// its shaped text, in points. The two are the same number but for the
// last digits (`text.Widths`). More than this in one of the cells that
// are shaped says that a font of the cell is not as `text.Widths` needs
// it: its text is measured no more, and shaped.
@(private)
TABLE_TOLERANCE :: 0.01

// A cell is one line with no shaping when its width is this much below
// the width of its column, in points. Each cell is, in a table that is
// not too wide for the page: a column has a point more than its widest
// cell.
@(private)
TABLE_FIT :: 0.5

// A cell with more bytes than this is shaped. The text system shapes a
// very long text in another way: a text of 20,000 characters is wider
// than `text.Widths` says (by 0.8 % in the font of the system), and one
// of 10,000 is not.
@(private)
TABLE_CELL_MOST :: 4096

@(private)
table_rows :: proc(b: ^document.Block) -> int {
	return b.columns > 0 ? len(b.cells) / b.columns : 0
}

// A cell that is measured with no shaping.
@(private)
Cell :: struct {
	width:           f32, // on one line
	ascent, descent: f32, // of its line
	// Its line needs no shaped text until it shows: it has text, no
	// decoration is on it (`span_decorated`), and no space is at its
	// end (which is no part of the width of a line).
	plain:           bool,
	// The numbers of each of its bytes, when the caller asked for them.
	each:            []text.Advance,
}

// True for a span with a decoration that is placed from its shaped
// text: the background of code, a line through the text.
@(private)
span_decorated :: proc(span: document.Span) -> bool {
	return span.style & {.Code, .Strike} != {}
}

// The record of the text of a cell, with no shaped text.
@(private)
cell_para :: proc(cell: ^document.Text, look: Text_Look) -> Para {
	return {src = cell, block = -1, len = len(cell.bytes), look = look}
}

// The width of the text of a cell on one line, with no shaping. False
// for a cell that must be shaped: one in a table that does not measure
// its cells (`table_measured`) or in a table with a picture or a
// formula (which makes its line higher, and the lines of the other
// cells with it), a very long text (`TABLE_CELL_MOST`), and text that
// `text.Widths` cannot measure. `each`: room for the numbers of each
// byte of a cell, or nil.
@(private)
cell_measure :: proc(l: ^Layout, b: ^document.Block, cell: ^document.Text, look: Text_Look, each: []text.Advance = nil) -> (m: Cell, ok: bool) {
	if b.pictured || len(cell.bytes) > TABLE_CELL_MOST || !table_measured(l, b) {
		return
	}
	width: f64
	decorated := false
	ascent, descent: f32
	// The font of the span before, and the last character of that span:
	// two spans with one font are one run of the shaped text, and the
	// pair at their border has its kerning.
	run_font: base.Font
	last: u8
	spans := cell.spans
	sized: ^Sized_Font
	for span, n in spans {
		if span.end <= span.start {
			continue
		}
		// The font of this span was found for the span before, when
		// there is one.
		if sized == nil {
			sized = span_sized_font(l, span.style, look.size, look.heading)
		}
		font := sized.font
		widths := font_widths(l, sized)
		// The first character of the next span, when that is of the
		// same font.
		after: u8
		sized = nil
		for next in spans[n + 1:] {
			if next.end > next.start {
				sized = span_sized_font(l, next.style, look.size, look.heading)
				if sized.font == font {
					after = cell.bytes[next.start]
				}
				break
			}
		}
		width += text.widths_measure(widths, string(cell.bytes[span.start:span.end]), font == run_font ? last : 0, each == nil ? nil : each[span.start:span.end], after) or_return
		ascent, descent = max(ascent, widths.ascent), max(descent, widths.descent)
		decorated ||= span_decorated(span)
		run_font, last = font, cell.bytes[span.end - 1]
	}
	m = {
		width   = f32(width),
		ascent  = ascent,
		descent = descent,
		plain   = !decorated && len(cell.bytes) > 0 && !ends_with_space(cell.bytes),
		each    = each == nil ? nil : each[:len(cell.bytes)],
	}
	return m, true
}

// True for a text with white space at its end, of ASCII or not.
@(private)
ends_with_space :: proc(bytes: []u8) -> bool {
	if len(bytes) == 0 || bytes[len(bytes) - 1] < 0x80 {
		return len(bytes) > 0 && bytes[len(bytes) - 1] == ' '
	}
	char, _ := utf8.decode_last_rune(bytes)
	return unicode.is_white_space(char)
}

// True for a cell whose text is one line when its width fits in its
// column, and whose line needs no shaped text until it shows: no
// picture is in its table, no decoration is on its text, no line break
// is in it, and no white space is at its end. For text that
// `cell_measure` has no width for.
@(private)
cell_is_one_line :: proc(b: ^document.Block, cell: ^document.Text) -> bool {
	if b.pictured || len(cell.bytes) == 0 {
		return false
	}
	for span in cell.spans {
		if span_decorated(span) {
			return false
		}
	}
	last: rune
	for i := 0; i < len(cell.bytes); {
		char, size := utf8.decode_rune(cell.bytes[i:])
		// A line break of each kind.
		if char < 0x20 || char == 0x85 || char == 0x2028 || char == 0x2029 {
			return false
		}
		last = char
		i += size
	}
	return !unicode.is_white_space(last)
}

// The first of some shaped cells, which are in the order of the table,
// that is the cell `index` or one after it.
@(private)
shaped_from :: proc(cells: []Shaped_Cell, index: int) -> int {
	lo, hi := 0, len(cells)
	for lo < hi {
		mid := (lo + hi) / 2
		if int(cells[mid].cell) < index {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

// The width of the shaped text of the cell `index` on one line. With
// `shaped`, the cell goes into that list, and its shaped text too when
// it is one of the first cells (`TABLE_KEPT`). The cells come in the
// order of the table; one that does not (a widest cell of a column,
// which is shaped after the others) goes in only for its shaped text.
@(private)
cell_width :: proc(l: ^Layout, cell: ^document.Text, look: Text_Look, shaped: ^Shaped_Cells = nil, index := 0) -> (width: f32) {
	para := cell_para(cell, look)
	shape_para(l, l.open, &para)
	if para.handle != nil {
		width = text.paragraph_natural_width(para.handle)
	}
	if shaped != nil {
		at := len(shaped.cells)
		in_order := at == 0 || int(shaped.cells[at - 1].cell) < index
		if in_order || index < TABLE_KEPT {
			// Room that grows in doubles (`append`), and then to its
			// place: `inject_at` makes room for one more each time, a
			// copy of all of the list for each cell.
			append(&shaped.cells, Shaped_Cell{i32(index), width})
			if !in_order {
				at = shaped_from(shaped.cells[:at], index)
				copy(shaped.cells[at + 1:], shaped.cells[at:len(shaped.cells) - 1])
				shaped.cells[at] = {i32(index), width}
			}
			if index < TABLE_KEPT {
				append(&shaped.texts, para.handle)
				copy(shaped.texts[at + 1:], shaped.texts[at:len(shaped.texts) - 1])
				shaped.texts[at] = para.handle
				return
			}
		}
	}
	text.paragraph_destroy(para.handle)
	return
}

// Frees the shaped texts that the rows of a step did not take.
@(private)
shaped_texts_free :: proc(shaped: ^Shaped_Cells) {
	for shaped_text in shaped.texts {
		text.paragraph_destroy(shaped_text)
	}
	clear(&shaped.texts)
}

// The looks of the text of the cells of a table in a room of `width`:
// of its first row, which is its header, and of each other row.
@(private)
table_looks :: proc(l: ^Layout, b: ^document.Block, width: f32) -> (head, body: Text_Look) {
	body = Text_Look {
		size        = l.m.body,
		line_height = text_line_height(l, nil),
		quote       = b.quote_depth > 0,
		limit       = max(width - 2 * CELL_PAD_X, ROOM_LEAST),
	}
	head = body
	head.heading = true
	return
}

// The widths of the columns of a table in a room of `width`, and after
// them the width of all of the table: a column is as wide as its widest
// cell, and all columns are narrower by the same part when the table is
// too wide (`narrow`). The caller owns the result.
//
// Not each cell is shaped for it. Each cell is measured with no shaping,
// and of each column the `TABLE_CHECKED` cells with the largest widths
// are shaped: the width of the column is of their shaped text, so it is
// the number that the shaped text of all cells gives. A shaped cell that
// is not as wide as it was measured takes the trust from its fonts
// (`text.widths_distrust`), and the widths are made again with the text
// of those fonts shaped.
//
// `shaped`, when it is given, gets the cells that were shaped here. The
// caller frees the shaped texts in it (`shaped_texts_free`).
@(private)
table_widths :: proc(l: ^Layout, b: ^document.Block, width: f32, shaped: ^Shaped_Cells = nil) -> (widths: []f32, narrow: bool) {
	Top :: struct {
		width: f32,
		cell:  int,
	}
	columns := b.columns
	cells := b.cells[:table_rows(b) * columns]
	head, body := table_looks(l, b, width)
	widths = make([]f32, columns + 1)
	// For each column, its widest cells that were measured, the widest
	// first.
	tops := make([][TABLE_CHECKED]Top, columns, context.temp_allocator)
	for &top in tops {
		for &none in top {
			none = {-1, -1}
		}
	}
	for &cell, index in cells {
		if len(cell.bytes) == 0 {
			continue
		}
		col := index % columns
		look := index < columns ? head : body
		if m, ok := cell_measure(l, b, &cell, look); ok {
			top := &tops[col]
			if m.width <= top[TABLE_CHECKED - 1].width {
				continue
			}
			at := TABLE_CHECKED - 1
			for at > 0 && m.width >= top[at - 1].width {
				at -= 1
			}
			// A cell as wide as one that is there says nothing more.
			if top[at].width != m.width {
				copy(top[at + 1:], top[at:TABLE_CHECKED - 1])
				top[at] = {m.width, index}
			}
			continue
		}
		widths[col] = max(widths[col], cell_width(l, &cell, look, shaped, index) + 1)
	}
	for top, col in tops {
		for checked in top {
			if checked.cell < 0 {
				break
			}
			cell := &cells[checked.cell]
			look := checked.cell < columns ? head : body
			natural := cell_width(l, cell, look, shaped, checked.cell)
			// Or its last digits, for a very wide cell.
			if abs(natural - checked.width) > TABLE_TOLERANCE + natural * 1e-6 {
				for span in cell.spans {
					text.widths_distrust(font_widths(l, span_sized_font(l, span.style, look.size, look.heading)))
				}
				delete(widths)
				if shaped != nil {
					shaped_texts_free(shaped)
					clear(&shaped.cells)
				}
				return table_widths(l, b, width, shaped)
			}
			widths[col] = max(widths[col], natural + 1)
		}
	}
	total: f32
	for &w in widths[:columns] {
		w = max(w, 24)
		total += w + 2 * CELL_PAD_X
	}
	if total > width {
		narrow = true
		padding := f32(columns) * 2 * CELL_PAD_X
		room := max(width - padding, f32(columns))
		for &w in widths[:columns] {
			w = w / (total - padding) * room
		}
		total = room + padding
	}
	widths[columns] = total
	return
}

// Lays out rows of a table down to `until`, so a table of many rows does
// not hold a frame. Returns true at the end of the table. The widths of
// its columns are made at its first row and kept for its other rows
// (`Part.table`). Its frame is the first records of its box, as the
// card of a code block is (`table_frame`), and is as high as the rows
// that are laid out.
@(private)
place_table :: proc(l: ^Layout, b: ^document.Block, x, width, until: f32) -> bool {
	columns, rows := b.columns, table_rows(b)
	if rows == 0 {
		// Its place in a quote shows.
		push_quote_bars(l, b, l.y, 0)
		return true
	}
	work := &l.work
	part := open_part(l)
	head, body := table_looks(l, b, width)
	// A table that does not measure its cells (one of few cells) is laid
	// out in one step, as before: each of its cells is shaped one time,
	// for its width and for its lines.
	measured := table_measured(l, b)
	until := measured ? until : max(f32)
	// The cells that were shaped for the widths of the columns: such a
	// cell that is one line is not shaped again for its row, and the
	// rows of the step that made the widths have its shaped text.
	shaped := Shaped_Cells{make([dynamic]Shaped_Cell, context.temp_allocator), make([dynamic]^text.Paragraph, context.temp_allocator)}
	defer shaped_texts_free(&shaped)
	known := part.table.shaped
	if l.next == 0 {
		table_progress_delete(&part.table)
		part.table.columns, part.table.narrow = table_widths(l, b, width, &shaped)
		table_frame(l, b, x, part.table.columns)
		known = shaped.cells[:]
	}
	widths, total := part.table.columns[:columns], part.table.columns[columns]
	box := work.boxes[len(work.boxes) - 1]
	top := box.top
	// Room for the numbers of the bytes of a cell that has two lines or
	// more: one piece of memory for all cells of the step, not made
	// empty.
	each: []text.Advance
	if measured && part.table.narrow {
		room, _ := mem.alloc_bytes_non_zeroed(TABLE_CELL_MOST * size_of(text.Advance), align_of(text.Advance), context.temp_allocator)
		each = mem.slice_data_cast([]text.Advance, room)
	}
	// The rows come in the order of the cells.
	at := shaped_from(known, l.next * columns)

	count := 0
	for ; l.next < rows; l.next += 1 {
		// Not past what the caller wants: a table can be many views long.
		if count > 0 && l.y >= until {
			break
		}
		count += 1
		row := l.next
		look := row == 0 ? head : body
		y := l.y
		row_bottom := y
		cx := x
		for col in 0 ..< columns {
			index := row * columns + col
			cell := &b.cells[index]
			// What is known of its shaped text.
			for at < len(known) && int(known[at].cell) < index {
				at += 1
			}
			was_shaped := at < len(known) && int(known[at].cell) == index
			shaped_text: ^text.Paragraph
			if was_shaped && at < len(shaped.texts) {
				shaped_text, shaped.texts[at] = shaped.texts[at], nil
			}
			m, ok := cell_measure(l, b, cell, look, each)
			// The width first: a cell that is too wide for one line is
			// not read (a very long cell is one of them).
			if !ok && measured && was_shaped && known[at].width + TABLE_FIT <= max(widths[col], ROOM_LEAST) && cell_is_one_line(b, cell) {
				// Text that was shaped for its width (not ASCII, or a
				// font shapes it to other glyphs). The heights of its
				// line are the ones of its shaped text when it is shaped.
				m = {width = known[at].width, plain = true}
				m.ascent, m.descent, _ = text.font_metrics(span_font(l, {}, look.size, look.heading))
			}
			bottom: f32
			placed := false
			if m.plain {
				bottom, placed = place_unshaped(l, cell, look, m, cx + CELL_PAD_X, y + CELL_PAD_Y, widths[col], b.aligns[col])
			}
			if placed {
				// Its shaped text, if the step has it: the lines of the
				// cell are shaped from it when they show.
				work.paras[len(work.paras) - 1].handle = shaped_text
			} else {
				para := make_para(l, cell, 0, len(cell.bytes), look, -1, shaped_text)
				// A picture is not wider than its cell, which has its width
				// now: the text of a cell with one is shaped again for it.
				if pictured := &work.paras[para]; b.pictured && pictured.handle != nil && pictured.limit > widths[col] {
					pictured.limit = widths[col]
					text.paragraph_destroy(pictured.handle)
					pictured.handle = nil
					shape_para(l, l.open, pictured)
				}
				bottom = place_para(l, para, cx + CELL_PAD_X, y + CELL_PAD_Y, widths[col], b.aligns[col])
			}
			row_bottom = max(row_bottom, bottom + CELL_PAD_Y)
			cx += widths[col] + 2 * CELL_PAD_X
		}
		if row == 0 {
			work.decor[box.decor_first].h = row_bottom - y
		}
		l.y = row_bottom
		push_decor(l, x, l.y - 1, total, 1, l.style.rule)
	}
	// The lines down the table and the bars of its quotes, down to the
	// last row that is there.
	for &d in work.decor[box.decor_first:][2:table_frame_count(b)] {
		d.h = l.y - top
	}
	if l.next >= rows {
		table_progress_delete(&part.table)
		return true
	}
	// For the next step. A table that does not measure its cells has
	// none.
	if part.table.shaped == nil && len(shaped.cells) > 0 {
		part.table.shaped = slice.clone(shaped.cells[:])
	}
	return false
}

// The records of a cell of plain text (`Cell.plain`), with no shaping:
// as `make_para` and `place_para` make them, with lines that were never
// shaped (`text.line_unshaped`). One line for text that fits in the
// width, and else the lines that the text system breaks it into
// (`text.widths_break`), from the numbers of its bytes (`Cell.each`).
// Returns the y below the last line. False, with no records, for a text
// whose lines are not known with no shaping.
@(private)
place_unshaped :: proc(l: ^Layout, cell: ^document.Text, look: Text_Look, m: Cell, x, y, width: f32, align: base.Align) -> (bottom: f32, ok: bool) {
	line :: proc(l: ^Layout, look: Text_Look, m: Cell, start, end: int, line_width, x, top, width: f32, align: base.Align) {
		append(
			&l.work.lines,
			Line {
				para = i32(len(l.work.paras)),
				height = look.line_height,
				line = text.line_unshaped(start, end, line_width, m.ascent, m.descent),
				x = x + aligned(align, width - line_width),
				top = top,
			},
		)
	}
	work := &l.work
	first := len(work.lines)
	room := max(width, ROOM_LEAST)
	bottom = y
	if m.width + TABLE_FIT <= room {
		line(l, look, m, 0, len(cell.bytes), m.width, x, y, width, align)
		bottom += look.line_height
	} else {
		s := string(cell.bytes)
		if m.each == nil || !text.widths_breaks_known(s) {
			return 0, false
		}
		for start := 0; start < len(s); {
			end, line_width, known := text.widths_break(s, m.each, start, f64(room))
			if !known {
				resize(&work.lines, first)
				return 0, false
			}
			line(l, look, m, start, end, f32(line_width), x, bottom, width, align)
			bottom += look.line_height
			start = end
		}
	}
	para := cell_para(cell, look)
	para.align = align
	append(&work.paras, para)
	return bottom, true
}

// How many records the frame of a table is (`table_frame`).
@(private)
table_frame_count :: proc(b: ^document.Block) -> int {
	return 2 + b.columns + 1 + b.quote_depth
}

// The frame of a table, at the start of the records of its box (before
// the mark of a list item, which `advance` made already): the
// background of its header, the line at its top, a line at each side
// of each column, and the bars of its quotes. The background has the
// height of the header when that is laid out, and the lines down the
// table and the bars grow with its rows (`place_table`). They are the
// first records, so the background is under the lines, and all of the
// frame is under what the cells have.
@(private)
table_frame :: proc(l: ^Layout, b: ^document.Block, x: f32, columns: []f32) {
	work := &l.work
	box := work.boxes[len(work.boxes) - 1]
	widths, total := columns[:b.columns], columns[b.columns]
	// The records of the mark go after the frame.
	mark := make([]Decor, len(work.decor) - box.decor_first, context.temp_allocator)
	copy(mark, work.decor[box.decor_first:])
	resize(&work.decor, box.decor_first)
	push_decor(l, x, box.top, total, 0, l.style.code_background)
	push_decor(l, x, box.top, total, 1, l.style.rule)
	cx := x
	for col in 0 ..= b.columns {
		push_decor(l, min(cx, x + total - 1), box.top, 1, 0, l.style.rule)
		if col < b.columns {
			cx += widths[col] + 2 * CELL_PAD_X
		}
	}
	push_quote_bars(l, b, box.top, 0)
	append(&work.decor, ..mark)
}
