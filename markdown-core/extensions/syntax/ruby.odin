// The grammar of Ruby: a port of `src/languages/ruby.js` of the
// upstream.
package syntax

@(private = "file")
CONSTANTS := [?]string{"__FILE__", "__LINE__", "__ENCODING__"}

@(private = "file")
LANGUAGE_VARIABLES := [?]string{"self", "super"}

// The keywords, with `PSEUDO_KWS` at their end: very popular built-ins
// that one might even assume are actual keywords.
@(private = "file")
KEYWORDS := [?]string {
	"alias", "and", "begin", "BEGIN", "break", "case", "class", "defined", "do", "else", "elsif",
	"end", "END", "ensure", "for", "if", "in", "module", "next", "not", "or", "redo", "require",
	"rescue", "retry", "return", "then", "undef", "unless", "until", "when", "while", "yield",
	"include", "extend", "prepend", "public", "private", "protected", "raise", "throw",
}

@(private = "file")
BUILT_INS := [?]string {
	"proc", "lambda", "attr_accessor", "attr_reader", "attr_writer", "define_method",
	"private_constant", "module_function",
}

@(private = "file")
LITERALS := [?]string{"true", "false", "nil"}

@(private = "file")
is_upper :: #force_inline proc "contextless" (b: u8) -> bool {
	return b >= 'A' && b <= 'Z'
}

// `[a-z0-9]`
@(private = "file")
is_small_or_digit :: #force_inline proc "contextless" (b: u8) -> bool {
	return (b >= 'a' && b <= 'z') || is_digit(b)
}

// `[\x20-\x7e]`
@(private = "file")
is_printable :: #force_inline proc "contextless" (text: string, at: int) -> bool {
	return at < len(text) && text[at] >= 0x20 && text[at] <= 0x7e
}

// `RUBY_METHOD_RE`:
// `([a-zA-Z_]\w*[!?=]?|[-+~]@|<<|>>|=~|===?|<=>|[<>]=?|\*\*|[-/+%^&*~`|]|\[\]=?)`
// Where the name of a method ends; -1 for none. The first choice in this
// order that matches is the match.
@(private = "file")
method_end :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return -1
	}
	b := text[at]
	if is_letter(b) || b == '_' {
		end := word_end(text, at + 1)
		if end < len(text) && (text[end] == '!' || text[end] == '?' || text[end] == '=') {
			end += 1
		}
		return end
	}
	if (b == '-' || b == '+' || b == '~') && at + 1 < len(text) && text[at + 1] == '@' {
		return at + 2
	}
	for choice in ([?]string{"<<", ">>", "=~", "===", "==", "<=>"}) {
		if has_at(text, at, choice) {
			return at + len(choice)
		}
	}
	switch b {
	case '<', '>':
		return at + 1 < len(text) && text[at + 1] == '=' ? at + 2 : at + 1
	case '*':
		return at + 1 < len(text) && text[at + 1] == '*' ? at + 2 : at + 1
	case '-', '/', '+', '%', '^', '&', '~', '`', '|':
		return at + 1
	case '[':
		if has_at(text, at, "[]") {
			return at + 2 < len(text) && text[at + 2] == '=' ? at + 3 : at + 2
		}
	}
	return -1
}

// `RUBY_METHOD_RE` as the start of a mode.
@(private = "file")
method_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = method_end(text, at)
	if end < 0 {
		return at, false
	}
	m.groups[1] = {at, end}
	return end, true
}

// `CLASS_NAME_RE`:
// `(?:\b([A-Z]+[a-z0-9]+)+|\b([A-Z]+[a-z0-9]+)+[A-Z]+)`
// A name in camel case, and the same with capitals at its end. `first`
// is the end of the first choice, which is the match when nothing has to
// come after the name. `second` is the end of the second choice with all
// its capitals: the one other end after which something that is not a
// letter or a digit can come. -1 for none.
@(private = "file")
class_name_ends :: proc "contextless" (text: string, at: int) -> (first, second: int) {
	first, second = -1, -1
	if at >= len(text) || !is_upper(text[at]) || !word_boundary(text, at) {
		return
	}
	i := at
	for {
		capitals := i
		for capitals < len(text) && is_upper(text[capitals]) {
			capitals += 1
		}
		if capitals == i {
			return
		}
		small := capitals
		for small < len(text) && is_small_or_digit(text[small]) {
			small += 1
		}
		if small == capitals {
			if first >= 0 {
				second = capitals
			}
			return
		}
		first = small
		i = small
	}
}

