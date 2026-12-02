// Port of src/diagrams/sequence/lexer.ts.
package diagram_sequence

import "base:intrinsics"
import "core:simd"
import "core:strings"
import shared "../../shared"

// The upstream reads the text by UTF-16 units; the port reads it by bytes, and reads a whole
// character where the upstream tests a unit against a class with characters above ASCII
// (`isSpace`, the classes of `has`). Each delimiter is ASCII, and the classes give one answer
// for both units of a pair, so the two split the text in the same places. `starts` are byte
// offsets in `src`: the parser turns one into UTF-16 units when it reports an error.
Tokens :: struct {
	types:  [dynamic]T,
	texts:  [dynamic]string,
	starts: [dynamic]int,
}

@(private = "file")
S :: enum u8 {
	INITIAL,
	ID,
	ALIAS,
	LINE,
	CONFIG,
	acc_title,
	acc_descr,
	acc_descr_multiline,
}

@(private = "file")
C :: enum u8 {
	ActorStart,
	ActorRest,
	Id,
	IdWide,
	Line,
	Menu,
}

// Character classes of Mermaid's lexer rules, for ASCII. Other characters are tested by isSpace.
@(private = "file")
CLASS := #partial [128]bit_set[C] {}

@(private = "file", init)
init_class :: proc "contextless" () {
	has_char :: proc "contextless" (set: string, c: int) -> bool {
		for i in 0 ..< len(set) {
			if int(set[i]) == c {
				return true
			}
		}
		return false
	}
	for c in 0 ..< 128 {
		ws := c == 32 || (c >= 9 && c <= 13)
		bits: bit_set[C]
		if !has_char("/\\+()<->:\n,;", c) {
			bits += {.ActorStart}
		}
		if !has_char("+<->:\n,;", c) {
			bits += {.ActorRest}
		}
		if !has_char("<>:\n,;@", c) {
			bits += {.IdWide}
			if !ws {
				bits += {.Id}
			}
		}
		if !has_char("#\n;", c) {
			bits += {.Line}
		}
		if !has_char("/\\+()<>:\n,;-", c) && !ws {
			bits += {.Menu}
		}
		CLASS[c] = bits
	}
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
	next_nl:      int,
}

// `src.charCodeAt(q)` where only ASCII matters: the byte, or -1 past the end (NaN, which equals
// nothing). A byte of a character above ASCII is 128 or more, as no ASCII code is.
@(private = "file")
code :: #force_inline proc "contextless" (l: ^Lexer, q: int) -> int {
	return q >= 0 && q < l.n ? int(l.src[q]) : -1
}

// The width in bytes of the character at `q`: what the upstream's `+ 1` steps over.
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
emit_text :: proc(l: ^Lexer, type: T, s, e: int, text: string) {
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
eol :: proc(l: ^Lexer, q: int) -> int {
	if l.next_nl < q {
		l.next_nl = shared.index_from(l.src, "\n", q)
		if l.next_nl == -1 {
			l.next_nl = l.n
		}
	}
	return l.next_nl
}

@(private = "file")
has :: proc(l: ^Lexer, q: int, bit: C) -> bool {
	c := code(l, q)
	if c >= 0 && c < 128 {
		return bit in CLASS[c]
	}
	return bit == .Id || bit == .Menu ? !shared.is_space(shared.rune_at(l.src, q)) : true
}

// Matches a lowercase literal without regard to the case of the source.
@(private = "file")
ci :: proc(l: ^Lexer, q: int, word: string) -> bool {
	for k in 0 ..< len(word) {
		w := int(word[k])
		c := code(l, q + k)
		if w >= 97 && w <= 122 ? (c | 32) != w : c != w {
			return false
		}
	}
	return true
}

@(private = "file")
is_word_at :: proc(l: ^Lexer, q: int) -> bool {
	return shared.is_word(rune(code(l, q)))
}

@(private = "file")
word :: proc(l: ^Lexer, lit: string) -> bool {
	return ci(l, l.p, lit) && !is_word_at(l, l.p + len(lit))
}

@(private = "file")
skip_ws :: proc(l: ^Lexer, q: int) -> int {
	return shared.skip_spaces(l.src, q)
}

@(private = "file")
space_at :: proc(l: ^Lexer, q: int) -> bool {
	return shared.is_space(shared.rune_at(l.src, q))
}

@(private = "file")
skip_same_line :: proc(l: ^Lexer) -> bool {
	q := l.p
	for q < l.n {
		r, w := shared.decode_at(l.src, q)
		if r == 10 || !shared.is_space(r) {
			break
		}
		q += w
	}
	if q == l.p {
		return false
	}
	l.p = q
	return true
}

// The end of the run of `.Line` characters from `q`: the first `#`, line feed, or `;`, or the
// end of the text. Each of the three is ASCII and a character above ASCII is never one of them
// (`has`), and no step of `width` goes over an ASCII byte (`decode_at` reads a byte that does
// not continue a character as one character), so the first of the three bytes is where the
// upstream's scan by units stops. One forward scan that stops at the first of the three, 16
// bytes in a step where the processor has vectors and the bytes that are left one at a time:
// a scan for each byte over the rest of the line would read a line of many `A->B: x;` again
// for each message.
line_run :: proc(l: ^Lexer, q: int) -> int #no_bounds_check {
	e := q
	when simd.HAS_HARDWARE_SIMD {
		lf: simd.u8x16 = '\n'
		hash: simd.u8x16 = '#'
		semi: simd.u8x16 = ';'
		// To the 16 bytes that have one; the loop below finds its place.
		for ; e + 16 <= l.n; e += 16 {
			v := intrinsics.unaligned_load((^simd.u8x16)(raw_data(l.src[e:])))
			if simd.reduce_or(simd.bit_or(simd.bit_or(simd.lanes_eq(v, lf), simd.lanes_eq(v, hash)), simd.lanes_eq(v, semi))) != 0 {
				break
			}
		}
	}
	for e < l.n {
		switch l.src[e] {
		case '\n', '#', ';':
			return e
		}
		e += 1
	}
	return e
}

