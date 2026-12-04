// The grammar of a session of the Python prompt: a port of
// `src/languages/python-repl.js` of the upstream.
package syntax

// `^>>>(?=[ ]|$)` and `^\.\.\.(?=[ ]|$)`: the word of the pattern at
// the start of a line, before a space or the end of the line.
@(private = "file")
prompt :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, m.pattern.words[0]) || !at_line_start(text, at) {
		return at, false
	}
	end = at + 3
	return end, (end < len(text) && text[end] == ' ') || at_line_end(text, end)
}

// ` |$`
@(private = "file")
space_or_line_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at < len(text) && text[at] == ' ' {
		return at + 1, true
	}
	return at, at_line_end(text, at)
}

python_repl :: proc(shared: ^Common) -> ^Mode {
	return mode(
		{
			contains = list(
				mode(
					{
						scope = {.Meta, .Prompt_},
						starts = mode(
							{
								// a space separates the REPL prefix from the actual code
								// this is purely for cleaner output
								end = {match = space_or_line_end, first = set(" \\n\\z")},
								starts = mode({end = LINE_END, sub_language = "python"}),
							},
						),
						variants = variants(
							{begin = {match = prompt, before = .Line, first = set(">"), words = one(">>>")}},
							{begin = {match = prompt, before = .Line, first = set("."), words = one("...")}},
						),
					},
				),
			),
		},
	)
}
