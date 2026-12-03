// Port of src/diagrams/gantt/lexer.ts.
package diagram_gantt

import "core:strings"
import shared "../../shared"
import common "../common"

// Offsets are bytes: the parser turns one into UTF-16 units for an error.
Tokens :: struct {
	types:  [dynamic]T,
	texts:  [dynamic]string,
	starts: [dynamic]int,
}

@(private = "file")
S :: enum u8 {
	INITIAL,
	acc_title,
	acc_descr,
	acc_descr_multiline,
	href,
	callbackname,
	callbackargs,
	click,
}

// The upstream's regular expressions are sticky and case-insensitive (ASCII letters only, as
// without the `u` flag). Each has a matcher: the end of the match at `p`, or -1.

// One `\s`: the end of it, or -1.
@(private = "file")
one_space :: proc(src: string, p: int) -> int {
	if p >= len(src) {
		return -1
	}
	r, w := shared.decode_at(src, p)
	return shared.is_space(r) ? p + w : -1
}

// `\b` after a word character: the end, or a character that is not one.
@(private = "file")
boundary :: proc(src: string, p: int) -> bool {
	return p >= len(src) || !shared.is_word(rune(src[p]))
}

// const RE_ACC_TITLE = /accTitle\s*:\s*/iy;
// const RE_ACC_DESCR = /accDescr\s*:\s*/iy;
// const RE_ACC_DESCR_ML = /accDescr\s*\{\s*/iy;
@(private = "file")
match_acc :: proc(src: string, p: int, word: string, mark: u8) -> int {
	if !common.word_at(src, p, word) {
		return -1
	}
	e := shared.skip_spaces(src, p + len(word))
	if e >= len(src) || src[e] != mark {
		return -1
	}
	return shared.skip_spaces(src, e + 1)
}

// const RE_HREF = /href\s+"/iy;
@(private = "file")
match_href :: proc(src: string, p: int) -> int {
	if !common.word_at(src, p, "href") {
		return -1
	}
	e := shared.skip_spaces(src, p + 4)
	if e == p + 4 || e >= len(src) || src[e] != '"' {
		return -1
	}
	return e + 1
}

// const RE_CALL = /call\s+/iy;
// const RE_CLICK = /click\s+/iy;
@(private = "file")
match_word_spaces :: proc(src: string, p: int, word: string) -> int {
	if !common.word_at(src, p, word) {
		return -1
	}
	e := shared.skip_spaces(src, p + len(word))
	return e == p + len(word) ? -1 : e
}

// const RE_EMPTY_CALL = /\(\s*\)/y;
@(private = "file")
match_empty_call :: proc(src: string, p: int) -> int {
	if p >= len(src) || src[p] != '(' {
		return -1
	}
	e := shared.skip_spaces(src, p + 1)
	return e < len(src) && src[e] == ')' ? e + 1 : -1
}

@(private = "file")
DAYS := [7]string{"monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"}

// const RE_WEEKDAY = /weekday\s+(monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b/iy;
// The end and the day, from 0 for Monday.
@(private = "file")
match_weekday :: proc(src: string, p: int) -> (int, int) {
	e := match_word_spaces(src, p, "weekday")
	if e < 0 {
		return -1, 0
	}
	for day, i in DAYS {
		if common.word_at(src, e, day) && boundary(src, e + len(day)) {
			return e + len(day), i
		}
	}
	return -1, 0
}

// const RE_WEEKEND = /weekend\s+(?:(friday)|saturday)\b/iy;
@(private = "file")
match_weekend :: proc(src: string, p: int) -> (int, bool) {
	e := match_word_spaces(src, p, "weekend")
	if e < 0 {
		return -1, false
	}
	if common.word_at(src, e, "friday") && boundary(src, e + 6) {
		return e + 6, true
	}
	if common.word_at(src, e, "saturday") && boundary(src, e + 8) {
		return e + 8, false
	}
	return -1, false
}

// const RE_DATE = /\d\d\d\d-\d\d-\d\d\b/y;
@(private = "file")
match_date :: proc(src: string, p: int) -> int {
	PATTERN :: "dddd-dd-dd"
	if p + len(PATTERN) > len(src) {
		return -1
	}
	for c, k in transmute([]u8)string(PATTERN) {
		s := src[p + k]
		if c == 'd' ? !(s >= '0' && s <= '9') : s != c {
			return -1
		}
	}
	return boundary(src, p + len(PATTERN)) ? p + len(PATTERN) : -1
}

// const RE_BARE_TITLE = /title[^\S\r\n]*(?=[\r\n]|$)/iy;
@(private = "file")
match_bare_title :: proc(src: string, p: int) -> int {
	if !common.word_at(src, p, "title") {
		return -1
	}
	e := p + 5
	for e < len(src) && src[e] != '\r' && src[e] != '\n' {
		r, w := shared.decode_at(src, e)
		if !shared.is_space(r) {
			break
		}
		e += w
	}
	return e >= len(src) || src[e] == '\r' || src[e] == '\n' ? e : -1
}

