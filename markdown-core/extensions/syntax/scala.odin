// The grammar of Scala: a port of `src/languages/scala.js` of the
// upstream.
package syntax

import "core:strings"

@(private = "file")
KEYWORDS_KEYWORD := [?]string {
	"type", "yield", "lazy", "override", "def", "with", "val", "var", "sealed", "abstract", "private",
	"trait", "object", "if", "then", "forSome", "for", "while", "do", "throw", "finally", "protected",
	"extends", "import", "final", "return", "else", "break", "new", "catch", "super", "class", "case",
	"package", "default", "try", "this", "match", "continue", "throws", "implicit", "export", "enum",
	"given", "transparent",
}

@(private = "file")
KEYWORDS_LITERAL := [?]string{"true", "false", "null"}

// `\s*` from the start of a line: where the white space ends, which can
// be lines later. The answer is the same at each place of a run of white
// space, and it is kept for the run.
@(private = "file")
line_spaces_end :: proc(text: string, at: int, m: ^Match) -> int {
	owner := rawptr(line_spaces_end)
	if end, _, known := memo_get(m, owner, text, at); known {
		return end
	}
	end := skip_spaces(text, at)
	if end > at {
		memo_set(m, owner, text, at, end, end, true)
	}
	return end
}

// `[a-z]+` and `quotes` (`[a-z]+"` and `[a-z]+"""`): a string with a
// word before it. The end of the letters is the same at each place of
// them, and it is kept for the two patterns.
@(private = "file")
prefixed_string_begin :: proc(text: string, at: int, m: ^Match, quotes: string) -> (end: int, ok: bool) {
	owner := rawptr(prefixed_string_begin)
	letters, _, known := memo_get(m, owner, text, at)
	if !known {
		letters = at
		for letters < len(text) && text[letters] >= 'a' && text[letters] <= 'z' {
			letters += 1
		}
		if letters == at {
			return at, false
		}
		memo_set(m, owner, text, at, letters, letters, true)
	}
	if has_at(text, letters, quotes) {
		return letters + len(quotes), true
	}
	return at, false
}

// `[a-z]+"`
@(private = "file")
prefixed_quote :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return prefixed_string_begin(text, at, m, `"`)
}

// `[a-z]+"""`
@(private = "file")
prefixed_triple_quote :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return prefixed_string_begin(text, at, m, `"""`)
}

// `"""+`: the end of a string with three quotes, with the quotes before
// it, which are text of the string in Scala. The upstream ends at the
// first three (the fix of `macos/scripts/bundle-highlight.py`).
@(private = "file")
three_quotes_or_more :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, `"""`) {
		return at, false
	}
	end = at + 3
	for end < len(text) && text[end] == '"' {
		end += 1
	}
	return end, true
}

// `\b[A-Z][A-Za-z0-9_]*`
@(private = "file")
type_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] < 'A' || text[at] > 'Z' || !word_boundary(text, at) {
		return at, false
	}
	return word_end(text, at + 1), true
}

// The bytes that no name has: `[\n\t "'(),.`{}\[\]:;]`.
@(private = "file")
NAME_STOP :: "\n\t \"'(),.`{}[]:;"

@(private = "file")
not_in_name :: #force_inline proc "contextless" (b: u8) -> bool {
	return strings.index_byte(NAME_STOP, b) >= 0
}

// `(?!=[\w$])(?:[A-Za-z$](?==)|[A-Za-z_$][\w$]*[A-Za-z0-9$](?==)|`
// `[^0-9\n\t "'(),.`{}\[\]:;][^\n\t "'(),.`{}\[\]:;]+|[^0-9\n\t "'(),.`{}\[\]:;=])`:
// a name, which can be an operator (`+`, `::`), and not a lone `=`. The
// upstream has no first two choices and no look ahead: a name before an
// `=` with no space ("f=1") ends before it, and no name starts with `=`
// and a letter or digit, so the `=` ends the declaration (the fix of
// `macos/scripts/bundle-highlight.py`).
@(private = "file")
name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	is_word_or_dollar :: #force_inline proc "contextless" (b: u8) -> bool {
		return is_word(b) || b == '$'
	}
	if at >= len(text) || is_digit(text[at]) || not_in_name(text[at]) {
		return at, false
	}
	if text[at] == '=' && at + 1 < len(text) && is_word_or_dollar(text[at + 1]) {
		return at, false
	}
	if is_word_or_dollar(text[at]) {
		run := at + 1
		for run < len(text) && is_word_or_dollar(text[run]) {
			run += 1
		}
		if run < len(text) && text[run] == '=' && text[run - 1] != '_' {
			return run, true
		}
	}
	first := char_length(text, at)
	end = at + first
	for end < len(text) && !not_in_name(text[end]) {
		end += 1
	}
	if end > at + first {
		return end, true
	}
	if text[at] == '=' {
		return at, false
	}
	return end, true
}

