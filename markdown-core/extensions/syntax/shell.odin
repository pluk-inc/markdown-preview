// The grammar of a session of a shell: a port of
// `src/languages/shell.js` of the upstream. A prompt at the start of a
// line, and after it a command, which is text of Bash.
package syntax

// `[./~\w\d[\]()@-]`: what a prompt has before its sign.
@(private = "file")
is_prompt_character :: proc "contextless" (b: u8) -> bool {
	switch b {
	case '.', '/', '~', '[', ']', '(', ')', '@', '-':
		return true
	}
	return is_word(b)
}

// `^\s{0,3}[./~\w\d[\]()@-]*[>%$#][ ]?`
// We cannot add \s (spaces) in the regular expression otherwise it will
// be too broad and produce unexpected result. For instance, in the
// following example, it would match "echo /path/to/home >" as a prompt:
// echo /path/to/home > t.exe
//
// White space is the ends of lines too, so a prompt can start as far as
// three lines before its sign. No character is in two of the classes, so
// each part takes all that it can.
@(private = "file")
prompt :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !at_line_start(text, at) {
		return at, false
	}
	end = at
	for _ in 0 ..< 3 {
		n := space_length(text, end)
		if n == 0 {
			break
		}
		end += n
	}
	for end < len(text) && is_prompt_character(text[end]) {
		end += 1
	}
	if end >= len(text) {
		m.work += end - at
		return at, false
	}
	switch text[end] {
	case '>', '%', '$', '#':
		end += 1
	case:
		m.work += end - at
		return at, false
	}
	if end < len(text) && text[end] == ' ' {
		end += 1
	}
	return end, true
}

// `[^\\](?=\s*$)`: the last character of a command, which is no
// backslash and has only white space after it in its line. The end of a
// line is a character too: after a backslash it ends the command when
// the next line is empty.
//
// The expression is tried at each character of a run of white space and
// reads to the end of the run each time; the answer for the run is kept.
@(private = "file")
command_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	n := char_length(text, at)
	if n == 0 || text[at] == '\\' {
		return at, false
	}
	owner := rawptr(command_end)
	if _, _, known := memo_get(m, owner, text, at); known {
		return at, false
	}
	end = at + n
	i := end
	for !at_line_end(text, i) {
		space := space_length(text, i)
		if space == 0 {
			// The white space from `end` to here has the same answer.
			m.work += i - end
			if i > end {
				memo_set(m, owner, text, end, i, at, false)
			}
			return at, false
		}
		i += space
	}
	return end, true
}

shell :: proc(shared: ^Common) -> ^Mode {
	return mode(
		{
			contains = list(
				mode(
					{
						scope = {.Meta, .Prompt_},
						begin = {match = prompt, before = .Line, first = set("\\s./~\\w[\\]()@\\->%$#")},
						starts = mode({end = {match = command_end, first = ANY}, sub_language = "bash"}),
					},
				),
			),
		},
	)
}
