// Port of src/diagrams/xychart/render.ts.
package diagram_xychart

import "core:math"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

@(private = "file")
TICK :: 4
@(private = "file")
SWATCH :: 12
@(private = "file")
ROW :: 26
@(private = "file")
LEGEND_GAP :: 24
@(private = "file")
LIMIT :: 1e300

@(private = "file")
Mark :: struct {
	at:    f64,
	label: shared.Label,
}

@(private = "file")
record :: proc(value: shared.Yaml_Value) -> shared.Config {
	o, ok := shared.yaml_record(value)
	return ok ? o : nil
}

@(private = "file")
get :: proc(config: shared.Config, key: string) -> shared.Yaml_Value {
	value, _ := shared.yaml_get(config, key)
	return value
}

@(private = "file")
on :: proc(config: shared.Config, key: string, fallback := true) -> bool {
	value, ok := get(config, key).(bool)
	return ok ? value : fallback
}

@(private = "file")
dimension :: proc(value: shared.Yaml_Value, fallback: f64) -> f64 {
	v, ok := value.(f64)
	return ok && v > 0 ? shared.js_round(min(max(v, 100), 4000)) : fallback
}

@(private = "file")
finite :: proc(value: Maybe(f64)) -> Maybe(f64) {
	v, ok := value.?
	return ok && v - v == 0 ? min(max(v, -LIMIT), LIMIT) : nil
}

@(private = "file")
widest :: proc(marks: []Mark) -> f64 {
	width: f64 = 0
	for mark in marks {
		width = layout.js_max(width, mark.label.width)
	}
	return width
}

// Writes a label with its left edge, center or right edge at x. A plain one-line label keeps
// its place when the text is wider or narrower than measured.
@(private = "file")
aligned :: proc(label: shared.Label, x: f64, y: f64, anchor: string) -> string {
	if len(label.lines) == 1 {
		line := label.lines[0]
		if len(line) == 1 && line[0].icon == nil && line[0].style == {} {
			return strings.concatenate(
				{`<text x="`, shared.num(x), `" y="`, shared.num(y + label.size * 0.35), `" text-anchor="`, anchor, `">`, shared.esc(line[0].text), "</text>"},
			)
		}
	}
	return shared.label_svg(label, x + (anchor == "start" ? label.width / 2 : anchor == "end" ? -label.width / 2 : 0), y, "")
}

// `String(value)` of `String(finite(value) ?? '')`.
@(private = "file")
value_text :: proc(value: Maybe(f64)) -> string {
	v, ok := value.?
	return ok ? shared.js_number(v) : ""
}

// The state of `renderXyChart` that its closures share.
@(private = "file")
Drawing :: struct {
	measurer:        shared.Text_Measurer,
	small:           f64,
	exact:           bool,
	lo:              f64,
	hi:              f64,
	x:               ^Axis,
	horizontal:      bool,
	categories:      []shared.Label,
	category_height: f64,
	category_width:  f64,
	slot:            f64,
	inset:           f64,
	x0:              Maybe(f64),
	x1:              Maybe(f64),
	ranged:          bool,
}

@(private = "file")
text :: proc(d: ^Drawing, raw: string, font_size: f64, max: f64) -> shared.Label {
	return shared.layout_label(raw, false, d.measurer, font_size, max)
}

@(private = "file")
value_marks :: proc(d: ^Drawing, length: f64, spacing: f64) -> []Mark {
	step := tick_step(abs(d.hi - d.lo), layout.js_max(2, layout.js_min(10, math.floor(length / spacing))))
	if !d.exact {
		d.lo = tick_value(step, math.floor(tick_index(step, d.lo) + 1e-9))
		d.hi = tick_value(step, math.ceil(tick_index(step, d.hi) - 1e-9))
	}
	ticks := ticks_between(layout.js_min(d.lo, d.hi), layout.js_max(d.lo, d.hi), step)
	out := make([]Mark, len(ticks))
	for value, i in ticks {
		out[i] = {at = (value - d.lo) / (d.hi - d.lo), label = text(d, shared.js_number(value), d.small, 4000)}
	}
	return out
}

