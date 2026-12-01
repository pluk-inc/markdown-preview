// Port of src/diagrams/flowchart/lexer.ts.
package diagram_flowchart

import "core:strings"
import shared "../../shared"

// The upstream reads the text by UTF-16 units; the port reads it by bytes, and reads a whole
// character where the upstream tests a unit against a class with characters above ASCII
// (`isSpace`, `isUnicodeLetter`). Each delimiter is ASCII, so the two split the text in the same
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
	md_string,
	acc_title,
	acc_descr,
	acc_descr_multiline,
	dir,
	text,
	ellipseText,
	trapText,
	edgeText,
	thickEdgeText,
	dottedEdgeText,
	click,
	callbackname,
	callbackargs,
	shapeData,
	shapeDataStr,
}

// The upstream's `NODE_CHAR` table, of the characters of
// 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789!"#$%&\'*+.`?\\_/'.
@(private = "file")
NODE_CHAR :: proc "contextless" (c: rune) -> bool {
	switch c {
	case 'A' ..= 'Z', 'a' ..= 'z', '0' ..= '9', '!', '"', '#', '$', '%', '&', '\'', '*', '+', '.', '`', '?', '\\', '_', '/':
		return true
	}
	return false
}

// Each regular expression of the upstream is a matcher here. A matcher takes the text and the
// offset where the sticky (`y`) expression starts, and gives the offset where its match ends,
// or -1 for none.

// The width in bytes of the character at `q`: what the upstream's `+ 1` steps over.
@(private = "file")
width_at :: proc(src: string, q: int) -> int {
	return q >= len(src) ? 1 : shared.width_at(src, q)
}

// `word\s*<mark>\s*`.
@(private = "file")
word_mark :: proc(src: string, q: int, word: string, mark: u8) -> int {
	if !strings.has_prefix(src[q:], word) {
		return -1
	}
	j := shared.skip_spaces(src, q + len(word))
	if j >= len(src) || src[j] != mark {
		return -1
	}
	return shared.skip_spaces(src, j + 1)
}

// `word\s+`.
@(private = "file")
word_space :: proc(src: string, q: int, word: string) -> int {
	if !strings.has_prefix(src[q:], word) {
		return -1
	}
	j := shared.skip_spaces(src, q + len(word))
	return j > q + len(word) ? j : -1
}

// const RE_ACC_TITLE = /accTitle\s*:\s*/y;
@(private = "file")
RE_ACC_TITLE :: proc(src: string, q: int) -> int {
	return word_mark(src, q, "accTitle", ':')
}

// const RE_ACC_DESCR = /accDescr\s*:\s*/y;
@(private = "file")
RE_ACC_DESCR :: proc(src: string, q: int) -> int {
	return word_mark(src, q, "accDescr", ':')
}

// const RE_ACC_DESCR_ML = /accDescr\s*\{\s*/y;
@(private = "file")
RE_ACC_DESCR_ML :: proc(src: string, q: int) -> int {
	return word_mark(src, q, "accDescr", '{')
}

// const RE_CALL = /call\s+/y;
@(private = "file")
RE_CALL :: proc(src: string, q: int) -> int {
	return word_space(src, q, "call")
}

// const RE_CLICK = /click\s+/y;
@(private = "file")
RE_CLICK :: proc(src: string, q: int) -> int {
	return word_space(src, q, "click")
}

// const RE_NODIR = /(?:\r?\n)*\s*\n/y;
// Every character of a match is a blank, and it ends after the last \n of the blanks at `q`.
@(private = "file")
RE_NODIR :: proc(src: string, q: int) -> int {
	end := -1
	j := q
	for j < len(src) {
		r, w := shared.decode_at(src, j)
		if !shared.is_space(r) {
			break
		}
		j += w
		if r == '\n' {
			end = j
		}
	}
	return end
}

// const RE_DIR = /\s*(?:LR|RL|TB|BT|TD|BR)\b/y;
@(private = "file")
RE_DIR :: proc(src: string, q: int) -> int {
	j := shared.skip_spaces(src, q)
	if j + 2 > len(src) {
		return -1
	}
	switch src[j:j + 2] {
	case "LR", "RL", "TB", "BT", "TD", "BR":
		if !shared.is_word(shared.rune_at(src, j + 2)) {
			return j + 2
		}
	}
	return -1
}

// const RE_DIR_SYM = /\s*[<>^]/y;
@(private = "file")
RE_DIR_SYM :: proc(src: string, q: int) -> int {
	j := shared.skip_spaces(src, q)
	if j < len(src) && (src[j] == '<' || src[j] == '>' || src[j] == '^') {
		return j + 1
	}
	return -1
}