// The scan of `line_run` by characters, as the upstream reads it: for its test.
@(private)
line_run_by_characters :: proc(src: string, q: int) -> int {
	l := Lexer{src = src, n = len(src)}
	q := q
	for q < l.n && has(&l, q, .Line) {
		q += width(&l, q)
	}
	return q
}

// `line_run` for its test.
@(private)
line_run_of :: proc(src: string, q: int) -> int {
	l := Lexer{src = src, n = len(src)}
	return line_run(&l, q)
}

@(private = "file")
begin :: proc(l: ^Lexer, type: T, length: int, next: S) {
	emit(l, type, l.p, l.p + length)
	push(l, next)
}

@(private = "file")
keyword :: proc(l: ^Lexer, lit: string, type: T, next: Maybe(S) = nil) -> bool {
	if !word(l, lit) {
		return false
	}
	emit(l, type, l.p, l.p + len(lit))
	if s, ok := next.?; ok {
		push(l, s)
	}
	return true
}

// The actor menu keywords count only when spaces and the start of a name follow.
@(private = "file")
menu :: proc(l: ^Lexer, lit: string, type: T) -> bool {
	if !ci(l, l.p, lit) {
		return false
	}
	q := l.p + len(lit)
	c := code(l, q)
	if c != 32 && c != 9 {
		return false
	}
	for c == 32 || c == 9 {
		q += 1
		c = code(l, q)
	}
	if q >= l.n || !has(l, q, .Menu) {
		return false
	}
	emit(l, type, l.p, l.p + len(lit))
	return true
}

@(private = "file")
arrow_ahead :: proc(l: ^Lexer, q: int) -> bool {
	c := code(l, q)
	d := code(l, q + 1)
	if c == 45 {
		if d == 120 || d == 88 || d == 41 || d == 92 || d == 47 || d == 45 {
			return true
		}
		e := code(l, q + 2)
		return d == 124 && (e == 92 || e == 47)
	}
	if c == 47 || c == 92 {
		return (d == 124 || d == c) && code(l, q + 2) == 45
	}
	return c == 40 && d == 41
}

@(private = "file")
actor :: proc(l: ^Lexer) {
	q := l.p + width(l, l.p)
	for q < l.n && has(l, q, .ActorStart) {
		q += width(l, q)
	}
	for q < l.n && !arrow_ahead(l, q) {
		r := q
		for code(l, r) == 45 {
			r += 1
		}
		if r >= l.n || !has(l, r, .ActorRest) {
			break
		}
		r += width(l, r)
		for r < l.n && has(l, r, .ActorRest) {
			r += width(l, r)
		}
		q = r
	}
	emit_text(l, .ACTOR, l.p, q, shared.js_trim(l.src[l.p:q]))
}

@(private = "file")
is_digit_at :: proc(l: ^Lexer, q: int) -> bool {
	return shared.is_digit(rune(code(l, q)))
}

