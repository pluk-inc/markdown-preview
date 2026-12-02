// Port of src/layout/layered.ts.
package diagram_layout

import "core:math"
import "core:slice"

// Layered (Sugiyama-style) layout of one flat graph. Ranks run down the y axis; callers
// rotate the result for other directions.
//
// What the layout of edges aims for, most important first. Where two aims pull apart, the one
// higher up decides, and each names where it is carried out.
//
// 1. Lines can be told apart. No two touch or run along each other, and none runs through a
//    node or a label. Ends on one side of a node have places of their own (`spread`), and
//    curves that would pass within a few pixels turn at levels of their own (`assignTracks`).
// 2. Lines cross as little as the order of the nodes allows (`reduceCrossings`, and the order
//    of the levels in `assignTracks`).
// 3. An edge takes the shortest and simplest way: straight if it can, else one curve, else a
//    curve with a level run. One that passes several ranks runs in line with one of its ends
//    and turns once, at the other (`alignLabels`, `straighten`). Ends slide along their sides,
//    and nodes move a little, where that makes an edge straight (`settle`, `snap`).
// 4. An edge meets the middle of a side. An end with a side to itself stays there, and ends
//    that share a side sit around the middle in the order of where they lead. An end moves off
//    the middle only for the aims above (`settle`).
// 5. The drawing is balanced, and what is alike is drawn alike. A label sits midway along the
//    line that shows, the curves either side of it have much the same room to turn in, and a gap
//    whose curves mostly cross has them all as the same plain curve rather than each on a
//    level of its own (`headRoom` in `layered`, the crossed gaps in `assignTracks`).
// 6. An edge leaves and reaches a node square to it, and an arrowhead points straight at the
//    node (`routePath` in svg/edges.ts, which draws the routes).
// 7. Nodes keep the order they were written in, where nothing above says otherwise.
// 8. The drawing stays compact. A gap between ranks grows only to hold the levels in it, or
//    to let curves that cross do so at a clear angle.

Kind :: enum u8 {
	Node,
	Dummy,
	Label,
	Start_Port,
	End_Port,
}

LNode :: struct {
	w:    f64,
	h:    f64,
	kind: Kind,
	pin:  f64,
	// Port's cross-flow destination; NaN if unknown. Fully hinted port ranks keep this order.
	hint: f64,
	// Initial cross-flow position; NaN if unknown. Used only when every node in a rank has one.
	key:  f64,
	// How much of the side that edges meet may be shared out between them; 0 keeps them all at its middle.
	span: f64,
	x:    f64,
	y:    f64,
	rank: int,
}

LEdge :: struct {
	tail:       int,
	head:       int,
	minlen:     f64,
	label_w:    f64,
	label_h:    f64,
	tail_dx:    f64,
	head_dx:    f64,
	// An end that is held where its offset puts it, and takes no part in sharing out a node's side.
	tail_fixed: bool,
	head_fixed: bool,
	reversed:   bool,
	points:     [dynamic]f64,
	label_x:    f64,
	label_y:    f64,
}

// Keep each group contiguous within ranks. `of` maps nodes to groups; `parent` maps groups
// to parents. Both use -1 for none.
Layered_Groups :: struct {
	of:     []int,
	parent: []int,
}

// The optional fields of the upstream are false, 0 and nil here, which is
// what the upstream does when they are left out.
Layered_Options :: struct {
	node_sep:   f64,
	edge_sep:   f64,
	rank_sep:   f64,
	port_sep:   f64,
	// Route edges at right angles, each on a track of its own across the gap between two ranks.
	tracks:     bool,
	// Draw every edge straight from point to point: none is given a level to turn onto.
	straight:   bool,
	// The caller sets the ends of the edges on one side of a node apart itself, so two edges
	// between the same two nodes need no bend to keep them from being drawn as one.
	apart:      bool,
	// The room that the marker at the head of an edge takes. A rank of labels whose edges all
	// head the same way sits half of this nearer their tails, so that each label is midway along
	// the line that shows, and the curves either side of it have the same room to turn in.
	head_room:  f64,
	// Keep each group contiguous within ranks.
	groups:     Maybe(Layered_Groups),
	// Compute cross-flow positions in `x` without full routing.
	order_only: bool,
}

Layered_Result :: struct {
	width:     f64,
	height:    f64,
	// With `order_only`: final crossings and crossings before grouping or reordering. 0
	// otherwise, which is what the upstream's `?? 0` reads when they are missing.
	crossings: int,
	declared:  int,
}

lnode :: proc(w, h: f64, kind := Kind.Node) -> LNode {
	return LNode{w = w, h = h, kind = kind, pin = 0, hint = NAN, key = NAN, span = 0, x = 0, y = 0, rank = 0}
}

ledge :: proc(tail, head: int, minlen: f64 = 1, label_w: f64 = 0, label_h: f64 = 0) -> LEdge {
	return LEdge{tail = tail, head = head, minlen = minlen, label_w = label_w, label_h = label_h}
}

@(private)
MAX_SWEEPS :: 24

// An edge gets a bend point in every rank it skips. Past this many, the longest edges are
// drawn as one direct curve instead, which keeps huge graphs from exhausting time and memory.
@(private)
MAX_DUMMIES :: 20000

// The room between two edges that meet one side of a node, and the least that keeps their arrowheads apart.
@(private)
PORT_PITCH :: 16.0
@(private)
MIN_PITCH :: 8.0

// Where edges are not given levels, a gap between ranks grows to keep the edges that cross it at
// least this steep, up to this many times its usual height. Shallower than that, the edges of a
// wide rank are hard to tell apart.
@(private)
MIN_SLOPE :: 0.125
@(private)
MAX_GAP :: 3.0

// Tracks: the room kept clear between a rank and the nearest track, the room between two tracks
// when the gap has to grow to hold them, and the most they spread to when it has room to spare.
@(private)
TRACK_MARGIN :: 18.0
@(private)
TRACK_PITCH :: 10.0
@(private)
TRACK_SPREAD :: 14.0
// A curve is one plain S unless it runs more than this many times as far across as the gap is
// high, and so does another that it would run along. Then each turns onto a level of its own
// to run across on. The levels of a gap keep this far from its ranks, to leave room to turn
// in, and from each other.
@(private)
LEVEL_WIDE :: 2.0
@(private)
LEVEL_MARGIN :: 28.0
@(private)
LEVEL_PITCH :: 12.0
// Two plain curves that would pass too near each other turn at levels of their own as well:
// nearer than LEVEL_CLEAR where one of them runs far across, since it stays near the other for
// a long way, and otherwise nearer than LEVEL_TOUCH. LEVEL_LEAD is the room a plain curve is
// taken to keep straight at each end of its gap.
@(private)
LEVEL_LEAD :: 12.0
@(private)
LEVEL_CLEAR :: 8.0
@(private)
LEVEL_TOUCH :: 4.0
// Levels tell apart curves that run alongside each other. Where the curves of a gap cross each
// other more often than that, runs along levels only make the crossings long and shallow, so
// each curve is one plain S instead, and the gap is made this many times as tall as its widest
// curve runs across (and no taller than MAX_GAP allows), for them to cross at a clear angle.
@(private)
CROSSED_SLOPE :: 0.5
// How far out of line two points may be and still count as in line.
@(private)
IN_LINE :: 0.5
// How far apart two edges may be at both ends and still count as twins.
@(private)
TWIN :: 1.0
// A node, with whatever it is already in line with, moves this far at most to bring one more of
// its edges into line.
@(private)
SNAP :: 12.0
// Bends with no node in line with them move this far at most to bring an edge into line.
@(private)
BEND_SNAP :: 24.0
// An end that cannot be brought into line leans towards where its edge goes, but keeps this far
// from the ends of the part of its side that edges spread along. On a narrow node that leaves
// it in the middle.
@(private)
LEAN_CLEAR :: 40.0
// Past this many edges across one gap, tracks are given out in a plain order: weighing every
// pair of edges against each other would take too long.
@(private)
MAX_WEIGHED :: 400
// Curve-sampling buffers. The upstream reuses two across layouts; here they live in the
// state of `assign_tracks`, which is the same since nothing reads them across calls.
@(private)
SAMPLES :: 16

@(private)
End :: enum u8 {
	Held,
	Leaves,
	Arrives,
}

@(private)
is_dummy :: proc(kind: Kind) -> bool {
	return kind == .Dummy || kind == .Label
}

@(private)
sort_range :: proc(list: []int, from, to: int, key: []int) {
	for i := from + 1; i < to; i += 1 {
		item := list[i]
		k := key[item]
		j := i - 1
		for j >= from && (key[list[j]] > k || (key[list[j]] == k && list[j] > item)) {
			list[j + 1] = list[j]
			j -= 1
		}
		list[j + 1] = item
	}
}

// Avoid the comparator overhead of built-in sort.
@(private)
sort_by_bary :: proc(list: []int, count: int, bary: []f64, pos: []int, right: bool, spare: []int) {
	before :: proc(a, b: int, bary: []f64, pos: []int, right: bool) -> bool {
		return bary[a] < bary[b] || (bary[a] == bary[b] && (right ? pos[a] > pos[b] : pos[a] < pos[b]))
	}
	RUN :: 8
	for s := 0; s < count; s += RUN {
		for i, end := s + 1, min(count, s + RUN); i < end; i += 1 {
			item := list[i]
			j := i - 1
			for j >= s && before(item, list[j], bary, pos, right) {
				list[j + 1] = list[j]
				j -= 1
			}
			list[j + 1] = item
		}
	}
	from := list
	to := spare
	for width := RUN; width < count; width *= 2 {
		for s := 0; s < count; s += 2 * width {
			mid := min(count, s + width)
			end := min(count, s + 2 * width)
			i := s
			j := mid
			k := s
			for i < mid && j < end {
				if before(from[j], from[i], bary, pos, right) {
					to[k] = from[j]
					j += 1
				} else {
					to[k] = from[i]
					i += 1
				}
				k += 1
			}
			for i < mid {
				to[k] = from[i]
				k += 1
				i += 1
			}
			for j < end {
				to[k] = from[j]
				k += 1
				j += 1
			}
		}
		t := from
		from = to
		to = t
	}
	if raw_data(from) != raw_data(list) {
		for i in 0 ..< count {
			list[i] = from[i]
		}
	}
}

// The upstream's `sortRank`: sorts rank `r` by `keys`, keeping the order it has where two keys
// are equal, unless a key is NaN (`guard`). The pinned sort, which has no guard, uses it too.
@(private)
sort_rank :: proc(layer_start, order: []int, r: int, keys: []f64, index: []int, guard: bool) -> bool {
	s := layer_start[r]
	e := layer_start[r + 1]
	if guard {
		if e - s < 2 {
			return false
		}
		for i in s ..< e {
			if math.is_nan(keys[order[i]]) {
				return false
			}
		}
	}
	layer := order[s:e]
	for v, i in layer {
		index[v] = i
	}
	Data :: struct {
		keys:  []f64,
		index: []int,
	}
	data := Data{keys, index}
	js_sort(layer, proc(a, b: int, user: rawptr) -> f64 {
		d := (^Data)(user)
		return js_or(d.keys[a] - d.keys[b], f64(d.index[a] - d.index[b]))
	}, &data)
	return true
}