// `(::\w+)*` from a place: where it ends.
@(private = "file")
namespace_end :: proc "contextless" (text: string, at: int) -> int {
	end := at
	for has_at(text, end, "::") && end + 2 < len(text) && is_word(text[end + 2]) {
		end += 3
		end = word_end(text, end)
	}
	return end
}

// `CLASS_NAME_WITH_NAMESPACE_RE` with nothing after it: where it ends;
// -1 for none.
@(private = "file")
class_path_end :: proc "contextless" (text: string, at: int) -> int {
	first, _ := class_name_ends(text, at)
	return first < 0 ? -1 : namespace_end(text, first)
}

// `CLASS_NAME_RE`: the name of a class that is used.
@(private = "file")
class_reference :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end, _ = class_name_ends(text, at)
	return end < 0 ? at : end, end >= 0
}

// The list `[/class\s+/, CLASS_NAME_WITH_NAMESPACE_RE, /\s+<\s+/, CLASS_NAME_WITH_NAMESPACE_RE]`
@(private = "file")
class_inherits :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "class") {
		return at, false
	}
	name := skip_spaces(text, at + 5)
	if name == at + 5 {
		return at, false
	}
	first, second := class_name_ends(text, name)
	for candidate in ([2]int{first, second}) {
		if candidate < 0 {
			continue
		}
		path := namespace_end(text, candidate)
		sign := skip_spaces(text, path)
		if sign == path || sign >= len(text) || text[sign] != '<' {
			continue
		}
		parent := skip_spaces(text, sign + 1)
		if parent == sign + 1 {
			continue
		}
		end = class_path_end(text, parent)
		if end < 0 {
			continue
		}
		m.groups[1] = {at, name}
		m.groups[2] = {name, path}
		m.groups[3] = {path, parent}
		m.groups[4] = {parent, end}
		return end, true
	}
	return at, false
}

// The list `[/\b(class|module)\s+/, CLASS_NAME_WITH_NAMESPACE_RE]`
@(private = "file")
class_or_module :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !word_boundary(text, at) {
		return at, false
	}
	word := has_at(text, at, "class") ? 5 : has_at(text, at, "module") ? 6 : 0
	if word == 0 {
		return at, false
	}
	name := skip_spaces(text, at + word)
	if name == at + word {
		return at, false
	}
	end = class_path_end(text, name)
	if end < 0 {
		return at, false
	}
	m.groups[1] = {at, name}
	m.groups[2] = {name, end}
	return end, true
}

// The list `[/(include|extend)\s+/, CLASS_NAME_WITH_NAMESPACE_RE]`
@(private = "file")
include_extend :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	word := has_at(text, at, "include") ? 7 : has_at(text, at, "extend") ? 6 : 0
	if word == 0 {
		return at, false
	}
	name := skip_spaces(text, at + word)
	if name == at + word {
		return at, false
	}
	end = class_path_end(text, name)
	if end < 0 {
		return at, false
	}
	m.groups[1] = {at, name}
	m.groups[2] = {name, end}
	return end, true
}

// The list `[CLASS_NAME_WITH_NAMESPACE_RE, /\.new[. (]/]`
@(private = "file")
object_creation :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	// A path of names with "::" between has a name of a class at each of
	// its names, and the expression is tried at each of them and reads to
	// the end of the path. With no ".new" after the path there is none
	// for a later name of it either (its path ends at the same place, or
	// in a name, where no dot is), and that answer is kept for the path.
	owner := rawptr(object_creation)
	if _, _, known := memo_get(m, owner, text, at); known {
		return at, false
	}
	first, second := class_name_ends(text, at)
	far := at
	for candidate in ([2]int{first, second}) {
		if candidate < 0 {
			continue
		}
		path := namespace_end(text, candidate)
		far = max(far, path)
		if !has_at(text, path, ".new") || path + 4 >= len(text) {
			continue
		}
		switch text[path + 4] {
		case '.', ' ', '(':
			m.groups[1] = {at, path}
			m.groups[2] = {path, path + 5}
			return path + 5, true
		}
	}
	if far > at {
		memo_set(m, owner, text, at, far, at, false)
	}
	return at, false
}

