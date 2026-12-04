// The grammar of C#: a port of `src/languages/csharp.js` of the
// upstream.
package syntax

import "core:strings"

@(private = "file")
BUILT_IN_KEYWORDS := [?]string {
	"bool", "byte", "char", "decimal", "delegate", "double", "dynamic", "enum", "float", "int",
	"long", "nint", "nuint", "object", "sbyte", "short", "string", "ulong", "uint", "ushort",
}

@(private = "file")
FUNCTION_MODIFIERS := [?]string {
	"public", "private", "protected", "static", "internal", "protected", "abstract", "async",
	"extern", "override", "unsafe", "virtual", "new", "sealed", "partial",
}

@(private = "file")
LITERAL_KEYWORDS := [?]string {
	"default", "false", "null", "true",
}

@(private = "file")
NORMAL_KEYWORDS := [?]string {
	"abstract", "as", "base", "break", "case", "catch", "class", "const", "continue", "do", "else",
	"event", "explicit", "extern", "finally", "fixed", "for", "foreach", "goto", "if", "implicit",
	"in", "interface", "internal", "is", "lock", "namespace", "new", "operator", "out", "override",
	"params", "private", "protected", "public", "readonly", "record", "ref", "return", "scoped",
	"sealed", "sizeof", "stackalloc", "static", "struct", "switch", "this", "throw", "try", "typeof",
	"unchecked", "unsafe", "using", "virtual", "void", "volatile", "while",
}

@(private = "file")
CONTEXTUAL_KEYWORDS := [?]string {
	"add", "alias", "and", "ascending", "args", "async", "await", "by", "descending", "dynamic",
	"equals", "file", "from", "get", "global", "group", "init", "into", "join", "let", "nameof",
	"not", "notnull", "on", "or", "orderby", "partial", "record", "remove", "required", "scoped",
	"select", "set", "unmanaged", "value|0", "var", "when", "where", "with", "yield",
}

@(private = "file")
PREPROCESSOR_KEYWORDS := [?]string {
	"if", "else", "elif", "endif", "define", "undef", "warning", "error", "line", "region", "endregion",
	"pragma", "checksum",
}

// `[a-zA-Z](\.?\w)*`: a title, which can have dots in it.
@(private = "file")
title :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_letter(text[at]) {
		return at, false
	}
	end = at + 1
	for end < len(text) {
		if is_word(text[end]) {
			end += 1
		} else if text[end] == '.' && end + 1 < len(text) && is_word(text[end + 1]) {
			end += 2
		} else {
			break
		}
	}
	return end, true
}

// `DIGITS`: `\d(_*\d)*`, `_` separators sit between digits. Where it
// ends; the place itself for none.
@(private = "file")
digits_end :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) || !is_digit(text[at]) {
		return at
	}
	return more_digit_runs_end(text, at + 1, .Decimal)
}

// `INTEGER_SUFFIX`: `([uU][lL]?|[lL][uU]?)?`, and with `real`
// `REAL_SUFFIX`: `([fFdDmM]|[uU][lL]?|[lL][uU]?)?`. Where it ends.
@(private = "file")
suffix_end :: proc "contextless" (text: string, at: int, real := false) -> int {
	if at >= len(text) {
		return at
	}
	second: u8
	switch text[at] {
	case 'f', 'F', 'd', 'D', 'm', 'M':
		return real ? at + 1 : at
	case 'u', 'U':
		second = 'l'
	case 'l', 'L':
		second = 'u'
	case:
		return at
	}
	if at + 1 < len(text) && lower(text[at + 1]) == second {
		return at + 2
	}
	return at + 1
}

// `(-?)\b` before a "0" or a digit: the place after the sign, when there
// is a boundary there. After a sign there is one.
@(private = "file")
signed_start :: #force_inline proc "contextless" (text: string, at: int) -> (start: int, ok: bool) {
	if at < len(text) && text[at] == '-' {
		return at + 1, at + 1 < len(text) && is_digit(text[at + 1])
	}
	return at, at < len(text) && is_digit(text[at]) && word_boundary(text, at)
}

// `\b0[bB]_*[01](_*[01])*` and `INTEGER_SUFFIX`
@(private = "file")
number_binary :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 2 >= len(text) || text[at] != '0' || lower(text[at + 1]) != 'b' || !word_boundary(text, at) {
		return at, false
	}
	digits := more_digit_runs_end(text, at + 2, .Binary)
	if digits == at + 2 {
		return at, false
	}
	return suffix_end(text, digits), true
}

