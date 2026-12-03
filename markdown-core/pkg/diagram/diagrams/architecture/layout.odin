// Port of src/diagrams/architecture/layout.ts.
package diagram_architecture

import "core:math"
import "core:slice"

// Grid placement. Mermaid hands the edge sides to a force-directed solver as relative placement
// constraints. The upstream applies them directly: every service and junction takes a
// cell, an edge `a:R -- L:b` puts b in the cell to the right of a, and a group is a solid
// rectangle of cells, so a group never encloses a node that is not in it. Each container (the
// diagram, then every group) is laid out on its own, innermost first, and a finished group is
// placed in its parent as one block.

// The upstream's typed arrays (`Int32Array`, `Uint8Array`) are slices of `int` and `bool`.
Grid :: struct {
	// Cell of each node, in the order of the nodes passed in.
	col:          []int,
	row:          []int,
	// Cell rectangle and parent of each group. A group with nothing in it takes one cell.
	group_col:    []int,
	group_row:    []int,
	group_cols:   []int,
	group_rows:   []int,
	group_parent: []int,
	group_empty:  []bool,
	node_parent:  []int,
}

@(private = "file")
DX := [4]int{-1, 1, 0, 0}
@(private = "file")
DY := [4]int{0, 0, -1, 1}

side_index :: proc "contextless" (side: Side) -> int {
	return side == .L ? 0 : side == .R ? 1 : side == .T ? 2 : 3
}

// Blocks up to this many cells are found through the cell map; larger ones are compared one by one.
@(private = "file")
SMALL :: 64
@(private = "file")
OFFSET :: 1 << 25
@(private = "file")
SPAN :: 1 << 26

// The key of `reach`, the upstream's `${rx},${ry},${rw},${rh},${sx},${sy}`.
@(private = "file")
Reach_Key :: [6]int

@(private = "file")
Placer :: struct {
	n, g:        int,
	parent:      []int,
	link_a:      [dynamic]int,
	link_b:      [dynamic]int,
	side_a:      [dynamic]int,
	side_b:      [dynamic]int,
	item_a:      [dynamic]int,
	item_b:      [dynamic]int,
	hint_links:  [][dynamic]int,
	edge_links:  [][dynamic]int,
	x, y, w, h:  []int,
	placed:      []bool,
	order:       [dynamic]int,
	cells:       map[int]int,
	large:       [dynamic]int,
	reach:       map[Reach_Key]int,
	first:       int,
	ax, ay:      int,
	depth:       []int,
}

@(private = "file")
add_link :: proc(p: ^Placer, a, b, sa, sb: int, lists: [][dynamic]int) {
	if a == b {
		return
	}
	ia := a
	ib := b
	ca := p.parent[a]
	cb := p.parent[b]
	for ca != cb {
		if p.depth[ca] >= p.depth[cb] {
			ia = p.n + ca
			ca = p.parent[ia]
		} else {
			ib = p.n + cb
			cb = p.parent[ib]
		}
	}
	k := len(p.link_a)
	append(&p.link_a, a)
	append(&p.link_b, b)
	append(&p.side_a, sa)
	append(&p.side_b, sb)
	append(&p.item_a, ia)
	append(&p.item_b, ib)
	if lists[ia] == nil {
		lists[ia] = make([dynamic]int)
	}
	append(&lists[ia], k)
	if lists[ib] == nil {
		lists[ib] = make([dynamic]int)
	}
	append(&lists[ib], k)
}

@(private = "file")
anchor :: proc(p: ^Placer, node: int, item: int) {
	p.ax = 0
	p.ay = 0
	for cur := node; cur != item; cur = p.n + p.parent[cur] {
		p.ax += p.x[cur]
		p.ay += p.y[cur]
	}
}

@(private = "file")
cell_key :: #force_inline proc "contextless" (cx, cy: int) -> int {
	return (cx + OFFSET) * SPAN + cy + OFFSET
}

@(private = "file")
put :: proc(p: ^Placer, item: int, px: int, py: int) {
	p.x[item] = px
	p.y[item] = py
	p.placed[item] = true
	append(&p.order, item)
	if p.w[item] * p.h[item] > SMALL {
		append(&p.large, item)
		return
	}
	for cy := py; cy < py + p.h[item]; cy += 1 {
		for cx := px; cx < px + p.w[item]; cx += 1 {
			p.cells[cell_key(cx, cy)] = item
		}
	}
}

