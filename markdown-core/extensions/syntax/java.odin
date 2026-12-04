// The grammar of Java: a port of `src/languages/java.js` of the
// upstream.
package syntax

@(private = "file")
MAIN_KEYWORDS := [?]string {
	"synchronized", "abstract", "private", "var", "static", "if", "const ", "for", "while", "strictfp",
	"finally", "protected", "import", "native", "final", "void", "enum", "else", "break", "transient",
	"catch", "instanceof", "volatile", "case", "assert", "package", "default", "public", "try",
	"switch", "continue", "throws", "protected", "public", "private", "module", "requires", "exports",
	"do", "sealed", "yield", "permits", "goto", "when",
}

@(private = "file")
BUILT_INS := [?]string{"super", "this"}

@(private = "file")
LITERALS := [?]string{"false", "true", "null"}

@(private = "file")
TYPES := [?]string{"char", "boolean", "long", "float", "int", "byte", "short", "double"}

// A character of `JAVA_IDENT_RE` at a place: `[À-ʸa-zA-Z_$]`,
// and with `later` a digit too. Its length in bytes; 0 for none.
@(private = "file")
ident_char :: #force_inline proc "contextless" (text: string, at: int, later: bool) -> int {
	if at >= len(text) {
		return 0
	}
	b := text[at]
	if b < 0x80 {
		return is_letter(b) || b == '_' || b == '$' || (later && is_digit(b)) ? 1 : 0
	}
	// U+00C0 to U+02B8 are characters of two bytes.
	if b >= 0xc3 && b <= 0xca && at + 1 < len(text) && text[at + 1] & 0xc0 == 0x80 {
		r := rune(b & 0x1f) << 6 | rune(text[at + 1] & 0x3f)
		return r <= 0x2b8 ? 2 : 0
	}
	return 0
}

// `JAVA_IDENT_RE`: `[À-ʸa-zA-Z_$][À-ʸa-zA-Z_$0-9]*`,
// a Java identifier consisting of letters, digits, underscore or dollar
// sign, not beginning with a digit. Where it ends; -1 for none. The
// expressions never give a character of it back: what comes after it in
// each of them is no character of an identifier.
@(private = "file")
ident_end :: proc "contextless" (text: string, at: int) -> int {
	n := ident_char(text, at, false)
	if n == 0 {
		return -1
	}
	end := at + n
	for {
		n = ident_char(text, end, true)
		if n == 0 {
			return end
		}
		end += n
	}
}

// `ARRAY_BRACKETS_OPTIONAL_RE`: `(?:(?:\s*\[\s*])+)?`, optional 1..n
// pairs of square brackets identifying an array type. Where it ends.
@(private = "file")
array_brackets_end :: proc "contextless" (text: string, at: int) -> int {
	end := at
	for {
		open := skip_spaces(text, end)
		if open >= len(text) || text[open] != '[' {
			return end
		}
		close := skip_spaces(text, open + 1)
		if close >= len(text) || text[close] != ']' {
			return end
		}
		end = close + 1
	}
}

// `SIMPLE_TYPE_RE`: a simple Java type: a type name, optionally followed
// by type arguments (when `depth` is not 0) and/or array brackets. Where
// it ends; -1 for none.
@(private = "file")
simple_type_end :: proc "contextless" (text: string, at: int, depth: int) -> int {
	end := ident_end(text, at)
	if end < 0 {
		return -1
	}
	if depth > 0 {
		end = type_args_end(text, end, depth - 1)
	}
	return array_brackets_end(text, end)
}

// `TYPE_ARG_RE`: a Java type argument, consisting of a wildcard or
// simple type; the wildcard (`WILDCARD_TYPE_RE`,
// `\?(?:\s+(?:extends|super)\s+` a simple type `)?`) is bounded
// (? extends Number) or unbounded (?). Where it ends; -1 for none.
@(private = "file")
type_arg_end :: proc "contextless" (text: string, at: int, depth: int) -> int {
	if at >= len(text) || text[at] != '?' {
		return simple_type_end(text, at, depth)
	}
	word := skip_spaces(text, at + 1)
	if word > at + 1 {
		for bound in ([?]string{"extends", "super"}) {
			if !has_at(text, word, bound) {
				continue
			}
			type := skip_spaces(text, word + len(bound))
			if type == word + len(bound) {
				continue
			}
			if end := simple_type_end(text, type, depth); end >= 0 {
				return end
			}
		}
	}
	return at + 1
}

