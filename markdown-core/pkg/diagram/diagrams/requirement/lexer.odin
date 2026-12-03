// Port of src/diagrams/requirement/lexer.ts.
package diagram_requirement

import "core:strings"
import shared "../../shared"
import common "../common"

// The upstream reads the text by UTF-16 units; the port reads it by bytes, and reads a whole
// character where the upstream tests a unit against a class with characters above ASCII
// (`isSpace`, `isLineEnd`). Each delimiter is ASCII, so the two split the text in the same
// places. `starts` are byte offsets in `src`: the parser turns one into UTF-16 units when it
// reports an error.
Tokens :: struct {
	types:  [dynamic]T,
	texts:  [dynamic]string,
	starts: [dynamic]int,
}

@(private = "file")
S :: enum u8 {
	INITIAL,
	string,
	style,
	acc_title,
	acc_descr,
	acc_descr_multiline,
}

@(private = "file")
LONGEST_KEYWORD :: 22

// Characters that end an unquoted string: `:,{<>-=` and line breaks.
@(private = "file")
is_stop :: proc "contextless" (c: u8) -> bool {
	switch c {
	case ':', ',', '\r', '\n', '{', '<', '>', '-', '=':
		return true
	}
	return false
}

// const RE_ACC_TITLE = /accTitle\s*:\s*/iy;
// const RE_ACC_DESCR = /accDescr\s*:\s*/iy;
// const RE_ACC_DESCR_ML = /accDescr\s*\{\s*/iy;
// `word`, spaces, `sep` and spaces at byte `at`: the end of the match, or -1.
@(private = "file")
acc_at :: proc "contextless" (src: string, at: int, word: string, sep: u8) -> int {
	if !common.word_at(src, at, word) {
		return -1
	}
	q := shared.skip_spaces(src, at + len(word))
	if q >= len(src) || src[q] != sep {
		return -1
	}
	return shared.skip_spaces(src, q + 1)
}

// const RE_DIRECTION = /direction\s+(?:(TB)|(BT)|(RL)|LR)/gi;
// The kind (0 TB, 1 BT, 2 RL, 3 LR) and the end of a match at byte `at`, or -1.
@(private = "file")
direction_at :: proc "contextless" (src: string, at: int) -> (kind: int, end: int) {
	if !common.word_at(src, at, "direction") {
		return -1, -1
	}
	q := at + len("direction")
	r := shared.skip_spaces(src, q)
	if r == q {
		return -1, -1
	}
	switch {
	case common.word_at(src, r, "tb"):
		return 0, r + 2
	case common.word_at(src, r, "bt"):
		return 1, r + 2
	case common.word_at(src, r, "rl"):
		return 2, r + 2
	case common.word_at(src, r, "lr"):
		return 3, r + 2
	}
	return -1, -1
}

