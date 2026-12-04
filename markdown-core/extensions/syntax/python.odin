// The grammar of Python: a port of `src/languages/python.js` of the
// upstream. Its expressions have the flag for Unicode classes: a name
// is of the characters that Unicode gives for names (`classes.odin`).
package syntax

@(private = "file")
RESERVED_WORDS := [?]string {
	"and", "as", "assert", "async", "await", "break", "case", "class", "continue", "def", "del",
	"elif", "else", "except", "finally", "for", "from", "global", "if", "import", "in", "is",
	"lambda", "lazy", "match", "nonlocal|10", "not", "or", "pass", "raise", "return", "try", "while",
	"with", "yield",
}

@(private = "file")
BUILT_INS := [?]string {
	"__import__", "abs", "aiter", "all", "anext", "any", "ascii", "bin", "bool", "breakpoint",
	"bytearray", "bytes", "callable", "chr", "classmethod", "compile", "complex", "delattr", "dict",
	"dir", "divmod", "enumerate", "eval", "exec", "filter", "float", "format", "frozendict",
	"frozenset", "getattr", "globals", "hasattr", "hash", "help", "hex", "id", "input", "int",
	"isinstance", "issubclass", "iter", "len", "list", "locals", "map", "max", "memoryview", "min",
	"next", "object", "oct", "open", "ord", "pow", "print", "property", "range", "repr", "reversed",
	"round", "sentinel", "set", "setattr", "slice", "sorted", "staticmethod", "str", "sum", "super",
	"tuple", "type", "vars", "zip",
}

@(private = "file")
LITERALS := [?]string {
	"__debug__", "Ellipsis", "False", "None", "NotImplemented", "True",
}

@(private = "file")
TYPES := [?]string {
	"Any", "Callable", "Coroutine", "Dict", "List", "Literal", "Generic", "Optional", "Sequence",
	"Set", "Tuple", "Type", "Union",
}

// `IDENT_RE`: `[\p{XID_Start}_]\p{XID_Continue}*`. Where the name at a
// place ends; -1 for no name.
@(private = "file")
ident_end :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return -1
	}
	end := at
	if b := text[at]; b < 0x80 {
		if !is_letter(b) && b != '_' {
			return -1
		}
		end += 1
	} else {
		r, n := rune_at(text, at)
		if !in_table(r, XID_START[:]) {
			return -1
		}
		end += n
	}
	for end < len(text) {
		if b := text[end]; b < 0x80 {
			if !is_word(b) {
				break
			}
			end += 1
		} else {
			r, n := rune_at(text, end)
			if !in_table(r, XID_CONTINUE[:]) {
				break
			}
			end += n
		}
	}
	return end
}

// `[A-Za-z]\w+|__\w+__`: what a keyword can be. The second kind takes
// the word characters to the last "__" of them. The engine tries the
// pattern at each "_" of a text with no rule between, and nothing counts
// the work there: the word characters are read only after a letter or
// after "__", so a line of "_1_1_1" is not read from each "_" of it.
// After "__" with no later "__" the read is to no result, which only
// the last places of a run of word characters can be; it is counted.
@(private = "file")
keyword_pattern :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	if is_letter(text[at]) {
		end = word_end(text, at + 1)
		return end, end >= at + 2
	}
	if has_at(text, at, "__") {
		end = word_end(text, at + 2)
		for last := end - 2; last >= at + 3; last -= 1 {
			if text[last] == '_' && text[last + 1] == '_' {
				return last + 2, true
			}
		}
		m.work += end - at
	}
	return at, false
}

// `^(>>>|\.\.\.) `
@(private = "file")
prompt :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if (has_at(text, at, ">>> ") || has_at(text, at, "... ")) && at_line_start(text, at) {
		return at + 4, true
	}
	return at, false
}

// The start of a string: one of the prefixes of the pattern, in their
// order, and then its quotes; the first word of the pattern is the
// quotes, and a prefix with no letter is "no prefix". The letters of a
// prefix are of either case.
// `([uU]|[bB]|[rR]|[bB][rR]|[rR][bB])?'''` is the quotes "'''" and the
// prefixes "u", "b", "r", "br", "rb" and "".
@(private = "file")
string_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	quotes := m.pattern.words[0]
	prefixes: for prefix in m.pattern.words[1:] {
		if at + len(prefix) > len(text) {
			continue
		}
		for i in 0 ..< len(prefix) {
			if lower(text[at + i]) != prefix[i] {
				continue prefixes
			}
		}
		if has_at(text, at + len(prefix), quotes) {
			return at + len(prefix) + len(quotes), true
		}
	}
	return at, false
}

