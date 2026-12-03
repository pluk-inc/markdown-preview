// The grammar of Markdown: a port of `src/languages/markdown.js` of the
// upstream.
package syntax

// `<\/?[A-Za-z_]`
@(private = "file")
inline_html_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '<' {
		return at, false
	}
	end = at + 1
	if end < len(text) && text[end] == '/' {
		end += 1
	}
	if end < len(text) && (is_letter(text[end]) || text[end] == '_') {
		return end + 1, true
	}
	return at, false
}

// `[ \t]*` from a place: where the spaces and the tabs end.
@(private = "file")
skip_blanks :: proc "contextless" (text: string, at: int) -> int {
	end := at
	for end < len(text) && (text[end] == ' ' || text[end] == '\t') {
		end += 1
	}
	return end
}

// `^ {0,3}([-*_])[ \t]*(?:\1[ \t]*){2,}$`
// https://spec.commonmark.org/0.31.2/#thematic-breaks
// three or more `-`, `*` or `_`, all the same character, optionally
// separated and followed by spaces or tabs, and nothing else on the line
@(private = "file")
horizontal_rule :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !at_line_start(text, at) {
		return at, false
	}
	end = at
	for end < len(text) && end < at + 3 && text[end] == ' ' {
		end += 1
	}
	if end >= len(text) || !(text[end] == '-' || text[end] == '*' || text[end] == '_') {
		return at, false
	}
	mark := text[end]
	m.groups[1] = {end, end + 1}
	end = skip_blanks(text, end + 1)
	more := 0
	for end < len(text) && text[end] == mark {
		end = skip_blanks(text, end + 1)
		more += 1
	}
	if more < 2 || !at_line_end(text, end) {
		m.work += end - at
		return at, false
	}
	return end, true
}

// `(` three or more of the mark `)[^` the mark `](.|\n)*?\1` the mark
// `*[ ]*`: code between fences, where the mark is the word of the
// pattern (a backtick or "~"). The fence at the end has as many marks as
// the one at the start, or more. The text between has no end of a line
// other than the line feed.
@(private = "file")
fenced_code :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	mark := m.pattern.words[0][0]
	count := 0
	for at + count < len(text) && text[at + count] == mark {
		count += 1
	}
	// All the marks are the fence: with fewer, the character after the
	// fence is a mark.
	if count < 3 || at + count >= len(text) {
		m.work += count
		return at, false
	}
	i := at + count + char_length(text, at + count)
	for i < len(text) {
		if text[i] == mark {
			run := i
			for run < len(text) && text[run] == mark {
				run += 1
			}
			if run - i >= count {
				end = run
				for end < len(text) && text[end] == ' ' {
					end += 1
				}
				m.groups[1] = {at, at + count}
				return end, true
			}
			i = run
			continue
		}
		if text[i] != '\n' && line_end_length(text, i) > 0 {
			break
		}
		i += 1
	}
	m.work += i - at
	return at, false
}

// The mark three times or more, and then `[ ]*$`: the end of code
// between fences, as "```+[ ]*$".
@(private = "file")
fence_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	mark := m.pattern.words[0][0]
	end = at
	for end < len(text) && text[end] == mark {
		end += 1
	}
	if end - at < 3 {
		return at, false
	}
	for end < len(text) && text[end] == ' ' {
		end += 1
	}
	if !at_line_end(text, end) {
		m.work += end - at
		return at, false
	}
	return end, true
}

// A backtick, `.+?`, and a backtick: code in a line.
@(private = "file")
inline_code :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '`' {
		return at, false
	}
	n := dot_length(text, at + 1)
	if n == 0 {
		return at, false
	}
	end = at + 1 + n
	for {
		if end < len(text) && text[end] == '`' {
			return end + 1, true
		}
		n = dot_length(text, end)
		if n == 0 {
			m.work += end - at
			return at, false
		}
		end += n
	}
}

// `^( {4}|\t)`: where the indent of a line of code ends; -1 for none.
@(private = "file")
code_indent_end :: proc "contextless" (text: string, at: int) -> int {
	if !at_line_start(text, at) {
		return -1
	}
	if has_at(text, at, "    ") {
		return at + 4
	}
	if at < len(text) && text[at] == '\t' {
		return at + 1
	}
	return -1
}

