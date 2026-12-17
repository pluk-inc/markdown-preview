package document

import "core:testing"

@(test)
test_each_empty_line_after_a_block_is_a_line_of_the_page :: proc(t: ^testing.T) {
	Case :: struct {
		source:  string,
		empties: []int, // of each block
		offsets: []int, // of each empty paragraph, in the order of the source
	}
	cases := []Case {
		// Each empty line after a block is one, at its place, also the
		// one before the next block. The line break at the end of the
		// source is no line.
		{"ab\n\nnext\n", {1, 0}, {3}},
		{"ab\n", {0}, {}},
		{"ab", {0}, {}},
		{"ab\n\n\nnext\n", {2, 0}, {3, 4}},
		{"ab\n\n\n\nnext\n", {3, 0}, {3, 4, 5}},
		{"ab\n\n", {1}, {3}},
		{"ab\n\n\n", {2}, {3, 4}},
		// Line breaks of two bytes, and lines with spaces in them.
		{"ab\r\n\r\n\r\nnext\r\n", {2, 0}, {4, 6}},
		{"ab\n  \n\t\n \nnext\n", {3, 0}, {3, 6, 8}},
		// After each kind of block with text.
		{"# T\n\n\n- a\n\n\n> q\n\n\n```\nc\n```\n\n\n| a |\n| - |\n\n\n    i\n\n\nz\n", {2, 2, 2, 2, 2, 2, 0}, {4, 5, 10, 11, 16, 17, 28, 29, 42, 43, 50, 51}},
		// After a rule too, which has no text. Between the blocks of a
		// list too.
		{"---\n\n\nz\n", {2, 0}, {4, 5}},
		{"- a\n\n\n- b\n\n\nz\n", {2, 2, 0}, {4, 5, 10, 11}},
		{"- a\n\n\n  more\n", {2, 0}, {4, 5}},
		{"- a\n  - b\n\n\n  - c\n", {0, 2, 0}, {10, 11}},
		// Only right after the lines of the block: not after a
		// definition of a link or raw HTML, whose lines are of no block.
		{"ab [r]\n\n[r]: /u\n\n\nnext\n", {1, 0}, {7}},
		{"ab\n\n<!--\n\n\n\n", {1}, {3}},
		{"ab\n\n\n<div>\nx\n</div>\n", {2, 0}, {3, 4}},
		// Lines at the start of the source are of no block, and the
		// lines at the end of code with no end mark are code.
		{"\n\n\nab\n", {0}, {}},
		{"```\nc\n\n\n", {0}, {}},
		{"    code\n\n<!--\n\n\n", {1}, {9}},
		// Code that ends in an empty line, and code of one empty line.
		{"```\na\n\n```\n\n\nz\n", {2, 0}, {11, 12}},
		{"```\n\n```\n\n\nz\n", {2, 0}, {9, 10}},
		{"```\n```\n\n\nz\n", {2, 0}, {8, 9}},
		{"> ```\n>\n> ```\n\n\nz\n", {2, 0}, {14, 15}},
		// A fence that starts after the line of the mark of its quote
		// or of its list item.
		{">\n> ```\n> c\n> ```\n\n\nz\n", {2, 0}, {18, 19}},
		{"-\n  ```\n  c\n  ```\n\n\nz\n", {2, 0}, {18, 19}},
		// Code by its indent that shows the marks of a fence is no
		// fence.
		{"    ```\n    x\n\n\nz\n", {2, 0}, {14, 15}},
		{"    a\n\n    b\n\n\nz\n", {2, 0}, {13, 14}},
		{"- ```\n  c\n  ```\n\n\nz\n", {2, 0}, {16, 17}},
	}
	for c in cases {
		doc := parse(c.source)
		defer destroy(&doc)
		testing.expect_value(t, doc.count, len(c.empties))
		found := 0
		for block in 0 ..< min(doc.count, len(c.empties)) {
			testing.expect_value(t, int(block_at(&doc, block).empties), c.empties[block])
			for n in 1 ..= int(block_at(&doc, block).empties) {
				if found < len(c.offsets) {
					testing.expect_value(t, empty_offset(&doc, block, n), c.offsets[found])
					// The address of the paragraph is that offset, and
					// the offset is that address.
					at, ok := empty_address(&doc, block, n)
					testing.expect(t, ok)
					offset, placed := source_of(&doc, at)
					testing.expect(t, placed)
					testing.expect_value(t, offset, c.offsets[found])
					testing.expect_value(t, address_of(&doc, offset), at)
				}
				found += 1
			}
		}
		testing.expect_value(t, found, len(c.offsets))
	}
}

