// The grammar of TOML and INI: a port of `src/languages/ini.js` of the
// upstream. The grammar has no case.
package syntax

// `([+-]+)?[\d]+_[\d_]+`: a number with "_" between its digits. The
// expression has no boundary before the signs and the digits, so it is
// tried at each sign and each digit of a run, and the answer is the same
// for each of them: what is after the run. The answer is kept for the
// run, from the place where it was first asked.
@(private = "file")
underscore_number :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	owner := rawptr(underscore_number)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	digits := at
	for digits < len(text) && (text[digits] == '+' || text[digits] == '-') {
		digits += 1
	}
	if digits >= len(text) || !is_digit(text[digits]) {
		m.work += digits - at
		return at, false
	}
	run := digits
	for run < len(text) && is_digit(text[run]) {
		run += 1
	}
	end = run
	if end + 1 < len(text) && text[end] == '_' && (is_digit(text[end + 1]) || text[end + 1] == '_') {
		end += 1
		for end < len(text) && (is_digit(text[end]) || text[end] == '_') {
			end += 1
		}
		ok = true
	}
	memo_set(m, owner, text, at, run, end, ok)
	if !ok {
		m.work += run - at
	}
	return ok ? end : at, ok
}

// `\$[\w\d"][\w\d_]*`
@(private = "file")
variable_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '$' || !(is_word(text[at + 1]) || text[at + 1] == '"') {
		return at, false
	}
	end = word_end(text, at + 2)
	return end, true
}

// `\$\{(.*?)\}`: to the first "}" of the line.
@(private = "file")
variable_braces :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "${") {
		return at, false
	}
	end = at + 2
	for end < len(text) && text[end] != '}' {
		n := dot_length(text, end)
		if n == 0 {
			break
		}
		end += n
	}
	if end >= len(text) || text[end] != '}' {
		m.work += end - at
		return at, false
	}
	m.groups[1] = {at + 2, end}
	return end + 1, true
}

// `\bon|off|true|false|yes|no\b`: the boundaries are of the first and
// of the last word alone.
@(private = "file")
literal_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if end = fold_end(text, at, "on", .ASCII); end >= 0 && word_boundary(text, at) {
		return end, true
	}
	for word in ([?]string{"off", "true", "false", "yes"}) {
		if end = fold_end(text, at, word, .ASCII); end >= 0 {
			return end, true
		}
	}
	if end = fold_end(text, at, "no", .ASCII); end >= 0 && word_boundary(text, end) {
		return end, true
	}
	return at, false
}

// `\[+` and `\]+`
@(private = "file")
brackets_open :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = at
	for end < len(text) && text[end] == '[' {
		end += 1
	}
	return end, end > at
}

@(private = "file")
brackets_close :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = at
	for end < len(text) && text[end] == ']' {
		end += 1
	}
	return end, end > at
}

// `[A-Za-z0-9_-]`
@(private = "file")
is_bare_key :: #force_inline proc "contextless" (b: u8) -> bool {
	return is_word(b) || b == '-'
}

// `(?=\s*=\s*[^#\s])`: what is after a key.
@(private = "file")
after_key :: proc(text: string, at: int) -> bool {
	i := skip_spaces(text, at)
	if i >= len(text) || text[i] != '=' {
		return false
	}
	i = skip_spaces(text, i + 1)
	return i < len(text) && text[i] != '#'
}

// The places where a key at a place can end, added to `ends` in the
// order in which the expression tries them:
// `(?:[A-Za-z0-9_-]+|"(\"|[^"])*"|'[^']*')`. A key in double quotes can
// end at more than one place: a quote after a backslash is in the key
// when the rest matches so, and the end of the key when not; the last
// end is tried first.
@(private = "file")
key_ends :: proc(text: string, at: int, ends: ^[dynamic]int, m: ^Match) {
	if at >= len(text) {
		return
	}
	switch {
	case is_bare_key(text[at]):
		// All the characters: what is after a key is not one of them.
		end := at + 1
		for end < len(text) && is_bare_key(text[end]) {
			end += 1
		}
		append(ends, end)
	case text[at] == '"':
		// The quotes after a backslash, and the first quote with none.
		first := len(ends)
		i := at + 1
		for i < len(text) && text[i] != '"' {
			if text[i] == '\\' && i + 1 < len(text) && text[i + 1] == '"' {
				append(ends, i + 2)
				i += 2
			} else {
				i += 1
			}
		}
		m.work += i - at
		if i < len(text) {
			append(ends, i + 1)
		}
		for l, r := first, len(ends) - 1; l < r; l, r = l + 1, r - 1 {
			ends[l], ends[r] = ends[r], ends[l]
		}
	case text[at] == '\'':
		i := at + 1
		for i < len(text) && text[i] != '\'' {
			i += 1
		}
		if i < len(text) {
			append(ends, i + 1)
		} else {
			m.work += i - at
		}
	}
}

