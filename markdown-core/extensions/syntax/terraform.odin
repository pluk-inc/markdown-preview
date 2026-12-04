// The grammar of Terraform (HCL): a port of the definition of that
// language that the build of the upstream for the web page has at its
// end. The definition is not a file of the upstream: it is of other
// authors and has a license of its own (see `UPSTREAM` and `LICENSE`).
package syntax

// `FUNCTION_SYMBOL_REGEX_BEGIN`: `[A-Za-z_0-9]+\(`, the name of a
// function and the parenthesis after it. The expression is tried at each
// character of a name, and the answer is the same for each: what is
// after the name. The answer is kept for the name.
@(private = "file")
function_symbol_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_word(text[at]) {
		return at, false
	}
	owner := rawptr(function_symbol_begin)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	name := word_end(text, at + 1)
	ok = name < len(text) && text[name] == '('
	memo_set(m, owner, text, at, name, name + 1, ok)
	return ok ? name + 1 : at, ok
}

// What is after the white space of the start of a line, for the name of
// a block: `\b[A-Za-z_0-9]*\b(?=\s*["\{])` at a place that has no word
// character before it. The name is a whole word (the two `\b` allow no
// other), and a quote or a brace is after it and the white space that
// follows.
@(private = "file")
block_name_end :: proc "contextless" (text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = word_end(text, at)
	if end == at {
		return at, false
	}
	after := skip_spaces(text, end)
	if after < len(text) && (text[after] == '"' || text[after] == '{') {
		return end, true
	}
	m.work += after - at
	return at, false
}

// `^\s*\b[A-Za-z_0-9]*\b(?=\s*["\{])`: the name of a block, with the
// white space from the start of its line, which can be lines with
// nothing in them before it. The white space is all of it: a word
// character must be after it. So each start of a line in a run of white
// space has the same answer, and it is kept for the run.
// NOTE: the upstream does not highlight words captured by lookahead assertions.
@(private = "file")
block_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !at_line_start(text, at) {
		return at, false
	}
	if space_length(text, at) == 0 {
		return block_name_end(text, at, m)
	}
	owner := rawptr(block_name)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	name := skip_spaces(text, at)
	end, ok = block_name_end(text, name, m)
	if !ok {
		m.work += name - at
	}
	memo_set(m, owner, text, at, name, end, ok)
	return ok ? end : at, ok
}

terraform :: proc(shared: ^Common) -> ^Mode {
	NUMBERS := mode({scope = {.Number}, begin = {match = number_re, before = .Word, first = set("\\d"), groups = 1}})
	BOOLS := mode({scope = {.Literal}, begin = bounded(words("true", "false"))})
	FUNCTION_SYMBOL_REGEX_BEGIN := Pattern{match = function_symbol_begin, first = set("\\w")}
	FUNCTION_SYMBOL_REGEX_END := lit(")")

	// Matches strings with interpolation.
	// This function is recursive and creates a new mode for strings with interpolation
	// up to a specified depth.
	// Past that depth it gives a mode with nothing in it, which has no
	// start and no end of its own: it starts at each place of the string
	// that it is in, so that string does not see its closing quote.
	createSTRINGSWithINTERPOLATION :: proc(depth: int, NUMBERS, BOOLS: ^Mode, BEGIN, END: Pattern) -> ^Mode {
		if depth < 0 {
			return mode({})
		}
		_STRINGS := mode(
			{
				scope = {.String},
				begin = lit(`"`),
				end = lit(`"`),
				contains = list(createSTRINGSWithINTERPOLATION(depth - 1, NUMBERS, BOOLS, BEGIN, END)),
			},
		)
		_FUNCTIONS := mode({scope = {.Meta}, begin = BEGIN, end = END, contains = list(NUMBERS, BOOLS, _STRINGS, SELF)})
		INTERPOLATION := mode({scope = {.Subst}, begin = lit("${"), end = lit("}"), contains = list(NUMBERS, BOOLS, _STRINGS, _FUNCTIONS, SELF)})
		return INTERPOLATION
	}

	STRINGS := mode(
		{
			scope = {.String},
			begin = lit(`"`),
			end = lit(`"`),
			contains = list(createSTRINGSWithINTERPOLATION(2, NUMBERS, BOOLS, FUNCTION_SYMBOL_REGEX_BEGIN, FUNCTION_SYMBOL_REGEX_END)),
		},
	)

	FUNCTIONS := mode(
		{scope = {.Meta}, begin = FUNCTION_SYMBOL_REGEX_BEGIN, end = FUNCTION_SYMBOL_REGEX_END, contains = list(NUMBERS, STRINGS, BOOLS, SELF)},
	)

	// Match following patterns:
	// <BLOCK NAME> {}
	// or
	// <BLOCK NAME> "name" {}
	// or
	// <BLOCK NAME> "name" "name" {}
	// The mode has no start and no end of its own, so it starts at each
	// place where no other mode of the language does.
	BLOCKS := mode({contains = list(mode({scope = {.Keyword}, begin = {match = block_name, before = .Line, first = set("\\s\\w")}}))})

	return mode({contains = list(COMMENT(lit("#"), LINE_END), NUMBERS, BOOLS, STRINGS, FUNCTIONS, BLOCKS)})
}
