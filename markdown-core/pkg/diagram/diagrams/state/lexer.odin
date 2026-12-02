// Port of src/diagrams/state/lexer.ts.
package diagram_state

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
	// Set when lexing stopped on the grammar's own error rather than on unrecognized text.
	error:  Maybe(string),
}

@(private = "file")
S :: enum u8 {
	INITIAL,
	struct_,
	STATE,
	STATE_STRING,
	STATE_ID,
	SCALE,
	acc_title,
	acc_descr,
	acc_descr_multiline,
	CLASSDEF,
	CLASSDEFID,
	CLASS,
	CLASS_STYLE,
	STYLE,
	STYLEDEF_STYLES,
	NOTE,
	NOTE_ID,
	NOTE_TEXT,
	FLOATING_NOTE,
	FLOATING_NOTE_ID,
}

// const RE_DIRECTION = /direction/gi;
// const RE_STEREOTYPE = /<<(?:fork|join|choice)>>|\[\[(?:fork|join|choice)\]\]/gi;
// const RE_LINE_END = /[\n\r  ]/g;
// const RE_PERCENT = /%%/g;
// const RE_BRACE = /\{/g;
// Each is a matcher in `search`: the start of the first match at or after a byte, or -1.
@(private = "file")
Pattern :: enum u8 {
	Direction,
	Stereotype,
	Line_End,
	Percent,
	Brace,
}

// Case-insensitive match of a lowercase ASCII word, as the grammar's /i flag gives. A pattern
// with /i and no /u matches no other character to an ASCII one.
@(private = "file")
ci :: proc "contextless" (src: string, q: int, w: string) -> bool {
	if q < 0 || q + len(w) > len(src) {
		return false
	}
	for i in 0 ..< len(w) {
		a := w[i]
		c := src[q + i]
		if c != a && !(a >= 97 && a <= 122 && c == a - 32) {
			return false
		}
	}
	return true
}

@(private = "file")
STEREOTYPE_WORDS := [3]string{"fork", "join", "choice"}

@(private = "file")
search :: proc(src: string, pattern: Pattern, q: int) -> int {
	switch pattern {
	case .Direction:
		for i := q; i + 9 <= len(src); i += 1 {
			if src[i] | 32 == 'd' && ci(src, i, "direction") {
				return i
			}
		}
	case .Stereotype:
		for i := q; i + 8 <= len(src); i += 1 {
			c := src[i]
			close: string
			if c == '<' && src[i + 1] == '<' {
				close = ">>"
			} else if c == '[' && src[i + 1] == '[' {
				close = "]]"
			} else {
				continue
			}
			for word in STEREOTYPE_WORDS {
				if ci(src, i + 2, word) && ci(src, i + 2 + len(word), close) {
					return i
				}
			}
		}
	case .Line_End:
		for i := q; i < len(src); i += 1 {
			c := src[i]
			if c == '\n' || c == '\r' {
				return i
			}
			// U+2028 and U+2029.
			if c == 0xe2 && i + 2 < len(src) && src[i + 1] == 0x80 && (src[i + 2] == 0xa8 || src[i + 2] == 0xa9) {
				return i
			}
		}
	case .Percent:
		return shared.index_from(src, "%%", max(q, 0))
	case .Brace:
		return shared.index_from(src, "{", max(q, 0))
	}
	return -1
}

// Finds the next match of a pattern at or after a position, remembering the answer so that
// asking at each token costs one scan of the text in total.
@(private = "file")
Finder :: struct {
	pattern: Pattern,
	from:    int,
	next:    int,
}

@(private = "file")
find :: proc(src: string, f: ^Finder, q: int) -> int {
	if f.next == -2 || q < f.from || (f.next != -1 && q > f.next) {
		f.next = search(src, f.pattern, q)
		f.from = q
	}
	return f.next
}

// The state of `tokenize`, which the upstream keeps in its closure.
@(private = "file")
Lexer :: struct {
	src:             string,
	n:               int,
	using tokens:    Tokens,
	stack:           [dynamic]S,
	state:           S,
	p:               int,
	next_direction:  Finder,
	next_stereotype: Finder,
	next_line_end:   Finder,
	next_percent:    Finder,
	next_brace:      Finder,
	// The last `direction <dir>` of each kind on the line being lexed, and where its keyword ends.
	dir_from:        int,
	dir_to:          int,
	dir_at:          [4]int,
	dir_end:         [4]int,
	// The same for <<fork>>, <<join>>, <<choice>> and their [[ ]] spellings.
	stereo_from:     int,
	stereo_to:       int,
	stereo_at:       [6]int,
}