// `(?=^( {4}|\t))`
@(private = "file")
before_code_indent :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return at, code_indent_end(text, at) >= 0
}

@(private = "file")
code_indent :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = code_indent_end(text, at)
	m.groups[1] = {at, end}
	return end >= 0 ? end : at, end >= 0
}

// `(\n)$`: a line feed before the end of a line.
@(private = "file")
line_feed_before_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '\n' || !at_line_end(text, at + 1) {
		return at, false
	}
	m.groups[1] = {at, at + 1}
	return at + 1, true
}

// `^[ \t]*([*+-]|(\d+\.))(?=\s+)`: the mark of an item of a list.
@(private = "file")
list_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !at_line_start(text, at) {
		return at, false
	}
	mark := skip_blanks(text, at)
	if mark >= len(text) {
		return at, false
	}
	end = mark
	switch text[mark] {
	case '*', '+', '-':
		end += 1
	case '0' ..= '9':
		for end < len(text) && is_digit(text[end]) {
			end += 1
		}
		if end >= len(text) || text[end] != '.' {
			m.work += end - at
			return at, false
		}
		end += 1
	case:
		m.work += mark - at
		return at, false
	}
	if space_length(text, end) == 0 {
		return at, false
	}
	m.groups[1] = {mark, end}
	return end, true
}

// `^\[[^\n]+\]:`: a name in brackets at the start of a line, with a
// colon after it. The name goes to the last "]:" of the line.
@(private = "file")
link_reference_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '[' || !at_line_start(text, at) {
		return at, false
	}
	line := at + 1
	for line < len(text) && text[line] != '\n' {
		line += 1
	}
	for i := line - 2; i >= at + 2; i -= 1 {
		if text[i] == ']' && text[i + 1] == ':' {
			return i + 2, true
		}
	}
	m.work += line - at
	return at, false
}

// `:\s*`
@(private = "file")
colon_spaces :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != ':' {
		return at, false
	}
	return skip_spaces(text, at + 1), true
}

// The place of the first `word` of the line from a place on, where `.`
// matches each character before it; -1 for none. The answer is the same
// for each place from `from` to the word (or to the end of the line),
// and it is kept for them: the expressions of the links look through
// the rest of the line from each bracket.
@(private = "file")
find_in_line :: proc(text: string, from: int, word: string, m: ^Match) -> int {
	owner := rawptr(raw_data(word))
	if kept, found, known := memo_get(m, owner, text, from); known {
		return found ? kept : -1
	}
	i := from
	for i < len(text) {
		if has_at(text, i, word) {
			memo_set(m, owner, text, from, i + 1, i, true)
			return i
		}
		n := dot_length(text, i)
		if n == 0 {
			break
		}
		i += n
	}
	if i > from {
		memo_set(m, owner, text, from, i, -1, false)
	}
	m.work += (i - from) / 16
	return -1
}

// The words that `find_in_line` looks for: each is one text of the
// program, so that its answers are kept apart from those of the others.
@(private = "file")
BRACKETS := "]["
@(private = "file")
BRACKET_PAREN := "]("
@(private = "file")
BRACKET := "]"
@(private = "file")
PAREN := ")"

// `\[.+?\]\[.*?\]`: a link with the name of a reference.
// too much like nested array access in so many languages
// to have any real relevance
@(private = "file")
link_to_reference :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '[' {
		return at, false
	}
	n := dot_length(text, at + 1)
	if n == 0 {
		return at, false
	}
	// The first "][" after one character or more; a later one has a "]"
	// after this one, so this one fits when any does.
	middle := find_in_line(text, at + 1 + n, BRACKETS, m)
	if middle >= 0 {
		if last := find_in_line(text, middle + 2, BRACKET, m); last >= 0 {
			return last + 1, true
		}
	}
	return at, false
}

// What a link is to, in the variants of the upstream.
@(private = "file")
Link_Kind :: enum {
	// `((data|javascript|mailto):|(?:http|ftp)s?:\/\/)`: popular internet URLs
	Popular,
	// `URL_SCHEME` and `:\/\/`, where `URL_SCHEME` is `[A-Za-z][A-Za-z0-9+.-]*`
	Scheme,
	// `[./?&#]`: relative urls
	Relative,
	// whatever else, lower relevance (might not be a link at all)
	Any,
}

