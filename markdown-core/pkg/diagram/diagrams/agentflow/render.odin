// Port of src/diagrams/agentflow/render.ts.
package diagram_agentflow

import "core:math"
import "core:slice"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"
import flowchart "../flowchart"

// The number of series tokens, which is the palette Mermaid's slot rules are applied to.
PALETTE :: 8

@(private = "file")
NODE_SEP :: 40
@(private = "file")
EDGE_SEP :: 16
@(private = "file")
RANK_SEP :: 48
@(private = "file")
GROUP_PAD :: 20
@(private = "file")
LOOP :: 26
@(private = "file")
DOTS :: 14
@(private = "file")
COLLAPSED :: "collapsed"

// The side a flow runs toward, with sides numbered clockwise from the top.
@(private = "file")
FLOW_END := [layout.Dir]int {
	.TB = 2,
	.RL = 3,
	.BT = 0,
	.LR = 1,
}

// Builds the graph once per model. Building it also records the model's shape and containment diagnostics.
agent_graph :: proc(db: ^Agentflow_Db, config: shared.Config) -> ^Agent_Graph {
	if db.graph == nil {
		section, _ := shared.yaml_get(config, "flowchart")
		flow, _ := shared.yaml_record(section)
		curve, _ := shared.yaml_get(flow, "curve")
		name, is_string := curve.(string)
		db.graph = build_agent_graph(db, PALETTE, is_string ? Maybe(string)(name) : nil)
	}
	return &db.graph.?
}

@(private = "file")
number_option :: proc(config: shared.Config, key: string, fallback: f64) -> f64 {
	section, _ := shared.yaml_get(config, "agentflow")
	agentflow, _ := shared.yaml_record(section)
	value, _ := shared.yaml_get(agentflow, key)
	n, ok := value.(f64)
	return ok && n > 0 ? layout.js_min(n, 2000) : fallback
}

// A palette color as an outline with a light wash of the same color inside.
// A fill the author set replaces the wash and stays opaque.
@(private = "file")
tint :: proc(slot: int, wash: string, style: shared.Resolved_Style) -> string {
	color := shared.series_color(slot)
	return concat(` fill="`, color, `"`, shared.sets_fill(style.shape) ? "" : concat(` fill-opacity="`, wash, `"`), ` stroke="`, color, `"`)
}

@(private = "file")
Node_View :: struct {
	node:  ^Graph_Node,
	style: shared.Resolved_Style,
	label: shared.Label,
	shape: string,
	w:     f64,
	h:     f64,
	dy:    f64,
	loops: int,
}

