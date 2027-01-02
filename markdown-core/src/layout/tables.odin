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
// which one, the width of its shaped text on one line, and that text
// while the step that shaped it runs, for one of the first cells
// (`TABLE_KEPT`); whoever takes the text sets nil.
@(private)
Shaped_Cell :: struct {
	cell:  i32,
	width: f32,
	text:  ^text.Paragraph,
}

// How many cells of two lines or more of a table get their lines two
// times, with no shaping and from their shaped text, to compare the
// two (`place_table`): the first ones of each layout of the table.
@(private)
TABLE_WRAPS_CHECKED :: 8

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
	// table (text from right to left, mostly), with no shaped text:
	// such a cell that is one line gets its record with no second
	// shaping in a later step too.
	shaped:  []Shaped_Cell,
	// How many of its cells of two lines or more had their lines
	// compared with the ones of their shaped text
	// (`TABLE_WRAPS_CHECKED`).
	wraps:   int,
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
	// The widths with no shaping (`text.Widths`) have no spacing of the
	// reader: with some, each cell is shaped.
	if l.style.letter_spacing != 0 || l.style.word_spacing != 0 {
		return false
	}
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

// The widths of the cells of one table, kept from one change of its rows
// to the next: the table that the reader types in. The widths of the
// columns of a table come from each of its cells (`table_widths`), so
// without them each key in a table of 20,000 rows measured 120,000 cells.
// With them, a key measures the cells of the rows that it changed, and
// the others are read from here: four bytes for a cell.
//
// They are the numbers that `table_widths` gets from the cells, so the
// widths of the columns that it makes from them are the same. Only of a
// table that measures its cells and has no picture: each other table
// shapes each cell for its rows, and gains nothing.
@(private)
Kept_Cells :: struct {
	state:   Kept_State,
	// The table that they are of, or that the next ones are kept of
	// (`Kept_State.Wanted`): the one that the last change of rows was in.
	part:    int,
	slot:    int,
	// What the numbers depend on, other than the text of the cells and
	// the layout (a new layout keeps none, `reset`).
	columns: int,
	width:   f32,
	// The columns of the table, as its last widths made them
	// (`table_widths`).
	made:    [dynamic]Kept_Column,
	// How many times a change of the widths of the columns moved the
	// rows of a table sideways (`columns_move`), for the tests.
	moves:   int,
	// For each cell, in the order of the table: no number for an empty
	// cell (`KEPT_EMPTY`), the width that it was measured with, or the
	// width of its shaped text below zero, for a cell that is not
	// measured (`cell_measure`).
	cells:   [dynamic]f32,
	// The widest cells of the columns, which are shaped for the widths
	// (`TABLE_CHECKED`), with the width of their shaped text: a cell
	// that is one of them again is not shaped again.
	checked: [dynamic]Shaped_Cell,
}

// A column of a table: its width, and if it is narrower than its widest
// cell, or has a width of the reader (`table_widths_sum`). A cell of such
// a column can have two lines, and another width can give it another
// height.
@(private)
Kept_Column :: struct {
	width:    f32,
	narrowed: bool,
}

@(private)
Kept_State :: enum u8 {
	None,
	// Of the table before the change that is applied now
	// (`apply_change`): the change of its rows makes them the ones of
	// the table after it (`kept_rows`), and each other change ends them.
	Before,
	// None, and the next widths of the columns of the table keep them
	// (`table_widths`).
	Wanted,
	Ready,
}

// Not a number: an empty cell says nothing about its column.
@(private)
KEPT_EMPTY :: 0h7fc00000

@(private)
kept_below_zero :: proc(value: f32) -> bool {
	return transmute(u32)value >> 31 != 0
}

@(private)
kept_clear :: proc(l: ^Layout) {
	clear(&l.kept.cells)
	clear(&l.kept.checked)
	clear(&l.kept.made)
	l.kept.state = .None
}

// The number that is kept for a cell, and false for one that has no
// number that can be kept. `shaped`, `index`: as `cell_width`, for a cell
// that is not measured.
@(private)
cell_kept :: proc(l: ^Layout, b: ^document.Block, cell: ^document.Text, look: Text_Look, shaped: ^[dynamic]Shaped_Cell = nil, index := 0) -> (value: f32, ok: bool) {
	if len(cell.bytes) == 0 {
		return KEPT_EMPTY, true
	}
	if m, measured := cell_measure(l, b, cell, look); measured {
		return m.width, m.width == m.width && !kept_below_zero(m.width)
	}
	natural, _ := cell_width(l, cell, look, shaped, index)
	return -natural, kept_below_zero(-natural)
}

// True for the table that the widths of the cells are kept of, in a room
// of `width`.
@(private)
kept_wanted :: proc(l: ^Layout, part: int, b: ^document.Block, width: f32) -> bool {
	k := &l.kept
	return k.state >= .Wanted && k.part == part && k.slot < l.doc.parts[part].count && b == &l.doc.parts[part].blocks[k.slot] && k.columns == b.columns && k.width == width
}

// At the start of each change of the document: the kept widths are of
// the table before it, until the change says that it is one of rows of
// that table (`kept_rows`).
@(private)
kept_change :: proc(l: ^Layout) {
	l.kept.state = l.kept.state == .Ready ? .Before : .None
}

