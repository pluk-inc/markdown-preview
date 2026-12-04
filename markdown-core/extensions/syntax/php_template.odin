// The grammar of a page with PHP in it: a port of
// `src/languages/php-template.js` of the upstream. It is for markup with
// code between the tags `<?php ... ?>` (or `<?= ... ?>`); code with no
// such tags is `php.odin`.
package syntax

// `<\?(php|=)?`
@(private = "file")
open_tag :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "<?") {
		return at, false
	}
	end = at + 2
	if has_at(text, end, "php") {
		end += 3
	} else if end < len(text) && text[end] == '=' {
		end += 1
	}
	m.groups[1] = end > at + 2 ? {at + 2, end} : {-1, -1}
	return end, true
}

php_template :: proc(shared: ^Common) -> ^Mode {
	return mode(
		{
			sub_language = "xml",
			contains = list(
				mode(
					{
						begin = {match = open_tag, first = set("<"), groups = 1},
						end = lit("?>"),
						sub_language = "php",
						contains = list(
							// We don't want the php closing tag ?> to close the PHP
							// block when inside any of the following blocks:
							mode({begin = lit("/*"), end = lit("*/"), flags = {.Skip}}),
							mode({begin = lit(`b"`), end = lit(`"`), flags = {.Skip}}),
							mode({begin = lit("b'"), end = lit("'"), flags = {.Skip}}),
							// The `APOS_STRING_MODE` and the `QUOTE_STRING_MODE` of the
							// shared modes with no `illegal`, no scope, and nothing in
							// them.
							mode({begin = lit("'"), end = lit("'"), flags = {.Skip}}),
							mode({begin = lit(`"`), end = lit(`"`), flags = {.Skip}}),
						),
					},
				),
			),
		},
	)
}