// const RE_DIR_V = /\s*v\b/y;
@(private = "file")
RE_DIR_V :: proc(src: string, q: int) -> int {
	j := shared.skip_spaces(src, q)
	if j < len(src) && src[j] == 'v' && !shared.is_word(shared.rune_at(src, j + 1)) {
		return j + 1
	}
	return -1
}

// const RE_DIRECTION = [
//   /.*direction\s+TB[^\n]*/y,
//   /.*direction\s+BT[^\n]*/y,
//   /.*direction\s+RL[^\n]*/y,
//   /.*direction\s+LR[^\n]*/y,
//   /.*direction\s+TD[^\n]*/y,
// ];
@(private = "file")
DIRECTION_WORDS := [5]string{"TB", "BT", "RL", "LR", "TD"}

// `.*` stops at a line terminator, and backs off from there: the last "direction" of the line
// that the blanks and the word follow is the one that matches. `\s+` can go past the end of the
// line, and `[^\n]*` past a \r.
@(private = "file")
RE_DIRECTION :: proc(src: string, q: int, word: string) -> int {
	term := line_terminator(src, q)
	for s := term - len("direction"); s >= q; s -= 1 {
		if !strings.has_prefix(src[s:], "direction") {
			continue
		}
		j := s + len("direction")
		k := shared.skip_spaces(src, j)
		if k == j || !strings.has_prefix(src[k:], word) {
			continue
		}
		e := shared.index_from(src, "\n", k + len(word))
		return e == -1 ? len(src) : e
	}
	return -1
}

// const RE_LINE_END = /[\n\r  ]/g;
// The offset of the first line terminator from `q`, or the length of the text.
@(private = "file")
line_terminator :: proc(src: string, q: int) -> int {
	j := q
	for j < len(src) {
		r, w := shared.decode_at(src, j)
		if shared.is_line_end(r) {
			return j
		}
		j += w
	}
	return len(src)
}

// `\s*[xo<]?` and then the run of `line` that a link is made of: `CC+[Cxo>]` (`--+[-xo>]`,
// `==+[=xo>]`). `C+` takes all of the run, and gives one back when it is not followed by an end
// mark, so that the last one is the end.
@(private = "file")
solid_link :: proc(src: string, q: int, line: u8) -> int {
	j := shared.skip_spaces(src, q)
	if j < len(src) && (src[j] == 'x' || src[j] == 'o' || src[j] == '<') {
		j += 1
	}
	k := 0
	for j + k < len(src) && src[j + k] == line {
		k += 1
	}
	if k < 2 {
		return -1
	}
	j += k
	if j < len(src) && (src[j] == 'x' || src[j] == 'o' || src[j] == '>') {
		return shared.skip_spaces(src, j + 1)
	}
	if k < 3 {
		return -1
	}
	return shared.skip_spaces(src, j)
}

// `\s*[xo<]?CC\s*`.
@(private = "file")
solid_start :: proc(src: string, q: int, line: u8) -> int {
	j := shared.skip_spaces(src, q)
	if j < len(src) && (src[j] == 'x' || src[j] == 'o' || src[j] == '<') {
		j += 1
	}
	if j + 1 < len(src) && src[j] == line && src[j + 1] == line {
		return shared.skip_spaces(src, j + 2)
	}
	return -1
}

// const RE_LINK = /\s*[xo<]?--+[-xo>]\s*/y;
@(private = "file")
RE_LINK :: proc(src: string, q: int) -> int {
	return solid_link(src, q, '-')
}

// const RE_START_LINK = /\s*[xo<]?--\s*/y;
@(private = "file")
RE_START_LINK :: proc(src: string, q: int) -> int {
	return solid_start(src, q, '-')
}

// const RE_THICK_LINK = /\s*[xo<]?==+[=xo>]\s*/y;
@(private = "file")
RE_THICK_LINK :: proc(src: string, q: int) -> int {
	return solid_link(src, q, '=')
}

// const RE_THICK_START = /\s*[xo<]?==\s*/y;
@(private = "file")
RE_THICK_START :: proc(src: string, q: int) -> int {
	return solid_start(src, q, '=')
}

// const RE_DOTTED_LINK = /\s*[xo<]?-?\.+-[xo>]?\s*/y;
@(private = "file")
RE_DOTTED_LINK :: proc(src: string, q: int) -> int {
	j := shared.skip_spaces(src, q)
	n := len(src)
	if j < n && (src[j] == 'x' || src[j] == 'o' || src[j] == '<') {
		j += 1
	}
	if j < n && src[j] == '-' {
		j += 1
	}
	dots := 0
	for j < n && src[j] == '.' {
		j += 1
		dots += 1
	}
	if dots == 0 || j >= n || src[j] != '-' {
		return -1
	}
	j += 1
	if j < n && (src[j] == 'x' || src[j] == 'o' || src[j] == '>') {
		j += 1
	}
	return shared.skip_spaces(src, j)
}