// `\b[A-Z][A-Z_0-9]+\b`
@(private = "file")
upper_case_constant :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_upper(text[at]) || !word_boundary(text, at) {
		return at, false
	}
	end = at + 1
	for end < len(text) && (is_upper(text[end]) || is_digit(text[end]) || text[end] == '_') {
		end += 1
	}
	if end == at + 1 || (end < len(text) && is_word(text[end])) {
		return at, false
	}
	return end, true
}

// The list `[/def/, /\s+/, RUBY_METHOD_RE]`
@(private = "file")
method_definition :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "def") {
		return at, false
	}
	name := skip_spaces(text, at + 3)
	if name == at + 3 {
		return at, false
	}
	end = method_end(text, name)
	if end < 0 {
		return at, false
	}
	m.groups[1] = {at, at + 3}
	m.groups[2] = {at + 3, name}
	m.groups[3] = {name, end}
	return end, true
}

// `(?=\))`
@(private = "file")
before_paren :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return at, at < len(text) && text[at] == ')'
}

// `[a-zA-Z_]\w*(!|\?)?:`: a name and a colon. The answer is the same at
// each letter of a name, and it is kept for the name.
@(private = "file")
symbol_before_colon :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !(is_letter(text[at]) || text[at] == '_') {
		return at, false
	}
	owner := rawptr(symbol_before_colon)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	name := word_end(text, at + 1)
	end = name
	if end < len(text) && (text[end] == '!' || text[end] == '?') {
		end += 1
	}
	ok = end < len(text) && text[end] == ':'
	end += 1
	memo_set(m, owner, text, at, name, end, ok)
	return ok ? end : at, ok
}

// `:(?!\s)`
@(private = "file")
symbol_colon :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != ':' || space_length(text, at + 1) > 0 {
		return at, false
	}
	return at + 1, true
}

// `(\$\W)|((\$|@@?)(\w+))(?=[^@$?])(?![A-Za-z])(?![@$?'])`
// negative-look forward attempts to prevent false matches like:
// @ident@ or $ident$ that might indicate this is not ruby at all. When
// the name has one of those after it, the expression gives letters of
// the name back until a digit or "_" comes next.
@(private = "file")
variable :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) {
		return at, false
	}
	name := at + 1
	if text[at] == '$' {
		if !is_word(text[name]) {
			return name + char_length(text, name), true
		}
	} else if text[at] == '@' {
		if text[name] == '@' {
			name += 1
		}
	} else {
		return at, false
	}
	end = word_end(text, name)
	if end == name {
		return at, false
	}
	if end < len(text) {
		switch text[end] {
		case '@', '$', '?', '\'':
		case:
			return end, true
		}
	}
	for end -= 1; end > name; end -= 1 {
		if is_digit(text[end]) || text[end] == '_' {
			return end, true
		}
	}
	m.work += (end - at) / 8
	return at, false
}

// `\|(?!=)`
@(private = "file")
bar_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '|' || (at + 1 < len(text) && text[at + 1] == '=') {
		return at, false
	}
	return at + 1, true
}

// `(` `RE_STARTERS_RE` `|unless)\s*`: what can be before a regular
// expression.
@(private = "file")
regexp_container :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	n := re_starter_length(text, at)
	if n == 0 {
		if !has_at(text, at, "unless") {
			return at, false
		}
		n = 6
	}
	return skip_spaces(text, at + n), true
}

// The closing sign of a regular expression (the word of the pattern)
// and `[a-z]*`
@(private = "file")
regexp_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, m.pattern.words[0]) {
		return at, false
	}
	end = at + 1
	for end < len(text) && text[end] >= 'a' && text[end] <= 'z' {
		end += 1
	}
	return end, true
}

// `%[qQwWx]?` and the opening sign of a string (the word of the pattern)
@(private = "file")
percent_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '%' {
		return at, false
	}
	open := m.pattern.words[0]
	if at + 1 < len(text) {
		switch text[at + 1] {
		case 'q', 'Q', 'w', 'W', 'x':
			if has_at(text, at + 2, open) {
				return at + 3, true
			}
		}
	}
	if has_at(text, at + 1, open) {
		return at + 2, true
	}
	return at, false
}

