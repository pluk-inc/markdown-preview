// Port of src/diagrams/xychart/lexer.ts.
package diagram_xychart

import shared "../../shared"
import common "../common"

// The upstream reads the text by UTF-16 units; the port reads it by bytes, and reads a whole
// character where the upstream tests a unit against `isSpace`. Each delimiter is ASCII, and a
// character above ASCII is never a letter, a digit or one of the single characters, so the two
// split the text in the same places. `starts` are byte offsets in `src`: the parser turns one
// into UTF-16 units when it reports an error.
Tokens :: struct {
	types:  [dynamic]T,
	texts:  [dynamic]string,
	starts: [dynamic]int,
}

@(private = "file")
S :: enum u8 {
	INITIAL,
	axis_data,
	axis_band_data,
	data,
	data_inner,
	string,
	acc_title,
	acc_descr,
	acc_descr_multiline,
}

// The token each state gives for the empty rest of the input.
@(private = "file")
AT_END := [S]T {
	.INITIAL             = .EOF,
	.axis_data           = .EOF,
	.axis_band_data      = .EOF,
	.data                = .EOF,
	.data_inner          = .EOF,
	.string              = .STR,
	.acc_title           = .acc_title_value,
	.acc_descr           = .acc_descr_value,
	.acc_descr_multiline = .acc_descr_multiline_value,
}

// Mermaid's grammar means to open a markdown string at `"` followed by a backtick, but its quoting turns
// the rule into one that matches this text and leaves the current state. Markdown strings are never read.
@(private = "file")
BROKEN_RULE :: "`)" + "                                    " + "{ this.pushstate(md_string); }\n<md_string>(?:(?!`\").)+" + "                  " + "{ return md_str; }\n<md_string>(?:`"

@(private = "file")
SINGLE: [128]T