// const RE_DOTTED_START = /\s*[xo<]?-\.\s*/y;
@(private = "file")
RE_DOTTED_START :: proc(src: string, q: int) -> int {
	j := shared.skip_spaces(src, q)
	if j < len(src) && (src[j] == 'x' || src[j] == 'o' || src[j] == '<') {
		j += 1
	}
	if j + 1 < len(src) && src[j] == '-' && src[j + 1] == '.' {
		return shared.skip_spaces(src, j + 2)
	}
	return -1
}

// const RE_INVIS_LINK = /\s*~~~+\s*/y;
@(private = "file")
RE_INVIS_LINK :: proc(src: string, q: int) -> int {
	j := shared.skip_spaces(src, q)
	k := 0
	for j + k < len(src) && src[j + k] == '~' {
		k += 1
	}
	if k < 3 {
		return -1
	}
	return shared.skip_spaces(src, j + k)
}

// const RE_NEWLINE = /(?:\r?\n)+/y;
@(private = "file")
RE_NEWLINE :: proc(src: string, q: int) -> int {
	j := q
	for {
		if j < len(src) && src[j] == '\n' {
			j += 1
		} else if j + 1 < len(src) && src[j] == '\r' && src[j + 1] == '\n' {
			j += 2
		} else {
			break
		}
	}
	return j > q ? j : -1
}

// const RE_SPACE = /[^\S\n\r]+/y;
@(private = "file")
RE_SPACE :: proc(src: string, q: int) -> int {
	j := q
	for j < len(src) {
		r, w := shared.decode_at(src, j)
		if !shared.is_space(r) || r == '\n' || r == '\r' {
			break
		}
		j += w
	}
	return j > q ? j : -1
}

// const RE_EMPTY_CALL = /\(\s*\)/y;
@(private = "file")
RE_EMPTY_CALL :: proc(src: string, q: int) -> int {
	if q >= len(src) || src[q] != '(' {
		return -1
	}
	j := shared.skip_spaces(src, q + 1)
	return j < len(src) && src[j] == ')' ? j + 1 : -1
}

// const RE_BR = /\n\s*/g;
// `text.replace(RE_BR, '<br/>')`.
@(private = "file")
replace_br :: proc(text: string) -> string {
	if strings.index_byte(text, '\n') == -1 {
		return text
	}
	b := strings.builder_make()
	i := 0
	for i < len(text) {
		if text[i] == '\n' {
			strings.write_string(&b, "<br/>")
			i = shared.skip_spaces(text, i + 1)
		} else {
			strings.write_byte(&b, text[i])
			i += 1
		}
	}
	return strings.to_string(b)
}

// The `b` of `edgeText` when it has none.
@(private = "file")
NONE :: rune(-2)

// The state of `tokenize`, which the upstream keeps in its closure.
@(private = "file")
Lexer :: struct {
	src:         string,
	n:           int,
	using tokens: Tokens,
	stack:       [dynamic]S,
	state:       S,
	p:           int,
	first_graph: bool,
	dir_next:    int,
	at_next:     int,
	line_end:    int,
	dir_failed:  int,
	run_end:     int,
	run_at:      int,
	ws_from:     int,
	ws_to:       int,
	re_at:       int,
	re_end:      int,
	re_proc:     proc(src: string, q: int) -> int,
}