@(private = "file")
number :: proc(l: ^Lexer) -> bool {
	p := l.p
	q := p
	for is_digit_at(l, q) {
		q += 1
	}
	whole := q > p
	if code(l, q) == 46 && is_digit_at(l, q + 1) {
		r := is_digit_at(l, q + 2) ? q + 3 : q + 2
		after := code(l, r)
		if after == 32 || after == 10 {
			emit(l, .NUM, p, r)
			return true
		}
	}
	after := code(l, q)
	if whole && (after == 32 || after == 10) {
		emit(l, .NUM, p, q)
		return true
	}
	return false
}

@(private = "file")
dash :: proc(l: ^Lexer) {
	p := l.p
	d := code(l, p + 1)
	e := code(l, p + 2)
	if d == 62 {
		emit(l, e == 62 ? .SOLID_ARROW : .SOLID_OPEN_ARROW, p, p + (e == 62 ? 3 : 2))
	} else if d == 120 || d == 88 {
		emit(l, .SOLID_CROSS, p, p + 2)
	} else if d == 41 {
		emit(l, .SOLID_POINT, p, p + 2)
	} else if d == 124 && e == 92 {
		emit(l, .SOLID_ARROW_TOP, p, p + 3)
	} else if d == 124 && e == 47 {
		emit(l, .SOLID_ARROW_BOTTOM, p, p + 3)
	} else if d == 92 && e == 92 {
		emit(l, .STICK_ARROW_TOP, p, p + 3)
	} else if d == 47 && e == 47 {
		emit(l, .STICK_ARROW_BOTTOM, p, p + 3)
	} else if d == 45 {
		f := code(l, p + 3)
		if e == 62 {
			emit(l, f == 62 ? .DOTTED_ARROW : .DOTTED_OPEN_ARROW, p, p + (f == 62 ? 4 : 3))
		} else if e == 120 || e == 88 {
			emit(l, .DOTTED_CROSS, p, p + 3)
		} else if e == 41 {
			emit(l, .DOTTED_POINT, p, p + 3)
		} else if e == 124 && f == 92 {
			emit(l, .SOLID_ARROW_TOP_DOTTED, p, p + 4)
		} else if e == 124 && f == 47 {
			emit(l, .SOLID_ARROW_BOTTOM_DOTTED, p, p + 4)
		} else if e == 92 && f == 92 {
			emit(l, .STICK_ARROW_TOP_DOTTED, p, p + 4)
		} else if e == 47 && f == 47 {
			emit(l, .STICK_ARROW_BOTTOM_DOTTED, p, p + 4)
		} else {
			emit(l, .MINUS, p, p + 1)
		}
	} else {
		emit(l, .MINUS, p, p + 1)
	}
}

@(private = "file")
reverse :: proc(l: ^Lexer, c: int) -> bool {
	p := l.p
	d := code(l, p + 1)
	if (d != 124 && d != c) || code(l, p + 2) != 45 {
		return false
	}
	dotted := code(l, p + 3) == 45
	top := c == 47
	type: T
	if d == 124 {
		if dotted {
			type = top ? .SOLID_ARROW_TOP_REVERSE_DOTTED : .SOLID_ARROW_BOTTOM_REVERSE_DOTTED
		} else {
			type = top ? .SOLID_ARROW_TOP_REVERSE : .SOLID_ARROW_BOTTOM_REVERSE
		}
	} else if dotted {
		type = top ? .STICK_ARROW_TOP_REVERSE_DOTTED : .STICK_ARROW_BOTTOM_REVERSE_DOTTED
	} else {
		type = top ? .STICK_ARROW_TOP_REVERSE : .STICK_ARROW_BOTTOM_REVERSE
	}
	emit(l, type, p, p + (dotted ? 4 : 3))
	return true
}

@(private = "file")
title :: proc(l: ^Lexer) -> bool {
	if !ci(l, l.p, "title") {
		return false
	}
	q := l.p + 5
	legacy := code(l, q) == 58
	if legacy {
		q += 1
	}
	e := q
	for e < l.n && code(l, e) != 10 && space_at(l, e) {
		e += width(l, e)
	}
	if e == l.n || code(l, e) == 10 {
		l.p = e
		return true
	}
	sep := shared.rune_at(l.src, q)
	if !shared.is_space(sep) || sep == 13 || !has(l, q + width(l, q), .Line) {
		return false
	}
	emit(l, legacy ? .legacy_title : .title, l.p, line_run(l, q + width(l, q)))
	return true
}

