// The grammar of WebAssembly: a port of `src/languages/wasm.js` of the
// upstream.
package syntax

@(private = "file")
KWS := [?]string {
	"anyfunc", "block", "br", "br_if", "br_table", "call", "call_indirect", "data", "drop", "elem",
	"else", "end", "export", "func", "global.get", "global.set", "local.get", "local.set",
	"local.tee", "get_global", "get_local", "global", "if", "import", "local", "loop", "memory",
	"memory.grow", "memory.size", "module", "mut", "nop", "offset", "param", "result", "return",
	"select", "set_global", "set_local", "start", "table", "tee_local", "then", "type", "unreachable",
}

// The operations of `MATH_OPERATIONS`: each text that the expression of
// the operations can be, in the order in which the expression tries
// them (`div(?:_[su])?` is "div_s", "div_u", "div").
@(private = "file")
OPERATIONS := [?]string {
	"abs", "add", "and", "ceil", "clz", "const", "convert_s/i32", "convert_s/i64", "convert_u/i32",
	"convert_u/i64", "copysign", "ctz", "demote/f64", "div_s", "div_u", "div", "eqz", "eq",
	"extend_s/i32", "extend_u/i32", "floor", "ge_s", "ge_u", "ge", "gt_s", "gt_u", "gt", "le_s",
	"le_u", "le", "load8_s", "load8_u", "load16_s", "load16_u", "load32_s", "load32_u", "load",
	"lt_s", "lt_u", "lt", "max", "min", "mul", "nearest", "neg", "ne", "or", "popcnt",
	"promote/f32", "reinterpret/f32", "reinterpret/f64", "reinterpret/i32", "reinterpret/i64",
	"rem_s", "rem_u", "rotl", "rotr", "shl", "shr_s", "shr_u", "store8", "store16", "store32",
	"store", "sqrt", "sub", "trunc_s/f32", "trunc_s/f64", "trunc_u/f32", "trunc_u/f64", "trunc",
	"wrap/i64", "xor",
}

// `(?:offset|align)`, `\s*`, `=`: three pieces.
@(private = "file")
offset_align :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	for word in ([?]string{"offset", "align"}) {
		if !has_at(text, at, word) {
			continue
		}
		name := at + len(word)
		equals := skip_spaces(text, name)
		if equals < len(text) && text[equals] == '=' {
			m.groups[1] = {at, name}
			m.groups[2] = {name, equals}
			m.groups[3] = {equals, equals + 1}
			return equals + 1, true
		}
		m.work += equals - at
	}
	return at, false
}

// `(?:func|call|call_indirect)`, `\s+`, `\$[^\s)]+`: three pieces. When
// the text after a word does not fit, the next word is tried.
@(private = "file")
function_reference :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	for word in ([?]string{"func", "call", "call_indirect"}) {
		if !has_at(text, at, word) {
			continue
		}
		name := at + len(word)
		dollar := skip_spaces(text, name)
		if dollar == name || dollar >= len(text) || text[dollar] != '$' {
			m.work += dollar - at
			continue
		}
		end = dollar + 1
		for end < len(text) && text[end] != ')' && space_length(text, end) == 0 {
			end += char_length(text, end)
		}
		if end == dollar + 1 {
			continue
		}
		m.groups[1] = {at, name}
		m.groups[2] = {name, dollar}
		m.groups[3] = {dollar, end}
		return end, true
	}
	return at, false
}

// `\$[\w_]+`
@(private = "file")
argument :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '$' {
		return at, false
	}
	end = word_end(text, at + 1)
	return end > at + 1 ? end : at, end > at + 1
}

// `(\((?!;)|\))+`
@(private = "file")
parens :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = at
	for end < len(text) {
		if text[end] == ')' || (text[end] == '(' && !(end + 1 < len(text) && text[end + 1] == ';')) {
			end += 1
		} else {
			break
		}
	}
	return end, end > at
}

// `i32`, `i64`, `f32` or `f64` at a place.
@(private = "file")
is_type_at :: proc "contextless" (text: string, at: int) -> bool {
	if at + 3 > len(text) || (text[at] != 'i' && text[at] != 'f') {
		return false
	}
	return (text[at + 1] == '3' && text[at + 2] == '2') || (text[at + 1] == '6' && text[at + 2] == '4')
}

// `(i32|i64|f32|f64)(?!\.)`
// look-ahead prevents us from gobbling up opcodes
@(private = "file")
type_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !is_type_at(text, at) || (at + 3 < len(text) && text[at + 3] == '.') {
		return at, false
	}
	return at + 3, true
}

// `\b(f32|f64|i32|i64)(?:\.(?:` the operations `))\b`
@(private = "file")
math_operation :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !is_type_at(text, at) || at + 3 >= len(text) || text[at + 3] != '.' || !word_boundary(text, at) {
		return at, false
	}
	end = indexed_word_end(text, at + 4, m.pattern.index, .None, true)
	return end >= 0 ? end : at, end >= 0
}

// `\d(?:_?\d)*` from a place: where it ends; -1 for none.
@(private = "file")
digits_end :: proc "contextless" (text: string, at: int) -> int {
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

// `[\da-fA-F](?:_?[\da-fA-F])*` from a place, or with `narrow`
// `[\da-fA-F](?:_?[\da-fA-D])*`, as the upstream wrote the digits after
// the first one in some places: where it ends; -1 for none.
@(private = "file")
hex_digits_end :: proc "contextless" (text: string, at: int, narrow: bool) -> int {
	is_of :: #force_inline proc "contextless" (b: u8, narrow: bool) -> bool {
		return is_hex(b) && !(narrow && (b == 'E' || b == 'F'))
	}
	if at >= len(text) || !is_hex(text[at]) {
		return -1
	}
	end := at + 1
	for end < len(text) {
		if is_of(text[end], narrow) {
			end += 1
		} else if text[end] == '_' && end + 1 < len(text) && is_of(text[end + 1], narrow) {
			end += 2
		} else {
			break
		}
	}
	return end
}

