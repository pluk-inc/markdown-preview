// The grammar of Less: a port of `src/languages/less.js` of the upstream.
// The grammar has no case.
package syntax

import "core:strings"

// `IDENT_RE`: `[\w-]+` from a place: where it ends (the place itself for
// none). yes, Less identifiers may begin with a digit
@(private = "file")
ident_end :: proc "contextless" (text: string, at: int) -> int {
	end := at
	for end < len(text) && css_is_name(text[end]) {
		end += 1
	}
	return end
}

// `@\{` `IDENT_RE` `\}` from a place: where it ends; -1 for none.
@(private = "file")
interpolation_end :: proc "contextless" (text: string, at: int) -> int {
	if !has_at(text, at, "@{") {
		return -1
	}
	end := ident_end(text, at + 2)
	return end > at + 2 && end < len(text) && text[end] == '}' ? end + 1 : -1
}

// `INTERP_IDENT_RE`: `(` `IDENT_RE` `|@\{` `IDENT_RE` `\})` from a
// place: where it ends; -1 for none.
@(private = "file")
interp_ident_end :: proc "contextless" (text: string, at: int) -> int {
	if end := ident_end(text, at); end > at {
		return end
	}
	return interpolation_end(text, at)
}

@(private = "file")
interp_ident :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = interp_ident_end(text, at)
	return end >= 0 ? end : at, end >= 0
}

// `#` and `INTERP_IDENT_RE`, and `\.` and `INTERP_IDENT_RE`: the first
// character is the word of the pattern.
@(private = "file")
prefixed_interp_ident :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != m.pattern.words[0][0] {
		return at, false
	}
	end = interp_ident_end(text, at + 1)
	return end >= 0 ? end : at, end >= 0
}

// `@\{` `IDENT_RE` `\}`
@(private = "file")
interpolation :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = interpolation_end(text, at)
	return end >= 0 ? end : at, end >= 0
}

// `~?'.*?'` and `~?".*?"`: a string, which ends in its line. The quote
// is the word of the pattern.
// Less strings are not multiline (also include '~' for more consistent coloring of "escaped" strings)
@(private = "file")
string_mode :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	quote := m.pattern.words[0][0]
	i := at
	if i < len(text) && text[i] == '~' {
		i += 1
	}
	if i >= len(text) || text[i] != quote {
		return at, false
	}
	i += 1
	for i < len(text) {
		if text[i] == quote {
			return i + 1, true
		}
		if line_end_length(text, i) > 0 {
			break
		}
		i += 1
	}
	m.work += i - at
	return at, false
}

// `@@?` and `IDENT_RE`
@(private = "file")
variable :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	i := at + 1
	if i < len(text) && text[i] == '@' {
		i += 1
	}
	end = ident_end(text, i)
	return end > i ? end : at, end > i
}

// "~?`[^`]*?`": text of the host language, of one line or of more.
// inline javascript (or whatever host language) *multiline* string
@(private = "file")
inline_script :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	i := at
	if i < len(text) && text[i] == '~' {
		i += 1
	}
	if i >= len(text) || text[i] != '`' {
		return at, false
	}
	close := strings.index_byte(text[i + 1:], '`')
	if close < 0 {
		m.work += len(text) - at
		return at, false
	}
	return i + 1 + close + 1, true
}

// A name and then `\s*:`, from the start of the name or from a place in
// it: the answer is the same at each character of a name (what is after
// the name), and it is kept for the name, for the matcher `owner`.
@(private = "file")
name_and_colon :: proc(text: string, at: int, m: ^Match, owner: rawptr) -> (end: int, ok: bool) {
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	name := ident_end(text, at)
	colon := skip_spaces(text, name)
	ok = colon < len(text) && text[colon] == ':'
	if !ok {
		m.work += colon - at
	}
	memo_set(m, owner, text, at, name, colon + 1, ok)
	return ok ? colon + 1 : at, ok
}

// `IDENT_RE` and `\s*:`: the name of a feature of a media query before
// its value.
@(private = "file")
feature_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !css_is_name(text[at]) {
		return at, false
	}
	return name_and_colon(text, at, m, rawptr(feature_begin))
}

