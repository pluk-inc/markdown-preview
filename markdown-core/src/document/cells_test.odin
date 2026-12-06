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
