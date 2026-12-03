// Port of src/diagrams/info/render.ts.
package diagram_info

import "core:math"
import "core:strings"
import shared "../../shared"
import layout "../../layout"

// The upstream writes its name (with a capital letter) and its version, from its package.json.
// The port reads them from UPSTREAM, which names the upstream release that it is a port of.
render_info :: proc(model: ^Info_Model, _config: shared.Config, options: shared.Render_Options) -> shared.Rendered {
	size := options.font_size.? or_else 16
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8

	title := shared.layout_label(model.title.? or_else "", false, measurer, size, 4000, {.Bold})
	title_height := title.height > 0 ? title.height + 8 : 0
	name := shared.upstream_field("name")
	text := shared.layout_label(strings.concatenate({strings.to_upper(name[:1]), name[1:], " v", shared.upstream_field("version")}), false, measurer, size, 4000)

	width := math.ceil(layout.js_max(title.width, text.width) + 2 * pad)
	height := math.ceil(title_height + text.height + 2 * pad)
	content := strings.concatenate(
		{
			shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
			shared.label_svg(text, width / 2, pad + title_height + text.height / 2, ` class="diagram-version" fill="var(--_m)"`),
		},
	)

	return {
		svg = shared.svg_document(
			"info",
			width,
			height,
			size,
			options,
			{acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""},
			content,
		),
		width = width,
		height = height,
		links = {},
	}
}
