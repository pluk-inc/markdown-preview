package document

import "core:strings"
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
	// A copy: the source goes with the document.
	return strings.clone(string(doc.source[start:end]))
}

@(private = "file")
expect_copy :: proc(t: ^testing.T, source: string, from, to: Address, want: string, loc := #caller_location) {
	got := copied(source, from, to)
	defer delete(got)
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
	// An address in "<" and ">", with them; a part of it, without.
	auto := "Intro.\n\nSee <http://x.y> here.\n\nEnd.\n"
	expect_copy(t, auto, {block = 1, byte = 4}, {block = 1, byte = 14}, "<http://x.y>")
	expect_copy(t, auto, {block = 1, byte = 5}, {block = 1, byte = 14}, "ttp://x.y")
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

// What a copy in Read mode gives for the text between two addresses of a
// document of `source` (`reader_copy`): the copy of the web reader.
@(private = "file")
expect_read_copy :: proc(t: ^testing.T, source: string, from, to: Address, want: string, loc := #caller_location) {
	doc := parse(source)
	defer destroy(&doc)
	out: [dynamic]u8
	defer delete(out)
	reader_copy(&doc, from, to, &out)
	testing.expectf(t, string(out[:]) == want, "%q from %v to %v: %q, want %q", source, from, to, string(out[:]), want, loc = loc)
}

@(test)
test_a_read_copy_in_one_block_is_its_text_or_all_of_its_lines :: proc(t: ^testing.T) {
	src := "Intro.\n\na **bold** c\n\n## Title\n\nEnd.\n"
	// Part of a block: the text of the page, with no mark, also for all
	// of the text of an element.
	expect_read_copy(t, src, {block = 1, byte = 2}, {block = 1, byte = 4}, "bo")
	expect_read_copy(t, src, {block = 1, byte = 2}, {block = 1, byte = 6}, "bold")
	expect_read_copy(t, src, {block = 2}, {block = 2, byte = 3}, "Tit")
	// All of the text of a block: its lines.
	expect_read_copy(t, src, {block = 1}, {block = 1, byte = 8}, "a **bold** c")
	expect_read_copy(t, src, {block = 2}, {block = 2, byte = 5}, "## Title")
	expect_read_copy(t, "Intro.\n\n```js\nlet a\n```\n\nEnd.\n", {block = 1}, {block = 1, byte = 5}, "```js\nlet a\n```")
	expect_read_copy(t, "Intro.\n\n```js\nlet a\n```\n\nEnd.\n", {block = 1}, {block = 1, byte = 3}, "let")
	// Cells of a table are one block: their text, or all of the table.
	table := "Intro.\n\n| a | b |\n| - | - |\n| 1 | 2 |\n\nEnd.\n"
	expect_read_copy(t, table, {block = 1, cell = 1}, {block = 1, cell = 2, byte = 1}, "b\n1")
	expect_read_copy(t, table, {block = 1}, {block = 1, cell = 3, byte = 1}, "| a | b |\n| - | - |\n| 1 | 2 |")
}

@(test)
test_a_read_copy_over_blocks_is_their_source :: proc(t: ^testing.T) {
	list := "Intro.\n\n- one\n- **two**\n- three\n\nEnd.\n"
	// All of the items: their lines with their marks.
	expect_read_copy(t, list, {block = 1}, {block = 3, byte = 5}, "- one\n- **two**\n- three")
	// A first or last item that is not all selected gives its text; the
	// items between them come as source.
	expect_read_copy(t, list, {block = 1, byte = 1}, {block = 3, byte = 5}, "ne\n- **two**\n- three")
	expect_read_copy(t, list, {block = 1}, {block = 3, byte = 2}, "- one\n- **two**\nth")
	expect_read_copy(t, list, {block = 1, byte = 1}, {block = 3, byte = 2}, "ne\n- **two**\nth")
	// Two paragraphs: the empty line between them.
	paragraphs := "Intro.\n\nSee [docs](http://x.y).\n\nAnd *more* here.\n\nEnd.\n"
	expect_read_copy(t, paragraphs, {block = 1}, {block = 2, byte = 14}, "See [docs](http://x.y).\n\nAnd *more* here.")
	expect_read_copy(t, paragraphs, {block = 1, byte = 4}, {block = 2, byte = 8}, "docs.\n\nAnd more")
	// A quote and code: all of their lines.
	expect_read_copy(t, "Intro.\n\n> quoted\n> more\n\n```\nx\n```\n\nEnd.\n", {block = 1}, {block = 2, byte = 1}, "> quoted\n> more\n\n```\nx\n```")
	// A rule between two blocks is in the source between them.
	expect_read_copy(t, "Intro.\n\nOne\n\n***\n\nTwo\n\nEnd.\n", {block = 1}, {block = 3, byte = 3}, "One\n\n***\n\nTwo")
}

@(test)
test_a_read_copy_end_with_nothing_of_its_block_is_in_the_next_block :: proc(t: ^testing.T) {
	src := "Intro.\n\nOne\n\n- Two\n\nEnd.\n"
	// To the start of the next block: the block before it, all of it.
	expect_read_copy(t, src, {block = 1}, {block = 2}, "One")
	// From the end of a block: the next block.
	expect_read_copy(t, src, {block = 1, byte = 3}, {block = 2, byte = 3}, "- Two")
	expect_read_copy(t, src, {block = 1, byte = 3}, {block = 2, byte = 2}, "Tw")
	// Only line breaks: nothing.
	expect_read_copy(t, src, {block = 1, byte = 3}, {block = 2}, "")
	expect_read_copy(t, src, {block = 1, byte = 1}, {block = 1, byte = 1}, "")
}

@(test)
test_a_read_copy_to_an_end_of_the_text_goes_to_that_end_of_the_source :: proc(t: ^testing.T) {
	// A rule before the first text, a definition of a link after the last.
	src := "***\n\n# Head\n\nBody [l].\n\n[l]: http://x.y\n"
	expect_read_copy(t, src, {block = 1}, {block = 2, byte = 2}, "***\n\n# Head\n\nBo")
	expect_read_copy(t, src, {block = 1, byte = 1}, {block = 2, byte = 7}, "ead\n\nBody [l].\n\n[l]: http://x.y\n")
	expect_read_copy(t, src, {block = 1}, {block = 2, byte = 7}, src)
	expect_read_copy(t, "One\n", {block = 0}, {block = 0, byte = 3}, "One\n")
	// Front matter: only with all of the text, as the panel has no
	// selection.
	front := "---\ntitle: x\n---\n# Head\n\nBody.\n"
	expect_read_copy(t, front, {block = 0}, {block = 1, byte = 2}, "# Head\n\nBo")
	expect_read_copy(t, front, {block = 0}, {block = 0, byte = 4}, "# Head")
	doc := parse(front)
	defer destroy(&doc)
	out: [dynamic]u8
	defer delete(out)
	selection_reader_copy(&doc, select_all(&doc), &out)
	testing.expect_value(t, string(out[:]), front)
	// A byte order mark is no text to copy.
	expect_read_copy(t, "\xEF\xBB\xBFOne\n\nTwo\n", {block = 0}, {block = 1, byte = 3}, "One\n\nTwo\n")
}

@(test)
test_a_copy_of_an_address_has_its_brackets_with_the_caret_in_it :: proc(t: ^testing.T) {
	// The caret is in an address in bold text: the marks of the bold text
	// show, the "<" and ">" of the address do not, and a copy of all of
	// the address has them.
	doc := parse("Intro.\n\nSee **<http://x.y>** here.\n\nEnd.\n")
	defer destroy(&doc)
	places, _ := reveal_block(&doc, 1, 18)
	delete(places)
	testing.expect(t, doc.reveal != nil)
	testing.expect_value(t, string(block_at(&doc, 1).text.bytes), "See **http://x.y** here.")
	start, end, ok := copy_range(&doc, {block = 1, byte = 6}, {block = 1, byte = 16})
	testing.expect(t, ok)
	testing.expect_value(t, string(doc.source[start:end]), "<http://x.y>")
}