// `\B\?`: the start of a character literal. \B in the beginning
// suppresses recognition of ?-sequences where ? is the last character of
// a preceding identifier, as in: `func?4`
@(private = "file")
question_at :: #force_inline proc "contextless" (text: string, at: int) -> bool {
	return at < len(text) && text[at] == '?' && (at == 0 || !is_word(text[at - 1]))
}

// `\B\?(\\\d{1,3})`
@(private = "file")
char_octal :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !question_at(text, at) || !has_at(text, at + 1, "\\") {
		return at, false
	}
	end = at + 2
	for end < len(text) && end < at + 5 && is_digit(text[end]) {
		end += 1
	}
	return end, end > at + 2
}

// `\B\?(\\x[A-Fa-f0-9]{1,2})`
@(private = "file")
char_hex :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !question_at(text, at) || !has_at(text, at + 1, "\\x") {
		return at, false
	}
	end = at + 3
	for end < len(text) && end < at + 5 && is_hex(text[end]) {
		end += 1
	}
	return end, end > at + 3
}

// `\B\?(\\u\{?[A-Fa-f0-9]{1,6}\}?)`
@(private = "file")
char_unicode :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !question_at(text, at) || !has_at(text, at + 1, "\\u") {
		return at, false
	}
	digits := at + 3
	if digits < len(text) && text[digits] == '{' {
		digits += 1
	}
	end = digits
	for end < len(text) && end < digits + 6 && is_hex(text[end]) {
		end += 1
	}
	if end == digits {
		return at, false
	}
	if end < len(text) && text[end] == '}' {
		end += 1
	}
	return end, true
}

// `\B\?(\\M-\\C-|\\M-\\c|\\c\\M-|\\M-|\\C-\\M-)[\x20-\x7e]`
@(private = "file")
char_meta :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !question_at(text, at) {
		return at, false
	}
	for choice in ([?]string{`\M-\C-`, `\M-\c`, `\c\M-`, `\M-`, `\C-\M-`}) {
		if has_at(text, at + 1, choice) && is_printable(text, at + 1 + len(choice)) {
			return at + 2 + len(choice), true
		}
	}
	return at, false
}

// `\B\?\\(c|C-)[\x20-\x7e]`
@(private = "file")
char_control :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !question_at(text, at) {
		return at, false
	}
	for choice in ([?]string{`\c`, `\C-`}) {
		if has_at(text, at + 1, choice) && is_printable(text, at + 1 + len(choice)) {
			return at + 2 + len(choice), true
		}
	}
	return at, false
}

// `\B\?\\?\S`: with the backslash when a character that is not white
// space comes after it, and else the backslash is that character.
@(private = "file")
char_plain :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !question_at(text, at) || at + 1 >= len(text) {
		return at, false
	}
	if text[at + 1] == '\\' {
		if at + 2 < len(text) && space_length(text, at + 2) == 0 {
			return at + 2 + char_length(text, at + 2), true
		}
		return at + 2, true
	}
	if space_length(text, at + 1) > 0 {
		return at, false
	}
	return at + 1 + char_length(text, at + 1), true
}

// `(\w+)(?=\W)[^\n]*\n(?:[^\n]*\n)*?\s*\1\b` from a place: a word, and
// a later line that starts with the word. this guard makes sure that we
// have an entire heredoc and not a false positive (auto-detect, etc.)
@(private = "file")
heredoc_ahead :: proc(text: string, at: int, m: ^Match) -> bool {
	i := word_end(text, at)
	if i == at || i >= len(text) {
		return false
	}
	word := text[at:i]
	// The work of the look is counted low, as it only compares bytes; it
	// is counted for a look that finds the word too, as each start of a
	// document can read to the same far word.
	defer m.work += (i - at) / 2
	for {
		for i < len(text) && text[i] != '\n' {
			i += 1
		}
		if i >= len(text) {
			return false
		}
		// The white space can go over empty lines: each of them has the
		// same answer.
		i = skip_spaces(text, i + 1)
		if has_at(text, i, word) && !(i + len(word) < len(text) && is_word(text[i + len(word)])) {
			return true
		}
	}
}

