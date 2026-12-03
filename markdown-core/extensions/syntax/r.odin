// The grammar of R: a port of `src/languages/r.js` of the upstream.
package syntax

@(private = "file")
KEYWORDS := [?]string{"function", "if", "in", "break", "next", "repeat", "else", "for", "while"}

@(private = "file")
LITERALS := [?]string {
	"NULL", "NA", "TRUE", "FALSE", "Inf", "NaN", "NA_integer_|10", "NA_real_|10", "NA_character_|10",
	"NA_complex_|10",
}

@(private = "file")
BUILT_INS := [?]string {
	// Builtin constants
	"LETTERS", "letters", "month.abb", "month.name", "pi", "T", "F",
	// Primitive functions
	// These are all the functions in `base` that are implemented as a
	// `.Primitive`, minus those functions that are also keywords.
	"abs", "acos", "acosh", "all", "any", "anyNA", "Arg", "as.call", "as.character", "as.complex",
	"as.double", "as.environment", "as.integer", "as.logical", "as.null.default", "as.numeric",
	"as.raw", "asin", "asinh", "atan", "atanh", "attr", "attributes", "baseenv", "browser", "c",
	"call", "ceiling", "class", "Conj", "cos", "cosh", "cospi", "cummax", "cummin", "cumprod",
	"cumsum", "digamma", "dim", "dimnames", "emptyenv", "exp", "expression", "floor",
	"forceAndCall", "gamma", "gc.time", "globalenv", "Im", "interactive", "invisible", "is.array",
	"is.atomic", "is.call", "is.character", "is.complex", "is.double", "is.environment",
	"is.expression", "is.finite", "is.function", "is.infinite", "is.integer", "is.language",
	"is.list", "is.logical", "is.matrix", "is.na", "is.name", "is.nan", "is.null", "is.numeric",
	"is.object", "is.pairlist", "is.raw", "is.recursive", "is.single", "is.symbol",
	"lazyLoadDBfetch", "length", "lgamma", "list", "log", "max", "min", "missing", "Mod", "names",
	"nargs", "nzchar", "oldClass", "on.exit", "pos.to.env", "proc.time", "prod", "quote", "range",
	"Re", "rep", "retracemem", "return", "round", "seq_along", "seq_len", "seq.int", "sign",
	"signif", "sin", "sinh", "sinpi", "sqrt", "standardGeneric", "substitute", "sum", "switch",
	"tan", "tanh", "tanpi", "tracemem", "trigamma", "trunc", "unclass", "untracemem", "UseMethod",
	"xtfrm",
}

// `IDENT_RE`: `(?:(?:[a-zA-Z]|\.[._a-zA-Z])[._a-zA-Z0-9]*)|\.(?!\d)`
// Identifiers in R cannot start with `_`, but they can start with `.` if
// it is not immediately followed by a digit. Where one ends; -1 for none.
@(private = "file")
ident_end :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return -1
	}
	b := text[at]
	if is_letter(b) || (b == '.' && at + 1 < len(text) && (text[at + 1] == '.' || text[at + 1] == '_' || is_letter(text[at + 1]))) {
		end := at + 1
		for end < len(text) && (is_word(text[end]) || text[end] == '.') {
			end += 1
		}
		return end
	}
	if b == '.' && !(at + 1 < len(text) && is_digit(text[at + 1])) {
		return at + 1
	}
	return -1
}

@(private = "file")
ident :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = ident_end(text, at)
	return end >= 0 ? end : at, end >= 0
}

