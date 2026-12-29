// Port of src/diagrams/flowchart/render.ts.
package diagram_flowchart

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
RANK_SEP :: 48
@(private = "file")
GROUP_PAD :: 20
@(private = "file")
LOOP :: 26
@(private = "file")
SHAPE_ATTRS :: ` fill="var(--_s)" stroke="var(--_b)"`
@(private = "file")
LINE_ATTRS :: ` stroke="var(--_b)"`

@(private = "file")
number_option :: proc(section: shared.Config, key: string, fallback: f64) -> f64 {
	value, _ := shared.yaml_get(section, key)
	n, ok := value.(f64)
	return ok && n > 0 ? layout.js_min(n, 2000) : fallback
}

// A diagram type that is a flowchart with a different layout, which may draw its top-level groups itself.
//
// The upstream's object of methods: procedures, and the data they share. `draw_group` and
// `filled_box` are nil where the upstream leaves them out.
Flow_Variant :: struct {
	type:       string,
	prepare:    proc(data: rawptr, graph: ^Flow_Graph),
	layout:     Flow_Variant_Layout,
	draw_group: Flow_Variant_Draw_Group,
	// The part of a drawGroup group that takes its fill, as [left, top, right, bottom].
	filled_box: Flow_Variant_Filled_Box,
	data:       rawptr,
}

Flow_Variant_Layout :: #type proc(
	data: rawptr,
	nodes: []layout.CNode,
	edges: []layout.CEdge,
	dir: layout.Dir,
	opt: layout.Layered_Options,
	tight: bool,
) -> layout.Compound_Result

Flow_Variant_Draw_Group :: #type proc(
	data: rawptr,
	c: layout.CNode,
	label: shared.Label,
	style: shared.Resolved_Style,
	classes: string,
	id: string,
	dir: layout.Dir,
	icons: Maybe(shared.Icon_Resolver),
) -> string

Flow_Variant_Filled_Box :: #type proc(data: rawptr, c: layout.CNode, dir: layout.Dir) -> [4]f64

