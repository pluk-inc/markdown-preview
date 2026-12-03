// Port of src/diagrams/er/render.ts.
package diagram_er

import "core:math"
import "core:slice"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

@(private = "file")
NODE_SEP :: 48
@(private = "file")
EDGE_SEP :: 20
@(private = "file")
RANK_SEP :: 64
@(private = "file")
GROUP_PAD :: 20
@(private = "file")
LOOP :: 28
@(private = "file")
LOOP_BAND :: 38
@(private = "file")
MIN_WIDTH :: 96
@(private = "file")
BOX_PAD_X :: 18
@(private = "file")
BOX_PAD_Y :: 12
@(private = "file")
HEAD_PAD_Y :: 9
@(private = "file")
CELL_PAD_X :: 12
@(private = "file")
CELL_GAP :: 16
@(private = "file")
ROW_PAD :: 9.0
@(private = "file")
COMMENT_WRAP :: 260
@(private = "file")
NO_WRAP :: 1e6
@(private = "file")
PORT_GAP :: 18
@(private = "file")
PORT_MARGIN :: 14
@(private = "file")
BOX_ATTRS :: ` fill="var(--_s)" stroke="var(--_b)"`

@(private = "file")
number_option :: proc(config: shared.Config, key: string, fallback: f64) -> f64 {
	section, _ := shared.yaml_get(config, "er")
	er, _ := shared.yaml_record(section)
	value, _ := shared.yaml_get(er, key)
	n, ok := value.(f64)
	return ok && n > 0 ? layout.js_min(n, 2000) : fallback
}

// Type, name, keys, comment.
@(private = "file")
Cells :: [4]shared.Label

@(private = "file")
Row :: struct {
	cells: Cells,
	h:     f64,
}

@(private = "file")
Node_View :: struct {
	node:     ^Er_Graph_Node,
	style:    shared.Resolved_Style,
	label:    shared.Label,
	w:        f64,
	h:        f64,
	head_h:   f64,
	rows:     [dynamic]Row,
	// Left edge of each column, measured from the left edge of the box.
	cols:     [dynamic]f64,
	row_size: f64,
	key_size: f64,
	mono:     shared.Style,
	// Whether self-relationships loop out of the bottom side rather than the right.
	below:    bool,
}

// A relationship from an entity to itself, with the stretch of the side it loops out of.
@(private = "file")
Loop :: struct {
	label: shared.Label,
	band:  f64,
	at:    f64,
}

// Writes a measured label starting at x, with the baseline of its first line at y.
@(private = "file")
text_left :: proc(
	label: shared.Label,
	x: f64,
	y: f64,
	attrs: string,
	icons: Maybe(shared.Icon_Resolver),
	mono := shared.Style{},
) -> string {
	y := y
	lines := label.lines
	if len(lines) == 0 {
		return ""
	}
	// The short form collapses repeated spaces in monospace text.
	if len(lines) == 1 && len(lines[0]) == 1 {
		only := lines[0][0]
		if only.icon == nil && only.math == nil && only.style == mono && !(mono != {} && strings.contains(only.text, "  ")) {
			return strings.concatenate(
				{"<text", shared.text_style(attrs, mono), ` x="`, shared.num(x), `" y="`, shared.num(y), `">`, shared.esc(only.text), "</text>"},
			)
		}
	}
	common_style := shared.shared_style(label)
	shift := label.size * 0.35
	top := y - shift - label.line_height / 2
	body := strings.builder_make()
	extra := strings.builder_make()
	for line, i in lines {
		middle := top + shared.line_middle(label, i)
		if shared.has_math(line) {
			strings.write_string(&extra, shared.label_svg(shared.label_line(label, i), x + label.widths[i] / 2, middle, attrs, icons))
			continue
		}
		y = middle + shift
		has_icon := false
		for span in line {
			if span.icon != nil {
				has_icon = true
			}
		}
		sx := x
		placed := false
		for span in line {
			if icon, ok := span.icon.?; ok {
				side := label.size * 1.1
				markup := ""
				if resolver, has := icons.?; has {
					markup = resolver.resolve(resolver.data, icon) or_else ""
				}
				strings.write_string(&extra, `<svg class="diagram-icon" data-icon="`)
				strings.write_string(&extra, shared.esc_text(icon))
				strings.write_string(&extra, `" x="`)
				strings.write_string(&extra, shared.num(sx))
				strings.write_string(&extra, `" y="`)
				strings.write_string(&extra, shared.num(y - label.size * 0.35 - side / 2))
				strings.write_string(&extra, `" width="`)
				strings.write_string(&extra, shared.num(side))
				strings.write_string(&extra, `" height="`)
				strings.write_string(&extra, shared.num(side))
				strings.write_string(
					&extra,
					`" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">`,
				)
				strings.write_string(&extra, markup)
				strings.write_string(&extra, "</svg>")
			} else if span.text != "" {
				strings.write_string(&body, "<tspan")
				if has_icon || !placed {
					strings.write_string(&body, ` x="`)
					strings.write_string(&body, shared.num(sx))
					strings.write_string(&body, `" y="`)
					strings.write_string(&body, shared.num(y))
					strings.write_byte(&body, '"')
				}
				strings.write_string(&body, shared.span_style(span.style - common_style))
				strings.write_byte(&body, '>')
				strings.write_string(&body, shared.esc(span.text))
				strings.write_string(&body, "</tspan>")
				placed = true
			}
			sx += span.width
		}
	}
	return strings.concatenate(
		{"<text", shared.text_style(attrs, common_style), ` xml:space="preserve">`, strings.to_string(body), "</text>", strings.to_string(extra)},
	)
}