// `TYPE_ARGS_OPTIONAL_RE`: optional generic type arguments in angle
// brackets, `(?:\s*<\s*` an argument `(?:\s*,\s*` an argument `)*\s*>)?`,
// with up to 2 levels of nested type arguments (`depth` is the number of
// levels that an argument can have in it). Where it ends: the place
// itself with no arguments.
//
// The expression has one way at most to read a text: each choice in it
// is told by the next character that is no white space. So when the
// arguments do not fit, none of what comes after them in an expression
// fits at the "<" either.
@(private = "file")
type_args_end :: proc "contextless" (text: string, at: int, depth: int) -> int {
	open := skip_spaces(text, at)
	if open >= len(text) || text[open] != '<' {
		return at
	}
	arg := skip_spaces(text, open + 1)
	for {
		end := type_arg_end(text, arg, depth)
		if end < 0 {
			return at
		}
		next := skip_spaces(text, end)
		if next >= len(text) {
			return at
		}
		switch text[next] {
		case ',':
			arg = skip_spaces(text, next + 1)
		case '>':
			return next + 1
		case:
			return at
		}
	}
}

// The start of the two lists below: `JAVA_IDENT_RE`, then
// `TYPE_ARGS_OPTIONAL_RE`, `ARRAY_BRACKETS_OPTIONAL_RE` and `\s+` as one
// piece, then `JAVA_IDENT_RE`: a type and a name. The ends of the three
// pieces.
@(private = "file")
type_and_name :: proc "contextless" (text: string, at: int) -> (type, space, name: int, ok: bool) {
	type = ident_end(text, at)
	if type < 0 {
		return 0, 0, 0, false
	}
	brackets := array_brackets_end(text, type_args_end(text, type, 2))
	space = skip_spaces(text, brackets)
	if space == brackets {
		return type, 0, 0, false
	}
	name = ident_end(text, space)
	return type, space, name, name >= 0
}

// The list `[JAVA_IDENT_RE, TYPE_ARGS_OPTIONAL_RE ARRAY_BRACKETS_OPTIONAL_RE \s+,
// JAVA_IDENT_RE, ARRAY_BRACKETS_OPTIONAL_RE, /\s*/, /=(?!=)/]`: a
// variable with its type and its first value. No match at a place of an
// identifier is no match at each place after it in the identifier, which
// is kept.
@(private = "file")
variable_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	owner := rawptr(variable_begin)
	if _, _, known := memo_get(m, owner, text, at); known {
		return at, false
	}
	type, space, name, found := type_and_name(text, at)
	if found {
		brackets := array_brackets_end(text, name)
		sign := skip_spaces(text, brackets)
		if sign < len(text) && text[sign] == '=' && !(sign + 1 < len(text) && text[sign + 1] == '=') {
			m.groups[1] = {at, type}
			m.groups[2] = {type, space}
			m.groups[3] = {space, name}
			m.groups[4] = {name, brackets}
			m.groups[5] = {brackets, sign}
			m.groups[6] = {sign, sign + 1}
			return sign + 1, true
		}
	}
	if type > at {
		memo_set(m, owner, text, at, type, at, false)
	}
	return at, false
}

// The list `[JAVA_IDENT_RE, TYPE_ARGS_OPTIONAL_RE ARRAY_BRACKETS_OPTIONAL_RE \s+,
// JAVA_IDENT_RE, /\s*(?=\()/]`: a method with the type that it gives.
@(private = "file")
method_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	owner := rawptr(method_begin)
	if _, _, known := memo_get(m, owner, text, at); known {
		return at, false
	}
	type, space, name, found := type_and_name(text, at)
	if found {
		paren := skip_spaces(text, name)
		if paren < len(text) && text[paren] == '(' {
			m.groups[1] = {at, type}
			m.groups[2] = {type, space}
			m.groups[3] = {space, name}
			m.groups[4] = {name, paren}
			return paren, true
		}
	}
	if type > at {
		memo_set(m, owner, text, at, type, at, false)
	}
	return at, false
}

// One of some words, `\s+`, and `JAVA_IDENT_RE`, as three pieces.
@(private = "file")
word_and_name :: proc "contextless" (text: string, at: int, words: []string, m: ^Match) -> (end: int, ok: bool) {
	for word in words {
		if !has_at(text, at, word) {
			continue
		}
		name := skip_spaces(text, at + len(word))
		if name == at + len(word) {
			continue
		}
		end = ident_end(text, name)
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

// The list `[/\b(?:class|interface|enum|extends|implements|new)/, /\s+/, JAVA_IDENT_RE]`
@(private = "file")
class_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !word_boundary(text, at) {
		return at, false
	}
	return word_and_name(text, at, m.pattern.words, m)
}

// The list `[/record/, /\s+/, JAVA_IDENT_RE]`
@(private = "file")
record_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return word_and_name(text, at, m.pattern.words, m)
}

// `@` and `JAVA_IDENT_RE`
@(private = "file")
annotation_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	end = ident_end(text, at + 1)
	return end >= 0 ? end : at, end >= 0
}

