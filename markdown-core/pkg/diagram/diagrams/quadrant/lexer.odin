// Port of src/diagrams/quadrant/lexer.ts.
package diagram_quadrant

import shared "../../shared"
import common "../common"

// The upstream reads the text by UTF-16 units; the port reads it by bytes, and reads a whole
// character where the upstream tests a unit against a class with characters above ASCII
// (`isSpace`, a line terminator). Each delimiter is ASCII, and each unit of a character above
// ASCII is 128 or more, as each of its bytes is, so the two split the text in the same places.
// `starts` are byte offsets in `src`: the parser turns one into UTF-16 units when it reports an
// error.
Tokens :: struct {
	types:  [dynamic]T,
	texts:  [dynamic]string,
	starts: [dynamic]int,
}

@(private = "file")
S :: enum u8 {
	INITIAL,
	title,
	acc_title,
	acc_descr,
	acc_descr_multiline,
	string,
	md_string,
	class_name,
	point_start,
	point_x,
	point_y,
}

// The token each state gives for the empty rest of the input, where it gives one.
@(private = "file")
AT_END := [?]T{.EOF, .title_value, .acc_title_value, .acc_descr_value, .acc_descr_multiline_value, .STR}

@(private = "file")
SINGLE: [128]T

@(private = "file", init)
init_single :: proc "contextless" () {
	set :: proc "contextless" (chars: string, type: T) {
		for k in 0 ..< len(chars) {
			SINGLE[chars[k]] = type
		}
	}
	set(":", .COLON)
	set("+", .PLUS)
	set(",", .COMMA)
	set("=", .EQUALS)
	set("*", .MULT)
	set("#", .BRKT)
	set("_", .UNDERSCORE)
	set(".", .DOT)
	set("&", .AMP)
	set("-", .MINUS)
	set(" \t\v\f", .SPACE)
	set(";", .SEMI)
	set("!$%'`?\\/", .PUNCTUATION)
}

// The state of `tokenize`, which the upstream keeps in its closure.
@(private = "file")
Lexer :: struct {
	src:          string,
	n:            int,
	using tokens: Tokens,
	stack:        [dynamic]S,
	state:        S,
	p:            int,
}

// `src.charCodeAt(q)` where only ASCII matters: the byte, or -1 past the end (NaN, which equals
// nothing). A byte of a character above ASCII is 128 or more, as no ASCII code is.
@(private = "file")
code :: #force_inline proc "contextless" (l: ^Lexer, q: int) -> int {
	return q >= 0 && q < l.n ? int(l.src[q]) : -1
}

@(private = "file")
emit :: proc(l: ^Lexer, type: T, s, e: int) {
	append(&l.types, type)
	append(&l.texts, l.src[s:e])
	append(&l.starts, s)
	l.p = e
}

@(private = "file")
push :: proc(l: ^Lexer, s: S) {
	append(&l.stack, l.state)
	l.state = s
}

@(private = "file")
pop_state :: proc(l: ^Lexer) {
	if len(l.stack) > 0 {
		l.state = pop(&l.stack)
	}
}

@(private = "file")
spaces :: proc(l: ^Lexer, q: int) -> int {
	q := q
	for code(l, q) == 32 {
		q += 1
	}
	return q
}

@(private = "file")
run :: proc(l: ^Lexer, q: int) -> int {
	return shared.skip_spaces(l.src, q)
}

@(private = "file")
is_word_at :: proc(l: ^Lexer, q: int) -> bool {
	return shared.is_word(rune(code(l, q)))
}

// Mermaid's `(1)|(0(.\d+)?)`, where the dot is any character within a line.
//
// The dot is one UTF-16 unit: a character of two units (above U+FFFF) is never followed by a
// digit in its second unit, so it does not match.
@(private = "file")
coordinate :: proc(l: ^Lexer, q: int) -> int {
	c := code(l, q)
	if c == 49 {
		return q + 1
	}
	if c != 48 {
		return -1
	}
	e := q + 1
	if e < l.n {
		r, w := shared.decode_at(l.src, e)
		if !shared.is_line_end(r) && r <= 0xffff && shared.digit_at(l.src, e + w) {
			e += w + 1
			for shared.digit_at(l.src, e) {
				e += 1
			}
		}
	}
	return e
}

