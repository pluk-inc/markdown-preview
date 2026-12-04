// The grammar of Swift: a port of `src/languages/swift.js` of the
// upstream. The words and the classes of characters are in
// `kws_swift.odin`.
package syntax

// `(\.)((?:\bProtocol\b|\bType\b|\binit\b|\bself\b))`, from the list
// `[/\./, either(...dotKeywords, ...optionalDotKeywords)]`: a keyword
// after a dot. Piece 1 is the dot, piece 2 the keyword.
@(private = "file")
dot_keyword :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '.' {
		return at, false
	}
	word := at + 1
	if !word_boundary(text, word) {
		return at, false
	}
	for keyword in SWIFT_DOT_KEYWORDS {
		if has_at(text, word, keyword) && word_boundary(text, word + len(keyword)) {
			m.groups[1] = {at, word}
			m.groups[2] = {word, word + len(keyword)}
			return word + len(keyword), true
		}
	}
	return at, false
}

// `\.(?:` the words of the pattern `)`: a dot and the first of the words
// that the text has after it. It takes `.keyword` and `.built_in` so
// that the names of properties and methods are not marked as keywords.
// The words have no boundary after them, as in the upstream.
@(private = "file")
dot_words :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '.' {
		return at, false
	}
	for word in m.pattern.words {
		if has_at(text, at + 1, word) {
			return at + 1 + len(word), true
		}
	}
	return at, false
}

// `(?:\bas\?\B|\bas!\B|\bfileprivate\(set\)\B|` ... `|\bAny\b|\bSelf\b|\binit\b|\bself\b)`:
// the keywords that are no word, the types that are keywords, and the
// keywords that can have a dot before them (`SWIFT_REGEX_KEYWORDS`).
@(private = "file")
keyword_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !word_boundary(text, at) {
		return at, false
	}
	for keyword in SWIFT_REGEX_KEYWORDS {
		if has_at(text, at, keyword.text) && word_boundary(text, at + len(keyword.text)) == keyword.boundary_after {
			return at + len(keyword.text), true
		}
	}
	return at, false
}

// `\b(?:` the words of the pattern `)(?=\()`: the name of a global
// function of the standard library, before a call. When the text after
// a word is no parenthesis, the next word is tried ("assert",
// "assertionFailure").
@(private = "file")
built_in :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !word_boundary(text, at) {
		return at, false
	}
	for word in m.pattern.words {
		end = at + len(word)
		if has_at(text, at, word) && end < len(text) && text[end] == '(' {
			return end, true
		}
	}
	return at, false
}

// `->`
// `Swift.operator`: an operator.
@(private = "file")
operator_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return swift_operator(text, at)
}

// `\.(\.|` an operator character `)+`: only an operator that starts
// with a dot can have dots in it (`...`, `..<`, `.*`).
@(private = "file")
dot_operator :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '.' {
		return at, false
	}
	end = at + 1
	for end < len(text) {
		if text[end] == '.' {
			end += 1
			continue
		}
		n := swift_operator_character(text, end)
		if n == 0 {
			break
		}
		end += n
	}
	return end, end > at + 1
}

// `([0-9]_*)+` and the same for the other kinds of digits: digits with
// underscores after them, from a place; the place itself for none. The
// expression can stop sooner, but each pattern of a number has after
// this a dot, a letter of an exponent, or a word boundary, and none of
// those is before a digit or an underscore; so the longest is the only
// one that goes on.
@(private = "file")
digits :: proc(text: string, at: int, kind: Digits) -> int {
	if at >= len(text) || !is_digit_of(text[at], kind) {
		return at
	}
	return digits_and_marks_end(text, at + 1, kind)
}

// A number from its whole part on: the part `whole` to `at` is read.
// `(\.(` digits `))?([eE][+-]?(` decimal digits `))?\b` with the letters
// `exponent`. The parts in `?` are tried with the part first and then
// with no part, as the expression does.
@(private = "file")
number_rest :: proc(text: string, at: int, kind: Digits, exponent: string) -> (end: int, ok: bool) {
	if at < len(text) && text[at] == '.' {
		if fraction := digits(text, at + 1, kind); fraction > at + 1 {
			if end, ok = number_exponent(text, fraction, exponent); ok {
				return
			}
		}
	}
	return number_exponent(text, at, exponent)
}

@(private = "file")
number_exponent :: proc(text: string, at: int, exponent: string) -> (end: int, ok: bool) {
	if at < len(text) && (text[at] == exponent[0] || text[at] == exponent[1]) {
		power := at + 1
		if power < len(text) && (text[power] == '+' || text[power] == '-') {
			power += 1
		}
		if end = digits(text, power, .Decimal); end > power && word_boundary(text, end) {
			return end, true
		}
	}
	return at, word_boundary(text, at)
}

