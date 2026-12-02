// Port of src/diagrams/common/scan.ts.
package diagram_common

import "core:strings"
import shared "../../shared"

// Lexer rules that Mermaid's journey and timeline grammars have in common, ported from the
// compiled Jison rules: comments, whitespace, and the accTitle and accDescr statements.
//
// Offsets are bytes. The upstream reads UTF-16 units; each delimiter here is ASCII, and
// `isSpace` is read on the whole character, so both split the text in the same places.

// The upstream's `Tokens` of this file (the name is taken in this package by tokens.odin).
Scan_Tokens :: struct {
	types:  [dynamic]int,
	texts:  [dynamic]string,
	starts: [dynamic]int,
}

line_end :: proc(src: string, from: int) -> int {
	at := strings.index_byte(src[min(from, len(src)):], '\n')
	return at == -1 ? len(src) : from + at
}

// `word` is lowercase ASCII letters; the grammars are case-insensitive.
keyword_at :: proc "contextless" (src: string, p: int, word: string) -> bool {
	for i in 0 ..< len(word) {
		if p + i >= len(src) || src[p + i] | 32 != word[i] {
			return false
		}
	}
	return true
}

// Skips comments and whitespace. Stops at a line break that starts a token, which is a NEWLINE.
// Jison compiles `\%%` to `%`, so a single `%` starts a comment.
skip_trivia :: proc(src: string, from: int) -> int {
	n := len(src)
	p := from
	for p < n {
		c := src[p]
		if c == 37 && (p + 1 >= n || src[p + 1] != 123) {
			p = line_end(src, p)
		} else if c == 10 {
			return p
		} else if shared.is_space(shared.rune_at(src, p)) {
			for {
				p += shared.width_at(src, p)
				if !(p < n && shared.is_space(shared.rune_at(src, p))) {
					break
				}
			}
		} else if c == 35 {
			p = line_end(src, p)
		} else {
			return p
		}
	}
	return p
}

@(private = "file")
skip_space :: proc "contextless" (src: string, from: int) -> int {
	return shared.skip_spaces(src, from)
}

// Lexes an accTitle or accDescr statement at `p` and returns where it ends, or `p` if there is none.
// The token types acc_title, acc_title_value, acc_descr, acc_descr_value and
// acc_descr_multiline_value must be numbered consecutively from `first`.
accessibility :: proc(src: string, p: int, out: ^Scan_Tokens, first: int) -> int {
	descr := keyword_at(src, p, "accdescr")
	if !descr && !keyword_at(src, p, "acctitle") {
		return p
	}
	n := len(src)
	q := skip_space(src, p + 8)
	c := q < n ? int(src[q]) : -1
	emit :: proc(src: string, out: ^Scan_Tokens, type: int, s, e: int) {
		append(&out.types, type)
		append(&out.texts, src[s:e])
		append(&out.starts, s)
	}
	if c == 58 {
		q = skip_space(src, q + 1)
		end := line_end(src, q)
		emit(src, out, descr ? first + 2 : first, p, q)
		emit(src, out, descr ? first + 3 : first + 1, q, end)
		return end
	}
	if !descr || c != 123 {
		return p
	}
	q = skip_space(src, q + 1)
	for q >= n || src[q] != 125 {
		end := strings.index_byte(src[q:], '}')
		end = end == -1 ? n : q + end
		emit(src, out, first + 4, q, end)
		if q == n {
			return n
		}
		q = end
	}
	return q + 1
}
