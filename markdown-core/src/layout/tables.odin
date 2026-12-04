package layout

import "../base"
import "../document"
import "../text"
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
// A cell that is not plain text is shaped as each other text: text that
// is not ASCII, a picture or a formula, text that a font shapes to
// other glyphs than the ones of its characters, and text that does not
// fit in its column and has more than words (`text.widths_breaks_known`).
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

// What the step that makes the widths of the columns of a table knows
// of a cell that it shaped (`table_widths`), for the rows of the same
// step: working memory of that step.
@(private)
Shaped_Cell :: struct {
	width: f32, // of its shaped text on one line; below 0 for a cell that was not shaped
	text:  ^text.Paragraph, // its shaped text, or nil; whoever takes it sets nil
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
	// No decoration is on its text (the background of code, a line
	// through it): its line needs no shaped text.
	plain:           bool,
}

// The width of the text of a cell on one line, with no shaping. False
// for a cell that must be shaped: one in a table of few cells
// (`TABLE_FEW`) or in a table with a picture (a picture makes its line
// higher, and the lines of the other cells with it), a very long text
// (`TABLE_CELL_MOST`), and text that `text.Widths` cannot measure.
// `each`, when it is given: the numbers of each byte of the cell.
@(private)
cell_measure :: proc(l: ^Layout, b: ^document.Block, cell: ^document.Text, look: Text_Look, each: []text.Advance = nil) -> (m: Cell, ok: bool) {
	if b.pictured || len(cell.bytes) > TABLE_CELL_MOST || l.cells == .Shaped || (l.cells == .Many && len(b.cells) < TABLE_FEW) {
		return
	}
	width: f64
	run_font: base.Font
	last: u8
	m.plain = true
	for span in cell.spans {
		if span.end <= span.start {
			continue
		}
		if document.is_object(span) {
			return
		}
		sized := span_sized_font(l, span.style, look.size, look.heading)
		widths := font_widths(l, sized)
		// Two spans with one font are one run of the shaped text: the
		// pair at their border has its kerning.
		width += text.widths_measure(widths, string(cell.bytes[span.start:span.end]), sized.font == run_font ? last : 0, each == nil ? nil : each[span.start:span.end]) or_return
		m.ascent, m.descent = max(m.ascent, widths.ascent), max(m.descent, widths.descent)
		m.plain &&= span.style & {.Code, .Strike} == {}
		run_font, last = sized.font, cell.bytes[span.end - 1]
	}
	m.width = f32(width)
	return m, true
}

