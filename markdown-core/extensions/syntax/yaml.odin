// The grammar of YAML: a port of `src/languages/yaml.js` of the
// upstream. The language has no case. Text between `<%` and `%>` is
// Ruby.
package syntax

@(private = "file")
LITERALS := [?]string{"true", "false", "yes", "no", "null"}

// `[\w*@]`: what a key starts with.
@(private = "file")
is_key_start :: #force_inline proc "contextless" (b: u8) -> bool {
	return is_word(b) || b == '*' || b == '@'
}

// `[\w*@ :()\./-]`: what a key has after its start.
@(private = "file")
is_key_part :: #force_inline proc "contextless" (b: u8) -> bool {
	switch b {
	case '*', '@', ' ', ':', '(', ')', '.', '/', '-':
		return true
	}
	return is_word(b)
}

// `(?=[ \t]|$)`
@(private = "file")
before_blank :: #force_inline proc "contextless" (text: string, at: int) -> bool {
	return at >= len(text) || text[at] == ' ' || text[at] == '\t' || line_end_length(text, at) > 0
}

// `[\w*@][\w*@ :()\./-]*:(?=[ \t]|$)`: a key, to the last colon of its
// characters that has a blank or the end of the line after it. Each
// place after that colon has no key in the same characters; the answer
// is kept for them.
@(private = "file")
key_plain :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_key_start(text[at]) {
		return at, false
	}
	owner := rawptr(key_plain)
	if _, _, known := memo_get(m, owner, text, at); known {
		return at, false
	}
	last := at + 1
	for last < len(text) && is_key_part(text[last]) {
		last += 1
	}
	for colon := last - 1; colon > at; colon -= 1 {
		if text[colon] == ':' && before_blank(text, colon + 1) {
			memo_set(m, owner, text, colon + 1, last, 0, false)
			return colon + 1, true
		}
	}
	memo_set(m, owner, text, at, last, 0, false)
	return at, false
}

// `"[\w*@][\w*@ :()\./-]*":(?=[ \t]|$)` and the same with `'`: a key in
// quotes (the quote is the word of the pattern).
@(private = "file")
key_quoted :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	quote := m.pattern.words[0]
	if !has_at(text, at, quote) || at + 1 >= len(text) || !is_key_start(text[at + 1]) {
		return at, false
	}
	end = at + 2
	for end < len(text) && is_key_part(text[end]) {
		end += 1
	}
	if !has_at(text, end, quote) || end + 1 >= len(text) || text[end + 1] != ':' || !before_blank(text, end + 2) {
		return at, false
	}
	return end + 2, true
}

// `^---\s*$`: the start of a document. The white space can go over
// lines; the match ends before the last end of a line in it, or at the
// end of the text.
@(private = "file")
document_start :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "---") || !at_line_start(text, at) {
		return at, false
	}
	last := -1
	end = at + 3
	for {
		n := space_length(text, end)
		if n == 0 {
			break
		}
		if line_end_length(text, end) > 0 {
			last = end
		}
		end += n
	}
	if end >= len(text) {
		return end, true
	}
	return last < 0 ? at : last, last >= 0
}

// `[\|>]([1-9]?[+-])?[ ]*\n( +)[^ ][^\n]*\n(\2[^\n]+\n?)*`
// multi line string: Blocks start with a | or > followed by a newline.
// Indentation of subsequent lines must be the same to be considered
// part of the block
@(private = "file")
block_string :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || (text[at] != '|' && text[at] != '>') {
		return at, false
	}
	end = at + 1
	sign := end
	if sign < len(text) && text[sign] >= '1' && text[sign] <= '9' {
		sign += 1
	}
	if sign < len(text) && (text[sign] == '+' || text[sign] == '-') {
		end = sign + 1
	}
	for end < len(text) && text[end] == ' ' {
		end += 1
	}
	if end >= len(text) || text[end] != '\n' {
		return at, false
	}
	indent_start := end + 1
	end = indent_start
	for end < len(text) && text[end] == ' ' {
		end += 1
	}
	if end == indent_start || end >= len(text) {
		return at, false
	}
	indent := text[indent_start:end]
	// `[^ ]` can be the end of the line; then the next line is the first.
	end += char_length(text, end)
	for end < len(text) && text[end] != '\n' {
		end += 1
	}
	if end >= len(text) {
		return at, false
	}
	end += 1
	for has_at(text, end, indent) && end + len(indent) < len(text) && text[end + len(indent)] != '\n' {
		end += len(indent)
		for end < len(text) && text[end] != '\n' {
			end += 1
		}
		if end < len(text) {
			end += 1
		}
	}
	m.groups[2] = {indent_start, indent_start + len(indent)}
	return end, true
}

