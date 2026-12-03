// Port of src/diagrams/agentflow/lexer.ts.
package diagram_agentflow

import "core:strings"
import shared "../../shared"

// The upstream reads the text by UTF-16 units; the port reads it by bytes, and reads a whole
// character where the upstream tests a unit against a class with characters above ASCII
// (`isSpace`, `isUnicodeLetter`). Each delimiter is ASCII, so the two split the text in the same
// places. `starts` are byte offsets in `src`; the columns of `locs` are UTF-16 units, as Jison
// counts them.
Tokens :: struct {
	types:  [dynamic]T,
	texts:  [dynamic]string,
	starts: [dynamic]int,
	// Four numbers per token, counted the way Jison counts them:
	// first line, first column, last line, last column. Lines start at 1, columns at 0.
	locs:   [dynamic]int,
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


// The state of `tokenize`, which the upstream keeps in its closure.
@(private = "file")
Lexer :: struct {
	src:          string,
	n:            int,
	using tokens: Tokens,
	stack:        [dynamic]S,
	state:        S,
	p:            int,
	line:         int,
	col:          int,
	first_graph:  bool,
	dir_next:     int,
	at_next:      int,
	line_end:     int,
	dir_failed:   int,
	run_end:      int,
	run_at:       int,
	ws_from:      int,
	ws_to:        int,
	blank_from:   int,
	blank_to:     int,
	no_link:      int,
	no_arrow:     int,
}

// The UTF-16 units of the character at `k`.
@(private = "file")
units_at :: proc(src: string, k: int) -> (units: int, width: int) {
	width = width_at(src, k)
	return width == 4 || width == 6 ? 2 : 1, width
}

// Moves over one match. Jison counts \r\n, \r and \n as one line break each, and after a
// break its column stops at the first U+2028 or U+2029.
@(private = "file")
advance :: proc(l: ^Lexer, e: int) {
	src := l.src
	brk := -1
	for k := l.p; k < e; k += 1 {
		ch := src[k]
		if ch == 10 {
			l.line += 1
			brk = k
		} else if ch == 13 {
			if k + 1 < e && src[k + 1] == 10 {
				k += 1
			}
			l.line += 1
			brk = k
		}
	}
	if brk < 0 {
		l.col += shared.utf16_len(src[l.p:e])
	} else {
		k := brk + 1
		for k < e {
			ch := shared.rune_at(src, k)
			if ch == 0x2028 || ch == 0x2029 {
				break
			}
			k += width_at(src, k)
		}
		l.col = shared.utf16_len(src[brk + 1:min(k, e)])
	}
	l.p = e
}

@(private = "file")
emit :: proc(l: ^Lexer, type: T, e: int) {
	append(&l.types, type)
	append(&l.texts, l.src[l.p:e])
	append(&l.starts, l.p)
	append(&l.locs, l.line, l.col)
	advance(l, e)
	append(&l.locs, l.line, l.col)
}

// For a token that cannot hold a line break.
@(private = "file")
emit_flat :: proc(l: ^Lexer, type: T, e: int) {
	append(&l.types, type)
	append(&l.texts, l.src[l.p:e])
	append(&l.starts, l.p)
	append(&l.locs, l.line, l.col)
	l.col += shared.utf16_len(l.src[l.p:e])
	l.p = e
	append(&l.locs, l.line, l.col)
}

// For a run that Jison matches one character at a time, where \r\n counts as two line breaks.
@(private = "file")
emit_chars :: proc(l: ^Lexer, type: T, e: int) {
	append(&l.types, type)
	append(&l.texts, l.src[l.p:e])
	append(&l.starts, l.p)
	append(&l.locs, l.line, l.col)
	for k := l.p; k < e; {
		ch := l.src[k]
		if ch == 10 || ch == 13 {
			l.line += 1
			l.col = 0
			k += 1
		} else {
			units, width := units_at(l.src, k)
			l.col += units
			k += width
		}
	}
	l.p = e
	append(&l.locs, l.line, l.col)
}

@(private = "file")
emit_text :: proc(l: ^Lexer, type: T, text: string, e: int) {
	append(&l.types, type)
	append(&l.texts, text)
	append(&l.starts, l.p)
	append(&l.locs, l.line, l.col)
	advance(l, e)
	append(&l.locs, l.line, l.col)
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

// End of the run of whitespace starting at q. The last run is kept, so asking again from inside it costs nothing.
@(private = "file")
ws_end :: proc(l: ^Lexer, q: int) -> int {
	if q >= l.ws_from && q <= l.ws_to {
		return l.ws_to
	}
	j := shared.skip_spaces(l.src, q)
	l.ws_from = q
	l.ws_to = j
	return j
}

@(private = "file")
blank_end :: proc(l: ^Lexer, q: int) -> int {
	if q >= l.blank_from && q <= l.blank_to {
		return l.blank_to
	}
	j := q
	for j < l.n && (l.src[j] == ' ' || l.src[j] == '\t') {
		j += 1
	}
	l.blank_from = q
	l.blank_to = j
	return j
}

// End of `\s*--+[x>]\s*` starting at q, or -1.
@(private = "file")
arrow_end :: proc(l: ^Lexer, q: int) -> int {
	src := l.src
	j := ws_end(l, q)
	if j == l.no_arrow || shared.code_at(src, j) != 45 || shared.code_at(src, j + 1) != 45 {
		return -1
	}
	k := j + 2
	for shared.code_at(src, k) == 45 {
		k += 1
	}
	t := shared.code_at(src, k)
	if t == 120 || t == 62 {
		return ws_end(l, k + 1)
	}
	l.no_arrow = j
	return -1
}

@(private = "file")
link :: proc(l: ^Lexer) -> bool {
	src := l.src
	j := ws_end(l, l.p)
	if j == l.no_link || shared.code_at(src, j) != 45 {
		return false
	}
	d := shared.code_at(src, j + 1)
	k := j + 2
	if d == 45 {
		for shared.code_at(src, k) == 45 {
			k += 1
		}
		t := shared.code_at(src, k)
		if t == 120 || t == 62 {
			emit(l, .LINK, ws_end(l, k + 1))
		} else {
			push(l, .edgeText)
			emit(l, .START_LINK, ws_end(l, j + 2))
		}
		return true
	}
	if d == 46 {
		for shared.code_at(src, k) == 46 {
			k += 1
		}
		if shared.code_at(src, k) == 45 {
			emit(l, .LINK, ws_end(l, k + 1))
			return true
		}
	}
	l.no_link = j
	return false
}

// `%%` not followed by `{`, through the end of the line.
@(private = "file")
comment_end :: proc(l: ^Lexer, q: int) -> int {
	src := l.src
	if shared.code_at(src, q) != 37 || shared.code_at(src, q + 1) != 37 || shared.code_at(src, q + 2) == 123 {
		return -1
	}
	e := shared.index_from(src, "\n", q + 2)
	return e == -1 ? l.n : e
}

@(private = "file")
quote :: proc(l: ^Lexer) {
	if shared.code_at(l.src, l.p + 1) == 96 {
		push(l, .md_string)
		advance(l, l.p + 2)
	} else {
		push(l, .string)
		advance(l, l.p + 1)
	}
}

@(private = "file")
opener :: proc(l: ^Lexer, c: rune) -> bool {
	p := l.p
	d := shared.code_at(l.src, p + 1)
	if c == '(' {
		if d == '-' {
			push(l, .ellipseText)
			emit_flat(l, .ELLIPSE_START, p + 2)
		} else if d == '[' {
			push(l, .text)
			emit_flat(l, .STADIUMSTART, p + 2)
		} else if d == '(' && shared.code_at(l.src, p + 2) == '(' {
			push(l, .text)
			emit_flat(l, .DOUBLECIRCLESTART, p + 3)
		} else {
			push(l, .text)
			emit_flat(l, .PS, p + 1)
		}
		return true
	}
	if c == '[' {
		if d == '[' {
			push(l, .text)
			emit_flat(l, .SUBROUTINESTART, p + 2)
		} else if d == '(' {
			push(l, .text)
			emit_flat(l, .CYLINDERSTART, p + 2)
		} else if d == '/' {
			push(l, .trapText)
			emit_flat(l, .TRAPSTART, p + 2)
		} else if d == '\\' {
			push(l, .trapText)
			emit_flat(l, .INVTRAPSTART, p + 2)
		} else {
			push(l, .text)
			emit_flat(l, .SQS, p + 1)
		}
		return true
	}
	if c == '|' {
		push(l, .text)
		emit_flat(l, .PIPE, p + 1)
		return true
	}
	if c == '{' {
		push(l, .text)
		emit_flat(l, .DIAMOND_START, p + 1)
		return true
	}
	return false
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
	emit_flat(l, .NODE_STRING, q)
	return true
}

@(private = "file")
blanks :: proc(l: ^Lexer, from: int) -> int {
	e := from
	for e < l.n && (l.src[e] == ' ' || l.src[e] == '\t') {
		e += 1
	}
	return e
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
				emit(l, .acc_title, e)
				return true
			}
			if e = RE_ACC_DESCR(src, p); e >= 0 {
				push(l, .acc_descr)
				emit(l, .acc_descr, e)
				return true
			}
			if e = RE_ACC_DESCR_ML(src, p); e >= 0 {
				push(l, .acc_descr_multiline)
				advance(l, e)
				return true
			}
		}
		if kw(l, "agentflow-beta") {
			if l.first_graph {
				l.first_graph = false
				push(l, .dir)
			}
			emit_flat(l, .GRAPH, p + 14)
			return true
		}
	case '@':
		if shared.code_at(src, p + 1) == '{' {
			push(l, .shapeData)
			emit_text(l, .SHAPE_DATA, "", p + 2)
			return true
		}
	case 'c':
		if e = RE_CALL(src, p); e >= 0 {
			push(l, .callbackname)
			advance(l, e)
			return true
		}
		if kw(l, "classDef") {
			emit_flat(l, .CLASSDEF, p + 8)
			return true
		}
		if kw(l, "class") {
			emit_flat(l, .CLASS, p + 5)
			return true
		}
		if e = RE_CLICK(src, p); e >= 0 {
			push(l, .click)
			advance(l, e)
			return true
		}
		if kw(l, "connector") {
			emit_flat(l, .connector, p + 9)
			return true
		}
	case '"':
		quote(l)
		return true
	case 's':
		if kw(l, "style") {
			emit_flat(l, .STYLE, p + 5)
			return true
		}
	case 'd':
		if kw(l, "default") {
			emit_flat(l, .DEFAULT, p + 7)
			return true
		}
	case 'l':
		if kw(l, "linkStyle") {
			emit_flat(l, .LINKSTYLE, p + 9)
			return true
		}
	case 'i':
		if kw(l, "interpolate") {
			emit_flat(l, .INTERPOLATE, p + 11)
			return true
		}
	case 'h':
		// The blank is the fifth character of the token, and can be more than one byte.
		if strings.has_prefix(src[p:], "href") && shared.is_space(shared.rune_at(src, p + 4)) {
			emit(l, .HREF, p + 4 + width_at(src, p + 4))
			return true
		}
	case 'f':
		if kw(l, "flow") {
			emit_flat(l, .flow, p + 4)
			return true
		}
	case 'g':
		if kw(l, "global") {
			emit_flat(l, .global, blanks(l, p + 6))
			return true
		}
	case 'e':
		if kw(l, "end") {
			emit_flat(l, .end, blanks(l, p + 3))
			return true
		}
	case '_':
		if kw(l, "_self") {
			emit_flat(l, .LINK_TARGET, p + 5)
			return true
		}
		if kw(l, "_blank") {
			emit_flat(l, .LINK_TARGET, p + 6)
			return true
		}
		if kw(l, "_parent") {
			emit_flat(l, .LINK_TARGET, p + 7)
			return true
		}
		if kw(l, "_top") {
			emit_flat(l, .LINK_TARGET, p + 4)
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
						emit(l, T(int(T.direction_tb) + i), e)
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
			emit_flat(l, .LINK_ID, l.run_at + 1)
			return true
		}
	}

	if c >= '0' && c <= '9' {
		q := p + 1
		for q < n && src[q] >= '0' && src[q] <= '9' {
			q += 1
		}
		emit_flat(l, .NUM, q)
		return true
	}

	switch c {
	case '#':
		emit_flat(l, .BRKT, p + 1)
		return true
	case ':':
		if shared.code_at(src, p + 1) == ':' && shared.code_at(src, p + 2) == ':' {
			emit_flat(l, .STYLE_SEPARATOR, p + 3)
		} else {
			emit_flat(l, .COLON, p + 1)
		}
		return true
	case '&':
		emit_flat(l, .AMP, p + 1)
		return true
	case ';':
		emit_flat(l, .SEMI, p + 1)
		return true
	case ',':
		emit_flat(l, .COMMA, p + 1)
		return true
	case '*':
		emit_flat(l, .MULT, p + 1)
		return true
	case '<':
		emit_flat(l, .TAGSTART, p + 1)
		return true
	case '-':
		if link(l) || node_string(l) {
			return true
		}
		emit_flat(l, .MINUS, p + 1)
		return true
	case '(':
		return opener(l, c)
	case '[':
		if shared.code_at(src, p + 1) == '|' {
			emit_flat(l, .VERTEX_WITH_PROPS_START, p + 2)
			return true
		}
		return opener(l, c)
	case '|', '{':
		return opener(l, c)
	case '>':
		push(l, .text)
		emit_flat(l, .TAGEND, p + 1)
		return true
	case '^':
		emit_flat(l, .UP, p + 1)
		return true
	case '\\':
		if shared.code_at(src, p + 1) == '|' {
			emit_flat(l, .SEP, p + 2)
			return true
		}
		return node_string(l)
	case 'v':
		if !shared.is_word(shared.rune_at(src, p + 1)) {
			emit_flat(l, .DOWN, p + 1)
			return true
		}
		return node_string(l)
	case '%':
		if e = comment_end(l, p); e >= 0 {
			emit(l, .COMMENT, e)
			return true
		}
		return node_string(l)
	}

	if shared.is_space(c) {
		if link(l) {
			return true
		}
		if (c == ' ' || c == '\t') {
			if e = comment_end(l, blank_end(l, p)); e >= 0 {
				emit(l, .COMMENT, e)
				return true
			}
		}
		e = p
		for {
			if shared.code_at(src, e) == 10 {
				e += 1
			} else if shared.code_at(src, e) == 13 && shared.code_at(src, e + 1) == 10 {
				e += 2
			} else {
				break
			}
		}
		if e > p {
			emit(l, .NEWLINE, e)
		} else {
			emit(l, .SPACE, p + width_at(src, p))
		}
		return true
	}

	if c < 128 {
		return node_string(l)
	}
	if shared.is_unicode_letter(c) {
		emit_flat(l, .UNICODE_TEXT, p + width_at(src, p))
		return true
	}
	return false
}

