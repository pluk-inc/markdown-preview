// Port of src/diagrams/wardley/render.ts.
package diagram_wardley

import "core:math"
import "core:slice"
import "core:strings"
import shared "../../shared"
import layout "../../layout"
import common "../common"

@(private = "file")
DEFAULT_STAGES := [?]string{"Genesis", "Custom Built", "Product", "Commodity"}
// Mermaid's canvas has this much room around the plot on every side.
@(private = "file")
CANVAS_MARGIN :: 48
@(private = "file")
R :: 6
@(private = "file")
SQUARE :: 10
@(private = "file")
LABEL_OFFSET :: 8
@(private = "file")
PIPELINE_PAD :: 15
@(private = "file")
FORCE_WIDTH :: 60
@(private = "file")
FORCE_HEIGHT :: 30
@(private = "file")
FORCE_HEAD :: 20
@(private = "file")
ACCENT :: "var(--_c)"
@(private = "file")
LINE :: "var(--_l)"

// `Math.cos(Math.PI / 6)` and `Math.sin(Math.PI / 6)` as JavaScript computes them, and
// `Math.SQRT2`: Odin evaluates constant expressions exactly, and its `cos` and `sin` can differ
// in the last bit.
@(private = "file")
COS_30: f64 = 0.8660254037844387
@(private = "file")
SIN_30: f64 = 0.49999999999999994
@(private = "file")
SQRT2: f64 = 1.4142135623730951

@(private = "file")
Placed :: struct {
	x:     f64,
	y:     f64,
	node:  ^Wardley_Node,
	// The upstream's `taken` map, by place: the quadrants that links run through.
	taken: int,
}

@(private = "file")
setting :: proc(config: shared.Config, key: string, fallback: f64, min: f64, max: f64) -> f64 {
	section, _ := shared.yaml_get(config, "wardley-beta")
	record, _ := shared.yaml_record(section)
	value, _ := shared.yaml_get(record, key)
	n, ok := value.(f64)
	return ok && n >= min && n <= max ? n : fallback
}

@(private = "file")
clamp :: proc "contextless" (value: f64, min: f64, max: f64) -> f64 {
	return value < min ? min : value > max ? max : value
}

// Writes a label with its lines starting at x and its first baseline at y.
@(private = "file")
start_label :: proc(label: shared.Label, x: f64, y: f64, attrs: string) -> string {
	shared_style := shared.shared_style(label)
	body := strings.builder_make()
	baseline := y
	for line in label.lines {
		first := true
		for span in line {
			if span.icon != nil {
				continue
			}
			style := shared.span_style(span.style - shared_style)
			strings.write_string(&body, "<tspan")
			if first {
				strings.write_string(&body, ` x="`)
				strings.write_string(&body, shared.num(x))
				strings.write_string(&body, `" y="`)
				strings.write_string(&body, shared.num(baseline))
				strings.write_byte(&body, '"')
			}
			strings.write_string(&body, style)
			strings.write_byte(&body, '>')
			strings.write_string(&body, shared.esc(span.text))
			strings.write_string(&body, "</tspan>")
			first = false
		}
		baseline += label.line_height
	}
	if strings.builder_len(body) == 0 {
		return ""
	}
	return strings.concatenate({"<text", shared.text_style(attrs, shared_style), ` xml:space="preserve">`, strings.to_string(body), "</text>"})
}

@(private = "file")
dimension :: proc(config: shared.Config, given: Maybe(f64), key: string, fallback: f64) -> f64 {
	value: f64
	if g, ok := given.?; ok && layout.is_finite(g) {
		value = g
	} else {
		value = setting(config, key, fallback, 1, 1e6)
	}
	return clamp(value, 200, 10000) - 2 * CANVAS_MARGIN
}

@(private = "file")
Draw_Data :: struct {
	model:   ^Wardley_Model,
	config:  shared.Config,
	options: shared.Render_Options,
	natural: f64,
}

render_wardley :: proc(model: ^Wardley_Model, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	width: Maybe(f64)
	if size, ok := model.size.?; ok {
		width = size.width
	}
	natural := dimension(config, width, "width", 900)
	data := Draw_Data{model, config, options, natural}
	return common.fit_width(options, natural, 160, proc(data: rawptr, plot_w: f64, tight: bool) -> (shared.Rendered, ^shared.Error) {
			d := (^Draw_Data)(data)
			return draw(d.model, d.config, d.options, plot_w, d.natural, tight), nil
		}, &data)
}

