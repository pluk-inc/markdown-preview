// Port of src/diagrams/requirement/render.ts.
package diagram_requirement

import "core:math"
import "core:slice"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

@(private = "file")
NODE_SEP :: 40
@(private = "file")
EDGE_SEP :: 16
@(private = "file")
RANK_SEP :: 56
@(private = "file")
PAD_X :: 14
@(private = "file")
PAD_Y :: 10
@(private = "file")
ROW_GAP :: 2
@(private = "file")
COLUMN_GAP :: 12
@(private = "file")
MIN_WIDTH :: 120
@(private = "file")
NAME_WRAP :: 280
@(private = "file")
VALUE_WRAP :: 240
@(private = "file")
LOOP :: 26
@(private = "file")
CONTAINS_RADIUS :: 6
@(private = "file")
ARROW_LENGTH :: 9
@(private = "file")
ARROW_HALF :: 4.5
@(private = "file")
END_STEP :: 28
@(private = "file")
END_MARGIN :: 14

@(private = "file")
Row :: struct {
	key:    shared.Label,
	value:  shared.Label,
	height: f64,
}

@(private = "file")
Node_View :: struct {
	node:        ^Graph_Node,
	style:       shared.Resolved_Style,
	kind:        shared.Label,
	name:        shared.Label,
	rows:        []Row,
	key_width:   f64,
	head_height: f64,
	w:           f64,
	h:           f64,
}

// Adds bold or italic to a whole label after its markdown is read, since emphasis markers only
// toggle styles the label does not start with.
@(private = "file")
restyle :: proc(label: shared.Label, bits: shared.Style, measurer: shared.Text_Measurer) -> shared.Label {
	if bits == {} || len(label.lines) == 0 {
		return label
	}
	width: f64 = 0
	widths := make([]f64, len(label.lines))
	lines := make([][]shared.Span, len(label.lines))
	for line, i in label.lines {
		total: f64 = 0
		spans := make([]shared.Span, len(line))
		for span, k in line {
			style := span.style | bits
			w := span.icon != nil || span.math != nil ? span.width : shared.measure(measurer, span.text, label.size, style)
			total += w
			spans[k] = span
			spans[k].style = style
			spans[k].width = w
		}
		widths[i] = total
		if total > width {
			width = total
		}
		lines[i] = spans
	}
	out := label
	out.lines = lines
	out.widths = widths
	out.width = width
	return out
}

// Writes a measured label with its lines starting at x, the first line's box starting at top.
@(private = "file")
start_text :: proc(label: shared.Label, x: f64, top: f64, attrs: string) -> string {
	shared_bits := shared.shared_style(label)
	body := strings.builder_make()
	math_out := strings.builder_make()
	for line, i in label.lines {
		middle := top + shared.line_middle(label, i)
		if shared.has_math(line) {
			strings.write_string(&math_out, shared.label_svg(shared.label_line(label, i), x + label.widths[i] / 2, middle, attrs))
			continue
		}
		y := middle + label.size * 0.35
		first := true
		for span in line {
			if span.icon != nil || span.text == "" {
				continue
			}
			strings.write_string(&body, "<tspan")
			if first {
				strings.write_string(&body, ` x="`)
				strings.write_string(&body, shared.num(x))
				strings.write_string(&body, `" y="`)
				strings.write_string(&body, shared.num(y))
				strings.write_byte(&body, '"')
			}
			strings.write_string(&body, shared.span_style(span.style - shared_bits))
			strings.write_byte(&body, '>')
			strings.write_string(&body, shared.esc(span.text))
			strings.write_string(&body, "</tspan>")
			first = false
		}
	}
	text := strings.to_string(body)
	if text == "" {
		return strings.to_string(math_out)
	}
	return strings.concatenate(
		{"<text", shared.text_style(attrs, shared_bits), ` text-anchor="start" xml:space="preserve">`, text, "</text>", strings.to_string(math_out)},
	)
}

// The containment mark: a circled plus whose rim touches (x, y), where (dx, dy) points at the node.
@(private = "file")
contains_marker :: proc(x, y, dx, dy: f64) -> string {
	r :: CONTAINS_RADIUS
	cx := x - dx * r
	cy := y - dy * r
	num :: shared.num
	return strings.concatenate(
		{
			`<circle class="diagram-marker" cx="`,
			num(cx),
			`" cy="`,
			num(cy),
			`" r="6"/>`,
			`<path class="diagram-marker" d="M`,
			num(cx - dx * r),
			",",
			num(cy - dy * r),
			"L",
			num(cx + dx * r),
			",",
			num(cy + dy * r),
			"M",
			num(cx + dy * r),
			",",
			num(cy - dx * r),
			"L",
			num(cx - dy * r),
			",",
			num(cy + dx * r),
			`"/>`,
		},
	)
}

