// The grammar of Visual Basic .NET: a port of `src/languages/vbnet.js`
// of the upstream. The grammar has no case.
package syntax

import "core:strings"

// `"(""|[^/n])"C\b`
// Character Literal
// Either a single character ("a"C) or an escaped double quote (""""C).
// As the upstream wrote it, the character is any one but a slash and the
// letter "n" (and so the end of a line too). One that is two units for
// the script engine of the web page is not one character there.
@(private = "file")
character :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	closing :: proc "contextless" (text: string, at: int) -> (end: int, ok: bool) {
		if at + 1 < len(text) && text[at] == '"' && lower(text[at + 1]) == 'c' && word_boundary(text, at + 2) {
			return at + 2, true
		}
		return at, false
	}
	if at + 1 >= len(text) || text[at] != '"' {
		return at, false
	}
	if has_at(text, at + 1, `""`) {
		if end, ok = closing(text, at + 3); ok {
			m.groups[1] = {at + 1, at + 3}
			return
		}
	}
	b := text[at + 1]
	n := char_length(text, at + 1)
	if b == '/' || lower(b) == 'n' || n == 4 {
		return at, false
	}
	if end, ok = closing(text, at + 1 + n); ok {
		m.groups[1] = {at + 1, at + 1 + n}
		return
	}
	return at, false
}

// The digits at a place of a text, `least` to `most` of them: where they
// end; -1 for fewer.
@(private = "file")
some_digits :: proc "contextless" (s: string, at: int, least, most: int) -> int {
	if at < 0 {
		return -1
	}
	end := at
	for end < len(s) && end - at < most && is_digit(s[end]) {
		end += 1
	}
	return end - at >= least ? end : -1
}

// A character at a place of a text.
@(private = "file")
char_at :: #force_inline proc "contextless" (s: string, at: int, c: u8) -> bool {
	return at >= 0 && at < len(s) && s[at] == c
}

// `YYYY_MM_DD`: `\d{4}-\d{1,2}-\d{1,2}`, the whole of a text.
@(private = "file")
is_yyyy_mm_dd :: proc "contextless" (s: string) -> bool {
	i := some_digits(s, 0, 4, 4)
	if !char_at(s, i, '-') {
		return false
	}
	i = some_digits(s, i + 1, 1, 2)
	if !char_at(s, i, '-') {
		return false
	}
	return some_digits(s, i + 1, 1, 2) == len(s)
}

// `MM_DD_YYYY`: `\d{1,2}\/\d{1,2}\/\d{4}`, the whole of a text.
@(private = "file")
is_mm_dd_yyyy :: proc "contextless" (s: string) -> bool {
	i := some_digits(s, 0, 1, 2)
	if !char_at(s, i, '/') {
		return false
	}
	i = some_digits(s, i + 1, 1, 2)
	if !char_at(s, i, '/') {
		return false
	}
	return some_digits(s, i + 1, 4, 4) == len(s)
}

// `TIME_12H`: `(\d|1[012])(:\d+){0,2} *(AM|PM)`, the whole of a text.
@(private = "file")
is_time_12h :: proc "contextless" (s: string) -> bool {
	if len(s) < 3 || !is_digit(s[0]) {
		return false
	}
	i := 1
	if is_digit(s[1]) {
		// Two digits are an hour only as `1[012]`.
		if s[0] != '1' || s[1] > '2' {
			return false
		}
		i = 2
	}
	for _ in 0 ..< 2 {
		if !char_at(s, i, ':') {
			break
		}
		i = some_digits(s, i + 1, 1, len(s))
		if i < 0 {
			return false
		}
	}
	for i < len(s) && s[i] == ' ' {
		i += 1
	}
	return i + 2 == len(s) && (lower(s[i]) == 'a' || lower(s[i]) == 'p') && lower(s[i + 1]) == 'm'
}

// `TIME_24H`: `\d{1,2}(:\d{1,2}){1,2}`, the whole of a text.
@(private = "file")
is_time_24h :: proc "contextless" (s: string) -> bool {
	i := some_digits(s, 0, 1, 2)
	for group in 0 ..< 2 {
		if !char_at(s, i, ':') {
			return group == 1 && i == len(s)
		}
		i = some_digits(s, i + 1, 1, 2)
	}
	return i == len(s)
}

