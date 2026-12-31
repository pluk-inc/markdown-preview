package document

import "core:fmt"
import "core:testing"

// The source after a format command for a range of the first block,
// with "[" and "]" at the ends of the range after it ("|" for a caret),
// or "refused".
@(private = "file")
formatted :: proc(source: string, format: Format, from, to: int, empty := true) -> string {
	context.allocator = context.temp_allocator
	doc := parse(source)
	pairs: [dynamic]Pair
	block := block_at_offset(&doc, from)
	places := block_map(&doc, block, &pairs)
	word: [2]int
	if a, b, has := word_source(&doc, places[:], address_for(&doc, places[:], block, from)); has {
		word = {a, b}
	}
	edit, a, b, ok := format_edit(doc.source, pairs[:], format, from, to, word, empty)
	if !ok {
		return "refused"
	}
	return marked(string(edited(doc.source, edit)), a, b)
}

@(test)
test_a_format_command_sets_a_style_and_takes_it_away :: proc(t: ^testing.T) {
	Case :: struct {
		source:   string,
		format:   Format,
		from, to: int,
		after:    string,
	}
	cases := []Case {
		// Text that is selected gets the two marks, and stays selected.
		{"a bc d\n", .Bold, 2, 4, "a **[bc]** d\n"},
		{"a bc d\n", .Italic, 2, 4, "a *[bc]* d\n"},
		{"a bc d\n", .Strike, 2, 4, "a ~~[bc]~~ d\n"},
		{"a bc d\n", .Code, 2, 4, "a `[bc]` d\n"},
		// No space at the inner side of a mark.
		{"a bc d\n", .Bold, 1, 5, "a **[bc]** d\n"},
		{"a   d\n", .Bold, 1, 4, "refused"},
		// Text with the style: the marks go, with the marks selected or not.
		{"a **bc** d\n", .Bold, 4, 6, "a [bc] d\n"},
		{"a **bc** d\n", .Bold, 2, 8, "a [bc] d\n"},
		{"a **bc** d\n", .Bold, 5, 5, "a b|c d\n"},
		{"a **bc** d\n", .Bold, 4, 4, "a |bc d\n"},
		{"a ~~bc~~ d\n", .Strike, 5, 5, "a b|c d\n"},
		{"a `bc` d\n", .Code, 4, 4, "a b|c d\n"},
		{"a `` b`c `` d\n", .Code, 6, 6, "a b|`c d\n"},
		// A style in another one, and two styles with one mark.
		{"a **bc** d\n", .Italic, 4, 6, "a ***[bc]*** d\n"},
		{"a ***bc*** d\n", .Bold, 6, 6, "a *b|c* d\n"},
		{"a ***bc*** d\n", .Italic, 6, 6, "a **b|c** d\n"},
		{"a [bc](u) d\n", .Bold, 3, 5, "a [**[bc]**](u) d\n"},
		{"a [bc](u) d\n", .Bold, 2, 9, "a **[[bc](u)]** d\n"},
		// A caret in a word: the word, with the caret at its character.
		{"a bcd e\n", .Bold, 3, 3, "a **b|cd** e\n"},
		{"a bcd e\n", .Bold, 2, 2, "a **|bcd** e\n"},
		{"a bcd e\n", .Bold, 5, 5, "a **bcd|** e\n"},
		// A caret in no word: the two marks with nothing in them.
		{"a  e\n", .Bold, 2, 2, "a **|** e\n"},
		{"a  e\n", .Code, 2, 2, "a `|` e\n"},
		// One text of a style has one pair of marks.
		{"a **b** c d\n", .Bold, 0, 9, "**[a b c]** d\n"},
		{"a **bc** d e\n", .Bold, 5, 10, "a **b[c d]** e\n"},
		{"a b **cd** e\n", .Bold, 2, 7, "a **[b c]d** e\n"},
		// Code: more backticks than the text has, and a space beside one.
		{"a b`c d\n", .Code, 2, 5, "a ``[b`c]`` d\n"},
		{"a `b d\n", .Code, 2, 4, "a `` [`b] `` d\n"},
		// A part of an element of another style, a mark, code.
		{"a [bc](u) d\n", .Bold, 0, 4, "refused"},
		{"a [bc](u) d\n", .Bold, 7, 7, "refused"},
		{"a `bc` d\n", .Bold, 3, 5, "refused"},
		{"a `bc` d\n", .Bold, 4, 4, "refused"},
		{"a `bc` d\n", .Bold, 2, 6, "a **[`bc`]** d\n"},
		// The marks of the pair that the range goes on from.
		{"__ab__ c d\n", .Bold, 3, 8, "**a[b c]** d\n"},
		// A pair in a pair goes; from a pair to a pair, one kind of mark.
		{"**a __b__ c** d\n", .Bold, 6, 15, "**a [b c d]**\n"},
		{"__ab__ c **de**f\n", .Bold, 3, 12, "**a[b c d]e**f\n"},
		{"x **a __b__ c** y\n", .Bold, 4, 13, "x [a b c] y\n"},
		{"a _bc_ d\n", .Italic, 0, 4, "*[a b]c* d\n"},
		{"a `bc` d e\n", .Code, 4, 8, "refused"},
		// Each pair of the style that the text is in.
		{"**a __b__ c**\n", .Bold, 7, 7, "a b| c\n"},
		// The word as the page shows it: an entity, a letter with a mark.
		{"a caf&eacute; b\n", .Bold, 3, 3, "a **c|af&eacute;** b\n"},
		{"a cafe\u0301 b\n", .Bold, 3, 3, "a **c|afe\u0301** b\n"},
		{"a cafe\u0301 b\n", .Bold, 8, 8, "a **cafe\u0301|** b\n"},
		// The mark of a line is no text of it.
		{"# ab\n", .Bold, 2, 4, "# **[ab]**\n"},
	}
	for c in cases {
		got := formatted(c.source, c.format, c.from, c.to)
		testing.expectf(t, got == c.after, "%q %v %d..%d: got %q, want %q", c.source, c.format, c.from, c.to, got, c.after)
	}
	// With no text before the caret on its line, the two marks alone can
	// be a rule or a fence: the caller says so.
	testing.expect_value(t, formatted("a  e\n", .Bold, 2, 2, false), "refused")
	testing.expect_value(t, formatted("a bcd e\n", .Bold, 3, 3, false), "a **b|cd** e\n")
}

