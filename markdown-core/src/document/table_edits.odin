package document

// Edits of the rows and the columns of a table: a new one, one that
// goes, and one that moves by one place.
//
// A row is a line of the source, so an edit of rows is an edit of
// lines: a new line with a pipe around each empty cell, lines that go
// (`rows_delete_edit`), two lines that change places. The other lines of
// the table stay byte for byte.
//
// A column is a cell in each line, so an edit of columns writes each
// line of the table again: the marks before the row as they are (of
// quotes, of a list, the indent), then a pipe around each cell with one
// space at each side of its source, as the parser splits the line
// (`Block.edges`), and the line of the alignments from the alignments
// that the parser read (`Block.aligns`). The spaces that lined the pipes
// up in the source go, and so do cells of a row that the table has no
// column for, which the page does not show.

// What an edit of a table does, at a row and a column of it.
Table_Op :: enum i32 {
	Row_Above,
	Row_Below,
	Row_Delete,
	Row_Up,
	Row_Down,
	Column_Left,
	Column_Right,
	Column_Delete,
	Column_Move_Left,
	Column_Move_Right,
}

// True when a table has the edit at a row and a column. The header
// stays the first row: no row comes above it and none changes places
// with it. A table keeps one column.
table_op_allowed :: proc(b: ^Block, op: Table_Op, row, column: int) -> bool {
	rows := markdown_table(b) ? table_rows(b) : 0
	if row < 0 || row >= rows || column < 0 || column >= b.columns {
		return false
	}
	switch op {
	case .Row_Above:
		return row >= 1
	case .Row_Up:
		return row >= 2
	case .Row_Down:
		return row >= 1 && row < rows - 1
	case .Column_Delete:
		return b.columns > 1
	case .Column_Move_Left:
		return column > 0
	case .Column_Move_Right:
		return column < b.columns - 1
	case .Row_Below, .Row_Delete, .Column_Left, .Column_Right:
	}
	return true
}

// The edit of a table for `op` at a row and a column, and the cell
// where the caret goes after it: the new row or column, the one that
// moved, or the one where the one that went was. `to_row` is -1 when the
// table went (its last row). `text` is made with `allocator`.
table_op_edit :: proc(doc: ^Document, block: int, op: Table_Op, row, column: int, allocator := context.allocator) -> (start, end: int, text: string, to_row, to_column: int, ok: bool) {
	b := block_at(doc, block)
	if !table_op_allowed(b, op, row, column) {
		return
	}
	to_row, to_column = row, column
	switch op {
	case .Row_Above, .Row_Below:
		to_row = op == .Row_Below ? row + 1 : row
		start, text = row_insert_edit(doc, block, to_row, allocator) or_return
		return start, start, text, to_row, 0, true
	case .Row_Delete:
		start, end, text, to_row = rows_delete_edit(doc, block, {row, row}, allocator) or_return
		return start, end, text, to_row, column, true
	case .Row_Up, .Row_Down:
		// Two lines change places: the row `first` and the one after it.
		first := op == .Row_Up ? row - 1 : row
		a, a_end, a_next := row_line(doc, block, first) or_return
		b_start, b_end, _ := row_line(doc, block, first + 1) or_return
		out := make([dynamic]u8, 0, b_end - a, allocator)
		append(&out, ..doc.source[b_start:b_end])
		append(&out, ..doc.source[a_end:a_next])
		append(&out, ..doc.source[a:a_end])
		return a, b_end, string(out[:]), op == .Row_Up ? first : first + 1, column, true
	case .Column_Left:
	case .Column_Right, .Column_Move_Right:
		to_column = column + 1
	case .Column_Move_Left:
		to_column = column - 1
	case .Column_Delete:
		to_column = min(column, b.columns - 2)
	}
	start, end, text = columns_edit(doc, block, op, column, allocator) or_return
	return start, end, text, row, to_column, true
}

// Appends a cell of a row after the pipe before it: its source with a
// space at each side, or two spaces for no source, and its pipe.
@(private = "file")
append_cell :: proc(out: ^[dynamic]u8, cell: []u8) {
	if len(cell) == 0 {
		append(out, "  |")
		return
	}
	append(out, ' ')
	append(out, ..cell)
	append(out, " |")
}

