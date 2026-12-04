// The grammar of a makefile: a port of `src/languages/makefile.js` of
// the upstream.
package syntax

// `\$\(` `UNDERSCORE_IDENT_RE` `\)`
@(private = "file")
variable_simple :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "$(") {
		return at, false
	}
	end, ok = underscore_ident_re(text, at + 2, m)
	if !ok || end >= len(text) || text[end] != ')' {
		return at, false
	}
	return end + 1, true
}

// `\$[@%<?\^\+\*]`
@(private = "file")
variable_special :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '$' {
		return at, false
	}
	switch text[at + 1] {
	case '@', '%', '<', '?', '^', '+', '*':
		return at + 2, true
	}
	return at, false
}

// `\$\([\w-]+\s`
@(private = "file")
func_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "$(") {
		return at, false
	}
	end = at + 2
	for end < len(text) && (is_word(text[end]) || text[end] == '-') {
		end += 1
	}
	n := space_length(text, end)
	if end == at + 2 || n == 0 {
		m.work += end - at
		return at, false
	}
	return end + n, true
}

// `^` `UNDERSCORE_IDENT_RE` `\s*(?=[:+?]?=)`
@(private = "file")
assignment :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !at_line_start(text, at) {
		return at, false
	}
	end, ok = underscore_ident_re(text, at, m)
	if !ok {
		return at, false
	}
	end = skip_spaces(text, end)
	sign := end
	if sign < len(text) && (text[sign] == ':' || text[sign] == '+' || text[sign] == '?') {
		sign += 1
	}
	if sign < len(text) && text[sign] == '=' {
		return end, true
	}
	// With no ":", "+" or "?", the "=" can be at their place.
	m.work += end - at
	return at, false
}

// `^\.PHONY:`
@(private = "file")
phony :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, ".PHONY:") || !at_line_start(text, at) {
		return at, false
	}
	return at + 7, true
}

// `[\w-]+`
@(private = "file")
words_and_dashes :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = at
	for end < len(text) && (is_word(text[end]) || text[end] == '-') {
		end += 1
	}
	return end, end > at
}

// `^[^\s]+:`: the characters of the start of a line that are no white
// space, to the last colon of them.
@(private = "file")
target :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !at_line_start(text, at) {
		return at, false
	}
	end = at
	for end < len(text) && space_length(text, end) == 0 {
		end += char_length(text, end)
	}
	for colon := end - 1; colon > at; colon -= 1 {
		if text[colon] == ':' {
			return colon + 1, true
		}
	}
	m.work += end - at
	return at, false
}

makefile :: proc(shared: ^Common) -> ^Mode {
	// Variables: simple (eg $(var)) and special (eg $@)
	VARIABLE := mode(
		{
			scope = {.Variable},
			variants = variants(
				{begin = {match = variable_simple, first = set("$")}, contains = list(shared.BACKSLASH_ESCAPE)},
				{begin = {match = variable_special, first = set("$")}},
			),
		},
	)
	// Quoted string with variables inside
	QUOTE_STRING := mode({scope = {.String}, begin = lit(`"`), end = lit(`"`), contains = list(shared.BACKSLASH_ESCAPE, VARIABLE)})
	// Function: $(func arg,...)
	FUNC := mode(
		{
			scope = {.Variable},
			begin = {match = func_begin, first = set("$")},
			end = lit(")"),
			keywords = keywords(
				{
					scope = {.Built_In},
					words = words(
						"subst", "patsubst", "strip", "findstring", "filter", "filter-out", "sort", "word", "wordlist", "firstword",
						"lastword", "dir", "notdir", "suffix", "basename", "addsuffix", "addprefix", "join", "wildcard", "realpath",
						"abspath", "error", "warning", "shell", "origin", "flavor", "foreach", "if", "or", "and", "call", "eval", "file",
						"value",
					),
				},
			),
			contains = list(
				VARIABLE,
				QUOTE_STRING, // Added QUOTE_STRING as they can be a part of functions
			),
		},
	)
	// Variable assignment
	ASSIGNMENT := mode({begin = {match = assignment, before = .Line, first = set("a-zA-Z_")}})
	// Meta targets (.PHONY)
	META := mode(
		{
			scope = {.Meta},
			begin = {match = phony, before = .Line, first = set(".")},
			end = LINE_END,
			keywords = keywords({scope = {.Keyword}, words = words(".PHONY")}, pattern = {match = words_and_dots, first = set(".\\w")}),
		},
	)
	// Targets
	TARGET := mode({scope = {.Section}, begin = {match = target, before = .Line, first = ANY}, end = LINE_END, contains = list(VARIABLE)})
	return mode(
		{
			keywords = keywords(
				{
					scope = {.Keyword},
					words = words(
						"define", "endef", "undefine", "ifdef", "ifndef", "ifeq", "ifneq", "else", "endif", "include", "-include",
						"sinclude", "override", "export", "unexport", "private", "vpath",
					),
				},
				pattern = {match = words_and_dashes, first = set("\\w\\-")},
			),
			contains = list(shared.HASH_COMMENT_MODE, VARIABLE, QUOTE_STRING, FUNC, ASSIGNMENT, META, TARGET),
		},
	)
}
