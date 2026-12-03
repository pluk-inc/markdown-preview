// The grammar of JavaScript: a port of `src/languages/javascript.js` of
// the upstream.
package syntax

// What the grammar of TypeScript takes from this one (`exports` of the
// grammar in the upstream, and the modes that it changes).
Javascript :: struct {
	root:                ^Mode,
	KEYWORDS:            ^Keywords,
	PARAMS_CONTAINS:     []^Mode,
	// The two modes that have the list `PARAMS_CONTAINS` (in the upstream
	// they share the one list, so a change of it changes the two).
	PARAMS:              ^Mode,
	ARROW_PARAMS:        ^Mode,
	CLASS_REFERENCE:     ^Mode,
	// The modes with the labels "shebang" and "use_strict", and the one
	// of the scope `attr`.
	SHEBANG:             ^Mode,
	USE_STRICT:          ^Mode,
	ATTRIBUTE_HIGHLIGHT: ^Mode,
}

// `[A-Za-z0-9\\._:-]`: a character of the name of an element in a
// script.
@(private = "file")
is_tag_name :: #force_inline proc "contextless" (b: u8) -> bool {
	return is_letter(b) || is_digit(b) || b == '\\' || b == '.' || b == '_' || b == ':' || b == '-'
}

// `XML_TAG.begin`: `<[A-Za-z0-9\\._:-]+`
@(private = "file")
xml_tag_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '<' {
		return at, false
	}
	end = at + 1
	for end < len(text) && is_tag_name(text[end]) {
		end += 1
	}
	return end, end > at + 1
}

// `XML_TAG.end`: `\/[A-Za-z0-9\\._:-]+>|\/>`
@(private = "file")
xml_tag_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '/' {
		return at, false
	}
	end = at + 1
	for end < len(text) && is_tag_name(text[end]) {
		end += 1
	}
	if end < len(text) && text[end] == '>' {
		return end + 1, true
	}
	m.work += end - at
	return at, false
}

// `XML_SELF_CLOSING`: `<[A-Za-z0-9\\._:-]+\s*\/>`
@(private = "file")
xml_self_closing :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end, ok = xml_tag_begin(text, at, m)
	if !ok {
		return at, false
	}
	end = skip_spaces(text, end)
	if has_at(text, end, "/>") {
		return end + 2, true
	}
	m.work += end - at
	return at, false
}

// `hasClosingTag`: whether the text after a tag has the end of an
// element of its name (`</` and the name, which is bytes `name` to `end`
// of the text). The upstream looks through the rest of the text for
// each tag. Here the last answer is kept: a name that was looked for
// from an earlier place and found at a later one is there, and one that
// was not found is not there. The work of a look is counted low, as it
// only compares bytes.
@(private = "file")
has_closing_tag :: proc(text: string, name, end: int, m: ^Match) -> bool {
	if memo := &m.far; memo.text == raw_data(text) && memo.to <= end && text[memo.from:memo.to] == text[name:end] {
		if !memo.ok {
			return false
		}
		if memo.end >= end {
			return true
		}
	}
	word := text[name:end]
	found := -1
	for i := end; i + 2 + len(word) <= len(text); i += 1 {
		if text[i] == '<' && text[i + 1] == '/' && text[i + 2:i + 2 + len(word)] == word {
			found = i
			break
		}
	}
	m.work += ((found >= 0 ? found : len(text)) - end) / 16
	m.far = {text = raw_data(text), from = name, to = end, end = found, ok = found >= 0}
	return found >= 0
}

// `isTrulyOpeningTag`: whether a match of `XML_TAG.begin` is the start
// of an element and not, say, the types of a generic function. The
// match is none when it is not.
@(private = "file")
is_truly_opening_tag :: proc(text: string, index, end: int, m: ^Match, data: ^Mode_Data) -> (ignore: bool) {
	next: u8
	if end < len(text) {
		next = text[end]
	}
	// HTML should not include another raw `<` inside a tag
	// nested type?
	// `<Array<Array<number>>`, etc.
	// the , gives away that this is not HTML
	// `<T, A extends keyof T, V>`
	if next == '<' || next == ',' {
		return true
	}
	// `<something>`
	// Quite possibly a tag, lets look for a matching closing tag...
	if next == '>' {
		// if we cannot find a matching closing tag, then we
		// will ignore it
		if !has_closing_tag(text, index + 1, end, m) {
			ignore = true
		}
	}
	// `<blah />` (self-closing)
	// handled by simpleSelfClosing rule

	// some more template typing stuff
	//  <T = any>(key?: string) => Modify<
	after := skip_spaces(text, end)
	if after < len(text) && text[after] == '=' {
		return true
	}
	// `<From extends string>`
	// technically this could be HTML, but it smells like a type
	if after > end && has_at(text, after, "extends") && space_length(text, after + len("extends")) > 0 {
		return true
	}
	return ignore
}

// `[0-9](_?[0-9])*`, and the same for the digits of other bases: where
// the digits end; -1 for no digit at the place.
@(private = "file")
digits_end :: proc "contextless" (text: string, at: int, kind := Digits.Decimal) -> int {
	if at >= len(text) || !is_digit_of(text[at], kind) {
		return -1
	}
	return more_digits_end(text, at + 1, kind)
}

