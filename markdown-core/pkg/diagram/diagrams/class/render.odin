// Port of src/diagrams/class/render.ts.
package diagram_class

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
GROUP_PAD :: 20
@(private = "file")
LOOP :: 26
@(private = "file")
PAD_X :: 12
@(private = "file")
TITLE_PAD :: 8
@(private = "file")
SECTION_PAD :: 6
@(private = "file")
EMPTY_SECTION :: 10
@(private = "file")
MIN_WIDTH :: 64
@(private = "file")
FOLD :: 8
@(private = "file")
LINE :: "var(--_l)"

@(private = "file")
is_target :: proc(target: string) -> bool {
	return target == "_self" || target == "_blank" || target == "_parent" || target == "_top"
}

@(private = "file")
number_option :: proc(config: shared.Config, key: string, fallback: f64) -> f64 {
	value, _ := shared.yaml_get(config, key)
	n, ok := value.(f64)
	return ok && n > 0 ? layout.js_min(n, 2000) : fallback
}

@(private = "file")
Line :: struct {
	text:       string,
	width:      f64,
	classifier: string,
}

// An annotation is its text, or a label where it has math.
@(private = "file")
Annotation :: union {
	string,
	shared.Label,
}

@(private = "file")
View :: struct {
	node:         ^Graph_Node,
	style:        shared.Resolved_Style,
	label:        shared.Label,
	w:            f64,
	h:            f64,
	loops:        int,
	annotations:  []Annotation,
	attributes:   []Line,
	methods:      []Line,
	title_h:      f64,
	attributes_h: f64,
	font_size:    f64,
}

@(private = "file")
End :: struct {
	route:  ^[dynamic]f64,
	at:     int,
	toward: f64,
	order:  int,
	room:   f64,
	side:   int,
	// Whether the text of this end goes on the right of, or below, its line.
	after:  bool,
}

@(private = "file")
member_line :: proc(member: ^Class_Member, measurer: shared.Text_Measurer, size: f64, mono: bool) -> Line {
	text := shared.js_trim(shared.decode_entities(get_display_details(member).display_text))
	style: shared.Style
	if member.classifier == "*" {
		style += {.Italic}
	}
	if mono {
		style += {.Mono}
	}
	return {text, shared.measure(measurer, text, size, style), member.classifier}
}

// What the upstream's closures `fitted` and `draw` share.
@(private = "file")
Draw_Args :: struct {
	db:      ^Class_Db,
	config:  shared.Config,
	options: shared.Render_Options,
	down:    bool,
}

