// Port of src/diagrams/c4/layout.ts.
package diagram_c4

import "core:math"
import "core:strings"
import shared "../../shared"
import layout "../../layout"

@(private = "file")
SHAPE_W :: 216
@(private = "file")
SHAPE_MIN_H :: 64
@(private = "file")
PAD_X :: 14
@(private = "file")
PAD_Y :: 12
// Room between two columns for the label of a line across them, clear of an arrowhead on either side,
// with an arrowhead's length to spare for a word a little wider than the label room.
@(private = "file")
GAP_X :: NARROW + LABEL_PAD + 3 * shared.ARROW
@(private = "file")
GAP_Y :: 88
// Room for a relation to run along the inside of a boundary.
GROUP_PAD :: LANE + 8
@(private = "file")
GROUP_GAP :: 48
// Where a boundary's heading starts, from its top-left corner.
HEAD_LEFT :: 16
HEAD_TOP :: 10

// Shape keywords Mermaid accepts in $shape, $sprite or $tags, as names of the shared shapes.
@(private = "file")
form_of_name :: proc(name: string) -> (string, bool) {
	switch name {
	case "person":
		return "person", true
	case "box":
		return "rect", true
	case "rounded":
		return "rect", true
	case "component":
		return "rect", true
	case "cylinder":
		return "cyl", true
	case "database":
		return "cyl", true
	case "db":
		return "cyl", true
	case "queue":
		return "h-cyl", true
	case "pipe":
		return "h-cyl", true
	}
	return "", false
}

Node :: struct {
	using box: Box,
	shape:     ^C4_Shape,
	// Type, name, technology, description.
	labels:    [4]shared.Label,
	text_h:    f64,
}

Group :: struct {
	using box: Box,
	boundary:  ^C4_Boundary,
	kids:      [dynamic]^Group,
	nodes:     [dynamic]^Node,
	// Name, type, description.
	labels:    []shared.Label,
	head:      f64,
	head_w:    f64,
	head_x:    f64,
}

Layout :: struct {
	// The boundaries that are drawn, parents before children. The first is the unnamed top level.
	order: [dynamic]^Group,
	boxes: map[^C4_Element]^Box,
}

@(private = "file")
form_of :: proc(shape: ^C4_Shape) -> string {
	if explicit, ok := form_of_name(shared.js_lower(shape.shape.? or_else "")); ok {
		return explicit
	}
	if explicit, ok := form_of_name(shared.js_lower(shape.sprite.? or_else "")); ok {
		return explicit
	}
	if tags, ok := shape.tags.?; ok && tags != "" {
		rest := tags
		for tag in strings.split_iterator(&rest, ",") {
			if form, found := form_of_name(shared.js_lower(shared.js_trim(tag))); found {
				return form
			}
		}
	}
	kind := shape.kind
	return(
		strings.has_suffix(kind, "person") ? "person" : strings.has_suffix(kind, "_db") ? "cyl" : strings.has_suffix(kind, "_queue") ? "h-cyl" : "rect" \
	)
}

@(private = "file")
measure :: proc(shape: ^C4_Shape, measurer: shared.Text_Measurer, size: f64, small: f64, width: f64 = SHAPE_W) -> ^Node {
	form := form_of(shape)
	cap_w: f64 = form == "h-cyl" ? 36 : 0
	cap_h: f64 = form == "person" ? HEAD : form == "cyl" ? 24 : 0
	inner := width - 2 * PAD_X - cap_w
	techn, has_techn := shape.techn.?
	kind, _ := strings.replace_all(shape.kind, "_", " ")
	labels := [4]shared.Label {
		shared.layout_label(strings.concatenate({"«", kind, "»"}), false, measurer, small - 1, inner),
		shared.layout_label(shape.label, false, measurer, size, inner, {.Bold}),
		shared.layout_label(has_techn && techn != "" ? strings.concatenate({"[", techn, "]"}) : "", false, measurer, small, inner),
		shared.layout_label(shape.descr.? or_else "", false, measurer, small, inner),
	}
	tw: f64 = 0
	text_h: f64 = labels[3].height > 0 ? 4 : 0
	for label in labels {
		tw = layout.js_max(tw, label.width)
		text_h += label.height
	}
	node := new(Node)
	node^ = {
		shape = shape,
		labels = labels,
		text_h = text_h,
		box = {
			form = form,
			x = 0,
			y = 0,
			w = layout.js_max(width, tw + 2 * PAD_X + cap_w),
			h = layout.js_max(SHAPE_MIN_H, text_h + 2 * PAD_Y + cap_h),
		},
	}
	return node
}

// Places boxes left to right in rows of `per_row`, from (0, 0), and returns the width and height the rows take.
// Shapes are stretched to the height of their row; boundaries keep their own.
@(private = "file")
rows :: proc(boxes: []^Box, per_row: f64, gap_x: f64, gap_y: f64, stretch: bool) -> [2]f64 {
	width: f64 = 0
	y: f64 = 0
	count := f64(len(boxes))
	for from: f64 = 0; from < count; from += per_row {
		to := int(math.min(count, from + per_row))
		x: f64 = 0
		row_h: f64 = 0
		for i := int(from); i < to; i += 1 {
			row_h = layout.js_max(row_h, boxes[i].h)
		}
		for i := int(from); i < to; i += 1 {
			box := boxes[i]
			box.x = x
			box.y = y
			if stretch {
				box.h = row_h
			}
			x += box.w + gap_x
		}
		width = layout.js_max(width, x - gap_x)
		y += row_h + gap_y
	}
	return {width, len(boxes) > 0 ? y - gap_y : 0}
}

