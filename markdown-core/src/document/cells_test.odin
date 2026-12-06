package document

import "core:strings"
import "core:testing"

// Block 0: a paragraph; block 1: a table of three rows (a header and two
// rows) and three columns; block 2: a paragraph.
@(private = "file")
TABLE :: "Intro.\n\n| A | B | C |\n|---|:-:|---|\n| **a1** | b1 | c1 |\n| a2 | b2 | c2 |\n\nEnd.\n"

@(private = "file")
selection :: proc(anchor, focus: Address) -> Selection {
	return {active = true, anchor = anchor, focus = focus}
}

@(test)
test_two_cells_of_a_table_select_the_cells_between_them :: proc(t: ^testing.T) {
	doc := parse(TABLE)
	defer destroy(&doc)
	// From a1 down to a2: the first column of the two rows, not the rows
	// between them in reading order.
	block, cells, ok := selected_cells(&doc, selection({block = 1, cell = 3, byte = 1}, {block = 1, cell = 6, byte = 0}))
	testing.expect(t, ok)
	testing.expect_value(t, block, 1)
	testing.expect_value(t, cells, Cells{{1, 2}, {0, 0}})
	// From c2 back up to b1: a rectangle of two columns.
	_, cells, ok = selected_cells(&doc, selection({block = 1, cell = 8, byte = 1}, {block = 1, cell = 4}))
	testing.expect(t, ok)
	testing.expect_value(t, cells, Cells{{1, 2}, {1, 2}})
	// In one cell: text.
	_, _, ok = selected_cells(&doc, selection({block = 1, cell = 4}, {block = 1, cell = 4, byte = 2}))
	testing.expect(t, !ok)
	// Over two blocks: text, and whole rows of the table.
	_, _, ok = selected_cells(&doc, selection({block = 0, byte = 2}, {block = 1, cell = 4, byte = 1}))
	testing.expect(t, !ok)
}

@(test)
test_a_selection_into_a_table_from_outside_has_whole_rows :: proc(t: ^testing.T) {
	doc := parse(TABLE)
	defer destroy(&doc)
	// From the paragraph before it to b1: the header and the first row.
	cells, ok := table_selection(&doc, selection({block = 0, byte = 2}, {block = 1, cell = 4, byte = 1}), 1)
	testing.expect(t, ok)
	testing.expect_value(t, cells, Cells{{0, 1}, {0, 2}})
	// From b2 to the paragraph after it: the last row.
	cells, ok = table_selection(&doc, selection({block = 2, byte = 2}, {block = 1, cell = 7}), 1)
	testing.expect(t, ok)
	testing.expect_value(t, cells, Cells{{2, 2}, {0, 2}})
	// Over all of it: all of it.
	cells, ok = table_selection(&doc, selection({block = 0}, {block = 2, byte = 1}), 1)
	testing.expect(t, ok)
	testing.expect_value(t, cells, Cells{{0, 2}, {0, 2}})
	// To the start of its text, and from its end: no cell.
	_, ok = table_selection(&doc, selection({block = 0}, {block = 1}), 1)
	testing.expect(t, !ok)
	_, ok = table_selection(&doc, selection({block = 1, cell = 8, byte = 2}, {block = 2, byte = 1}), 1)
	testing.expect(t, !ok)
	// A selection that does not reach it.
	_, ok = table_selection(&doc, selection({block = 0}, {block = 0, byte = 3}), 1)
	testing.expect(t, !ok)
}

@(test)
test_a_copy_of_cells_is_the_cells :: proc(t: ^testing.T) {
	doc := parse(TABLE)
	defer destroy(&doc)
	s := selection({block = 1, cell = 3, byte = 1}, {block = 1, cell = 7})
	out: [dynamic]u8
	defer delete(out)
	// Copy as Plain Text: the text that shows, a tab between two cells.
	selection_text(&doc, s, &out)
	testing.expect_value(t, string(out[:]), "a1\tb1\na2\tb2\n")
	// Copy, in the two modes: a Markdown table, with the marks of each
	// cell. Its first row is the header of the copy (rows alone are no
	// table), and the header of the table is not in it.
	want := "| **a1** | b1 |\n| --- | :---: |\n| a2 | b2 |\n"
	clear(&out)
	selection_source(&doc, s, &out)
	testing.expect_value(t, string(out[:]), want)
	clear(&out)
	selection_reader_copy(&doc, s, &out)
	testing.expect_value(t, string(out[:]), want)
	// A copy that has the header row of the table has it as its header.
	clear(&out)
	selection_source(&doc, selection({block = 1, cell = 0}, {block = 1, cell = 3}), &out)
	testing.expect_value(t, string(out[:]), "| A |\n| --- |\n| **a1** |\n")
}

