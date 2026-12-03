// The options of a shell command (`--long`, `-s`): the app marks them in
// the result of the highlighter, in the color of an attribute
// (`CodeHighlighter.decorateShellOptions`).
package syntax

// Whether text is left as it is: inside a comment, a string, a
// preprocessor line, or an attribute. `inside` has the classes of all the
// spans around the text.
shell_options_protected :: proc(inside: Scope) -> bool {
	return inside & {.Comment, .String, .Meta, .Attr, .Attribute} != {}
}

// Whether the character before a place is `[\s=]`: white space or an
// equal sign, in the text from `start` on.
@(private = "file")
space_or_equal_before :: proc(text: string, at, start: int) -> bool {
	if at <= start {
		return false
	}
	if text[at - 1] < 0x80 {
		return text[at - 1] == '=' || space_length(text, at - 1) == 1
	}
	return (at - 2 >= start && space_length(text, at - 2) == 2) || (at - 3 >= start && space_length(text, at - 3) == 3)
}

// The runs of a piece of text between two tags of the markup (bytes
// `start` to `end` of the source, in the style `style`), with each option
// of a command in the style of an attribute. The app finds the options
// with this expression, on the text as the markup has it:
//
//   (^|[\s=])(-{1,2}[A-Za-z][A-Za-z0-9-]*)(?=$|[=\s;&|)])
//
// with `^` and `$` for the start and the end of each line: one or two
// dashes, a letter, and letters, digits and dashes, at the start of the
// piece or after white space or an equal sign, and before the end of the
// piece or one of the characters of the look ahead. In the markup the
// characters `&`, `<`, `>`, `"` and `'` are written with an `&` first
// (`&lt;`), so each of them is an `&` for the look ahead.
shell_options :: proc(e: ^Emitter, start, end: int, style: Style) {
	text := e.source[:end]
	cursor := start
	option: Style
	styled := false
	for at := start; at < end; at += 1 {
		if text[at] != '-' || !(at == start || space_or_equal_before(text, at, start)) {
			continue
		}
		// `-{1,2}[A-Za-z]`: with two dashes first; with one dash the
		// letter would be the second dash, so there is one way.
		name := at + 1
		if name < end && text[name] == '-' {
			name += 1
		}
		if name >= end || !is_letter(text[name]) {
			continue
		}
		// `[A-Za-z0-9-]*`: all of them; with fewer, the next character is
		// one of them and not one of the look ahead.
		last := name + 1
		for last < end && (is_letter(text[last]) || is_digit(text[last]) || text[last] == '-') {
			last += 1
		}
		if last < end {
			switch text[last] {
			case '=', ';', '&', '|', ')', '<', '>', '"', '\'':
			case:
				if space_length(text, last) == 0 {
					continue
				}
			}
		}
		if !styled {
			option = style_under(e.stack[:], style, {.Attr})
			styled = true
		}
		add_run(e, cursor, at, style)
		add_run(e, at, last, option)
		cursor = last
		at = last - 1
	}
	add_run(e, cursor, end, style)
}
