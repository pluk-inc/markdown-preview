// Port of src/diagrams/radar/render.ts.
package diagram_radar

import "core:math"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

@(private = "file")
SWATCH :: 12
@(private = "file")
ROW :: 26
@(private = "file")
GAP :: 24

@(private = "file")
Point :: struct {
	x: f64,
	y: f64,
}

@(private = "file")
num :: proc(value: f64) -> string {
	return shared.num(value)
}

js_min :: layout.js_min
js_max :: layout.js_max

@(private = "file")
option :: proc(config: shared.Config, key: string, fallback: f64, min: f64, max: f64) -> f64 {
	section, _ := shared.yaml_get(config, "radar")
	record, is_record := shared.yaml_record(section)
	if !is_record {
		return fallback
	}
	found, _ := shared.yaml_get(record, key)
	value, ok := found.(f64)
	return ok && value >= min ? js_min(value, max) : fallback
}

relative_radius :: proc(value: f64, min: f64, max: f64, radius: f64) -> f64 {
	clipped := js_min(js_max(value, min), max)
	scaled := radius * (clipped - min)
	// Keep the original rounding unless multiplication overflows.
	return layout.is_finite(scaled) ? scaled / (max - min) : radius * ((clipped - min) / (max - min))
}

// A closed Catmull-Rom spline through the points, as cubic Bézier segments.
closed_round_curve :: proc(points: []Point, tension: f64) -> string {
	n := len(points)
	b := strings.builder_make()
	strings.write_string(&b, "M")
	strings.write_string(&b, num(points[0].x))
	strings.write_string(&b, ",")
	strings.write_string(&b, num(points[0].y))
	for i in 0 ..< n {
		p0 := points[(i - 1 + n) % n]
		p1 := points[i]
		p2 := points[(i + 1) % n]
		p3 := points[(i + 2) % n]
		strings.write_string(&b, " C")
		strings.write_string(&b, num(p1.x + (p2.x - p0.x) * tension))
		strings.write_string(&b, ",")
		strings.write_string(&b, num(p1.y + (p2.y - p0.y) * tension))
		strings.write_string(&b, " ")
		strings.write_string(&b, num(p2.x - (p3.x - p1.x) * tension))
		strings.write_string(&b, ",")
		strings.write_string(&b, num(p2.y - (p3.y - p1.y) * tension))
		strings.write_string(&b, " ")
		strings.write_string(&b, num(p2.x))
		strings.write_string(&b, ",")
		strings.write_string(&b, num(p2.y))
	}
	strings.write_string(&b, " Z")
	return strings.to_string(b)
}

@(private = "file")
polygon :: proc(points: []Point) -> string {
	b := strings.builder_make()
	for p, i in points {
		if i > 0 {
			strings.write_byte(&b, ' ')
		}
		strings.write_string(&b, num(p.x))
		strings.write_byte(&b, ',')
		strings.write_string(&b, num(p.y))
	}
	return strings.to_string(b)
}

@(private = "file")
Draw_Data :: struct {
	model:   ^Radar_Model,
	config:  shared.Config,
	options: shared.Render_Options,
	natural: f64,
}

render_radar :: proc(model: ^Radar_Model, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	natural := option(config, "width", 320, 1, 4000)
	data := Draw_Data{model, config, options, natural}
	return common.fit_width(options, natural, 160, proc(data: rawptr, width: f64, tight: bool) -> (shared.Rendered, ^shared.Error) {
			d := (^Draw_Data)(data)
			return draw(d.model, d.config, d.options, width, (option(d.config, "height", 320, 1, 4000) * width) / d.natural, tight), nil
		}, &data)
}

