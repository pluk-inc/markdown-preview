// Port of src/diagrams/state/render.ts.
package diagram_state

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
RANK_SEP :: 44
@(private = "file")
GROUP_PAD :: 16
@(private = "file")
REGION_PAD :: 10
@(private = "file")
PAD_X :: 16
@(private = "file")
PAD_Y :: 10
@(private = "file")
LOOP :: 26
@(private = "file")
FOLD :: 8
@(private = "file")
NOTE_WRAP :: 320
@(private = "file")
CORNER :: 10
@(private = "file")
BAR :: 8
@(private = "file")
SURFACE :: ` fill="var(--_s)" stroke="var(--_b)"`
@(private = "file")
RULE :: ` fill="none" stroke="var(--_b)"`

// const MERMAID_CLASSES = /(?:^| )statediagram-(?:state|cluster-alt|cluster|note)(?= |$)/g;
// `drop_mermaid_classes` is `text.replace(MERMAID_CLASSES, '')`.
@(private = "file")
drop_mermaid_classes :: proc(text: string) -> string {
	WORDS :: [4]string{"state", "cluster-alt", "cluster", "note"}
	PREFIX :: "statediagram-"
	// The end of a match whose word starts at `at`, or -1.
	match_word :: proc(text: string, at: int) -> int {
		if !strings.has_prefix(text[at:], PREFIX) {
			return -1
		}
		rest := at + len(PREFIX)
		for word in WORDS {
			if strings.has_prefix(text[rest:], word) {
				end := rest + len(word)
				if end == len(text) || text[end] == ' ' {
					return end
				}
			}
		}
		return -1
	}
	b: strings.Builder
	kept := 0
	for i := 0; i < len(text); {
		end := -1
		if i == 0 {
			end = match_word(text, 0)
		}
		if end == -1 && text[i] == ' ' {
			end = match_word(text, i + 1)
		}
		if end == -1 {
			i += 1
			continue
		}
		if b.buf == nil {
			strings.builder_init(&b, 0, len(text))
		}
		strings.write_string(&b, text[kept:i])
		kept = end
		i = end
	}
	if b.buf == nil {
		return text
	}
	strings.write_string(&b, text[kept:])
	return strings.to_string(b)
}

@(private = "file")
K :: enum u8 {
	State,
	Described,
	Start,
	End,
	Choice,
	Fork,
	Join,
	Note,
	Composite,
	Region,
	Hidden,
}

@(private = "file")
kind_of_shape :: proc(shape: Maybe(string)) -> K {
	switch shape.? or_else "" {
	case "rectWithTitle":
		return .Described
	case "stateStart":
		return .Start
	case "stateEnd":
		return .End
	case "choice":
		return .Choice
	case "fork":
		return .Fork
	case "join":
		return .Join
	case "note":
		return .Note
	case "divider":
		return .Hidden
	}
	return .State
}

@(private = "file")
CLASSES := [9]string {
	"diagram-node diagram-state",
	"diagram-node diagram-state",
	"diagram-node diagram-state-start",
	"diagram-node diagram-state-end",
	"diagram-node diagram-state-choice",
	"diagram-node diagram-state-fork",
	"diagram-node diagram-state-join",
	"diagram-note",
	"diagram-cluster diagram-state-composite",
}

@(private = "file")
View :: struct {
	// Absent for the unseen helpers the layout needs.
	node:    ^State_Node,
	kind:    K,
	style:   Maybe(shared.Resolved_Style),
	label:   shared.Label,
	lines:   [dynamic]shared.Label,
	w:       f64,
	h:       f64,
	title_h: f64,
}

@(private = "file")
vertical :: proc(dir: Maybe(layout.Dir)) -> bool {
	d, ok := dir.?
	return ok && (d == .TB || d == .BT)
}

@(private = "file")
number_option :: proc(config: shared.Config, key: string, fallback: f64) -> f64 {
	section, _ := shared.yaml_get(config, "state")
	state, _ := shared.yaml_record(section)
	value, _ := shared.yaml_get(state, key)
	n, ok := value.(f64)
	return ok && n > 0 ? layout.js_min(n, 2000) : fallback
}

// Mermaid keeps the quotes of a click statement's strings and strips them when it draws.
@(private = "file")
unquote :: proc(text: string) -> string {
	from := 0
	to := len(text)
	for from < to && text[from] == 34 {
		from += 1
	}
	for to > from && text[to - 1] == 34 {
		to -= 1
	}
	return text[from:to]
}

@(private = "file")
clamp_value :: proc(value, lo, hi: f64) -> f64 {
	return value < lo ? lo : value > hi ? hi : value
}

@(private = "file")
rect :: proc(x, y, w, h: f64, rest: string) -> string {
	return strings.concatenate(
		{`<rect x="`, shared.num(x), `" y="`, shared.num(y), `" width="`, shared.num(w), `" height="`, shared.num(h), `"`, rest, "/>"},
	)
}