// `\b(([0-9]_*)+)(\.(([0-9]_*)+))?([eE][+-]?(([0-9]_*)+))?\b`
// A decimal number, with a fraction and an exponent or with none.
@(private = "file")
decimal_number :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !word_boundary(text, at) {
		return at, false
	}
	whole := digits(text, at, .Decimal)
	if whole == at {
		return at, false
	}
	if end, ok = number_rest(text, whole, .Decimal, "eE"); ok {
		return
	}
	return at, false
}

// `\b0x(([0-9a-fA-F]_*)+)(\.(([0-9a-fA-F]_*)+))?([pP][+-]?(([0-9]_*)+))?\b`
@(private = "file")
hexadecimal_number :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "0x") || !word_boundary(text, at) {
		return at, false
	}
	whole := digits(text, at + 2, .Hex)
	if whole == at + 2 {
		return at, false
	}
	if end, ok = number_rest(text, whole, .Hex, "pP"); ok {
		return
	}
	return at, false
}

// `\b0o([0-7]_*)+\b`
@(private = "file")
octal_number :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "0o") || !word_boundary(text, at) {
		return at, false
	}
	end = digits(text, at + 2, .Octal)
	return end, end > at + 2 && word_boundary(text, end)
}

// `\b0b([01]_*)+\b`
@(private = "file")
binary_number :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "0b") || !word_boundary(text, at) {
		return at, false
	}
	end = digits(text, at + 2, .Binary)
	return end, end > at + 2 && word_boundary(text, end)
}

// `\\` the delimiter `[0\\tnr"']`: an escaped character of a string.
// The delimiter is the number signs of a raw string (the word of the
// pattern).
@(private = "file")
escaped_character :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	raw := m.pattern.words[0]
	end = at + 1 + len(raw)
	if at >= len(text) || text[at] != '\\' || !has_at(text, at + 1, raw) || end >= len(text) {
		return at, false
	}
	switch text[end] {
	case '0', '\\', 't', 'n', 'r', '"', '\'':
		return end + 1, true
	}
	return at, false
}

// `\\` the delimiter `u\{[0-9a-fA-F]{1,8}\}`
@(private = "file")
escaped_unicode :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	raw := m.pattern.words[0]
	if at >= len(text) || text[at] != '\\' || !has_at(text, at + 1, raw) || !has_at(text, at + 1 + len(raw), "u{") {
		return at, false
	}
	first := at + 1 + len(raw) + 2
	end = first
	for end < len(text) && end < first + 8 && is_hex(text[end]) {
		end += 1
	}
	if end == first || end >= len(text) || text[end] != '}' {
		return at, false
	}
	return end + 1, true
}

// `\\` the delimiter `[\t ]*(?:[\r\n]|\r\n)`: a backslash at the end of
// a line of a string of many lines.
@(private = "file")
escaped_newline :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	raw := m.pattern.words[0]
	if at >= len(text) || text[at] != '\\' || !has_at(text, at + 1, raw) {
		return at, false
	}
	end = at + 1 + len(raw)
	for end < len(text) && (text[end] == '\t' || text[end] == ' ') {
		end += 1
	}
	if end >= len(text) || (text[end] != '\r' && text[end] != '\n') {
		return at, false
	}
	return end + 1, true
}

// `\/[^\s](?=[^/\n]*\/)`: the start of a regular expression with no
// number sign: a slash, a character that is no white space, and a slash
// later on the line.
@(private = "file")
bare_regexp_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '/' || space_length(text, at + 1) > 0 {
		return at, false
	}
	end = at + 1 + char_length(text, at + 1)
	for i := end; i < len(text); i += 1 {
		switch text[i] {
		case '/':
			return end, true
		case '\n':
			m.work += i - at
			return at, false
		}
	}
	m.work += len(text) - at
	return at, false
}

// `#(?!.*` the end of the regular expression `)`: a comment in a
// regular expression with number signs, when the rest of the line does
// not end the expression (the word of the pattern, `/#`).
@(private = "file")
regexp_comment_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '#' {
		return at, false
	}
	closing := m.pattern.words[0]
	// Each number sign before the end of the expression has the same
	// answer, so the end that was found is kept for them: a line of
	// number signs is read one time. The owner is the word, which each
	// kind of expression has its own of.
	owner := rawptr(raw_data(closing))
	if _, _, known := memo_get(m, owner, text, at); known {
		return at, false
	}
	i := at + 1
	for !has_at(text, i, closing) {
		n := dot_length(text, i)
		if n == 0 {
			m.work += i - at
			return at + 1, true
		}
		i += n
	}
	memo_set(m, owner, text, at, i, at, false)
	m.work += i - at
	return at, false
}

