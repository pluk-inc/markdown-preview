// Port of src/diagrams/pie/render.ts.
package diagram_pie

import "core:math"
import "core:strings"
import shared "../../shared"
import common "../common"

@(private = "file")
RADIUS :: 120
@(private = "file")
SWATCH :: 12
@(private = "file")
ROW :: 26
@(private = "file")
GAP :: 32
@(private = "file")
OUTSIDE :: 28

num :: shared.num

@(private = "file")
option :: proc(config: shared.Config, key: string) -> shared.Yaml_Value {
	section, _ := shared.yaml_get(config, "pie")
	record, ok := shared.yaml_record(section)
	if !ok {
		return nil
	}
	value, _ := shared.yaml_get(record, key)
	return value
}

@(private = "file")
point :: proc(angle: f64, radius: f64) -> string {
	return strings.concatenate({num(shared.js_sin(angle) * radius), ",", num(-shared.js_cos(angle) * radius)})
}

@(private = "file")
ring :: proc(r: f64, sweep: string) -> string {
	return strings.concatenate(
		{"M0,", num(-r), "A", num(r), ",", num(r), " 0 1 ", sweep, " 0,", num(r), "A", num(r), ",", num(r), " 0 1 ", sweep, " 0,", num(-r), "Z"},
	)
}

@(private = "file")
slice :: proc(start: f64, end: f64, outer: f64, inner: f64) -> string {
	if end - start >= math.PI * 2 - 1e-9 {
		return strings.concatenate({ring(outer, "1"), inner > 0 ? ring(inner, "0") : ""})
	}
	large := end - start > math.PI ? "1" : "0"
	if inner <= 0 {
		return strings.concatenate({"M0,0L", point(start, outer), "A", num(outer), ",", num(outer), " 0 ", large, " 1 ", point(end, outer), "Z"})
	}
	return strings.concatenate(
		{
			"M",
			point(start, outer),
			"A",
			num(outer),
			",",
			num(outer),
			" 0 ",
			large,
			" 1 ",
			point(end, outer),
			"L",
			point(end, inner),
			"A",
			num(inner),
			",",
			num(inner),
			" 0 ",
			large,
			" 0 ",
			point(start, inner),
			"Z",
		},
	)
}