// A letter in one of its cases and `[+-]?\d(?:_?\d)*` from a place: an
// exponent. Where it ends; -1 for none.
@(private = "file")
exponent_end :: proc "contextless" (text: string, at: int, letter: u8) -> int {
	if at >= len(text) || lower(text[at]) != letter {
		return -1
	}
	i := at + 1
	if i < len(text) && (text[i] == '+' || text[i] == '-') {
		i += 1
	}
	return digits_end(text, i)
}

// `\b` after a word character: no word character at the place.
@(private = "file")
word_ends :: #force_inline proc "contextless" (text: string, at: int) -> bool {
	return at >= 0 && (at >= len(text) || !is_word(text[at]))
}

// `[+-]?\b(?:\d(?:_?\d)*(?:\.\d(?:_?\d)*)?(?:[eE][+-]?\d(?:_?\d)*)?|0x[\da-fA-F](?:_?[\da-fA-F])*(?:\.[\da-fA-F](?:_?[\da-fA-D])*)?(?:[pP][+-]?\d(?:_?\d)*)?)\b|\binf\b|\bnan(?::0x[\da-fA-F](?:_?[\da-fA-D])*)?\b`
// A number ends where no word character is after it, so the expression
// gives up its last parts until that is so: the exponent, then the
// digits after the point. A run of digits is never given up in part
// (a digit or `_` would be after it).
@(private = "file")
number :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	switch text[at] {
	case 'i':
		if has_at(text, at, "inf") && word_boundary(text, at) && word_ends(text, at + 3) {
			return at + 3, true
		}
		return at, false
	case 'n':
		if !has_at(text, at, "nan") || !word_boundary(text, at) {
			return at, false
		}
		if has_at(text, at + 3, ":0x") {
			if end = hex_digits_end(text, at + 6, true); word_ends(text, end) {
				return end, true
			}
		}
		return at + 3, word_ends(text, at + 3)
	}
	i := at
	if text[i] == '+' || text[i] == '-' {
		i += 1
	}
	if i >= len(text) || !is_digit(text[i]) || !word_boundary(text, i) {
		return at, false
	}
	whole := digits_end(text, i)
	fraction := -1
	if whole < len(text) && text[whole] == '.' {
		fraction = digits_end(text, whole + 1)
	}
	if end = exponent_end(text, fraction >= 0 ? fraction : whole, 'e'); word_ends(text, end) {
		return end, true
	}
	if word_ends(text, fraction) {
		return fraction, true
	}
	if word_ends(text, whole) {
		return whole, true
	}
	if has_at(text, i, "0x") {
		whole = hex_digits_end(text, i + 2, false)
		if whole < 0 {
			return at, false
		}
		fraction = -1
		if whole < len(text) && text[whole] == '.' {
			fraction = hex_digits_end(text, whole + 1, true)
		}
		if end = exponent_end(text, fraction >= 0 ? fraction : whole, 'p'); word_ends(text, end) {
			return end, true
		}
		if word_ends(text, fraction) {
			return fraction, true
		}
		if word_ends(text, whole) {
			return whole, true
		}
	}
	return at, false
}

wasm :: proc(shared: ^Common) -> ^Mode {
	BLOCK_COMMENT := COMMENT(lit("(;"), lit(";)"))
	BLOCK_COMMENT.contains = concat(BLOCK_COMMENT.contains, list(SELF))
	LINE_COMMENT := COMMENT(lit(";;"), LINE_END)

	FUNCTION_REFERENCE := mode(
		{
			begin = {match = function_reference, first = set("fc"), groups = 3},
			begin_scopes = scopes({.Keyword}, {}, {.Title, .Function_}),
		},
	)

	ARGUMENT := mode({scope = {.Variable}, begin = {match = argument, first = set("$")}})

	PARENS := mode({begin = {match = parens, first = set("()"), groups = 1}, scope = {.Punctuation}})

	// TODO: split out into variants
	NUMBER := mode({scope = {.Number}, begin = {match = number, first = set("+\\-\\din")}})

	TYPE := mode({begin = {match = type_match, first = set("if"), groups = 1}, scope = {.Type}})

	// TODO: split out into variants
	MATH_OPERATIONS := mode({scope = {.Keyword}, begin = {match = math_operation, before = .Word, first = set("if"), index = word_index(OPERATIONS[:]), groups = 1}})

	OFFSET_ALIGN := mode({begin = {match = offset_align, first = set("oa"), groups = 3}, begin_scopes = scopes({.Keyword}, {}, {.Operator})})

	return mode(
		{
			keywords = keywords({scope = {.Keyword}, words = KWS[:]}, pattern = {match = words_and_dots, first = set("\\w.")}),
			contains = list(
				LINE_COMMENT,
				BLOCK_COMMENT,
				OFFSET_ALIGN,
				ARGUMENT,
				PARENS,
				FUNCTION_REFERENCE,
				shared.QUOTE_STRING_MODE,
				TYPE,
				MATH_OPERATIONS,
				NUMBER,
			),
		},
	)
}