// `digitpart`: `[0-9](_?[0-9])*`; -1 for no digit at the place.
@(private = "file")
digitpart_end :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) || !is_digit(text[at]) {
		return -1
	}
	end := at + 1
	for end < len(text) {
		if is_digit(text[end]) {
			end += 1
		} else if text[end] == '_' && end + 1 < len(text) && is_digit(text[end + 1]) {
			end += 2
		} else {
			break
		}
	}
	return end
}

// `pointfloat`: `(\b(digitpart))?\.(digitpart)|\b(digitpart)\.`; -1 for
// none.
@(private = "file")
pointfloat_end :: proc "contextless" (text: string, at: int) -> int {
	whole := -1
	if word_boundary(text, at) {
		whole = digitpart_end(text, at)
	}
	if whole >= 0 && whole < len(text) && text[whole] == '.' {
		if end := digitpart_end(text, whole + 1); end >= 0 {
			return end
		}
	}
	if at < len(text) && text[at] == '.' {
		if end := digitpart_end(text, at + 1); end >= 0 {
			return end
		}
	}
	if whole >= 0 && whole < len(text) && text[whole] == '.' {
		return whole + 1
	}
	return -1
}

// `(?=\b|` the reserved words `)`: what is after a number. Whitespace
// after a number (or any lexical token) is needed only if its absence
// would change the tokenization; the upstream requires a word boundary
// or a keyword.
@(private = "file")
after_number :: proc(text: string, at: int) -> bool {
	if word_boundary(text, at) {
		return true
	}
	// A reserved word starts with a letter, and the number is "10".
	if at >= len(text) || !(is_letter(text[at]) || text[at] == '1') {
		return false
	}
	for word in RESERVED_WORDS {
		// A word of the list with a number of relevance after it
		// ("nonlocal|10") is two choices in the expression of the upstream:
		// the word, and the number.
		rest := word
		for {
			bar := 0
			for bar < len(rest) && rest[bar] != '|' {
				bar += 1
			}
			if has_at(text, at, rest[:bar]) {
				return true
			}
			if bar >= len(rest) {
				break
			}
			rest = rest[bar + 1:]
		}
	}
	return false
}

// `[jJ]?` or `[lLjJ]?` (the letters `suffix`, in small letters) and
// then `after_number`: with the letter first, and then with none; -1
// for none.
@(private = "file")
suffix_end :: proc(text: string, at: int, suffix: string) -> int {
	if at < len(text) {
		for letter in suffix {
			if lower(text[at]) == u8(letter) && after_number(text, at + 1) {
				return at + 1
			}
		}
	}
	return after_number(text, at) ? at : -1
}

// The digits of a number that has `suffix` and `after_number` after
// them: the digits end at `most`, or before that after any digit from
// `least` on, and the first of these ends from the last that fits is
// taken, as the expression gives digits back. (After fewer digits there
// can be the "10" that is one of the choices of `after_number`.) Where
// the number ends; -1 for none.
@(private = "file")
digits_tail :: proc(text: string, least, most: int, suffix: string) -> int {
	for end := most; end >= least; end -= 1 {
		if text[end - 1] == '_' {
			continue
		}
		if after := suffix_end(text, end, end == most ? suffix : ""); after >= 0 {
			return after
		}
	}
	return -1
}