// `` ` `` an identifier `` ` ``
@(private = "file")
quoted_identifier :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '`' {
		return at, false
	}
	end, ok = swift_identifier(text, at + 1)
	if !ok || end >= len(text) || text[end] != '`' {
		return at, false
	}
	return end + 1, true
}

// `\$\d+`: a parameter of a closure that has no name.
@(private = "file")
implicit_parameter :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '$' {
		return at, false
	}
	end = at + 1
	for end < len(text) && is_digit(text[end]) {
		end += 1
	}
	return end, end > at + 1
}

// `\$` identifier characters `+`: the projection of a property wrapper.
@(private = "file")
property_wrapper_projection :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '$' {
		return at, false
	}
	end = swift_identifier_characters(text, at + 1)
	return end, end > at + 1
}

// `(@|#(un)?)available`
@(private = "file")
available_attribute :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	for word in ([?]string{"@available", "#available", "#unavailable"}) {
		if has_at(text, at, word) {
			return at + len(word), true
		}
	}
	return at, false
}

// `@(?:` the attributes that are keywords `)(?=(?:\(|\s+))`. When the
// text after an attribute is no parenthesis and no white space, the next
// attribute is tried ("objc", "objcMembers").
@(private = "file")
keyword_attribute :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	name := at + 1
	for attribute in SWIFT_KEYWORD_ATTRIBUTES {
		if !has_at(text, name, attribute) {
			continue
		}
		end = name + len(attribute)
		switch attribute {
		case "convention(":
			// `convention\((?:swift|block|c)\)`
			found := false
			for convention in ([?]string{"swift", "block", "c"}) {
				if has_at(text, end, convention) && end + len(convention) < len(text) && text[end + len(convention)] == ')' {
					end += len(convention) + 1
					found = true
					break
				}
			}
			if !found {
				continue
			}
		case "objc(":
			// `objc\(` an identifier `\)`
			inside, named := swift_identifier(text, end)
			if !named || inside >= len(text) || text[inside] != ')' {
				continue
			}
			end = inside + 1
		}
		if end < len(text) && (text[end] == '(' || space_length(text, end) > 0) {
			return end, true
		}
	}
	return at, false
}

// `@` an identifier: an attribute that is no keyword.
@(private = "file")
user_defined_attribute :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	end, ok = swift_identifier(text, at + 1)
	return ok ? end : at, ok
}

// `(?=\b[A-Z])`: before a word that starts with a capital letter. The
// match has no length.
@(private = "file")
type_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return at, at < len(text) && text[at] >= 'A' && text[at] <= 'Z' && word_boundary(text, at)
}

// `(AV|CA|CF|CG|CI|CL|CM|CN|CT|MK|MP|MTK|MTL|NS|SCN|SK|UI|WK|XC)` and
// identifier characters `+`: a type of a common framework (the upstream
// has it for relevance).
@(private = "file")
framework_type :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	for prefix in SWIFT_FRAMEWORK_PREFIXES {
		if has_at(text, at, prefix) {
			if end = swift_identifier_characters(text, at + len(prefix)); end > at + len(prefix) {
				return end, true
			}
		}
	}
	return at, false
}

// `Swift.typeIdentifier`
@(private = "file")
type_identifier :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return swift_type_identifier(text, at)
}

// `[?!]+`: the marks of an optional type.
@(private = "file")
optional_marks :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = at
	for end < len(text) && (text[end] == '?' || text[end] == '!') {
		end += 1
	}
	return end, end > at
}

// `\s+&\s+(?=` a type identifier `)`: types that are joined. The answer
// is the same at each character of a run of white space (what is after
// the run), and it is kept for the run.
@(private = "file")
protocol_composition :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	owner := rawptr(protocol_composition)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	and := skip_spaces(text, at)
	if and == at {
		return at, false
	}
	ok = and < len(text) && text[and] == '&'
	if ok {
		end = skip_spaces(text, and + 1)
		ok = end > and + 1 && end < len(text) && text[end] >= 'A' && text[end] <= 'Z'
	}
	memo_set(m, owner, text, at, and, end, ok)
	return ok ? end : at, ok
}

// An identifier and `\s*:`: the name of an element of a tuple. It keeps
// the name from being marked as a keyword. The expression has no
// boundary before the name, so it is tried at each character of a name;
// at each that can start an identifier the answer is the same (what is
// after the name), and it is kept for the name.
@(private = "file")
tuple_element_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if swift_identifier_head(text, at) == 0 {
		return at, false
	}
	owner := rawptr(tuple_element_name)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	name, _ := swift_identifier(text, at)
	end = skip_spaces(text, name)
	ok = end < len(text) && text[end] == ':'
	end += 1
	memo_set(m, owner, text, at, name, end, ok)
	return ok ? end : at, ok
}

