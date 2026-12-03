// Port of src/diagrams/block/lexer.ts.
package diagram_block

import "core:strings"
import shared "../../shared"

// The upstream reads the text by UTF-16 units; the port reads it by bytes, and reads a whole
// character where the upstream tests a unit with `isSpace`. Each delimiter is ASCII, and
// `isSpace` gives one answer for both units of a pair, so the two split the text in the same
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
	NODE,
	BLOCK_ARROW,
	ARROW_DIR,
	LLABEL,
	CLASSDEF,
	CLASSDEFID,
	CLASS,
	CLASS_STYLE,
	STYLE_STMNT,
	STYLE_DEFINITION,
	acc_title,
	acc_descr,
	acc_descr_multiline,
}

@(private = "file")
DIRECTIONS := [?]string{"right", "left", "x", "y", "up", "down"}

// Characters that end a node id: ( ) [ { } < > - : = and whitespace.
@(private = "file")
ID_STOP := #partial [128]bool {
	9   = true,
	10  = true,
	11  = true,
	12  = true,
	13  = true,
	32  = true,
	40  = true,
	41  = true,
	45  = true,
	58  = true,
	60  = true,
	61  = true,
	62  = true,
	91  = true,
	123 = true,
	125 = true,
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

@(private = "file")
put :: proc(l: ^Lexer, type: T, text: string, end: int) -> bool {
	append(&l.types, type)
	append(&l.texts, text)
	append(&l.starts, l.p)
	l.p = end
	return true
}