// `word\s[^…]+`, where `stops` are the characters that end the rest: at least one of the rest.
@(private = "file")
match_rest :: proc(src: string, p: int, word: string, stops: string, blank := false) -> int {
	if !common.word_at(src, p, word) {
		return -1
	}
	e := p + len(word)
	if blank {
		// [^\S\r\n]
		if e < len(src) && (src[e] == '\r' || src[e] == '\n') {
			return -1
		}
	}
	e = one_space(src, e)
	if e < 0 {
		return -1
	}
	start := e
	for e < len(src) && strings.index_byte(stops, src[e]) < 0 {
		e += 1
	}
	return e > start ? e : -1
}

// `word\b`.
@(private = "file")
match_bounded :: proc(src: string, p: int, word: string) -> int {
	return common.word_at(src, p, word) && boundary(src, p + len(word)) ? p + len(word) : -1
}

// Statements that start with a keyword, grouped by the keyword's first letter and kept in the grammar's rule order.
//   97 'a': /axisFormat\s[^#\n;]+/iy, /accDescription\s[^#\n;]+/iy
//   103 'g': /gantt\b/iy
//   100 'd': /dateFormat\s[^#\n;]+/iy
//   105 'i': /inclusiveEndDates\b/iy, /includes\s[^#\n;]+/iy
//   116 't': /topAxis\b/iy, /tickInterval\s[^#\n;]+/iy, /todayMarker\s[^\n;]+/iy, /title[^\S\r\n][^\n]+/iy
//   101 'e': /excludes\s[^#\n;]+/iy
//   115 's': /section\s[^\n]+/iy
@(private = "file")
match_keyword :: proc(src: string, p: int, c: u8) -> (int, T) {
	e: int
	switch c {
	case 'a':
		if e = match_rest(src, p, "axisformat", "#\n;"); e >= 0 {
			return e, .axisFormat
		}
		if e = match_rest(src, p, "accdescription", "#\n;"); e >= 0 {
			return e, .accDescription
		}
	case 'g':
		if e = match_bounded(src, p, "gantt"); e >= 0 {
			return e, .gantt
		}
	case 'd':
		if e = match_rest(src, p, "dateformat", "#\n;"); e >= 0 {
			return e, .dateFormat
		}
	case 'i':
		if e = match_bounded(src, p, "inclusiveenddates"); e >= 0 {
			return e, .inclusiveEndDates
		}
		if e = match_rest(src, p, "includes", "#\n;"); e >= 0 {
			return e, .includes
		}
	case 't':
		if e = match_bounded(src, p, "topaxis"); e >= 0 {
			return e, .topAxis
		}
		if e = match_rest(src, p, "tickinterval", "#\n;"); e >= 0 {
			return e, .tickInterval
		}
		if e = match_rest(src, p, "todaymarker", "\n;"); e >= 0 {
			return e, .todayMarker
		}
		if e = match_rest(src, p, "title", "\n", true); e >= 0 {
			return e, .title
		}
	case 'e':
		if e = match_rest(src, p, "excludes", "#\n;"); e >= 0 {
			return e, .excludes
		}
	case 's':
		if e = match_rest(src, p, "section", "\n"); e >= 0 {
			return e, .section
		}
	}
	return -1, .END
}

@(private = "file")
Lexer :: struct {
	src:   string,
	out:   Tokens,
	state: S,
	p:     int,
}

@(private = "file")
emit :: proc(l: ^Lexer, type: T, s, e: int) {
	append(&l.out.types, type)
	append(&l.out.texts, l.src[s:e])
	append(&l.out.starts, s)
	l.p = e
}

@(private = "file")
until :: proc(l: ^Lexer, ch: u8, from: int) -> int {
	if from >= len(l.src) {
		return len(l.src)
	}
	e := strings.index_byte(l.src[from:], ch)
	return e == -1 ? len(l.src) : from + e
}