layered :: proc(nodes: []LNode, edges: []LEdge, opt: Layered_Options) -> Layered_Result {
	opt := opt
	real := len(nodes)
	if real == 0 {
		return {width = 0, height = 0}
	}
	m := len(edges)
	if real == 1 && m == 0 && nodes[0].kind == .Node {
		node := &nodes[0]
		node.rank = 0
		node.x = node.w / 2
		node.y = node.h / 2
		return {width = node.w, height = node.h}
	}

	// Every edge gets a middle rank of its own when labels or parallel edges need the room.
	step := 1
	if m > 0 {
		seen := make(map[int]struct{})
		for e in edges {
			a := min(e.tail, e.head)
			b := max(e.tail, e.head)
			key := a * real + b
			if e.label_w > 0 || key in seen {
				step = 2
				break
			}
			seen[key] = {}
		}
	}

	orient(nodes, edges)
	rank(nodes, edges, step)

	span := make([]int, m)
	dummies := 0
	for ei in 0 ..< m {
		e := &edges[ei]
		span[ei] = abs(nodes[e.head].rank - nodes[e.tail].rank)
		if span[ei] > 1 {
			dummies += span[ei] - 1
		}
	}
	direct := make([]bool, m)
	if dummies > MAX_DUMMIES {
		longest := make([dynamic]int)
		for ei in 0 ..< m {
			if span[ei] > 1 {
				append(&longest, ei)
			}
		}
		js_sort(longest[:], proc(a, b: int, user: rawptr) -> f64 {
			span := (^[]int)(user)^
			return js_or(f64(span[b] - span[a]), f64(a - b))
		}, &span)
		for ei in longest {
			if dummies <= MAX_DUMMIES {
				break
			}
			direct[ei] = true
			dummies -= span[ei] - 1
		}
	}

	n := real + dummies
	W := make([]f64, n)
	H := make([]f64, n)
	KIND := make([]Kind, n)
	RANK := make([]int, n)
	max_rank := 0
	for i in 0 ..< real {
		node := &nodes[i]
		W[i] = node.w
		H[i] = node.h
		KIND[i] = node.kind
		RANK[i] = node.rank
		if node.rank > max_rank {
			max_rank = node.rank
		}
	}

	// The graph that gets ordered and positioned: every edge cut into rank-to-rank segments.
	segments := 0
	for ei in 0 ..< m {
		if !direct[ei] {
			segments += span[ei]
		}
	}
	EF := make([]int, segments)
	ET := make([]int, segments)
	EFD := make([]f64, segments)
	ETD := make([]f64, segments)
	first_dummy := make([]int, m)
	slice.fill(first_dummy, -1)
	// Which way the edges with a label in each rank head: 1 down, 2 up, 3 both.
	heads := make([]u8, max_rank + 1)
	label_node := make([]int, m)
	slice.fill(label_node, -1)
	spans := false
	for i in 0 ..< real {
		if nodes[i].span > 0 && nodes[i].kind == .Node {
			spans = true
		}
	}
	// What each segment's end is to the node it meets, for the ends that may move along the node's side.
	// `spans` stands for the upstream's test of whether these exist.
	EFK: []End = spans ? make([]End, segments) : nil
	ETK: []End = spans ? make([]End, segments) : nil
	first_seg := make([]int, m)
	slice.fill(first_seg, -1)
	last_seg := make([]int, m)
	slice.fill(last_seg, -1)
	KEY := make([]f64, n)
	slice.fill(KEY, NAN)
	for i in 0 ..< real {
		KEY[i] = nodes[i].key
	}
	offsets := false
	{
		next := real
		ce := 0
		for ei in 0 ..< m {
			if direct[ei] {
				continue
			}
			e := &edges[ei]
			a := e.reversed ? e.head : e.tail
			b := e.reversed ? e.tail : e.head
			a_dx := e.reversed ? e.head_dx : e.tail_dx
			b_dx := e.reversed ? e.tail_dx : e.head_dx
			if a_dx != 0 || b_dx != 0 {
				offsets = true
			}
			ra := RANK[a]
			rb := RANK[b]
			label_rank := -1
			if e.label_w > 0 {
				// The label goes halfway along. An edge that passes ranks of nodes on its way has its
				// label in one of those, beside the nodes, where it takes no height of its own: the one
				// halfway, or of the two either side of halfway, the one nearer the node the edge starts
				// from, which is the lower when the edge runs against the flow. An edge between two
				// neighbouring ranks has its label in the rank between them.
				label_rank = ra + ((rb - ra) >> 1)
				if step == 2 && rb - ra >= 4 {
					if (label_rank & 1) == 1 {
						label_rank += e.reversed ? 1 : -1
					}
				} else if step == 2 && (label_rank & 1) == 0 {
					label_rank += e.reversed ? 1 : -1
				}
			}
			prev := a
			if rb - ra > 1 {
				first_dummy[ei] = next
			}
			first_seg[ei] = ce
			if spans && !(e.reversed ? e.head_fixed : e.tail_fixed) {
				EFK[ce] = e.reversed ? .Arrives : .Leaves
			}
			for r := ra + 1; r < rb; r += 1 {
				d := next
				next += 1
				RANK[d] = r
				KEY[d] = KEY[a] + ((KEY[b] - KEY[a]) * f64(r - ra)) / f64(rb - ra)
				if r == label_rank {
					W[d] = e.label_w
					H[d] = e.label_h
					KIND[d] = .Label
					label_node[ei] = d
					heads[r] |= e.reversed ? 2 : 1
				} else {
					KIND[d] = .Dummy
				}
				EF[ce] = prev
				ET[ce] = d
				EFD[ce] = prev == a ? a_dx : 0
				ce += 1
				prev = d
			}
			EF[ce] = prev
			ET[ce] = b
			EFD[ce] = prev == a ? a_dx : 0
			ETD[ce] = b_dx
			if spans && !(e.reversed ? e.tail_fixed : e.head_fixed) {
				ETK[ce] = e.reversed ? .Leaves : .Arrives
			}
			last_seg[ei] = ce
			ce += 1
		}
	}

	// Bends belong to the innermost group containing both edge endpoints.
	GRP: []int
	group_parent: []int
	groups, has_groups := opt.groups.?
	if has_groups {
		of := groups.of
		parent := groups.parent
		group_parent = parent
		GRP = make([]int, n)
		for i in 0 ..< real {
			GRP[i] = of[i]
		}
		depth :: proc(parent: []int, gr: int) -> int {
			d := 0
			for gr := gr; gr >= 0; gr = parent[gr] {
				d += 1
			}
			return d
		}
		lca :: proc(parent: []int, x, y: int) -> int {
			x, y := x, y
			dx := depth(parent, x)
			dy := depth(parent, y)
			for ; dx > dy; dx -= 1 {
				x = parent[x]
			}
			for ; dy > dx; dy -= 1 {
				y = parent[y]
			}
			for x != y {
				x = parent[x]
				y = parent[y]
			}
			return x
		}
		for ei in 0 ..< m {
			if first_dummy[ei] < 0 {
				continue
			}
			e := &edges[ei]
			gr := lca(parent, of[e.tail], of[e.head])
			for d, end := first_dummy[ei], first_dummy[ei] + span[ei] - 1; d < end; d += 1 {
				GRP[d] = gr
			}
		}
	}

	succ_start := make([]int, n + 1)
	pred_start := make([]int, n + 1)
	for e in 0 ..< segments {
		succ_start[EF[e] + 1] += 1
		pred_start[ET[e] + 1] += 1
	}
	for i in 0 ..< n {
		succ_start[i + 1] += succ_start[i]
		pred_start[i + 1] += pred_start[i]
	}
	succ_e := make([]int, segments)
	pred_e := make([]int, segments)
	{
		sf := make([]int, n)
		copy(sf, succ_start[:n])
		pf := make([]int, n)
		copy(pf, pred_start[:n])
		for e in 0 ..< segments {
			succ_e[sf[EF[e]]] = e
			sf[EF[e]] += 1
			pred_e[pf[ET[e]]] = e
			pf[ET[e]] += 1
		}
	}

	layer_start := make([]int, max_rank + 2)
	for i in 0 ..< n {
		layer_start[RANK[i] + 1] += 1
	}
	for r in 0 ..= max_rank {
		layer_start[r + 1] += layer_start[r]
	}
	order := make([]int, n)
	pos := make([]int, n)

	// Initial order: depth-first from the top so that subtrees start out contiguous.
	{
		by_rank := make([]int, n)
		fill := make([]int, max_rank + 1)
		copy(fill, layer_start[:max_rank + 1])
		for i in 0 ..< n {
			by_rank[fill[RANK[i]]] = i
			fill[RANK[i]] += 1
		}
		for r in 0 ..= max_rank {
			fill[r] = layer_start[r]
		}
		visited := make([]bool, n)
		stack := make([dynamic]int)
		for k in 0 ..< n {
			if visited[by_rank[k]] {
				continue
			}
			append(&stack, by_rank[k])
			for len(stack) > 0 {
				v := pop(&stack)
				if visited[v] {
					continue
				}
				visited[v] = true
				order[fill[RANK[v]]] = v
				fill[RANK[v]] += 1
				for j := succ_start[v + 1] - 1; j >= succ_start[v]; j -= 1 {
					w := ET[succ_e[j]]
					if !visited[w] {
						append(&stack, w)
					}
				}
			}
		}
	}

	index := make([]int, n)
	for r in 0 ..= max_rank {
		sort_rank(layer_start, order, r, KEY, index, true)
	}

	pinned := false
	for i in 0 ..< real {
		if nodes[i].pin != 0 {
			pinned = true
		}
	}
	if pinned {
		pins := make([]f64, n)
		for i in 0 ..< real {
			pins[i] = nodes[i].pin
		}
		for r in 0 ..= max_rank {
			sort_rank(layer_start, order, r, pins, index, false)
		}
	}
	// Preserve port order to avoid crossings outside the group.
	fixed := make([]bool, max_rank + 1)
	hint := make([]f64, n)
	for v in 0 ..< n {
		hint[v] = v < real && (nodes[v].kind == .Start_Port || nodes[v].kind == .End_Port) ? nodes[v].hint : NAN
	}
	for r in ([2]int{0, max_rank}) {
		if sort_rank(layer_start, order, r, hint, index, true) {
			fixed[r] = true
		}
	}
	set_positions :: proc(layer_start, order, pos: []int, max_rank: int) {
		for r in 0 ..= max_rank {
			s := layer_start[r]
			for i, e := s, layer_start[r + 1]; i < e; i += 1 {
				pos[order[i]] = i - s
			}
		}
	}
	set_positions(layer_start, order, pos, max_rank)

	g := Graph {
		n            = n,
		real         = real,
		max_rank     = max_rank,
		W            = W,
		KIND         = KIND,
		RANK         = RANK,
		EF           = EF,
		ET           = ET,
		EFD          = EFD,
		ETD          = ETD,
		succ_start   = succ_start,
		succ_e       = succ_e,
		pred_start   = pred_start,
		pred_e       = pred_e,
		layer_start  = layer_start,
		order        = order,
		pos          = pos,
		offsets      = offsets,
		fixed        = fixed,
		GRP          = GRP,
		has_groups   = has_groups,
		group_parent = group_parent,
	}

	crossings := 0
	declared := 0
	if segments > 0 && max_rank > 0 {
		crossings, declared = reduce_crossings(&g, nodes)
		set_positions(layer_start, order, pos, max_rank)
	}
	if opt.order_only {
		// Points are (rank, cross-flow position) pairs.
		at := position(&g, &opt)
		for i in 0 ..< real {
			nodes[i].x = at[i]
		}
		for ei in 0 ..< m {
			e := &edges[ei]
			a := e.reversed ? e.head : e.tail
			b := e.reversed ? e.tail : e.head
			pts := make([dynamic]f64)
			append(&pts, f64(RANK[a]), at[a])
			if !direct[ei] && first_dummy[ei] >= 0 {
				for d, end := first_dummy[ei], first_dummy[ei] + span[ei] - 1; d < end; d += 1 {
					append(&pts, f64(RANK[d]), at[d])
				}
			}
			append(&pts, f64(RANK[b]), at[b])
			e.points = pts
		}
		return {width = 0, height = 0, crossings = crossings, declared = declared}
	}

	if spans {
		spread(&g, nodes, EFK, ETK)
	}

	xs := position(&g, &opt)

	empty := empty_ranks(&g)
	if spans {
		free := free_ends(&g, EFK, ETK)
		align_labels(&g, nodes, xs, free, &opt, empty)
		settle(&g, nodes, xs, EFK, ETK, free, empty)
		snap(&g, xs, empty, &opt)
		for ei in 0 ..< m {
			if direct[ei] {
				continue
			}
			e := &edges[ei]
			a_dx := EFD[first_seg[ei]]
			b_dx := ETD[last_seg[ei]]
			e.tail_dx = e.reversed ? b_dx : a_dx
			e.head_dx = e.reversed ? a_dx : b_dx
		}
	}

	align_ports(&g, xs, empty)

	// A rank that holds nothing but the bends of edges is only there because some other edge has a
	// label or a twin. Its bends move onto the straight line between the ends of their edges, and
	// one that gets there is left out of the route, so that the edge is drawn as a single curve.
	on_line := make([]bool, n)
	if empty != nil && !opt.tracks {
		straighten(&g, xs, empty, first_dummy, span, opt.apart ? 0 : opt.edge_sep, on_line)
	}
	if !opt.tracks {
		past_labels(&g, xs, first_dummy, span, opt.edge_sep, on_line)
	}
	// An edge is cut where it passes a rank that holds something, and each piece crosses one gap.
	// With `tracks`, every piece that does not run straight gets a track to run across on at
	// right angles. Otherwise, where edges spread along their nodes, a piece gets one only if it
	// needs a level to turn onto. `pieceStart` gives every edge's run of pieces.
	piece_start := make([]int, m + 1)
	has_pieces := opt.tracks || (spans && !opt.straight)
	pieces: Pieces
	track_count := make([]int, max_rank + 1)
	if has_pieces {
		for ei in 0 ..< m {
			piece_start[ei] = len(pieces.from)
			if direct[ei] {
				continue
			}
			d0 := first_dummy[ei]
			// An edge that keeps a bend to stay clear of its twin is drawn through the bend, as it is.
			twin := false
			for d, end := d0, d0 < 0 ? d0 : d0 + span[ei] - 1; d < end; d += 1 {
				// So is one that has a bend left out in a rank of labels: its curve crosses that rank.
				bare := empty != nil && empty[RANK[d]]
				if !opt.tracks && bare != on_line[d] {
					twin = true
				}
			}
			if twin {
				continue
			}
			x := xs[EF[first_seg[ei]]] + EFD[first_seg[ei]]
			rank := RANK[EF[first_seg[ei]]]
			for d, end := d0, d0 < 0 ? d0 : d0 + span[ei] - 1; d < end; d += 1 {
				if empty != nil && empty[RANK[d]] {
					continue
				}
				append(&pieces.from, x)
				append(&pieces.to, xs[d])
				append(&pieces.rank, rank)
				append(&pieces.lower, d)
				x = xs[d]
				rank = RANK[d]
			}
			append(&pieces.from, x)
			append(&pieces.to, xs[ET[last_seg[ei]]] + ETD[last_seg[ei]])
			append(&pieces.rank, rank)
			append(&pieces.lower, -1)
		}
		piece_start[m] = len(pieces.from)
	}

	// Ranks that hold only border ports or their pass-through dummies need little room of their own.
	port_only :: proc(layer_start, order: []int, KIND: []Kind, r: int, kind: Kind) -> bool {
		found := false
		for i in layer_start[r] ..< layer_start[r + 1] {
			k := KIND[order[i]]
			if k == kind {
				found = true
			} else if k != .Dummy {
				return false
			}
		}
		return found
	}
	start_ranks := port_only(layer_start, order, KIND, 0, .Start_Port) ? step : 0
	end_ranks := port_only(layer_start, order, KIND, max_rank, .End_Port) ? step : 0
	// The longest way across that any edge travels in the gap below each rank.
	run := make([]f64, max_rank + 1)
	for e in 0 ..< segments {
		across := abs(xs[EF[e]] + EFD[e] - xs[ET[e]] - ETD[e])
		if across > run[RANK[EF[e]]] {
			run[RANK[EF[e]]] = across
		}
	}
	band_top := make([]f64, max_rank + 1)
	band_bottom := make([]f64, max_rank + 1)
	usual :: proc(r, start_ranks, end_ranks, max_rank, step: int, opt: ^Layered_Options) -> f64 {
		return (r < start_ranks || r >= max_rank - end_ranks ? opt.port_sep : opt.rank_sep) / f64(step)
	}
	// The room under each rank. Edges that are not cut into pieces need more where they run far across.
	gap_under := make([]f64, max_rank + 1)
	for r in 0 ..< max_rank {
		u := usual(r, start_ranks, end_ranks, max_rank, step, &opt)
		gap_under[r] = has_pieces ? u : js_max(u, js_min((MAX_GAP * opt.rank_sep) / f64(step), run[r] * MIN_SLOPE))
	}
	// A rank between two ranks of nodes, which holds labels and bends only.
	between := make([]bool, max_rank + 1)
	slice.fill(between, true)
	for i in 0 ..< real {
		between[RANK[i]] = false
	}
	for r := 1; r < max_rank; r += 1 {
		if opt.tracks || !between[r] || (heads[r] != 1 && heads[r] != 2) {
			continue
		}
		shift := js_min(opt.head_room / 2, gap_under[heads[r] == 1 ? r - 1 : r] / 2)
		gap_under[r - 1] += heads[r] == 1 ? -shift : shift
		gap_under[r] += heads[r] == 1 ? shift : -shift
	}
	// The part of its rank that an edge runs straight through at a bend or label. A bare bend
	// beside labels keeps to the middle half, which leaves the curves either side of it more room
	// and still keeps them clear of the labels' corners.
	inset :: proc(d: int, KIND: []Kind, RANK: []int, between: []bool, band_top, band_bottom: []f64, tracks: bool) -> f64 {
		return KIND[d] == .Dummy && between[RANK[d]] && !tracks ? (band_bottom[RANK[d]] - band_top[RANK[d]]) / 4 : 0
	}
	// The rank that the pieces leaving each rank arrive at, past any that hold only bends, and
	// the room between the two, which grows to hold the gap's tracks or levels: these keep
	// `margin` from the ranks, and between `leastPitch` and `mostPitch` from each other.
	margin := opt.tracks ? TRACK_MARGIN : LEVEL_MARGIN
	least_pitch := opt.tracks ? TRACK_PITCH : LEVEL_PITCH
	most_pitch := opt.tracks ? TRACK_SPREAD : LEVEL_PITCH
	below := make([]int, max_rank + 1)
	if has_pieces {
		room := make([]f64, max_rank + 1)
		for r in 0 ..< max_rank {
			if empty != nil && empty[r] {
				continue
			}
			next := r + 1
			room[r] = gap_under[r]
			for next < max_rank && empty != nil && empty[next] {
				room[r] += gap_under[next]
				next += 1
			}
			below[r] = next
		}
		for k in 0 ..< len(pieces.from) {
			append(&pieces.wide, abs(pieces.from[k] - pieces.to[k]) > LEVEL_WIDE * room[pieces.rank[k]] ? 1 : 0)
		}
		tall := make([]f64, max_rank + 1)
		assign_tracks(&pieces, track_count, !opt.tracks, room, tall)
		for r in 0 ..< max_rank {
			if track_count[r] > 0 {
				gap_under[r] += js_max(0, 2 * margin + f64(track_count[r] - 1) * least_pitch - room[r])
			} else if tall[r] > 0 {
				gap_under[r] += js_max(0, js_min(MAX_GAP * opt.rank_sep, tall[r]) - room[r])
			}
		}
	}
	y: f64 = 0
	for r in 0 ..= max_rank {
		h: f64 = 0
		for i in layer_start[r] ..< layer_start[r + 1] {
			if H[order[i]] > h {
				h = H[order[i]]
			}
		}
		band_top[r] = y
		band_bottom[r] = y + h
		y += h + gap_under[r]
	}
	height := y
	// Where a piece runs across its gap, or would on another track of its group: its tracks sit
	// in the middle of the gap, the first at the top.
	Track_Y :: struct {
		pieces:      ^Pieces,
		band_top:    []f64,
		band_bottom: []f64,
		below:       []int,
		track_count: []int,
		tracks:      bool,
		margin:      f64,
		most_pitch:  f64,
	}
	track_y :: proc(t: ^Track_Y, piece: int, on_track: int) -> f64 {
		r := t.pieces.rank[piece]
		top := t.band_bottom[r]
		bottom := t.band_top[t.below[r]]
		count := t.tracks ? t.track_count[r] : t.pieces.levels[piece]
		pitch := count > 1 ? js_min(t.most_pitch, (bottom - top - 2 * t.margin) / f64(count - 1)) : 0
		return (top + bottom) / 2 + (f64(on_track) - f64(count - 1) / 2) * pitch
	}
	ty := Track_Y{&pieces, band_top, band_bottom, below, track_count, opt.tracks, margin, most_pitch}

	min_x := INF
	max_x := -INF
	for i in 0 ..< n {
		half := W[i] / 2
		if xs[i] - half < min_x {
			min_x = xs[i] - half
		}
		if xs[i] + half > max_x {
			max_x = xs[i] + half
		}
	}
	// Where edges spread along their nodes, a rank whose nodes only send edges on stands on one
	// line, and a rank whose nodes only receive them hangs from one, so that the edges of nodes of
	// different heights set out from, or arrive at, the same level. In any other rank the nodes
	// are centered.
	arrives := make([]bool, max_rank + 1)
	leaves := make([]bool, max_rank + 1)
	for i in 0 ..< real {
		if KIND[i] != .Node || !spans {
			continue
		}
		if pred_start[i + 1] > pred_start[i] {
			arrives[RANK[i]] = true
		}
		if succ_start[i + 1] > succ_start[i] {
			leaves[RANK[i]] = true
		}
	}
	for i in 0 ..< real {
		node := &nodes[i]
		r := node.rank
		node.x = xs[i] - min_x
		if KIND[i] == .Node && leaves[r] && !arrives[r] {
			node.y = band_bottom[r] - node.h / 2
		} else if KIND[i] == .Node && arrives[r] && !leaves[r] {
			node.y = band_top[r] + node.h / 2
		} else {
			node.y = (band_top[r] + band_bottom[r]) / 2
		}
	}

	for ei in 0 ..< m {
		e := &edges[ei]
		first := &nodes[e.reversed ? e.head : e.tail]
		last := &nodes[e.reversed ? e.tail : e.head]
		pts := make([dynamic]f64)
		append(&pts, first.x + (e.reversed ? e.head_dx : e.tail_dx), first.y + first.h / 2)
		d0 := first_dummy[ei]
		if has_pieces && piece_start[ei + 1] > piece_start[ei] {
			for k in piece_start[ei] ..< piece_start[ei + 1] {
				if pieces.track[k] >= 0 && (opt.tracks || pieces.wide[k] == 1) {
					across := track_y(&ty, k, pieces.track[k])
					append(&pts, pieces.from[k] - min_x, across, pieces.to[k] - min_x, across)
				} else if pieces.track[k] > 0 {
					// A short piece among levels runs straight until it is past the level before its
					// own, and turns in one S from there, so that it crosses none of them.
					append(&pts, pieces.from[k] - min_x, track_y(&ty, k, pieces.track[k] - 1))
				}
				d := pieces.lower[k]
				if d < 0 {
					continue
				}
				append(&pts, xs[d] - min_x, band_top[RANK[d]] + inset(d, KIND, RANK, between, band_top, band_bottom, opt.tracks))
				if band_bottom[RANK[d]] > band_top[RANK[d]] {
					append(&pts, xs[d] - min_x, band_bottom[RANK[d]] - inset(d, KIND, RANK, between, band_top, band_bottom, opt.tracks))
				}
			}
		} else if d0 >= 0 {
			for d, end := d0, d0 + span[ei] - 1; d < end; d += 1 {
				if on_line[d] {
					continue
				}
				x := xs[d] - min_x
				top := band_top[RANK[d]]
				bottom := band_bottom[RANK[d]]
				append(&pts, x, top + inset(d, KIND, RANK, between, band_top, band_bottom, opt.tracks))
				if bottom > top {
					append(&pts, x, bottom - inset(d, KIND, RANK, between, band_top, band_bottom, opt.tracks))
				}
			}
		}
		append(&pts, last.x + (e.reversed ? e.tail_dx : e.head_dx), last.y - last.h / 2)
		if e.reversed {
			for i, j := 0, len(pts) - 2; i < j; i, j = i + 2, j - 2 {
				tx0 := pts[i]
				ty0 := pts[i + 1]
				pts[i] = pts[j]
				pts[i + 1] = pts[j + 1]
				pts[j] = tx0
				pts[j + 1] = ty0
			}
		}
		e.points = pts
		ln := label_node[ei]
		if ln >= 0 {
			e.label_x = xs[ln] - min_x
			e.label_y = (band_top[RANK[ln]] + band_bottom[RANK[ln]]) / 2
		} else if e.label_w > 0 {
			e.label_x = (pts[0] + pts[len(pts) - 2]) / 2
			e.label_y = (pts[1] + pts[len(pts) - 1]) / 2
		}
	}

	return {width = max_x - min_x, height = height}
}