@(private = "file", init)
init_single :: proc "contextless" () {
	SINGLE[':'] = .COLON
	SINGLE['+'] = .PLUS
	SINGLE[','] = .COMMA
	SINGLE['='] = .EQUALS
	SINGLE['*'] = .MULT
	SINGLE['#'] = .BRKT
	SINGLE['_'] = .UNDERSCORE
	SINGLE['.'] = .DOT
	SINGLE['&'] = .AMP
	SINGLE['-'] = .MINUS
	SINGLE[';'] = .SEMI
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
run :: proc(l: ^Lexer, q: int) -> int {
	return shared.skip_spaces(l.src, q)
}

@(private = "file")
keyword :: proc(l: ^Lexer, word: string) -> bool {
	return common.word_at(l.src, l.p, word) && !shared.is_word(rune(code(l, l.p + len(word))))
}

tokenize :: proc(src: string) -> Tokens {
	l := Lexer {
		src = src,
		n   = len(src),
	}
	n := l.n

	for l.p < n {
		p := l.p
		c := code(&l, p)

		if l.state == .string {
			if c == 34 {
				l.p += 1
				pop_state(&l)
			} else {
				e := shared.index_from(src, "\"", p)
				emit(&l, .STR, p, e == -1 ? n : e)
			}
			continue
		}
		if l.state == .acc_title || l.state == .acc_descr {
			emit(&l, AT_END[l.state], p, common.line_end(l.src, p))
			pop_state(&l)
			continue
		}
		if l.state == .acc_descr_multiline {
			if c == 125 {
				l.p += 1
				pop_state(&l)
			} else {
				e := shared.index_from(src, "}", p)
				emit(&l, .acc_descr_multiline_value, p, e == -1 ? n : e)
			}
			continue
		}

		next := code(&l, p + 1)
		if c == 37 && next == 37 {
			l.p = common.line_end(l.src, p + 2)
			continue
		}
		if c == 10 || c == 13 {
			// Only a line break that directly follows an axis or a series ends it; one after spaces is skipped
			// with them, and the state carries on to the next line.
			if (l.state == .axis_data || l.state == .data) && (c == 10 || next == 10) {
				emit(&l, .NEWLINE, p, c == 10 ? p + 1 : p + 2)
				pop_state(&l)
				continue
			}
			e := p + 1
			for d := code(&l, e); d == 10 || d == 13; {
				e += 1
				d = code(&l, e)
			}
			emit(&l, .NEWLINE, p, e)
			continue
		}

		switch c | 32 {
		case 116:
			if keyword(&l, "title") {
				emit(&l, .title, p, p + 5)
				continue
			}
		case 97:
			if common.word_at(src, p, "acc") {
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
		case 120:
			if keyword(&l, "xychart-beta") {
				emit(&l, .XYCHART, p, p + 12)
				continue
			}
			if keyword(&l, "xychart") {
				emit(&l, .XYCHART, p, p + 7)
				continue
			}
			if keyword(&l, "x-axis") {
				emit(&l, .X_AXIS, p, p + 6)
				push(&l, .axis_data)
				continue
			}
		case 121:
			if keyword(&l, "y-axis") {
				emit(&l, .Y_AXIS, p, p + 6)
				push(&l, .axis_data)
				continue
			}
		case 118:
			if common.word_at(src, p, "vertical") {
				emit(&l, .CHART_ORIENTATION, p, p + 8)
				continue
			}
		case 104:
			if common.word_at(src, p, "horizontal") {
				emit(&l, .CHART_ORIENTATION, p, p + 10)
				continue
			}
		case 108:
			if keyword(&l, "line") {
				emit(&l, .LINE, p, p + 4)
				push(&l, .data)
				continue
			}
		case 98:
			if keyword(&l, "bar") {
				emit(&l, .BAR, p, p + 3)
				push(&l, .data)
				continue
			}
		}

		if c == 91 {
			if l.state == .axis_data {
				push(&l, .axis_band_data)
			} else if l.state == .data {
				push(&l, .data_inner)
			}
			emit(&l, .SQUARE_BRACES_START, p, p + 1)
			continue
		}
		if c == 93 {
			if l.state == .data_inner || l.state == .axis_band_data {
				pop_state(&l)
			}
			emit(&l, .SQUARE_BRACES_END, p, p + 1)
			continue
		}
		if l.state == .axis_data && c == 45 && next == 45 && code(&l, p + 2) == 62 {
			emit(&l, .ARROW_DELIMITER, p, p + 3)
			continue
		}
		if l.state == .axis_data || l.state == .data_inner {
			q := c == 43 || c == 45 ? p + 1 : p
			d := code(&l, q)
			e := -1
			if shared.is_digit(rune(d)) {
				e = shared.digits_end(l.src, q + 1)
				if code(&l, e) == 46 && shared.digit_at(l.src, e + 1) {
					e = shared.digits_end(l.src, e + 2)
				}
			} else if d == 46 && shared.digit_at(l.src, q + 1) {
				e = shared.digits_end(l.src, q + 2)
			}
			if e != -1 {
				emit(&l, .NUMBER_WITH_DECIMAL, p, e)
				continue
			}
		}
		if c == 96 && common.word_at(src, p, BROKEN_RULE) {
			l.p += len(BROKEN_RULE)
			pop_state(&l)
			continue
		}
		if c == 34 {
			l.p += 1
			push(&l, .string)
			continue
		}
		if shared.is_letter(rune(c)) {
			e := p + 1
			for shared.is_letter(rune(code(&l, e))) {
				e += 1
			}
			emit(&l, .ALPHA, p, e)
			continue
		}
		if shared.is_digit(rune(c)) {
			emit(&l, .NUM, p, shared.digits_end(l.src, p + 1))
			continue
		}
		if r, w := shared.decode_at(src, p); shared.is_space(r) {
			l.p = run(&l, p + w)
			continue
		}
		if c < 128 && SINGLE[c] != .END {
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
	append(&l.types, AT_END[l.state])
	append(&l.texts, "")
	append(&l.starts, n)
	append(&l.types, T.END)
	append(&l.texts, "")
	append(&l.starts, n)
	return l.tokens
}