// The labelled places of the category axis. Labels that would run into each other are thinned out.
@(private = "file")
category_marks :: proc(d: ^Drawing, length: f64) -> []Mark {
	marks := make([dynamic]Mark)
	x := d.x
	if x.type == .Band {
		need := len(d.categories) == 0 ? 8 : d.horizontal ? d.category_height : d.category_width + 12
		every := int(layout.js_max(1, math.ceil(need / (length * d.slot))))
		for i := 0; i < len(x.categories); i += every {
			label := i < len(d.categories) ? d.categories[i] : text(d, "", d.small, 0)
			append(&marks, Mark{at = (f64(i) + 0.5) * d.slot, label = label})
		}
	} else if d.ranged {
		x0, x1 := d.x0.?, d.x1.?
		step := tick_step(abs(x1 - x0), layout.js_max(2, layout.js_min(10, math.floor(length / (d.horizontal ? 32 : 80)))))
		for value in ticks_between(layout.js_min(x0, x1), layout.js_max(x0, x1), step) {
			append(&marks, Mark{at = d.inset + ((value - x0) / (x1 - x0)) * (1 - 2 * d.inset), label = text(d, shared.js_number(value), d.small, 4000)})
		}
	} else if x0, ok := d.x0.?; ok {
		append(&marks, Mark{at = 0.5, label = text(d, shared.js_number(x0), d.small, 4000)})
	}
	return marks[:]
}

