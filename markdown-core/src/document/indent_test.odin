package document

import "core:fmt"
import "core:strings"
import "core:testing"

// The source after Tab (`outdent` false) or Shift-Tab for a range, with
// "[" and "]" at the ends of the range after it ("|" for a caret), or
// "none". The range is "[" and "]" in `source`, or "|".
@(private = "file")
tabbed :: proc(source: string, outdent: bool) -> string {
	context.allocator = context.temp_allocator
	from, to: int
	text: string
	if caret := strings.index_byte(source, '|'); caret >= 0 {
		from, to = caret, caret
		text = strings.concatenate({source[:caret], source[caret + 1:]})
	} else {
		from = strings.index_byte(source, '[')
		to = strings.index_byte(source, ']') - 1
		text, _ = strings.remove_all(source, "[")
		text, _ = strings.remove_all(text, "]")
	}
	doc := parse(text)
	edit, a, b, character, ok := tab_edit(&doc, from, to, outdent)
	if !ok {
		return "none"
	}
	if character {
		// The caller types a tab at the caret.
		edit, a, b = {from, from, "\t"}, from + 1, from + 1
	}
	out := string(edited(doc.source, edit))
	if a == b {
		return fmt.tprintf("%s|%s", out[:a], out[a:])
	}
	return fmt.tprintf("%s[%s]%s", out[:a], out[a:b], out[b:])
}

@(test)
test_tab_indents_list_items_and_types_a_tab_in_other_text :: proc(t: ^testing.T) {
	cases := [][2]string {
		// A list item one level deeper, the caret at its text.
		{"- a\n- b|c\n", "- a\n    - b|c\n"},
		// Not deeper than one level below the item above it, and not the
		// first item of a list: Markdown would read it as text.
		{"- a\n\t- b|\n", "none"},
		{"- a\n    - b|\n", "none"},
		{"- a|\n", "none"},
		{"text\n- a|\n", "none"},
		{"- a\n    - x\n    - b|\n", "- a\n    - x\n        - b|\n"},
		{"- a\n    - x\n\n    more\n- b|\n", "- a\n    - x\n\n    more\n    - b|\n"},
		{"10. a\n11. b|\n", "10. a\n    11. b|\n"},
		{"1. a\n2) b|\n", "1. a\n    2) b|\n"},
		{"- a\n-|\n", "- a\n    -|\n"},
		// Each line of a range from a list item, the range at its text;
		// not the line that the range ends at the start of.
		{"- x\n- [a\n- b]\n- c\n", "- x\n    - [a\n    - b]\n- c\n"},
		{"- x\n- [a\n]- b\n", "- x\n    - [a\n]- b\n"},
		{"- x\r\n- [a\r\n- b]\r\n", "- x\r\n    - [a\r\n    - b]\r\n"},
		{"- [x\n- a]\n", "none"},
		// Other text: a tab at the caret after the spaces of its start,
		// nothing in them (the line would be code) or for a range.
		{"ab|c\n", "ab\t|c\n"},
		{"|abc\n", "none"},
		{"  |abc\n", "none"},
		{"a[b]c\n", "none"},
		{"-a|\n", "-a\t|\n"},
		// Code of a fenced block: a tab at the caret, also at its start.
		{"```\n|x\n```\n", "```\n\t|x\n```\n"},
		// A number of more than 9 digits is no mark of a list item.
		{"1234567890. a|\n", "1234567890. a\t|\n"},
	}
	for c in cases {
		testing.expect_value(t, tabbed(c[0], false), c[1])
	}
}

@(test)
test_shift_tab_takes_one_level_from_each_line :: proc(t: ^testing.T) {
	cases := [][2]string {
		{"- a\n    - b|\n", "- a\n- b|\n"},
		{"- a\n      - b|\n", "- a\n  - b|\n"},
		{"- a\n  - b|\n", "- a\n- b|\n"},
		{"- a\n\t- b|\n", "- a\n- b|\n"},
		{"- a\n  \t  - b|\n", "- a\n  - b|\n"},
		{"- a\n- b|\n", "none"},
		// Each line of the range, the ends at their text.
		{"    - [a\n        - b]\n", "- [a\n    - b]\n"},
		{"    - [a\n]    - b\n", "- [a\n]    - b\n"},
		// A caret in the spaces that go is at the end of the ones left.
		{"      |  - a\n", "    |- a\n"},
		// More than one level: the spaces of the level that is left.
		{"\t\t\t- a|\n", "        - a|\n"},
		{"paragraph [text\n    more]\n", "paragraph [text\nmore]\n"},
	}
	for c in cases {
		testing.expect_value(t, tabbed(c[0], true), c[1])
	}
}

// No tab in a cell of a table: it would be text of the cell. (The
// caret is an offset here: "|" is the caret of the other cases.)
@(test)
test_tab_types_no_tab_in_a_table :: proc(t: ^testing.T) {
	source := "| a |\n|---|\n| bc |\n"
	doc := parse(source)
	defer destroy(&doc)
	at := strings.index(source, "bc") + 1
	_, _, _, _, ok := tab_edit(&doc, at, at, false)
	testing.expect(t, !ok)
}