@(private = "file")
overlaps :: proc(p: ^Placer, item: int, rx, ry, rw, rh: int) -> bool {
	return p.x[item] < rx + rw && rx < p.x[item] + p.w[item] && p.y[item] < ry + rh && ry < p.y[item] + p.h[item]
}

@(private = "file")
collide :: proc(p: ^Placer, rx, ry, rw, rh: int) -> int {
	if rw * rh > SMALL {
		for i := p.first; i < len(p.order); i += 1 {
			if overlaps(p, p.order[i], rx, ry, rw, rh) {
				return p.order[i]
			}
		}
		return -1
	}
	for cy := ry; cy < ry + rh; cy += 1 {
		for cx := rx; cx < rx + rw; cx += 1 {
			if hit, ok := p.cells[cell_key(cx, cy)]; ok {
				return hit
			}
		}
	}
	for item in p.large {
		if overlaps(p, item, rx, ry, rw, rh) {
			return item
		}
	}
	return -1
}

// How far a block must slide along (sx, sy) to be clear. Each step jumps past what it hit, and
// the result is kept, because a later block starting from the same place cannot stop sooner.
@(private = "file")
slide :: proc(p: ^Placer, rx, ry, rw, rh, sx, sy: int) -> int {
	key := Reach_Key{rx, ry, rw, rh, sx, sy}
	k := p.reach[key] or_else 0
	for {
		hit := collide(p, rx + k * sx, ry + k * sy, rw, rh)
		if hit < 0 {
			break
		}
		k =
			sx > 0 ? p.x[hit] + p.w[hit] - rx : sx < 0 ? rx + rw - p.x[hit] : sy > 0 ? p.y[hit] + p.h[hit] - ry : ry + rh - p.y[hit]
	}
	p.reach[key] = k
	return k
}

@(private = "file")
follow :: proc(p: ^Placer, from: int, k: int) {
	forward := p.item_a[k] == from
	to := forward ? p.item_b[k] : p.item_a[k]
	if p.placed[to] {
		return
	}
	sp := forward ? p.side_a[k] : p.side_b[k]
	sq := forward ? p.side_b[k] : p.side_a[k]
	anchor(p, forward ? p.link_a[k] : p.link_b[k], from)
	pax := p.ax
	pay := p.ay
	anchor(p, forward ? p.link_b[k] : p.link_a[k], to)
	dx := DX[sp]
	dy := DY[sp]
	shift_x := 0
	shift_y := 0
	facing := DX[sp] + DX[sq] == 0 && DY[sp] + DY[sq] == 0
	if sp == sq {
		// Like sides: the edge loops around, so the nodes stack across the direction it leaves in.
		dx = DX[sp] == 0 ? 1 : 0
		dy = 1 - dx
	} else if !facing {
		// A bend: one step along the side the edge leaves, one step back from the side it enters.
		shift_x = -DX[sq]
		shift_y = -DY[sq]
	}
	bx, by: int
	if dx != 0 {
		bx = dx > 0 ? p.x[from] + p.w[from] : p.x[from] - p.w[to]
		by = p.y[from] + pay + shift_y - p.ay
	} else {
		by = dy > 0 ? p.y[from] + p.h[from] : p.y[from] - p.h[to]
		bx = p.x[from] + pax + shift_x - p.ax
	}
	if facing {
		// When several placed nodes reach this one through the same pair of sides, line it up
		// with the middle one, not with whichever happened to be visited first.
		list := p.edge_links[to]
		if list != nil && len(list) > 1 {
			wanted := make([dynamic]int, 0, len(list))
			for j in list {
				to_is_b := p.item_b[j] == to
				other := to_is_b ? p.item_a[j] : p.item_b[j]
				if !p.placed[other] || (to_is_b ? p.side_a[j] : p.side_b[j]) != sp || (to_is_b ? p.side_b[j] : p.side_a[j]) != sq {
					continue
				}
				anchor(p, to_is_b ? p.link_a[j] : p.link_b[j], other)
				at := dx != 0 ? p.y[other] + p.ay : p.x[other] + p.ax
				anchor(p, to_is_b ? p.link_b[j] : p.link_a[j], to)
				append(&wanted, at - (dx != 0 ? p.ay : p.ax))
			}
			if len(wanted) > 1 {
				slice.sort(wanted[:])
				if dx != 0 {
					by = wanted[(len(wanted) - 1) >> 1]
				} else {
					bx = wanted[(len(wanted) - 1) >> 1]
				}
			}
		}
		// Taken: move sideways, to whichever side is nearer, so the edge can still leave straight.
		px := dx == 0 ? 1 : 0
		py := 1 - px
		forth := slide(p, bx, by, p.w[to], p.h[to], px, py)
		back := forth == 0 ? 0 : slide(p, bx, by, p.w[to], p.h[to], -px, -py)
		near := forth <= back ? forth : -back
		bx += px * near
		by += py * near
	} else {
		far := slide(p, bx, by, p.w[to], p.h[to], dx, dy)
		bx += dx * far
		by += dy * far
	}
	put(p, to, bx, by)
}