@(test)
test_a_copy_of_the_one_cell_with_text_is_that_cell :: proc(t: ^testing.T) {
	// All of the text of the table is in one cell: the copy of the cells
	// is still the cell, not the table.
	doc := parse("| A |  |\n|---|---|\n|  |  |\n")
	defer destroy(&doc)
	out: [dynamic]u8
	defer delete(out)
	selection_source(&doc, selection({block = 0, cell = 0}, {block = 0, cell = 3}), &out)
	testing.expect_value(t, string(out[:]), "| A |  |\n| --- | --- |\n|  |  |\n")
}

@(private = "file")
apply :: proc(source: string, start, end: int, text: string) -> string {
	return strings.concatenate({source[:start], text, source[end:]}, context.temp_allocator)
}

@(test)
test_a_delete_of_rows_keeps_a_table :: proc(t: ^testing.T) {
	doc := parse(TABLE)
	defer destroy(&doc)
	// The first row of the body: the rows after it move up.
	start, end, text, row, ok := rows_delete_edit(&doc, 1, {1, 1})
	testing.expect(t, ok)
	testing.expect_value(t, apply(TABLE, start, end, text), "Intro.\n\n| A | B | C |\n|---|:-:|---|\n| a2 | b2 | c2 |\n\nEnd.\n")
	testing.expect_value(t, row, 1)
	// The last row: the caret goes to the row before it.
	start, end, text, row, ok = rows_delete_edit(&doc, 1, {2, 2})
	testing.expect_value(t, apply(TABLE, start, end, text), "Intro.\n\n| A | B | C |\n|---|:-:|---|\n| **a1** | b1 | c1 |\n\nEnd.\n")
	testing.expect_value(t, row, 1)
	// The header and the first row: the row after them is the header.
	start, end, text, row, ok = rows_delete_edit(&doc, 1, {0, 1})
	defer delete(text)
	testing.expect(t, ok)
	testing.expect_value(t, apply(TABLE, start, end, text), "Intro.\n\n| a2 | b2 | c2 |\n|---|:-:|---|\n\nEnd.\n")
	testing.expect_value(t, row, 0)
	// All of it: the table goes.
	start, end, text, row, ok = rows_delete_edit(&doc, 1, {0, 2})
	testing.expect_value(t, apply(TABLE, start, end, text), "Intro.\n\n\nEnd.\n")
	testing.expect_value(t, row, -1)
	// A last row with no line break: the line break before it goes.
	last := "| A |\n|---|\n| a |\n| b |"
	doc2 := parse(last)
	defer destroy(&doc2)
	start, end, text, row, ok = rows_delete_edit(&doc2, 0, {2, 2})
	testing.expect_value(t, apply(last, start, end, text), "| A |\n|---|\n| a |")
}

@(test)
test_a_clear_of_cells_keeps_the_pipes :: proc(t: ^testing.T) {
	doc := parse(TABLE)
	defer destroy(&doc)
	cells := Cells{{1, 2}, {0, 1}}
	testing.expect(t, !cells_empty(&doc, 1, cells))
	start, end, text, ok := cells_clear_edit(&doc, 1, cells)
	defer delete(text)
	testing.expect(t, ok)
	after := apply(TABLE, start, end, text)
	testing.expect_value(t, after, "Intro.\n\n| A | B | C |\n|---|:-:|---|\n|  |  | c1 |\n|  |  | c2 |\n\nEnd.\n")
	cleared := parse(after)
	defer destroy(&cleared)
	testing.expect(t, cells_empty(&cleared, 1, cells))
}

@(test)
test_cells_are_split_as_the_parser_splits_them :: proc(t: ^testing.T) {
	// Two backslashes are one backslash of text: the pipe after them
	// ends the cell.
	source := "| H | I |\n|---|---|\n| a\\\\| b |\n"
	doc := parse(source)
	defer destroy(&doc)
	start, end, text, ok := cells_clear_edit(&doc, 0, {{1, 1}, {0, 0}})
	defer delete(text)
	testing.expect(t, ok)
	testing.expect_value(t, apply(source, start, end, text), "| H | I |\n|---|---|\n|  | b |\n")
	// The first line of a table that starts a list item has the mark of
	// the item before its cells, and the mark stays.
	listed := "- | H | I |\n  |---|---|\n  | a | b |\n  | c | d |\n"
	doc2 := parse(listed)
	defer destroy(&doc2)
	start2, end2, text2, ok2 := cells_clear_edit(&doc2, 0, {{0, 0}, {0, 1}})
	defer delete(text2)
	testing.expect(t, ok2)
	testing.expect_value(t, apply(listed, start2, end2, text2), "- |  |  |\n  |---|---|\n  | a | b |\n  | c | d |\n")
	start3, end3, text3, _, ok3 := rows_delete_edit(&doc2, 0, {0, 0})
	defer delete(text3)
	testing.expect(t, ok3)
	testing.expect_value(t, apply(listed, start3, end3, text3), "- | a | b |\n  |---|---|\n  | c | d |\n")
}