render_xy_chart :: proc(model: ^Xy_Chart_Db, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	num :: shared.num
	if len(model.plots) == 0 {
		return {}, shared.new_error("No Plot to render, please provide a plot with some data", .Semantic, {type = "xychart"})
	}
	chart := record(get(config, "xyChart"))
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.875)
	tiny := shared.js_round(size * 0.75)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	natural := dimension(get(chart, "width"), 700)
	width := common.cap_width(options, natural, 240)
	// A narrower chart is not as much shorter, so that the plot keeps room for its marks.
	height := shared.js_round(dimension(get(chart, "height"), 500) * layout.js_max(0.6, width / natural))
	orientation_value: shared.Yaml_Value = get(chart, "chartOrientation")
	if o, ok := model.orientation.?; ok {
		orientation_value = o
	}
	orientation, _ := orientation_value.(string)
	horizontal := orientation == "horizontal"
	// The value of a bar is always written past its end, which is what showDataLabelOutsideBar asks
	// for in Mermaid. Inside, whether it fits changes from bar to bar and with the width of the chart.
	show_values := on(chart, "showDataLabel", false)
	x := &model.x_axis
	plots := model.plots[:]
	d := Drawing {
		measurer   = measurer,
		small      = small,
		x          = x,
		horizontal = horizontal,
	}
	line_height := text(&d, "0", small, 4000).height
	tiny_height := text(&d, "0", tiny, 4000).height

	title := shared.layout_label(on(chart, "showTitle") ? model.title.? or_else "" : "", false, measurer, size, width - 2 * pad, {.Bold})
	title_space := title.height > 0 ? title.height + 12 : 0

	Legend_Item :: struct {
		index: int,
		label: shared.Label,
	}
	legend := make([dynamic]Legend_Item)
	legend_width: f64 = 0
	if on(chart, "showLegend") {
		for plot, index in plots {
			if plot.title == "" {
				continue
			}
			label := text(&d, plot.title, small, width * 0.3)
			append(&legend, Legend_Item{index, label})
			legend_width = layout.js_max(legend_width, label.width + SWATCH + 8)
		}
	}
	legend_space := len(legend) > 0 ? legend_width + LEGEND_GAP : 0

	// The value range: as written, or taken from the data, where bars stand on zero and the
	// range grows to whole steps.
	bars := 0
	for plot in plots {
		if plot.type == .Bar {
			bars += 1
		}
	}
	d.lo = finite(model.y_axis.min).? or_else math.INF_F64
	d.hi = finite(model.y_axis.max).? or_else math.NEG_INF_F64
	d.exact = model.has_set_y_axis && d.lo - d.lo == 0 && d.hi - d.hi == 0 && d.lo != d.hi
	if !d.exact {
		d.lo = math.INF_F64
		d.hi = math.NEG_INF_F64
		for plot in plots {
			for datum in plot.data {
				value, ok := finite(datum.value).?
				if !ok {
					continue
				}
				if value < d.lo {
					d.lo = value
				}
				if value > d.hi {
					d.hi = value
				}
			}
		}
		if d.lo > d.hi {
			d.lo = 0
			d.hi = 0
		}
		if bars > 0 {
			d.lo = min(d.lo, 0)
			d.hi = max(d.hi, 0)
		}
		if d.lo == d.hi {
			if d.lo == 0 {
				d.hi = 1
			} else {
				d.lo -= abs(d.lo) / 2
				d.hi += abs(d.hi) / 2
			}
		}
	}

	// Places along the category axis are fractions of its length. Categories and bars sit in the
	// middle of equal slots; the points of a line on a numeric axis run from end to end.
	count := 1
	if x.type == .Band {
		count = max(len(x.categories), 1)
	} else {
		for plot in plots {
			count = max(count, len(plot.data) + len(plot.rest))
		}
	}
	slot := 1 / f64(count)
	inset := x.type == .Band || bars > 0 ? slot / 2 : 0
	d.slot = slot
	d.inset = inset
	if x.type == .Linear {
		d.x0 = finite(x.min)
		d.x1 = finite(x.max)
	}
	if x0, ok := d.x0.?; ok {
		if x1, ok1 := d.x1.?; ok1 {
			d.ranged = x0 != x1
		}
	}
	ranged := d.ranged
	place :: proc(x: ^Axis, slot, inset: f64, ranged: bool, i: int, n: int) -> f64 {
		if x.type == .Band {
			return (f64(i) + 0.5) * slot
		}
		return inset + (n > 1 ? f64(i) / f64(n - 1) : ranged ? 0 : 0.5) * (1 - 2 * inset)
	}

	category_conf := record(get(chart, "xAxis"))
	value_conf := record(get(chart, "yAxis"))
	left_conf := horizontal ? category_conf : value_conf
	bottom_conf := horizontal ? value_conf : category_conf
	left_title := text(&d, on(left_conf, "showTitle") ? (horizontal ? x.title : model.y_axis.title) : "", small, height * 0.8)
	bottom_title := text(&d, on(bottom_conf, "showTitle") ? (horizontal ? model.y_axis.title : x.title) : "", small, width * 0.8)
	left_tick: f64 = on(left_conf, "showTick") ? TICK : 0
	bottom_tick: f64 = on(bottom_conf, "showTick") ? TICK : 0
	left_labels := on(left_conf, "showLabel")
	bottom_labels := on(bottom_conf, "showLabel")

	wrap_at := horizontal ? width * 0.3 : layout.js_max(48, (width - 2 * pad - 64 - legend_space) * slot - 8)
	if x.type == .Band && on(category_conf, "showLabel") {
		categories := make([]shared.Label, len(x.categories))
		for category, i in x.categories {
			categories[i] = text(&d, category, small, wrap_at)
		}
		d.categories = categories
	}
	for label in d.categories {
		d.category_width = layout.js_max(d.category_width, label.width)
		d.category_height = layout.js_max(d.category_height, label.height)
	}

	// Room past the end of the value axis for what is written beside a point or a bar.
	point_label_width: f64 = 0
	value_width: f64 = 0
	for plot in plots {
		if labels, ok := plot.point_labels.?; ok {
			for label in labels {
				point_label_width = layout.js_max(point_label_width, shared.measure(measurer, label, tiny, {}))
			}
		}
		if show_values && horizontal && plot.type == .Bar {
			for datum in plot.data {
				value_width = layout.js_max(value_width, shared.measure(measurer, value_text(finite(datum.value)), tiny, {}))
			}
		}
	}

	bottom_label_height: f64 = !bottom_labels ? 0 : horizontal || x.type != .Band ? line_height : d.category_height
	bottom_space := bottom_tick + (bottom_label_height > 0 ? bottom_label_height + 4 : 0) + (bottom_title.height > 0 ? bottom_title.height + 4 : 0)
	headroom: f64 = horizontal ? 0 : point_label_width > 0 || show_values ? tiny_height + 4 : left_labels ? line_height / 2 : 0
	top := pad + title_space + headroom
	plot_height := layout.js_max(1, height - pad - bottom_space - top)
	bottom := top + plot_height

	left_marks := horizontal ? category_marks(&d, plot_height) : value_marks(&d, plot_height, 56)
	left_label_width := left_labels ? widest(left_marks) : 0
	left := pad + (left_title.height > 0 ? left_title.height + 6 : 0) + (left_label_width > 0 ? left_label_width + 6 : 0) + left_tick
	beside := layout.js_max(point_label_width > 0 ? point_label_width + 12 : 0, value_width > 0 ? value_width + 8 : 0)
	reach := horizontal ? layout.js_min(width * 0.25, beside) : 0
	plot_width := layout.js_max(1, width - pad - left - legend_space - reach)
	bottom_marks := horizontal ? value_marks(&d, plot_width, 80) : category_marks(&d, plot_width)
	if bottom_labels && legend_space + reach == 0 {
		over: f64 = 0
		for mark in bottom_marks {
			over = layout.js_max(over, mark.at * plot_width + mark.label.width / 2 - plot_width)
		}
		plot_width = layout.js_max(1, plot_width - over)
	}
	right := left + plot_width
	lo, hi := d.lo, d.hi

	Frame :: struct {
		horizontal:  bool,
		left, top:   f64,
		bottom:      f64,
		plot_width:  f64,
		plot_height: f64,
	}
	f := Frame{horizontal, left, top, bottom, plot_width, plot_height}
	px :: proc(f: Frame, c: f64, v: f64) -> f64 {
		return f.horizontal ? f.left + v * f.plot_width : f.left + c * f.plot_width
	}
	py :: proc(f: Frame, c: f64, v: f64) -> f64 {
		return f.horizontal ? f.top + c * f.plot_height : f.bottom - v * f.plot_height
	}
	scale :: proc(value, lo, hi: f64) -> f64 {
		return (value - lo) / (hi - lo)
	}
	clamp :: proc(v: f64) -> f64 {
		return layout.js_min(layout.js_max(v, 0), 1)
	}

	// A line across the plot at a place on the value axis.
	rule :: proc(f: Frame, right: f64, v: f64) -> string {
		if f.horizontal {
			return strings.concatenate({"M", shared.num(px(f, 0, v)), ",", shared.num(f.top), "V", shared.num(f.bottom)})
		}
		return strings.concatenate({"M", shared.num(f.left), ",", shared.num(py(f, 0, v)), "H", shared.num(right)})
	}

	grid := strings.builder_make()
	for mark in (horizontal ? bottom_marks : left_marks) {
		strings.write_string(&grid, rule(f, right, mark.at))
	}

	axis := strings.builder_make()
	labels := strings.builder_make()
	if on(left_conf, "showAxisLine") {
		strings.write_string(&axis, strings.concatenate({"M", num(left), ",", num(top), "V", num(bottom)}))
	}
	if on(bottom_conf, "showAxisLine") {
		strings.write_string(&axis, strings.concatenate({"M", num(left), ",", num(bottom), "H", num(right)}))
	}
	for mark in left_marks {
		y := horizontal ? top + mark.at * plot_height : bottom - mark.at * plot_height
		if left_tick != 0 {
			strings.write_string(&axis, strings.concatenate({"M", num(left), ",", num(y), "h", shared.js_number(-left_tick)}))
		}
		if left_labels {
			strings.write_string(&labels, aligned(mark.label, left - left_tick - 6, y, "end"))
		}
	}
	for mark in bottom_marks {
		at := left + mark.at * plot_width
		if bottom_tick != 0 {
			strings.write_string(&axis, strings.concatenate({"M", num(at), ",", num(bottom), "v", shared.js_number(bottom_tick)}))
		}
		if bottom_labels {
			strings.write_string(&labels, aligned(mark.label, at, bottom + bottom_tick + 4 + mark.label.height / 2, "middle"))
		}
	}

	span := (horizontal ? plot_height : plot_width) * slot
	group := span * 0.7
	thickness := group / f64(max(bars, 1))
	gap := bars > 1 ? layout.js_min(2, thickness * 0.2) : 0
	base := clamp(scale(0, lo, hi))
	// Bars that go both ways get a line to stand on.
	if bars > 0 && base > 0 && base < 1 {
		strings.write_string(&axis, rule(f, right, base))
	}
	// Lines are drawn over the bars wherever they were declared, as a bar would hide part of one
	// under it. A series keeps the color of its place in the source.
	series := strings.builder_make()
	lines := strings.builder_make()
	outside := strings.builder_make()
	point_labels := strings.builder_make()
	bar := 0
	for plot, index in plots {
		color := shared.series_color(index)
		id := plot.title != "" ? strings.concatenate({` data-id="`, shared.esc_text(plot.title), `"`}) : ""
		// A series declared before the categories can hold more values than there are categories.
		// `records` counts the categories with no value too (`rest`), as the upstream's data does.
		records := len(plot.data) + len(plot.rest)
		n := x.type == .Band ? min(records, count) : records
		valued := min(n, len(plot.data))
		if plot.type == .Bar {
			offset := (f64(bar) - f64(bars - 1) / 2) * thickness - (thickness - gap) / 2
			bar += 1
			rects := strings.builder_make()
			for i in 0 ..< valued {
				value, ok := finite(plot.data[i].value).?
				if !ok {
					continue
				}
				c := place(x, slot, inset, ranged, i, n)
				v := clamp(scale(value, lo, hi))
				from := layout.js_min(base, v)
				to := layout.js_max(base, v)
				bx := horizontal ? px(f, c, from) : px(f, c, 0) + offset
				by := horizontal ? py(f, c, 0) + offset : py(f, c, to)
				bw := horizontal ? (to - from) * plot_width : thickness - gap
				bh := horizontal ? thickness - gap : (to - from) * plot_height
				strings.write_string(&rects, strings.concatenate({`<rect x="`, num(bx), `" y="`, num(by), `" width="`, num(bw), `" height="`, num(bh), `"/>`}))
				if !show_values {
					continue
				}
				label := shared.js_number(value)
				w := shared.measure(measurer, label, tiny, {})
				// Towards the end of the bar: 1 when it runs up or right from the baseline, -1 the other way.
				out: f64 = v >= base ? 1 : -1
				tx := bx + bw / 2
				ty := by + bh / 2
				anchor := "middle"
				if horizontal {
					if bh < tiny {
						continue
					}
					tx = (out > 0 ? bx + bw : bx) + out * 6
					anchor = out > 0 ? "start" : "end"
				} else {
					if w + 2 > span / f64(bars) {
						continue
					}
					ty = (out > 0 ? by : by + bh) - out * (tiny_height / 2 + 2)
				}
				strings.write_string(
					&outside,
					strings.concatenate({`<text x="`, num(tx), `" y="`, num(ty + tiny * 0.35), `" text-anchor="`, anchor, `">`, label, "</text>"}),
				)
			}
			strings.write_string(&series, strings.concatenate({`<g class="diagram-series diagram-bars"`, id, ` fill="`, color, `">`, strings.to_string(rects), "</g>"}))
			continue
		}

		// A line is cut where it leaves the value range, so it stays inside the plot.
		path := strings.builder_make()
		dots := strings.builder_make()
		pen := false
		pc: f64 = 0
		pv := math.nan_f64()
		for i in 0 ..< valued {
			value, ok := finite(plot.data[i].value).?
			if !ok {
				pv = math.nan_f64()
				continue
			}
			c := place(x, slot, inset, ranged, i, n)
			v := scale(value, lo, hi)
			visible := v >= 0 && v <= 1
			if pv != pv {
				if visible {
					strings.write_string(&path, strings.concatenate({"M", num(px(f, c, v)), ",", num(py(f, c, v))}))
				}
				pen = visible
			} else {
				dv := v - pv
				t0: f64 = 0
				t1: f64 = 1
				if dv != 0 {
					a := -pv / dv
					b := (1 - pv) / dv
					t0 = layout.js_max(t0, layout.js_min(a, b))
					t1 = layout.js_min(t1, layout.js_max(a, b))
				} else if !visible {
					t0 = 2
				}
				if t0 <= t1 {
					c0 := pc + (c - pc) * t0
					v0 := pv + dv * t0
					c1 := pc + (c - pc) * t1
					v1 := pv + dv * t1
					if !pen || t0 > 0 {
						strings.write_string(&path, strings.concatenate({"M", num(px(f, c0, v0)), ",", num(py(f, c0, v0))}))
					}
					strings.write_string(&path, strings.concatenate({"L", num(px(f, c1, v1)), ",", num(py(f, c1, v1))}))
				}
				pen = visible
			}
			pc = c
			pv = v
			if !visible {
				continue
			}
			cx := px(f, c, v)
			cy := py(f, c, v)
			if span >= 12 {
				strings.write_string(&dots, strings.concatenate({`<circle cx="`, num(cx), `" cy="`, num(cy), `" r="3"/>`}))
			}
			raw := ""
			if list, has := plot.point_labels.?; has && i < len(list) {
				raw = list[i]
			}
			label := text(&d, raw, tiny, 4000)
			if label.height > 0 {
				half := label.width / 2
				if horizontal {
					strings.write_string(&point_labels, aligned(label, cx + 10, cy, "start"))
				} else {
					strings.write_string(
						&point_labels,
						aligned(label, layout.js_max(layout.js_min(cx, right - half), left + half), cy - 6 - label.height / 2, "middle"),
					)
				}
			}
		}
		strings.write_string(&lines, strings.concatenate({`<g class="diagram-series diagram-line"`, id, ` fill="`, color, `">`}))
		if strings.builder_len(path) > 0 {
			strings.write_string(
				&lines,
				strings.concatenate(
					{`<path d="`, strings.to_string(path), `" fill="none" stroke="`, color, `" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>`},
				),
			)
		}
		strings.write_string(&lines, strings.to_string(dots))
		strings.write_string(&lines, "</g>")
	}

	titles := strings.builder_make()
	if left_title.height > 0 {
		strings.write_string(
			&titles,
			strings.concatenate(
				{
					`<g transform="translate(`,
					num(pad + left_title.height / 2),
					",",
					num(top + plot_height / 2),
					`) rotate(-90)">`,
					shared.label_svg(left_title, 0, 0, ""),
					"</g>",
				},
			),
		)
	}
	strings.write_string(&titles, shared.label_svg(bottom_title, left + plot_width / 2, height - pad - bottom_title.height / 2, ""))

	legend_out := strings.builder_make()
	legend_height: f64 = 0
	for item in legend {
		legend_height += layout.js_max(ROW, item.label.height + 6)
	}
	ly := top + layout.js_max(0, (plot_height - legend_height) / 2)
	lx := right + reach + LEGEND_GAP
	for item in legend {
		index, label := item.index, item.label
		row := layout.js_max(ROW, label.height + 6)
		if ly + row > height {
			break
		}
		y := ly + row / 2
		color := shared.series_color(index)
		strings.write_string(&legend_out, strings.concatenate({`<g class="diagram-legend-item" data-id="`, shared.esc_text(plots[index].title), `">`}))
		if plots[index].type == .Bar {
			strings.write_string(
				&legend_out,
				strings.concatenate(
					{`<rect x="`, num(lx), `" y="`, num(y - SWATCH / 2), `" width="`, shared.js_number(SWATCH), `" height="`, shared.js_number(SWATCH), `" rx="2" fill="`, color, `"/>`},
				),
			)
		} else {
			strings.write_string(
				&legend_out,
				strings.concatenate({`<path d="M`, num(lx), ",", num(y), "h", shared.js_number(SWATCH), `" stroke="`, color, `" stroke-width="2" stroke-linecap="round"/>`}),
			)
		}
		strings.write_string(&legend_out, shared.label_svg(label, lx + SWATCH + 8 + label.width / 2, y, ""))
		strings.write_string(&legend_out, "</g>")
		ly += row
	}

	content := strings.builder_make()
	strings.write_string(&content, shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`))
	if strings.builder_len(grid) > 0 {
		strings.write_string(&content, strings.concatenate({`<path class="diagram-grid" d="`, strings.to_string(grid), `" stroke="var(--_a)"/>`}))
	}
	strings.write_string(&content, strings.concatenate({`<g class="diagram-plot">`, strings.to_string(series), strings.to_string(lines), "</g>"}))
	if strings.builder_len(axis) > 0 {
		strings.write_string(&content, strings.concatenate({`<path class="diagram-axis" d="`, strings.to_string(axis), `" fill="none" stroke="var(--_b)"/>`}))
	}
	small_text := shared.js_number(small)
	tiny_text := shared.js_number(tiny)
	if strings.builder_len(labels) > 0 {
		strings.write_string(&content, strings.concatenate({`<g class="diagram-axis-labels" font-size="`, small_text, `" fill="var(--_m)">`, strings.to_string(labels), "</g>"}))
	}
	if strings.builder_len(titles) > 0 {
		strings.write_string(&content, strings.concatenate({`<g class="diagram-axis-titles" font-size="`, small_text, `">`, strings.to_string(titles), "</g>"}))
	}
	if strings.builder_len(outside) > 0 {
		strings.write_string(&content, strings.concatenate({`<g class="diagram-data-labels" font-size="`, tiny_text, `">`, strings.to_string(outside), "</g>"}))
	}
	if strings.builder_len(point_labels) > 0 {
		strings.write_string(&content, strings.concatenate({`<g class="diagram-point-labels" font-size="`, tiny_text, `">`, strings.to_string(point_labels), "</g>"}))
	}
	if strings.builder_len(legend_out) > 0 {
		strings.write_string(&content, strings.concatenate({`<g class="diagram-legend" font-size="`, small_text, `">`, strings.to_string(legend_out), "</g>"}))
	}

	acc := shared.Accessible {
		acc_title = model.acc_title.? or_else "",
		acc_descr = model.acc_descr.? or_else "",
	}
	return {
			svg = shared.svg_document("xychart", width, height, size, options, acc, strings.to_string(content)),
			width = width,
			height = height,
			links = {},
		},
		nil
}
