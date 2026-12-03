// Port of src/diagrams/quadrant/render.ts.
package diagram_quadrant

import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

@(private = "file")
GAP :: 4
@(private = "file")
CAREFUL :: 300

@(private = "file")
Dot :: struct {
	cx:    f64,
	cy:    f64,
	reach: f64,
	text:  shared.Label,
}

@(private = "file")
setting :: proc(config: shared.Config, key: string) -> shared.Yaml_Value {
	section, _ := shared.yaml_get(config, "quadrantChart")
	record, ok := shared.yaml_record(section)
	if !ok {
		return nil
	}
	value, _ := shared.yaml_get(record, key)
	return value
}

@(private = "file")
length :: proc(config: shared.Config, key: string, fallback: f64, max: f64) -> f64 {
	value, is_number := setting(config, key).(f64)
	return is_number && value >= 0 ? min(value, max) : fallback
}

// Mermaid's quadrantChart font size keys; without them the sizes follow fontSize.
@(private = "file")
text_size :: proc(config: shared.Config, key: string, fallback: f64) -> f64 {
	value, is_number := setting(config, key).(f64)
	return is_number && value - value == 0 ? min(72, max(4, value)) : fallback
}

@(private = "file")
hex :: proc(color: string) -> string {
	return strings.has_prefix(color, "#") ? color : strings.concatenate({"#", color})
}

// The state of `renderQuadrant` that its closures share.
@(private = "file")
Drawing :: struct {
	measurer: shared.Text_Measurer,
	taken:    [dynamic]f64,
}

@(private = "file")
label :: proc(d: ^Drawing, text: Maybe(Quadrant_Text), font_size: f64, max: f64) -> shared.Label {
	t, ok := text.?
	return shared.layout_label(ok ? t.text : "", ok && t.markdown, d.measurer, font_size, layout.js_max(max, 40))
}

@(private = "file")
is_clear :: proc(d: ^Drawing, from: int, x0, y0, x1, y1: f64) -> bool {
	taken := d.taken[:]
	for k := from; k < len(taken); k += 4 {
		// Empty quadrant labels must not block point labels.
		if taken[k] >= taken[k + 2] || taken[k + 1] >= taken[k + 3] {
			continue
		}
		if x0 < taken[k + 2] && x1 > taken[k] && y0 < taken[k + 3] && y1 > taken[k + 1] {
			return false
		}
	}
	return true
}