// `NUMBER_TYPES_RE`, one of:
// `0[xX][0-9a-fA-F]+\.[0-9a-fA-F]*[pP][+-]?\d+i?`
//   Special case: only hexadecimal binary powers can contain fractions
// `0[xX][0-9a-fA-F]+(?:[pP][+-]?\d+)?[Li]?`
//   Hexadecimal numbers without fraction and optional binary power
// `(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?[Li]?`
//   Decimal numbers
// Where the number ends; -1 for none.
@(private = "file")
number_end :: proc "contextless" (text: string, at: int) -> int {
	// `[+-]?\d+` from a place; -1 for none.
	power :: proc "contextless" (text: string, at: int) -> int {
		end := at
		if end < len(text) && (text[end] == '+' || text[end] == '-') {
			end += 1
		}
		if end >= len(text) || !is_digit(text[end]) {
			return -1
		}
		for end < len(text) && is_digit(text[end]) {
			end += 1
		}
		return end
	}
	if at >= len(text) {
		return -1
	}
	end := at
	if text[at] == '0' && at + 2 < len(text) && (text[at + 1] == 'x' || text[at + 1] == 'X') && is_hex(text[at + 2]) {
		end = at + 3
		for end < len(text) && is_hex(text[end]) {
			end += 1
		}
		if end < len(text) && text[end] == '.' {
			fraction := end + 1
			for fraction < len(text) && is_hex(text[fraction]) {
				fraction += 1
			}
			if fraction < len(text) && (text[fraction] == 'p' || text[fraction] == 'P') {
				if after := power(text, fraction + 1); after >= 0 {
					return after < len(text) && text[after] == 'i' ? after + 1 : after
				}
			}
		}
		if end < len(text) && (text[end] == 'p' || text[end] == 'P') {
			if after := power(text, end + 1); after >= 0 {
				end = after
			}
		}
	} else {
		if is_digit(text[at]) {
			for end < len(text) && is_digit(text[end]) {
				end += 1
			}
			if end < len(text) && text[end] == '.' {
				end += 1
				for end < len(text) && is_digit(text[end]) {
					end += 1
				}
			}
		} else if text[at] == '.' && at + 1 < len(text) && is_digit(text[at + 1]) {
			end = at + 2
			for end < len(text) && is_digit(text[end]) {
				end += 1
			}
		} else {
			return -1
		}
		if end < len(text) && (text[end] == 'e' || text[end] == 'E') {
			if after := power(text, end + 1); after >= 0 {
				end = after
			}
		}
	}
	if end < len(text) && (text[end] == 'L' || text[end] == 'i') {
		end += 1
	}
	return end
}

// The choices of `OPERATORS_RE`, in their order:
// `[=!<>:]=|\|\||&&|:::?|<-|<<-|->>|->|\|>|[-+*\/?!$&|:<=>@^~]|\*\*`
// The end of choice `nth` at a place; -1 when it does not match.
@(private = "file")
OPERATORS :: 12

@(private = "file")
operator_end :: proc "contextless" (text: string, at: int, nth: int) -> int {
	if at >= len(text) {
		return -1
	}
	b := text[at]
	word: string
	switch nth {
	case 0:
		if (b == '=' || b == '!' || b == '<' || b == '>' || b == ':') && at + 1 < len(text) && text[at + 1] == '=' {
			return at + 2
		}
		return -1
	case 1:
		word = "||"
	case 2:
		word = "&&"
	case 3:
		word = ":::"
	case 4:
		word = "::"
	case 5:
		word = "<-"
	case 6:
		word = "<<-"
	case 7:
		word = "->>"
	case 8:
		word = "->"
	case 9:
		word = "|>"
	case 10:
		switch b {
		case '-', '+', '*', '/', '?', '!', '$', '&', '|', ':', '<', '=', '>', '@', '^', '~':
			return at + 1
		}
		return -1
	case 11:
		word = "**"
	}
	return has_at(text, at, word) ? at + len(word) : -1
}

// The first bytes of an operator.
@(private = "file")
OPERATOR_FIRST :: "=!<>:|&\\-+*/?$@^~"

// `OPERATORS_RE` alone: the first choice that matches.
@(private = "file")
operator :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	for nth in 0 ..< OPERATORS {
		if end = operator_end(text, at, nth); end >= 0 {
			return end, true
		}
	}
	return at, false
}