// Where the start of the address of a link of a kind ends; -1 for none.
@(private = "file")
link_address :: proc "contextless" (text: string, at: int, kind: Link_Kind) -> int {
	switch kind {
	case .Popular:
		for word in ([?]string{"data:", "javascript:", "mailto:", "https://", "http://", "ftps://", "ftp://"}) {
			if has_at(text, at, word) {
				return at + len(word)
			}
		}
	case .Scheme:
		if at < len(text) && is_letter(text[at]) {
			end := at + 1
			for end < len(text) && (is_letter(text[end]) || is_digit(text[end]) || text[end] == '+' || text[end] == '.' || text[end] == '-') {
				end += 1
			}
			if has_at(text, end, "://") {
				return end + 3
			}
		}
	case .Relative:
		if at < len(text) {
			switch text[at] {
			case '.', '/', '?', '&', '#':
				return at + 1
			}
		}
	case .Any:
		return at
	}
	return -1
}

// `\[.+?\]\(`, the start of an address of the kind of the pattern, and
// `.*?\)`; for the last kind `\[.*?\]\(.*?\)`. The name goes to the
// first "](" of the line that has such an address after it and a ")"
// after that.
//
// A kind that is not the last goes from one "](" to the next until one
// has its address, and a line can have many of them with none: then
// each bracket before them would go through all of them again. A walk
// that found nothing found nothing for each later start in the part of
// the line that it went through, and that answer is kept for the kind,
// in a place of its own (`Match.places`): the mode keeps four answers of
// `find_in_line` too, which is all that `Match.memos` has room for.
@(private = "file")
link_match :: proc(text: string, at: int, m: ^Match, kind: Link_Kind) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '[' {
		return at, false
	}
	from := at + 1
	if kind != .Any {
		n := dot_length(text, from)
		if n == 0 {
			return at, false
		}
		from += n
	}
	first := from
	if kind != .Any {
		if _, _, known := place_get(m, int(kind), text, first); known {
			return at, false
		}
	}
	// A later start to this place or before it has the same answer.
	same := from
	for {
		middle := find_in_line(text, from, BRACKET_PAREN, m)
		if middle < 0 {
			same = from
			break
		}
		if address := link_address(text, middle + 2, kind); address >= 0 {
			if last := find_in_line(text, address, PAREN, m); last >= 0 {
				return last + 1, true
			}
			// No ")" in the rest of the line: none for a later "](" too.
			same = middle
			break
		}
		from = middle + 1
	}
	if kind != .Any {
		place_set(m, int(kind), text, first, same + 1, at, false)
	}
	m.work += 1 + (from - first) / 16
	return at, false
}

// `\[.+?\]\(((data|javascript|mailto):|(?:http|ftp)s?:\/\/).*?\)`
@(private = "file")
link_popular :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return link_match(text, at, m, .Popular)
}

// `\[.+?\]\(`, `URL_SCHEME`, and `:\/\/.*?\)`
@(private = "file")
link_scheme :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return link_match(text, at, m, .Scheme)
}

// `\[.+?\]\([./?&#].*?\)`
@(private = "file")
link_relative :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return link_match(text, at, m, .Relative)
}

// `\[.*?\]\(.*?\)`
@(private = "file")
link_any :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return link_match(text, at, m, .Any)
}

// `\[(?=\])`: empty strings for alt or link text
@(private = "file")
empty_brackets :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if has_at(text, at, "[]") {
		return at + 1, true
	}
	return at, false
}

// `_{2}(?!\s)` and `\*{2}(?!\s)`: the mark of the pattern two times,
// with no white space after it.
@(private = "file")
bold_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, m.pattern.words[0]) || space_length(text, at + 2) > 0 {
		return at, false
	}
	return at + 2, true
}

// `\*(?![*\s])` and `_(?![_\s])`: the mark of the pattern, with no mark
// and no white space after it.
@(private = "file")
italic_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	mark := m.pattern.words[0][0]
	if at >= len(text) || text[at] != mark || (at + 1 < len(text) && text[at + 1] == mark) || space_length(text, at + 1) > 0 {
		return at, false
	}
	return at + 1, true
}

