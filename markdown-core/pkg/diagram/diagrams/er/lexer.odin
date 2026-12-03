// Port of src/diagrams/er/lexer.ts.
package diagram_er

import "core:strings"
import shared "../../shared"

// The upstream reads the text by UTF-16 units; the port reads it by bytes, and reads a whole
// character where the upstream tests a unit against a class with characters above ASCII
// (`isSpace`, `isAttr`). Each delimiter is ASCII, so the two split the text in the same places.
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
	block,
	block_bq,
	acc_title,
	acc_descr,
	acc_descr_multiline,
	style,
}

@(private = "file")
TEXT :: 1
@(private = "file")
STYLE_TEXT :: 2
@(private = "file")
ATTR_START :: 4
@(private = "file")
ATTR_REST :: 8

@(private = "file")
CLASS: [128]u8

@(private = "file")
@(init)
init_class :: proc "contextless" () {
	for c in 0 ..< 128 {
		word := (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95
		letter := word && (c < 48 || c > 57)
		if word {
			CLASS[c] |= TEXT | STYLE_TEXT | ATTR_REST
		}
		if letter {
			CLASS[c] |= ATTR_START
		}
	}
	CLASS['-'] |= TEXT | STYLE_TEXT | ATTR_REST
	CLASS['*'] |= TEXT | STYLE_TEXT | ATTR_REST
	CLASS[46] |= TEXT | ATTR_REST
	CLASS[42] |= ATTR_START
	CLASS['['] |= ATTR_REST
	CLASS[']'] |= ATTR_REST
	CLASS['('] |= ATTR_REST
	CLASS[')'] |= ATTR_REST
	CLASS[','] |= ATTR_REST
}

// Each regular expression of the upstream is a matcher here. A matcher takes the text and the
// offset where the sticky (`y`) expression starts, and gives the offset where its match ends,
// or -1 for none.

// `word` at `q`, ignoring the case of ASCII letters (a pattern with the `i` flag and no `u` flag).
@(private = "file")
caseless_at :: proc(src: string, q: int, word: string) -> bool {
	if q < 0 || q + len(word) > len(src) {
		return false
	}
	for i in 0 ..< len(word) {
		a, b := src[q + i], word[i]
		if a >= 'A' && a <= 'Z' {
			a += 32
		}
		if b >= 'A' && b <= 'Z' {
			b += 32
		}
		if a != b {
			return false
		}
	}
	return true
}

// `<word>\s*<mark>\s*`, with the `i` flag.
@(private = "file")
word_mark :: proc(src: string, q: int, word: string, mark: u8) -> int {
	if !caseless_at(src, q, word) {
		return -1
	}
	j := shared.skip_spaces(src, q + len(word))
	if j >= len(src) || src[j] != mark {
		return -1
	}
	return shared.skip_spaces(src, j + 1)
}

// const RE_ACC_TITLE = /accTitle\s*:\s*/iy;
@(private = "file")
RE_ACC_TITLE :: proc(src: string, q: int) -> int {
	return word_mark(src, q, "accTitle", ':')
}

// const RE_ACC_DESCR = /accDescr\s*:\s*/iy;
@(private = "file")
RE_ACC_DESCR :: proc(src: string, q: int) -> int {
	return word_mark(src, q, "accDescr", ':')
}

// const RE_ACC_DESCR_ML = /accDescr\s*\{\s*/iy;
@(private = "file")
RE_ACC_DESCR_ML :: proc(src: string, q: int) -> int {
	return word_mark(src, q, "accDescr", '{')
}

// const RE_DIRECTION = [
//   /.*direction\s+TB[^\n]*/iy,
//   /.*direction\s+BT[^\n]*/iy,
//   /.*direction\s+RL[^\n]*/iy,
//   /.*direction\s+LR[^\n]*/iy,
// ];
// `.*` takes the line as far as the last `direction` that the rest matches after; `[^\n]*` then
// runs to the next \n (`\s+` may have crossed a line end).
@(private = "file")
RE_DIRECTION :: proc(src: string, q: int, i: int) -> int {
	NAMES := [4]string{"TB", "BT", "RL", "LR"}
	stop := next_line_end(src, q)
	for at := stop - len("direction"); at >= q; at -= 1 {
		if !caseless_at(src, at, "direction") {
			continue
		}
		r := shared.skip_spaces(src, at + len("direction"))
		if r == at + len("direction") || !caseless_at(src, r, NAMES[i]) {
			continue
		}
		e := strings.index_byte(src[r + 2:], '\n')
		return e == -1 ? len(src) : r + 2 + e
	}
	return -1
}

// const RE_DIR_WORD = /direction/gi; the start of the next match from `q`, or -1.
@(private = "file")
RE_DIR_WORD :: proc(src: string, q: int) -> int {
	for at := q; at + len("direction") <= len(src); at += 1 {
		if caseless_at(src, at, "direction") {
			return at
		}
	}
	return -1
}

// const RE_LINE_END = /[\n\r  ]/g; the offset of the next line end from `q`, or the
// length of the text.
@(private = "file")
next_line_end :: proc(src: string, q: int) -> int {
	for at := q; at < len(src); at += 1 {
		c := src[at]
		if c == '\n' || c == '\r' {
			return at
		}
		if c == 0xe2 && at + 2 < len(src) && src[at + 1] == 0x80 && (src[at + 2] == 0xa8 || src[at + 2] == 0xa9) {
			return at
		}
	}
	return len(src)
}

// Mermaid's attribute pattern is case-insensitive, which lets the micro sign into its À-￿ range.
@(private = "file")
is_attr :: proc(src: string, q: int, kind: u8) -> bool {
	if q >= len(src) {
		return false
	}
	c := src[q]
	if c < 128 {
		return CLASS[c] & kind != 0
	}
	r, _ := shared.decode_at(src, q)
	return r >= 0xc0 || r == 0xb5
}

@(private = "file")
Lexer :: struct {
	src:        string,
	n:          int,
	tokens:     ^Tokens,
	state:      S,
	p:          int,
	dir_next:   int,
	dir_failed: int,
	line_end:   int,
	tilde_next: int,
	tilde_line: int,
	tilde_last: int,
	ws_next:    int,
}

// `src.charCodeAt(q)` of an ASCII byte; -1 past the end.
@(private = "file")
code :: #force_inline proc(l: ^Lexer, q: int) -> int {
	return q < l.n ? int(l.src[q]) : -1
}

