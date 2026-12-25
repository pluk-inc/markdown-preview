package document

import "../base"
import "core:slice"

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
@(private)
cell_place :: proc(b: ^Block, cell: int) -> (row, column: int) {
	return cell / b.columns, cell % b.columns
}

// The rows of a table.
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
	// Select All: all of the cells, also when the first or the last one
	// with text is not at a corner (the ends of `select_all` are of
	// text, and a cell with no text has none).
	if s.all {
		return s.anchor.block, {{0, table_rows(b) - 1}, {0, b.columns - 1}}, true
	}
	r0, c0 := cell_place(b, s.anchor.cell)
	r1, c1 := cell_place(b, s.focus.cell)
	return s.anchor.block, {{min(r0, r1), max(r0, r1)}, {min(c0, c1), max(c0, c1)}}, true
}

// `selected_cells` for a copy of the source or an edit: not for the
// selection of Select All (`select_all`) in a document whose text is all
// in one table, which copies and edits all of the source, with what is
// around the table (front matter, the definitions of links). Copy as
// Plain Text takes the cells for it (`selection_text`).
copied_cells :: proc(doc: ^Document, s: Selection) -> (block: int, cells: Cells, ok: bool) {
	if s.all {
		return
	}
	return selected_cells(doc, s)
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
			// The text of the cell as a copy of text gives it
			// (`text_between`), with no look through the other cells.
			text := b.cells[row * b.columns + column]
			append_copied(doc, b, text, 0, len(text.bytes), out)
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
	// A table of raw HTML has no rows of pipes to copy: its text, as
	// Copy as Plain Text gives it.
	if !markdown_table(b) {
		cells_reader_copy(doc, block, cells, out)
		return
	}
	// One map of the table for the copies of all of its cells.
	pairs: [dynamic]Pair
	defer delete(pairs)
	places := block_map(doc, block, &pairs)
	defer delete(places)
	// The pieces of each cell, which are in the order of the cells: a
	// copy of a cell looks at its own pieces only, not at all of the map
	// of the table.
	pieces := make([]int, len(b.cells) + 1, context.temp_allocator)
	sorted := true
	for &place, i in places {
		if i > 0 && place.cell < places[i - 1].cell {
			sorted = false
		}
	}
	at := 0
	for cell in 0 ..< len(b.cells) {
		pieces[cell] = at
		for at < len(places) && places[at].cell == cell {
			at += 1
		}
	}
	pieces[len(b.cells)] = len(places)
	// The pairs of each row are the ones in its line: in the order of
	// their first marks, found by a search.
	slice.sort_by(pairs[:], proc(a, b: Pair) -> bool {return a.open < b.open})
	row_source :: proc(doc: ^Document, b: ^Block, block, row: int, columns: [2]int, places: []Place, cell_places: []int, pairs: []Pair, out: ^[dynamic]u8) {
		append(out, '|')
		for column in columns[0] ..= columns[1] {
			cell := row * b.columns + column
			append(out, ' ')
			if n := len(b.cells[cell].bytes); n > 0 {
				own := cell_places == nil ? places : places[cell_places[cell]:cell_places[cell + 1]]
				if start, end, ok := copy_range_in(doc, own, own, pairs, nil, {block = block, cell = cell}, {block = block, cell = cell, byte = n}, blocks = false); ok {
					append(out, ..doc.source[start:end])
				}
			}
			append(out, " |")
		}
		append(out, '\n')
	}
	line, line_end, next, has_line := row_line(doc, block, cells.rows[0])
	for row in cells.rows[0] ..= cells.rows[1] {
		if row > cells.rows[0] && has_line {
			// The next row is the next line, but after the header, whose
			// next line is the one of the alignments.
			for _ in 0 ..< (row == 1 ? 2 : 1) {
				line = next
				line_end, next = line_at(doc.source, line)
			}
		}
		row_pairs := pairs[:]
		if has_line {
			first, _ := slice.binary_search_by(pairs[:], line, proc(p: Pair, at: int) -> slice.Ordering {return p.open < at ? .Less : .Greater})
			last, _ := slice.binary_search_by(pairs[:], line_end, proc(p: Pair, at: int) -> slice.Ordering {return p.open <= at ? .Less : .Greater})
			row_pairs = pairs[first:last]
		}
		row_source(doc, b, block, row, cells.columns, places[:], sorted ? pieces : nil, row_pairs, out)
		if row == cells.rows[0] {
			// The line of the alignments, under the first row.
			append(out, '|')
			for column in cells.columns[0] ..= cells.columns[1] {
				append(out, ' ')
				append(out, align_mark(b.aligns[column]))
				append(out, " |")
			}
			append(out, '\n')
		}
	}
}