// `(-?)\b0[xX]_*[a-fA-F0-9](_*[a-fA-F0-9])*` and `INTEGER_SUFFIX`
@(private = "file")
number_hex :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	start, found := signed_start(text, at)
	if !found || start + 2 >= len(text) || text[start] != '0' || lower(text[start + 1]) != 'x' {
		return at, false
	}
	digits := more_digit_runs_end(text, start + 2, .Hex)
	if digits == start + 2 {
		return at, false
	}
	m.groups[1] = {at, start}
	return suffix_end(text, digits), true
}

// `(-?)(\b` `DIGITS` `(\.(` `DIGITS` `)?)?|\.` `DIGITS` `)([eE][-+]?` `DIGITS` `)?`
// and `REAL_SUFFIX`
@(private = "file")
number_decimal :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	start := at
	if start < len(text) && text[start] == '-' {
		start += 1
	}
	if start >= len(text) {
		return at, false
	}
	if is_digit(text[start]) {
		if start == at && !word_boundary(text, at) {
			return at, false
		}
		end = digits_end(text, start)
		if end < len(text) && text[end] == '.' {
			end = digits_end(text, end + 1)
		}
	} else if text[start] == '.' {
		end = digits_end(text, start + 1)
		if end == start + 1 {
			return at, false
		}
	} else {
		return at, false
	}
	if end < len(text) && (text[end] == 'e' || text[end] == 'E') {
		exponent := end + 1
		if exponent < len(text) && (text[exponent] == '-' || text[exponent] == '+') {
			exponent += 1
		}
		if last := digits_end(text, exponent); last > exponent {
			end = last
		}
	}
	m.groups[1] = {at, start}
	return suffix_end(text, end, real = true), true
}

// `"""("*)(?!")(.|\n)*?"""\1`: a raw string, from three quotes or more
// to the first run of as many quotes. The text of it has no end of a
// line other than the line feed. The start is all the quotes of a run,
// so the end of the run is the same for each place in it, and it is
// kept.
@(private = "file")
raw_string :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, `"""`) {
		return at, false
	}
	owner := rawptr(raw_string)
	run, _, known := memo_get(m, owner, text, at)
	if !known {
		run = at + 3
		for run < len(text) && text[run] == '"' {
			run += 1
		}
		memo_set(m, owner, text, at, run, run, true)
	}
	quotes := run - at
	i := run
	for i < len(text) {
		if text[i] == '"' {
			after := i + 1
			for after < len(text) && text[after] == '"' {
				after += 1
			}
			if after - i >= quotes {
				m.groups[1] = {at + 3, run}
				return i + quotes, true
			}
			i = after
			continue
		}
		if text[i] != '\n' && line_end_length(text, i) > 0 {
			break
		}
		i += 1
	}
	// The work of the look is counted low, as it only compares bytes.
	m.work += (i - at) / 16
	return at, false
}

// `[^\s:,]` and `[^\s:]`: a character that is no white space and none
// of the bytes of the word of the pattern.
@(private = "file")
not_space_or :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || space_length(text, at) > 0 {
		return at, false
	}
	for b in transmute([]u8)m.pattern.words[0] {
		if text[at] == b {
			return at, false
		}
	}
	return at + char_length(text, at), true
}

// `^\s*\[(?=[\w])`: the bracket of an attribute, as the first of a line
// that is no white space. The answer is the same at each place of a run
// of white space (where a line starts), and it is kept for the run.
@(private = "file")
attribute_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !at_line_start(text, at) {
		return at, false
	}
	bracket := at
	if space_length(text, at) > 0 {
		owner := rawptr(attribute_begin)
		if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
			return kept_ok ? kept_end : at, kept_ok
		}
		bracket = skip_spaces(text, at)
		ok = bracket + 1 < len(text) && text[bracket] == '[' && is_word(text[bracket + 1])
		memo_set(m, owner, text, at, bracket, bracket + 1, ok)
		return ok ? bracket + 1 : at, ok
	}
	if bracket + 1 < len(text) && text[bracket] == '[' && is_word(text[bracket + 1]) {
		return bracket + 1, true
	}
	return at, false
}

// `<` `IDENT_RE` `(\s*,\s*` `IDENT_RE` `)*>` of `TYPE_IDENT_RE`, at a
// "<": where it ends; -1 for none.
@(private = "file")
type_arguments_end :: proc "contextless" (text: string, at: int) -> int {
	end := ident_re_end(text, at + 1)
	if end < 0 {
		return -1
	}
	for {
		comma := skip_spaces(text, end)
		if comma >= len(text) || text[comma] != ',' {
			break
		}
		next := ident_re_end(text, skip_spaces(text, comma + 1))
		if next < 0 {
			break
		}
		end = next
	}
	return end < len(text) && text[end] == '>' ? end + 1 : -1
}