// The closures of `draw`, as procedures of its state.
@(private = "file")
Drawing :: struct {
	options:  shared.Render_Options,
	measurer: shared.Text_Measurer,
	tight:    bool,
	plot_w:   f64,
	plot_h:   f64,
	min_x:    f64,
	min_y:    f64,
	max_x:    f64,
	max_y:    f64,
}

@(private = "file")
grow :: proc(d: ^Drawing, x0, y0, x1, y1: f64) {
	if x0 < d.min_x {
		d.min_x = x0
	}
	if y0 < d.min_y {
		d.min_y = y0
	}
	if x1 > d.max_x {
		d.max_x = x1
	}
	if y1 > d.max_y {
		d.max_y = y1
	}
}

@(private = "file")
centered :: proc(d: ^Drawing, label: shared.Label, cx, cy: f64, attrs: string) -> string {
	grow(d, cx - label.width / 2, cy - label.height / 2, cx + label.width / 2, cy + label.height / 2)
	return shared.label_svg(label, cx, cy, attrs, d.options.icons)
}

@(private = "file")
starting :: proc(d: ^Drawing, label: shared.Label, x, y: f64, attrs: string) -> string {
	grow(d, x, y - label.size, x + label.width, y - label.size + label.height + 4)
	return start_label(label, x, y, attrs)
}

// `text(raw, fontSize, maxWidth = …, style = 0)`: a `max_width` of nil is the default.
@(private = "file")
text :: proc(d: ^Drawing, raw: string, font_size: f64, max_width: Maybe(f64) = nil, style := shared.Style{}) -> shared.Label {
	width, ok := max_width.?
	if !ok {
		width = d.tight ? layout.js_max(64, layout.js_min(120, d.plot_w / 2)) : 4000
	}
	return shared.layout_label(raw, false, d.measurer, font_size, width, style)
}

@(private = "file")
project_x :: proc(d: ^Drawing, value: f64) -> f64 {
	return (value / 100) * d.plot_w
}

@(private = "file")
project_y :: proc(d: ^Drawing, value: f64) -> f64 {
	return d.plot_h - (value / 100) * d.plot_h
}

// The upstream's `anchorLabels` map, by node.
@(private = "file")
Anchor_Labels :: map[^Wardley_Node]shared.Label

// How far from a node's center a line to it stops.
@(private = "file")
reach :: proc(d: ^Drawing, anchor_labels: ^Anchor_Labels, at: ^Placed, ux, uy: f64, small: f64) -> f64 {
	node := at.node
	if (node.class_name.? or_else "") == "anchor" {
		label, ok := anchor_labels[node]
		if !ok {
			label = text(d, node.label, small, d.tight ? layout.js_max(64, d.plot_w / 2) : 4000, {.Bold})
			anchor_labels[node] = label
		}
		return 1 / layout.js_hypot(ux / (label.width / 2 + 5), uy / (small * 0.8))
	}
	if node.is_pipeline_parent.? or_else false {
		square: f64 = SQUARE
		return square / SQRT2
	}
	return node.source_strategy != nil ? 2 * R : R
}

// Quadrants around a node that a link runs through: 1 up and right, 2 down and right, 4 up and left, 8 down and left.
@(private = "file")
occupy :: proc(at: ^Placed, ux, uy: f64) {
	if abs(ux) < 0.25 || abs(uy) < 0.25 {
		return
	}
	at.taken |= ux > 0 ? (uy < 0 ? 1 : 2) : uy < 0 ? 4 : 8
}