// `tight` is set when the chart does not fit the width it has with its legend beside it.
@(private = "file")
draw :: proc(model: ^Radar_Model, config: shared.Config, options: shared.Render_Options, width: f64, height: f64, tight: bool) -> shared.Rendered {
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8

	axis_scale := option(config, "axisScaleFactor", 1, 0, 10)
	label_factor := option(config, "axisLabelFactor", 1.05, 0, 10)
	tension := option(config, "curveTension", 0.17, 0, 1)
	radius := js_min(width, height) / 2

	axes, curves := model.axes, model.curves
	ticks, graticule, min := model.options.ticks, model.options.graticule, model.options.min
	count := len(axes)
	unit := make([]Point, count)
	for _, i in axes {
		angle := (2 * math.PI * f64(i)) / f64(count) - math.PI / 2
		unit[i] = {shared.js_cos(angle), shared.js_sin(angle)}
	}

	max, has_max := model.options.max.?
	if !has_max {
		max = math.inf_f64(-1)
		for curve in curves {
			for value in curve.entries {
				if value > max {
					max = value
				}
			}
		}
	}

	// The chart is drawn around the origin. Margins reserve space; labels and the legend widen it.
	x0 := -width / 2 - option(config, "marginLeft", 16, 0, 2000)
	x1 := width / 2 + option(config, "marginRight", 16, 0, 2000)
	y0 := -height / 2 - option(config, "marginTop", 16, 0, 2000)
	y1 := height / 2 + option(config, "marginBottom", 16, 0, 2000)

	grid := strings.builder_make()
	for i := 0.0; i < ticks; i += 1 {
		r := js_min(radius, (radius * (i + 1)) / ticks)
		if graticule == "circle" {
			strings.write_string(&grid, `<circle r="`)
			strings.write_string(&grid, num(r))
			strings.write_string(&grid, `"/>`)
		} else {
			scaled := make([]Point, count)
			for u, k in unit {
				scaled[k] = {u.x * r, u.y * r}
			}
			strings.write_string(&grid, `<polygon points="`)
			strings.write_string(&grid, polygon(scaled))
			strings.write_string(&grid, `"/>`)
		}
	}

	spokes := strings.builder_make()
	labels := strings.builder_make()
	for u, i in unit {
		reach := radius * axis_scale
		strings.write_string(&spokes, "M0,0L")
		strings.write_string(&spokes, num(u.x * reach))
		strings.write_string(&spokes, ",")
		strings.write_string(&spokes, num(u.y * reach))
		label := shared.layout_label(axes[i].label, false, measurer, small, 4000)
		at := radius * label_factor + 6
		// Each label hangs off its axis on the side away from the center.
		cx := u.x * at + (u.x > 0.01 ? label.width / 2 : u.x < -0.01 ? -label.width / 2 : 0)
		cy := u.y * at + (u.y > 0.01 ? label.height / 2 : u.y < -0.01 ? -label.height / 2 : 0)
		strings.write_string(&labels, `<g class="diagram-axis-label" data-id="`)
		strings.write_string(&labels, shared.esc_text(axes[i].name))
		strings.write_string(&labels, `">`)
		strings.write_string(&labels, shared.label_svg(label, cx, cy, ""))
		strings.write_string(&labels, "</g>")
		x0 = js_min(x0, cx - label.width / 2)
		x1 = js_max(x1, cx + label.width / 2)
		y0 = js_min(y0, cy - label.height / 2)
		y1 = js_max(y1, cy + label.height / 2)
	}

	shapes := strings.builder_make()
	for curve, index in curves {
		// Mermaid leaves out a curve that does not have a value for every axis.
		if len(curve.entries) != count {
			continue
		}
		points := make([]Point, len(curve.entries))
		for value, i in curve.entries {
			r := relative_radius(value, min, max, radius)
			safe := layout.is_finite(r) ? r : 0
			points[i] = {unit[i].x * safe, unit[i].y * safe}
		}
		color := shared.series_color(index)
		attrs := strings.concatenate({` class="diagram-curve" data-id="`, shared.esc_text(curve.name), `" fill="`, color, `" stroke="`, color, `"`})
		if graticule == "circle" {
			strings.write_string(&shapes, "<path")
			strings.write_string(&shapes, attrs)
			strings.write_string(&shapes, ` d="`)
			strings.write_string(&shapes, closed_round_curve(points, tension))
			strings.write_string(&shapes, `"/>`)
		} else {
			strings.write_string(&shapes, "<polygon")
			strings.write_string(&shapes, attrs)
			strings.write_string(&shapes, ` points="`)
			strings.write_string(&shapes, polygon(points))
			strings.write_string(&shapes, `"/>`)
		}
	}

	legend: []shared.Label
	if model.options.show_legend {
		legend = make([]shared.Label, len(curves))
		for curve, i in curves {
			legend[i] = shared.layout_label(curve.label, false, measurer, small, 4000)
		}
	}
	legend_width: f64 = 0
	for label in legend {
		legend_width = js_max(legend_width, label.width)
	}
	legend_height := f64(len(legend) * ROW)
	legend_x := tight ? -(SWATCH + 8 + legend_width) / 2 : x1 + GAP
	legend_top := tight ? y1 + GAP / 2 : -legend_height / 2
	if len(legend) > 0 && tight {
		x0 = js_min(x0, legend_x)
		x1 = js_max(x1, -legend_x)
		y1 = legend_top + legend_height
	} else if len(legend) > 0 {
		x1 = legend_x + SWATCH + 8 + legend_width
		y0 = js_min(y0, -legend_height / 2)
		y1 = js_max(y1, legend_height / 2)
	}
	legend_out := strings.builder_make()
	for label, index in legend {
		y := legend_top + f64(index * ROW) + ROW / 2
		color := shared.series_color(index)
		strings.write_string(&legend_out, `<g class="diagram-legend-item" data-id="`)
		strings.write_string(&legend_out, shared.esc_text(curves[index].name))
		strings.write_string(&legend_out, `"><rect x="`)
		strings.write_string(&legend_out, num(legend_x))
		strings.write_string(&legend_out, `" y="`)
		strings.write_string(&legend_out, num(y - SWATCH / 2))
		strings.write_string(&legend_out, `" width="12" height="12" rx="2" fill="`)
		strings.write_string(&legend_out, color)
		strings.write_string(&legend_out, `" fill-opacity="0.4" stroke="`)
		strings.write_string(&legend_out, color)
		strings.write_string(&legend_out, `"/>`)
		strings.write_string(&legend_out, shared.label_svg(label, legend_x + SWATCH + 8 + label.width / 2, y, ""))
		strings.write_string(&legend_out, "</g>")
	}

	title := shared.layout_label(model.title.? or_else "", false, measurer, size, common.title_room(options), {.Bold})
	title_height := title.height > 0 ? title.height + 8 : 0
	body_width := js_max(x1 - x0, title.width)
	total_width := math.ceil(body_width + 2 * pad)
	total_height := math.ceil(y1 - y0 + title_height + 2 * pad)
	origin := strings.concatenate({"translate(", num(pad + (body_width - (x1 - x0)) / 2 - x0), ",", num(pad + title_height - y0), ")"})

	grid_text := strings.to_string(grid)
	spokes_text := strings.to_string(spokes)
	shapes_text := strings.to_string(shapes)
	labels_text := strings.to_string(labels)
	legend_text := strings.to_string(legend_out)
	small_text := shared.js_number(small)
	content := strings.concatenate(
		{
			shared.label_svg(title, total_width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
			`<g transform="`,
			origin,
			`">`,
			grid_text != "" ? strings.concatenate({`<g class="diagram-graticule" fill="none" stroke="var(--_a)">`, grid_text, "</g>"}) : "",
			spokes_text != "" ? strings.concatenate({`<path class="diagram-axes" d="`, spokes_text, `" fill="none" stroke="var(--_b)"/>`}) : "",
			shapes_text != "" ? strings.concatenate({`<g class="diagram-curves" fill-opacity="0.2" stroke-width="1.5" stroke-linejoin="round">`, shapes_text, "</g>"}) : "",
			labels_text != "" ? strings.concatenate({`<g class="diagram-axis-labels" font-size="`, small_text, `">`, labels_text, "</g>"}) : "",
			legend_text != "" ? strings.concatenate({`<g class="diagram-legend" font-size="`, small_text, `">`, legend_text, "</g>"}) : "",
			"</g>",
		},
	)

	return {
		svg = shared.svg_document("radar", total_width, total_height, size, options, {acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""}, content),
		width = total_width,
		height = total_height,
	}
}
