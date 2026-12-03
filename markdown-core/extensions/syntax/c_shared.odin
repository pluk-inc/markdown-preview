// What the grammars of C and of C++ share. The upstream has no file for
// it: `src/languages/c.js` and `src/languages/cpp.js` each write the same
// expressions and the same modes again. Here they are one time, with the
// names that the two files give them; what differs between the two (the
// keywords, the numbers, the types) is given by each grammar.
package syntax

// `(u8?|U|L)?` and then `word`: where `word` starts; -1 for none. The
// choices are tried in the order of the expression.
@(private = "file")
after_prefix :: proc "contextless" (text: string, at: int, word: string) -> int {
	if has_at(text, at, "u8") && has_at(text, at + 2, word) {
		return at + 2
	}
	if at < len(text) && (text[at] == 'u' || text[at] == 'U' || text[at] == 'L') && has_at(text, at + 1, word) {
		return at + 1
	}
	return has_at(text, at, word) ? at : -1
}

// `(u8?|U|L)?"`
@(private = "file")
string_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	quote := after_prefix(text, at, `"`)
	if quote < 0 {
		return at, false
	}
	m.groups[1] = quote > at ? {at, quote} : {-1, -1}
	return quote + 1, true
}

// `(u8?|U|L)?'(` `CHARACTER_ESCAPES` `|.)`, where `CHARACTER_ESCAPES` is
// `\\(x[0-9A-Fa-f]{2}|u[0-9A-Fa-f]{4,8}|[0-7]{3}|\S)`:
// \\ \x \xFF ⠷ 23747 \374
@(private = "file")
character_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	quote := after_prefix(text, at, "'")
	if quote < 0 {
		return at, false
	}
	first := quote + 1
	if first + 1 < len(text) && text[first] == '\\' {
		escape := first + 1
		digits := escape + 1
		switch {
		case text[escape] == 'x' && digits + 1 < len(text) && is_hex(text[digits]) && is_hex(text[digits + 1]):
			return digits + 2, true
		case text[escape] == 'u':
			for digits < len(text) && digits < escape + 9 && is_hex(text[digits]) {
				digits += 1
			}
			if digits - escape - 1 >= 4 {
				return digits, true
			}
		}
		octal := escape
		for octal < len(text) && octal < escape + 3 && text[octal] >= '0' && text[octal] <= '7' {
			octal += 1
		}
		if octal == escape + 3 {
			return octal, true
		}
		if space_length(text, escape) == 0 {
			return escape + char_length(text, escape), true
		}
	}
	n := dot_length(text, first)
	return first + n, n > 0
}

// `[^()\\\s"]{0,16}` from a place: where it ends. The expression counts
// units of UTF-16, of which a character of four bytes has two.
@(private = "file")
delimiter_end :: proc "contextless" (text: string, at: int) -> int {
	end := at
	units := 0
	for end < len(text) {
		b := text[end]
		if b == '(' || b == ')' || b == '\\' || b == '"' || space_length(text, end) > 0 {
			break
		}
		n := char_length(text, end)
		units += n == 4 ? 2 : 1
		if units > 16 {
			break
		}
		end += n
	}
	return end
}

// `(?:u8?|U|L)?R"([^()\\\s"]{0,16})\(`
@(private = "file")
raw_string_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	letter := after_prefix(text, at, `R"`)
	if letter < 0 {
		return at, false
	}
	end = delimiter_end(text, letter + 2)
	if end >= len(text) || text[end] != '(' {
		return at, false
	}
	m.groups[1] = {letter + 2, end}
	return end + 1, true
}

// `\)([^()\\\s"]{0,16})"`
@(private = "file")
raw_string_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != ')' {
		return at, false
	}
	end = delimiter_end(text, at + 1)
	if end >= len(text) || text[end] != '"' {
		return at, false
	}
	m.groups[1] = {at + 1, end}
	return end + 1, true
}

// `#\s*include\b`
@(private = "file")
include_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '#' {
		return at, false
	}
	word := skip_spaces(text, at + 1)
	if !has_at(text, word, "include") || (word + 7 < len(text) && is_word(text[word + 7])) {
		m.work += word - at
		return at, false
	}
	return word + 7, true
}

// `#\s*[a-z]+\b`
c_directive_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '#' {
		return at, false
	}
	word := skip_spaces(text, at + 1)
	end = word
	for end < len(text) && text[end] >= 'a' && text[end] <= 'z' {
		end += 1
	}
	if end == word || (end < len(text) && is_word(text[end])) {
		m.work += end - at
		return at, false
	}
	return end, true
}