// `frac`: `\.([0-9](_?[0-9])*)`
@(private = "file")
frac_end :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) || text[at] != '.' {
		return -1
	}
	return digits_end(text, at + 1)
}

// `decimalInteger`: `0|[1-9](_?[0-9])*|0[0-7]*[89][0-9]*`. The places
// where it can end, in the order of the expression; `count` of them.
// The digits of one kind are all taken: what comes after a number in
// each expression is not a digit and not "_".
@(private = "file")
decimal_integer_ends :: proc "contextless" (text: string, at: int) -> (ends: [2]int, count: int) {
	if at >= len(text) || !is_digit(text[at]) {
		return
	}
	if text[at] != '0' {
		ends[0] = digits_end(text, at)
		return ends, 1
	}
	ends[0] = at + 1
	count = 1
	// DecimalIntegerLiteral, including Annex B NonOctalDecimalIntegerLiteral
	run := at + 1
	has_8_or_9 := false
	for run < len(text) && is_digit(text[run]) {
		has_8_or_9 ||= text[run] >= '8'
		run += 1
	}
	if has_8_or_9 {
		ends[1] = run
		count = 2
	}
	return
}

// `[eE][+-]?(` digits `)\b`: -1 for none.
@(private = "file")
exponent_end :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) || (text[at] != 'e' && text[at] != 'E') {
		return -1
	}
	digits := at + 1
	if digits < len(text) && (text[digits] == '+' || text[digits] == '-') {
		digits += 1
	}
	end := digits_end(text, digits)
	return end >= 0 && word_boundary(text, end) ? end : -1
}

// DecimalLiteral with an exponent:
// `(\b(decimalInteger)((frac)|\.)?|(frac))[eE][+-]?(decimalDigits)\b`
@(private = "file")
number_exponent :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if word_boundary(text, at) {
		ends, count := decimal_integer_ends(text, at)
		for integer in ends[:count] {
			if frac := frac_end(text, integer); frac >= 0 {
				if end = exponent_end(text, frac); end >= 0 {
					return end, true
				}
			}
			if integer < len(text) && text[integer] == '.' {
				if end = exponent_end(text, integer + 1); end >= 0 {
					return end, true
				}
			}
			if end = exponent_end(text, integer); end >= 0 {
				return end, true
			}
		}
	}
	if frac := frac_end(text, at); frac >= 0 {
		if end = exponent_end(text, frac); end >= 0 {
			return end, true
		}
	}
	return at, false
}

// DecimalLiteral: `\b(decimalInteger)\b((frac)\b|\.)?|(frac)\b`
@(private = "file")
number_decimal :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if word_boundary(text, at) {
		ends, count := decimal_integer_ends(text, at)
		for integer in ends[:count] {
			if !word_boundary(text, integer) {
				continue
			}
			if frac := frac_end(text, integer); frac >= 0 && word_boundary(text, frac) {
				return frac, true
			}
			if integer < len(text) && text[integer] == '.' {
				return integer + 1, true
			}
			return integer, true
		}
	}
	if frac := frac_end(text, at); frac >= 0 && word_boundary(text, frac) {
		return frac, true
	}
	return at, false
}

// DecimalBigIntegerLiteral: `\b(0|[1-9](_?[0-9])*)n\b`
@(private = "file")
number_big :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_digit(text[at]) || !word_boundary(text, at) {
		return at, false
	}
	end = text[at] == '0' ? at + 1 : digits_end(text, at)
	if end < len(text) && text[end] == 'n' && word_boundary(text, end + 1) {
		return end + 1, true
	}
	return at, false
}

// NonDecimalIntegerLiteral: `\b0[xX][0-9a-fA-F](_?[0-9a-fA-F])*n?\b`,
// `\b0[bB][0-1](_?[0-1])*n?\b` and `\b0[oO][0-7](_?[0-7])*n?\b`; the
// letter of the base is the word of the pattern.
@(private = "file")
number_based :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	letter := m.pattern.words[0][0]
	if at + 2 >= len(text) || text[at] != '0' || lower(text[at + 1]) != letter || !word_boundary(text, at) {
		return at, false
	}
	end = digits_end(text, at + 2, letter == 'x' ? .Hex : letter == 'b' ? .Binary : .Octal)
	if end < 0 {
		return at, false
	}
	if end < len(text) && text[end] == 'n' && word_boundary(text, end + 1) {
		return end + 1, true
	}
	return end, word_boundary(text, end)
}

// LegacyOctalIntegerLiteral (does not include underscore separators):
// `\b0[0-7]+n?\b`
@(private = "file")
number_legacy_octal :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '0' || !word_boundary(text, at) {
		return at, false
	}
	end = at + 1
	for end < len(text) && text[end] >= '0' && text[end] <= '7' {
		end += 1
	}
	if end == at + 1 {
		return at, false
	}
	if end < len(text) && text[end] == 'n' && word_boundary(text, end + 1) {
		return end + 1, true
	}
	return end, word_boundary(text, end)
}

// `.?html` and a backtick, and the same for the other languages in a
// template: the word of the pattern, with any one character of the line
// before it or with none. (The upstream writes `\.?` in a string, which
// is `.?` in the expression.)
@(private = "file")
template_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	word := m.pattern.words[0]
	if n := dot_length(text, at); n > 0 && has_at(text, at + n, word) {
		return at + n + len(word), true
	}
	if has_at(text, at, word) {
		return at + len(word), true
	}
	return at, false
}

