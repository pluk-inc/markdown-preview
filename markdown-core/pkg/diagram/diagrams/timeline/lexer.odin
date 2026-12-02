// Port of src/diagrams/timeline/lexer.ts.
package diagram_timeline

import shared "../../shared"
import common "../common"

T :: enum int {
	END,
	EOF,
	INVALID,
	NEWLINE,
	timeline,
	timeline_lr,
	timeline_td,
	title,
	acc_title,
	acc_title_value,
	acc_descr,
	acc_descr_value,
	acc_descr_multiline_value,
	section,
	period,
	event,
}

TOKEN_NAMES := [T]string {
	.END                       = "$end",
	.EOF                       = "EOF",
	.INVALID                   = "INVALID",
	.NEWLINE                   = "NEWLINE",
	.timeline                  = "timeline",
	.timeline_lr               = "timeline_lr",
	.timeline_td               = "timeline_td",
	.title                     = "title",
	.acc_title                 = "acc_title",
	.acc_title_value           = "acc_title_value",
	.acc_descr                 = "acc_descr",
	.acc_descr_value           = "acc_descr_value",
	.acc_descr_multiline_value = "acc_descr_multiline_value",
	.section                   = "section",
	.period                    = "period",
	.event                     = "event",
}

// `isWord(src.charCodeAt(at))`: false past the end, and for a character that is not ASCII.
@(private = "file")
word_at :: proc "contextless" (src: string, at: int) -> bool {
	return at < len(src) && shared.is_word(rune(src[at]))
}

// `isSpace(src.charCodeAt(at))`: false past the end.
@(private = "file")
space_at :: proc "contextless" (src: string, at: int) -> bool {
	return at < len(src) && shared.is_space(shared.rune_at(src, at))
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
		if common.keyword_at(src, p, "timeline") {
			e = p + 8
			for e < n && (src[e] == 32 || src[e] == 9) {
				e += 1
			}
			lr := common.keyword_at(src, e, "lr")
			if e > p + 8 && (lr || common.keyword_at(src, e, "td")) && !word_at(src, e + 2) {
				emit(src, &out, &p, lr ? .timeline_lr : .timeline_td, e + 2)
				continue
			}
			if !word_at(src, p + 8) {
				emit(src, &out, &p, .timeline, p + 8)
				continue
			}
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
					emit(src, &out, &p, .title, common.line_end(src, p + 5 + shared.width_at(src, p + 5)))
					continue
				}
			}
		}
		e = common.accessibility(src, p, &out, int(T.acc_title))
		if e != p {
			p = e
			continue
		}
		// Like Mermaid, a bare section uses the next line as its name.
		if common.keyword_at(src, p, "section") && space_at(src, p + 7) {
			from := p + 7 + shared.width_at(src, p + 7)
			e = from
			for e < n && src[e] != 58 && src[e] != 10 {
				e += 1
			}
			if e > from {
				emit(src, &out, &p, .section, e)
				continue
			}
		}
		if c != 58 {
			e = p + 1
			for e < n && src[e] != 35 && src[e] != 58 && src[e] != 10 {
				e += 1
			}
			emit(src, &out, &p, .period, e)
			continue
		}
		// An event runs to the end of the line or to a colon that is followed by whitespace.
		if space_at(src, p + 1) {
			from := p + 1 + shared.width_at(src, p + 1)
			for e = from; e < n; e += 1 {
				k := src[e]
				if k == 10 || (k == 58 && space_at(src, e + 1)) {
					break
				}
			}
			if e > from {
				emit(src, &out, &p, .event, e)
				continue
			}
		}
		emit(src, &out, &p, .INVALID, p + 1)
	}

	// Jison marks its lexer done when a rule runs on empty input, so an accessibility value that
	// matches nothing at the very end of the text is followed by no EOF token.
	if len(out.starts) == 0 || out.starts[len(out.starts) - 1] < n {
		emit(src, &out, &p, .EOF, n)
	}
	emit(src, &out, &p, .END, n)
	return out
}