@(test)
test_a_step_goes_through_each_empty_paragraph :: proc(t: ^testing.T) {
	// "ab", three empty lines, "z".
	doc := parse("ab\n\n\n\nz\n")
	defer destroy(&doc)
	path := []Address{{block = 0, byte = 1}, {block = 0, byte = 2}, {block = 0, byte = 2, empty = 1}, {block = 0, byte = 2, empty = 2}, {block = 0, byte = 2, empty = 3}, {block = 1}, {block = 1, byte = 1}}
	for at, i in path[:len(path) - 1] {
		next, ok := step(&doc, at, .Character, true)
		testing.expect(t, ok)
		testing.expect_value(t, next, path[i + 1])
		back, back_ok := step(&doc, path[i + 1], .Character, false)
		testing.expect(t, back_ok)
		testing.expect_value(t, back, at)
	}
	// A step of a word stops in each empty paragraph too. From the last
	// one it goes to the end of the first word after it, and from that
	// text back into the paragraph.
	word, _ := step(&doc, {block = 0, byte = 2}, .Word, true)
	testing.expect_value(t, word, Address{block = 0, byte = 2, empty = 1})
	word, _ = step(&doc, {block = 0, byte = 2, empty = 3}, .Word, true)
	testing.expect_value(t, word, Address{block = 1, byte = 1})
	word, _ = step(&doc, {block = 1}, .Word, false)
	testing.expect_value(t, word, Address{block = 0, byte = 2, empty = 3})
	word, _ = step(&doc, {block = 0, byte = 2, empty = 1}, .Word, false)
	testing.expect_value(t, word, Address{block = 0, byte = 2})
	_, last, _ := caret_ends(&doc)
	testing.expect_value(t, last, Address{block = 1, byte = 1})
	// The end of a document that ends in an empty paragraph is in it.
	ends := parse("ab\n\n")
	defer destroy(&ends)
	_, last, _ = caret_ends(&ends)
	testing.expect_value(t, last, Address{block = 0, byte = 2, empty = 1})
	// An offset in an empty line is that line.
	testing.expect_value(t, address_of(&doc, 2), Address{block = 0, byte = 2})
	testing.expect_value(t, address_of(&doc, 3), Address{block = 0, byte = 2, empty = 1})
	testing.expect_value(t, address_of(&doc, 4), Address{block = 0, byte = 2, empty = 2})
	testing.expect_value(t, address_of(&doc, 5), Address{block = 0, byte = 2, empty = 3})
}

@(test)
test_text_typed_in_an_empty_line_is_in_that_line :: proc(t: ^testing.T) {
	// A character typed in an empty line is in that line of the source,
	// as in an editor of lines: right under a paragraph or an item it is
	// a line of that text, and right over a paragraph that paragraph is
	// a line of it. The blocks after it, with their text and their
	// empty lines.
	Block_Of :: struct {
		text:    string,
		empties: int,
	}
	Case :: struct {
		source: string,
		n:      int,
		blocks: []Block_Of,
	}
	cases := []Case {
		{"ab\n\n\nnext\n", 1, {{"ab x", 1}, {"next", 0}}},
		{"ab\n\n\nnext\n", 2, {{"ab", 1}, {"x next", 0}}},
		{"ab\n\n\n\n\nnext\n", 2, {{"ab", 1}, {"x", 2}, {"next", 0}}},
		{"ab\n\n", 1, {{"ab x", 0}}},
		{"# T\r\n\r\n\r\nz\r\n", 1, {{"T", 0}, {"x", 1}, {"z", 0}}},
		{"- a\n\n\n\nz\n", 1, {{"a x", 2}, {"z", 0}}},
		{"```\nc\n```\n\n\n\nz\n", 1, {{"c", 0}, {"x", 2}, {"z", 0}}},
	}
	for c in cases {
		doc := parse(c.source)
		defer destroy(&doc)
		offset := empty_offset(&doc, 0, c.n)
		apply(&doc, {offset, offset, "x"})
		testing.expect_value(t, doc.count, len(c.blocks))
		for want, i in c.blocks[:min(len(c.blocks), doc.count)] {
			b := block_at(&doc, i)
			testing.expectf(t, string(b.text.bytes[:]) == want.text, "%q, line %d: block %d is %q", c.source, c.n, i, string(b.text.bytes[:]))
			testing.expectf(t, int(b.empties) == want.empties, "%q, line %d: block %d has %d empty lines", c.source, c.n, i, b.empties)
		}
	}
}

