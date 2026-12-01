package document

import "core:testing"

// What a copy in Edit Mode gives for the text between two addresses of a
// document of `source` (`copy_range`, the rules at the top of copy.odin).
@(private = "file")
copied :: proc(source: string, from, to: Address) -> string {
	doc := parse(source)
	defer destroy(&doc)
	start, end, ok := copy_range(&doc, from, to)
	if !ok {
		return ""
	}
	return string(doc.source[start:end])
}

@(private = "file")
expect_copy :: proc(t: ^testing.T, source: string, from, to: Address, want: string, loc := #caller_location) {
	got := copied(source, from, to)
	testing.expectf(t, got == want, "%q from %v to %v: %q, want %q", source, from, to, got, want, loc = loc)
}

@(test)
test_a_copy_has_the_marks_between_its_characters_and_not_around_them :: proc(t: ^testing.T) {
	// Block 1: "a bold c" with "bold" in bold.
	src := "Intro.\n\na **bold** c\n\nEnd.\n"
	// Part of the bold text: no mark.
	expect_copy(t, src, {block = 1, byte = 2}, {block = 1, byte = 4}, "bo")
	expect_copy(t, src, {block = 1, byte = 3}, {block = 1, byte = 6}, "old")
	// Text before it and a part of it: the mark between them.
	expect_copy(t, src, {block = 1, byte = 0}, {block = 1, byte = 4}, "a **bo")
	expect_copy(t, src, {block = 1, byte = 4}, {block = 1, byte = 8}, "ld** c")
	// All of the bold text: with its two marks.
	expect_copy(t, src, {block = 1, byte = 2}, {block = 1, byte = 6}, "**bold**")
	expect_copy(t, src, {block = 1, byte = 1}, {block = 1, byte = 6}, " **bold**")
	// Nested styles that are all selected, and a part of the outer one.
	nested := "Intro.\n\nx ***both*** and *it **in** it* y\n\nEnd.\n"
	expect_copy(t, nested, {block = 1, byte = 2}, {block = 1, byte = 6}, "***both***")
	// "it in it" starts at byte 11; "in" is bytes 14 to 16.
	expect_copy(t, nested, {block = 1, byte = 14}, {block = 1, byte = 16}, "**in**")
	expect_copy(t, nested, {block = 1, byte = 11}, {block = 1, byte = 19}, "*it **in** it*")
	expect_copy(t, nested, {block = 1, byte = 12}, {block = 1, byte = 16}, "t **in**")
}

@(test)
test_a_copy_of_all_of_the_text_of_an_element_has_its_source :: proc(t: ^testing.T) {
	// A link, with its address.
	expect_copy(t, "Intro.\n\nSee [docs](http://x.y) now.\n\nEnd.\n", {block = 1, byte = 4}, {block = 1, byte = 8}, "[docs](http://x.y)")
	expect_copy(t, "Intro.\n\nSee [docs](http://x.y) now.\n\nEnd.\n", {block = 1, byte = 5}, {block = 1, byte = 8}, "ocs")
	// Inline code, and struck text.
	expect_copy(t, "Intro.\n\nRun `make` now ~~old~~.\n\nEnd.\n", {block = 1, byte = 4}, {block = 1, byte = 8}, "`make`")
	expect_copy(t, "Intro.\n\nRun `make` now ~~old~~.\n\nEnd.\n", {block = 1, byte = 13}, {block = 1, byte = 16}, "~~old~~")
	// An image is one character: its source, all of it.
	image := "Intro.\n\nA ![alt](p.png) b\n\nEnd.\n"
	expect_copy(t, image, {block = 1, byte = 2}, {block = 1, byte = 2 + len(OBJECT)}, "![alt](p.png)")
	// A formula, with its marks.
	expect_copy(t, "Intro.\n\nx $a+b$ y\n\nEnd.\n", {block = 1, byte = 2}, {block = 1, byte = 2 + len(OBJECT)}, "$a+b$")
	// A reference to a footnote: its number on the page, its label in
	// the copy.
	note := "Intro.\n\nText[^a] here.\n\n[^a]: Note.\n\nEnd.\n"
	expect_copy(t, note, {block = 1, byte = 4}, {block = 1, byte = 5}, "[^a]")
	expect_copy(t, note, {block = 1, byte = 0}, {block = 1, byte = 5}, "Text[^a]")
}