// The pieces of edges that each cross one gap: where they leave the rank above and reach the
// one below, the rank above, the bend they end at (or -1 at the edge's last node), and the
// track they run across on (or -1 when they have none). Where only some pieces are given a
// level to turn onto, `wide` marks those that run far across, `levels` is how many tracks the
// group a piece belongs to takes, or 0 for a piece that needs none, and each piece's track
// counts from its group's first. A piece that is not `wide` curves from the level above its own.
@(private)
Pieces :: struct {
	from:   [dynamic]f64,
	to:     [dynamic]f64,
	rank:   [dynamic]int,
	lower:  [dynamic]int,
	track:  [dynamic]int,
	levels: [dynamic]int,
	wide:   [dynamic]int,
}

@(private)
Graph :: struct {
	n:            int,
	real:         int,
	max_rank:     int,
	W:            []f64,
	KIND:         []Kind,
	RANK:         []int,
	// Segment endpoints, and where each segment attaches on them.
	EF:           []int,
	ET:           []int,
	EFD:          []f64,
	ETD:          []f64,
	succ_start:   []int,
	succ_e:       []int,
	pred_start:   []int,
	pred_e:       []int,
	layer_start:  []int,
	order:        []int,
	pos:          []int,
	offsets:      bool,
	// Ranks whose order must remain fixed.
	fixed:        []bool,
	// `GRP` and `group_parent` are there when `has_groups` is.
	GRP:          []int,
	has_groups:   bool,
	group_parent: []int,
}

// Reverses the edges that close a cycle, found by depth-first search in declaration order.
orient :: proc(nodes: []LNode, edges: []LEdge) {
	n := len(nodes)
	m := len(edges)
	start := make([]int, n + 1)
	for i in 0 ..< m {
		e := &edges[i]
		e.reversed = nodes[e.head].kind == .Start_Port || nodes[e.tail].kind == .End_Port
		if !e.reversed {
			start[e.tail + 1] += 1
		}
	}
	for i in 0 ..< n {
		start[i + 1] += start[i]
	}
	out := make([]int, start[n])
	{
		fill := make([]int, n)
		copy(fill, start[:n])
		for i in 0 ..< m {
			if !edges[i].reversed {
				out[fill[edges[i].tail]] = i
				fill[edges[i].tail] += 1
			}
		}
	}
	state := make([]u8, n)
	cursor := make([]int, n)
	copy(cursor, start[:n])
	stack := make([dynamic]int)
	for root in 0 ..< n {
		if state[root] != 0 {
			continue
		}
		append(&stack, root)
		state[root] = 1
		for len(stack) > 0 {
			v := stack[len(stack) - 1]
			if cursor[v] < start[v + 1] {
				e := &edges[out[cursor[v]]]
				cursor[v] += 1
				w := e.head
				if state[w] == 1 {
					e.reversed = true
				} else if state[w] == 0 {
					state[w] = 1
					append(&stack, w)
				}
			} else {
				state[v] = 2
				pop(&stack)
			}
		}
	}
}