@(test)
test_a_change_of_the_empty_lines_after_a_block_is_a_change_of_that_block :: proc(t: ^testing.T) {
	// Return at the end of a paragraph, and the line taken out again: a
	// layout must make the records of the block again each time.
	doc := parse("ab\n\nnext\n")
	defer destroy(&doc)
	change := apply(&doc, {2, 2, "\n"})
	testing.expect_value(t, int(block_at(&doc, 0).empties), 2)
	testing.expect(t, change.count > 0 && change.first == 0)
	back := apply(&doc, {3, 4, ""})
	testing.expect_value(t, int(block_at(&doc, 0).empties), 1)
	testing.expect(t, back.count > 0 && back.first == 0)
	check := parse("ab\n\nnext\n")
	defer destroy(&check)
	testing.expect(t, layout_equal(block_at(&doc, 0), block_at(&check, 0), nil, nil))
}

@(test)
test_the_empty_lines_after_a_rule_are_places_of_the_caret :: proc(t: ^testing.T) {
	// "ab", an empty line, a rule, two empty lines, "z". The rule has
	// no text and no place of its own: a step goes from the empty line
	// above it to the first one below it.
	doc := parse("ab\n\n---\n\n\nz\n")
	defer destroy(&doc)
	testing.expect_value(t, block_at(&doc, 1).kind, Block_Kind.Rule)
	testing.expect_value(t, int(block_at(&doc, 1).empties), 2)
	path := []Address{{block = 0, byte = 2}, {block = 0, byte = 2, empty = 1}, {block = 1, empty = 1}, {block = 1, empty = 2}, {block = 2}}
	for at, i in path[:len(path) - 1] {
		next, ok := step(&doc, at, .Character, true)
		testing.expect(t, ok)
		testing.expect_value(t, next, path[i + 1])
		back, back_ok := step(&doc, path[i + 1], .Character, false)
		testing.expect(t, back_ok)
		testing.expect_value(t, back, at)
	}
	// An offset in an empty line after the rule is that line, and the
	// line has its offset.
	testing.expect_value(t, address_of(&doc, 8), Address{block = 1, empty = 1})
	testing.expect_value(t, address_of(&doc, 9), Address{block = 1, empty = 2})
	at, ok := source_of(&doc, {block = 1, empty = 2})
	testing.expect(t, ok)
	testing.expect_value(t, at, 9)
	// A document that ends with a rule and an empty line ends in it.
	ends := parse("---\n\n")
	defer destroy(&ends)
	_, last, _ := caret_ends(&ends)
	testing.expect_value(t, last, Address{block = 0, empty = 1})
}

@(test)
test_text_typed_in_an_empty_line_after_a_rule_is_in_that_line :: proc(t: ^testing.T) {
	// Right under the rule it is a paragraph of its own; right over a
	// paragraph it is a line of that paragraph, as after other blocks.
	Case :: struct {
		source: string,
		n:      int,
		after:  string,
		kinds:  []Block_Kind,
	}
	cases := []Case {
		{"---\n\n\nz\n", 1, "---\nx\n\nz\n", {.Rule, .Paragraph, .Paragraph}},
		{"---\n\n\nz\n", 2, "---\n\nx\nz\n", {.Rule, .Paragraph}},
		{"ab\n\n---\n\n", 1, "ab\n\n---\nx\n", {.Paragraph, .Rule, .Paragraph}},
	}
	for c in cases {
		doc := parse(c.source)
		defer destroy(&doc)
		offset := empty_offset(&doc, 1 if c.source[0] == 'a' else 0, c.n)
		apply(&doc, {offset, offset, "x"})
		testing.expect_value(t, string(doc.source[:]), c.after)
		testing.expect_value(t, doc.count, len(c.kinds))
		for kind, i in c.kinds[:min(len(c.kinds), doc.count)] {
			testing.expect_value(t, block_at(&doc, i).kind, kind)
		}
	}
}

@(test)
test_backspace_in_the_first_empty_line_after_a_rule_takes_the_rule_out :: proc(t: ^testing.T) {
	// With a block before the rule and without one: the rule and the
	// line go, and the caret is where the rule was. In a second empty
	// line only that line goes.
	Case :: struct {
		source: string,
		at:     Address,
		after:  string,
		caret:  int,
	}
	cases := []Case {
		{"---\n\nz\n", {block = 0, empty = 1}, "z\n", 0},
		{"ab\n\n---\n\n\ncd\n", {block = 1, empty = 1}, "ab\n\n\ncd\n", 4},
		{"ab\n\n---\n\n\ncd\n", {block = 1, empty = 2}, "ab\n\n---\n\ncd\n", 8},
	}
	for c in cases {
		doc := parse(c.source)
		defer destroy(&doc)
		places := block_map(&doc, c.at.block)
		defer delete(places)
		start, end, caret, ok := delete_back(&doc, places[:], c.at)
		testing.expect(t, ok)
		apply(&doc, {start, end, ""})
		testing.expect_value(t, string(doc.source), c.after)
		testing.expect_value(t, caret, c.caret)
	}
}