@(test)
test_the_styles_at_a_caret :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	doc := parse("a ***bc*** ~~d~~ `e` f\n")
	pairs: [dynamic]Pair
	block_map(&doc, 0, &pairs)
	testing.expect_value(t, formats_at(pairs[:], 6, 6), Formats{.Bold, .Italic})
	testing.expect_value(t, formats_at(pairs[:], 5, 7), Formats{.Bold, .Italic})
	testing.expect_value(t, formats_at(pairs[:], 13, 13), Formats{.Strike})
	testing.expect_value(t, formats_at(pairs[:], 18, 18), Formats{.Code})
	testing.expect_value(t, formats_at(pairs[:], 21, 21), Formats{})
	testing.expect_value(t, formats_at(pairs[:], 0, 21), Formats{})
	// Before the first mark: text that is typed there has no style.
	testing.expect_value(t, formats_at(pairs[:], 2, 2), Formats{})
}

@(test)
test_a_style_edit_whose_marks_would_be_text_is_no_edit :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	kept :: proc(source: string, from, to: int) -> bool {
		doc := parse(source)
		pairs: [dynamic]Pair
		block_map(&doc, 0, &pairs)
		edit, _, _, ok := format_edit(doc.source, pairs[:], .Bold, from, to, {}, false)
		return ok && edit_keeps_blocks(&doc, 0, 0, edit, depths = false)
	}
	testing.expect(t, kept("a bc d\n", 2, 4))
	testing.expect(t, kept("__ab__ c **de**f\n", 3, 12))
	// The new mark is next to two stars that are text.
	testing.expect(t, !kept("a**__bc__ d\n", 6, 11))
}

// The source after a heading command for a caret in a block.
@(private = "file")
headed :: proc(source: string, level: int, from: int, to := -1) -> string {
	context.allocator = context.temp_allocator
	to := to < 0 ? from : to
	doc := parse(source)
	block := block_at_offset(&doc, from)
	lines := block_lines(&doc, block)
	edit, a, _, ok := heading_edit(&doc, block, lines[:], level, from, to)
	if !ok {
		return "refused"
	}
	out := string(edited(doc.source, edit))
	return fmt.tprintf("%s|%s", out[:a], out[a:])
}

