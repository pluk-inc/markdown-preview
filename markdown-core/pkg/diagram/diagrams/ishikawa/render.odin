// Port of src/diagrams/ishikawa/render.ts.
package diagram_ishikawa

import "core:math"
import "core:strings"
import shared "../../shared"
import layout "../../layout"
import common "../common"

// How far a bone moves toward the tail for each unit it rises from the spine.
@(private = "file")
SLANT :: 0.5
// `Math.hypot(SLANT, 1)`, set once.
@(private = "file")
LENGTH: f64
@(private = "file")
FIRST_ROW :: 14
@(private = "file")
ROW_GAP :: 6
@(private = "file")
BONE_END :: 8
@(private = "file")
TWIG_STEP :: 22
@(private = "file")
STUB :: 18
@(private = "file")
TEXT_GAP :: 5
@(private = "file")
PAIR_GAP :: 26
@(private = "file")
HEAD_GAP :: 34
@(private = "file")
TAIL :: 28
@(private = "file")
BOX_PAD_X :: 10
@(private = "file")
BOX_PAD_Y :: 5

@(init, private = "file")
init_length :: proc "contextless" () {
	LENGTH = layout.js_hypot(SLANT, 1)
}

// A cause below a category. Bones at even depths run level, from the slanted bone above them
// toward the tail; bones at odd depths slant away from the spine, from the level bone above them.
@(private = "file")
Bone :: struct {
	label:    shared.Label,
	depth:    int,
	parent:   int,
	// Its place among its siblings, counted from the spine outward.
	slot:     int,
	kids:     int,
	// How far its row is from the spine.
	rise:     f64,
	// Where it meets its parent, measured level from the category's bone: 0 on it, negative toward the tail.
	at:       f64,
	// Where its text ends.
	text_end: f64,
}

@(private = "file")
Category :: struct {
	node:  ^Ishikawa_Node,
	label: shared.Label,
	box_w: f64,
	box_h: f64,
	bones: [dynamic]Bone,
	// The length of its bone, as distance from the spine.
	rise:  f64,
	// How far its causes reach toward the tail, measured level from its bone.
	reach: f64,
}

@(private = "file")
Frame :: struct {
	node:   ^Ishikawa_Node,
	depth:  int,
	parent: int,
	slot:   int,
	// Set when the bone was made and only its row is still to come.
	bone:   int,
}

// Gives every cause of a category a row of its own, so that no two texts can meet, and measures
// how far the whole of it reaches. A level bone takes the row nearest the spine and its twigs the
// rows beyond; a slanted twig takes the row beyond everything that hangs off it. The outline may
// be nested as deep as its indentation goes, so the walk keeps a stack of its own.
@(private = "file")
arrange :: proc(node: ^Ishikawa_Node, up: bool, measurer: shared.Text_Measurer, size: f64, small: f64) -> Category {
	label := shared.layout_label(node.text, false, measurer, size, 180)
	line_height := layout.js_round(small * 1.5)
	bones := make([dynamic]Bone)
	rows := make([dynamic]int)
	stack := make([dynamic]Frame)
	// Above the spine the first cause goes farthest out, so that the causes read from the top down.
	push :: proc(stack: ^[dynamic]Frame, children: []^Ishikawa_Node, depth: int, parent: int, up: bool) {
		n := len(children)
		for slot := n - 1; slot >= 0; slot -= 1 {
			append(stack, Frame{node = children[up ? n - 1 - slot : slot], depth = depth, parent = parent, slot = slot, bone = -1})
		}
	}
	push(&stack, node.children[:], 2, -1, up)
	for len(stack) > 0 {
		frame := pop(&stack)
		if frame.bone != -1 {
			append(&rows, frame.bone)
			continue
		}
		index := len(bones)
		append(
			&bones,
			Bone {
				label = shared.layout_label(frame.node.text, false, measurer, small, 200),
				depth = frame.depth,
				parent = frame.parent,
				slot = frame.slot,
				kids = len(frame.node.children),
			},
		)
		if frame.depth % 2 == 0 {
			append(&rows, index)
		} else {
			frame.bone = index
			append(&stack, frame)
		}
		push(&stack, frame.node.children[:], frame.depth + 1, index, up)
	}

	rise: f64 = FIRST_ROW
	for index in rows {
		height := layout.js_max(bones[index].label.height, line_height) + ROW_GAP
		bones[index].rise = rise + height / 2
		rise += height
	}
	box_w := label.width + 2 * BOX_PAD_X
	reach := box_w / 2
	for &bone in bones {
		if bone.depth % 2 == 0 {
			bone.at = bone.parent == -1 ? 0 : bones[bone.parent].at
			bone.text_end = bone.at - (bone.kids > 0 ? f64(bone.kids + 1) * TWIG_STEP : STUB) - TEXT_GAP
		} else {
			// Twigs stand along their level bone, the one nearest the spine nearest the tail.
			parent := &bones[bone.parent]
			bone.at = parent.at - f64(parent.kids - bone.slot) * TWIG_STEP
			bone.text_end = bone.at - TEXT_GAP
		}
		reach = layout.js_max(reach, bone.label.width - bone.text_end)
	}
	return {node = node, label = label, box_w = box_w, box_h = label.height + 2 * BOX_PAD_Y, bones = bones, rise = rise + BONE_END, reach = reach}
}