// exponentfloat, optionally imaginary:
// `(\b(digitpart)|(pointfloat))[eE][+-]?(digitpart)[jJ]?(?=lookahead)`
// Note: no leading \b because floats can start with a decimal point.
@(private = "file")
number_exponent :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	exponent :: proc(text: string, at: int) -> int {
		if at >= len(text) || lower(text[at]) != 'e' {
			return -1
		}
		digits := at + 1
		if digits < len(text) && (text[digits] == '+' || text[digits] == '-') {
			digits += 1
		}
		end := digitpart_end(text, digits)
		return end >= 0 ? digits_tail(text, digits + 1, end, "j") : -1
	}
	if word_boundary(text, at) {
		if whole := digitpart_end(text, at); whole >= 0 {
			if end = exponent(text, whole); end >= 0 {
				return end, true
			}
		}
	}
	// The two kinds of `pointfloat`, each with the exponent after it.
	whole := -1
	if word_boundary(text, at) {
		whole = digitpart_end(text, at)
	}
	dot := whole >= 0 && whole < len(text) && text[whole] == '.'
	if dot {
		if fraction := digitpart_end(text, whole + 1); fraction >= 0 {
			if end = exponent(text, fraction); end >= 0 {
				return end, true
			}
		}
	}
	if at < len(text) && text[at] == '.' {
		if fraction := digitpart_end(text, at + 1); fraction >= 0 {
			if end = exponent(text, fraction); end >= 0 {
				return end, true
			}
		}
	}
	if dot {
		if end = exponent(text, whole + 1); end >= 0 {
			return end, true
		}
	}
	return at, false
}

// pointfloat, optionally imaginary: `(pointfloat)[jJ]?`
// no trailing \b for pointfloat because it can end with a decimal point
// and we don't want to mishandle e.g. `0..hex()`
@(private = "file")
number_pointfloat :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = pointfloat_end(text, at)
	if end < 0 {
		return at, false
	}
	if end < len(text) && lower(text[end]) == 'j' {
		end += 1
	}
	return end, true
}

// decinteger, optionally "long" in Python 2 or imaginary:
// `\b([1-9](_?[0-9])*|0+(_?0)*)[lLjJ]?(?=lookahead)`
@(private = "file")
number_decimal :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_digit(text[at]) || !word_boundary(text, at) {
		return at, false
	}
	if text[at] != '0' {
		end = digitpart_end(text, at)
	} else {
		end = at + 1
		for end < len(text) {
			if text[end] == '0' {
				end += 1
			} else if text[end] == '_' && end + 1 < len(text) && text[end + 1] == '0' {
				end += 2
			} else {
				break
			}
		}
	}
	end = digits_tail(text, at + 1, end, "lj")
	return end >= 0 ? end : at, end >= 0
}

// bininteger, octinteger, hexinteger:
// `\b0[bB](_?[01])+[lL]?(?=lookahead)`, `\b0[oO](_?[0-7])+[lL]?(?=lookahead)`
// and `\b0[xX](_?[0-9a-fA-F])+[lL]?(?=lookahead)`; the letter of the base
// is the word of the pattern. With fewer digits, a reserved word can be
// after the number (the "d" of `0xdelse`): `digits_tail`.
@(private = "file")
number_based :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	letter := m.pattern.words[0][0]
	if at + 2 >= len(text) || text[at] != '0' || lower(text[at + 1]) != letter || !word_boundary(text, at) {
		return at, false
	}
	end = more_digits_end(text, at + 2, digits_of_letter(letter))
	if end == at + 2 {
		return at, false
	}
	if after := digits_tail(text, at + 3, end, "l"); after >= 0 {
		return after, true
	}
	m.work += end - at
	return at, false
}

// imagnumber (digitpart-based): `\b(digitpart)[jJ](?=lookahead)`
@(private = "file")
number_imaginary :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !word_boundary(text, at) {
		return at, false
	}
	end = digitpart_end(text, at)
	if end < 0 || end >= len(text) || lower(text[end]) != 'j' || !after_number(text, end + 1) {
		return at, false
	}
	return end + 1, true
}

// `(?=# type:)`
@(private = "file")
before_type_comment :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return at, has_at(text, at, "# type:")
}

// `(<\/|\?)|=>`
@(private = "file")
illegal_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if has_at(text, at, "</") || has_at(text, at, "=>") {
		return at + 2, true
	}
	if at < len(text) && text[at] == '?' {
		return at + 1, true
	}
	return at, false
}

// `\b` the word of the pattern `\b`
@(private = "file")
whole_word :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	word := m.pattern.words[0]
	if !has_at(text, at, word) || !word_boundary(text, at) || !word_boundary(text, at + len(word)) {
		return at, false
	}
	return at + len(word), true
}

