// The grammar of JSON: a port of `src/languages/json.js` of the upstream.
package syntax

// `(("(\\.|[^\\"\r\n])*")|('(\\.|[^\\'\r\n])*'))(?=\s*:)`
// A string in one kind of quotes, on one line, with a colon after it: the
// name of a member.
@(private = "file")
attribute_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	quote := text[at]
	if quote != '"' && quote != '\'' {
		return at, false
	}
	// `(\\.|[^\\"\r\n])*`: at each place one of the two fits at most, so
	// there is one way to read the string.
	i := at + 1
	for i < len(text) {
		c := text[i]
		if c == quote {
			break
		}
		if c == '\\' {
			n := dot_length(text, i + 1)
			if n == 0 {
				m.work += i - at
				return at, false
			}
			i += 1 + n
			continue
		}
		if c == '\r' || c == '\n' {
			m.work += i - at
			return at, false
		}
		i += 1
	}
	if i >= len(text) {
		m.work += i - at
		return at, false
	}
	end = i + 1
	// `(?=\s*:)`
	colon := skip_spaces(text, end)
	if colon >= len(text) || text[colon] != ':' {
		m.work += colon - at
		return at, false
	}
	return end, true
}

// `[{}[\],:]`
@(private = "file")
punctuation_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	switch text[at] {
	case '{', '}', '[', ']', ',', ':':
		return at + 1, true
	}
	return at, false
}

@(private = "file")
LITERALS := [?]string{"true", "false", "null"}

json :: proc(shared: ^Common) -> ^Mode {
	ATTRIBUTE := mode({scope = {.Attr}, begin = {match = attribute_begin, first = set("\"'"), groups = 5}})
	PUNCTUATION := mode({scope = {.Punctuation}, begin = {match = punctuation_match, first = set("{}[],:")}})
	// The upstream has a mode here, and not only the keywords, so that
	// its rule of what is not JSON can be tight.
	LITERALS_MODE := mode({scope = {.Literal}, begin_keywords = "true false null"})

	return mode(
		{
			keywords = keywords({scope = {.Literal}, words = LITERALS[:]}),
			contains = list(
				ATTRIBUTE,
				PUNCTUATION,
				shared.APOS_STRING_MODE,
				shared.QUOTE_STRING_MODE,
				LITERALS_MODE,
				EXTENDED_NUMBER_MODE(),
				shared.C_LINE_COMMENT_MODE,
				shared.C_BLOCK_COMMENT_MODE,
			),
			// `\S`: what the grammar says is not JSON. The app asks the upstream
			// to go on after such text, so the rule only passes over one
			// character.
			illegal = {match = not_space, first = ANY},
		},
	)
}