tokenize :: proc(src: string) -> Tokens {
	n := len(src)
	l := Lexer {
		src         = src,
		n           = n,
		state       = .INITIAL,
		p           = 0,
		first_graph = true,
		dir_next    = strings.index(src, "direction"),
		at_next     = strings.index_byte(src, '@'),
		line_end    = -1,
		dir_failed  = 0,
		run_end     = 0,
		run_at      = -1,
		ws_from     = -1,
		ws_to       = -1,
		re_at       = -1,
	}
	l.types = make([dynamic]T)
	l.texts = make([dynamic]string)
	l.starts = make([dynamic]int)
	l.stack = make([dynamic]S)

	lexing: for {
		if l.p >= n {
			type: Maybe(T)
			#partial switch l.state {
			case .INITIAL:
				type = .EOF
			case .acc_title:
				type = .acc_title_value
			case .acc_descr:
				type = .acc_descr_value
			case .acc_descr_multiline:
				type = .acc_descr_multiline_value
			case .click:
				type = .CLICK
			case .callbackname:
				type = .CALLBACKNAME
			case .callbackargs:
				type = .CALLBACKARGS
			}
			if t, has := type.?; has {
				emit(&l, t, n, n)
			}
			break
		}

		p := l.p
		c := shared.rune_at(src, p)
		w := width_at(src, p)
		ok := true

		switch l.state {
		case .INITIAL:
			ok = initial(&l, c)

		case .string:
			if c == '"' {
				if shared.rune_at(src, p + 1) == '`' {
					push(&l, .md_string)
					l.p += 2
				} else {
					pop(&l)
					l.p += 1
				}
			} else {
				e := shared.index_from(src, "\"", p)
				emit(&l, .STR, p, e == -1 ? n : e)
			}

		case .md_string:
			if c == '`' {
				if shared.rune_at(src, p + 1) == '"' {
					pop(&l)
					l.p += 2
				} else {
					ok = false
				}
			} else if c == '"' {
				quote(&l)
			} else {
				q := p + 1
				for q < n {
					ch := src[q]
					if ch == '`' || ch == '"' {
						break
					}
					q += 1
				}
				emit(&l, .MD_STR, p, q)
			}

		case .acc_title, .acc_descr:
			e := shared.index_from(src, "\n", p)
			if e == -1 {
				e = n
			}
			type := l.state == .acc_title ? T.acc_title_value : T.acc_descr_value
			pop(&l)
			emit(&l, type, p, e)

		case .acc_descr_multiline:
			if c == '}' {
				pop(&l)
				l.p += 1
			} else {
				e := shared.index_from(src, "}", p)
				if e == -1 {
					e = n
				}
				emit(&l, .acc_descr_multiline_value, p, e)
			}

		case .dir:
			e: int
			if c == '"' {
				quote(&l)
			} else if e = RE_NODIR(src, p); e >= 0 {
				pop(&l)
				emit(&l, .NODIR, p, e)
			} else if e = RE_DIR(src, p); e >= 0 {
				pop(&l)
				emit(&l, .DIR, p, e)
			} else if e = RE_DIR_SYM(src, p); e >= 0 {
				pop(&l)
				emit(&l, .DIR, p, e)
			} else if e = RE_DIR_V(src, p); e >= 0 {
				pop(&l)
				emit(&l, .DIR, p, e)
			} else {
				ok = invis_link(&l) || opener(&l, c)
			}

		case .text:
			d := shared.rune_at(src, p + w)
			switch c {
			case '"':
				quote(&l)
			case '(', '[', '{':
				opener(&l, c)
			case ']':
				pop(&l)
				if d == ')' {
					emit(&l, .STADIUMEND, p, p + 2)
				} else if d == ']' {
					emit(&l, .SUBROUTINEEND, p, p + 2)
				} else {
					emit(&l, .SQE, p, p + 1)
				}
			case ')':
				pop(&l)
				if d == ']' {
					emit(&l, .CYLINDEREND, p, p + 2)
				} else if d == ')' && shared.rune_at(src, p + 2) == ')' {
					emit(&l, .DOUBLECIRCLEEND, p, p + 3)
				} else {
					emit(&l, .PE, p, p + 1)
				}
			case '|':
				pop(&l)
				emit(&l, .PIPE, p, p + 1)
			case '}':
				pop(&l)
				emit(&l, .DIAMOND_STOP, p, p + 1)
			case:
				if (c == '~' || shared.is_space(c)) && invis_link(&l) {
					break
				}
				q := p + 1
				for q < n && strings.index_byte("[]()|{}\"", src[q]) == -1 {
					q += 1
				}
				emit(&l, .TEXT, p, q)
			}

		case .ellipseText:
			d := shared.rune_at(src, p + w)
			if c == '"' {
				quote(&l)
			} else if (c == '~' || shared.is_space(c)) && invis_link(&l) {
				break
			} else if (c == '-' || c == '/' || c == ')') && d == ')' {
				pop(&l)
				emit(&l, .ELLIPSE_END, p, p + 2)
			} else if c == '(' || c == '[' || c == '{' {
				opener(&l, c)
			} else if c == ')' || c == ']' || c == '}' {
				ok = false
			} else {
				q := p + w
				for q < n {
					ch, cw := shared.decode_at(src, q)
					if ch == '"' || ch == '(' || ch == ')' || ch == '[' || ch == ']' || ch == '{' || ch == '}' {
						break
					}
					if (ch == '-' || ch == '/') && shared.rune_at(src, q + 1) == ')' {
						break
					}
					if (ch == '~' || shared.is_space(ch)) && invis_ahead(&l, q) && link_at(&l, RE_INVIS_LINK, q) >= 0 {
						break
					}
					q += cw
				}
				emit(&l, .TEXT, p, q)
			}

		case .trapText:
			d := shared.rune_at(src, p + w)
			if c == '"' {
				quote(&l)
				break
			}
			if (c == '~' || shared.is_space(c)) && invis_link(&l) {
				break
			}
			switch c {
			case '(':
				if d == '-' || d == '[' || (d == '(' && shared.rune_at(src, p + 2) == '(') {
					opener(&l, c)
				} else if d == ']' {
					pop(&l)
					emit(&l, .TRAPEND, p, p + 2)
				} else {
					opener(&l, c)
				}
			case '[', '{':
				opener(&l, c)
			case '\\':
				if d == ']' {
					pop(&l)
					emit(&l, .TRAPEND, p, p + 2)
				} else {
					emit(&l, .TEXT, p, p + 1)
				}
			case '/':
				if d == ']' {
					pop(&l)
					emit(&l, .INVTRAPEND, p, p + 2)
				} else {
					emit(&l, .TEXT, p, p + 1)
				}
			case ']', ')':
				if d == ']' {
					pop(&l)
					emit(&l, .TRAPEND, p, p + 2)
				} else {
					ok = false
				}
			case '}':
				ok = false
			case:
				if (c == '?' || c == '=') && d == ']' {
					pop(&l)
					emit(&l, .TRAPEND, p, p + 2)
					break
				}
				q := p + 1
				for q < n && strings.index_byte("\\[](){}/", src[q]) == -1 {
					q += 1
				}
				emit(&l, .TEXT, p, q)
			}

		case .edgeText:
			ok = edge_text(&l, c, RE_LINK, '-', NONE)
		case .thickEdgeText:
			ok = edge_text(&l, c, RE_THICK_LINK, '=', NONE)
		case .dottedEdgeText:
			ok = edge_text(&l, c, RE_DOTTED_LINK, '.', '-')

		case .click:
			if c == '"' {
				quote(&l)
			} else if shared.is_space(c) {
				pop(&l)
				l.p += w
			} else {
				q := p + w
				for q < n {
					ch, cw := shared.decode_at(src, q)
					if shared.is_space(ch) {
						break
					}
					q += cw
				}
				emit(&l, .CLICK, p, q)
			}

		case .callbackname:
			if c == '(' {
				e := RE_EMPTY_CALL(src, p)
				pop(&l)
				if e >= 0 {
					l.p = e
				} else {
					push(&l, .callbackargs)
					l.p += 1
				}
			} else {
				e := shared.index_from(src, "(", p)
				if e == -1 {
					e = n
				}
				emit(&l, .CALLBACKNAME, p, e)
			}

		case .callbackargs:
			if c == ')' {
				pop(&l)
				l.p += 1
			} else {
				e := shared.index_from(src, ")", p)
				if e == -1 {
					e = n
				}
				emit(&l, .CALLBACKARGS, p, e)
			}

		case .shapeData:
			if c == '"' {
				push(&l, .shapeDataStr)
				emit(&l, .SHAPE_DATA, p, p + 1)
			} else if c == '}' {
				pop(&l)
				l.p += 1
			} else if c == '^' {
				ok = false
			} else {
				q := p + 1
				for q < n {
					ch := src[q]
					if ch == '}' || ch == '^' || ch == '"' {
						break
					}
					q += 1
				}
				emit(&l, .SHAPE_DATA, p, q)
			}

		case .shapeDataStr:
			if c == '"' {
				pop(&l)
				emit(&l, .SHAPE_DATA, p, p + 1)
			} else {
				e := shared.index_from(src, "\"", p)
				if e == -1 {
					e = n
				}
				append(&l.types, T.SHAPE_DATA)
				append(&l.texts, replace_br(src[p:e]))
				append(&l.starts, p)
				l.p = e
			}
		}

		if !ok {
			append(&l.types, T.ERROR)
			append(&l.texts, "")
			append(&l.starts, l.p)
			return l.tokens
		}
		continue lexing
	}

	append(&l.types, T.END)
	append(&l.texts, "")
	append(&l.starts, n)
	return l.tokens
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
		l.state = pop_safe(&l.stack) or_else l.state
	}
}

