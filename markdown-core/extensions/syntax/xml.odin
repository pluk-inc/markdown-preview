// The grammar of HTML and XML: a port of `src/languages/xml.js` of the
// upstream. The grammar has no case, and its expressions have the flag
// for Unicode classes: a letter is any letter of Unicode (`\p{L}`), and
// the long s and the sign of the kelvin are the letters "s" and "k"
// (`Fold.Unicode`).
package syntax

// `\p{L}`: the length of the letter at a place, 0 for none.
@(private = "file")
letter_length :: #force_inline proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return 0
	}
	if text[at] < 0x80 {
		return is_letter(text[at]) ? 1 : 0
	}
	r, n := rune_at(text, at)
	return in_table(r, LETTERS_NO_CASE[:]) ? n : 0
}

// `[\p{L}0-9_.-]*` from a place: where it ends.
@(private = "file")
name_characters_end :: proc "contextless" (text: string, at: int) -> int {
	end := at
	for end < len(text) {
		b := text[end]
		if is_word(b) || b == '.' || b == '-' {
			end += 1
			continue
		}
		n := b >= 0x80 ? letter_length(text, end) : 0
		if n == 0 {
			break
		}
		end += n
	}
	return end
}

// `TAG_NAME_RE`: `[\p{L}_](?:[\p{L}0-9_.-]*:)?[\p{L}0-9_.-]*`, the name
// of an element, which can have a prefix and a colon. No character of a
// name can come after a name, so the name takes all that it can.
@(private = "file")
tag_name_end :: proc "contextless" (text: string, at: int) -> (end: int, ok: bool) {
	first := at < len(text) && text[at] == '_' ? 1 : letter_length(text, at)
	if first == 0 {
		return at, false
	}
	end = name_characters_end(text, at + first)
	if end < len(text) && text[end] == ':' {
		end = name_characters_end(text, end + 1)
	}
	return end, true
}

@(private = "file")
tag_name_re :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return tag_name_end(text, at)
}

// `XML_IDENT_RE`: `[\p{L}0-9._:-]+`
@(private = "file")
xml_ident_re :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = at
	for {
		end = name_characters_end(text, end)
		if end >= len(text) || text[end] != ':' {
			break
		}
		end += 1
	}
	return end, end > at
}

// `&[a-z]+;|&#[0-9]+;|&#x[a-f0-9]+;`
@(private = "file")
entity :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '&' {
		return at, false
	}
	end = at + 1
	if text[end] != '#' {
		for {
			n := any_letter_fold_length(text, end, .Unicode)
			if n == 0 {
				break
			}
			end += n
		}
		if end > at + 1 && end < len(text) && text[end] == ';' {
			return end + 1, true
		}
		m.work += end - at
		return at, false
	}
	end += 1
	digits := end
	for end < len(text) && is_digit(text[end]) {
		end += 1
	}
	if end > digits && end < len(text) && text[end] == ';' {
		return end + 1, true
	}
	if digits < len(text) && lower(text[digits]) == 'x' {
		end = digits + 1
		for end < len(text) && is_hex(text[end]) {
			end += 1
		}
		if end > digits + 1 && end < len(text) && text[end] == ';' {
			return end + 1, true
		}
	}
	m.work += end - at
	return at, false
}

// `#?[a-z_][a-z1-9_-]+`: a word of a declaration.
@(private = "file")
meta_keyword :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = at
	if end < len(text) && text[end] == '#' {
		end += 1
	}
	first := end < len(text) && text[end] == '_' ? 1 : any_letter_fold_length(text, end, .Unicode)
	if first == 0 {
		return at, false
	}
	end += first
	rest := end
	for end < len(text) {
		b := text[end]
		n := (b >= '1' && b <= '9') || b == '_' || b == '-' ? 1 : any_letter_fold_length(text, end, .Unicode)
		if n == 0 {
			break
		}
		end += n
	}
	return end, end > rest
}

// `<![a-z]`
@(private = "file")
declaration_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "<!") {
		return at, false
	}
	n := any_letter_fold_length(text, at + 2, .Unicode)
	return at + 2 + n, n > 0
}

// `<\?[a-z][a-z0-9]+`
@(private = "file")
instruction_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "<?") {
		return at, false
	}
	n := any_letter_fold_length(text, at + 2, .Unicode)
	if n == 0 {
		return at, false
	}
	end = at + 2 + n
	rest := end
	for end < len(text) {
		n = is_digit(text[end]) ? 1 : any_letter_fold_length(text, end, .Unicode)
		if n == 0 {
			break
		}
		end += n
	}
	return end, end > rest
}

// `<style(?=\s|>)` and `<script(?=\s|>)`: the word of the pattern, as a
// word alone before white space or the end of the tag.
@(private = "file")
raw_text_tag :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = fold_end(text, at, m.pattern.words[0], .Unicode)
	if end < 0 || end >= len(text) || !(text[end] == '>' || space_length(text, end) > 0) {
		return at, false
	}
	return end, true
}

// `[^\s"'=<>`]+`: the value of an attribute with no quotes.
@(private = "file")
bare_value :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = at
	for end < len(text) {
		switch text[end] {
		case '"', '\'', '=', '<', '>', '`':
			return end, end > at
		}
		if space_length(text, end) > 0 {
			break
		}
		end += char_length(text, end)
	}
	return end, end > at
}

// `=\s*`
@(private = "file")
equals_spaces :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '=' {
		return at, false
	}
	return skip_spaces(text, at + 1), true
}