rank :: proc(nodes: []LNode, edges: []LEdge, step: int) {
	n := len(nodes)
	m := len(edges)
	from := make([]int, m)
	to := make([]int, m)
	len_ := make([]int, m)
	out_start := make([]int, n + 1)
	in_start := make([]int, n + 1)
	for i in 0 ..< m {
		e := &edges[i]
		a := e.reversed ? e.head : e.tail
		b := e.reversed ? e.tail : e.head
		from[i] = a
		to[i] = b
		// Stored in an `Int32Array` upstream, so a fraction is cut off.
		len_[i] = js_to_int32(js_max(1, e.minlen) * f64(step))
		out_start[a + 1] += 1
		in_start[b + 1] += 1
	}
	for i in 0 ..< n {
		out_start[i + 1] += out_start[i]
		in_start[i + 1] += in_start[i]
	}
	out_e := make([]int, m)
	in_e := make([]int, m)
	{
		of := make([]int, n)
		copy(of, out_start[:n])
		inf := make([]int, n)
		copy(inf, in_start[:n])
		for i in 0 ..< m {
			out_e[of[from[i]]] = i
			of[from[i]] += 1
			in_e[inf[to[i]]] = i
			inf[to[i]] += 1
		}
	}

	r := make([]int, n)
	// Start ports go above every node later, so they don't push their targets down a rank.
	for i in 0 ..< n {
		if nodes[i].kind == .Start_Port {
			r[i] = -step
		}
	}
	indeg := make([]int, n)
	for i in 0 ..< n {
		indeg[i] = in_start[i + 1] - in_start[i]
	}
	topo := make([]int, n)
	count := 0
	for i in 0 ..< n {
		if indeg[i] == 0 {
			topo[count] = i
			count += 1
		}
	}
	for q := 0; q < count; q += 1 {
		v := topo[q]
		for k in out_start[v] ..< out_start[v + 1] {
			ei := out_e[k]
			w := to[ei]
			if r[v] + len_[ei] > r[w] {
				r[w] = r[v] + len_[ei]
			}
			indeg[w] -= 1
			if indeg[w] == 0 {
				topo[count] = w
				count += 1
			}
		}
	}

	// Longest-path ranking leaves loosely attached nodes far from their neighbours.
	// Move each node toward the side that has more edges.
	for pass := 0; pass < 8; pass += 1 {
		changed := false
		for q := count - 1; q >= 0; q -= 1 {
			v := topo[q]
			ins := in_start[v + 1] - in_start[v]
			outs := out_start[v + 1] - out_start[v]
			if ins == 0 && outs == 0 {
				continue
			}
			lo := -INF
			hi := INF
			for k in in_start[v] ..< in_start[v + 1] {
				ei := in_e[k]
				lo = js_max(lo, f64(r[from[ei]] + len_[ei]))
			}
			for k in out_start[v] ..< out_start[v + 1] {
				ei := out_e[k]
				hi = js_min(hi, f64(r[to[ei]] - len_[ei]))
			}
			next := r[v]
			if outs > ins && hi != INF {
				next = int(hi)
			} else if ins > outs && lo != -INF {
				next = int(lo)
			}
			if next != r[v] {
				r[v] = next
				changed = true
			}
		}
		if !changed {
			break
		}
	}

	min_ := INF
	max_ := -INF
	start_ports := false
	for i in 0 ..< n {
		kind := nodes[i].kind
		if kind == .Start_Port {
			start_ports = true
		}
		if kind == .Start_Port || kind == .End_Port {
			continue
		}
		if f64(r[i]) < min_ {
			min_ = f64(r[i])
		}
		if f64(r[i]) > max_ {
			max_ = f64(r[i])
		}
	}
	if min_ == INF {
		min_ = 0
		max_ = 0
	}
	for i in 0 ..< n {
		if nodes[i].kind == .Start_Port {
			r[i] = int(min_) - step
		} else if nodes[i].kind == .End_Port {
			r[i] = int(max_) + step
		}
	}
	if start_ports {
		min_ -= f64(step)
	}
	for i in 0 ..< n {
		nodes[i].rank = r[i] - int(min_)
	}
}

// The ends of edges that may move along one side of a node (0 the side its edges arrive at, 1 the
// other), ordered by their opposite nodes to avoid crossings. `ids` and `room` must start empty.
// `ids` receives the ends; `room` receives their minimum gaps. Returns the sum of the gaps.
// When there is too little room for a full pitch between each pair, the edges that leave side by
// side move closer together, since they have no arrowheads to keep apart. With less room still,
// neighbours that run the same way share a place, which keeps an arrowhead apart from an edge
// that leaves beside it.
@(private)
side_ends :: proc(g: ^Graph, v: int, side: int, span: f64, kinds: []End, ids: ^[dynamic]int, room: ^[dynamic]f64) -> f64 {
	start := side == 0 ? g.pred_start : g.succ_start
	list := side == 0 ? g.pred_e : g.succ_e
	other := side == 0 ? g.EF : g.ET
	pos := g.pos
	for k in start[v] ..< start[v + 1] {
		if kinds[list[k]] != .Held {
			append(ids, list[k])
		}
	}
	if len(ids^) < 2 {
		return 0
	}
	By_Other :: struct {
		pos:   []int,
		other: []int,
	}
	data := By_Other{pos, other}
	js_sort(ids[:], proc(a, b: int, user: rawptr) -> f64 {
		d := (^By_Other)(user)
		return js_or(f64(d.pos[d.other[a]] - d.pos[d.other[b]]), f64(a - b))
	}, &data)
	// `share` of the upstream: 0 gives every gap 1, 1 gives leaves side by side 0.5, and 2 lets
	// neighbours that run the same way share a place.
	fill :: proc(ids: []int, room: ^[dynamic]f64, kinds: []End, share: int) -> f64 {
		total: f64 = 0
		resize(room, len(ids))
		room^[0] = 0
		for k in 1 ..< len(ids) {
			same := kinds[ids[k]] == kinds[ids[k - 1]]
			leaves := same && kinds[ids[k]] == .Leaves
			switch share {
			case 0:
				room^[k] = 1
			case 1:
				room^[k] = leaves ? 0.5 : 1
			case:
				room^[k] = same ? 0 : 1
			}
			total += room^[k]
		}
		return total
	}
	total := fill(ids[:], room, kinds, 0)
	if span / total < MIN_PITCH {
		total = fill(ids[:], room, kinds, 1)
	}
	if span / total < MIN_PITCH {
		total = fill(ids[:], room, kinds, 2)
	}
	if total == 0 {
		return 0
	}
	pitch := js_min(PORT_PITCH, span / total)
	for k in 1 ..< len(ids^) {
		room^[k] *= pitch
	}
	return total * pitch
}

// Gives the edges that meet one side of a node places of their own along it, around its middle.
@(private)
spread :: proc(g: ^Graph, nodes: []LNode, EFK: []End, ETK: []End) {
	real := g.real
	W := g.W
	EFD := g.EFD
	ETD := g.ETD
	for v in 0 ..< real {
		span := js_min(nodes[v].span, W[v])
		if span <= 0 || nodes[v].kind != .Node {
			continue
		}
		for side in 0 ..< 2 {
			ids := make([dynamic]int)
			room := make([dynamic]f64)
			total := side_ends(g, v, side, span, side == 0 ? ETK : EFK, &ids, &room)
			if total == 0 {
				continue
			}
			dx := side == 0 ? ETD : EFD
			at := -total / 2
			for k in 0 ..< len(ids) {
				at += room[k]
				dx[ids[k]] = at
			}
		}
	}
}

// The segment of an edge that reaches the next point held in place, on the way up from segment
// `e` (side 0) or down: past the bends in ranks that hold nothing else.
@(private)
follow :: proc(g: ^Graph, empty: []bool, e: int, side: int) -> int {
	if empty == nil {
		return e
	}
	e := e
	for hops := 0; hops < 100000; hops += 1 {
		u := side == 0 ? g.EF[e] : g.ET[e]
		if g.KIND[u] != .Dummy || !empty[g.RANK[u]] {
			break
		}
		e = side == 0 ? g.pred_e[g.pred_start[u]] : g.succ_e[g.succ_start[u]]
	}
	return e
}

// Aligns border ports with the ends on their nodes so edges run straight across the gap.
// Ports are kept `edgeSep` apart while placed, more than ends on a short side get, so
// without this an edge turns outside the border and again in the gap.
// Leaves a rank alone unless every port can move without passing or meeting its neighbors.
@(private)
align_ports :: proc(g: ^Graph, xs: []f64, empty: []bool) {
	Pair :: struct {
		r:    int,
		kind: Kind,
	}
	for p in ([2]Pair{{0, .Start_Port}, {g.max_rank, .End_Port}}) {
		r := p.r
		kind := p.kind
		s := g.layer_start[r]
		end := g.layer_start[r + 1]
		to := make([dynamic]f64)
		for i in s ..< end {
			v := g.order[i]
			start := kind == .Start_Port
			if g.KIND[v] != kind || (start ? g.succ_start[v + 1] - g.succ_start[v] : g.pred_start[v + 1] - g.pred_start[v]) != 1 {
				break
			}
			e := follow(g, empty, start ? g.succ_e[g.succ_start[v]] : g.pred_e[g.pred_start[v]], start ? 1 : 0)
			at := start ? xs[g.ET[e]] + g.ETD[e] : xs[g.EF[e]] + g.EFD[e]
			if len(to) > 0 && at < to[len(to) - 1] + TWIN {
				break
			}
			append(&to, at)
		}
		if len(to) == 0 || len(to) != end - s {
			continue
		}
		for i in s ..< end {
			xs[g.order[i]] = to[i - s]
		}
	}
}

// How many ends that may move along it each node has on the side its edges arrive at, and on
// the other. An end that has a side to itself keeps to the middle; ends that share one cannot
// all be there, so those may move.
@(private)
free_ends :: proc(g: ^Graph, EFK: []End, ETK: []End) -> [2][]int {
	free := [2][]int{make([]int, g.n), make([]int, g.n)}
	for e in 0 ..< len(g.EF) {
		if ETK[e] != .Held {
			free[0][g.ET[e]] += 1
		}
		if EFK[e] != .Held {
			free[1][g.EF[e]] += 1
		}
	}
	return free
}

// How far along the flow the handles of a plain S reach, as a share of the way it travels along
// it. Half gives an even S. One that runs more than eight times as far across as along turns
// sooner and crosses in a straighter line, down to a quarter at sixteen times. The layout uses
// this to tell how near two curves will pass, and the drawing to draw them.
ease :: proc "contextless" (across: f64, along: f64) -> f64 {
	return js_max(0.25, js_min(0.5, (4 * abs(along)) / js_or(abs(across), 1)))
}

// Brings the labels and bends of each edge into line with an end of the edge, so that it runs
// straight from that end and turns once, at the other: with the end that has fewer edges beside
// it on its node, which is the one nearer the middle of its side, or else with the other, and
// as near to that as what is beside them in their ranks leaves room. The other end may then move
// along its node to meet the line. Bends in ranks that hold nothing else are left to `straighten`.
// An edge with no one line that all of its labels and bends have room on has each brought into
// line with the nearest point above or below that is held in place.
@(private)
align_labels :: proc(g: ^Graph, nodes: []LNode, xs: []f64, free: [2][]int, opt: ^Layered_Options, empty: []bool) {
	Align :: struct {
		g:     ^Graph,
		nodes: []LNode,
		xs:    []f64,
		free:  [2][]int,
		opt:   ^Layered_Options,
		empty: []bool,
		sep:   f64,
	}
	al := Align{g, nodes, xs, free, opt, empty, opt.edge_sep}
	KIND := g.KIND
	EF := g.EF
	ET := g.ET
	succ_start := g.succ_start
	succ_e := g.succ_e
	pred_start := g.pred_start
	pred_e := g.pred_e
	layer_start := g.layer_start
	order := g.order
	placed :: proc(a: ^Align, v: int) -> bool {
		return a.g.KIND[v] == .Label || (a.g.KIND[v] == .Dummy && !(a.empty != nil && a.empty[a.g.RANK[v]]))
	}
	// Where segment `e` ends on the way up (side 0) or down, and how many ends share that side of
	// the node there: none for a point that is not on a node.
	end :: proc(a: ^Align, e: int, side: int) -> [2]f64 {
		u := side == 0 ? a.g.EF[e] : a.g.ET[e]
		x := side == 0 ? a.xs[u] + a.g.EFD[e] : a.xs[u] + a.g.ETD[e]
		return {x, u < a.g.real && a.nodes[u].kind == .Node ? f64(a.free[1 - side][u]) : 0}
	}
	// The room the neighbours in its rank leave a label or bend: a full gap from a node or between
	// two labels, half of one between a label and a line that passes it.
	room :: proc(a: ^Align, v: int) -> [2]f64 {
		g := a.g
		s := g.layer_start[g.RANK[v]]
		i := s + g.pos[v]
		clear :: proc(a: ^Align, other, v: int) -> f64 {
			g := a.g
			sep := a.sep
			return(
				g.W[other] / 2 +
				g.W[v] / 2 +
				(g.KIND[other] == .Node ? a.opt.node_sep / 2 + sep / 2 : g.KIND[other] == g.KIND[v] ? sep : sep / 2) \
			)
		}
		return {
			i > s ? a.xs[g.order[i - 1]] + clear(a, g.order[i - 1], v) : -INF,
			i + 1 < g.layer_start[g.RANK[v] + 1] ? a.xs[g.order[i + 1]] - clear(a, g.order[i + 1], v) : INF,
		}
	}
	// The place between `lo` and `hi` that is in line with one of two ends, or else nearest the first choice.
	choose :: proc(x: f64, up: [2]f64, down: [2]f64, lo, hi: f64) -> f64 {
		up_first := up[1] != down[1] ? up[1] < down[1] : abs(up[0] - x) <= abs(down[0] - x)
		choices := up_first ? [2]f64{up[0], down[0]} : [2]f64{down[0], up[0]}
		for choice in choices {
			if choice >= lo && choice <= hi {
				return choice
			}
		}
		return js_max(lo, js_min(hi, choices[0]))
	}
	done := make([]bool, g.n)
	chain := make([dynamic]int)
	for r := 1; r < g.max_rank; r += 1 {
		for i in layer_start[r] ..< layer_start[r + 1] {
			if !placed(&al, order[i]) || done[order[i]] {
				continue
			}
			// The edge's labels and bends from its first node to its last, and the room they share.
			top := order[i]
			for is_dummy(KIND[EF[pred_e[pred_start[top]]]]) {
				top = EF[pred_e[pred_start[top]]]
			}
			bottom := top
			lo := -INF
			hi := INF
			clear(&chain)
			for d := top; is_dummy(KIND[d]); d = ET[succ_e[succ_start[d]]] {
				bottom = d
				if !placed(&al, d) {
					continue
				}
				done[d] = true
				append(&chain, d)
				least_most := room(&al, d)
				if least_most[0] > lo {
					lo = least_most[0]
				}
				if least_most[1] < hi {
					hi = least_most[1]
				}
			}
			if lo <= hi {
				x := choose(xs[chain[0]], end(&al, pred_e[pred_start[top]], 0), end(&al, succ_e[succ_start[bottom]], 1), lo, hi)
				for d in chain {
					xs[d] = x
				}
				continue
			}
			for d in chain {
				least_most := room(&al, d)
				if least_most[0] > least_most[1] {
					continue
				}
				xs[d] = choose(
					xs[d],
					end(&al, follow(g, empty, pred_e[pred_start[d]], 0), 0),
					end(&al, follow(g, empty, succ_e[succ_start[d]], 1), 1),
					least_most[0],
					least_most[1],
				)
			}
		}
	}
}