@(test)
test_a_heading_command_changes_the_level_of_a_block :: proc(t: ^testing.T) {
	Case :: struct {
		source: string,
		level:  int,
		from:   int,
		after:  string,
	}
	cases := []Case {
		// A paragraph, with the caret at its character.
		{"abc\n", 2, 1, "## a|bc\n"},
		{"abc\n", 1, 0, "# |abc\n"},
		{"abc\n", 0, 1, "refused"},
		{"- [ ] abc\n", 2, 7, "refused"},
		// Another level, and body text.
		{"## abc\n", 3, 4, "### a|bc\n"},
		{"### abc\n", 1, 5, "# a|bc\n"},
		{"## abc\n", 0, 4, "a|bc\n"},
		{"## abc\n", 2, 4, "refused"},
		{"## abc ##\n", 0, 4, "a|bc\n"},
		// No edit that changes what the lines say, or takes a line out
		// of its quote.
		{"abc ###\n", 1, 1, "refused"},
		{"**ab\ncd**\n", 1, 3, "refused"},
		{"# # abc\n", 0, 5, "refused"},
		{"> ab\ncd\n", 1, 3, "refused"},
		{"- a\n  - b\n\n    cd\n", 2, 16, "- a\n  - b\n\n    ## c|d\n"},
		{"Title\n===", 2, 1, "## T|itle"},
		// And none that changes the block before or the block after.
		{"# Title\n---\n", 0, 3, "refused"},
		{"> ab\n# cd\n", 0, 8, "refused"},
		{"> ab\n\n# cd\n", 0, 9, "> ab\n\nc|d\n"},
		{"ab\n# cd\n", 0, 6, "refused"},
		// A line that would be code, and a link by a definition that
		// the edit cuts.
		{"alpha\n    beta\n", 1, 2, "refused"},
		{"[ab\ncd][id]\n\nMiddle\n\nLast\n\n[id]: /target\n", 1, 2, "refused"},
		{"[ab][id] cd\n\nMiddle\n\nLast\n\n[id]: /target\n", 1, 2, "# [a|b][id] cd\n\nMiddle\n\nLast\n\n[id]: /target\n"},
		{"## abc ##\n", 1, 4, "# a|bc ##\n"},
		{"#\tabc\n", 2, 3, "##\ta|bc\n"},
		// In a quote and in a list item: after their marks.
		{"> abc\n", 1, 3, "> # a|bc\n"},
		{"> # abc\n", 0, 5, "> a|bc\n"},
		{"- abc\n", 2, 3, "- ## a|bc\n"},
		{"- ## abc\n", 3, 6, "- ### a|bc\n"},
		// A heading with a line under it.
		{"abc\n===\n", 0, 1, "a|bc\n"},
		{"abc\n---\n", 3, 1, "### a|bc\n"},
		{"abc\n===\n\nx\n", 2, 1, "## a|bc\n\nx\n"},
		// The line of the caret in a paragraph of some lines.
		{"ab\ncd\nef\n", 1, 4, "ab\n# c|d\nef\n"},
		{"> ab\n> cd\n", 1, 8, "> ab\n> # c|d\n"},
		// A later line that would leave its quote or its list item.
		{"> ab\ncd\n", 1, 6, "refused"},
		{"- ab\n  cd\n", 1, 8, "refused"},
		{"- ab\ncd\n", 1, 6, "refused"},
		{"- ab\n  cd\n", 1, 3, "- # a|b\n  cd\n"},
		// Other blocks.
		{"```\nabc\n```\n", 1, 5, "refused"},
	}
	for c in cases {
		got := headed(c.source, c.level, c.from)
		testing.expectf(t, got == c.after, "%q level %d at %d: got %q, want %q", c.source, c.level, c.from, got, c.after)
	}
	// Each line that a selection has a part of.
	testing.expect_value(t, headed("ab\ncd\nef\n", 2, 1, 4), "## a|b\n## cd\nef\n")
	// Not the line that the selection ends at the start of.
	testing.expect_value(t, headed("ab\ncd\nef\n", 2, 1, 3), "## a|b\ncd\nef\n")
}

// A source with its caret ("|"), or with its selection in "[" and "]".
@(private = "file")
marked :: proc(out: string, a, b: int) -> string {
	if a == b {
		return fmt.tprintf("%s|%s", out[:a], out[a:])
	}
	return fmt.tprintf("%s[%s]%s", out[:a], out[a:b], out[b:])
}

// The source after a list command for the blocks of a range.
@(private = "file")
listed :: proc(source: string, style: List_Style, from: int, to := -1) -> string {
	context.allocator = context.temp_allocator
	to := to < 0 ? from : to
	doc := parse(source)
	edit, a, b, ok := list_edit(&doc, block_at_offset(&doc, from), block_at_offset(&doc, to), style, from, to)
	if !ok {
		return "refused"
	}
	return marked(string(edited(doc.source, edit)), a, b)
}