tokenize :: proc(src: string) -> Tokens {
	n := len(src)
	l := Lexer {
		src         = src,
		n           = n,
		state       = .INITIAL,
		p           = 0,
		line        = 1,
		col         = 0,
		first_graph = true,
		dir_next    = strings.index(src, "direction"),
		at_next     = strings.index_byte(src, '@'),
		line_end    = -1,
		dir_failed  = 0,
		run_end     = 0,
		run_at      = -1,
		ws_from     = -1,
		ws_to       = -1,
		blank_from  = -1,
		blank_to    = -1,
		no_link     = -1,
		no_arrow    = -1,
	}
	l.types = make([dynamic]T)
	l.texts = make([dynamic]string)
	l.starts = make([dynamic]int)
	l.locs = make([dynamic]int)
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
				emit_flat(&l, t, n)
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
				if shared.code_at(src, p + 1) == '`' {
					push(&l, .md_string)
					advance(&l, p + 2)
				} else {
					pop(&l)
					advance(&l, p + 1)
				}
			} else {
				e := shared.index_from(src, "\"", p)
				emit(&l, .STR, e == -1 ? n : e)
			}

		case .md_string:
			if c == '`' {
				if shared.code_at(src, p + 1) == '"' {
					pop(&l)
					advance(&l, p + 2)
				} else {
					ok = false
				}
			} else if c == '"' {
				quote(&l)
			} else {
				q := p + 1
				for q < n && src[q] != '`' && src[q] != '"' {
					q += 1
				}
				emit(&l, .MD_STR, q)
			}

		case .acc_title, .acc_descr:
			e := shared.index_from(src, "\n", p)
			if e == -1 {
				e = n
			}
			type := l.state == .acc_title ? T.acc_title_value : T.acc_descr_value
			pop(&l)
			emit(&l, type, e)

		case .acc_descr_multiline:
			if c == '}' {
				pop(&l)
				advance(&l, p + 1)
			} else {
				e := shared.index_from(src, "}", p)
				if e == -1 {
					e = n
				}
				emit(&l, .acc_descr_multiline_value, e)
			}

		case .dir:
			e: int
			if c == '"' {
				quote(&l)
			} else if e = RE_NODIR(src, p); e >= 0 {
				pop(&l)
				emit(&l, .NODIR, e)
			} else if e = RE_DIR(src, p); e >= 0 {
				pop(&l)
				emit(&l, .DIR, e)
			} else if e = RE_DIR_SYM(src, p); e >= 0 {
				pop(&l)
				emit(&l, .DIR, e)
			} else if e = RE_DIR_V(src, p); e >= 0 {
				pop(&l)
				emit(&l, .DIR, e)
			} else {
				ok = opener(&l, c)
			}

		case .text:
			d := shared.code_at(src, p + 1)
			switch c {
			case '"':
				quote(&l)
			case '(', '[', '{':
				opener(&l, c)
			case ']':
				pop(&l)
				if d == ')' {
					emit_flat(&l, .STADIUMEND, p + 2)
				} else if d == ']' {
					emit_flat(&l, .SUBROUTINEEND, p + 2)
				} else {
					emit_flat(&l, .SQE, p + 1)
				}
			case ')':
				pop(&l)
				if d == ']' {
					emit_flat(&l, .CYLINDEREND, p + 2)
				} else if d == ')' && shared.code_at(src, p + 2) == ')' {
					emit_flat(&l, .DOUBLECIRCLEEND, p + 3)
				} else {
					emit_flat(&l, .PE, p + 1)
				}
			case '|':
				pop(&l)
				emit_flat(&l, .PIPE, p + 1)
			case '}':
				pop(&l)
				emit_flat(&l, .DIAMOND_STOP, p + 1)
			case '%':
				// Jison drops the lone `%` from Mermaid's text pattern, so only a comment may start with one.
				if e := comment_end(&l, p); e >= 0 {
					advance(&l, e)
				} else {
					ok = false
				}
			case:
				q := p + 1
				for q < n && strings.index_byte("[]()|{}\"%", src[q]) == -1 {
					q += 1
				}
				emit(&l, .TEXT, q)
			}

		case .ellipseText:
			d := shared.code_at(src, p + 1)
			e: int
			if c == '"' {
				quote(&l)
			} else if e = c == '%' ? comment_end(&l, p) : -1; e >= 0 {
				advance(&l, e)
			} else if (c == '-' || c == '/' || c == ')') && d == ')' {
				pop(&l)
				emit_flat(&l, .ELLIPSE_END, p + 2)
			} else if c == '(' || c == '[' || c == '{' {
				opener(&l, c)
			} else if c == ')' || c == ']' || c == '}' {
				ok = false
			} else {
				q := p + 1
				for q < n {
					ch := src[q]
					if ch == '"' || ch == '(' || ch == ')' || ch == '[' || ch == ']' || ch == '{' || ch == '}' {
						break
					}
					if (ch == '-' || ch == '/') && shared.code_at(src, q + 1) == ')' {
						break
					}
					if ch == '%' && shared.code_at(src, q + 1) == '%' && shared.code_at(src, q + 2) != '{' {
						break
					}
					q += 1
				}
				emit_chars(&l, .TEXT, q)
			}

		case .trapText:
			d := shared.code_at(src, p + 1)
			if c == '"' {
				quote(&l)
				break
			}
			switch c {
			case '(':
				if d == '-' || d == '[' || (d == '(' && shared.code_at(src, p + 2) == '(') {
					opener(&l, c)
				} else if d == ']' {
					pop(&l)
					emit_flat(&l, .TRAPEND, p + 2)
				} else {
					opener(&l, c)
				}
			case '[', '{':
				opener(&l, c)
			case '\\':
				if d == ']' {
					pop(&l)
					emit_flat(&l, .TRAPEND, p + 2)
				} else {
					emit_flat(&l, .TEXT, p + 1)
				}
			case '/':
				if d == ']' {
					pop(&l)
					emit_flat(&l, .INVTRAPEND, p + 2)
				} else {
					emit_flat(&l, .TEXT, p + 1)
				}
			case ']', ')':
				if d == ']' {
					pop(&l)
					emit_flat(&l, .TRAPEND, p + 2)
				} else {
					ok = false
				}
			case '}':
				ok = false
			case '%':
				if e := comment_end(&l, p); e >= 0 {
					advance(&l, e)
				} else {
					ok = false
				}
			case:
				if (c == '?' || c == '=') && d == ']' {
					pop(&l)
					emit_flat(&l, .TRAPEND, p + 2)
					break
				}
				q := p + 1
				for q < n && strings.index_byte("\\[](){}/%", src[q]) == -1 {
					q += 1
				}
				emit(&l, .TEXT, q)
			}

		case .edgeText:
			if c == '"' {
				quote(&l)
				break
			}
			if e := arrow_end(&l, p); e >= 0 {
				pop(&l)
				emit(&l, .LINK, e)
				break
			}
			if c == '-' && shared.code_at(src, p + 1) == '-' {
				ok = false
				break
			}
			q := p + w
			for q < n {
				ch, cw := shared.decode_at(src, q)
				if ch == '"' {
					break
				}
				if ch == '-' {
					if shared.code_at(src, q + 1) == '-' {
						break
					}
				} else if shared.is_space(ch) && arrow_end(&l, q) >= 0 {
					break
				}
				q += cw
			}
			emit_chars(&l, .EDGE_TEXT, q)

		case .click:
			if c == '"' {
				quote(&l)
			} else if shared.is_space(c) {
				pop(&l)
				advance(&l, p + w)
			} else {
				q := p + w
				for q < n {
					ch, cw := shared.decode_at(src, q)
					if shared.is_space(ch) {
						break
					}
					q += cw
				}
				emit_flat(&l, .CLICK, q)
			}

		case .callbackname:
			if c == '(' {
				e := RE_EMPTY_CALL(src, p)
				pop(&l)
				if e >= 0 {
					advance(&l, e)
				} else {
					push(&l, .callbackargs)
					advance(&l, p + 1)
				}
			} else {
				e := shared.index_from(src, "(", p)
				if e == -1 {
					e = n
				}
				emit(&l, .CALLBACKNAME, e)
			}

		case .callbackargs:
			if c == ')' {
				pop(&l)
				advance(&l, p + 1)
			} else {
				e := shared.index_from(src, ")", p)
				if e == -1 {
					e = n
				}
				emit(&l, .CALLBACKARGS, e)
			}

		case .shapeData:
			if c == '"' {
				push(&l, .shapeDataStr)
				emit_flat(&l, .SHAPE_DATA, p + 1)
			} else if c == '}' {
				pop(&l)
				advance(&l, p + 1)
			} else if c == '^' {
				ok = false
			} else {
				q := p + 1
				for q < n && src[q] != '}' && src[q] != '^' && src[q] != '"' {
					q += 1
				}
				emit(&l, .SHAPE_DATA, q)
			}

		case .shapeDataStr:
			if c == '"' {
				pop(&l)
				emit_flat(&l, .SHAPE_DATA, p + 1)
			} else {
				e := shared.index_from(src, "\"", p)
				if e == -1 {
					e = n
				}
				emit_text(&l, .SHAPE_DATA, replace_br(src[p:e]), e)
			}
		}

		if !ok {
			append(&l.types, T.ERROR)
			append(&l.texts, "")
			append(&l.starts, l.p)
			append(&l.locs, l.line, l.col, l.line, l.col)
			return l.tokens
		}
		continue lexing
	}

	append(&l.types, T.END)
	append(&l.texts, "")
	append(&l.starts, n)
	append(&l.locs, l.line, l.col, l.line, l.col)
	return l.tokens
}