// `src.charCodeAt(q)` where only ASCII matters: the byte, or -1 past the end (NaN, which equals
// nothing). A byte of a character above ASCII is 128 or more, as no ASCII code is.
@(private = "file")
code :: #force_inline proc "contextless" (l: ^Lexer, q: int) -> int {
	return q >= 0 && q < l.n ? int(l.src[q]) : -1
}

// `isSpace(src.charCodeAt(q))`, for the whole character at `q`.
@(private = "file")
space_at :: proc "contextless" (l: ^Lexer, q: int) -> bool {
	return q < l.n && shared.is_space(shared.rune_at(l.src, q))
}

// The width in bytes of the character at `q`: what the upstream's `j++` steps over.
@(private = "file")
width :: #force_inline proc "contextless" (l: ^Lexer, q: int) -> int {
	return q >= l.n ? 1 : shared.width_at(l.src, q)
}

@(private = "file")
emit :: proc(l: ^Lexer, type: T, s, e: int) {
	append(&l.types, type)
	append(&l.texts, l.src[s:e])
	append(&l.starts, s)
	l.p = e
}

@(private = "file")
emit_text :: proc(l: ^Lexer, type: T, text: string, s, e: int) {
	append(&l.types, type)
	append(&l.texts, text)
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
word :: proc "contextless" (l: ^Lexer, w: string, q: int) -> bool {
	return ci(l.src, q, w)
}

@(private = "file")
is_word_at :: proc "contextless" (l: ^Lexer, q: int) -> bool {
	return shared.is_word(rune(code(l, q)))
}

@(private = "file")
ws_end :: proc "contextless" (l: ^Lexer, q: int) -> int {
	return shared.skip_spaces(l.src, q)
}

@(private = "file")
word_end :: proc "contextless" (l: ^Lexer, q: int) -> int {
	j := q
	for j < l.n && shared.is_word(rune(l.src[j])) {
		j += 1
	}
	return j
}

@(private = "file")
eol :: proc(l: ^Lexer, q: int) -> int {
	k := shared.index_from(l.src, "\n", q)
	return k == -1 ? l.n : k
}

@(private = "file")
line_end :: proc(l: ^Lexer, q: int) -> int {
	k := find(l.src, &l.next_line_end, q)
	return k == -1 ? l.n : k
}

// Rules `.*direction\s+TB[^\n]*` and its three siblings: the first kind, in grammar order,
// found between q and the end of its line.
@(private = "file")
direction :: proc(l: ^Lexer, q: int) -> int {
	if q < l.dir_from || q > l.dir_to {
		first := find(l.src, &l.next_direction, q)
		end := first == -1 ? l.n : line_end(l, q)
		l.dir_from = q
		l.dir_to = end
		l.dir_at = {-1, -1, -1, -1}
		for d := first; d != -1 && d < end; d = find(l.src, &l.next_direction, d + 1) {
			w := ws_end(l, d + 9)
			if w == d + 9 {
				continue
			}
			kind := word(l, "tb", w) ? 0 : word(l, "bt", w) ? 1 : word(l, "rl", w) ? 2 : word(l, "lr", w) ? 3 : -1
			if kind == -1 {
				continue
			}
			l.dir_at[kind] = d
			l.dir_end[kind] = w + 2
		}
	}
	for kind in 0 ..< 4 {
		if l.dir_at[kind] >= q {
			return kind
		}
	}
	return -1
}

@(private = "file")
stereotype :: proc(l: ^Lexer, q: int) -> int {
	if q < l.stereo_from || q > l.stereo_to {
		first := find(l.src, &l.next_stereotype, q)
		end := first == -1 ? l.n : line_end(l, q)
		l.stereo_from = q
		l.stereo_to = end
		l.stereo_at = {-1, -1, -1, -1, -1, -1}
		for d := first; d != -1 && d < end; d = find(l.src, &l.next_stereotype, d + 1) {
			letter := code(l, d + 2) | 32
			l.stereo_at[(code(l, d) == 60 ? 0 : 3) + (letter == 102 ? 0 : letter == 106 ? 1 : 2)] = d
		}
	}
	for kind in 0 ..< 6 {
		if l.stereo_at[kind] >= q {
			return kind
		}
	}
	return -1
}

// The grammar's processId(): an id ends at an inline `%%`, and a text that starts with one is dropped.
@(private = "file")
emit_id :: proc(l: ^Lexer, s, e: int) -> bool {
	at := find(l.src, &l.next_percent, s)
	if at == -1 || at + 2 > e {
		emit(l, .ID, s, e)
		return true
	}
	if at == s {
		l.p = e
		return false
	}
	emit(l, .ID, s, at)
	return true
}

@(private = "file")
finish :: proc(l: ^Lexer, type: T) -> Tokens {
	append(&l.types, type)
	append(&l.texts, "")
	append(&l.starts, l.p)
	return l.tokens
}

// `src.slice(from + units, to)`, where `from` is a byte offset: `units` UTF-16 units after it,
// which may split a pair. The half of a pair that is kept is a lone surrogate, in WTF-8.
@(private = "file")
slice_units :: proc(src: string, from: int, units: int, to: int) -> string {
	at := from
	for _ in 0 ..< units {
		if at >= to {
			return ""
		}
		r, w := shared.decode_at(src, at)
		if r > 0xffff && at + w <= to {
			// The upstream's slice starts at the low half of the pair.
			low := rune(0xdc00 + ((u32(r) - 0x10000) & 0x3ff))
			b := strings.builder_make()
			strings.write_byte(&b, 0xed)
			strings.write_byte(&b, u8(0x80 | (low >> 6) & 0x3f))
			strings.write_byte(&b, u8(0x80 | low & 0x3f))
			strings.write_string(&b, src[at + w:to])
			return strings.to_string(b)
		}
		at += w
	}
	return src[min(at, to):to]
}

tokenize :: proc(src: string) -> Tokens {
	l := Lexer {
		src             = src,
		n               = len(src),
		state           = .INITIAL,
		next_direction  = {pattern = .Direction, next = -2},
		next_stereotype = {pattern = .Stereotype, next = -2},
		next_line_end   = {pattern = .Line_End, next = -2},
		next_percent    = {pattern = .Percent, next = -2},
		next_brace      = {pattern = .Brace, next = -2},
		dir_from        = -1,
		dir_to          = -1,
		dir_at          = {-1, -1, -1, -1},
		stereo_from     = -1,
		stereo_to       = -1,
		stereo_at       = {-1, -1, -1, -1, -1, -1},
	}
	n := l.n

	for {
		p := l.p
		if p >= n {
			// Jison tries the current state's rules once more on the empty remainder.
			#partial switch l.state {
			case .INITIAL:
				emit(&l, .NL, n, n)
			case .acc_title:
				emit(&l, .acc_title_value, n, n)
			case .acc_descr:
				emit(&l, .acc_descr_value, n, n)
			case .acc_descr_multiline:
				emit(&l, .acc_descr_multiline_value, n, n)
			case .CLASSDEFID:
				emit(&l, .CLASSDEF_STYLEOPTS, n, n)
			case .CLASS_STYLE:
				emit(&l, .STYLECLASS, n, n)
			case .STYLEDEF_STYLES:
				emit(&l, .STYLEDEF_STYLEOPTS, n, n)
			case .STATE_STRING:
				emit(&l, .STATE_DESCR, n, n)
			case .FLOATING_NOTE:
				emit(&l, .NOTE_TEXT, n, n)
			case .STATE_ID, .FLOATING_NOTE_ID:
				emit(&l, .ID, n, n)
			}
			return finish(&l, .END)
		}

		c := code(&l, p)
		switch l.state {
		case .INITIAL, .struct_:
			root := l.state == .INITIAL
			lc := c | 32
			if root {
				if lc == 99 && word(&l, "click", p) && !is_word_at(&l, p + 5) {
					emit(&l, .CLICK, p, p + 5)
					continue
				}
				if lc == 104 && word(&l, "href", p) && !is_word_at(&l, p + 4) {
					emit(&l, .HREF, p, p + 4)
					continue
				}
				if c == 34 {
					close := shared.index_from(src, "\"", p + 1)
					if close != -1 {
						emit(&l, .STRING, p, close + 1)
						continue
					}
				}
				if lc == 100 && word(&l, "default", p) && !is_word_at(&l, p + 7) {
					emit(&l, .DEFAULT, p, p + 7)
					continue
				}
				kind := direction(&l, p)
				if kind != -1 {
					emit(&l, T(int(T.direction_tb) + kind), p, eol(&l, l.dir_end[kind]))
					continue
				}
				if c == 10 {
					j := p + 1
					for code(&l, j) == 10 {
						j += 1
					}
					emit(&l, .NL, p, j)
					continue
				}
				if space_at(&l, p) {
					l.p = ws_end(&l, p)
					continue
				}
			} else if c != 10 && space_at(&l, p) {
				j := p + width(&l, p)
				for j < n && code(&l, j) != 10 && space_at(&l, j) {
					j += width(&l, j)
				}
				l.p = j
				continue
			}
			if c == 35 || (c == 37 && code(&l, p + 1) == 37 && code(&l, p + 2) != 123) {
				l.p = eol(&l, p)
				continue
			}
			if lc == 115 {
				if root && word(&l, "scale", p) {
					e := ws_end(&l, p + 5)
					if e > p + 5 {
						emit(&l, .scale, p, e)
						push(&l, .SCALE)
						continue
					}
				}
				if word(&l, "style", p) {
					e := ws_end(&l, p + 5)
					if e > p + 5 {
						emit(&l, .style, p, e)
						push(&l, .STYLE)
						continue
					}
				}
				if word(&l, "state", p) {
					e := ws_end(&l, p + 5)
					if e > p + 5 {
						l.p = e
						push(&l, .STATE)
						continue
					}
					if root && word(&l, "diagram", p + 5) {
						from := word(&l, "-v2", p + 12) ? p + 15 : p + 12
						e = ws_end(&l, from)
						if e > from {
							emit(&l, .SD, p, e)
							continue
						}
					}
				}
			} else if lc == 99 {
				if word(&l, "class", p) {
					def := word(&l, "def", p + 5)
					from := def ? p + 8 : p + 5
					e := ws_end(&l, from)
					if e > from {
						emit(&l, def ? .classDef : .class, p, e)
						push(&l, def ? .CLASSDEF : .CLASS)
						continue
					}
				}
			} else if lc == 97 && root {
				if word(&l, "acctitle", p) || word(&l, "accdescr", p) {
					title := (code(&l, p + 3) | 32) == 116
					q := ws_end(&l, p + 8)
					d := code(&l, q)
					if d == 58 {
						emit(&l, title ? .acc_title : .acc_descr, p, ws_end(&l, q + 1))
						push(&l, title ? .acc_title : .acc_descr)
						continue
					}
					if d == 123 && !title {
						l.p = ws_end(&l, q + 1)
						push(&l, .acc_descr_multiline)
						continue
					}
				}
			}
			if root {
				if c == 123 {
					emit(&l, .STRUCT_START, p, p + 1)
					push(&l, .struct_)
					continue
				}
			} else {
				kind := direction(&l, p)
				if kind != -1 {
					emit(&l, T(int(T.direction_tb) + kind), p, eol(&l, l.dir_end[kind]))
					continue
				}
				if c == 125 {
					emit(&l, .STRUCT_STOP, p, p + 1)
					pop_state(&l)
					continue
				}
				if c == 10 {
					l.p = p + 1
					continue
				}
			}
			if lc == 110 && word(&l, "note", p) {
				e := ws_end(&l, p + 4)
				if e > p + 4 {
					emit(&l, .note, p, e)
					push(&l, .NOTE)
					continue
				}
			}
			if root && lc == 104 && word(&l, "hide empty description", p) && !is_word_at(&l, p + 22) {
				emit(&l, .HIDE_EMPTY, p, p + 22)
				continue
			}
			if c == 91 && code(&l, p + 1) == 42 && code(&l, p + 2) == 93 {
				emit(&l, .EDGE_STATE, p, p + 3)
				continue
			}
			j := p
			for j < n {
				d := code(&l, j)
				if d == 58 || d == 45 || d == 123 || space_at(&l, j) {
					break
				}
				j += width(&l, j)
			}
			if j > p {
				emit_id(&l, p, j)
				continue
			}
			if c == 58 {
				j = p + 1
				for j < n {
					d := code(&l, j)
					if d == 10 || d == 59 {
						break
					}
					if d == 58 {
						after := code(&l, j + 1)
						if j + 1 >= n || after == 58 || after == 10 || after == 59 {
							break
						}
						j += 1
					}
					j += 1
				}
				if j > p + 1 {
					emit_text(&l, .DESCR, shared.js_trim(src[p:j]), p, j)
					continue
				}
				if code(&l, p + 1) == 58 && code(&l, p + 2) == 58 {
					emit(&l, .STYLE_SEPARATOR, p, p + 3)
					continue
				}
			} else if c == 45 && code(&l, p + 1) == 45 {
				if code(&l, p + 2) == 62 {
					emit(&l, .ARROW, p, p + 3)
					continue
				}
				if !root {
					emit(&l, .CONCURRENT, p, p + 2)
					continue
				}
			}
			if !root {
				return finish(&l, .ERROR)
			}
			emit(&l, .INVALID, p, p + 1)
			continue

		case .STATE:
			if c != 10 && space_at(&l, p) {
				j := p + width(&l, p)
				for j < n && code(&l, j) != 10 && space_at(&l, j) {
					j += width(&l, j)
				}
				l.p = j
				continue
			}
			if c == 35 || (c == 37 && code(&l, p + 1) == 37 && code(&l, p + 2) != 123) {
				l.p = eol(&l, p)
				continue
			}
			kind := stereotype(&l, p)
			if kind != -1 {
				at := l.stereo_at[kind]
				choice := kind == 2 || kind == 5
				emit_text(&l, choice ? .CHOICE : kind % 3 == 0 ? .FORK : .JOIN, shared.js_trim(src[p:at]), p, at + (choice ? 10 : 8))
				pop_state(&l)
				continue
			}
			if c == 34 {
				l.p = p + 1
				push(&l, .STATE_STRING)
				continue
			}
			q := c == 10 ? ws_end(&l, p) : p
			if word(&l, "as", q) {
				e := ws_end(&l, q + 2)
				if e > q + 2 {
					emit(&l, .AS, p, e)
					push(&l, .STATE_ID)
					continue
				}
			}
			if c == 10 {
				l.p = p + 1
				pop_state(&l)
				continue
			}
			if c == 123 {
				emit(&l, .STRUCT_START, p, p + 1)
				pop_state(&l)
				push(&l, .struct_)
				continue
			}
			if shared.is_word(rune(c)) {
				first := word_end(&l, p)
				second := ws_end(&l, first)
				if second > first && is_word_at(&l, second) {
					brace := find(src, &l.next_brace, second + 1)
					if brace != -1 && brace < line_end(&l, second) {
						l.error = strings.concatenate(
							{`Error: State name must be a single word. Found: "`, shared.js_trim(src[p:brace + 1]), `"`},
						)
						return finish(&l, .ERROR)
					}
				}
			}
			j := p + width(&l, p)
			for j < n {
				d := code(&l, j)
				if d == 123 || space_at(&l, j) {
					break
				}
				j += width(&l, j)
			}
			emit(&l, .COMPOSIT_STATE, p, j)
			continue

		case .STATE_STRING:
			if c == 34 {
				l.p = p + 1
				pop_state(&l)
				continue
			}
			close := shared.index_from(src, "\"", p)
			emit(&l, .STATE_DESCR, p, close == -1 ? n : close)
			continue

		case .STATE_ID:
			j := p
			for j < n {
				d := code(&l, j)
				if d == 10 || d == 123 {
					break
				}
				j += 1
			}
			if emit_id(&l, p, j) {
				pop_state(&l)
			}
			continue

		case .SCALE:
			if c >= 48 && c <= 57 {
				j := p + 1
				for j < n && code(&l, j) >= 48 && code(&l, j) <= 57 {
					j += 1
				}
				emit(&l, .WIDTH, p, j)
				continue
			}
			q := ws_end(&l, p)
			if q > p && word(&l, "width", q) && !is_word_at(&l, q + 5) {
				l.p = q + 5
				pop_state(&l)
				continue
			}
			return finish(&l, .ERROR)

		case .acc_title:
			emit(&l, .acc_title_value, p, eol(&l, p))
			pop_state(&l)
			continue

		case .acc_descr:
			emit(&l, .acc_descr_value, p, eol(&l, p))
			pop_state(&l)
			continue

		case .acc_descr_multiline:
			if c == 125 {
				l.p = p + 1
				pop_state(&l)
				continue
			}
			close := shared.index_from(src, "}", p)
			emit(&l, .acc_descr_multiline_value, p, close == -1 ? n : close)
			continue

		case .CLASSDEF:
			is_default := word(&l, "default", p) && ws_end(&l, p + 7) > p + 7
			j := is_default ? p + 7 : word_end(&l, p)
			e := ws_end(&l, j)
			if j == p || e == j {
				return finish(&l, .ERROR)
			}
			emit(&l, is_default ? .DEFAULT_CLASSDEF_ID : .CLASSDEF_ID, p, e)
			pop_state(&l)
			push(&l, .CLASSDEFID)
			continue

		case .CLASSDEFID:
			emit(&l, .CLASSDEF_STYLEOPTS, p, eol(&l, p))
			pop_state(&l)
			continue

		case .CLASS:
			j := word_end(&l, p)
			if j == p {
				return finish(&l, .ERROR)
			}
			for code(&l, j) == 44 {
				k := ws_end(&l, j + 1)
				e := word_end(&l, k)
				if e == k {
					break
				}
				j = e
			}
			emit(&l, .CLASSENTITY_IDS, p, j)
			pop_state(&l)
			push(&l, .CLASS_STYLE)
			continue

		case .CLASS_STYLE:
			emit(&l, .STYLECLASS, p, eol(&l, p))
			pop_state(&l)
			continue

		case .STYLE:
			j := p
			for j < n && (shared.is_word(rune(code(&l, j))) || code(&l, j) == 44) {
				j += 1
			}
			e := ws_end(&l, j)
			if j == p || e == j {
				return finish(&l, .ERROR)
			}
			emit(&l, .STYLE_IDS, p, e)
			pop_state(&l)
			push(&l, .STYLEDEF_STYLES)
			continue

		case .STYLEDEF_STYLES:
			emit(&l, .STYLEDEF_STYLEOPTS, p, eol(&l, p))
			pop_state(&l)
			continue

		case .NOTE:
			if word(&l, "left of", p) && !is_word_at(&l, p + 7) {
				emit(&l, .left_of, p, p + 7)
				pop_state(&l)
				push(&l, .NOTE_ID)
				continue
			}
			if word(&l, "right of", p) && !is_word_at(&l, p + 8) {
				emit(&l, .right_of, p, p + 8)
				pop_state(&l)
				push(&l, .NOTE_ID)
				continue
			}
			if c == 34 {
				l.p = p + 1
				pop_state(&l)
				push(&l, .FLOATING_NOTE)
				continue
			}
			return finish(&l, .ERROR)

		case .NOTE_ID:
			q := ws_end(&l, p)
			j := q
			for j < n {
				d := code(&l, j)
				if d == 58 || d == 45 || space_at(&l, j) {
					break
				}
				j += width(&l, j)
			}
			if j == q {
				return finish(&l, .ERROR)
			}
			if emit_id(&l, p, j) {
				pop_state(&l)
				push(&l, .NOTE_TEXT)
			}
			continue

		case .NOTE_TEXT:
			q := ws_end(&l, p)
			if code(&l, q) == 58 {
				j := q + 1
				for j < n {
					d := code(&l, j)
					if d == 58 || d == 10 || d == 59 {
						break
					}
					j += 1
				}
				if j > q + 1 {
					// Mermaid drops two characters here, expecting " :"; with no space before the colon
					// the first character of the note goes too.
					emit_text(&l, .NOTE_TEXT, shared.js_trim(slice_units(src, p, 2, j)), p, j)
					pop_state(&l)
					continue
				}
			}
			k := shared.index_from(src, "\n", p)
			e := -1
			for k != -1 {
				e = ws_end(&l, k)
				if word(&l, "end note", e) && !is_word_at(&l, e + 8) {
					break
				}
				k = shared.index_from(src, "\n", e)
			}
			if k == -1 {
				return finish(&l, .ERROR)
			}
			emit_text(&l, .NOTE_TEXT, shared.js_trim(src[p:e]), p, e + 8)
			pop_state(&l)
			continue

		case .FLOATING_NOTE:
			q := ws_end(&l, p)
			if word(&l, "as", q) {
				emit(&l, .AS, p, ws_end(&l, q + 2))
				pop_state(&l)
				push(&l, .FLOATING_NOTE_ID)
				continue
			}
			if c == 34 {
				l.p = p + 1
				continue
			}
			close := shared.index_from(src, "\"", p)
			emit(&l, .NOTE_TEXT, p, close == -1 ? n : close)
			continue

		case .FLOATING_NOTE_ID:
			if emit_id(&l, p, eol(&l, p)) {
				pop_state(&l)
			}
			continue
		}
	}
}