// `%[^%]*%`: where it ends; -1 for none.
@(private = "file")
percent_end :: proc "contextless" (text: string, at: int, m: ^Match) -> int {
	if at >= len(text) || text[at] != '%' {
		return -1
	}
	for end := at + 1; end < len(text); end += 1 {
		if text[end] == '%' {
			return end + 1
		}
	}
	m.work += len(text) - at
	return -1
}

@(private = "file")
percent_operator :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = percent_end(text, at, m)
	return end >= 0 ? end : at, end >= 0
}

// The choices of `PUNCTUATION_RE`, in their order:
// `[()]`, `[{}]`, `\[\[`, `[[\]]`, `\\`, `,`. The two ends that a place
// can have: -1 for a choice that does not match.
@(private = "file")
punctuation_ends :: proc "contextless" (text: string, at: int) -> (ends: [2]int) {
	ends = {-1, -1}
	if at >= len(text) {
		return
	}
	switch text[at] {
	case '(', ')', '{', '}', ']', '\\', ',':
		ends[0] = at + 1
	case '[':
		ends[0] = at + 1 < len(text) && text[at + 1] == '[' ? at + 2 : -1
		ends[1] = at + 1
	}
	return
}

@(private = "file")
PUNCTUATION_FIRST :: "(){}[]\\\\,"

// `PUNCTUATION_RE` alone.
@(private = "file")
punctuation :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	for end in punctuation_ends(text, at) {
		if end >= 0 {
			return end, true
		}
	}
	return at, false
}

// The list `[OPERATORS_RE, NUMBER_TYPES_RE]`: the first choice of an
// operator that has a number after it.
@(private = "file")
operator_number :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	for nth in 0 ..< OPERATORS {
		number := operator_end(text, at, nth)
		if number < 0 {
			continue
		}
		if end = number_end(text, number); end >= 0 {
			m.groups[1] = {at, number}
			m.groups[2] = {number, end}
			return end, true
		}
	}
	return at, false
}

// The list `[/%[^%]*%/, NUMBER_TYPES_RE]`
@(private = "file")
percent_number :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	number := percent_end(text, at, m)
	if number < 0 {
		return at, false
	}
	end = number_end(text, number)
	if end < 0 {
		return at, false
	}
	m.groups[1] = {at, number}
	m.groups[2] = {number, end}
	return end, true
}

// The list `[PUNCTUATION_RE, NUMBER_TYPES_RE]`
@(private = "file")
punctuation_number :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	for number in punctuation_ends(text, at) {
		if number < 0 {
			continue
		}
		if end = number_end(text, number); end >= 0 {
			m.groups[1] = {at, number}
			m.groups[2] = {number, end}
			return end, true
		}
	}
	return at, false
}

// The list `[/[^a-zA-Z0-9._]|^/, NUMBER_TYPES_RE]`: a number after a
// character that is not part of an identifier, or at the start of a
// line. (The expression of the upstream takes one unit of a character of
// two; the character is the same text.)
@(private = "file")
other_number :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	number := at
	if !(is_word(text[at]) || text[at] == '.') {
		number = at + char_length(text, at)
	} else if !at_line_start(text, at) {
		return at, false
	}
	end = number_end(text, number)
	if end < 0 {
		return at, false
	}
	m.groups[1] = {at, number}
	m.groups[2] = {number, end}
	return end, true
}

// The list `[IDENT_RE, /\s+/, /<-/, /\s+/]`: the most common assignment
// form. An answer of "none" is the same at each character of a name, and
// it is kept for the name.
@(private = "file")
assignment :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	owner := rawptr(assignment)
	if _, _, known := memo_get(m, owner, text, at); known {
		return at, false
	}
	name := ident_end(text, at)
	if name < 0 {
		return at, false
	}
	arrow := skip_spaces(text, name)
	if arrow > name && has_at(text, arrow, "<-") {
		end = skip_spaces(text, arrow + 2)
		if end > arrow + 2 {
			m.groups[1] = {at, name}
			m.groups[2] = {name, arrow}
			m.groups[3] = {arrow, arrow + 2}
			m.groups[4] = {arrow + 2, end}
			return end, true
		}
		arrow = end
	}
	m.work += arrow - name
	memo_set(m, owner, text, at, name, at, false)
	return at, false
}