@(private = "file")
keyword :: proc(l: ^Lexer, c: u8) -> bool {
	src, p := l.src, l.p
	e: int
	switch c | 32 {
	case 97:
		if e = match_acc(src, p, "acctitle", ':'); e >= 0 {
			l.state = .acc_title
			emit(l, .acc_title, p, e)
			return true
		}
		if e = match_acc(src, p, "accdescr", ':'); e >= 0 {
			l.state = .acc_descr
			emit(l, .acc_descr, p, e)
			return true
		}
		if e = match_acc(src, p, "accdescr", '{'); e >= 0 {
			l.state = .acc_descr_multiline
			l.p = e
			return true
		}
	case 104:
		if e = match_href(src, p); e >= 0 {
			l.state = .href
			l.p = e
			return true
		}
	case 99:
		if e = match_word_spaces(src, p, "call"); e >= 0 {
			l.state = .callbackname
			l.p = e
			return true
		}
		if e = match_word_spaces(src, p, "click"); e >= 0 {
			l.state = .click
			l.p = e
			return true
		}
	case 116:
		if e = match_bare_title(src, p); e >= 0 {
			l.p = e
			return true
		}
	case 119:
		day: int
		if e, day = match_weekday(src, p); e >= 0 {
			emit(l, T(int(T.weekday_monday) + day), p, e)
			return true
		}
		friday: bool
		if e, friday = match_weekend(src, p); e >= 0 {
			emit(l, friday ? .weekend_friday : .weekend_saturday, p, e)
			return true
		}
	}
	type: T
	if e, type = match_keyword(src, p, c | 32); e >= 0 {
		emit(l, type, p, e)
		return true
	}
	return false
}

tokenize :: proc(src: string) -> Tokens {
	l := Lexer {
		src = src,
	}
	n := len(src)

	for {
		if l.p >= n {
			type := T.EOF
			#partial switch l.state {
			case .acc_title:
				type = .acc_title_value
			case .acc_descr:
				type = .acc_descr_value
			case .acc_descr_multiline:
				type = .acc_descr_multiline_value
			case .href:
				type = .href
			case .callbackname:
				type = .callbackname
			case .callbackargs:
				type = .callbackargs
			case .click:
				type = .click
			}
			emit(&l, type, n, n)
			break
		}

		p := l.p
		c, w := shared.decode_at(src, p)

		switch l.state {
		case .INITIAL:
			d := p + 1 < n ? src[p + 1] : 0
			if c == 37 {
				if d != 37 {
					e := until(&l, '\n', p + 1)
					for e < n && src[e] == 10 {
						e += 1
					}
					l.p = e
				} else if p + 2 < n && src[p + 2] == 123 {
					// The grammar enters a lexer state it never defines, so nothing can follow.
					emit(&l, .open_directive, p, p + 3)
					emit(&l, .ERROR, p, p)
					return l.out
				} else {
					l.p = until(&l, '\n', p + 2)
				}
			} else if c == 10 {
				e := p + 1
				for e < n && src[e] == 10 {
					e += 1
				}
				emit(&l, .NL, p, e)
			} else if shared.is_space(c) {
				l.p = p + w
				for l.p < n {
					r, rw := shared.decode_at(src, l.p)
					if !shared.is_space(r) {
						break
					}
					l.p += rw
				}
			} else if c < 128 && keyword(&l, u8(c)) {
				// The keyword's token is out.
			} else if c >= 48 && c <= 57 && match_date(src, p) >= 0 {
				emit(&l, .date, p, p + 10)
			} else if c != 58 {
				e := p + 1
				for e < n {
					ch := src[e]
					if ch == 58 || ch == 10 {
						break
					}
					e += 1
				}
				emit(&l, .taskTxt, p, e)
			} else {
				e := p + 1
				for e < n {
					ch := src[e]
					if ch == 35 || ch == 10 || ch == 59 {
						break
					}
					e += 1
				}
				emit(&l, e > p + 1 ? .taskData : .COLON, p, e)
			}

		case .acc_title, .acc_descr:
			type: T = l.state == .acc_title ? .acc_title_value : .acc_descr_value
			l.state = .INITIAL
			emit(&l, type, p, until(&l, '\n', p))

		case .acc_descr_multiline:
			if c == 125 {
				l.state = .INITIAL
				l.p = p + 1
			} else {
				emit(&l, .acc_descr_multiline_value, p, until(&l, '}', p))
			}

		case .href:
			if c == 34 {
				l.state = .INITIAL
				l.p = p + 1
			} else {
				emit(&l, .href, p, until(&l, '"', p))
			}

		case .callbackname:
			if c == 40 {
				e := match_empty_call(src, p)
				if e >= 0 {
					l.state = .INITIAL
					l.p = e
				} else {
					l.state = .callbackargs
					l.p = p + 1
				}
			} else {
				emit(&l, .callbackname, p, until(&l, '(', p))
			}

		case .callbackargs:
			if c == 41 {
				l.state = .INITIAL
				l.p = p + 1
			} else {
				emit(&l, .callbackargs, p, until(&l, ')', p))
			}

		case .click:
			if shared.is_space(c) {
				l.state = .INITIAL
				l.p = p + w
			} else {
				e := p + w
				for e < n {
					r, rw := shared.decode_at(src, e)
					if shared.is_space(r) {
						break
					}
					e += rw
				}
				emit(&l, .click, p, e)
			}
		}
	}

	append(&l.out.types, T.END)
	append(&l.out.texts, "")
	append(&l.out.starts, n)
	return l.out
}