// What the line of the alignments of a table has for a column.
@(private)
align_mark :: proc(align: base.Align) -> string {
	switch align {
	case .Center:
		return ":---:"
	case .Right:
		return "---:"
	case .Left, .Force_Left, .Justified:
	}
	return "---"
}

// True when no cell of the rectangle has text.
cells_empty :: proc(doc: ^Document, block: int, cells: Cells) -> bool {
	b := block_at(doc, block)
	for row in cells.rows[0] ..= cells.rows[1] {
		for column in cells.columns[0] ..= cells.columns[1] {
			if len(b.cells[row * b.columns + column].bytes) > 0 {
				return false
			}
		}
	}
	return true
}

// The edit that takes the text out of cells of a table: the source
// between the pipes of each cell becomes two spaces, the source of an
// empty cell (`cell_source`), and a row with no pipe gets two. The pipes
// and the rows stay; a cell that
// the line of its row does not have is left out. `text` is made with
// `allocator`. False when the source has none of the cells.
cells_clear_edit :: proc(doc: ^Document, block: int, cells: Cells, allocator := context.allocator) -> (start, end: int, text: string, ok: bool) {
	b := block_at(doc, block)
	if !markdown_table(b) {
		return
	}
	source := doc.source
	out := make([dynamic]u8, allocator)
	start = -1
	for row in cells.rows[0] ..= cells.rows[1] {
		for column in cells.columns[0] ..= cells.columns[1] {
			from, to, found := cell_source(doc, block, row * b.columns + column)
			if !found {
				// A cell that the line of its row does not have (a row
				// with fewer cells): no text to take out.
				continue
			}
			if start < 0 {
				start = from
			} else {
				append(&out, ..source[end:from])
			}
			// A row of one cell with no pipe ("x") gets its pipes: a
			// line of spaces only would end the table there.
			piped := (from > 0 && source[from - 1] == '|') || (to < len(source) && source[to] == '|')
			append(&out, piped ? "  " : "|  |")
			end = to
		}
	}
	if start < 0 {
		delete(out)
		return 0, 0, "", false
	}
	return start, end, string(out[:]), true
}

// The edit that takes rows of a table out of the source. The rows after
// them move up. Without its header row, the first row that stays is the
// header, over the line of the alignments. All of the rows: all of the
// lines of the table. `text` is made with `allocator`. `row` is the row
// where the first row that went was (the row after them, or the last
// one), -1 when the table went.
rows_delete_edit :: proc(doc: ^Document, block: int, rows: [2]int, allocator := context.allocator) -> (start, end: int, text: string, row: int, ok: bool) {
	b := block_at(doc, block)
	count := table_rows(b)
	if !markdown_table(b) || rows[0] < 0 || rows[1] >= count || rows[0] > rows[1] {
		return
	}
	left := count - (rows[1] - rows[0] + 1)
	first, _, _ := row_line(doc, block, rows[0]) or_return
	_, last_end, last_next := row_line(doc, block, rows[1]) or_return
	switch {
	case left == 0:
		// The table, with the line break of its last line; a table of
		// only its header ends with the line of the alignments.
		_, _, align_next := table_line(doc, block, 1) or_return
		return first, max(last_next, align_next), "", -1, true
	case rows[0] > 0:
		// Rows that end the source with no line break of their own go
		// with the line break before them.
		if last_next == last_end {
			return break_before(doc.source, first), last_end, "", rows[0] - 1, true
		}
		return first, last_next, "", min(rows[0], left - 1), true
	}
	// From the header: the row after them, then the line of the
	// alignments, each with a line break of the source. The marks before
	// the header (of quotes, of the list item that the table starts)
	// stay, and the row comes after them with no marks of its own. The
	// row gets a pipe around each cell and one cell for each column: a
	// header line with no pipe at its start ("# a | b") or with fewer
	// cells than the alignments is no header for the parser.
	_, first_end, _ := row_line(doc, block, 0) or_return
	first = header_text_start(doc, block, first, first_end)
	_, header_end, header_next := row_line(doc, block, rows[1] + 1) or_return
	align, align_end, align_next := table_line(doc, block, 1) or_return
	out := make([dynamic]u8, allocator)
	append(&out, '|')
	for column in 0 ..< b.columns {
		from, to, found := cell_source(doc, block, (rows[1] + 1) * b.columns + column)
		if !found || from == to {
			append(&out, "  |")
			continue
		}
		// A space between the text and a pipe that the row did not have.
		if doc.source[from] != ' ' {
			append(&out, ' ')
		}
		append(&out, ..doc.source[from:to])
		append(&out, doc.source[to - 1] == ' ' ? "|" : " |")
	}
	append(&out, ..doc.source[align_end:align_next])
	append(&out, ..doc.source[align:align_end])
	append(&out, ..doc.source[header_end:header_next])
	return first, header_next, string(out[:]), 0, true
}