// `<<[-~]?'?` and then, as a look ahead, `heredoc_ahead`
@(private = "file")
heredoc_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "<<") {
		return at, false
	}
	end = at + 2
	if end < len(text) && (text[end] == '-' || text[end] == '~') {
		end += 1
	}
	if end < len(text) && text[end] == '\'' {
		end += 1
	}
	if end >= len(text) || !is_word(text[end]) || !heredoc_ahead(text, end, m) {
		return at, false
	}
	return end, true
}

// `(\w+)`
@(private = "file")
word_group :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = word_end(text, at)
	m.groups[1] = {at, end}
	return end, end > at
}

// `[0-9](_?[0-9])*`, or with `based` the digits of a base (the letter
// "b", "o" or "x"; "d" for ten), from a place: where it ends; -1 for none.
@(private = "file")
digits_end :: proc "contextless" (text: string, at: int, base: u8 = 'd') -> int {
	kind := digits_of_letter(base)
	if at >= len(text) || !is_digit_of(text[at], kind) {
		return -1
	}
	return more_digits_end(text, at + 1, kind)
}

// `r?i?\b` from a place.
@(private = "file")
number_tail :: proc "contextless" (text: string, at: int) -> (end: int, ok: bool) {
	end = at
	if end < len(text) && text[end] == 'r' {
		end += 1
	}
	if end < len(text) && text[end] == 'i' {
		end += 1
	}
	return end, end >= len(text) || !is_word(text[end])
}

// `\b([1-9](_?[0-9])*|0)(\.([0-9](_?[0-9])*))?([eE][+-]?([0-9](_?[0-9])*)|r)?i?\b`
// decimal integer/float, optionally exponential or rational, optionally
// imaginary. When a word character comes after all of it, the number
// before the dot of a fraction is the match.
@(private = "file")
number_decimal :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_digit(text[at]) || !word_boundary(text, at) {
		return at, false
	}
	whole := text[at] == '0' ? at + 1 : digits_end(text, at)
	end = whole
	if end < len(text) && text[end] == '.' {
		if fraction := digits_end(text, end + 1); fraction >= 0 {
			end = fraction
		}
	}
	if end < len(text) && (text[end] == 'e' || text[end] == 'E') {
		exponent := end + 1
		if exponent < len(text) && (text[exponent] == '+' || text[exponent] == '-') {
			exponent += 1
		}
		if last := digits_end(text, exponent); last >= 0 {
			end = last
		} else if text[end] == 'r' {
			end += 1
		}
	} else if end < len(text) && text[end] == 'r' {
		end += 1
	}
	if end < len(text) && text[end] == 'i' {
		end += 1
	}
	if end >= len(text) || !is_word(text[end]) {
		return end, true
	}
	if whole < len(text) && text[whole] == '.' && end > whole {
		return whole, true
	}
	return at, false
}

// `\b0[dD][0-9](_?[0-9])*r?i?\b` and the same with `[bB]`, `[oO]` and
// `[xX]` and the digits of that base; the small letter of the base is
// the word of the pattern. explicit decimal/binary/octal/hexadecimal
// integer, optionally rational and/or imaginary
@(private = "file")
number_based :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	base := m.pattern.words[0][0]
	if at + 2 >= len(text) || text[at] != '0' || lower(text[at + 1]) != base || !word_boundary(text, at) {
		return at, false
	}
	digits := digits_end(text, at + 2, base)
	if digits < 0 {
		return at, false
	}
	end, ok = number_tail(text, digits)
	return ok ? end : at, ok
}

// `\b0(_?[0-7])+r?i?\b`: 0-prefixed implicit octal integer, optionally
// rational and/or imaginary
@(private = "file")
number_octal :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '0' || !word_boundary(text, at) {
		return at, false
	}
	end = at + 1
	for end < len(text) {
		if text[end] >= '0' && text[end] <= '7' {
			end += 1
		} else if text[end] == '_' && end + 1 < len(text) && text[end + 1] >= '0' && text[end + 1] <= '7' {
			end += 2
		} else {
			break
		}
	}
	if end == at + 1 {
		return at, false
	}
	end, ok = number_tail(text, end)
	return ok ? end : at, ok
}

