// The grammar of Rust: a port of `src/languages/rust.js` of the
// upstream.
package syntax

@(private = "file")
KEYWORDS := [?]string {
	"abstract", "as", "async", "await", "become", "box", "break", "const", "continue", "crate", "do",
	"dyn", "else", "enum", "extern", "false", "final", "fn", "for", "if", "impl", "in", "let", "loop",
	"macro", "match", "mod", "move", "mut", "override", "priv", "pub", "raw", "ref", "return", "self",
	"Self", "static", "struct", "super", "trait", "true", "try", "type", "typeof", "union", "unsafe",
	"unsized", "use", "virtual", "where", "while", "yield",
}

@(private = "file")
LITERALS := [?]string {
	"true", "false", "Some", "None", "Ok", "Err",
}

@(private = "file")
BUILTINS := [?]string {
	"drop ", "Copy", "Send", "Sized", "Sync", "Drop", "Fn", "FnMut", "FnOnce", "ToOwned", "Clone",
	"Debug", "PartialEq", "PartialOrd", "Eq", "Ord", "AsRef", "AsMut", "Into", "From", "Default",
	"Iterator", "Extend", "IntoIterator", "DoubleEndedIterator", "ExactSizeIterator",
	"SliceConcatExt", "ToString", "assert!", "assert_eq!", "bitflags!", "bytes!", "cfg!", "col!",
	"concat!", "concat_idents!", "debug_assert!", "debug_assert_eq!", "env!", "eprintln!", "panic!",
	"file!", "format!", "format_args!", "include_bytes!", "include_str!", "line!", "local_data_key!",
	"module_path!", "option_env!", "print!", "println!", "select!", "stringify!", "try!",
	"unimplemented!", "unreachable!", "vec!", "write!", "writeln!", "macro_rules!", "assert_ne!",
	"debug_assert_ne!",
}

@(private = "file")
TYPES := [?]string {
	"i8", "i16", "i32", "i64", "i128", "isize", "u8", "u16", "u32", "u64", "u128", "usize", "f16",
	"f32", "f64", "f128", "str", "char", "bool", "Box", "Option", "Result", "String", "Vec",
}

// `(r#)?` and then the `UNDERSCORE_IDENT_RE` of the shared modes, or
// with `letter` their `IDENT_RE`: a name, which can be a raw identifier.
// Where it ends; -1 for none.
@(private = "file")
name_end :: proc "contextless" (text: string, at: int, letter := false) -> int {
	plain :: #force_inline proc "contextless" (text: string, at: int, letter: bool) -> int {
		return letter ? ident_re_end(text, at) : underscore_ident_re_end(text, at)
	}
	if has_at(text, at, "r#") {
		if end := plain(text, at + 2, letter); end >= 0 {
			return end
		}
	}
	return plain(text, at, letter)
}

// `\b(?!(?:let|for|while|if|else|match)\b)` `IDENT_RE` `(?=\s*\()`: the
// name of a function that is called.
@(private = "file")
function_invoke :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_letter(text[at]) || !word_boundary(text, at) {
		return at, false
	}
	for word in ([?]string{"let", "for", "while", "if", "else", "match"}) {
		if has_at(text, at, word) && word_boundary(text, at + len(word)) {
			return at, false
		}
	}
	end = name_end(text, at, true)
	paren := skip_spaces(text, end)
	if paren >= len(text) || text[paren] != '(' {
		m.work += paren - end
		return at, false
	}
	return end, true
}

// `NUMBER_SUFFIX`: `([ui](8|16|32|64|128|size)|f(16|32|64|128))?`, from
// a place: where it ends (the place itself with no suffix).
@(private = "file")
number_suffix_end :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return at
	}
	switch text[at] {
	case 'u', 'i':
		for size in ([?]string{"8", "16", "32", "64", "128", "size"}) {
			if has_at(text, at + 1, size) {
				return at + 1 + len(size)
			}
		}
	case 'f':
		for size in ([?]string{"16", "32", "64", "128"}) {
			if has_at(text, at + 1, size) {
				return at + 1 + len(size)
			}
		}
	}
	return at
}