// Once the nodes have their places, moves an end along its side when that lets its edge run
// straight: when the point the edge runs to, or some part of the side it runs to, is in line
// with the end's own side. Any other end leans towards the point its edge runs to, where its
// side is long enough, and an end with a side to itself stays in the middle. On a group, the
// ends keep clear of the points where other edges pass through its border.
@(private)
settle :: proc(g: ^Graph, nodes: []LNode, xs: []f64, EFK: []End, ETK: []End, free: [2][]int, empty: []bool) {
	Settle :: struct {
		g:     ^Graph,
		nodes: []LNode,
		xs:    []f64,
		EFK:   []End,
		ETK:   []End,
		free:  [2][]int,
		empty: []bool,
	}
	st := Settle{g, nodes, xs, EFK, ETK, free, empty}
	real := g.real
	W := g.W
	EF := g.EF
	ET := g.ET
	EFD := g.EFD
	ETD := g.ETD
	pos := g.pos
	// Where the end of segment `e` on node `v` should be, from the middle of its side. The edge is
	// followed up from the segment (side 0) or down, past the bends in ranks that hold nothing
	// else, to where it next comes to a point that is held in place or to another node's side.
	wanted :: proc(st: ^Settle, e: int, side: int, v: int, span: f64, again: bool) -> f64 {
		e := e
		g := st.g
		xs := st.xs
		if st.free[side][v] < 2 {
			return 0
		}
		e = follow(g, st.empty, e, side)
		u := side == 0 ? g.EF[e] : g.ET[e]
		point := side == 0 ? xs[u] + g.EFD[e] : xs[u] + g.ETD[e]
		// Once the other end has its place, this one comes into line with it if it can.
		if again && abs(point - xs[v]) <= span / 2 + IN_LINE {
			return js_max(-span / 2, js_min(span / 2, point - xs[v]))
		}
		// The part of the other side that its end may move along, if it may move.
		middle := point
		width: f64 = 0
		if u < g.real && st.nodes[u].kind == .Node && (side == 0 ? st.EFK : st.ETK)[e] != .Held && st.free[1 - side][u] >= 2 {
			width = js_max(0, js_min(st.nodes[u].span, g.W[u]))
			if width > 0 {
				middle = xs[u]
			}
		}
		lo := js_max(xs[v] - span / 2, middle - width / 2)
		hi := js_min(xs[v] + span / 2, middle + width / 2)
		// Two sides with no part in line: the end leans towards the other, if its side is long enough.
		if lo > hi + IN_LINE {
			lean := js_max(0, span / 2 - LEAN_CLEAR)
			return js_max(-lean, js_min(lean, point - xs[v]))
		}
		// Both ends settle on one place in the part the two sides share: nearer the middle of the narrower.
		place := (xs[v] * width + middle * span) / (width + span)
		return js_max(lo, js_min(hi, place)) - xs[v]
	}
	// End order and spacing stay fixed across passes; held ends divide free ends into runs.
	Side_Ends :: struct {
		v:    int,
		side: int,
		span: f64,
		ids:  [dynamic]int,
		room: [dynamic]f64,
		all:  [dynamic]int,
	}
	sides := make([dynamic]Side_Ends)
	for v in 0 ..< real {
		span := js_min(nodes[v].span, W[v])
		if span <= 0 || nodes[v].kind != .Node {
			continue
		}
		for side in 0 ..< 2 {
			other := side == 0 ? EF : ET
			start := side == 0 ? g.pred_start : g.succ_start
			list := side == 0 ? g.pred_e : g.succ_e
			ids := make([dynamic]int)
			room := make([dynamic]f64)
			side_ends(g, v, side, span, side == 0 ? ETK : EFK, &ids, &room)
			if len(ids) == 0 {
				continue
			}
			if len(ids) == 1 {
				resize(&room, 1)
				room[0] = 0
			}
			all := make([dynamic]int)
			for k in start[v] ..< start[v + 1] {
				append(&all, list[k])
			}
			By_Other :: struct {
				pos:   []int,
				other: []int,
			}
			data := By_Other{pos, other}
			js_sort(all[:], proc(a, b: int, user: rawptr) -> f64 {
				d := (^By_Other)(user)
				return js_or(f64(d.pos[d.other[a]] - d.pos[d.other[b]]), f64(a - b))
			}, &data)
			append(&sides, Side_Ends{v, side, span, ids, room, all})
		}
	}
	// The ends of an edge follow each other, so the nodes are gone over until none moves: a few
	// times at most, in practice.
	sum := make([dynamic]f64)
	count := make([dynamic]int)
	for pass, moved := 0, true; moved && pass < 6; pass += 1 {
		moved = false
		for &s in sides {
			v := s.v
			side := s.side
			span := s.span
			ids := s.ids
			room := s.room
			all := s.all
			kinds := side == 0 ? ETK : EFK
			dx := side == 0 ? ETD : EFD
			k := 0
			lo := -span / 2
			for i in 0 ..= len(all) {
				held := i < len(all) && kinds[all[i]] == .Held
				if i < len(all) && !held {
					continue
				}
				// Free ends since the last held end occupy ids[k..k + size).
				size := 0
				for j := i - 1; j >= 0 && kinds[all[j]] != .Held; j -= 1 {
					size += 1
				}
				hi := held ? dx[all[i]] - PORT_PITCH : span / 2
				if size > 0 {
					// Isotonic fitting preserves order and spacing by pooling neighbours that are too close.
					clear(&sum)
					clear(&count)
					before: f64 = 0
					for j in 0 ..< size {
						if j > 0 {
							before += room[k + j]
						}
						append(&sum, wanted(&st, ids[k + j], side, v, span, pass > 0) - before)
						append(&count, 1)
						// Keep ends together when spacing forced them to share a place.
						together := j > 0 && room[k + j] == 0
						for len(sum) > 1 && (together || sum[len(sum) - 2] / f64(count[len(count) - 2]) > sum[len(sum) - 1] / f64(count[len(count) - 1])) {
							together = false
							top := pop(&sum)
							pooled := pop(&count)
							sum[len(sum) - 1] += top
							count[len(count) - 1] += pooled
						}
					}
					total := before
					j := 0
					before = 0
					for b in 0 ..< len(sum) {
						// Center the run if it cannot fit between held ends.
						level := hi - total < lo ? (lo + hi - total) / 2 : js_max(lo, js_min(hi - total, sum[b] / f64(count[b])))
						for c := 0; c < count[b]; c, j = c + 1, j + 1 {
							if j > 0 {
								before += room[k + j]
							}
							if abs(dx[ids[k + j]] - level - before) > 0.01 {
								moved = true
							}
							dx[ids[k + j]] = level + before
						}
					}
					k += size
				}
				if held {
					lo = dx[all[i]] + PORT_PITCH
				}
			}
		}
	}
}

// Brings edges that are nearly straight into line, by moving a node or bend a little across the
// flow along with everything it is in line with already, where the nodes beside them leave room.
// What is in line stays in line, so each move leaves one more edge straight.
@(private)
snap :: proc(g: ^Graph, xs: []f64, empty: []bool, opt: ^Layered_Options) {
	n := g.n
	KIND := g.KIND
	RANK := g.RANK
	EF := g.EF
	ET := g.ET
	EFD := g.EFD
	ETD := g.ETD
	passed :: proc(g: ^Graph, empty: []bool, u: int) -> bool {
		return empty != nil && g.KIND[u] == .Dummy && empty[g.RANK[u]]
	}
	// Each edge from one point that is held in place to the next, past the bends in ranks that hold nothing else.
	Snap :: struct {
		g:       ^Graph,
		opt:     ^Layered_Options,
		xs:      []f64,
		a:       [dynamic]int,
		b:       [dynamic]int,
		da:      [dynamic]f64,
		db:      [dynamic]f64,
		block:   []int,
		members: [dynamic][dynamic]int,
	}
	sn := Snap {
		g   = g,
		opt = opt,
		xs  = xs,
	}
	for e in 0 ..< len(EF) {
		if passed(g, empty, EF[e]) {
			continue
		}
		f := follow(g, empty, e, 1)
		append(&sn.a, EF[e])
		append(&sn.b, ET[f])
		append(&sn.da, EFD[e])
		append(&sn.db, ETD[f])
	}
	off :: proc(sn: ^Snap, k: int) -> f64 {
		return sn.xs[sn.b[k]] + sn.db[k] - sn.xs[sn.a[k]] - sn.da[k]
	}
	// The nodes in line with each other move as one.
	sn.block = make([]int, n)
	for i in 0 ..< n {
		sn.block[i] = i
		list := make([dynamic]int)
		append(&list, i)
		append(&sn.members, list)
	}
	join :: proc(sn: ^Snap, x, y: int) {
		keep := sn.block[x]
		drop := sn.block[y]
		if keep == drop {
			return
		}
		if len(sn.members[keep]) < len(sn.members[drop]) {
			keep, drop = drop, keep
		}
		for v in sn.members[drop] {
			sn.block[v] = keep
			append(&sn.members[keep], v)
		}
		sn.members[drop] = make([dynamic]int)
	}
	near := make([dynamic]int)
	for k in 0 ..< len(sn.a) {
		d := abs(off(&sn, k))
		if d < 0.01 {
			join(&sn, sn.a[k], sn.b[k])
		} else if d <= BEND_SNAP {
			append(&near, k)
		}
	}
	if len(near) == 0 {
		return
	}
	js_sort(near[:], proc(x, y: int, user: rawptr) -> f64 {
		sn := (^Snap)(user)
		return js_or(abs(off(sn, x)) - abs(off(sn, y)), f64(x - y))
	}, &sn)
	gap :: proc(sn: ^Snap, v: int) -> f64 {
		return half_room(sn.g, sn.opt, v)
	}
	// Whether every node of a block can move by `shift` and keep its room from those beside it.
	free :: proc(sn: ^Snap, id: int, shift: f64) -> bool {
		g := sn.g
		xs := sn.xs
		order := g.order
		for v in sn.members[id] {
			s := g.layer_start[g.RANK[v]]
			end := g.layer_start[g.RANK[v] + 1]
			i := s + g.pos[v]
			if i > s && sn.block[order[i - 1]] != id && xs[v] + shift - xs[order[i - 1]] < gap(sn, v) + gap(sn, order[i - 1]) - 0.01 {
				return false
			}
			if i + 1 < end && sn.block[order[i + 1]] != id && xs[order[i + 1]] - xs[v] - shift < gap(sn, v) + gap(sn, order[i + 1]) - 0.01 {
				return false
			}
		}
		return true
	}
	for k in near {
		d := off(&sn, k)
		if abs(d) < 0.01 {
			join(&sn, sn.a[k], sn.b[k])
			continue
		}
		if abs(d) > BEND_SNAP || sn.block[sn.a[k]] == sn.block[sn.b[k]] {
			continue
		}
		// The smaller of the two blocks moves, if it can; else the other.
		upper := sn.block[sn.a[k]]
		lower := sn.block[sn.b[k]]
		first := len(sn.members[upper]) <= len(sn.members[lower]) ? upper : lower
		for id in ([2]int{first, first == upper ? lower : upper}) {
			shift := id == upper ? d : -d
			if abs(d) > SNAP {
				every := true
				for v in sn.members[id] {
					if KIND[v] != .Dummy {
						every = false
						break
					}
				}
				if !every {
					continue
				}
			}
			if !free(&sn, id, shift) {
				continue
			}
			for v in sn.members[id] {
				xs[v] += shift
			}
			join(&sn, sn.a[k], sn.b[k])
			break
		}
	}
	_ = RANK
}

// Marks the ranks that hold nothing but the bends of edges, if there are any.
@(private)
empty_ranks :: proc(g: ^Graph) -> []bool {
	empty := make([]bool, g.max_rank + 1)
	any := false
	for r := 1; r < g.max_rank; r += 1 {
		only := g.layer_start[r + 1] > g.layer_start[r]
		for i := g.layer_start[r]; only && i < g.layer_start[r + 1]; i += 1 {
			if g.KIND[g.order[i]] != .Dummy {
				only = false
			}
		}
		if only {
			empty[r] = true
			any = true
		}
	}
	return any ? empty : nil
}