tokenize :: proc(src: string) -> Tokens {
	l := Lexer {
		src = src,
		n   = len(src),
	}
	n := l.n
	// The last run scanned of each kind, so that a long run is not scanned again from each of its characters.
	space_from, space_to := 0, 0
	dash_from, dash_to := 0, 0
	ws_from, ws_to := 0, 0
	gap_from, gap_to := 0, 0

	lexing: for l.p < n {
		p := l.p
		c := code(&l, p)
		next := code(&l, p + 1)

		switch l.state {
		case .INITIAL:
		case .title, .acc_title, .acc_descr:
			emit(&l, AT_END[int(l.state)], p, common.line_end(l.src, p))
			pop_state(&l)
			continue
		case .acc_descr_multiline:
			if c == 125 {
				l.p += 1
				pop_state(&l)
			} else {
				e := shared.index_from(src, "}", p)
				emit(&l, .acc_descr_multiline_value, p, e == -1 ? n : e)
			}
			continue
		case .string:
			if c == 34 {
				l.p += 1
				pop_state(&l)
			} else {
				e := shared.index_from(src, "\"", p)
				emit(&l, .STR, p, e == -1 ? n : e)
			}
			continue
		case .md_string:
			if c == 96 && next == 34 {
				l.p += 2
				pop_state(&l)
				continue
			}
			if c != 96 && c != 34 {
				e := p + 1
				for d := code(&l, e); e < n && d != 96 && d != 34; {
					e += 1
					d = code(&l, e)
				}
				emit(&l, .MD_STR, p, e)
				continue
			}
			break lexing
		case .class_name:
			if shared.is_word(rune(c)) {
				e := p + 1
				for is_word_at(&l, e) {
					e += 1
				}
				emit(&l, .class_name, p, e)
				pop_state(&l)
				continue
			}
			break lexing
		case .point_start:
			e := coordinate(&l, p)
			if e != -1 {
				emit(&l, .point_x, p, e)
				push(&l, .point_x)
				continue
			}
			k := run(&l, p)
			if code(&l, k) == 93 {
				l.p = spaces(&l, k + 1)
				pop_state(&l)
				continue
			}
			break lexing
		case .point_x:
			k := run(&l, p)
			if code(&l, k) == 44 {
				l.p = run(&l, k + 1)
				l.state = .point_y
				continue
			}
			break lexing
		case .point_y:
			e := coordinate(&l, p)
			if e != -1 {
				emit(&l, .point_y, p, e)
				pop_state(&l)
				continue
			}
			break lexing
		}

		if c == 37 && next == 37 {
			l.p = common.line_end(l.src, p + 2)
			continue
		}
		if c == 10 || c == 13 {
			e := p + 1
			for d := code(&l, e); d == 10 || d == 13; {
				e += 1
				d = code(&l, e)
			}
			emit(&l, .NEWLINE, p, e)
			continue
		}

		lower := c | 32
		if lower == 116 && common.word_at(src, p, "title") && !is_word_at(&l, p + 5) {
			emit(&l, .title, p, p + 5)
			push(&l, .title)
			continue
		}
		if lower == 97 && common.word_at(src, p, "acc") {
			descr := common.word_at(src, p + 3, "descr")
			if descr || common.word_at(src, p + 3, "title") {
				k := run(&l, p + 8)
				d := code(&l, k)
				if d == 58 {
					emit(&l, descr ? .acc_descr : .acc_title, p, run(&l, k + 1))
					push(&l, descr ? .acc_descr : .acc_title)
					continue
				}
				if d == 123 && descr {
					l.p = run(&l, k + 1)
					push(&l, .acc_descr_multiline)
					continue
				}
			}
		}

		// Axis, quadrant and chart keywords and the axis arrow take the spaces around them.
		j := p
		if c == 32 {
			if p < space_from || p >= space_to {
				space_from = p
				space_to = spaces(&l, p)
			}
			j = space_to
		}
		d := code(&l, j)
		dl := d | 32
		type := T.END
		end := 0
		if dl == 120 && common.word_at(src, j, "x-axis") {
			type = .X_AXIS
			end = j + 6
		} else if dl == 121 && common.word_at(src, j, "y-axis") {
			type = .Y_AXIS
			end = j + 6
		} else if d == 45 {
			if j < dash_from || j >= dash_to {
				dash_from = j
				dash_to = j
				for code(&l, dash_to) == 45 {
					dash_to += 1
				}
			}
			if dash_to - j >= 2 && code(&l, dash_to) == 62 {
				type = .DELIMITER
				end = dash_to + 1
			}
		} else if dl == 113 && common.word_at(src, j, "quadrant") {
			q := code(&l, j + 9)
			if code(&l, j + 8) == 45 && q >= 49 && q <= 52 {
				type = T(int(T.QUADRANT_1) + q - 49)
				end = j + 10
			} else if common.word_at(src, j + 8, "chart") {
				type = .QUADRANT
				end = j + 13
			}
		}
		if type != .END {
			emit(&l, type, p, spaces(&l, end))
			continue
		}

		if lower == 99 && common.word_at(src, p, "classdef") && !is_word_at(&l, p + 8) {
			emit(&l, .CLASSDEF, p, p + 8)
			continue
		}
		if c == 34 {
			if next == 96 {
				l.p += 2
				push(&l, .md_string)
			} else {
				l.p += 1
				push(&l, .string)
			}
			continue
		}
		if c == 58 && next == 58 && code(&l, p + 2) == 58 {
			l.p += 3
			push(&l, .class_name)
			continue
		}
		// A point's `: [`, with any whitespace before, between and after, line breaks included.
		if c == 58 || shared.is_space(shared.rune_at(src, p)) {
			k := p
			if c != 58 {
				if p < ws_from || p >= ws_to {
					ws_from = p
					ws_to = run(&l, p)
				}
				k = ws_to
			}
			if code(&l, k) == 58 {
				if k + 1 < gap_from || k + 1 >= gap_to {
					gap_from = k + 1
					gap_to = run(&l, k + 1)
				}
				if code(&l, gap_to) == 91 {
					emit(&l, .point_start, p, run(&l, gap_to + 1))
					push(&l, .point_start)
					continue
				}
			}
		}

		if shared.is_letter(rune(c)) {
			e := p + 1
			for shared.is_letter(rune(code(&l, e))) {
				e += 1
			}
			emit(&l, .ALPHA, p, e)
			continue
		}
		if c >= 128 {
			e := p + 1
			for code(&l, e) >= 128 {
				e += 1
			}
			emit(&l, .UNICODE_TEXT, p, e)
			continue
		}
		if shared.is_digit(rune(c)) {
			e := p + 1
			for shared.digit_at(l.src, e) {
				e += 1
			}
			emit(&l, .NUM, p, e)
			continue
		}
		if SINGLE[c] != .END {
			emit(&l, SINGLE[c], p, p + 1)
			continue
		}
		break
	}

	if l.p < n {
		append(&l.types, T.ERROR)
		append(&l.texts, "")
		append(&l.starts, l.p)
		return l.tokens
	}
	// Jison tries the rules of the current state once more against the empty rest of the input.
	if int(l.state) < len(AT_END) {
		append(&l.types, AT_END[int(l.state)])
		append(&l.texts, "")
		append(&l.starts, n)
	}
	append(&l.types, T.END)
	append(&l.texts, "")
	append(&l.starts, n)
	return l.tokens
}