// `\b0b([01_]+)`, `\b0o([0-7_]+)` and `\b0x([A-Fa-f0-9_]+)`, each with
// `NUMBER_SUFFIX`; the letter of the base is the word of the pattern.
@(private = "file")
number_based :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	letter := m.pattern.words[0][0]
	if at + 2 >= len(text) || text[at] != '0' || text[at + 1] != letter || !word_boundary(text, at) {
		return at, false
	}
	end = digits_and_marks_end(text, at + 2, digits_of_letter(letter))
	if end == at + 2 {
		return at, false
	}
	m.groups[1] = {at + 2, end}
	return number_suffix_end(text, end), true
}

// `\b(\d[\d_]*(\.[0-9_]+)?([eE][+-]?[0-9_]+)?)` and `NUMBER_SUFFIX`
@(private = "file")
number_decimal :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_digit(text[at]) || !word_boundary(text, at) {
		return at, false
	}
	digits :: proc "contextless" (text: string, at: int) -> int {
		return digits_and_marks_end(text, at, .Decimal)
	}
	end = digits(text, at + 1)
	if end < len(text) && text[end] == '.' {
		if fraction := digits(text, end + 1); fraction > end + 1 {
			end = fraction
		}
	}
	if end < len(text) && (text[end] == 'e' || text[end] == 'E') {
		exponent := end + 1
		if exponent < len(text) && (text[exponent] == '+' || text[exponent] == '-') {
			exponent += 1
		}
		if last := digits(text, exponent); last > exponent {
			end = last
		}
	}
	m.groups[1] = {at, end}
	return number_suffix_end(text, end), true
}

// `b?"` and `b?'`: the quote of the pattern, with a "b" before it or
// with none.
@(private = "file")
byte_quote :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	quote := m.pattern.words[0]
	if at < len(text) && text[at] == 'b' && has_at(text, at + 1, quote) {
		return at + 2, true
	}
	if has_at(text, at, quote) {
		return at + 1, true
	}
	return at, false
}

// `'[a-zA-Z_][a-zA-Z0-9_]*(?!')`: a lifetime. The negative look ahead
// is to avoid matching `'a'`; a name of two characters or more before a
// quote gives its last character back, and is a lifetime then.
@(private = "file")
lifetime :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '\'' || !(is_letter(text[at + 1]) || text[at + 1] == '_') {
		return at, false
	}
	end = word_end(text, at + 2)
	if end < len(text) && text[end] == '\'' {
		end -= 1
		if end < at + 2 {
			return at, false
		}
	}
	return end, true
}

// `b?r(#*)"(.|\n)*?"\1(?!#)`: a raw string, to the first quote that has
// the number signs of the start after it, and no more of them. The text
// of it has no end of a line other than the line feed.
@(private = "file")
raw_string :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	start := at
	if start < len(text) && text[start] == 'b' {
		start += 1
	}
	if start >= len(text) || text[start] != 'r' {
		return at, false
	}
	quote := start + 1
	for quote < len(text) && text[quote] == '#' {
		quote += 1
	}
	signs := quote - start - 1
	if quote >= len(text) || text[quote] != '"' {
		return at, false
	}
	// A text with no end for a start has none for a later start with as
	// many number signs in the part that was read, and that answer is
	// kept: a line of starts with no end is read one time.
	owner := rawptr(raw_string)
	if kept, _, known := memo_get(m, owner, text, quote); known && kept == signs {
		return at, false
	}
	i := quote + 1
	for i < len(text) {
		if text[i] == '"' {
			after := i + 1
			for after < len(text) && after - i - 1 < signs && text[after] == '#' {
				after += 1
			}
			if after - i - 1 == signs && !(after < len(text) && text[after] == '#') {
				m.groups[1] = {start + 1, quote}
				return after, true
			}
			i += 1
			continue
		}
		if text[i] != '\n' && line_end_length(text, i) > 0 {
			break
		}
		i += 1
	}
	// The work of the look is counted low, as it only compares bytes.
	m.work += (i - at) / 16
	memo_set(m, owner, text, quote, i, signs, false)
	return at, false
}