@(private = "file")
node_boxes :: proc(nodes: []^Node) -> []^Box {
	out := make([]^Box, len(nodes))
	for node, i in nodes {
		out[i] = &node.box
	}
	return out
}

@(private = "file")
group_boxes :: proc(groups: []^Group) -> []^Box {
	out := make([]^Box, len(groups))
	for group, i in groups {
		out[i] = &group.box
	}
	return out
}

// The upstream's `count` closure in `layoutC4`: how many boxes go in a row.
@(private = "file")
row_count :: proc(boxes: []^Box, limit: f64, gap: f64, room: Maybe(f64), group_pad: f64) -> f64 {
	r, has_room := room.?
	if !has_room {
		return limit
	}
	widest: f64 = 1
	for box in boxes {
		widest = layout.js_max(widest, box.w)
	}
	return layout.js_max(1, layout.js_min(limit, math.floor((r + gap - 2 * group_pad) / (widest + gap))))
}

// Mermaid's grid: in each boundary, its shapes in rows of c4ShapeInRow, then the boundaries inside it
// in rows of c4BoundaryInRow, each sized around its own content.
layout_c4 :: proc(db: ^C4_Db, measurer: shared.Text_Measurer, size: f64, small: f64, room: Maybe(f64), gap: f64) -> Layout {
	r, has_room := room.?
	group_pad: f64 = has_room ? 12 : GROUP_PAD
	groups := make(map[^C4_Boundary]^Group)
	for boundary in db.boundaries {
		label_room: f64 = has_room ? layout.js_max(80, r - 2 * HEAD_LEFT - 2 * GROUP_PAD * 2) : 4000
		labels: []shared.Label
		if boundary.parent != nil {
			type, has_type := boundary.type.?
			labels = make([]shared.Label, 3)
			labels[0] = shared.layout_label(boundary.label, false, measurer, size, label_room, {.Bold})
			labels[1] = shared.layout_label(has_type && type != "" ? strings.concatenate({"[", type, "]"}) : "", false, measurer, small, label_room)
			labels[2] = shared.layout_label(boundary.descr.? or_else "", false, measurer, small, label_room)
		}
		head: f64 = 0
		head_w: f64 = 0
		for label in labels {
			head += label.height
			head_w = layout.js_max(head_w, label.width)
		}
		group := new(Group)
		group^ = {
			boundary = boundary,
			kids = make([dynamic]^Group),
			nodes = make([dynamic]^Node),
			labels = labels,
			head = head > 0 ? head + HEAD_TOP + 6 + LANE : group_pad,
			head_w = head_w,
			head_x = HEAD_LEFT,
			box = {form = "rect"},
		}
		groups[boundary] = group
	}
	root := groups[db.boundaries[0]]
	for boundary in db.boundaries {
		group := groups[boundary]
		parent := group.boundary.parent
		if parent != nil {
			if p := groups[parent]; p != nil {
				append(&p.kids, group)
			}
		}
	}
	// A boundary that ends up inside itself is not reachable from the top, as in Mermaid.
	order := make([dynamic]^Group)
	append(&order, root)
	depths := make(map[^C4_Boundary]f64)
	depths[root.boundary] = 0
	for i := 0; i < len(order); i += 1 {
		for kid in order[i].kids {
			depths[kid.boundary] = depths[order[i].boundary] + 1
			append(&order, kid)
		}
	}
	for shape in db.shapes {
		if shape.parent != nil {
			depth := depths[shape.parent] or_else 0
			node_width: f64 = has_room ? layout.js_max(100, layout.js_min(SHAPE_W, r - 2 * depth * group_pad - 32)) : SHAPE_W
			if g := groups[shape.parent]; g != nil {
				append(&g.nodes, measure(shape, measurer, size, small, node_width))
			}
		}
	}

	per_row := layout.js_max(1, db.shape_in_row)
	groups_per_row := layout.js_max(1, db.boundary_in_row)
	kids_top := make(map[^Group]f64)
	for i := len(order) - 1; i >= 0; i -= 1 {
		group := order[i]
		gap_x: f64 = has_room ? gap : GAP_X
		nodes := node_boxes(group.nodes[:])
		kids := group_boxes(group.kids[:])
		grid := rows(nodes, row_count(nodes, per_row, gap_x, room, group_pad), gap_x, GAP_Y, true)
		grid_w, grid_h := grid[0], grid[1]
		kid_rows := rows(kids, row_count(kids, groups_per_row, GROUP_GAP, room, group_pad), GROUP_GAP, GROUP_GAP, false)
		kids_w, kids_h := kid_rows[0], kid_rows[1]
		between: f64 = grid_h > 0 && kids_h > 0 ? GROUP_GAP : 0
		frame: f64 = group == root ? 0 : group_pad
		kids_top[group] = grid_h + between
		group.w = layout.js_max(layout.js_max(grid_w, kids_w), group.head_w + 2 * HEAD_LEFT - 2 * frame) + 2 * frame
		group.h = (frame != 0 ? group.head : frame) + grid_h + between + kids_h + frame
	}

	boxes := make(map[^C4_Element]^Box)
	for group in order {
		left := group.x + (group == root ? 0 : group_pad)
		top := group.y + (group == root ? 0 : group.head)
		for node in group.nodes {
			node.x += left
			node.y += top
			boxes[node.shape] = &node.box
		}
		for kid in group.kids {
			kid.x += left
			kid.y += top + kids_top[group]
		}
		if group != root {
			boxes[group.boundary] = &group.box
		}
	}
	return {order, boxes}
}
