// Port of src/diagrams/journey/lexer.ts.
package diagram_journey

import shared "../../shared"
import common "../common"

T :: enum int {
	END,
	EOF,
	INVALID,
	NEWLINE,
	journey,
	title,
	acc_title,
	acc_title_value,
	acc_descr,
	acc_descr_value,
	acc_descr_multiline_value,
	section,
	taskName,
	taskData,
	colon,
}

TOKEN_NAMES := [T]string {
	.END                       = "$end",
	.EOF                       = "EOF",
	.INVALID                   = "INVALID",
	.NEWLINE                   = "NEWLINE",
	.journey                   = "journey",
	.title                     = "title",
	.acc_title                 = "acc_title",
	.acc_title_value           = "acc_title_value",
	.acc_descr                 = "acc_descr",
	.acc_descr_value           = "acc_descr_value",
	.acc_descr_multiline_value = "acc_descr_multiline_value",
	.section                   = "section",
	.taskName                  = "taskName",
	.taskData                  = "taskData",
	.colon                     = ":",
}

// `#`, a line break, and `;` end every kind of text; a colon also ends a task name or a section.
@(private = "file")
text_end :: proc(src: string, from: int, colon: bool) -> int {
	n := len(src)
	e := from
	for ; e < n; e += 1 {
		c := src[e]
		if c == 35 || c == 10 || c == 59 || (colon && c == 58) {
			break
		}
	}
	return e
}

// The upstream reads UTF-16 units and the port bytes: each delimiter is ASCII, and a space that
// the upstream steps over as one unit is stepped over here by its width in bytes.
tokenize :: proc(src: string) -> common.Scan_Tokens {
	n := len(src)
	out: common.Scan_Tokens
	p := 0

	emit :: proc(src: string, out: ^common.Scan_Tokens, p: ^int, type: T, e: int) {
		append(&out.types, int(type))
		append(&out.texts, src[p^:e])
		append(&out.starts, p^)
		p^ = e
	}

	for {
		p = common.skip_trivia(src, p)
		if p >= n {
			break
		}
		c := src[p]
		e := p + 1
		if c == 10 {
			for e < n && src[e] == 10 {
				e += 1
			}
			emit(src, &out, &p, .NEWLINE, e)
			continue
		}
		if common.keyword_at(src, p, "journey") && !(p + 7 < n && shared.is_word(rune(src[p + 7]))) {
			emit(src, &out, &p, .journey, p + 7)
			continue
		}
		if common.keyword_at(src, p, "title") {
			// Unlike Mermaid, ignore bare titles.
			e = p + 5
			for e < n && src[e] != 10 && shared.is_space(shared.rune_at(src, e)) {
				e += shared.width_at(src, e)
			}
			if e == n || src[e] == 10 {
				p = e
				continue
			}
			if p + 5 < n {
				sep := shared.rune_at(src, p + 5)
				if sep != 13 && shared.is_space(sep) {
					from := p + 5 + shared.width_at(src, p + 5)
					e = text_end(src, from, false)
					if e > from {
						emit(src, &out, &p, .title, e)
						continue
					}
				}
			}
		}
		e = common.accessibility(src, p, &out, int(T.acc_title))
		if e != p {
			p = e
			continue
		}
		// Like Mermaid, a bare section uses the next line as its name.
		if common.keyword_at(src, p, "section") && p + 7 < n && shared.is_space(shared.rune_at(src, p + 7)) {
			from := p + 7 + shared.width_at(src, p + 7)
			e = text_end(src, from, true)
			if e > from {
				emit(src, &out, &p, .section, e)
				continue
			}
		}
		if c == 58 {
			e = text_end(src, p + 1, false)
			emit(src, &out, &p, e > p + 1 ? .taskData : .colon, e > p + 1 ? e : p + 1)
		} else if c == 59 {
			emit(src, &out, &p, .INVALID, p + 1)
		} else {
			emit(src, &out, &p, .taskName, text_end(src, p + 1, true))
		}
	}

	// Jison marks its lexer done when a rule runs on empty input, so an accessibility value that
	// matches nothing at the very end of the text is followed by no EOF token.
	if len(out.starts) == 0 || out.starts[len(out.starts) - 1] < n {
		emit(src, &out, &p, .EOF, n)
	}
	emit(src, &out, &p, .END, n)
	return out
}
