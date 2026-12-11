package document

import "core:strings"
import "core:testing"

// Block 0: a paragraph; block 1: a table of three rows (a header and two
// rows) and three columns; block 2: a paragraph.
@(private = "file")
TABLE :: "Intro.\n\n| A | B | C |\n|---|:-:|---|\n| **a1** | b1 | c1 |\n| a2 | b2 | c2 |\n\nEnd.\n"

// The source after an edit of the table of a block, which must be a
// table of `rows` rows and `columns` columns after it, with the caret's
// cell as given.
@(private = "file")
edited :: proc(t: ^testing.T, source: string, block: int, op: Table_Op, row, column: int, rows, columns: int, to: [2]int, loc := #caller_location) -> string {
	doc := parse(source)
	defer destroy(&doc)
	start, end, text, to_row, to_column, ok := table_op_edit(&doc, block, op, row, column)
	defer delete(text)
	testing.expect(t, ok, loc = loc)
	if !ok {
		return ""
	}
	testing.expect_value(t, [2]int{to_row, to_column}, to, loc = loc)
	after := strings.concatenate({source[:start], text, source[end:]}, context.temp_allocator)
	now := parse(after)
	defer destroy(&now)
	b := block_at(&now, block)
	testing.expect(t, b.kind == .Table, loc = loc)
	testing.expect_value(t, table_rows(b), rows, loc = loc)
	testing.expect_value(t, b.columns, columns, loc = loc)
	return after
}

@(test)
test_a_new_row_of_a_table_is_a_line_of_empty_cells :: proc(t: ^testing.T) {
	// Below a row of the body, and above the next one: the same line.
	below := "Intro.\n\n| A | B | C |\n|---|:-:|---|\n| **a1** | b1 | c1 |\n|  |  |  |\n| a2 | b2 | c2 |\n\nEnd.\n"
	testing.expect_value(t, edited(t, TABLE, 1, .Row_Below, 1, 2, 4, 3, {2, 0}), below)
	testing.expect_value(t, edited(t, TABLE, 1, .Row_Above, 2, 0, 4, 3, {2, 0}), below)
	// Below the header: after the line of the alignments.
	first := "Intro.\n\n| A | B | C |\n|---|:-:|---|\n|  |  |  |\n| **a1** | b1 | c1 |\n| a2 | b2 | c2 |\n\nEnd.\n"
	testing.expect_value(t, edited(t, TABLE, 1, .Row_Below, 0, 1, 4, 3, {1, 0}), first)
	testing.expect_value(t, edited(t, TABLE, 1, .Row_Above, 1, 1, 4, 3, {1, 0}), first)
	// Below the last row.
	testing.expect_value(t, edited(t, TABLE, 1, .Row_Below, 2, 0, 4, 3, {3, 0}), "Intro.\n\n| A | B | C |\n|---|:-:|---|\n| **a1** | b1 | c1 |\n| a2 | b2 | c2 |\n|  |  |  |\n\nEnd.\n")
	// A last line with no line break, and a table of only its header.
	testing.expect_value(t, edited(t, "| A |\n|---|\n| a |", 0, .Row_Below, 1, 0, 3, 1, {2, 0}), "| A |\n|---|\n| a |\n|  |")
	testing.expect_value(t, edited(t, "| A | B |\n|---|---|", 0, .Row_Below, 0, 0, 2, 2, {1, 0}), "| A | B |\n|---|---|\n|  |  |")
	// The line breaks of the source.
	testing.expect_value(t, edited(t, "| A |\r\n|---|\r\n| a |\r\n", 0, .Row_Below, 0, 0, 3, 1, {1, 0}), "| A |\r\n|---|\r\n|  |\r\n| a |\r\n")
	// No row above the header.
	doc := parse(TABLE)
	defer destroy(&doc)
	testing.expect(t, !table_op_allowed(block_at(&doc, 1), .Row_Above, 0, 0))
	testing.expect(t, !table_op_allowed(block_at(&doc, 1), .Row_Up, 1, 0))
	testing.expect(t, !table_op_allowed(block_at(&doc, 1), .Row_Down, 2, 0))
	testing.expect(t, !table_op_allowed(block_at(&doc, 1), .Row_Down, 0, 0))
	testing.expect(t, !table_op_allowed(block_at(&doc, 0), .Row_Below, 0, 0))
}

@(test)
test_a_row_of_a_table_moves_by_one_line :: proc(t: ^testing.T) {
	moved := "Intro.\n\n| A | B | C |\n|---|:-:|---|\n| a2 | b2 | c2 |\n| **a1** | b1 | c1 |\n\nEnd.\n"
	testing.expect_value(t, edited(t, TABLE, 1, .Row_Up, 2, 1, 3, 3, {1, 1}), moved)
	testing.expect_value(t, edited(t, TABLE, 1, .Row_Down, 1, 2, 3, 3, {2, 2}), moved)
	// The last row with no line break of its own.
	testing.expect_value(t, edited(t, "| A |\n|---|\n| a |\n| b |", 0, .Row_Up, 2, 0, 3, 1, {1, 0}), "| A |\n|---|\n| b |\n| a |")
	// A row that goes.
	testing.expect_value(t, edited(t, TABLE, 1, .Row_Delete, 1, 1, 2, 3, {1, 1}), "Intro.\n\n| A | B | C |\n|---|:-:|---|\n| a2 | b2 | c2 |\n\nEnd.\n")
}