// `\w+@`: eat up @'s in emails to prevent them to be recognized as
// doctags. The answer is the same at each character of a word, and it
// is kept for the word.
@(private = "file")
email_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_word(text[at]) {
		return at, false
	}
	owner := rawptr(email_begin)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	word := word_end(text, at + 1)
	ok = word < len(text) && text[word] == '@'
	end = word + 1
	memo_set(m, owner, text, at, word, end, ok)
	return ok ? end : at, ok
}

// `import java\.[a-z]+\.`
@(private = "file")
import_java :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "import java.") {
		return at, false
	}
	end = at + len("import java.")
	for end < len(text) && text[end] >= 'a' && text[end] <= 'z' {
		end += 1
	}
	if end == at + len("import java.") || end >= len(text) || text[end] != '.' {
		return at, false
	}
	return end + 1, true
}

java :: proc(shared: ^Common) -> ^Mode {
	// The first bytes of `JAVA_IDENT_RE`.
	IDENT_FIRST := set("a-zA-Z_$\\u")
	NUMBER := JAVA_NUMERIC()

	KEYWORDS := keywords(
		{scope = {.Keyword}, words = MAIN_KEYWORDS[:]},
		{scope = {.Literal}, words = LITERALS[:]},
		{scope = {.Type}, words = TYPES[:]},
		{scope = {.Built_In}, words = BUILT_INS[:]},
	)

	ANNOTATION := mode(
		{
			scope = {.Meta},
			begin = {match = annotation_begin, first = set("@")},
			contains = list(
				// allow nested () inside our annotation
				mode({begin = lit("("), end = lit(")"), contains = list(SELF)}),
			),
		},
	)
	PARAMS := mode(
		{
			scope = {.Params},
			begin = lit("("),
			end = lit(")"),
			keywords = KEYWORDS,
			contains = list(shared.C_BLOCK_COMMENT_MODE),
			flags = {.Ends_Parent},
		},
	)

	return mode(
		{
			keywords = KEYWORDS,
			illegal = {match = either_words, first = set("<#"), words = words("</", "#")},
			contains = list(
				COMMENT(
					lit("/**"),
					lit("*/"),
					mode({begin = {match = email_begin, first = set("\\w")}}),
					mode({scope = {.Doctag}, begin = {match = at_letters, first = set("@")}}),
				),
				// relevance boost
				mode({begin = {match = import_java, first = set("i")}, keywords = keywords({scope = {.Keyword}, words = words("import")})}),
				shared.C_LINE_COMMENT_MODE,
				shared.C_BLOCK_COMMENT_MODE,
				mode({scope = {.String}, begin = lit(`"""`), end = lit(`"""`), contains = list(shared.BACKSLASH_ESCAPE)}),
				shared.APOS_STRING_MODE,
				shared.QUOTE_STRING_MODE,
				mode(
					{
						begin = {
							match = class_begin, before = .Word,
							first = set("cein"),
							words = words("class", "interface", "enum", "extends", "implements", "new"),
							groups = 3,
						},
						begin_scopes = scopes({.Keyword}, {}, {.Title, .Class_}),
					},
				),
				// Exceptions for hyphenated keywords
				mode({scope = {.Keyword}, begin = lit("non-sealed")}),
				// Expression keywords prevent keyword-led expressions from being
				// recognized as variable or method declarations.
				mode({begin_keywords = "new throw return else yield assert"}),
				mode(
					{
						begin = {match = variable_begin, first = IDENT_FIRST, groups = 6},
						begin_scopes = scopes({.Type}, {}, {.Variable}, {}, {}, {.Operator}),
					},
				),
				mode(
					{
						begin = {match = record_begin, first = set("r"), words = one("record"), groups = 3},
						begin_scopes = scopes({.Keyword}, {}, {.Title, .Class_}),
						contains = list(PARAMS, shared.C_LINE_COMMENT_MODE, shared.C_BLOCK_COMMENT_MODE),
					},
				),
				mode(
					{
						begin = {match = method_begin, first = IDENT_FIRST, groups = 4},
						begin_scopes = scopes({.Type}, {}, {.Title, .Function_}, {}),
						keywords = KEYWORDS,
						contains = list(
							mode(
								{
									scope = {.Params},
									begin = lit("("),
									end = lit(")"),
									keywords = KEYWORDS,
									contains = list(ANNOTATION, shared.APOS_STRING_MODE, shared.QUOTE_STRING_MODE, NUMBER, shared.C_BLOCK_COMMENT_MODE),
								},
							),
							shared.C_LINE_COMMENT_MODE,
							shared.C_BLOCK_COMMENT_MODE,
						),
					},
				),
				NUMBER,
				ANNOTATION,
			),
		},
	)
}