// `[rR]"(-*)\(` and the like: the quote and the bracket are the word of
// the pattern.
@(private = "file")
raw_string_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	word := m.pattern.words[0]
	if at + 1 >= len(text) || !(text[at] == 'r' || text[at] == 'R') || text[at + 1] != word[0] {
		return at, false
	}
	end = at + 2
	for end < len(text) && text[end] == '-' {
		end += 1
	}
	if end >= len(text) || text[end] != word[1] {
		m.work += end - at
		return at, false
	}
	m.groups[1] = {at + 2, end}
	return end + 1, true
}

// `\)(-*)"` and the like: the bracket and the quote are the word of the
// pattern.
@(private = "file")
raw_string_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	word := m.pattern.words[0]
	if at >= len(text) || text[at] != word[0] {
		return at, false
	}
	end = at + 1
	for end < len(text) && text[end] == '-' {
		end += 1
	}
	if end >= len(text) || text[end] != word[1] {
		m.work += end - at
		return at, false
	}
	m.groups[1] = {at + 1, end}
	return end + 1, true
}

// `(?=\n^#'\s*(?=@[a-zA-Z]+)|\n^(?!#'))`: the end of the code of
// `@examples`: before the end of a line when the next line is another
// doc comment that starts with a tag, or is a line with no comment.
@(private = "file")
examples_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '\n' {
		return at, false
	}
	if !has_at(text, at + 1, "#'") {
		return at, true
	}
	tag := skip_spaces(text, at + 3)
	if tag + 1 < len(text) && text[tag] == '@' && is_letter(text[tag + 1]) {
		return at, true
	}
	m.work += tag - at
	return at, false
}

// `` `(?:\\.|[^`\\])+` ``: a name in backticks, which may contain escape
// sequences.
@(private = "file")
quoted_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '`' {
		return at, false
	}
	end = at + 1
	for end < len(text) && text[end] != '`' {
		if text[end] == '\\' {
			n := dot_length(text, end + 1)
			if n == 0 {
				m.work += end - at
				return at, false
			}
			end += 1 + n
		} else {
			end += 1
		}
	}
	if end >= len(text) || end == at + 1 {
		m.work += end - at
		return at, false
	}
	return end + 1, true
}

// `@[a-zA-Z]+` and `\\[a-zA-Z]+`: the sign is the word of the pattern.
@(private = "file")
sign_and_letters :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != m.pattern.words[0][0] || !is_letter(text[at + 1]) {
		return at, false
	}
	end = at + 2
	for end < len(text) && is_letter(text[end]) {
		end += 1
	}
	return end, true
}

// `\\.`
@(private = "file")
escape :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '\\' {
		return at, false
	}
	n := dot_length(text, at + 1)
	return at + 1 + n, n > 0
}