// A key at a place, then `(\s*\.\s*` a key `)*(?=\s*=\s*[^#\s])`: more
// keys with dots between first, and then fewer; and of the ends of a key
// the next one when the rest does not match after one. The keys that are
// open are a stack, so that a text of many keys needs no deep calls.
@(private = "file")
keys_match :: proc(text: string, at: int, m: ^Match, far: ^int = nil) -> (end: int, ok: bool) {
	// A key that is open: its ends are `ends[first:last]`, and
	// `ends[current]` is tried now; `further` when the keys after that end
	// were tried.
	Open_Key :: struct {
		first, last, current: int,
		further:              bool,
	}
	ends := make([dynamic]int, context.temp_allocator)
	open := make([dynamic]Open_Key, context.temp_allocator)
	defer delete(ends)
	defer delete(open)
	key_ends(text, at, &ends, m)
	if len(ends) == 0 {
		return at, false
	}
	append(&open, Open_Key{first = 0, last = len(ends)})
	// The steps are counted: keys in quotes that can each end at two
	// places make the number of ways grow fast, and then there is no
	// match.
	steps := 0
	for len(open) > 0 {
		steps += 1
		if steps > len(text) + 1024 {
			m.work += steps
			return at, false
		}
		key := &open[len(open) - 1]
		here := ends[key.current]
		if far != nil {
			far^ = max(far^, here)
		}
		if !key.further {
			key.further = true
			if dot := skip_spaces(text, here); dot < len(text) && text[dot] == '.' {
				first := len(ends)
				key_ends(text, skip_spaces(text, dot + 1), &ends, m)
				if len(ends) > first {
					append(&open, Open_Key{first = first, last = len(ends), current = first})
					continue
				}
			}
		}
		if after_key(text, here) {
			return here, true
		}
		key.current += 1
		key.further = false
		if key.current >= key.last {
			resize(&ends, key.first)
			pop(&open)
		}
	}
	m.work += steps
	return at, false
}

// `DOTTED_KEY`: keys with dots between, before "=" and a value. A bare
// key is tried at each of its characters, with the same answer for each
// (what is after the key), which is kept for the key.
@(private = "file")
dotted_key :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_bare_key(text[at]) {
		return keys_match(text, at, m)
	}
	owner := rawptr(dotted_key)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	key := at
	for key < len(text) && is_bare_key(text[key]) {
		key += 1
	}
	far := key
	end, ok = keys_match(text, at, m, &far)
	if !ok {
		// With no match from here, there is none from a bare key further
		// in these keys: each place where its keys can end is one of the
		// places that were tried. Up to the first quote, where keys can
		// end at other places.
		for i in key ..< far {
			if text[i] == '"' || text[i] == '\'' {
				far = i
				break
			}
		}
		key = max(key, far)
	}
	memo_set(m, owner, text, at, key, end, ok)
	return ok ? end : at, ok
}

ini :: proc(shared: ^Common) -> ^Mode {
	NUMBERS := mode(
		{
			scope = {.Number},
			variants = variants(
				{begin = {match = underscore_number, first = set("+\\-\\d")}},
				{begin = {match = number_re, before = .Word, first = set("\\d")}},
			),
		},
	)
	COMMENTS := COMMENT(Pattern{}, Pattern{})
	COMMENTS.variants = variants({begin = lit(";"), end = LINE_END}, {begin = lit("#"), end = LINE_END})
	VARIABLES := mode(
		{
			scope = {.Variable},
			variants = variants(
				{begin = {match = variable_name, first = set("$")}},
				{begin = {match = variable_braces, first = set("$"), groups = 1}},
			),
		},
	)
	LITERALS := mode({scope = {.Literal}, begin = {match = literal_match, first = set("otfyn")}})
	STRINGS := mode(
		{
			scope = {.String},
			contains = list(shared.BACKSLASH_ESCAPE),
			variants = variants(
				{begin = lit("'''"), end = lit("'''")},
				{begin = lit(`"""`), end = lit(`"""`)},
				{begin = lit(`"`), end = lit(`"`)},
				{begin = lit("'"), end = lit("'")},
			),
		},
	)
	ARRAY := mode({begin = lit("["), end = lit("]")})
	ARRAY.contains = list(COMMENTS, LITERALS, VARIABLES, STRINGS, NUMBERS, SELF)

	return mode(
		{
			case_insensitive = true,
			illegal = {match = not_space, first = ANY},
			contains = list(
				COMMENTS,
				mode({scope = {.Section}, begin = {match = brackets_open, first = set("[")}, end = {match = brackets_close, first = set("]")}}),
				mode(
					{
						begin = {match = dotted_key, first = set("A-Za-z0-9_\\-\"'")},
						scope = {.Attr},
						starts = mode({end = LINE_END, contains = list(COMMENTS, ARRAY, LITERALS, VARIABLES, STRINGS, NUMBERS)}),
					},
				),
			),
		},
	)
}

// The grammar of plain text (`src/languages/plaintext.js`): no mode, so
// no color.
plaintext :: proc(shared: ^Common) -> ^Mode {
	return mode({})
}