// What is after the name of a type in `(` `TYPE_IDENT_RE` `\s+)`: the
// rest of `TYPE_IDENT_RE`, which is `(<` names `>)?(\[\])?`, and the
// white space. Where it ends; -1 for none. The arguments and the
// brackets are not a choice: when the text has one of them, there is no
// white space in its place.
@(private = "file")
after_type_name :: proc "contextless" (text: string, at: int) -> int {
	end := at
	if end < len(text) && text[end] == '<' {
		end = type_arguments_end(text, end)
		if end < 0 {
			return -1
		}
	}
	if has_at(text, end, "[]") {
		end += 2
	}
	next := skip_spaces(text, end)
	return next > end ? next : -1
}

// `<[^=]+>\s*\(` at a "<": the type parameters of a function, which is
// all the text to a ">" with a parenthesis after it, with no "=" in it.
// The text is read to the first such ">", or to the "=" (or the end of
// the text) when there is none, and the answer is kept: it is the same
// for each "<" before that place.
@(private = "file")
type_parameters :: proc(text: string, at: int, m: ^Match) -> bool {
	owner := rawptr(type_parameters)
	if _, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok
	}
	if at + 1 < len(text) && text[at + 1] == '=' {
		return false
	}
	i := at + 2
	for ; i < len(text) && text[i] != '='; i += 1 {
		if text[i] != '>' {
			continue
		}
		paren := skip_spaces(text, i + 1)
		if paren < len(text) && text[paren] == '(' {
			// For each "<" with one character or more before the ">".
			memo_set(m, owner, text, at, i - 1, i, true)
			return true
		}
	}
	m.work += (i - at) / 16
	memo_set(m, owner, text, at, min(i, len(text)), i, false)
	return false
}

// `\s*(<[^=]+>\s*)?\(` after the name of a function.
@(private = "file")
after_function_name :: proc(text: string, at: int, m: ^Match) -> bool {
	next := skip_spaces(text, at)
	if next >= len(text) {
		return false
	}
	switch text[next] {
	case '(':
		return true
	case '<':
		return type_parameters(text, next, m)
	}
	return false
}

// `(` `TYPE_IDENT_RE` `\s+)+` `IDENT_RE` `\s*(<[^=]+>\s*)?\(`: a
// function with the type that it gives, and the words before the type.
// `TYPE_IDENT_RE` is `IDENT_RE` `(<` `IDENT_RE` `(\s*,\s*` `IDENT_RE` `)*>)?(\[\])?`.
//
// The mode gives its start back, so only whether there is a match is
// needed, and not where it ends. The text is a chain of names, each with
// white space after it; there is a match when one of the names after the
// first is the name of a function. With no match there is none at each
// place of the chain either (a later place has less of the same chain),
// which is kept.
@(private = "file")
function_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	owner := rawptr(function_begin)
	if _, _, known := memo_get(m, owner, text, at); known {
		return at, false
	}
	name := ident_re_end(text, at)
	if name < 0 {
		return at, false
	}
	for {
		next := after_type_name(text, name)
		if next < 0 {
			break
		}
		next_name := ident_re_end(text, next)
		if next_name < 0 {
			break
		}
		name = next_name
		if after_function_name(text, name, m) {
			return name, true
		}
	}
	memo_set(m, owner, text, at, name, at, false)
	return at, false
}

// `IDENT_RE` and `\s*(<[^=]+>\s*)?\(`: the name of the function. No
// match at a place of a word is no match at each place after it in the
// word, which is kept.
@(private = "file")
function_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	owner := rawptr(function_name)
	if _, _, known := memo_get(m, owner, text, at); known {
		return at, false
	}
	name := ident_re_end(text, at)
	if name < 0 {
		return at, false
	}
	if after_function_name(text, name, m) {
		return name, true
	}
	memo_set(m, owner, text, at, name, at, false)
	return at, false
}

// `\s*[{;=]`: the end of the head of a function. The answer is the same
// at each place of a run of white space, and it is kept for the run.
@(private = "file")
function_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	switch text[at] {
	case '{', ';', '=':
		return at + 1, true
	}
	if space_length(text, at) == 0 {
		return at, false
	}
	owner := rawptr(function_end)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	sign := skip_spaces(text, at)
	ok = sign < len(text) && (text[sign] == '{' || text[sign] == ';' || text[sign] == '=')
	memo_set(m, owner, text, at, sign, sign + 1, ok)
	return ok ? sign + 1 : at, ok
}