// Mermaid reads `~` pairs as angle brackets. They are written as entities so the label parser
// does not take `<int>` for a tag.
@(private = "file")
cell_text :: proc(raw: string) -> string {
	converted := common.parse_generic_types(raw)
	if converted == raw {
		return raw
	}
	// converted.replace(/</g, '&lt;').replace(/>/g, '&gt;')
	lt, _ := strings.replace_all(converted, "<", "&lt;")
	gt, _ := strings.replace_all(lt, ">", "&gt;")
	return gt
}

// What the upstream's closure `draw` captures.
@(private = "file")
Draw_Args :: struct {
	db:      ^Er_Db,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_er :: proc(db: ^Er_Db, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	if err := check_style_copies(db); err != nil {
		return {}, err
	}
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

// The direction of the level a node is laid out in: its nearest subgraph that sets one, or the diagram's.
@(private = "file")
horizontal :: proc(graph: ^Er_Graph, index: map[string]int, db: ^Er_Db, i: int) -> bool {
	at := i
	// Subgraphs can name each other as members, so the walk up is bounded.
	for _ in 0 ..< len(graph.nodes) {
		parent, has_parent := graph.nodes[at].parent_id.?
		if !has_parent {
			break
		}
		up, found := index[parent]
		if !found {
			break
		}
		if dir, ok := graph.nodes[up].dir.?; ok && dir != "" {
			return dir == "LR" || dir == "RL"
		}
		at = up
	}
	return db.direction == "LR" || db.direction == "RL"
}

// `turned` draws a diagram that runs across as one that runs down.
@(private = "file")
draw :: proc(db: ^Er_Db, config: shared.Config, options: shared.Render_Options, turned: bool) -> shared.Rendered {
	graph := build_er_graph(db)
	monospaced := false
	if parts, ok := options.monospace.?; ok {
		monospaced = .Attributes in parts
	}
	size := options.font_size.? or_else 16
	small_size := shared.js_round(size * 0.875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	icons := options.icons

	index := make(map[string]int)
	views := make([dynamic]Node_View, 0, len(graph.nodes))
	cnodes := make([dynamic]layout.CNode, 0, len(graph.nodes))
	for node, i in graph.nodes {
		index[node.id] = i
	}

	cedges := make([dynamic]layout.CEdge, 0, len(graph.edges))
	edge_labels := make([dynamic]shared.Label, 0, len(graph.edges))
	drawn := make([dynamic]^Er_Graph_Edge, 0, len(graph.edges))
	// A `Map` of the loops of each node: the keys in the order they were added.
	loops := make(map[int][dynamic]^Loop)
	loop_keys := make([dynamic]int)
	loop_of := make([dynamic]^Loop, 0, len(graph.edges))
	for &edge in graph.edges {
		src, has_src := index[edge.start]
		dst, has_dst := index[edge.end]
		if !has_src || !has_dst {
			continue
		}
		label := shared.layout_label(edge.label, true, measurer, small_size, 200)
		loop: ^Loop
		if src == dst {
			loop = new_clone(Loop{label = label})
			if list, ok := &loops[src]; ok {
				append(list, loop)
			} else {
				list := make([dynamic]^Loop)
				append(&list, loop)
				loops[src] = list
				append(&loop_keys, src)
			}
		}
		append(&loop_of, loop)
		append(&drawn, &edge)
		append(&edge_labels, label)
		append(
			&cedges,
			layout.CEdge {
				src = src,
				dst = dst,
				minlen = 1,
				label_w = label.width > 0 ? label.width + 12 : 0,
				label_h = label.height > 0 ? label.height + 4 : 0,
				route = make([dynamic]f64),
				label_x = 0,
				label_y = 0,
			},
		)
	}

	for i in 0 ..< len(graph.nodes) {
		node := &graph.nodes[i]
		declarations := node.css_compiled_styles
		if len(node.css_styles) > 0 {
			declarations = slice.concatenate([][]string{node.css_compiled_styles, node.css_styles})
		}
		style := shared.resolve_style(declarations)
		base: shared.Style
		if style.bold {
			base += {.Bold}
		}
		if style.italic {
			base += {.Italic}
		}
		mono: shared.Style = monospaced && !shared.sets_property(style.text, "font-family") ? {.Mono} : {}
		name_size := style.font_size.? or_else size
		row_size := style.font_size.? or_else small_size
		key_size := style.font_size.? or_else shared.js_round(size * 0.75)
		label :=
			node.is_group \
			? shared.layout_label(node.label, true, measurer, name_size, 4000, base) \
			: shared.layout_label(node.alias != "" ? node.alias : node.label, true, measurer, name_size, 240, base)
		own := loops[i][:] if i in loops else nil
		// Loops leave by a side the layout keeps free of other edges: the right when ranks run down,
		// the bottom when they run across.
		below := len(own) > 0 && !node.is_group && horizontal(&graph, index, db, i)
		view := Node_View {
			node     = node,
			style    = style,
			label    = label,
			rows     = make([dynamic]Row),
			cols     = make([dynamic]f64),
			row_size = row_size,
			key_size = key_size,
			mono     = mono,
			below    = below,
		}
		reach: f64 = 0
		bands: f64 = 0
		for loop in own {
			loop.band = layout.js_max(LOOP_BAND, below ? loop.label.width + 12 : loop.label.height + 6)
			bands += loop.band
			reach = layout.js_max(reach, below ? loop.label.height : loop.label.width)
		}
		min_w := layout.js_max(MIN_WIDTH, below ? bands + 8 : 0)
		c: layout.CNode
		if node.is_group {
			c = layout.cnode(0, 0)
			c.is_group = true
			if dir, ok := node.dir.?; ok && dir != "" {
				c.dir = layout.direction(dir)
			}
			c.pad_x = GROUP_PAD
			c.pad_top = view.label.height > 0 ? view.label.height + 16 : GROUP_PAD
			c.pad_bottom = GROUP_PAD
			c.min_w = layout.js_max(view.label.width + 2 * GROUP_PAD - 12, MIN_WIDTH)
		} else {
			name_h := layout.js_max(label.height, shared.js_round(name_size * 1.5))
			if len(node.attributes) == 0 {
				view.w = layout.js_max(label.width + 2 * BOX_PAD_X, min_w)
				view.h = layout.js_max(name_h + 2 * BOX_PAD_Y, below ? 0 : bands + 8)
			} else {
				row_line := shared.js_round(row_size * 1.5)
				widths := [4]f64{0, 0, 0, 0}
				for attribute in node.attributes {
					cells := Cells {
						shared.layout_label(cell_text(attribute.type), true, measurer, row_size, NO_WRAP, base + mono),
						shared.layout_label(cell_text(attribute.name), true, measurer, row_size, NO_WRAP, base + mono),
						shared.layout_label(strings.join(attribute.keys, ", "), false, measurer, key_size, NO_WRAP, base + mono),
						shared.layout_label(cell_text(attribute.comment), true, measurer, row_size, COMMENT_WRAP, base),
					}
					h := row_line
					for k in 0 ..< 4 {
						if cells[k].width > widths[k] {
							widths[k] = cells[k].width
						}
						if cells[k].height > h {
							h = cells[k].height
						}
					}
					append(&view.rows, Row{cells, h + ROW_PAD})
					view.h += h + ROW_PAD
				}
				columns := 0
				inner: f64 = 0
				for w in widths {
					if w == 0 {
						continue
					}
					inner += w + (columns > 0 ? CELL_GAP : 0)
					columns += 1
				}
				view.w = layout.js_max(layout.js_max(inner + 2 * CELL_PAD_X, label.width + 2 * BOX_PAD_X), min_w)
				// A box wider than its table shares the spare width between the columns.
				spare := columns > 0 ? (view.w - inner - 2 * CELL_PAD_X) / f64(columns) : 0
				x: f64 = CELL_PAD_X
				for w in widths {
					append(&view.cols, x)
					if w > 0 {
						x += w + spare + CELL_GAP
					}
				}
				view.head_h = name_h + 2 * HEAD_PAD_Y
				view.h += view.head_h
			}
			// The layout keeps a node centered in its box, so room for loops is added on both sides.
			room := len(own) > 0 ? 2 * (MARKER_LENGTH + LOOP * 0.75 + 10 + reach) : 0
			c = below ? layout.cnode(view.w, view.h + room) : layout.cnode(view.w + room, view.h)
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

	laid := layout.compound_layout(
		cnodes[:],
		cedges[:],
		turned ? .TB : layout.direction(db.direction),
		{node_sep = number_option(config, "nodeSpacing", NODE_SEP), edge_sep = EDGE_SEP, rank_sep = number_option(config, "rankSpacing", RANK_SEP), port_sep = 24},
	)

	spread_ends(cedges[:], cnodes[:], views[:])

	// A subgraph gets its size from the layout, so its loops hang outside it and may widen the diagram.
	layout_width := laid.width
	for i in loop_keys {
		c := cnodes[i]
		if !c.is_group {
			continue
		}
		reach: f64 = 0
		for loop in loops[i] {
			reach = layout.js_max(reach, loop.label.width)
		}
		layout_width = layout.js_max(layout_width, c.x + c.w / 2 + MARKER_LENGTH + LOOP * 0.75 + 10 + reach)
	}

	title := shared.title_label(db.title.? or_else "", measurer, size, 4000)
	title_height := title.height > 0 ? title.height + 12 : 0
	inner_width := layout.js_max(layout_width, title.width)
	ox := pad + (inner_width - layout_width) / 2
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
	fills := make([dynamic]shared.Fill)
	nodes_out := strings.builder_make()
	for i in 0 ..< len(views) {
		view := &views[i]
		c := cnodes[i]
		node := view.node
		classes := shared.class_names(drop_default(node.css_classes))
		if c.is_group {
			view.w = c.w
			view.h = c.h
			x := c.x - c.w / 2
			y := c.y - c.h / 2
			title_x := shared.cluster_title_x(c, view.label.width, crossings, GROUP_PAD)
			if shared.paints(view.style.shape) {
				append(&fills, shared.Fill{box = {x, y, x + c.w, y + c.h}, shape = view.style.shape})
			}
			strings.write_string(&clusters, `<g class="diagram-cluster`)
			strings.write_string(&clusters, classes)
			strings.write_string(&clusters, `" data-id="`)
			strings.write_string(&clusters, shared.esc_text(node.id))
			strings.write_string(&clusters, `">`)
			strings.write_string(&clusters, `<rect x="`)
			strings.write_string(&clusters, shared.num(x))
			strings.write_string(&clusters, `" y="`)
			strings.write_string(&clusters, shared.num(y))
			strings.write_string(&clusters, `" width="`)
			strings.write_string(&clusters, shared.num(c.w))
			strings.write_string(&clusters, `" height="`)
			strings.write_string(&clusters, shared.num(c.h))
			strings.write_string(&clusters, `" fill="var(--_a)"`)
			strings.write_string(&clusters, shared.sets_fill(view.style.shape) ? "" : ` fill-opacity="0.5"`)
			strings.write_string(&clusters, ` stroke="var(--_b)"`)
			strings.write_string(&clusters, shared.rounded(view.style.shape))
			strings.write_string(&clusters, "/>")
			strings.write_string(
				&clusters,
				shared.label_svg(
					view.label,
					title_x,
					y + 8 + view.label.height / 2,
					strings.concatenate({` class="diagram-cluster-label"`, shared.ink_fill(view.style, "var(--_m)"), view.style.text}),
					icons,
				),
			)
			strings.write_string(&clusters, "</g>")
			continue
		}

		w := view.w
		h := view.h
		x0 := -w / 2
		y0 := -h / 2
		text := view.style.text
		color := shared.ink_fill(view.style)
		muted := color != "" ? color : ` fill="var(--_m)"`
		shape := strings.concatenate({`x="`, shared.num(x0), `" y="`, shared.num(y0), `" width="`, shared.num(w), `" height="`, shared.num(h), `"`})
		name := shared.label_svg(
			view.label,
			0,
			len(view.rows) > 0 ? y0 + view.head_h / 2 : 0,
			strings.concatenate({` class="diagram-label"`, color, text}),
			icons,
		)
		display := shared.decode_entities(node.alias != "" ? node.alias : node.label)
		// / internal-link(?: |$)/.test(classes + ' ')
		internal := strings.contains(classes, " internal-link ") || strings.has_suffix(classes, " internal-link")
		if internal && name != "" && (options.links.? or_else true) != false {
			// The name ends up in an href, so it gets the same check as a URL.
			safe := shared.internal_link(display, options)
			target := shared.esc(display)
			name = strings.concatenate(
				{
					`<a class="internal-link"`,
					safe ? strings.concatenate({` href="`, target, `"`, shared.rel_attr(options)}) : "",
					` data-href="`,
					target,
					`">`,
					name,
					"</a>",
				},
			)
			append(&links, shared.Link_Info{id = node.label, href = display, internal = true})
		}

		body: string
		if len(view.rows) == 0 {
			body = strings.concatenate({"<rect ", shape, shared.rounded(strings.concatenate({BOX_ATTRS, view.style.shape})), "/>", name})
		} else {
			row_line := shared.js_round(view.row_size * 1.5)
			line_color := "var(--_b)"
			if stroke, ok := view.style.stroke.?; ok && stroke != "" {
				line_color = shared.esc(stroke)
			}
			stripes := strings.builder_make()
			cells := strings.builder_make()
			y := y0 + view.head_h
			for row, r in view.rows {
				if r % 2 == 0 {
					span := strings.concatenate({`x="`, shared.num(x0), `" width="`, shared.num(w), `"`})
					if r == len(view.rows) - 1 {
						// The last row follows the box's rounded bottom corners: a rounded rect, squared off on top.
						strings.write_string(&stripes, "<rect ")
						strings.write_string(&stripes, span)
						strings.write_string(&stripes, ` y="`)
						strings.write_string(&stripes, shared.num(y))
						strings.write_string(&stripes, `" height="`)
						strings.write_string(&stripes, shared.num(row.h))
						strings.write_string(&stripes, `"`)
						strings.write_string(&stripes, shared.ROUNDED)
						strings.write_string(&stripes, "/>")
						strings.write_string(&stripes, "<rect ")
						strings.write_string(&stripes, span)
						strings.write_string(&stripes, ` y="`)
						strings.write_string(&stripes, shared.num(y))
						strings.write_string(&stripes, `" height="`)
						strings.write_string(&stripes, shared.num(row.h / 2))
						strings.write_string(&stripes, `"/>`)
					} else {
						strings.write_string(&stripes, "<rect ")
						strings.write_string(&stripes, span)
						strings.write_string(&stripes, ` y="`)
						strings.write_string(&stripes, shared.num(y))
						strings.write_string(&stripes, `" height="`)
						strings.write_string(&stripes, shared.num(row.h))
						strings.write_string(&stripes, `"/>`)
					}
				}
				baseline := y + ROW_PAD / 2 + row_line / 2 + view.row_size * 0.35
				strings.write_string(
					&cells,
					text_left(row.cells[0], x0 + view.cols[0], baseline, strings.concatenate({` class="diagram-er-type"`, muted, text}), icons, view.mono),
				)
				strings.write_string(
					&cells,
					text_left(row.cells[1], x0 + view.cols[1], baseline, strings.concatenate({` class="diagram-er-name"`, color, text}), icons, view.mono),
				)
				strings.write_string(
					&cells,
					text_left(
						row.cells[2],
						x0 + view.cols[2],
						baseline,
						strings.concatenate({` class="diagram-er-keys" font-size="`, shared.js_number(view.key_size), `"`, muted, text}),
						icons,
						view.mono,
					),
				)
				strings.write_string(
					&cells,
					text_left(row.cells[3], x0 + view.cols[3], baseline, strings.concatenate({` class="diagram-er-comment"`, muted, text}), icons),
				)
				y += row.h
			}
			divider_y := shared.num(y0 + view.head_h)
			// Keep row shading light on light fills and dark on dark fills to preserve text contrast.
			tone, has_tone := shared.ink(view.style.shape).?
			shade := has_tone && tone == shared.ON_LIGHT ? shared.ON_DARK : has_tone && tone == shared.ON_DARK ? shared.ON_LIGHT : "var(--_bg)"
			body = strings.concatenate(
				{
					"<rect ",
					shape,
					shared.rounded(strings.concatenate({BOX_ATTRS, view.style.shape})),
					"/>",
					// Over a fill the diagram chose, the shading is a tint of that fill. The opacity is on the
					// group because the two parts of the last row overlap.
					`<g class="diagram-er-stripes" fill="`,
					shade,
					`"`,
					strings.contains(view.style.shape, "fill:") ? ` opacity="0.6"` : "",
					">",
					strings.to_string(stripes),
					"</g>",
					`<path class="diagram-er-divider" d="M`,
					shared.num(x0),
					",",
					divider_y,
					"H",
					shared.num(x0 + w),
					`" stroke="`,
					line_color,
					`"/>`,
					"<rect ",
					shape,
					` fill="none" stroke="var(--_b)"`,
					shared.rounded(view.style.line),
					"/>",
					name,
					`<g class="diagram-er-attributes" font-size="`,
					shared.js_number(view.row_size),
					`">`,
					strings.to_string(cells),
					"</g>",
				},
			)
		}
		strings.write_string(&nodes_out, `<g class="diagram-node diagram-entity`)
		strings.write_string(&nodes_out, classes)
		strings.write_string(&nodes_out, `" data-id="`)
		strings.write_string(&nodes_out, shared.esc_text(node.label))
		strings.write_string(&nodes_out, `" transform="translate(`)
		strings.write_string(&nodes_out, shared.num(c.x))
		strings.write_byte(&nodes_out, ',')
		strings.write_string(&nodes_out, shared.num(c.y))
		strings.write_string(&nodes_out, `)">`)
		strings.write_string(&nodes_out, body)
		strings.write_string(&nodes_out, "</g>")
	}

	// Self-relationships share the side they loop out of, squeezed together if it is too short for them.
	for i in loop_keys {
		own := loops[i]
		view := views[i]
		total: f64 = 0
		for loop in own {
			total += loop.band
		}
		scale := layout.js_min(1, layout.js_max((view.below ? view.w : view.h) - 8, 0) / total)
		at := (-total * scale) / 2
		for loop in own {
			loop.band *= scale
			loop.at = at + loop.band / 2
			at += loop.band
		}
	}

	edges_out := strings.builder_make()
	casings := strings.builder_make()
	labels_out := strings.builder_make()
	for i in 0 ..< len(cedges) {
		ce := &cedges[i]
		edge := drawn[i]
		label := edge_labels[i]
		d: string
		start: string
		end: string
		if loop := loop_of[i]; loop != nil {
			c := cnodes[ce.src]
			view := views[ce.src]
			spread := layout.js_max(layout.js_min(loop.band / 2 - 6, 13), 1)
			far := MARKER_LENGTH + LOOP * 0.75 + 6
			if view.below {
				x := c.x + loop.at
				y := c.y + view.h / 2
				turn := shared.num(y + MARKER_LENGTH)
				out := shared.num(y + MARKER_LENGTH + LOOP)
				d = strings.concatenate(
					{
						"M",
						shared.num(x - spread),
						",",
						shared.num(y),
						"V",
						turn,
						"C",
						shared.num(x - spread),
						",",
						out,
						" ",
						shared.num(x + spread),
						",",
						out,
						" ",
						shared.num(x + spread),
						",",
						turn,
						"V",
						shared.num(y),
					},
				)
				start = er_marker(edge.arrow_type_start, x - spread, y, 0, -1)
				end = er_marker(edge.arrow_type_end, x + spread, y, 0, -1)
				ce.label_x = x
				ce.label_y = y + far + label.height / 2
			} else {
				x := c.x + view.w / 2
				y := c.y + loop.at
				turn := shared.num(x + MARKER_LENGTH)
				out := shared.num(x + MARKER_LENGTH + LOOP)
				d = strings.concatenate(
					{
						"M",
						shared.num(x),
						",",
						shared.num(y - spread),
						"H",
						turn,
						"C",
						out,
						",",
						shared.num(y - spread),
						" ",
						out,
						",",
						shared.num(y + spread),
						" ",
						turn,
						",",
						shared.num(y + spread),
						"H",
						shared.num(x),
					},
				)
				start = er_marker(edge.arrow_type_start, x, y - spread, -1, 0)
				end = er_marker(edge.arrow_type_end, x, y + spread, -1, 0)
				ce.label_x = x + far + label.width / 2
				ce.label_y = y
			}
		} else {
			route := straighten(ce.route[:])
			if len(route) < 6 {
				continue
			}
			inset(route, 0, views[ce.src], cnodes[ce.src])
			inset(route, len(route) - 3, views[ce.dst], cnodes[ce.dst])
			// A curve stops short of each box so that the marker sits on a straight run of line.
			dx := abs(route[len(route) - 3] - route[0])
			dy := abs(route[len(route) - 2] - route[1])
			direct := len(route) == 6 && (dx < 0.01 || dy < 0.01 || layout.js_hypot(dx, dy) <= 3 * MARKER_LENGTH)
			stub: f64 = direct ? 0 : MARKER_LENGTH
			path := shared.route_path(route, "", stub, stub)
			d =
				stub > 0 \
				? strings.concatenate({"M", shared.num(path.sx), ",", shared.num(path.sy), "L", path.d[1:], "L", shared.num(path.ex), ",", shared.num(path.ey)}) \
				: path.d
			start = er_marker(edge.arrow_type_start, path.sx, path.sy, path.sdx, path.sdy)
			end = er_marker(edge.arrow_type_end, path.ex, path.ey, path.edx, path.edy)
		}
		under, crossed := shared.fill_under(d, nil, fills[:])
		// const over = under ? edgeInk(under) : under;
		over: Maybe(string)
		if fill, ok := under.?; ok {
			over = shared.edge_ink(fill)
		} else if crossed {
			over = ""
		}
		over_text, has_over := over.?
		if has_over && over_text == "" {
			strings.write_string(&casings, shared.casing(d, strings.concatenate({start, end})))
		}
		if fill, ok := under.?; ok && over_text != "" {
			start = shared.hollow_on(start, fill)
			end = shared.hollow_on(end, fill)
		}
		dashed := edge.pattern == "dashed"
		strings.write_string(&edges_out, `<g class="diagram-edge diagram-er-`)
		strings.write_string(&edges_out, dashed ? "non-identifying" : "identifying")
		strings.write_string(&edges_out, `" data-id="`)
		strings.write_string(&edges_out, shared.esc_text(edge.id))
		strings.write_byte(&edges_out, '"')
		if over_text != "" {
			strings.write_string(&edges_out, ` stroke="`)
			strings.write_string(&edges_out, over_text)
			strings.write_byte(&edges_out, '"')
		}
		strings.write_string(&edges_out, `><path d="`)
		strings.write_string(&edges_out, d)
		strings.write_byte(&edges_out, '"')
		strings.write_string(&edges_out, dashed ? ` stroke-dasharray="4 3"` : "")
		strings.write_string(&edges_out, "/>")
		strings.write_string(&edges_out, start)
		strings.write_string(&edges_out, end)
		strings.write_string(&edges_out, "</g>")
		if label.width > 0 {
			x := ce.label_x
			y := ce.label_y
			strings.write_string(&labels_out, shared.edge_label_svg(edge.id, label, x, y, "", icons))
		}
	}

	clusters_text := strings.to_string(clusters)
	edges_text := strings.to_string(edges_out)
	labels_text := strings.to_string(labels_out)
	svg := shared.svg_document(
		"er",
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
				labels_text != "" ? strings.concatenate({`<g class="diagram-edge-labels" font-size="`, shared.js_number(small_size), `">`, labels_text, "</g>"}) : "",
				`<g class="diagram-nodes">`,
				strings.to_string(nodes_out),
				"</g>",
			},
		),
	)

	return {svg, width, height, links[:]}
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

@(private = "file")
straighten :: proc(route: []f64) -> []f64 {
	out := make([dynamic]f64, 0, len(route))
	append(&out, ..route[:min(3, len(route))])
	flat :: proc(out: []f64, prev: int, route: []f64, k: int, axis: int) -> bool {
		return abs(out[prev + axis] - route[k + axis]) < 0.01 && abs(route[k + axis] - route[k + 3 + axis]) < 0.01
	}
	for k := 3; k < len(route); k += 3 {
		prev := len(out) - 3
		if k + 3 < len(route) && (flat(out[:], prev, route, k, 0) || flat(out[:], prev, route, k, 1)) {
			continue
		}
		append(&out, route[k], route[k + 1], route[k + 2])
	}
	return out[:]
}

@(private = "file")
End :: struct {
	route:  []f64,
	at:     int,
	toward: f64,
}

// The layout brings every edge that ends on one side of a box to the middle of that side, where
// their markers would cover each other. This spaces them along the side, in the order they fan out.
@(private = "file")
spread_ends :: proc(cedges: []layout.CEdge, cnodes: []layout.CNode, views: []Node_View) {
	// A `Map` of the ends on each side: the keys in the order they were added.
	sides := make(map[int][dynamic]End)
	keys := make([dynamic]int)
	add :: proc(sides: ^map[int][dynamic]End, keys: ^[dynamic]int, cnodes: []layout.CNode, node: int, route: []f64, at: int, next: int) {
		c := cnodes[node]
		dx := route[at] - c.x
		dy := route[at + 1] - c.y
		side: int
		if abs(abs(dy) - c.h / 2) < 0.5 {
			side = dy < 0 ? 0 : 2
		} else if abs(abs(dx) - c.w / 2) < 0.5 {
			side = dx < 0 ? 3 : 1
		} else {
			return
		}
		key := node * 4 + side
		end := End{route, at, route[next + (side & 1 != 0 ? 1 : 0)]}
		if list, ok := &sides[key]; ok {
			append(list, end)
		} else {
			list := make([dynamic]End)
			append(&list, end)
			sides[key] = list
			append(keys, key)
		}
	}
	for e in cedges {
		last := len(e.route) - 3
		if e.src == e.dst || last < 3 {
			continue
		}
		add(&sides, &keys, cnodes, e.src, e.route[:], 0, 3)
		add(&sides, &keys, cnodes, e.dst, e.route[:], last, last - 3)
	}
	for key in keys {
		ends := sides[key]
		if len(ends) < 2 {
			continue
		}
		node := key >> 2
		vertical := key & 1 == 1
		length: f64
		if cnodes[node].is_group {
			length = vertical ? cnodes[node].h : cnodes[node].w
		} else {
			length = vertical ? views[node].h : views[node].w
		}
		step := layout.js_max(layout.js_min(PORT_GAP, (length - 2 * PORT_MARGIN) / f64(len(ends) - 1)), 0)
		center := vertical ? cnodes[node].y : cnodes[node].x
		slice.stable_sort_by(ends[:], proc(a, b: End) -> bool {
			return a.toward < b.toward
		})
		for end, i in ends {
			end.route[end.at + (vertical ? 1 : 0)] = center + (f64(i) - f64(len(ends) - 1) / 2) * step
		}
	}
}

// An entity with a self-relationship is laid out larger than it is drawn; this moves a route end
// from the side of that larger box onto the entity's own side.
@(private = "file")
inset :: proc(route: []f64, at: int, view: Node_View, c: layout.CNode) {
	if c.is_group {
		return
	}
	dx := route[at] - c.x
	dy := route[at + 1] - c.y
	if c.w != view.w && abs(abs(dx) - c.w / 2) < 0.5 {
		route[at] -= (layout.js_sign(dx) * (c.w - view.w)) / 2
	}
	if c.h != view.h && abs(abs(dy) - c.h / 2) < 0.5 {
		route[at + 1] -= (layout.js_sign(dy) * (c.h - view.h)) / 2
	}
}