// `\/\*\*(?!\/)`
@(private = "file")
jsdoc_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "/**") || (at + 3 < len(text) && text[at + 3] == '/') {
		return at, false
	}
	return at + 3, true
}

// `(?=@[A-Za-z]+)`
@(private = "file")
before_doctag :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return at, at + 1 < len(text) && text[at] == '@' && is_letter(text[at + 1])
}

// `IDENT_RE` and `(?=\s*(-)|$)`: a name before a dash, or at the end of
// a line.
@(private = "file")
doc_variable :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = js_ident_end(text, at)
	if end < 0 {
		return at, false
	}
	dash := skip_spaces(text, end)
	if (dash < len(text) && text[dash] == '-') || at_line_end(text, end) {
		return end, true
	}
	m.work += dash - at
	return at, false
}

// `(?=[^\n])\s`: a white space that is no line feed. It eats spaces
// (not newlines) so we can find types or variables.
@(private = "file")
space_not_line_feed :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] == '\n' {
		return at, false
	}
	n := space_length(text, at)
	return at + n, n > 0
}

// `\$\d+`
@(private = "file")
dollar_digits :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '$' || !is_digit(text[at + 1]) {
		return at, false
	}
	end = at + 2
	for end < len(text) && is_digit(text[end]) {
		end += 1
	}
	return end, true
}

// `(\s*)\(`. The expression is tried at each character of a run of
// white space, and the answer is the same for each: what is after the
// run. The answer is kept for the run.
@(private = "file")
spaces_paren :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at < len(text) && text[at] == '(' {
		m.groups[1] = {at, at}
		return at + 1, true
	}
	if space_length(text, at) == 0 {
		return at, false
	}
	owner := rawptr(spaces_paren)
	kept_end, kept_ok, known := memo_get(m, owner, text, at)
	if !known {
		kept_end = skip_spaces(text, at)
		kept_ok = kept_end < len(text) && text[kept_end] == '('
		memo_set(m, owner, text, at, kept_end, kept_end, kept_ok)
	}
	if !kept_ok {
		return at, false
	}
	m.groups[1] = {at, kept_end}
	return kept_end + 1, true
}

// The class names: the list of the upstream as one expression,
// `\bJSON|\b[A-Z][a-z]+([A-Z][a-z]*|\d)*|\b[A-Z]{2,}([A-Z][a-z]+|\d)+([A-Z][a-z]*)*|\b[A-Z]{2,}[a-z]+([A-Z][a-z]+|\d)*([A-Z][a-z]*)*`
// Nothing comes after a name in the expression, so each part takes all
// that it can.
@(private = "file")
class_reference :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	is_upper :: #force_inline proc "contextless" (text: string, at: int) -> bool {
		return at < len(text) && text[at] >= 'A' && text[at] <= 'Z'
	}
	is_small :: #force_inline proc "contextless" (text: string, at: int) -> bool {
		return at < len(text) && text[at] >= 'a' && text[at] <= 'z'
	}
	// `([A-Z][a-z]+|\d)*` and then `([A-Z][a-z]*)*`
	rest :: proc "contextless" (text: string, at: int) -> int {
		end := at
		for {
			if end < len(text) && is_digit(text[end]) {
				end += 1
			} else if is_upper(text, end) && is_small(text, end + 1) {
				end += 2
				for is_small(text, end) {
					end += 1
				}
			} else {
				break
			}
		}
		for is_upper(text, end) {
			end += 1
			for is_small(text, end) {
				end += 1
			}
		}
		return end
	}
	if !is_upper(text, at) || !word_boundary(text, at) {
		return at, false
	}
	// Hard coded exceptions
	if has_at(text, at, "JSON") {
		return at + 4, true
	}
	// Float32Array, OutT: a word, and then words and digits; a small
	// letter is of the name only after a letter.
	if is_small(text, at + 1) {
		end = at + 2
		for is_small(text, end) {
			end += 1
		}
		for {
			if end < len(text) && is_digit(text[end]) {
				end += 1
			} else if is_upper(text, end) {
				end += 1
				for is_small(text, end) {
					end += 1
				}
			} else {
				break
			}
		}
		return end, true
	}
	capitals := at
	for is_upper(text, capitals) {
		capitals += 1
	}
	if capitals - at < 2 {
		return at, false
	}
	// CSSFactory, CSSFactoryT: the capitals, and then a digit or a word.
	// Before a word, the last capital is the first letter of the word, and
	// two capitals at least are before it.
	if capitals < len(text) && is_digit(text[capitals]) {
		return rest(text, capitals), true
	}
	if is_small(text, capitals) {
		if capitals - at >= 3 {
			return rest(text, capitals - 1), true
		}
		// FPs, FPsT
		end = capitals
		for is_small(text, end) {
			end += 1
		}
		return rest(text, end), true
	}
	// P
	// single letters are not highlighted
	// BLAH
	// this will be flagged as a UPPER_CASE_CONSTANT instead
	return at, false
}

