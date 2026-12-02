// Port of src/diagrams/venn/lexer.ts.
package diagram_venn

import "core:strings"
import shared "../../shared"
import common "../common"

T :: enum int {
	END,
	ERROR,
	EOF,
	NEWLINE,
	VENN,
	TITLE,
	SET,
	UNION,
	TEXT,
	INDENT_TEXT,
	STYLE,
	BRACKET_LABEL,
	NUMERIC,
	HEXCOLOR,
	RGBCOLOR,
	RGBACOLOR,
	IDENTIFIER,
	STRING,
	COMMA,
	COLON,
}

TOKEN_NAMES := [T]string {
	.END           = "$end",
	.ERROR         = "INVALID",
	.EOF           = "EOF",
	.NEWLINE       = "NEWLINE",
	.VENN          = "VENN",
	.TITLE         = "TITLE",
	.SET           = "SET",
	.UNION         = "UNION",
	.TEXT          = "TEXT",
	.INDENT_TEXT   = "INDENT_TEXT",
	.STYLE         = "STYLE",
	.BRACKET_LABEL = "BRACKET_LABEL",
	.NUMERIC       = "NUMERIC",
	.HEXCOLOR      = "HEXCOLOR",
	.RGBCOLOR      = "RGBCOLOR",
	.RGBACOLOR     = "RGBACOLOR",
	.IDENTIFIER    = "IDENTIFIER",
	.STRING        = "STRING",
	.COMMA         = "COMMA",
	.COLON         = "COLON",
}

// The part of the model the lexer talks to: an indented `text` line is a different token after a
// set or union than anywhere else, and the parser is what knows which came before. The port's
// host is the `Venn_Db`, through `get_indent_mode` and `set_indent_mode`.

@(private = "file")
Keyword :: struct {
	word: string,
	type: T,
}

@(private = "file")
KEYWORDS := [?]Keyword{{"venn-beta", .VENN}, {"set", .SET}, {"union", .UNION}, {"text", .TEXT}, {"style", .STYLE}}

// Reads tokens one at a time, as Mermaid's Jison lexer for venn diagrams does: every rule
// ignores case, the first rule that matches wins, and a keyword must end at a word boundary.
//
// The port reads bytes: `start` and the positions are byte offsets. A test of a character that is
// not ASCII (`isSpace`) reads the whole character, which is the same in the BMP; past the end the
// code is -1, where the upstream's is NaN.
Venn_Lexer :: struct {
	// The text and position of the token `next` returned last.
	text:       string,
	start:      int,
	at:         int,
	line_start: bool,
	ended:      bool,
	src:        string,
	host:       ^Venn_Db,
}

@(private = "file")
code :: proc "contextless" (src: string, i: int) -> rune {
	if i < 0 || i >= len(src) {
		return -1
	}
	b := src[i]
	return b < 0x80 ? rune(b) : shared.rune_at(src, i)
}

@(private = "file")
word :: proc(l: ^Venn_Lexer, at: int, word: string) -> bool {
	src := l.src
	for k in 0 ..< len(word) {
		if at + k >= len(src) {
			return false
		}
		c := int(src[at + k])
		w := int(word[k])
		if c != w && (c + 32 != w || c < 65 || c > 90) {
			return false
		}
	}
	return true
}

@(private = "file")
keyword :: proc(l: ^Venn_Lexer, at: int, w: string) -> bool {
	return word(l, at, w) && !shared.is_word(code(l.src, at + len(w)))
}

// The end of `rgb(1, 2, 3)` or `rgba(1, 2, 3, 0.5)` whose parenthesis opens at `at`, or -1.
@(private = "file")
color :: proc(l: ^Venn_Lexer, at: int, parts: int) -> int {
	src := l.src
	i := at + 1
	for part in 0 ..< parts {
		for shared.is_space(code(src, i)) {
			i += shared.width_at(src, i)
		}
		from := i
		for shared.is_digit(code(src, i)) || code(src, i) == 46 {
			i += 1
		}
		if i == from {
			return -1
		}
		for shared.is_space(code(src, i)) {
			i += shared.width_at(src, i)
		}
		if code(src, i) != (part == parts - 1 ? 41 : 44) {
			return -1
		}
		i += 1
	}
	return i
}

@(private = "file")
after_line_feed :: proc(l: ^Venn_Lexer, at: int) -> bool {
	k := at - 1
	for code(l.src, k) == 32 || code(l.src, k) == 9 {
		k -= 1
	}
	return code(l.src, k) == 10
}