@(private = "file")
group :: proc(dir: layout.Dir, pad_x, pad_top, pad_bottom: f64) -> layout.CNode {
	c := layout.cnode(0, 0)
	c.is_group = true
	c.dir = dir
	c.pad_x = pad_x
	c.pad_top = pad_top
	c.pad_bottom = pad_bottom
	return c
}

// What the upstream's closure for `turnToFit` captures.
@(private = "file")
Draw_Args :: struct {
	db:      ^State_Db,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_state :: proc(db: ^State_Db, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	args := Draw_Args{db, config, options}
	if !common.runs_across(state_direction(db)) {
		return draw(db, config, options, false), nil
	}
	turned :: proc(data: rawptr, down: bool) -> (shared.Rendered, ^shared.Error) {
		a := (^Draw_Args)(data)
		return draw(a.db, a.config, a.options, down), nil
	}
	return common.turn_to_fit(options, turned, &args)
}

// `-0` and `0` are one key of a `Map`.
@(private = "file")
key_of :: #force_inline proc(x: f64) -> f64 {
	return shared.js_round(x) + 0
}

// What the upstream's closures in `draw` share.
@(private = "file")
Drawing :: struct {
	views:    [dynamic]View,
	cnodes:   [dynamic]layout.CNode,
	logical:  []int,
	root_dir: layout.Dir,
	pad:      f64,
	dividers: strings.Builder,
}

@(private = "file")
add :: proc(d: ^Drawing, node: ^State_Node, kind: K, c: Maybe(layout.CNode)) -> int {
	append(&d.views, View{node = node, kind = kind})
	if cn, ok := c.?; ok {
		append(&d.cnodes, cn)
	}
	return len(d.views) - 1
}

// As in Mermaid, a composite that sets no direction runs top to bottom whatever surrounds it.
@(private = "file")
inner_dir :: proc(d: ^Drawing, composite: int) -> layout.Dir {
	return layout.direction(d.views[composite].node.dir.? or_else "")
}

// Whether the flow around a state runs top to bottom or bottom to top.
@(private = "file")
across :: proc(d: ^Drawing, i: int) -> bool {
	return vertical(d.logical[i] == -1 ? d.root_dir : inner_dir(d, d.logical[i]))
}

// Draws the dashed lines between the regions among a composite's members.
@(private = "file")
divide :: proc(d: ^Drawing, items: []int, left, top, right, bottom: f64) {
	regions := make([dynamic]int)
	for i in items {
		if d.views[i].kind == .Region {
			append(&regions, i)
		}
	}
	if len(regions) < 2 {
		return
	}
	lo :: proc(c: layout.CNode, x: bool) -> f64 {
		return x ? c.x - c.w / 2 : c.y - c.h / 2
	}
	hi :: proc(c: layout.CNode, x: bool) -> f64 {
		return x ? c.x + c.w / 2 : c.y + c.h / 2
	}
	pad := d.pad
	for x in ([2]bool{true, false}) {
		sorted := slice.clone(regions[:])
		Order :: struct {
			cnodes: []layout.CNode,
			x:      bool,
		}
		order := Order{d.cnodes[:], x}
		context.user_ptr = &order
		slice.stable_sort_by_cmp(sorted, proc(a, b: int) -> slice.Ordering {
			o := (^Order)(context.user_ptr)
			v := lo(o.cnodes[a], o.x) - lo(o.cnodes[b], o.x)
			if v != 0 && !math.is_nan(v) {
				return v < 0 ? .Less : .Greater
			}
			return a < b ? .Less : a > b ? .Greater : .Equal
		})
		apart := true
		for k in 1 ..< len(sorted) {
			if hi(d.cnodes[sorted[k - 1]], x) > lo(d.cnodes[sorted[k]], x) + 0.5 {
				apart = false
			}
		}
		if !apart {
			continue
		}
		for k in 1 ..< len(sorted) {
			at := shared.num((hi(d.cnodes[sorted[k - 1]], x) + lo(d.cnodes[sorted[k]], x)) / 2 + pad)
			strings.write_string(&d.dividers, `<path class="diagram-divider" d="M`)
			if x {
				strings.write_string(&d.dividers, at)
				strings.write_byte(&d.dividers, ',')
				strings.write_string(&d.dividers, shared.num(top))
				strings.write_byte(&d.dividers, 'V')
				strings.write_string(&d.dividers, shared.num(bottom))
			} else {
				strings.write_string(&d.dividers, shared.num(left))
				strings.write_byte(&d.dividers, ',')
				strings.write_string(&d.dividers, at)
				strings.write_byte(&d.dividers, 'H')
				strings.write_string(&d.dividers, shared.num(right))
			}
			strings.write_string(&d.dividers, `"/>`)
		}
		return
	}
	// Regions that sit neither side by side nor in a stack each get an outline.
	for i in regions {
		c := d.cnodes[i]
		strings.write_string(
			&d.dividers,
			rect(c.x - c.w / 2 + pad, c.y - c.h / 2 + pad, c.w, c.h, strings.concatenate({` class="diagram-divider" rx="`, shared.js_number(CORNER), `"`})),
		)
	}
}

