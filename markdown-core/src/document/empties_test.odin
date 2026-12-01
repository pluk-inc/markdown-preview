package document

import "core:testing"

@(test)
test_the_lines_that_return_makes_are_empty_paragraphs :: proc(t: ^testing.T) {
	Case :: struct {
		source:  string,
		empties: []int, // of each block
		offsets: []int, // of each empty paragraph, in the order of the source
	}
	cases := []Case {
		// One line ends a block; that is no paragraph. Each line more
		// is one, at the place of each line but the last.
		{"ab\n\nnext\n", {0, 0}, {}},
		{"ab\n", {0}, {}},
		{"ab", {0}, {}},
		{"ab\n\n\nnext\n", {1, 0}, {3}},
		{"ab\n\n\n\nnext\n", {2, 0}, {3, 4}},
		// The end of a source that ends with a line break is a line.
		{"ab\n\n", {1}, {3}},
		{"ab\n\n\n", {2}, {3, 4}},
		// Line breaks of two bytes, and lines with spaces in them.
		{"ab\r\n\r\n\r\nnext\r\n", {1, 0}, {4}},
		{"ab\n  \n\t\n \nnext\n", {2, 0}, {3, 6}},
		// After each kind of block with text.
		{"# T\n\n\n- a\n\n\n> q\n\n\n```\nc\n```\n\n\n| a |\n| - |\n\n\n    i\n\n\nz\n", {1, 1, 1, 1, 1, 1, 0}, {4, 10, 16, 28, 42, 50}},
		// Not after a rule, which has no text, and not before a block
		// that goes on a list: text there makes two lists of it.
		{"---\n\n\nz\n", {0, 0}, {}},
		{"- a\n\n\n- b\n\n\nz\n", {0, 1, 0}, {10}},
		{"- a\n\n\n  more\n", {0, 0}, {}},
		{"- a\n  - b\n\n\n  - c\n", {0, 0, 0}, {}},
		// Only right after the lines of the block: not after a
		// definition of a link or raw HTML, whose lines are of no block.
		{"ab [r]\n\n[r]: /u\n\n\nnext\n", {0, 0}, {}},
		{"ab\n\n<!--\n\n\n\n", {0}, {}},
		{"ab\n\n\n<div>\nx\n</div>\n", {1, 0}, {3}},
		// Lines at the start of the source are of no block, and the
		// lines at the end of code with no end mark are code.
		{"\n\n\nab\n", {0}, {}},
		{"```\nc\n\n\n", {0}, {}},
		{"    code\n\n<!--\n\n\n", {0}, {}},
		// Code that ends in an empty line, and code of one empty line.
		{"```\na\n\n```\n\n\nz\n", {1, 0}, {11}},
		{"```\n\n```\n\n\nz\n", {1, 0}, {9}},
		{"```\n```\n\n\nz\n", {1, 0}, {8}},
		{"> ```\n>\n> ```\n\n\nz\n", {1, 0}, {14}},
		// A fence that starts after the line of the mark of its quote
		// or of its list item.
		{">\n> ```\n> c\n> ```\n\n\nz\n", {1, 0}, {18}},
		{"-\n  ```\n  c\n  ```\n\n\nz\n", {1, 0}, {18}},
		// Code by its indent that shows the marks of a fence is no
		// fence.
		{"    ```\n    x\n\n\nz\n", {1, 0}, {14}},
		{"    a\n\n    b\n\n\nz\n", {1, 0}, {13}},
		{"- ```\n  c\n  ```\n\n\nz\n", {1, 0}, {16}},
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
	// "ab", two empty paragraphs, "z".
	doc := parse("ab\n\n\n\nz\n")
	defer destroy(&doc)
	path := []Address{{block = 0, byte = 1}, {block = 0, byte = 2}, {block = 0, byte = 2, empty = 1}, {block = 0, byte = 2, empty = 2}, {block = 1}, {block = 1, byte = 1}}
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
	word, _ = step(&doc, {block = 0, byte = 2, empty = 2}, .Word, true)
	testing.expect_value(t, word, Address{block = 1, byte = 1})
	word, _ = step(&doc, {block = 1}, .Word, false)
	testing.expect_value(t, word, Address{block = 0, byte = 2, empty = 2})
	word, _ = step(&doc, {block = 0, byte = 2, empty = 1}, .Word, false)
	testing.expect_value(t, word, Address{block = 0, byte = 2})
	_, last, _ := caret_ends(&doc)
	testing.expect_value(t, last, Address{block = 1, byte = 1})
	// The end of a document that ends in an empty paragraph is in it.
	ends := parse("ab\n\n")
	defer destroy(&ends)
	_, last, _ = caret_ends(&ends)
	testing.expect_value(t, last, Address{block = 0, byte = 2, empty = 1})
	// An offset in an empty paragraph is that paragraph; one in the
	// last empty line, which is none, is the one before it.
	testing.expect_value(t, address_of(&doc, 2), Address{block = 0, byte = 2})
	testing.expect_value(t, address_of(&doc, 3), Address{block = 0, byte = 2, empty = 1})
	testing.expect_value(t, address_of(&doc, 4), Address{block = 0, byte = 2, empty = 2})
	testing.expect_value(t, address_of(&doc, 5), Address{block = 0, byte = 2, empty = 2})
}

@(test)
test_text_typed_in_an_empty_paragraph_is_a_paragraph_at_its_place :: proc(t: ^testing.T) {
	// For each empty paragraph of a source: a character typed there is
	// a block of its own with that character, and the empty paragraphs
	// before it and after it are as many as before.
	for source in ([]string{"ab\n\n\nnext\n", "ab\n\n\n\n\nnext\n", "ab\n\n", "ab\n\n\n\n", "# T\r\n\r\n\r\n\r\nz\r\n", "- a\n\n\n\nz\n", "```\nc\n```\n\n\n\nz\n"}) {
		doc := parse(source)
		empties := int(block_at(&doc, 0).empties)
		destroy(&doc)
		testing.expect(t, empties > 0)
		for n in 1 ..= empties {
			doc = parse(source)
			defer destroy(&doc)
			offset := empty_offset(&doc, 0, n)
			text := empty_text(&doc, "x")
			defer delete(text)
			apply(&doc, {offset, offset, text})
			testing.expect_value(t, doc.count, 2 + int(doc.count > 2))
			typed := block_at(&doc, 1)
			testing.expect_value(t, typed.kind, Block_Kind.Paragraph)
			testing.expect_value(t, string(typed.text.bytes[:]), "x")
			testing.expect(t, typed.list_depth == 0 && typed.quote_depth == 0)
			testing.expect_value(t, int(block_at(&doc, 0).empties), n - 1)
			testing.expect_value(t, int(typed.empties), empties - n)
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
	testing.expect_value(t, int(block_at(&doc, 0).empties), 1)
	testing.expect(t, change.count > 0 && change.first == 0)
	back := apply(&doc, {3, 4, ""})
	testing.expect_value(t, int(block_at(&doc, 0).empties), 0)
	testing.expect(t, back.count > 0 && back.first == 0)
	check := parse("ab\n\nnext\n")
	defer destroy(&check)
	testing.expect(t, layout_equal(block_at(&doc, 0), block_at(&check, 0), nil, nil))
}
