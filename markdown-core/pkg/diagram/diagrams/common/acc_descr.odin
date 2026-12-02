// Port of src/diagrams/common/accDescr.ts.
package diagram_common

import "core:strings"
import shared "../../shared"

// const RE_HEAD = /[\t ]*accDescr(?:[\t ]*:(?:[^\n\r]*?(?=%%)|[^\n\r]*)|\s*({))/y;
// The end of the match, and whether the braced form (the group) took part.
@(private = "file")
RE_HEAD :: proc(src: string, at: int) -> (end: int, brace: bool) {
	p := at
	for p < len(src) && (src[p] == ' ' || src[p] == '\t') {
		p += 1
	}
	if !strings.has_prefix(src[p:], "accDescr") {
		return -1, false
	}
	p += 8
	q := p
	for q < len(src) && (src[q] == ' ' || src[q] == '\t') {
		q += 1
	}
	if q < len(src) && src[q] == ':' {
		for i := q + 1; i < len(src); i += 1 {
			if src[i] == '\n' || src[i] == '\r' {
				return i, false
			}
			if src[i] == '%' && i + 1 < len(src) && src[i + 1] == '%' {
				return i, false
			}
		}
		return len(src), false
	}
	q = shared.skip_spaces(src, p)
	if q < len(src) && src[q] == '{' {
		return q + 1, true
	}
	return -1, false
}

// The braced form scans for its closing brace. Once none is found there is none further on,
// so later braced descriptions fail without scanning the rest of the text again.
//
// `unclosed` is `state.values[0]`.
@(private = "file")
scanner :: proc(src: string, at: int, _: int, _: ^Token_Type, state: ^Scan_State) -> int {
	end, brace := RE_HEAD(src, at)
	if end < 0 {
		return -1
	}
	if !brace {
		return end
	}
	if state.values[0] != 0 {
		return -1
	}
	close := strings.index_byte(src[end:], '}')
	state.values[0] = close == -1 ? 1 : 0
	return close == -1 ? -1 : end + close + 1
}

// The common accDescr terminal for grammars where lexing goes on after an `accDescr {` that never
// closes, because `accDescr` is also a name there. Each one would otherwise read to the end of the text.
acc_descr :: proc "contextless" (name := "ACC_DESCR") -> Token_Type {
	type := ACC_DESCR
	type.name = name
	type.scanner = scanner
	return type
}