@(test)
test_a_column_of_a_table_is_a_cell_in_each_line :: proc(t: ^testing.T) {
	// A new column: an empty cell in each row, and its own alignment.
	testing.expect_value(t, edited(t, TABLE, 1, .Column_Right, 1, 0, 3, 4, {1, 1}), "Intro.\n\n| A |  | B | C |\n| --- | --- | :---: | --- |\n| **a1** |  | b1 | c1 |\n| a2 |  | b2 | c2 |\n\nEnd.\n")
	testing.expect_value(t, edited(t, TABLE, 1, .Column_Left, 0, 0, 3, 4, {0, 0}), "Intro.\n\n|  | A | B | C |\n| --- | --- | :---: | --- |\n|  | **a1** | b1 | c1 |\n|  | a2 | b2 | c2 |\n\nEnd.\n")
	testing.expect_value(t, edited(t, TABLE, 1, .Column_Right, 2, 2, 3, 4, {2, 3}), "Intro.\n\n| A | B | C |  |\n| --- | :---: | --- | --- |\n| **a1** | b1 | c1 |  |\n| a2 | b2 | c2 |  |\n\nEnd.\n")
	// A column that goes, with its alignment.
	testing.expect_value(t, edited(t, TABLE, 1, .Column_Delete, 1, 1, 3, 2, {1, 1}), "Intro.\n\n| A | C |\n| --- | --- |\n| **a1** | c1 |\n| a2 | c2 |\n\nEnd.\n")
	testing.expect_value(t, edited(t, TABLE, 1, .Column_Delete, 0, 2, 3, 2, {0, 1}), "Intro.\n\n| A | B |\n| --- | :---: |\n| **a1** | b1 |\n| a2 | b2 |\n\nEnd.\n")
	// A column that moves takes its alignment with it.
	moved := "Intro.\n\n| A | C | B |\n| --- | --- | :---: |\n| **a1** | c1 | b1 |\n| a2 | c2 | b2 |\n\nEnd.\n"
	testing.expect_value(t, edited(t, TABLE, 1, .Column_Move_Left, 2, 2, 3, 3, {2, 1}), moved)
	testing.expect_value(t, edited(t, TABLE, 1, .Column_Move_Right, 0, 1, 3, 3, {0, 2}), moved)
	doc := parse(TABLE)
	defer destroy(&doc)
	testing.expect(t, !table_op_allowed(block_at(&doc, 1), .Column_Move_Left, 0, 0))
	testing.expect(t, !table_op_allowed(block_at(&doc, 1), .Column_Move_Right, 0, 2))
	one := parse("| A |\n|---|\n| a |\n")
	defer destroy(&one)
	testing.expect(t, !table_op_allowed(block_at(&one, 0), .Column_Delete, 0, 0))
}

@(test)
test_an_edit_of_columns_keeps_what_a_row_has :: proc(t: ^testing.T) {
	// A pipe that is text of a cell, a row with fewer cells, a row with
	// no pipes around it, and a last line with no line break.
	source := "| A | B |\n|:--|--:|\n| a \\| x | `b` |\n| only |\nc | d"
	testing.expect_value(t, edited(t, source, 0, .Column_Move_Right, 1, 0, 4, 2, {1, 1}), "| B | A |\n| ---: | --- |\n| `b` | a \\| x |\n|  | only |\n| d | c |")
	// In a quote and in an item of a list: the marks of each line stay.
	testing.expect_value(t, edited(t, "> | A | B |\n> |---|---|\n> | a | b |\n", 0, .Column_Right, 0, 1, 2, 3, {0, 2}), "> | A | B |  |\n> | --- | --- | --- |\n> | a | b |  |\n")
	testing.expect_value(t, edited(t, "> | A | B |\n> |---|---|\n> | a | b |\n", 0, .Row_Below, 1, 0, 3, 2, {2, 0}), "> | A | B |\n> |---|---|\n> | a | b |\n> |  |  |\n")
	testing.expect_value(t, edited(t, "- | A | B |\n  |---|---|\n  | a | b |\n", 0, .Column_Delete, 1, 0, 2, 1, {1, 0}), "- | B |\n  | --- |\n  | b |\n")
	testing.expect_value(t, edited(t, "- | A | B |\n  |---|---|\n  | a | b |\n", 0, .Row_Below, 0, 0, 3, 2, {1, 0}), "- | A | B |\n  |---|---|\n  |  |  |\n  | a | b |\n")
}

@(test)
test_an_edit_of_columns_keeps_the_mark_of_a_task :: proc(t: ^testing.T) {
	source := "- [x] | A | B |\n  |---|---|\n  | a | b |\n"
	testing.expect_value(t, edited(t, source, 0, .Column_Right, 0, 1, 2, 3, {0, 2}), "- [x] | A | B |  |\n  | --- | --- | --- |\n  | a | b |  |\n")
	// A header with no pipe at its start.
	testing.expect_value(t, edited(t, "- [ ] A | B\n  ---|---\n  a | b\n", 0, .Column_Delete, 0, 1, 2, 1, {0, 0}), "- [ ] | A |\n  | --- |\n  | a |\n")
	// A delete of the header: the next row is the header, after the mark.
	doc := parse(source)
	defer destroy(&doc)
	start, end, text, _, _, ok := table_op_edit(&doc, 0, .Row_Delete, 0, 0)
	defer delete(text)
	testing.expect(t, ok)
	testing.expect_value(t, strings.concatenate({source[:start], text, source[end:]}, context.temp_allocator), "- [x] | a | b |\n  |---|---|\n")
}