// The list `[/\bdef/, /\s+/, IDENT_RE]`, and with the word "class" the
// list `[/\bclass/, /\s+/, IDENT_RE]`: the word of the pattern, and a
// name after it.
@(private = "file")
definition :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	word := m.pattern.words[0]
	if !has_at(text, at, word) || !word_boundary(text, at) {
		return at, false
	}
	name := skip_spaces(text, at + len(word))
	end = ident_end(text, name)
	if name == at + len(word) || end < 0 {
		return at, false
	}
	m.groups[1] = {at, at + len(word)}
	m.groups[2] = {at + len(word), name}
	m.groups[3] = {name, end}
	return end, true
}

// The list `[/\bclass/, /\s+/, IDENT_RE, /\s*/, /\(\s*/, IDENT_RE, /\s*\)/]`:
// a class with one class that it inherits from.
@(private = "file")
class_inherits :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	name_end: int
	name_end, ok = definition(text, at, m)
	if !ok {
		return at, false
	}
	paren := skip_spaces(text, name_end)
	if paren >= len(text) || text[paren] != '(' {
		return at, false
	}
	parent := skip_spaces(text, paren + 1)
	parent_end := ident_end(text, parent)
	if parent_end < 0 {
		return at, false
	}
	end = skip_spaces(text, parent_end)
	if end >= len(text) || text[end] != ')' {
		return at, false
	}
	m.groups[4] = {name_end, paren}
	m.groups[5] = {paren, parent}
	m.groups[6] = {parent, parent_end}
	m.groups[7] = {parent_end, end + 1}
	return end + 1, true
}

// `^[\t ]*@`: the start of a decorator, at the start of a line.
@(private = "file")
decorator_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !at_line_start(text, at) {
		return at, false
	}
	end = at
	for end < len(text) && (text[end] == '\t' || text[end] == ' ') {
		end += 1
	}
	if end < len(text) && text[end] == '@' {
		return end + 1, true
	}
	return at, false
}

// `(?=#)|$`
@(private = "file")
decorator_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return at, (at < len(text) && text[at] == '#') || at_line_end(text, at)
}