@(test)
test_select_all_in_a_document_of_one_table_copies_all_of_the_source :: proc(t: ^testing.T) {
	// What is around the table (here the definition of a link) is in the
	// copy, as with each other document.
	source := "| a | [b][x] |\n|---|---|\n| c | d |\n\n[x]: http://y\n"
	doc := parse(source)
	defer destroy(&doc)
	out: [dynamic]u8
	defer delete(out)
	selection_source(&doc, select_all(&doc), &out)
	testing.expect_value(t, string(out[:]), source)
	// Copy as Plain Text keeps the columns: the text of the cells.
	clear(&out)
	selection_text(&doc, select_all(&doc), &out)
	testing.expect_value(t, string(out[:]), "a\tb\nc\td\n")
	_, _, ok := copied_cells(&doc, select_all(&doc))
	testing.expect(t, !ok)
	_, _, ok = selected_cells(&doc, select_all(&doc))
	testing.expect(t, ok)
}

@(test)
test_select_all_has_all_of_the_cells_and_a_drag_its_own :: proc(t: ^testing.T) {
	// The first and the last text are not at the corners: Select All
	// still has all of the cells.
	source := "| | H | |\n|---|---|---|\n| left | mid | right |\n| | end | |\n"
	doc := parse(source)
	defer destroy(&doc)
	out: [dynamic]u8
	defer delete(out)
	all := select_all(&doc)
	selection_text(&doc, all, &out)
	testing.expect_value(t, string(out[:]), "\tH\t\nleft\tmid\tright\n\tend\t\n")
	// A drag with the same two ends: the column between them, for a copy
	// and an edit.
	drag := Selection{active = true, anchor = all.anchor, focus = all.focus}
	_, cells, ok := copied_cells(&doc, drag)
	testing.expect(t, ok)
	testing.expect_value(t, cells, Cells{{0, 2}, {1, 1}})
}

@(test)
test_a_clear_leaves_out_cells_that_a_row_does_not_have :: proc(t: ^testing.T) {
	source := "| a | b | c |\n|---|---|---|\n| d | e |\n"
	doc := parse(source)
	defer destroy(&doc)
	start, end, text, ok := cells_clear_edit(&doc, 0, {{1, 1}, {0, 2}})
	defer delete(text)
	testing.expect(t, ok)
	testing.expect_value(t, apply(source, start, end, text), "| a | b | c |\n|---|---|---|\n|  |  |\n")
	// A tab after the mark of a list item is a mark too.
	listed := "-\t| H | I |\n\t|---|---|\n\t| a | b |\n"
	doc2 := parse(listed)
	defer destroy(&doc2)
	if block_at(&doc2, 0).kind == .Table {
		start2, end2, text2, ok2 := cells_clear_edit(&doc2, 0, {{0, 0}, {0, 0}})
		defer delete(text2)
		testing.expect(t, ok2)
		testing.expect_value(t, apply(listed, start2, end2, text2), "-\t|  | I |\n\t|---|---|\n\t| a | b |\n")
	}
}

// A row of one cell with no pipe ("x") keeps a pipe on each side when
// its text goes: a line of spaces only would end the table there.
@(test)
test_a_clear_of_a_row_with_no_pipe_keeps_the_row :: proc(t: ^testing.T) {
	source := "| H | v |\n|---|---|\nx\n"
	doc := parse(source)
	defer destroy(&doc)
	start, end, text, ok := cells_clear_edit(&doc, 0, {{0, 1}, {0, 0}})
	defer delete(text)
	testing.expect(t, ok)
	after := apply(source, start, end, text)
	testing.expect_value(t, after, "|  | v |\n|---|---|\n|  |\n")
	cleared := parse(after)
	defer destroy(&cleared)
	testing.expect_value(t, table_rows(block_at(&cleared, 0)), 2)
}

