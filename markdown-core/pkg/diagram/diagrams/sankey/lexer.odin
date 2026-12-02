// Port of src/diagrams/sankey/lexer.ts.
package diagram_sankey

import shared "../../shared"

T :: enum int {
	END,
	// Not a Jison token: the reference lexer would return the same empty token forever from here.
	STUCK,
	SANKEY,
	NEWLINE,
	COMMA,
	DQUOTE,
	NON_ESCAPED_TEXT,
	ESCAPED_TEXT,
	EOF,
}

TOKEN_NAMES := [T]string {
	.END              = "$end",
	.STUCK            = "STUCK",
	.SANKEY           = "SANKEY",
	.NEWLINE          = "NEWLINE",
	.COMMA            = "COMMA",
	.DQUOTE           = "DQUOTE",
	.NON_ESCAPED_TEXT = "NON_ESCAPED_TEXT",
	.ESCAPED_TEXT     = "ESCAPED_TEXT",
	.EOF              = "EOF",
}

// `starts` are byte offsets in the text, where the upstream's are UTF-16 indexes: an error
// turns one into an index.
Tokens :: struct {
	types:  [dynamic]T,
	texts:  [dynamic]string,
	starts: [dynamic]int,
}

@(private = "file")
S :: enum {
	INITIAL,
	csv,
	escaped_text,
}

// RFC 4180 TEXTDATA extended to Unicode, excluding controls and invalid XML characters.
@(private = "file")
is_text_data :: proc "contextless" (c: rune) -> bool {
	return(
		(c >= 32 && c <= 126 && c != 34 && c != 44) ||
		(c >= 0xa0 && c <= 0xd7ff) ||
		(c >= 0xe000 && c <= 0xfffd) ||
		(c >= 0x10000 && c <= 0x10ffff) \
	)
}

// `charCodeAt`, for the ASCII tests of the lexer: a byte that starts more than ASCII is no
// ASCII unit, and past the end is NaN, which equals nothing.
@(private = "file")
byte_at :: proc "contextless" (src: string, at: int) -> int {
	return at < len(src) ? int(src[at]) : -1
}

tokenize :: proc(src: string) -> Tokens {
	n := len(src)
	tokens: Tokens
	stack := make([dynamic]S)
	state := S.INITIAL
	p := 0

	emit :: proc(tokens: ^Tokens, src: string, p: ^int, type: T, s, e: int) {
		append(&tokens.types, type)
		append(&tokens.texts, src[s:e])
		append(&tokens.starts, s)
		p^ = e
	}
	// src.slice(p, p + word.length).toLowerCase() === word && !isWord(src.charCodeAt(p + word.length))
	keyword :: proc(src: string, p: int, word: string) -> (int, bool) {
		end := p + shared.utf16_offset(src[p:], len(word))
		if shared.js_lower(src[p:end], context.temp_allocator) != word {
			return 0, false
		}
		// The units of the slice are all ASCII, as the word is: `end` is p + the length.
		return end, !shared.is_word(rune(byte_at(src, end)))
	}

	for p < n {
		c := byte_at(src, p)
		start := p
		q := p
		if state == .escaped_text {
			if c == 34 && byte_at(src, p + 1) != 34 {
				if len(stack) > 0 {
					state = pop(&stack)
				}
				emit(&tokens, src, &p, .DQUOTE, p, p + 1)
				continue
			}
			for q < n {
				d, w := shared.decode_at(src, q)
				if is_text_data(d) || d == 44 || d == 13 || d == 10 {
					q += w
				} else if d == 34 && byte_at(src, q + 1) == 34 {
					q += 2
				} else {
					break
				}
			}
			emit(&tokens, src, &p, .ESCAPED_TEXT, p, q)
		} else {
			if state == .INITIAL && (c | 32) == 115 {
				length := 0
				if end, ok := keyword(src, p, "sankey-beta"); ok {
					length = end - p
				} else if end, ok = keyword(src, p, "sankey"); ok {
					length = end - p
				}
				if length > 0 {
					append(&stack, state)
					state = .csv
					emit(&tokens, src, &p, .SANKEY, p, p + length)
					continue
				}
			}
			if c == 10 || (c == 13 && byte_at(src, p + 1) == 10) {
				emit(&tokens, src, &p, .NEWLINE, p, c == 10 ? p + 1 : p + 2)
				continue
			}
			if c == 44 {
				emit(&tokens, src, &p, .COMMA, p, p + 1)
				continue
			}
			if c == 34 {
				append(&stack, state)
				state = .escaped_text
				emit(&tokens, src, &p, .DQUOTE, p, p + 1)
				continue
			}
			for q < n {
				d, w := shared.decode_at(src, q)
				if !is_text_data(d) {
					break
				}
				q += w
			}
			emit(&tokens, src, &p, .NON_ESCAPED_TEXT, p, q)
		}
		// A character outside the CSV alphabet matches as empty text and is never consumed.
		if q == start {
			emit(&tokens, src, &p, .STUCK, p, p)
			return tokens
		}
	}

	emit(&tokens, src, &p, state == .escaped_text ? .ESCAPED_TEXT : .EOF, n, n)
	emit(&tokens, src, &p, .END, n, n)
	return tokens
}