// True for a cell whose text is one line when its width fits in its
// column, and whose line needs no shaped text until it shows: no
// picture is in its table, no decoration is on its text, no line break
// is in it, and no white space is at its end (which is no part of the
// width of a line).
@(private)
cell_is_one_line :: proc(b: ^document.Block, cell: ^document.Text) -> bool {
	if b.pictured || len(cell.bytes) == 0 {
		return false
	}
	for span in cell.spans {
		if span.style & {.Code, .Strike} != {} || document.is_object(span) {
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

// The width of the shaped text of a cell on one line. `known`, when it
// is given, gets the width, and the shaped text when `keep` is true;
// if not, the shaped text is freed.
@(private)
cell_width :: proc(l: ^Layout, cell: ^document.Text, look: Text_Look, known: ^Shaped_Cell = nil, keep := false) -> (width: f32) {
	para := Para {
		src   = cell,
		block = -1,
		len   = len(cell.bytes),
		look  = look,
	}
	shape_para(l, l.open, &para)
	if para.handle != nil {
		width = text.paragraph_natural_width(para.handle)
	}
	if known != nil {
		known.width = width
	}
	if known != nil && keep {
		known.text = para.handle
	} else {
		text.paragraph_destroy(para.handle)
	}
	return
}

// Frees the shaped texts that the rows of a step did not take.
@(private)
shaped_cells_free :: proc(shaped: []Shaped_Cell) {
	// Only the first cells can have one (`TABLE_KEPT`).
	for &cell in shaped[:min(len(shaped), TABLE_KEPT)] {
		text.paragraph_destroy(cell.text)
		cell.text = nil
	}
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
// too wide. The caller owns the result.
//
// Not each cell is shaped for it. Each cell is measured with no shaping,
// and of each column the `TABLE_CHECKED` cells with the largest widths
// are shaped: the width of the column is of their shaped text, so it is
// the number that the shaped text of all cells gives. A shaped cell that
// is not as wide as it was measured takes the trust from its fonts
// (`text.widths_distrust`), and the widths are made again with the text
// of those fonts shaped.
//
// `shaped`, when it is given, gets working memory with what is known
// of each cell that was shaped here (`Shaped_Cell`). The caller frees
// the shaped texts in it (`shaped_cells_free`).
@(private)
table_widths :: proc(l: ^Layout, b: ^document.Block, width: f32, shaped: ^[]Shaped_Cell = nil) -> []f32 {
	Top :: struct {
		width: f32,
		cell:  int,
	}
	columns := b.columns
	cells := b.cells[:table_rows(b) * columns]
	head, body := table_looks(l, b, width)
	widths := make([]f32, columns + 1)
	// For each column, its widest cells that were measured, the widest
	// first.
	tops := make([][TABLE_CHECKED]Top, columns, context.temp_allocator)
	for &top in tops {
		for &none in top {
			none = {-1, -1}
		}
	}
	if shaped != nil {
		shaped^ = make([]Shaped_Cell, len(cells), context.temp_allocator)
		for &none in shaped {
			none.width = -1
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
		natural := cell_width(l, &cell, look, shaped != nil ? &shaped[index] : nil, index < TABLE_KEPT)
		widths[col] = max(widths[col], natural + 1)
	}
	for top, col in tops {
		for checked in top {
			if checked.cell < 0 {
				break
			}
			cell := &cells[checked.cell]
			look := checked.cell < columns ? head : body
			natural := cell_width(l, cell, look, shaped != nil ? &shaped[checked.cell] : nil, checked.cell < TABLE_KEPT)
			// Or its last digits, for a very wide cell.
			if abs(natural - checked.width) > TABLE_TOLERANCE + natural * 1e-6 {
				for span in cell.spans {
					text.widths_distrust(font_widths(l, span_sized_font(l, span.style, look.size, look.heading)))
				}
				delete(widths)
				if shaped != nil {
					shaped_cells_free(shaped^)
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
		padding := f32(columns) * 2 * CELL_PAD_X
		room := max(width - padding, f32(columns))
		for &w in widths[:columns] {
			w = w / (total - padding) * room
		}
		total = room + padding
	}
	widths[columns] = total
	return widths
}

// Lays out rows of a table down to `until`, so a table of many rows does
// not hold a frame. Returns true at the end of the table. The widths of
// its columns are made at its first row and kept for its other rows
// (`Part.columns`). Its frame is the first records of its box, as the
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
	// The table has lines with no shaping. One that has not (a table of
	// few cells) is laid out in one step, as before: each of its cells
	// is shaped one time, for its width and for its lines.
	measured := l.cells == .Measured || (l.cells == .Many && len(b.cells) >= TABLE_FEW)
	until := measured ? until : max(f32)
	// What the step that makes the widths of the columns knows of the
	// cells that it shaped: such a cell is not shaped again for its row
	// in this step.
	shaped: []Shaped_Cell
	defer shaped_cells_free(shaped)
	if l.next == 0 {
		delete(part.columns)
		part.columns = table_widths(l, b, width, &shaped)
		table_frame(l, b, x, part.columns)
	}
	widths, total := part.columns[:columns], part.columns[columns]
	box := work.boxes[len(work.boxes) - 1]
	top := box.top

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
			cell := &b.cells[row * columns + col]
			bottom: f32
			placed := false
			known := shaped != nil ? &shaped[row * columns + col] : &Shaped_Cell{width = -1}
			// Plain text with no space at its end, which is no part of
			// the width of a line.
			if m, ok := cell_measure(l, b, cell, look); ok && m.plain && len(cell.bytes) > 0 && cell.bytes[len(cell.bytes) - 1] != ' ' {
				bottom, placed = place_unshaped(l, b, cell, look, m, cx + CELL_PAD_X, y + CELL_PAD_Y, widths[col], b.aligns[col])
			} else if !ok && measured && known.width >= 0 && cell_is_one_line(b, cell) {
				// Text that was shaped for its width (not ASCII, or a
				// font shapes it to other glyphs). The heights of its
				// line are the ones of its shaped text when it is shaped.
				m = {width = known.width, plain = true}
				if m.width + TABLE_FIT <= max(widths[col], ROOM_LEAST) {
					m.ascent, m.descent, _ = text.font_metrics(span_font(l, {}, look.size, look.heading))
					bottom, placed = place_unshaped(l, b, cell, look, m, cx + CELL_PAD_X, y + CELL_PAD_Y, widths[col], b.aligns[col])
				}
			}
			if placed {
				// Its shaped text, if the step has it: the lines of the
				// cell are shaped from it when they show.
				work.paras[len(work.paras) - 1].handle, known.text = known.text, nil
			} else {
				para := make_para(l, cell, 0, len(cell.bytes), look, -1, known.text)
				known.text = nil
				// A picture is not wider than its cell, which has its width
				// now: the text of a cell with one is shaped again for it.
				if shaped := &work.paras[para]; b.pictured && shaped.handle != nil && shaped.limit > widths[col] {
					shaped.limit = widths[col]
					text.paragraph_destroy(shaped.handle)
					shaped.handle = nil
					shape_para(l, l.open, shaped)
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
	finished := l.next >= rows
	if finished {
		delete(part.columns)
		part.columns = nil
	}
	return finished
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

// The records of a cell of plain text (`cell_measure`), with no shaping:
// as `make_para` and `place_para` make them, with lines that were never
// shaped (`text.line_unshaped`). One line for text that fits in the
// width, and else the lines that the text system breaks it into
// (`text.widths_break`). Returns the y below the last line. False, with
// no records, for a text whose lines are not known with no shaping.
@(private)
place_unshaped :: proc(l: ^Layout, b: ^document.Block, cell: ^document.Text, look: Text_Look, m: Cell, x, y, width: f32, align: base.Align) -> (bottom: f32, ok: bool) {
	work := &l.work
	para := Para {
		src   = cell,
		block = -1,
		len   = len(cell.bytes),
		look  = look,
	}
	room := max(width, ROOM_LEAST)
	if m.width + TABLE_FIT <= room {
		append(&work.paras, para)
		append(
			&work.lines,
			Line {
				para = i32(len(work.paras) - 1),
				height = look.line_height,
				line = text.line_unshaped(0, para.len, m.width, m.ascent, m.descent),
				x = x + aligned(align, width - m.width),
				top = y,
			},
		)
		work.paras[len(work.paras) - 1].align = align
		return y + look.line_height, true
	}
	s := string(cell.bytes)
	if !text.widths_breaks_known(s) {
		return
	}
	each := make([]text.Advance, len(s), context.temp_allocator)
	cell_measure(l, b, cell, look, each) or_return
	first := len(work.lines)
	bottom = y
	for start := 0; start < len(s); {
		end, line_width, known := text.widths_break(s, each, start, f64(room))
		if !known {
			resize(&work.lines, first)
			return 0, false
		}
		append(
			&work.lines,
			Line {
				para = i32(len(work.paras)),
				height = look.line_height,
				line = text.line_unshaped(start, end, f32(line_width), m.ascent, m.descent),
				x = x + aligned(align, width - f32(line_width)),
				top = bottom,
			},
		)
		bottom += look.line_height
		start = end
	}
	para.align = align
	append(&work.paras, para)
	return bottom, true
}
