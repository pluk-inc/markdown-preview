package document

// The selection of cells of a table. A selection whose two ends are in
// two cells of one table selects cells, not text: all of the cells of
// the rectangle that the two cells are the corners of, as a spreadsheet
// does. A drag down one column selects that column, not the rows
// between the two ends in reading order. A selection that comes into a
// table from a block outside it selects whole rows: from the row of its
// end in the table to the edge of the table that it comes from. The page
// draws the cells as one box (`layout.selection_quads`), and a copy is
// a Markdown table of the cells (`cells_source`), or their text with
// tabs for Copy as Plain Text (`cells_reader_copy`).

// The cells of a table, as a rectangle of rows and columns. Each pair is
// the first and the last one, both in the rectangle. Row 0 is the header.
Cells :: struct {
	rows, columns: [2]int,
}

// The row and the column of a cell of a table.
@(private = "file")
cell_place :: proc(b: ^Block, cell: int) -> (row, column: int) {
	return cell / b.columns, cell % b.columns
}

// The rows of a table.
@(private = "file")
table_rows :: proc(b: ^Block) -> int {
	return b.columns > 0 ? len(b.cells) / b.columns : 0
}

// The cells of a selection whose two ends are in two cells of one table:
// the rectangle that the two cells are the corners of. False for each
// other selection, which selects text.
selected_cells :: proc(doc: ^Document, s: Selection) -> (block: int, cells: Cells, ok: bool) {
	if !s.active || s.anchor.block != s.focus.block || s.anchor.cell == s.focus.cell {
		return
	}
	if s.anchor.block < 0 || s.anchor.block >= doc.count {
		return
	}
	b := block_at(doc, s.anchor.block)
	count := len(b.cells)
	if b.kind != .Table || b.columns <= 0 || s.anchor.cell >= count || s.focus.cell >= count {
		return
	}
	// An end in the empty paragraphs after the table is not in a cell.
	if s.anchor.empty > 0 || s.focus.empty > 0 {
		return
	}
	r0, c0 := cell_place(b, s.anchor.cell)
	r1, c1 := cell_place(b, s.focus.cell)
	return s.anchor.block, {{min(r0, r1), max(r0, r1)}, {min(c0, c1), max(c0, c1)}}, true
}

// The cells of the table `block` that the selection between `from` and
// `to` (in reading order) shows as selected cells: the rectangle of
// `selected_cells`, all of the table for a selection that goes over it,
// and whole rows for one with one end in it. False when the selection
// has no cell of the table, and for a selection in one cell, which
// selects text.
table_selection :: proc(doc: ^Document, s: Selection, block: int) -> (cells: Cells, ok: bool) {
	from, to := selection_range(s) or_return
	if block < from.block || block > to.block {
		return
	}
	if from.block == to.block {
		_, cells, ok = selected_cells(doc, s)
		return
	}
	b := block_at(doc, block)
	rows := table_rows(b)
	if b.kind != .Table || rows == 0 {
		return
	}
	cells = {{0, rows - 1}, {0, b.columns - 1}}
	if block == from.block {
		// From the text end of the table: no cell of it.
		if from.empty > 0 || at_text_end(doc, from) {
			return
		}
		cells.rows[0], _ = cell_place(b, min(from.cell, len(b.cells) - 1))
	}
	if block == to.block && to.empty == 0 {
		// To the text start of the table: no cell of it.
		if at_text_start(doc, to) {
			return
		}
		cells.rows[1], _ = cell_place(b, min(to.cell, len(b.cells) - 1))
	}
	return cells, true
}

// Appends what Copy as Plain Text gives for cells of a table: the text
// that the page shows of each cell, a tab between two cells of a row and
// a line break after each row. A spreadsheet takes it as its cells.
cells_reader_copy :: proc(doc: ^Document, block: int, cells: Cells, out: ^[dynamic]u8) {
	b := block_at(doc, block)
	for row in cells.rows[0] ..= cells.rows[1] {
		for column in cells.columns[0] ..= cells.columns[1] {
			if column > cells.columns[0] {
				append(out, '\t')
			}
			cell := row * b.columns + column
			text_between(doc, {block = block, cell = cell}, {block = block, cell = cell, byte = len(b.cells[cell].bytes)}, out)
		}
		append(out, '\n')
	}
}

// Appends what Copy gives for cells of a table, in Edit Mode and in Read
// mode: a Markdown table of the cells, with the source of each cell. A
// table needs a header row and the line under it (rows alone are no
// table, and a paste of them would be text), so the first selected row
// is the header of the copy, and the line under it has the alignments of
// the columns. The header of the table is not in a copy that does not
// select it.
cells_source :: proc(doc: ^Document, block: int, cells: Cells, out: ^[dynamic]u8) {
	b := block_at(doc, block)
	row_source :: proc(doc: ^Document, b: ^Block, block, row: int, columns: [2]int, out: ^[dynamic]u8) {
		append(out, '|')
		for column in columns[0] ..= columns[1] {
			cell := row * b.columns + column
			append(out, ' ')
			if n := len(b.cells[cell].bytes); n > 0 {
				if start, end, ok := copy_range(doc, {block = block, cell = cell}, {block = block, cell = cell, byte = n}, blocks = false); ok {
					append(out, ..doc.source[start:end])
				}
			}
			append(out, " |")
		}
		append(out, '\n')
	}
	row_source(doc, b, block, cells.rows[0], cells.columns, out)
	append(out, '|')
	for column in cells.columns[0] ..= cells.columns[1] {
		switch b.aligns[column] {
		case .Left:
			append(out, " --- |")
		case .Center:
			append(out, " :---: |")
		case .Right:
			append(out, " ---: |")
		}
	}
	append(out, '\n')
	for row in cells.rows[0] + 1 ..= cells.rows[1] {
		row_source(doc, b, block, row, cells.columns, out)
	}
}