// `(?:(?=` identifier `\s*:)|(?=` identifier `\s+` identifier `\s*:))`:
// before the name of a parameter, or its two names. The match has no
// length. The answer is kept for the name, as for `tuple_element_name`.
@(private = "file")
function_parameter_name_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if swift_identifier_head(text, at) == 0 {
		return at, false
	}
	owner := rawptr(function_parameter_name_begin)
	if _, kept_ok, known := memo_get(m, owner, text, at); known {
		return at, kept_ok
	}
	name, _ := swift_identifier(text, at)
	after := skip_spaces(text, name)
	if after < len(text) && text[after] == ':' {
		ok = true
	} else if after > name {
		if second, second_named := swift_identifier(text, after); second_named {
			after = skip_spaces(text, second)
			ok = after < len(text) && text[after] == ':'
		}
	}
	memo_set(m, owner, text, at, name, at, ok)
	return at, ok
}

// `\b_\b`
@(private = "file")
underscore :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '_' || !word_boundary(text, at) || !word_boundary(text, at + 1) {
		return at, false
	}
	return at + 1, true
}

// `Swift.identifier`
@(private = "file")
identifier :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return swift_identifier(text, at)
}

// `((func|macro))(\s+)((?:` a quoted identifier `|` an identifier `|` an
// operator `))`, from a list of three pieces: the declaration of a
// function or of a macro, to its name. The upstream has no word boundary
// before the keyword.
@(private = "file")
function_or_macro :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	keyword := at
	switch {
	case has_at(text, at, "func"):
		keyword = at + 4
	case has_at(text, at, "macro"):
		keyword = at + 5
	case:
		return at, false
	}
	name := skip_spaces(text, keyword)
	if name == keyword {
		return at, false
	}
	if end, ok = quoted_identifier(text, name, m); !ok {
		if end, ok = swift_identifier(text, name); !ok {
			if end, ok = swift_operator(text, name); !ok {
				return at, false
			}
		}
	}
	m.groups[1] = {at, keyword}
	m.groups[2] = {keyword, name}
	m.groups[3] = {name, end}
	return end, true
}

// `(\b(?:subscript|init[?!]?))(\s*(?=[<(]))`, from a list of two pieces:
// the declaration of a subscript or of an initializer, to its parameters.
@(private = "file")
init_subscript :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !word_boundary(text, at) {
		return at, false
	}
	keyword := at
	marked := false
	switch {
	case has_at(text, at, "subscript"):
		keyword = at + 9
	case has_at(text, at, "init"):
		keyword = at + 4
		marked = keyword < len(text) && (text[keyword] == '?' || text[keyword] == '!')
	case:
		return at, false
	}
	// With the mark of `init?` first, then with no mark.
	for marks := marked ? 1 : 0; marks >= 0; marks -= 1 {
		end = skip_spaces(text, keyword + marks)
		if end < len(text) && (text[end] == '<' || text[end] == '(') {
			m.groups[1] = {at, keyword + marks}
			m.groups[2] = {keyword + marks, end}
			return end, true
		}
	}
	return at, false
}

// `(operator)(\s+)(` an operator `)`, from a list of three pieces: the
// declaration of an operator.
@(private = "file")
operator_declaration :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "operator") {
		return at, false
	}
	keyword := at + 8
	name := skip_spaces(text, keyword)
	if name == keyword {
		return at, false
	}
	if end, ok = swift_operator(text, name); !ok {
		return at, false
	}
	m.groups[1] = {at, keyword}
	m.groups[2] = {keyword, name}
	m.groups[3] = {name, end}
	return end, true
}

// `(precedencegroup)(\s+)(` a type identifier `)`, from a list of three
// pieces.
@(private = "file")
precedencegroup_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "precedencegroup") {
		return at, false
	}
	keyword := at + 15
	name := skip_spaces(text, keyword)
	if name == keyword {
		return at, false
	}
	if end, ok = swift_type_identifier(text, name); !ok {
		return at, false
	}
	m.groups[1] = {at, keyword}
	m.groups[2] = {keyword, name}
	m.groups[3] = {name, end}
	return end, true
}

// `class\b` and `\s+` and a word and `\b`: the start of the two
// patterns below. It gives the ends of the first three pieces.
@(private = "file")
class_and_word :: proc(text: string, at: int, word: string, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "class") || !word_boundary(text, at + 5) {
		return at, false
	}
	second := skip_spaces(text, at + 5)
	if second == at + 5 || !has_at(text, second, word) || !word_boundary(text, second + len(word)) {
		return at, false
	}
	m.groups[1] = {at, at + 5}
	m.groups[2] = {at + 5, second}
	m.groups[3] = {second, second + len(word)}
	return second + len(word), true
}