// The largest capacity of a map of the placer that the next component uses again.
@(private = "file")
KEPT :: 64

@(private = "file")
layout_container :: proc(p: ^Placer, kids: [][dynamic]int, c: int) {
	items := kids[c]
	if len(items) == 0 {
		return
	}
	clear(&p.order)
	starts := make([dynamic]int)
	for start in items {
		if p.placed[start] {
			continue
		}
		p.first = len(p.order)
		append(&starts, p.first)
		// `clear` zeroes all the capacity of a map: after a large component, each small one
		// that follows would pay for it again. A map that grew starts new.
		if cap(p.cells) > KEPT {
			p.cells = make(map[int]int)
		} else {
			clear(&p.cells)
		}
		clear(&p.large)
		if cap(p.reach) > KEPT {
			p.reach = make(map[Reach_Key]int)
		} else {
			clear(&p.reach)
		}
		put(p, start, 0, 0)
		// Declared alignments are followed as soon as a node is placed, ahead of any edge.
		hint_at := p.first
		edge_at := p.first
		link_at := 0
		for {
			if hint_at < len(p.order) {
				from := p.order[hint_at]
				hint_at += 1
				list := p.hint_links[from]
				if list != nil {
					// The upstream's `for…of` over an array reads its length each step.
					for i := 0; i < len(list); i += 1 {
						follow(p, from, list[i])
					}
				}
				continue
			}
			if edge_at >= len(p.order) {
				break
			}
			list := p.edge_links[p.order[edge_at]]
			if list == nil || link_at >= len(list) {
				edge_at += 1
				link_at = 0
				continue
			}
			follow(p, p.order[edge_at], list[link_at])
			link_at += 1
		}
	}
	append(&starts, len(p.order))

	// Unconnected parts go side by side, wrapping into rows that keep the whole roughly square.
	count := len(starts) - 1
	min_x := make([]int, count)
	min_y := make([]int, count)
	part_w := make([]int, count)
	part_h := make([]int, count)
	area := 0
	widest := 0
	for q in 0 ..< count {
		x0 := max(int)
		y0 := max(int)
		x1 := min(int)
		y1 := min(int)
		for i := starts[q]; i < starts[q + 1]; i += 1 {
			item := p.order[i]
			x0 = min(x0, p.x[item])
			y0 = min(y0, p.y[item])
			x1 = max(x1, p.x[item] + p.w[item])
			y1 = max(y1, p.y[item] + p.h[item])
		}
		min_x[q] = x0
		min_y[q] = y0
		part_w[q] = x1 - x0
		part_h[q] = y1 - y0
		area += part_w[q] * part_h[q]
		widest = max(widest, part_w[q])
	}
	limit := max(widest, int(math.ceil(math.sqrt(f64(area * 2)))))
	cx := 0
	cy := 0
	shelf := 0
	width := 0
	for q in 0 ..< count {
		if cx > 0 && cx + part_w[q] > limit {
			cy += shelf
			cx = 0
			shelf = 0
		}
		for i := starts[q]; i < starts[q + 1]; i += 1 {
			p.x[p.order[i]] += cx - min_x[q]
			p.y[p.order[i]] += cy - min_y[q]
		}
		cx += part_w[q]
		shelf = max(shelf, part_h[q])
		width = max(width, cx)
	}
	if c < p.g {
		p.w[p.n + c] = width
		p.h[p.n + c] = cy + shelf
	}
}