// `^\s*['"]use (strict|asm)['"]`, with the words of the pattern (the
// grammar of TypeScript has "strict" alone). The white space is the same
// for each place of a run of it, and what is after it is kept for the
// run.
use_strict :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !at_line_start(text, at) {
		return at, false
	}
	quote := at
	if space_length(text, at) > 0 {
		owner := rawptr(use_strict)
		known: bool
		if quote, ok, known = memo_get(m, owner, text, at); !known {
			quote = skip_spaces(text, at)
			ok = quote < len(text) && (text[quote] == '\'' || text[quote] == '"')
			memo_set(m, owner, text, at, quote, quote, ok)
		}
		if !ok {
			return at, false
		}
	}
	if quote >= len(text) || (text[quote] != '\'' && text[quote] != '"') || !has_at(text, quote + 1, "use ") {
		return at, false
	}
	for word in m.pattern.words {
		end = quote + 5 + len(word)
		if has_at(text, quote + 5, word) && end < len(text) && (text[end] == '\'' || text[end] == '"') {
			return end + 1, true
		}
	}
	return at, false
}

// `IDENT_RE` and `(?=:)`: a name before a colon. The answer is the same
// at each character of a name, and it is kept for the name.
@(private = "file")
attr_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_ident_start(text[at]) {
		return at, false
	}
	owner := rawptr(attr_match)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	end = js_ident_end(text, at)
	ok = end < len(text) && text[end] == ':'
	memo_set(m, owner, text, at, end, end, ok)
	return ok ? end : at, ok
}

// `\(` `[^()]*(\(` `[^()]*(\(` `[^()]*` `\)[^()]*)*` `\)[^()]*)*` `\)`:
// parentheses with at most two more pairs inside one another; -1 for
// none. We have to count the parens to make sure we actually have the
// correct bounding ( ).
@(private = "file")
parens_end :: proc(text: string, at: int, m: ^Match) -> int {
	if at >= len(text) || text[at] != '(' {
		return -1
	}
	depth := 1
	for i := at + 1; i < len(text); i += 1 {
		switch text[i] {
		case '(':
			depth += 1
			if depth > 3 {
				m.work += i - at
				return -1
			}
		case ')':
			depth -= 1
			if depth == 0 {
				return i + 1
			}
		}
	}
	m.work += len(text) - at
	return -1
}

// `FUNC_LEAD_IN_RE`: the parentheses of `parens_end`, or
// `UNDERSCORE_IDENT_RE`, and then `\s*=>`; -1 for none.
@(private = "file")
func_lead_in_end :: proc(text: string, at: int, m: ^Match) -> int {
	if after := parens_end(text, at, m); after >= 0 {
		if arrow := skip_spaces(text, after); has_at(text, arrow, "=>") {
			return arrow + 2
		}
		return -1
	}
	if name, ok := underscore_ident_re(text, at, m); ok {
		if arrow := skip_spaces(text, name); has_at(text, arrow, "=>") {
			return arrow + 2
		}
		m.work += name - at
	}
	return -1
}

@(private = "file")
func_lead_in :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = func_lead_in_end(text, at, m)
	return end >= 0 ? end : at, end >= 0
}

// `\s*=>`
@(private = "file")
spaces_arrow :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = skip_spaces(text, at)
	if has_at(text, end, "=>") {
		return end + 2, true
	}
	m.work += end - at
	return at, false
}

// The list `[/const|var|let/, /\s+/, IDENT_RE, /\s*/, /=\s*/, /(async\s*)?/, (?=FUNC_LEAD_IN_RE)]`:
// a variable that gets a function with an arrow.
@(private = "file")
function_variable :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	word := 0
	for keyword in ([?]string{"const", "var", "let"}) {
		if has_at(text, at, keyword) {
			word = len(keyword)
			break
		}
	}
	if word == 0 {
		return at, false
	}
	// The name is read only after white space: the word is tried at each
	// place of a line of the word with nothing between ("letletlet"), and
	// the rest of that line is no name of it.
	name := skip_spaces(text, at + word)
	if name == at + word {
		return at, false
	}
	name_end := js_ident_end(text, name)
	if name_end < 0 {
		return at, false
	}
	equals := skip_spaces(text, name_end)
	if equals >= len(text) || text[equals] != '=' {
		return at, false
	}
	value := skip_spaces(text, equals + 1)
	// async is optional: with it first, and then with none.
	end = -1
	if has_at(text, value, "async") {
		if after := skip_spaces(text, value + 5); func_lead_in_end(text, after, m) >= 0 {
			end = after
		}
	}
	if end < 0 {
		if func_lead_in_end(text, value, m) < 0 {
			return at, false
		}
		end = value
	}
	m.groups[1] = {at, at + word}
	m.groups[2] = {at + word, name}
	m.groups[3] = {name, name_end}
	m.groups[4] = {name_end, equals}
	m.groups[5] = {equals, value}
	m.groups[6] = {value, end}
	m.groups[7] = {end, end}
	return end, true
}

// `(` `RE_STARTERS_RE` `|\b(case|return|throw)\b)\s*`: what can be
// before a value.
@(private = "file")
value_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if n := re_starter_length(text, at); n > 0 {
		return skip_spaces(text, at + n), true
	}
	if !word_boundary(text, at) {
		return at, false
	}
	for word in ([?]string{"case", "return", "throw"}) {
		if has_at(text, at, word) && word_boundary(text, at + len(word)) {
			return skip_spaces(text, at + len(word)), true
		}
	}
	return at, false
}