lexer_next :: proc(l: ^Venn_Lexer) -> T {
	src := l.src
	n := len(src)
	for {
		i := l.at
		l.start = i
		l.text = ""
		if i >= n {
			if l.ended {
				return .END
			}
			l.ended = true
			return .EOF
		}
		c := code(src, i)
		if c == 37 && code(src, i + 1) == 37 && code(src, i + 2) != 123 {
			l.at = common.line_end(l.src, i + 2)
			continue
		}
		if l.line_start && word(l, i, "title") && after_line_feed(l, i) && shared.js_trim(src[i + 5:common.line_end(l.src, i + 5)]) == "" {
			// Skip a bare title like a comment, so it doesn't end indented text.
			j := common.line_end(l.src, i + 5)
			for code(src, j) == 10 || code(src, j) == 13 {
				j += 1
			}
			l.at = j
			continue
		}
		if l.line_start {
			if c == 32 || c == 9 {
				j := i + 1
				for code(src, j) == 32 || code(src, j) == 9 {
					j += 1
				}
				l.at = j
				if keyword(l, j, "text") && get_indent_mode(l.host) {
					// The word `text` itself is dropped; the indentation stands for it.
					l.at = j + 4
					l.line_start = false
					l.text = src[i:j]
					return .INDENT_TEXT
				}
				continue
			}
			if c != 10 && c != 13 {
				set_indent_mode(l.host, false)
				l.line_start = false
			}
		}
		if c == 10 || c == 13 {
			i += 1
			for code(src, i) == 10 || code(src, i) == 13 {
				i += 1
			}
			l.line_start = true
			return token(l, .NEWLINE, i)
		}
		if c == 37 && code(src, i + 1) == 37 {
			l.at = common.line_end(l.src, i)
			continue
		}
		if c == 32 || c == 9 {
			i += 1
			for code(src, i) == 32 || code(src, i) == 9 {
				i += 1
			}
			l.at = i
			continue
		}

		if ((c | 32) >= 97 && (c | 32) <= 122) || c == 95 {
			sep := code(src, i + 5)
			if word(l, i, "title") && shared.is_space(sep) && sep != 10 && sep != 13 {
				// The upstream's `i + 6`: the character after the separator.
				after := i + 5 + shared.width_at(src, i + 5)
				end := after
				for end < n {
					ch := src[end]
					if ch == 35 || ch == 10 || ch == 59 {
						break
					}
					end += 1
				}
				if end > after {
					return token(l, .TITLE, end)
				}
			}
			for k in KEYWORDS {
				// A hyphen continues a name, as in `set-theory`.
				if keyword(l, i, k.word) && code(src, i + len(k.word)) != 45 {
					return token(l, k.type, i + len(k.word))
				}
			}
			if word(l, i, "rgb") {
				alpha := (code(src, i + 3) | 32) == 97
				open := i + (alpha ? 4 : 3)
				end := code(src, open) == 40 ? color(l, open, alpha ? 4 : 3) : -1
				if end != -1 {
					return token(l, alpha ? .RGBACOLOR : .RGBCOLOR, end)
				}
			}
			i += 1
			for shared.is_word(code(src, i)) || code(src, i) == 45 {
				i += 1
			}
			return token(l, .IDENTIFIER, i)
		}
		if c == 91 {
			if code(src, i + 1) == 34 {
				quote := i + 2 <= n ? strings.index_byte(src[i + 2:], '"') : -1
				if quote != -1 {
					quote += i + 2
				}
				if quote == -1 || code(src, quote + 1) != 93 {
					return .ERROR
				}
				l.at = quote + 2
				l.text = src[i + 2:quote]
				return .BRACKET_LABEL
			}
			end := i + 1
			for end < n && src[end] != 93 && src[end] != 34 {
				end += 1
			}
			if end == i + 1 || code(src, end) != 93 {
				return .ERROR
			}
			l.at = end + 1
			l.text = shared.js_trim(src[i + 1:end])
			return .BRACKET_LABEL
		}
		if shared.is_digit(c) || c == 46 || c == 43 || c == 45 {
			if c == 43 || c == 45 {
				i += 1
			}
			from := i
			for shared.is_digit(code(src, i)) {
				i += 1
			}
			if i > from {
				if code(src, i) == 46 && shared.is_digit(code(src, i + 1)) {
					i += 2
					for shared.is_digit(code(src, i)) {
						i += 1
					}
				}
			} else if code(src, i) == 46 && shared.is_digit(code(src, i + 1)) {
				i += 2
				for shared.is_digit(code(src, i)) {
					i += 1
				}
			} else {
				return .ERROR
			}
			return token(l, .NUMERIC, i)
		}
		if c == 35 {
			end := i + 1
			for end < i + 9 && shared.is_hex(code(src, end)) {
				end += 1
			}
			return end >= i + 4 ? token(l, .HEXCOLOR, end) : .ERROR
		}
		if c == 34 {
			quote := strings.index_byte(src[i + 1:], '"')
			return quote == -1 ? .ERROR : token(l, .STRING, i + 1 + quote + 1)
		}
		if c == 44 {
			return token(l, .COMMA, i + 1)
		}
		if c == 58 {
			return token(l, .COLON, i + 1)
		}
		return .ERROR
	}
}

@(private = "file")
token :: proc(l: ^Venn_Lexer, type: T, end: int) -> T {
	l.text = l.src[l.at:end]
	l.at = end
	return type
}