// `(class\b)(\s+)(func\b)(\s+)(\b[A-Za-z_][A-Za-z0-9_]*\b)`, from a list
// of five pieces: a method of a class, to its name.
@(private = "file")
class_func_declaration :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	keyword: int
	if keyword, ok = class_and_word(text, at, "func", m); !ok {
		return at, false
	}
	name := skip_spaces(text, keyword)
	if name == keyword || name >= len(text) || !(is_letter(text[name]) || text[name] == '_') {
		return at, false
	}
	// All the characters of the name: the boundary after it is there
	// only at the end of the word.
	end = word_end(text, name + 1)
	m.groups[4] = {keyword, name}
	m.groups[5] = {name, end}
	return end, true
}

// `(class\b)(\s+)(var\b)`, from a list of three pieces: a property of a
// class.
@(private = "file")
class_var_declaration :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return class_and_word(text, at, "var", m)
}

// `((struct|protocol|class|extension|enum|actor))(\s+)(` an identifier
// `)(\s*)`, from a list of four pieces: the declaration of a type, to
// its name and the white space after it. The upstream has no word
// boundary before the keyword.
@(private = "file")
type_declaration :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	for word in ([?]string{"struct", "protocol", "class", "extension", "enum", "actor"}) {
		if !has_at(text, at, word) {
			continue
		}
		keyword := at + len(word)
		name := skip_spaces(text, keyword)
		if name == keyword {
			continue
		}
		after, named := swift_identifier(text, name)
		if !named {
			continue
		}
		end = skip_spaces(text, after)
		m.groups[1] = {at, keyword}
		m.groups[2] = {keyword, name}
		m.groups[3] = {name, after}
		m.groups[4] = {after, end}
		return end, true
	}
	return at, false
}

// `(?:\b\w+|#\w+)`: what a keyword can be: a word, or a word with a
// number sign before it.
@(private = "file")
keyword_pattern :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	if text[at] == '#' {
		end, ok = word_run(text, at + 1, m)
		return ok ? end : at, ok
	}
	if !word_boundary(text, at) {
		return at, false
	}
	return word_run(text, at, m)
}

