// Port of src/diagrams/ishikawa/lexer.ts.
package diagram_ishikawa

import "core:strings"
import shared "../../shared"
import common "../common"

T :: enum int {
	END,
	EOF,
	SPACELINE,
	NL,
	ISHIKAWA,
	SPACELIST,
	TEXT,
}

TOKEN_NAMES := [T]string {
	.END       = "$end",
	.EOF       = "EOF",
	.SPACELINE = "SPACELINE",
	.NL        = "NL",
	.ISHIKAWA  = "ISHIKAWA",
	.SPACELIST = "SPACELIST",
	.TEXT      = "TEXT",
}

// Offsets are bytes.
Tokens :: struct {
	types:  [dynamic]T,
	starts: [dynamic]int,
	ends:   [dynamic]int,
}

// `ishikawa-beta`, or failing that `ishikawa`, either one with no case and ending at a word
// boundary (`isWord(src.charCodeAt(at))` is false past the end, as for NaN).
@(private = "file")
keyword :: proc(src: string, at: int) -> int {
	if common.word_at(src, at, "ishikawa-beta") && !shared.is_word(rune(shared.code_at(src, at + 13))) {
		return 13
	}
	return common.word_at(src, at, "ishikawa") && !shared.is_word(rune(shared.code_at(src, at + 8))) ? 8 : 0
}

// Produces the tokens of Mermaid's Jison lexer for Ishikawa diagrams, where the first rule that
// matches wins: white space up to a comment or up to the last line break in it is a blank line,
// a single line break before text is a new line, other white space is indentation, and the rest
// of a line is text.
tokenize :: proc(src: string) -> Tokens {
	types := make([dynamic]T)
	starts := make([dynamic]int)
	ends := make([dynamic]int)
	n := len(src)
	i := 0
	for i < n {
		j := i
		last_break := -1
		for j < n && shared.is_space(shared.rune_at(src, j)) {
			if src[j] == 10 {
				last_break = j
			}
			j += shared.width_at(src, j)
		}
		type: T
		end: int
		if strings.has_prefix(src[j:], "%%") {
			type = .SPACELINE
			end = j + 2
			for end < n {
				c := shared.rune_at(src, end)
				if c == 10 || c == 13 || c == 0x2028 || c == 0x2029 {
					break
				}
				end += shared.width_at(src, end)
			}
		} else if j == i {
			length := keyword(src, i)
			if length > 0 {
				type = .ISHIKAWA
				end = i + length
			} else {
				type = .TEXT
				next := strings.index_byte(src[i:], '\n')
				end = next == -1 ? n : i + next
			}
		} else if last_break > i {
			type = .SPACELINE
			end = last_break + 1
		} else if last_break == i {
			type = .NL
			end = i + 1
		} else {
			type = .SPACELIST
			end = j
		}
		append(&types, type)
		append(&starts, i)
		append(&ends, end)
		i = end
	}
	append(&types, T.EOF, T.END)
	append(&starts, n, n)
	append(&ends, n, n)
	return {types, starts, ends}
}
