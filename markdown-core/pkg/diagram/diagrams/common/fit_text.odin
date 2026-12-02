// Port of src/diagrams/common/fit-text.ts.
package diagram_common

import "core:math"
import "core:strings"
import layout "../../layout"
import shared "../../shared"

Fitted :: struct {
	text:  string,
	size:  f64,
	width: f64,
}

// Fits one line of text into a width: first by shrinking the font down to `min`, then by cutting
// the text and adding an ellipsis. Returns false when not even one character fits.
fit_text :: proc(
	text: string,
	max: f64,
	size: f64,
	min: f64,
	measurer: shared.Text_Measurer,
	style := shared.Style{},
) -> (
	fitted: Fitted,
	ok: bool,
) {
	if text == "" || max <= 0 {
		return
	}
	width := shared.measure(measurer, text, size, style)
	if width <= max {
		return {text, size, width}, true
	}

	// Width grows with font size, so one division lands on the right size or just above it.
	smaller := layout.js_max(min, math.floor((size * max) / width))
	for smaller >= min {
		width = shared.measure(measurer, text, smaller, style)
		if width <= max {
			return {text, smaller, width}, true
		}
		smaller -= 1
	}

	// Array.from(text): the byte offsets where the characters start, and the length after them.
	chars := make([dynamic]int, 0, len(text) + 1)
	for i := 0; i < len(text); i += shared.width_at(text, i) {
		append(&chars, i)
	}
	count := len(chars)
	append(&chars, len(text))
	cut :: proc(text: string, chars: [dynamic]int, n: int) -> string {
		return strings.concatenate({shared.js_trim_end(text[:chars[n]]), "…"})
	}
	low := 0
	high := count - 1
	for low < high {
		mid := (low + high + 1) >> 1
		if shared.measure(measurer, cut(text, chars, mid), min, style) <= max {
			low = mid
		} else {
			high = mid - 1
		}
	}
	if low == 0 {
		return
	}
	out := cut(text, chars, low)
	width = shared.measure(measurer, out, min, style)
	if width <= max {
		return {out, min, width}, true
	}
	return
}
