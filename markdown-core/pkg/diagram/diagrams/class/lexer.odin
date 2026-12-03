// Port of src/diagrams/class/lexer.ts.
package diagram_class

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
	bqstring,
	generic,
	callbackName,
	callbackArgs,
	accTitle,
	accDescr,
	accDescrMultiline,
	cls,
	classBody,
	namespace,
	namespaceBody,
}

// The token each state gives at the end of input, before the parser sees the end itself.
@(private = "file")
AT_END := [S]T {
	.INITIAL           = .EOF,
	.string            = .STR,
	.bqstring          = .EOF,
	.generic           = .GENERICTYPE,
	.callbackName      = .CALLBACK_NAME,
	.callbackArgs      = .CALLBACK_ARGS,
	.accTitle          = .acc_title_value,
	.accDescr          = .acc_descr_value,
	.accDescrMultiline = .acc_descr_multiline_value,
	.cls               = .EOF,
	.classBody         = .EOF_IN_STRUCT,
	.namespace         = .EOF,
	.namespaceBody     = .EOF_IN_STRUCT,
}

// const RE_DIRECTION = [
//   /.*direction\s+TB[^\n]*/y,
//   /.*direction\s+BT[^\n]*/y,
//   /.*direction\s+RL[^\n]*/y,
//   /.*direction\s+LR[^\n]*/y,
// ];
// `.*` takes the rest of the line (up to `line_end`) and gives back until the rest matches: the
// match is at the last `direction` of the line that has the blanks and the word after it. It
// ends at the next \n, or at the end. The end of the match, or -1.
@(private = "file")
RE_DIRECTION :: proc(src: string, p: int, line_end: int, word: string) -> int {
	for k := line_end - len("direction"); k >= p; k -= 1 {
		if !strings.has_prefix(src[k:], "direction") {
			continue
		}
		j := shared.skip_spaces(src, k + len("direction"))
		if j == k + len("direction") || !strings.has_prefix(src[j:], word) {
			continue
		}
		e := strings.index_byte(src[j + 2:], '\n')
		return e == -1 ? len(src) : j + 2 + e
	}
	return -1
}

@(private = "file")
DIRECTION_WORDS := [4]string{"TB", "BT", "RL", "LR"}

// const RE_LINE_END = /[\n\r  ]/g;
// The offset of the first line terminator at or after `p`, or -1.
@(private = "file")
RE_LINE_END :: proc(src: string, p: int) -> int {
	for i := p; i < len(src); i += 1 {
		switch src[i] {
		case '\n', '\r':
			return i
		case 0xe2:
			if i + 2 < len(src) && src[i + 1] == 0x80 && (src[i + 2] == 0xa8 || src[i + 2] == 0xa9) {
				return i
			}
		}
	}
	return -1
}

// What the upstream's closures share.
@(private = "file")
Lexer :: struct {
	src:        string,
	n:          int,
	types:      [dynamic]T,
	texts:      [dynamic]string,
	starts:     [dynamic]int,
	stack:      [dynamic]S,
	state:      S,
	p:          int,
	dir_next:   int,
	line_end:   int,
	dir_failed: int,
}