// What is between the `#` at a place and the next `#`, without the
// spaces at its two ends, and the place after that `#`. Each expression
// of a date starts with `# *` and ends with ` *#`, and what is between
// has no `#` and no space at its ends: so a date ends at the next `#`,
// and an expression matches when the text between is the whole of what
// it has there. No date has another character than these.
@(private = "file")
date_text :: proc(text: string, at: int, m: ^Match) -> (between: string, end: int, ok: bool) {
	if at >= len(text) || text[at] != '#' {
		return "", at, false
	}
	i := at + 1
	scan: for i < len(text) {
		switch text[i] {
		case '0' ..= '9', ' ', '/', '-', ':', 'A', 'a', 'P', 'p', 'M', 'm':
			i += 1
		case:
			break scan
		}
	}
	if i >= len(text) || text[i] != '#' {
		m.work += i - at
		return "", at, false
	}
	return strings.trim(text[at + 1:i], " "), i + 1, true
}

// `# *(?:` `YYYY_MM_DD` `|` `MM_DD_YYYY` `) *#`
// #YYYY-MM-DD# (ISO-Date) or #M/D/YYYY# (US-Date)
@(private = "file")
date_only :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	between: string
	between, end, ok = date_text(text, at, m)
	if ok && (is_yyyy_mm_dd(between) || is_mm_dd_yyyy(between)) {
		return end, true
	}
	return at, false
}

// `# *` `TIME_24H` ` *#`
// #H:mm[:ss]# (24h Time)
@(private = "file")
time_24h :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	between: string
	between, end, ok = date_text(text, at, m)
	if ok && is_time_24h(between) {
		return end, true
	}
	return at, false
}

// `# *` `TIME_12H` ` *#`
// #h[:mm[:ss]] A# (12h Time)
@(private = "file")
time_12h :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	between: string
	between, end, ok = date_text(text, at, m)
	if ok && is_time_12h(between) {
		return end, true
	}
	return at, false
}

// `# *(?:` `YYYY_MM_DD` `|` `MM_DD_YYYY` `) +(?:` `TIME_12H` `|` `TIME_24H` `) *#`
// date plus time: the date goes to the first space.
@(private = "file")
date_and_time :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	between: string
	between, end, ok = date_text(text, at, m)
	if !ok {
		return at, false
	}
	space := strings.index_byte(between, ' ')
	if space < 0 {
		return at, false
	}
	date := between[:space]
	time := strings.trim_left(between[space:], " ")
	if (is_yyyy_mm_dd(date) || is_mm_dd_yyyy(date)) && (is_time_12h(time) || is_time_24h(time)) {
		return end, true
	}
	return at, false
}

// `[\d_]*` from a place: where it ends.
@(private = "file")
digits_end :: proc "contextless" (text: string, at: int) -> int {
	end := at
	for end < len(text) && (is_digit(text[end]) || text[end] == '_') {
		end += 1
	}
	return end
}

// `E[+-]?[\d_]+` from a place: where it ends; -1 for none.
@(private = "file")
exponent_end :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) || lower(text[at]) != 'e' {
		return -1
	}
	i := at + 1
	if i < len(text) && (text[i] == '+' || text[i] == '-') {
		i += 1
	}
	end := digits_end(text, i)
	return end > i ? end : -1
}

// `\b\d[\d_]*((\.[\d_]+(E[+-]?[\d_]+)?)|(E[+-]?[\d_]+))[RFD@!#]?`
// Float
@(private = "file")
number_float :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_digit(text[at]) || !word_boundary(text, at) {
		return at, false
	}
	i := digits_end(text, at + 1)
	if i < len(text) && text[i] == '.' && digits_end(text, i + 1) > i + 1 {
		end = digits_end(text, i + 1)
		if after := exponent_end(text, end); after >= 0 {
			end = after
		}
	} else if after := exponent_end(text, i); after >= 0 {
		end = after
	} else {
		return at, false
	}
	if end < len(text) {
		switch text[end] {
		case 'R', 'F', 'D', 'r', 'f', 'd', '@', '!', '#':
			end += 1
		}
	}
	return end, true
}