// The list `[/function/, /\s+/, IDENT_RE, /(?=\s*\()/]`
@(private = "file")
function_named :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "function") {
		return at, false
	}
	// The name is read only after white space, as in `function_variable`.
	name := skip_spaces(text, at + 8)
	if name == at + 8 {
		return at, false
	}
	end = js_ident_end(text, name)
	if end < 0 {
		return at, false
	}
	paren := skip_spaces(text, end)
	if paren >= len(text) || text[paren] != '(' {
		return at, false
	}
	m.groups[1] = {at, at + 8}
	m.groups[2] = {at + 8, name}
	m.groups[3] = {name, end}
	m.groups[4] = {end, end}
	return end, true
}

// The list `[/function/, /\s*(?=\()/]`: anonymous function
@(private = "file")
function_anonymous :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "function") {
		return at, false
	}
	end = skip_spaces(text, at + 8)
	if end >= len(text) || text[end] != '(' {
		return at, false
	}
	m.groups[1] = {at, at + 8}
	m.groups[2] = {at + 8, end}
	return end, true
}

// `\b(?!function)` `UNDERSCORE_IDENT_RE` `\(`, the parentheses of
// `parens_end`, and `\s*\{`: a name, its parameters and the start of a
// body.
@(private = "file")
function_shorthand :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !word_boundary(text, at) || has_at(text, at, "function") {
		return at, false
	}
	name: int
	name, ok = underscore_ident_re(text, at, m)
	if !ok {
		return at, false
	}
	after := parens_end(text, name, m)
	if after < 0 {
		return at, false
	}
	end = skip_spaces(text, after)
	if end < len(text) && text[end] == '{' {
		return end + 1, true
	}
	m.work += end - at
	return at, false
}

// `\.(?=` `IDENT_RE` `(?![0-9A-Za-z$_(]))`: a dot before a name that is
// not called.
@(private = "file")
property_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '.' {
		return at, false
	}
	name := js_ident_end(text, at + 1)
	if name < 0 || (name < len(text) && text[name] == '(') {
		return at, false
	}
	return at + 1, true
}

// `\$` and `IDENT_RE`
@(private = "file")
dollar_ident :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '$' {
		return at, false
	}
	end = js_ident_end(text, at + 1)
	return end >= 0 ? end : at, end >= 0
}

// `\bconstructor(?=\s*\()`
@(private = "file")
constructor_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "constructor") || !word_boundary(text, at) {
		return at, false
	}
	end = at + len("constructor")
	paren := skip_spaces(text, end)
	if paren >= len(text) || text[paren] != '(' {
		return at, false
	}
	m.groups[1] = {at, end}
	return end, true
}

// `\b` `(?!` each word of the pattern and `\s*\(` `)` `IDENT_RE`
// `(?=\s*\()`: the name of a function that is called, but not one of
// the words. What is after a name is the same for each place of the
// name, and it is kept for the name.
@(private = "file")
function_call :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_ident_start(text[at]) || !word_boundary(text, at) {
		return at, false
	}
	owner := rawptr(function_call)
	known: bool
	if end, ok, known = memo_get(m, owner, text, at); !known {
		end = js_ident_end(text, at)
		paren := skip_spaces(text, end)
		ok = paren < len(text) && text[paren] == '('
		memo_set(m, owner, text, at, end, end, ok)
	}
	if !ok {
		return at, false
	}
	for word in m.pattern.words {
		if has_at(text, at, word) {
			if paren := skip_spaces(text, at + len(word)); paren < len(text) && text[paren] == '(' {
				return at, false
			}
		}
	}
	return end, true
}

// `\b[A-Z][A-Z_0-9]+\b`
@(private = "file")
upper_case_constant :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] < 'A' || text[at] > 'Z' || !word_boundary(text, at) {
		return at, false
	}
	end = at + 1
	for end < len(text) && ((text[end] >= 'A' && text[end] <= 'Z') || text[end] == '_' || is_digit(text[end])) {
		end += 1
	}
	return end, end > at + 1 && word_boundary(text, end)
}

// The list `[/class/, /\s+/, IDENT_RE, /\s+/, /extends/, /\s+/,` `IDENT_RE` `(\.` `IDENT_RE` `)*]`:
// class Car extends vehicle
@(private = "file")
class_extends :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end, ok = class_name(text, at, m)
	if !ok {
		return at, false
	}
	extends := skip_spaces(text, end)
	if extends == end || !has_at(text, extends, "extends") {
		return at, false
	}
	parent := skip_spaces(text, extends + 7)
	parent_end := js_ident_end(text, parent)
	if parent == extends + 7 || parent_end < 0 {
		return at, false
	}
	for parent_end < len(text) && text[parent_end] == '.' {
		next := js_ident_end(text, parent_end + 1)
		if next < 0 {
			break
		}
		parent_end = next
	}
	m.groups[4] = {end, extends}
	m.groups[5] = {extends, extends + 7}
	m.groups[6] = {extends + 7, parent}
	m.groups[7] = {parent, parent_end}
	return parent_end, true
}