@(private = "file")
Draw_Data :: struct {
	model:   ^Ishikawa_Db,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_ishikawa :: proc(model: ^Ishikawa_Db, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	data := Draw_Data{model, config, options}
	return common.turn_to_fit(options, proc(data: rawptr, down: bool) -> (shared.Rendered, ^shared.Error) {
			d := (^Draw_Data)(data)
			return draw(d.model, d.config, d.options, down), nil
		}, &data)
}

// `px` of a category: where a bone at `at` meets the row at `rise`.
@(private = "file")
px :: proc "contextless" (ax, at, rise: f64) -> f64 {
	return ax + at - rise * SLANT
}

@(private = "file")
draw :: proc(model: ^Ishikawa_Db, _config: shared.Config, options: shared.Render_Options, down: bool) -> shared.Rendered {
	size := options.font_size.? or_else 16
	small := layout.js_round(size * 0.875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	if down {
		return vertical_causes(model, options)
	}
	root := model.root
	title := shared.layout_label(model.title.? or_else "", false, measurer, size, 4000, {.Bold})
	title_height := title.height > 0 ? title.height + 12 : 0

	body := ""
	min_x, max_x, min_y, max_y: f64
	if root != nil {
		head := shared.layout_label(root.text, false, measurer, size, 200, {.Bold})
		head_h := layout.js_max(head.height + 24, 48)
		head_w := head.width + 24 + head_h / 2
		categories := make([]Category, len(root.children))
		for node, i in root.children {
			categories[i] = arrange(node, i % 2 == 0, measurer, size, small)
		}
		// Even a category without causes has a bone long enough to carry its name clear of the head.
		for &category in categories {
			category.rise = layout.js_max(category.rise, head_h / 2 + 14)
		}

		// Categories meet the spine in pairs, one above and one below, each pair as far toward the
		// tail from the one before as the wider of the two needs.
		xs := make([dynamic]f64)
		x: f64 = -HEAD_GAP
		for i := 0; i < len(categories); i += 2 {
			if i > 0 {
				room: f64 = 0
				for side in 0 ..< 2 {
					before := i - 2 + side
					next := i + side
					if before < len(categories) {
						room = layout.js_max(room, categories[before].reach + (next < len(categories) ? categories[next].box_w / 2 : 0))
					}
				}
				x -= room + PAIR_GAP
			}
			append(&xs, x, x)
		}
		tail: f64 = len(categories) > 0 ? x - TAIL : -HEAD_GAP

		max_x = head_w
		min_x = tail
		min_y = -head_h / 2
		max_y = head_h / 2
		groups := strings.builder_make()
		for &category, i in categories {
			sign: f64 = i % 2 == 0 ? -1 : 1
			ax := xs[i]
			end_x := px(ax, 0, category.rise)
			end_y := sign * category.rise
			// The bone stops short of the spine to leave its arrowhead a clean point.
			trim: f64 = shared.ARROW - 1
			d := strings.builder_make()
			strings.write_byte(&d, 'M')
			strings.write_string(&d, shared.num(ax - (SLANT / LENGTH) * trim))
			strings.write_byte(&d, ',')
			strings.write_string(&d, shared.num((sign * trim) / LENGTH))
			strings.write_byte(&d, 'L')
			strings.write_string(&d, shared.num(end_x))
			strings.write_byte(&d, ',')
			strings.write_string(&d, shared.num(end_y))
			texts := strings.builder_make()
			for bone in category.bones {
				y := sign * bone.rise
				if bone.depth % 2 == 0 {
					strings.write_byte(&d, 'M')
					strings.write_string(&d, shared.num(px(ax, bone.at, bone.rise)))
					strings.write_byte(&d, ',')
					strings.write_string(&d, shared.num(y))
					strings.write_byte(&d, 'H')
					strings.write_string(&d, shared.num(px(ax, bone.text_end + TEXT_GAP, bone.rise)))
				} else {
					from := category.bones[bone.parent].rise
					strings.write_byte(&d, 'M')
					strings.write_string(&d, shared.num(px(ax, bone.at, from)))
					strings.write_byte(&d, ',')
					strings.write_string(&d, shared.num(sign * from))
					strings.write_byte(&d, 'L')
					strings.write_string(&d, shared.num(px(ax, bone.at, bone.rise)))
					strings.write_byte(&d, ',')
					strings.write_string(&d, shared.num(y))
				}
				right := px(ax, bone.text_end, bone.rise)
				strings.write_string(&texts, shared.label_svg(bone.label, right - bone.label.width / 2, y, bone.depth > 2 ? ` fill="var(--_m)"` : ""))
				min_x = layout.js_min(min_x, right - bone.label.width)
			}
			box_y := end_y + sign * (category.box_h / 2)
			min_x = layout.js_min(min_x, end_x - category.box_w / 2)
			max_x = layout.js_max(max_x, end_x + category.box_w / 2)
			min_y = layout.js_min(min_y, box_y - category.box_h / 2)
			max_y = layout.js_max(max_y, box_y + category.box_h / 2)
			text := strings.to_string(texts)
			strings.write_string(&groups, `<g class="diagram-ishikawa-category" data-id="`)
			strings.write_string(&groups, shared.esc_text(category.node.text))
			strings.write_string(&groups, `"><path class="diagram-ishikawa-bones" d="`)
			strings.write_string(&groups, strings.to_string(d))
			strings.write_string(&groups, `" fill="none" stroke="var(--_l)"/>`)
			strings.write_string(&groups, shared.marker("arrow_point", ax, 0, SLANT / LENGTH, -sign / LENGTH, "var(--_l)"))
			strings.write_string(&groups, `<rect x="`)
			strings.write_string(&groups, shared.num(end_x - category.box_w / 2))
			strings.write_string(&groups, `" y="`)
			strings.write_string(&groups, shared.num(box_y - category.box_h / 2))
			strings.write_string(&groups, `" width="`)
			strings.write_string(&groups, shared.num(category.box_w))
			strings.write_string(&groups, `" height="`)
			strings.write_string(&groups, shared.num(category.box_h))
			strings.write_string(&groups, `" fill="var(--_s)" stroke="var(--_b)"`)
			strings.write_string(&groups, shared.ROUNDED)
			strings.write_string(&groups, "/>")
			strings.write_string(&groups, shared.label_svg(category.label, end_x, box_y, ` class="diagram-label"`))
			if text != "" {
				strings.write_string(&groups, `<g class="diagram-ishikawa-causes" font-size="`)
				strings.write_string(&groups, shared.js_number(small))
				strings.write_string(&groups, `">`)
				strings.write_string(&groups, text)
				strings.write_string(&groups, "</g>")
			}
			strings.write_string(&groups, "</g>")
		}

		r := head_h / 2
		body = strings.concatenate(
			{
				`<path class="diagram-ishikawa-spine" d="M`,
				shared.num(tail),
				",0H",
				shared.num(-(shared.ARROW - 1)),
				`" fill="none" stroke="var(--_l)"/>`,
				shared.marker("arrow_point", 0, 0, 1, 0, "var(--_l)"),
				strings.to_string(groups),
				`<g class="diagram-ishikawa-head" data-id="`,
				shared.esc_text(root.text),
				`">`,
				`<path d="M0,`,
				shared.num(-r),
				"H",
				shared.num(head_w - r),
				"A",
				shared.num(r),
				",",
				shared.num(r),
				" 0 0 1 ",
				shared.num(head_w - r),
				",",
				shared.num(r),
				`H0Z" fill="var(--_s)" stroke="var(--_b)" stroke-linejoin="round"/>`,
				shared.label_svg(head, 12 + head.width / 2, 0, ` class="diagram-label" font-weight="var(--_hw)"`),
				"</g>",
			},
		)
	}

	inner := layout.js_max(max_x - min_x, title.width)
	width := math.ceil(inner + 2 * pad)
	height := math.ceil(max_y - min_y + title_height + 2 * pad)
	ox := pad + (inner - (max_x - min_x)) / 2 - min_x
	oy := pad + title_height - min_y
	svg := shared.svg_document(
		"ishikawa",
		width,
		height,
		size,
		options,
		{},
		strings.concatenate(
			{
				shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
				body != "" ? strings.concatenate({`<g transform="translate(`, shared.num(ox), ",", shared.num(oy), `)">`, body, "</g>"}) : "",
			},
		),
	)
	return {svg = svg, width = width, height = height}
}

@(private = "file")
Entry :: struct {
	node:   ^Ishikawa_Node,
	depth:  int,
	parent: int,
	x:      f64,
	y:      f64,
	w:      f64,
	h:      f64,
	label:  shared.Label,
}

@(private = "file")
vertical_causes :: proc(model: ^Ishikawa_Db, options: shared.Render_Options) -> shared.Rendered {
	size := options.font_size.? or_else 16
	small := layout.js_round(size * 0.875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	room := layout.js_max(140, (options.max_width.? or_else 320) - 2 * pad)
	title := shared.layout_label(model.title.? or_else "", false, measurer, size, common.title_room(options), {.Bold})
	order := make([dynamic]Entry)
	Pending :: struct {
		node:   ^Ishikawa_Node,
		depth:  int,
		parent: int,
	}
	pending := make([dynamic]Pending)
	if model.root != nil {
		append(&pending, Pending{model.root, 0, -1})
	}
	depth := 0
	for len(pending) > 0 {
		entry := pop(&pending)
		index := len(order)
		append(&order, Entry{node = entry.node, depth = entry.depth, parent = entry.parent})
		depth = max(depth, entry.depth)
		for i := len(entry.node.children) - 1; i >= 0; i -= 1 {
			append(&pending, Pending{entry.node.children[i], entry.depth + 1, index})
		}
	}
	indent := layout.js_min(20, layout.js_max(2, (room - 120) / f64(max(1, depth))))
	y := pad + (title.height != 0 ? title.height + 12 : 0)
	width := title.width
	nodes := strings.builder_make()
	edges := strings.builder_make()
	for &entry in order {
		entry.x = pad + f64(entry.depth) * indent
		label_room := layout.js_max(60, room - f64(entry.depth) * indent - 20)
		entry.label = common.break_label(
			shared.layout_label(entry.node.text, false, measurer, entry.depth < 2 ? size : small, label_room, entry.depth < 2 ? {.Bold} : {}),
			measurer,
			label_room,
		)
		entry.w = entry.label.width + 20
		entry.h = entry.label.height + 12
		entry.y = y
		y += entry.h + 12
		width = layout.js_max(width, entry.x - pad + entry.w)
		framed := entry.depth < 2
		strings.write_string(&nodes, `<g class="diagram-node `)
		strings.write_string(
			&nodes,
			entry.depth == 0 ? "diagram-ishikawa-head" : entry.depth == 1 ? "diagram-ishikawa-category" : "diagram-ishikawa-cause",
		)
		strings.write_string(&nodes, `" data-id="`)
		strings.write_string(&nodes, shared.esc_text(entry.node.text))
		strings.write_string(&nodes, `">`)
		if framed {
			strings.write_string(&nodes, `<rect x="`)
			strings.write_string(&nodes, shared.num(entry.x))
			strings.write_string(&nodes, `" y="`)
			strings.write_string(&nodes, shared.num(entry.y))
			strings.write_string(&nodes, `" width="`)
			strings.write_string(&nodes, shared.num(entry.w))
			strings.write_string(&nodes, `" height="`)
			strings.write_string(&nodes, shared.num(entry.h))
			strings.write_string(&nodes, `" rx="`)
			strings.write_string(&nodes, entry.depth == 0 ? "12" : "4")
			strings.write_string(&nodes, `" fill="var(--_s)" stroke="var(--_b)"/>`)
		}
		strings.write_string(
			&nodes,
			shared.label_svg(
				entry.label,
				entry.x + entry.w / 2,
				entry.y + entry.h / 2,
				strings.concatenate(
					{
						` class="diagram-label"`,
						entry.depth < 2 ? ` font-weight="var(--_hw)"` : "",
						entry.depth > 1 ? strings.concatenate({` font-size="`, shared.js_number(small), `"`}) : "",
					},
				),
			),
		)
		strings.write_string(&nodes, "</g>")
		if entry.parent >= 0 {
			parent := &order[entry.parent]
			gx := parent.x + indent / 2
			strings.write_string(&edges, `<path class="diagram-edge" d="M`)
			strings.write_string(&edges, shared.num(gx))
			strings.write_byte(&edges, ',')
			strings.write_string(&edges, shared.num(parent.y + parent.h))
			strings.write_byte(&edges, 'V')
			strings.write_string(&edges, shared.num(entry.y + entry.h / 2))
			strings.write_byte(&edges, 'H')
			strings.write_string(&edges, shared.num(entry.x))
			strings.write_string(&edges, `" fill="none" stroke="var(--_b)"/>`)
		}
	}
	total_width := math.ceil(width + 2 * pad)
	height := math.ceil(layout.js_max(pad + title.height, y - 12) + pad)
	content := strings.concatenate(
		{
			shared.label_svg(title, total_width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
			strings.to_string(edges),
			strings.to_string(nodes),
		},
	)
	return {svg = shared.svg_document("ishikawa", total_width, height, size, options, {}, content), width = total_width, height = height}
}
