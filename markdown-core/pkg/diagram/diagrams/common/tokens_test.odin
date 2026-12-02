// Tests of tokens.ts and accDescr.ts against the cases of tokens_cases_test.odin.
package diagram_common

import "core:fmt"
import "core:mem/virtual"
import "core:strings"
import "core:testing"
import shared "../../shared"

// /[\w]([-\w]*\w)?/y: a word character, then the longest run of word characters and hyphens that
// ends with a word character.
@(private = "file")
match_id :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if at >= len(src) || !shared.is_word(rune(src[at])) {
		return -1
	}
	end := at + 1
	for p := at + 1; p < len(src) && (shared.is_word(rune(src[p])) || src[p] == '-'); p += 1 {
		if src[p] != '-' {
			end = p + 1
		}
	}
	return end
}

// String.raw`[-\w]*\w`
@(private = "file")
match_name_rest :: proc(src: string, at: int, _: ^Token_Type) -> int {
	end := -1
	for p := at; p < len(src) && (shared.is_word(rune(src[p])) || src[p] == '-'); p += 1 {
		if src[p] != '-' {
			end = p + 1
		}
	}
	return end
}

@(private = "file")
ID :: Token_Type {
	name  = "ID",
	regex = match_id,
}

// /true|false/y
@(private = "file")
match_bool :: proc(src: string, at: int) -> int {
	if strings.has_prefix(src[at:], "true") {
		return at + 4
	}
	if strings.has_prefix(src[at:], "false") {
		return at + 5
	}
	return -1
}

// The test's `optionValue(/true|false/y, SHOW)`: gives way to a longer name, except right after
// the token type `tag`.
@(private = "file")
option_value :: proc(src: string, at: int, previous: int, type: ^Token_Type, _: ^Scan_State) -> int {
	end := match_bool(src, at)
	if end < 0 {
		return -1
	}
	if previous == type.tag {
		return end
	}
	return match_name_rest(src, end, type) >= 0 ? -1 : end
}

@(private = "file")
match_bool_regex :: proc(src: string, at: int, _: ^Token_Type) -> int {
	return match_bool(src, at)
}

Test_Table :: enum {
	T1,
	T2,
}

@(private = "file")
T1 := []Token_Type {
	{name = "show", pattern = "show", longer = {"ID"}},
	YAML,
	DIRECTIVE,
	SINGLE_LINE_COMMENT,
	ACC_DESCR,
	ACC_TITLE,
	title_before(match_name_rest),
	with(keyword("pie"), longer = {"ID"}),
	keyword("showData"),
	{name = ":", pattern = ":"},
	{name = "-", pattern = "-", longer = {"YAML"}},
	{name = "BOOL", regex = match_bool_regex, match = option_value, tag = 0, first = "tf"},
	STRING,
	NEWLINE,
	WHITESPACE,
	ID,
}

@(private = "file")
T2 := []Token_Type{acc_descr("DESCR"), {name = "{", pattern = "{"}, {name = "}", pattern = "}"}, NEWLINE, WHITESPACE, ID}

@(private = "file")
expect_eq :: proc(t: ^testing.T, got, want: string, what: string, input: string, loc := #caller_location) -> bool {
	return testing.expectf(t, got == want, "%s of %q:\ngot  %q\nwant %q", what, input, got, want, loc = loc)
}

@(private = "file")
error_text :: proc(err: ^shared.Error) -> string {
	return fmt.aprintf("%s|%d|%d", err.message, err.line, err.column)
}

@(test)
test_token_patterns_match_upstream :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)

	failed := 0
	for c in MATCH_CASES {
		type: Token_Type
		opener := false
		switch c.pattern {
		case "ACC_DESCR":
			type = ACC_DESCR
		case "ACC_TITLE":
			type = ACC_TITLE
		case "TITLE":
			type = TITLE
		case "TITLE_BEFORE":
			type = title_before(match_name_rest)
		case "STRING":
			type = STRING
		case "NEWLINE":
			type = NEWLINE
		case "WHITESPACE":
			type = WHITESPACE
		case "YAML":
			type = YAML
		case "YAML_OPENER":
			type, opener = YAML, true
		case "DIRECTIVE":
			type = DIRECTIVE
		case "DIRECTIVE_OPENER":
			type, opener = DIRECTIVE, true
		case "SINGLE_LINE_COMMENT":
			type = SINGLE_LINE_COMMENT
		case "KEYWORD_PIE":
			type = keyword("pie")
		case "KEYWORD_DOTS":
			type = keyword("a.b")
		case "ID":
			type = ID
		case:
			testing.expectf(t, false, "no pattern %s", c.pattern)
			return
		}
		k := 0
		for at := 0; ; at += shared.width_at(c.text, at) {
			end := opener ? type.opener(c.text, at, &type) : type.regex(c.text, at, &type)
			got := end < 0 ? -1 : shared.utf16_index(c.text, end)
			if got != c.ends[k] {
				failed += 1
				if failed <= 20 {
					testing.expectf(t, false, "%s at %d of %q: got %d, want %d", c.pattern, shared.utf16_index(c.text, at), c.text, got, c.ends[k])
				}
			}
			k += 1
			if at >= len(c.text) {
				break
			}
		}
		testing.expectf(t, k == len(c.ends), "%s of %q: %d positions, want %d", c.pattern, c.text, k, len(c.ends))
	}
	testing.expectf(t, failed == 0, "%d of the matches differ", failed)
}