// What the upstream's closure passed to `turnToFit` shares.
@(private = "file")
Draw_Args :: struct {
	db:      ^Agentflow_Db,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_agentflow :: proc(db: ^Agentflow_Db, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	if !common.runs_across(db.direction) {
		return draw(db, config, options, false), nil
	}
	turned :: proc(data: rawptr, down: bool) -> (shared.Rendered, ^shared.Error) {
		a := (^Draw_Args)(data)
		return draw(a.db, a.config, a.options, down), nil
	}
	args := Draw_Args{db, config, options}
	return common.turn_to_fit(options, turned, &args)
}

// `classes.replace(/^default\s?/, '')`.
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

// `classes.replace(/edge-thickness-normal|edge-pattern-solid|flowchart-link/g, '')`: one pass
// from the left, so a word that a removal joins up is kept, as in the upstream.
@(private = "file")
plain_edge_classes :: proc(classes: string) -> string {
	WORDS :: [3]string{"edge-thickness-normal", "edge-pattern-solid", "flowchart-link"}
	b: strings.Builder
	kept := 0
	for i := 0; i < len(classes); {
		removed := false
		for word in WORDS {
			if strings.has_prefix(classes[i:], word) {
				if b.buf == nil {
					strings.builder_init(&b, 0, len(classes))
				}
				strings.write_string(&b, classes[kept:i])
				i += len(word)
				kept = i
				removed = true
				break
			}
		}
		if !removed {
			i += 1
		}
	}
	if b.buf == nil {
		return classes
	}
	strings.write_string(&b, classes[kept:])
	return strings.to_string(b)
}

@(private = "file")
Held :: struct {
	edge:  ^Graph_Edge,
	label: shared.Label,
	src:   int,
	dst:   int,
}

// The direction of the level a node sits in.
@(private = "file")
flow_of :: proc(cnodes: []layout.CNode, root_dir: layout.Dir, i: int) -> layout.Dir {
	dir: Maybe(layout.Dir)
	for p, hops := cnodes[i].parent, 0; p >= 0 && dir == nil && hops < 10000; p, hops = cnodes[p].parent, hops + 1 {
		dir = cnodes[p].dir
	}
	return dir.? or_else root_dir
}

@(private = "file")
flows_sideways :: proc(cnodes: []layout.CNode, root_dir: layout.Dir, i: int) -> bool {
	dir := flow_of(cnodes, root_dir, i)
	return dir == .LR || dir == .RL
}

@(private = "file")
contains :: proc(cnodes: []layout.CNode, depth: []int, group: int, i: int) -> bool {
	j := i
	for d := depth[i]; d > depth[group]; d -= 1 {
		j = cnodes[j].parent
	}
	return j == group && i != group
}

// `turned` draws a diagram that runs across as one that runs down.
@(private = "file")
draw :: proc(db: ^Agentflow_Db, config: shared.Config, options: shared.Render_Options, turned: bool) -> shared.Rendered {
	graph := agent_graph(db, config)
	size := options.font_size.? or_else 16
	edge_size := shared.js_round(size * 0.875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	wrap_width := number_option(config, "wrappingWidth", 120)
	min_width := number_option(config, "minNodeWidth", 120)
	pad := options.padding.? or_else 8
	icons := options.icons

	index := make(map[string]int)
	views := make([dynamic]Node_View, 0, len(graph.nodes))
	cnodes := make([dynamic]layout.CNode, 0, len(graph.nodes))
	for node, i in graph.nodes {
		index[node.id] = i
	}

	for &node in graph.nodes {
		declarations := node.css_compiled_styles
		if len(node.css_styles) > 0 {
			declarations = slice.concatenate([][]string{node.css_compiled_styles, node.css_styles})
		}
		style := shared.resolve_style(declarations)
		text_style: shared.Style
		if style.bold {
			text_style += {.Bold}
		}
		if style.italic {
			text_style += {.Italic}
		}
		markdown := node.label_type == .Markdown
		font_size := style.font_size.? or_else size
		raw := node.label.? or_else ""
		view: Node_View
		c: layout.CNode
		if node.is_group {
			label := shared.layout_label(raw, markdown, measurer, font_size, 4000, text_style)
			view = {&node, style, label, "group", 0, 0, 0, 0}
			c = layout.cnode(0, 0)
			c.is_group = true
			if dir, ok := node.dir.?; ok && dir != "" {
				c.dir = layout.direction(dir)
			}
			c.pad_x = GROUP_PAD
			c.pad_top = label.height > 0 ? label.height + 16 : GROUP_PAD
			c.pad_bottom = GROUP_PAD
			c.min_w = label.width + 2 * GROUP_PAD - 12
		} else if node.shape == "collapsedGroup" {
			label := shared.layout_label(raw, markdown, measurer, font_size, wrap_width, text_style)
			w := layout.js_max(label.width, min_width) + 2 * shared.PAD_X
			h := label.height + 2 * shared.PAD_Y + DOTS
			view = {&node, style, label, COLLAPSED, w, h, -DOTS / 2, 0}
			c = layout.cnode(w, h)
		} else {
			shape := flowchart.canonical_shape(node.shape)
			label := shared.layout_label(raw, markdown, measurer, font_size, wrap_width, text_style)
			// A diamond grows twice as fast as its label, so it keeps the label's own width.
			s := shared.shape_size(shape, shape == "diam" ? label.width : layout.js_max(label.width, min_width), label.height)
			view = {&node, style, label, shape, s.w, s.h, s.dy, 0}
			c = layout.cnode(s.w, s.h)
		}
		c.seq = f64(len(views))
		append(&views, view)
		append(&cnodes, c)
	}
	for node, i in graph.nodes {
		parent := -1
		if id, ok := node.parent_id.?; ok {
			parent = index[id] or_else -1
		}
		cnodes[i].parent = parent
	}
	{
		ends := make([][2]int, len(graph.edges))
		for edge, i in graph.edges {
			ends[i] = {index[edge.start] or_else -1, index[edge.end] or_else -1}
		}
		layout.inherit_crossed_directions(cnodes[:], ends)
	}

	root_dir := turned ? layout.Dir.TB : layout.direction(db.direction.? or_else "")

	depth := make([]int, len(cnodes))
	slice.fill(depth, -1)
	for i in 0 ..< len(cnodes) {
		chain := make([dynamic]int, context.temp_allocator)
		j := i
		for j >= 0 && depth[j] < 0 && len(chain) <= len(cnodes) {
			append(&chain, j)
			j = cnodes[j].parent
		}
		d := j >= 0 ? depth[j] + 1 : 0
		#reverse for k in chain {
			depth[k] = d
			d += 1
		}
	}

	cedges := make([dynamic]layout.CEdge, 0, len(graph.edges))
	edge_labels := make([dynamic]shared.Label, 0, len(graph.edges))
	drawn := make([dynamic]^Graph_Edge, 0, len(graph.edges))
	// Edges between a node and a container around it. The layout has no place for them, so they
	// are drawn afterwards, between the node and the container's border.
	held := make([dynamic]Held)
	for &edge in graph.edges {
		src, has_src := index[edge.start]
		dst, has_dst := index[edge.end]
		if !has_src || !has_dst {
			continue
		}
		label := shared.layout_label(edge.label, edge.label_type == .Markdown, measurer, edge_size, wrap_width)
		if contains(cnodes[:], depth, src, dst) || contains(cnodes[:], depth, dst, src) {
			append(&held, Held{&edge, label, src, dst})
			continue
		}
		if src == dst {
			// A self-loop sits beside the node, across the flow, and the node's box grows to hold it.
			views[src].loops += 1
			if flows_sideways(cnodes[:], root_dir, src) {
				cnodes[src].h += 2 * (LOOP + (label.height > 0 ? label.height + 8 : 0))
			} else {
				cnodes[src].w += 2 * (LOOP + (label.width > 0 ? label.width + 12 : 0))
			}
		}
		append(&drawn, &edge)
		append(&edge_labels, label)
		minlen: f64 = 1
		if n, ok := edge.minlen.?; ok {
			minlen = f64(n)
		}
		append(
			&cedges,
			layout.CEdge {
				src = src,
				dst = dst,
				minlen = minlen,
				label_w = label.width > 0 ? label.width + 12 : 0,
				label_h = label.height > 0 ? label.height + 4 : 0,
				route = make([dynamic]f64),
				label_x = 0,
				label_y = 0,
			},
		)
	}

	laid := layout.compound_layout(
		cnodes[:],
		cedges[:],
		root_dir,
		{
			node_sep = number_option(config, "nodeSpacing", NODE_SEP),
			edge_sep = EDGE_SEP,
			rank_sep = number_option(config, "rankSpacing", RANK_SEP),
			port_sep = 20,
		},
	)

	title := shared.layout_label(db.title.? or_else "", false, measurer, size, 4000, {.Bold})
	title_height := title.height > 0 ? title.height + 12 : 0
	inner_width := layout.js_max(laid.width, title.width)
	ox := pad + (inner_width - laid.width) / 2
	oy := pad + title_height
	layout.shift_layout(cnodes[:], cedges[:], ox, oy)
	width := math.ceil(inner_width + 2 * pad)
	height := math.ceil(laid.height + title_height + 2 * pad)
	links := make([dynamic]shared.Link_Info)

	// An edge between a node and a container around it runs straight between the node and the
	// container's border: out along the flow, or in against it. If another node is in the way it
	// takes a side instead, and failing that the far end.
	held_paths := make([dynamic]shared.Edge_Path)
	held_labels := make([dynamic]f64)
	held_routes := make([dynamic][]f64)
	careful := f64(len(held)) * f64(len(cnodes)) < 2e6
	for h in held {
		out := contains(cnodes[:], depth, h.dst, h.src)
		outer := out ? h.dst : h.src
		i := out ? h.src : h.dst
		g := cnodes[outer]
		n := cnodes[i]
		end := FLOW_END[g.dir.? or_else flow_of(cnodes[:], root_dir, outer)]
		first := out ? end : (end + 2) & 3
		toward :: proc(n, g: layout.CNode, out: bool, side: int) -> []f64 {
			upright := (side & 1) == 0
			sign: f64 = side == 0 || side == 3 ? -1 : 1
			nx := upright ? n.x : n.x + (sign * n.w) / 2
			ny := upright ? n.y + (sign * n.h) / 2 : n.y
			bx := upright ? n.x : g.x + (sign * g.w) / 2
			by := upright ? g.y + (sign * g.h) / 2 : n.y
			axis: f64 = upright ? 0 : 1
			r := make([]f64, 6)
			if out {
				r[0], r[1], r[2], r[3], r[4], r[5] = nx, ny, axis, bx, by, axis
			} else {
				r[0], r[1], r[2], r[3], r[4], r[5] = bx, by, axis, nx, ny, axis
			}
			return r
		}
		blocked :: proc(cnodes: []layout.CNode, i: int, r: []f64) -> bool {
			for c, k in cnodes {
				if k != i &&
				   !c.is_group &&
				   c.x + c.w / 2 > layout.js_min(r[0], r[3]) - 1 &&
				   c.x - c.w / 2 < layout.js_max(r[0], r[3]) + 1 &&
				   c.y + c.h / 2 > layout.js_min(r[1], r[4]) - 1 &&
				   c.y - c.h / 2 < layout.js_max(r[1], r[4]) + 1 {
					return true
				}
			}
			return false
		}
		route := toward(n, g, out, first)
		if careful && blocked(cnodes[:], i, route) {
			for side in ([3]int{(first + 1) & 3, (first + 3) & 3, (first + 2) & 3}) {
				other := toward(n, g, out, side)
				if !blocked(cnodes[:], i, other) {
					route = other
					break
				}
			}
		}
		append(&held_routes, route)
		append(&held_labels, (route[0] + route[3]) / 2, (route[1] + route[4]) / 2)
		drawn_route := slice.clone(route)
		shared.inset_route(drawn_route, out ? 0 : 3, views[i].shape, views[i].w, views[i].h, n)
		append(&held_paths, shared.route_path(drawn_route, "linear", 0, shared.marker_trim(h.edge.arrow_type_end)))
	}

	crossings := make(shared.Crossings)
	any_group := false
	for c in cnodes {
		if c.is_group {
			any_group = true
		}
	}
	if any_group {
		for e in cedges {
			shared.mark_crossings(&crossings, e.route[:])
		}
		for route in held_routes {
			shared.mark_crossings(&crossings, route)
		}
	}

	clusters := strings.builder_make()
	nodes_out := strings.builder_make()
	fills := make([dynamic]shared.Fill)
	for i in 0 ..< len(views) {
		view := &views[i]
		c := cnodes[i]
		node := view.node
		x := c.x
		y := c.y
		classes := shared.class_names(drop_default(node.css_classes))
		id := shared.esc_text(node.id)
		slot := node.color_index.? or_else KIND_COUNT
		if c.is_group {
			if shared.paints(view.style.shape) {
				append(&fills, shared.Fill{box = {x - c.w / 2, y - c.h / 2, x + c.w / 2, y + c.h / 2}, shape = view.style.shape})
			}
			title_x := shared.cluster_title_x(c, view.label.width, crossings, GROUP_PAD)
			strings.write_string(&clusters, `<g class="diagram-cluster diagram-flow`)
			strings.write_string(&clusters, classes)
			strings.write_string(&clusters, `" data-id="`)
			strings.write_string(&clusters, id)
			strings.write_string(&clusters, `"><rect x="`)
			strings.write_string(&clusters, shared.num(x - c.w / 2))
			strings.write_string(&clusters, `" y="`)
			strings.write_string(&clusters, shared.num(y - c.h / 2))
			strings.write_string(&clusters, `" width="`)
			strings.write_string(&clusters, shared.num(c.w))
			strings.write_string(&clusters, `" height="`)
			strings.write_string(&clusters, shared.num(c.h))
			strings.write_byte(&clusters, '"')
			strings.write_string(&clusters, shared.rounded(concat(tint(slot, "0.06", view.style), view.style.shape)))
			strings.write_string(&clusters, "/>")
			strings.write_string(
				&clusters,
				shared.label_svg(
					view.label,
					title_x,
					y - c.h / 2 + 8 + view.label.height / 2,
					concat(` class="diagram-cluster-label"`, shared.ink_fill(view.style, "var(--_m)"), view.style.text),
					icons,
				),
			)
			strings.write_string(&clusters, "</g>")
			continue
		}

		w := view.w
		h := view.h
		kind := ""
		shape: string
		if view.shape == COLLAPSED {
			color := shared.series_color(slot)
			line := h / 2 - DOTS - 2
			dots := line + (DOTS + 2) / 2
			shape = concat(
				`<rect x="`,
				shared.num(-w / 2),
				`" y="`,
				shared.num(-h / 2),
				`" width="`,
				shared.num(w),
				`" height="`,
				shared.num(h),
				`"`,
				shared.rounded(concat(tint(slot, "0.06", view.style), view.style.shape)),
				`/><path d="M`,
				shared.num(-w / 2 + 10),
				",",
				shared.num(line),
				"H",
				shared.num(w / 2 - 10),
				`" fill="none" stroke="`,
				color,
				`" stroke-dasharray="3 3"`,
				view.style.line,
				`/><path class="diagram-collapsed-mark" d="`,
				dot(-9, dots),
				dot(0, dots),
				dot(9, dots),
				`" fill="`,
				color,
				`" stroke="none"/>`,
			)
		} else {
			kind_name := node.kind.? or_else "task"
			kind_slot_of, ok := kind_slot(kind_name)
			if !ok {
				kind_slot_of = 1
			}
			kind = concat(" diagram-kind-", kind_name)
			shape = shared.draw_shape(
				view.shape,
				w,
				h,
				concat(tint(kind_slot_of, "0.14", view.style), view.style.shape),
				concat(` stroke="`, shared.series_color(kind_slot_of), `"`, view.style.line),
			)
		}

		ink := view.shape == COLLAPSED || shared.shape_filled(view.shape) ? shared.ink_fill(view.style) : ""
		text := shared.label_svg(view.label, 0, view.dy, concat(` class="diagram-label"`, ink, view.style.text), icons)
		// / internal-link(?: |$)/.test(classes + ' ')
		internal := strings.contains(classes, " internal-link ") || strings.has_suffix(classes, " internal-link")
		if label, has_label := node.label.?; internal && has_label && label != "" && (options.links.? or_else true) != false {
			// The label is a note name, but it still ends up in an href, so it gets the same check as a URL.
			name := shared.decode_entities(label)
			safe := shared.internal_link(name, options)
			target := shared.esc(name)
			text = concat(
				`<a class="internal-link"`,
				safe ? concat(` href="`, target, `"`, shared.rel_attr(options)) : "",
				` data-href="`,
				target,
				`">`,
				text,
				"</a>",
			)
			append(&links, shared.Link_Info{id = node.id, href = name, internal = true})
		}
		body := concat(shape, text)
		if tooltip, ok := node.tooltip.?; ok && tooltip != "" {
			body = concat("<title>", shared.esc_text(tooltip), "</title>", body)
		}
		if link, ok := node.link.?; ok && link != "" {
			target := ""
			if t, has := node.link_target.?; has && t != "" {
				target = concat(` target="`, shared.esc(t), `"`)
			}
			body = shared.linked(body, link, node.id, &links, options, target)
		}
		strings.write_string(&nodes_out, `<g class="diagram-node diagram-shape-`)
		strings.write_string(&nodes_out, view.shape)
		strings.write_string(&nodes_out, kind)
		strings.write_string(&nodes_out, classes)
		strings.write_string(&nodes_out, `" data-id="`)
		strings.write_string(&nodes_out, id)
		strings.write_string(&nodes_out, `" transform="translate(`)
		strings.write_string(&nodes_out, shared.num(x))
		strings.write_byte(&nodes_out, ',')
		strings.write_string(&nodes_out, shared.num(y))
		strings.write_string(&nodes_out, `)">`)
		strings.write_string(&nodes_out, body)
		strings.write_string(&nodes_out, "</g>")
	}

	Out :: struct {
		casings:    strings.Builder,
		edges:      strings.Builder,
		labels:     strings.Builder,
		fills:      []shared.Fill,
		icons:      Maybe(shared.Icon_Resolver),
	}
	o := Out {
		casings = strings.builder_make(),
		edges   = strings.builder_make(),
		labels  = strings.builder_make(),
		fills   = fills[:],
		icons   = icons,
	}
	put :: proc(o: ^Out, edge: ^Graph_Edge, label: shared.Label, path: shared.Edge_Path, x, y: f64) {
		style: Maybe(shared.Resolved_Style)
		if len(edge.style) > 0 || len(edge.css_compiled_styles) > 0 {
			style = shared.resolve_style(slice.concatenate([][]string{edge.css_compiled_styles, edge.style}))
		}
		resolved := style.? or_else {}
		end_type := edge.arrow_type_end
		tips := [2]f64{path.ex, path.ey}
		over, has_over := shared.over_fills(path.d, tips[:], o.fills, resolved.line, path.tokens).?
		color: string
		if has_over && over != "" {
			color = over
		} else if stroke, ok := resolved.stroke.?; ok && stroke != "" {
			color = shared.esc(stroke)
		} else {
			color = "var(--_l)"
		}
		thickness := edge.thickness.? or_else ""
		kind := thickness == "dotted" ? "reference" : end_type == "arrow_cross" ? "failure" : "sequence"
		classes := shared.class_names(plain_edge_classes(edge.classes))
		if has_over && over == "" {
			strings.write_string(&o.casings, shared.edge_casing(path, "none", end_type, resolved.line))
		}
		strings.write_string(&o.edges, `<g class="diagram-edge diagram-edge-`)
		strings.write_string(&o.edges, kind)
		strings.write_string(&o.edges, classes)
		strings.write_string(&o.edges, `" data-id="`)
		strings.write_string(&o.edges, shared.esc_text(edge.id))
		strings.write_byte(&o.edges, '"')
		if has_over && over != "" {
			strings.write_string(&o.edges, ` stroke="`)
			strings.write_string(&o.edges, over)
			strings.write_byte(&o.edges, '"')
		}
		strings.write_string(&o.edges, resolved.line)
		strings.write_string(&o.edges, `><path d="`)
		strings.write_string(&o.edges, path.d)
		strings.write_byte(&o.edges, '"')
		if thickness == "dotted" {
			strings.write_string(&o.edges, ` stroke-dasharray="3 4"`)
		}
		strings.write_string(&o.edges, "/>")
		strings.write_string(&o.edges, shared.marker(end_type, path.ex, path.ey, path.edx, path.edy, color))
		strings.write_string(&o.edges, "</g>")
		if label.width > 0 {
			strings.write_string(&o.labels, shared.edge_label_svg(edge.id, label, x, y, resolved.text, o.icons))
		}
	}

	loop_seen := make(map[int]int)
	for i in 0 ..< len(cedges) {
		ce := &cedges[i]
		edge := drawn[i]
		label := edge_labels[i]
		end_type := edge.arrow_type_end
		path: shared.Edge_Path
		if ce.src == ce.dst {
			view := views[ce.src]
			k := loop_seen[ce.src] or_else 0
			loop_seen[ce.src] = k + 1
			path = shared.loop_path(
				cnodes[ce.src],
				view.w,
				view.h,
				k,
				flows_sideways(cnodes[:], root_dir, ce.src),
				LOOP,
				shared.marker_trim(end_type),
				ce,
			)
		} else {
			route := slice.clone(ce.route[:])
			shared.inset_route(route, 0, views[ce.src].shape, views[ce.src].w, views[ce.src].h, cnodes[ce.src])
			shared.inset_route(route, len(route) - 3, views[ce.dst].shape, views[ce.dst].w, views[ce.dst].h, cnodes[ce.dst])
			path = shared.route_path(route, edge.curve, 0, shared.marker_trim(end_type))
		}
		put(&o, edge, label, path, ce.label_x, ce.label_y)
	}
	for h, i in held {
		put(&o, h.edge, h.label, held_paths[i], held_labels[2 * i], held_labels[2 * i + 1])
	}

	clusters_text := strings.to_string(clusters)
	edges_text := strings.to_string(o.edges)
	labels_text := strings.to_string(o.labels)
	svg := shared.svg_document(
		"agentflow",
		width,
		height,
		size,
		options,
		{acc_title = db.acc_title.? or_else "", acc_descr = db.acc_descr.? or_else ""},
		strings.concatenate(
			{
				shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
				clusters_text != "" ? concat(`<g class="diagram-clusters">`, clusters_text, "</g>") : "",
				shared.casings_svg(strings.to_string(o.casings)),
				edges_text != "" ? concat(`<g class="diagram-edges" fill="none" stroke="var(--_l)" stroke-linecap="round">`, edges_text, "</g>") : "",
				labels_text != "" ? concat(`<g class="diagram-edge-labels" font-size="`, shared.js_number(edge_size), `">`, labels_text, "</g>") : "",
				`<g class="diagram-nodes">`,
				strings.to_string(nodes_out),
				"</g>",
			},
		),
	)

	return {svg, width, height, links[:]}
}

@(private = "file")
dot :: proc(x, y: f64) -> string {
	return concat("M", shared.num(x - 1.75), ",", shared.num(y), "a1.75,1.75 0 1 0 3.5,0a1.75,1.75 0 1 0 -3.5,0Z")
}
