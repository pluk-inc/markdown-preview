// Port of src/svg/title.ts.
package diagram_shared

import "core:math"
import "core:strings"
import layout "../layout"

// Mermaid draws diagram titles as text, whatever they hold.
//
// The upstream's `undefined` title is "".
title_label :: proc(title: string, measurer: Text_Measurer, size: f64, max_width: f64) -> Label {
	without_math()
	return layout_label(title, false, measurer, size, max_width, {.Bold})
}

Titled :: struct {
	width:   f64,
	height:  f64,
	content: string,
}

// Puts a diagram title above content that was laid out without one.
with_title :: proc(
	title: string,
	measurer: Text_Measurer,
	size: f64,
	pad: f64,
	width: f64,
	height: f64,
	content: string,
) -> Titled {
	label := title_label(title, measurer, size, 4000)
	if label.height == 0 {
		return {width, height, content}
	}
	shift := label.height + 12
	full := layout.js_max(width, math.ceil(label.width + 2 * pad))
	return {
		width = full,
		height = math.ceil(height + shift),
		content = strings.concatenate(
			{
				label_svg(label, full / 2, pad + label.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
				`<g transform="translate(`,
				num((full - width) / 2),
				",",
				num(shift),
				`)">`,
				content,
				"</g>",
			},
		),
	}
}