// `<.*?>`: to the first ">" of the line. With none in the rest of the
// line, each "<" of that rest has the same answer, which is kept.
c_header_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '<' {
		return at, false
	}
	owner := rawptr(c_header_name)
	if _, _, known := memo_get(m, owner, text, at); known {
		return at, false
	}
	end = at + 1
	for end < len(text) && text[end] != '>' {
		if line_end_length(text, end) > 0 {
			break
		}
		end += 1
	}
	if end < len(text) && text[end] == '>' {
		return end + 1, true
	}
	memo_set(m, owner, text, at, end, at, false)
	return at, false
}

// `\b[a-z\d_]*_t\b`: a name of small letters, digits and "_" that ends
// with "_t".
c_primitive_type :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	part :: #force_inline proc "contextless" (b: u8) -> bool {
		return (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') || b == '_'
	}
	if at >= len(text) || !part(text[at]) || (at > 0 && is_word(text[at - 1])) {
		return at, false
	}
	end = at + 1
	for end < len(text) && part(text[end]) {
		end += 1
	}
	if end - at < 2 || text[end - 2] != '_' || text[end - 1] != 't' || (end < len(text) && is_word(text[end])) {
		return at, false
	}
	return end, true
}

@(private = "file")
name_start :: #force_inline proc "contextless" (text: string, at: int) -> bool {
	return at < len(text) && (is_letter(text[at]) || text[at] == '_')
}

// The optional `NAMESPACE_RE` (`[a-zA-Z_]\w*::`) and the `IDENT_RE` of
// the shared modes, from a place: where they end; -1 for none.
@(private = "file")
title_end :: proc "contextless" (text: string, at: int) -> int {
	if !name_start(text, at) {
		return -1
	}
	end := word_end(text, at)
	if has_at(text, end, "::") && end + 2 < len(text) && is_letter(text[end + 2]) {
		return word_end(text, end + 2)
	}
	return is_letter(text[at]) ? end : -1
}

// The start of `TITLE_MODE`: the optional `NAMESPACE_RE` and `IDENT_RE`.
c_title :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = title_end(text, at)
	return end >= 0 ? end : at, end >= 0
}

// `FUNCTION_TITLE` from a place: the optional `NAMESPACE_RE`, `IDENT_RE`
// and `\s*\(`. Where it ends; -1 for none, and then `read` is the place
// that it read to.
@(private = "file")
function_title_end :: proc "contextless" (text: string, at: int) -> (end: int, read: int) {
	name := title_end(text, at)
	if name < 0 {
		return -1, name_start(text, at) ? word_end(text, at) : at
	}
	paren := skip_spaces(text, name)
	if paren < len(text) && text[paren] == '(' {
		return paren + 1, paren
	}
	return -1, paren
}

// `FUNCTION_TITLE`. It has no boundary before it, so it is tried at each
// character of a name; the answer is the same at each letter of the
// name, and it is kept for the name.
c_function_title :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !name_start(text, at) {
		return at, false
	}
	owner := rawptr(c_function_title)
	letter := text[at] != '_'
	if letter {
		if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
			return kept_ok ? kept_end : at, kept_ok
		}
	}
	read: int
	end, read = function_title_end(text, at)
	ok = end >= 0
	if letter {
		memo_set(m, owner, text, at, word_end(text, at), end, ok)
	} else if !ok {
		m.work += read - at
	}
	return ok ? end : at, ok
}

// `MAX_FUNCTION_TYPE_TOKENS`.
// Bounded on purpose: an unbounded quantifier here consumes an arbitrarily
// long run of words, and when no function title follows it the engine retries
// the title at every token boundary of that run - quadratic in the size of
// the document.
@(private = "file")
MAX_FUNCTION_TYPE_TOKENS :: 12

// `FUNCTION_TYPE_RE` from a place:
// `(decltype\(auto\)|` the optional `NAMESPACE_RE` `[a-zA-Z_]\w*` and
// the optional `TEMPLATE_ARGUMENT_RE` (`<[^<>]+>`) `)`, and in C++
// `(?!struct)` before it. Where it ends; -1 for none. Each part can end
// at one place only: what comes after a type is never a character of a
// name.
@(private = "file")
function_type_end :: proc "contextless" (text: string, at: int, no_struct: bool) -> int {
	if no_struct && has_at(text, at, "struct") {
		return -1
	}
	if has_at(text, at, "decltype(auto)") {
		return at + 14
	}
	if !name_start(text, at) {
		return -1
	}
	end := word_end(text, at)
	if has_at(text, end, "::") && name_start(text, end + 2) {
		end = word_end(text, end + 2)
	}
	if end < len(text) && text[end] == '<' {
		close := end + 1
		for close < len(text) && text[close] != '<' && text[close] != '>' {
			close += 1
		}
		if close >= len(text) || text[close] != '>' || close == end + 1 {
			return -1
		}
		end = close + 1
	}
	return end
}