// Gives every piece that does not run straight down a track across its gap, and counts the
// tracks of each gap. Two pieces in one gap share a track only where they cannot be mistaken
// for each other: where they do not overlap, or where they leave from or arrive at the same
// point, as the branches of a tree do. Which of two goes above the other is whichever makes
// them cross less. With `curved`, the tracks are levels for curves to turn onto, and only the
// pieces that would run along or too near another get one: each group of those counts its
// tracks from its own first. `room` is the height of the gap under each rank, and `tall`
// receives the height that a gap whose curves mostly cross each other should have instead of levels.
@(private)
assign_tracks :: proc(pieces: ^Pieces, track_count: []int, curved: bool, room: []f64, tall: []f64) {
	Tracks :: struct {
		p:      ^Pieces,
		LO:     []f64,
		HI:     []f64,
		curved: bool,
		line_a: [2 * SAMPLES + 2]f64,
		line_b: [2 * SAMPLES + 2]f64,
	}
	from := pieces.from[:]
	to := pieces.to[:]
	total := len(from)
	// The upstream's `byRank` map, with its keys in the order they were added.
	by_rank_keys := make([dynamic]int)
	by_rank_lists := make([dynamic][dynamic]int)
	by_rank := make(map[int]int)
	for k in 0 ..< total {
		append(&pieces.track, -1)
		append(&pieces.levels, 0)
		if abs(from[k] - to[k]) < IN_LINE {
			continue
		}
		if at, ok := by_rank[pieces.rank[k]]; ok {
			append(&by_rank_lists[at], k)
		} else {
			by_rank[pieces.rank[k]] = len(by_rank_keys)
			append(&by_rank_keys, pieces.rank[k])
			list := make([dynamic]int)
			append(&list, k)
			append(&by_rank_lists, list)
		}
	}
	if len(by_rank_keys) == 0 {
		return
	}
	// The pieces are compared pair by pair, so where each begins and ends across the flow is worked out once.
	t := new(Tracks)
	t.p = pieces
	t.curved = curved
	t.LO = make([]f64, total)
	t.HI = make([]f64, total)
	for k in 0 ..< total {
		t.LO[k] = js_min(from[k], to[k])
		t.HI[k] = js_max(from[k], to[k])
	}
	within :: proc(t: ^Tracks, x: f64, k: int) -> int {
		return x >= t.LO[k] - IN_LINE && x <= t.HI[k] + IN_LINE ? 1 : 0
	}
	mates :: proc(t: ^Tracks, a, b: int) -> bool {
		return abs(t.p.from[a] - t.p.from[b]) < IN_LINE || abs(t.p.to[a] - t.p.to[b]) < IN_LINE
	}
	overlap :: proc(t: ^Tracks, a, b: int) -> bool {
		return t.LO[a] < t.HI[b] - IN_LINE && t.LO[b] < t.HI[a] - IN_LINE
	}
	// Whether a and b need tracks of their own.
	clash :: proc(t: ^Tracks, a, b: int) -> bool {
		return overlap(t, a, b) && !mates(t, a, b)
	}
	// Whether one of a and b could cross the other, depending on which is above.
	meet :: proc(t: ^Tracks, a, b: int) -> bool {
		p := t.p
		return overlap(t, a, b) || within(t, p.to[a], b) + within(t, p.from[b], a) + within(t, p.to[b], a) + within(t, p.from[a], b) > 0
	}
	// How often a and b cross with a on the higher track: a's way down through b, and b's way down to itself through a.
	crossings :: proc(t: ^Tracks, a, b: int) -> int {
		return within(t, t.p.to[a], b) + within(t, t.p.from[b], a)
	}
	// Returns pairs of list indices, smaller first. Omitted pairs cannot meet or clash.
	near_pairs :: proc(t: ^Tracks, list: []int) -> [dynamic]int {
		by_lo := make([]int, len(list))
		for i in 0 ..< len(list) {
			by_lo[i] = i
		}
		By_Lo :: struct {
			t:    ^Tracks,
			list: []int,
		}
		data := By_Lo{t, list}
		js_sort(by_lo, proc(a, b: int, user: rawptr) -> f64 {
			d := (^By_Lo)(user)
			return d.t.LO[d.list[a]] - d.t.LO[d.list[b]]
		}, &data)
		pairs := make([dynamic]int)
		for x in 0 ..< len(by_lo) {
			i := by_lo[x]
			reach := t.HI[list[i]] + 4 * IN_LINE
			for y := x + 1; y < len(by_lo) && t.LO[list[by_lo[y]]] <= reach; y += 1 {
				j := by_lo[y]
				append(&pairs, min(i, j), max(i, j))
			}
		}
		return pairs
	}

	// Gives the pieces of one gap in `list` their tracks, and each the number of tracks that the
	// pieces it has to do with take between them, counting its own from the first of those.
	// Returns the number of tracks. The pieces come without tracks.
	lay :: proc(t: ^Tracks, list: []int) -> int {
		track := t.p.track[:]
		levels := t.p.levels[:]
		// A plain order to start from, and to keep where nothing says otherwise: the pieces that
		// reach furthest go first, so that those of one fan nest.
		js_sort(list, proc(a, b: int, user: rawptr) -> f64 {
			t := (^Tracks)(user)
			return js_or(js_or(t.HI[b] - t.LO[b] - (t.HI[a] - t.LO[a]), t.LO[a] - t.LO[b]), f64(a - b))
		}, t)
		count := len(list)
		above: [dynamic][dynamic]int
		group := make([]int, count)
		for i in 0 ..< count {
			group[i] = i
		}
		find :: proc(group: []int, i: int) -> int {
			i := i
			for group[i] != i {
				group[i] = group[group[i]]
				i = group[i]
			}
			return i
		}
		weighed := count <= MAX_WEIGHED
		// Avoid storing quadratically many pairs in dense gaps.
		pairs: [dynamic]int
		if weighed {
			pairs = near_pairs(t, list)
		}
		clashes: [][dynamic]int
		if weighed {
			clashes = make([][dynamic]int, count)
		}
		for p := 0; p < len(pairs); p += 2 {
			i := pairs[p]
			j := pairs[p + 1]
			if !clash(t, list[i], list[j]) {
				continue
			}
			append(&clashes[i], j)
			append(&clashes[j], i)
		}
		sequence := make([dynamic]int, count)
		for i in 0 ..< count {
			sequence[i] = i
		}
		if weighed {
			// above[j] lists the pieces that should be above list[j]. The order follows as many of
			// these as it can: a piece is placed once all that should be above it are, and when
			// none is free, the one with the fewest still waiting.
			waiting := make([]int, count)
			after := make([][dynamic]int, count)
			above = make([dynamic][dynamic]int, count)
			for p := 0; p < len(pairs); p += 2 {
				i := pairs[p]
				j := pairs[p + 1]
				a := list[i]
				b := list[j]
				if !meet(t, a, b) {
					continue
				}
				// The upstream's `group[find(i)] = find(j)` finds i first.
				fi := find(group, i)
				fj := find(group, j)
				group[fi] = fj
				ab := crossings(t, a, b)
				ba := crossings(t, b, a)
				if ab == ba {
					continue
				}
				first := ab < ba ? i : j
				second := ab < ba ? j : i
				append(&above[second], first)
				append(&after[first], second)
				waiting[second] += 1
			}
			placed := make([]bool, count)
			sequence = make([dynamic]int, 0, count)
			for done := 0; done < count; done += 1 {
				pick := -1
				for i in 0 ..< count {
					if placed[i] {
						continue
					}
					if pick < 0 || waiting[i] < waiting[pick] {
						pick = i
					}
					if waiting[i] == 0 {
						break
					}
				}
				placed[pick] = true
				append(&sequence, pick)
				for j in after[pick] {
					waiting[j] -= 1
				}
			}
		}
		taken := make(map[int]struct{})
		on_track := make([dynamic][dynamic]int)
		rows := 0
		for at in sequence {
			k := list[at]
			tr := 0
			if at < len(above) {
				for i in above[at] {
					if track[list[i]] >= tr {
						tr = track[list[i]] + 1
					}
				}
			}
			if weighed {
				clear(&taken)
				for i in clashes[at] {
					taken[track[list[i]]] = {}
				}
				for {
					if !(tr in taken) {
						break
					}
					tr += 1
				}
			} else {
				for tr < len(on_track) {
					some := false
					for other in on_track[tr] {
						if clash(t, k, other) {
							some = true
							break
						}
					}
					if !some {
						break
					}
					tr += 1
				}
				for len(on_track) <= tr {
					append(&on_track, make([dynamic]int))
				}
				append(&on_track[tr], k)
			}
			track[k] = tr
			if tr >= rows {
				rows = tr + 1
			}
		}
		first := make([]int, count)
		slice.fill(first, rows)
		last := make([]int, count)
		slice.fill(last, -1)
		for i in 0 ..< count {
			root := find(group, i)
			first[root] = min(first[root], track[list[i]])
			last[root] = max(last[root], track[list[i]])
		}
		for i in 0 ..< count {
			root := find(group, i)
			levels[list[i]] = last[root] - first[root] + 1
			if t.curved {
				track[list[i]] -= first[root]
			}
		}
		return rows
	}

	sample :: proc(t: ^Tracks, k: int, h: f64, out: []f64) {
		from := t.p.from[:]
		to := t.p.to[:]
		c := ease(to[k] - from[k], h)
		for i in 0 ..= SAMPLES {
			tt := f64(i) / SAMPLES
			u := 1 - tt
			out[2 * i] = from[k] + (to[k] - from[k]) * tt * tt * (3 - 2 * tt)
			out[2 * i + 1] = h * (3 * c * tt * u * u + 3 * (1 - c) * tt * tt * u + tt * tt * tt)
		}
	}
	reaches :: proc(points: []f64, line: []f64, limit: f64) -> bool {
		// Allow rounding error in the cheap distance check before calling Math.hypot.
		bound := limit * limit * (1 + 1e-9)
		for i in 0 ..= SAMPLES {
			px := points[2 * i]
			py := points[2 * i + 1]
			for j in 0 ..< SAMPLES {
				dx := line[2 * j + 2] - line[2 * j]
				dy := line[2 * j + 3] - line[2 * j + 1]
				t := js_max(0, js_min(1, ((px - line[2 * j]) * dx + (py - line[2 * j + 1]) * dy) / js_or(dx * dx + dy * dy, 1)))
				ex := px - line[2 * j] - t * dx
				ey := py - line[2 * j + 1] - t * dy
				if ex * ex + ey * ey < bound && js_hypot(ex, ey) < limit {
					return true
				}
			}
		}
		return false
	}
	near :: proc(t: ^Tracks, a, b: int, height: f64, limit: f64) -> bool {
		h := js_max(height / 2, height - 2 * LEVEL_LEAD)
		sample(t, a, h, t.line_a[:])
		sample(t, b, h, t.line_b[:])
		return reaches(t.line_a[:], t.line_b[:], limit) || reaches(t.line_b[:], t.line_a[:], limit)
	}

	track := pieces.track[:]
	levels := pieces.levels[:]
	wide := pieces.wide[:]
	for r, q in by_rank_keys {
		all := by_rank_lists[q][:]
		if !curved {
			track_count[r] = lay(t, all)
			continue
		}
		if len(all) > MAX_WEIGHED {
			continue
		}
		// The pieces that turn onto levels: first those that run far across and have another such
		// piece to be told apart from, then any two that would pass too near each other as plain
		// curves.
		far := make([dynamic]int)
		for k in all {
			if wide[k] == 1 {
				append(&far, k)
			}
		}
		lay(t, far[:])
		level := make(map[int]struct{})
		for k in far {
			if levels[k] > 1 {
				level[k] = {}
			}
		}
		pairs := near_pairs(t, all)
		for p := 0; p < len(pairs); p += 2 {
			a := all[pairs[p]]
			b := all[pairs[p + 1]]
			if (a in level && b in level) || !clash(t, a, b) || (from[a] < to[a]) != (from[b] < to[b]) {
				continue
			}
			if near(t, a, b, room[r], wide[a] == 1 || wide[b] == 1 ? LEVEL_CLEAR : LEVEL_TOUCH) {
				level[a] = {}
				level[b] = {}
			}
		}
		for k in far {
			track[k] = -1
			levels[k] = 0
		}
		if len(level) == 0 {
			continue
		}
		crossing := 0
		alongside := 0
		beside := make(map[int]struct{})
		for p := 0; p < len(pairs); p += 2 {
			a := all[pairs[p]]
			b := all[pairs[p + 1]]
			if a in level && b in level {
				if !overlap(t, a, b) {
					continue
				}
				if (from[a] < to[a]) != (from[b] < to[b]) {
					crossing += 1
				} else if !mates(t, a, b) {
					alongside += 1
				}
			} else if (a in level || b in level) && meet(t, a, b) {
				beside[a] = {}
				beside[b] = {}
			}
		}
		if crossing > alongside {
			for k in all {
				if (t.HI[k] - t.LO[k]) * CROSSED_SLOPE > tall[r] {
					tall[r] = (t.HI[k] - t.LO[k]) * CROSSED_SLOPE
				}
			}
			continue
		}
		// With them go the short pieces that could cross one of them, so that each has its place
		// among the levels and crosses none.
		members := make([dynamic]int)
		for k in all {
			if k in level || (wide[k] != 1 && k in beside) {
				append(&members, k)
			}
		}
		lay(t, members[:])
		most := 0
		for k in members {
			if levels[k] > most {
				most = levels[k]
			}
		}
		track_count[r] = most
	}
}

// Moves the bends in ranks that hold only bends onto the straight line between the nearest points
// of their edges that are held in place, and marks the ones that can be left out of the route.
// `firstDummy` and `span` give each edge's run of bends, one in every rank. `sep` is the room
// kept between the bends of twin edges, or 0 to leave those out as well.
@(private)
straighten :: proc(g: ^Graph, xs: []f64, empty: []bool, first_dummy: []int, span: []int, sep: f64, on_line: []bool) {
	EF := g.EF
	ET := g.ET
	EFD := g.EFD
	ETD := g.ETD
	succ_start := g.succ_start
	succ_e := g.succ_e
	pred_start := g.pred_start
	pred_e := g.pred_e
	layer_start := g.layer_start
	order := g.order

	want := make([]f64, len(xs))
	// The points that each bend's edge runs between, across the ranks that hold only bends.
	Ends :: struct {
		from: []f64,
		to:   []f64,
	}
	ends := Ends{make([]f64, len(xs)), make([]f64, len(xs))}
	from := ends.from
	to := ends.to
	for ei in 0 ..< len(first_dummy) {
		d0 := first_dummy[ei]
		if d0 < 0 {
			continue
		}
		end := d0 + span[ei] - 1
		// A bend's rank is its place in the run, counted from the rank after the edge's first node.
		base := g.RANK[d0]
		for d := d0; d < end; d += 1 {
			if !empty[base + d - d0] {
				continue
			}
			last := d
			for last + 1 < end && empty[base + last + 1 - d0] {
				last += 1
			}
			above := pred_e[pred_start[d]]
			below := succ_e[succ_start[last]]
			x0 := xs[EF[above]] + EFD[above]
			x1 := xs[ET[below]] + ETD[below]
			steps := last - d + 2
			for k := d; k <= last; k += 1 {
				want[k] = x0 + ((x1 - x0) * f64(k - d + 1)) / f64(steps)
				from[k] = x0
				to[k] = x1
			}
			d = last
		}
	}

	// Nothing in such a rank is in a bend's way, so each one goes onto its line and out of the
	// route. Only twins stay: bends of edges that run between the same two points, which would
	// otherwise be drawn as one. They take places a little apart, around the line.
	twins := make([dynamic]int)
	for r := 1; r < g.max_rank; r += 1 {
		if !empty[r] {
			continue
		}
		s := layer_start[r]
		end := layer_start[r + 1]
		row := make([]int, end - s)
		copy(row, order[s:end])
		js_sort(row, proc(a, b: int, user: rawptr) -> f64 {
			d := (^Ends)(user)
			return js_or(js_or(d.from[a] - d.from[b], d.to[a] - d.to[b]), f64(a - b))
		}, &ends)
		for i := 0; i < len(row); {
			clear(&twins)
			j := i
			for ; j < len(row) && abs(from[row[j]] - from[row[i]]) < TWIN && abs(to[row[j]] - to[row[i]]) < TWIN; j += 1 {
				append(&twins, row[j])
			}
			// The twins keep the order the rank gave them, so that two edges do not swap sides on the way.
			pos := g.pos
			js_sort(twins[:], proc(a, b: int, user: rawptr) -> f64 {
				pos := (^[]int)(user)^
				return f64(pos[a] - pos[b])
			}, &pos)
			for k in 0 ..< len(twins) {
				d := twins[k]
				xs[d] = want[d] + (f64(k) - f64(len(twins) - 1) / 2) * sep
				if len(twins) == 1 || sep == 0 {
					on_line[d] = true
				}
			}
			i = j
		}
	}
}