// The state of `tokenize`, which the upstream keeps in its closure.
@(private = "file")
Lexer :: struct {
	src:        string,
	n:          int,
	using out:  Tokens,
	stack:      [dynamic]S,
	state:      S,
	p:          int,
	dir_starts: [4][dynamic]int,
	dir_ends:   [4][dynamic]int,
	dir_seen:   [4]int,
	any_dir:    bool,
	line_end:   int,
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
pop :: proc(l: ^Lexer) {
	if len(l.stack) > 0 {
		l.state = l.stack[len(l.stack) - 1]
		resize(&l.stack, len(l.stack) - 1)
	}
}

@(private = "file")
line_break :: proc(l: ^Lexer, q: int) -> int {
	e := strings.index_byte(l.src[q:], '\n')
	return e == -1 ? l.n : q + e
}

// `.*direction\s+XX[^\n]*`: the last such statement that starts on this line decides the token.
@(private = "file")
direction :: proc(l: ^Lexer) -> bool {
	if l.line_end < l.p {
		// const RE_LINE_END = /[\n\r  ]/g;
		l.line_end = l.n
		for q := l.p; q < l.n; q += shared.width_at(l.src, q) {
			if shared.is_line_end(shared.rune_at(l.src, q)) {
				l.line_end = q
				break
			}
		}
		for k in 0 ..< 4 {
			list := l.dir_starts[k][:]
			j := l.dir_seen[k]
			for j < len(list) && list[j] <= l.line_end {
				j += 1
			}
			l.dir_seen[k] = j
		}
	}
	for k in 0 ..< 4 {
		j := l.dir_seen[k] - 1
		if j >= 0 && l.dir_starts[k][j] >= l.p {
			emit(l, T(int(T.direction_tb) + k), l.p, line_break(l, l.dir_ends[k][j]))
			return true
		}
	}
	return false
}

@(private = "file")
initial :: proc(l: ^Lexer, c: u8) -> bool {
	src, p, n := l.src, l.p, l.n
	lower := c | 32
	if lower == 't' && common.word_at(src, p + 1, "itle") && shared.is_space(shared.rune_at(src, p + 5)) {
		start := p + 5 + shared.width_at(src, p + 5)
		q := start
		for q < n {
			d := src[q]
			if d == '#' || d == '\n' || d == ';' {
				break
			}
			q += 1
		}
		if q > start {
			emit(l, .title, p, q)
			return true
		}
	}
	if lower == 'a' && p + 2 < n && src[p + 1] | 32 == 'c' && src[p + 2] | 32 == 'c' {
		e: int
		if e = acc_at(src, p, "acctitle", ':'); e >= 0 {
			push(l, .acc_title)
			emit(l, .acc_title, p, e)
			return true
		}
		if e = acc_at(src, p, "accdescr", ':'); e >= 0 {
			push(l, .acc_descr)
			emit(l, .acc_descr, p, e)
			return true
		}
		if e = acc_at(src, p, "accdescr", '{'); e >= 0 {
			push(l, .acc_descr_multiline)
			l.p = e
			return true
		}
	}
	r := shared.rune_at(src, p)
	if l.any_dir && !shared.is_line_end(r) && direction(l) {
		return true
	}

	if c == '\n' || (c == '\r' && p + 1 < n && src[p + 1] == '\n') {
		q := p
		for q < n {
			d := src[q]
			if d == '\n' {
				q += 1
			} else if d == '\r' && q + 1 < n && src[q + 1] == '\n' {
				q += 2
			} else {
				break
			}
		}
		emit(l, .NEWLINE, p, q)
		return true
	}
	if shared.is_space(r) {
		l.p = shared.skip_spaces(src, p)
		return true
	}
	if c == '#' || c == '%' {
		l.p = line_break(l, p)
		return true
	}

	if shared.is_word(rune(c)) {
		q := p + 1
		for q < n && shared.is_word(rune(src[q])) {
			q += 1
		}
		if q - p <= LONGEST_KEYWORD {
			buf: [LONGEST_KEYWORD]u8
			for k in 0 ..< q - p {
				d := src[p + k]
				buf[k] = d >= 'A' && d <= 'Z' ? d + 32 : d
			}
			if kw, ok := keyword(string(buf[:q - p])); ok {
				if kw == .STYLE || kw == .CLASSDEF || kw == .CLASS {
					push(l, .style)
				}
				emit(l, kw, p, q)
				return true
			}
		}
		for q < n {
			d := src[q]
			if d < 128 && is_stop(d) {
				break
			}
			q += 1
		}
		append(&l.types, T.unqString)
		append(&l.texts, shared.js_trim(src[p:q]))
		append(&l.starts, p)
		l.p = q
		return true
	}

	switch c {
	case '{':
		emit(l, .STRUCT_START, p, p + 1)
		return true
	case '}':
		emit(l, .STRUCT_STOP, p, p + 1)
		return true
	case ':':
		if p + 2 < n && src[p + 1] == ':' && src[p + 2] == ':' {
			emit(l, .STYLE_SEPARATOR, p, p + 3)
		} else {
			emit(l, .COLONSEP, p, p + 1)
		}
		return true
	case '<':
		if p + 1 >= n || src[p + 1] != '-' {
			return false
		}
		emit(l, .END_ARROW_L, p, p + 2)
		return true
	case '-':
		if p + 1 < n && src[p + 1] == '>' {
			emit(l, .END_ARROW_R, p, p + 2)
		} else {
			emit(l, .LINE, p, p + 1)
		}
		return true
	case '"':
		push(l, .string)
		l.p += 1
		return true
	case ',':
		emit(l, .COMMA, p, p + 1)
		return true
	}
	return false
}

@(private = "file")
style :: proc(l: ^Lexer, c: u8) -> bool {
	p := l.p
	if shared.is_word(rune(c)) {
		q := p + 1
		for q < l.n && shared.is_word(rune(l.src[q])) {
			q += 1
		}
		emit(l, .ALPHA, p, q)
		return true
	}
	switch c {
	case ':':
		emit(l, .COLON, p, p + 1)
		return true
	case ';':
		emit(l, .SEMICOLON, p, p + 1)
		return true
	case '%':
		emit(l, .PERCENT, p, p + 1)
		return true
	case '-':
		emit(l, .MINUS, p, p + 1)
		return true
	case '#':
		emit(l, .BRKT, p, p + 1)
		return true
	case ' ':
		l.p += 1
		return true
	case '"':
		push(l, .string)
		l.p += 1
		return true
	case '\n':
		pop(l)
		l.p += 1
		return true
	case ',':
		emit(l, .COMMA, p, p + 1)
		return true
	}
	return false
}

// Produces the token stream of Mermaid's requirement lexer. Its rules are tried in order and
// the first match wins, so a line that holds a direction statement anywhere is one token.
tokenize :: proc(src: string) -> Tokens {
	l := Lexer {
		src      = src,
		n        = len(src),
		line_end = -1,
	}
	l.types = make([dynamic]T)
	l.texts = make([dynamic]string)
	l.starts = make([dynamic]int)
	l.stack = make([dynamic]S)

	// Where each kind of direction statement starts and where its keyword ends, found in one pass.
	for k in 0 ..< 4 {
		l.dir_starts[k] = make([dynamic]int)
		l.dir_ends[k] = make([dynamic]int)
	}
	for q := 0; q < l.n; {
		kind, end := direction_at(src, q)
		if kind < 0 {
			q += 1
			continue
		}
		append(&l.dir_starts[kind], q)
		append(&l.dir_ends[kind], end)
		l.any_dir = true
		q = end
	}

	for l.p < l.n {
		c := src[l.p]
		ok := true
		switch l.state {
		case .INITIAL:
			ok = initial(&l, c)
		case .style:
			ok = style(&l, c)
		case .string:
			if c == '"' {
				pop(&l)
				l.p += 1
			} else {
				e := strings.index_byte(src[l.p:], '"')
				emit(&l, .qString, l.p, e == -1 ? l.n : l.p + e)
			}
		case .acc_title:
			pop(&l)
			emit(&l, .acc_title_value, l.p, line_break(&l, l.p))
		case .acc_descr:
			pop(&l)
			emit(&l, .acc_descr_value, l.p, line_break(&l, l.p))
		case .acc_descr_multiline:
			if c == '}' {
				pop(&l)
				l.p += 1
			} else {
				e := strings.index_byte(src[l.p:], '}')
				emit(&l, .acc_descr_multiline_value, l.p, e == -1 ? l.n : l.p + e)
			}
		}
		if !ok {
			append(&l.types, T.ERROR)
			append(&l.texts, "")
			append(&l.starts, l.p)
			return l.out
		}
	}

	// At the end of input Jison still tries the rules that can match nothing, once.
	last: Maybe(T)
	switch l.state {
	case .INITIAL:
		last = .EOF
	case .string:
		last = .qString
	case .acc_title:
		last = .acc_title_value
	case .acc_descr:
		last = .acc_descr_value
	case .acc_descr_multiline:
		last = .acc_descr_multiline_value
	case .style:
	}
	if t, ok := last.?; ok {
		emit(&l, t, l.n, l.n)
	}
	emit(&l, .END, l.n, l.n)
	return l.out
}
