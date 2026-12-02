// Port of src/diagrams/common/literal-label.ts.
package diagram_common

import "core:strings"
import shared "../../shared"

// const SPACE = /\s/;
@(private = "file")
SPACE :: proc(s: string) -> bool {
	return shared.is_space(shared.rune_at(s, 0))
}

// The byte offsets where the characters of `raw` start (`Array.from(raw)`), and its length
// after them.
@(private = "file")
char_starts :: proc(raw: string) -> [dynamic]int {
	out := make([dynamic]int, 0, len(raw) + 1)
	for i := 0; i < len(raw); i += shared.width_at(raw, i) {
		append(&out, i)
	}
	append(&out, len(raw))
	return out
}

// Literal labels, including filenames and protocol fields, must retain every character but the
// spaces a line breaks at. Long words can break between code points; measurement stays bounded
// by one line of text.
literal_label :: proc(text: string, measurer: shared.Text_Measurer, size: f64, room: f64, style := shared.Style{}) -> shared.Label {
	lines := make([dynamic]string)
	for raw in strings.split(text, "\n") {
		at := char_starts(raw)
		count := len(at) - 1
		if count == 0 {
			append(&lines, "")
		}
		chars :: proc(raw: string, at: [dynamic]int, from, to: int) -> string {
			return raw[at[from]:at[to]]
		}
		from := 0
		for from < count {
			fits :: proc(raw: string, at: [dynamic]int, from, length: int, measurer: shared.Text_Measurer, size, room: f64, style: shared.Style) -> bool {
				return shared.measure(measurer, raw[at[from]:at[from + length]], size, style) <= room
			}
			hi := 1
			for hi < count - from && fits(raw, at, from, hi, measurer, size, room, style) {
				hi = min(count - from, hi * 2)
			}
			lo := 1
			for lo < hi {
				mid := (lo + hi + 1) / 2
				if fits(raw, at, from, mid, measurer, size, room, style) {
					lo = mid
				} else {
					hi = mid - 1
				}
			}
			take := lo
			wraps := from + take < count
			if wraps && !SPACE(chars(raw, at, from + take, from + take + 1)) {
				for i := take - 1; i > 0; i -= 1 {
					if SPACE(chars(raw, at, from + i, from + i + 1)) {
						take = i + 1
						break
					}
				}
			}
			line := chars(raw, at, from, from + take)
			trimmed := shared.js_trim_end(line)
			append(&lines, wraps ? (trimmed != "" ? trimmed : line) : line)
			from += take
			for wraps && from < count && SPACE(chars(raw, at, from, from + 1)) {
				from += 1
			}
		}
	}
	if text == "" {
		clear(&lines)
	}
	widths := make([]f64, len(lines))
	for line, i in lines {
		widths[i] = shared.measure(measurer, line, size, style)
	}
	width: f64 = 0
	for w in widths {
		width = max(width, w)
	}
	line_height := shared.js_round(size * 1.5)
	out := make([][]shared.Span, len(lines))
	for line, i in lines {
		out[i] = make([]shared.Span, 1)
		out[i][0] = {text = line, style = style, width = widths[i]}
	}
	return {lines = out, widths = widths, width = width, height = f64(len(lines)) * line_height, size = size, line_height = line_height}
}

// The longest text of a span that `break_label` gives a host measurer in one call: far more
// than a line of room has, where no character is of no width.
HOST_PREFIX_MOST :: 1024