@(private = "file")
kw :: proc(l: ^Lexer, word: string) -> bool {
	return strings.has_prefix(l.src[l.p:], word) && !shared.is_word(shared.rune_at(l.src, l.p + len(word)))
}

// First character after any run of whitespace starting at q, skipping one optional x, o or <.
@(private = "file")
link_char :: proc(l: ^Lexer, q: int) -> rune {
	j := q
	if q >= l.ws_from && q <= l.ws_to {
		j = l.ws_to
	} else if shared.is_space(shared.rune_at(l.src, q)) {
		j = shared.skip_spaces(l.src, q)
		l.ws_from = q
		l.ws_to = j
	}
	d := shared.rune_at(l.src, j)
	return d == 'x' || d == 'o' || d == '<' ? shared.rune_at(l.src, j + 1) : d
}

// `link_re` at `q`, for `q` that `link_char` or `invis_ahead` has just read. Each link pattern
// starts with `\s*`, so in a run of blanks it gives what it gives at the end of the run: that is
// tested once for the run, not once for each blank.
@(private = "file")
link_at :: proc(l: ^Lexer, link_re: proc(src: string, q: int) -> int, q: int) -> int {
	j := q >= l.ws_from && q <= l.ws_to ? l.ws_to : q
	if j != l.re_at || link_re != l.re_proc {
		l.re_at, l.re_proc, l.re_end = j, link_re, link_re(l.src, j)
	}
	return l.re_end
}