// For a change of rows of the table `b`: the kept widths are of that
// table from now on, and the ones of the table before the change become
// the ones of the table after it. The rows that are the same at the
// start and at the end keep their numbers, and the cells of the rows
// between are measured. With none to go on from, the next widths of the
// columns of this table (`table_widths`) keep them.
//
// The columns that they kept (`Kept_Cells.made`) stay only when they were
// of this table before the change: then they are the ones of its layout.
@(private)
kept_rows :: proc(l: ^Layout, index, slot: int, b: ^document.Block, width: f32, change: document.Change) {
	k := &l.kept
	columns, rows := b.columns, document.table_rows(b)
	before := k.state == .Before && k.part == index && k.slot == slot && k.columns == columns && k.width == width
	if !before {
		clear(&k.made)
	}
	k.state = .None
	if b.pictured || !table_measured(l, b) {
		return
	}
	k.state = .Wanted
	k.part, k.slot, k.columns, k.width = index, slot, columns, width
	head, tail := change.rows_head, change.rows_tail
	// The first row is the header, which has another look: with it
	// changed, a row of the body can be the header now, or the header a
	// row of the body, and its number is of the other look.
	if !before || head < 1 || head + tail > min(change.rows_was, rows) || len(k.cells) != change.rows_was * columns {
		return
	}
	first, end, was_end := head * columns, (rows - tail) * columns, (change.rows_was - tail) * columns
	// The cells below the change have other numbers, and the ones of
	// its rows are other cells.
	for i := len(k.checked) - 1; i >= 0; i -= 1 {
		switch cell := int(k.checked[i].cell); {
		case cell >= was_end:
			k.checked[i].cell += i32(end - was_end)
		case cell >= first:
			unordered_remove(&k.checked, i)
		}
	}
	if end != was_end {
		rest := len(k.cells) - was_end
		if end > was_end {
			resize(&k.cells, rows * columns)
		}
		copy(k.cells[end:][:rest], k.cells[was_end:][:rest])
		resize(&k.cells, rows * columns)
	}
	_, body := table_looks(l, b, width)
	for &cell, at in b.cells[first:end] {
		value, ok := cell_kept(l, b, &cell, body)
		if !ok {
			return
		}
		k.cells[first + at] = value
	}
	k.state = .Ready
}

// Adds a cell to the cells that were shaped for their widths. Returns
// false for a cell that is before the last one of the list.
@(private)
shaped_add :: proc(shaped: ^[dynamic]Shaped_Cell, index: int, width: f32, shaped_text: ^text.Paragraph) -> (in_order: bool) {
	in_order = len(shaped) == 0 || int(shaped[len(shaped) - 1].cell) < index
	append(shaped, Shaped_Cell{i32(index), width, shaped_text})
	return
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
	for span in cell.spans {
		decorated ||= span_decorated(span)
	}
	// Freed with each cell: a large table measures each of its cells.
	runs := make([dynamic]text.Run, 0, 8)
	defer delete(runs)
	text_runs(l, cell, 0, len(cell.bytes), look, &runs)
	for n := 0; n < len(runs); {
		// The runs with one font are one run of the shaped text: they
		// are measured as one text, with the kerning at their borders.
		// The room of inline code at the borders (`text_runs`) is more.
		// The record of the font is found after the runs are made: a new
		// font in them can move the records (`Layout.fonts`).
		run_font := runs[n].font
		sized: ^Sized_Font
		for &f in l.fonts {
			if f.font == run_font {
				sized = &f
				break
			}
		}
		widths := font_widths(l, sized)
		start := runs[n].start
		for ; n < len(runs) && (runs[n].end <= runs[n].start || runs[n].font == run_font); n += 1 {
			width += f64(runs[n].after)
		}
		end := runs[n - 1].end
		width += text.widths_measure(widths, string(cell.bytes[start:end]), each == nil ? nil : each[start:end]) or_return
		ascent, descent = max(ascent, widths.ascent), max(descent, widths.descent)
	}
	m = {
		width   = f32(width),
		ascent  = ascent,
		descent = descent,
		plain   = !decorated && !ends_with_space(cell.bytes),
		each    = each == nil ? nil : each[:len(cell.bytes)],
	}
	return m, true
}

