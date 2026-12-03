// Port of src/diagrams/usecase/render.ts.
package diagram_usecase

import "core:math"
import "core:slice"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

@(private = "file")
NODE_SEP :: 32
@(private = "file")
EDGE_SEP :: 16
@(private = "file")
RANK_SEP :: 72
@(private = "file")
GROUP_PAD :: 20
@(private = "file")
LOOP :: 26
@(private = "file")
FIGURE_W :: 40
@(private = "file")
FIGURE_H :: 60
@(private = "file")
FIGURE_GAP :: 6
@(private = "file")
TAB_PAD :: 6
@(private = "file")
CELL_PAD :: 10
@(private = "file")
ROW_PAD :: 8
@(private = "file")
FOLD :: 9
@(private = "file")
EXTENSION :: 12
@(private = "file")
PORT_GAP :: 14
@(private = "file")
SHAPE_ATTRS :: ` fill="var(--_s)" stroke="var(--_b)"`

@(private = "file")
Kind :: enum u8 {
	Actor,
	Ellipse,
	Box,
	Json,
	Boundary,
}

@(private = "file")
Row :: struct {
	key:   shared.Label,
	value: shared.Label,
}

@(private = "file")
View :: struct {
	node:       ^Usecase_Graph_Node,
	kind:       Kind,
	style:      shared.Resolved_Style,
	label:      shared.Label,
	stereotype: shared.Label,
	// The size of what is drawn; the layout box is larger when the node carries a self-relationship.
	w:          f64,
	h:          f64,
	rows:       [dynamic]Row,
	key_w:      f64,
	head_h:     f64,
	loops:      int,
}

@(private = "file")
number_option :: proc(config: shared.Config, key: string, fallback: f64) -> f64 {
	section, _ := shared.yaml_get(config, "usecase")
	usecase, _ := shared.yaml_record(section)
	value, _ := shared.yaml_get(usecase, key)
	n, ok := value.(f64)
	return ok && n > 0 ? layout.js_min(n, 2000) : fallback
}

// A plain label is shown as written: no tags, no markdown, no `\n` breaks. Its markup characters
// are handed to the label parser as character references, which it turns back into characters.
@(private = "file")
literal :: proc(text: string) -> string {
	// /[&<>\\]/g, each as `&#<code>;`
	if strings.index_any(text, "&<>\\") < 0 {
		return text
	}
	b := strings.builder_make(0, len(text) + 8)
	for i in 0 ..< len(text) {
		switch text[i] {
		case '&':
			strings.write_string(&b, "&#38;")
		case '<':
			strings.write_string(&b, "&#60;")
		case '>':
			strings.write_string(&b, "&#62;")
		case '\\':
			strings.write_string(&b, "&#92;")
		case:
			strings.write_byte(&b, text[i])
		}
	}
	return strings.to_string(b)
}

// `raw` nil is the upstream's undefined.
@(private = "file")
text :: proc(
	raw: Maybe(string),
	markdown: bool,
	measurer: shared.Text_Measurer,
	size: f64,
	wrap: f64,
	base := shared.Style{},
) -> shared.Label {
	s, ok := raw.?
	return shared.layout_label(ok && s != "" && !markdown ? literal(s) : s, markdown, measurer, size, wrap, base)
}

// The point of a node's outline on one of its four sides (0 top, 1 right, 2 bottom, 3 left),
// `along` away from the middle of that side. Lines meet an actor at its figure, not at its label.
@(private = "file")
anchor :: proc(view: ^View, c: layout.CNode, side: int, along: f64) -> [2]f64 {
	sign: f64 = side == 1 || side == 2 ? 1 : -1
	upright := side == 1 || side == 3
	reach := (upright ? view.w : view.h) / 2
	middle: f64 = 0
	if view.kind == .Actor {
		if upright {
			reach = FIGURE_W / 2 + 3
			middle = (FIGURE_H - view.h) / 2
		} else {
			reach += 2
		}
	} else if view.kind == .Ellipse {
		span := (upright ? view.h : view.w) / 2
		// `** 2` is `x * x` exactly, as the engine's `pow` makes it.
		ratio := along / span
		reach *= math.sqrt(layout.js_max(1 - ratio * ratio, 0))
	}
	return upright ? {c.x + sign * reach, c.y + middle + along} : {c.x + along, c.y + sign * reach}
}

// How much of a side edges may spread over.
@(private = "file")
side_length :: proc(view: ^View, side: int) -> f64 {
	upright := side == 1 || side == 3
	if view.kind == .Actor {
		return upright ? FIGURE_H * 0.5 : FIGURE_W * 0.6
	}
	length := upright ? view.h : view.w
	return view.kind == .Ellipse ? length * 0.6 : length - 16
}

@(private = "file")
End :: struct {
	route:  ^[dynamic]f64,
	at:     int,
	toward: f64,
}