// The row that becomes the header gets a pipe around each cell and a
// cell for each column, as a header line must have for the parser.
@(test)
test_a_new_header_row_has_its_pipes_and_columns :: proc(t: ^testing.T) {
	cases := [][2]string {
		{"|  |  |\n|---|---|\n# title | value\n", "| # title | value |\n|---|---|\n"},
		{"|  |  |  |\n|---|---|---|\none\n", "| one |  |  |\n|---|---|---|\n"},
		{"> |  |  |\n> |---|---|\n> a | b\n", "> | a | b |\n> |---|---|\n"},
	}
	for c in cases {
		doc := parse(c[0])
		defer destroy(&doc)
		start, end, text, row, ok := rows_delete_edit(&doc, 0, {0, 0})
		defer delete(text)
		testing.expect(t, ok)
		testing.expect_value(t, row, 0)
		after := apply(c[0], start, end, text)
		testing.expect_value(t, after, c[1])
		promoted := parse(after)
		defer destroy(&promoted)
		testing.expect(t, promoted.count > 0 && block_at(&promoted, 0).kind == .Table, after)
	}
}

// A pipe in a code span is text of its cell, as the parser reads it:
// the edits of cells split the line where the parser does.
@(test)
test_a_pipe_in_code_is_text_of_its_cell :: proc(t: ^testing.T) {
	source := "|  |  |\n|---|---|\n| `x|y` | z |\n| ``a`|`b`` | `open|c |\n"
	doc := parse(source)
	defer destroy(&doc)
	b := block_at(&doc, 0)
	testing.expect_value(t, b.columns, 2)
	start, end, text, row, ok := rows_delete_edit(&doc, 0, {0, 0})
	defer delete(text)
	testing.expect(t, ok)
	testing.expect_value(t, row, 0)
	testing.expect_value(t, apply(source, start, end, text), "| `x|y` | z |\n|---|---|\n| ``a`|`b`` | `open|c |\n")
	// The second row: the code of two backticks has a pipe and a
	// backtick of one in it; a backtick with no span after it is text.
	start2, end2, text2, ok2 := cells_clear_edit(&doc, 0, {{2, 2}, {1, 1}})
	defer delete(text2)
	testing.expect(t, ok2)
	testing.expect_value(t, apply(source, start2, end2, text2), "|  |  |\n|---|---|\n| `x|y` | z |\n| ``a`|`b`` |  |c |\n")
}

// The parser says which pipes end a cell (`Block.edges`): a backtick in
// a tag of raw HTML opens no code span, and neither does a run of more
// than 32 backticks, so the pipe after it ends the cell.
@(test)
test_the_edges_of_cells_are_the_ones_of_the_parser :: proc(t: ^testing.T) {
	cases := [][2]string {
		{"| H | I |\n|---|---|\n| <span title=\"`\">a</span> | `b` |\n", "| H | I |\n|---|---|\n|  | `b` |\n"},
		{"| H | I |\n|---|---|\n| `````````````````````````````````x | y````````````````````````````````` |\n", "| H | I |\n|---|---|\n|  | y````````````````````````````````` |\n"},
	}
	for c in cases {
		doc := parse(c[0])
		defer destroy(&doc)
		start, end, text, ok := cells_clear_edit(&doc, 0, {{1, 1}, {0, 0}})
		defer delete(text)
		testing.expect(t, ok)
		testing.expect_value(t, apply(c[0], start, end, text), c[1])
	}
}

// A table of only its header goes with the line of its alignments.
@(test)
test_a_delete_of_the_header_of_a_table_with_no_body_takes_all :: proc(t: ^testing.T) {
	source := "Intro.\n\n| A |\n|---|\n"
	doc := parse(source)
	defer destroy(&doc)
	start, end, text, row, ok := rows_delete_edit(&doc, 1, {0, 0})
	testing.expect(t, ok)
	testing.expect_value(t, row, -1)
	testing.expect_value(t, apply(source, start, end, text), "Intro.\n\n")
}

// A table after a line of a quote with only its mark: its rows are the
// lines that the parser gives, not lines counted from the start of the
// block, so a delete of a row keeps the line of the alignments.
@(test)
test_a_delete_of_a_row_after_a_line_of_a_quote_keeps_the_table :: proc(t: ^testing.T) {
	source := ">\n> | A | B |\n> |-|-|\n> |   | c |\n> | x | y |\n"
	doc := parse(source)
	defer destroy(&doc)
	table := -1
	for block in 0 ..< doc.count {
		if block_at(&doc, block).kind == .Table {
			table = block
		}
	}
	testing.expect(t, table >= 0)
	start, end, text, _, ok := rows_delete_edit(&doc, table, {1, 1})
	defer delete(text)
	testing.expect(t, ok)
	testing.expect_value(t, apply(source, start, end, text), ">\n> | A | B |\n> |-|-|\n> | x | y |\n")
	start2, end2, text2, _, ok2 := rows_delete_edit(&doc, table, {0, 0})
	defer delete(text2)
	testing.expect(t, ok2)
	testing.expect_value(t, apply(source, start2, end2, text2), ">\n> |   | c |\n> |-|-|\n> | x | y |\n")
}