// `<(?=` the name of an element, and then `\/>`, `>` or `\s` `)`: the
// start of an element.
@(private = "file")
open_tag_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '<' {
		return at, false
	}
	name: int
	name, ok = tag_name_end(text, at + 1)
	if !ok || name >= len(text) {
		return at, false
	}
	if text[name] == '>' || has_at(text, name, "/>") || space_length(text, name) > 0 {
		return at + 1, true
	}
	return at, false
}

// `<\/(?=` the name of an element `>)`: the end of an element.
@(private = "file")
close_tag_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "</") {
		return at, false
	}
	name: int
	name, ok = tag_name_end(text, at + 2)
	if !ok || name >= len(text) || text[name] != '>' {
		return at, false
	}
	return at + 2, true
}

// `\/?>`
@(private = "file")
tag_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at < len(text) && text[at] == '>' {
		return at + 1, true
	}
	if has_at(text, at, "/>") {
		return at + 2, true
	}
	return at, false
}

// The first bytes of a letter: of ASCII, and of each character that is
// not ASCII.
@(private = "file")
LETTER :: "a-zA-Z\\u"

xml :: proc(shared: ^Common) -> ^Mode {
	XML_ENTITIES := mode({scope = {.Symbol}, begin = {match = entity, first = set("&")}})
	XML_META_KEYWORDS := mode(
		{
			begin = {match = one_space, first = set("\\s")},
			contains = list(mode({scope = {.Keyword}, begin = {match = meta_keyword, first = set("#_" + LETTER)}, illegal = lit("\n")})),
		},
	)
	XML_META_PAR_KEYWORDS := mode(inherit(XML_META_KEYWORDS^, {begin = lit("("), end = lit(")")}))
	APOS_META_STRING_MODE := mode(inherit(shared.APOS_STRING_MODE^, {scope = {.String}}))
	QUOTE_META_STRING_MODE := mode(inherit(shared.QUOTE_STRING_MODE^, {scope = {.String}}))
	TAG_INTERNALS := mode(
		{
			flags = {.Ends_With_Parent},
			illegal = lit("<"),
			contains = list(
				mode({scope = {.Attr}, begin = {match = xml_ident_re, first = set("0-9._:\\-" + LETTER)}}),
				mode(
					{
						begin = {match = equals_spaces, first = set("=")},
						contains = list(
							mode(
								{
									scope = {.String},
									flags = {.Ends_Parent},
									variants = variants(
										{begin = lit(`"`), end = lit(`"`), contains = list(XML_ENTITIES)},
										{begin = lit("'"), end = lit("'"), contains = list(XML_ENTITIES)},
										{begin = {match = bare_value, first = ANY}},
									),
								},
							),
						),
					},
				),
			),
		},
	)
	TAG_NAME := Pattern{match = tag_name_re, first = set("_" + LETTER)}
	return mode(
		{
			case_insensitive = true,
			unicode_regex = true,
			contains = list(
				mode(
					{
						scope = {.Meta},
						begin = {match = declaration_begin, first = set("<")},
						end = lit(">"),
						contains = list(
							XML_META_KEYWORDS,
							QUOTE_META_STRING_MODE,
							APOS_META_STRING_MODE,
							XML_META_PAR_KEYWORDS,
							mode(
								{
									begin = lit("["),
									end = lit("]"),
									contains = list(
										mode(
											{
												scope = {.Meta},
												begin = {match = declaration_begin, first = set("<")},
												end = lit(">"),
												contains = list(XML_META_KEYWORDS, XML_META_PAR_KEYWORDS, QUOTE_META_STRING_MODE, APOS_META_STRING_MODE),
											},
										),
									),
								},
							),
						),
					},
				),
				COMMENT(lit("<!--"), lit("-->")),
				mode({begin = lit("<![CDATA["), end = lit("]]>")}),
				XML_ENTITIES,
				// xml processing instructions
				mode(
					{
						scope = {.Meta},
						end = lit("?>"),
						variants = variants(
							{begin = lit("<?xml"), contains = list(QUOTE_META_STRING_MODE)},
							{begin = {match = instruction_begin, first = set("<")}},
						),
					},
				),
				mode(
					{
						scope = {.Tag},
						// The look ahead ensures that the start only matches
						// '<style' as a single word, followed by a whitespace or an
						// ending bracket.
						begin = {match = raw_text_tag, first = set("<"), words = one("<style")},
						end = lit(">"),
						keywords = keywords({scope = {.Name}, words = words("style")}),
						contains = list(TAG_INTERNALS),
						starts = mode({end = lit("</style>"), flags = {.Return_End}, sub_language = "css"}),
					},
				),
				mode(
					{
						scope = {.Tag},
						// See the comment in the <style tag about the look ahead
						begin = {match = raw_text_tag, first = set("<"), words = one("<script")},
						end = lit(">"),
						keywords = keywords({scope = {.Name}, words = words("script")}),
						contains = list(TAG_INTERNALS),
						starts = mode({end = lit("</script>"), flags = {.Return_End}, sub_language = "javascript"}),
					},
				),
				// we need this for now for jSX
				mode({scope = {.Tag}, begin = {match = either_words, first = set("<"), words = words("<>", "</>")}}),
				// open tag
				mode(
					{
						scope = {.Tag},
						begin = {match = open_tag_begin, first = set("<")},
						end = {match = tag_end, first = set("/>")},
						contains = list(mode({scope = {.Name}, begin = TAG_NAME, starts = TAG_INTERNALS})),
					},
				),
				// close tag
				mode(
					{
						scope = {.Tag},
						begin = {match = close_tag_begin, first = set("<")},
						contains = list(mode({scope = {.Name}, begin = TAG_NAME}), mode({begin = lit(">"), flags = {.Ends_Parent}})),
					},
				),
			),
		},
	)
}