// The layout brings every edge that ends on one side of a node to the middle of that side. This
// spaces them along the side in the order they fan out, and puts each on the node's outline.
@(private = "file")
attach_ends :: proc(cedges: []layout.CEdge, cnodes: []layout.CNode, views: []View) {
	sides := make(map[int][dynamic]End)
	order := make([dynamic]int)
	add :: proc(sides: ^map[int][dynamic]End, order: ^[dynamic]int, cnodes: []layout.CNode, index: int, route: ^[dynamic]f64, at: int, next: int) {
		c := cnodes[index]
		if c.is_group {
			return
		}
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
		key := index * 4 + side
		end := End{route, at, route[next + (side & 1 != 0 ? 1 : 0)]}
		if list, ok := &sides[key]; ok {
			append(list, end)
		} else {
			list := make([dynamic]End)
			append(&list, end)
			sides[key] = list
			append(order, key)
		}
	}
	for &e in cedges {
		last := len(e.route) - 3
		if e.src == e.dst || last < 3 {
			continue
		}
		add(&sides, &order, cnodes, e.src, &e.route, 0, 3)
		add(&sides, &order, cnodes, e.dst, &e.route, last, last - 3)
	}
	for key in order {
		ends := sides[key][:]
		index := key >> 2
		side := key & 3
		view := &views[index]
		step: f64 = len(ends) > 1 ? layout.js_min(PORT_GAP, side_length(view, side) / f64(len(ends) - 1)) : 0
		slice.stable_sort_by(ends, proc(a, b: End) -> bool {return a.toward < b.toward})
		for i in 0 ..< len(ends) {
			point := anchor(view, cnodes[index], side, (f64(i) - f64(len(ends) - 1) / 2) * step)
			ends[i].route[ends[i].at] = point[0]
			ends[i].route[ends[i].at + 1] = point[1]
		}
	}
}

// The hollow triangle of a generalization, with its tip at (x, y).
@(private = "file")
extension :: proc(x, y, dx, dy: f64, color: string) -> string {
	bx := x - dx * EXTENSION
	by := y - dy * EXTENSION
	half := EXTENSION * 0.5
	return strings.concatenate(
		{
			`<path class="diagram-marker" d="M`,
			shared.num(x),
			",",
			shared.num(y),
			"L",
			shared.num(bx - dy * half),
			",",
			shared.num(by + dx * half),
			"L",
			shared.num(bx + dy * half),
			",",
			shared.num(by - dx * half),
			`Z" fill="var(--_bg)" stroke="`,
			color,
			`" stroke-linejoin="round"/>`,
		},
	)
}

@(private = "file")
trim :: proc(type: string) -> f64 {
	return type == "extension" ? EXTENSION : shared.marker_trim(type)
}

@(private = "file")
mark :: proc(type: string, x, y, dx, dy: f64, color: string, stroke := "none") -> string {
	return type == "extension" ? extension(x, y, dx, dy, color) : shared.marker(type, x, y, dx, dy, color, stroke)
}

@(private = "file")
figure :: proc(view: ^View, icons: Maybe(shared.Icon_Resolver)) -> string {
	node := view.node
	shape := view.style.shape
	line := strings.concatenate({` fill="none" stroke="var(--_b)"`, view.style.line})
	head: f64 = -21
	radius: f64 = 9
	b := strings.builder_make()
	actor_type := node.actor_type.? or_else .Normal
	if actor_type == .Hollow {
		radius = 8
		strings.write_string(&b, `<circle cy="-21" r="8" fill="var(--_bg)" stroke="var(--_b)"`)
		strings.write_string(&b, shape)
		strings.write_string(
			&b,
			`/><path d="M-20,-9H20V0H5.5L20,15.5L12,25.5L0,12L-12,25.5L-20,15.5L-5.5,0H-20Z" fill="var(--_bg)" stroke="var(--_b)" stroke-linejoin="round"`,
		)
		strings.write_string(&b, shape)
		strings.write_string(&b, "/>")
	} else if actor_type == .Awesome {
		strings.write_string(
			&b,
			`<path d="M0,-30A11,11 0 1 1 0,-8A11,11 0 1 1 0,-30ZM-20,25C-20,9 -12,-3 0,-3C12,-3 20,9 20,25C20,28 18,30 15,30H-15C-18,30 -20,28 -20,25Z" fill="var(--_b)"`,
		)
		strings.write_string(&b, shape)
		strings.write_string(&b, "/>")
	} else if actor_type == .Icon {
		head = -14
		radius = 12
		name := node.icon.? or_else ""
		markup := ""
		if resolver, ok := icons.?; ok {
			markup, _ = resolver.resolve(resolver.data, shared.usv(name))
		}
		strings.write_string(&b, `<rect x="-22" y="-26" width="44" height="44"`)
		strings.write_string(&b, shared.rounded(strings.concatenate({SHAPE_ATTRS, shape})))
		strings.write_string(&b, `/><svg class="diagram-icon" data-icon="`)
		strings.write_string(&b, shared.esc_text(name))
		strings.write_string(
			&b,
			`" x="-14" y="-18" width="28" height="28" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">`,
		)
		strings.write_string(&b, markup)
		strings.write_string(&b, "</svg>")
	} else {
		strings.write_string(&b, `<circle cy="-21" r="9"`)
		strings.write_string(&b, SHAPE_ATTRS)
		strings.write_string(&b, shape)
		strings.write_string(&b, `/><path d="M0,-12V10M-14,-3H14M0,10L-12,30M0,10L12,30"`)
		strings.write_string(&b, line)
		strings.write_string(&b, "/>")
	}
	if node.business.? or_else false {
		// The slash of a business actor: a chord across the lower right of the head.
		strings.write_string(&b, `<path class="diagram-business" d="M`)
		strings.write_string(&b, shared.num(0.12 * radius))
		strings.write_byte(&b, ',')
		strings.write_string(&b, shared.num(head + 0.99 * radius))
		strings.write_byte(&b, 'L')
		strings.write_string(&b, shared.num(0.92 * radius))
		strings.write_byte(&b, ',')
		strings.write_string(&b, shared.num(head - 0.39 * radius))
		strings.write_byte(&b, '"')
		strings.write_string(&b, line)
		strings.write_string(&b, "/>")
	}
	return strings.to_string(b)
}