render_class :: proc(db: ^Class_Db, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	tightened :: proc(data: rawptr, tight: bool) -> (shared.Rendered, ^shared.Error) {
		a := (^Draw_Args)(data)
		return draw(a.db, a.config, a.options, a.down, tight), nil
	}
	fitted :: proc(data: rawptr, down: bool) -> (shared.Rendered, ^shared.Error) {
		a := (^Draw_Args)(data)
		args := a^
		args.down = down
		return common.tighten(args.options, tightened, &args)
	}
	args := Draw_Args{db, config, options, false}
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

// /[";]font-family:/.test(text)
@(private = "file")
RE_FONT_FAMILY :: proc(text: string) -> bool {
	for at := 0; true; {
		k := strings.index(text[at:], "font-family:")
		if k == -1 {
			return false
		}
		k += at
		if k > 0 && (text[k - 1] == '"' || text[k - 1] == ';') {
			return true
		}
		at = k + 1
	}
	return false
}

// The state that the upstream's closures in `draw` share.
@(private = "file")
Drawing :: struct {
	db:           ^Class_Db,
	options:      shared.Render_Options,
	measurer:     shared.Text_Measurer,
	monospaced:   bool,
	size:         f64,
	small:        f64,
	tiny:         f64,
	tiny_height:  f64,
	hide_empty:   bool,
	// The caches of `classStyle`.
	effect:       map[string]string,
	from_defs:    map[string][][2]string,
	kept_keys:    [dynamic]string,
	kept:         map[string]string,
	// The bounds that `card` widens.
	min_x, min_y: f64,
	max_x, max_y: f64,
	cards:        [dynamic]Card,
	links:        [dynamic]shared.Link_Info,
}

@(private = "file")
Card :: struct {
	text:   string,
	math:   Maybe(shared.Label),
	x:      f64,
	y:      f64,
	w:      f64,
	h:      f64,
	parent: int,
}

// Explicit class fonts override monospace.
@(private = "file")
mono :: proc(d: ^Drawing, style: shared.Resolved_Style) -> bool {
	return d.monospaced && !RE_FONT_FAMILY(style.text)
}

// Keep annotations and cardinalities literal unless math is typeset.
@(private = "file")
math_text :: proc(d: ^Drawing, raw: string, font_size: f64) -> Maybe(shared.Label) {
	if !strings.contains(raw, "$$") {
		return nil
	}
	label := shared.layout_label(raw, false, d.measurer, font_size, 4000)
	for line in label.lines {
		if shared.has_math(line) {
			return label
		}
	}
	return nil
}

@(private = "file")
card_width :: proc(d: ^Drawing, raw: string) -> f64 {
	if raw == "" {
		return 0
	}
	if label, ok := math_text(d, raw, d.tiny).?; ok {
		return label.width
	}
	return shared.measure(d.measurer, shared.decode_entities(raw), d.tiny, {})
}

// A class may carry the declarations of many classDefs many times over. Each distinct declaration
// is checked once, and only the last value of each property that has an effect is resolved.
@(private = "file")
keep :: proc(d: ^Drawing, decl: string) {
	prop, ok := d.effect[decl]
	if !ok {
		one := shared.resolve_style({decl})
		prop =
			one.shape == "" && one.text == "" \
			? "" \
			: shared.js_lower(shared.js_trim(decl[:max(0, strings.index_byte(decl, ':'))]))
		d.effect[decl] = prop
	}
	if prop != "" {
		kept_set(d, prop, decl)
	}
}

@(private = "file")
kept_set :: proc(d: ^Drawing, prop: string, decl: string) {
	if prop not_in d.kept {
		append(&d.kept_keys, prop)
	}
	d.kept[prop] = decl
}

@(private = "file")
class_style :: proc(d: ^Drawing, cls: ^Class_Node) -> shared.Resolved_Style {
	clear(&d.kept_keys)
	clear(&d.kept)
	base, ok := d.from_defs[cls.css_classes]
	if !ok {
		for name in strings.split(cls.css_classes, " ") {
			if def, has := d.db.style_classes.values[name]; has {
				for s in def.styles {
					for part in strings.split(s, ",") {
						keep(d, part)
					}
				}
			}
		}
		entries := make([][2]string, len(d.kept_keys))
		for k, i in d.kept_keys {
			entries[i] = {k, d.kept[k]}
		}
		base = entries
		d.from_defs[cls.css_classes] = base
	} else {
		for entry in base {
			kept_set(d, entry[0], entry[1])
		}
	}
	for s in cls.styles {
		keep(d, s)
	}
	if len(d.kept_keys) == 0 {
		return shared.resolve_style(nil)
	}
	values := make([]string, len(d.kept_keys))
	for k, i in d.kept_keys {
		values[i] = d.kept[k]
	}
	return shared.resolve_style(values)
}

@(private = "file")
base_view :: proc(node: ^Graph_Node, label: shared.Label, w, h: f64, font_size: f64) -> View {
	return {node = node, style = shared.resolve_style(nil), label = label, w = w, h = h, loops = 0, font_size = font_size}
}

@(private = "file")
class_view :: proc(d: ^Drawing, node: ^Graph_Node, cls: ^Class_Node) -> View {
	style := class_style(d, cls)
	font_size := style.font_size.? or_else d.size
	member_size := shared.js_round(font_size * 0.875)
	line_height := shared.js_round(member_size * 1.5)
	// The generic type is escaped so that `<T>` is not read as a tag.
	generic := ""
	if cls.type != "" {
		escaped, _ := strings.replace_all(common.parse_generic_types(cls.type), "<", "&lt;")
		escaped, _ = strings.replace_all(escaped, ">", "&gt;")
		generic = strings.concatenate({"&lt;", escaped, "&gt;"})
	}
	title_style: shared.Style = {.Bold}
	if style.italic {
		title_style += {.Italic}
	}
	label := shared.layout_label(strings.concatenate({cls.label, generic}), false, d.measurer, font_size, 4000, title_style)
	annotations: []Annotation
	if len(cls.annotations) > 0 {
		annotations = make([]Annotation, len(cls.annotations))
		for a, i in cls.annotations {
			if m, ok := math_text(d, strings.concatenate({"«", shared.js_trim(a), "»"}), d.tiny).?; ok {
				annotations[i] = m
			} else {
				annotations[i] = strings.concatenate({"«", shared.js_trim(shared.decode_entities(a)), "»"})
			}
		}
	}
	member_mono := mono(d, style)
	attributes: []Line
	if len(cls.members) > 0 {
		attributes = make([]Line, len(cls.members))
		for m, i in cls.members {
			attributes[i] = member_line(m, d.measurer, member_size, member_mono)
		}
	}
	methods: []Line
	if len(cls.methods) > 0 {
		methods = make([]Line, len(cls.methods))
		for m, i in cls.methods {
			methods[i] = member_line(m, d.measurer, member_size, member_mono)
		}
	}
	inner := label.width
	annotations_h: f64 = 0
	for a in annotations {
		switch v in a {
		case string:
			inner = layout.js_max(inner, shared.measure(d.measurer, v, d.tiny, {}))
			annotations_h += d.tiny_height
		case shared.Label:
			inner = layout.js_max(inner, v.width)
			annotations_h += layout.js_max(d.tiny_height, v.height)
		}
	}
	for line in attributes {
		inner = layout.js_max(inner, line.width)
	}
	for line in methods {
		inner = layout.js_max(inner, line.width)
	}
	sections := !(d.hide_empty && len(attributes) == 0 && len(methods) == 0)
	section :: proc(sections: bool, count: int, line_height: f64) -> f64 {
		return !sections ? 0 : count > 0 ? 2 * SECTION_PAD + f64(count) * line_height : EMPTY_SECTION
	}
	title_h := 2 * TITLE_PAD + annotations_h + layout.js_max(label.height, shared.js_round(font_size * 1.5))
	attributes_h := section(sections, len(attributes), line_height)
	return {
		node = node,
		style = style,
		label = label,
		w = layout.js_max(inner + 2 * PAD_X, MIN_WIDTH),
		h = title_h + attributes_h + section(sections, len(methods), line_height),
		loops = 0,
		annotations = annotations,
		attributes = attributes,
		methods = methods,
		title_h = title_h,
		attributes_h = attributes_h,
		font_size = font_size,
	}
}

@(private = "file")
card :: proc(d: ^Drawing, parent: int, raw: string, width: f64, x, y: f64, side: int, after: bool) {
	if raw == "" {
		return
	}
	math := math_text(d, raw, d.tiny)
	h := d.tiny_height
	if m, ok := math.?; ok {
		h = layout.js_max(d.tiny_height, m.height)
	}
	cx := x
	cy := y
	if side & 1 != 0 {
		cx += (side == 3 ? -1 : 1) * (5 + width / 2)
		cy += (after ? 1 : -1) * (7 + h / 2)
	} else {
		cx += (after ? 1 : -1) * (9 + width / 2)
		cy += (side == 0 ? -1 : 1) * (3 + h / 2)
	}
	append(&d.cards, Card{text = shared.decode_entities(raw), math = math, x = cx, y = cy, w = width, h = h, parent = parent})
	d.min_x = layout.js_min(d.min_x, cx - width / 2)
	d.max_x = layout.js_max(d.max_x, cx + width / 2)
	d.min_y = layout.js_min(d.min_y, cy - h / 2)
	d.max_y = layout.js_max(d.max_y, cy + h / 2)
}

// `turned` draws a diagram that runs across as one that runs down. `tight` gives up the room
// that keeps a namespace's name clear of an edge coming in beside it.
@(private = "file")
draw :: proc(db: ^Class_Db, config: shared.Config, options: shared.Render_Options, turned: bool, tight: bool) -> shared.Rendered {
	section, _ := shared.yaml_get(config, "class")
	conf, _ := shared.yaml_record(section)
	hierarchical_value, _ := shared.yaml_get(conf, "hierarchicalNamespaces")
	hierarchical, is_bool := hierarchical_value.(bool)
	graph := build_class_graph(db, !(is_bool && hierarchical == false))
	hide_value, _ := shared.yaml_get(conf, "hideEmptyMembersBox")
	hide_empty, hide_is_bool := hide_value.(bool)
	size := options.font_size.? or_else 16
	d := Drawing {
		db          = db,
		options     = options,
		measurer    = options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace"),
		monospaced  = .Members in (options.monospace.? or_else {}),
		size        = size,
		small       = shared.js_round(size * 0.875),
		tiny        = shared.js_round(size * 0.8),
		hide_empty  = hide_is_bool && hide_empty,
		effect      = make(map[string]string),
		from_defs   = make(map[string][][2]string),
		kept_keys   = make([dynamic]string),
		kept        = make(map[string]string),
		cards       = make([dynamic]Card),
		links       = make([dynamic]shared.Link_Info),
	}
	d.tiny_height = shared.js_round(d.tiny * 1.4)
	small := d.small
	tiny := d.tiny
	tiny_height := d.tiny_height
	measurer := d.measurer
	pad := options.padding.? or_else 8
	root_dir := turned ? layout.Dir.TB : layout.direction(db.direction)

	n := len(graph.nodes)
	children := make([]i32, n)
	for node in graph.nodes {
		if node.parent >= 0 {
			children[node.parent] += 1
		}
	}

	// Namespaces that an edge may cross into are made wide enough for the title to sit beside it.
	crossed := make([]u8, n)
	for edge in graph.edges {
		if edge.source < 0 || edge.target < 0 {
			continue
		}
		a := graph.nodes[edge.source].parent
		b := graph.nodes[edge.target].parent
		if a == b {
			continue
		}
		for g := a; g >= 0 && crossed[g] == 0; g = graph.nodes[g].parent {
			crossed[g] = 1
		}
		for g := b; g >= 0 && crossed[g] == 0; g = graph.nodes[g].parent {
			crossed[g] = 1
		}
	}

	views := make([dynamic]View, 0, n)
	cnodes := make([dynamic]layout.CNode, 0, n)
	for &node, i in graph.nodes {
		view: View
		c: layout.CNode
		if node.is_group {
			label := shared.layout_label(node.label, false, measurer, size, 4000)
			view = base_view(&node, label, 0, 0, size)
			if children[i] > 0 {
				c = layout.cnode(0, 0)
				c.is_group = true
				c.pad_x = GROUP_PAD
				c.pad_top = label.height > 0 ? label.height + 16 : GROUP_PAD
				c.pad_bottom = GROUP_PAD
				c.min_w = label.width + 2 * GROUP_PAD - 12 + (crossed[i] == 1 && !tight ? layout.js_min(label.width + 24, 240) : 0)
			} else {
				view.w = layout.js_max(label.width + 2 * GROUP_PAD, 80)
				view.h = label.height + 2 * GROUP_PAD
				c = layout.cnode(view.w, view.h)
			}
		} else if node.class_node != nil {
			view = class_view(&d, &node, node.class_node)
			c = layout.cnode(view.w, view.h)
		} else if node.shape == .note {
			label := shared.layout_label(node.label, true, measurer, small, 260)
			view = base_view(&node, label, layout.js_max(label.width + 2 * PAD_X, 40), label.height + 2 * TITLE_PAD, small)
			c = layout.cnode(view.w, view.h)
		} else {
			label := shared.layout_label(node.label, false, measurer, small, 200)
			view = base_view(&node, label, layout.js_max(label.width, 12) + 4, layout.js_max(label.height, 12), small)
			c = layout.cnode(view.w, view.h)
		}
		c.parent = node.parent
		c.seq = f64(i)
		append(&views, view)
		append(&cnodes, c)
	}

	cedges := make([dynamic]layout.CEdge)
	drawn := make([dynamic]^Graph_Edge)
	edge_labels := make([dynamic]shared.Label)
	start_room := make([dynamic]f64)
	end_room := make([dynamic]f64)
	// Edges leave one side of a class and arrive at the other, so a class with many of them
	// is widened until they, and the text at their ends, fit side by side.
	crowd := make([]f64, len(views) * 4)
	meet :: proc(crowd: []f64, item: int, slot: int, room: f64) {
		crowd[item * 4 + slot] += 1
		if room > crowd[item * 4 + slot + 1] {
			crowd[item * 4 + slot + 1] = room
		}
	}
	for &edge in graph.edges {
		if edge.source < 0 || edge.target < 0 {
			continue
		}
		label := shared.layout_label(edge.label.? or_else "", true, measurer, small, 200)
		start_w := card_width(&d, edge.start_label_right)
		end_w := card_width(&d, edge.end_label_left)
		if edge.source == edge.target {
			views[edge.source].loops += 1
			cnodes[edge.source].w += 2 * (LOOP + (label.width > 0 ? label.width + 12 : 0))
		} else {
			meet(crowd, edge.source, 0, start_w)
			meet(crowd, edge.target, 2, end_w)
		}
		append(&start_room, start_w)
		append(&end_room, end_w)
		append(&drawn, &edge)
		append(&edge_labels, label)
		append(
			&cedges,
			layout.CEdge {
				src = edge.source,
				dst = edge.target,
				minlen = 1,
				label_w = label.width > 0 ? label.width + 12 : 0,
				label_h = label.height > 0 ? label.height + 4 : 0,
				route = make([dynamic]f64),
				label_x = 0,
				label_y = 0,
			},
		)
	}

	if root_dir == .TB || root_dir == .BT {
		for i in 0 ..< len(views) {
			if views[i].node.class_node == nil {
				continue
			}
			need: f64 = 0
			for slot := 0; slot < 4; slot += 2 {
				count := crowd[i * 4 + slot]
				room := crowd[i * 4 + slot + 1]
				if count > 1 {
					need = layout.js_max(need, (count - 1) * (room > 0 ? room + 24 : 14) + 24)
				}
			}
			need = layout.js_min(need, 480)
			if need > views[i].w {
				cnodes[i].w += need - views[i].w
				views[i].w = need
			}
		}
	}

	lettered := false
	for i := 0; i < len(drawn) && !lettered; i += 1 {
		lettered = start_room[i] > 0 || end_room[i] > 0
	}
	// Cardinalities at both ends of a vertical edge need room for their height between the ranks.
	tall_cards: f64 = 0
	if root_dir == .TB || root_dir == .BT {
		card_height :: proc(d: ^Drawing, raw: string) -> f64 {
			if raw == "" {
				return 0
			}
			h: f64 = 0
			if m, ok := math_text(d, raw, d.tiny).?; ok {
				h = m.height
			}
			return layout.js_max(d.tiny_height, h)
		}
		for edge in drawn {
			tall_cards = layout.js_max(tall_cards, card_height(&d, edge.start_label_right) + card_height(&d, edge.end_label_left) - 2 * tiny_height)
		}
	}
	laid := layout.compound_layout(
		cnodes[:],
		cedges[:],
		root_dir,
		{
			node_sep = number_option(conf, "nodeSpacing", NODE_SEP),
			edge_sep = EDGE_SEP,
			rank_sep = number_option(conf, "rankSpacing", lettered ? RANK_SEP + 16 : RANK_SEP) + tall_cards,
			port_sep = 20,
			apart = true,
		},
	)

	// Every edge reaches the middle of a side. Where several share a side they are spread along it,
	// in the order of where they come from. An end with text runs straight for the length of the text,
	// which sits beside it on the side the line then bends toward, away from the neighbors that bend
	// the other way. Neighbors are set apart far enough for the text between them.
	side_keys := make([dynamic]int)
	sides := make(map[int][dynamic]^End)
	attach :: proc(
		side_keys: ^[dynamic]int,
		sides: ^map[int][dynamic]^End,
		cnodes: []layout.CNode,
		views: []View,
		ce: ^layout.CEdge,
		at: int,
		item: int,
		room: f64,
		order: int,
	) -> ^End {
		route := &ce.route
		c := cnodes[item]
		side := shared.end_side(route[:], at, c)
		if side < 0 {
			return nil
		}
		slack := (c.w - views[item].w) / 2
		if side == 1 {
			route[at] -= slack
		} else if side == 3 {
			route[at] += slack
		}
		across := side & 1
		toward := route[(at == 0 ? 3 : at - 3) + across]
		bend := toward - route[at + across]
		end := new(End)
		end^ = {route, at, toward, order, room, side, across != 0 ? bend > 0 : bend >= 0}
		key := item * 4 + side
		if list, ok := &sides[key]; ok {
			append(list, end)
		} else {
			list := make([dynamic]^End)
			append(&list, end)
			sides[key] = list
			append(side_keys, key)
		}
		return end
	}
	starts := make([]^End, len(cedges))
	ends := make([]^End, len(cedges))
	for i in 0 ..< len(cedges) {
		ce := &cedges[i]
		routed := ce.src != ce.dst && len(ce.route) >= 6
		if routed {
			starts[i] = attach(&side_keys, &sides, cnodes[:], views[:], ce, 0, ce.src, start_room[i], i)
			ends[i] = attach(&side_keys, &sides, cnodes[:], views[:], ce, len(ce.route) - 3, ce.dst, end_room[i], i)
		}
	}
	// Whether a point lies on the border of one of the namespaces around a class.
	on_border :: proc(cnodes: []layout.CNode, item: int, x, y: f64) -> bool {
		for g, hops := cnodes[item].parent, 0; g >= 0 && hops < 10000; g, hops = cnodes[g].parent, hops + 1 {
			c := cnodes[g]
			dx := abs(x - c.x)
			dy := abs(y - c.y)
			if (abs(dy - c.h / 2) < 0.5 && dx <= c.w / 2 + 0.5) || (abs(dx - c.w / 2) < 0.5 && dy <= c.h / 2 + 0.5) {
				return true
			}
		}
		return false
	}
	gaps := make([dynamic]f64)
	for key in side_keys {
		list := sides[key]
		if len(list) < 2 {
			continue
		}
		item := key >> 2
		across := key & 1
		length := across != 0 ? views[item].h : views[item].w
		slice.stable_sort_by(list[:], proc(a, b: ^End) -> bool {
			d := a.toward - b.toward
			if d != 0 && d == d {
				return d < 0
			}
			return a.order < b.order
		})
		total: f64 = 0
		for j := 0; j + 1 < len(list); j += 1 {
			a := list[j]
			b := list[j + 1]
			gap: f64 = across != 0 ? 20 : 24
			if a.room > 0 && a.after {
				gap += across != 0 ? tiny_height + 6 : a.room
			}
			if b.room > 0 && !b.after {
				gap += across != 0 ? tiny_height + 6 : b.room
			}
			if j >= len(gaps) {
				resize(&gaps, j + 1)
			}
			gaps[j] = gap
			total += gap
		}
		scale := layout.js_min(1, (length - 24) / total)
		if scale <= 0 {
			continue
		}
		at := (across != 0 ? cnodes[item].y : cnodes[item].x) - (total * scale) / 2
		for j in 0 ..< len(list) {
			route := list[j].route
			end := list[j].at
			// An edge that crosses the border of the class's namespace close by runs straight to it:
			// the point where it crosses moves into line with its end.
			step := end == 0 ? 3 : -3
			first := end + step
			border := -1
			for k := first; k >= 0 && k < len(route) && abs(route[k + across] - route[first + across]) < 0.5; k += step {
				if on_border(cnodes[:], item, route[k], route[k + 1]) {
					border = k
					break
				}
			}
			if border >= 0 && abs(route[first + across] - at) <= 24 {
				for k := first; k != border + step; k += step {
					route[k + across] = at
				}
			}
			route[end + across] = at
			// `gaps[j]` past the gaps of this list is an old value or undefined (NaN), and is not used after.
			at += (j < len(gaps) ? gaps[j] : math.nan_f64()) * scale
		}
	}

	straighten :: proc(route: ^[dynamic]f64, end: ^End, room: f64, first: bool, tiny_height: f64) {
		if end == nil || room <= 0 {
			return
		}
		across := end.side & 1
		at := first ? 0 : len(route) - 3
		along := at + 1 - across
		reach := abs(route[(first ? 3 : at - 3) + 1 - across] - route[along])
		length := layout.js_min(across != 0 ? room + 10 : tiny_height + 6, reach * 0.35)
		if length < 4 {
			return
		}
		point := [3]f64{route[at], route[at + 1], route[at + 2]}
		point[1 - across] += (end.side == 0 || end.side == 3 ? -1 : 1) * length
		inject_at_elems(route, first ? 3 : at, point[0], point[1], point[2])
	}
	for i in 0 ..< len(cedges) {
		straighten(&cedges[i].route, starts[i], start_room[i], true, tiny_height)
		straighten(&cedges[i].route, ends[i], end_room[i], false, tiny_height)
	}

	d.min_x = 0
	d.min_y = 0
	d.max_x = laid.width
	d.max_y = laid.height
	loop_seen := make(map[int]int)
	loop_at := make([]int, len(cedges))
	for i in 0 ..< len(cedges) {
		ce := &cedges[i]
		edge := drawn[i]
		route := ce.route[:]
		if ce.src == ce.dst {
			k := loop_seen[ce.src] or_else 0
			loop_seen[ce.src] = k + 1
			loop_at[i] = k
			c := cnodes[ce.src]
			view := views[ce.src]
			x := c.x + view.w / 2
			spread := layout.js_min(view.h / 2 - 4, 8 + f64(k) * 6)
			card(&d, ce.src, edge.start_label_right, start_room[i], x, c.y - spread, 1, false)
			card(&d, ce.dst, edge.end_label_left, end_room[i], x, c.y + spread, 1, true)
			ce.label_x = c.x + view.w / 2 + LOOP + f64(k) * 8 + 4 + ce.label_w / 2
			ce.label_y = c.y
		} else if len(route) >= 6 {
			last := len(route) - 3
			from := starts[i]
			to := ends[i]
			card(&d, ce.src, edge.start_label_right, start_room[i], route[0], route[1], from != nil ? from.side : 2, from != nil ? from.after : true)
			card(&d, ce.dst, edge.end_label_left, end_room[i], route[last], route[last + 1], to != nil ? to.side : 0, to != nil ? to.after : true)
		}
	}

	if available, ok := options.max_width.?; ok && available > 0 && d.max_x - d.min_x + 2 * pad > available {
		all := make([]layout.CNode, len(cnodes) + len(d.cards))
		copy(all, cnodes[:])
		for item, i in d.cards {
			c := layout.cnode(item.w, item.h, item.parent)
			c.x = item.x
			c.y = item.y
			all[len(cnodes) + i] = c
		}
		wrapped, has := layout.wrap_components(all, cedges[:], layout.js_max(1, available - 2 * pad), number_option(conf, "nodeSpacing", NODE_SEP))
		if has {
			copy(cnodes[:], all[:len(cnodes)])
			for &item, i in d.cards {
				item.x = all[len(cnodes) + i].x
				item.y = all[len(cnodes) + i].y
			}
			d.min_x = 0
			d.min_y = 0
			d.max_x = wrapped.width
			d.max_y = wrapped.height
		}
	}

	ox := pad - d.min_x
	oy := pad - d.min_y
	width := math.ceil(d.max_x - d.min_x + 2 * pad)
	height := math.ceil(d.max_y - d.min_y + 2 * pad)

	crossings := make(shared.Crossings)
	if len(graph.nodes) > 0 && graph.nodes[0].is_group {
		for e in cedges {
			shared.mark_crossings(&crossings, e.route[:])
		}
	}

	num :: shared.num
	clusters := strings.builder_make()
	struck_titles := strings.builder_make()
	nodes_out := strings.builder_make()
	for i in 0 ..< len(views) {
		view := &views[i]
		c := cnodes[i]
		node := view.node
		x := c.x + ox
		y := c.y + oy
		id := shared.esc_text(node.id)
		w := c.is_group ? c.w : view.w
		h := c.is_group ? c.h : view.h
		if node.is_group {
			title_x := c.is_group ? shared.cluster_title_x(c, view.label.width, crossings, GROUP_PAD) : c.x
			title_y := y - h / 2 + 8 + view.label.height / 2
			title_attrs := ` class="diagram-cluster-label" fill="var(--_m)"`
			struck := c.is_group && shared.title_crossed(c, view.label.width, title_x, crossings)
			if struck {
				strings.write_string(&struck_titles, shared.struck_title(view.label, title_x + ox, title_y, title_attrs, id, cnodes[:], i))
			}
			strings.write_string(
				&clusters,
				strings.concatenate(
					{
						`<g class="diagram-cluster diagram-namespace" data-id="`,
						id,
						`">`,
						`<rect x="`,
						num(x - w / 2),
						`" y="`,
						num(y - h / 2),
						`" width="`,
						num(w),
						`" height="`,
						num(h),
						`" fill="var(--_a)" fill-opacity="0.5" stroke="var(--_b)"`,
						shared.ROUNDED,
						"/>",
						struck ? "" : shared.label_svg(view.label, title_x + ox, title_y, title_attrs),
						"</g>",
					},
				),
			)
			continue
		}
		at := strings.concatenate({` transform="translate(`, num(x), ",", num(y), `)"`})
		if node.class_node != nil {
			strings.write_string(&nodes_out, class_svg(&d, view, node.class_node, id, at))
		} else if node.shape == .note {
			r := w / 2
			t := -h / 2
			strings.write_string(
				&nodes_out,
				strings.concatenate(
					{
						`<g class="diagram-node diagram-note" data-id="`,
						id,
						`"`,
						at,
						">",
						`<path d="M`,
						num(-r),
						",",
						num(t),
						"H",
						num(r - FOLD),
						"L",
						num(r),
						",",
						num(t + FOLD),
						"V",
						num(-t),
						"H",
						num(-r),
						`Z" fill="var(--_a)" stroke="var(--_b)" stroke-linejoin="round"/>`,
						`<path d="M`,
						num(r - FOLD),
						",",
						num(t),
						"V",
						num(t + FOLD),
						"H",
						num(r),
						`" fill="none" stroke="var(--_b)" stroke-linejoin="round"/>`,
						shared.label_svg(view.label, 0, 0, strings.concatenate({` class="diagram-label" font-size="`, shared.js_number(small), `"`}), options.icons),
						"</g>",
					},
				),
			)
		} else {
			strings.write_string(
				&nodes_out,
				strings.concatenate(
					{
						`<g class="diagram-node diagram-interface" data-id="`,
						id,
						`"`,
						at,
						">",
						shared.label_svg(view.label, 0, 0, strings.concatenate({` class="diagram-label" font-size="`, shared.js_number(small), `"`}), options.icons),
						"</g>",
					},
				),
			)
		}
	}

	edges_out := strings.builder_make()
	labels_out := strings.builder_make()
	for i in 0 ..< len(cedges) {
		ce := &cedges[i]
		edge := drawn[i]
		label := edge_labels[i]
		start_type := edge.arrow_type_start
		end_type := edge.arrow_type_end
		start_trim := class_marker_trim(start_type)
		end_trim := class_marker_trim(end_type)
		path: shared.Edge_Path
		if ce.src == ce.dst {
			c := cnodes[ce.src]
			view := views[ce.src]
			k := f64(loop_at[i])
			x := c.x + ox + view.w / 2
			y := c.y + oy
			spread := layout.js_min(view.h / 2 - 4, 8 + k * 6)
			reach := LOOP + k * 8
			path = {
				d   = strings.concatenate(
					{
						"M",
						num(x + start_trim),
						",",
						num(y - spread),
						"C",
						num(x + reach + start_trim),
						",",
						num(y - spread),
						" ",
						num(x + reach + end_trim),
						",",
						num(y + spread),
						" ",
						num(x + end_trim),
						",",
						num(y + spread),
					},
				),
				sx  = x,
				sy  = y - spread,
				sdx = -1,
				sdy = 0,
				ex  = x,
				ey  = y + spread,
				edx = -1,
				edy = 0,
			}
		} else {
			route := ce.route[:]
			for k := 0; k < len(route); k += 3 {
				route[k] += ox
				route[k + 1] += oy
			}
			path = shared.route_path(route, "", start_trim, end_trim)
		}
		attrs := edge.pattern == .dashed ? ` stroke-dasharray="6 4"` : edge.pattern == .dotted ? ` stroke-dasharray="2 4"` : ""
		strings.write_string(
			&edges_out,
			strings.concatenate(
				{
					`<g class="diagram-edge`,
					edge.pattern == .dotted ? " diagram-note-edge" : " diagram-relation",
					`" data-id="`,
					shared.esc_text(edge.id),
					`">`,
					`<path d="`,
					path.d,
					`"`,
					attrs,
					"/>",
					class_marker(start_type, path.sx, path.sy, path.sdx, path.sdy, LINE),
					class_marker(end_type, path.ex, path.ey, path.edx, path.edy, LINE),
					"</g>",
				},
			),
		)
		if label.width > 0 {
			x := ce.label_x + ox
			y := ce.label_y + oy
			strings.write_string(&labels_out, shared.edge_label_svg(edge.id, label, x, y, "", options.icons))
		}
	}

	cards_out := strings.builder_make()
	for item in d.cards {
		if m, ok := item.math.?; ok {
			strings.write_string(&cards_out, shared.label_svg(m, item.x + ox, item.y + oy, ` class="diagram-cardinality"`, options.icons))
		} else {
			strings.write_string(
				&cards_out,
				strings.concatenate(
					{
						`<text class="diagram-cardinality" x="`,
						num(item.x + ox),
						`" y="`,
						num(item.y + oy + tiny * 0.35),
						`" text-anchor="middle">`,
						shared.esc(item.text),
						"</text>",
					},
				),
			)
		}
	}

	clusters_text := strings.to_string(clusters)
	edges_text := strings.to_string(edges_out)
	struck_text := strings.to_string(struck_titles)
	labels_text := strings.to_string(labels_out)
	cards_text := strings.to_string(cards_out)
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
				edges_text != "" ? strings.concatenate({`<g class="diagram-edges" fill="none" stroke="`, LINE, `" stroke-linecap="round">`, edges_text, "</g>"}) : "",
				struck_text != "" ? strings.concatenate({`<g class="diagram-cluster-titles">`, struck_text, "</g>"}) : "",
				labels_text != "" ? strings.concatenate({`<g class="diagram-edge-labels" font-size="`, shared.js_number(small), `">`, labels_text, "</g>"}) : "",
				cards_text != "" ? strings.concatenate({`<g class="diagram-cardinalities" font-size="`, shared.js_number(tiny), `" fill="var(--_m)">`, cards_text, "</g>"}) : "",
				`<g class="diagram-nodes">`,
				strings.to_string(nodes_out),
				"</g>",
			},
		),
	)
	svg := shared.svg_document(
		"class",
		titled.width,
		titled.height,
		size,
		options,
		{acc_title = db.acc_title.? or_else "", acc_descr = db.acc_descr.? or_else ""},
		titled.content,
	)

	return {svg, titled.width, titled.height, d.links[:]}
}