// `<%[%=-]?`: Ruby/Rails erb
@(private = "file")
erb_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "<%") {
		return at, false
	}
	end = at + 2
	if end < len(text) && (text[end] == '%' || text[end] == '=' || text[end] == '-') {
		end += 1
	}
	return end, true
}

// `[%-]?%>`
@(private = "file")
erb_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at < len(text) && (text[at] == '%' || text[at] == '-') && has_at(text, at + 1, "%>") {
		return at + 3, true
	}
	if has_at(text, at, "%>") {
		return at + 2, true
	}
	return at, false
}

// `URI_CHARACTERS`: `[\w#;/?:@&=+$,.~*'()[\]]+` from a place: where it
// ends (the place itself for none). YAML spec allows non-reserved URI
// characters in tags.
@(private = "file")
uri_end :: proc "contextless" (text: string, at: int) -> int {
	end := at
	loop: for end < len(text) {
		switch text[end] {
		case '#', ';', '/', '?', ':', '@', '&', '=', '+', '$', ',', '.', '~', '*', '\'', '(', ')', '[', ']':
		case:
			if !is_word(text[end]) {
				break loop
			}
		}
		end += 1
	}
	return end
}

// `!\w+!` and `URI_CHARACTERS`: named tags
@(private = "file")
tag_named :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '!' {
		return at, false
	}
	name := word_end(text, at + 1)
	if name == at + 1 || name >= len(text) || text[name] != '!' {
		return at, false
	}
	end = uri_end(text, name + 1)
	return end > name + 1 ? end : at, end > name + 1
}

// `!<`, `URI_CHARACTERS` and `>`: verbatim tags
@(private = "file")
tag_verbatim :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "!<") {
		return at, false
	}
	end = uri_end(text, at + 2)
	if end == at + 2 || end >= len(text) || text[end] != '>' {
		return at, false
	}
	return end + 1, true
}

// `!` and `URI_CHARACTERS` (primary tags), and `!!` and
// `URI_CHARACTERS` (secondary tags); the marks are the word of the
// pattern.
@(private = "file")
tag_plain :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	marks := m.pattern.words[0]
	if !has_at(text, at, marks) {
		return at, false
	}
	end = uri_end(text, at + len(marks))
	return end > at + len(marks) ? end : at, end > at + len(marks)
}

// `&` and the `UNDERSCORE_IDENT_RE` of the shared modes and `$` (fragment
// id &ref), and the same with `\*` (fragment reference *ref); the sign
// is the word of the pattern.
@(private = "file")
fragment :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, m.pattern.words[0]) || at + 1 >= len(text) || !(is_letter(text[at + 1]) || text[at + 1] == '_') {
		return at, false
	}
	end = word_end(text, at + 2)
	return at_line_end(text, end) ? end : at, at_line_end(text, end)
}

// `-(?=[ ]|$)`: array listing
@(private = "file")
bullet :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '-' {
		return at, false
	}
	if at + 1 < len(text) && text[at + 1] != ' ' && line_end_length(text, at + 1) == 0 {
		return at, false
	}
	return at + 1, true
}

@(private = "file")
two_digits :: #force_inline proc "contextless" (text: string, at: int) -> bool {
	return at + 1 < len(text) && is_digit(text[at]) && is_digit(text[at + 1])
}