swift :: proc(shared: ^Common) -> ^Mode {
	WHITESPACE := mode({begin = {match = spaces, first = set("\\s")}})
	// https://docs.swift.org/swift-book/ReferenceManual/LexicalStructure.html#ID411
	BLOCK_COMMENT := COMMENT(lit("/*"), lit("*/"), SELF)
	COMMENTS := list(shared.C_LINE_COMMENT_MODE, BLOCK_COMMENT)

	// https://docs.swift.org/swift-book/ReferenceManual/LexicalStructure.html#ID413
	// https://docs.swift.org/swift-book/ReferenceManual/zzSummaryOfTheGrammar.html
	DOT_KEYWORD := mode({begin = {match = dot_keyword, first = set("."), groups = 2}, begin_scopes = scopes({}, {.Keyword})})
	// Consume .keyword to prevent highlighting properties and methods as keywords.
	KEYWORD_GUARD := mode({begin = {match = dot_words, first = set("."), words = SWIFT_KEYWORDS[:]}})
	KEYWORD := mode({variants = variants({scope = {.Keyword}, begin = {match = keyword_match, before = .Word, first = set("afioptuAISs")}})})
	// find all the regular keywords
	KEYWORDS := keywords(
		{scope = {.Keyword}, words = SWIFT_PLAIN_KEYWORDS[:]},
		{scope = {.Keyword}, words = SWIFT_NUMBER_SIGN_KEYWORDS[:]},
		{scope = {.Literal}, words = SWIFT_LITERALS[:]},
		pattern = {match = keyword_pattern, first = set("\\w#")},
	)
	KEYWORD_MODES := list(DOT_KEYWORD, KEYWORD_GUARD, KEYWORD)

	// https://github.com/apple/swift/tree/main/stdlib/public/core
	// Consume .built_in to prevent highlighting properties and methods.
	BUILT_IN_GUARD := mode({begin = {match = dot_words, first = set("."), words = SWIFT_BUILT_INS[:]}})
	BUILT_IN := mode({scope = {.Built_In}, begin = {match = built_in, before = .Word, first = first_of_words(SWIFT_BUILT_INS[:]), words = SWIFT_BUILT_INS[:]}})
	BUILT_INS := list(BUILT_IN_GUARD, BUILT_IN)

	// https://docs.swift.org/swift-book/ReferenceManual/LexicalStructure.html#ID418
	// Prevent -> from being highlighting as an operator.
	OPERATOR_GUARD := mode({begin = lit("->")})
	OPERATOR := mode(
		{
			scope = {.Operator},
			variants = variants(
				{begin = {match = operator_match, first = set(SWIFT_OPERATOR_FIRST)}},
				// dot-operator: only operators that start with a dot are allowed to use dots as
				// characters (..., ...<, .*, etc). So there rule here is: a dot followed by one or more
				// characters that may also include dots.
				{begin = {match = dot_operator, first = set(".")}},
			),
		},
	)
	OPERATORS := list(OPERATOR_GUARD, OPERATOR)

	// https://docs.swift.org/swift-book/ReferenceManual/LexicalStructure.html#grammar_numeric-literal
	NUMBER := mode(
		{
			scope = {.Number},
			variants = variants(
				// decimal floating-point-literal (subsumes decimal-literal)
				{begin = {match = decimal_number, before = .Word, first = set("\\d"), groups = 8}},
				// hexadecimal floating-point-literal (subsumes hexadecimal-literal)
				{begin = {match = hexadecimal_number, before = .Word, first = set("0"), groups = 8}},
				// octal-literal
				{begin = {match = octal_number, before = .Word, first = set("0"), groups = 1}},
				// binary-literal
				{begin = {match = binary_number, before = .Word, first = set("0"), groups = 1}},
			),
		},
	)

	// https://docs.swift.org/swift-book/ReferenceManual/LexicalStructure.html#grammar_string-literal
	ESCAPED_CHARACTER :: proc(raw_delimiter: string) -> ^Mode {
		return mode(
			{
				scope = {.Subst},
				variants = variants(
					{begin = {match = escaped_character, first = set("\\\\"), words = one(raw_delimiter)}},
					{begin = {match = escaped_unicode, first = set("\\\\"), words = one(raw_delimiter)}},
				),
			},
		)
	}
	ESCAPED_NEWLINE :: proc(raw_delimiter: string) -> ^Mode {
		return mode({scope = {.Subst}, begin = {match = escaped_newline, first = set("\\\\"), words = one(raw_delimiter)}})
	}
	// The upstream finds this mode in a string later by a label
	// ("interpol"); here each string gives it back.
	INTERPOLATION :: proc(raw_delimiter: string) -> ^Mode {
		return mode({scope = {.Subst}, begin = lit(join("\\", raw_delimiter, "(")), end = lit(")")})
	}
	MULTILINE_STRING :: proc(raw_delimiter: string, interpolation: ^^Mode) -> Mode {
		interpolation^ = INTERPOLATION(raw_delimiter)
		return {
			begin = lit(join(raw_delimiter, `"""`)),
			end = lit(join(`"""`, raw_delimiter)),
			contains = list(ESCAPED_CHARACTER(raw_delimiter), ESCAPED_NEWLINE(raw_delimiter), interpolation^),
		}
	}
	SINGLE_LINE_STRING :: proc(raw_delimiter: string, interpolation: ^^Mode) -> Mode {
		interpolation^ = INTERPOLATION(raw_delimiter)
		return {
			begin = lit(join(raw_delimiter, `"`)),
			end = lit(join(`"`, raw_delimiter)),
			contains = list(ESCAPED_CHARACTER(raw_delimiter), interpolation^),
		}
	}
	interpolations: [8]^Mode
	STRING := mode(
		{
			scope = {.String},
			variants = variants(
				MULTILINE_STRING("", &interpolations[0]),
				MULTILINE_STRING("#", &interpolations[1]),
				MULTILINE_STRING("##", &interpolations[2]),
				MULTILINE_STRING("###", &interpolations[3]),
				SINGLE_LINE_STRING("", &interpolations[4]),
				SINGLE_LINE_STRING("#", &interpolations[5]),
				SINGLE_LINE_STRING("##", &interpolations[6]),
				SINGLE_LINE_STRING("###", &interpolations[7]),
			),
		},
	)

	REGEXP_CONTENTS := list(shared.BACKSLASH_ESCAPE, mode({begin = lit("["), end = lit("]"), contains = list(shared.BACKSLASH_ESCAPE)}))

	BARE_REGEXP_LITERAL := Mode {
		begin    = {match = bare_regexp_begin, first = set("/")},
		end      = lit("/"),
		contains = REGEXP_CONTENTS,
	}

	EXTENDED_REGEXP_LITERAL :: proc(raw_delimiter: string, REGEXP_CONTENTS: []^Mode) -> Mode {
		begin := join(raw_delimiter, "/")
		end := join("/", raw_delimiter)
		return {
			begin = lit(begin),
			end = lit(end),
			contains = concat(
				REGEXP_CONTENTS,
				list(mode({scope = {.Comment}, begin = {match = regexp_comment_begin, first = set("#"), words = one(end)}, end = LINE_END})),
			),
		}
	}

	// https://docs.swift.org/swift-book/documentation/the-swift-programming-language/lexicalstructure/#Regular-Expression-Literals
	REGEXP := mode(
		{
			scope = {.Regexp},
			variants = variants(
				EXTENDED_REGEXP_LITERAL("###", REGEXP_CONTENTS),
				EXTENDED_REGEXP_LITERAL("##", REGEXP_CONTENTS),
				EXTENDED_REGEXP_LITERAL("#", REGEXP_CONTENTS),
				BARE_REGEXP_LITERAL,
			),
		},
	)

	// https://docs.swift.org/swift-book/ReferenceManual/LexicalStructure.html#ID412
	QUOTED_IDENTIFIER := mode({begin = {match = quoted_identifier, first = set("`")}})
	IMPLICIT_PARAMETER := mode({scope = {.Variable}, begin = {match = implicit_parameter, first = set("$")}})
	PROPERTY_WRAPPER_PROJECTION := mode({scope = {.Variable}, begin = {match = property_wrapper_projection, first = set("$")}})
	IDENTIFIERS := list(QUOTED_IDENTIFIER, IMPLICIT_PARAMETER, PROPERTY_WRAPPER_PROJECTION)

	// https://docs.swift.org/swift-book/ReferenceManual/Attributes.html
	AVAILABLE_ATTRIBUTE := mode(
		{
			begin = {match = available_attribute, first = set("@#"), groups = 2},
			scope = {.Keyword},
			starts = mode(
				{
					contains = list(
						mode(
							{
								begin = lit("("),
								end = lit(")"),
								keywords = keywords({scope = {.Keyword}, words = SWIFT_AVAILABILITY_KEYWORDS[:]}),
								contains = concat(OPERATORS, list(NUMBER, STRING)),
							},
						),
					),
				},
			),
		},
	)

	KEYWORD_ATTRIBUTE := mode({scope = {.Keyword}, begin = {match = keyword_attribute, first = set("@")}})

	USER_DEFINED_ATTRIBUTE := mode({scope = {.Meta}, begin = {match = user_defined_attribute, first = set("@")}})

	ATTRIBUTES := list(AVAILABLE_ATTRIBUTE, KEYWORD_ATTRIBUTE, USER_DEFINED_ATTRIBUTE)

	// https://docs.swift.org/swift-book/ReferenceManual/Types.html
	TYPE := mode(
		{
			begin = {match = type_begin, first = set("A-Z")},
			contains = list(
				// Common Apple frameworks, for relevance boost
				mode({scope = {.Type}, begin = {match = framework_type, first = first_of_words(SWIFT_FRAMEWORK_PREFIXES[:]), groups = 1}}),
				// Type identifier
				mode({scope = {.Type}, begin = {match = type_identifier, first = set("A-Z")}}),
				// Optional type
				mode({begin = {match = optional_marks, first = set("?!")}}),
				// Variadic parameter
				mode({begin = lit("...")}),
				// Protocol composition
				mode({begin = {match = protocol_composition, first = set("\\s")}}),
			),
		},
	)
	GENERIC_ARGUMENTS := mode(
		{begin = lit("<"), end = lit(">"), keywords = KEYWORDS, contains = concat(COMMENTS, KEYWORD_MODES, ATTRIBUTES, list(OPERATOR_GUARD, TYPE))},
	)
	TYPE.contains = concat(TYPE.contains, list(GENERIC_ARGUMENTS))

	// https://docs.swift.org/swift-book/ReferenceManual/Expressions.html#ID552
	// Prevents element names from being highlighted as keywords.
	TUPLE_ELEMENT_NAME := mode(
		{begin = {match = tuple_element_name, first = set(SWIFT_IDENTIFIER_FIRST)}, keywords = keywords({scope = {.Keyword}, words = one("_|0")})},
	)
	// Matches tuples as well as the parameter list of a function type.
	TUPLE := mode(
		{
			begin = lit("("),
			end = lit(")"),
			keywords = KEYWORDS,
			contains = concat(
				list(SELF, TUPLE_ELEMENT_NAME),
				COMMENTS,
				list(REGEXP),
				KEYWORD_MODES,
				BUILT_INS,
				OPERATORS,
				list(NUMBER, STRING),
				IDENTIFIERS,
				ATTRIBUTES,
				list(TYPE),
			),
		},
	)

	GENERIC_PARAMETERS := mode(
		{
			begin = lit("<"),
			end = lit(">"),
			keywords = keywords({scope = {.Keyword}, words = words("repeat", "each")}),
			contains = concat(COMMENTS, list(TYPE)),
		},
	)
	FUNCTION_PARAMETER_NAME := mode(
		{
			begin = {match = function_parameter_name_begin, first = set(SWIFT_IDENTIFIER_FIRST)},
			end = lit(":"),
			contains = list(
				mode({scope = {.Keyword}, begin = {match = underscore, before = .Word, first = set("_")}}),
				mode({scope = {.Params}, begin = {match = identifier, first = set(SWIFT_IDENTIFIER_FIRST)}}),
			),
		},
	)
	FUNCTION_PARAMETERS := mode(
		{
			begin = lit("("),
			end = lit(")"),
			keywords = KEYWORDS,
			contains = concat(list(FUNCTION_PARAMETER_NAME), COMMENTS, KEYWORD_MODES, OPERATORS, list(NUMBER, STRING), ATTRIBUTES, list(TYPE, TUPLE)),
			flags = {.Ends_Parent},
			illegal = one_of("\"'"),
		},
	)
	// https://docs.swift.org/swift-book/ReferenceManual/Declarations.html#ID362
	// https://docs.swift.org/swift-book/documentation/the-swift-programming-language/declarations/#Macro-Declaration
	FUNCTION_OR_MACRO := mode(
		{
			begin = {match = function_or_macro, first = set("fm"), groups = 3},
			begin_scopes = scopes({.Keyword}, {}, {.Title, .Function_}),
			contains = list(GENERIC_PARAMETERS, FUNCTION_PARAMETERS, WHITESPACE),
			illegal = one_of("[%"),
		},
	)

	// https://docs.swift.org/swift-book/ReferenceManual/Declarations.html#ID375
	// https://docs.swift.org/swift-book/ReferenceManual/Declarations.html#ID379
	INIT_SUBSCRIPT := mode(
		{
			begin = {match = init_subscript, before = .Word, first = set("si"), groups = 2},
			begin_scopes = scopes({.Keyword}, {}),
			contains = list(GENERIC_PARAMETERS, FUNCTION_PARAMETERS, WHITESPACE),
			illegal = one_of("[%"),
		},
	)
	// https://docs.swift.org/swift-book/ReferenceManual/Declarations.html#ID380
	OPERATOR_DECLARATION := mode(
		{begin = {match = operator_declaration, first = set("o"), groups = 3}, begin_scopes = scopes({.Keyword}, {}, {.Title})},
	)

	// https://docs.swift.org/swift-book/ReferenceManual/Declarations.html#ID550
	PRECEDENCEGROUP := mode(
		{
			begin = {match = precedencegroup_begin, first = set("p"), groups = 3},
			begin_scopes = scopes({.Keyword}, {}, {.Title}),
			contains = list(TYPE),
			keywords = keywords({scope = {.Keyword}, words = SWIFT_PRECEDENCEGROUP_KEYWORDS[:]}, {scope = {.Keyword}, words = SWIFT_LITERALS[:]}),
			end = lit("}"),
		},
	)

	CLASS_FUNC_DECLARATION := mode(
		{
			begin = {match = class_func_declaration, first = set("c"), groups = 5},
			begin_scopes = scopes({.Keyword}, {}, {.Keyword}, {}, {.Title, .Function_}),
		},
	)

	CLASS_VAR_DECLARATION := mode(
		{begin = {match = class_var_declaration, first = set("c"), groups = 3}, begin_scopes = scopes({.Keyword}, {}, {.Keyword})},
	)

	TYPE_DECLARATION := mode(
		{
			begin = {match = type_declaration, first = set("spcea"), groups = 4},
			begin_scopes = scopes({.Keyword}, {}, {.Title, .Class_}, {}),
			keywords = KEYWORDS,
			contains = concat(
				list(GENERIC_PARAMETERS),
				KEYWORD_MODES,
				list(
					mode(
						{
							begin = lit(":"),
							end = lit("{"),
							keywords = KEYWORDS,
							contains = concat(
								list(mode({scope = {.Title, .Class_, .Inherited__}, begin = {match = type_identifier, first = set("A-Z")}})),
								KEYWORD_MODES,
							),
						},
					),
				),
			),
		},
	)

	// Add supported submodes to string interpolation.
	for interpolation in interpolations {
		// TODO: Interpolation can contain any expression, so there's room for improvement here.
		interpolation.keywords = KEYWORDS
		submodes := concat(KEYWORD_MODES, BUILT_INS, OPERATORS, list(NUMBER, STRING), IDENTIFIERS)
		interpolation.contains = concat(submodes, list(mode({begin = lit("("), end = lit(")"), contains = concat(list(SELF), submodes)})))
	}

	return mode(
		{
			keywords = KEYWORDS,
			contains = concat(
				COMMENTS,
				list(
					FUNCTION_OR_MACRO,
					INIT_SUBSCRIPT,
					CLASS_FUNC_DECLARATION,
					CLASS_VAR_DECLARATION,
					TYPE_DECLARATION,
					OPERATOR_DECLARATION,
					PRECEDENCEGROUP,
					mode({begin_keywords = "import", end = LINE_END, contains = COMMENTS}),
					REGEXP,
				),
				KEYWORD_MODES,
				BUILT_INS,
				OPERATORS,
				list(NUMBER, STRING),
				IDENTIFIERS,
				ATTRIBUTES,
				list(TYPE, TUPLE),
			),
		},
	)
}