// In a rank that holds labels and bends but no nodes, a bend is there to take its edge straight
// through between the labels. Where the edge would pass clear of every label anyway, the bend
// is left out, and the edge turns in the whole height between the ranks on either side.
@(private)
past_labels :: proc(g: ^Graph, xs: []f64, first_dummy: []int, span: []int, clear: f64, on_line: []bool) {
	W := g.W
	KIND := g.KIND
	RANK := g.RANK
	EF := g.EF
	ET := g.ET
	EFD := g.EFD
	ETD := g.ETD
	layer_start := g.layer_start
	order := g.order
	labelled := make([]bool, g.max_rank + 1)
	any := false
	for r := 1; r < g.max_rank; r += 1 {
		labels := false
		others := false
		for i in layer_start[r] ..< layer_start[r + 1] {
			kind := KIND[order[i]]
			if kind == .Label {
				labels = true
			} else if kind != .Dummy {
				others = true
			}
		}
		if labels && !others {
			labelled[r] = true
			any = true
		}
	}
	if !any {
		return
	}
	for ei in 0 ..< len(first_dummy) {
		d0 := first_dummy[ei]
		if d0 < 0 {
			continue
		}
		for d, end := d0, d0 + span[ei] - 1; d < end; d += 1 {
			if KIND[d] != .Dummy || !labelled[RANK[d]] {
				continue
			}
			// The points on either side that the edge is held at, past any bends already left out.
			first := d
			last := d
			for first > d0 && on_line[first - 1] {
				first -= 1
			}
			for last + 1 < end && on_line[last + 1] {
				last += 1
			}
			above := g.pred_e[g.pred_start[first]]
			below := g.succ_e[g.succ_start[last]]
			from := xs[EF[above]] + EFD[above]
			to := xs[ET[below]] + ETD[below]
			lo := js_min(from, to) - clear
			hi := js_max(from, to) + clear
			free := true
			r := RANK[d]
			for i := layer_start[r]; free && i < layer_start[r + 1]; i += 1 {
				label := order[i]
				if KIND[label] == .Label && xs[label] + W[label] / 2 > lo && xs[label] - W[label] / 2 < hi {
					free = false
				}
			}
			if !free {
				continue
			}
			on_line[d] = true
			// The bends left out between the two points lie on the line between them.
			steps := last - first + 2
			for k := first; k <= last; k += 1 {
				xs[k] = from + ((to - from) * f64(k - first + 1)) / f64(steps)
			}
		}
	}
}

// Returns [final crossings, crossings before grouping or reordering].
@(private)
reduce_crossings :: proc(g: ^Graph, nodes: []LNode) -> (int, int) {
	n := g.n
	real := g.real
	max_rank := g.max_rank
	layer_start := g.layer_start
	order := g.order
	pos := g.pos
	fixed := g.fixed
	widest := 0
	for r in 0 ..= max_rank {
		widest = max(widest, layer_start[r + 1] - layer_start[r])
	}
	if widest < 2 {
		return 0, 0
	}
	Reduce :: struct {
		g:           ^Graph,
		nodes:       []LNode,
		// With offsets, edges that reach one node at different offsets take separate places along it.
		has_place:   bool,
		place:       []int,
		// Local offset indices and counts do not depend on node order.
		place_in:    []int,
		places:      []int,
		leaving:     []int,
		mixed:       []bool,
		tree:        []int,
		targets:     []int,
		bary:        []f64,
		moving:      []int,
		spare:       []int,
		depth:       []int,
		group_sum:   []f64,
		group_count: []int,
		group_first: []int,
		// What `arrange` sorts by while it sorts.
		arrange_key: []f64,
		arrange_s:   int,
	}
	c := new(Reduce)
	c.g = g
	c.nodes = nodes
	c.has_place = g.offsets
	c.place = make([]int, c.has_place ? len(g.EF) : 0)
	c.place_in = make([]int, c.has_place ? len(g.EF) : 0)
	c.places = make([]int, c.has_place ? n : 0)
	if c.has_place {
		c.leaving = make([]int, len(g.succ_e))
		copy(c.leaving, g.succ_e)
	} else {
		c.leaving = g.succ_e
	}
	c.mixed = make([]bool, c.has_place ? n : 0)
	if c.has_place {
		arriving := make([]int, len(g.pred_e))
		copy(arriving, g.pred_e)
		by_offset :: proc(list: []int, from, to: int, dx: []f64) -> bool {
			for k := from + 1; k < to; k += 1 {
				if dx[list[k]] == dx[list[from]] {
					continue
				}
				dx := dx
				js_sort(list[from:to], proc(a, b: int, user: rawptr) -> f64 {
					dx := (^[]f64)(user)^
					return dx[a] - dx[b]
				}, &dx)
				return true
			}
			return false
		}
		for v in 0 ..< n {
			c.places[v] = 1
			if by_offset(arriving, g.pred_start[v], g.pred_start[v + 1], g.ETD) {
				for k := g.pred_start[v] + 1; k < g.pred_start[v + 1]; k += 1 {
					if g.ETD[arriving[k]] != g.ETD[arriving[k - 1]] {
						c.places[v] += 1
					}
					c.place_in[arriving[k]] = c.places[v] - 1
				}
			}
			if by_offset(c.leaving, g.succ_start[v], g.succ_start[v + 1], g.EFD) {
				c.mixed[v] = true
			}
		}
	}
	size := 1
	for size < (c.has_place ? widest + len(g.EF) : widest) {
		size <<= 1
	}
	c.tree = make([]int, 2 * size)
	c.targets = make([]int, len(g.EF))

	count :: proc(c: ^Reduce) -> int {
		g := c.g
		layer_start := g.layer_start
		order := g.order
		total := 0
		for r in 0 ..< g.max_rank {
			south_len := layer_start[r + 2] - layer_start[r + 1]
			if c.has_place {
				next := 0
				for i in layer_start[r + 1] ..< layer_start[r + 2] {
					v := order[i]
					for k in g.pred_start[v] ..< g.pred_start[v + 1] {
						c.place[g.pred_e[k]] = next + c.place_in[g.pred_e[k]]
					}
					next += c.places[v]
				}
				south_len = next
			}
			if south_len < 2 {
				continue
			}
			t := 0
			targets := c.targets
			for i in layer_start[r] ..< layer_start[r + 1] {
				v := order[i]
				from := g.succ_start[v]
				to := g.succ_start[v + 1]
				t0 := t
				for k in from ..< to {
					targets[t] = c.has_place ? c.place[c.leaving[k]] : g.pos[g.ET[g.succ_e[k]]]
					t += 1
				}
				d := t - t0
				if d < 2 {
					continue
				}
				if c.has_place && c.mixed[v] {
					// Sort equal-offset edges by destination to avoid counting shared endpoints as crossings.
					for a := t0 + 1; a < t; a += 1 {
						item := targets[a]
						dx := g.EFD[c.leaving[from + a - t0]]
						b := a - 1
						for b >= t0 && g.EFD[c.leaving[from + b - t0]] == dx && targets[b] > item {
							targets[b + 1] = targets[b]
							b -= 1
						}
						targets[b + 1] = item
					}
				} else if d <= 12 {
					for a := t0 + 1; a < t; a += 1 {
						item := targets[a]
						b := a - 1
						for b >= t0 && targets[b] > item {
							targets[b + 1] = targets[b]
							b -= 1
						}
						targets[b + 1] = item
					}
				} else {
					slice.sort(targets[t0:t])
				}
			}
			if t < 2 {
				continue
			}
			leaves := 1
			for leaves < south_len {
				leaves <<= 1
			}
			slice.fill(c.tree[0:2 * leaves], 0)
			for k in 0 ..< t {
				i := targets[k] + leaves
				c.tree[i] += 1
				for i > 1 {
					if (i & 1) == 0 {
						total += c.tree[i + 1]
					}
					i >>= 1
					c.tree[i] += 1
				}
			}
		}
		return total
	}

	declared := count(c)
	c.bary = make([]f64, n)
	c.moving = make([]int, widest)
	c.spare = make([]int, widest)

	// Keep groups contiguous, ordering each by its mean key.
	groups := g.has_groups ? len(g.group_parent) : 0
	c.depth = make([]int, groups)
	for gr in 0 ..< groups {
		for p := gr; p >= 0; p = g.group_parent[p] {
			c.depth[gr] += 1
		}
	}
	c.group_sum = make([]f64, groups)
	c.group_count = make([]int, groups)
	c.group_first = make([]int, groups)
	arrange :: proc(c: ^Reduce, r: int, key: []f64) {
		g := c.g
		GRP := g.GRP
		group_parent := g.group_parent
		order := g.order
		s := g.layer_start[r]
		e := g.layer_start[r + 1]
		for i in s ..< e {
			for gr := GRP[order[i]]; gr >= 0; gr = group_parent[gr] {
				c.group_sum[gr] = 0
				c.group_count[gr] = 0
			}
		}
		for i in s ..< e {
			v := order[i]
			for gr := GRP[v]; gr >= 0; gr = group_parent[gr] {
				if c.group_count[gr] == 0 {
					c.group_first[gr] = i
				}
				c.group_sum[gr] += key[v]
				c.group_count[gr] += 1
			}
		}
		// Compare siblings in their nearest common group; group items use n + group ID.
		value :: proc(c: ^Reduce, item: int) -> f64 {
			n := c.g.n
			return item >= n ? c.group_sum[item - n] / f64(c.group_count[item - n]) : c.arrange_key[item]
		}
		first :: proc(c: ^Reduce, item: int) -> int {
			n := c.g.n
			return item >= n ? c.group_first[item - n] : c.arrange_s + c.g.pos[item]
		}
		compare :: proc(a, b: int, user: rawptr) -> f64 {
			c := (^Reduce)(user)
			n := c.g.n
			GRP := c.g.GRP
			group_parent := c.g.group_parent
			ia := a
			ib := b
			ca := GRP[a]
			cb := GRP[b]
			da := ca < 0 ? 0 : c.depth[ca]
			db := cb < 0 ? 0 : c.depth[cb]
			for ; da > db; da -= 1 {
				ia = n + ca
				ca = group_parent[ca]
			}
			for ; db > da; db -= 1 {
				ib = n + cb
				cb = group_parent[cb]
			}
			for ca != cb {
				ia = n + ca
				ca = group_parent[ca]
				ib = n + cb
				cb = group_parent[cb]
			}
			return js_or(value(c, ia) - value(c, ib), f64(first(c, ia) - first(c, ib)))
		}
		c.arrange_key = key
		c.arrange_s = s
		row := make([]int, e - s)
		copy(row, order[s:e])
		js_sort(row, compare, c)
		copy(order[s:e], row)
		for i in s ..< e {
			g.pos[order[i]] = i - s
		}
	}
	if g.has_groups {
		at := make([]f64, n)
		for r in 0 ..= max_rank {
			for i in layer_start[r] ..< layer_start[r + 1] {
				at[order[i]] = f64(i - layer_start[r])
			}
			arrange(c, r, at)
		}
	}
	best := g.has_groups ? count(c) : declared
	if best == 0 {
		return 0, declared
	}
	best_order := make([]int, n)
	copy(best_order, order)
	// Require improvements over both the grouped and ungrouped starting orders.
	start := min(best, declared)

	sweep :: proc(c: ^Reduce, down: bool, bias_right: bool) {
		g := c.g
		real := g.real
		max_rank := g.max_rank
		layer_start := g.layer_start
		order := g.order
		pos := g.pos
		bary := c.bary
		moving := c.moving
		start := down ? g.pred_start : g.succ_start
		list := down ? g.pred_e : g.succ_e
		other := down ? g.EF : g.ET
		other_dx := down ? g.EFD : g.ETD
		for step := 1; step <= max_rank; step += 1 {
			r := down ? step : max_rank - step
			if g.fixed[r] {
				continue
			}
			s := layer_start[r]
			e := layer_start[r + 1]
			movable := 0
			for i in s ..< e {
				v := order[i]
				pin := v < real ? c.nodes[v].pin : 0
				if pin != 0 {
					bary[v] = pin * 1e9
					moving[movable] = v
					movable += 1
					continue
				}
				from := start[v]
				to := start[v + 1]
				if from == to {
					if g.has_groups {
						// Preserve relative position when there are no neighbours in the adjacent rank.
						across := down ? layer_start[r] - layer_start[r - 1] : layer_start[r + 2] - layer_start[r + 1]
						bary[v] = f64((i - s) * across) / f64(e - s)
						continue
					}
					bary[v] = -1
					continue
				}
				sum: f64 = 0
				for k in from ..< to {
					u := other[list[k]]
					sum += f64(pos[u])
					if g.offsets && g.W[u] > 0 {
						sum += other_dx[list[k]] / g.W[u]
					}
				}
				bary[v] = sum / f64(to - from)
				moving[movable] = v
				movable += 1
			}
			if g.has_groups {
				arrange(c, r, bary)
				continue
			}
			if movable < 2 {
				continue
			}
			sort_by_bary(moving, movable, bary, pos, bias_right, c.spare)
			k := 0
			for i in s ..< e {
				if bary[order[i]] != -1 {
					order[i] = moving[k]
					k += 1
				}
			}
			for i in s ..< e {
				pos[order[i]] = i - s
			}
		}
	}

	// How many pairs of nodes in one rank are not in the order they were given.
	out_of_order :: proc(g: ^Graph) -> int {
		total := 0
		for r in 0 ..= g.max_rank {
			for i in g.layer_start[r] ..< g.layer_start[r + 1] {
				if g.order[i] >= g.real {
					continue
				}
				for j in i + 1 ..< g.layer_start[r + 1] {
					if g.order[j] < g.order[i] {
						total += 1
					}
				}
			}
		}
		return total
	}
	settle_positions :: proc(g: ^Graph) {
		for r in 0 ..= g.max_rank {
			for i in g.layer_start[r] ..< g.layer_start[r + 1] {
				g.pos[g.order[i]] = i - g.layer_start[r]
			}
		}
	}

	// Adjacent swaps can remove crossings missed by barycenter sweeps.
	pin_of :: proc(nodes: []LNode, real: int, v: int) -> f64 {
		return v < real ? nodes[v].pin : 0
	}
	at :: proc(g: ^Graph, e: int, up: bool) -> f64 {
		u := up ? g.EF[e] : g.ET[e]
		return g.offsets && g.W[u] > 0 ? f64(g.pos[u]) + (up ? g.EFD[e] : g.ETD[e]) / g.W[u] : f64(g.pos[u])
	}
	// Crossings between a and b, assuming a is left of b.
	between :: proc(g: ^Graph, a, b: int) -> int {
		c := 0
		for k in g.pred_start[a] ..< g.pred_start[a + 1] {
			x := at(g, g.pred_e[k], true)
			for j in g.pred_start[b] ..< g.pred_start[b + 1] {
				if x > at(g, g.pred_e[j], true) {
					c += 1
				}
			}
		}
		for k in g.succ_start[a] ..< g.succ_start[a + 1] {
			x := at(g, g.succ_e[k], false)
			for j in g.succ_start[b] ..< g.succ_start[b + 1] {
				if x > at(g, g.succ_e[j], false) {
					c += 1
				}
			}
		}
		return c
	}
	transpose :: proc(g: ^Graph, nodes: []LNode) {
		order := g.order
		pos := g.pos
		for pass := 0; pass < 8; pass += 1 {
			improved := false
			for r in 0 ..= g.max_rank {
				if g.fixed[r] {
					continue
				}
				s := g.layer_start[r]
				for i := s; i + 1 < g.layer_start[r + 1]; i += 1 {
					a := order[i]
					b := order[i + 1]
					if pin_of(nodes, g.real, a) != pin_of(nodes, g.real, b) || (g.has_groups && g.GRP[a] != g.GRP[b]) {
						continue
					}
					if between(g, b, a) >= between(g, a, b) {
						continue
					}
					order[i] = b
					order[i + 1] = a
					pos[b] = i - s
					pos[a] = i + 1 - s
					improved = true
				}
			}
			if !improved {
				break
			}
		}
	}

	// The sweeps are run twice from the same start, going down first and going up first. They
	// often end with as few crossings either way but a different order, and then the one that
	// keeps more of the nodes in the order they were given is the less surprising.
	// Only for graphs small enough to be read node by node: a second run costs as much as the first.
	initial := make([]int, n)
	copy(initial, order)
	small := n <= 600
	chosen := best_order
	chosen_out := max(int)
	for attempt := 0; attempt < (small ? 2 : 1); attempt += 1 {
		if attempt > 0 {
			copy(order, initial)
			settle_positions(g)
		}
		found := start
		found_order := make([]int, n)
		copy(found_order, initial)
		for i, stale := 0, 0; stale < 4 && i < MAX_SWEEPS; i, stale = i + 1, stale + 1 {
			sweep(c, (i + attempt) % 2 == 0, i % 4 >= 2)
			cr := count(c)
			if cr < found {
				found = cr
				copy(found_order, order)
				stale = 0
				if cr == 0 {
					break
				}
			}
		}
		copy(order, found_order)
		if small && found > 0 {
			settle_positions(g)
			transpose(g, nodes)
			cr := count(c)
			if cr < found {
				found = cr
				copy(found_order, order)
			}
		}
		out := small ? out_of_order(g) : 0
		if attempt == 0 || found < best || (found == best && out < chosen_out) {
			best = found
			chosen = found_order
			chosen_out = out
		}
	}
	copy(order, chosen)
	settle_positions(g)
	copy(best_order, chosen)
	// The retained grouped order may exceed the ungrouped threshold; recount it.
	if g.has_groups {
		best = count(c)
	}

	// A drawing and its mirror image cross as often too. Of those two, likewise.
	if !small {
		return best, declared
	}
	for i in 0 ..< real {
		if nodes[i].pin != 0 {
			return best, declared
		}
	}
	if chosen_out == 0 || fixed[0] || fixed[max_rank] {
		return best, declared
	}
	for r in 0 ..= max_rank {
		slice.reverse(order[layer_start[r]:layer_start[r + 1]])
	}
	settle_positions(g)
	if count(c) > best || out_of_order(g) >= chosen_out {
		copy(order, best_order)
	}
	_ = pos
	return best, declared
}