// `Math.sign`.
@(private = "file")
sign :: proc(x: f64) -> f64 {
	return x > 0 ? 1 : x < 0 ? -1 : x
}

// Moves a route end from the layout box onto the drawn shape, and spreads the ends along a bar.
@(private = "file")
attach :: proc(d: ^Drawing, route: []f64, at: int, i: int) {
	c := d.cnodes[i]
	if c.is_group {
		return
	}
	view := d.views[i]
	bar := view.kind == .Fork || view.kind == .Join
	other := at == 0 ? 3 : at - 3
	pad := d.pad
	// 0 is the x axis and 1 the y axis; the end sits on a side that faces along `axis`.
	for axis in ([2]int{1, 0}) {
		extent := axis == 1 ? c.h : c.w
		drawn_extent := axis == 1 ? view.h : view.w
		breadth := axis == 1 ? view.w : view.h
		center := (axis == 1 ? c.y : c.x) + pad
		cross := (axis == 1 ? c.x : c.y) + pad
		delta := route[at + axis] - center
		if abs(abs(delta) - extent / 2) >= 0.5 {
			continue
		}
		route[at + axis] -= (sign(delta) * (extent - drawn_extent)) / 2
		if bar && breadth > drawn_extent {
			route[at + 1 - axis] = clamp_value(route[other + 1 - axis], cross - breadth / 2 + 6, cross + breadth / 2 - 6)
		}
		return
	}
}

