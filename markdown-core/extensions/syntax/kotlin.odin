// The grammar of Kotlin: a port of `src/languages/kotlin.js` of the
// upstream.
package syntax

@(private = "file")
KEYWORDS_KEYWORD := [?]string {
	"abstract", "as", "val", "var", "vararg", "get", "set", "class", "object", "open", "private",
	"protected", "public", "noinline", "crossinline", "dynamic", "final", "enum", "if", "else", "do",
	"while", "for", "when", "throw", "try", "catch", "finally", "import", "package", "is", "in", "fun",
	"override", "companion", "reified", "inline", "lateinit", "init", "interface", "annotation", "data",
	"sealed", "internal", "infix", "operator", "out", "by", "constructor", "super", "tailrec", "where",
	"const", "inner", "suspend", "typealias", "external", "expect", "actual",
}

@(private = "file")
KEYWORDS_BUILT_IN := [?]string{"Byte", "Short", "Char", "Int", "Long", "Boolean", "Float", "Double", "Void", "Unit", "Nothing"}

@(private = "file")
KEYWORDS_LITERAL := [?]string{"true", "false", "null"}

// `@\w+`
@(private = "file")
at_word :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '@' || !is_word(text[at + 1]) {
		return at, false
	}
	end = word_end(text, at + 2)
	return end, true
}

// `UNDERSCORE_IDENT_RE` and `@`: a label. No match at a place of a word
// is no match at each place after it in the word, which is kept.
@(private = "file")
label :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	owner := rawptr(label)
	if _, _, known := memo_get(m, owner, text, at); known {
		return at, false
	}
	end = underscore_ident_re_end(text, at)
	if end < 0 {
		return at, false
	}
	if end < len(text) && text[end] == '@' {
		return end + 1, true
	}
	memo_set(m, owner, text, at, end, at, false)
	return at, false
}

// `\$` and `UNDERSCORE_IDENT_RE`
@(private = "file")
variable :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '$' {
		return at, false
	}
	end = underscore_ident_re_end(text, at + 1)
	return end >= 0 ? end : at, end >= 0
}

// `"""(?=[^"])`: three quotes with a character after them that is no
// quote.
@(private = "file")
raw_string_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, `"""`) || at + 3 >= len(text) || text[at + 3] == '"' {
		return at, false
	}
	return at + 3, true
}

@(private = "file")
USE_SITES := [?]string{"file", "property", "field", "get", "set", "receiver", "param", "setparam", "delegate"}

// `@(?:file|property|field|get|set|receiver|param|setparam|delegate)\s*:(?:\s*`
// `UNDERSCORE_IDENT_RE` `)?`. When there is no colon after a word, the
// next word is tried, as the expression does.
@(private = "file")
annotation_use_site :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	for site in USE_SITES {
		if !has_at(text, at + 1, site) {
			continue
		}
		colon := skip_spaces(text, at + 1 + len(site))
		if colon >= len(text) || text[colon] != ':' {
			continue
		}
		if name := underscore_ident_re_end(text, skip_spaces(text, colon + 1)); name >= 0 {
			return name, true
		}
		return colon + 1, true
	}
	return at, false
}

// `@` and `UNDERSCORE_IDENT_RE`
@(private = "file")
annotation :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	end = underscore_ident_re_end(text, at + 1)
	return end >= 0 ? end : at, end >= 0
}

// `UNDERSCORE_IDENT_RE` and `\s*\(`: the name of a function. No match
// at a place of a word is no match at each place after it in the word,
// which is kept.
@(private = "file")
function_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	owner := rawptr(function_name)
	if _, _, known := memo_get(m, owner, text, at); known {
		return at, false
	}
	name := underscore_ident_re_end(text, at)
	if name < 0 {
		return at, false
	}
	paren := skip_spaces(text, name)
	if paren < len(text) && text[paren] == '(' {
		return paren + 1, true
	}
	memo_set(m, owner, text, at, name, at, false)
	return at, false
}

// `[(]|$` and `[:\{(]|$`: one of the bytes of the word of the pattern,
// or the end of a line.
@(private = "file")
one_of_or_line_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if end, ok = one_of_match(text, at, m); ok {
		return
	}
	return at, at_line_end(text, at)
}

// The list `[/class|interface|trait/, /\s+/, UNDERSCORE_IDENT_RE]`
@(private = "file")
class_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	for word in ([?]string{"class", "interface", "trait"}) {
		if !has_at(text, at, word) {
			continue
		}
		name := skip_spaces(text, at + len(word))
		if name == at + len(word) {
			continue
		}
		end = underscore_ident_re_end(text, name)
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

// `[,:]\s*`
@(private = "file")
supertype_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || (text[at] != ',' && text[at] != ':') {
		return at, false
	}
	return skip_spaces(text, at + 1), true
}

// `[<\(,){\s]|$`
@(private = "file")
supertype_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, true
	}
	switch text[at] {
	case '<', '(', ',', ')', '{':
		return at + 1, true
	}
	if n := space_length(text, at); n > 0 {
		return at + n, true
	}
	return at, false
}

// `^#!/usr/bin/env`
@(private = "file")
shebang :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "#!/usr/bin/env") || !at_line_start(text, at) {
		return at, false
	}
	return at + len("#!/usr/bin/env"), true
}