break_label :: proc(label: shared.Label, measurer: shared.Text_Measurer, room: f64) -> shared.Label {
	if label.width <= room {
		return label
	}
	lines := make([dynamic][]shared.Span)
	widths := make([dynamic]f64)
	for i in 0 ..< len(label.lines) {
		if label.widths[i] <= room {
			append(&lines, label.lines[i])
			append(&widths, label.widths[i])
			continue
		}
		current := make([dynamic]shared.Span)
		width: f64 = 0
		// The text of the last span of `current`, which grows by one character at a time. The
		// upstream joins strings; a copy of the joined text for each character would take memory
		// that grows with the square of its length, so the text grows in a builder instead.
		text: strings.Builder
		// The metrics measurer sums whole units, so the units of `text` grow with it, and a width
		// from them is the width of the whole text, exactly: a long run of marks of no width is
		// then not measured again for each mark.
		metrics := measurer.width == shared.metrics_width
		units: f64 = 0
		commit :: proc(lines: ^[dynamic][]shared.Span, widths: ^[dynamic]f64, current: ^[dynamic]shared.Span, width: ^f64) {
			append(lines, current[:])
			append(widths, width^)
			current^ = make([dynamic]shared.Span)
			width^ = 0
		}
		for span in label.lines[i] {
			if span.icon != nil || span.math != nil {
				if len(current) > 0 && width + span.width > room {
					commit(&lines, &widths, &current, &width)
				}
				append(&current, span)
				width += span.width
				continue
			}
			for k := 0; k < len(span.text); {
				w := shared.width_at(span.text, k)
				char := span.text[k:k + w]
				k += w
				last: ^shared.Span = len(current) > 0 ? &current[len(current) - 1] : nil
				joined := last != nil && last.icon == nil && last.math == nil && last.style == span.style
				if joined {
					strings.write_string(&text, char)
				}
				char_units := metrics ? shared.metrics_units(char, span.style + measurer.add) : 0
				next_width: f64
				if metrics {
					next_width = shared.metrics_scale((joined ? units : 0) + char_units, label.size, span.style + measurer.add)
				} else if joined && len(text.buf) > HOST_PREFIX_MOST {
					// A host measurer measures the whole text of the span for each character, and
					// characters of no width (combining marks) never end a line: a long run of
					// them would send text that grows with the square of its length through the
					// host. Past `HOST_PREFIX_MOST` bytes, the width of the span grows by the
					// width of the character alone. The metrics measurer (the oracle's) is above.
					next_width = last.width + shared.measure(measurer, char, label.size, span.style)
				} else {
					next_width = shared.measure(measurer, joined ? strings.to_string(text) : char, label.size, span.style)
				}
				added := next_width - (joined ? last.width : 0)
				if len(current) > 0 && width + added > room {
					if joined {
						// The builder may have moved: the span keeps its text without the character.
						last.text = string(text.buf[:len(text.buf) - w])
					}
					commit(&lines, &widths, &current, &width)
					last = nil
					added = metrics ? shared.metrics_scale(char_units, label.size, span.style + measurer.add) : shared.measure(measurer, char, label.size, span.style)
				}
				if last != nil && last.icon == nil && last.math == nil && last.style == span.style {
					last.text = strings.to_string(text)
					last.width += added
					units += char_units
				} else {
					// A new builder: the spans before it keep the text they have.
					text = strings.builder_make()
					strings.write_string(&text, char)
					units = char_units
					append(&current, shared.Span{text = strings.to_string(text), style = span.style, width = added})
				}
				width += added
			}
		}
		if len(current) > 0 || len(label.lines[i]) == 0 {
			commit(&lines, &widths, &current, &width)
		}
	}
	width: f64 = 0
	for w in widths {
		width = max(width, w)
	}
	broken := label
	broken.lines = lines[:]
	broken.widths = widths[:]
	broken.width = width
	broken.height = f64(len(lines)) * label.line_height
	return len(label.heights) > 0 ? shared.with_heights(broken) : broken
}

// Writes a label with every line starting at x. A line is anchored at its start and keeps its
// spaces, so that where it begins does not depend on how its text was measured.
left_label_svg :: proc(label: shared.Label, x: f64, top: f64, attrs: string) -> string {
	shared_ := shared.shared_style(label)
	open := strings.concatenate({"<text", shared.text_style(attrs, shared_)})
	body := strings.builder_make()
	for i in 0 ..< len(label.lines) {
		spans := label.lines[i]
		cy := top + (f64(i) + 0.5) * label.line_height
		has_icon := false
		for span in spans {
			if span.icon != nil {
				has_icon = true
			}
		}
		if has_icon {
			width := label.widths[i]
			one := label
			lines := make([][]shared.Span, 1)
			lines[0] = spans
			ws := make([]f64, 1)
			ws[0] = width
			one.lines = lines
			one.widths = ws
			one.width = width
			one.height = label.line_height
			strings.write_string(&body, shared.label_svg(one, x + width / 2, cy, attrs))
			continue
		}
		text := strings.builder_make()
		for span in spans {
			own := shared.span_style(span.style - shared_)
			if own != "" {
				strings.write_string(&text, "<tspan")
				strings.write_string(&text, own)
				strings.write_byte(&text, '>')
				strings.write_string(&text, shared.esc(span.text))
				strings.write_string(&text, "</tspan>")
			} else {
				strings.write_string(&text, shared.esc(span.text))
			}
		}
		if strings.builder_len(text) > 0 {
			strings.write_string(&body, open)
			strings.write_string(&body, ` x="`)
			strings.write_string(&body, shared.num(x))
			strings.write_string(&body, `" y="`)
			strings.write_string(&body, shared.num(cy + label.size * 0.35))
			strings.write_string(&body, `" text-anchor="start" xml:space="preserve">`)
			strings.write_string(&body, strings.to_string(text))
			strings.write_string(&body, "</text>")
		}
	}
	return strings.to_string(body)
}