// `turned` draws a diagram that runs across as one that runs down.
@(private = "file")
draw :: proc(db: ^State_Db, config: shared.Config, options: shared.Render_Options, turned: bool) -> shared.Rendered {
	graph := db.graph
	// State diagrams follow the flowchart curve.
	flowchart_section, _ := shared.yaml_get(config, "flowchart")
	flow, _ := shared.yaml_record(flowchart_section)
	curve_value, _ := shared.yaml_get(flow, "curve")
	curve, curve_is_string := curve_value.(string)
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	wrap_width := number_option(config, "wrappingWidth", 200)
	pad := options.padding.? or_else 8
	icons := options.icons
	root_dir := turned ? layout.Dir.TB : layout.direction(state_direction(db))
	no_label := shared.layout_label("", false, measurer, size, 0)
	text :: proc(raw: Maybe(string), measurer: shared.Text_Measurer, font_size: f64, wrap: f64, style := shared.Style{}) -> shared.Label {
		return shared.layout_label(raw.? or_else "", true, measurer, font_size, wrap, style)
	}

	d := Drawing {
		views    = make([dynamic]View),
		cnodes   = make([dynamic]layout.CNode),
		root_dir = root_dir,
		pad      = pad,
		dividers = strings.builder_make(),
	}
	index := make(map[string]int)
	for node in graph.nodes {
		if (node.shape.? or_else "") == "noteGroup" {
			continue
		}
		kind := node.is_group ? ((node.shape.? or_else "") == "divider" ? K.Region : K.Composite) : kind_of_shape(node.shape)
		index[node.id] = add(&d, node, kind, nil)
		d.views[len(d.views) - 1].label = no_label
	}
	states := len(d.views)

	logical := make([]int, states)
	d.logical = logical
	for i in 0 ..< states {
		parent := -1
		if parent_id, ok := d.views[i].node.parent_id.?; ok {
			parent = index[parent_id] or_else -1
		}
		logical[i] = parent != -1 && parent != i && d.views[parent].node.is_group ? parent : -1
	}
	// Composites that are redeclared inside each other form a ring with no way in from the root.
	// One member of each ring moves to the root, which leaves a tree.
	{
		kids := make([][dynamic]int, states)
		queue := make([dynamic]int)
		placed := make([]bool, states)
		for i in 0 ..< states {
			if logical[i] == -1 {
				placed[i] = true
				append(&queue, i)
			} else {
				append(&kids[logical[i]], i)
			}
		}
		done := 0
		settle :: proc(done: ^int, queue: ^[dynamic]int, kids: [][dynamic]int, placed: []bool) {
			for ; done^ < len(queue); done^ += 1 {
				for kid in kids[queue[done^]] {
					if placed[kid] {
						continue
					}
					placed[kid] = true
					append(queue, kid)
				}
			}
		}
		settle(&done, &queue, kids, placed)
		seen := make([]int, states)
		slice.fill(seen, -1)
		for i in 0 ..< states {
			if placed[i] {
				continue
			}
			ring := i
			for seen[ring] != i {
				seen[ring] = i
				ring = logical[ring]
			}
			logical[ring] = -1
			placed[ring] = true
			append(&queue, ring)
			settle(&done, &queue, kids, placed)
		}
	}
	owners := make([]int, states)
	slice.fill(owners, -1)
	for i in 0 ..< states {
		note_for, has := d.views[i].node.note_for.?
		if !has {
			continue
		}
		owner, found := index[note_for]
		if !found {
			continue
		}
		owners[i] = owner
		logical[i] = logical[owner]
	}

	degree := make([]int, states)
	noted := make([]bool, states)
	// When each state first takes part in a transition. Layout follows this order rather than
	// the order of declaration, so a state declared up front does not become the top of the flow.
	appear := make([dynamic]f64, states)
	slice.fill(appear[:], math.INF_F64)
	appeared := 0
	counts := make([]int, 2 * states)
	for edge in graph.edges {
		src, has_src := index[edge.start]
		dst, has_dst := index[edge.end]
		if !has_src || !has_dst {
			continue
		}
		if (edge.pattern.? or_else "") == "dashed" {
			noted[d.views[src].kind == .Note ? dst : src] = true
			continue
		}
		counts[2 * src] += 1
		degree[src] = max(degree[src], counts[2 * src])
		counts[2 * dst + 1] += 1
		degree[dst] = max(degree[dst], counts[2 * dst + 1])
		if appear[src] == math.INF_F64 {
			appear[src] = f64(appeared)
			appeared += 1
		}
		if appear[dst] == math.INF_F64 {
			appear[dst] = f64(appeared)
			appeared += 1
		}
	}

	for i in 0 ..< states {
		view := &d.views[i]
		node := view.node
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
		font_size := style.font_size.? or_else size
		view.style = style
		c: Maybe(layout.CNode)
		switch view.kind {
		case .Composite:
			view.label = text(node.label, measurer, font_size, 4000, text_style)
			view.title_h = view.label.height > 0 ? view.label.height + 12 : 0
			g := group(inner_dir(&d, i), GROUP_PAD, view.title_h + GROUP_PAD, GROUP_PAD)
			g.min_w = view.label.width + 2 * GROUP_PAD
			c = g
		case .Region:
			c = group(inner_dir(&d, i), REGION_PAD, REGION_PAD, REGION_PAD)
		case .Start:
			view.w = 14
			view.h = 14
		case .End:
			view.w = 18
			view.h = 18
		case .Choice:
			view.w = 30
			view.h = 30
		case .Fork, .Join:
			length := clamp_value(40 * f64(degree[i]) + 16, 72, 320)
			view.w = across(&d, i) ? length : BAR
			view.h = across(&d, i) ? BAR : length
		case .Hidden:
		case .Note:
			view.label = text(node.label, measurer, small, layout.js_max(wrap_width, NOTE_WRAP))
			view.w = view.label.width + 24
			view.h = view.label.height + 16
		case .State, .Described:
			view.label = text(node.label, measurer, font_size, wrap_width, text_style)
			width := view.label.width
			height := view.label.height + 2 * PAD_Y
			if view.kind == .Described {
				height += 14
				for line in node.description {
					label := text(line == "" ? " " : line, measurer, small, wrap_width, text_style)
					append(&view.lines, label)
					if label.width > width {
						width = label.width
					}
					height += label.height
				}
			}
			view.w = layout.js_max(width + 2 * PAD_X, 56)
			view.h = height
		}
		cn := c.? or_else layout.cnode(view.w, view.h)
		// The transitions on one side of a state's box spread along it, clear of its corners.
		if view.kind == .State || view.kind == .Described {
			cn.span = (across(&d, i) ? view.w : view.h) - 24
		}
		append(&d.cnodes, cn)
	}

	cedges := make([dynamic]layout.CEdge)
	edge_labels := make([dynamic]shared.Label)
	drawn := make([dynamic]^State_Edge)
	// The transitions each state makes to itself: how many, their widest label, and their labels' height.
	loop_count := make([]int, states)
	loop_width := make([]f64, states)
	loop_height := make([]f64, states)
	// A transition between a composite and a state inside it runs between that state and a point
	// just inside the composite, and is then drawn on to the composite's border.
	anchors := make(map[int]int)
	encloses :: proc(d: ^Drawing, composite: int, item: int) -> bool {
		if !d.cnodes[composite].is_group {
			return false
		}
		for p := d.logical[item]; p != -1; p = d.logical[p] {
			if p == composite {
				return true
			}
		}
		return false
	}
	anchor :: proc(d: ^Drawing, anchors: ^map[int]int, appear: ^[dynamic]f64, edge_count: int, composite: int, first: bool) -> int {
		anchors[edge_count] = composite
		append(appear, first ? -1 : math.INF_F64)
		return add(d, nil, .Hidden, layout.cnode(0, 0, composite))
	}
	for &edge in graph.edges {
		src, has_src := index[edge.start]
		dst, has_dst := index[edge.end]
		if !has_src || !has_dst {
			continue
		}
		label := text(edge.label, measurer, small, wrap_width)
		label_w := label.width > 0 ? label.width + 12 : 0
		if src == dst {
			loop_count[src] += 1
			loop_width[src] = layout.js_max(loop_width[src], label_w)
			loop_height[src] += label.height
		} else if encloses(&d, src, dst) {
			src = anchor(&d, &anchors, &appear, len(cedges), src, true)
		} else if encloses(&d, dst, src) {
			dst = anchor(&d, &anchors, &appear, len(cedges), dst, false)
		}
		append(&drawn, &edge)
		append(&edge_labels, label)
		append(
			&cedges,
			layout.CEdge {
				src = src,
				dst = dst,
				minlen = 1,
				label_w = label_w,
				label_h = label.height > 0 ? label.height + 4 : 0,
				route = make([dynamic]f64),
			},
		)
	}

	// A state with notes, or a composite with self-transitions, sits in an unseen group of its
	// own: the notes go beside the state, across the flow, without disturbing its transitions.
	for i in 0 ..< states {
		if owners[i] != -1 {
			continue
		}
		// Loops hang off the right, or below when the flow is horizontal, with their labels beyond them.
		room: f64 = 0
		if loop_count[i] > 0 {
			reach := LOOP + f64(loop_count[i] - 1) * 8
			room = across(&d, i) ? reach + loop_width[i] : reach * 0.75 + 4 + loop_height[i]
			if !d.cnodes[i].is_group {
				item := &d.cnodes[i]
				if across(&d, i) {
					item.w += 2 * room
					item.h = layout.js_max(item.h, loop_height[i])
				} else {
					item.h += 2 * room
					item.w = layout.js_max(item.w, loop_width[i])
				}
				room = 0
			}
		}
		if !noted[i] && room == 0 {
			d.cnodes[i].parent = logical[i]
			continue
		}
		c := across(&d, i) ? group(.LR, room, 0, 0) : group(.TB, 0, room, room)
		c.parent = logical[i]
		append(&appear, appear[i])
		parent := add(&d, nil, .Hidden, c)
		d.cnodes[i].parent = parent
	}
	for i in 0 ..< states {
		if owners[i] != -1 {
			d.cnodes[i].parent = d.cnodes[owners[i]].parent
		}
	}

	{
		// Numbers the tree so that, at every level, initial states come first and the rest follow
		// in the order the transitions introduce them.
		members := make([][dynamic]int, len(d.cnodes))
		top := make([dynamic]int)
		for i in 0 ..< len(d.cnodes) {
			p := d.cnodes[i].parent
			if p >= 0 {
				append(&members[p], i)
			} else {
				append(&top, i)
			}
		}
		Flow :: struct {
			views:  []View,
			appear: []f64,
		}
		flow_data := Flow{d.views[:], appear[:]}
		context.user_ptr = &flow_data
		by_flow :: proc(a, b: int) -> slice.Ordering {
			f := (^Flow)(context.user_ptr)
			initial :: proc(f: ^Flow, i: int) -> int {
				return f.views[i].kind == .Start ? 0 : 1
			}
			if v := initial(f, a) - initial(f, b); v != 0 {
				return v < 0 ? .Less : .Greater
			}
			if f.appear[a] != f.appear[b] {
				return f.appear[a] < f.appear[b] ? .Less : .Greater
			}
			return a < b ? .Less : a > b ? .Greater : .Equal
		}
		seq := 0
		slice.stable_sort_by_cmp(top[:], by_flow)
		slice.reverse(top[:])
		pending := top
		for len(pending) > 0 {
			i := pop(&pending)
			d.cnodes[i].seq = f64(seq)
			seq += 1
			inside := members[i][:]
			slice.stable_sort_by_cmp(inside, by_flow)
			for k := len(inside) - 1; k >= 0; k -= 1 {
				append(&pending, inside[k])
			}
		}
	}

	cnodes := d.cnodes[:]
	views := d.views[:]
	laid := layout.compound_layout(
		cnodes,
		cedges[:],
		root_dir,
		{
			node_sep = number_option(config, "nodeSpacing", NODE_SEP),
			edge_sep = EDGE_SEP,
			rank_sep = number_option(config, "rankSpacing", RANK_SEP),
			port_sep = 20,
			tracks = curve_is_string && (curve == "step" || curve == "stepBefore" || curve == "stepAfter"),
			straight = curve_is_string && curve == "linear",
			head_room = shared.marker_trim("arrow_point"),
		},
	)

	width := math.ceil(laid.width + 2 * pad)
	height := math.ceil(laid.height + 2 * pad)
	links := make([dynamic]shared.Link_Info)

	// Route points by rounded y, to find the edges that cross a composite's title bar.
	crossings := make(map[f64][dynamic]f64)
	for &e in cedges {
		route := e.route[:]
		for k := 3; k < len(route) - 3; k += 3 {
			key := key_of(route[k + 1])
			list := crossings[key] or_else make([dynamic]f64)
			append(&list, route[k])
			crossings[key] = list
		}
	}

	children := make([][dynamic]int, len(cnodes))
	order := make([dynamic]int)
	for i in 0 ..< len(cnodes) {
		p := cnodes[i].parent
		if p >= 0 {
			append(&children[p], i)
		} else {
			append(&order, i)
		}
	}
	roots := slice.clone(order[:])
	for q := 0; q < len(order); q += 1 {
		for child in children[order[q]] {
			append(&order, child)
		}
	}

	clusters := strings.builder_make()
	fills := make([dynamic]shared.Fill)
	nodes_out := strings.builder_make()
	notes_out := strings.builder_make()
	divide(&d, roots, pad / 2, pad / 2, width - pad / 2, height - pad / 2)

	for i in order {
		view := views[i]
		node := view.node
		if node == nil || view.style == nil || view.kind >= .Region {
			continue
		}
		style := view.style.?
		c := cnodes[i]
		x := c.x + pad
		y := c.y + pad
		w := view.w
		h := view.h
		ink := shared.ink_fill(style)
		label_attrs := strings.concatenate({` class="diagram-label"`, ink, style.text})
		body: string

		#partial switch view.kind {
		case .Composite:
			left := x - c.w / 2
			top := y - c.h / 2
			if shared.paints(style.shape) {
				append(&fills, shared.Fill{box = {left, top, left + c.w, top + c.h}, shape = style.shape})
			}
			body = rect(
				left,
				top,
				c.w,
				c.h,
				strings.concatenate(
					{
						` rx="`,
						shared.js_number(CORNER),
						`" fill="var(--_a)"`,
						shared.sets_fill(style.shape) ? "" : ` fill-opacity="0.5"`,
						` stroke="var(--_b)"`,
						style.shape,
					},
				),
			)
			if view.title_h > 0 {
				body = strings.concatenate(
					{
						body,
						`<path d="M`,
						shared.num(left),
						",",
						shared.num(top + view.title_h),
						"H",
						shared.num(left + c.w),
						`"`,
						RULE,
						style.line,
						"/>",
						shared.label_svg(
							view.label,
							title_x(c, view.label.width, crossings) + pad,
							top + view.title_h / 2,
							strings.concatenate({` class="diagram-cluster-label"`, ink, style.text}),
							icons,
						),
					},
				)
			}
			divide(&d, children[i][:], left, top + view.title_h, left + c.w, top + c.h)
		case .Start:
			body = strings.concatenate({`<circle r="7" fill="var(--_l)"`, style.shape, "/>"})
		case .End:
			body = strings.concatenate({`<circle r="8.5" fill="var(--_bg)" stroke="var(--_l)"`, style.line, `/><circle r="5" fill="var(--_l)"`, style.shape, "/>"})
		case .Choice:
			body = strings.concatenate(
				{
					`<polygon points="0,`,
					shared.num(-h / 2),
					" ",
					shared.num(w / 2),
					",0 0,",
					shared.num(h / 2),
					" ",
					shared.num(-w / 2),
					`,0"`,
					SURFACE,
					style.shape,
					"/>",
				},
			)
		case .Fork, .Join:
			body = rect(-w / 2, -h / 2, w, h, strings.concatenate({` rx="2" fill="var(--_l)"`, style.shape}))
		case .Note:
			r := shared.num(w / 2)
			b := shared.num(h / 2)
			fold := shared.num(w / 2 - FOLD)
			corner := shared.num(FOLD - h / 2)
			body = strings.concatenate(
				{
					`<path d="M-`,
					r,
					",-",
					b,
					"H",
					fold,
					"L",
					r,
					",",
					corner,
					"V",
					b,
					"H-",
					r,
					`Z" fill="var(--_bg)" stroke="var(--_b)"/>`,
					`<path d="M`,
					fold,
					",-",
					b,
					"V",
					corner,
					"H",
					r,
					`"`,
					RULE,
					"/>",
					shared.label_svg(view.label, 0, 0, strings.concatenate({` class="diagram-label" font-size="`, shared.js_number(small), `" fill="var(--_m)"`}), icons),
				},
			)
		case:
			body = rect(-w / 2, -h / 2, w, h, strings.concatenate({` rx="`, shared.num(layout.js_min(CORNER, h / 2)), `"`, SURFACE, style.shape}))
			if view.kind == .State {
				body = strings.concatenate({body, shared.label_svg(view.label, 0, 0, label_attrs, icons)})
				break
			}
			at := PAD_Y - h / 2 + view.label.height
			b := strings.builder_make()
			strings.write_string(&b, body)
			strings.write_string(&b, `<path d="M`)
			strings.write_string(&b, shared.num(-w / 2))
			strings.write_byte(&b, ',')
			strings.write_string(&b, shared.num(at + 6))
			strings.write_byte(&b, 'H')
			strings.write_string(&b, shared.num(w / 2))
			strings.write_byte(&b, '"')
			strings.write_string(&b, RULE)
			strings.write_string(&b, style.line)
			strings.write_string(&b, "/>")
			strings.write_string(&b, shared.label_svg(view.label, 0, at - view.label.height / 2, label_attrs, icons))
			at += 14
			line_attrs := strings.concatenate({` class="diagram-state-description" font-size="`, shared.js_number(small), `"`, ink, style.text})
			for line in view.lines {
				strings.write_string(&b, shared.label_svg(line, 0, at + line.height / 2, line_attrs, icons))
				at += line.height
			}
			body = strings.to_string(b)
		}

		if link, ok := db.links[node.id]; ok {
			// Entity codes are resolved first, so the URL is checked in the form a browser would follow.
			tooltip := shared.decode_entities(unquote(link.tooltip))
			if tooltip != "" {
				body = strings.concatenate({"<title>", shared.esc(tooltip), "</title>", body})
			}
			body = shared.linked(body, shared.safe_url(unquote(link.url)), node.id, &links, options, ` target="_blank"`)
		}
		out := view.kind == .Composite ? &clusters : view.kind == .Note ? &notes_out : &nodes_out
		strings.write_string(out, `<g class="`)
		strings.write_string(out, CLASSES[int(view.kind)])
		strings.write_string(out, shared.class_names(drop_mermaid_classes(node.css_classes)))
		strings.write_string(out, `" data-id="`)
		strings.write_string(out, shared.esc_text(node.id))
		strings.write_byte(out, '"')
		if view.kind != .Composite {
			strings.write_string(out, ` transform="translate(`)
			strings.write_string(out, shared.num(x))
			strings.write_byte(out, ',')
			strings.write_string(out, shared.num(y))
			strings.write_string(out, `)"`)
		}
		strings.write_byte(out, '>')
		strings.write_string(out, body)
		strings.write_string(out, "</g>")
	}

	reach := shared.side_reach()
	for i in 0 ..< len(cedges) {
		ce := &cedges[i]
		if ce.src == ce.dst || len(ce.route) < 6 || (drawn[i].pattern.? or_else "") == "dashed" {
			continue
		}
		shared.side_reach_add(&reach, ce.dst, shared.end_side(ce.route[:], len(ce.route) - 3, cnodes[ce.dst]), "arrow_point")
	}

	casings := strings.builder_make()
	edges_out := strings.builder_make()
	labels_out := strings.builder_make()
	loop_seen := make([]int, states)
	loop_text := make([]f64, states)
	for i in 0 ..< len(cedges) {
		ce := &cedges[i]
		edge := drawn[i]
		label := edge_labels[i]
		note := (edge.pattern.? or_else "") == "dashed"
		end_type := note ? "none" : "arrow_point"
		path: shared.Edge_Path
		if ce.src == ce.dst {
			a := cnodes[ce.src]
			view := views[ce.src]
			k := loop_seen[ce.src]
			loop_seen[ce.src] += 1
			// The loop hangs off a side the flow does not use: the right, or below when the flow is horizontal.
			side := across(&d, ce.src)
			w := a.is_group ? a.w : view.w
			h := a.is_group ? a.h : view.h
			out := (side ? w : h) / 2
			spread := layout.js_max(layout.js_min((side ? h : w) / 2 - 4, 8 + f64(k) * 6), 2)
			reach := LOOP + f64(k) * 8
			hyp := math.hypot(reach, spread)
			trim := shared.marker_trim(end_type) / (hyp != 0 && !math.is_nan(hyp) ? hyp : 1)
			// Offsets are given for a loop on the right and turned a quarter for one below.
			Loop :: struct {
				x, y, out: f64,
				side:      bool,
			}
			lp := Loop{a.x + pad, a.y + pad, out, side}
			px :: proc(l: Loop, dx, dy: f64) -> f64 {
				return l.x + (l.side ? l.out + dx : -dy)
			}
			py :: proc(l: Loop, dx, dy: f64) -> f64 {
				return l.y + (l.side ? dy : l.out + dx)
			}
			pt :: proc(l: Loop, dx, dy: f64) -> string {
				return strings.concatenate({shared.num(px(l, dx, dy)), ",", shared.num(py(l, dx, dy))})
			}
			path = {
				d   = strings.concatenate(
					{
						"M",
						pt(lp, 0, -spread),
						"C",
						pt(lp, reach, -2 * spread),
						" ",
						pt(lp, reach, 2 * spread),
						" ",
						pt(lp, reach * trim, spread + spread * trim),
					},
				),
				ex  = px(lp, 0, spread),
				ey  = py(lp, 0, spread),
				edx = px(lp, -reach, -spread) - px(lp, 0, 0),
				edy = py(lp, -reach, -spread) - py(lp, 0, 0),
			}
			length := math.hypot(path.edx, path.edy)
			if length == 0 || math.is_nan(length) {
				length = 1
			}
			path.edx /= length
			path.edy /= length
			// Labels stack beyond the outermost loop, in the order of their transitions.
			furthest := LOOP + f64(loop_count[ce.src] - 1) * 8
			below := loop_text[ce.src] + label.height / 2
			loop_text[ce.src] += label.height
			ce.label_x = side ? a.x + out + furthest + 4 + ce.label_w / 2 : a.x
			ce.label_y = side ? a.y - loop_height[ce.src] / 2 + below : a.y + out + furthest * 0.75 + 4 + below
		} else {
			route := make([dynamic]f64, len(ce.route), len(ce.route) + 3)
			copy(route[:], ce.route[:])
			leaves := shared.side_reach_of(reach, ce.src, shared.end_side(route[:], 0, cnodes[ce.src]))
			arrives := shared.side_reach_of(reach, ce.dst, shared.end_side(route[:], len(route) - 3, cnodes[ce.dst]))
			for k := 0; k < len(route); k += 3 {
				route[k] += pad
				route[k + 1] += pad
			}
			attach(&d, route[:], 0, ce.src)
			attach(&d, route[:], len(route) - 3, ce.dst)
			if composite, ok := anchors[i]; ok && len(route) >= 6 {
				g := cnodes[composite]
				inward := views[ce.src].kind == .Hidden
				at := inward ? 0 : len(route) - 3
				g_dir, has_dir := g.dir.?
				near := (has_dir && (g_dir == .TB || g_dir == .LR)) == inward
				point: [3]f64
				if vertical(g.dir) {
					point = {route[at], g.y + pad + (near ? views[composite].title_h - g.h / 2 : g.h / 2), 0}
				} else {
					point = {g.x + pad + (near ? -g.w / 2 : g.w / 2), route[at + 1], 1}
				}
				if inward {
					inject_at(&route, 0, point[0], point[1], point[2])
				} else {
					append(&route, point[0], point[1], point[2])
				}
			}
			path = shared.route_path(route[:], curve_is_string ? curve : "", 0, shared.marker_trim(end_type), leaves, arrives)
		}
		tips := [2]f64{path.ex, path.ey}
		over, has_over := shared.over_fills(path.d, tips[:], fills[:], "", path.tokens).?
		if has_over && over == "" {
			strings.write_string(&casings, shared.edge_casing(path, "none", end_type))
		}
		strings.write_string(&edges_out, `<g class="diagram-edge `)
		if note {
			strings.write_string(&edges_out, `diagram-note-edge" stroke="`)
			strings.write_string(&edges_out, has_over && over != "" ? over : "var(--_b)")
			strings.write_string(&edges_out, `" stroke-dasharray="3 4`)
		} else if has_over && over != "" {
			strings.write_string(&edges_out, `diagram-transition" stroke="`)
			strings.write_string(&edges_out, over)
		} else {
			strings.write_string(&edges_out, "diagram-transition")
		}
		strings.write_string(&edges_out, `" data-id="`)
		strings.write_string(&edges_out, shared.esc_text(edge.id))
		strings.write_string(&edges_out, `"><path d="`)
		strings.write_string(&edges_out, path.d)
		strings.write_string(&edges_out, `"/>`)
		strings.write_string(&edges_out, shared.marker(end_type, path.ex, path.ey, path.edx, path.edy, has_over && over != "" ? over : "var(--_l)"))
		strings.write_string(&edges_out, "</g>")
		if label.width > 0 {
			x := ce.label_x + pad
			y := ce.label_y + pad
			strings.write_string(&labels_out, shared.edge_label_svg(edge.id, label, x, y, "", icons))
		}
	}

	clusters_text := strings.to_string(clusters)
	dividers_text := strings.to_string(d.dividers)
	edges_text := strings.to_string(edges_out)
	labels_text := strings.to_string(labels_out)
	titled := shared.with_title(
		db.title.? or_else "",
		measurer,
		size,
		pad,
		width,
		height,
		strings.concatenate(
			{
				clusters_text != "" ? strings.concatenate({`<g class="diagram-clusters">`, clusters_text, "</g>"}) : "",
				dividers_text != "" ? strings.concatenate({`<g class="diagram-dividers" stroke-dasharray="4 4"`, RULE, ">", dividers_text, "</g>"}) : "",
				shared.casings_svg(strings.to_string(casings)),
				edges_text != "" ? strings.concatenate({`<g class="diagram-edges" fill="none" stroke="var(--_l)" stroke-linecap="round">`, edges_text, "</g>"}) : "",
				labels_text != "" ? strings.concatenate({`<g class="diagram-edge-labels" font-size="`, shared.js_number(small), `">`, labels_text, "</g>"}) : "",
				`<g class="diagram-nodes">`,
				strings.to_string(nodes_out),
				strings.to_string(notes_out),
				"</g>",
			},
		),
	)
	svg := shared.svg_document(
		"state",
		titled.width,
		titled.height,
		size,
		options,
		{acc_title = db.acc_title.? or_else "", acc_descr = db.acc_descr.? or_else ""},
		titled.content,
	)

	return {svg, titled.width, titled.height, links[:]}
}

// Picks where a composite's title sits in its title bar so that edges entering from above do not cross it.
@(private = "file")
title_x :: proc(c: layout.CNode, width: f64, crossings: map[f64][dynamic]f64) -> f64 {
	xs, found := crossings[key_of(c.y - c.h / 2)]
	if !found || width == 0 {
		return c.x
	}
	left := c.x - c.w / 2
	half := width / 2
	best := c.x
	best_gap: f64 = -1
	for x in ([3]f64{c.x, left + GROUP_PAD + half, left + c.w - GROUP_PAD - half}) {
		gap := math.INF_F64
		for cx in xs {
			if cx > left && cx < left + c.w {
				gap = layout.js_min(gap, abs(cx - x) - half)
			}
		}
		if gap >= 6 {
			return x
		}
		if gap > best_gap + 0.5 {
			best_gap = gap
			best = x
		}
	}
	return best
}