// A word (the word of the pattern) at the start of a line: `^=begin`,
// `^=end` and `^__END__`.
@(private = "file")
line_starts_with :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	word := m.pattern.words[0]
	if !has_at(text, at, word) || !at_line_start(text, at) {
		return at, false
	}
	return at + len(word), true
}

// `^\s*=>`: the result of a line in a session. The white space can go
// over lines; the answer is the same at each start of a line in it, and
// it is kept for the white space.
@(private = "file")
irb_result :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !at_line_start(text, at) {
		return at, false
	}
	if has_at(text, at, "=>") {
		return at + 2, true
	}
	owner := rawptr(irb_result)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	spaces := skip_spaces(text, at)
	if spaces == at {
		return at, false
	}
	ok = has_at(text, spaces, "=>")
	end = spaces + 2
	memo_set(m, owner, text, at, spaces, end, ok)
	return ok ? end : at, ok
}

// `[^\d][^>]+>(?=[ ])` from a place: where it ends; -1 for none.
@(private = "file")
rvm_prompt_tail :: proc(text: string, at: int, m: ^Match) -> int {
	if at >= len(text) || is_digit(text[at]) {
		return -1
	}
	start := at + char_length(text, at)
	sign := start
	for sign < len(text) && text[sign] != '>' {
		sign += 1
	}
	if sign > start && sign + 1 < len(text) && text[sign + 1] == ' ' {
		return sign + 1
	}
	m.work += sign - at
	return -1
}

// `^(` `SIMPLE_PROMPT` `|` `DEFAULT_PROMPT` `|` `RVM_PROMPT` `)(?=[ ])`,
// the prompt of a session:
//   `[>?]>`                                        >> and ?>
//   `[\w#]+\(\w+\):\d+:\d+[>*]`                    irb(main):001:0>
//   `(\w+-)?\d+\.\d+\.\d+(p\d+)?[^\d][^>]+>`
@(private = "file")
irb_prompt :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !at_line_start(text, at) {
		return at, false
	}
	digits :: proc "contextless" (text: string, at: int) -> int {
		end := at
		for end < len(text) && is_digit(text[end]) {
			end += 1
		}
		return end
	}
	if text[at] == '>' || text[at] == '?' {
		if has_at(text, at + 1, "> ") {
			return at + 2, true
		}
		return at, false
	}
	// `DEFAULT_PROMPT`
	end = at
	for end < len(text) && (is_word(text[end]) || text[end] == '#') {
		end += 1
	}
	if end > at && end < len(text) && text[end] == '(' {
		name := word_end(text, end + 1)
		if name > end + 1 && has_at(text, name, "):") {
			line := digits(text, name + 2)
			if line > name + 2 && line < len(text) && text[line] == ':' {
				depth := digits(text, line + 1)
				if depth > line + 1 && depth + 1 < len(text) && (text[depth] == '>' || text[depth] == '*') && text[depth + 1] == ' ' {
					return depth + 1, true
				}
			}
		}
	}
	// `RVM_PROMPT`: with the name and the dash before the version when
	// they are there (without them the version does not start here).
	version := word_end(text, at)
	if version > at && version < len(text) && text[version] == '-' {
		version += 1
	} else {
		version = at
	}
	for part in 0 ..< 3 {
		after := digits(text, version)
		if after == version {
			return at, false
		}
		version = after
		if part < 2 {
			if version >= len(text) || text[version] != '.' {
				return at, false
			}
			version += 1
		}
	}
	// `(p\d+)?`: with the patch, and then without it.
	if version < len(text) && text[version] == 'p' {
		if patch := digits(text, version + 1); patch > version + 1 {
			if end = rvm_prompt_tail(text, patch, m); end >= 0 {
				return end, true
			}
		}
	}
	if end = rvm_prompt_tail(text, version, m); end >= 0 {
		return end, true
	}
	return at, false
}