@(test)
test_a_list_command_changes_the_marks_of_blocks :: proc(t: ^testing.T) {
	Case :: struct {
		source: string,
		style:  List_Style,
		from:   int,
		to:     int,
		after:  string,
	}
	cases := []Case {
		// A paragraph: the mark before its text.
		{"abc\n", .Bullet, 1, -1, "- a|bc\n"},
		{"abc\n", .Ordered, 0, -1, "1. |abc\n"},
		{"abc\n", .Task, 3, -1, "- [ ] abc|\n"},
		{"abc\n", .None, 1, -1, "refused"},
		{"abc\ndef\n", .Bullet, 5, -1, "- abc\nd|ef\n"},
		// An item: the other mark, or none.
		{"- abc\n", .Bullet, 3, -1, "refused"},
		{"- abc\n", .None, 3, -1, "a|bc\n"},
		{"* abc\n", .Ordered, 3, -1, "1. a|bc\n"},
		{"1. abc\n", .Bullet, 4, -1, "- a|bc\n"},
		{"12) abc\n", .Task, 5, -1, "- [ ] a|bc\n"},
		{"- [x] abc\n", .Bullet, 7, -1, "- a|bc\n"},
		{"- [ ] abc\n", .None, 7, -1, "a|bc\n"},
		{"1. [ ] abc\n", .Ordered, 8, -1, "1. a|bc\n"},
		// The marks before the item stay.
		{"> - abc\n", .Ordered, 5, -1, "> 1. a|bc\n"},
		{"> abc\n", .Bullet, 3, -1, "> - a|bc\n"},
		// The text of an item in an item would be a line of the text
		// before it.
		{"- a\n  - bc\n", .None, 9, -1, "refused"},
		{"- a\n\n  bc\n", .Bullet, 8, -1, "- a\n\n  - b|c\n"},
		// A heading: the mark before its "#"s.
		{"## abc\n", .Bullet, 4, -1, "- ## a|bc\n"},
		{"- ## abc\n", .None, 6, -1, "## a|bc\n"},
		// Some blocks, and the numbers of a numbered list.
		{"ab\n\ncd\n\nef\n", .Ordered, 1, 9, "1. a[b\n\n2. cd\n\n3. e]f\n"},
		{"- ab\n- cd\n", .Task, 2, 8, "- [ ] [ab\n- [ ] c]d\n"},
		{"3. ab\n\ncd\n", .Ordered, 4, 8, "3. a[b\n\n4. c]d\n"},
		{"ab\n\n```\nx\n```\n\ncd\n", .Bullet, 0, 16, "- [ab\n\n```\nx\n```\n\n- c]d\n"},
		{"- ab\n\ncd\n", .Bullet, 2, 7, "- [ab\n\n- c]d\n"},
		// The later blocks of an item stay under its text, and a quote
		// in the item stays.
		{"- ab\n\n  cd\n", .Ordered, 2, -1, "1. |ab\n\n   cd\n"},
		{"1. ab\n\n   cd\n   - ef\n", .Bullet, 3, -1, "- |ab\n\n  cd\n  - ef\n"},
		{"- ab\n\n  cd\n", .None, 2, -1, "|ab\n\ncd\n"},
		{"- > abc\n", .Ordered, 4, -1, "1. > |abc\n"},
		{"> - ab\n>\n>   cd\n", .Ordered, 4, -1, "refused"},
		{"[ ] ab\n", .Bullet, 4, -1, "refused"},
		// A code block only: no block changes.
		{"```\nx\n```\n", .Bullet, 4, -1, "refused"},
	}
	for c in cases {
		testing.expect_value(t, listed(c.source, c.style, c.from, c.to), c.after)
	}
}

// The source after a quote command for the blocks of a range.
@(private = "file")
quoted :: proc(source: string, on: bool, from: int, to := -1) -> string {
	context.allocator = context.temp_allocator
	to := to < 0 ? from : to
	doc := parse(source)
	edit, a, b, ok := quote_edit(&doc, block_at_offset(&doc, from), block_at_offset(&doc, to), on, from, to)
	if !ok {
		return "refused"
	}
	return marked(string(edited(doc.source, edit)), a, b)
}

@(test)
test_a_list_command_moves_no_line_with_a_tab_in_its_indent :: proc(t: ^testing.T) {
	// The later block of the item is code with a tab in its indent.
	testing.expect_value(t, listed("- a\n\n\t   x\n", .Ordered, 2), "refused")
	testing.expect_value(t, listed("- a\n\n  b\n", .Ordered, 2), "1. |a\n\n   b\n")
	// A tab after the mark: the lines under the item are not moved.
	testing.expect_value(t, listed("-\ta\n\n        x\n", .Ordered, 2), "refused")
	// Body text of an item with an indent before its mark: code under
	// it loses that indent too.
	testing.expect_value(t, listed("   - a\n\n         x\n", .None, 5), "   |a\n\n    x\n")
	// The box of a task is no part of the indent of its item: code
	// under it keeps its indent.
	testing.expect_value(t, listed("- [ ] a\n\n      x\n", .Bullet, 6), "- |a\n\n      x\n")
	testing.expect_value(t, listed("- a\n\n      x\n", .Task, 2), "- [ ] |a\n\n      x\n")
}