@(private = "file")
acc :: proc(l: ^Lexer) -> bool {
	descr := ci(l, l.p, "accdescr")
	if !descr && !ci(l, l.p, "acctitle") {
		return false
	}
	q := skip_ws(l, l.p + 8)
	c := code(l, q)
	if c == 58 {
		emit(l, descr ? .acc_descr : .acc_title, l.p, skip_ws(l, q + 1))
		push(l, descr ? .acc_descr : .acc_title)
		return true
	}
	if descr && c == 123 {
		l.p = skip_ws(l, q + 1)
		push(l, .acc_descr_multiline)
		return true
	}
	return false
}

@(private = "file")
keywords :: proc(l: ^Lexer, c: int) -> bool {
	switch c | 32 {
	case 97:
		return(
			keyword(l, "actor", .participant_actor, S.ID) ||
			keyword(l, "alt", .alt, S.LINE) ||
			keyword(l, "and", .and, S.LINE) ||
			keyword(l, "activate", .activate, S.ID) ||
			acc(l) ||
			keyword(l, "autonumber", .autonumber) \
		)
	case 98:
		return keyword(l, "box", .box, S.LINE) || keyword(l, "break", .break_, S.LINE)
	case 99:
		return keyword(l, "create", .create) || keyword(l, "critical", .critical, S.LINE)
	case 100:
		return keyword(l, "destroy", .destroy, S.ID) || menu(l, "details", .details) || keyword(l, "deactivate", .deactivate, S.ID)
	case 101:
		return keyword(l, "else", .else_, S.LINE) || keyword(l, "end", .end)
	case 108:
		return(
			keyword(l, "loop", .loop, S.LINE) ||
			keyword(l, "left of", .left_of) ||
			menu(l, "links", .links) ||
			menu(l, "link", .link) \
		)
	case 110:
		return keyword(l, "note", .note)
	case 111:
		return(
			keyword(l, "opt", .opt, S.LINE) ||
			keyword(l, "option", .option, S.LINE) ||
			keyword(l, "over", .over) ||
			keyword(l, "off", .off) \
		)
	case 112:
		return(
			keyword(l, "participant", .participant, S.ID) ||
			keyword(l, "par", .par, S.LINE) ||
			keyword(l, "par_over", .par_over, S.LINE) ||
			menu(l, "properties", .properties) \
		)
	case 114:
		return keyword(l, "rect", .rect, S.LINE) || keyword(l, "right of", .right_of)
	case 115:
		return keyword(l, "sequencediagram", .SD)
	case 116:
		return title(l)
	case:
		return false
	}
}

@(private = "file")
initial :: proc(l: ^Lexer) {
	p := l.p
	c := code(l, p)
	if c == 10 {
		q := p + 1
		for code(l, q) == 10 {
			q += 1
		}
		emit(l, .NEWLINE, p, q)
		return
	}
	if space_at(l, p) {
		l.p = skip_ws(l, p + width(l, p))
		return
	}
	if c == 35 || (c == 37 && code(l, p + 1) != 123) {
		l.p = eol(l, p)
		return
	}
	if (shared.is_digit(rune(c)) || c == 46) && number(l) {
		return
	}
	if c < 128 && (c | 32) >= 97 && (c | 32) <= 122 && keywords(l, c) {
		return
	}
	if c == 44 {
		emit(l, .COMMA, p, p + 1)
	} else if c == 59 {
		emit(l, .NEWLINE, p, p + 1)
	} else if has(l, p, .ActorStart) {
		actor(l)
	} else if c == 45 {
		dash(l)
	} else if c == 60 && strings.has_prefix(l.src[p:], "<<->>") {
		emit(l, .BIDIRECTIONAL_SOLID_ARROW, p, p + 5)
	} else if c == 60 && strings.has_prefix(l.src[p:], "<<-->>") {
		emit(l, .BIDIRECTIONAL_DOTTED_ARROW, p, p + 6)
	} else if (c == 47 || c == 92) && reverse(l, c) {
		return
	} else if c == 58 {
		emit(l, .TXT, p, line_run(l, p + 1))
	} else if c == 43 {
		emit(l, .PLUS, p, p + 1)
	} else if c == 40 && code(l, p + 1) == 41 {
		emit(l, .CENTRAL, p, p + 2)
	} else {
		emit(l, .INVALID, p, p + 1)
	}
}