// An open arrowhead with its tip at (x, y), pointing along (dx, dy).
@(private = "file")
arrow_marker :: proc(x, y, dx, dy: f64) -> string {
	bx := x - dx * ARROW_LENGTH
	by := y - dy * ARROW_LENGTH
	num :: shared.num
	return strings.concatenate(
		{
			`<path class="diagram-marker" d="M`,
			num(bx - dy * ARROW_HALF),
			",",
			num(by + dx * ARROW_HALF),
			"L",
			num(x),
			",",
			num(y),
			"L",
			num(bx + dy * ARROW_HALF),
			",",
			num(by - dx * ARROW_HALF),
			`" stroke-linejoin="round"/>`,
		},
	)
}

@(private = "file")
End :: struct {
	route:  ^[dynamic]f64,
	at:     int,
	toward: f64,
}

// The layout attaches every edge to the middle of a node's side. Ends that share a side are
// spread along it, in the order of where they head, so their markers do not sit on each other.
@(private = "file")
spread_ends :: proc(cnodes: []layout.CNode, cedges: []layout.CEdge, views: []Node_View) {
	// A `Map` keyed by node and side: the keys in the order they were added.
	sides := make(map[int][dynamic]End)
	keys := make([dynamic]int)
	for &edge in cedges {
		route := &edge.route
		if edge.src == edge.dst || len(route^) < 6 {
			continue
		}
		for at in ([2]int{0, len(route^) - 3}) {
			node := at == 0 ? edge.src : edge.dst
			c := cnodes[node]
			dx := route^[at] - c.x
			dy := route^[at + 1] - c.y
			next := at == 0 ? 3 : at - 3
			side: int
			if abs(abs(dy) - c.h / 2) < 0.5 {
				side = dy < 0 ? 0 : 2
			} else if abs(abs(dx) - c.w / 2) < 0.5 {
				side = dx < 0 ? 3 : 1
			} else {
				continue
			}
			key := node * 4 + side
			end := End{route, at, route^[side % 2 == 0 ? next : next + 1]}
			if key in sides {
				append(&sides[key], end)
			} else {
				list := make([dynamic]End)
				append(&list, end)
				sides[key] = list
				append(&keys, key)
			}
		}
	}
	for key in keys {
		list := sides[key][:]
		if len(list) < 2 {
			continue
		}
		node := key >> 2
		vertical := key % 2 == 1
		span := (vertical ? views[node].h : views[node].w) - 2 * END_MARGIN
		step := layout.js_max(0, layout.js_min(END_STEP, span / f64(len(list) - 1)))
		slice.stable_sort_by(list, proc(a, b: End) -> bool {
			return a.toward < b.toward
		})
		for j in 0 ..< len(list) {
			offset := (f64(j) - f64(len(list) - 1) / 2) * step
			if vertical {
				list[j].route^[list[j].at + 1] = cnodes[node].y + offset
			} else {
				list[j].route^[list[j].at] = cnodes[node].x + offset
			}
		}
	}
}