// `(?=[:={\[(\n;])`: the place before one of these bytes, with no length.
@(private = "file")
before_method_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	switch text[at] {
	case ':', '=', '{', '[', '(', '\n', ';':
		return at, true
	}
	return at, false
}

// `^\s*`, a word, and `\s+`: the first three pieces of the start of
// `EXTENSION` and of `END`, as groups 1 to 3. The end of the spaces.
@(private = "file")
line_word_spaces :: proc(text: string, at: int, m: ^Match, word: string) -> (end: int, ok: bool) {
	if !at_line_start(text, at) {
		return at, false
	}
	start := line_spaces_end(text, at, m)
	if !has_at(text, start, word) {
		return at, false
	}
	after := start + len(word)
	end = skip_spaces(text, after)
	if end == after {
		return at, false
	}
	m.groups[1] = {at, start}
	m.groups[2] = {start, after}
	m.groups[3] = {after, end}
	return end, true
}

// The list `[/^\s*/, 'extension', /\s+(?=[[(])/]`
@(private = "file")
extension_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	// The lines of a run of white space reach the same word: no match
	// at one is no match at each.
	owner := rawptr(extension_begin)
	if _, _, known := memo_get(m, owner, text, at); known {
		return at, false
	}
	end, ok = line_word_spaces(text, at, m, "extension")
	if !ok {
		return at, false
	}
	if end >= len(text) || (text[end] != '[' && text[end] != '(') {
		m.work += end - m.groups[3][0]
		memo_set(m, owner, text, at, m.groups[2][0] + 1, at, false)
		return at, false
	}
	return end, true
}

// The list `[/^\s*/, /end/, /\s+/, /(extension\b)?/]`
@(private = "file")
end_marker_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end, ok = line_word_spaces(text, at, m, "end")
	if !ok {
		return at, false
	}
	m.groups[4] = {-1, -1}
	if has_at(text, end, "extension") && word_boundary(text, end + len("extension")) {
		m.groups[4] = {end, end + len("extension")}
		end += len("extension")
	}
	return end, true
}

// `\.inline\b`
@(private = "file")
dot_inline :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, ".inline") || !word_boundary(text, at + len(".inline")) {
		return at, false
	}
	return at + len(".inline"), true
}

// `\binline(?=\s)`
@(private = "file")
inline_word :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "inline") || !word_boundary(text, at) || space_length(text, at + len("inline")) == 0 {
		return at, false
	}
	return at + len("inline"), true
}

// The list `[/\(\s*/, /using/, /\s+(?!\))/]`. The spaces after the word
// give back one space when a `)` is after all of them.
@(private = "file")
using_param_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '(' {
		return at, false
	}
	word := skip_spaces(text, at + 1)
	if !has_at(text, word, "using") {
		m.work += word - at
		return at, false
	}
	after := word + len("using")
	end = skip_spaces(text, after)
	if end < len(text) && text[end] == ')' {
		// The last space, which can be more than one byte.
		last := after
		for last < end {
			n := space_length(text, last)
			if last + n == end {
				break
			}
			last += n
		}
		end = last
	}
	if end == after {
		m.work += end - at
		return at, false
	}
	m.groups[1] = {at, word}
	m.groups[2] = {word, after}
	m.groups[3] = {after, end}
	return end, true
}

// `[^\S\n\r\u2028\u2029]*` from a place: where the white space of the
// line ends.
@(private = "file")
skip_line_spaces :: proc "contextless" (text: string, at: int) -> int {
	end := at
	for {
		n := space_length(text, end)
		if n == 0 || line_end_length(text, end) > 0 {
			return end
		}
		end += n
	}
}

// The list `['//>', /\s+/, /using/, /\s+/, /\S+/]`: a directive of the
// command line tool. The spaces do not end a line, which the upstream
// lets them do (the fix of `macos/scripts/bundle-highlight.py`).
@(private = "file")
using_directive_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "//>") {
		return at, false
	}
	word := skip_line_spaces(text, at + 3)
	if word == at + 3 || !has_at(text, word, "using") {
		m.work += word - at
		return at, false
	}
	after := word + len("using")
	value := skip_line_spaces(text, after)
	end = non_spaces_end(text, value)
	if value == after || end == value {
		m.work += value - at
		return at, false
	}
	m.groups[1] = {at, at + 3}
	m.groups[2] = {at + 3, word}
	m.groups[3] = {word, after}
	m.groups[4] = {after, value}
	m.groups[5] = {value, end}
	return end, true
}