python :: proc(shared: ^Common) -> ^Mode {
	KEYWORDS := keywords(
		{scope = {.Keyword}, words = RESERVED_WORDS[:]},
		{scope = {.Built_In}, words = BUILT_INS[:]},
		{scope = {.Literal}, words = LITERALS[:]},
		{scope = {.Type}, words = TYPES[:]},
		pattern = {match = keyword_pattern, first = set("A-Za-z_")},
	)

	PROMPT := mode({scope = {.Meta}, begin = {match = prompt, before = .Line, first = set(">."), groups = 1}})

	SUBST := mode({scope = {.Subst}, begin = lit("{"), end = lit("}"), keywords = KEYWORDS, illegal = lit("#")})

	LITERAL_BRACKET := mode({begin = lit("{{")})

	// The start of a string with some prefixes (`string_begin`).
	quoted :: proc(quotes: string, prefixes: ..string) -> Pattern {
		all := make([]string, len(prefixes) + 1)
		all[0] = quotes
		copy(all[1:], prefixes)
		first := set(quotes[:1])
		for prefix in prefixes {
			if len(prefix) > 0 {
				first = either_first(first, set(prefix[:1]))
				upper := [1]u8{prefix[0] - 32}
				first = either_first(first, set(string(upper[:])))
			}
		}
		return {match = string_begin, first = first, words = all, groups = 1}
	}
	FORMATTED := list(shared.BACKSLASH_ESCAPE, PROMPT, LITERAL_BRACKET, SUBST)
	FORMATTED_LINE := list(shared.BACKSLASH_ESCAPE, LITERAL_BRACKET, SUBST)
	STRING := mode(
		{
			scope = {.String},
			contains = list(shared.BACKSLASH_ESCAPE),
			variants = variants(
				{begin = quoted("'''", "u", "b", "r", "br", "rb", ""), end = lit("'''"), contains = list(shared.BACKSLASH_ESCAPE, PROMPT)},
				{begin = quoted(`"""`, "u", "b", "r", "br", "rb", ""), end = lit(`"""`), contains = list(shared.BACKSLASH_ESCAPE, PROMPT)},
				{begin = quoted("'''", "fr", "tr", "rf", "rt", "f", "t"), end = lit("'''"), contains = FORMATTED},
				{begin = quoted(`"""`, "fr", "tr", "rf", "rt", "f", "t"), end = lit(`"""`), contains = FORMATTED},
				{begin = quoted("'", "u", "r"), end = lit("'")},
				{begin = quoted(`"`, "u", "r"), end = lit(`"`)},
				{begin = quoted("'", "b", "br", "rb"), end = lit("'")},
				{begin = quoted(`"`, "b", "br", "rb"), end = lit(`"`)},
				{begin = quoted("'", "fr", "tr", "rf", "rt", "f", "t"), end = lit("'"), contains = FORMATTED_LINE},
				{begin = quoted(`"`, "fr", "tr", "rf", "rt", "f", "t"), end = lit(`"`), contains = FORMATTED_LINE},
				shared.APOS_STRING_MODE^,
				shared.QUOTE_STRING_MODE^,
			),
		},
	)

	// https://docs.python.org/3.9/reference/lexical_analysis.html#numeric-literals
	NUMBER := mode(
		{
			scope = {.Number},
			variants = variants(
				{begin = {match = number_exponent, first = set("\\d.")}},
				{begin = {match = number_pointfloat, first = set("\\d.")}},
				{begin = {match = number_decimal, before = .Word, first = set("\\d")}},
				{begin = {match = number_based, first = set("0"), words = one("b")}},
				{begin = {match = number_based, first = set("0"), words = one("o")}},
				{begin = {match = number_based, first = set("0"), words = one("x")}},
				{begin = {match = number_imaginary, before = .Word, first = set("\\d")}},
			),
		},
	)
	COMMENT_TYPE := mode(
		{
			scope = {.Comment},
			begin = {match = before_type_comment, first = set("#")},
			end = LINE_END,
			keywords = KEYWORDS,
			contains = list(
				mode({begin = lit("# type:")}), // prevent keywords from coloring `type`
				// comment within a datatype comment includes no keywords
				mode({begin = lit("#"), end = MATCH_NOTHING, flags = {.Ends_With_Parent}}),
			),
		},
	)
	// The upstream writes the two as the variants of a mode of the scope
	// `params`, and the first of them with no scope.
	PARAMS_EMPTY := mode({begin = {match = empty_parens, first = set("(")}, flags = {.Skip}}) // Exclude params in functions without params
	PARAMS_LIST := mode({scope = {.Params}, begin = lit("("), end = lit(")"), flags = {.Exclude_Begin, .Exclude_End}, keywords = KEYWORDS})
	PARAMS_LIST.contains = list(SELF, PROMPT, NUMBER, STRING, shared.HASH_COMMENT_MODE)
	SUBST.contains = list(STRING, NUMBER, PROMPT)

	CLASS_SCOPES := scopes({.Keyword}, {}, {.Title, .Class_}, {}, {}, {.Title, .Class_, .Inherited__}, {})
	return mode(
		{
			unicode_regex = true,
			keywords = KEYWORDS,
			illegal = {match = illegal_match, first = set("<?=")},
			contains = list(
				PROMPT,
				NUMBER,
				// very common convention
				mode({scope = {.Variable, .Language_}, begin = {match = whole_word, first = set("s"), words = one("self")}}),
				// eat "if" prior to string so that it won't accidentally be
				// labeled as an f-string
				mode({begin_keywords = "if"}),
				mode({begin = {match = whole_word, first = set("o"), words = one("or")}, scope = {.Keyword}}),
				STRING,
				COMMENT_TYPE,
				shared.HASH_COMMENT_MODE,
				mode(
					{
						begin = {match = definition, first = set("d"), words = one("def"), groups = 3},
						begin_scopes = scopes({.Keyword}, {}, {.Title, .Function_}),
						contains = list(PARAMS_EMPTY, PARAMS_LIST),
					},
				),
				mode(
					{
						variants = variants(
							{begin = {match = class_inherits, first = set("c"), words = one("class"), groups = 7}},
							{begin = {match = definition, first = set("c"), words = one("class"), groups = 3}, begin_scopes = CLASS_SCOPES[:3]},
						),
						begin_scopes = CLASS_SCOPES,
					},
				),
				mode(
					{
						scope = {.Meta},
						begin = {match = decorator_begin, before = .Line, first = set("\t @")},
						end = {match = decorator_end, first = set("#\\n\\z")},
						contains = list(NUMBER, PARAMS_EMPTY, PARAMS_LIST, STRING),
					},
				),
			),
		},
	)
}