@(private = "file")
invis_ahead :: proc(l: ^Lexer, q: int) -> bool {
	j := q
	if q >= l.ws_from && q <= l.ws_to {
		j = l.ws_to
	} else if shared.is_space(shared.rune_at(l.src, q)) {
		j = shared.skip_spaces(l.src, q)
		l.ws_from = q
		l.ws_to = j
	}
	return shared.rune_at(l.src, j) == '~'
}

@(private = "file")
quote :: proc(l: ^Lexer) {
	if shared.rune_at(l.src, l.p + 1) == '`' {
		push(l, .md_string)
		l.p += 2
	} else {
		push(l, .string)
		l.p += 1
	}
}

@(private = "file")
invis_link :: proc(l: ^Lexer) -> bool {
	if !invis_ahead(l, l.p) {
		return false
	}
	e := RE_INVIS_LINK(l.src, l.p)
	if e < 0 {
		return false
	}
	emit(l, .LINK, l.p, e)
	return true
}

@(private = "file")
opener :: proc(l: ^Lexer, c: rune) -> bool {
	p := l.p
	d := shared.rune_at(l.src, p + 1)
	if c == '(' {
		if d == '-' {
			push(l, .ellipseText)
			emit(l, .ELLIPSE_START, p, p + 2)
		} else if d == '[' {
			push(l, .text)
			emit(l, .STADIUMSTART, p, p + 2)
		} else if d == '(' && shared.rune_at(l.src, p + 2) == '(' {
			push(l, .text)
			emit(l, .DOUBLECIRCLESTART, p, p + 3)
		} else {
			push(l, .text)
			emit(l, .PS, p, p + 1)
		}
		return true
	}
	if c == '[' {
		if d == '[' {
			push(l, .text)
			emit(l, .SUBROUTINESTART, p, p + 2)
		} else if d == '(' {
			push(l, .text)
			emit(l, .CYLINDERSTART, p, p + 2)
		} else if d == '/' {
			push(l, .trapText)
			emit(l, .TRAPSTART, p, p + 2)
		} else if d == '\\' {
			push(l, .trapText)
			emit(l, .INVTRAPSTART, p, p + 2)
		} else {
			push(l, .text)
			emit(l, .SQS, p, p + 1)
		}
		return true
	}
	if c == '|' {
		push(l, .text)
		emit(l, .PIPE, p, p + 1)
		return true
	}
	if c == '{' {
		push(l, .text)
		emit(l, .DIAMOND_START, p, p + 1)
		return true
	}
	return false
}

@(private = "file")
graph :: proc(l: ^Lexer, length: int) {
	if l.first_graph {
		l.first_graph = false
		push(l, .dir)
	}
	emit(l, .GRAPH, l.p, l.p + length)
}

@(private = "file")
node_string :: proc(l: ^Lexer) -> bool {
	src, n, p := l.src, l.n, l.p
	q := p
	for q < n {
		ch := rune(src[q])
		if NODE_CHAR(ch) {
			q += 1
		} else if ch == '-' && q + 1 < n {
			d := src[q + 1]
			if d == '>' || d == '-' || d == '.' {
				break
			}
			q += 1
		} else {
			break
		}
	}
	if q == p {
		return false
	}
	emit(l, .NODE_STRING, p, q)
	return true
}

@(private = "file")
link :: proc(l: ^Lexer, c: rune) -> bool {
	src, p := l.src, l.p
	d := link_char(l, p)
	e: int
	if d == '-' {
		if e = RE_LINK(src, p); e >= 0 {
			emit(l, .LINK, p, e)
			return true
		}
		if e = RE_START_LINK(src, p); e >= 0 {
			push(l, .edgeText)
			emit(l, .START_LINK, p, e)
			return true
		}
		if e = RE_DOTTED_LINK(src, p); e >= 0 {
			emit(l, .LINK, p, e)
			return true
		}
		if e = RE_DOTTED_START(src, p); e >= 0 {
			push(l, .dottedEdgeText)
			emit(l, .START_LINK, p, e)
			return true
		}
	} else if d == '=' {
		if e = RE_THICK_LINK(src, p); e >= 0 {
			emit(l, .LINK, p, e)
			return true
		}
		if e = RE_THICK_START(src, p); e >= 0 {
			push(l, .thickEdgeText)
			emit(l, .START_LINK, p, e)
			return true
		}
	} else if d == '.' {
		if e = RE_DOTTED_LINK(src, p); e >= 0 {
			emit(l, .LINK, p, e)
			return true
		}
	}
	return c != '-' && c != '=' && c != '.' && invis_link(l)
}