kotlin :: proc(shared: ^Common) -> ^Mode {
	IDENT_FIRST := set("a-zA-Z_")

	KEYWORDS := keywords(
		{scope = {.Keyword}, words = KEYWORDS_KEYWORD[:]},
		{scope = {.Built_In}, words = KEYWORDS_BUILT_IN[:]},
		{scope = {.Literal}, words = KEYWORDS_LITERAL[:]},
	)
	KEYWORDS_WITH_LABEL := mode(
		{
			scope = {.Keyword},
			begin = bounded(words("break", "continue", "return", "this")),
			starts = mode({contains = list(mode({scope = {.Symbol}, begin = {match = at_word, first = set("@")}}))}),
		},
	)
	LABEL := mode({scope = {.Symbol}, begin = {match = label, first = IDENT_FIRST}})

	// for string templates
	SUBST := mode({scope = {.Subst}, begin = lit("${"), end = lit("}")})
	VARIABLE := mode({scope = {.Variable}, begin = {match = variable, first = set("$")}})
	STRING := mode(
		{
			scope = {.String},
			variants = variants(
				{begin = lit(`"""`), end = {match = raw_string_end, first = set(`"`)}, contains = list(VARIABLE, SUBST)},
				// Can't use built-in modes easily, as we want to use STRING in the meta
				// context as 'meta-string' and there's no syntax to remove explicitly set
				// classNames in built-in modes.
				{begin = lit("'"), end = lit("'"), illegal = lit("\n"), contains = list(shared.BACKSLASH_ESCAPE)},
				{begin = lit(`"`), end = lit(`"`), illegal = lit("\n"), contains = list(shared.BACKSLASH_ESCAPE, VARIABLE, SUBST)},
			),
		},
	)
	SUBST.contains = list(shared.C_NUMBER_MODE, STRING)

	ANNOTATION_USE_SITE := mode({scope = {.Meta}, begin = {match = annotation_use_site, first = set("@")}})
	ANNOTATION := mode(
		{
			scope = {.Meta},
			begin = {match = annotation, first = set("@")},
			contains = list(mode({begin = lit("("), end = lit(")"), contains = list(mode(inherit(STRING^, {scope = {.String}})), SELF)})),
		},
	)

	// https://kotlinlang.org/docs/reference/whatsnew11.html#underscores-in-numeric-literals
	// According to the doc above, the number mode of kotlin is the same as java 8,
	// so the code below is copied from java.js
	KOTLIN_NUMBER_MODE := JAVA_NUMERIC()
	KOTLIN_NESTED_COMMENT := COMMENT(lit("/*"), lit("*/"), shared.C_BLOCK_COMMENT_MODE)
	KOTLIN_PAREN_TYPE := mode(
		{
			variants = variants(
				{scope = {.Type}, begin = {match = underscore_ident_re, first = IDENT_FIRST}},
				{begin = lit("("), end = lit(")")}, // its `contains` is defined later
			),
		},
	)
	KOTLIN_PAREN_TYPE.variants[1].contains = list(KOTLIN_PAREN_TYPE)

	return mode(
		{
			keywords = KEYWORDS,
			contains = list(
				COMMENT(lit("/**"), lit("*/"), mode({scope = {.Doctag}, begin = {match = at_letters, first = set("@")}})),
				shared.C_LINE_COMMENT_MODE,
				KOTLIN_NESTED_COMMENT,
				KEYWORDS_WITH_LABEL,
				LABEL,
				ANNOTATION_USE_SITE,
				ANNOTATION,
				mode(
					{
						scope = {.Function},
						begin_keywords = "fun",
						end = {match = one_of_or_line_end, first = set("(\\n\\z"), words = one("(")},
						flags = {.Return_Begin, .Exclude_End},
						keywords = KEYWORDS,
						contains = list(
							mode(
								{
									begin = {match = function_name, first = IDENT_FIRST},
									flags = {.Return_Begin},
									contains = list(shared.UNDERSCORE_TITLE_MODE),
								},
							),
							mode(
								{
									scope = {.Type},
									begin = lit("<"),
									end = lit(">"),
									keywords = keywords({scope = {.Keyword}, words = words("reified")}),
								},
							),
							mode(
								{
									scope = {.Params},
									begin = lit("("),
									end = lit(")"),
									flags = {.Ends_Parent},
									keywords = KEYWORDS,
									contains = list(
										mode(
											{
												begin = lit(":"),
												end = one_of("=,/"),
												flags = {.Ends_With_Parent},
												contains = list(KOTLIN_PAREN_TYPE, shared.C_LINE_COMMENT_MODE, KOTLIN_NESTED_COMMENT),
											},
										),
										shared.C_LINE_COMMENT_MODE,
										KOTLIN_NESTED_COMMENT,
										ANNOTATION_USE_SITE,
										ANNOTATION,
										STRING,
										shared.C_NUMBER_MODE,
									),
								},
							),
							KOTLIN_NESTED_COMMENT,
						),
					},
				),
				mode(
					{
						begin = {match = class_begin, first = set("cit"), groups = 3},
						begin_scopes = scopes({}, {}, {.Title, .Class_}),
						keywords = keywords({scope = {.Keyword}, words = words("class", "interface", "trait")}),
						end = {match = one_of_or_line_end, first = set(":{(\\n\\z"), words = one(":{(")},
						flags = {.Exclude_End},
						illegal = lit("extends implements"),
						contains = list(
							mode({begin_keywords = "public protected internal private constructor"}),
							shared.UNDERSCORE_TITLE_MODE,
							mode({scope = {.Type}, begin = lit("<"), end = lit(">"), flags = {.Exclude_Begin, .Exclude_End}}),
							mode(
								{
									scope = {.Type},
									begin = {match = supertype_begin, first = set(",:")},
									end = {match = supertype_end, first = set("<(,){\\s\\z")},
									flags = {.Exclude_Begin, .Return_End},
								},
							),
							ANNOTATION_USE_SITE,
							ANNOTATION,
						),
					},
				),
				STRING,
				mode({scope = {.Meta}, begin = {match = shebang, before = .Line, first = set("#")}, end = LINE_END, illegal = lit("\n")}),
				KOTLIN_NUMBER_MODE,
			),
		},
	)
}
