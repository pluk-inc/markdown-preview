// The grammar of Go: a port of `src/languages/go.js` of the upstream.
package syntax

@(private = "file")
LITERALS := [?]string {
	"true", "false", "iota", "nil",
}

@(private = "file")
BUILT_INS := [?]string {
	"append", "cap", "close", "complex", "copy", "imag", "len", "make", "new", "panic", "print",
	"println", "real", "recover", "delete",
}

@(private = "file")
TYPES := [?]string {
	"bool", "byte", "complex64", "complex128", "error", "float32", "float64", "int8", "int16",
	"int32", "int64", "string", "uint8", "uint16", "uint32", "uint64", "int", "uint", "uintptr",
	"rune",
}

@(private = "file")
KWS := [?]string {
	"break", "case", "chan", "const", "continue", "default", "defer", "else", "fallthrough", "for",
	"func", "go", "goto", "if", "import", "interface", "map", "package", "range", "return", "select",
	"struct", "switch", "type", "var",
}

// `[+-]?\d(_?\d)*` from a place (after the letter of an exponent): where
// it ends; -1 for none.
@(private = "file")
exponent_end :: proc "contextless" (text: string, at: int) -> int {
	i := at
	if i < len(text) && (text[i] == '+' || text[i] == '-') {
		i += 1
	}
	if i >= len(text) || !is_digit(text[i]) {
		return -1
	}
	return more_digits_end(text, i + 1, .Decimal)
}

// `-?\b0` and the letter of a base in one of its cases (`[xX]`): the
// place after the letter; -1 for none.
@(private = "file")
based_start :: proc "contextless" (text: string, at: int, letter: u8) -> int {
	i := at
	if i < len(text) && text[i] == '-' {
		i += 1
	}
	if i + 1 >= len(text) || text[i] != '0' || lower(text[i + 1]) != letter || !word_boundary(text, i) {
		return -1
	}
	return i + 2
}

// `i?`
@(private = "file")
imaginary_end :: #force_inline proc "contextless" (text: string, at: int) -> int {
	return at < len(text) && text[at] == 'i' ? at + 1 : at
}

// `-?\b0[xX]\.[a-fA-F0-9](_?[a-fA-F0-9])*[pP][+-]?\d(_?\d)*i?`
// hex without a present digit before . (making a digit afterwards required)
@(private = "file")
number_hex_point :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	i := based_start(text, at, 'x')
	if i < 0 || i + 1 >= len(text) || text[i] != '.' || !is_hex(text[i + 1]) {
		return at, false
	}
	i = more_digits_end(text, i + 2, .Hex)
	if i >= len(text) || lower(text[i]) != 'p' {
		return at, false
	}
	i = exponent_end(text, i + 1)
	if i < 0 {
		return at, false
	}
	return imaginary_end(text, i), true
}

// `-?\b0[xX](_?[a-fA-F0-9])+((\.([a-fA-F0-9](_?[a-fA-F0-9])*)?)?[pP][+-]?\d(_?\d)*)?i?`
// hex with a present digit before . (making a digit afterwards optional)
@(private = "file")
number_hex :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	i := based_start(text, at, 'x')
	if i < 0 {
		return at, false
	}
	end = more_digits_end(text, i, .Hex)
	if end == i {
		return at, false
	}
	// The point, the digits after it and the exponent are in the match
	// only when the exponent is there.
	k := end
	if k < len(text) && text[k] == '.' {
		k += 1
		if k < len(text) && is_hex(text[k]) {
			k = more_digits_end(text, k + 1, .Hex)
		}
	}
	if k < len(text) && lower(text[k]) == 'p' {
		if after := exponent_end(text, k + 1); after >= 0 {
			end = after
		}
	}
	return imaginary_end(text, end), true
}

// `-?\b0[oO](_?[0-7])*i?` (leading 0o octal) and `-?\b0[bB](_?[01])*i?`
// (leading 0b binary); the letter of the base is the word of the pattern.
@(private = "file")
number_based :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	letter := m.pattern.words[0][0]
	i := based_start(text, at, letter)
	if i < 0 {
		return at, false
	}
	return imaginary_end(text, more_digits_end(text, i, letter == 'o' ? .Octal : .Binary)), true
}