@(test)
test_a_copy_of_all_of_the_text_of_a_block_has_its_lines :: proc(t: ^testing.T) {
	// A heading: all of it with its "#", a part of it without.
	heading := "Intro.\n\n## Title\n\nEnd.\n"
	expect_copy(t, heading, {block = 1}, {block = 1, byte = 5}, "## Title")
	expect_copy(t, heading, {block = 1}, {block = 1, byte = 3}, "Tit")
	expect_copy(t, heading, {block = 1, byte = 1}, {block = 1, byte = 5}, "itle")
	// A paragraph that starts and ends with bold text.
	expect_copy(t, "Intro.\n\n**Bold** start *end*\n\nEnd.\n", {block = 1}, {block = 1, byte = 14}, "**Bold** start *end*")
	// List items: the marks of the lines in the selection, and the one of
	// a first item that is all selected.
	list := "Intro.\n\n- one\n- two\n- three\n\nEnd.\n"
	expect_copy(t, list, {block = 1}, {block = 3, byte = 2}, "- one\n- two\n- th")
	expect_copy(t, list, {block = 1, byte = 1}, {block = 2, byte = 3}, "ne\n- two")
	expect_copy(t, list, {block = 2}, {block = 2, byte = 3}, "- two")
	expect_copy(t, list, {block = 2, byte = 1}, {block = 2, byte = 3}, "wo")
	// A task keeps its check box; a nested item its indent.
	expect_copy(t, "Intro.\n\n- [x] done\n- [ ] open\n\nEnd.\n", {block = 1}, {block = 2, byte = 4}, "- [x] done\n- [ ] open")
	expect_copy(t, "Intro.\n\n- a\n  - b\n\nEnd.\n", {block = 2}, {block = 2, byte = 1}, "  - b")
	// A quote: the mark of each line.
	quote := "Intro.\n\n> quoted\n> more\n\nEnd.\n"
	expect_copy(t, quote, {block = 1}, {block = 1, byte = 11}, "> quoted\n> more")
	expect_copy(t, quote, {block = 1, byte = 2}, {block = 1, byte = 9}, "oted\n> mo")
	// Code: all of it with its fences, a part without.
	code := "Intro.\n\n```js\nlet a\nlet b\n```\n\nEnd.\n"
	expect_copy(t, code, {block = 1}, {block = 1, byte = 12}, "```js\nlet a\nlet b\n```")
	expect_copy(t, code, {block = 1}, {block = 1, byte = 5}, "let a")
	expect_copy(t, code, {block = 0, byte = 2}, {block = 1, byte = 5}, "tro.\n\n```js\nlet a")
	// A heading with a line under it.
	expect_copy(t, "Intro.\n\nTitle\n=====\n\nEnd.\n", {block = 1}, {block = 1, byte = 5}, "Title\n=====")
	// The definition of a footnote, with its mark.
	expect_copy(t, "Intro.\n\nText[^a].\n\n[^a]: Note.\n\nEnd.\n", {block = 2}, {block = 2, byte = 5}, "[^a]: Note.")
}

@(test)
test_a_copy_of_a_table_is_the_source_between_its_cells :: proc(t: ^testing.T) {
	// Cells: 0 "a", 1 "b", 2 "1", 3 "2".
	table := "Intro.\n\n| a | b |\n| - | - |\n| 1 | 2 |\n\nEnd.\n"
	// Two cells of a row; cells of two rows, with the line between them.
	expect_copy(t, table, {block = 1}, {block = 1, cell = 1, byte = 1}, "a | b")
	expect_copy(t, table, {block = 1, cell = 1}, {block = 1, cell = 2, byte = 1}, "b |\n| - | - |\n| 1")
	// One cell.
	expect_copy(t, table, {block = 1, cell = 3}, {block = 1, cell = 3, byte = 1}, "2")
	// All of the cells: all of the table.
	expect_copy(t, table, {block = 1}, {block = 1, cell = 3, byte = 1}, "| a | b |\n| - | - |\n| 1 | 2 |")
	// An end at the start of a cell: the copy ends after the cell before.
	expect_copy(t, table, {block = 1}, {block = 1, cell = 2}, "a | b")
}

@(test)
test_a_copy_that_ends_at_the_edge_of_a_block_has_no_text_of_it :: proc(t: ^testing.T) {
	src := "Intro.\n\nOne\n\n- Two\n\nEnd.\n"
	// To the start of the next block: the line breaks before it, no mark.
	expect_copy(t, src, {block = 1}, {block = 2}, "One\n\n")
	// From the end of a block: its line break, then the next block.
	expect_copy(t, src, {block = 1, byte = 3}, {block = 2, byte = 2}, "\n\n- Tw")
	// Nothing selected: nothing.
	expect_copy(t, src, {block = 1, byte = 1}, {block = 1, byte = 1}, "")
}

@(test)
test_a_copy_of_all_of_the_text_is_all_of_the_source :: proc(t: ^testing.T) {
	// Front matter before the first text, a rule and a definition of a
	// link after the last one.
	src := "---\ntitle: x\n---\n# Head\n\nBody [l].\n\n***\n\n[l]: http://x.y\n"
	doc := parse(src)
	defer destroy(&doc)
	s := select_all(&doc)
	out: [dynamic]u8
	defer delete(out)
	selection_source(&doc, s, &out)
	testing.expect_value(t, string(out[:]), src)
	// From the start of the text but not to its end: no front matter.
	first, _, _ := text_ends(&doc)
	expect_copy(t, src, first, {block = 1, byte = 2}, "# Head\n\nBo")
	expect_copy(t, src, first, {block = 0, byte = 4}, "# Head")
	// A byte order mark is no text to copy.
	expect_copy(t, "\xEF\xBB\xBFOne\n\nTwo\n", {block = 0}, {block = 1, byte = 3}, "One\n\nTwo\n")
}

@(test)
test_a_copy_takes_no_mark_that_shows_and_is_not_selected :: proc(t: ^testing.T) {
	// The caret was in the bold text, and Shift selected from there: the
	// marks show as text, and the reader sees that they are not selected.
	doc := parse("Intro.\n\na **bold** c\n\nEnd.\n")
	defer destroy(&doc)
	places, _ := reveal_block(&doc, 1, 12)
	delete(places)
	testing.expect_value(t, string(block_at(&doc, 1).text.bytes), "a **bold** c")
	start, end, ok := copy_range(&doc, {block = 1, byte = 4}, {block = 1, byte = 8})
	testing.expect(t, ok)
	testing.expect_value(t, string(doc.source[start:end]), "bold")
	start, end, ok = copy_range(&doc, {block = 1, byte = 2}, {block = 1, byte = 10})
	testing.expect_value(t, string(doc.source[start:end]), "**bold**")
}