@(private = "file")
emit :: proc(l: ^Lexer, type: T, end: int) -> bool {
	return put(l, type, l.src[l.p:end], end)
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
word :: proc(l: ^Lexer, q: int) -> int {
	q := q
	for q < l.n && shared.is_word(rune(l.src[q])) {
		q += 1
	}
	return q
}

@(private = "file")
starts_with :: proc(l: ^Lexer, text: string, at: int) -> bool {
	return at <= l.n && strings.has_prefix(l.src[at:], text)
}

@(private = "file")
keyword :: proc(l: ^Lexer, text: string) -> bool {
	return starts_with(l, text, l.p) && !shared.is_word(rune(shared.code_at(l.src, l.p + len(text))))
}

@(private = "file")
quote :: proc(l: ^Lexer) -> bool {
	if shared.code_at(l.src, l.p + 1) == 96 {
		push(l, .md_string)
		l.p += 2
	} else {
		push(l, .string)
		l.p += 1
	}
	return true
}

// End of `.+-[xo>]?` at q, or -1.
@(private = "file")
dotted :: proc(l: ^Lexer, q: int) -> int {
	q := q
	if shared.code_at(l.src, q) != 46 {
		return -1
	}
	q += 1
	for shared.code_at(l.src, q) == 46 {
		q += 1
	}
	if shared.code_at(l.src, q) != 45 {
		return -1
	}
	c := shared.code_at(l.src, q + 1)
	return c == 120 || c == 111 || c == 62 ? q + 2 : q + 1
}

// End of a complete link at q, before its trailing whitespace, or -1.
@(private = "file")
link_end :: proc(l: ^Lexer, q: int) -> int {
	q := q
	c := shared.code_at(l.src, q)
	if c == 120 || c == 111 || c == 60 {
		q += 1
	}
	line := shared.code_at(l.src, q)
	if line == 46 {
		return dotted(l, q)
	}
	if line != 45 && line != 61 {
		return -1
	}
	k := q + 1
	for shared.code_at(l.src, k) == line {
		k += 1
	}
	if k - q == 1 {
		return line == 45 ? dotted(l, k) : -1
	}
	head := shared.code_at(l.src, k)
	if head == 120 || head == 111 || head == 62 {
		return k + 1
	}
	return k - q >= 3 ? k : -1
}

@(private = "file")
link :: proc(l: ^Lexer) -> bool {
	e := link_end(l, l.p)
	if e >= 0 {
		return emit(l, .LINK, shared.skip_spaces(l.src, e))
	}
	q := shared.code_at(l.src, l.p) == 60 ? l.p + 1 : l.p
	a := shared.code_at(l.src, q)
	b := shared.code_at(l.src, q + 1)
	if (a == 45 && (b == 45 || b == 46)) || (a == 61 && b == 61) {
		push(l, .LLABEL)
		return emit(l, .START_LINK, shared.skip_spaces(l.src, q + 2))
	}
	return false
}

@(private = "file")
line_state :: proc(l: ^Lexer, type: T) -> bool {
	e := shared.index_from(l.src, "\n", l.p)
	if e == -1 {
		e = l.n
	}
	pop_state(l)
	return emit(l, type, e)
}

// `\w+(,\s*\w+)*`
@(private = "file")
id_list :: proc(l: ^Lexer, type: T, next: S) -> bool {
	k := word(l, l.p)
	if k == l.p {
		return false
	}
	for shared.code_at(l.src, k) == 44 {
		from := shared.skip_spaces(l.src, k + 1)
		to := word(l, from)
		if to == from {
			break
		}
		k = to
	}
	l.state = next
	return emit(l, type, k)
}

@(private = "file")
initial :: proc(l: ^Lexer, c: int) -> bool {
	p := l.p
	if c >= 128 ? shared.is_space(shared.rune_at(l.src, p)) : shared.is_space(rune(c)) {
		l.p = shared.skip_spaces(l.src, p + shared.width_at(l.src, p))
		return true
	}
	q: int
	switch c {
	case 98:
		if starts_with(l, "block", p) {
			if keyword(l, "block-beta") {
				return emit(l, .KEY, p + 10)
			}
			if shared.code_at(l.src, p + 5) == 58 {
				return emit(l, .ID_BLOCK, p + 6)
			}
			if !shared.is_word(rune(shared.code_at(l.src, p + 5))) {
				return emit(l, .KEY, p + 5)
			}
		}
	case 99:
		if starts_with(l, "columns", p) {
			q = shared.skip_spaces(l.src, p + 7)
			if q > p + 7 {
				if starts_with(l, "auto", q) && !shared.is_word(rune(shared.code_at(l.src, q + 4))) {
					return put(l, .COLUMNS, "-1", q + 4)
				}
				e := shared.digits_end(l.src, q)
				if e > q {
					return put(l, .COLUMNS, l.src[q:e], e)
				}
			}
		} else if starts_with(l, "class", p) {
			def := starts_with(l, "Def", p + 5)
			from := def ? p + 8 : p + 5
			q = shared.skip_spaces(l.src, from)
			if q > from {
				push(l, def ? .CLASSDEF : .CLASS)
				return emit(l, def ? .CLASSDEF : .CLASS, q)
			}
		}
	case 34:
		return quote(l)
	case 115:
		if starts_with(l, "space", p) {
			if shared.code_at(l.src, p + 5) == 58 {
				e := shared.digits_end(l.src, p + 6)
				if e > p + 6 {
					return put(l, .SPACE_BLOCK, l.src[p + 6:e], e)
				}
			}
			if !shared.is_word(rune(shared.code_at(l.src, p + 5))) {
				return put(l, .SPACE_BLOCK, "1", p + 5)
			}
		} else if starts_with(l, "style", p) {
			q = shared.skip_spaces(l.src, p + 5)
			if q > p + 5 {
				push(l, .STYLE_STMNT)
				return emit(l, .STYLE, q)
			}
		}
	case 100:
		if keyword(l, "default") {
			return emit(l, .DEFAULT, p + 7)
		}
	case 108:
		if keyword(l, "linkStyle") {
			return emit(l, .LINKSTYLE, p + 9)
		}
	case 105:
		if keyword(l, "interpolate") {
			return emit(l, .INTERPOLATE, p + 11)
		}
	case 97:
		if starts_with(l, "accTitle", p) {
			q = shared.skip_spaces(l.src, p + 8)
			if shared.code_at(l.src, q) == 58 {
				push(l, .acc_title)
				return emit(l, .acc_title, shared.skip_spaces(l.src, q + 1))
			}
		} else if starts_with(l, "accDescr", p) {
			q = shared.skip_spaces(l.src, p + 8)
			d := shared.code_at(l.src, q)
			if d == 58 {
				push(l, .acc_descr)
				return emit(l, .acc_descr, shared.skip_spaces(l.src, q + 1))
			}
			if d == 123 {
				push(l, .acc_descr_multiline)
				l.p = shared.skip_spaces(l.src, q + 1)
				return true
			}
		}
	case 101:
		if keyword(l, "end") {
			return emit(l, .end, shared.skip_spaces(l.src, p + 3))
		}
	case 45:
		if shared.code_at(l.src, p + 1) == 41 {
			push(l, .NODE)
			return emit(l, .NODE_DSTART, p + 2)
		}
		return link(l)
	case 61:
		return link(l)
	case 60:
		if shared.code_at(l.src, p + 1) == 91 {
			push(l, .BLOCK_ARROW)
			return emit(l, .BLOCK_ARROW_START, p + 2)
		}
		return link(l)
	case 40:
		d := shared.code_at(l.src, p + 1)
		n := d == 45 || d == 91 ? 2 : d == 40 ? (shared.code_at(l.src, p + 2) == 40 ? 3 : 2) : 1
		push(l, .NODE)
		return emit(l, .NODE_DSTART, p + n)
	case 41, 123:
		push(l, .NODE)
		return emit(l, .NODE_DSTART, shared.code_at(l.src, p + 1) == c ? p + 2 : p + 1)
	case 62:
		push(l, .NODE)
		return emit(l, .NODE_DSTART, p + 1)
	case 91:
		d := shared.code_at(l.src, p + 1)
		push(l, .NODE)
		return emit(l, .NODE_DSTART, d == 91 || d == 124 || d == 40 || d == 92 || d == 47 ? p + 2 : p + 1)
	case 58:
		e := shared.digits_end(l.src, p + 1)
		if e > p + 1 {
			return put(l, .SIZE, l.src[p + 1:e], e)
		}
		return false
	}

	q = p
	for q < l.n {
		ch := l.src[q]
		if ch < 128 ? ID_STOP[ch] : shared.is_space(shared.rune_at(l.src, q)) {
			break
		}
		q += shared.width_at(l.src, q)
	}
	return q > p && emit(l, .NODE_ID, q)
}

@(private = "file")
node_end :: proc(l: ^Lexer, c: int) -> bool {
	p := l.p
	d := shared.code_at(l.src, p + 1)
	n := 0
	switch c {
	case 34:
		return quote(l)
	case 40:
		n = d == 45 ? 2 : d == 40 ? (shared.code_at(l.src, p + 2) == 40 ? 3 : 2) : 1
	case 41:
		n = d == 41 ? (shared.code_at(l.src, p + 2) == 41 ? 3 : 2) : d == 93 ? 2 : 1
	case 125:
		n = d == 125 ? 2 : 1
	case 45:
		n = d == 41 ? 2 : 0
	case 93:
		n = d == 93 || d == 41 || d == 62 ? 2 : 1
	case 92, 47:
		n = d == 93 ? 2 : 0
	}
	if n == 0 {
		return false
	}
	pop_state(l)
	return emit(l, .NODE_DEND, p + n)
}

@(private = "file")
arrow_dir :: proc(l: ^Lexer, c: int) -> bool {
	p := l.p
	if c == 41 {
		pop_state(l)
		pop_state(l)
		return put(l, .BLOCK_ARROW_END, "]>", shared.skip_spaces(l.src, p + 1))
	}
	from := shared.skip_spaces(l.src, c == 44 ? p + 1 : p)
	for dir in DIRECTIONS {
		if starts_with(l, dir, from) {
			e := shared.skip_spaces(l.src, from + len(dir))
			return put(l, .DIR, l.src[c == 44 ? from : p:e], e)
		}
	}
	return false
}

tokenize :: proc(src: string) -> Tokens {
	l := Lexer {
		src = src,
		n = len(src),
		tokens = {types = make([dynamic]T), texts = make([dynamic]string), starts = make([dynamic]int)},
		stack = make([dynamic]S),
	}
	n := l.n

	for {
		if l.p >= n {
			type: Maybe(T)
			#partial switch l.state {
			case .INITIAL:
				type = .EOF
			case .string:
				type = .STR
			case .CLASSDEFID:
				type = .CLASSDEF_STYLEOPTS
			case .CLASS_STYLE:
				type = .STYLECLASS
			case .STYLE_DEFINITION:
				type = .STYLE_DEFINITION_DATA
			case .acc_title:
				type = .acc_title_value
			case .acc_descr:
				type = .acc_descr_value
			case .acc_descr_multiline:
				type = .acc_descr_multiline_value
			}
			l.p = n
			if t, ok := type.?; ok {
				put(&l, t, "", n)
			}
			break
		}

		c := shared.code_at(l.src, l.p)
		ok := true

		switch l.state {
		case .INITIAL:
			ok = initial(&l, c)

		case .string:
			if c == 34 {
				pop_state(&l)
				l.p += 1
			} else {
				e := shared.index_from(src, `"`, l.p)
				emit(&l, .STR, e == -1 ? n : e)
			}

		case .md_string:
			if c == 96 {
				ok = shared.code_at(l.src, l.p + 1) == 34
				if ok {
					pop_state(&l)
					l.p += 2
				}
			} else if c == 34 {
				ok = false
			} else {
				q := l.p + shared.width_at(src, l.p)
				for q < n {
					ch := src[q]
					if ch == 96 || ch == 34 {
						break
					}
					q += 1
				}
				emit(&l, .MD_STR, q)
			}

		case .NODE:
			ok = node_end(&l, c)

		case .BLOCK_ARROW:
			if c == 34 {
				quote(&l)
			} else if c == 93 && shared.code_at(l.src, l.p + 1) == 62 {
				q := shared.skip_spaces(l.src, l.p + 2)
				ok = shared.code_at(l.src, q) == 40
				if ok {
					push(&l, .ARROW_DIR)
					l.p = q + 1
				}
			} else {
				ok = false
			}

		case .ARROW_DIR:
			ok = arrow_dir(&l, c)

		case .LLABEL:
			if c == 34 {
				if shared.code_at(l.src, l.p + 1) == 96 {
					quote(&l)
				} else {
					emit(&l, .LINK_LABEL, l.p + 1)
					push(&l, .string)
				}
			} else {
				e := link_end(&l, shared.skip_spaces(l.src, l.p))
				ok = e >= 0
				if ok {
					pop_state(&l)
					emit(&l, .LINK, shared.skip_spaces(l.src, e))
				}
			}

		case .CLASSDEF:
			p := l.p
			type := T.DEFAULT_CLASSDEF_ID
			k := starts_with(&l, "DEFAULT", p) ? p + 7 : p
			q := shared.skip_spaces(l.src, k)
			if k == p || q == k {
				type = .CLASSDEF_ID
				k = word(&l, p)
				q = shared.skip_spaces(l.src, k)
			}
			ok = k > p && q > k
			if ok {
				l.state = .CLASSDEFID
				emit(&l, type, q)
			}

		case .CLASSDEFID:
			line_state(&l, .CLASSDEF_STYLEOPTS)

		case .CLASS:
			ok = id_list(&l, .CLASSENTITY_IDS, .CLASS_STYLE)

		case .CLASS_STYLE:
			line_state(&l, .STYLECLASS)

		case .STYLE_STMNT:
			ok = id_list(&l, .STYLE_ENTITY_IDS, .STYLE_DEFINITION)

		case .STYLE_DEFINITION:
			line_state(&l, .STYLE_DEFINITION_DATA)

		case .acc_title:
			line_state(&l, .acc_title_value)

		case .acc_descr:
			line_state(&l, .acc_descr_value)

		case .acc_descr_multiline:
			if c == 125 {
				pop_state(&l)
				l.p += 1
			} else {
				e := shared.index_from(src, "}", l.p)
				emit(&l, .acc_descr_multiline_value, e == -1 ? n : e)
			}
		}

		if !ok {
			append(&l.types, T.ERROR)
			append(&l.texts, "")
			append(&l.starts, l.p)
			return l.tokens
		}
	}

	append(&l.types, T.END)
	append(&l.texts, "")
	append(&l.starts, n)
	return l.tokens
}