// `([eE][+-]?\d(_?\d)*)?i?` from a place: where it ends.
@(private = "file")
decimal_tail_end :: proc "contextless" (text: string, at: int) -> int {
	end := at
	if end < len(text) && lower(text[end]) == 'e' {
		if after := exponent_end(text, end + 1); after >= 0 {
			end = after
		}
	}
	return imaginary_end(text, end)
}

// `-?\.\d(_?\d)*([eE][+-]?\d(_?\d)*)?i?`
// decimal without a present digit before . (making a digit afterwards required)
@(private = "file")
number_point :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	i := at
	if i < len(text) && text[i] == '-' {
		i += 1
	}
	if i + 1 >= len(text) || text[i] != '.' || !is_digit(text[i + 1]) {
		return at, false
	}
	return decimal_tail_end(text, more_digits_end(text, i + 2, .Decimal)), true
}

// `-?\b\d(_?\d)*(\.(\d(_?\d)*)?)?([eE][+-]?\d(_?\d)*)?i?`
// decimal with a present digit before . (making a digit afterwards optional)
@(private = "file")
number_decimal :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	i := at
	if i < len(text) && text[i] == '-' {
		i += 1
	}
	if i >= len(text) || !is_digit(text[i]) || !word_boundary(text, i) {
		return at, false
	}
	end = more_digits_end(text, i + 1, .Decimal)
	if end < len(text) && text[end] == '.' {
		end += 1
		if end < len(text) && is_digit(text[end]) {
			end = more_digits_end(text, end + 1, .Decimal)
		}
	}
	return decimal_tail_end(text, end), true
}

// `\s*(\{|$)`: the end of the head of a function. The white space is all
// of it when a brace or the end of the text is after it; if not, it goes
// to the last end of a line in it. The answer is the same for each place
// of a run of white space up to that end of a line (and after it there is
// none), and it is kept for the run.
@(private = "file")
function_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, true
	}
	if text[at] == '{' {
		return at + 1, true
	}
	if space_length(text, at) == 0 {
		return at, false
	}
	owner := rawptr(function_end)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	run := at
	last := -1
	for {
		n := space_length(text, run)
		if n == 0 {
			break
		}
		if line_end_length(text, run) > 0 {
			last = run
		}
		run += n
	}
	if run >= len(text) {
		return run, true
	}
	if text[run] == '{' {
		return run + 1, true
	}
	if last >= 0 {
		memo_set(m, owner, text, at, last + 1, last, true)
		return last, true
	}
	memo_set(m, owner, text, at, run, at, false)
	return at, false
}

go :: proc(shared: ^Common) -> ^Mode {
	KEYWORDS := keywords(
		{scope = {.Keyword}, words = KWS[:]},
		{scope = {.Type}, words = TYPES[:]},
		{scope = {.Literal}, words = LITERALS[:]},
		{scope = {.Built_In}, words = BUILT_INS[:]},
	)
	NUMBER_START := set("\\-\\d")
	return mode(
		{
			keywords = KEYWORDS,
			illegal = lit("</"),
			contains = list(
				shared.C_LINE_COMMENT_MODE,
				shared.C_BLOCK_COMMENT_MODE,
				mode(
					{
						scope = {.String},
						variants = variants(shared.QUOTE_STRING_MODE^, shared.APOS_STRING_MODE^, {begin = lit("`"), end = lit("`")}),
					},
				),
				mode(
					{
						scope = {.Number},
						variants = variants(
							{begin = {match = number_hex_point, first = NUMBER_START}},
							{begin = {match = number_hex, first = NUMBER_START}},
							{begin = {match = number_based, first = NUMBER_START, words = one("o")}},
							{begin = {match = number_based, first = NUMBER_START, words = one("b")}},
							{begin = {match = number_point, first = set("\\-.")}},
							{begin = {match = number_decimal, first = NUMBER_START}},
						),
					},
				),
				mode({begin = lit(":=")}), // relevance booster
				mode(
					{
						scope = {.Function},
						begin_keywords = "func",
						end = {match = function_end, first = set("\\s{\\z"), groups = 1},
						flags = {.Exclude_End},
						contains = list(
							shared.TITLE_MODE,
							mode(
								{
									scope = {.Params},
									begin = lit("("),
									end = lit(")"),
									flags = {.Ends_Parent},
									keywords = KEYWORDS,
									illegal = {match = either_words, first = set("\"'"), words = words("\"", "'")},
								},
							),
						),
					},
				),
			),
		},
	)
}