render_quadrant :: proc(model: ^Quadrant_Db, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	num :: shared.num
	size := options.font_size.? or_else 16
	title_size := text_size(config, "titleFontSize", size)
	quadrant_size := text_size(config, "quadrantLabelFontSize", size)
	x_axis_size := text_size(config, "xAxisLabelFontSize", shared.js_round(size * 0.875))
	y_axis_size := text_size(config, "yAxisLabelFontSize", shared.js_round(size * 0.875))
	point_size := text_size(config, "pointLabelFontSize", shared.js_round(size * 0.75))
	// Sizes that differ from the one a label inherits.
	size_attr :: proc(own: f64, inherited: f64) -> string {
		return own == inherited ? "" : strings.concatenate({` font-size="`, shared.js_number(own), `"`})
	}
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	natural := shared.js_round(max(100, length(config, "chartWidth", 500, 4000)))
	width := shared.js_round(common.cap_width(options, natural, 280))
	height := shared.js_round((max(100, length(config, "chartHeight", 500, 4000)) * width) / natural)
	outer := length(config, "quadrantPadding", options.padding.? or_else 8, 200)
	x_pad := length(config, "xAxisLabelPadding", 5, 200)
	y_pad := length(config, "yAxisLabelPadding", 5, 200)
	has_points := len(model.points) > 0

	d := Drawing {
		measurer = measurer,
	}

	title := shared.layout_label(model.title.? or_else "", false, measurer, title_size, layout.js_max(width - 2 * outer, 40), {.Bold})
	title_pad := length(config, "titlePadding", 10, 200)
	title_space := title.height > 0 ? title.height + title_pad : 0

	non_empty :: proc(text: Maybe(Quadrant_Text)) -> bool {
		t, ok := text.?
		return ok && t.text != ""
	}
	has_x := non_empty(model.x_axis_left) || non_empty(model.x_axis_right)
	has_y := non_empty(model.y_axis_bottom) || non_empty(model.y_axis_top)
	// Mermaid moves the x axis labels below the chart as soon as there are points.
	x_position, _ := setting(config, "xAxisPosition").(string)
	x_below := has_points || x_position == "bottom"
	y_position, _ := setting(config, "yAxisPosition").(string)
	y_right := y_position == "right"

	side := width - 2 * outer
	x_left := label(&d, model.x_axis_left, x_axis_size, model.x_axis_right != nil ? side / 2 - 16 : side)
	x_right := label(&d, model.x_axis_right, x_axis_size, side / 2 - 16)
	x_height := max(x_left.height, x_right.height)
	x_space := has_x ? x_height + x_pad : 0
	tall := height - 2 * outer - title_space - x_space
	y_bottom := label(&d, model.y_axis_bottom, y_axis_size, model.y_axis_top != nil ? tall / 2 - 16 : tall)
	y_top := label(&d, model.y_axis_top, y_axis_size, tall / 2 - 16)
	y_height := max(y_bottom.height, y_top.height)
	y_space := has_y ? y_height + y_pad : 0

	left := outer + (y_right ? 0 : y_space)
	top := outer + title_space + (x_below ? 0 : x_space)
	w := max(0, side - y_space)
	h := max(0, tall)
	tile_w := max(0, (w - GAP) / 2)
	tile_h := max(0, (h - GAP) / 2)

	// Boxes a point label keeps clear of: the gaps between quadrants, quadrant labels, points,
	// and the labels placed before it.
	d.taken = make([dynamic]f64)
	append(&d.taken, left + tile_w, top, left + w - tile_w, top + h, left, top + tile_h, left + w, top + h - tile_h)

	text_top := length(config, "quadrantTextTopPadding", 5, 200)
	quadrants := strings.builder_make()
	for k in 0 ..< 4 {
		x := k == 0 || k == 3 ? left + w - tile_w : left
		y := k < 2 ? top : top + h - tile_h
		text := label(&d, model.quadrants[k], quadrant_size, tile_w - 16)
		cx := x + tile_w / 2
		cy := has_points ? y + text_top + text.height / 2 : y + tile_h / 2
		append(&d.taken, cx - text.width / 2, cy - text.height / 2, cx + text.width / 2, cy + text.height / 2)
		strings.write_string(&quadrants, `<g class="diagram-quadrant" data-id="`)
		strings.write_string(&quadrants, shared.js_number(f64(k + 1)))
		strings.write_string(&quadrants, `"><rect x="`)
		strings.write_string(&quadrants, num(x))
		strings.write_string(&quadrants, `" y="`)
		strings.write_string(&quadrants, num(y))
		strings.write_string(&quadrants, `" width="`)
		strings.write_string(&quadrants, num(tile_w))
		strings.write_string(&quadrants, `" height="`)
		strings.write_string(&quadrants, num(tile_h))
		strings.write_string(&quadrants, `"`)
		strings.write_string(&quadrants, shared.ROUNDED)
		strings.write_string(&quadrants, "/>")
		strings.write_string(
			&quadrants,
			shared.label_svg(text, cx, cy, strings.concatenate({` class="diagram-label"`, size_attr(quadrant_size, size), ` fill="var(--_fg)" stroke="none"`})),
		)
		strings.write_string(&quadrants, "</g>")
	}

	axes := strings.builder_make()
	if has_x {
		y := x_below ? top + h + x_pad + x_height / 2 : top - x_pad - x_height / 2
		strings.write_string(&axes, shared.label_svg(x_left, x_right.height > 0 ? left + w / 4 : left + x_left.width / 2, y, ""))
		strings.write_string(&axes, shared.label_svg(x_right, left + (w * 3) / 4, y, ""))
	}
	if has_y {
		x := y_right ? left + w + y_pad + y_height / 2 : left - y_pad - y_height / 2
		turned :: proc(text: shared.Label, x, y: f64, y_axis_size, x_axis_size: f64) -> string {
			if text.height <= 0 {
				return ""
			}
			return strings.concatenate(
				{
					`<g transform="translate(`,
					shared.num(x),
					",",
					shared.num(y),
					`) rotate(-90)"`,
					size_attr(y_axis_size, x_axis_size),
					">",
					shared.label_svg(text, 0, 0, ""),
					"</g>",
				},
			)
		}
		strings.write_string(&axes, turned(y_bottom, x, y_top.height > 0 ? top + (h * 3) / 4 : top + h - y_bottom.width / 2, y_axis_size, x_axis_size))
		strings.write_string(&axes, turned(y_top, x, top + h / 4, y_axis_size, x_axis_size))
	}

	radius := length(config, "pointRadius", 5, 200)
	text_pad := length(config, "pointTextPadding", 5, 200)
	fill := shared.series_color(0)
	dots := make([dynamic]Dot)
	circles := make([dynamic]string)
	for &point in model.points {
		if !(point.x >= 0 && point.x <= 1 && point.y >= 0 && point.y <= 1) {
			continue
		}
		shared_style, has_shared := model.classes[point.class_name]
		r_value: f64
		if v, ok := point.radius.?; ok {
			r_value = v
		} else if v, ok := shared_style.radius.?; ok && has_shared {
			r_value = v
		} else {
			r_value = radius
		}
		r := layout.js_min(r_value, 2000)
		pick :: proc(own: Maybe(string), other: Maybe(string)) -> Maybe(string) {
			return own != nil ? own : other
		}
		color := pick(point.color, shared_style.color)
		stroke_color := pick(point.stroke_color, shared_style.stroke_color)
		stroke_width := pick(point.stroke_width, shared_style.stroke_width)
		styles := make([dynamic]string)
		// `if (color)`: an empty text is false.
		if c, ok := color.?; ok && c != "" {
			append(&styles, strings.concatenate({"fill:", hex(c)}))
		}
		width_text, has_width := stroke_width.?
		has_width = has_width && width_text != ""
		stroke_text, has_stroke := stroke_color.?
		has_stroke = has_stroke && stroke_text != ""
		if has_width {
			if has_stroke {
				append(&styles, strings.concatenate({"stroke:", hex(stroke_text)}))
			}
			append(&styles, strings.concatenate({"stroke-width:", width_text}))
		}
		cx := left + point.x * w
		cy := top + (1 - point.y) * h
		append(
			&dots,
			Dot {
				cx = cx,
				cy = cy,
				reach = r + (has_width ? layout.js_min(shared.js_parse_float(width_text), 400) / 2 : 0),
				// Mermaid keeps point labels on one line; wrap only what is wider than the plot.
				text = label(&d, point.text, point_size, w),
			},
		)
		append(
			&circles,
			strings.concatenate(
				{
					`<circle class="diagram-point`,
					shared.class_names(point.class_name),
					`" data-id="`,
					shared.esc_text(point.text.text),
					`" cx="`,
					num(cx),
					`" cy="`,
					num(cy),
					`" r="`,
					num(r),
					`"`,
					has_width && !has_stroke ? strings.concatenate({` stroke="`, fill, `"`}) : "",
					shared.resolve_style(styles[:]).shape,
					"/>",
				},
			),
		)
	}

	// A label goes below its point, or above, right or left of it, or below its quadrant's title,
	// when that is the first place that is inside the chart and free. A second round lets it
	// cross the gaps between quadrants.
	// Large charts skip the search for a free place.
	careful := len(dots) <= CAREFUL
	if careful {
		for dot in dots {
			append(&d.taken, dot.cx - dot.reach, dot.cy - dot.reach, dot.cx + dot.reach, dot.cy + dot.reach)
		}
	}
	labels := strings.builder_make()
	for dot in dots {
		cx, cy, reach, text := dot.cx, dot.cy, dot.reach, dot.text
		half_w := text.width / 2
		half_h := text.size * 0.6 + (text.height - text.line_height) / 2
		away := reach + text_pad
		inset := layout.js_min(away, max(0, (tile_w - text.width) / 2))
		heading := 8 + 4 * (cx < left + w / 2 ? (cy < top + h / 2 ? 1 : 2) : (cy < top + h / 2 ? 0 : 3))
		below := layout.js_max(cy + away, d.taken[heading + 3] + text_pad) + half_h
		spots := [10]f64{cx, cy + away + half_h, cx, cy - away - half_h, cx + away + half_w, cy, cx - away - half_w, cy, cx, below}
		tx := cx
		ty := spots[1]
		found := false
		for k := 0; k < 20; k += 2 {
			spot := k % 10
			// A label moved below a title keeps clear of the plot's edge.
			margin := spot == 8 ? inset : 0
			x :=
				(spot < 4 || spot == 8) && text.width < w ? layout.js_min(layout.js_max(spots[spot], left + half_w + margin), left + w - half_w - margin) : spots[spot]
			y := spots[spot + 1]
			if x - half_w < left || x + half_w > left + w || y - half_h < top || y + half_h > top + h {
				continue
			}
			free := !careful || is_clear(&d, k < 10 ? 0 : 8, x - half_w, y - half_h, x + half_w, y + half_h)
			if !found || free {
				tx = x
				ty = y
				found = true
			}
			if free {
				break
			}
		}
		if careful {
			append(&d.taken, tx - half_w, ty - half_h, tx + half_w, ty + half_h)
		}
		strings.write_string(&labels, shared.label_svg(text, tx, ty, ` class="diagram-label"`))
	}

	// Mermaid puts each new point under the ones before it.
	content := strings.builder_make()
	strings.write_string(
		&content,
		shared.label_svg(
			title,
			width / 2,
			title_pad / 2 + title.height / 2,
			strings.concatenate({` class="diagram-title"`, size_attr(title_size, size), ` font-weight="var(--_tw)"`}),
		),
	)
	strings.write_string(&content, `<g class="diagram-quadrants" fill="var(--_s)" stroke="var(--_b)">`)
	strings.write_string(&content, strings.to_string(quadrants))
	strings.write_string(&content, "</g>")
	if strings.builder_len(axes) > 0 {
		strings.write_string(&content, `<g class="diagram-axis-labels" font-size="`)
		strings.write_string(&content, shared.js_number(x_axis_size))
		strings.write_string(&content, `" fill="var(--_m)">`)
		strings.write_string(&content, strings.to_string(axes))
		strings.write_string(&content, "</g>")
	}
	if len(dots) > 0 {
		strings.write_string(&content, `<g class="diagram-points" fill="`)
		strings.write_string(&content, fill)
		strings.write_string(&content, `">`)
		#reverse for circle in circles {
			strings.write_string(&content, circle)
		}
		strings.write_string(&content, `</g><g class="diagram-point-labels" font-size="`)
		strings.write_string(&content, shared.js_number(point_size))
		strings.write_string(&content, `">`)
		strings.write_string(&content, strings.to_string(labels))
		strings.write_string(&content, "</g>")
	}

	acc := shared.Accessible {
		acc_title = model.acc_title.? or_else "",
		acc_descr = model.acc_descr.? or_else "",
	}
	return {
			svg = shared.svg_document("quadrantChart", width, height, size, options, acc, strings.to_string(content)),
			width = width,
			height = height,
			links = {},
		},
		nil
}