@(private = "file")
Draw_Data :: struct {
	model:   ^Pie_Model,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_pie :: proc(model: ^Pie_Model, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	data := Draw_Data{model, config, options}
	return common.fit_width(options, RADIUS * 2, 140, proc(data: rawptr, diameter: f64, tight: bool) -> (shared.Rendered, ^shared.Error) {
			d := (^Draw_Data)(data)
			return draw(d.model, d.config, d.options, diameter / 2, tight)
		}, &data)
}

@(private = "file")
Placed :: struct {
	x, y, width: f64,
}

// `tight` is set when the chart does not fit the width it has with its legend beside it.
@(private = "file")
draw :: proc(
	model: ^Pie_Model,
	config: shared.Config,
	options: shared.Render_Options,
	radius: f64,
	tight: bool,
) -> (
	result: shared.Rendered,
	err: ^shared.Error,
) {
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8

	position, position_is_number := option(config, "textPosition").(f64)
	text_position := position_is_number && position >= 0 && position <= 1 ? position : 0.75
	hole, hole_is_number := option(config, "donutHole").(f64)
	inner := hole_is_number && hole > 0 && hole <= 0.9 ? hole * radius : 0
	placed_value := option(config, "legendPosition")
	placed := "right"
	#partial switch _ in placed_value {
	case nil, shared.Yaml_Null:
	case:
		placed = shared.yaml_to_string(placed_value) or_return
	}
	legend_position := tight && (placed == "left" || placed == "right") ? "bottom" : placed

	entries := model.labels[:]
	sum: f64 = 0
	for label in entries {
		sum += model.sections[label]
	}

	legend := make([]shared.Label, len(entries))
	for label, i in entries {
		value := model.sections[label]
		legend[i] = shared.layout_label(
			model.show_data ? strings.concatenate({label, " [", shared.js_number(value), "]"}) : label,
			false,
			measurer,
			small,
			4000,
		)
	}
	legend_width: f64 = 0
	for label in legend {
		legend_width = max(legend_width, label.width)
	}
	legend_width += len(legend) > 0 ? SWATCH + 8 : 0
	legend_height := f64(len(legend) * ROW)

	title := shared.layout_label(model.title.? or_else "", false, measurer, size, common.title_room(options), {.Bold})
	title_height := title.height > 0 ? title.height + 16 : 0

	// A slice too thin for its percentage gets the label outside the rim, which needs a margin.
	shares := make([]f64, len(entries))
	for label, i in entries {
		value := model.sections[label]
		share := sum > 0 ? value / sum : 0
		shares[i] = share * 100 >= 1 && shared.to_fixed(share * 100, 0) != "0" ? share : 0
	}
	narrow := make([]bool, len(entries))
	any_narrow := false
	for share, i in shares {
		if share == 0 || share >= 0.5 {
			continue
		}
		chord := 2 * radius * text_position * shared.js_sin(share * math.PI)
		narrow[i] = chord < shared.measure(measurer, strings.concatenate({shared.to_fixed(share * 100, 0), "%"}), small, {}) + 6
		any_narrow ||= narrow[i]
	}
	margin: f64 = any_narrow ? OUTSIDE : 0

	side := legend_position == "left" || legend_position == "right" || legend_position == "center" ? legend_position : ""
	stacked := legend_position == "top" || legend_position == "bottom"
	diameter := (radius + margin) * 2
	width := diameter
	height := diameter
	if side == "left" || side == "right" {
		width += legend_width > 0 ? GAP + legend_width : 0
		height = max(height, legend_height)
	} else if stacked {
		width = max(width, legend_width)
		height += legend_height > 0 ? 20 + legend_height : 0
	}
	width = max(width, title.width)

	cx := pad + (side == "left" ? legend_width + GAP + diameter / 2 : side == "right" ? diameter / 2 : width / 2)
	body_top := pad + title_height
	cy := body_top + (legend_position == "top" ? legend_height + 20 + diameter / 2 : stacked ? diameter / 2 : height / 2)

	slices := strings.builder_make()
	labels := strings.builder_make()
	outside := strings.builder_make()
	angle: f64 = 0
	rim := radius + OUTSIDE / 2
	placed_outside := make([dynamic]Placed)
	clear :: proc(placed_outside: []Placed, x, y, width, small: f64) -> bool {
		for other in placed_outside {
			if !(abs(x - other.x) >= (width + other.width) / 2 + 2 || abs(y - other.y) >= small + 2) {
				return false
			}
		}
		return true
	}
	for label, index in entries {
		share := shares[index]
		if share == 0 {
			continue
		}
		end := angle + share * math.PI * 2
		strings.write_string(&slices, `<path class="diagram-slice" data-id="`)
		strings.write_string(&slices, shared.esc_text(label))
		strings.write_string(&slices, `" d="`)
		strings.write_string(&slices, slice(angle, end, radius, inner))
		strings.write_string(&slices, `" fill="`)
		strings.write_string(&slices, shared.series_color(index))
		strings.write_string(&slices, `"/>`)
		mid := (angle + end) / 2
		text := strings.concatenate({shared.to_fixed(share * 100, 0), "%"})
		if narrow[index] {
			width := shared.measure(measurer, text, small, {})
			at := mid
			for step := 0; step < 360 && !clear(placed_outside[:], shared.js_sin(at) * rim, -shared.js_cos(at) * rim, width, small); step += 1 {
				at += 2 / rim
			}
			x := shared.js_sin(at) * rim
			y := -shared.js_cos(at) * rim
			append(&placed_outside, Placed{x, y, width})
			strings.write_string(&outside, `<text x="`)
			strings.write_string(&outside, num(x))
			strings.write_string(&outside, `" y="`)
			strings.write_string(&outside, num(y + small * 0.35))
			strings.write_string(&outside, `">`)
			strings.write_string(&outside, text)
			strings.write_string(&outside, "</text>")
		} else {
			r := radius * text_position
			strings.write_string(&labels, `<text x="`)
			strings.write_string(&labels, num(shared.js_sin(mid) * r))
			strings.write_string(&labels, `" y="`)
			strings.write_string(&labels, num(-shared.js_cos(mid) * r + small * 0.35))
			strings.write_string(&labels, `"`)
			strings.write_string(&labels, shared.series_ink_fill(index))
			strings.write_string(&labels, ">")
			strings.write_string(&labels, text)
			strings.write_string(&labels, "</text>")
		}
		angle = end
	}
	slices_text := strings.to_string(slices)
	if slices_text == "" {
		slices_text = strings.concatenate({`<circle class="diagram-slice" r="`, shared.js_number(radius), `" fill="none" stroke="var(--_b)"/>`})
	}

	legend_out := strings.builder_make()
	lx, ly: f64
	if side == "right" {
		lx = cx + diameter / 2 + GAP
		ly = body_top + (height - legend_height) / 2
	} else if side == "left" {
		lx = pad
		ly = body_top + (height - legend_height) / 2
	} else if side == "center" {
		lx = cx - legend_width / 2
		ly = cy - legend_height / 2
	} else {
		lx = pad + (width - legend_width) / 2
		ly = legend_position == "top" ? body_top : body_top + diameter + 20
	}
	for label, index in legend {
		y := ly + f64(index * ROW) + ROW / 2
		strings.write_string(&legend_out, `<g class="diagram-legend-item" data-id="`)
		strings.write_string(&legend_out, shared.esc_text(entries[index]))
		strings.write_string(&legend_out, `"><rect x="`)
		strings.write_string(&legend_out, num(lx))
		strings.write_string(&legend_out, `" y="`)
		strings.write_string(&legend_out, num(y - SWATCH / 2))
		strings.write_string(&legend_out, `" width="12" height="12" rx="2" fill="`)
		strings.write_string(&legend_out, shared.series_color(index))
		strings.write_string(&legend_out, `"/>`)
		strings.write_string(&legend_out, shared.label_svg(label, lx + SWATCH + 8 + label.width / 2, y, ""))
		strings.write_string(&legend_out, "</g>")
	}

	total_width := math.ceil(width + 2 * pad)
	total_height := math.ceil(height + title_height + 2 * pad)
	labels_text := strings.to_string(labels)
	outside_text := strings.to_string(outside)
	legend_text := strings.to_string(legend_out)
	translate := strings.concatenate({`transform="translate(`, num(cx), ",", num(cy), `)"`})
	content := strings.concatenate(
		{
			shared.label_svg(title, total_width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
			`<g class="diagram-slices" `,
			translate,
			` stroke="var(--_bg)" stroke-width="1" stroke-linejoin="round">`,
			slices_text,
			"</g>",
			labels_text != "" ? strings.concatenate({`<g class="diagram-slice-labels" `, translate, ` font-size="`, shared.js_number(small), `" text-anchor="middle" fill="var(--_bg)">`, labels_text, "</g>"}) : "",
			outside_text != "" ? strings.concatenate({`<g class="diagram-slice-labels" `, translate, ` font-size="`, shared.js_number(small), `" text-anchor="middle">`, outside_text, "</g>"}) : "",
			legend_text != "" ? strings.concatenate({`<g class="diagram-legend" font-size="`, shared.js_number(small), `">`, legend_text, "</g>"}) : "",
		},
	)

	return {
			svg = shared.svg_document("pie", total_width, total_height, size, options, {acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""}, content),
			width = total_width,
			height = total_height,
		},
		nil
}