// `isSpace(src.charCodeAt(q))`, read as a whole character.
@(private = "file")
space :: #force_inline proc(l: ^Lexer, q: int) -> bool {
	return shared.is_space(shared.rune_at(l.src, q))
}

@(private = "file")
emit :: proc(l: ^Lexer, type: T, s, e: int) {
	append(&l.tokens.types, type)
	append(&l.tokens.texts, l.src[s:e])
	append(&l.tokens.starts, s)
	l.p = e
}

// Matches a lower-case keyword at p, ignoring case.
@(private = "file")
kw :: proc(l: ^Lexer, word: string) -> bool {
	for i in 0 ..< len(word) {
		k := int(word[i])
		c := code(l, l.p + i)
		if c != k && (k < 97 || k > 122 || (c | 32) != k) {
			return false
		}
	}
	return true
}

@(private = "file")
kwb :: proc(l: ^Lexer, word: string) -> bool {
	return kw(l, word) && !shared.is_word(rune(code(l, l.p + len(word))))
}

@(private = "file")
lower :: proc(l: ^Lexer, q: int) -> int {
	c := code(l, q)
	return c >= 65 && c <= 90 ? c + 32 : c
}

// A direction statement swallows its whole line, from wherever the lexer stands on it.
@(private = "file")
direction :: proc(l: ^Lexer) -> bool {
	if l.dir_next == -1 {
		return false
	}
	if l.dir_next < l.p {
		l.dir_next = RE_DIR_WORD(l.src, l.p)
		if l.dir_next == -1 {
			return false
		}
	}
	if l.p < l.dir_failed {
		return false
	}
	if l.line_end < l.p {
		l.line_end = next_line_end(l.src, l.p)
	}
	if l.dir_next >= l.line_end {
		return false
	}
	for i in 0 ..< 4 {
		e := RE_DIRECTION(l.src, l.p, i)
		if e >= 0 {
			emit(l, T(int(T.direction_tb) + i), l.p, e)
			return true
		}
	}
	l.dir_failed = l.line_end
	return false
}

@(private = "file")
quoted :: proc(l: ^Lexer) {
	p := l.p
	e := strings.index_byte(l.src[p + 1:], '"')
	if e == -1 {
		emit(l, .CHAR, p, p + 1)
		return
	}
	e += p + 1
	name := e > p + 1
	for q := p + 1; name && q < e; q += 1 {
		c := l.src[q]
		if c == 37 || c == 92 || c == 13 || c == 10 || c == 11 || c == 8 {
			name = false
		}
	}
	emit(l, name ? .ENTITY_NAME : .WORD, p, e + 1)
}