@(test)
test_token_values_match_upstream :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)

	for c in VALUE_CASES {
		got: string
		switch c.fn {
		case "title":
			got = title_value(c.input)
		case "acc_title":
			got = acc_title_value(c.input)
		case "acc_descr":
			got = acc_descr_value(c.input)
		case "string":
			got = string_value(c.input)
		}
		expect_eq(t, got, c.expected, c.fn, c.input)
	}
}

@(test)
test_tokenize_matches_upstream :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)

	for c in TOKEN_CASES {
		types := c.table == .T1 ? T1 : T2
		tokens, err := tokenize(c.src, types, "test")
		if err != nil {
			expect_eq(t, error_text(err), c.error, "error", c.src)
			continue
		}
		if !testing.expectf(t, c.error == "", "%q: no error, want %q", c.src, c.error) {
			continue
		}
		starts := make([]int, len(tokens.starts))
		ends := make([]int, len(tokens.ends))
		for i in 0 ..< len(starts) {
			starts[i] = shared.utf16_index(c.src, tokens.starts[i])
			ends[i] = shared.utf16_index(c.src, tokens.ends[i])
		}
		same := len(tokens.kinds) == len(c.kinds)
		for i := 0; same && i < len(c.kinds); i += 1 {
			same = tokens.kinds[i] == c.kinds[i] && starts[i] == c.starts[i] && ends[i] == c.ends[i]
		}
		if !testing.expectf(t, same, "tokens of %q:\ngot  %v %v %v\nwant %v %v %v", c.src, tokens.kinds, starts, ends, c.kinds, c.starts, c.ends) {
			continue
		}
		for i in 0 ..< len(c.fails) {
			r := reader_make(tokens, types, "test")
			r.i = i
			_, failure := reader_expect(&r, 0)
			got := failure == nil ? "ok" : error_text(failure)
			expect_eq(t, got, c.fails[i], fmt.tprintf("reader_expect at token %d", i), c.src)
		}
	}
}

@(test)
test_tokenize_keeps_a_table_for_each_address :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)

	// A table made for one text, then another one at the same place, gives the other's tokens.
	table := make([]Token_Type, 2)
	table[0] = {name = "a", pattern = "a"}
	table[1] = WHITESPACE
	tokens, err := tokenize("a a", table, "test")
	testing.expect(t, err == nil)
	testing.expect_value(t, len(tokens.kinds), 3)
	table[0] = {name = "b", pattern = "b"}
	tokens, err = tokenize("b b", table, "test")
	testing.expect(t, err == nil)
	testing.expect_value(t, len(tokens.kinds), 3)
	_, err = tokenize("a", table, "test")
	testing.expect(t, err != nil)
}

@(test)
test_reader_reads_tokens :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)

	tokens, err := tokenize("pie showData \"x\"", T1, "pie")
	testing.expect(t, err == nil)
	r := reader_make(tokens, T1, "pie")
	testing.expect_value(t, reader_kind(&r), 7)
	testing.expect(t, !reader_accept(&r, 8))
	testing.expect(t, reader_accept(&r, 7))
	testing.expect_value(t, reader_text(&r), "showData")
	testing.expect_value(t, reader_take(&r), "showData")
	text, failure := reader_expect(&r, 12)
	testing.expect(t, failure == nil)
	testing.expect_value(t, text, `"x"`)
	testing.expect_value(t, string_value(text), "x")
	testing.expect_value(t, reader_kind(&r), -1)
	testing.expect_value(t, reader_text(&r, 0), "pie")
}