// `</?`
@(private = "file")
tag_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '<' {
		return at, false
	}
	return has_at(text, at + 1, "/") ? at + 2 : at + 1, true
}

// `@` and the `IDENT_RE` of the shared modes
@(private = "file")
at_identifier :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	end = ident_re_end(text, at + 1)
	return end >= 0 ? end : at, end >= 0
}

// Two lists of words as one (`A.concat(B)`), in the memory of the
// grammar.
@(private = "file")
concat_words :: proc(a, b: []string) -> []string {
	out := make([]string, len(a) + len(b))
	copy(out, a)
	copy(out[len(a):], b)
	return out
}

csharp :: proc(shared: ^Common) -> ^Mode {
	// `[{;=]`
	BODY_START := Pattern{match = either_words, first = set("{;="), words = words("{", ";", "=")}
	// Each byte, for a pattern that can start with any character.
	EACH_BYTE := First{bytes = {max(u64), max(u64), max(u64), max(u64)}}

	KEYWORDS := keywords(
		{scope = {.Keyword}, words = concat_words(NORMAL_KEYWORDS[:], CONTEXTUAL_KEYWORDS[:])},
		{scope = {.Built_In}, words = BUILT_IN_KEYWORDS[:]},
		{scope = {.Literal}, words = LITERAL_KEYWORDS[:]},
	)
	TITLE_MODE := mode(inherit(shared.TITLE_MODE^, {begin = {match = title, first = set("a-zA-Z")}}))
	// https://learn.microsoft.com/en-us/dotnet/csharp/language-reference/builtin-types/integral-numeric-types
	// https://learn.microsoft.com/en-us/dotnet/csharp/language-reference/builtin-types/floating-point-numeric-types
	// `_` separators sit between digits, and may also follow the `0x`/`0b` prefix
	NUMBERS := mode(
		{
			scope = {.Number},
			variants = variants(
				{begin = {match = number_binary, before = .Word, first = set("0"), groups = 2}},
				{begin = {match = number_hex, first = set("\\-0"), groups = 3}},
				{begin = {match = number_decimal, first = set("\\-\\d."), groups = 10}},
			),
		},
	)
	RAW_STRING := mode({scope = {.String}, begin = {match = raw_string, first = set(`"`), groups = 2}})
	DOUBLED_QUOTE := mode({begin = lit(`""`)})
	VERBATIM_STRING := mode({scope = {.String}, begin = lit(`@"`), end = lit(`"`), contains = list(DOUBLED_QUOTE)})
	VERBATIM_STRING_NO_LF := mode(inherit(VERBATIM_STRING^, {illegal = lit("\n")}))
	SUBST := mode({scope = {.Subst}, begin = lit("{"), end = lit("}"), keywords = KEYWORDS})
	SUBST_NO_LF := mode(inherit(SUBST^, {illegal = lit("\n")}))
	INTERPOLATED_STRING := mode(
		{
			scope = {.String},
			begin = lit(`$"`),
			end = lit(`"`),
			illegal = lit("\n"),
			contains = list(mode({begin = lit("{{")}), mode({begin = lit("}}")}), shared.BACKSLASH_ESCAPE, SUBST_NO_LF),
		},
	)
	INTERPOLATED_VERBATIM_STRING := mode(
		{
			scope = {.String},
			begin = lit(`$@"`),
			end = lit(`"`),
			contains = list(mode({begin = lit("{{")}), mode({begin = lit("}}")}), mode({begin = lit(`""`)}), SUBST),
		},
	)
	INTERPOLATED_VERBATIM_STRING_NO_LF := mode(
		inherit(
			INTERPOLATED_VERBATIM_STRING^,
			{illegal = lit("\n"), contains = list(mode({begin = lit("{{")}), mode({begin = lit("}}")}), mode({begin = lit(`""`)}), SUBST_NO_LF)},
		),
	)
	SUBST.contains = list(
		INTERPOLATED_VERBATIM_STRING,
		INTERPOLATED_STRING,
		VERBATIM_STRING,
		shared.APOS_STRING_MODE,
		shared.QUOTE_STRING_MODE,
		NUMBERS,
		shared.C_BLOCK_COMMENT_MODE,
	)
	SUBST_NO_LF.contains = list(
		INTERPOLATED_VERBATIM_STRING_NO_LF,
		INTERPOLATED_STRING,
		VERBATIM_STRING_NO_LF,
		shared.APOS_STRING_MODE,
		shared.QUOTE_STRING_MODE,
		NUMBERS,
		mode(inherit(shared.C_BLOCK_COMMENT_MODE^, {illegal = lit("\n")})),
	)
	STRING := mode(
		{
			variants = variants(
				RAW_STRING^,
				INTERPOLATED_VERBATIM_STRING^,
				INTERPOLATED_STRING^,
				VERBATIM_STRING^,
				shared.APOS_STRING_MODE^,
				shared.QUOTE_STRING_MODE^,
			),
		},
	)

	GENERIC_MODIFIER := mode({begin = lit("<"), end = lit(">"), contains = list(mode({begin_keywords = "in out"}), TITLE_MODE)})
	// prevents expressions like `@class` from incorrect flagging
	// `class` as a keyword
	AT_IDENTIFIER := mode({begin = {match = at_identifier, first = set("@")}})

	doc_comment := COMMENT(
		lit("///"),
		LINE_END,
		mode(
			{
				scope = {.Doctag},
				variants = variants(
					{begin = lit("///")},
					{begin = {match = either_words, first = set("<\\-"), words = words("<!--", "-->")}},
					{begin = {match = tag_begin, first = set("<")}, end = lit(">")},
				),
			},
		),
	)
	doc_comment.flags = {.Return_Begin}

	return mode(
		{
			keywords = KEYWORDS,
			illegal = lit("::"),
			contains = list(
				doc_comment,
				shared.C_LINE_COMMENT_MODE,
				shared.C_BLOCK_COMMENT_MODE,
				mode(
					{
						scope = {.Meta},
						begin = lit("#"),
						end = LINE_END,
						keywords = keywords({scope = {.Keyword}, words = PREPROCESSOR_KEYWORDS[:]}),
					},
				),
				STRING,
				NUMBERS,
				mode(
					{
						begin_keywords = "class interface",
						end = BODY_START,
						illegal = {match = not_space_or, first = EACH_BYTE, words = one(":,")},
						contains = list(
							mode({begin_keywords = "where class"}),
							TITLE_MODE,
							GENERIC_MODIFIER,
							shared.C_LINE_COMMENT_MODE,
							shared.C_BLOCK_COMMENT_MODE,
						),
					},
				),
				mode(
					{
						begin_keywords = "namespace",
						end = BODY_START,
						illegal = {match = not_space_or, first = EACH_BYTE, words = one(":")},
						contains = list(TITLE_MODE, shared.C_LINE_COMMENT_MODE, shared.C_BLOCK_COMMENT_MODE),
					},
				),
				mode(
					{
						begin_keywords = "record",
						end = BODY_START,
						illegal = {match = not_space_or, first = EACH_BYTE, words = one(":")},
						contains = list(TITLE_MODE, GENERIC_MODIFIER, shared.C_LINE_COMMENT_MODE, shared.C_BLOCK_COMMENT_MODE),
					},
				),
				// [Attributes("")]
				mode(
					{
						scope = {.Meta},
						begin = {match = attribute_begin, before = .Line, first = set("\\s[")},
						end = lit("]"),
						flags = {.Exclude_Begin, .Exclude_End},
						contains = list(mode({scope = {.String}, begin = lit(`"`), end = lit(`"`)})),
					},
				),
				// Expression keywords prevent 'keyword Name(...)' from being
				// recognized as a function definition
				mode({begin_keywords = "new return throw await else"}),
				mode(
					{
						scope = {.Function},
						begin = {match = function_begin, first = set("a-zA-Z"), groups = 5},
						end = {match = function_end, first = set("\\s{;=")},
						flags = {.Return_Begin, .Exclude_End},
						keywords = KEYWORDS,
						contains = list(
							// prevents these from being highlighted `title`
							mode({begin_keywords = strings.join(FUNCTION_MODIFIERS[:], " ")}),
							mode(
								{
									begin = {match = function_name, first = set("a-zA-Z"), groups = 1},
									flags = {.Return_Begin},
									contains = list(shared.TITLE_MODE, GENERIC_MODIFIER),
								},
							),
							mode({begin = lit("()")}),
							mode(
								{
									scope = {.Params},
									begin = lit("("),
									end = lit(")"),
									flags = {.Exclude_Begin, .Exclude_End},
									keywords = KEYWORDS,
									contains = list(STRING, NUMBERS, shared.C_BLOCK_COMMENT_MODE),
								},
							),
							shared.C_LINE_COMMENT_MODE,
							shared.C_BLOCK_COMMENT_MODE,
						),
					},
				),
				AT_IDENTIFIER,
			),
		},
	)
}