@(private = "file")
number :: proc(l: ^Lexer, c: int) {
	p := l.p
	d := code(l, p + 1)
	if d == 43 && (c == 49 || c == 48) {
		emit(l, c == 49 ? .ONE_OR_MORE : .ZERO_OR_MORE, p, p + 2)
		return
	}
	q := shared.digits_end(l.src, p + 1)
	if code(l, q) == 46 && shared.is_digit(rune(code(l, q + 1))) {
		emit(l, .DECIMAL_NUM, p, shared.digits_end(l.src, q + 2))
		return
	}
	if c == 49 {
		if space(l, p + 1) {
			r := shared.skip_spaces(l.src, p + 1)
			f := code(l, r)
			if shared.is_word(rune(f)) || f == 34 || f == 39 {
				emit(l, .ONLY_ONE, p, p + 1)
				return
			}
		} else if d == 45 || d == 46 {
			f := code(l, p + 2)
			if f == 45 || f == 46 {
				emit(l, .ONLY_ONE, p, p + 1)
				return
			}
		}
		if !shared.is_word(rune(d)) {
			emit(l, .ENTITY_ONE, p, p + 1)
			return
		}
	}
	emit(l, .NUM, p, q)
}

@(private = "file")
keyword :: proc(l: ^Lexer, lc: int) -> bool {
	p := l.p
	d := code(l, p + 1)
	switch lc {
	case 101:
		if kwb(l, "erdiagram") {
			emit(l, .ER_DIAGRAM, p, p + 9)
		} else if kwb(l, "end") {
			e := shared.skip_spaces(l.src, p + 3)
			emit(l, .END_KW, p, e)
		} else {
			return false
		}
		return true
	case 115:
		if kwb(l, "style") {
			l.state = .style
			emit(l, .STYLE, p, p + 5)
		} else if kwb(l, "subgraph") {
			emit(l, .SUBGRAPH, p, p + 8)
		} else {
			return false
		}
		return true
	case 99:
		if kwb(l, "classdef") {
			l.state = .style
			emit(l, .CLASSDEF, p, p + 8)
		} else if kwb(l, "class") {
			emit(l, .CLASS, p, p + 5)
		} else {
			return false
		}
		return true
	case 111:
		if kwb(l, "one or zero") {
			emit(l, .ZERO_OR_ONE, p, p + 11)
		} else if kwb(l, "one or more") || kwb(l, "one or many") {
			emit(l, .ONE_OR_MORE, p, p + 11)
		} else if kwb(l, "one") {
			emit(l, .ONLY_ONE, p, p + 3)
		} else if kwb(l, "only one") {
			emit(l, .ONLY_ONE, p, p + 8)
		} else if d == 124 {
			emit(l, .ZERO_OR_ONE, p, p + 2)
		} else if d == 123 {
			emit(l, .ZERO_OR_MORE, p, p + 2)
		} else if kwb(l, "optionally to") {
			emit(l, .NON_IDENTIFYING, p, p + 13)
		} else {
			return false
		}
		return true
	case 122:
		if kwb(l, "zero or one") {
			emit(l, .ZERO_OR_ONE, p, p + 11)
		} else if kwb(l, "zero or more") || kwb(l, "zero or many") {
			emit(l, .ZERO_OR_MORE, p, p + 12)
		} else {
			return false
		}
		return true
	case 109:
		if kw(l, "many(0)") {
			emit(l, .ZERO_OR_MORE, p, p + 7)
		} else if kw(l, "many(1)") {
			emit(l, .ONE_OR_MORE, p, p + 7)
		} else if kwb(l, "many") {
			emit(l, .ZERO_OR_MORE, p, p + 4)
		} else {
			return false
		}
		return true
	case 116:
		if !kwb(l, "to") {
			return false
		}
		emit(l, .IDENTIFYING, p, p + 2)
		return true
	case 117:
		if d != 46 && d != 45 && d != 124 {
			return false
		}
		emit(l, .MD_PARENT, p, p + 1)
		return true
	case 124:
		if lower(l, p + 1) == 111 && !shared.is_word(rune(code(l, p + 2))) {
			emit(l, .ZERO_OR_ONE, p, p + 2)
		} else if d == 124 {
			emit(l, .ONLY_ONE, p, p + 2)
		} else if d == 123 {
			emit(l, .ONE_OR_MORE, p, p + 2)
		} else {
			return false
		}
		return true
	case 125:
		if lower(l, p + 1) == 111 && !shared.is_word(rune(code(l, p + 2))) {
			emit(l, .ZERO_OR_MORE, p, p + 2)
		} else if d == 124 {
			emit(l, .ONE_OR_MORE, p, p + 2)
		} else {
			return false
		}
		return true
	case 46:
		if d != 46 && d != 45 {
			return false
		}
		emit(l, .NON_IDENTIFYING, p, p + 2)
		return true
	case 45:
		if d == 45 {
			emit(l, .IDENTIFYING, p, p + 2)
		} else if d == 46 {
			emit(l, .NON_IDENTIFYING, p, p + 2)
		} else {
			return false
		}
		return true
	}
	return false
}

