// Port of src/diagrams/common/fit.ts.
package diagram_common

import "core:strings"
import shared "../../shared"

// `<br\s*\/?>` at byte `at`, with the `i` flag: where it ends, or -1.
@(private = "file")
br_at :: proc(text: string, at: int) -> int {
	if at + 2 >= len(text) || text[at] != '<' || text[at + 1] | 32 != 'b' || text[at + 2] | 32 != 'r' {
		return -1
	}
	p := shared.skip_spaces(text, at + 3)
	if p < len(text) && text[p] == '/' {
		p += 1
	}
	return p < len(text) && text[p] == '>' ? p + 1 : -1
}

// const RE_TAG_START = /<(?!br\s*\/?>)/gi; replaced by `&lt;`.
@(private = "file")
RE_TAG_START :: proc(text: string) -> string {
	b := strings.builder_make(0, len(text) + 16)
	for i in 0 ..< len(text) {
		if text[i] == '<' && br_at(text, i) < 0 {
			strings.write_string(&b, "&lt;")
		} else {
			strings.write_byte(&b, text[i])
		}
	}
	return strings.to_string(b)
}

// const RE_ICON = /:fa-/g; replaced by `&colon;fa-`.
@(private = "file")
RE_ICON :: proc(text: string) -> string {
	out, _ := strings.replace_all(text, ":fa-", "&colon;fa-")
	return out
}

// A line break, an encoded entity, a surrogate pair, or one character: the pieces a word can be cut between.
// const RE_UNIT = /<br\s*\/?>|ﬂ°°?\w+¶ß|&#?\w+;|[\ud800-\udbff][\udc00-\udfff]|[\s\S]/gi;
// The length in bytes of the piece at byte `at`.
@(private = "file")
RE_UNIT :: proc(text: string, at: int) -> int {
	if end := br_at(text, at); end >= 0 {
		return end - at
	}
	word_run :: proc(text: string, from: int) -> int {
		p := from
		for p < len(text) && shared.is_word(rune(text[p])) {
			p += 1
		}
		return p
	}
	if strings.has_prefix(text[at:], "ﬂ°") {
		p := at + len("ﬂ°")
		if strings.has_prefix(text[p:], "°") {
			p += len("°")
		}
		q := word_run(text, p)
		if q > p && strings.has_prefix(text[q:], "¶ß") {
			return q + len("¶ß") - at
		}
	}
	if text[at] == '&' {
		p := at + 1
		if p < len(text) && text[p] == '#' {
			p += 1
		}
		q := word_run(text, p)
		if q > p && q < len(text) && text[q] == ';' {
			return q + 1 - at
		}
	}
	return shared.width_at(text, at)
}

// Lays out text the way Mermaid's journey and timeline draw it: as plain text in which only
// <br> is markup, so other tags and icon names show as written instead of being read as formatting.
//
// The upstream's `raw` can be undefined, which lays out as "" does.
plain_label :: proc(raw: string, measurer: shared.Text_Measurer, size: f64, max: f64, base := shared.Style{}) -> shared.Label {
	text := raw
	if strings.index_byte(text, '<') >= 0 {
		text = RE_TAG_START(text)
	}
	if strings.contains(text, ":fa-") {
		text = RE_ICON(text)
	}
	return shared.layout_label(text, false, measurer, size, max, base)
}

// layoutLabel wraps at spaces only. For a box of fixed width, this also cuts any word too long to fit.
fit_label :: proc(raw: string, measurer: shared.Text_Measurer, size: f64, max: f64, base := shared.Style{}) -> shared.Label {
	label := plain_label(raw, measurer, size, max, base)
	if label.width <= max {
		return label
	}
	out := strings.builder_make(0, len(raw) + 16)
	width: f64 = 0
	for at := 0; at < len(raw); {
		n := RE_UNIT(raw, at)
		unit := raw[at:at + n]
		at += n
		length := shared.utf16_len(unit)
		if shared.js_trim(unit) == "" || (length > 2 && unit[0] == '<') {
			width = 0
		} else {
			w := shared.measure(measurer, length > 2 ? "x" : unit, size, base)
			if width > 0 && width + w > max {
				strings.write_byte(&out, '\n')
				width = 0
			}
			width += w
		}
		strings.write_string(&out, unit)
	}
	return plain_label(strings.to_string(out), measurer, size, max, base)
}