// The start of `FUNCTION_DECLARATION`:
// `(` `FUNCTION_TYPE_RE` `[\*&\s]+){1,12}` `FUNCTION_TITLE`: one to
// twelve types, and the name of a function with "(" after it. The
// pattern with a word ("struct") is the one of C++. The engine gives the
// match back to the mode, so only whether there is one matters, and not
// where it ends.
//
// It has no boundary before it, so it is tried at each character of a
// name. The answer is the same there as at the start of the name, but
// where the rest of the name is "struct..." or "decltype(auto)", which
// are read first; it is kept for the name.
c_function_declaration :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !name_start(text, at) {
		return at, false
	}
	no_struct := len(m.pattern.words) > 0
	if no_struct && has_at(text, at, "struct") {
		return at, false
	}
	owner := rawptr(c_function_declaration)
	kept := !has_at(text, at, "decltype(auto)")
	if kept {
		if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
			return kept_ok ? kept_end : at, kept_ok
		}
	}
	end = at
	for _ in 0 ..< MAX_FUNCTION_TYPE_TOKENS {
		type := function_type_end(text, end, no_struct)
		if type < 0 {
			break
		}
		next := type
		for next < len(text) {
			if text[next] == '*' || text[next] == '&' {
				next += 1
			} else if n := space_length(text, next); n > 0 {
				next += n
			} else {
				break
			}
		}
		if next == type {
			break
		}
		end = next
		if title, _ := function_title_end(text, end); title >= 0 {
			end = title
			ok = true
			break
		}
	}
	if !ok {
		// The work of the look is counted low: it is at most twelve types
		// from the start of each name.
		m.work += (end - at) / 8
	}
	if kept {
		memo_set(m, owner, text, at, word_end(text, at), end, ok)
	}
	return ok ? end : at, ok
}

// `[^\w\s\*&:<>.]`: the `illegal` of `FUNCTION_DECLARATION`.
@(private = "file")
function_illegal :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	b := text[at]
	switch b {
	case '*', '&', ':', '<', '>', '.':
		return at, false
	}
	if is_word(b) || space_length(text, at) > 0 {
		return at, false
	}
	return at + char_length(text, at), true
}

// The first bytes of `function_illegal`.
@(private = "file")
function_illegal_first :: proc() -> First {
	first := set("\\u")
	for b in u8(0) ..< 0x80 {
		switch b {
		case '*', '&', ':', '<', '>', '.', '\t' ..= '\r', ' ':
			continue
		}
		if !is_word(b) {
			first.bytes[b >> 6] |= 1 << uint(b & 63)
		}
	}
	return first
}

// The `IDENT_RE` of the shared modes and `::`. The answer is the same
// at each letter of a name, and it is kept for the name.
c_scope_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_letter(text[at]) {
		return at, false
	}
	owner := rawptr(c_scope_begin)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	name := word_end(text, at)
	ok = has_at(text, name, "::")
	end = name + 2
	memo_set(m, owner, text, at, name, end, ok)
	return ok ? end : at, ok
}

// `C_LINE_COMMENT_MODE` of the two grammars:
// added for historic reasons because the `C_LINE_COMMENT_MODE` of the shared modes does
// not include such support nor can we be sure all the grammars depending
// on it would desire this behavior
c_line_comment_mode :: proc() -> ^Mode {
	return COMMENT(lit("//"), LINE_END, mode({begin = lit("\\\n")}))
}

// `STRINGS`.
c_strings :: proc(shared: ^Common) -> ^Mode {
	// https://en.cppreference.com/w/cpp/language/string_literal
	// a d-char-sequence never contains parentheses, backslashes or whitespace;
	// quotes are excluded as well so the closing delimiter cannot swallow the
	// quote that actually terminates the literal
	raw := END_SAME_AS_BEGIN(
		mode({begin = {match = raw_string_begin, first = set("uULR"), groups = 1}, end = {match = raw_string_end, first = set(")"), groups = 1}}),
	)
	return mode(
		{
			scope = {.String},
			variants = variants(
				{begin = {match = string_begin, first = set("uUL\""), groups = 1}, end = lit(`"`), illegal = lit("\n"), contains = list(shared.BACKSLASH_ESCAPE)},
				{begin = {match = character_begin, first = set("uUL'"), groups = 3}, end = lit("'"), illegal = {match = c_dot, first = ANY}},
				raw^,
			),
		},
	)
}