@(private = "file")
emit :: proc(l: ^Lexer, type: T, s: int, e: int) -> bool {
	append(&l.types, type)
	append(&l.texts, l.src[s:e])
	append(&l.starts, s)
	l.p = e
	return true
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

// The character at byte `q`: -1 past the end, as `charCodeAt` gives NaN.
@(private = "file")
char :: proc(l: ^Lexer, q: int) -> rune {
	return shared.rune_at(l.src, q)
}

@(private = "file")
kw :: proc(l: ^Lexer, word: string) -> bool {
	return strings.has_prefix(l.src[l.p:], word) && !shared.is_word(char(l, l.p + len(word)))
}

@(private = "file")
until :: proc(l: ^Lexer, ch: byte) -> int {
	e := strings.index_byte(l.src[l.p:], ch)
	return e == -1 ? l.n : l.p + e
}

// A run of whitespace is a NEWLINE up to its last line feed; the rest is skipped.
@(private = "file")
space :: proc(l: ^Lexer, leaves: bool) {
	q := l.p
	k := -1
	for q < l.n {
		c := char(l, q)
		if !shared.is_space(c) {
			break
		}
		if c == 10 {
			k = q
		}
		q += shared.width_at(l.src, q)
	}
	if k < 0 {
		l.p = q
		return
	}
	if leaves {
		pop_state(l)
	}
	emit(l, .NEWLINE, l.p, k + 1)
}

// The keywords that every state recognizes, even inside generics and backtick names.
@(private = "file")
keyword :: proc(l: ^Lexer, c: rune) -> bool {
	p := l.p
	switch c {
	case 99:
		if kw(l, "cssClass") {return emit(l, .CSSCLASS, p, p + 8)}
		if kw(l, "callback") {return emit(l, .CALLBACK, p, p + 8)}
		if kw(l, "click") {return emit(l, .CLICK, p, p + 5)}
	case 108:
		if kw(l, "link") {return emit(l, .LINK, p, p + 4)}
	case 110:
		if kw(l, "note for") {return emit(l, .NOTE_FOR, p, p + 8)}
		if kw(l, "note") {return emit(l, .NOTE, p, p + 4)}
	case 60:
		if char(l, p + 1) == 60 {return emit(l, .ANNOTATION_START, p, p + 2)}
	case 62:
		if char(l, p + 1) == 62 {return emit(l, .ANNOTATION_END, p, p + 2)}
	case 104:
		if kw(l, "href") {return emit(l, .HREF, p, p + 4)}
	}
	return false
}

@(private = "file")
common_token :: proc(l: ^Lexer, c: rune) -> bool {
	if keyword(l, c) {
		return true
	}
	p := l.p
	d := char(l, p + 1)
	switch c {
	case 34:
		push(l, .string)
		l.p += 1
		return true
	case 126:
		push(l, .generic)
		l.p += 1
		return true
	case 96:
		push(l, .bqstring)
		l.p += 1
		return true
	case 95:
		if kw(l, "_self") {return emit(l, .LINK_TARGET, p, p + 5)}
		if kw(l, "_blank") {return emit(l, .LINK_TARGET, p, p + 6)}
		if kw(l, "_parent") {return emit(l, .LINK_TARGET, p, p + 7)}
		if kw(l, "_top") {return emit(l, .LINK_TARGET, p, p + 4)}
	case 60:
		return d == 124 ? emit(l, .EXTENSION, p, p + 2) : emit(l, .DEPENDENCY, p, p + 1)
	case 124:
		return d == 62 && emit(l, .EXTENSION, p, p + 2)
	case 62:
		return emit(l, .DEPENDENCY, p, p + 1)
	case 42:
		return emit(l, .COMPOSITION, p, p + 1)
	case 111:
		if !shared.is_word(d) {return emit(l, .AGGREGATION, p, p + 1)}
	case 40:
		return d == 41 && emit(l, .LOLLIPOP, p, p + 2)
	case 45:
		return d == 45 ? emit(l, .LINE, p, p + 2) : emit(l, .MINUS, p, p + 1)
	case 46:
		return d == 46 ? emit(l, .DOTTED_LINE, p, p + 2) : emit(l, .DOT, p, p + 1)
	case 58:
		q := p + 1
		for q < l.n {
			ch := l.src[q]
			if ch == 58 || ch == 10 || ch == 59 {
				break
			}
			q += 1
		}
		if q > p + 1 {return emit(l, .LABEL, p, q)}
		return d == 58 && char(l, p + 2) == 58 && emit(l, .STYLE_SEPARATOR, p, p + 3)
	case 43:
		return emit(l, .PLUS, p, p + 1)
	case 37:
		return emit(l, .PCT, p, p + 1)
	case 61:
		return emit(l, .EQUALS, p, p + 1)
	case 91:
		return emit(l, .SQS, p, p + 1)
	case 93:
		return emit(l, .SQE, p, p + 1)
	case 33, 35, 36, 38, 39, 44, 63, 92, 47:
		return emit(l, .PUNCTUATION, p, p + 1)
	}
	if shared.is_word(c) {
		q := p + 1
		for shared.is_word(char(l, q)) {
			q += 1
		}
		return emit(l, .ALPHA, p, q)
	}
	return shared.is_unicode_letter(c) && emit(l, .UNICODE_TEXT, p, p + shared.width_at(l.src, p))
}

@(private = "file")
direction :: proc(l: ^Lexer) -> bool {
	if l.dir_next == -1 || l.p < l.dir_failed {
		return false
	}
	if l.dir_next < l.p {
		l.dir_next = shared.index_from(l.src, "direction", l.p)
	}
	if l.dir_next == -1 {
		return false
	}
	if l.line_end < l.p {
		e := RE_LINE_END(l.src, l.p)
		l.line_end = e == -1 ? l.n : e
	}
	if l.dir_next >= l.line_end {
		return false
	}
	for i in 0 ..< 4 {
		if e := RE_DIRECTION(l.src, l.p, l.line_end, DIRECTION_WORDS[i]); e >= 0 {
			return emit(l, T(int(T.direction_tb) + i), l.p, e)
		}
	}
	// No direction statement starts anywhere in the rest of this line either.
	l.dir_failed = l.line_end
	return false
}

@(private = "file")
initial :: proc(l: ^Lexer, c: rune) -> bool {
	if direction(l) {
		return true
	}
	if shared.is_space(c) {
		space(l, false)
		return true
	}
	p := l.p
	switch c {
	case 37:
		if char(l, p + 1) == 37 {
			e := until(l, '\n')
			for e < l.n && (l.src[e] == 10 || l.src[e] == 13) {
				e += 1
			}
			l.p = e
			return true
		}
	case 97:
		title := strings.has_prefix(l.src[p:], "accTitle")
		if title || strings.has_prefix(l.src[p:], "accDescr") {
			q := shared.skip_spaces(l.src, p + 8)
			d := char(l, q)
			if d == 58 {
				emit(l, title ? .acc_title : .acc_descr, p, shared.skip_spaces(l.src, q + 1))
				push(l, title ? .accTitle : .accDescr)
				return true
			}
			if d == 123 && !title {
				l.p = shared.skip_spaces(l.src, q + 1)
				push(l, .accDescrMultiline)
				return true
			}
		}
	case 99:
		if kw(l, "classDiagram-v2") {return emit(l, .CLASS_DIAGRAM, p, p + 15)}
		if kw(l, "classDiagram") {return emit(l, .CLASS_DIAGRAM, p, p + 12)}
		if strings.has_prefix(l.src[p:], "call") && shared.is_space(char(l, p + 4)) {
			l.p = shared.skip_spaces(l.src, p + 4)
			push(l, .callbackName)
			return true
		}
		if kw(l, "classDef") {return emit(l, .CLASSDEF, p, p + 8)}
		if kw(l, "class") {
			push(l, .cls)
			return emit(l, .CLASS, p, p + 5)
		}
	case 91:
		if strings.has_prefix(l.src[p + 1:], "*]") {return emit(l, .EDGE_STATE, p, p + 3)}
	case 115:
		if kw(l, "style") {return emit(l, .STYLE, p, p + 5)}
	case 110:
		if kw(l, "namespace") {
			push(l, .namespace)
			return emit(l, .NAMESPACE, p, p + 9)
		}
	case 44:
		return emit(l, .COMMA, p, p + 1)
	case 35:
		return emit(l, .BRKT, p, p + 1)
	}
	return common_token(l, c) || (c == 58 && emit(l, .COLON, p, p + 1))
}

tokenize :: proc(src: string) -> Tokens {
	n := len(src)
	l := Lexer {
		src        = src,
		n          = n,
		state      = .INITIAL,
		p          = 0,
		dir_next   = strings.index(src, "direction"),
		line_end   = -1,
		dir_failed = 0,
	}
	l.types = make([dynamic]T)
	l.texts = make([dynamic]string)
	l.starts = make([dynamic]int)
	l.stack = make([dynamic]S)

	for {
		if l.p >= n {
			append(&l.types, AT_END[l.state])
			append(&l.texts, "")
			append(&l.starts, n)
			break
		}
		c := char(&l, l.p)
		p := l.p
		ok := true
		switch l.state {
		case .INITIAL:
			ok = initial(&l, c)

		case .cls:
			if shared.is_space(c) {
				space(&l, true)
			} else if c == 125 {
				pop_state(&l)
				pop_state(&l)
				emit(&l, .STRUCT_STOP, p, p + 1)
			} else if c == 123 {
				push(&l, .classBody)
				emit(&l, .STRUCT_START, p, p + 1)
			} else {
				ok = common_token(&l, c)
			}

		case .classBody:
			if c == 34 {
				push(&l, .string)
				l.p += 1
			} else if c == 125 {
				pop_state(&l)
				emit(&l, .STRUCT_STOP, p, p + 1)
			} else if c == 91 && strings.has_prefix(src[p + 1:], "*]") {
				emit(&l, .EDGE_STATE, p, p + 3)
			} else if c == 123 {
				emit(&l, .OPEN_IN_STRUCT, p, p + 1)
			} else if c == 10 {
				l.p += 1
			} else {
				q := p + 1
				for q < n {
					ch := src[q]
					if ch == 123 || ch == 125 || ch == 10 {
						break
					}
					q += 1
				}
				emit(&l, .MEMBER, p, q)
			}

		case .namespace:
			if shared.is_space(c) {
				space(&l, true)
			} else if c == 123 {
				push(&l, .namespaceBody)
				emit(&l, .STRUCT_START, p, p + 1)
			} else if c == 125 {
				// The brace is read again in the state the namespace was opened from.
				pop_state(&l)
			} else if c == 110 && kw(&l, "namespace") {
				push(&l, .namespace)
				emit(&l, .NAMESPACE, p, p + 9)
			} else {
				ok = common_token(&l, c)
			}

		case .namespaceBody:
			if shared.is_space(c) {
				space(&l, false)
			} else if c == 125 {
				pop_state(&l)
				emit(&l, .STRUCT_STOP, p, p + 1)
			} else if c == 110 && kw(&l, "namespace") {
				push(&l, .namespace)
				emit(&l, .NAMESPACE, p, p + 9)
			} else if c == 91 && strings.has_prefix(src[p + 1:], "*]") {
				emit(&l, .EDGE_STATE, p, p + 3)
			} else if c == 99 && kw(&l, "class") {
				push(&l, .cls)
				emit(&l, .CLASS, p, p + 5)
			} else {
				ok = common_token(&l, c)
			}

		case .string:
			if c == 34 {
				pop_state(&l)
				l.p += 1
			} else {
				emit(&l, .STR, p, until(&l, '"'))
			}

		case .generic:
			if c == 34 {
				push(&l, .string)
				l.p += 1
			} else if keyword(&l, c) {
				// The keyword was emitted.
			} else if c == 126 {
				pop_state(&l)
				l.p += 1
			} else {
				emit(&l, .GENERICTYPE, p, until(&l, '~'))
			}

		case .bqstring:
			if c == 34 {
				push(&l, .string)
				l.p += 1
			} else if keyword(&l, c) {
				// The keyword was emitted.
			} else if c == 126 {
				push(&l, .generic)
				l.p += 1
			} else if c == 96 {
				pop_state(&l)
				l.p += 1
			} else {
				emit(&l, .BQUOTE_STR, p, until(&l, '`'))
			}

		case .callbackName:
			if c == 40 {
				q := shared.skip_spaces(src, p + 1)
				pop_state(&l)
				if char(&l, q) == 41 {
					l.p = q + 1
				} else {
					push(&l, .callbackArgs)
					l.p += 1
				}
			} else {
				emit(&l, .CALLBACK_NAME, p, until(&l, '('))
			}

		case .callbackArgs:
			if c == 41 {
				pop_state(&l)
				l.p += 1
			} else {
				emit(&l, .CALLBACK_ARGS, p, until(&l, ')'))
			}

		case .accTitle, .accDescr:
			emit(&l, l.state == .accTitle ? .acc_title_value : .acc_descr_value, p, until(&l, '\n'))
			pop_state(&l)

		case .accDescrMultiline:
			if c == 125 {
				pop_state(&l)
				l.p += 1
			} else {
				emit(&l, .acc_descr_multiline_value, p, until(&l, '}'))
			}
		}

		if !ok {
			append(&l.types, T.ERROR)
			append(&l.texts, "")
			append(&l.starts, l.p)
			return {l.types, l.texts, l.starts}
		}
	}

	append(&l.types, T.END)
	append(&l.texts, "")
	append(&l.starts, n)
	return {l.types, l.texts, l.starts}
}