r :: proc(shared: ^Common) -> ^Mode {
	IDENT_RE := Pattern{match = ident, first = set("a-zA-Z.")}
	// A raw string: its start and its end are the same number of dashes.
	raw_string :: proc(begin, end: string) -> Mode {
		made := Mode {
			begin = {match = raw_string_begin, first = set("rR"), words = one(begin), groups = 1},
			end = {match = raw_string_end, first = set(end[:1]), words = one(end), groups = 1},
		}
		END_SAME_AS_BEGIN(&made)
		return made
	}
	// Each byte that is not part of an identifier, and the digits and the
	// dot that a number at the start of a line starts with.
	OTHER := ANY
	OTHER.end = false
	for b in ([?][2]u8{{'a', 'z'}, {'A', 'Z'}, {'_', '_'}}) {
		for c in b[0] ..= b[1] {
			OTHER.bytes[c >> 6] &~= 1 << uint(c & 63)
		}
	}

	return mode(
		{
			keywords = keywords(
				{scope = {.Keyword}, words = KEYWORDS[:]},
				{scope = {.Literal}, words = LITERALS[:]},
				{scope = {.Built_In}, words = BUILT_INS[:]},
				pattern = IDENT_RE,
			),
			contains = list(
				// Roxygen comments
				COMMENT(
					lit("#'"),
					LINE_END,
					mode(
						{
							// Handle `@examples` separately to cause all subsequent
							// code until the next `@`-tag on its own line to be kept
							// as-is, preventing highlighting. This code is example R
							// code, so nested doctags shouldn't be treated as such.
							scope = {.Doctag},
							begin = lit("@examples"),
							starts = mode({end = {match = examples_end, first = set("\n")}, flags = {.Ends_Parent}}),
						},
					),
					mode(
						{
							// Handle `@param` to highlight the parameter name
							// following after.
							scope = {.Doctag},
							begin = lit("@param"),
							end = LINE_END,
							contains = list(
								mode(
									{
										scope = {.Variable},
										variants = variants({begin = IDENT_RE}, {begin = {match = quoted_name, first = set("`")}}),
										flags = {.Ends_Parent},
									},
								),
							),
						},
					),
					mode({scope = {.Doctag}, begin = {match = sign_and_letters, first = set("@"), words = one("@")}}),
					mode({scope = {.Keyword}, begin = {match = sign_and_letters, first = set("\\\\"), words = one("\\")}}),
				),
				shared.HASH_COMMENT_MODE,
				mode(
					{
						scope = {.String},
						contains = list(shared.BACKSLASH_ESCAPE),
						variants = variants(
							raw_string(`"(`, `)"`),
							raw_string(`"{`, `}"`),
							raw_string(`"[`, `]"`),
							raw_string(`'(`, `)'`),
							raw_string(`'{`, `}'`),
							raw_string(`'[`, `]'`),
							{begin = lit(`"`), end = lit(`"`)},
							{begin = lit("'"), end = lit("'")},
						),
					},
				),
				// Matching numbers immediately following punctuation and
				// operators is tricky since we need to look at the character
				// ahead of a number to ensure the number is not part of an
				// identifier. So instead we explicitly handle all possible
				// combinations of (operator|punctuation), number.
				mode(
					{
						variants = variants(
							{
								begin = {match = operator_number, first = set(OPERATOR_FIRST), groups = 2},
								begin_scopes = scopes({.Operator}, {.Number}),
							},
							{begin = {match = percent_number, first = set("%"), groups = 2}, begin_scopes = scopes({.Operator}, {.Number})},
							{
								begin = {match = punctuation_number, first = set(PUNCTUATION_FIRST), groups = 2},
								begin_scopes = scopes({.Punctuation}, {.Number}),
							},
							// not part of an identifier, or start of document
							{begin = {match = other_number, first = OTHER, groups = 2}, begin_scopes = scopes({}, {.Number})},
						),
					},
				),
				// Operators/punctuation when they're not directly followed by
				// numbers
				mode(
					{
						// Relevance boost for the most common assignment form.
						begin = {match = assignment, first = set("a-zA-Z."), groups = 4},
						begin_scopes = scopes({}, {}, {.Operator}, {}),
					},
				),
				mode(
					{
						scope = {.Operator},
						variants = variants(
							{begin = {match = operator, first = set(OPERATOR_FIRST)}},
							{begin = {match = percent_operator, first = set("%")}},
						),
					},
				),
				mode({scope = {.Punctuation}, begin = {match = punctuation, first = set(PUNCTUATION_FIRST)}}),
				mode(
					{
						// Escaped identifier
						begin = lit("`"),
						end = lit("`"),
						contains = list(mode({begin = {match = escape, first = set("\\\\")}})),
					},
				),
			),
		},
	)
}