// `INTERP_IDENT_RE` and `\s*:`: the name of a property before its value.
@(private = "file")
rule_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	if css_is_name(text[at]) {
		return name_and_colon(text, at, m, rawptr(rule_begin))
	}
	name := interpolation_end(text, at)
	if name < 0 {
		return at, false
	}
	colon := skip_spaces(text, name)
	if colon < len(text) && text[colon] == ':' {
		return colon + 1, true
	}
	m.work += colon - at
	return at, false
}

// `-(webkit|moz|ms|o)-`
@(private = "file")
vendor_prefix :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '-' {
		return at, false
	}
	for word in ([?]string{"webkit", "moz", "ms", "o"}) {
		end = fold_end(text, at + 1, word, .ASCII)
		if end >= 0 && end < len(text) && text[end] == '-' {
			return end + 1, true
		}
	}
	return at, false
}

// `(?=:)`
@(private = "file")
before_colon :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return at, at < len(text) && text[at] == ':'
}

// The names of the rules of `AT_RULE_MODE` before and after
// `(-[a-z]+-)?keyframes`, in the order of the expression.
@(private = "file")
AT_RULES_BEFORE := [?]string{"import", "media", "charset", "font-face"}

@(private = "file")
AT_RULES_AFTER := [?]string{"supports", "document", "namespace", "page", "viewport", "host"}

// A name of a rule and `\b` at a place.
@(private = "file")
at_rule_name :: proc "contextless" (text: string, at: int, name: string) -> (end: int, ok: bool) {
	end = fold_end(text, at, name, .ASCII)
	if end >= 0 && word_boundary(text, end) {
		return end, true
	}
	return at, false
}

// `@(import|media|charset|font-face|(-[a-z]+-)?keyframes|supports|document|namespace|page|viewport|host)\b`
@(private = "file")
at_rule_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	for name in AT_RULES_BEFORE {
		if end, ok = at_rule_name(text, at + 1, name); ok {
			return
		}
	}
	if at + 1 < len(text) && text[at + 1] == '-' {
		letters := at + 2
		for letters < len(text) && is_letter(text[letters]) {
			letters += 1
		}
		if letters > at + 2 && letters < len(text) && text[letters] == '-' {
			if end, ok = at_rule_name(text, letters + 1, "keyframes"); ok {
				return
			}
		}
	}
	if end, ok = at_rule_name(text, at + 1, "keyframes"); ok {
		return
	}
	for name in AT_RULES_AFTER {
		if end, ok = at_rule_name(text, at + 1, name); ok {
			return
		}
	}
	return at, false
}

// `@` and `IDENT_RE` and `\s*:`
@(private = "file")
var_rule_with_colon :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	name := ident_end(text, at + 1)
	if name == at + 1 {
		return at, false
	}
	colon := skip_spaces(text, name)
	if colon < len(text) && text[colon] == ':' {
		return colon + 1, true
	}
	m.work += colon - at
	return at, false
}

// `@` and `IDENT_RE`
@(private = "file")
var_rule :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	end = ident_end(text, at + 1)
	return end > at + 1 ? end : at, end > at + 1
}

// `all\b`
@(private = "file")
all_keyword :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = fold_end(text, at, "all", .ASCII)
	if end >= 0 && word_boundary(text, end) {
		return end, true
	}
	return at, false
}

// `:(:)?(` the words of the pattern `)` from a place: where it ends, with
// the second colon first; -1 for none.
@(private = "file")
pseudo_end :: proc "contextless" (text: string, at: int, m: ^Match) -> int {
	if at >= len(text) || text[at] != ':' {
		return -1
	}
	if at + 1 < len(text) && text[at + 1] == ':' {
		if end := indexed_word_end(text, at + 2, m.pattern.index, m.pattern.fold, false); end >= 0 {
			return end
		}
	}
	return indexed_word_end(text, at + 1, m.pattern.index, m.pattern.fold, false)
}

// `:(:)?(` the pseudo elements `)`
@(private = "file")
pseudo_element :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = pseudo_end(text, at, m)
	return end >= 0 ? end : at, end >= 0
}