@(private = "file")
asset_size :: proc(value: Maybe(f64), fallback: f64) -> f64 {
	v, ok := value.?
	return ok && v > 0 && v <= 4000 ? v : fallback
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

// What the upstream's closures `fitted` and `draw` share.
@(private = "file")
Draw_Args :: struct {
	db:      ^Flow_Db,
	config:  shared.Config,
	options: shared.Render_Options,
	variant: ^Flow_Variant,
	down:    bool,
}

render_flowchart :: proc(
	db: ^Flow_Db,
	config: shared.Config,
	options: shared.Render_Options,
	variant: ^Flow_Variant = nil,
) -> (
	shared.Rendered,
	^shared.Error,
) {
	tightened :: proc(data: rawptr, tight: bool) -> (shared.Rendered, ^shared.Error) {
		a := (^Draw_Args)(data)
		return draw(a.db, a.config, a.options, a.variant, a.down, tight), nil
	}
	fitted :: proc(data: rawptr, down: bool) -> (shared.Rendered, ^shared.Error) {
		a := (^Draw_Args)(data)
		args := a^
		args.down = down
		return common.tighten(args.options, tightened, &args)
	}
	args := Draw_Args{db, config, options, variant, false}
	if common.runs_across(db.direction) {
		return common.turn_to_fit(options, fitted, &args)
	}
	return fitted(&args, false)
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

// `turned` draws a flowchart that runs across as one that runs down. `tight` sets nodes closer together.
@(private = "file")
draw :: proc(
	db: ^Flow_Db,
	config: shared.Config,
	options: shared.Render_Options,
	variant: ^Flow_Variant,
	turned: bool,
	tight: bool,
) -> shared.Rendered {
	group_pad: f64 = tight ? 12 : GROUP_PAD
	own: shared.Yaml_Value
	if variant != nil {
		own, _ = shared.yaml_get(config, variant.type)
	}
	// A `config.flowchart` that is not an object has none of the keys that are read here: nil.
	flow, is_own := shared.yaml_record(own)
	if !is_own {
		section, _ := shared.yaml_get(config, "flowchart")
		flow, _ = shared.yaml_record(section)
	}
	curve_value, _ := shared.yaml_get(flow, "curve")
	curve_name, curve_is_string := curve_value.(string)
	graph := build_flow_graph(db, curve_is_string ? Maybe(string)(curve_name) : nil)
	if variant != nil {
		variant.prepare(variant.data, &graph)
	}
	size := options.font_size.? or_else 16
	edge_size := shared.js_round(size * 0.875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	wrap_width := layout.js_min(number_option(flow, "wrappingWidth", 200), variant != nil && tight ? 100 : math.INF_F64)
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
		view: Node_View
		c: layout.CNode
		if node.is_group {
			label := shared.layout_label(
				node.label.? or_else "",
				markdown,
				measurer,
				font_size,
				variant != nil && tight ? layout.js_max(80, common.title_room(options) / 2) : 4000,
				text_style,
			)
			view = {&node, style, label, "group", 0, 0, 0, 0}
			c = layout.cnode(0, 0)
			c.is_group = true
			if dir, ok := node.dir.?; ok && dir != "" {
				c.dir = layout.direction(dir)
			}
			c.pad_x = group_pad
			c.pad_top = label.height > 0 ? label.height + 16 : GROUP_PAD
			c.pad_bottom = group_pad
			c.min_w = label.width + 2 * group_pad - 12
		} else {
			shape := canonical_shape(node.shape)
			text := truthy(node.img) || truthy(node.icon) || shared.shape_has_label(shape) ? node.label.? or_else "" : ""
			label := shared.layout_label(text, markdown, measurer, font_size, wrap_width, text_style)
			w, h, dy: f64
			if truthy(node.img) || truthy(node.icon) {
				box: f64 = truthy(node.img) ? 80 : 48
				aw := asset_size(node.asset_width, box)
				ah := asset_size(node.asset_height, box)
				w = layout.js_max(aw, label.width + 8)
				h = ah + (label.height > 0 ? label.height + 6 : 0)
				dy = (node.pos.? or_else "") == "t" ? -ah / 2 : ah / 2
				if label.height == 0 {
					dy = 0
				}
			} else {
				s := shared.shape_size(shape, label.width, label.height)
				w = s.w
				h = s.h
				dy = s.dy
			}
			view = {&node, style, label, shape, w, h, dy, 0}
			c = layout.cnode(w, h)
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
	ends := make([][2]int, len(graph.edges))
	for edge, i in graph.edges {
		ends[i] = {index[edge.start] or_else -1, index[edge.end] or_else -1}
	}
	layout.inherit_crossed_directions(cnodes[:], ends)

	root_dir := turned ? layout.Dir.TB : layout.direction(db.direction.? or_else "")
	flows_sideways :: proc(cnodes: []layout.CNode, root_dir: layout.Dir, i: int) -> bool {
		dir: Maybe(layout.Dir)
		for p, hops := cnodes[i].parent, 0; p >= 0 && dir == nil && hops < 10000; p, hops = cnodes[p].parent, hops + 1 {
			dir = cnodes[p].dir
		}
		d := dir.? or_else root_dir
		return d == .LR || d == .RL
	}
	// The edges on one side of a node spread along it; a picture or an icon keeps them at its middle.
	for view, i in views {
		if view.node.is_group {
			cnodes[i].span = math.INF_F64
		} else if !truthy(view.node.img) && !truthy(view.node.icon) {
			cnodes[i].span = shared.shape_span(view.shape, view.w, view.h, flows_sideways(cnodes[:], root_dir, i))
		}
	}

	cedges := make([dynamic]layout.CEdge, 0, len(graph.edges))
	edge_labels := make([dynamic]shared.Label, 0, len(graph.edges))
	drawn := make([dynamic]^Graph_Edge, 0, len(graph.edges))
	for &edge in graph.edges {
		src, has_src := index[edge.start]
		dst, has_dst := index[edge.end]
		if !has_src || !has_dst {
			continue
		}
		label := shared.layout_label(edge.label, edge.label_type == .Markdown, measurer, edge_size, wrap_width)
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

	layout_options := layout.Layered_Options {
		node_sep  = number_option(flow, "nodeSpacing", NODE_SEP) * (tight ? 0.5 : 1),
		edge_sep  = EDGE_SEP,
		rank_sep  = number_option(flow, "rankSpacing", RANK_SEP) * (tight ? 0.75 : 1),
		port_sep  = 20,
		tracks    = curve_is_string && strings.has_prefix(curve_name, "step"),
		straight  = curve_is_string && curve_name == "linear",
		head_room = shared.marker_trim("arrow_point"),
	}
	laid :=
		variant != nil \
		? variant.layout(variant.data, cnodes[:], cedges[:], root_dir, layout_options, tight) \
		: layout.compound_layout(cnodes[:], cedges[:], root_dir, layout_options)

	title := shared.title_label(db.title.? or_else "", measurer, size, tight ? common.title_room(options) : 4000)
	title_height := title.height > 0 ? title.height + 12 : 0
	inner_width := layout.js_max(laid.width, title.width)
	ox := pad + (inner_width - laid.width) / 2
	oy := pad + title_height
	layout.shift_layout(cnodes[:], cedges[:], ox, oy)
	width := math.ceil(inner_width + 2 * pad)
	height := math.ceil(laid.height + title_height + 2 * pad)
	links := make([dynamic]shared.Link_Info)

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
	}

	clusters := strings.builder_make()
	struck_titles := strings.builder_make()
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
		if c.is_group && variant != nil && variant.draw_group != nil && c.parent < 0 {
			if shared.paints(view.style.shape) && variant.filled_box != nil {
				append(&fills, shared.Fill{box = variant.filled_box(variant.data, c, root_dir), shape = view.style.shape})
			}
			strings.write_string(&clusters, variant.draw_group(variant.data, c, view.label, view.style, classes, id, root_dir, icons))
			continue
		}
		if c.is_group {
			if shared.paints(view.style.shape) {
				append(&fills, shared.Fill{box = {x - c.w / 2, y - c.h / 2, x + c.w / 2, y + c.h / 2}, shape = view.style.shape})
			}
			title_x := shared.cluster_title_x(c, view.label.width, crossings, group_pad)
			title_y := y - c.h / 2 + 8 + view.label.height / 2
			struck := shared.title_crossed(c, view.label.width, title_x, crossings)
			// A title drawn over the edges sits on a halo in the theme's colors.
			title_attrs := strings.concatenate(
				{
					` class="diagram-cluster-label"`,
					struck ? ` fill="var(--_m)"` : shared.ink_fill(view.style, "var(--_m)"),
					view.style.text,
				},
			)
			if struck {
				strings.write_string(
					&struck_titles,
					shared.struck_title(view.label, title_x, title_y, title_attrs, id, cnodes[:], i, icons),
				)
			}
			strings.write_string(&clusters, `<g class="diagram-cluster`)
			strings.write_string(&clusters, classes)
			strings.write_string(&clusters, `" data-id="`)
			strings.write_string(&clusters, id)
			strings.write_string(&clusters, `">`)
			strings.write_string(&clusters, `<rect x="`)
			strings.write_string(&clusters, shared.num(x - c.w / 2))
			strings.write_string(&clusters, `" y="`)
			strings.write_string(&clusters, shared.num(y - c.h / 2))
			strings.write_string(&clusters, `" width="`)
			strings.write_string(&clusters, shared.num(c.w))
			strings.write_string(&clusters, `" height="`)
			strings.write_string(&clusters, shared.num(c.h))
			strings.write_string(&clusters, `" fill="var(--_a)"`)
			strings.write_string(&clusters, shared.sets_fill(view.style.shape) ? "" : ` fill-opacity="0.5"`)
			strings.write_string(&clusters, ` stroke="var(--_b)"`)
			strings.write_string(&clusters, shared.rounded(view.style.shape))
			strings.write_string(&clusters, "/>")
			if !struck {
				strings.write_string(&clusters, shared.label_svg(view.label, title_x, title_y, title_attrs, icons))
			}
			strings.write_string(&clusters, "</g>")
			continue
		}

		w := view.w
		h := view.h
		inner: string
		ink := ""
		if img, ok := node.img.?; ok && img != "" {
			aw := asset_size(node.asset_width, 80)
			ah := asset_size(node.asset_height, 80)
			top := view.label.height > 0 ? ((node.pos.? or_else "") == "t" ? h / 2 - ah : -h / 2) : -ah / 2
			src, allowed := shared.image_url(shared.safe_url(img), options)
			inner =
				!allowed \
				? "" \
				: strings.concatenate(
					{
						`<image href="`,
						shared.esc(src),
						`" x="`,
						shared.num(-aw / 2),
						`" y="`,
						shared.num(top),
						`" width="`,
						shared.num(aw),
						`" height="`,
						shared.num(ah),
						`" preserveAspectRatio="`,
						(node.constraint.? or_else "") == "on" ? "xMidYMid meet" : "none",
						`"/>`,
					},
				)
		} else if icon, has_icon := node.icon.?; has_icon && icon != "" {
			box := asset_size(node.asset_height, 48)
			top := view.label.height > 0 ? ((node.pos.? or_else "") == "t" ? h / 2 - box : -h / 2) : -box / 2
			frame: string
			if node.shape == "icon" {
				frame = ""
			} else if node.shape == "iconCircle" {
				frame = strings.concatenate(
					{`<circle cy="`, shared.num(top + box / 2), `" r="`, shared.num(box / 2), `"`, SHAPE_ATTRS, view.style.shape, "/>"},
				)
			} else {
				frame = strings.concatenate(
					{
						`<rect x="`,
						shared.num(-box / 2),
						`" y="`,
						shared.num(top),
						`" width="`,
						shared.num(box),
						`" height="`,
						shared.num(box),
						`" rx="`,
						node.shape == "iconRounded" ? "8" : "0",
						`"`,
						SHAPE_ATTRS,
						view.style.shape,
						"/>",
					},
				)
			}
			glyph := box * 0.6
			markup := ""
			if resolver, has := icons.?; has {
				markup = resolver.resolve(resolver.data, icon) or_else ""
			}
			inner = strings.concatenate(
				{
					frame,
					`<svg class="diagram-icon" data-icon="`,
					shared.esc_text(icon),
					`" x="`,
					shared.num(-glyph / 2),
					`" y="`,
					shared.num(top + (box - glyph) / 2),
					`" width="`,
					shared.num(glyph),
					`" height="`,
					shared.num(glyph),
					`" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">`,
					markup,
					"</svg>",
				},
			)
		} else {
			inner = shared.draw_shape(
				view.shape,
				w,
				h,
				strings.concatenate({SHAPE_ATTRS, view.style.shape}),
				strings.concatenate({LINE_ATTRS, view.style.line}),
			)
			if shared.shape_filled(view.shape) {
				ink = shared.ink_fill(view.style)
			}
		}

		text := shared.label_svg(view.label, 0, view.dy, strings.concatenate({` class="diagram-label"`, ink, view.style.text}), icons)
		// / internal-link(?: |$)/.test(classes + ' ')
		internal := strings.contains(classes, " internal-link ") || strings.has_suffix(classes, " internal-link")
		if label, has_label := node.label.?; internal && has_label && label != "" && (options.links.? or_else true) != false {
			// The label is a note name, but it still ends up in an href, so it gets the same check as a URL.
			name := shared.decode_entities(label)
			safe := shared.internal_link(name, options)
			target := shared.esc(name)
			text = strings.concatenate(
				{
					`<a class="internal-link"`,
					safe ? strings.concatenate({` href="`, target, `"`, shared.rel_attr(options)}) : "",
					` data-href="`,
					target,
					`">`,
					text,
					"</a>",
				},
			)
			append(&links, shared.Link_Info{id = node.id, href = name, internal = true})
		}
		body := strings.concatenate({inner, text})
		if tooltip, ok := node.tooltip.?; ok && tooltip != "" {
			body = strings.concatenate({"<title>", shared.esc_text(tooltip), "</title>", body})
		}
		if link, ok := node.link.?; ok && link != "" {
			target := ""
			if t, has := node.link_target.?; has && t != "" {
				target = strings.concatenate({` target="`, shared.esc(t), `"`})
			}
			body = shared.linked(body, link, node.id, &links, options, target)
		}
		strings.write_string(&nodes_out, `<g class="diagram-node diagram-shape-`)
		strings.write_string(&nodes_out, view.shape)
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

	reach := shared.side_reach()
	for i in 0 ..< len(cedges) {
		ce := &cedges[i]
		if ce.src == ce.dst || (drawn[i].thickness.? or_else "") == "invisible" || len(ce.route) < 6 {
			continue
		}
		shared.side_reach_add(&reach, ce.src, shared.end_side(ce.route[:], 0, cnodes[ce.src]), drawn[i].arrow_type_start)
		shared.side_reach_add(&reach, ce.dst, shared.end_side(ce.route[:], len(ce.route) - 3, cnodes[ce.dst]), drawn[i].arrow_type_end)
	}

	casings := strings.builder_make()
	edges_out := strings.builder_make()
	labels_out := strings.builder_make()
	loop_seen := make(map[int]int)
	for i in 0 ..< len(cedges) {
		ce := &cedges[i]
		edge := drawn[i]
		label := edge_labels[i]
		style: Maybe(shared.Resolved_Style)
		if len(edge.style) > 0 || len(edge.css_compiled_styles) > 0 {
			style = shared.resolve_style(slice.concatenate([][]string{edge.css_compiled_styles, edge.style}))
		}
		resolved := style.? or_else {}
		thickness := edge.thickness.? or_else ""
		if thickness != "invisible" {
			start_type := edge.arrow_type_start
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
				leaves := shared.side_reach_of(reach, ce.src, shared.end_side(route, 0, cnodes[ce.src]))
				arrives := shared.side_reach_of(reach, ce.dst, shared.end_side(route, len(route) - 3, cnodes[ce.dst]))
				shared.inset_route(route, 0, views[ce.src].shape, views[ce.src].w, views[ce.src].h, cnodes[ce.src])
				shared.inset_route(route, len(route) - 3, views[ce.dst].shape, views[ce.dst].w, views[ce.dst].h, cnodes[ce.dst])
				path = shared.route_path(route, edge.curve, shared.marker_trim(start_type), shared.marker_trim(end_type), leaves, arrives)
			}
			tips := [4]f64{path.sx, path.sy, path.ex, path.ey}
			over, has_over := shared.over_fills(path.d, tips[:], fills[:], resolved.line, path.tokens).?
			color: string
			if has_over && over != "" {
				color = over
			} else if stroke, ok := resolved.stroke.?; ok && stroke != "" {
				color = shared.esc(stroke)
			} else {
				color = "var(--_l)"
			}
			attrs := ""
			if thickness == "thick" {
				attrs = ` stroke-width="2.5"`
			} else if thickness == "dotted" {
				attrs = ` stroke-dasharray="3 4"`
			}
			classes := shared.class_names(plain_edge_classes(edge.classes))
			if has_over && over == "" {
				strings.write_string(&casings, shared.edge_casing(path, start_type, end_type, resolved.line, thickness == "thick"))
			}
			strings.write_string(&edges_out, `<g class="diagram-edge`)
			strings.write_string(&edges_out, classes)
			strings.write_string(&edges_out, `" data-id="`)
			strings.write_string(&edges_out, shared.esc_text(edge.id))
			strings.write_byte(&edges_out, '"')
			if has_over && over != "" {
				strings.write_string(&edges_out, ` stroke="`)
				strings.write_string(&edges_out, over)
				strings.write_byte(&edges_out, '"')
			}
			strings.write_string(&edges_out, resolved.line)
			strings.write_string(&edges_out, `><path d="`)
			strings.write_string(&edges_out, path.d)
			strings.write_byte(&edges_out, '"')
			strings.write_string(&edges_out, attrs)
			strings.write_string(&edges_out, "/>")
			strings.write_string(&edges_out, shared.marker(start_type, path.sx, path.sy, path.sdx, path.sdy, color))
			strings.write_string(&edges_out, shared.marker(end_type, path.ex, path.ey, path.edx, path.edy, color))
			strings.write_string(&edges_out, "</g>")
		}
		if label.width > 0 {
			x := ce.label_x
			y := ce.label_y
			strings.write_string(&labels_out, shared.edge_label_svg(edge.id, label, x, y, resolved.text, icons))
		}
	}

	clusters_text := strings.to_string(clusters)
	edges_text := strings.to_string(edges_out)
	struck_text := strings.to_string(struck_titles)
	labels_text := strings.to_string(labels_out)
	svg := shared.svg_document(
		variant != nil ? variant.type : "flowchart",
		width,
		height,
		size,
		options,
		{acc_title = db.acc_title.? or_else "", acc_descr = db.acc_descr.? or_else ""},
		strings.concatenate(
			{
				shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
				clusters_text != "" ? strings.concatenate({`<g class="diagram-clusters">`, clusters_text, "</g>"}) : "",
				shared.casings_svg(strings.to_string(casings)),
				edges_text != "" ? strings.concatenate({`<g class="diagram-edges" fill="none" stroke="var(--_l)" stroke-linecap="round">`, edges_text, "</g>"}) : "",
				struck_text != "" ? strings.concatenate({`<g class="diagram-cluster-titles">`, struck_text, "</g>"}) : "",
				labels_text != "" ? strings.concatenate({`<g class="diagram-edge-labels" font-size="`, shared.js_number(edge_size), `">`, labels_text, "</g>"}) : "",
				`<g class="diagram-nodes">`,
				strings.to_string(nodes_out),
				"</g>",
			},
		),
	)

	return {svg, width, height, links[:]}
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