// `TIME_RE` without its `?`: `[Tt \t][0-9][0-9]?(:[0-9][0-9]){2}` from
// a place: where it ends; -1 for none.
@(private = "file")
time_end :: proc "contextless" (text: string, at: int) -> int {
	if at + 1 >= len(text) || !is_digit(text[at + 1]) {
		return -1
	}
	switch text[at] {
	case 'T', 't', ' ', '\t':
	case:
		return -1
	}
	end := at + 2
	if end < len(text) && is_digit(text[end]) {
		end += 1
	}
	for _ in 0 ..< 2 {
		if end >= len(text) || text[end] != ':' || !two_digits(text, end + 1) {
			return -1
		}
		end += 3
	}
	return end
}

// `(Z|[-+][0-9][0-9]?(:[0-9][0-9])?)?\b` from a place: the first end,
// in the order of the expression, that has a word boundary.
@(private = "file")
zone_end :: proc "contextless" (text: string, at: int) -> (end: int, ok: bool) {
	if at < len(text) {
		if lower(text[at]) == 'z' {
			if word_boundary(text, at + 1) {
				return at + 1, true
			}
		} else if (text[at] == '-' || text[at] == '+') && at + 1 < len(text) && is_digit(text[at + 1]) {
			hours := at + 2
			if hours < len(text) && is_digit(text[hours]) {
				hours += 1
			}
			// With the minutes; then without them; then one digit of two.
			if hours < len(text) && text[hours] == ':' && two_digits(text, hours + 1) && word_boundary(text, hours + 3) {
				return hours + 3, true
			}
			if word_boundary(text, hours) {
				return hours, true
			}
			if hours == at + 3 && word_boundary(text, at + 2) {
				return at + 2, true
			}
		}
	}
	return at, word_boundary(text, at)
}

// `TIMESTAMP`: `\b` `DATE_RE` `TIME_RE` `FRACTION_RE` `ZONE_RE` `\b`,
// which is
// `\b[0-9]{4}(-[0-9][0-9]){0,2}([Tt \t][0-9][0-9]?(:[0-9][0-9]){2})?(\.[0-9]*)?([ \t])*(Z|[-+][0-9][0-9]?(:[0-9][0-9])?)?\b`
// Each part takes all that it can; when no word boundary is after the
// last part, the expression tries less of the parts before it, the last
// part first. Of a fraction, only all its digits, no digit, and no
// fraction can have a boundary after them; of the blanks, only all of
// them and none.
@(private = "file")
timestamp :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 3 >= len(text) || !two_digits(text, at) || !two_digits(text, at + 2) || !word_boundary(text, at) {
		return at, false
	}
	dates: [3]int
	dates[0] = at + 4
	count := 1
	for count < 3 {
		last := dates[count - 1]
		if last >= len(text) || text[last] != '-' || !two_digits(text, last + 1) {
			break
		}
		dates[count] = last + 3
		count += 1
	}
	for a := count - 1; a >= 0; a -= 1 {
		times: [2]int
		times_count := 0
		if after := time_end(text, dates[a]); after >= 0 {
			times[0] = after
			times_count = 1
		}
		times[times_count] = dates[a]
		times_count += 1
		for time in times[:times_count] {
			fractions: [3]int
			fractions_count := 0
			if time < len(text) && text[time] == '.' {
				digits := time + 1
				for digits < len(text) && is_digit(text[digits]) {
					digits += 1
				}
				fractions[0] = digits
				fractions_count = 1
				if digits > time + 1 {
					fractions[1] = time + 1
					fractions_count = 2
				}
			}
			fractions[fractions_count] = time
			fractions_count += 1
			for fraction in fractions[:fractions_count] {
				blanks := fraction
				for blanks < len(text) && (text[blanks] == ' ' || text[blanks] == '\t') {
					blanks += 1
				}
				if end, ok = zone_end(text, blanks); ok {
					return
				}
				if blanks > fraction {
					if end, ok = zone_end(text, fraction); ok {
						return
					}
				}
			}
		}
	}
	return at, false
}