// Half the room a node, bend or port takes across the flow, with its share of the gap beside it.
// A port on a group's border is a point that an edge passes through, and needs no more than a bend.
@(private)
half_room :: proc(g: ^Graph, opt: ^Layered_Options, v: int) -> f64 {
	return g.W[v] / 2 + (g.KIND[v] == .Node ? opt.node_sep : opt.edge_sep) / 2
}

// Brandes-Köpf horizontal coordinate assignment: four aligned layouts, balanced.
@(private)
position :: proc(g: ^Graph, opt: ^Layered_Options) -> []f64 {
	n := g.n
	max_rank := g.max_rank
	W := g.W
	KIND := g.KIND
	EF := g.EF
	ET := g.ET
	EFD := g.EFD
	ETD := g.ETD
	succ_start := g.succ_start
	succ_e := g.succ_e
	pred_start := g.pred_start
	pred_e := g.pred_e
	layer_start := g.layer_start
	order := g.order
	pos := g.pos
	segments := len(EF)
	gap := make([]f64, n)
	for i in 0 ..< n {
		gap[i] = half_room(g, opt, i)
	}

	// Neighbours in left-to-right order, so the medians can be read off directly.
	key := make([]int, segments)
	for e in 0 ..< segments {
		key[e] = pos[ET[e]]
	}
	for v in 0 ..< n {
		if succ_start[v + 1] - succ_start[v] > 1 {
			sort_range(succ_e, succ_start[v], succ_start[v + 1], key)
		}
	}
	for e in 0 ..< segments {
		key[e] = pos[EF[e]]
	}
	for v in 0 ..< n {
		if pred_start[v + 1] - pred_start[v] > 1 {
			sort_range(pred_e, pred_start[v], pred_start[v + 1], key)
		}
	}

	// An edge between two real nodes may not cross a dummy-to-dummy segment; mark those that would.
	conflict := make([]bool, segments)
	for r := 1; r <= max_rank; r += 1 {
		prev_len := layer_start[r] - layer_start[r - 1]
		s := layer_start[r]
		end := layer_start[r + 1]
		k0 := 0
		scan := s
		for i in s ..< end {
			v := order[i]
			inner := -1
			if is_dummy(KIND[v]) {
				u := EF[pred_e[pred_start[v]]]
				if is_dummy(KIND[u]) {
					inner = u
				}
			}
			k1 := inner >= 0 ? pos[inner] : prev_len
			if inner >= 0 || i == end - 1 {
				for j := scan; j <= i; j += 1 {
					w := order[j]
					w_dummy := is_dummy(KIND[w])
					for k in pred_start[w] ..< pred_start[w + 1] {
						e := pred_e[k]
						up := pos[EF[e]]
						if (up < k0 || k1 < up) && !(w_dummy && is_dummy(KIND[EF[e]])) {
							conflict[e] = true
						}
					}
				}
				scan = i + 1
				k0 = k1
			}
		}
	}

	results: [4][]f64
	root := make([]int, n)
	align := make([]int, n)
	// Offset of each node from its block's root, so that aligned edges meet at their attachment points.
	shift := make([]f64, n)
	e_from := make([]int, n)
	e_to := make([]int, n)
	e_w := make([]f64, n)
	indeg := make([]int, n)
	out_start := make([]int, n + 1)
	out_e := make([]int, n)
	fill := make([]int, n)
	topo := make([]int, n)
	x := make([]f64, n)

	for variant in 0 ..< 4 {
		up := variant < 2
		right := (variant & 1) == 1
		start := up ? pred_start : succ_start
		list := up ? pred_e : succ_e
		other := up ? EF : ET
		own_dx := up ? ETD : EFD
		other_dx := up ? EFD : ETD
		for i in 0 ..< n {
			root[i] = i
			align[i] = i
			shift[i] = 0
			indeg[i] = 0
			out_start[i + 1] = 0
			x[i] = 0
		}

		for step := 0; step <= max_rank; step += 1 {
			r := up ? step : max_rank - step
			s := layer_start[r]
			end := layer_start[r + 1]
			adjacent := up ? r - 1 : r + 1
			adjacent_last := adjacent >= 0 && adjacent <= max_rank ? layer_start[adjacent + 1] - layer_start[adjacent] - 1 : 0
			prev_idx := -1
			for i := right ? end - 1 : s; right ? i >= s : i < end; i += right ? -1 : 1 {
				v := order[i]
				from := start[v]
				d := start[v + 1] - from
				if d == 0 {
					continue
				}
				lo := from + ((d - 1) >> 1)
				hi := from + (d >> 1)
				for pass in 0 ..< 2 {
					if pass == 1 && lo == hi {
						break
					}
					e := list[(pass == 0) != right ? lo : hi]
					w := other[e]
					idx := right ? adjacent_last - pos[w] : pos[w]
					if align[v] == v && prev_idx < idx && !conflict[e] {
						align[w] = v
						root[v] = root[w]
						align[v] = root[v]
						shift[v] = shift[w] + other_dx[e] - own_dx[e]
						prev_idx = idx
					}
				}
			}
		}

		block_edges := 0
		for r in 0 ..= max_rank {
			s := layer_start[r]
			end := layer_start[r + 1]
			for i := s + 1; i < end; i += 1 {
				a := right ? order[i] : order[i - 1]
				b := right ? order[i - 1] : order[i]
				sep := gap[a] + gap[b]
				e_from[block_edges] = root[a]
				e_to[block_edges] = root[b]
				e_w[block_edges] = right ? sep - shift[a] + shift[b] : sep + shift[a] - shift[b]
				indeg[root[b]] += 1
				out_start[root[a] + 1] += 1
				block_edges += 1
			}
		}
		for i in 0 ..< n {
			out_start[i + 1] += out_start[i]
		}
		for i in 0 ..< n {
			fill[i] = out_start[i]
		}
		for e in 0 ..< block_edges {
			out_e[fill[e_from[e]]] = e
			fill[e_from[e]] += 1
		}

		count := 0
		for i in 0 ..< n {
			if root[i] == i && indeg[i] == 0 {
				topo[count] = i
				count += 1
			}
		}
		for q := 0; q < count; q += 1 {
			v := topo[q]
			for k in out_start[v] ..< out_start[v + 1] {
				e := out_e[k]
				w := e_to[e]
				if x[v] + e_w[e] > x[w] {
					x[w] = x[v] + e_w[e]
				}
				indeg[w] -= 1
				if indeg[w] == 0 {
					topo[count] = w
					count += 1
				}
			}
		}
		for q := count - 1; q >= 0; q -= 1 {
			v := topo[q]
			min_ := INF
			for k in out_start[v] ..< out_start[v + 1] {
				e := out_e[k]
				cand := x[e_to[e]] - e_w[e]
				if cand < min_ {
					min_ = cand
				}
			}
			if min_ != INF && min_ > x[v] {
				x[v] = min_
			}
		}
		xs := make([]f64, n)
		for i in 0 ..< n {
			xs[i] = (right ? -x[root[i]] : x[root[i]]) + shift[i]
		}
		results[variant] = xs
	}

	narrowest := 0
	best_width := INF
	mins: [4]f64
	maxs: [4]f64
	for k in 0 ..< 4 {
		lo := INF
		hi := -INF
		xs := results[k]
		for i in 0 ..< n {
			half := W[i] / 2
			if xs[i] - half < lo {
				lo = xs[i] - half
			}
			if xs[i] + half > hi {
				hi = xs[i] + half
			}
		}
		mins[k] = lo
		maxs[k] = hi
		if hi - lo < best_width {
			best_width = hi - lo
			narrowest = k
		}
	}
	for k in 0 ..< 4 {
		delta := (k & 1) == 0 ? mins[narrowest] - mins[k] : maxs[narrowest] - maxs[k]
		if delta != 0 {
			xs := results[k]
			for i in 0 ..< n {
				xs[i] += delta
			}
		}
	}

	out := make([]f64, n)
	for i in 0 ..< n {
		a := results[0][i]
		b := results[1][i]
		c := results[2][i]
		d := results[3][i]
		t: f64
		if a > b {t = a; a = b; b = t}
		if c > d {t = c; c = d; d = t}
		if a > c {t = a; a = c; c = t}
		if b > d {t = b; b = d; d = t}
		if b > c {t = b; b = c; c = t}
		out[i] = (b + c) / 2
	}
	return out
}