// What the upstream's closure `(down) => draw(...)` shares.
@(private = "file")
Draw_Args :: struct {
	model:   ^Requirement_Model,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_requirement :: proc(model: ^Requirement_Model, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	if !common.runs_across(model.direction) {
		return draw(model, config, options, false), nil
	}
	turned :: proc(data: rawptr, down: bool) -> (shared.Rendered, ^shared.Error) {
		a := (^Draw_Args)(data)
		return draw(a.model, a.config, a.options, down), nil
	}
	args := Draw_Args{model, config, options}
	return common.turn_to_fit(options, turned, &args)
}

// `node.cssClasses.replace(/^default\s?/, '')`.
@(private = "file")
drop_default :: proc(classes: string) -> string {
	if !strings.has_prefix(classes, "default") {
		return classes
	}
	rest := classes[len("default"):]
	if r := shared.rune_at(rest, 0); r != -1 && shared.is_space(r) {
		rest = rest[shared.width_at(rest, 0):]
	}
	return rest
}

// `turned` draws a diagram that runs across as one that runs down.
@(private = "file")
draw :: proc(model: ^Requirement_Model, _config: shared.Config, options: shared.Render_Options, turned: bool) -> shared.Rendered {
	graph := build_requirement_graph(model)
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8

	index := make(map[string]int)
	views := make([dynamic]Node_View, 0, len(graph.nodes))
	cnodes := make([dynamic]layout.CNode, 0, len(graph.nodes))
	for &node in graph.nodes {
		style := shared.resolve_style(node.css_styles)
		base: shared.Style
		if style.bold {
			base += {.Bold}
		}
		if style.italic {
			base += {.Italic}
		}
		name_size := style.font_size.? or_else size
		body_size := style.font_size.? or_else small
		requirement := node.requirement
		element := node.element
		kind := restyle(
			shared.layout_label(
				strings.concatenate({"«", requirement != nil ? requirement.type : "Element", "»"}),
				false,
				measurer,
				body_size,
				4000,
			),
			base,
			measurer,
		)
		name := restyle(shared.layout_label(node.id, true, measurer, name_size, NAME_WRAP), base + {.Bold}, measurer)
		Field :: struct {
			label, text: string,
		}
		fields: []Field
		if requirement != nil {
			fields = []Field {
				{"ID", requirement.requirement_id},
				{"Text", requirement.text},
				{"Risk", requirement.risk},
				{"Verification", requirement.verify_method},
			}
		} else {
			fields = []Field{{"Type", element.type}, {"Doc Ref", element.doc_ref}}
		}
		rows := make([dynamic]Row, 0, len(fields))
		key_width: f64 = 0
		value_width: f64 = 0
		body_height: f64 = 0
		for field in fields {
			if field.text == "" {
				continue
			}
			key := restyle(shared.layout_label(field.label, false, measurer, body_size, 4000), base, measurer)
			value := restyle(shared.layout_label(field.text, true, measurer, body_size, VALUE_WRAP), base, measurer)
			height := math.max(key.height, value.height)
			append(&rows, Row{key, value, height})
			key_width = math.max(key_width, key.width)
			value_width = math.max(value_width, value.width)
			body_height += height + ROW_GAP
		}
		if len(rows) > 0 {
			body_height += 2 * PAD_Y - ROW_GAP
		}
		head_height := 2 * PAD_Y + kind.height + name.height
		w := max(
			MIN_WIDTH,
			max(kind.width, name.width) + 2 * PAD_X,
			len(rows) > 0 ? key_width + COLUMN_GAP + value_width + 2 * PAD_X : 0,
		)
		// A requirement and an element may share a name; relationships then go to the requirement.
		if node.id not_in index {
			index[node.id] = len(views)
		}
		c := layout.cnode(w, head_height + body_height)
		c.seq = f64(len(views))
		append(&views, Node_View{&node, style, kind, name, rows[:], key_width, head_height, w, head_height + body_height})
		append(&cnodes, c)
	}

	root_dir := turned ? layout.Dir.TB : layout.direction(graph.direction)
	sideways := root_dir == .LR || root_dir == .RL
	cedges := make([dynamic]layout.CEdge)
	edge_labels := make([dynamic]shared.Label)
	drawn := make([dynamic]^Graph_Edge)
	for &edge in graph.edges {
		start, has_start := edge.start.?
		end, has_end := edge.end.?
		if !has_start || !has_end {
			continue
		}
		src, src_ok := index[start]
		dst, dst_ok := index[end]
		if !src_ok || !dst_ok {
			continue
		}
		label := shared.layout_label(strings.concatenate({"«", edge.type, "»"}), false, measurer, small, 4000)
		if src == dst {
			// A self-loop sits beside the node, across the flow, and the node's box grows to hold it.
			if sideways {
				cnodes[src].h += 2 * (LOOP + label.height + 8)
			} else {
				cnodes[src].w += 2 * (LOOP + label.width + 12)
			}
		}
		append(&drawn, &edge)
		append(&edge_labels, label)
		append(
			&cedges,
			layout.CEdge {
				src = src,
				dst = dst,
				minlen = 1,
				label_w = label.width + 12,
				label_h = label.height + 4,
				route = make([dynamic]f64),
				label_x = 0,
				label_y = 0,
			},
		)
	}

	result := layout.compound_layout(cnodes[:], cedges[:], root_dir, {node_sep = NODE_SEP, edge_sep = EDGE_SEP, rank_sep = RANK_SEP, port_sep = 20})

	spread_ends(cnodes[:], cedges[:], views[:])

	title := shared.title_label(model.title.? or_else "", measurer, size, 4000)
	title_height := title.height > 0 ? title.height + 12 : 0
	inner := math.max(result.width, title.width)
	ox := pad + (inner - result.width) / 2
	oy := pad + title_height
	width := math.ceil(inner + 2 * pad)
	height := math.ceil(result.height + title_height + 2 * pad)

	num :: shared.num
	nodes_out := strings.builder_make()
	for &view, i in views {
		w, h, style := view.w, view.h, view.style
		color := shared.ink_fill(style)
		muted := color != "" ? color : ` fill="var(--_m)"`
		left := -w / 2
		top := -h / 2
		body := strings.builder_make()
		strings.write_string(&body, `<rect x="`)
		strings.write_string(&body, num(left))
		strings.write_string(&body, `" y="`)
		strings.write_string(&body, num(top))
		strings.write_string(&body, `" width="`)
		strings.write_string(&body, num(w))
		strings.write_string(&body, `" height="`)
		strings.write_string(&body, num(h))
		strings.write_string(&body, `" fill="var(--_s)" stroke="var(--_b)"`)
		strings.write_string(&body, shared.rounded(style.shape))
		strings.write_string(&body, "/>")
		strings.write_string(
			&body,
			shared.label_svg(
				view.kind,
				0,
				top + PAD_Y + view.kind.height / 2,
				strings.concatenate({` class="diagram-stereotype" font-size="`, shared.js_number(view.kind.size), `"`, muted, style.text}),
			),
		)
		strings.write_string(
			&body,
			shared.label_svg(
				view.name,
				0,
				top + PAD_Y + view.kind.height + view.name.height / 2,
				strings.concatenate({` class="diagram-label" font-size="`, shared.js_number(view.name.size), `" font-weight="var(--_hw)"`, color, style.text}),
			),
		)
		if len(view.rows) > 0 {
			divider := top + view.head_height
			strings.write_string(&body, `<path class="diagram-divider" d="M`)
			strings.write_string(&body, num(left))
			strings.write_byte(&body, ',')
			strings.write_string(&body, num(divider))
			strings.write_string(&body, "H")
			strings.write_string(&body, num(-left))
			strings.write_string(&body, `" stroke="var(--_b)"`)
			strings.write_string(&body, style.line)
			strings.write_string(&body, "/>")
			y := divider + PAD_Y
			rows := strings.builder_make()
			field_attrs := strings.concatenate({` class="diagram-field"`, muted, style.text})
			value_attrs := strings.concatenate({` class="diagram-value"`, color, style.text})
			for row in view.rows {
				strings.write_string(&rows, start_text(row.key, left + PAD_X, y, field_attrs))
				strings.write_string(&rows, start_text(row.value, left + PAD_X + view.key_width + COLUMN_GAP, y, value_attrs))
				y += row.height + ROW_GAP
			}
			strings.write_string(&body, `<g class="diagram-fields" font-size="`)
			strings.write_string(&body, shared.js_number(view.rows[0].key.size))
			strings.write_string(&body, `">`)
			strings.write_string(&body, strings.to_string(rows))
			strings.write_string(&body, "</g>")
		}
		strings.write_string(&nodes_out, `<g class="diagram-node `)
		strings.write_string(&nodes_out, view.node.requirement != nil ? "diagram-requirement" : "diagram-element")
		strings.write_string(&nodes_out, shared.class_names(drop_default(view.node.css_classes)))
		strings.write_string(&nodes_out, `" data-id="`)
		strings.write_string(&nodes_out, shared.esc_text(view.node.id))
		strings.write_string(&nodes_out, `" transform="translate(`)
		strings.write_string(&nodes_out, num(cnodes[i].x + ox))
		strings.write_byte(&nodes_out, ',')
		strings.write_string(&nodes_out, num(cnodes[i].y + oy))
		strings.write_string(&nodes_out, `)">`)
		strings.write_string(&nodes_out, strings.to_string(body))
		strings.write_string(&nodes_out, "</g>")
	}

	edges_out := strings.builder_make()
	labels_out := strings.builder_make()
	loop_seen := make(map[int]int)
	for &ce, i in cedges {
		edge := drawn[i]
		label := edge_labels[i]
		start_trim: f64 = edge.contains ? 2 * CONTAINS_RADIUS : 0
		path: shared.Edge_Path
		label_x := ce.label_x + ox
		label_y := ce.label_y + oy
		if ce.src == ce.dst {
			view := &views[ce.src]
			cx := cnodes[ce.src].x + ox
			cy := cnodes[ce.src].y + oy
			k := loop_seen[ce.src] or_else 0
			loop_seen[ce.src] = k + 1
			half := (sideways ? view.w : view.h) / 2
			spread := layout.js_min(half - 4, 12 + f64(k) * 6)
			reach := LOOP + f64(k) * 8
			// Local frame: `out` points away from the node, `along` runs along its side.
			Frame :: struct {
				sideways:       bool,
				cx, cy, vw, vh: f64,
			}
			frame := Frame{sideways, cx, cy, view.w, view.h}
			at :: proc(f: Frame, out: f64, along: f64) -> string {
				if f.sideways {
					return strings.concatenate({shared.num(f.cx + along), ",", shared.num(f.cy + f.vh / 2 + out)})
				}
				return strings.concatenate({shared.num(f.cx + f.vw / 2 + out), ",", shared.num(f.cy + along)})
			}
			// A cubic whose control points are this far out peaks at `reach`.
			pull := reach / 0.75
			path = {
				d   = strings.concatenate({"M", at(frame, start_trim, -spread), "C", at(frame, pull, -spread), " ", at(frame, pull, spread), " ", at(frame, 0, spread)}),
				sx  = sideways ? cx - spread : cx + view.w / 2,
				sy  = sideways ? cy + view.h / 2 : cy - spread,
				sdx = sideways ? 0 : -1,
				sdy = sideways ? -1 : 0,
				ex  = sideways ? cx + spread : cx + view.w / 2,
				ey  = sideways ? cy + view.h / 2 : cy + spread,
				edx = sideways ? 0 : -1,
				edy = sideways ? -1 : 0,
			}
			if sideways {
				label_x = cx
				label_y = cy + view.h / 2 + reach + 4 + ce.label_h / 2
			} else {
				label_x = cx + view.w / 2 + reach + 4 + ce.label_w / 2
				label_y = cy
			}
		} else {
			route := slice.clone(ce.route[:])
			for k := 0; k < len(route); k += 3 {
				route[k] += ox
				route[k + 1] += oy
			}
			path = shared.route_path(route, "", start_trim, 0)
		}
		strings.write_string(&edges_out, `<g class="diagram-edge diagram-relationship-`)
		strings.write_string(&edges_out, edge.contains ? "contains" : "arrow")
		strings.write_string(&edges_out, `" data-id="`)
		strings.write_string(&edges_out, shared.esc_text(edge.id))
		strings.write_string(&edges_out, `"><path d="`)
		strings.write_string(&edges_out, path.d)
		strings.write_byte(&edges_out, '"')
		strings.write_string(&edges_out, edge.contains ? "" : ` stroke-dasharray="5 4"`)
		strings.write_string(&edges_out, "/>")
		strings.write_string(
			&edges_out,
			edge.contains ? contains_marker(path.sx, path.sy, path.sdx, path.sdy) : arrow_marker(path.ex, path.ey, path.edx, path.edy),
		)
		strings.write_string(&edges_out, "</g>")
		strings.write_string(&labels_out, shared.edge_label_svg(edge.id, label, label_x, label_y, ""))
	}

	edges_text := strings.to_string(edges_out)
	labels_text := strings.to_string(labels_out)
	svg := shared.svg_document(
		"requirement",
		width,
		height,
		size,
		options,
		{acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""},
		strings.concatenate(
			{
				shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
				edges_text != "" ? strings.concatenate({`<g class="diagram-edges" fill="none" stroke="var(--_l)" stroke-linecap="round">`, edges_text, "</g>"}) : "",
				labels_text != "" ? strings.concatenate({`<g class="diagram-edge-labels" font-size="`, shared.js_number(small), `" fill="var(--_m)">`, labels_text, "</g>"}) : "",
				`<g class="diagram-nodes">`,
				strings.to_string(nodes_out),
				"</g>",
			},
		),
	)

	return {svg, width, height, nil}
}
