// Expected values come from the upstream TypeScript (src/errors.ts), run with Node on the
// same inputs. Generated; to add a case, run the upstream function on it and copy the result.
package diagram_shared

import "core:testing"

@(private = "file")
ERROR_CASES := [?]struct {
	src: string,
	offset: int,
	detail: string,
	lexical: bool,
	message: string,
	line: int,
	column: int,
	snippet: string,
} {
	{"graph TD\nA --> \n", 15, "Expecting X", false, "Parse error on line 2:\nA --> \n-----^\nExpecting X", 2, 6, "A --> \n-----^"},
	{"graph TD\nA --> B", 100, "end", false, "Parse error on line 2:\nA --> B\n-------^\nend", 2, 8, "A --> B\n-------^"},
	{"abc", 1, "x", true, "Lexical error on line 1. Unrecognized text.\nabc\n-^", 1, 2, "abc\n-^"},
	{"\u65e5\u672c\u8a9e\n\U0001f600 x y\n", 7, "after emoji", false, "Parse error on line 2:\n\U0001f600 x y\n---^\nafter emoji", 2, 4, "\U0001f600 x y\n---^"},
	{"\n\n  \n", 0, "blank", false, "Parse error on line 1:\n\n^\nblank", 1, 1, "\n^"},
	{"one\ntwo   \n\n", 9, "eof", false, "Parse error on line 2:\ntwo   \n---^\neof", 2, 4, "two   \n---^"},
}

@(private = "file")
test_find :: proc(data: rawptr, offset: int) -> (string, int) {
	return "source text\nline two\nline 3", offset + 2
}

@(test)
test_errors :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	for c in ERROR_CASES {
		e := syntax_error("flowchart", c.src, c.offset, c.detail, c.lexical)
		testing.expect_value(t, e.message, c.message)
		testing.expect_value(t, e.line, c.line)
		testing.expect_value(t, e.column, c.column)
		testing.expect_value(t, e.snippet, c.snippet)
		testing.expect_value(t, e.code, Error_Code.Syntax)
		testing.expect_value(t, e.type.? or_else "", "flowchart")
	}
	{
		locating_in(Origin{parsed = "XX graph\nA -- B", find = test_find})
		testing.expect_value(t, syntax_error("t", "XX graph\nA -- B", 10, "d").message, "Parse error on line 2:\nline two\n^\nd")
		testing.expect_value(t, syntax_error("t", "other", 2, "d").message, "Parse error on line 1:\nother\n--^\nd")
	}
	testing.expect(t, origin == nil)
	// The upstream finds /#\d+;/g in 'a#1;b😀#22;'.
	text := "a#1;b\U0001F600#22;"
	edits := replacements(text, {{1, 4}, {9, 13}}, 5)
	testing.expect_value(t, dump_steps({edits}), "[[[1,4,5],[7,11,5]]]")
	e := new_error("m", .Limit, {type = "x"})
	testing.expect_value(t, ERROR_CODE_NAMES[e.code], "limit")
	free_all(context.temp_allocator)
}
