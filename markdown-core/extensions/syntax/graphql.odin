// The grammar of GraphQL: a port of `src/languages/graphql.js` of the
// upstream. The grammar has no case.
package syntax

// `[\!\(\)\:\=\[\]\{\|\}]{1}`
@(private = "file")
punctuation :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	switch text[at] {
	case '!', '(', ')', ':', '=', '[', ']', '{', '|', '}':
		return at + 1, true
	}
	return at, false
}

// `\W`: a character that is not of a word.
@(private = "file")
not_word :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || is_word(text[at]) {
		return at, false
	}
	return at + char_length(text, at), true
}

// `@\w+`
@(private = "file")
directive :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	end = word_end(text, at + 1)
	return end, end > at + 1
}

// `GQL_NAME` and `(?=\s*:)`: `[_A-Za-z][_0-9A-Za-z]*(?=\s*:)`, a name
// before a colon. The expression is tried at each character of a name
// that is no digit, with the same answer for each: what is after the
// name. The answer is kept for the name.
@(private = "file")
name_before_colon :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !(is_letter(text[at]) || text[at] == '_') {
		return at, false
	}
	owner := rawptr(name_before_colon)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	end = word_end(text, at + 1)
	colon := skip_spaces(text, end)
	ok = colon < len(text) && text[colon] == ':'
	if !ok {
		m.work += colon - end
	}
	// A digit of the name starts no name, and it is not asked here.
	memo_set(m, owner, text, at, end, end, ok)
	return ok ? end : at, ok
}

// `[;<']|BEGIN`: the list `[/[;<']/, /BEGIN/]` as one expression.
@(private = "file")
illegal_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at < len(text) && (text[at] == ';' || text[at] == '<' || text[at] == '\'') {
		return at + 1, true
	}
	end = fold_end(text, at, "begin", .ASCII)
	return end >= 0 ? end : at, end >= 0
}

graphql :: proc(shared: ^Common) -> ^Mode {
	return mode(
		{
			case_insensitive = true,
			keywords = keywords(
				{
					scope = {.Keyword},
					words = words(
						"query",
						"mutation",
						"subscription",
						"type",
						"input",
						"schema",
						"directive",
						"interface",
						"union",
						"scalar",
						"fragment",
						"enum",
						"on",
					),
				},
				{scope = {.Literal}, words = words("true", "false", "null")},
			),
			contains = list(
				shared.HASH_COMMENT_MODE,
				shared.QUOTE_STRING_MODE,
				shared.NUMBER_MODE,
				mode({scope = {.Punctuation}, begin = lit("...")}),
				mode({scope = {.Punctuation}, begin = {match = punctuation, first = set("!():=[]{|}")}}),
				mode({scope = {.Variable}, begin = lit("$"), end = {match = not_word, first = ANY}, flags = {.Exclude_End}}),
				mode({scope = {.Meta}, begin = {match = directive, first = set("@")}, flags = {.Exclude_End}}),
				mode({scope = {.Symbol}, begin = {match = name_before_colon, first = set("_A-Za-z")}}),
			),
			illegal = {match = illegal_match, first = set(";<'Bb")},
		},
	)
}