// `^#{1,6}`
@(private = "file")
header_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '#' || !at_line_start(text, at) {
		return at, false
	}
	end = at + 1
	for end < len(text) && end < at + 6 && text[end] == '#' {
		end += 1
	}
	return end, true
}

// `(?=^.+?\n[=-]{2,}$)`: a line with a line of "=" or "-" under it.
@(private = "file")
before_underlined :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !at_line_start(text, at) {
		return at, false
	}
	line := at
	for {
		n := dot_length(text, line)
		if n == 0 {
			break
		}
		line += n
	}
	if line == at || line >= len(text) || text[line] != '\n' {
		return at, false
	}
	under := line + 1
	for under < len(text) && (text[under] == '=' || text[under] == '-') {
		under += 1
	}
	if under - line - 1 < 2 || !at_line_end(text, under) {
		m.work += (under - at) / 8
		return at, false
	}
	return at, true
}

// `^[=-]*$`
@(private = "file")
underline :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !at_line_start(text, at) {
		return at, false
	}
	end = at
	for end < len(text) && (text[end] == '=' || text[end] == '-') {
		end += 1
	}
	return end, at_line_end(text, end)
}

// `^`
@(private = "file")
line_start :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return at, at_line_start(text, at)
}

// `^>\s+`
@(private = "file")
blockquote_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '>' || !at_line_start(text, at) {
		return at, false
	}
	end = skip_spaces(text, at + 1)
	return end, end > at + 1
}

// `&([a-zA-Z0-9]+|#[0-9]{1,7}|#[Xx][0-9a-fA-F]{1,6});`
// https://spec.commonmark.org/0.31.2/#entity-references
@(private = "file")
entity :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '&' {
		return at, false
	}
	end = at + 1
	if text[end] != '#' {
		for end < len(text) && (is_letter(text[end]) || is_digit(text[end])) {
			end += 1
		}
		if end > at + 1 && end < len(text) && text[end] == ';' {
			return end + 1, true
		}
		m.work += end - at
		return at, false
	}
	end = at + 2
	for end < len(text) && end < at + 9 && is_digit(text[end]) {
		end += 1
	}
	if end > at + 2 && end < len(text) && text[end] == ';' {
		return end + 1, true
	}
	if at + 2 < len(text) && (text[at + 2] == 'x' || text[at + 2] == 'X') {
		end = at + 3
		for end < len(text) && end < at + 9 && is_hex(text[end]) {
			end += 1
		}
		if end > at + 3 && end < len(text) && text[end] == ';' {
			return end + 1, true
		}
	}
	return at, false
}