ruby :: proc(shared: ^Common) -> ^Mode {
	RUBY_KEYWORDS := keywords(
		{scope = {.Variable, .Constant_}, words = CONSTANTS[:]},
		{scope = {.Variable, .Language_}, words = LANGUAGE_VARIABLES[:]},
		{scope = {.Keyword}, words = KEYWORDS[:]},
		{scope = {.Built_In}, words = BUILT_INS[:]},
		{scope = {.Literal}, words = LITERALS[:]},
	)
	YARDOCTAG := mode({scope = {.Doctag}, begin = {match = at_letters, first = set("@")}})
	IRB_OBJECT := mode({begin = lit("#<"), end = lit(">")})
	HASH_COMMENT := COMMENT(lit("#"), LINE_END, YARDOCTAG)
	BLOCK_COMMENT := COMMENT(
		{match = line_starts_with, first = set("="), words = one("=begin")},
		{match = line_starts_with, first = set("="), words = one("=end")},
		YARDOCTAG,
	)
	END_COMMENT := COMMENT({match = line_starts_with, first = set("_"), words = one("__END__")}, MATCH_NOTHING)
	SUBST := mode({scope = {.Subst}, begin = lit("#{"), end = lit("}"), keywords = RUBY_KEYWORDS})
	percent :: proc(open, close: string) -> Mode {
		return {begin = {match = percent_begin, first = set("%"), words = one(open)}, end = lit(close)}
	}
	question := set("?")
	STRING := mode(
		{
			scope = {.String},
			contains = list(shared.BACKSLASH_ESCAPE, SUBST),
			variants = variants(
				{begin = lit("'"), end = lit("'")},
				{begin = lit(`"`), end = lit(`"`)},
				{begin = lit("`"), end = lit("`")},
				percent("(", ")"),
				percent("[", "]"),
				percent("{", "}"),
				percent("<", ">"),
				percent("/", "/"),
				percent("%", "%"),
				percent("-", "-"),
				percent("|", "|"),
				{begin = {match = char_octal, first = question, groups = 1}},
				{begin = {match = char_hex, first = question, groups = 1}},
				{begin = {match = char_unicode, first = question, groups = 1}},
				{begin = {match = char_meta, first = question, groups = 1}},
				{begin = {match = char_control, first = question, groups = 1}},
				{begin = {match = char_plain, first = question}},
				// heredocs
				{
					begin = {match = heredoc_begin, first = set("<")},
					contains = list(
						END_SAME_AS_BEGIN(
							mode(
								{
									begin = {match = word_group, first = set("\\w"), groups = 1},
									end = {match = word_group, first = set("\\w"), groups = 1},
									contains = list(shared.BACKSLASH_ESCAPE, SUBST),
								},
							),
						),
					),
				},
			),
		},
	)

	// Ruby syntax is underdocumented, but this grammar seems to be accurate
	// as of version 2.7.2
	digit := set("\\d")
	NUMBER := mode(
		{
			scope = {.Number},
			variants = variants(
				{begin = {match = number_decimal, before = .Word, first = digit, groups = 8}},
				{begin = {match = number_based, first = set("0"), words = one("d"), groups = 1}},
				{begin = {match = number_based, first = set("0"), words = one("b"), groups = 1}},
				{begin = {match = number_based, first = set("0"), words = one("o"), groups = 1}},
				{begin = {match = number_based, first = set("0"), words = one("x"), groups = 1}},
				{begin = {match = number_octal, before = .Word, first = set("0"), groups = 1}},
			),
		},
	)

	PARAMS := mode(
		{
			variants = variants(
				{begin = lit("()")},
				{
					scope = {.Params},
					begin = lit("("),
					end = {match = before_paren, first = set(")")},
					flags = {.Exclude_Begin, .Ends_Parent},
					keywords = RUBY_KEYWORDS,
				},
			),
		},
	)

	capital := set("A-Z")
	INCLUDE_EXTEND := mode(
		{begin = {match = include_extend, first = set("ie"), groups = 2}, begin_scopes = scopes({}, {.Title, .Class_}), keywords = RUBY_KEYWORDS},
	)
	CLASS_DEFINITION := mode(
		{
			variants = variants(
				{
					begin = {match = class_inherits, first = set("c"), groups = 4},
					begin_scopes = scopes({}, {.Title, .Class_}, {}, {.Title, .Class_, .Inherited__}),
				},
				{begin = {match = class_or_module, before = .Word, first = set("cm"), groups = 2}, begin_scopes = scopes({}, {.Title, .Class_})},
			),
			keywords = RUBY_KEYWORDS,
		},
	)
	UPPER_CASE_CONSTANT := mode({scope = {.Variable, .Constant_}, begin = {match = upper_case_constant, before = .Word, first = capital}})
	METHOD_DEFINITION := mode(
		{
			begin = {match = method_definition, first = set("d"), groups = 3},
			begin_scopes = scopes({.Keyword}, {}, {.Title, .Function_}),
			contains = list(PARAMS),
		},
	)
	OBJECT_CREATION := mode({begin = {match = object_creation, first = capital, groups = 2}, begin_scopes = scopes({.Title, .Class_}, {})})
	// CamelCase
	CLASS_REFERENCE := mode({scope = {.Title, .Class_}, begin = {match = class_reference, first = capital}})

	method_first := set("a-zA-Z_\\-+~<>=*/%^&`|[")
	RUBY_DEFAULT_CONTAINS := list(
		STRING,
		CLASS_DEFINITION,
		INCLUDE_EXTEND,
		OBJECT_CREATION,
		UPPER_CASE_CONSTANT,
		CLASS_REFERENCE,
		METHOD_DEFINITION,
		// swallow the scope resolution operator so `::` is not read as a symbol
		mode({begin = lit("::")}),
		mode({scope = {.Symbol}, begin = {match = symbol_before_colon, first = set("a-zA-Z_"), groups = 1}}),
		mode(
			{
				scope = {.Symbol},
				begin = {match = symbol_colon, first = set(":")},
				contains = list(STRING, mode({begin = {match = method_begin, first = method_first, groups = 1}})),
			},
		),
		NUMBER,
		mode({scope = {.Variable}, begin = {match = variable, first = set("$@"), groups = 4}}),
		mode(
			{
				scope = {.Params},
				begin = {match = bar_begin, first = set("|")},
				end = lit("|"),
				flags = {.Exclude_Begin, .Exclude_End},
				keywords = RUBY_KEYWORDS,
			},
		),
		// regexp container
		mode(
			{
				begin = {match = regexp_container, first = set("!%&*+,\\-/:;<=>?[{(^|~u"), groups = 1},
				keywords = keywords({scope = {.Keyword}, words = words("unless")}),
				contains = list(
					mode(
						{
							scope = {.Regexp},
							contains = list(shared.BACKSLASH_ESCAPE, SUBST),
							illegal = lit("\n"),
							variants = variants(
								{begin = lit("/"), end = {match = regexp_end, first = set("/"), words = one("/")}},
								{begin = lit("%r{"), end = {match = regexp_end, first = set("}"), words = one("}")}},
								{begin = lit("%r("), end = {match = regexp_end, first = set(")"), words = one(")")}},
								{begin = lit("%r!"), end = {match = regexp_end, first = set("!"), words = one("!")}},
								{begin = lit("%r["), end = {match = regexp_end, first = set("]"), words = one("]")}},
							),
						},
					),
					IRB_OBJECT,
					HASH_COMMENT,
					BLOCK_COMMENT,
					END_COMMENT,
				),
			},
		),
		IRB_OBJECT,
		HASH_COMMENT,
		BLOCK_COMMENT,
		END_COMMENT,
	)

	SUBST.contains = RUBY_DEFAULT_CONTAINS
	PARAMS.contains = RUBY_DEFAULT_CONTAINS

	IRB_DEFAULT := list(
		mode({begin = {match = irb_result, before = .Line, first = set("\\s=")}, starts = mode({end = LINE_END, contains = RUBY_DEFAULT_CONTAINS})}),
		mode(
			{
				scope = {.Meta, .Prompt_},
				begin = {match = irb_prompt, before = .Line, first = set("\\w#>?"), groups = 3},
				starts = mode({end = LINE_END, keywords = RUBY_KEYWORDS, contains = RUBY_DEFAULT_CONTAINS}),
			},
		),
	)

	return mode(
		{
			keywords = RUBY_KEYWORDS,
			illegal = lit("/*"),
			contains = concat(
				list(SHEBANG(words("ruby"))),
				IRB_DEFAULT,
				list(IRB_OBJECT, HASH_COMMENT, BLOCK_COMMENT, END_COMMENT),
				RUBY_DEFAULT_CONTAINS,
			),
		},
	)
}