// A participant name, up to an alias, a config object, or the end of the statement.
@(private = "file")
id :: proc(l: ^Lexer) -> bool {
	if skip_same_line(l) {
		return true
	}
	p := l.p
	c := code(l, p)
	if c == 35 {
		l.p = eol(l, p)
		return true
	}
	if c == 64 && code(l, p + 1) == 123 {
		begin(l, .CONFIG_START, 2, .CONFIG)
		return true
	}
	a := p
	for a < l.n && has(l, a, .Id) {
		a += width(l, a)
	}
	if a > p {
		w := skip_ws(l, a)
		if code(l, w) == 64 && code(l, w + 1) == 123 {
			emit(l, .ACTOR, p, a)
			return true
		}
		if w > a && ci(l, w, "as") && space_at(l, w + 2) {
			emit(l, .ACTOR, p, a)
			push(l, .ALIAS)
			return true
		}
	}
	b := a
	for b < l.n && has(l, b, .IdWide) {
		b += width(l, b)
	}
	if b > p {
		end := code(l, b)
		// Before any other delimiter the name must be followed by a comment, so it ends at the last one.
		// A byte of a character above ASCII is never `#`: the search steps back by bytes.
		cut := b
		if b < l.n && end != 10 && end != 59 {
			cut -= 1
			for cut > p && code(l, cut) != 35 {
				cut -= 1
			}
		}
		if cut > p {
			emit_text(l, .ACTOR, p, cut, shared.js_trim(l.src[p:cut]))
			pop_state(l)
			return true
		}
	}
	if code(l, b) == 60 {
		emit(l, .INVALID, p, eol(l, p))
		pop_state(l)
		return true
	}
	if c != 10 {
		e := eol(l, p)
		emit_text(l, .INVALID, p, e, shared.js_trim(l.src[p:e]))
		pop_state(l)
		return true
	}
	return false
}

@(private = "file")
step :: proc(l: ^Lexer) -> bool {
	switch l.state {
	case .INITIAL:
		initial(l)
		return true
	case .ID:
		return id(l)
	case .ALIAS:
		if skip_same_line(l) {
			return true
		}
		if code(l, l.p) == 35 {
			l.p = eol(l, l.p)
			return true
		}
		pop_state(l)
		pop_state(l)
		if word(l, "as") {
			begin(l, .AS, 2, .LINE)
		} else {
			emit(l, .NEWLINE, l.p, l.p)
		}
		return true
	case .LINE:
		if skip_same_line(l) {
			return true
		}
		if code(l, l.p) == 35 {
			l.p = eol(l, l.p)
			return true
		}
		emit(l, .restOfLine, l.p, line_run(l, l.p))
		pop_state(l)
		return true
	case .CONFIG:
		if code(l, l.p) != 125 {
			q := shared.index_from(l.src, "}", l.p)
			if q == -1 {
				q = l.n
			}
			emit(l, .CONFIG_CONTENT, l.p, q)
			return true
		} else {
			w := skip_ws(l, l.p + 1)
			alias := w > l.p + 1 && ci(l, w, "as") && space_at(l, w + 2)
			emit(l, .CONFIG_END, l.p, l.p + 1)
			pop_state(l)
			if alias {
				push(l, .ALIAS)
			} else {
				pop_state(l)
			}
			return true
		}
	case .acc_title, .acc_descr:
		emit(l, l.state == .acc_title ? .acc_title_value : .acc_descr_value, l.p, eol(l, l.p))
		pop_state(l)
		return true
	case .acc_descr_multiline:
		if code(l, l.p) == 125 {
			l.p += 1
			pop_state(l)
		} else {
			q := shared.index_from(l.src, "}", l.p)
			if q == -1 {
				q = l.n
			}
			emit(l, .acc_descr_multiline_value, l.p, q)
		}
		return true
	}
	return true
}

tokenize :: proc(src: string) -> Tokens {
	l := Lexer {
		src     = src,
		n       = len(src),
		next_nl = -1,
	}
	// One token for every few bytes, as a guess, so that the lists grow seldom.
	guess := len(src) / 4 + 8
	l.types = make([dynamic]T, 0, guess)
	l.texts = make([dynamic]string, 0, guess)
	l.starts = make([dynamic]int, 0, guess)
	l.stack = make([dynamic]S)

	for l.p < l.n {
		if !step(&l) {
			append(&l.types, T.ERROR)
			append(&l.texts, "")
			append(&l.starts, l.p)
			return l.tokens
		}
	}

	// Mermaid's lexer tries its rules once more on the empty remainder before reporting the end.
	n := l.n
	#partial switch l.state {
	case .INITIAL, .ALIAS:
		emit(&l, .NEWLINE, n, n)
	case .LINE:
		emit(&l, .restOfLine, n, n)
	case .acc_title:
		emit(&l, .acc_title_value, n, n)
	case .acc_descr:
		emit(&l, .acc_descr_value, n, n)
	case .acc_descr_multiline:
		emit(&l, .acc_descr_multiline_value, n, n)
	}
	append(&l.types, T.END)
	append(&l.texts, "")
	append(&l.starts, n)
	return l.tokens
}