@(test)
test_a_quote_command_puts_blocks_in_a_quote_and_takes_them_out :: proc(t: ^testing.T) {
	Case :: struct {
		source: string,
		on:     bool,
		from:   int,
		to:     int,
		after:  string,
	}
	cases := []Case {
		{"abc\n", true, 1, -1, "> a|bc\n"},
		{"abc\ndef\n", true, 5, -1, "> abc\n> d|ef\n"},
		{"abc", true, 3, -1, "> abc|"},
		{"> abc\n", false, 3, -1, "a|bc\n"},
		{">abc\n> def\n", false, 2, -1, "a|bc\ndef\n"},
		{"> abc\ndef\n", false, 3, -1, "a|bc\ndef\n"},
		{"> > abc\n", false, 5, -1, "> a|bc\n"},
		// The spaces before the ">" go with it: the code stays code.
		{"   >     x\n", false, 9, -1, "    |x\n"},
		{"abc\n", false, 1, -1, "refused"},
		// Some blocks are one quote: the empty lines between them too.
		{"ab\n\ncd\n", true, 1, 5, "> a[b\n>\n> c]d\n"},
		{"> ab\n>\n> cd\n", false, 3, 10, "a[b\n\nc]d\n"},
		{"ab\r\n\r\ncd\r\n", true, 1, 7, "> a[b\r\n>\r\n> c]d\r\n"},
		// A code block and a list: each of their lines.
		{"```\nx\n```\n", true, 4, -1, "> ```\n> |x\n> ```\n"},
		{"> ```\n> x\n> ```\n", false, 8, -1, "```\n|x\n```\n"},
		{"ab\n\n- cd\n\nef\n", true, 0, 11, "> [ab\n>\n> - cd\n>\n> e]f\n"},
		// In a list item: a paragraph of one line, before its text.
		{"- abc\n", true, 3, -1, "- > a|bc\n"},
		{"- > abc\n", false, 5, -1, "- a|bc\n"},
		{"- [ ] abc\n", true, 7, -1, "refused"},
		{"- abc\ndef\n", true, 3, -1, "refused"},
		{"- ab\n- cd\n", true, 2, 8, "> - [ab\n> - c]d\n"},
		{"- ab\n\n  cd\n\nef\n", true, 8, 13, "refused"},
		{"- ab\n  - cd\n  - ef\n", true, 9, 16, "refused"},
		{"- > ab\n  >\n  > cd\n", false, 4, 16, "- [ab\n  \n  c]d\n"},
		{"ab\ncd\n\nef\n", true, 8, -1, "ab\ncd\n\n> e|f\n"},
		// A list in a quote: out of the quote with the list.
		{"> - abc\n", false, 5, -1, "- a|bc\n"},
	}
	for c in cases {
		testing.expect_value(t, quoted(c.source, c.on, c.from, c.to), c.after)
	}
}

// The source after a link command for a range of the first block.
@(private = "file")
linked :: proc(source, label, target: string, from, to: int) -> string {
	context.allocator = context.temp_allocator
	doc := parse(source)
	pairs: [dynamic]Pair
	block_map(&doc, 0, &pairs)
	edit, after, ok := link_edit(doc.source, pairs[:], label, target, from, to, block_at(&doc, 0).kind == .Table)
	if !ok {
		return "refused"
	}
	return marked(string(edited(doc.source, edit)), after, after)
}