// The edit for a new row with no text at the place `row` of a table (1
// or more: after the header). Its line comes after the line of the row
// before it, with the marks that the line of the alignments has before
// its row (of quotes, the indent of a list), and a pipe around each
// cell.
@(private = "file")
row_insert_edit :: proc(doc: ^Document, block, row: int, allocator := context.allocator) -> (at: int, text: string, ok: bool) {
	b := block_at(doc, block)
	source := doc.source
	_, head_end, head_next := table_line(doc, block, 0) or_return
	align, align_end, _ := table_line(doc, block, 1) or_return
	// The line that the new one comes after: the one of the alignments
	// for the first row of the body.
	_, before_end, before_next := table_line(doc, block, row) or_return
	out := make([dynamic]u8, allocator)
	// The line break of the header: the source has one there.
	line_break := source[head_end:head_next]
	// After a last line with no line break of its own, the new line
	// brings one before it.
	ended := before_next > before_end
	if !ended {
		append(&out, ..line_break)
	}
	append(&out, ..source[align:row_text_start(source, align, align_end, false)])
	append(&out, '|')
	for _ in 0 ..< b.columns {
		append_cell(&out, nil)
	}
	if ended {
		append(&out, ..line_break)
	}
	return before_next, string(out[:]), true
}

// The edit that writes each line of a table again for an edit of its
// columns at `column`: all of the lines of the table, from the start of
// the line of its header to the end of its last line.
@(private = "file")
columns_edit :: proc(doc: ^Document, block: int, op: Table_Op, column: int, allocator := context.allocator) -> (start, end: int, text: string, ok: bool) {
	b := block_at(doc, block)
	source := doc.source
	base := block_start(doc, block)
	rows := table_rows(b)
	_, _, last_next := row_line(doc, block, rows - 1) or_return
	// The lines as they are, and room for a pipe and two spaces more in
	// each cell.
	out := make([dynamic]u8, 0, last_next - base + 4 * (rows + 1) * (b.columns + 1), allocator)
	defer if !ok {
		delete(out)
	}
	// The cells of one line, in the order of the columns after the edit.
	cells := make([dynamic][]u8, 0, b.columns + 1, context.temp_allocator)
	for line in 0 ..= rows {
		line_start, line_end, line_next := table_line(doc, block, line) or_return
		if line == 0 {
			start = line_start
		}
		end = line_end
		text_start := line == 0 ? header_text_start(doc, block, line_start, line_end) : row_text_start(source, line_start, line_end, false)
		clear(&cells)
		// What a new column has in this line.
		fresh: []u8
		if line == 1 {
			fresh = transmute([]u8)align_mark(.Left)
			for align in b.aligns {
				append(&cells, transmute([]u8)align_mark(align))
			}
		} else {
			first := (line == 0 ? 0 : line - 1) * b.columns
			for cell in first ..< first + b.columns {
				from, to: int
				if edge := b.edges[cell]; !edge_missing(edge) {
					from, to = base + int(edge[0]), base + int(edge[1])
				} else {
					// A cell that the line does not have: no source.
					from, to, _ = cell_source(doc, block, cell)
				}
				for from < to && (source[from] == ' ' || source[from] == '\t') {
					from += 1
				}
				// A space after a "\" is text of the cell.
				for to > from && (source[to - 1] == ' ' || source[to - 1] == '\t') && !(to - 1 > from && source[to - 2] == '\\') {
					to -= 1
				}
				append(&cells, source[from:to])
			}
		}
		#partial switch op {
		case .Column_Left:
			inject_at(&cells, column, fresh)
		case .Column_Right:
			inject_at(&cells, column + 1, fresh)
		case .Column_Delete:
			ordered_remove(&cells, column)
		case .Column_Move_Left:
			cells[column - 1], cells[column] = cells[column], cells[column - 1]
		case .Column_Move_Right:
			cells[column + 1], cells[column] = cells[column], cells[column + 1]
		}
		append(&out, ..source[line_start:text_start])
		append(&out, '|')
		for cell in cells {
			append_cell(&out, cell)
		}
		if line < rows {
			append(&out, ..source[line_end:line_next])
		}
	}
	return start, end, string(out[:]), true
}