// The list `[/class/, /\s+/, IDENT_RE]`: class Car
@(private = "file")
class_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "class") {
		return at, false
	}
	// The name is read only after white space, as in `function_variable`.
	name := skip_spaces(text, at + 5)
	if name == at + 5 {
		return at, false
	}
	end = js_ident_end(text, name)
	if end < 0 {
		return at, false
	}
	m.groups[1] = {at, at + 5}
	m.groups[2] = {at + 5, name}
	m.groups[3] = {name, end}
	return end, true
}

// The list `[/get|set/, /\s+/, IDENT_RE, /(?=\()/]`
@(private = "file")
getter_or_setter :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "get") && !has_at(text, at, "set") {
		return at, false
	}
	// The name is read only after white space, as in `function_variable`.
	name := skip_spaces(text, at + 3)
	if name == at + 3 {
		return at, false
	}
	end = js_ident_end(text, name)
	if end < 0 || end >= len(text) || text[end] != '(' {
		return at, false
	}
	m.groups[1] = {at, at + 3}
	m.groups[2] = {at + 3, name}
	m.groups[3] = {name, end}
	m.groups[4] = {end, end}
	return end, true
}

// `\$[(.]`
@(private = "file")
dollar_call :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 < len(text) && text[at] == '$' && (text[at + 1] == '(' || text[at + 1] == '.') {
		return at + 2, true
	}
	return at, false
}

// `#(?![$_A-Za-z])`
@(private = "file")
illegal_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '#' || (at + 1 < len(text) && is_ident_start(text[at + 1])) {
		return at, false
	}
	return at + 1, true
}