@(test)
test_a_link_command_puts_a_link_in_the_place_of_a_range :: proc(t: ^testing.T) {
	Case :: struct {
		source, label, target: string,
		from, to:              int,
		after:                 string,
	}
	cases := []Case {
		{"a bc d\n", "bc", "https://x.y", 2, 4, "a [bc](https://x.y)| d\n"},
		{"a d\n", "", "https://x.y", 2, 2, "a [https://x.y](https://x.y)|d\n"},
		// What would end the text or the target is escaped.
		{"a\n", "b[c]\\", " x y(z) ", 1, 1, "a[b\\[c\\]\\\\](x%20y%28z%29)|\n"},
		{"a\n", "b\nc", "x", 1, 1, "a[b c](x)|\n"},
		{"a\n", "b", "", 1, 1, "refused"},
		{"a\n", "b", "x\ny", 1, 1, "refused"},
		// All of a link gets another text and target; a part of one, and
		// a place in one, get no link.
		{"a [bc](u) d\n", "ef", "v", 2, 9, "a [ef](v)| d\n"},
		{"a [bc](u) d\n", "c", "v", 4, 5, "refused"},
		{"a [bc](u) d\n", "x", "v", 0, 4, "refused"},
		// Text with a style in it, and text in a style.
		{"a **bc** d\n", "bc", "v", 2, 8, "a [bc](v)| d\n"},
		{"a **bc** d\n", "b", "v", 4, 5, "a **[b](v)|c** d\n"},
		{"a **bc** d\n", "x", "v", 0, 5, "refused"},
		{"a `bc` d\n", "b", "v", 3, 4, "refused"},
		{"# abc\n", "x", "v", 1, 1, "refused"},
		// An address in "<" and ">", and a "!" before the link.
		{"a <https://x.y> d\n", "ef", "v", 2, 15, "a [ef](v)| d\n"},
		{"a <https://x.y> d\n", "ef", "v", 5, 8, "refused"},
		{"Look !here\n", "here", "v", 6, 10, "Look \\![here](v)|\n"},
		{"Look \\!here\n", "here", "v", 7, 11, "Look \\![here](v)|\n"},
		// A backslash before the link is text still.
		{"path\\name\n", "name", "v", 5, 9, "path\\\\[name](v)|\n"},
		// In a cell of a table.
		{"| a |\n| - |\n| b |\n", "x|y", "u|v", 2, 3, "| [x\\|y](u%7Cv)| |\n| - |\n| b |\n"},
	}
	for c in cases {
		testing.expect_value(t, linked(c.source, c.label, c.target, c.from, c.to), c.after)
	}
	context.allocator = context.temp_allocator
	pairs: [dynamic]Pair
	doc := parse("a [bc](u) d\n")
	block_map(&doc, 0, &pairs)
	link, has := link_around(doc.source, pairs[:], 4, 4)
	testing.expect(t, has && link.open == 2 && link.close_end == 9)
	_, has = link_around(doc.source, pairs[:], 1, 4)
	testing.expect(t, !has)
	// The text of a link for the popover gives the same source again.
	label, again: [dynamic]u8
	link_label(transmute([]u8)string("a\\[b\\] \\\\ c"), false, &label)
	testing.expect_value(t, string(label[:]), "a\\[b\\] \\\\ c")
	link_source(string(label[:]), "u", false, &again)
	testing.expect_value(t, string(again[:]), "[a\\[b\\] \\\\ c](u)")
	clear(&label)
	link_label(transmute([]u8)string("x\\|y"), true, &label)
	testing.expect_value(t, string(label[:]), "x|y")
	// A text over two lines of a quote has no ">" of the second line.
	clear(&pairs)
	clear(&label)
	doc = parse("> [ab\n> cd](old)\n")
	block_map(&doc, 0, &pairs)
	link, has = link_around(doc.source, pairs[:], 4, 4)
	_, _, text_from, text_to := link_bounds(doc.source, link)
	link_text(&doc, 0, text_from, text_to, true, &label)
	testing.expect_value(t, string(label[:]), "ab cd")
	clear(&label)
	doc = parse("> ab\n> cd\n")
	link_text(&doc, 0, 2, 9, false, &label)
	testing.expect_value(t, string(label[:]), "ab cd")
	// Code in the text of a link is as it is, to the popover and back.
	clear(&label)
	clear(&again)
	link_label(transmute([]u8)string("`[x]` \\[y\\]"), false, &label)
	testing.expect_value(t, string(label[:]), "`[x]` \\[y\\]")
	link_source(string(label[:]), "u", false, &again)
	testing.expect_value(t, string(again[:]), "[`[x]` \\[y\\]](u)")
	// A backslash before a mark is in the text as it is; a "`" with
	// no end is text.
	clear(&label)
	clear(&again)
	link_label(transmute([]u8)string("a\\*b"), false, &label)
	testing.expect_value(t, string(label[:]), "a\\*b")
	link_source(string(label[:]), "u", false, &again)
	testing.expect_value(t, string(again[:]), "[a\\*b](u)")
	clear(&again)
	link_source("a`b", "u", false, &again)
	testing.expect_value(t, string(again[:]), "[a\\`b](u)")
	// An image in the text is as it is, and a link in it is its text.
	clear(&again)
	link_source("![build](badge.svg) ok", "u", false, &again)
	testing.expect_value(t, string(again[:]), "[![build](badge.svg) ok](u)")
	clear(&again)
	link_source("a [bc](u) d [e", "v", false, &again)
	testing.expect_value(t, string(again[:]), "[a bc d \\[e](v)")
	// Brackets and parentheses that are no link are text.
	clear(&again)
	link_source("a [b](not a URL) c", "v", false, &again)
	testing.expect_value(t, string(again[:]), "[a \\[b\\](not a URL) c](v)")
	// An image with a title is an image.
	clear(&again)
	link_source("![badge](badge.svg \"Build\")", "u", false, &again)
	testing.expect_value(t, string(again[:]), "[![badge](badge.svg \"Build\")](u)")
	// An image in a cell of a table keeps the backslash of its "|".
	clear(&label)
	clear(&again)
	link_label(transmute([]u8)string("![a\\|b](i.svg)"), true, &label)
	link_source(string(label[:]), "u", true, &again)
	testing.expect_value(t, string(again[:]), "[![a\\|b](i.svg)](u)")
	// Code over a line break in the text is code, with its backslash.
	clear(&label)
	doc = parse("[x `ab\\\ncd`](old)\n")
	link_text(&doc, 0, 1, 11, true, &label)
	testing.expect_value(t, string(label[:]), "x `ab\\ cd`")
	// The backslash of a line break in the text is no text.
	clear(&label)
	doc = parse("[ab\\\ncd](old)\n")
	link_text(&doc, 0, 1, 7, true, &label)
	testing.expect_value(t, string(label[:]), "ab cd")
	// A caret at an end of a link is beside it.
	clear(&pairs)
	doc = parse("a [bc](u) d\n")
	block_map(&doc, 0, &pairs)
	_, has = link_around(doc.source, pairs[:], 2, 2)
	testing.expect(t, !has)
	_, has = link_around(doc.source, pairs[:], 9, 9)
	testing.expect(t, !has)
	_, has = link_around(doc.source, pairs[:], 2, 9)
	testing.expect(t, has)
	// The "&" of an entity in an address; not the one of a query.
	clear(&again)
	link_source("a", "x?q=&amp;&b=1", false, &again)
	testing.expect_value(t, string(again[:]), "[a](x?q=\\&amp;&b=1)")
	// An address in "<" and ">": all of it, and the address as its text.
	clear(&pairs)
	doc = parse("a <https://x.y> d\n")
	block_map(&doc, 0, &pairs)
	link, has = link_around(doc.source, pairs[:], 6, 6)
	a, b, c, d := link_bounds(doc.source, link)
	testing.expect(t, has && a == 2 && b == 15 && c == 3 && d == 14)
}