@(private = "file")
class_svg :: proc(d: ^Drawing, view: ^View, cls: ^Class_Node, id: string, at: string) -> string {
	num :: shared.num
	w := view.w
	h := view.h
	style := view.style
	options := d.options
	tiny := d.tiny
	tiny_height := d.tiny_height
	left := -w / 2
	top := -h / 2
	member_size := shared.js_round(view.font_size * 0.875)
	line_height := shared.js_round(member_size * 1.5)
	body := strings.builder_make()
	strings.write_string(
		&body,
		strings.concatenate(
			{
				`<rect x="`,
				num(left),
				`" y="`,
				num(top),
				`" width="`,
				num(w),
				`" height="`,
				num(h),
				`" fill="var(--_s)" stroke="var(--_b)"`,
				shared.rounded(style.shape),
				"/>",
			},
		),
	)
	ink := shared.ink_fill(style)
	first := top + view.title_h
	second := first + view.attributes_h
	if h > view.title_h {
		stroke := ""
		if s, ok := style.stroke.?; ok && s != "" {
			stroke = strings.concatenate({` style="stroke:`, shared.esc(s), `"`})
		}
		strings.write_string(
			&body,
			strings.concatenate(
				{
					`<path class="diagram-divider" d="M`,
					num(left),
					",",
					num(first),
					"H",
					num(-left),
					"M",
					num(left),
					",",
					num(second),
					"H",
					num(-left),
					`" fill="none" stroke="var(--_b)"`,
					stroke,
					"/>",
				},
			),
		)
	}
	muted := ink != "" ? ink : ` fill="var(--_m)"`
	y := top + TITLE_PAD
	for annotation in view.annotations {
		switch a in annotation {
		case string:
			strings.write_string(
				&body,
				strings.concatenate(
					{
						`<text class="diagram-annotation" x="0" y="`,
						num(y + tiny_height / 2 + tiny * 0.35),
						`" text-anchor="middle" font-size="`,
						shared.js_number(tiny),
						`"`,
						muted,
						">",
						shared.esc(a),
						"</text>",
					},
				),
			)
			y += tiny_height
		case shared.Label:
			ah := layout.js_max(tiny_height, a.height)
			strings.write_string(
				&body,
				shared.label_svg(
					a,
					0,
					y + ah / 2,
					strings.concatenate({` class="diagram-annotation" font-size="`, shared.js_number(tiny), `"`, muted}),
					options.icons,
				),
			)
			y += ah
		}
	}
	title_size := view.font_size == d.size ? "" : strings.concatenate({` font-size="`, num(view.font_size), `"`})
	strings.write_string(
		&body,
		shared.label_svg(
			view.label,
			0,
			(y + first - TITLE_PAD) / 2,
			strings.concatenate({` class="diagram-label"`, title_size, ` font-weight="var(--_hw)"`, ink, style.text}),
			options.icons,
		),
	)
	lines :: proc(list: []Line, kind: string, from: f64, line_height, member_size, left: f64, style: shared.Resolved_Style) -> string {
		out := strings.builder_make()
		baseline := from + SECTION_PAD + line_height / 2 + member_size * 0.35
		for line in list {
			mark: string
			if line.classifier == "$" {
				mark = strings.concatenate(
					{
						` diagram-static"`,
						style.text != "" ? strings.concatenate({style.text[:len(style.text) - 1], `text-decoration:underline"`}) : ` style="text-decoration:underline"`,
					},
				)
			} else if line.classifier == "*" {
				mark = strings.concatenate({` diagram-abstract" font-style="italic"`, style.text})
			} else {
				mark = strings.concatenate({`"`, style.text})
			}
			strings.write_string(
				&out,
				strings.concatenate(
					{
						`<text class="diagram-member diagram-`,
						kind,
						mark,
						` x="`,
						num(left + PAD_X),
						`" y="`,
						num(baseline),
						`">`,
						shared.esc(line.text),
						"</text>",
					},
				),
			)
			baseline += line_height
		}
		return strings.to_string(out)
	}
	if len(view.attributes) > 0 || len(view.methods) > 0 {
		strings.write_string(
			&body,
			strings.concatenate(
				{
					`<g class="diagram-members" font-size="`,
					shared.js_number(member_size),
					`"`,
					ink,
					mono(d, style) ? strings.concatenate({` font-family="`, shared.FONT_MONO, `"`}) : "",
					">",
					lines(view.attributes, "attribute", first, line_height, member_size, left, style),
					lines(view.methods, "method", second, line_height, member_size, left, style),
					"</g>",
				},
			),
		)
	}
	text := strings.to_string(body)
	if tooltip, ok := cls.tooltip.?; ok && tooltip != "" {
		text = strings.concatenate({"<title>", shared.esc_text(tooltip), "</title>", text})
	}
	if link, ok := cls.link.?; ok && link != "" {
		target := ""
		if t, has := cls.link_target.?; has && t != "" && is_target(t) {
			target = strings.concatenate({` target="`, t, `"`})
		}
		text = shared.linked(text, link, cls.id, &d.links, options, target)
	}
	return strings.concatenate(
		{`<g class="diagram-node diagram-class`, shared.class_names(drop_default(cls.css_classes)), `" data-id="`, id, `"`, at, ">", text, "</g>"},
	)
}