javascript_grammar :: proc(shared: ^Common) -> Javascript {
	IDENT_RE := Pattern{match = js_ident_re, first = set(JS_IDENT_FIRST)}
	FRAGMENT := Mode{begin = lit("<>"), end = lit("</>")}
	// to avoid some special cases inside isTrulyOpeningTag
	XML_SELF_CLOSING := Pattern{match = xml_self_closing, first = set("<")}
	XML_TAG_BEGIN := Pattern{match = xml_tag_begin, first = set("<")}
	XML_TAG_END := Pattern{match = xml_tag_end, first = set("/")}

	BUILT_INS := make([dynamic]string)
	append(&BUILT_INS, ..ECMASCRIPT_BUILT_IN_GLOBALS[:])
	append(&BUILT_INS, ..ECMASCRIPT_TYPES[:])
	append(&BUILT_INS, ..ECMASCRIPT_ERROR_TYPES[:])
	KEYWORDS := keywords(
		{scope = {.Keyword}, words = ECMASCRIPT_KEYWORDS[:]},
		{scope = {.Literal}, words = ECMASCRIPT_LITERALS[:]},
		{scope = {.Built_In}, words = BUILT_INS[:]},
		{scope = {.Variable, .Language_}, words = ECMASCRIPT_BUILT_IN_VARIABLES[:]},
		pattern = IDENT_RE,
	)

	// https://tc39.es/ecma262/#sec-literals-numeric-literals
	NUMBER := mode(
		{
			scope = {.Number},
			variants = variants(
				{begin = {match = number_exponent, first = set("\\d.")}},
				{begin = {match = number_decimal, first = set("\\d.")}},
				{begin = {match = number_big, before = .Word, first = set("\\d")}},
				{begin = {match = number_based, first = set("0"), words = one("x")}},
				{begin = {match = number_based, first = set("0"), words = one("b")}},
				{begin = {match = number_based, first = set("0"), words = one("o")}},
				{begin = {match = number_legacy_octal, before = .Word, first = set("0")}},
			),
		},
	)

	SUBST := mode({scope = {.Subst}, begin = lit("${"), end = lit("}"), keywords = KEYWORDS})
	// A template of another language: the start has no end of its own
	// (`end: ''`), and the mode after it has the text of the language.
	template :: proc(shared: ^Common, word: string, language: string, SUBST: ^Mode) -> ^Mode {
		return mode(
			{
				// `.?` and the word: the word is at the place, or after
				// the one byte of a character of ASCII, or after a
				// character of more bytes.
				begin = {
					match = template_begin,
					first = ANY,
					second = new_clone(Second{sure = either_first(first_of_words(one(word)), set("\\u")), bytes = first_of_words(one(word))}),
					words = one(word),
				},
				starts = mode({end = lit("`"), contains = list(shared.BACKSLASH_ESCAPE, SUBST), sub_language = language}),
			},
		)
	}
	HTML_TEMPLATE := template(shared, "html`", "xml", SUBST)
	CSS_TEMPLATE := template(shared, "css`", "css", SUBST)
	GRAPHQL_TEMPLATE := template(shared, "gql`", "graphql", SUBST)
	TEMPLATE_STRING := mode({scope = {.String}, begin = lit("`"), end = lit("`"), contains = list(shared.BACKSLASH_ESCAPE, SUBST)})
	JSDOC_COMMENT := COMMENT(
		Pattern{match = jsdoc_begin, first = set("/")},
		lit("*/"),
		mode(
			{
				begin = {match = before_doctag, first = set("@")},
				contains = list(
					mode({scope = {.Doctag}, begin = {match = at_letters, first = set("@")}}),
					mode({scope = {.Type}, begin = lit("{"), end = lit("}"), flags = {.Exclude_End, .Exclude_Begin}}),
					mode({scope = {.Variable}, begin = {match = doc_variable, first = set(JS_IDENT_FIRST), groups = 1}, flags = {.Ends_Parent}}),
					// eat spaces (not newlines) so we can find
					// types or variables
					mode({begin = {match = space_not_line_feed, first = set("\\s")}}),
				),
			},
		),
	)
	COMMENT := mode({scope = {.Comment}, variants = variants(JSDOC_COMMENT^, shared.C_BLOCK_COMMENT_MODE^, shared.C_LINE_COMMENT_MODE^)})
	SUBST_INTERNALS := list(
		shared.APOS_STRING_MODE,
		shared.QUOTE_STRING_MODE,
		HTML_TEMPLATE,
		CSS_TEMPLATE,
		GRAPHQL_TEMPLATE,
		TEMPLATE_STRING,
		// Skip numbers when they are part of a variable name
		mode({begin = {match = dollar_digits, first = set("$")}}),
		NUMBER,
		// This is intentional:
		// (no REGEXP_MODE here, as in the upstream)
	)
	SUBST.contains = concat(
		SUBST_INTERNALS,
		list(
			// we need to pair up {} inside our subst to prevent
			// it from ending too early by matching another }
			mode({begin = lit("{"), end = lit("}"), keywords = KEYWORDS, contains = concat(list(SELF), SUBST_INTERNALS)}),
		),
	)
	SUBST_AND_COMMENTS := concat(list(COMMENT), SUBST.contains)
	SPACES_PAREN := Pattern{match = spaces_paren, first = set("\\s("), groups = 1}
	PARAMS_CONTAINS := concat(
		SUBST_AND_COMMENTS,
		list(
			// eat recursive parens in sub expressions
			mode({begin = SPACES_PAREN, end = lit(")"), keywords = KEYWORDS, contains = concat(list(SELF), SUBST_AND_COMMENTS)}),
		),
	)
	PARAMS := mode(
		{
			scope = {.Params},
			// convert this to negative lookbehind in v12
			begin = SPACES_PAREN, // to match the parms with
			end = lit(")"),
			flags = {.Exclude_Begin, .Exclude_End},
			keywords = KEYWORDS,
			contains = PARAMS_CONTAINS,
		},
	)

	// ES6 classes
	CLASS_OR_EXTENDS := mode(
		{
			variants = variants(
				// class Car extends vehicle
				{
					begin = {match = class_extends, first = set("c"), groups = 7},
					begin_scopes = scopes({.Keyword}, {}, {.Title, .Class_}, {}, {.Keyword}, {}, {.Title, .Class_, .Inherited__}),
				},
				// class Car
				{begin = {match = class_name, first = set("c"), groups = 3}, begin_scopes = scopes({.Keyword}, {}, {.Title, .Class_})},
			),
		},
	)

	// The upstream gives the mode the names of the types of the language
	// as keywords with no scope, for relevance only: they have no span.
	CLASS_REFERENCE := mode({begin = {match = class_reference, first = set("A-Z")}, scope = {.Title, .Class_}})

	USE_STRICT := mode({scope = {.Meta}, begin = {match = use_strict, before = .Line, first = set("\\s'\""), words = words("strict", "asm")}})

	FUNCTION_DEFINITION := mode(
		{
			variants = variants(
				{begin = {match = function_named, first = set("f"), groups = 4}, begin_scopes = scopes({.Keyword}, {}, {.Title, .Function_}, {})},
				// anonymous function
				{begin = {match = function_anonymous, first = set("f"), groups = 2}, begin_scopes = scopes({.Keyword}, {})},
			),
			contains = list(PARAMS),
			illegal = lit("%"),
		},
	)

	UPPER_CASE_CONSTANT := mode({begin = {match = upper_case_constant, before = .Word, first = set("A-Z")}, scope = {.Variable, .Constant_}})

	not_called := make([dynamic]string)
	append(&not_called, ..ECMASCRIPT_BUILT_IN_GLOBALS[:])
	append(&not_called, "super", "import", "await")
	FUNCTION_CALL := mode({begin = {match = function_call, before = .Word, first = set(JS_IDENT_FIRST), words = not_called[:]}, scope = {.Title, .Function_}})

	PROPERTY_ACCESS := mode(
		{
			begin = {match = property_begin, first = set(".")},
			end = IDENT_RE,
			flags = {.Exclude_Begin},
			keywords = keywords({scope = {.Keyword}, words = words("prototype")}),
			scope = {.Property},
		},
	)

	GETTER_OR_SETTER := mode(
		{
			begin = {match = getter_or_setter, first = set("gs"), groups = 4},
			begin_scopes = scopes({.Keyword}, {}, {.Title, .Function_}, {}),
			contains = list(
				mode({begin = lit("()")}), // eat to avoid empty params
				PARAMS,
			),
		},
	)

	FUNC_LEAD_IN_RE := Pattern{match = func_lead_in, first = set("(a-zA-Z_"), groups = 3}

	FUNCTION_VARIABLE := mode(
		{
			begin = {match = function_variable, first = set("cvl"), groups = 7},
			keywords = keywords({scope = {.Keyword}, words = words("async")}),
			begin_scopes = scopes({.Keyword}, {}, {.Title, .Function_}, {}, {}, {}, {}),
			contains = list(PARAMS),
		},
	)

	// JSX: an element in a script. The upstream writes the three kinds as
	// variants; the element in an element is the same for each.
	XML_INSIDE := list(mode({begin = XML_TAG_BEGIN, end = XML_TAG_END, flags = {.Skip}, contains = list(SELF)}))
	JSX := mode(
		{
			variants = variants(
				{begin = FRAGMENT.begin, end = FRAGMENT.end},
				{begin = XML_SELF_CLOSING},
				{
					begin = XML_TAG_BEGIN,
					// we carefully check the opening tag to see if it truly
					// is a tag and not a false positive
					on_begin = is_truly_opening_tag,
					end = XML_TAG_END,
				},
			),
			sub_language = "xml",
			contains = XML_INSIDE,
		},
	)

	NODE_SHEBANG := SHEBANG(words("node"))
	ATTRIBUTE_HIGHLIGHT := mode({scope = {.Attr}, begin = {match = attr_match, first = set(JS_IDENT_FIRST)}})
	ARROW_PARAMS := mode(
		{
			scope = {.Params},
			begin = SPACES_PAREN,
			end = lit(")"),
			flags = {.Exclude_Begin, .Exclude_End},
			keywords = KEYWORDS,
			contains = PARAMS_CONTAINS,
		},
	)

	root := mode(
		{
			keywords = KEYWORDS,
			illegal = {match = illegal_match, first = set("#")},
			contains = list(
				NODE_SHEBANG,
				USE_STRICT,
				shared.APOS_STRING_MODE,
				shared.QUOTE_STRING_MODE,
				HTML_TEMPLATE,
				CSS_TEMPLATE,
				GRAPHQL_TEMPLATE,
				TEMPLATE_STRING,
				COMMENT,
				// Skip numbers when they are part of a variable name
				mode({begin = {match = dollar_digits, first = set("$")}}),
				NUMBER,
				CLASS_REFERENCE,
				ATTRIBUTE_HIGHLIGHT,
				FUNCTION_VARIABLE,
				mode(
					{ 	// "value" container
						begin = {match = value_begin, first = set("!%&*+,\\-/:;<=>?[{(^|~crt"), groups = 2},
						keywords = keywords({scope = {.Keyword}, words = words("return", "throw", "case")}),
						contains = list(
							COMMENT,
							shared.REGEXP_MODE,
							mode(
								{
									scope = {.Function},
									// we have to count the parens to make sure we actually have the
									// correct bounding ( ) before the =>.  There could be any number of
									// sub-expressions inside also surrounded by parens.
									begin = FUNC_LEAD_IN_RE,
									flags = {.Return_Begin},
									end = {match = spaces_arrow, first = set("\\s=")},
									// The upstream writes these three as the variants of a
									// mode of the scope `params`, and the second of them
									// with no scope.
									contains = list(
										mode({scope = {.Params}, begin = {match = underscore_ident_re, first = set("a-zA-Z_")}}),
										mode({begin = {match = empty_parens, first = set("(")}, flags = {.Skip}}),
										ARROW_PARAMS,
									),
								},
							),
							mode({begin = lit(",")}), // could be a comma delimited list of params to a function call
							mode({begin = {match = spaces, first = set("\\s")}}),
							JSX,
						),
					},
				),
				FUNCTION_DEFINITION,
				// prevent this from getting swallowed up by function
				// since they appear "function like"
				mode({begin_keywords = "while if switch catch for"}),
				mode(
					{
						// we have to count the parens to make sure we actually have the correct
						// bounding ( ).  There could be any number of sub-expressions inside
						// also surrounded by parens.
						begin = {match = function_shorthand, before = .Word, first = set("a-zA-Z_"), groups = 2},
						flags = {.Return_Begin},
						contains = list(PARAMS, mode(inherit(shared.TITLE_MODE^, {begin = IDENT_RE, scope = {.Title, .Function_}}))),
					},
				),
				// catch ... so it won't trigger the property rule below
				mode({begin = lit("...")}),
				PROPERTY_ACCESS,
				// hack: prevents detection of keywords in some circumstances
				// .keyword()
				// $keyword = x
				mode({begin = {match = dollar_ident, first = set("$")}}),
				mode({begin = {match = constructor_match, before = .Word, first = set("c"), groups = 1}, begin_scopes = scopes({.Title, .Function_}), contains = list(PARAMS)}),
				FUNCTION_CALL,
				UPPER_CASE_CONSTANT,
				CLASS_OR_EXTENDS,
				GETTER_OR_SETTER,
				mode({begin = {match = dollar_call, first = set("$")}}), // relevance booster for a pattern common to JS libs: `$(something)` and `$.something`
			),
		},
	)
	return {
		root = root,
		KEYWORDS = KEYWORDS,
		PARAMS_CONTAINS = PARAMS_CONTAINS,
		PARAMS = PARAMS,
		ARROW_PARAMS = ARROW_PARAMS,
		CLASS_REFERENCE = CLASS_REFERENCE,
		SHEBANG = NODE_SHEBANG,
		USE_STRICT = USE_STRICT,
		ATTRIBUTE_HIGHLIGHT = ATTRIBUTE_HIGHLIGHT,
	}
}

javascript :: proc(shared: ^Common) -> ^Mode {
	return javascript_grammar(shared).root
}