@(private = "file")
initial :: proc(l: ^Lexer, c: rune) -> bool {
	src, n, p := l.src, l.n, l.p
	e: int
	switch c {
	case 'a':
		if strings.has_prefix(src[p:], "acc") {
			if e = RE_ACC_TITLE(src, p); e >= 0 {
				push(l, .acc_title)
				emit(l, .acc_title, p, e)
				return true
			}
			if e = RE_ACC_DESCR(src, p); e >= 0 {
				push(l, .acc_descr)
				emit(l, .acc_descr, p, e)
				return true
			}
			if e = RE_ACC_DESCR_ML(src, p); e >= 0 {
				push(l, .acc_descr_multiline)
				l.p = e
				return true
			}
		}
	case '@':
		if shared.rune_at(src, p + 1) == '{' {
			push(l, .shapeData)
			append(&l.types, T.SHAPE_DATA)
			append(&l.texts, "")
			append(&l.starts, p)
			l.p += 2
			return true
		}
	case 'c':
		if e = RE_CALL(src, p); e >= 0 {
			push(l, .callbackname)
			l.p = e
			return true
		}
		if kw(l, "classDef") {
			emit(l, .CLASSDEF, p, p + 8)
			return true
		}
		if kw(l, "class") {
			emit(l, .CLASS, p, p + 5)
			return true
		}
		if e = RE_CLICK(src, p); e >= 0 {
			push(l, .click)
			l.p = e
			return true
		}
	case '"':
		quote(l)
		return true
	case 's':
		if kw(l, "style") {
			emit(l, .STYLE, p, p + 5)
			return true
		}
		if kw(l, "swimlane-beta") {
			graph(l, 13)
			return true
		}
		if kw(l, "subgraph") {
			emit(l, .subgraph, p, p + 8)
			return true
		}
	case 'd':
		if kw(l, "default") {
			emit(l, .DEFAULT, p, p + 7)
			return true
		}
	case 'l':
		if kw(l, "linkStyle") {
			emit(l, .LINKSTYLE, p, p + 9)
			return true
		}
	case 'i':
		if kw(l, "interpolate") {
			emit(l, .INTERPOLATE, p, p + 11)
			return true
		}
	case 'h':
		// The blank is the fifth character of the token, and can be more than one byte.
		if strings.has_prefix(src[p:], "href") && shared.is_space(shared.rune_at(src, p + 4)) {
			emit(l, .HREF, p, p + 4 + width_at(src, p + 4))
			return true
		}
	case 'f':
		if kw(l, "flowchart-elk") {
			graph(l, 13)
			return true
		}
		if kw(l, "flowchart") {
			graph(l, 9)
			return true
		}
	case 'g':
		if kw(l, "graph") {
			graph(l, 5)
			return true
		}
	case 'e':
		if kw(l, "end") {
			e = shared.skip_spaces(src, p + 3)
			emit(l, .end, p, e)
			return true
		}
	case '_':
		if kw(l, "_self") {
			emit(l, .LINK_TARGET, p, p + 5)
			return true
		}
		if kw(l, "_blank") {
			emit(l, .LINK_TARGET, p, p + 6)
			return true
		}
		if kw(l, "_parent") {
			emit(l, .LINK_TARGET, p, p + 7)
			return true
		}
		if kw(l, "_top") {
			emit(l, .LINK_TARGET, p, p + 4)
			return true
		}
	}

	if l.dir_next != -1 && p >= l.dir_failed {
		if l.dir_next < p {
			l.dir_next = shared.index_from(src, "direction", p)
		}
		if l.dir_next != -1 {
			if l.line_end < p {
				l.line_end = line_terminator(src, p)
			}
			if l.dir_next < l.line_end {
				for word, i in DIRECTION_WORDS {
					if e = RE_DIRECTION(src, p, word); e >= 0 {
						emit(l, T(int(T.direction_tb) + i), p, e)
						return true
					}
				}
				// No direction statement starts anywhere in the rest of this line either.
				l.dir_failed = l.line_end
			}
		}
	}

	// A link id is a run of non-space characters up to its last `@` that is not followed by `{` or `"`.
	if l.at_next != -1 && c != '"' && !shared.is_space(c) {
		if p >= l.run_end {
			if l.at_next < p {
				l.at_next = shared.index_from(src, "@", p)
			}
			q := p
			for q < n {
				ch, cw := shared.decode_at(src, q)
				if ch == '"' || shared.is_space(ch) {
					break
				}
				q += cw
			}
			l.run_end = q
			l.run_at = -1
			if l.at_next != -1 && l.at_next < q {
				for k := min(q, n - 1) - 1; k >= l.at_next; k -= 1 {
					if src[k] != '@' {
						continue
					}
					after := src[k + 1]
					if after != '{' && after != '"' {
						l.run_at = k
						break
					}
				}
			}
		}
		if l.run_at > p {
			emit(l, .LINK_ID, p, l.run_at + 1)
			return true
		}
	}

	if c >= '0' && c <= '9' {
		q := p + 1
		for q < n {
			ch := src[q]
			if ch < '0' || ch > '9' {
				break
			}
			q += 1
		}
		emit(l, .NUM, p, q)
		return true
	}

	switch c {
	case '#':
		emit(l, .BRKT, p, p + 1)
		return true
	case ':':
		if shared.rune_at(src, p + 1) == ':' && shared.rune_at(src, p + 2) == ':' {
			emit(l, .STYLE_SEPARATOR, p, p + 3)
		} else {
			emit(l, .COLON, p, p + 1)
		}
		return true
	case '&':
		emit(l, .AMP, p, p + 1)
		return true
	case ';':
		emit(l, .SEMI, p, p + 1)
		return true
	case ',':
		emit(l, .COMMA, p, p + 1)
		return true
	case '*':
		emit(l, .MULT, p, p + 1)
		return true
	case 'x', 'o':
		return link(l, c) || node_string(l)
	case '<':
		if link(l, c) {
			return true
		}
		emit(l, .TAGSTART, p, p + 1)
		return true
	case '-':
		if link(l, c) || node_string(l) {
			return true
		}
		emit(l, .MINUS, p, p + 1)
		return true
	case '=':
		return link(l, c)
	case '.':
		return link(l, c) || node_string(l)
	case '~':
		return invis_link(l)
	case '(':
		return opener(l, c)
	case '[':
		if shared.rune_at(src, p + 1) == '|' {
			emit(l, .VERTEX_WITH_PROPS_START, p, p + 2)
			return true
		}
		return opener(l, c)
	case '|', '{':
		return opener(l, c)
	case '>':
		push(l, .text)
		emit(l, .TAGEND, p, p + 1)
		return true
	case '^':
		emit(l, .UP, p, p + 1)
		return true
	case '\\':
		if shared.rune_at(src, p + 1) == '|' {
			emit(l, .SEP, p, p + 2)
			return true
		}
		return node_string(l)
	case 'v':
		if !shared.is_word(shared.rune_at(src, p + 1)) {
			emit(l, .DOWN, p, p + 1)
			return true
		}
		return node_string(l)
	}

	if shared.is_space(c) {
		if link(l, c) {
			return true
		}
		if e = RE_NEWLINE(src, p); e >= 0 {
			emit(l, .NEWLINE, p, e)
			return true
		}
		if e = RE_SPACE(src, p); e >= 0 {
			emit(l, .SPACE, p, e)
			return true
		}
		return false
	}

	if c < 128 {
		return node_string(l)
	}
	if shared.is_unicode_letter(c) {
		emit(l, .UNICODE_TEXT, p, p + width_at(src, p))
		return true
	}
	return false
}

@(private = "file")
edge_text :: proc(l: ^Lexer, c: rune, link_re: proc(src: string, q: int) -> int, a, b: rune) -> bool {
	src, n, p := l.src, l.n, l.p
	if c == '"' {
		quote(l)
		return true
	}
	d := link_char(l, p)
	if d == a || d == b {
		e := link_re(src, p)
		if e >= 0 {
			pop(l)
			emit(l, .LINK, p, e)
			return true
		}
	}
	if c == a && (a != '-' || shared.rune_at(src, p + 1) == '-') {
		return false
	}
	q := p + width_at(src, p)
	for q < n {
		ch, cw := shared.decode_at(src, q)
		if ch == '"' {
			break
		}
		if ch == a {
			if a != '-' || shared.rune_at(src, q + 1) == '-' {
				break
			}
		} else if ch == 'x' || ch == 'o' || ch == '<' || ch == b || shared.is_space(ch) {
			dd := link_char(l, q)
			if (dd == a || dd == b) && link_at(l, link_re, q) >= 0 {
				break
			}
		}
		q += cw
	}
	emit(l, .EDGE_TEXT, p, q)
	return true
}