// True for a text with no character, or with white space at its end
// (which is no part of the width of a line), of ASCII or not.
@(private)
ends_with_space :: proc(bytes: []u8) -> bool {
	char, size := utf8.decode_last_rune(bytes)
	return size == 0 || unicode.is_white_space(char)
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
		if text.is_line_break(char) {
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
// `shaped`, the cell goes to the end of that list, with its shaped text
// when it is one of the first cells (`TABLE_KEPT`). Returns false in
// `in_order` for a cell that is before the last one of the list.
@(private)
cell_width :: proc(l: ^Layout, cell: ^document.Text, look: Text_Look, shaped: ^[dynamic]Shaped_Cell = nil, index := 0) -> (width: f32, in_order: bool) {
	para := cell_para(cell, look)
	shape_para(l, l.open, &para)
	if para.handle != nil {
		width = text.paragraph_natural_width(para.handle)
	}
	in_order = true
	if shaped != nil {
		kept := index < TABLE_KEPT ? para.handle : nil
		in_order = shaped_add(shaped, index, width, kept)
		if kept != nil {
			return
		}
	}
	text.paragraph_destroy(para.handle)
	return
}

// Frees the shaped texts that the rows of a step did not take.
@(private)
shaped_texts_free :: proc(shaped: []Shaped_Cell) {
	for &cell in shaped {
		text.paragraph_destroy(cell.text)
		cell.text = nil
	}
}

// The looks of the text of the cells of a table in a room of `width`:
// of its first row, which is its header, and of each other row.
@(private)
table_looks :: proc(l: ^Layout, b: ^document.Block, width: f32) -> (head, body: Text_Look) {
	pad_x, _ := cell_pad(l)
	body = Text_Look {
		size        = l.m.body,
		line_height = text_line_height(l, nil),
		quote       = quoted(b),
		limit       = max(width - 2 * pad_x, ROOM_LEAST),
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
// `shaped`, when it is given, gets the cells that were shaped here, in
// the order of the table. The caller frees the shaped texts in it
// (`shaped_texts_free`).
@(private)
table_widths :: proc(l: ^Layout, part: int, b: ^document.Block, width: f32, shaped: ^[dynamic]Shaped_Cell = nil) -> (widths: []f32, narrow: bool) {
	Top :: struct {
		width: f32,
		cell:  int,
	}
	columns := b.columns
	cells := b.cells[:document.table_rows(b) * columns]
	head, body := table_looks(l, b, width)
	pad_x, _ := cell_pad(l)
	widths = make([]f32, columns + 1)
	// The widths of the reader are the widths: no cell is read for them,
	// and a cell that is wider than its column wraps.
	scrolls := table_scrolls(l, b)
	// The widths of the cells are kept for the table that the reader
	// types in, and its columns with them.
	wanted := kept_wanted(l, part, b, width)
	made := wanted ? &l.kept.made : nil
	if table_view_widths(l, {part, b.source}, columns, widths) {
		return table_widths_sum(l, widths, width, true, scrolls, made)
	}
	// For each column, its widest cells that were measured, the widest
	// first.
	tops := make([][TABLE_CHECKED]Top, columns, context.temp_allocator)
	for &top in tops {
		for &none in top {
			none = {-1, -1}
		}
	}
	// The number of each cell: read from the ones that are kept of this
	// table, or from the cell, and then kept when this is the table to
	// keep them of (`Kept_Cells`).
	kept: []f32
	if wanted && l.kept.state == .Ready && len(l.kept.cells) == len(cells) {
		kept = l.kept.cells[:]
	}
	keep := wanted && kept == nil
	if keep {
		l.kept.state = .Wanted
		clear(&l.kept.cells)
		reserve(&l.kept.cells, len(cells))
	}
	for &cell, index in cells {
		value: f32
		if kept != nil {
			value = kept[index]
		} else {
			ok: bool
			value, ok = cell_kept(l, b, &cell, index < columns ? head : body, shaped, index)
			if keep {
				keep = ok
				append(&l.kept.cells, value)
			}
		}
		if value != value {
			continue
		}
		col := index % columns
		if kept_below_zero(value) {
			// Not measured: the width of its shaped text. One that is
			// read has no shaped text for the rows of this step.
			if kept != nil && shaped != nil {
				shaped_add(shaped, index, -value, nil)
			}
			widths[col] = max(widths[col], -value + 1)
			continue
		}
		top := &tops[col]
		if value <= top[TABLE_CHECKED - 1].width {
			continue
		}
		at := TABLE_CHECKED - 1
		for at > 0 && value >= top[at - 1].width {
			at -= 1
		}
		// A cell as wide as one that is there says nothing more.
		if top[at].width != value {
			copy(top[at + 1:], top[at:TABLE_CHECKED - 1])
			top[at] = {value, index}
		}
	}
	if keep {
		l.kept.state = .Ready
	}
	// A widest cell of a column is shaped after the cells before it.
	// Not one that was shaped for the kept widths: its width is there.
	// By column, so a cell is looked for among the cells of its column:
	// a table can have thousands of columns.
	was_checked: [][TABLE_CHECKED]Shaped_Cell
	if kept != nil {
		was_checked = make([][TABLE_CHECKED]Shaped_Cell, columns, context.temp_allocator)
		filled := make([]u8, columns, context.temp_allocator)
		for was in l.kept.checked {
			if c := int(was.cell) % columns; filled[c] < TABLE_CHECKED {
				was_checked[c][filled[c]] = {was.cell + 1, was.width, nil}
				filled[c] += 1
			}
		}
	}
	if wanted {
		clear(&l.kept.checked)
	}
	sorted := true
	for top, col in tops {
		for checked in top {
			if checked.cell < 0 {
				break
			}
			cell := &cells[checked.cell]
			look := checked.cell < columns ? head : body
			natural: f32
			in_order, known := true, false
			// The number of a cell is kept there one higher: zero is none.
			for was in (kept == nil ? nil : was_checked[col][:]) {
				if int(was.cell) == checked.cell + 1 {
					natural, known = was.width, true
					if shaped != nil {
						in_order = shaped_add(shaped, checked.cell, natural, nil)
					}
					break
				}
			}
			if !known {
				natural, in_order = cell_width(l, cell, look, shaped, checked.cell)
			}
			if wanted {
				append(&l.kept.checked, Shaped_Cell{i32(checked.cell), natural, nil})
			}
			sorted &&= in_order
			// Or its last digits, for a very wide cell.
			if abs(natural - checked.width) > TABLE_TOLERANCE + natural * 1e-6 {
				for span in cell.spans {
					text.widths_distrust(font_widths(l, span_sized_font(l, span.style, look.size, look.heading)))
				}
				delete(widths)
				if shaped != nil {
					shaped_texts_free(shaped[:])
					clear(shaped)
				}
				// The kept numbers of the cells with such a font are wrong too.
				if l.kept.state == .Ready {
					l.kept.state = .Wanted
				}
				return table_widths(l, part, b, width, shaped)
			}
			widths[col] = max(widths[col], natural + 1)
		}
	}
	if shaped != nil && !sorted {
		slice.sort_by(shaped[:], proc(a, b: Shaped_Cell) -> bool {return a.cell < b.cell})
	}
	return table_widths_sum(l, widths, width, false, scrolls, made)
}

// The end of `table_widths`: no column is narrower than
// `TABLE_COLUMN_LEAST`, and the width of the table comes after the
// widths. A table that is too wide for its room:
//
// - One that scrolls sideways (`table_scrolls`) keeps the widths of its
//   columns, but the ones wider than `TABLE_COLUMN_MOST`: those are
//   narrower by the same part of what they have over it, as much as the
//   room needs, and their cells wrap. The table is wider than its room
//   when that is not enough, and for widths of the reader (`set`),
//   which stay as they are.
// - Each other one (a table in a quote, a list, or an alert) has all of
//   its columns narrower by the same part, and is as wide as its room.
//
// `made`, when it is given, gets each column: its width, and if that is
// less than its widest cell needs (or is a width of the reader).
@(private)
table_widths_sum :: proc(l: ^Layout, widths: []f32, width: f32, set, scrolls: bool, made: ^[dynamic]Kept_Column = nil) -> (summed: []f32, narrow: bool) {
	columns := len(widths) - 1
	pad_x, _ := cell_pad(l)
	narrow = set
	// The widths that the cells need, to compare with the ones that the
	// columns get.
	natural: []f32
	if made != nil {
		natural = slice.clone(widths[:columns], context.temp_allocator)
	}
	total: f32
	for &w in widths[:columns] {
		// The widths of the reader are as they are: the one of a drag
		// has its least (`table_set_column`), and the others are the
		// ones that showed, which can be less in a table that was made
		// narrower for its room.
		if !set {
			w = max(w, TABLE_COLUMN_LEAST)
		}
		total += w + 2 * pad_x
	}
	if total > width && scrolls {
		narrow = true
		most := TABLE_COLUMN_MOST * l.m.body
		over: f32
		for w in widths[:columns] {
			over += max(w - most, 0)
		}
		if !set && over > 0 {
			part := min((total - width) / over, 1)
			for &w in widths[:columns] {
				w -= max(w - most, 0) * part
			}
			total -= over * part
		}
	} else if total > width {
		narrow = true
		padding, room := cells_room(l, columns, width)
		for &w in widths[:columns] {
			w = w / (total - padding) * room
		}
		total = room + padding
	}
	widths[columns] = total
	if made != nil {
		clear(made)
		for w, col in widths[:columns] {
			append(made, Kept_Column{w, set || w < max(natural[col], TABLE_COLUMN_LEAST)})
		}
	}
	return widths, narrow
}

// Of a table of `columns` columns in `width`: the room that the
// padding of its cells takes, and the room that is left for their text.
@(private)
cells_room :: proc(l: ^Layout, columns: int, width: f32) -> (padding, room: f32) {
	pad_x, _ := cell_pad(l)
	padding = f32(columns) * 2 * pad_x
	return padding, max(width - padding, f32(columns))
}

// Lays out rows of a table down to `until`, so a table of many rows does
// not hold a frame. Returns true at the end of the table. The widths of
// its columns are made at its first row and kept for its other rows
// (`Part.table`). Its frame is the first records of its box, as the
// card of a code block is (`table_frame`), and is as high as the rows
// that are laid out. `last`: no row from this one on (`remake_rows`).
@(private)
place_table :: proc(l: ^Layout, b: ^document.Block, x, width, until: f32, last := max(int)) -> bool {
	columns, rows := b.columns, document.table_rows(b)
	if rows == 0 {
		// Its place in a quote shows.
		push_containers(l, b, l.y, 0, document.nest_closes(b))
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
	shaped := make([dynamic]Shaped_Cell, context.temp_allocator)
	known := part.table.shaped
	if l.next == 0 {
		table_progress_delete(&part.table)
		placed := &work.boxes[len(work.boxes) - 1]
		if on_paper(l) && !table_scrolls(l, b) {
			part.table.columns, part.table.narrow, placed.scale = paper_table(l, b, width, &shaped)
		} else {
			part.table.columns, part.table.narrow = table_widths(l, l.open, b, width, &shaped)
		}
		// As far left as the reader moved it, and not further than it
		// is wider than its room now.
		key := Code_Key{l.open, b.source}
		placed.code_x = 0
		if view, moved := l.code_views[key]; moved && view.table {
			placed.code_x = clamp(view.x, 0, table_most_x(l, b, part.table.columns[columns], width))
			if placed.code_x != view.x {
				table_view_x_set(l, key, placed.code_x)
			}
		}
		table_frame(l, b, x - placed.code_x, part.table.columns)
		known = shaped[:]
	}
	// The rows of a table that moved sideways start that much left.
	x := x - work.boxes[len(work.boxes) - 1].code_x
	// The shaped texts are of the first cells, which are the first of
	// the list.
	defer shaped_texts_free(shaped[:min(len(shaped), TABLE_KEPT)])
	widths, total := part.table.columns[:columns], part.table.columns[columns]
	pad_x, pad_y := cell_pad(l)
	box := work.boxes[len(work.boxes) - 1]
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
	for ; l.next < min(rows, last); l.next += 1 {
		// Not past what the caller wants: a table can be many views long.
		if count > 0 && l.y >= until {
			break
		}
		count += 1
		row := l.next
		look := row == 0 ? head : body
		y := l.y
		append(&work.rows, Row{top = y, decor = i32(len(work.decor)), line = i32(len(work.lines))})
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
			if was_shaped {
				shaped_text, known[at].text = known[at].text, nil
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
			lines := len(work.lines)
			if m.plain {
				rtl := text.reads_left(string(cell.bytes))
				bottom, placed = place_unshaped(l, cell, look, m, cx + pad_x, y + pad_y, widths[col], cell_align(b.aligns[col], rtl), rtl)
			}
			if placed {
				// Its shaped text, if the step has it: the lines of the
				// cell are shaped from it when they show.
				para := &work.paras[len(work.paras) - 1]
				para.handle = shaped_text
				// The first cells of two lines or more are shaped all
				// the same, and their lines must end where the lines of
				// their shaped text end. If not, the text system breaks
				// lines in a way that is not known here: this cell and
				// each later one of two lines is shaped, for this
				// layout.
				if len(work.lines) - lines > 1 && part.table.wraps < TABLE_WRAPS_CHECKED {
					part.table.wraps += 1
					if para.handle == nil {
						shape_para(l, l.open, para)
					}
					if !lines_as_shaped(para.handle, work.lines[lines:], max(widths[col], ROOM_LEAST)) {
						l.breaks_shaped = true
						shaped_text = para.handle
						resize(&work.lines, lines)
						pop(&work.paras)
						placed = false
					}
				}
			}
			if !placed {
				para := make_para(l, cell, 0, len(cell.bytes), look, shaped = shaped_text)
				// A picture is not wider than its cell, which has its width
				// now: the text of a cell with one is shaped again for it.
				if pictured := &work.paras[para]; b.pictured && pictured.handle != nil && pictured.limit > widths[col] {
					pictured.limit = widths[col]
					text.paragraph_destroy(pictured.handle)
					pictured.handle = nil
					shape_para(l, l.open, pictured)
				}
				bottom = place_para(l, para, cx + pad_x, y + pad_y, widths[col], cell_align(b.aligns[col], work.paras[para].rtl))
			}
			row_bottom = max(row_bottom, bottom + pad_y)
			cx += widths[col] + 2 * pad_x
		}
		if row == 0 {
			// The background of the header: round at the two top
			// corners, as the frame, and square below them.
			h := row_bottom - y
			radius := min(TABLE_RADIUS, h / 2)
			round, square := &work.decor[box.decor_first], &work.decor[box.decor_first + 1]
			round.h, round.radius = h, radius
			square.y, square.h = y + radius, h - radius
		}
		l.y = row_bottom
		// The line under each row but the last, which is on the frame.
		if row < rows - 1 {
			push_grid(l, x, l.y - 1, total, 1)
		}
	}
	// The lines down the table and the bars of its quotes, down to the
	// last row that is there.
	frame_down_to(work, box, b, l.y)
	if l.next >= rows {
		if work.boxes[len(work.boxes) - 1].scale > 0 {
			paper_table_scale(l, b, x)
		}
		table_progress_delete(&part.table)
		return true
	}
	// For the next step. A table that does not measure its cells has
	// none.
	if part.table.shaped == nil && len(shaped) > 0 {
		part.table.shaped = slice.clone(shaped[:])
		// The shaped texts are of this step.
		for &cell in part.table.shaped[:min(len(shaped), TABLE_KEPT)] {
			cell.text = nil
		}
	}
	return false
}

// True when some lines of one text, made with no shaping, end where
// the lines of its shaped text end in a room of `width`.
@(private)
lines_as_shaped :: proc(shaped: ^text.Paragraph, lines: []Line, width: f32) -> bool {
	start := 0
	for line in lines {
		broken, has := text.paragraph_next_line(shaped, start, width)
		if !has {
			return false
		}
		text.line_destroy(broken)
		if broken.end != line.line.end {
			return false
		}
		start = broken.end
	}
	extra, more := text.paragraph_next_line(shaped, start, width)
	if more {
		text.line_destroy(extra)
	}
	return !more
}

// The records of a cell of plain text (`Cell.plain`), with no shaping:
// as `make_para` and `place_para` make them, with lines that were never
// shaped (`text.line_unshaped`). One line for text that fits in the
// width, and else the lines that the text system breaks it into
// (`text.widths_break`), from the numbers of its bytes (`Cell.each`).
// Returns the y below the last line. False, with no records, for a text
// whose lines are not known with no shaping.
@(private)
cell_align :: proc(col_align: base.Align, rtl: bool) -> base.Align {
	if col_align == .Left && rtl {
		return .Right
	}
	return col_align
}

@(private)
place_unshaped :: proc(l: ^Layout, cell: ^document.Text, look: Text_Look, m: Cell, x, y, width: f32, align: base.Align, rtl := false) -> (bottom: f32, ok: bool) {
	line :: proc(l: ^Layout, look: Text_Look, m: Cell, start, end: int, line_width, x, top, width: f32, align: base.Align, rtl: bool) {
		append(
			&l.work.lines,
			Line {
				para = i32(len(l.work.paras)),
				height = look.line_height,
				line = text.line_unshaped(start, end, line_width, m.ascent, m.descent),
				x = x + aligned(align, width - line_width, rtl),
				top = top,
			},
		)
	}
	work := &l.work
	first := len(work.lines)
	room := max(width, ROOM_LEAST)
	bottom = y
	if m.width + TABLE_FIT <= room {
		line(l, look, m, 0, len(cell.bytes), m.width, x, y, width, align, rtl)
		bottom += look.line_height
	} else {
		s := string(cell.bytes)
		if m.each == nil || l.breaks_shaped || !text.widths_breaks_known(s) {
			return 0, false
		}
		for start := 0; start < len(s); {
			end, line_width, known := text.widths_break(s, m.each, start, f64(room))
			if !known {
				resize(&work.lines, first)
				return 0, false
			}
			line(l, look, m, start, end, f32(line_width), x, bottom, width, align, rtl)
			bottom += look.line_height
			start = end
		}
	}
	para := cell_para(cell, look)
	para.align = align
	para.rtl = rtl
	append(&work.paras, para)
	return bottom, true
}

// The records of the frame of a table, in the order of `table_frame`:
// the round part of the background of its header, which has the left
// edge, the width, and the top of the table, and the height of the
// header; the line around the table, which has its height; and the
// first of the lines between two columns.
@(private)
FRAME_HEAD :: 0
@(private)
FRAME_AROUND :: 2
@(private)
FRAME_LINES :: 3

// How many records the frame of a table is (`table_frame`).
@(private)
table_frame_count :: proc(b: ^document.Block) -> int {
	return FRAME_LINES + (b.columns - 1) + document.quote_bars(b)
}

// The frame of a table that has records (`table_frame`).
@(private)
table_frame_of :: proc(part: ^Part, box: Box, b: ^document.Block) -> (frame: []Decor, ok: bool) {
	if !document.is_table(b) || document.table_rows(b) == 0 || box.decor_end - box.decor_first < table_frame_count(b) {
		return
	}
	return part.decor[box.decor_first:][:table_frame_count(b)], true
}

// The right edge of a column in the frame of a table.
@(private)
column_right :: proc(frame: []Decor, b: ^document.Block, column: int) -> f32 {
	return column < b.columns - 1 ? frame[FRAME_LINES + column].x : frame[FRAME_HEAD].x + frame[FRAME_HEAD].w
}

// The left edge of a column in the frame of a table.
@(private)
column_left :: proc(frame: []Decor, b: ^document.Block, column: int) -> f32 {
	return column > 0 ? column_right(frame, b, column - 1) : frame[FRAME_HEAD].x
}

// The frame of a table, at the start of the records of its box (before
// the mark of a list item, which `advance` made already): the
// background of its header (a round part and a square one), the line
// around the table with round corners, a line between each two columns,
// and the bars of its quotes. The background has the height of the
// header when that is laid out, and the frame, the lines down the table
// and the bars grow with its rows (`place_table`). They are the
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
	push_decor(l, x, box.top, total, 0, l.style.code_background)
	push_grid(l, x, box.top, total, 0, TABLE_RADIUS)
	pad_x, _ := cell_pad(l)
	for line_x in column_lines(x, widths, pad_x) {
		push_grid(l, line_x, box.top, 1, 0)
	}
	push_containers(l, b, box.top, 0, document.nest_closes(b))
	append(&work.decor, ..mark)
}

// The x of the line between each two columns of a table, in its frame
// (`table_frame`): in temporary memory.
@(private)
column_lines :: proc(x: f32, widths: []f32, pad_x: f32) -> []f32 {
	lines := make([]f32, max(len(widths) - 1, 0), context.temp_allocator)
	cx := x
	for &line_x, col in lines {
		cx += widths[col] + 2 * pad_x
		line_x = cx
	}
	return lines
}

// The lines down a table and the bars of its quotes, in its frame
// (`table_frame`), down to `bottom`.
@(private)
frame_down_to :: proc(work: ^Work, box: Box, b: ^document.Block, bottom: f32) {
	for &d in work.decor[box.decor_first:][FRAME_AROUND:table_frame_count(b)] {
		d.h = bottom - d.y
	}
}

// True when the frame of a table (`table_frame`) is the one of columns
// of these widths: the table has these widths.
@(private)
frame_has_widths :: proc(frame: []Decor, x: f32, columns: []f32, pad_x: f32) -> bool {
	widths, total := columns[:len(columns) - 1], columns[len(columns) - 1]
	if frame[FRAME_HEAD].x != x || frame[FRAME_HEAD].w != total {
		return false
	}
	// After the two records of the background of the header and the
	// line around the table.
	for line_x, col in column_lines(x, widths, pad_x) {
		if frame[FRAME_LINES + col].x != line_x {
			return false
		}
	}
	return true
}

// The first text of a cell of a table in its box: after the ones of the
// mark of a list item. Each cell has one text, in the order of the cells.
@(private)
first_cell_para :: proc(work: ^Work, box: Box) -> int {
	first := box.para_first
	for first < box.para_end && work.paras[first].src == nil {
		first += 1
	}
	return first
}

// The bottom of the frame of a table that has records (`table_frame`):
// of the last row that is laid out.
@(private)
frame_bottom :: proc(decor: []Decor, box: Box) -> f32 {
	if box.across > 0 {
		return box.bottom
	}
	around := decor[box.decor_first + FRAME_AROUND]
	return around.y + around.h
}

// The last row of a table box whose top is at or above y (from the top
// of the part), as an index into the rows of the part; the first row for
// a y above all of them. The box has rows.
@(private)
row_at :: proc(rows: []Row, box: Box, y: f32) -> int {
	lo, hi := int(box.row_first) + 1, int(box.row_end)
	for lo < hi {
		mid := (lo + hi) / 2
		if rows[mid].top <= y {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo - 1
}

// Where a row of a table box starts (`Row`, `row` an index into the rows
// of the part), and for the row after the last one that is laid out,
// where the records and the lines of the box end, at the bottom of the
// frame.
@(private)
row_edge :: proc(rows: []Row, decor: []Decor, box: Box, row: int) -> Row {
	if row < int(box.row_end) {
		return rows[row]
	}
	return {top = frame_bottom(decor, box), decor = i32(box.decor_end), line = i32(box.line_end)}
}

// The lines of a box that a point at a height (from the top of the part)
// can be on: of a table, the lines of the row at that height; of each
// other box, all of its lines.
@(private)
lines_near :: proc(part: ^Part, box: Box, y: f32) -> (first, end: int) {
	if box.row_end <= box.row_first {
		return box.line_first, box.line_end
	}
	row := row_at(part.rows, box, y)
	return int(part.rows[row].line), int(row_edge(part.rows, part.decor, box, row + 1).line)
}

// The records of a table box that can show between two heights (from the
// top of the part): the ones before its first row (its frame, which is
// as high as the rows, and the mark of a list item), and the ones of the
// rows that reach into the range. Also the header row above the range, for
// a pinned header: its spans are `pinned`, and show at no height of the
// range. All of its records for a box with no rows. A grid of release notes
// (`Box.across`) has rows and no header.
@(private)
Box_Spans :: struct {
	decor: [4]Span,
	lines: [3]Span,
}

@(private)
Span :: struct {
	first, end: int,
	pinned:     bool,
}

@(private)
box_spans :: proc(part: ^Part, box: Box, from, to: f32) -> (s: Box_Spans) {
	if box.row_end <= box.row_first {
		s.decor[1], s.lines[1] = {box.decor_first, box.decor_end, false}, {box.line_first, box.line_end, false}
		return
	}
	head := part.rows[box.row_first]
	below := row_edge(part.rows, part.decor, box, int(box.row_first) + 1)
	// A row that starts at `from` has the rule of the row above it there.
	first := row_at(part.rows, box, from)
	if first > int(box.row_first) && part.rows[first].top >= from {
		first -= 1
	}
	end := row_edge(part.rows, part.decor, box, row_at(part.rows, box, to) + 1)
	if head.top < from && box.across == 0 {
		first = max(first, int(box.row_first) + 1)
		s.decor[0] = {box.decor_first, box.decor_first + FRAME_AROUND, true}
		s.decor[2] = {int(head.decor), int(below.decor), true}
		s.lines[0] = {int(head.line), int(below.line), true}
	}
	shown := row_edge(part.rows, part.decor, box, first)
	s.decor[1] = {max(box.decor_first, s.decor[0].end), int(head.decor), false}
	s.decor[3] = {int(shown.decor), int(end.decor), false}
	s.lines[1], s.lines[2] = {box.line_first, int(head.line), false}, {int(shown.line), int(end.line), false}
	return
}

@(private)
TABLE_PINNED_MOST :: 0.4

@(private)
TABLE_PINNED_ROOM :: 8

Pinned_Header :: struct {
	key:    Code_Key,
	top, y: f64,
	height: f32,
}

@(private)
pinned_height :: proc(l: ^Layout, part: ^Part, box: Box) -> f32 {
	if box.row_end - box.row_first < 2 {
		return 0
	}
	height := part.rows[box.row_first + 1].top - part.rows[box.row_first].top + TABLE_PINNED_ROOM
	return height <= (l.view_height - l.view_covered) * TABLE_PINNED_MOST ? height : 0
}

table_pinned :: proc(l: ^Layout, y: f64) -> (pin: Pinned_Header, ok: bool) {
	p, slot, _, _, _, found := table_frame_at(l, y)
	if !found {
		p, slot, _, _, _ = table_frame_at(l, y + TABLE_PINNED_ROOM) or_return
	}
	part := &l.parts[p]
	box := part.boxes[slot]
	pin.key = {p, l.doc.parts[p].blocks[slot].source}
	pin.height = pinned_height(l, part, box)
	if pin.height == 0 {
		return
	}
	pin.top = part.top + f64(part.rows[box.row_first].top) - TABLE_PINNED_ROOM
	pin.y = min(y, part.top + f64(frame_bottom(part.decor[:], box)) - f64(pin.height))
	return pin, pin.y > pin.top
}

// Where the records of a row of a table start in its box, and the top of
// the row (the box and the task are the caller's), from the record of the
// row (`row_edge`). For a row after the first, down to the row after the
// last one that is laid out.
@(private)
row_start :: proc(work: ^Work, box: Box, b: ^document.Block, row: int) -> (at: Cut) {
	assert(row > 0 && row <= int(box.row_end - box.row_first))
	at.para = first_cell_para(work, box) + row * b.columns
	at.row = int(box.row_first) + row
	edge := row_edge(work.rows[:], work.decor[:], box, at.row)
	at.decor, at.line, at.top = int(edge.decor), int(edge.line), edge.top
	return
}

// A change of one table to one table whose first rows, last rows, or
// both are the same (`document.Change.rows_head`): the records of those
// rows stay, and only the rows between them are laid out again, as an
// edit gives them (the rows that are not the same at the start and at
// the end, as the lines of a text are found). The rows below move by
// what the new rows are higher, as the blocks below a changed block do
// (`remake_blocks`). A table in progress keeps the rows above the
// change, and goes on from there.
//
// Returns false, with nothing changed, where that is not the table of a
// new layout: its first row changed (the header has the frame's
// background), the widths of its columns are other ones and a cell can
// have other lines for them (`columns_can_move`; if not, the rows that
// stay move sideways to the new widths), it has no records, or it does
// not measure its cells. The caller then makes all of the block again.
@(private)
remake_rows :: proc(l: ^Layout, index, slot: int, change: document.Change) -> bool {
	part := &l.parts[index]
	b := &l.doc.parts[index].blocks[slot]
	// The last row has no rule (the line around the table closes it), so
	// a row that is the last one before the change or after it is laid
	// out again: it gets its rule, or loses it.
	if !document.is_table(b) {
		return false
	}
	left, right := nest_x(l, b, l.doc.starts[index] + slot)
	x := l.column_x + left
	width := l.column - left - right
	kept_rows(l, index, slot, b, width, change)
	// The columns of the table as it is laid out, before the widths of
	// the change take their place.
	was_made := slice.clone(l.kept.made[:], context.temp_allocator)
	keep := min(change.rows_head, change.rows_was - 1, document.table_rows(b) - 1)
	if keep <= 0 || slot >= len(part.boxes) || !table_measured(l, b) {
		return false
	}
	// The table before the change measured its cells too.
	if l.cells == .Many && change.rows_was * b.columns < TABLE_FEW {
		return false
	}
	// The widths of the columns from all of the cells, as a new layout
	// makes them: from the kept numbers of the cells, but the ones of the
	// rows that changed. The cells shaped for them are known to the later
	// rows; their shaped texts are not kept.
	shaped := make([dynamic]Shaped_Cell, context.temp_allocator)
	widths, narrow := table_widths(l, index, b, width, &shaped)
	shaped_texts_free(shaped[:])
	pad_x, _ := cell_pad(l)
	// Other widths of the columns: the rows that stay move sideways when
	// each of them keeps its height, and if not, all of the table is made
	// again.
	move := false
	placed := part.boxes[slot]
	if !frame_has_widths(part.decor[placed.decor_first:], x - placed.code_x, widths, pad_x) {
		move = l.kept.state == .Ready && columns_can_move(l, part, placed, b, x - placed.code_x, was_made, widths)
		if !move {
			delete(widths)
			return false
		}
	}
	open_for_work(l, index)
	defer free_all(context.temp_allocator)
	part = open_part(l)
	work, below := &l.work, &l.below
	was := part^
	if move {
		// Not further left than the table is wider than its room now.
		to := clamp(placed.code_x, 0, table_most_x(l, b, widths[b.columns], width))
		columns_move(l, work, &work.boxes[slot], b, x - to, to, widths, was_made)
		if to != placed.code_x {
			table_view_x_set(l, {index, b.source}, to)
		}
	}
	box := work.boxes[slot]
	tasks := tasks_before(work, slot + 1)
	progress := Table_Progress{columns = widths, narrow = narrow, shaped = slice.clone(shaped[:]), wraps = TABLE_WRAPS_CHECKED}
	if slot == blocks_done(part) {
		// A table in progress: the rows above the change stay; the
		// layout goes on from the first one that changed, as far as the
		// caller wants it.
		next := min(keep, was.next)
		head := row_start(work, box, b, next)
		head.box, head.task = slot + 1, tasks
		cut_work(work, below, head, {line = len(work.lines), para = len(work.paras), row = len(work.rows)}, false)
		l.y, l.next = head.top, next
		frame_down_to(work, box, b, l.y)
		boxed := &work.boxes[slot]
		boxed.bottom, boxed.line_end, boxed.decor_end, boxed.para_end, boxed.row_end = l.y, head.line, head.decor, head.para, i32(head.row)
		part.live_first, part.live_end = min(was.live_first, head.line), min(was.live_end, head.line)
		table_progress_delete(&part.table)
		part.table = progress
		part.table.wraps = was.table.wraps
		show_work(l)
		cells_of(work, boxed^, b)
		end_work(l)
		return true
	}
	// A table with all its rows: the records of the rows that changed go,
	// and the ones below them, and of the blocks below, wait in `below`.
	head := row_start(work, box, b, keep)
	table_bottom := frame_bottom(work.decor[:], box)
	// From the end of the rows of the change on: the rows that are the
	// same at the end, or the end of the table, whose last row has no rule.
	rest := row_start(work, box, b, change.rows_tail > 0 ? change.rows_was - change.rows_tail : int(box.row_end - box.row_first))
	head.box, rest.box, head.task, rest.task = slot + 1, slot + 1, tasks, tasks
	cut_work(work, below, head, rest, true)
	show_work(l)
	part.live_first, part.live_end = min(was.live_first, head.line), min(was.live_end, head.line)
	// The rows between, as the steps of a table in progress lay them out.
	l.y, l.in_block, l.next = head.top, true, keep
	part.table = progress
	place_table(l, b, x, width, max(f32), document.table_rows(b) - change.rows_tail)
	table_progress_delete(&part.table)
	show_work(l)
	if first, end := trim(l, part, head.line, len(work.lines)); first < end {
		note_live(part, first, end)
	}
	// The records below again, as much lower as the new rows are higher.
	down := l.y - rest.top
	lines, decor, paras, rows := put_below(l, part, rest, down, was)
	frame_down_to(work, box, b, table_bottom + down)
	boxed := &work.boxes[slot]
	boxed.bottom += down
	// The cards of the alerts that end at the table keep their padding
	// below it (`finish_containers`).
	set_container_bottoms(l, work.decor[box.decor_first:box.decor_end + decor], b, document.nest_closes(b), table_bottom + down, boxed.bottom)
	boxed.line_end += lines
	boxed.decor_end += decor
	boxed.para_end += paras
	boxed.row_end += i32(rows)
	cells_of(work, boxed^, b)
	l.y, l.in_block, l.next, l.figure = was.y + down, was.in_block, was.next, was.figure
	part.table = was.table
	end_work(l)
	return true
}

// True when the rows of a table that is laid out can go to the places
// of other widths of its columns with no new layout of them
// (`columns_move`): each cell keeps its lines, and each row its height.
// That is so when each column that is narrower than its widest cell,
// before (`was`) or now, has the width that it had: only there can a
// cell have other lines. And: the rows are where the widths before put
// them, and no line is wider than its column, so the place of a record
// of a cell says which column it is of. `x`: the left edge of the table.
@(private)
columns_can_move :: proc(l: ^Layout, part: ^Part, box: Box, b: ^document.Block, x: f32, was: []Kept_Column, widths: []f32) -> bool {
	columns := b.columns
	now := l.kept.made[:]
	if len(was) != columns || len(now) != columns || box.row_end <= box.row_first {
		return false
	}
	narrowed := false
	for column, col in now {
		if column.narrowed || was[col].narrowed {
			if column.width != was[col].width {
				return false
			}
			narrowed = true
		}
	}
	frame := part.decor[box.decor_first:]
	placed := make([]f32, columns + 1, context.temp_allocator)
	for column, col in was {
		placed[col] = column.width
	}
	placed[columns] = frame[FRAME_HEAD].w
	pad_x, _ := cell_pad(l)
	if !frame_has_widths(frame, x, placed, pad_x) {
		return false
	}
	first_para := box.para_first
	for first_para < box.para_end && part.paras[first_para].src == nil {
		first_para += 1
	}
	for para, i in part.paras[first_para:box.para_end] {
		col := i % columns
		if now[col].width != was[col].width && b.aligns[col] == .Left && para.rtl {
			return false
		}
	}
	if narrowed {
		for line in part.lines[part.rows[box.row_first].line:box.line_end] {
			col := (int(line.para) - first_para) % columns
			if now[col].narrowed && line.line.width > now[col].width {
				return false
			}
		}
	}
	return true
}

// Puts the records of a table that is laid out at the places of other
// widths of its columns: its frame, the rule under each row, and each
// line of each cell, with the sums that `place_table` puts them there
// with. A row keeps its top and its height. `x`: the left edge of the
// table, which is `to` left of its place (`Box.code_x`). `was`: its
// columns before.
//
// A record of a cell (the box of inline code, a line through text) has
// its place from the shaped text of its line, which is not there for a
// row that does not show: it moves as far as the lines of its column
// do. That is its place in a new layout but for the last digits.
@(private)
columns_move :: proc(l: ^Layout, work: ^Work, box: ^Box, b: ^document.Block, x, to: f32, widths: []f32, was: []Kept_Column) {
	columns := b.columns
	total := widths[columns]
	pad_x, _ := cell_pad(l)
	frame := work.decor[box.decor_first:]
	// Where each column started and ended before, from the frame; where
	// its text starts now; and how far its lines move.
	ends_were := make([]f32, columns, context.temp_allocator)
	starts := make([]f32, columns, context.temp_allocator)
	shifts := make([]f32, columns, context.temp_allocator)
	lines := column_lines(x, widths[:columns], pad_x)
	left_was := frame[FRAME_HEAD].x
	for col in 0 ..< columns {
		left := col == 0 ? x : lines[col - 1]
		starts[col] = left + pad_x
		shifts[col] = left - left_was + aligned(b.aligns[col], widths[col]) - aligned(b.aligns[col], was[col].width)
		if col < columns - 1 {
			left_was = frame[FRAME_LINES + col].x
			ends_were[col] = left_was
			frame[FRAME_LINES + col].x = lines[col]
		}
	}
	for &d in frame[:FRAME_LINES] {
		d.x, d.w = x, total
	}
	first_row := work.rows[box.row_first]
	col := 0
	for &d in work.decor[first_row.decor:box.decor_end] {
		if d.kind == .Grid {
			// The rule under a row: the records of the next row follow.
			d.x, d.w = x, total
			col = 0
			continue
		}
		// The records of a row are in the order of its cells.
		for col < columns - 1 && d.x >= ends_were[col] {
			col += 1
		}
		d.x += shifts[col]
	}
	// One text for each cell, in the order of the cells (`cells_of`).
	first_para := first_cell_para(work, box^)
	for &line in work.lines[first_row.line:box.line_end] {
		c := (int(line.para) - first_para) % columns
		para := work.paras[line.para]
		line.x = starts[c] + line_x_offset(line.line, para.align, widths[c], para.rtl)
	}
	box.code_x = to
	l.kept.moves += 1
}

// Gives the texts of the cells of a table their cells in the block: the
// rows that a change kept have the cells of the table before it, which
// are freed.
@(private)
cells_of :: proc(work: ^Work, box: Box, b: ^document.Block) {
	first := first_cell_para(work, box)
	for &para, i in work.paras[first:box.para_end] {
		para.src = &b.cells[i]
	}
}