// `IDENT_RE` and `:(:)?(` the pseudo selectors `)`: a name with a pseudo
// class or element after it. The answer is the same at each character of
// a name, and it is kept for the name.
@(private = "file")
pseudo_selector_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !css_is_name(text[at]) {
		return at, false
	}
	owner := rawptr(pseudo_selector_begin)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	name := ident_end(text, at)
	end = pseudo_end(text, name, m)
	ok = end >= 0
	memo_set(m, owner, text, at, name, end, ok)
	return ok ? end : at, ok
}

less :: proc(shared: ^Common) -> ^Mode {
	modes := css_modes(shared)

	AT_MODIFIERS := words("and", "or", "not", "only")
	IDENT_START := set("\\w\\-")

	/* Generic Modes */

	// forward def. for recursive modes
	RULES := make([]^Mode, 9)
	VALUE_MODES := make([]^Mode, 16)

	STRING_MODE :: proc(c: string) -> ^Mode {
		return mode({scope = {.String}, begin = {match = string_mode, first = either_first(set("~"), first_of_words(one(c))), words = one(c)}})
	}

	AT_KEYWORDS := keywords(
		{scope = {.Keyword}, words = AT_MODIFIERS},
		{scope = {.Attribute}, words = CSS_MEDIA_FEATURES[:]},
		pattern = {match = css_letters_and_dashes, first = set("a-zA-Z\\-")},
	)

	// used only to properly balance nested parens inside mixin call, def. arg list
	PARENS_MODE := mode({begin = lit("("), end = lit(")"), contains = VALUE_MODES, keywords = AT_KEYWORDS})

	// generic Less highlighter (used almost everywhere except selectors):
	copy(
		VALUE_MODES,
		[]^Mode {
			shared.C_LINE_COMMENT_MODE,
			shared.C_BLOCK_COMMENT_MODE,
			STRING_MODE("'"),
			STRING_MODE(`"`),
			modes.CSS_NUMBER_MODE, // fixme: it does not include dot for numbers like .5em :(
			mode(
				{
					begin = {match = css_url_begin, first = set("ud"), groups = 1},
					starts = mode({scope = {.String}, end = one_of(")\n"), flags = {.Exclude_End}}),
				},
			),
			modes.UNICODE_RANGE,
			modes.HEXCOLOR,
			PARENS_MODE,
			mode({scope = {.Variable}, begin = {match = variable, first = set("@")}}),
			mode({scope = {.Variable}, begin = {match = interpolation, first = set("@")}}),
			mode({scope = {.Built_In}, begin = {match = inline_script, first = set("~`")}}),
			// @media features (it’s here to not duplicate things in AT_RULE_MODE with extra PARENS_MODE overriding):
			mode({scope = {.Attribute}, begin = {match = feature_begin, first = IDENT_START}, end = lit(":"), flags = {.Return_Begin, .Exclude_End}}),
			modes.IMPORTANT,
			mode({begin_keywords = "and not"}),
			modes.FUNCTION_DISPATCH,
		},
	)

	VALUE_WITH_RULESETS := concat(VALUE_MODES, list(mode({begin = lit("{"), end = lit("}"), contains = RULES})))

	MIXIN_GUARD_MODE := mode(
		{
			begin_keywords = "when",
			flags = {.Ends_With_Parent},
			// using this form to override VALUE’s 'function' match
			contains = concat(list(mode({begin_keywords = "and not"})), VALUE_MODES),
		},
	)

	/* Rule-Level Modes */

	RULE_MODE := mode(
		{
			begin = {match = rule_begin, first = set("\\w\\-@"), groups = 1},
			flags = {.Return_Begin},
			end = one_of(";}"),
			contains = list(
				mode({begin = {match = vendor_prefix, first = set("\\-"), groups = 1}}),
				modes.CSS_VARIABLE,
				mode(
					{
						scope = {.Attribute},
						begin = bounded(CSS_ATTRIBUTES[:], true),
						end = {match = before_colon, first = set(":")},
						starts = mode({flags = {.Ends_With_Parent}, illegal = one_of("<=$"), contains = VALUE_MODES}),
					},
				),
			),
		},
	)

	AT_RULE_MODE := mode(
		{
			scope = {.Keyword},
			begin = {match = at_rule_begin, first = set("@"), groups = 2},
			starts = mode({end = one_of(";{}"), keywords = AT_KEYWORDS, flags = {.Return_End}, contains = VALUE_MODES}),
		},
	)

	// variable definitions and calls
	VAR_RULE_MODE := mode(
		{
			scope = {.Variable},
			variants = variants(
				// using more strict pattern for higher relevance to increase chances of Less detection.
				// this is *the only* Less specific statement used in most of the sources, so...
				// (we’ll still often loose to the css-parser unless there's '//' comment,
				// simply because 1 variable just can't beat 99 properties :)
				{begin = {match = var_rule_with_colon, first = set("@")}},
				{begin = {match = var_rule, first = set("@")}},
			),
			starts = mode({end = one_of(";}"), flags = {.Return_End}, contains = VALUE_WITH_RULESETS}),
		},
	)

	SELECTOR_MODE := mode(
		{
			// first parse unambiguous selectors (i.e. those not starting with tag)
			// then fall into the scary lookahead-discriminator variant.
			// this mode also handles mixin definitions and calls
			variants = variants(
				{
					begin = one_of(".#:&[>"),
					end = one_of(";{}"), // mixin calls end with ';'
				},
				{begin = {match = interp_ident, first = set("\\w\\-@"), groups = 1}, end = lit("{")},
			),
			flags = {.Return_Begin, .Return_End},
			illegal = one_of("<='$\""),
			contains = list(
				shared.C_LINE_COMMENT_MODE,
				shared.C_BLOCK_COMMENT_MODE,
				MIXIN_GUARD_MODE,
				mode({scope = {.Keyword}, begin = {match = all_keyword, first = set("a")}}),
				mode({scope = {.Variable}, begin = {match = interpolation, first = set("@")}}), // otherwise it’s identified as tag
				mode({begin = bounded(CSS_TAGS[:], true), scope = {.Selector_Tag}}),
				modes.CSS_NUMBER_MODE,
				mode({scope = {.Selector_Tag}, begin = {match = interp_ident, first = set("\\w\\-@"), groups = 1}}),
				mode({scope = {.Selector_Id}, begin = {match = prefixed_interp_ident, first = set("#"), words = one("#"), groups = 1}}),
				mode({scope = {.Selector_Class}, begin = {match = prefixed_interp_ident, first = set("."), words = one("."), groups = 1}}),
				mode({scope = {.Selector_Tag}, begin = lit("&")}),
				modes.ATTRIBUTE_SELECTOR_MODE,
				mode({scope = {.Selector_Pseudo}, begin = {match = css_pseudo_class, first = set(":"), index = word_index(CSS_PSEUDO_CLASSES[:], true), groups = 1}}),
				mode({scope = {.Selector_Pseudo}, begin = {match = pseudo_element, first = set(":"), index = word_index(CSS_PSEUDO_ELEMENTS[:], true), groups = 2}}),
				mode({begin = lit("("), end = lit(")"), contains = VALUE_WITH_RULESETS}), // argument list of parametric mixins
				mode({begin = lit("!important")}), // eat !important after mixin call or it will be colored as tag
				modes.FUNCTION_DISPATCH,
			),
		},
	)

	PSEUDO_SELECTOR_MODE := mode(
		{
			begin = {match = pseudo_selector_begin, first = IDENT_START, index = word_index(CSS_PSEUDO_SELECTORS[:], true), groups = 2},
			flags = {.Return_Begin},
			contains = list(SELECTOR_MODE),
		},
	)

	copy(
		RULES,
		[]^Mode {
			shared.C_LINE_COMMENT_MODE,
			shared.C_BLOCK_COMMENT_MODE,
			AT_RULE_MODE,
			VAR_RULE_MODE,
			PSEUDO_SELECTOR_MODE,
			RULE_MODE,
			SELECTOR_MODE,
			MIXIN_GUARD_MODE,
			modes.FUNCTION_DISPATCH,
		},
	)

	return mode({case_insensitive = true, illegal = one_of("=>'/<($\""), contains = RULES})
}