// `((U?[SIL])|[%&])?` from a place: where it ends.
@(private = "file")
integer_suffix_end :: proc "contextless" (text: string, at: int) -> int {
	sil :: proc "contextless" (text: string, at: int) -> bool {
		if at >= len(text) {
			return false
		}
		b := lower(text[at])
		return b == 's' || b == 'i' || b == 'l'
	}
	if at >= len(text) {
		return at
	}
	if lower(text[at]) == 'u' && sil(text, at + 1) {
		return at + 2
	}
	if sil(text, at) || text[at] == '%' || text[at] == '&' {
		return at + 1
	}
	return at
}

// `\b\d[\d_]*((U?[SIL])|[%&])?`
// Integer (base 10)
@(private = "file")
number_integer :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_digit(text[at]) || !word_boundary(text, at) {
		return at, false
	}
	return integer_suffix_end(text, digits_end(text, at + 1)), true
}

// `&H[\dA-F_]+((U?[SIL])|[%&])?` (base 16), `&O[0-7_]+((U?[SIL])|[%&])?`
// (base 8) and `&B[01_]+((U?[SIL])|[%&])?` (base 2); the letter of the
// base is the word of the pattern.
@(private = "file")
number_based :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	letter := m.pattern.words[0][0]
	if at + 2 >= len(text) || text[at] != '&' || lower(text[at + 1]) != letter {
		return at, false
	}
	end = digits_and_marks_end(text, at + 2, letter == 'h' ? .Hex : digits_of_letter(letter))
	if end == at + 2 {
		return at, false
	}
	return integer_suffix_end(text, end), true
}

// `^\w+:`
@(private = "file")
label :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !at_line_start(text, at) {
		return at, false
	}
	end = word_end(text, at)
	if end > at && end < len(text) && text[end] == ':' {
		return end + 1, true
	}
	m.work += end - at
	return at, false
}

// `<\/?`
@(private = "file")
tag_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '<' {
		return at, false
	}
	return at + (at + 1 < len(text) && text[at + 1] == '/' ? 2 : 1), true
}

// `([\t ]|^)REM(?=\s)`: with the tab or the space before the word first.
@(private = "file")
rem_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at < len(text) && (text[at] == '\t' || text[at] == ' ') {
		if end = fold_end(text, at + 1, "rem", .ASCII); end >= 0 && space_length(text, end) > 0 {
			m.groups[1] = {at, at + 1}
			return end, true
		}
	}
	if at_line_start(text, at) {
		if end = fold_end(text, at, "rem", .ASCII); end >= 0 && space_length(text, end) > 0 {
			m.groups[1] = {at, at}
			return end, true
		}
	}
	return at, false
}

@(private = "file")
DIRECTIVE_WORDS := [?]string{"const", "disable", "else", "elseif", "enable", "end", "externalsource", "if", "region"}

// `[\t ]*#(const|disable|else|elseif|enable|end|externalsource|if|region)\b`
// The answer is the same at each tab and space of a run before the `#`,
// and it is kept for the run.
@(private = "file")
directive_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	owner := rawptr(directive_begin)
	if text[at] != '#' {
		if text[at] != '\t' && text[at] != ' ' {
			return at, false
		}
		if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
			return kept_ok ? kept_end : at, kept_ok
		}
	}
	hash := at
	for hash < len(text) && (text[hash] == '\t' || text[hash] == ' ') {
		hash += 1
	}
	if hash < len(text) && text[hash] == '#' {
		for word in DIRECTIVE_WORDS {
			if after := fold_end(text, hash + 1, word, .ASCII); after >= 0 && word_boundary(text, after) {
				end, ok = after, true
				m.groups[1] = {hash + 1, after}
				break
			}
		}
	}
	if hash > at {
		memo_set(m, owner, text, at, hash, end, ok)
	}
	return ok ? end : at, ok
}

// `//|\{|\}|endif|gosub|variant|wend|^\$ `
// reserved deprecated keywords
@(private = "file")
illegal_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	for word in ([?]string{"//", "{", "}", "endif", "gosub", "variant", "wend"}) {
		if end = fold_end(text, at, word, .ASCII); end >= 0 {
			return end, true
		}
	}
	if has_at(text, at, "$ ") && at_line_start(text, at) {
		return at + 2, true
	}
	return at, false
}