// `[eE][-+]?\d+` from a place: where it ends; -1 for none.
@(private = "file")
exponent_end :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) || lower(text[at]) != 'e' {
		return -1
	}
	end := at + 1
	if end < len(text) && (text[end] == '-' || text[end] == '+') {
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

// The `C_NUMBER_RE` of the shared modes and `\b`:
// `(-?)(\b0[xX][a-fA-F0-9]+|(\b\d+(\.\d*)?|\.\d+)([eE][-+]?\d+)?)\b`
// numbers are any valid C-style number that sit isolated from other
// words. With no word boundary after all of a number, the expression
// tries it without its exponent, then with no digit after its dot (a
// boundary is there), then without the dot.
@(private = "file")
number :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	start := at
	if start < len(text) && text[start] == '-' {
		start += 1
	}
	if start >= len(text) {
		return at, false
	}
	if is_digit(text[start]) {
		if !word_boundary(text, start) {
			return at, false
		}
		if text[start] == '0' && start + 2 < len(text) && lower(text[start + 1]) == 'x' && is_hex(text[start + 2]) {
			end = start + 3
			for end < len(text) && is_hex(text[end]) {
				end += 1
			}
			if word_boundary(text, end) {
				return end, true
			}
		}
		digits := start
		for digits < len(text) && is_digit(text[digits]) {
			digits += 1
		}
		if digits < len(text) && text[digits] == '.' {
			fraction := digits + 1
			for fraction < len(text) && is_digit(text[fraction]) {
				fraction += 1
			}
			if end = exponent_end(text, fraction); end >= 0 && word_boundary(text, end) {
				return end, true
			}
			if word_boundary(text, fraction) {
				return fraction, true
			}
			if fraction > digits + 1 {
				return digits + 1, true
			}
			return digits, true
		}
		if end = exponent_end(text, digits); end >= 0 && word_boundary(text, end) {
			return end, true
		}
		return word_boundary(text, digits) ? digits : at, word_boundary(text, digits)
	}
	if text[start] == '.' && start + 1 < len(text) && is_digit(text[start + 1]) {
		fraction := start + 2
		for fraction < len(text) && is_digit(text[fraction]) {
			fraction += 1
		}
		if end = exponent_end(text, fraction); end >= 0 && word_boundary(text, end) {
			return end, true
		}
		return word_boundary(text, fraction) ? fraction : at, word_boundary(text, fraction)
	}
	return at, false
}

// `\S+`
@(private = "file")
non_spaces :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = at
	for end < len(text) && space_length(text, end) == 0 {
		end += char_length(text, end)
	}
	return end, end > at
}

// `[^\s,{}[\]]+`: Strings inside of value containers (objects) can't
// contain braces, brackets, or commas
@(private = "file")
container_characters :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = at
	loop: for end < len(text) && space_length(text, end) == 0 {
		switch text[end] {
		case ',', '{', '}', '[', ']':
			break loop
		}
		end += char_length(text, end)
	}
	return end, end > at
}

// The set of first bytes of `\S`: each byte that is not white space of
// ASCII (a character of more bytes can be a space; the matcher looks).
@(private = "file")
non_space_first :: proc() -> First {
	first := ANY
	first.end = false
	for b in ([?]u8{'\t', '\n', '\v', '\f', '\r', ' '}) {
		first.bytes[b >> 6] &~= 1 << uint(b & 63)
	}
	return first
}

