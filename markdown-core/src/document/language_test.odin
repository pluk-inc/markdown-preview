package document

import "core:testing"

// The language of code in a fence changes in the line of the fence, and
// only its first word does.
@(test)
test_the_language_of_code_in_a_fence_is_the_first_word_of_its_line :: proc(t: ^testing.T) {
	Case :: struct {
		source: string,
		block:  int,
		name:   string,
		after:  string, // "": no edit
	}
	cases := []Case {
		{"```json\n{}\n```\n", 0, "bash", "```bash\n{}\n```\n"},
		// As it is typed: the label shows small letters, the source
		// keeps the name.
		{"```json\n{}\n```\n", 0, "Swift", "```Swift\n{}\n```\n"},
		// A fence with no language, also with spaces at its end.
		{"```\n{}\n```\n", 0, "json", "```json\n{}\n```\n"},
		{"```  \n{}\n```\n", 0, "json", "```json  \n{}\n```\n"},
		// What comes after the word stays, and the spaces before it.
		{"``` json title=\"a b\" {1,3}\n{}\n```\n", 0, "yaml", "``` yaml title=\"a b\" {1,3}\n{}\n```\n"},
		// The characters of the fence, their number, the indent, and
		// the marks of a quote and of a list item stay.
		{"~~~~json\n{}\n~~~~\n", 0, "ya`ml", "~~~~ya`ml\n{}\n~~~~\n"},
		{"   ````json\n   {}\n   ````\n", 0, "sh", "   ````sh\n   {}\n   ````\n"},
		{"> ```json\n> {}\n> ```\n", 0, "sh", "> ```sh\n> {}\n> ```\n"},
		{"1. text\n\n   ```json\n   {}\n   ```\n", 1, "sh", "1. text\n\n   ```sh\n   {}\n   ```\n"},
		{">\n> ```json\n> {}\n> ```\n", 0, "sh", ">\n> ```sh\n> {}\n> ```\n"},
		// Code with no closing fence, and with no line.
		{"```json\n{}", 0, "sh", "```sh\n{}"},
		{"```", 0, "sh", "```sh"},
		{"a\r\n\r\n```json\r\n{}\r\n```\r\n", 1, "sh", "a\r\n\r\n```sh\r\n{}\r\n```\r\n"},
		// No name: the word goes, with the spaces before it when it is
		// the last one of its line.
		{"```json\n{}\n```\n", 0, "", "```\n{}\n```\n"},
		{"``` json  \n{}\n```\n", 0, "", "```\n{}\n```\n"},
		{"```json title\n{}\n```\n", 0, "", "``` title\n{}\n```\n"},
		// No edit: the name that is there, no name for no language, a
		// name with white space, "`" after a fence of "`", code by its
		// indent, a paragraph, and no block.
		{"```json\n{}\n```\n", 0, "json", ""},
		{"```\n{}\n```\n", 0, "", ""},
		{"```json\n{}\n```\n", 0, "a b", ""},
		{"```json\n{}\n```\n", 0, "a\tb", ""},
		{"```json\n{}\n```\n", 0, "a\nb", ""},
		{"```json\n{}\n```\n", 0, "a b", ""},
		{"```json\n{}\n```\n", 0, "a`b", ""},
		// A "~" at the start of a name would make a fence of "~" longer
		// than the one that closes its code; a "~" after that is a
		// letter of the name.
		{"~~~json\n{}\n~~~\nafter\n", 0, "~json", ""},
		{"~~~ json\n{}\n~~~\nafter\n", 0, "~json", ""},
		{"~~~json\n{}\n~~~\nafter\n", 0, "a~b", "~~~a~b\n{}\n~~~\nafter\n"},
		{"```json\n{}\n```\nafter\n", 0, "~json", "```~json\n{}\n```\nafter\n"},
		{"text\n\n    code\n", 1, "sh", ""},
		{"text\n", 0, "sh", ""},
		{"text\n", 3, "sh", ""},
	}
	for c in cases {
		doc := parse(c.source)
		defer destroy(&doc)
		edit, ok := language_edit(&doc, c.block, c.name)
		testing.expectf(t, ok == (c.after != ""), "%q with %q: an edit %v", c.source, c.name, ok)
		if !ok || c.after == "" {
			continue
		}
		after := edited(doc.source, edit)
		defer delete(after)
		testing.expectf(t, string(after) == c.after, "%q with %q: got %q", c.source, c.name, string(after))
		// The parser reads the name as the language of the same block.
		again := parse(c.after)
		defer destroy(&again)
		b := block_at(&again, c.block)
		testing.expect(t, b.kind == .Code)
		testing.expect(t, b.fenced)
		if c.name != "" {
			testing.expect_value(t, b.language, c.name)
		}
		testing.expect_value(t, string(b.text.bytes[:]), string(block_at(&doc, c.block).text.bytes[:]))
	}
}