scala :: proc(shared: ^Common) -> ^Mode {
	// Block comments nest ("/* a /* b */ c */"), as in the grammar of
	// Rust; the upstream uses `C_BLOCK_COMMENT_MODE` (the fix of
	// `macos/scripts/bundle-highlight.py`).
	BLOCK_COMMENT := COMMENT(lit("/*"), lit("*/"))
	BLOCK_COMMENT.contains = concat(list(SELF), BLOCK_COMMENT.contains)
	SPACE_FIRST := set("\\s")
	ANNOTATION := mode({scope = {.Meta}, begin = {match = at_letters, first = set("@")}})

	// used in strings for escaping/interpolation/substitution
	SUBST := mode(
		{
			scope = {.Subst},
			variants = variants({begin = {match = subst_variable, first = set("$")}}, {begin = lit("${"), end = lit("}")}),
		},
	)

	STRING := mode(
		{
			scope = {.String},
			variants = variants(
				{begin = lit(`"""`), end = {match = three_quotes_or_more, first = set(`"`)}},
				{begin = lit(`"`), end = lit(`"`), illegal = lit("\n"), contains = list(shared.BACKSLASH_ESCAPE)},
				// Before the one with one quote, which the upstream tries first
				// and which ends at the second quote of `s"""` (the fix of
				// `macos/scripts/bundle-highlight.py`).
				{
					scope = {.String},
					begin = {match = prefixed_triple_quote, first = set("a-z")},
					end = {match = three_quotes_or_more, first = set(`"`)},
					contains = list(SUBST),
				},
				{
					begin = {match = prefixed_quote, first = set("a-z")},
					end = lit(`"`),
					illegal = lit("\n"),
					contains = list(shared.BACKSLASH_ESCAPE, SUBST),
				},
			),
		},
	)

	TYPE := mode({scope = {.Type}, begin = {match = type_name, before = .Word, first = set("A-Z")}})

	NAME_FIRST := ANY
	NAME_FIRST.end = false
	for b in transmute([]u8)string("0123456789" + NAME_STOP) {
		NAME_FIRST.bytes[b >> 6] &~= 1 << uint(b & 63)
	}
	NAME := mode({scope = {.Title}, begin = {match = name, first = NAME_FIRST}})

	CLASS := mode(
		{
			scope = {.Class},
			begin_keywords = "class object trait type",
			end = one_of(":={[\n;"),
			flags = {.Exclude_End},
			contains = list(
				shared.C_LINE_COMMENT_MODE,
				BLOCK_COMMENT,
				mode({begin_keywords = "extends with"}),
				mode(
					{
						begin = lit("["),
						end = lit("]"),
						flags = {.Exclude_Begin, .Exclude_End},
						contains = list(TYPE, shared.C_LINE_COMMENT_MODE, BLOCK_COMMENT),
					},
				),
				mode(
					{
						scope = {.Params},
						begin = lit("("),
						end = lit(")"),
						flags = {.Exclude_Begin, .Exclude_End},
						contains = list(TYPE, shared.C_LINE_COMMENT_MODE, BLOCK_COMMENT),
					},
				),
				NAME,
			),
		},
	)

	METHOD := mode(
		{
			scope = {.Function},
			begin_keywords = "def",
			end = {match = before_method_end, first = set(":={[(\n;")},
			contains = list(NAME),
		},
	)

	EXTENSION := mode(
		{
			begin = {match = extension_begin, before = .Line, first = either_first(SPACE_FIRST, set("e")), groups = 3},
			begin_scopes = scopes({}, {.Keyword}, {}),
		},
	)

	END := mode(
		{
			begin = {match = end_marker_begin, before = .Line, first = either_first(SPACE_FIRST, set("e")), groups = 4},
			begin_scopes = scopes({}, {.Keyword}, {}, {.Keyword}),
		},
	)

	// TODO: use negative look-behind in future
	//       /(?<!\.)\binline(?=\s)/
	DOT_INLINE := mode({begin = {match = dot_inline, first = set(".")}})
	INLINE := mode({begin = {match = inline_word, before = .Word, first = set("i")}, keywords = keywords({scope = {.Keyword}, words = words("inline")})})

	USING_PARAM_CLAUSE := mode({begin = {match = using_param_begin, first = set("("), groups = 3}, begin_scopes = scopes({}, {.Keyword}, {})})

	// glob all non-whitespace characters as a "string"
	// sourced from https://github.com/scala/docs.scala-lang/pull/2845
	DIRECTIVE_VALUE := mode({scope = {.String}, begin = {match = non_spaces, first = non_space_first()}})

	// directives
	// sourced from https://github.com/scala/docs.scala-lang/pull/2845
	USING_DIRECTIVE := mode(
		{
			begin = {match = using_directive_begin, first = set("/"), groups = 5},
			begin_scopes = scopes({.Comment}, {}, {.Keyword}, {}, {.Type}),
			end = LINE_END,
			contains = list(DIRECTIVE_VALUE),
		},
	)

	return mode(
		{
			keywords = keywords({scope = {.Literal}, words = KEYWORDS_LITERAL[:]}, {scope = {.Keyword}, words = KEYWORDS_KEYWORD[:]}),
			contains = list(
				USING_DIRECTIVE,
				shared.C_LINE_COMMENT_MODE,
				BLOCK_COMMENT,
				STRING,
				TYPE,
				METHOD,
				CLASS,
				shared.C_NUMBER_MODE,
				EXTENSION,
				END,
				DOT_INLINE,
				INLINE,
				USING_PARAM_CLAUSE,
				ANNOTATION,
			),
		},
	)
}