yaml :: proc(shared: ^Common) -> ^Mode {
	// Define keys as starting with a word character
	// ...containing word chars, spaces, colons, forward-slashes, hyphens and periods
	// ...and ending with a colon followed immediately by a space, tab or newline.
	// The YAML spec allows for much more than this, but this covers most use-cases.
	KEY := mode(
		{
			scope = {.Attr},
			variants = variants(
				{begin = {match = key_plain, first = set("\\w*@")}},
				{begin = {match = key_quoted, first = set(`"`), words = one(`"`)}},
				{begin = {match = key_quoted, first = set("'"), words = one("'")}},
			),
		},
	)

	TEMPLATE_VARIABLES := mode(
		{
			scope = {.Template_Variable},
			variants = variants(
				// jinja templates Ansible
				{begin = lit("{{"), end = lit("}}")},
				// Ruby i18n
				{begin = lit("%{"), end = lit("}")},
			),
		},
	)

	SINGLE_QUOTE_STRING := mode(
		{scope = {.String}, begin = lit("'"), end = lit("'"), contains = list(mode({scope = {.Char, .Escape_}, begin = lit("''")}))},
	)

	STRING := mode(
		{
			scope = {.String},
			variants = variants({begin = lit(`"`), end = lit(`"`)}, {begin = {match = non_spaces, first = non_space_first()}}),
			contains = list(shared.BACKSLASH_ESCAPE, TEMPLATE_VARIABLES),
		},
	)

	container_first := non_space_first()
	for b in ([?]u8{',', '{', '}', '[', ']'}) {
		container_first.bytes[b >> 6] &~= 1 << uint(b & 63)
	}
	CONTAINER_STRING := mode(
		inherit(
			STRING^,
			{
				variants = variants(
					{begin = lit("'"), end = lit("'"), contains = list(mode({begin = lit("''")}))},
					{begin = lit(`"`), end = lit(`"`)},
					{begin = {match = container_characters, first = container_first}},
				),
			},
		),
	)

	TIMESTAMP := mode({scope = {.Number}, begin = {match = timestamp, before = .Word, first = set("\\d"), groups = 9}})

	literals := keywords({scope = {.Literal}, words = LITERALS[:]})
	VALUE_CONTAINER := mode(
		{end = lit(","), flags = {.Ends_With_Parent, .Exclude_End}, keywords = keywords({scope = {.Keyword}, words = LITERALS[:]})},
	)
	OBJECT := mode({begin = lit("{"), end = lit("}"), contains = list(VALUE_CONTAINER), illegal = lit("\n")})
	ARRAY := mode({begin = lit("["), end = lit("]"), contains = list(VALUE_CONTAINER), illegal = lit("\n")})

	MODES := list(
		KEY,
		mode({scope = {.Meta}, begin = {match = document_start, before = .Line, first = set("\\-")}}),
		mode({scope = {.String}, begin = {match = block_string, first = set("|>"), groups = 3}}),
		mode(
			{
				begin = {match = erb_begin, first = set("<")},
				end = {match = erb_end, first = set("%\\-")},
				sub_language = "ruby",
				flags = {.Exclude_Begin, .Exclude_End},
			},
		),
		mode({scope = {.Type}, begin = {match = tag_named, first = set("!")}}),
		// https://yaml.org/spec/1.2/spec.html#id2784064
		mode({scope = {.Type}, begin = {match = tag_verbatim, first = set("!")}}),
		mode({scope = {.Type}, begin = {match = tag_plain, first = set("!"), words = one("!")}}),
		mode({scope = {.Type}, begin = {match = tag_plain, first = set("!"), words = one("!!")}}),
		mode({scope = {.Meta}, begin = {match = fragment, first = set("&"), words = one("&")}}),
		mode({scope = {.Meta}, begin = {match = fragment, first = set("*"), words = one("*")}}),
		mode({scope = {.Bullet}, begin = {match = bullet, first = set("\\-")}}),
		shared.HASH_COMMENT_MODE,
		mode({begin_keywords = "true false yes no null", keywords = literals}),
		TIMESTAMP,
		mode({scope = {.Number}, begin = {match = number, first = set("\\-\\d."), groups = 6}}),
		OBJECT,
		ARRAY,
		SINGLE_QUOTE_STRING,
		STRING,
	)

	VALUE_MODES := make([]^Mode, len(MODES))
	copy(VALUE_MODES, MODES)
	VALUE_MODES[len(VALUE_MODES) - 1] = CONTAINER_STRING
	VALUE_CONTAINER.contains = VALUE_MODES

	return mode({case_insensitive = true, contains = MODES})
}