@(private = "file")
draw :: proc(model: ^Wardley_Model, config: shared.Config, options: shared.Render_Options, plot_w: f64, natural_w: f64, tight: bool) -> shared.Rendered {
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.8125)
	tiny := shared.js_round(size * 0.6875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	small_text := shared.js_number(small)
	tiny_text := shared.js_number(tiny)
	tiny1_text := shared.js_number(tiny + 1)

	// A narrower map is not as much shorter, so that components keep some room between them.
	height: Maybe(f64)
	if s, ok := model.size.?; ok {
		height = s.height
	}
	plot_h := dimension(config, height, "height", 600) * layout.js_max(0.75, plot_w / natural_w)
	show_grid := false
	{
		section, _ := shared.yaml_get(config, "wardley-beta")
		record, _ := shared.yaml_record(section)
		value, _ := shared.yaml_get(record, "showGrid")
		b, ok := value.(bool)
		show_grid = ok && b
	}

	d := &Drawing{options = options, measurer = measurer, tight = tight, plot_w = plot_w, plot_h = plot_h, max_x = plot_w, max_y = plot_h}

	stages: []string = DEFAULT_STAGES[:]
	if s, ok := model.axes.stages.?; ok && len(s) > 0 {
		stages = s
	}
	boundaries, has_boundaries := model.axes.stage_boundaries.?
	custom := has_boundaries && len(boundaries) == len(stages)
	frame := strings.builder_make()
	stage_labels := strings.builder_make()
	stage_bottom := plot_h
	previous: f64 = 0
	for stage, index in stages {
		start := custom ? previous : f64(index) / f64(len(stages))
		end := custom ? clamp(boundaries[index], 0, 1) : f64(index + 1) / f64(len(stages))
		previous = end
		if index > 0 {
			strings.write_string(&frame, `<path class="diagram-wardley-stage" d="M`)
			strings.write_string(&frame, shared.num(start * plot_w))
			strings.write_string(&frame, ",0V")
			strings.write_string(&frame, shared.num(plot_h))
			strings.write_string(&frame, `" stroke="var(--_b)" stroke-dasharray="4 4"/>`)
		}
		label := text(d, stage, small, layout.js_max(48, abs(end - start) * plot_w - 12))
		strings.write_string(
			&stage_labels,
			centered(
				d,
				label,
				((start + end) / 2) * plot_w,
				plot_h + 8 + label.height / 2,
				strings.concatenate({` class="diagram-wardley-stage-label" font-size="`, small_text, `" fill="var(--_m)"`}),
			),
		)
		stage_bottom = layout.js_max(stage_bottom, plot_h + 8 + label.height)
	}
	if show_grid {
		for i in 1 ..< 4 {
			fi := f64(i)
			strings.write_string(&frame, `<path class="diagram-wardley-grid" d="M`)
			strings.write_string(&frame, shared.num((plot_w * fi) / 4))
			strings.write_string(&frame, ",0V")
			strings.write_string(&frame, shared.num(plot_h))
			strings.write_string(&frame, "M0,")
			strings.write_string(&frame, shared.num((plot_h * fi) / 4))
			strings.write_string(&frame, "H")
			strings.write_string(&frame, shared.num(plot_w))
			strings.write_string(&frame, `" stroke="var(--_b)" stroke-dasharray="2 6"/>`)
		}
	}
	strings.write_string(&frame, `<path class="diagram-wardley-axis" d="M0,0V`)
	strings.write_string(&frame, shared.num(plot_h))
	strings.write_string(&frame, "H")
	strings.write_string(&frame, shared.num(plot_w))
	strings.write_string(&frame, `" stroke="`)
	strings.write_string(&frame, LINE)
	strings.write_string(&frame, `"/>`)
	x_title := text(d, model.axes.x_label.? or_else "Evolution", small)
	y_title := text(d, model.axes.y_label.? or_else "Visibility", small)
	axis_attrs := strings.concatenate({` class="diagram-wardley-axis-label" font-size="`, small_text, `" font-weight="var(--_hw)"`})
	axis_labels := strings.concatenate(
		{
			centered(d, x_title, plot_w / 2, stage_bottom + 6 + x_title.height / 2, axis_attrs),
			shared.label_svg(y_title, -16, plot_h / 2, strings.concatenate({axis_attrs, ` transform="rotate(-90 -16 `, shared.num(plot_h / 2), `)"`})),
		},
	)
	grow(d, -16 - y_title.height / 2, 0, 0, 0)
	legend_top := stage_bottom + 6 + x_title.height + 10

	positions := make(map[string]^Placed)
	order := make([dynamic]^Placed)
	for node in model.nodes {
		placed := new(Placed)
		placed^ = {x = project_x(d, node.x.?), y = project_y(d, node.y.?), node = node}
		positions[node.id] = placed
		append(&order, placed)
	}

	// Pipelines: a box around the components, with the parent as a square on its top edge.
	pipelines := strings.builder_make()
	members := make(map[string]map[string]bool)
	for pipeline in model.pipelines {
		set := make(map[string]bool)
		for id in pipeline.component_ids {
			set[id] = true
		}
		members[pipeline.node_id] = set
		parts := make([dynamic]^Placed)
		for id in pipeline.component_ids {
			if part, ok := positions[id]; ok {
				append(&parts, part)
			}
		}
		if len(parts) == 0 {
			continue
		}
		slice.stable_sort_by_cmp(parts[:], proc(a, b: ^Placed) -> slice.Ordering {
			return a.x - b.x < 0 ? .Less : a.x - b.x > 0 ? .Greater : .Equal
		})
		left := parts[0].x
		right := parts[len(parts) - 1].x
		y := parts[0].y
		top := y - 2 * R
		if parent, ok := positions[pipeline.node_id]; ok {
			parent.x = (left + right) / 2
			square: f64 = SQUARE
			parent.y = top - square / 6
		}
		grow(d, left - PIPELINE_PAD, top, right + PIPELINE_PAD, top + 4 * R)
		strings.write_string(&pipelines, `<g class="diagram-wardley-pipeline" data-id="`)
		strings.write_string(&pipelines, shared.esc_text(pipeline.node_id))
		strings.write_string(&pipelines, `"><rect x="`)
		strings.write_string(&pipelines, shared.num(left - PIPELINE_PAD))
		strings.write_string(&pipelines, `" y="`)
		strings.write_string(&pipelines, shared.num(top))
		strings.write_string(&pipelines, `" width="`)
		strings.write_string(&pipelines, shared.num(right - left + 2 * PIPELINE_PAD))
		strings.write_string(&pipelines, `" height="`)
		strings.write_string(&pipelines, shared.num(4 * R))
		strings.write_string(&pipelines, `" fill="var(--_s)" stroke="var(--_b)"`)
		strings.write_string(&pipelines, shared.ROUNDED)
		strings.write_string(&pipelines, "/>")
		if len(parts) > 1 {
			strings.write_string(&pipelines, `<path d="M`)
			strings.write_string(&pipelines, shared.num(left))
			strings.write_string(&pipelines, ",")
			strings.write_string(&pipelines, shared.num(y))
			strings.write_string(&pipelines, "H")
			strings.write_string(&pipelines, shared.num(right))
			strings.write_string(&pipelines, `" stroke="`)
			strings.write_string(&pipelines, LINE)
			strings.write_string(&pipelines, `" stroke-dasharray="4 4"/>`)
		}
		strings.write_string(&pipelines, "</g>")
	}

	anchor_labels := make(Anchor_Labels)

	links := strings.builder_make()
	for link in model.links {
		from, has_from := positions[link.source]
		to, has_to := positions[link.target]
		if !has_from || !has_to || from == to {
			continue
		}
		// A pipeline component belongs to its parent already.
		if set, ok := members[link.target]; ok && link.source in set {
			continue
		}
		dx := to.x - from.x
		dy := to.y - from.y
		distance := layout.js_hypot(dx, dy)
		if distance < 0.01 {
			continue
		}
		ux := dx / distance
		uy := dy / distance
		start := reach(d, &anchor_labels, from, ux, uy, small)
		end := reach(d, &anchor_labels, to, ux, uy, small)
		if start + end >= distance {
			continue
		}
		occupy(from, ux, uy)
		occupy(to, -ux, -uy)
		x1 := from.x + ux * start
		y1 := from.y + uy * start
		x2 := to.x - ux * end
		y2 := to.y - uy * end
		heads := ""
		flow, has_flow := link.flow.?
		if has_flow && (flow == .Forward || flow == .Bidirectional) {
			heads = strings.concatenate({heads, shared.marker("arrow_point", x2, y2, ux, uy, LINE)})
			x2 -= ux * shared.marker_trim("arrow_point")
			y2 -= uy * shared.marker_trim("arrow_point")
		}
		if has_flow && (flow == .Backward || flow == .Bidirectional) {
			heads = strings.concatenate({heads, shared.marker("arrow_point", x1, y1, -ux, -uy, LINE)})
			x1 += ux * shared.marker_trim("arrow_point")
			y1 += uy * shared.marker_trim("arrow_point")
		}
		caption := ""
		if link_label := link.label.? or_else ""; link_label != "" {
			label := text(d, link_label, tiny + 1, 200)
			// Beside the middle of the line, on its upper side.
			side: f64 = ux >= 0 ? 1 : -1
			px := uy * side
			py := -ux * side
			away := 5 + (abs(px) * label.width) / 2 + (abs(py) * label.height) / 2
			caption = centered(
				d,
				label,
				(from.x + to.x) / 2 + px * away,
				(from.y + to.y) / 2 + py * away,
				strings.concatenate({` class="diagram-edge-label" font-size="`, tiny1_text, `" fill="var(--_m)"`}),
			)
		}
		dashed := link.dashed.? or_else false
		strings.write_string(&links, `<g class="diagram-edge`)
		strings.write_string(&links, dashed ? " diagram-wardley-dashed" : "")
		strings.write_string(&links, `" data-id="`)
		strings.write_string(&links, shared.esc_text(link.source))
		strings.write_string(&links, "-")
		strings.write_string(&links, shared.esc_text(link.target))
		strings.write_string(&links, `"><path d="M`)
		strings.write_string(&links, shared.num(x1))
		strings.write_string(&links, ",")
		strings.write_string(&links, shared.num(y1))
		strings.write_string(&links, "L")
		strings.write_string(&links, shared.num(x2))
		strings.write_string(&links, ",")
		strings.write_string(&links, shared.num(y2))
		strings.write_string(&links, `" stroke="`)
		strings.write_string(&links, LINE)
		strings.write_string(&links, `"`)
		strings.write_string(&links, dashed ? ` stroke-dasharray="6 6"` : "")
		strings.write_string(&links, "/>")
		strings.write_string(&links, heads)
		strings.write_string(&links, caption)
		strings.write_string(&links, "</g>")
	}

	// Evolution: a dashed arrow to where the component is heading, drawn as an open circle.
	trends := strings.builder_make()
	for trend in model.trends {
		origin, ok := positions[trend.node_id]
		if !ok {
			continue
		}
		tx := project_x(d, trend.target_x)
		ty := project_y(d, trend.target_y)
		dx := tx - origin.x
		dy := ty - origin.y
		distance := layout.js_hypot(dx, dy)
		arrow := ""
		start := distance > 0 ? reach(d, &anchor_labels, origin, dx / distance, dy / distance, small) : 0
		if distance > start + R + 4 {
			ux := dx / distance
			uy := dy / distance
			ex := tx - ux * (R + 2)
			ey := ty - uy * (R + 2)
			arrow = strings.concatenate(
				{
					`<path d="M`,
					shared.num(origin.x + ux * start),
					",",
					shared.num(origin.y + uy * start),
					"L",
					shared.num(ex - ux * shared.marker_trim("arrow_point")),
					",",
					shared.num(ey - uy * shared.marker_trim("arrow_point")),
					`" stroke="`,
					ACCENT,
					`" stroke-dasharray="4 4"/>`,
					shared.marker("arrow_point", ex, ey, ux, uy, ACCENT),
				},
			)
		}
		grow(d, tx - R, ty - R, tx + R, ty + R)
		strings.write_string(&trends, `<g class="diagram-wardley-trend" data-id="`)
		strings.write_string(&trends, shared.esc_text(trend.node_id))
		strings.write_string(&trends, `">`)
		strings.write_string(&trends, arrow)
		strings.write_string(&trends, `<circle cx="`)
		strings.write_string(&trends, shared.num(tx))
		strings.write_string(&trends, `" cy="`)
		strings.write_string(&trends, shared.num(ty))
		strings.write_string(&trends, `" r="6" fill="var(--_bg)" stroke="`)
		strings.write_string(&trends, ACCENT)
		strings.write_string(&trends, `"/></g>`)
	}

	nodes := strings.builder_make()
	r: f64 = R
	tri := 1.2 * r
	dot := 0.7 * r
	for at in order {
		node := at.node
		x := at.x
		y := at.y
		anchor := (node.class_name.? or_else "") == "anchor"
		strategy, has_strategy := node.source_strategy.?
		is_parent := node.is_pipeline_parent.? or_else false
		shape := strings.builder_make()
		if has_strategy {
			fill := strategy == .Outsource ? "var(--_m)" : strategy == .Buy ? "var(--_a)" : strategy == .Build ? "var(--_s)" : "var(--_bg)"
			strings.write_string(&shape, `<circle class="diagram-wardley-`)
			strings.write_string(&shape, SOURCE_STRATEGY_NAMES[strategy])
			strings.write_string(&shape, `" cx="`)
			strings.write_string(&shape, shared.num(x))
			strings.write_string(&shape, `" cy="`)
			strings.write_string(&shape, shared.num(y))
			strings.write_string(&shape, `" r="12" fill="`)
			strings.write_string(&shape, fill)
			strings.write_string(&shape, `" stroke="`)
			strings.write_string(&shape, LINE)
			strings.write_string(&shape, `"/>`)
		}
		if has_strategy && strategy == .Market {
			bx := tri * COS_30
			by := y + tri * SIN_30
			strings.write_string(&shape, `<path d="M`)
			strings.write_string(&shape, shared.num(x))
			strings.write_string(&shape, ",")
			strings.write_string(&shape, shared.num(y - tri))
			strings.write_string(&shape, "L")
			strings.write_string(&shape, shared.num(x - bx))
			strings.write_string(&shape, ",")
			strings.write_string(&shape, shared.num(by))
			strings.write_string(&shape, "H")
			strings.write_string(&shape, shared.num(x + bx))
			strings.write_string(&shape, `Z" fill="none" stroke="`)
			strings.write_string(&shape, LINE)
			strings.write_string(&shape, `"/>`)
			corners := [3][2]f64{{x, y - tri}, {x - bx, by}, {x + bx, by}}
			for c in corners {
				strings.write_string(&shape, `<circle cx="`)
				strings.write_string(&shape, shared.num(c[0]))
				strings.write_string(&shape, `" cy="`)
				strings.write_string(&shape, shared.num(c[1]))
				strings.write_string(&shape, `" r="`)
				strings.write_string(&shape, shared.num(dot))
				strings.write_string(&shape, `" fill="var(--_bg)" stroke="`)
				strings.write_string(&shape, LINE)
				strings.write_string(&shape, `"/>`)
			}
		} else if is_parent {
			strings.write_string(&shape, `<rect x="`)
			strings.write_string(&shape, shared.num(x - SQUARE / 2))
			strings.write_string(&shape, `" y="`)
			strings.write_string(&shape, shared.num(y - SQUARE / 2))
			strings.write_string(&shape, `" width="10" height="10" fill="var(--_bg)" stroke="`)
			strings.write_string(&shape, LINE)
			strings.write_string(&shape, `"/>`)
		} else if !anchor {
			strings.write_string(&shape, `<circle cx="`)
			strings.write_string(&shape, shared.num(x))
			strings.write_string(&shape, `" cy="`)
			strings.write_string(&shape, shared.num(y))
			strings.write_string(&shape, `" r="6" fill="var(--_bg)" stroke="`)
			strings.write_string(&shape, LINE)
			strings.write_string(&shape, `"/>`)
		}
		if node.inertia.? or_else false {
			offset: f64 = (is_parent ? SQUARE / 2 : R) + 10 + (has_strategy ? R + 4 : 0)
			strings.write_string(&shape, `<rect class="diagram-wardley-inertia" x="`)
			strings.write_string(&shape, shared.num(x + offset))
			strings.write_string(&shape, `" y="`)
			strings.write_string(&shape, shared.num(y - R))
			strings.write_string(&shape, `" width="4" height="12" fill="`)
			strings.write_string(&shape, LINE)
			strings.write_string(&shape, `"/>`)
		}
		ox: Maybe(f64)
		if v, ok := node.label_offset_x.?; ok {
			ox = clamp(v, -5000, 5000)
		}
		oy: Maybe(f64)
		if v, ok := node.label_offset_y.?; ok {
			oy = clamp(v, -5000, 5000)
		}
		caption: string
		if anchor {
			label, ok := anchor_labels[node]
			if !ok {
				label = text(d, node.label, small, tight ? layout.js_max(64, plot_w / 2) : 4000, {.Bold})
			}
			caption = centered(
				d,
				label,
				x + (ox.? or_else 0),
				y + (oy.? or_else -3),
				strings.concatenate({` class="diagram-label" font-size="`, small_text, `" font-weight="var(--_hw)"`}),
			)
		} else {
			label := text(d, node.label, small)
			attrs := strings.concatenate({` class="diagram-label" font-size="`, small_text, `"`})
			lift: f64 = LABEL_OFFSET + (has_strategy ? 10 : 0)
			if ox != nil || oy != nil {
				caption = starting(d, label, x + (ox.? or_else lift), y + (oy.? or_else -lift), attrs)
			} else if node.in_pipeline.? or_else false {
				caption = centered(d, label, x, y + 2 * R + 4 + label.height / 2, attrs)
			} else {
				// The label goes up and to the right unless a link leaves that way; then the next free corner.
				busy := at.taken
				corner := (busy & 1) == 0 ? 1 : (busy & 2) == 0 ? 2 : (busy & 4) == 0 ? 4 : (busy & 8) == 0 ? 8 : 1
				right := corner == 1 || corner == 2
				up := corner == 1 || corner == 4
				caption = starting(d, label, right ? x + lift : x - lift - label.width, up ? y - lift : y + lift + small * 0.75, attrs)
			}
		}
		grow(d, x - 2 * R, y - 2 * R, x + 2 * R + 20, y + 2 * R)
		strings.write_string(&nodes, `<g class="diagram-node diagram-wardley-`)
		strings.write_string(
			&nodes,
			anchor ? "anchor" : is_parent ? "pipeline-parent" : (node.in_pipeline.? or_else false) ? "pipeline-component" : "component",
		)
		strings.write_string(&nodes, `" data-id="`)
		strings.write_string(&nodes, shared.esc_text(node.id))
		strings.write_string(&nodes, `">`)
		strings.write_string(&nodes, strings.to_string(shape))
		strings.write_string(&nodes, caption)
		strings.write_string(&nodes, "</g>")
	}

	annotations := strings.builder_make()
	for annotation in model.annotations {
		number_text := shared.js_number(annotation.number)
		label := text(d, number_text, tiny, 4000, {.Bold})
		marks := strings.builder_make()
		for coordinate in annotation.coordinates {
			x := project_x(d, coordinate.x)
			y := project_y(d, coordinate.y)
			radius := layout.js_max(10, label.width / 2 + 4)
			grow(d, x - radius, y - radius, x + radius, y + radius)
			strings.write_string(&marks, `<circle cx="`)
			strings.write_string(&marks, shared.num(x))
			strings.write_string(&marks, `" cy="`)
			strings.write_string(&marks, shared.num(y))
			strings.write_string(&marks, `" r="`)
			strings.write_string(&marks, shared.num(radius))
			strings.write_string(&marks, `" fill="var(--_bg)" stroke="`)
			strings.write_string(&marks, LINE)
			strings.write_string(&marks, `"/>`)
			strings.write_string(&marks, shared.label_svg(label, x, y, strings.concatenate({` font-size="`, tiny_text, `" font-weight="var(--_hw)"`})))
		}
		strings.write_string(&annotations, `<g class="diagram-wardley-annotation" data-id="`)
		strings.write_string(&annotations, shared.esc_text(number_text))
		strings.write_string(&annotations, `">`)
		strings.write_string(&annotations, strings.to_string(marks))
		strings.write_string(&annotations, "</g>")
	}
	listed := make([dynamic]Wardley_Annotation)
	for a in model.annotations {
		if (a.text.? or_else "") != "" {
			append(&listed, a)
		}
	}
	slice.stable_sort_by_cmp(listed[:], proc(a, b: Wardley_Annotation) -> slice.Ordering {
		n := a.number - b.number
		return n < 0 ? .Less : n > 0 ? .Greater : .Equal
	})
	if len(listed) > 0 {
		lines := make([]shared.Label, len(listed))
		for a, i in listed {
			lines[i] = text(
				d,
				strings.concatenate({shared.js_number(a.number), ". ", a.text.?}),
				small,
				tight ? layout.js_max(80, plot_w - 20) : 320,
			)
		}
		width: f64 = 0
		height: f64 = 0
		for line in lines {
			width = layout.js_max(width, line.width)
			height += line.height
		}
		width += 20
		height += 14
		// Without a position the list goes under the map, where it covers nothing.
		bx: f64 = 0
		by := legend_top
		if box, ok := model.annotations_box.?; ok {
			bx = clamp(project_x(d, box.x), 0, layout.js_max(0, plot_w - width))
			by = clamp(project_y(d, box.y), 0, layout.js_max(0, plot_h - height))
		}
		grow(d, bx, by, bx + width, by + height)
		rows := strings.builder_make()
		y := by + 7
		for line in lines {
			strings.write_string(&rows, start_label(line, bx + 10, y + line.line_height / 2 + small * 0.35, strings.concatenate({` font-size="`, small_text, `"`})))
			y += line.height
		}
		strings.write_string(&annotations, `<g class="diagram-wardley-annotations"><rect x="`)
		strings.write_string(&annotations, shared.num(bx))
		strings.write_string(&annotations, `" y="`)
		strings.write_string(&annotations, shared.num(by))
		strings.write_string(&annotations, `" width="`)
		strings.write_string(&annotations, shared.num(width))
		strings.write_string(&annotations, `" height="`)
		strings.write_string(&annotations, shared.num(height))
		strings.write_string(&annotations, `" fill="var(--_bg)" stroke="var(--_b)"`)
		strings.write_string(&annotations, shared.ROUNDED)
		strings.write_string(&annotations, "/>")
		strings.write_string(&annotations, strings.to_string(rows))
		strings.write_string(&annotations, "</g>")
	}

	notes := strings.builder_make()
	for note in model.notes {
		strings.write_string(
			&notes,
			starting(
				d,
				text(d, note.text, small, layout.js_min(360, plot_w * 0.6), {.Bold}),
				project_x(d, note.x),
				project_y(d, note.y),
				strings.concatenate({` class="diagram-wardley-note" font-size="`, small_text, `" font-weight="var(--_hw)"`}),
			),
		)
	}

	// Accelerators point right, deaccelerators left.
	forces := strings.builder_make()
	force :: proc(d: ^Drawing, forces: ^strings.Builder, name: string, px, py: f64, forward: bool, tiny: f64, tiny1_text: string) {
		x := project_x(d, px)
		y := project_y(d, py)
		half: f64 = FORCE_HEIGHT / 2
		tip := forward ? x + FORCE_WIDTH : x
		tail := forward ? x : x + FORCE_WIDTH
		neck := forward ? x + FORCE_WIDTH - FORCE_HEAD : x + FORCE_HEAD
		path := strings.concatenate(
			{
				"M",
				shared.num(tail),
				",",
				shared.num(y - half),
				"H",
				shared.num(neck),
				"V",
				shared.num(y - half - 8),
				"L",
				shared.num(tip),
				",",
				shared.num(y),
				"L",
				shared.num(neck),
				",",
				shared.num(y + half + 8),
				"V",
				shared.num(y + half),
				"H",
				shared.num(tail),
				"Z",
			},
		)
		grow(d, x, y - half - 8, x + FORCE_WIDTH, y + half + 8)
		strings.write_string(forces, `<g class="diagram-wardley-`)
		strings.write_string(forces, forward ? "accelerator" : "deaccelerator")
		strings.write_string(forces, `" data-id="`)
		strings.write_string(forces, shared.esc_text(name))
		strings.write_string(forces, `"><path d="`)
		strings.write_string(forces, path)
		strings.write_string(forces, `" fill="var(--_s)" stroke="`)
		strings.write_string(forces, LINE)
		strings.write_string(forces, `"/>`)
		strings.write_string(
			forces,
			centered(
				d,
				text(d, name, tiny + 1, 160, {.Bold}),
				x + FORCE_WIDTH / 2,
				y + half + 8 + 12,
				strings.concatenate({` font-size="`, tiny1_text, `" font-weight="var(--_hw)"`}),
			),
		)
		strings.write_string(forces, "</g>")
	}
	for a in model.accelerators {
		force(d, &forces, a.name, a.x, a.y, true, tiny, tiny1_text)
	}
	for a in model.deaccelerators {
		force(d, &forces, a.name, a.x, a.y, false, tiny, tiny1_text)
	}

	title := shared.layout_label(model.title.? or_else "", false, measurer, size, tight ? layout.js_max(80, plot_w) : 4000, {.Bold})
	title_height := title.height > 0 ? title.height + 12 : 0
	left := layout.js_min(d.min_x, plot_w / 2 - title.width / 2)
	right := layout.js_max(d.max_x, plot_w / 2 + title.width / 2)
	tx := pad - left
	ty := pad + title_height - d.min_y
	total_width := math.ceil(right - left + 2 * pad)
	total_height := math.ceil(d.max_y - d.min_y + title_height + 2 * pad)
	content := strings.builder_make()
	strings.write_string(&content, shared.label_svg(title, tx + plot_w / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`))
	strings.write_string(&content, `<g transform="translate(`)
	strings.write_string(&content, shared.num(tx))
	strings.write_string(&content, ",")
	strings.write_string(&content, shared.num(ty))
	strings.write_string(&content, `)"><g class="diagram-wardley-frame" fill="none">`)
	strings.write_string(&content, strings.to_string(frame))
	strings.write_string(&content, "</g>")
	strings.write_string(&content, strings.to_string(stage_labels))
	strings.write_string(&content, axis_labels)
	strings.write_string(&content, strings.to_string(pipelines))
	if strings.builder_len(links) > 0 {
		strings.write_string(&content, `<g class="diagram-edges" fill="none">`)
		strings.write_string(&content, strings.to_string(links))
		strings.write_string(&content, "</g>")
	}
	if strings.builder_len(trends) > 0 {
		strings.write_string(&content, `<g class="diagram-wardley-trends" fill="none">`)
		strings.write_string(&content, strings.to_string(trends))
		strings.write_string(&content, "</g>")
	}
	strings.write_string(&content, strings.to_string(nodes))
	strings.write_string(&content, strings.to_string(annotations))
	strings.write_string(&content, strings.to_string(notes))
	strings.write_string(&content, strings.to_string(forces))
	strings.write_string(&content, "</g>")

	return {
		svg = shared.svg_document(
			"wardley",
			total_width,
			total_height,
			size,
			options,
			{acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""},
			strings.to_string(content),
		),
		width = total_width,
		height = total_height,
		links = {},
	}
}