place_on_grid :: proc(nodes: []Arch_Node, groups: []Arch_Group, edges: []Arch_Edge, hints: []Arch_Layout_Hint) -> Grid {
	N := len(nodes)
	G := len(groups)
	root := G
	node_index := make(map[string]int)
	group_index := make(map[string]int)
	p := Placer {
		n = N,
		g = G,
	}
	// Items are nodes (0..N-1) then groups (N..N+G-1). Containers are groups (0..G-1) then the root.
	p.parent = make([]int, N + G)
	slice.fill(p.parent, root)
	p.depth = make([]int, G + 1)
	kids := make([][dynamic]int, G + 1)
	for c in 0 ..= G {
		kids[c] = make([dynamic]int)
	}
	for group, g in groups {
		group_index[group.id] = g
		parent_group := -1
		if parent_id, ok := group.in_.?; ok {
			parent_group = group_index[parent_id] or_else -1
		}
		if parent_group >= 0 && parent_group != g {
			p.parent[N + g] = parent_group
			p.depth[g] = p.depth[parent_group] + 1
		} else {
			p.depth[g] = 1
		}
	}
	for node, i in nodes {
		node_index[node.id] = i
		if parent_id, ok := node.in_.?; ok {
			if q, has := group_index[parent_id]; has {
				p.parent[i] = q
			}
		}
		append(&kids[p.parent[i]], i)
	}
	for g in 0 ..< G {
		append(&kids[p.parent[N + g]], N + g)
	}

	// A link asks for one node to sit beside another. It belongs to the innermost container that
	// holds both ends, and there it relates the two children of that container the ends are in.
	p.link_a = make([dynamic]int)
	p.link_b = make([dynamic]int)
	p.side_a = make([dynamic]int)
	p.side_b = make([dynamic]int)
	p.item_a = make([dynamic]int)
	p.item_b = make([dynamic]int)
	p.hint_links = make([][dynamic]int, N + G)
	p.edge_links = make([][dynamic]int, N + G)
	for hint in hints {
		row := hint.direction == "row"
		for i := 1; i < len(hint.members); i += 1 {
			a, has_a := node_index[hint.members[i - 1]]
			b, has_b := node_index[hint.members[i]]
			if has_a && has_b {
				add_link(&p, a, b, row ? 1 : 3, row ? 0 : 2, p.hint_links)
			}
		}
	}
	// An edge between two like sides says least about where its ends go, so those come last.
	for like_sides in ([2]bool{false, true}) {
		for edge in edges {
			if (edge.lhs_dir == edge.rhs_dir) != like_sides {
				continue
			}
			a, has_a := node_index[edge.lhs_id]
			b, has_b := node_index[edge.rhs_id]
			if has_a && has_b {
				add_link(&p, a, b, side_index(edge.lhs_dir), side_index(edge.rhs_dir), p.edge_links)
			}
		}
	}

	// Position of each item in its container, and its size in cells.
	p.x = make([]int, N + G)
	p.y = make([]int, N + G)
	p.w = make([]int, N + G)
	slice.fill(p.w, 1)
	p.h = make([]int, N + G)
	slice.fill(p.h, 1)
	p.placed = make([]bool, N + G)

	p.order = make([dynamic]int)
	p.cells = make(map[int]int)
	p.large = make([dynamic]int)
	p.reach = make(map[Reach_Key]int)

	for c := G - 1; c >= 0; c -= 1 {
		layout_container(&p, kids, c)
	}
	layout_container(&p, kids, root)

	group_col := make([]int, G)
	group_row := make([]int, G)
	group_parent := make([]int, G)
	group_empty := make([]bool, G)
	for g in 0 ..< G {
		q := p.parent[N + g]
		group_parent[g] = q == root ? -1 : q
		group_col[g] = p.x[N + g] + (q == root ? 0 : group_col[q])
		group_row[g] = p.y[N + g] + (q == root ? 0 : group_row[q])
		if len(kids[g]) == 0 {
			group_empty[g] = true
		}
	}
	col := make([]int, N)
	row := make([]int, N)
	node_parent := make([]int, N)
	for i in 0 ..< N {
		q := p.parent[i]
		node_parent[i] = q == root ? -1 : q
		col[i] = p.x[i] + (q == root ? 0 : group_col[q])
		row[i] = p.y[i] + (q == root ? 0 : group_row[q])
	}
	return {
		col = col,
		row = row,
		group_col = group_col,
		group_row = group_row,
		group_cols = p.w[N:],
		group_rows = p.h[N:],
		group_parent = group_parent,
		group_empty = group_empty,
		node_parent = node_parent,
	}
}