// The source after a code command for the blocks of a range.
@(private = "file")
coded :: proc(source, language: string, from: int, to := -1) -> string {
	context.allocator = context.temp_allocator
	to := to < 0 ? from : to
	doc := parse(source)
	edit, a, b, ok := code_edit(&doc, block_at_offset(&doc, from), block_at_offset(&doc, to), language, from, to)
	if !ok {
		return "refused"
	}
	return marked(string(edited(doc.source, edit)), a, b)
}

@(test)
test_a_code_command_puts_blocks_in_a_fence :: proc(t: ^testing.T) {
	Case :: struct {
		source:   string,
		language: string,
		from:     int,
		to:       int,
		after:    string,
	}
	cases := []Case {
		{"abc\n", "", 1, -1, "```\na|bc\n```\n"},
		{"abc\n", "swift", 0, -1, "```swift\n|abc\n```\n"},
		{"abc", "c", 3, -1, "```c\nabc|\n```"},
		{"ab\r\ncd\r\n", "", 1, 5, "```\r\na[b\r\nc]d\r\n```\r\n"},
		// The marks of the lines are code too.
		{"# ab\n\n**cd**\n", "", 2, 9, "```\n# [ab\n\n**c]d**\n```\n"},
		{"ab\n==\n\ncd\n", "", 1, -1, "```\na|b\n==\n```\n\ncd\n"},
		// A fence that is longer than each run in the text.
		{"a ``` b\n", "", 0, -1, "````\n|a ``` b\n````\n"},
		// Between other blocks, with no empty line.
		{"# a\nbc\n# d\n", "", 5, -1, "# a\n```\nb|c\n```\n# d\n"},
		// Code by its indent loses the indent.
		{"ab\n\n    cd\n      ef\n", "", 9, -1, "ab\n\n```\nc|d\n  ef\n```\n"},
		// Code in a fence in the selection keeps its indent.
		{"ab\n\n```\n    cd\n```\n", "", 0, 12, "````\n[ab\n\n```\n    ]cd\n```\n````\n"},
		// Not with the definition of a link between the blocks.
		{"ab\n\n[id]: /t\n\ncd\n\n[x][id]\n", "", 0, 15, "refused"},
		// Code in a fence gets the language.
		{"```\nab\n```\n", "odin", 5, -1, "```odin\na|b\n```\n"},
		{"~~~c\nab\n~~~\n", "", 6, -1, "~~~\na|b\n~~~\n"},
		{"```c\nab\n```\n", "c", 6, -1, "refused"},
		// Not in a quote or a list, and no table.
		{"> abc\n", "", 3, -1, "refused"},
		{"- abc\n", "", 3, -1, "refused"},
		{"| a |\n| - |\n", "", 2, -1, "refused"},
		{"abc\n", "a b", 1, -1, "refused"},
		{"abc\n", "a`b", 1, -1, "refused"},
	}
	for c in cases {
		testing.expect_value(t, coded(c.source, c.language, c.from, c.to), c.after)
	}
	// A selection to the start of the next block, which is no block of
	// the command: its end is in the code.
	context.allocator = context.temp_allocator
	doc := parse("abc\n\n# def\n")
	edit, a, b, ok := code_edit(&doc, 0, 0, "", 0, 5)
	testing.expect(t, ok)
	testing.expect_value(t, marked(string(edited(doc.source, edit)), a, b), "```\n[abc]\n```\n\n# def\n")
}

// The source after the command that makes text of the code at an offset.
@(private = "file")
uncoded :: proc(source: string, from: int, to := -1) -> string {
	context.allocator = context.temp_allocator
	to := to < 0 ? from : to
	doc := parse(source)
	edit, a, b, ok := uncode_edit(&doc, block_at_offset(&doc, from), from, to)
	if !ok {
		return "refused"
	}
	return marked(string(edited(doc.source, edit)), a, b)
}

@(test)
test_a_command_makes_text_of_code :: proc(t: ^testing.T) {
	Case :: struct {
		source: string,
		from:   int,
		to:     int,
		after:  string,
	}
	cases := []Case {
		{"```\nabc\n```\n", 5, -1, "a|bc\n"},
		{"```swift\nab\ncd\n```\n\nef\n", 10, 13, "a[b\nc]d\n\nef\n"},
		{"# ab\n```\ncd\n```\n# ef\n", 10, -1, "# ab\nc|d\n# ef\n"},
		// Not where the lines would be lines of the paragraph before.
		{"ab\n```\ncd\n```\nef\n", 8, -1, "refused"},
		{"```\r\nab\r\n```\r\n", 6, -1, "a|b\r\n"},
		// With no closing fence.
		{"```\nabc\n", 5, -1, "a|bc\n"},
		// With no line of code: an empty line.
		{"ab\n\n```\n```\n\ncd\n", 7, -1, "ab\n\n|\n\ncd\n"},
		// Code by its indent.
		{"ab\n\n    cd\n    ef\n", 9, -1, "ab\n\nc|d\nef\n"},
		// Not in a quote or a list, and no other block.
		{"> ```\n> ab\n> ```\n", 8, -1, "refused"},
		{"abc\n", 1, -1, "refused"},
		// A line that opens a fence with no end takes the next block.
		{"````\n```\n````\n\nab\n", 5, -1, "refused"},
	}
	for c in cases {
		testing.expect_value(t, uncoded(c.source, c.from, c.to), c.after)
	}
}