// `c >= 128 || (CLASS[c] & kind) !== 0`: every byte of a character above ASCII is 128 or more.
@(private = "file")
text_char :: #force_inline proc(c: int, kind: u8) -> bool {
	return c >= 128 || (c >= 0 && CLASS[c] & kind != 0)
}

@(private = "file")
initial :: proc(l: ^Lexer, c: int) {
	p := l.p
	e: int
	if (c == 97 || c == 65) && kw(l, "acc") {
		if e = RE_ACC_TITLE(l.src, p); e >= 0 {
			l.state = .acc_title
			emit(l, .acc_title, p, e)
			return
		}
		if e = RE_ACC_DESCR(l.src, p); e >= 0 {
			l.state = .acc_descr
			emit(l, .acc_descr, p, e)
			return
		}
		if e = RE_ACC_DESCR_ML(l.src, p); e >= 0 {
			l.state = .acc_descr_multiline
			l.p = e
			return
		}
	}
	if direction(l) {
		return
	}

	switch c {
	case 32, 9, 13:
		e = p + 1
		for d := code(l, e); d == 32 || d == 9 || d == 13; d = code(l, e) {
			e += 1
		}
		l.p = e
		return
	case 10:
		e = p + 1
		for code(l, e) == 10 {
			e += 1
		}
		emit(l, .NEWLINE, p, e)
		return
	case 34:
		quoted(l)
		return
	case 123:
		l.state = .block
		emit(l, .BLOCK_START, p, p + 1)
		return
	case 35:
		emit(l, .BRKT, p, p + 1)
		return
	case 44:
		emit(l, .COMMA, p, p + 1)
		return
	case 58:
		if code(l, p + 1) == 58 && code(l, p + 2) == 58 {
			emit(l, .STYLE_SEPARATOR, p, p + 3)
		} else {
			emit(l, .COLON, p, p + 1)
		}
		return
	case 91:
		emit(l, .SQS, p, p + 1)
		return
	case 93:
		emit(l, .SQE, p, p + 1)
		return
	}
	if shared.is_digit(rune(c)) {
		number(l, c)
		return
	}
	if keyword(l, c >= 65 && c <= 90 ? c + 32 : c) {
		return
	}
	if text_char(c, TEXT) {
		e = p + 1
		for d := code(l, e); text_char(d, TEXT); d = code(l, e) {
			e += 1
		}
		emit(l, .UNICODE_TEXT, p, e)
		return
	}
	emit(l, .CHAR, p, p + 1)
}

// Mermaid's generic type rule: a run of non-space characters holding a `~`, through the last `~` on the line.
@(private = "file")
generic :: proc(l: ^Lexer) -> bool {
	if l.tilde_next == -1 {
		return false
	}
	if l.tilde_next < l.p {
		at := strings.index_byte(l.src[l.p:], '~')
		l.tilde_next = at == -1 ? -1 : l.p + at
		if l.tilde_next == -1 {
			return false
		}
	}
	if l.ws_next < l.p {
		q := l.p
		for q < l.n && !space(l, q) {
			q += shared.width_at(l.src, q)
		}
		l.ws_next = q
	}
	if l.tilde_next >= l.ws_next {
		return false
	}
	if l.tilde_line < l.p {
		l.tilde_line = next_line_end(l.src, l.p)
		// src.lastIndexOf('~', tildeLine - 1)
		l.tilde_last = strings.last_index_byte(l.src[:l.tilde_line], '~')
	}
	if l.tilde_last <= l.tilde_next {
		return false
	}
	e := l.tilde_last + 1
	for e < l.n && !space(l, e) {
		e += shared.width_at(l.src, e)
	}
	emit(l, .ATTRIBUTE_WORD, l.p, e)
	return true
}