// `\\('|"|\\|\w|x\w{2}|u\w{4}|U\w{8})`: a backslash and a quote, a
// backslash or a word character. (The longer choices of the expression
// come after `\w`, which takes their first letter.)
@(private = "file")
char_escape :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '\\' {
		return at, false
	}
	b := text[at + 1]
	if b == '\'' || b == '"' || b == '\\' || is_word(b) {
		m.groups[1] = {at + 1, at + 2}
		return at + 2, true
	}
	return at, false
}

// A word, white space, and a name: the lists `[/fn/, /\s+/, UNDERSCORE_IDENT_RE]`,
// `[/type/, /\s+/, UNDERSCORE_IDENT_RE]` and
// `[/(?:trait|enum|struct|union|impl|for)/, /\s+/, UNDERSCORE_IDENT_RE]`;
// the words of the pattern are the words.
@(private = "file")
word_and_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	for word in m.pattern.words {
		if !has_at(text, at, word) {
			continue
		}
		// The name is read only after white space: the word is tried at
		// each place of a line of the word with nothing between ("fnfnfn"),
		// and the rest of that line is no name of it.
		name := skip_spaces(text, at + len(word))
		if name == at + len(word) {
			continue
		}
		end = name_end(text, name)
		if end < 0 {
			continue
		}
		m.groups[1] = {at, at + len(word)}
		m.groups[2] = {at + len(word), name}
		m.groups[3] = {name, end}
		return end, true
	}
	return at, false
}

// The list `[/\bsafe/, /\s+/, /extern/]`
@(private = "file")
safe_extern :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "safe") || !word_boundary(text, at) {
		return at, false
	}
	extern := skip_spaces(text, at + 4)
	if extern == at + 4 || !has_at(text, extern, "extern") {
		return at, false
	}
	m.groups[1] = {at, at + 4}
	m.groups[2] = {at + 4, extern}
	m.groups[3] = {extern, extern + 6}
	return extern + 6, true
}

// `#!?\[`
@(private = "file")
attribute_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if has_at(text, at, "#[") {
		return at + 2, true
	}
	if has_at(text, at, "#![") {
		return at + 3, true
	}
	return at, false
}

// The list `[/let/, /\s+/, /(?:mut\s+)?/, UNDERSCORE_IDENT_RE]`: with
// "mut" first, and then with a name alone (which can be "mut").
@(private = "file")
let_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "let") {
		return at, false
	}
	name := skip_spaces(text, at + 3)
	if name == at + 3 {
		return at, false
	}
	after_mut := name
	end = -1
	if has_at(text, name, "mut") {
		if after := skip_spaces(text, name + 3); after > name + 3 {
			if end = name_end(text, after); end >= 0 {
				after_mut = after
			}
		}
	}
	if end < 0 {
		end = name_end(text, name)
		if end < 0 {
			return at, false
		}
	}
	m.groups[1] = {at, at + 3}
	m.groups[2] = {at + 3, name}
	m.groups[3] = {name, after_mut}
	m.groups[4] = {after_mut, end}
	return end, true
}

// The list `[/for/, /\s+/, UNDERSCORE_IDENT_RE, /\s+/, /in/]`
@(private = "file")
for_in :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "for") {
		return at, false
	}
	// The name is read only after white space, as in `word_and_name`.
	name := skip_spaces(text, at + 3)
	if name == at + 3 {
		return at, false
	}
	name_last := name_end(text, name)
	if name_last < 0 {
		return at, false
	}
	word := skip_spaces(text, name_last)
	if word == name_last || !has_at(text, word, "in") {
		return at, false
	}
	m.groups[1] = {at, at + 3}
	m.groups[2] = {at + 3, name}
	m.groups[3] = {name, name_last}
	m.groups[4] = {name_last, word}
	m.groups[5] = {word, word + 2}
	return word + 2, true
}

// The `IDENT_RE` of the shared modes and `!?`: what a keyword can be.
@(private = "file")
keyword_pattern :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end, ok = ident_re(text, at, m)
	if ok && end < len(text) && text[end] == '!' {
		end += 1
	}
	return
}