// `.`: a character that is not the end of a line.
c_dot :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	n := dot_length(text, at)
	return at + n, n > 0
}

// `PREPROCESSORS`: `PREPROCESSOR_INCLUDE` and `PREPROCESSOR`, whose
// keywords are `directives`.
c_preprocessors :: proc(shared: ^Common, STRINGS, C_LINE_COMMENT_MODE: ^Mode, directives: []string) -> []^Mode {
	// `#include` is the only preprocessor directive that takes an angle-bracket
	// quoted header (`#include <header>`). Scoping that rule to `#include` keeps
	// the greedy `<...>` match from eating a `>` that belongs to the body of
	// another directive (e.g. `#define what do { cout << ">"; } while (0)`),
	// which would otherwise leave an unbalanced `"` and break highlighting for
	// the rest of the file.
	PREPROCESSOR_INCLUDE := mode(
		{
			scope = {.Meta},
			begin = {match = include_begin, first = set("#")},
			end = LINE_END,
			keywords = keywords({scope = {.Keyword}, words = words("include")}),
			contains = list(
				// the `\` at the end of a line signaling continuation
				mode({begin = lit("\\\n")}),
				STRINGS,
				mode({scope = {.String}, begin = {match = c_header_name, first = set("<")}}),
				C_LINE_COMMENT_MODE,
				shared.C_BLOCK_COMMENT_MODE,
			),
		},
	)
	PREPROCESSOR := mode(
		{
			scope = {.Meta},
			begin = {match = c_directive_begin, first = set("#")},
			end = LINE_END,
			keywords = keywords({scope = {.Keyword}, words = directives}),
			contains = list(
				mode({begin = lit("\\\n")}),
				// A copy of `STRINGS` (`inherit` with the same scope).
				new_clone(STRINGS^),
				C_LINE_COMMENT_MODE,
				shared.C_BLOCK_COMMENT_MODE,
			),
		},
	)
	return list(PREPROCESSOR_INCLUDE, PREPROCESSOR)
}

// `EXPRESSION_CONTEXT`:
// This mode covers expression context where we can't expect a function
// definition and shouldn't highlight anything that looks like one:
// `return some()`, `else if()`, `(x*sum(1, 2))`
c_expression_context :: proc(KEYWORDS: ^Keywords, EXPRESSION_CONTAINS: []^Mode) -> ^Mode {
	return mode(
		{
			variants = variants(
				{begin = lit("="), end = lit(";")},
				{begin = lit("("), end = lit(")")},
				{begin_keywords = "new throw return else", end = lit(";")},
			),
			keywords = KEYWORDS,
			contains = concat(
				EXPRESSION_CONTAINS,
				list(mode({begin = lit("("), end = lit(")"), keywords = KEYWORDS, contains = concat(EXPRESSION_CONTAINS, list(SELF))})),
			),
		},
	)
}

// The parameters of `FUNCTION_DECLARATION`.
c_params :: proc(shared: ^Common, KEYWORDS: ^Keywords, C_LINE_COMMENT_MODE, STRINGS, NUMBERS, TYPES: ^Mode) -> ^Mode {
	return mode(
		{
			scope = {.Params},
			begin = lit("("),
			end = lit(")"),
			keywords = KEYWORDS,
			contains = list(
				C_LINE_COMMENT_MODE,
				shared.C_BLOCK_COMMENT_MODE,
				STRINGS,
				NUMBERS,
				TYPES,
				// Count matching parentheses.
				mode(
					{
						begin = lit("("),
						end = lit(")"),
						keywords = KEYWORDS,
						contains = list(SELF, C_LINE_COMMENT_MODE, shared.C_BLOCK_COMMENT_MODE, STRINGS, NUMBERS, TYPES),
					},
				),
			),
		},
	)
}

// The patterns of `FUNCTION_DECLARATION` that the two grammars write the
// same: its start (with `no_struct` the one of C++), its end, and its
// `illegal`.
c_function_declaration_patterns :: proc(no_struct: bool) -> (begin, end, illegal: Pattern) {
	begin = Pattern{match = c_function_declaration, first = set("a-zA-Z_"), words = no_struct ? one("struct") : nil, groups = 2}
	return begin, one_of("{;="), Pattern{match = function_illegal, first = function_illegal_first()}
}