@(private = "file")
block :: proc(l: ^Lexer, c: int) {
	p := l.p
	if space(l, p) {
		l.p = shared.skip_spaces(l.src, p)
		return
	}
	lc := c | 32
	if (lc == 112 || lc == 102 || lc == 117) && (code(l, p + 1) | 32) == 107 && !shared.is_word(rune(code(l, p + 2))) {
		emit(l, .ATTRIBUTE_KEY, p, p + 2)
		return
	}
	if generic(l) {
		return
	}
	if is_attr(l.src, p, ATTR_START) {
		e := p + shared.width_at(l.src, p)
		for e < l.n && is_attr(l.src, e, ATTR_REST) {
			e += shared.width_at(l.src, e)
		}
		emit(l, .ATTRIBUTE_WORD, p, e)
		return
	}
	if c == 96 {
		l.state = .block_bq
		l.p += 1
		return
	}
	if c == 34 {
		e := strings.index_byte(l.src[p + 1:], '"')
		if e != -1 {
			emit(l, .COMMENT, p, p + 1 + e + 1)
			return
		}
	} else if c == 125 {
		l.state = .INITIAL
		emit(l, .BLOCK_STOP, p, p + 1)
		return
	}
	emit(l, .CHAR, p, p + shared.width_at(l.src, p))
}

tokenize :: proc(src: string) -> Tokens {
	tokens := Tokens {
		types  = make([dynamic]T, 0, len(src) / 4 + 4),
		texts  = make([dynamic]string, 0, len(src) / 4 + 4),
		starts = make([dynamic]int, 0, len(src) / 4 + 4),
	}
	l := Lexer {
		src        = src,
		n          = len(src),
		tokens     = &tokens,
		state      = .INITIAL,
		dir_next   = -2,
		line_end   = -1,
		tilde_next = -2,
		tilde_line = -1,
		tilde_last = -1,
		ws_next    = -1,
	}
	n := l.n
	for l.p < n {
		c := int(src[l.p])
		e: int
		switch l.state {
		case .INITIAL:
			initial(&l, c)

		case .block:
			block(&l, c)

		case .block_bq:
			if c == 96 {
				l.state = .block
				l.p += 1
			} else {
				at := strings.index_byte(src[l.p:], '`')
				emit(&l, .ATTRIBUTE_WORD, l.p, at == -1 ? n : l.p + at)
			}

		case .acc_title, .acc_descr:
			at := strings.index_byte(src[l.p:], '\n')
			emit(&l, l.state == .acc_title ? .acc_title_value : .acc_descr_value, l.p, at == -1 ? n : l.p + at)
			l.state = .INITIAL

		case .acc_descr_multiline:
			if c == 125 {
				l.state = .INITIAL
				l.p += 1
			} else {
				at := strings.index_byte(src[l.p:], '}')
				emit(&l, .acc_descr_multiline_value, l.p, at == -1 ? n : l.p + at)
			}

		case .style:
			if c == 10 {
				e = l.p + 1
				for code(&l, e) == 10 {
					e += 1
				}
				l.state = .INITIAL
				emit(&l, .NEWLINE, l.p, e)
			} else if space(&l, l.p) {
				l.p = shared.skip_spaces(src, l.p)
			} else if c == 58 {
				emit(&l, .COLON, l.p, l.p + 1)
			} else if c == 44 {
				emit(&l, .COMMA, l.p, l.p + 1)
			} else if c == 35 {
				emit(&l, .BRKT, l.p, l.p + 1)
			} else if c == 59 {
				emit(&l, .SEMI, l.p, l.p + 1)
			} else if text_char(c, STYLE_TEXT) {
				e = l.p + 1
				for d := code(&l, e); text_char(d, STYLE_TEXT); d = code(&l, e) {
					e += 1
				}
				emit(&l, .STYLE_TEXT, l.p, e)
			} else {
				append(&tokens.types, T.ERROR)
				append(&tokens.texts, "")
				append(&tokens.starts, l.p)
				return tokens
			}
		}
	}

	// At the end of input Jison's INITIAL state yields EOF, the title and description states yield
	// an empty value, and the block and style states yield nothing.
	last: Maybe(T)
	#partial switch l.state {
	case .INITIAL:
		last = .EOF
	case .acc_title:
		last = .acc_title_value
	case .acc_descr:
		last = .acc_descr_value
	case .acc_descr_multiline:
		last = .acc_descr_multiline_value
	}
	if t, ok := last.?; ok {
		append(&tokens.types, t)
		append(&tokens.texts, "")
		append(&tokens.starts, n)
	}
	append(&tokens.types, T.END)
	append(&tokens.texts, "")
	append(&tokens.starts, n)
	return tokens
}