rust :: proc(shared: ^Common) -> ^Mode {
	FUNCTION_INVOKE := mode({scope = {.Title, .Function_, .Invoke__}, begin = {match = function_invoke, before = .Word, first = set("a-zA-Z")}})
	block_comment := COMMENT(lit("/*"), lit("*/"))
	block_comment.contains = concat(list(SELF), block_comment.contains)
	return mode(
		{
			keywords = keywords(
				{scope = {.Type}, words = TYPES[:]},
				{scope = {.Keyword}, words = KEYWORDS[:]},
				{scope = {.Literal}, words = LITERALS[:]},
				{scope = {.Built_In}, words = BUILTINS[:]},
				pattern = {match = keyword_pattern, first = set("a-zA-Z")},
			),
			illegal = lit("</"),
			contains = list(
				shared.C_LINE_COMMENT_MODE,
				block_comment,
				// The `QUOTE_STRING_MODE` of the shared modes with the start
				// `b?"` and with no `illegal`: a string can go on to the next
				// lines.
				mode(
					{
						scope = {.String},
						begin = {match = byte_quote, first = set("b\""), words = one(`"`)},
						end = lit(`"`),
						contains = list(shared.BACKSLASH_ESCAPE),
					},
				),
				mode({scope = {.Symbol}, begin = {match = lifetime, first = set("'")}}),
				mode(
					{
						scope = {.String},
						variants = variants(
							{begin = {match = raw_string, first = set("br"), groups = 2}},
							{
								begin = {match = byte_quote, first = set("b'"), words = one("'")},
								end = lit("'"),
								contains = list(mode({scope = {.Char, .Escape_}, begin = {match = char_escape, first = set("\\\\"), groups = 1}})),
							},
						),
					},
				),
				mode(
					{
						scope = {.Number},
						variants = variants(
							{begin = {match = number_based, first = set("0"), words = one("b"), groups = 5}},
							{begin = {match = number_based, first = set("0"), words = one("o"), groups = 5}},
							{begin = {match = number_based, first = set("0"), words = one("x"), groups = 5}},
							{begin = {match = number_decimal, before = .Word, first = set("\\d"), groups = 7}},
						),
					},
				),
				mode({begin = {match = safe_extern, before = .Word, first = set("s"), groups = 3}, begin_scopes = scopes({.Keyword}, {}, {.Keyword})}),
				mode(
					{
						begin = {match = word_and_name, first = set("f"), words = one("fn"), groups = 3},
						begin_scopes = scopes({.Keyword}, {}, {.Title, .Function_}),
					},
				),
				mode(
					{
						scope = {.Meta},
						begin = {match = attribute_begin, first = set("#")},
						end = lit("]"),
						contains = list(mode({scope = {.String}, begin = lit(`"`), end = lit(`"`), contains = list(shared.BACKSLASH_ESCAPE)})),
					},
				),
				mode({begin = {match = let_name, first = set("l"), groups = 4}, begin_scopes = scopes({.Keyword}, {}, {.Keyword}, {.Variable})}),
				// must come before impl/for rule later
				mode({begin = {match = for_in, first = set("f"), groups = 5}, begin_scopes = scopes({.Keyword}, {}, {.Variable}, {}, {.Keyword})}),
				mode(
					{
						begin = {match = word_and_name, first = set("t"), words = one("type"), groups = 3},
						begin_scopes = scopes({.Keyword}, {}, {.Title, .Class_}),
					},
				),
				mode(
					{
						begin = {
							match = word_and_name,
							first = set("tesuif"),
							words = words("trait", "enum", "struct", "union", "impl", "for"),
							groups = 3,
						},
						begin_scopes = scopes({.Keyword}, {}, {.Title, .Class_}),
					},
				),
				mode(
					{
						begin = {match = c_scope_begin, first = set("a-zA-Z")},
						keywords = keywords(
							{scope = {.Keyword}, words = words("Self")},
							{scope = {.Built_In}, words = BUILTINS[:]},
							{scope = {.Type}, words = TYPES[:]},
						),
					},
				),
				mode({scope = {.Punctuation}, begin = lit("->")}),
				FUNCTION_INVOKE,
			),
		},
	)
}