// The source after the command that puts a table in after the block of
// an offset; `empty`: at the offset, which is an empty line.
@(private = "file")
tabled :: proc(source: string, at: int, empty := false) -> string {
	context.allocator = context.temp_allocator
	doc := parse(source)
	block := doc.count == 0 ? 0 : block_at_offset(&doc, at)
	edit, a, b, ok := table_edit(&doc, block, empty ? at : content_end(&doc, block))
	if !ok {
		return "refused"
	}
	return marked(string(edited(doc.source, edit)), a, b)
}

@(test)
test_a_table_command_puts_a_table_after_a_block :: proc(t: ^testing.T) {
	TABLE :: "| [Column 1] | Column 2 |\n| --- | --- |\n|  |  |"
	Case :: struct {
		source: string,
		at:     int,
		empty:  bool,
		after:  string,
	}
	cases := []Case {
		{"abc\n", 1, false, "abc\n\n" + TABLE + "\n"},
		{"abc", 1, false, "abc\n\n" + TABLE},
		{"abc\n\ndef\n", 1, false, "abc\n\n" + TABLE + "\n\ndef\n"},
		{"# a\nbc\n", 1, false, "# a\n\n" + TABLE + "\n\nbc\n"},
		{"```\nab\n```\n", 5, false, "```\nab\n```\n\n" + TABLE + "\n"},
		// In an empty paragraph.
		{"", 0, true, TABLE},
		{"abc\n\n\ndef\n", 5, true, "abc\n\n" + TABLE + "\n\ndef\n"},
		{"abc\n\ndef\n", 4, true, "abc\n\n" + TABLE + "\n\ndef\n"},
		// After a list of the page; not in a list in a list.
		{"- ab\n- cd\n", 7, false, "- ab\n- cd\n\n" + TABLE + "\n"},
		{"- ab\n  - cd\n  - ef\n", 9, false, "refused"},
	}
	for c in cases {
		testing.expect_value(t, tabled(c.source, c.at, c.empty), c.after)
	}
}

@(test)
test_a_table_command_selects_the_first_localized_header :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	doc := parse("")
	edit, from, to, ok := table_edit(&doc, 0, 0, {"Première colonne", "Deuxième colonne"})
	testing.expect(t, ok)
	testing.expect_value(t, marked(edit.text, from, to), "| [Première colonne] | Deuxième colonne |\n| --- | --- |\n|  |  |")
}

@(test)
test_the_longest_run_of_backticks_is_the_one_of_a_simple_loop :: proc(t: ^testing.T) {
	simple :: proc(text: []u8) -> (longest: int) {
		run := 0
		for c in text {
			run = c == '`' ? run + 1 : 0
			longest = max(longest, run)
		}
		return
	}
	texts := []string{"", "abc", "`", "a`b``c```", "```` a ``", "`a`a`a`", "no ` at ```the``` end ``````", "\n```\ncode\n```\n"}
	for text in texts {
		testing.expect_value(t, backticks_in(transmute([]u8)text), simple(transmute([]u8)text))
	}
	// A long text, with runs at each place of a step of the search.
	long := make([]u8, 300, context.temp_allocator)
	for at in 0 ..< 40 {
		for &c, i in long {
			c = (i >= at * 7 && i < at * 7 + at % 9) ? '`' : 'x'
		}
		testing.expect_value(t, backticks_in(long), simple(long))
	}
}

@(test)
test_a_double_or_a_triple_click_selects_a_word_or_a_line :: proc(t: ^testing.T) {
	Case :: struct {
		source:   string,
		at:       int,
		lines:    bool,
		selected: string,
	}
	cases := []Case {
		// The word that a place is in, or at an end of.
		{"one two three\n", 5, false, "two"},
		{"one two three\n", 4, false, "two"},
		{"one two three\n", 3, false, "one"},
		{"héllo wörld\n", 8, false, "wörld"},
		{"snake_case x\n", 2, false, "snake_case"},
		// With no word there, the character after the place.
		{"a - b\n", 3, false, " "},
		{"a -- b\n", 2, false, "-"},
		// A triple click: the text of the paragraph, a line of code.
		{"one two\nthree\n", 2, true, "one two three"},
		{"```\na b\nc d\n```\n", 5, true, "c d"},
	}
	context.allocator = context.temp_allocator
	for c in cases {
		doc := parse(c.source)
		at := Address{byte = c.at}
		from, to, ok := select_unit(&doc, at, c.lines)
		got := ok ? string(text_at(&doc, from).bytes[from.byte:to.byte]) : "none"
		testing.expectf(t, got == c.selected, "%q at %d: %q, not %q", c.source, c.at, got, c.selected)
	}
	// An empty line of code has nothing to select.
	doc := parse("```\na\n\nb\n```\n")
	_, _, ok := select_unit(&doc, Address{byte = 2}, false)
	testing.expect(t, !ok)
}
