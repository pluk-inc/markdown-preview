// The grammar of a diff: a port of `src/languages/diff.js` of the
// upstream.
package syntax

// ` +`: where the spaces from a place end; -1 for no space.
@(private = "file")
some_spaces :: proc "contextless" (text: string, at: int) -> int {
	end := at
	for end < len(text) && text[end] == ' ' {
		end += 1
	}
	return end > at ? end : -1
}

// `\d+` and with `pair` `\d+,\d+`; with `pair` not given, either: -1 for
// none.
@(private = "file")
numbers :: proc "contextless" (text: string, at: int, pair: bool, either := false) -> int {
	end := at
	for end < len(text) && is_digit(text[end]) {
		end += 1
	}
	if end == at {
		return -1
	}
	if end + 1 < len(text) && text[end] == ',' && is_digit(text[end + 1]) && (pair || either) {
		end += 2
		for end < len(text) && is_digit(text[end]) {
			end += 1
		}
		return end
	}
	return pair ? -1 : end
}

// The marks of a part of a diff: the list of the upstream as one
// expression,
// `^@@ +-\d+,\d+ +\+\d+,\d+ +@@` (@@ -1,2 +1,2 @@),
// `^@@ +-\d+ +\+\d+,\d+ +@@` (@@ -1 +1,2 @@),
// `^@@ +-\d+,\d+ +\+\d+ +@@` (@@ -1,2 +1 @@),
// `^@@ +-\d+ +\+\d+ +@@` (@@ -1 +1 @@),
// `^\*\*\* +\d+,\d+ +\*\*\*\*$` and `^--- +\d+,\d+ +----$`.
@(private = "file")
hunk :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !at_line_start(text, at) {
		return at, false
	}
	if has_at(text, at, "@@") {
		// The four kinds are the two numbers, each alone or as a pair. A
		// number alone that has a comma and digits after it has no space
		// after it, so the pair is the one way to read it.
		end = some_spaces(text, at + 2)
		if end < 0 || end >= len(text) || text[end] != '-' {
			return at, false
		}
		end = numbers(text, end + 1, false, true)
		if end < 0 {
			return at, false
		}
		end = some_spaces(text, end)
		if end < 0 || end >= len(text) || text[end] != '+' {
			return at, false
		}
		end = numbers(text, end + 1, false, true)
		if end < 0 {
			return at, false
		}
		end = some_spaces(text, end)
		if end < 0 || !has_at(text, end, "@@") {
			return at, false
		}
		return end + 2, true
	}
	for marks in ([2][2]string{{"***", "****"}, {"---", "----"}}) {
		if !has_at(text, at, marks[0]) {
			continue
		}
		end = some_spaces(text, at + 3)
		if end < 0 {
			continue
		}
		end = numbers(text, end, true)
		if end < 0 {
			continue
		}
		end = some_spaces(text, end)
		if end < 0 || !has_at(text, end, marks[1]) || !at_line_end(text, end + 4) {
			continue
		}
		return end + 4, true
	}
	return at, false
}

// The start of a line of a header: the list of the upstream as one
// expression,
// `Index: |^index|={3,}|^-{3}|^\*{3} |^\+{3}|^diff --git`
@(private = "file")
header :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if has_at(text, at, "Index: ") {
		return at + 7, true
	}
	start := at_line_start(text, at)
	if start && has_at(text, at, "index") {
		return at + 5, true
	}
	if has_at(text, at, "===") {
		end = at + 3
		for end < len(text) && text[end] == '=' {
			end += 1
		}
		return end, true
	}
	if start {
		for word in ([?]string{"---", "*** ", "+++", "diff --git"}) {
			if has_at(text, at, word) {
				return at + len(word), true
			}
		}
	}
	return at, false
}

// `^\*{15}$`
@(private = "file")
stars :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "***************") || !at_line_start(text, at) || !at_line_end(text, at + 15) {
		return at, false
	}
	return at + 15, true
}

// `^\+`, `^-` and `^!`: the word of the pattern at the start of a line.
@(private = "file")
line_mark :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, m.pattern.words[0]) || !at_line_start(text, at) {
		return at, false
	}
	return at + 1, true
}

diff :: proc(shared: ^Common) -> ^Mode {
	return mode(
		{
			contains = list(
				mode({scope = {.Meta}, begin = {match = hunk, before = .Line, first = set("@*\\-")}}),
				mode(
					{
						scope = {.Comment},
						variants = variants({begin = {match = header, first = set("Ii=\\-*+d")}, end = LINE_END}, {begin = {match = stars, before = .Line, first = set("*")}}),
					},
				),
				mode({scope = {.Addition}, begin = {match = line_mark, before = .Line, first = set("+"), words = one("+")}, end = LINE_END}),
				mode({scope = {.Deletion}, begin = {match = line_mark, before = .Line, first = set("\\-"), words = one("-")}, end = LINE_END}),
				mode({scope = {.Addition}, begin = {match = line_mark, before = .Line, first = set("!"), words = one("!")}, end = LINE_END}),
			),
		},
	)
}