markdown :: proc(shared: ^Common) -> ^Mode {
	INLINE_HTML := mode({begin = {match = inline_html_begin, first = set("<")}, end = lit(">"), sub_language = "xml"})
	HORIZONTAL_RULE := mode({begin = {match = horizontal_rule, before = .Line, first = set(" \\-*_"), groups = 1}})
	CODE := mode(
		{
			scope = {.Code},
			variants = variants(
				// TODO: fix to allow these to work with sublanguage also
				{begin = {match = fenced_code, first = set("`"), words = one("`"), groups = 2}},
				{begin = {match = fenced_code, first = set("~"), words = one("~"), groups = 2}},
				// needed to allow markdown as a sublanguage to work
				{begin = lit("```"), end = {match = fence_end, first = set("`"), words = one("`")}},
				{begin = lit("~~~"), end = {match = fence_end, first = set("~"), words = one("~")}},
				{begin = {match = inline_code, first = set("`")}},
				{
					begin = {match = before_code_indent, first = set(" \t"), groups = 1},
					// use contains to gobble up multiple lines to allow the block to be whatever size
					// but only have a single open/close tag vs one per line
					contains = list(
						mode({begin = {match = code_indent, first = set(" \t"), groups = 1}, end = {match = line_feed_before_end, first = set("\n"), groups = 1}}),
					),
				},
			),
		},
	)
	LIST := mode(
		{
			scope = {.Bullet},
			begin = {match = list_begin, before = .Line, first = set(" \t*+\\-\\d"), groups = 2},
			end = {match = spaces, first = set("\\s")},
			flags = {.Exclude_End},
		},
	)
	LINK_REFERENCE := mode(
		{
			begin = {match = link_reference_begin, before = .Line, first = set("[")},
			flags = {.Return_Begin},
			contains = list(
				mode({scope = {.Symbol}, begin = lit("["), end = lit("]"), flags = {.Exclude_Begin, .Exclude_End}}),
				mode({scope = {.Link}, begin = {match = colon_spaces, first = set(":")}, end = LINE_END, flags = {.Exclude_Begin}}),
			),
		},
	)
	LINK := mode(
		{
			variants = variants(
				{begin = {match = link_to_reference, first = set("[")}},
				{begin = {match = link_popular, first = set("[")}},
				{begin = {match = link_scheme, first = set("[")}},
				{begin = {match = link_relative, first = set("[")}},
				{begin = {match = link_any, first = set("[")}},
			),
			flags = {.Return_Begin},
			contains = list(
				mode({begin = {match = empty_brackets, first = set("[")}}),
				mode({scope = {.String}, begin = lit("["), end = lit("]"), flags = {.Exclude_Begin, .Return_End}}),
				mode({scope = {.Link}, begin = lit("]("), end = lit(")"), flags = {.Exclude_Begin, .Exclude_End}}),
				mode({scope = {.Symbol}, begin = lit("]["), end = lit("]"), flags = {.Exclude_Begin, .Exclude_End}}),
			),
		},
	)
	BOLD := mode(
		{
			scope = {.Strong},
			variants = variants(
				{begin = {match = bold_begin, first = set("_"), words = one("__")}, end = lit("__")},
				{begin = {match = bold_begin, first = set("*"), words = one("**")}, end = lit("**")},
			),
		},
	)
	ITALIC := mode(
		{
			scope = {.Emphasis},
			variants = variants(
				{begin = {match = italic_begin, first = set("*"), words = one("*")}, end = lit("*")},
				{begin = {match = italic_begin, first = set("_"), words = one("_")}, end = lit("_")},
			),
		},
	)

	// 3 level deep nesting is not allowed because it would create confusion
	// in cases like `***testing***` because where we don't know if the last
	// `***` is starting a new bold/italic or finishing the last one
	BOLD_WITHOUT_ITALIC := mode(BOLD^)
	ITALIC_WITHOUT_BOLD := mode(ITALIC^)
	CONTAINABLE := list(INLINE_HTML, LINK)
	BOLD.contains = concat(list(ITALIC_WITHOUT_BOLD), CONTAINABLE)
	ITALIC.contains = concat(list(BOLD_WITHOUT_ITALIC), CONTAINABLE)
	BOLD_WITHOUT_ITALIC.contains = CONTAINABLE
	ITALIC_WITHOUT_BOLD.contains = CONTAINABLE
	CONTAINABLE = concat(CONTAINABLE, list(BOLD, ITALIC))

	HEADER := mode(
		{
			scope = {.Section},
			variants = variants(
				{begin = {match = header_begin, before = .Line, first = set("#")}, end = LINE_END, contains = CONTAINABLE},
				{
					begin = {match = before_underlined, before = .Line, first = ANY},
					contains = list(
						mode({begin = {match = underline, before = .Line, first = set("=\\-\\n\\z")}}),
						mode({begin = {match = line_start, first = ANY}, end = lit("\n"), contains = CONTAINABLE}),
					),
				},
			),
		},
	)

	BLOCKQUOTE := mode({scope = {.Quote}, begin = {match = blockquote_begin, before = .Line, first = set(">")}, contains = CONTAINABLE, end = LINE_END})

	ENTITY := mode({scope = {.Literal}, begin = {match = entity, first = set("&"), groups = 1}})

	return mode(
		{
			contains = list(
				HEADER,
				INLINE_HTML,
				LIST,
				// must come before BOLD/ITALIC so that a `***` or `___` thematic break
				// isn't mistaken for the start of bold text
				HORIZONTAL_RULE,
				BOLD,
				ITALIC,
				BLOCKQUOTE,
				CODE,
				LINK,
				LINK_REFERENCE,
				ENTITY,
			),
		},
	)
}