// True when no cell of the rectangle has text.
cells_empty :: proc(doc: ^Document, block: int, cells: Cells) -> bool {
	b := block_at(doc, block)
	for row in cells.rows[0] ..= cells.rows[1] {
		for column in cells.columns[0] ..= cells.columns[1] {
			if cell := row * b.columns + column; cell < len(b.cells) && len(b.cells[cell].bytes) > 0 {
				return false
			}
		}
	}
	return true
}

// The edit that takes the text out of cells of a table: the source
// between the pipes of each cell becomes two spaces, the source of an
// empty cell (`cell_source`). The pipes and the rows stay. `text` is
// made with `allocator`. False for a table whose source has not each
// of the cells.
cells_clear_edit :: proc(doc: ^Document, block: int, cells: Cells, allocator := context.allocator) -> (start, end: int, text: string, ok: bool) {
	b := block_at(doc, block)
	out := make([dynamic]u8, allocator)
	start = -1
	for row in cells.rows[0] ..= cells.rows[1] {
		for column in cells.columns[0] ..= cells.columns[1] {
			from, to, found := cell_source(doc, block, row * b.columns + column)
			if !found {
				delete(out)
				return 0, 0, "", false
			}
			if start < 0 {
				start = from
			} else {
				append(&out, ..doc.source[end:from])
			}
			append(&out, "  ")
			end = to
		}
	}
	return start, end, string(out[:]), start >= 0
}

// A source line of a table: its start, its end (before the line break)
// and the start of the next line. Line 0 is the header row, line 1 the
// line of the alignments, and line r + 1 row r.
@(private = "file")
table_line :: proc(doc: ^Document, block, line: int) -> (start, end, next: int, ok: bool) {
	source := doc.source
	start = line_start(source, block_start(doc, block))
	for _ in 0 ..< line {
		_, after := line_at(source, start)
		if after == start || after >= len(source) {
			return
		}
		start = after
	}
	end, next = line_at(source, start)
	return start, end, next, true
}

// The source line of a row of a table (`table_line`).
@(private = "file")
row_line :: proc(doc: ^Document, block, row: int) -> (start, end, next: int, ok: bool) {
	return table_line(doc, block, row == 0 ? 0 : row + 1)
}

// The edit that takes rows of a table out of the source. The rows after
// them move up. Without its header row, the first row that stays is the
// header, over the line of the alignments. All of the rows: all of the
// lines of the table. `text` is made with `allocator`. `row` is the row
// where the first row that went was (the row after them, or the last
// one), -1 when the table went.
rows_delete_edit :: proc(doc: ^Document, block: int, rows: [2]int, allocator := context.allocator) -> (start, end: int, text: string, row: int, ok: bool) {
	b := block_at(doc, block)
	count := b.columns > 0 ? len(b.cells) / b.columns : 0
	if b.kind != .Table || rows[0] < 0 || rows[1] >= count || rows[0] > rows[1] {
		return
	}
	left := count - (rows[1] - rows[0] + 1)
	first, _, _ := row_line(doc, block, rows[0]) or_return
	_, last_end, last_next := row_line(doc, block, rows[1]) or_return
	switch {
	case left == 0:
		// The table, with the line break of its last line.
		return first, last_next, "", -1, true
	case rows[0] > 0:
		// Rows that end the source with no line break of their own go
		// with the line break before them.
		if last_next == last_end {
			return line_start_before(doc.source, first), last_end, "", rows[0] - 1, true
		}
		return first, last_next, "", min(rows[0], left - 1), true
	}
	// From the header: the row after them, then the line of the
	// alignments, each with a line break of the source.
	header, header_end, header_next := row_line(doc, block, rows[1] + 1) or_return
	align, align_end, align_next := table_line(doc, block, 1) or_return
	out := make([dynamic]u8, allocator)
	append(&out, ..doc.source[header:header_end])
	append(&out, ..doc.source[align_end:align_next])
	append(&out, ..doc.source[align:align_end])
	append(&out, ..doc.source[header_end:header_next])
	return first, header_next, string(out[:]), 0, true
}

// The start of the line break that ends the line before `at`, a line
// start: `at` itself at the start of the source.
@(private = "file")
line_start_before :: proc(source: []u8, at: int) -> int {
	start := at
	if start > 0 && source[start - 1] == '\n' {
		start -= 1
	}
	if start > 0 && source[start - 1] == '\r' {
		start -= 1
	}
	return start
}