vbnet :: proc(shared: ^Common) -> ^Mode {
	CHARACTER := mode({scope = {.String}, begin = {match = character, first = set(`"`), groups = 1}})

	STRING := mode(
		{
			scope = {.String},
			begin = lit(`"`),
			end = lit(`"`),
			illegal = lit("\n"),
			contains = list(
				// double quote escape
				mode({begin = lit(`""`)}),
			),
		},
	)

	// Date Literals consist of a date, a time, or both separated by whitespace, surrounded by #
	DATE := mode(
		{
			scope = {.Literal},
			variants = variants(
				{begin = {match = date_only, first = set("#")}},
				{begin = {match = time_24h, first = set("#"), groups = 1}},
				{begin = {match = time_12h, first = set("#"), groups = 3}},
				{begin = {match = date_and_time, first = set("#"), groups = 4}},
			),
		},
	)

	NUMBER := mode(
		{
			scope = {.Number},
			variants = variants(
				{begin = {match = number_float, before = .Word, first = set("\\d"), groups = 4}},
				{begin = {match = number_integer, before = .Word, first = set("\\d"), groups = 2}},
				{begin = {match = number_based, first = set("&"), words = one("h"), groups = 2}},
				{begin = {match = number_based, first = set("&"), words = one("o"), groups = 2}},
				{begin = {match = number_based, first = set("&"), words = one("b"), groups = 2}},
			),
		},
	)

	// The upstream names the scope `label`, which stands for `symbol`
	// (`classNameAliases`).
	LABEL := mode({scope = {.Symbol}, begin = {match = label, before = .Line, first = set("\\w")}})

	DOC_COMMENT := COMMENT(lit("'''"), LINE_END, mode({scope = {.Doctag}, begin = {match = tag_begin, first = set("<")}, end = lit(">")}))

	COMMENT_MODE := COMMENT(Pattern{}, LINE_END)
	COMMENT_MODE.variants = variants({begin = lit("'")}, {begin = {match = rem_begin, first = set("\t rR"), groups = 1}})

	DIRECTIVES := mode(
		{
			scope = {.Meta},
			begin = {match = directive_begin, first = set("\t #"), groups = 1},
			end = LINE_END,
			keywords = keywords({scope = {.Keyword}, words = strings.fields("const disable else elseif enable end externalsource if region then")}),
			contains = list(COMMENT_MODE),
		},
	)

	return mode(
		{
			case_insensitive = true,
			keywords = keywords(
				{
					scope = {.Keyword},
					words = strings.fields(
						"addhandler alias aggregate ansi as async assembly auto binary by byref byval " + /* a-b */
						"call case catch class compare const continue custom declare default delegate dim distinct do " + /* c-d */
						"each equals else elseif end enum erase error event exit explicit finally for friend from function " + /* e-f */
						"get global goto group handles if implements imports in inherits interface into iterator " + /* g-i */
						"join key let lib loop me mid module mustinherit mustoverride mybase myclass " + /* j-m */
						"namespace narrowing new next notinheritable notoverridable " + /* n */
						"of off on operator option optional order overloads overridable overrides " + /* o */
						"paramarray partial preserve private property protected public " + /* p */
						"raiseevent readonly redim removehandler resume return " + /* r */
						"select set shadows shared skip static step stop structure strict sub synclock " + /* s */
						"take text then throw to try unicode until using when where while widening with withevents writeonly yield", /* t-y */
					),
				},
				{
					scope = {.Built_In},
					words = strings.fields(
						// Operators
						"addressof and andalso await directcast gettype getxmlnamespace is isfalse isnot istrue like mod nameof new not or orelse trycast typeof xor " +
						// Type Conversion Functions
						"cbool cbyte cchar cdate cdbl cdec cint clng cobj csbyte cshort csng cstr cuint culng cushort",
					),
				},
				{
					scope = {.Type},
					// Data types
					words = strings.fields("boolean byte char date decimal double integer long object sbyte short single string uinteger ulong ushort"),
				},
				{scope = {.Literal}, words = strings.fields("true false nothing")},
			),
			illegal = {match = illegal_match, first = set("/{}egvw$")},
			contains = list(CHARACTER, STRING, DATE, NUMBER, LABEL, DOC_COMMENT, COMMENT_MODE, DIRECTIVES),
		},
	)
}
