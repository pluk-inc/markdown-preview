// The grammar of CSS: a port of `src/languages/css.js` of the upstream.
// The grammar has no case.
package syntax

// `-(webkit|moz|ms|o)-(?=[a-z])`
@(private = "file")
vendor_prefix :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '-' {
		return at, false
	}
	for word in ([?]string{"webkit", "moz", "ms", "o"}) {
		end = fold_end(text, at + 1, word, .ASCII)
		if end >= 0 && end + 1 < len(text) && text[end] == '-' && is_letter(text[end + 1]) {
			return end + 1, true
		}
	}
	return at, false
}

// `AT_PROPERTY_RE`: `@-?\w[\w]*(-\w+)*`, as in `@-webkit-keyframes`
@(private = "file")
at_property_re :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '@' {
		return at, false
	}
	end = at + 1
	if end < len(text) && text[end] == '-' {
		end += 1
	}
	if end >= len(text) || !is_word(text[end]) {
		return at, false
	}
	for {
		end = word_end(text, end)
		if end + 1 < len(text) && text[end] == '-' && is_word(text[end + 1]) {
			end += 1
			continue
		}
		return end, true
	}
}

// `#[A-Za-z0-9_-]+`
@(private = "file")
selector_id :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '#' {
		return at, false
	}
	end = at + 1
	for end < len(text) && css_is_name(text[end]) {
		end += 1
	}
	return end, end > at + 1
}

// `\.` and `IDENT_RE`: `\.[a-zA-Z-][a-zA-Z0-9_-]*`
@(private = "file")
selector_class :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '.' || !(is_letter(text[at + 1]) || text[at + 1] == '-') {
		return at, false
	}
	end = at + 2
	for end < len(text) && css_is_name(text[end]) {
		end += 1
	}
	return end, true
}

// `[^)]`
@(private = "file")
not_paren :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] == ')' {
		return at, false
	}
	return at + char_length(text, at), true
}

// `(?=@)`
@(private = "file")
before_at :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return at, at < len(text) && text[at] == '@'
}

css :: proc(shared: ^Common) -> ^Mode {
	modes := css_modes(shared)
	VENDOR_PREFIX := mode({begin = {match = vendor_prefix, first = set("\\-")}})
	AT_MODIFIERS := words("and", "or", "not", "only")
	STRINGS := list(shared.APOS_STRING_MODE, shared.QUOTE_STRING_MODE)

	return mode(
		{
			case_insensitive = true,
			illegal = one_of("=|'$"),
			// The upstream names the scope `keyframePosition`, which stands
			// for `selector-tag` (`classNameAliases`): for visual continuity
			// with `tag {}`.
			keywords = keywords({scope = {.Selector_Tag}, words = words("from", "to")}),
			contains = list(
				modes.BLOCK_COMMENT,
				VENDOR_PREFIX,
				// to recognize keyframe 40% etc which are outside the scope of our
				// attribute value mode
				modes.CSS_NUMBER_MODE,
				mode({scope = {.Selector_Id}, begin = {match = selector_id, first = set("#")}}),
				mode({scope = {.Selector_Class}, begin = {match = selector_class, first = set(".")}}),
				modes.ATTRIBUTE_SELECTOR_MODE,
				mode(
					{
						scope = {.Selector_Pseudo},
						variants = variants(
							{begin = {match = css_pseudo_class, first = set(":"), index = word_index(CSS_PSEUDO_CLASSES[:], true)}},
							{begin = {match = css_pseudo_element, first = set(":"), index = word_index(CSS_PSEUDO_ELEMENTS[:], true), groups = 2}},
						),
					},
				),
				modes.CSS_VARIABLE,
				mode({scope = {.Attribute}, begin = bounded(CSS_ATTRIBUTES[:], true)}),
				// attribute values
				mode(
					{
						begin = lit(":"),
						end = one_of(";}{"),
						contains = concat(
							list(modes.BLOCK_COMMENT, modes.HEXCOLOR, modes.IMPORTANT, modes.CSS_NUMBER_MODE, modes.UNICODE_RANGE),
							STRINGS,
							list(
								// needed to highlight these as strings and to avoid issues with
								// illegal characters that might be inside urls that would trigger the
								// languages illegal stack
								mode(
									{
										begin = {match = css_url_begin, first = set("ud")},
										end = lit(")"),
										keywords = keywords({scope = {.Built_In}, words = words("url", "data-uri")}),
										contains = concat(
											STRINGS,
											list(
												mode(
													{
														scope = {.String},
														// any character other than `)` as in `url()` will be the start
														// of a string, which ends with `)` (from the parent mode)
														begin = {match = not_paren, first = ANY},
														flags = {.Ends_With_Parent, .Exclude_End},
													},
												),
											),
										),
									},
								),
								modes.FUNCTION_DISPATCH,
							),
						),
					},
				),
				mode(
					{
						begin = {match = before_at, first = set("@")},
						end = one_of("{;"),
						illegal = lit(":"), // break on Less variables @var: ...
						contains = list(
							mode({scope = {.Keyword}, begin = {match = at_property_re, first = set("@")}}),
							mode(
								{
									begin = {match = one_space, first = set("\\s")},
									flags = {.Ends_With_Parent, .Exclude_End},
									keywords = keywords(
										{scope = {.Keyword}, words = AT_MODIFIERS},
										{scope = {.Attribute}, words = CSS_MEDIA_FEATURES[:]},
										pattern = {match = css_letters_and_dashes, first = set("a-zA-Z\\-")},
									),
									contains = concat(
										list(mode({begin = {match = css_feature_name, first = set("a-zA-Z\\-")}, scope = {.Attribute}})),
										STRINGS,
										list(modes.CSS_NUMBER_MODE),
									),
								},
							),
						),
					},
				),
				mode({scope = {.Selector_Tag}, begin = bounded(CSS_TAGS[:], true)}),
			),
		},
	)
}
