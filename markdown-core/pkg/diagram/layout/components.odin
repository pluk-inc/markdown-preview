// Port of src/layout/components.ts.
package diagram_layout

// The upstream keeps the nodes and edges of a part, which are objects. The port keeps their
// indexes, and moves the nodes and edges in place.
@(private = "file")
Part :: struct {
	nodes:  [dynamic]int,
	edges:  [dynamic]int,
	left:   f64,
	top:    f64,
	right:  f64,
	bottom: f64,
}

// Moves disconnected parts into rows without changing the layout inside a part. The upstream
// returns undefined where the port returns false.
wrap_components :: proc(nodes: []CNode, edges: []CEdge, width: f64, gap: f64) -> (Compound_Result, bool) {
	parent := make([]int, len(nodes))
	for i in 0 ..< len(nodes) {
		parent[i] = i
	}
	root :: proc(parent: []int, i: int) -> int {
		i := i
		for parent[i] != i {
			parent[i] = parent[parent[i]]
			i = parent[i]
		}
		return i
	}
	join :: proc(parent: []int, a, b: int) {
		parent[root(parent, a)] = root(parent, b)
	}
	for i in 0 ..< len(nodes) {
		if nodes[i].parent >= 0 {
			join(parent, i, nodes[i].parent)
		}
	}
	for e in edges {
		join(parent, e.src, e.dst)
	}

	// A Map, in the order its keys were added.
	parts := make([dynamic]Part)
	part_of := make(map[int]int)
	include :: proc(p: ^Part, x, y: f64, w: f64 = 0, h: f64 = 0) {
		p.left = js_min(p.left, x - w / 2)
		p.top = js_min(p.top, y - h / 2)
		p.right = js_max(p.right, x + w / 2)
		p.bottom = js_max(p.bottom, y + h / 2)
	}
	for i in 0 ..< len(nodes) {
		id := root(parent, i)
		k, ok := part_of[id]
		if !ok {
			k = len(parts)
			append(&parts, Part{left = INF, top = INF, right = -INF, bottom = -INF})
			part_of[id] = k
		}
		part := &parts[k]
		c := nodes[i]
		append(&part.nodes, i)
		include(part, c.x, c.y, c.w, c.h)
	}
	if len(parts) < 2 {
		return {}, false
	}
	for e, ei in edges {
		part := &parts[part_of[root(parent, e.src)]]
		append(&part.edges, ei)
		for i := 0; i < len(e.route); i += 3 {
			include(part, e.route[i], e.route[i + 1])
		}
		if e.label_w > 0 {
			include(part, e.label_x, e.label_y, e.label_w, e.label_h)
		}
	}

	x, y, row_height, right, from, to: f64 = 0, 0, 0, 0, INF, -INF
	shifts := make([dynamic]f64, 0, 2 * len(parts))
	for &part in parts {
		w := part.right - part.left
		h := part.bottom - part.top
		if x > 0 && x + w > width {
			y += row_height + gap
			x = 0
			row_height = 0
		}
		append(&shifts, x - part.left, y - part.top)
		from = js_min(from, part.left)
		to = js_max(to, part.right)
		right = js_max(right, x + w)
		row_height = js_max(row_height, h)
		x += w + gap
	}
	if right >= to - from {
		return {}, false
	}
	k := 0
	for &part in parts {
		// shiftLayout(part.nodes, part.edges, …), on the nodes and edges of the part.
		ox := shifts[k]
		oy := shifts[k + 1]
		k += 2
		for i in part.nodes {
			nodes[i].x += ox
			nodes[i].y += oy
		}
		for ei in part.edges {
			e := &edges[ei]
			for j := 0; j < len(e.route); j += 3 {
				e.route[j] += ox
				e.route[j + 1] += oy
			}
			e.label_x += ox
			e.label_y += oy
		}
	}
	return {width = right, height = y + row_height}, true
}
