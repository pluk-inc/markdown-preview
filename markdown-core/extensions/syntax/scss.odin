// The grammar of SCSS: a port of `src/languages/scss.js` of the upstream.
// The grammar has no case.
package syntax

// The words of values, in the order of the expression.
@(private = "file")
VALUE_WORDS := [?]string {
	"whitespace", "wait", "w-resize", "visible", "vertical-text", "vertical-ideographic", "uppercase",
	"upper-roman", "upper-alpha", "underline", "transparent", "top", "thin", "thick", "text",
	"text-top", "text-bottom", "tb-rl", "table-header-group", "table-footer-group", "sw-resize",
	"super", "strict", "static", "square", "solid", "small-caps", "separate", "se-resize", "scroll",
	"s-resize", "rtl", "row-resize", "ridge", "right", "repeat", "repeat-y", "repeat-x", "relative",
	"progress", "pointer", "overline", "outside", "outset", "oblique", "nowrap", "not-allowed",
	"normal", "none", "nw-resize", "no-repeat", "no-drop", "newspaper", "ne-resize", "n-resize",
	"move", "middle", "medium", "ltr", "lr-tb", "lowercase", "lower-roman", "lower-alpha", "loose",
	"list-item", "line", "line-through", "line-edge", "lighter", "left", "keep-all", "justify",
	"italic", "inter-word", "inter-ideograph", "inside", "inset", "inline", "inline-block", "inherit",
	"inactive", "ideograph-space", "ideograph-parenthesis", "ideograph-numeric", "ideograph-alpha",
	"horizontal", "hidden", "help", "hand", "groove", "fixed", "ellipsis", "e-resize", "double",
	"dotted", "distribute", "distribute-space", "distribute-letter", "distribute-all-lines", "disc",
	"disabled", "default", "decimal", "dashed", "crosshair", "collapse", "col-resize", "circle",
	"char", "center", "capitalize", "break-word", "break-all", "bottom", "both", "bolder", "bold",
	"block", "bidi-override", "below", "baseline", "auto", "always", "all-scroll", "absolute",
	"table", "table-cell",
}

// `(\$` `IDENT_RE` `)\b`, where `IDENT_RE` is `[a-zA-Z-][a-zA-Z0-9_-]*`:
// the name is as long as it can be with a word boundary after it, so it
// does not end with a dash that has no word character after it.
@(private = "file")
variable :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '$' || !(is_letter(text[at + 1]) || text[at + 1] == '-') {
		return at, false
	}
	run := at + 2
	for run < len(text) && css_is_name(text[run]) {
		run += 1
	}
	for end = run; end >= at + 2; end -= 1 {
		if word_boundary(text, end) {
			m.groups[1] = {at, end}
			return end, true
		}
	}
	m.work += run - at
	return at, false
}

// `#[A-Za-z0-9_-]+` and `\.[A-Za-z0-9_-]+`: the first character is the
// word of the pattern.
@(private = "file")
prefixed_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != m.pattern.words[0][0] {
		return at, false
	}
	end = at + 1
	for end < len(text) && css_is_name(text[end]) {
		end += 1
	}
	return end > at + 1 ? end : at, end > at + 1
}

// `@(page|font-face)`
@(private = "file")
page_or_font_face :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	for word in ([?]string{"page", "font-face"}) {
		if end = fold_end(text, at + 1, word, .ASCII); end >= 0 {
			m.groups[1] = {at + 1, end}
			return end, true
		}
	}
	return at, false
}

// `AT_IDENTIFIER`: `@[a-z-]+`, as in `@font-face`
@(private = "file")
at_identifier :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	end = css_letters_and_dashes_end(text, at + 1)
	return end > at + 1 ? end : at, end > at + 1
}

scss :: proc(shared: ^Common) -> ^Mode {
	modes := css_modes(shared)

	AT_IDENTIFIER := Pattern{match = at_identifier, first = set("@")} // @font-face
	AT_MODIFIERS := words("and", "or", "not", "only")
	VARIABLE := mode({scope = {.Variable}, begin = {match = variable, first = set("$"), groups = 1}})

	return mode(
		{
			case_insensitive = true,
			illegal = one_of("=/|'"),
			contains = list(
				shared.C_LINE_COMMENT_MODE,
				shared.C_BLOCK_COMMENT_MODE,
				// to recognize keyframe 40% etc which are outside the scope of our
				// attribute value mode
				modes.CSS_NUMBER_MODE,
				mode({scope = {.Selector_Id}, begin = {match = prefixed_name, first = set("#"), words = one("#")}}),
				mode({scope = {.Selector_Class}, begin = {match = prefixed_name, first = set("."), words = one(".")}}),
				modes.ATTRIBUTE_SELECTOR_MODE,
				mode({scope = {.Selector_Tag}, begin = bounded(CSS_TAGS[:], true)}),
				mode({scope = {.Selector_Pseudo}, begin = {match = css_pseudo_class, first = set(":"), index = word_index(CSS_PSEUDO_CLASSES[:], true), groups = 1}}),
				mode({scope = {.Selector_Pseudo}, begin = {match = css_pseudo_element, first = set(":"), index = word_index(CSS_PSEUDO_ELEMENTS[:], true), groups = 2}}),
				VARIABLE,
				// pseudo-selector params
				mode({begin = lit("("), end = lit(")"), contains = list(modes.CSS_NUMBER_MODE)}),
				modes.CSS_VARIABLE,
				mode({scope = {.Attribute}, begin = bounded(CSS_ATTRIBUTES[:], true)}),
				mode({begin = bounded(VALUE_WORDS[:], true)}),
				mode(
					{
						begin = lit(":"),
						end = one_of(";}{"),
						contains = list(
							modes.BLOCK_COMMENT,
							VARIABLE,
							modes.HEXCOLOR,
							modes.CSS_NUMBER_MODE,
							modes.UNICODE_RANGE,
							shared.QUOTE_STRING_MODE,
							shared.APOS_STRING_MODE,
							modes.IMPORTANT,
							modes.FUNCTION_DISPATCH,
						),
					},
				),
				// matching these here allows us to treat them more like regular CSS
				// rules so everything between the {} gets regular rule highlighting,
				// which is what we want for page and font-face
				mode(
					{
						begin = {match = page_or_font_face, first = set("@"), groups = 1},
						keywords = keywords({scope = {.Keyword}, words = words("@page", "@font-face")}, pattern = AT_IDENTIFIER),
					},
				),
				mode(
					{
						begin = lit("@"),
						end = one_of("{;"),
						flags = {.Return_Begin},
						keywords = keywords(
							{scope = {.Keyword}, words = AT_MODIFIERS},
							{scope = {.Attribute}, words = CSS_MEDIA_FEATURES[:]},
							pattern = {match = css_letters_and_dashes, first = set("a-zA-Z\\-")},
						),
						contains = list(
							mode({begin = AT_IDENTIFIER, scope = {.Keyword}}),
							mode({begin = {match = css_feature_name, first = set("a-zA-Z\\-")}, scope = {.Attribute}}),
							VARIABLE,
							shared.QUOTE_STRING_MODE,
							shared.APOS_STRING_MODE,
							modes.HEXCOLOR,
							modes.CSS_NUMBER_MODE,
						),
					},
				),
				modes.FUNCTION_DISPATCH,
			),
		},
	)
}