// What the upstream's closure passed to `turnToFit` shares.
@(private = "file")
Draw_Args :: struct {
	model:   ^Usecase_Model,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_usecase :: proc(model: ^Usecase_Model, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	args := Draw_Args{model, config, options}
	if !common.runs_across(model.direction) {
		return draw(model, config, options, false), nil
	}
	turned :: proc(data: rawptr, down: bool) -> (shared.Rendered, ^shared.Error) {
		a := (^Draw_Args)(data)
		return draw(a.model, a.config, a.options, down), nil
	}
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

// `classes.replace(/^default relationship relationship-\S+\s?/, '')`.
@(private = "file")
drop_relationship :: proc(classes: string) -> string {
	PREFIX :: "default relationship relationship-"
	if !strings.has_prefix(classes, PREFIX) {
		return classes
	}
	at := len(PREFIX)
	start := at
	for at < len(classes) {
		r := shared.rune_at(classes, at)
		if shared.is_space(r) {
			break
		}
		at += shared.width_at(classes, at)
	}
	if at == start {
		return classes
	}
	if at < len(classes) {
		at += shared.width_at(classes, at)
	}
	return classes[at:]
}

@(private = "file")
style_flags :: proc(style: shared.Resolved_Style) -> shared.Style {
	base: shared.Style
	if style.bold {
		base += {.Bold}
	}
	if style.italic {
		base += {.Italic}
	}
	return base
}

// `turned` draws a diagram that runs across as one that runs down.
@(private = "file")
draw :: proc(model: ^Usecase_Model, config: shared.Config, options: shared.Render_Options, turned: bool) -> shared.Rendered {
	graph := build_usecase_graph(model)
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.875)
	tiny := shared.js_round(size * 0.8125)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	icons := options.icons
	root_dir := turned ? layout.Dir.TB : layout.direction(model.direction)
	sideways := root_dir == .LR || root_dir == .RL

	index := make(map[string]int)
	views := make([dynamic]View, 0, len(graph.nodes))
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
		base := style_flags(style)
		font_size := style.font_size.? or_else size
		markdown := node.label_type == .Markdown
		stereotype_text: Maybe(string)
		if s, ok := node.stereotype.?; ok && s != "" {
			stereotype_text = strings.concatenate({"«", s, "»"})
		}
		stereotype := text(stereotype_text, false, measurer, tiny, 200, base)
		view := View {
			node       = &node,
			kind       = .Box,
			style      = style,
			label      = stereotype,
			stereotype = stereotype,
			rows       = make([dynamic]Row),
		}
		c: layout.CNode
		if node.is_group {
			view.kind = .Boundary
			view.label = text(node.label, markdown, measurer, font_size, 4000, base)
			title_h := view.label.height
			c = layout.cnode(0, 0)
			c.is_group = true
			c.pad_x = GROUP_PAD
			c.pad_bottom = GROUP_PAD
			c.pad_top =
				(node.boundary_type.? or_else .Rect) == .Package ? title_h + 2 * TAB_PAD + 16 : title_h > 0 ? title_h + 16 : GROUP_PAD
			c.min_w = view.label.width + 2 * GROUP_PAD
		} else {
			if rows, ok := node.json_rows.?; ok {
				view.kind = .Json
				view.label = text(node.label, false, measurer, font_size, 4000, base + {.Bold})
				value_w: f64 = 0
				for row in rows {
					key := text(row.key, false, measurer, small, 4000, base)
					value := text(row.value, false, measurer, small, 260, base)
					append(&view.rows, Row{key, value})
					view.key_w = layout.js_max(view.key_w, key.width)
					value_w = layout.js_max(value_w, value.width)
					view.h += layout.js_max(layout.js_max(key.height, value.height), shared.js_round(small * 1.5)) + ROW_PAD
				}
				// The root of an empty object has a value and no key, and then there is no key column.
				if view.key_w > 0 {
					view.key_w += 2 * CELL_PAD
				}
				view.head_h = layout.js_max(view.label.height, shared.js_round(font_size * 1.5)) + ROW_PAD
				view.w = layout.js_max(layout.js_max(view.label.width + 2 * CELL_PAD, len(view.rows) > 0 ? view.key_w + value_w + 2 * CELL_PAD : 0), 72)
				view.h += view.head_h
			} else if node.actor_type != nil {
				view.kind = .Actor
				view.label = text(node.label, markdown, measurer, font_size, 140, base)
				view.w = layout.js_max(layout.js_max(FIGURE_W, view.label.width), stereotype.width)
				view.h = FIGURE_H + FIGURE_GAP + stereotype.height + view.label.height
			} else {
				view.label = text(node.label, markdown, measurer, node.shape == .Note ? small : font_size, 180, base)
				tw := layout.js_max(view.label.width, stereotype.width)
				th := view.label.height + stereotype.height
				if node.shape == .Usecase_Ellipse || node.shape == .Usecase_Business {
					view.kind = .Ellipse
					// An oval needs more room around its text than a box, and a business oval room for its slash.
					view.w = layout.js_max(tw + 2 * node.padding + ((node.business.? or_else false) ? 16 : 4), 88)
					view.h = layout.js_max(th + 28, 48)
				} else if node.shape == .Note {
					view.w = tw + 2 * node.padding + 6
					view.h = th + 18
				} else {
					view.w = layout.js_max(tw + 2 * node.padding + 12, 80)
					view.h = layout.js_max(th + 24, 44)
				}
			}
			c = layout.cnode(view.w, view.h)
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

	cedges := make([dynamic]layout.CEdge, 0, len(graph.edges))
	edge_labels := make([dynamic]shared.Label, 0, len(graph.edges))
	drawn := make([dynamic]^Usecase_Graph_Edge, 0, len(graph.edges))
	for &edge in graph.edges {
		src, has_src := index[edge.start]
		dst, has_dst := index[edge.end]
		if !has_src || !has_dst {
			continue
		}
		semantic := edge.relationship_type == .Include || edge.relationship_type == .Extend
		raw := edge.label
		if semantic {
			raw = strings.concatenate({"«", edge.label.? or_else "undefined", "»"})
		}
		label := text(raw, (edge.label_type.? or_else .Text) == .Markdown, measurer, small, 200)
		if src == dst {
			// A self-relationship loops out across the flow, and the node's box grows to hold it.
			views[src].loops += 1
			if sideways {
				cnodes[src].h += 2 * (LOOP + (label.height > 0 ? label.height + 8 : 0))
			} else {
				cnodes[src].w += 2 * (LOOP + (label.width > 0 ? label.width + 12 : 0))
			}
		}
		append(&drawn, &edge)
		append(&edge_labels, label)
		append(
			&cedges,
			layout.CEdge {
				src = src,
				dst = dst,
				minlen = edge.minlen,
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

	title := shared.title_label(model.title.? or_else "", measurer, size, 4000)
	title_height := title.height > 0 ? title.height + 12 : 0
	inner := layout.js_max(laid.width, title.width)
	ox := pad + (inner - laid.width) / 2
	oy := pad + title_height
	layout.shift_layout(cnodes[:], cedges[:], ox, oy)
	width := math.ceil(inner + 2 * pad)
	height := math.ceil(laid.height + title_height + 2 * pad)

	// Where edges cross each boundary's top border, so that a title can keep out of their way.
	crossings := make(shared.Crossings)
	for e in cedges {
		shared.mark_crossings(&crossings, e.route[:])
	}
	attach_ends(cedges[:], cnodes[:], views[:])

	clusters := strings.builder_make()
	fills := make([dynamic]shared.Fill)
	nodes_out := strings.builder_make()
	small_text := shared.js_number(small)
	tiny_text := shared.js_number(tiny)
	for i in 0 ..< len(views) {
		view := &views[i]
		c := cnodes[i]
		node := view.node
		classes := shared.class_names(drop_default(node.css_classes))
		id := shared.esc_text(node.id)
		text_attrs := view.style.text
		shape := view.style.shape
		color := shared.ink_fill(view.style)
		muted := color != "" ? color : ` fill="var(--_m)"`
		w := view.w
		h := view.h

		if view.kind == .Boundary {
			x := c.x - c.w / 2
			y := c.y - c.h / 2
			if shared.paints(shape) {
				append(&fills, shared.Fill{box = {x, y, x + c.w, y + c.h}, shape = shape})
			}
			box := strings.concatenate(
				{` fill="var(--_a)"`, shared.sets_fill(shape) ? "" : ` fill-opacity="0.5"`, ` stroke="var(--_b)"`, shape},
			)
			title_attrs := strings.concatenate({` class="diagram-cluster-label"`, muted, text_attrs})
			strings.write_string(&clusters, `<g class="diagram-cluster diagram-boundary`)
			strings.write_string(&clusters, classes)
			strings.write_string(&clusters, `" data-id="`)
			strings.write_string(&clusters, id)
			strings.write_string(&clusters, `">`)
			if (node.boundary_type.? or_else .Rect) == .Package {
				tab_w := layout.js_min(view.label.width + 2 * TAB_PAD + 8, c.w)
				tab_h := view.label.height + 2 * TAB_PAD
				strings.write_string(&clusters, `<rect class="diagram-boundary-tab" x="`)
				strings.write_string(&clusters, shared.num(x))
				strings.write_string(&clusters, `" y="`)
				strings.write_string(&clusters, shared.num(y))
				strings.write_string(&clusters, `" width="`)
				strings.write_string(&clusters, shared.num(tab_w))
				strings.write_string(&clusters, `" height="`)
				strings.write_string(&clusters, shared.num(tab_h))
				strings.write_byte(&clusters, '"')
				strings.write_string(&clusters, box)
				strings.write_string(&clusters, `/><rect x="`)
				strings.write_string(&clusters, shared.num(x))
				strings.write_string(&clusters, `" y="`)
				strings.write_string(&clusters, shared.num(y + tab_h))
				strings.write_string(&clusters, `" width="`)
				strings.write_string(&clusters, shared.num(c.w))
				strings.write_string(&clusters, `" height="`)
				strings.write_string(&clusters, shared.num(c.h - tab_h))
				strings.write_byte(&clusters, '"')
				strings.write_string(&clusters, box)
				strings.write_string(&clusters, "/>")
				strings.write_string(&clusters, shared.label_svg(view.label, x + tab_w / 2, y + tab_h / 2, title_attrs, icons))
			} else {
				strings.write_string(&clusters, `<rect x="`)
				strings.write_string(&clusters, shared.num(x))
				strings.write_string(&clusters, `" y="`)
				strings.write_string(&clusters, shared.num(y))
				strings.write_string(&clusters, `" width="`)
				strings.write_string(&clusters, shared.num(c.w))
				strings.write_string(&clusters, `" height="`)
				strings.write_string(&clusters, shared.num(c.h))
				strings.write_byte(&clusters, '"')
				strings.write_string(&clusters, shared.rounded(box))
				strings.write_string(&clusters, "/>")
				strings.write_string(
					&clusters,
					shared.label_svg(view.label, title_x(c, view.label.width, crossings), y + 8 + view.label.height / 2, title_attrs, icons),
				)
			}
			strings.write_string(&clusters, "</g>")
			continue
		}

		body := strings.builder_make()
		kind: string
		if view.kind == .Actor {
			kind = "diagram-actor"
			top := -h / 2
			stereotype_y := top + FIGURE_H + FIGURE_GAP + view.stereotype.height / 2
			strings.write_string(&body, `<g class="diagram-actor-figure" transform="translate(0,`)
			strings.write_string(&body, shared.num(top + FIGURE_H / 2))
			strings.write_string(&body, `)">`)
			strings.write_string(&body, figure(view, icons))
			strings.write_string(&body, "</g>")
			strings.write_string(
				&body,
				shared.label_svg(
					view.stereotype,
					0,
					stereotype_y,
					strings.concatenate({` class="diagram-stereotype" font-size="`, tiny_text, `" fill="var(--_m)"`}),
					icons,
				),
			)
			strings.write_string(
				&body,
				shared.label_svg(view.label, 0, h / 2 - view.label.height / 2, strings.concatenate({` class="diagram-label"`, text_attrs}), icons),
			)
		} else if view.kind == .Json {
			kind = "diagram-json"
			x0 := -w / 2
			y := -h / 2 + view.head_h
			cells := strings.builder_make()
			lines := strings.builder_make()
			strings.write_byte(&lines, 'M')
			strings.write_string(&lines, shared.num(x0))
			strings.write_byte(&lines, ',')
			strings.write_string(&lines, shared.num(y))
			strings.write_byte(&lines, 'H')
			strings.write_string(&lines, shared.num(x0 + w))
			if view.key_w > 0 {
				strings.write_byte(&lines, 'M')
				strings.write_string(&lines, shared.num(x0 + view.key_w))
				strings.write_byte(&lines, ',')
				strings.write_string(&lines, shared.num(y))
				strings.write_byte(&lines, 'V')
				strings.write_string(&lines, shared.num(h / 2))
			}
			key_attrs := strings.concatenate({` class="diagram-json-key"`, muted})
			value_attrs := strings.concatenate({` class="diagram-json-value"`, color, text_attrs})
			for row in view.rows {
				row_h := layout.js_max(layout.js_max(row.key.height, row.value.height), shared.js_round(small * 1.5)) + ROW_PAD
				strings.write_string(&cells, shared.label_svg(row.key, x0 + CELL_PAD + row.key.width / 2, y + row_h / 2, key_attrs, icons))
				strings.write_string(&cells, left_label(row.value, x0 + view.key_w + CELL_PAD, y + row_h / 2, value_attrs, icons))
				y += row_h
			}
			strings.write_string(&body, `<rect x="`)
			strings.write_string(&body, shared.num(x0))
			strings.write_string(&body, `" y="`)
			strings.write_string(&body, shared.num(-h / 2))
			strings.write_string(&body, `" width="`)
			strings.write_string(&body, shared.num(w))
			strings.write_string(&body, `" height="`)
			strings.write_string(&body, shared.num(h))
			strings.write_byte(&body, '"')
			strings.write_string(&body, shared.rounded(strings.concatenate({SHAPE_ATTRS, shape})))
			strings.write_string(&body, `/><path class="diagram-json-lines" d="`)
			strings.write_string(&body, strings.to_string(lines))
			strings.write_string(&body, `" fill="none" stroke="var(--_b)"`)
			strings.write_string(&body, view.style.line)
			strings.write_string(&body, "/>")
			strings.write_string(
				&body,
				shared.label_svg(
					view.label,
					0,
					-h / 2 + view.head_h / 2,
					strings.concatenate({` class="diagram-label" font-weight="var(--_hw)"`, color, text_attrs}),
					icons,
				),
			)
			strings.write_string(&body, `<g font-size="`)
			strings.write_string(&body, small_text)
			strings.write_string(&body, `">`)
			strings.write_string(&body, strings.to_string(cells))
			strings.write_string(&body, "</g>")
		} else {
			label_y := view.stereotype.height / 2
			outline := strings.builder_make()
			if view.kind == .Ellipse {
				kind = "diagram-usecase"
				strings.write_string(&outline, `<ellipse rx="`)
				strings.write_string(&outline, shared.num(w / 2))
				strings.write_string(&outline, `" ry="`)
				strings.write_string(&outline, shared.num(h / 2))
				strings.write_byte(&outline, '"')
				strings.write_string(&outline, SHAPE_ATTRS)
				strings.write_string(&outline, shape)
				strings.write_string(&outline, "/>")
				if node.business.? or_else false {
					// The slash of a business use case, cutting off the right end of the oval beside the text.
					from := w / 2 - 15
					to := w / 2 - 5
					arc :: proc(at, w, h: f64) -> f64 {
						ratio := at / (w / 2)
						return (h / 2) * math.sqrt(1 - ratio * ratio)
					}
					strings.write_string(&outline, `<path class="diagram-business" d="M`)
					strings.write_string(&outline, shared.num(from))
					strings.write_byte(&outline, ',')
					strings.write_string(&outline, shared.num(arc(from, w, h)))
					strings.write_byte(&outline, 'L')
					strings.write_string(&outline, shared.num(to))
					strings.write_byte(&outline, ',')
					strings.write_string(&outline, shared.num(-arc(to, w, h)))
					strings.write_string(&outline, `" fill="none" stroke="var(--_b)"`)
					strings.write_string(&outline, view.style.line)
					strings.write_string(&outline, "/>")
				}
			} else if node.shape == .Note {
				kind = "diagram-note"
				r := w / 2
				b := h / 2
				strings.write_string(&outline, `<path d="M`)
				strings.write_string(&outline, shared.num(-r))
				strings.write_byte(&outline, ',')
				strings.write_string(&outline, shared.num(-b))
				strings.write_byte(&outline, 'H')
				strings.write_string(&outline, shared.num(r - FOLD))
				strings.write_byte(&outline, 'L')
				strings.write_string(&outline, shared.num(r))
				strings.write_byte(&outline, ',')
				strings.write_string(&outline, shared.num(FOLD - b))
				strings.write_byte(&outline, 'V')
				strings.write_string(&outline, shared.num(b))
				strings.write_byte(&outline, 'H')
				strings.write_string(&outline, shared.num(-r))
				strings.write_string(&outline, `Z" fill="var(--_a)" stroke="var(--_b)" stroke-linejoin="round"`)
				strings.write_string(&outline, shape)
				strings.write_string(&outline, `/><path d="M`)
				strings.write_string(&outline, shared.num(r - FOLD))
				strings.write_byte(&outline, ',')
				strings.write_string(&outline, shared.num(-b))
				strings.write_byte(&outline, 'V')
				strings.write_string(&outline, shared.num(FOLD - b))
				strings.write_byte(&outline, 'H')
				strings.write_string(&outline, shared.num(r))
				strings.write_string(&outline, `" fill="none" stroke="var(--_b)" stroke-linejoin="round"`)
				strings.write_string(&outline, view.style.line)
				strings.write_string(&outline, "/>")
			} else {
				kind = "diagram-usecase"
				strings.write_string(&outline, `<rect x="`)
				strings.write_string(&outline, shared.num(-w / 2))
				strings.write_string(&outline, `" y="`)
				strings.write_string(&outline, shared.num(-h / 2))
				strings.write_string(&outline, `" width="`)
				strings.write_string(&outline, shared.num(w))
				strings.write_string(&outline, `" height="`)
				strings.write_string(&outline, shared.num(h))
				strings.write_byte(&outline, '"')
				strings.write_string(&outline, shared.rounded(strings.concatenate({SHAPE_ATTRS, shape})))
				strings.write_string(&outline, "/>")
			}
			strings.write_string(&body, strings.to_string(outline))
			strings.write_string(
				&body,
				shared.label_svg(
					view.stereotype,
					0,
					-view.label.height / 2,
					strings.concatenate({` class="diagram-stereotype" font-size="`, tiny_text, `"`, muted}),
					icons,
				),
			)
			strings.write_string(
				&body,
				shared.label_svg(
					view.label,
					0,
					label_y,
					strings.concatenate(
						{
							` class="diagram-label"`,
							node.shape == .Note ? strings.concatenate({` font-size="`, small_text, `"`}) : "",
							color,
							text_attrs,
						},
					),
					icons,
				),
			)
		}
		strings.write_string(&nodes_out, `<g class="diagram-node `)
		strings.write_string(&nodes_out, kind)
		strings.write_string(&nodes_out, classes)
		strings.write_string(&nodes_out, `" data-id="`)
		strings.write_string(&nodes_out, id)
		strings.write_string(&nodes_out, `" transform="translate(`)
		strings.write_string(&nodes_out, shared.num(c.x))
		strings.write_byte(&nodes_out, ',')
		strings.write_string(&nodes_out, shared.num(c.y))
		strings.write_string(&nodes_out, `)">`)
		strings.write_string(&nodes_out, strings.to_string(body))
		strings.write_string(&nodes_out, "</g>")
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
		start_type := edge.arrow_type_start
		end_type := edge.arrow_type_end
		path: shared.Edge_Path
		if ce.src == ce.dst {
			c := cnodes[ce.src]
			view := &views[ce.src]
			k := loop_seen[ce.src] or_else 0
			loop_seen[ce.src] = k + 1
			side := sideways ? 2 : 1
			spread := layout.js_min(side_length(view, side) / 2, 8 + f64(k) * 6)
			reach := LOOP + f64(k) * 8
			a := anchor(view, c, side, -spread)
			bb := anchor(view, c, side, spread)
			ax, ay := a[0], a[1]
			bx, by := bb[0], bb[1]
			len_ := layout.js_or(layout.js_hypot(reach, spread), 1)
			ux := sideways ? spread / len_ : reach / len_
			uy := sideways ? reach / len_ : spread / len_
			st := trim(start_type)
			et := trim(end_type)
			// Both ends leave the node leaning away from each other, and the curve joins them outside it.
			out :: proc(x, y, sign, far, spread: f64, sideways: bool) -> string {
				lean := spread * (far != 0 ? 1 : 0)
				if sideways {
					return strings.concatenate({shared.num(x + sign * lean), ",", shared.num(y + far)})
				}
				return strings.concatenate({shared.num(x + far), ",", shared.num(y + sign * lean)})
			}
			sx := sideways ? ax - ux * st : ax + ux * st
			sy := sideways ? ay + uy * st : ay - uy * st
			ex := bx + ux * et
			ey := by + uy * et
			path = {
				d   = strings.concatenate(
					{
						"M",
						shared.num(sx),
						",",
						shared.num(sy),
						"C",
						out(ax, ay, -1, reach, spread, sideways),
						" ",
						out(bx, by, 1, reach, spread, sideways),
						" ",
						shared.num(ex),
						",",
						shared.num(ey),
					},
				),
				sx  = ax,
				sy  = ay,
				sdx = sideways ? ux : -ux,
				sdy = sideways ? -uy : uy,
				ex  = bx,
				ey  = by,
				edx = -ux,
				edy = -uy,
			}
			if sideways {
				ce.label_x = c.x
				ce.label_y = layout.js_max(ay, by) + reach * 0.75 + 6 + label.height / 2
			} else {
				ce.label_x = layout.js_max(ax, bx) + reach * 0.75 + 8 + label.width / 2
				ce.label_y = c.y
			}
		} else {
			if len(ce.route) < 6 {
				continue
			}
			path = shared.route_path(ce.route[:], "", trim(start_type), trim(end_type))
		}
		tips := [4]f64{path.sx, path.sy, path.ex, path.ey}
		under, crossed := shared.fill_under(path.d, tips[:], fills[:], path.tokens)
		holder, has_holder := under.?
		// The upstream's `over`: the ink of the fill under the edge, '' for a casing, or undefined.
		over := ""
		has_over := has_holder || crossed
		if has_holder {
			over = shared.edge_ink(holder, resolved.line)
		}
		color: string
		if over != "" {
			color = over
		} else if stroke, ok := resolved.stroke.?; ok && stroke != "" {
			color = shared.esc(stroke)
		} else {
			color = "var(--_l)"
		}
		if has_over && over == "" {
			bg :: "var(--_bg)"
			strings.write_string(
				&casings,
				shared.casing(
					path.d,
					strings.concatenate(
						{
							mark(start_type, path.sx, path.sy, path.sdx, path.sdy, bg, bg),
							mark(end_type, path.ex, path.ey, path.edx, path.edy, bg, bg),
						},
					),
					resolved.line,
				),
			)
		}
		// Mermaid animates these dashes. A still picture keeps the dashes.
		dashes := edge.internal ? "2 3" : edge.dotted ? "5 4" : edge.animate ? "9 5" : ""
		marks := strings.concatenate(
			{
				mark(start_type, path.sx, path.sy, path.sdx, path.sdy, color),
				mark(end_type, path.ex, path.ey, path.edx, path.edy, color),
			},
		)
		strings.write_string(&edges_out, `<g class="diagram-edge diagram-`)
		strings.write_string(&edges_out, GRAPH_EDGE_TYPE_NAMES[edge.relationship_type])
		strings.write_string(&edges_out, shared.class_names(drop_relationship(edge.classes)))
		strings.write_string(&edges_out, `" data-id="`)
		strings.write_string(&edges_out, shared.esc_text(edge.id))
		strings.write_byte(&edges_out, '"')
		if over != "" {
			strings.write_string(&edges_out, ` stroke="`)
			strings.write_string(&edges_out, over)
			strings.write_byte(&edges_out, '"')
		}
		strings.write_string(&edges_out, resolved.line)
		strings.write_string(&edges_out, `><path d="`)
		strings.write_string(&edges_out, path.d)
		strings.write_byte(&edges_out, '"')
		if dashes != "" {
			strings.write_string(&edges_out, ` stroke-dasharray="`)
			strings.write_string(&edges_out, dashes)
			strings.write_byte(&edges_out, '"')
		}
		strings.write_string(&edges_out, "/>")
		strings.write_string(&edges_out, has_holder && over != "" ? shared.hollow_on(marks, holder) : marks)
		strings.write_string(&edges_out, "</g>")
		if label.width > 0 {
			x := ce.label_x
			y := ce.label_y
			semantic := edge.relationship_type == .Include || edge.relationship_type == .Extend
			strings.write_string(
				&labels_out,
				shared.edge_label_svg(edge.id, label, x, y, strings.concatenate({semantic ? ` fill="var(--_m)"` : "", resolved.text}), icons),
			)
		}
	}

	clusters_text := strings.to_string(clusters)
	edges_text := strings.to_string(edges_out)
	labels_text := strings.to_string(labels_out)
	svg := shared.svg_document(
		"usecase",
		width,
		height,
		size,
		options,
		{acc_title = model.acc_title, acc_descr = model.acc_descr},
		strings.concatenate(
			{
				shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
				clusters_text != "" ? strings.concatenate({`<g class="diagram-clusters">`, clusters_text, "</g>"}) : "",
				shared.casings_svg(strings.to_string(casings)),
				edges_text != "" ? strings.concatenate({`<g class="diagram-edges" fill="none" stroke="var(--_l)" stroke-linecap="round">`, edges_text, "</g>"}) : "",
				labels_text != "" ? strings.concatenate({`<g class="diagram-edge-labels" font-size="`, small_text, `">`, labels_text, "</g>"}) : "",
				`<g class="diagram-nodes">`,
				strings.to_string(nodes_out),
				"</g>",
			},
		),
	)

	return {svg, width, height, {}}
}

// A boundary's title sits in the middle of its top edge. Where edges enter through that edge it
// moves into the stretch between them that is nearest the middle, or the widest if none has room.
@(private = "file")
title_x :: proc(c: layout.CNode, width: f64, crossings: shared.Crossings) -> f64 {
	xs, found := crossings[shared.js_round(c.y - c.h / 2) + 0]
	if width == 0 || !found {
		return c.x
	}
	left := c.x - c.w / 2 + 6
	right := c.x + c.w / 2 - 6
	cuts := make([dynamic]f64)
	for x in xs {
		if x > left && x < right {
			append(&cuts, x)
		}
	}
	slice.stable_sort(cuts[:])
	append(&cuts, right)
	need := width / 2 + 6
	best := c.x
	best_off := math.INF_F64
	widest: f64 = 0
	from := left
	for cut in cuts {
		if cut - from >= 2 * need {
			x := layout.js_min(layout.js_max(c.x, from + need), cut - need)
			if abs(x - c.x) < best_off {
				best_off = abs(x - c.x)
				best = x
			}
		} else if best_off == math.INF_F64 && cut - from > widest {
			widest = cut - from
			best = (from + cut) / 2
		}
		from = cut
	}
	return best
}

@(private = "file")
left_label :: proc(label: shared.Label, x: f64, cy: f64, attrs: string, icons: Maybe(shared.Icon_Resolver)) -> string {
	if len(label.lines) < 2 {
		return shared.label_svg(label, x + label.width / 2, cy, attrs, icons)
	}
	b := strings.builder_make()
	for i in 0 ..< len(label.lines) {
		strings.write_string(
			&b,
			shared.label_svg(
				shared.label_line(label, i),
				x + label.widths[i] / 2,
				cy - label.height / 2 + shared.line_middle(label, i),
				attrs,
				icons,
			),
		)
	}
	return strings.to_string(b)
}
