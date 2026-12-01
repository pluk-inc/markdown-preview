// Port of tests/layout/compound.test.ts.
package diagram_layout

import "core:math"
import "core:mem/virtual"
import "core:slice"
import "core:testing"

@(private = "file")
OPTIONS :: Layered_Options {
	node_sep = 40,
	edge_sep = 16,
	rank_sep = 48,
	port_sep = 20,
}
@(private = "file")
DIRS :: [4]Dir{.TB, .BT, .LR, .RL}

// The upstream's `random` of tests/support/corpus.ts.
@(private = "file")
Random :: struct {
	state: u32,
}
@(private = "file")
rnd :: proc(r: ^Random) -> f64 {
	r.state = r.state * 1664525 + 1013904223
	return f64(r.state) / 4294967296
}
@(private = "file")
rnd_int :: proc(r: ^Random, n: int) -> int {
	return int(math.floor(rnd(r) * f64(n)))
}

@(private = "file")
edge :: proc(src, dst: int, label_w: f64 = 0, label_h: f64 = 0) -> CEdge {
	return CEdge{src = src, dst = dst, minlen = 1, label_w = label_w, label_h = label_h}
}

@(private = "file")
close_to :: proc(a, b: f64) -> bool {
	// `toBeCloseTo(b, 5)`.
	return abs(a - b) < 5e-6
}

// Every other graph lets edges spread along the sides of its nodes.
@(private = "file")
random_graph :: proc(seed: int) -> ([dynamic]CNode, [dynamic]CEdge, Dir) {
	dirs := DIRS
	r := Random{u32(seed)}
	nodes := make([dynamic]CNode)
	groups := make([dynamic]int)
	group_count := rnd_int(&r, 5)
	for g in 0 ..< group_count {
		parent := -1
		if len(groups) > 0 && rnd(&r) < 0.4 {
			parent = groups[rnd_int(&r, len(groups))]
		}
		node := cnode(0, 0, parent)
		node.is_group = true
		node.pad_x = 20
		node.pad_top = 40
		node.pad_bottom = 20
		node.min_w = 60
		if rnd(&r) < 0.3 {
			node.dir = dirs[rnd_int(&r, 4)]
		}
		node.seq = f64(1000 + g)
		if seed % 2 == 0 {
			node.span = INF
		}
		append(&groups, len(nodes))
		append(&nodes, node)
	}
	leaves := 3 + rnd_int(&r, 30)
	for i in 0 ..< leaves {
		parent := -1
		if len(groups) > 0 && rnd(&r) < 0.5 {
			parent = groups[rnd_int(&r, len(groups))]
		}
		w := f64(30 + rnd_int(&r, 120))
		h := f64(30 + rnd_int(&r, 50))
		node := cnode(w, h, parent)
		node.seq = f64(i)
		if seed % 2 == 0 {
			node.span = min(node.w, node.h) - 24
		}
		append(&nodes, node)
	}
	edges := make([dynamic]CEdge)
	count := rnd_int(&r, leaves * 2)
	for _ in 0 ..< count {
		labelled := rnd(&r) < 0.3
		src := rnd_int(&r, len(nodes))
		dst := rnd_int(&r, len(nodes))
		lw: f64 = labelled ? f64(20 + rnd_int(&r, 60)) : 0
		lh: f64 = labelled ? 24 : 0
		append(&edges, edge(src, dst, lw, lh))
	}
	return nodes, edges, dirs[rnd_int(&r, 4)]
}

@(private = "file")
is_ancestor :: proc(nodes: []CNode, a, b: int) -> bool {
	for p := nodes[b].parent; p >= 0; p = nodes[p].parent {
		if p == a {
			return true
		}
	}
	return false
}

@(private = "file")
on_border :: proc(node: CNode, x, y: f64) -> bool {
	dx := abs(x - node.x)
	dy := abs(y - node.y)
	inside := dx <= node.w / 2 + 0.5 && dy <= node.h / 2 + 0.5
	edge_x := abs(dx - node.w / 2) <= 0.5
	edge_y := abs(dy - node.h / 2) <= 0.5
	return inside && (edge_x || edge_y)
}

@(private = "file")
finite :: proc(x: f64) -> bool {
	return !math.is_nan(x) && !math.is_inf(x)
}

@(private = "file")
seq_nodes :: proc(nodes: []CNode) {
	for &node, i in nodes {
		node.seq = f64(i)
	}
}

@(test)
test_keeps_random_graphs_well_formed :: proc(t: ^testing.T) {
	for seed in 1 ..= 300 {
		arena: virtual.Arena
		context.allocator = virtual.arena_allocator(&arena)
		defer virtual.arena_destroy(&arena)
		nodes, edges, dir := random_graph(seed)
		size := compound_layout(nodes[:], edges[:], dir, OPTIONS)

		testing.expectf(t, finite(size.width) && finite(size.height), "seed %d", seed)
		for node, i in nodes {
			testing.expectf(t, finite(node.x) && finite(node.y), "seed %d node %d", seed, i)
			testing.expectf(t, node.x - node.w / 2 >= -0.5, "seed %d node %d left", seed, i)
			testing.expectf(t, node.y - node.h / 2 >= -0.5, "seed %d node %d top", seed, i)
			testing.expectf(t, node.x + node.w / 2 <= size.width + 0.5, "seed %d node %d right", seed, i)
			testing.expectf(t, node.y + node.h / 2 <= size.height + 0.5, "seed %d node %d bottom", seed, i)
			if node.parent >= 0 {
				parent := nodes[node.parent]
				testing.expectf(t, abs(node.x - parent.x) + node.w / 2 <= parent.w / 2 + 0.5, "seed %d node %d in parent", seed, i)
				testing.expectf(t, abs(node.y - parent.y) + node.h / 2 <= parent.h / 2 + 0.5, "seed %d node %d in parent", seed, i)
			}
		}

		for a in 0 ..< len(nodes) {
			for b in a + 1 ..< len(nodes) {
				if nodes[a].parent != nodes[b].parent {
					continue
				}
				overlap_x := (nodes[a].w + nodes[b].w) / 2 - abs(nodes[a].x - nodes[b].x)
				overlap_y := (nodes[a].h + nodes[b].h) / 2 - abs(nodes[a].y - nodes[b].y)
				testing.expectf(t, !(overlap_x > 0.5 && overlap_y > 0.5), "seed %d nodes %d and %d overlap", seed, a, b)
			}
		}

		for e, i in edges {
			if e.src == e.dst {
				continue
			}
			testing.expectf(t, len(e.route) % 3 == 0, "seed %d edge %d", seed, i)
			testing.expectf(t, len(e.route) >= 6, "seed %d edge %d has a route", seed, i)
			for value in e.route {
				testing.expectf(t, finite(value), "seed %d edge %d", seed, i)
			}
			if is_ancestor(nodes[:], e.src, e.dst) || is_ancestor(nodes[:], e.dst, e.src) {
				continue
			}
			last := len(e.route) - 3
			testing.expectf(t, on_border(nodes[e.src], e.route[0], e.route[1]), "seed %d edge %d starts on its source", seed, i)
			testing.expectf(t, on_border(nodes[e.dst], e.route[last], e.route[last + 1]), "seed %d edge %d ends on its target", seed, i)
		}
	}
}

@(test)
test_is_deterministic :: proc(t: ^testing.T) {
	for seed in 1 ..= 40 {
		arena: virtual.Arena
		context.allocator = virtual.arena_allocator(&arena)
		defer virtual.arena_destroy(&arena)
		n1, e1, d1 := random_graph(seed)
		n2, e2, d2 := random_graph(seed)
		compound_layout(n1[:], e1[:], d1, OPTIONS)
		compound_layout(n2[:], e2[:], d2, OPTIONS)
		for i in 0 ..< len(n1) {
			testing.expect(t, n1[i].x == n2[i].x && n1[i].y == n2[i].y && n1[i].w == n2[i].w && n1[i].h == n2[i].h)
		}
		for i in 0 ..< len(e1) {
			testing.expect(t, slice.equal(e1[i].route[:], e2[i].route[:]))
		}
	}
}

@(test)
test_runs_ranks_along_the_requested_direction :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	for dir in DIRS {
		nodes := []CNode{cnode(60, 40), cnode(60, 40), cnode(60, 40)}
		seq_nodes(nodes)
		compound_layout(nodes, []CEdge{edge(0, 1), edge(1, 2)}, dir, OPTIONS)
		vertical := dir == .TB || dir == .BT
		sign: f64 = dir == .TB || dir == .LR ? 1 : -1
		at := proc(n: CNode, vertical: bool) -> f64 {return vertical ? n.y : n.x}
		testing.expect(t, sign * (at(nodes[1], vertical) - at(nodes[0], vertical)) > 40)
		testing.expect(t, sign * (at(nodes[2], vertical) - at(nodes[1], vertical)) > 40)
	}
}

@(test)
test_keeps_a_long_edge_straight :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := []CNode{cnode(60, 40), cnode(60, 40), cnode(60, 40)}
	seq_nodes(nodes)
	edges := []CEdge{edge(0, 1), edge(1, 2), edge(0, 2)}
	compound_layout(nodes, edges, .TB, OPTIONS)
	route := edges[2].route
	xs := make(map[f64]struct{})
	for i := 3; i < len(route) - 3; i += 3 {
		xs[js_round(route[i])] = {}
	}
	testing.expect_value(t, len(xs), 1)
}

@(test)
test_runs_an_edge_that_skips_ranks_in_line_with_one_of_its_ends :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	// A chain of eight, with edges that skip ranks down it and back up.
	nodes := make([]CNode, 8)
	for &node, i in nodes {
		node = cnode(80, 40)
		node.seq = f64(i)
		node.span = 56
	}
	edges := []CEdge{edge(0, 1), edge(1, 2), edge(2, 3), edge(3, 4), edge(4, 5), edge(5, 6), edge(6, 7), edge(0, 3), edge(0, 7), edge(1, 5), edge(2, 6), edge(6, 1), edge(7, 0)}
	compound_layout(nodes, edges, .TB, OPTIONS)
	// How many times the route changes its place across the flow.
	turns :: proc(route: []f64) -> int {
		count := 0
		for i := 3; i < len(route); i += 3 {
			if abs(route[i] - route[i - 3]) > 0.01 {
				count += 1
			}
		}
		return count
	}
	for e in edges[7:] {
		testing.expectf(t, turns(e.route[:]) == 1, "%d to %d", e.src, e.dst)
	}
	// The edge from the second node down and the one back up to it both meet it in line.
	down := edges[9].route
	up := edges[11].route
	testing.expect(t, close_to(down[3], down[0]))
	testing.expect(t, close_to(up[len(up) - 6], up[len(up) - 3]))
}

@(test)
test_keeps_the_edges_on_one_side_at_its_middle_unless_span :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := []CNode{cnode(120, 40), cnode(60, 40), cnode(60, 40), cnode(60, 40)}
	seq_nodes(nodes)
	edges := []CEdge{edge(0, 1), edge(0, 2), edge(0, 3)}
	compound_layout(nodes, edges, .TB, OPTIONS)
	for e in edges {
		testing.expect(t, close_to(e.route[0], nodes[0].x))
	}
}

@(test)
test_spreads_the_edges_in_the_order_of_the_nodes_they_lead_to :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	for dir in DIRS {
		nodes := []CNode{cnode(120, 120), cnode(60, 60), cnode(60, 60), cnode(60, 60)}
		seq_nodes(nodes)
		nodes[0].span = 96
		edges := []CEdge{edge(0, 1), edge(0, 2), edge(0, 3)}
		compound_layout(nodes, edges, dir, OPTIONS)
		across := dir == .TB || dir == .BT ? 0 : 1
		starts: [3]f64
		targets: [3]f64
		for e, i in edges {
			starts[i] = e.route[across] - (across == 0 ? nodes[0].x : nodes[0].y)
			targets[i] = across == 0 ? nodes[e.dst].x : nodes[e.dst].y
		}
		by_start := [3]int{0, 1, 2}
		by_target := [3]int{0, 1, 2}
		js_sort(by_start[:], proc(a, b: int, user: rawptr) -> f64 {return (^[3]f64)(user)[a] - (^[3]f64)(user)[b]}, &starts)
		js_sort(by_target[:], proc(a, b: int, user: rawptr) -> f64 {return (^[3]f64)(user)[a] - (^[3]f64)(user)[b]}, &targets)
		testing.expectf(t, by_start == by_target, "%v", dir)
		// None of the three can run straight, so they stay around the middle, a pitch apart.
		testing.expectf(t, close_to(starts[by_start[0]], -16), "%v", dir)
		testing.expectf(t, close_to(starts[by_start[1]], 0), "%v", dir)
		testing.expectf(t, close_to(starts[by_start[2]], 16), "%v", dir)
		for e in edges {
			testing.expectf(t, on_border(nodes[0], e.route[0], e.route[1]), "%v", dir)
		}
	}
}

@(test)
test_keeps_an_edge_that_arrives_apart_from_one_that_leaves :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := []CNode{cnode(60, 40), cnode(60, 40)}
	for &node, i in nodes {
		node.seq = f64(i)
		node.span = 36
	}
	edges := []CEdge{edge(0, 1), edge(1, 0)}
	compound_layout(nodes, edges, .TB, OPTIONS)
	down := edges[0].route
	up := edges[1].route
	testing.expect(t, close_to(abs(down[len(down) - 3] - up[0]), 16))
	testing.expect(t, close_to(abs(down[0] - up[len(up) - 3]), 16))
}

@(test)
test_shares_a_place_among_edges_that_run_the_same_way :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := make([]CNode, 13)
	for &node, i in nodes {
		node = cnode(60, 40)
		node.seq = f64(i)
		node.span = 36
	}
	edges := make([dynamic]CEdge)
	for i in 0 ..< 12 {
		append(&edges, edge(i, 12))
	}
	// One edge the other way on the same side, which keeps a place of its own.
	append(&edges, edge(12, 0))
	compound_layout(nodes, edges[:], .TB, OPTIONS)
	places := make(map[f64]struct{})
	for e in edges[:12] {
		places[js_round(e.route[len(e.route) - 3] * 100)] = {}
	}
	testing.expect(t, len(places) <= 2)
	back := edges[12].route
	testing.expect(t, close_to(back[1], nodes[12].y - 20))
	for e in edges[:12] {
		testing.expect(t, abs(e.route[len(e.route) - 3] - back[0]) >= 8)
	}
}

@(test)
test_stands_and_hangs_ranks :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	lay :: proc(span: f64) -> []CNode {
		nodes := make([]CNode, 4)
		nodes[0] = cnode(60, 40)
		nodes[1] = cnode(60, 120)
		nodes[2] = cnode(60, 30)
		nodes[3] = cnode(60, 90)
		for &node, i in nodes {
			node.seq = f64(i)
			node.span = span
		}
		compound_layout(nodes, []CEdge{edge(0, 2), edge(1, 2), edge(0, 3), edge(1, 3)}, .TB, OPTIONS)
		return nodes
	}
	spread := lay(36)
	testing.expect(t, close_to(spread[0].y + 20, spread[1].y + 60))
	testing.expect(t, close_to(spread[2].y - 15, spread[3].y - 45))
	// Without spreading, as in the diagram types that do not use it yet, each rank is centered.
	plain := lay(0)
	testing.expect(t, close_to(plain[0].y, plain[1].y))
	testing.expect(t, close_to(plain[2].y, plain[3].y))
}

// A node above a row of `children`, with an edge to each. With a `span`, the edges spread along the nodes' sides.
@(private = "file")
fan :: proc(children: int, span: f64 = 0) -> (nodes: []CNode, edges: []CEdge, gap: f64) {
	nodes = make([]CNode, children + 1)
	edges = make([]CEdge, children)
	nodes[0] = cnode(100, 40)
	for i in 1 ..= children {
		nodes[i] = cnode(100, 40)
		edges[i - 1] = edge(0, i)
	}
	for &node, i in nodes {
		node.seq = f64(i)
		node.span = span
	}
	compound_layout(nodes, edges, .TB, OPTIONS)
	return nodes, edges, nodes[1].y - nodes[0].y - 40
}

@(test)
test_gives_the_gap_more_room_when_edges_run_far_across :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	_, _, g3 := fan(3)
	testing.expect(t, close_to(g3, OPTIONS.rank_sep))
	// Seven children reach 420 across from the middle, and the gap is an eighth of that.
	_, _, g7 := fan(7)
	testing.expect(t, close_to(g7, 420.0 / 8))
	_, _, g40 := fan(40)
	testing.expect(t, close_to(g40, 3 * OPTIONS.rank_sep))
}

@(test)
test_turns_edges_that_run_far_across_side_by_side_at_levels :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	// With three children nothing runs far, and each edge is one curve across the usual gap.
	_, few_edges, few_gap := fan(3, 76)
	testing.expect(t, close_to(few_gap, OPTIONS.rank_sep))
	for e in few_edges {
		testing.expect_value(t, len(e.route), 6)
	}
	// With seven, the three on each side run down, across and down again.
	nodes, edges, gap := fan(7, 76)
	level :: proc(t: ^testing.T, e: CEdge) -> f64 {
		testing.expect_value(t, len(e.route), 12)
		if len(e.route) != 12 {
			return NAN
		}
		testing.expect(t, close_to(e.route[3], e.route[0]))
		testing.expect(t, close_to(e.route[7], e.route[4]))
		testing.expect(t, close_to(e.route[9], e.route[6]))
		return e.route[4]
	}
	// The edge that runs furthest turns first, and each of the others 12 further down.
	testing.expect(t, close_to(level(t, edges[1]) - level(t, edges[0]), 12))
	testing.expect(t, close_to(level(t, edges[2]) - level(t, edges[1]), 12))
	for i in 0 ..< 3 {
		testing.expect(t, close_to(level(t, edges[6 - i]), level(t, edges[i])))
	}
	// The one in the middle runs straight down.
	testing.expect_value(t, len(edges[3].route), 6)
	testing.expect(t, close_to(edges[3].route[3], edges[3].route[0]))
	// The levels keep 28 from the ranks above and below.
	testing.expect(t, close_to(level(t, edges[0]) - nodes[0].y - 20, 28))
	testing.expect(t, close_to(gap, 2 * 28 + 2 * 12))
}

@(test)
test_draws_the_edges_of_a_crossed_gap_as_plain_curves :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	// Four nodes above four, each with an edge to every one below.
	nodes := make([]CNode, 8)
	for &node, i in nodes {
		node = cnode(80, 40)
		node.seq = f64(i)
		node.span = 56
	}
	edges := make([dynamic]CEdge)
	for i in 0 ..< 4 {
		for j in 4 ..< 8 {
			append(&edges, edge(i, j))
		}
	}
	compound_layout(nodes, edges[:], .TB, OPTIONS)
	// No edge turns onto a level: each runs from one point to the other.
	widest := -INF
	for e in edges {
		testing.expect_value(t, len(e.route), 6)
		widest = max(widest, abs(e.route[0] - e.route[3]))
	}
	// The gap is half as tall as the widest edge runs across, and no more than three times the usual.
	testing.expect(t, widest > 6 * OPTIONS.rank_sep)
	testing.expect(t, close_to(nodes[4].y - nodes[0].y - 40, 3 * OPTIONS.rank_sep))
}

@(test)
test_sets_a_rank_of_labels_half_an_arrowhead_nearer_the_tails :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	lay :: proc(head_room: f64) -> []CEdge {
		nodes := make([]CNode, 2)
		for &node, i in nodes {
			node = cnode(60, 40)
			node.seq = f64(i)
			node.span = 36
		}
		edges := make([]CEdge, 3)
		edges[0] = edge(0, 1, 40, 20)
		edges[1] = edge(0, 1, 50, 20)
		edges[2] = edge(0, 1)
		opt := OPTIONS
		opt.head_room = head_room
		compound_layout(nodes, edges, .TB, opt)
		return edges
	}
	// Without arrowheads the labels are midway between the two nodes.
	plain := lay(0)
	testing.expect(t, close_to(plain[0].label_y, (40 + 108) / 2.0))
	// With them, the labels are midway between the node above and the backs of the arrowheads.
	edges := lay(8)
	first, second, bare := edges[0], edges[1], edges[2]
	testing.expect(t, close_to(first.label_y, (40 + 108 - 8) / 2.0))
	testing.expect(t, close_to(second.label_y, first.label_y))
	// A labelled edge runs straight for the height of its label, and the bare one for half of that.
	testing.expect(t, close_to(first.route[7] - first.route[4], 20))
	testing.expect(t, close_to(bare.route[7] - bare.route[4], 10))
	testing.expect(t, close_to((bare.route[4] + bare.route[7]) / 2, first.label_y))
}

@(test)
test_turns_an_edge_that_runs_far_across_at_a_level_of_its_own :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	// A node above a row of three, and an edge back up to it from below the row.
	nodes := make([]CNode, 5)
	for &node, i in nodes {
		node = cnode(80, 40)
		node.seq = f64(i)
		node.span = 56
	}
	edges := []CEdge{edge(0, 1), edge(0, 2), edge(0, 3), edge(1, 4), edge(2, 4), edge(3, 4), edge(4, 0)}
	compound_layout(nodes, edges, .TB, OPTIONS)
	// The edge back up passes the row on one side, then runs across to the top node and up into it.
	back := edges[6].route
	n := len(back)
	level := back[n - 5]
	testing.expect(t, close_to(back[n - 8], level))
	testing.expect(t, close_to(back[n - 6], back[n - 3]))
	testing.expect(t, abs(back[n - 9] - back[n - 6]) > 2 * OPTIONS.rank_sep)
	// The edge down to the node on that side leaves next to where it arrives. It runs straight
	// down as far as that level and curves below it.
	down := edges[2].route
	testing.expect(t, abs(down[0] - back[n - 3]) < 20)
	testing.expect_value(t, len(down), 9)
	testing.expect(t, close_to(down[3], down[0]))
	testing.expect(t, down[4] > level - 0.01)
}

@(test)
test_moves_an_end_along_its_side_to_let_its_edge_run_straight :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	// A wide node above four narrow ones.
	nodes := []CNode{cnode(400, 40), cnode(40, 40), cnode(40, 40), cnode(40, 40), cnode(40, 40)}
	for &node, i in nodes {
		node.seq = f64(i)
		node.span = node.w - 24
	}
	edges := []CEdge{edge(0, 1), edge(0, 2), edge(0, 3), edge(0, 4)}
	compound_layout(nodes, edges, .TB, OPTIONS)
	// Each child is under the wide node, so each edge runs straight down to it.
	for e in edges {
		testing.expect(t, close_to(e.route[0], e.route[len(e.route) - 3]))
	}
	two_way := []CNode{cnode(200, 40), cnode(40, 40)}
	for &node, i in two_way {
		node.seq = f64(i)
		node.span = node.w - 24
	}
	pair := []CEdge{edge(0, 1), edge(1, 0)}
	compound_layout(two_way, pair, .TB, OPTIONS)
	testing.expect(t, close_to(abs(pair[0].route[0] - pair[1].route[len(pair[1].route) - 3]), 16))
}

@(test)
test_moves_the_edges_that_leave_side_by_side_closer_together :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := make([]CNode, 8)
	edges := make([]CEdge, 7)
	nodes[0] = cnode(60, 40)
	for i in 1 ..= 7 {
		nodes[i] = cnode(60, 40)
		edges[i - 1] = edge(0, i)
	}
	seq_nodes(nodes)
	nodes[0].span = 36
	compound_layout(nodes, edges, .TB, OPTIONS)
	starts := make([]f64, 7)
	for e, i in edges {
		starts[i] = e.route[0]
	}
	slice.sort(starts)
	// Six gaps of half a pitch each across the 36 there is.
	for i in 1 ..< len(starts) {
		testing.expect(t, close_to(starts[i] - starts[i - 1], 6))
	}
}

@(test)
test_draws_an_edge_as_one_curve_across_a_rank_that_only_a_twin_put_there :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	lay :: proc(twin: bool) -> []CEdge {
		nodes := make([]CNode, 4)
		for &node, i in nodes {
			node = cnode(60, 40)
			node.seq = f64(i)
			node.span = 36
		}
		edges := make([dynamic]CEdge)
		append(&edges, edge(0, 1), edge(0, 2), edge(0, 3))
		if twin {
			append(&edges, edge(0, 3))
		}
		compound_layout(nodes, edges[:], .TB, OPTIONS)
		return edges[:]
	}
	plain := lay(false)
	twinned := lay(true)
	// The twins make every edge take a rank in the middle, but none of them needs a bend there.
	for e in twinned[:2] {
		testing.expect_value(t, len(e.route), 6)
	}
	testing.expect(t, close_to(twinned[0].route[1], plain[0].route[1]))
	// The gap is tall enough for the twins to turn at two levels, 12 apart and 28 from the ranks.
	testing.expect(t, close_to(twinned[0].route[4], plain[0].route[4] + 2 * 28 + 12 - OPTIONS.rank_sep))
	// The twins leave and arrive at places of their own.
	one := twinned[2].route[:]
	other := twinned[3].route[:]
	testing.expect(t, abs(one[0] - other[0]) >= 8)
	testing.expect(t, abs(one[len(one) - 3] - other[len(other) - 3]) >= 8)
	// They would run close beside each other, so one turns straight away and the other further down.
	turns_at :: proc(route: []f64) -> f64 {
		return abs(route[3] - route[0]) < 0.01 ? route[4] : route[1]
	}
	testing.expect(t, abs(turns_at(one) - turns_at(other)) >= 10)
}

@(test)
test_keeps_twin_edges_apart_where_their_ends_cannot_be :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := []CNode{cnode(60, 40), cnode(60, 40)}
	seq_nodes(nodes)
	edges := []CEdge{edge(0, 1), edge(0, 1)}
	compound_layout(nodes, edges, .TB, OPTIONS)
	a := edges[0].route
	b := edges[1].route
	testing.expect_value(t, len(a), 9)
	testing.expect_value(t, len(b), 9)
	testing.expect(t, close_to(a[0], b[0]))
	testing.expect(t, close_to(abs(a[3] - b[3]), OPTIONS.edge_sep))
}

@(test)
test_routes_edges_at_right_angles_on_tracks :: proc(t: ^testing.T) {
	for seed in 1 ..= 120 {
		arena: virtual.Arena
		context.allocator = virtual.arena_allocator(&arena)
		defer virtual.arena_destroy(&arena)
		r := Random{u32(seed * 7919)}
		nodes := make([dynamic]CNode)
		count := 3 + rnd_int(&r, 14)
		for i in 0 ..< count {
			w := f64(40 + rnd_int(&r, 120))
			h := f64(30 + rnd_int(&r, 60))
			node := cnode(w, h)
			node.seq = f64(i)
			node.span = node.w - 24
			append(&nodes, node)
		}
		edges := make([dynamic]CEdge)
		wanted := int(math.floor(rnd(&r) * (f64(count) * 2.5)))
		for _ in 0 ..< wanted {
			src := rnd_int(&r, count)
			dst := rnd_int(&r, count)
			if src != dst {
				lw: f64 = rnd(&r) < 0.2 ? f64(30 + rnd_int(&r, 40)) : 0
				append(&edges, edge(src, dst, lw, 20))
			}
		}
		opt := OPTIONS
		opt.tracks = true
		compound_layout(nodes[:], edges[:], .TB, opt)
		// Every run across, with the x where the edge comes down to it and where it goes down from it.
		Run :: struct {
			y, lo, hi, from, to: f64,
		}
		runs := make([dynamic]Run)
		for e, ei in edges {
			rt := e.route[:]
			testing.expectf(t, on_border(nodes[e.src], rt[0], rt[1]), "seed %d edge %d starts on its source", seed, ei)
			testing.expectf(t, on_border(nodes[e.dst], rt[len(rt) - 3], rt[len(rt) - 2]), "seed %d edge %d ends on its target", seed, ei)
			for k := 3; k < len(rt); k += 3 {
				// Two ends less than half a unit out of line are joined directly.
				across := abs(rt[k + 1] - rt[k - 2]) < 0.01
				down := abs(rt[k] - rt[k - 3]) < 0.5
				testing.expectf(t, across || down, "seed %d edge %d turns at right angles", seed, ei)
				if !across || down {
					continue
				}
				// The route runs upwards when the edge does, so the higher end is the one it comes down to.
				before := k >= 6 ? rt[k - 5] : rt[k - 2]
				from_first := before < rt[k - 2] - 0.01 || (k + 4 < len(rt) && rt[k + 4] > rt[k + 1] + 0.01)
				append(
					&runs,
					Run {
						y = rt[k + 1],
						lo = min(rt[k], rt[k - 3]),
						hi = max(rt[k], rt[k - 3]),
						from = from_first ? rt[k - 3] : rt[k],
						to = from_first ? rt[k] : rt[k - 3],
					},
				)
			}
		}
		for a in 0 ..< len(runs) {
			for b in a + 1 ..< len(runs) {
				if abs(runs[a].y - runs[b].y) > 0.01 {
					continue
				}
				overlap := runs[a].lo < runs[b].hi - 0.5 && runs[b].lo < runs[a].hi - 0.5
				mates := abs(runs[a].from - runs[b].from) < 0.5 || abs(runs[a].to - runs[b].to) < 0.5
				testing.expectf(t, !(overlap && !mates), "seed %d runs %d and %d lie on one track", seed, a, b)
			}
		}
		// No run across passes through a node.
		for run in runs {
			for node in nodes {
				inside := abs(run.y - node.y) < node.h / 2 - 0.5 && run.lo < node.x + node.w / 2 - 0.5 && run.hi > node.x - node.w / 2 + 0.5
				testing.expectf(t, !inside, "seed %d a run crosses a node", seed)
			}
		}
	}
}

@(test)
test_nests_the_tracks_of_a_fan :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := []CNode{cnode(120, 40), cnode(60, 40), cnode(60, 40), cnode(60, 40), cnode(60, 40)}
	seq_nodes(nodes)
	nodes[0].span = 96
	edges := []CEdge{edge(0, 1), edge(0, 2), edge(0, 3), edge(0, 4)}
	opt := OPTIONS
	opt.tracks = true
	compound_layout(nodes, edges, .TB, opt)
	left := make([dynamic]CEdge)
	right := make([dynamic]CEdge)
	for e in edges {
		if nodes[e.dst].x < nodes[0].x {
			append(&left, e)
		}
		if nodes[e.dst].x > nodes[0].x {
			append(&right, e)
		}
	}
	// Sorted by the x of the node each edge leads to: nearest the middle last.
	Sorter :: struct {
		nodes: []CNode,
	}
	data := Sorter{nodes}
	js_sort(left[:], proc(a, b: CEdge, user: rawptr) -> f64 {
		d := (^Sorter)(user)
		return d.nodes[a.dst].x - d.nodes[b.dst].x
	}, &data)
	js_sort(right[:], proc(a, b: CEdge, user: rawptr) -> f64 {
		d := (^Sorter)(user)
		return d.nodes[b.dst].x - d.nodes[a.dst].x
	}, &data)
	// The edge that reaches furthest turns first, so the nearer ones pass under it.
	for side in ([2][]CEdge{left[:], right[:]}) {
		for i in 1 ..< len(side) {
			testing.expect(t, side[i - 1].route[4] < side[i].route[4])
		}
	}
}

@(test)
test_counts_where_routes_cross :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := []CNode{cnode(40, 40), cnode(40, 40), cnode(40, 40), cnode(40, 40)}
	for &node, i in nodes {
		node.x = f64(100 * (i % 2))
		node.y = f64(200 * (i / 2))
	}
	route :: proc(xs: ..f64) -> [dynamic]f64 {
		out := make([dynamic]f64)
		append(&out, ..xs)
		return out
	}
	crossed := []CEdge{edge(0, 3), edge(1, 2)}
	crossed[0].route = route(0, 20, 0, 100, 180, 0)
	crossed[1].route = route(100, 20, 0, 0, 180, 0)
	testing.expect_value(t, route_crossings(nodes, crossed), 1)
	fan := []CEdge{edge(0, 2), edge(0, 3)}
	fan[0].route = route(10, 20, 0, 0, 180, 0)
	fan[1].route = route(-10, 20, 0, 100, 180, 0)
	testing.expect_value(t, route_crossings(nodes, fan), 0)
}

@(private = "file")
group :: proc(seq: f64) -> CNode {
	node := cnode(0, 0)
	node.is_group = true
	node.pad_x = 20
	node.pad_top = 40
	node.pad_bottom = 20
	node.span = INF
	node.seq = seq
	return node
}

// Issue #3: two chains in separate groups feed a store in a third group.
@(private = "file")
fan_in :: proc() -> ([dynamic]CNode, [dynamic]CEdge) {
	nodes := make([dynamic]CNode)
	append(&nodes, group(100), group(101), group(102), cnode(80, 60, 2))
	edges := make([dynamic]CEdge)
	for g in ([2]int{0, 1}) {
		for i in 0 ..< 5 {
			v := len(nodes)
			append(&nodes, cnode(40, 40, g))
			nodes[v].seq = f64(v)
			if i > 0 {
				append(&edges, edge(v - 1, v))
			}
			append(&edges, edge(v, 3))
		}
	}
	return nodes, edges
}

@(test)
test_does_not_count_edges_that_join_one_straight_run_as_crossing :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := []CNode{cnode(40, 40), cnode(40, 40), cnode(40, 40)}
	nodes[1].x = 100
	nodes[2].x = 50
	nodes[2].y = 300
	edges := []CEdge{edge(0, 2), edge(1, 2)}
	r0 := make([dynamic]f64)
	append(&r0, 0, 20, 0, 0, 200, 0, 50, 200, 0, 50, 280, 0)
	r1 := make([dynamic]f64)
	append(&r1, 100, 20, 0, 100, 150, 0, 50, 150, 0, 50, 280, 0)
	edges[0].route = r0
	edges[1].route = r1
	testing.expect_value(t, route_crossings(nodes, edges), 0)
	fan, into := fan_in()
	opt := OPTIONS
	opt.tracks = true
	compound_layout(fan[:], into[:], .TB, opt)
	testing.expect_value(t, route_crossings(fan[:], into[:]), 0)
}

@(test)
test_counts_crossings_where_the_drawing_has_them :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := []CNode{cnode(40, 40), cnode(40, 40), cnode(40, 40), cnode(40, 40)}
	nodes[0].y = -20
	nodes[1].x = 120
	nodes[1].y = 100
	nodes[2].x = 5
	nodes[2].y = 170
	nodes[3].x = 5
	nodes[3].y = 40
	// Rounding the corner clears the other edge.
	corner := []CEdge{edge(0, 1), edge(2, 3)}
	r0 := make([dynamic]f64)
	append(&r0, 0, 0, 0, 0, 100, 0, 100, 100, 1)
	r1 := make([dynamic]f64)
	append(&r1, 5, 150, 0, 5, 60, 0)
	corner[0].route = r0
	corner[1].route = r1
	testing.expect_value(t, route_crossings(nodes, corner, .Curved), 0)
	testing.expect_value(t, route_crossings(nodes, corner, .Stepped), 1)
	testing.expect_value(t, route_crossings(nodes, corner, .Linear), 1)
	fan, into := fan_in()
	compound_layout(fan[:], into[:], .TB, OPTIONS)
	testing.expect(t, route_crossings(fan[:], into[:], .Curved) <= 4)
}

@(test)
test_orders_the_ports_on_the_far_side_of_a_group :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	for dir in ([2]Dir{.TB, .LR}) {
		nodes := make([dynamic]CNode)
		append(&nodes, group(100), group(101), group(102), cnode(80, 40, 2))
		edges := make([dynamic]CEdge)
		for g in ([2]int{0, 1}) {
			for i in 0 ..< 5 {
				v := len(nodes)
				append(&nodes, cnode(100, 40, g))
				if i > 0 {
					append(&edges, edge(v - 1, v))
				}
				append(&edges, edge(v, 3))
			}
		}
		for &node, i in nodes {
			if node.is_group {
				continue
			}
			node.seq = f64(i)
			node.span = 72
		}
		compound_layout(nodes[:], edges[:], dir, OPTIONS)
		across := dir == .TB ? 0 : 1
		at :: proc(nodes: []CNode, e: CEdge, g: int, across: int) -> f64 {
			for k := 0; k < len(e.route); k += 3 {
				if on_border(nodes[g], e.route[k], e.route[k + 1]) {
					return e.route[k + across]
				}
			}
			return NAN
		}
		leave := make([dynamic]f64)
		enter := make([dynamic]f64)
		for e in edges {
			if e.dst != 3 {
				continue
			}
			append(&leave, at(nodes[:], e, nodes[e.src].parent, across))
			append(&enter, at(nodes[:], e, 2, across))
		}
		for i in 0 ..< len(leave) {
			testing.expectf(t, !math.is_nan(leave[i]) && !math.is_nan(enter[i]), "%v edge %d", dir, i)
			for j in i + 1 ..< len(leave) {
				testing.expectf(t, math.sign(leave[i] - leave[j]) == math.sign(enter[i] - enter[j]), "%v edges %d and %d", dir, i, j)
			}
		}
	}
}

@(test)
test_runs_an_edge_straight_across_the_gap_between_a_group_border_and_the_node :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	for dir in ([2]Dir{.TB, .LR}) {
		nodes := make([dynamic]CNode)
		append(&nodes, group(100), group(101))
		from := [3]int{}
		to := [5]int{}
		for &v in from {
			append(&nodes, cnode(60, 30, 0))
			v = len(nodes) - 1
		}
		for &v in to {
			append(&nodes, cnode(60, 30, 1))
			v = len(nodes) - 1
		}
		for &node, i in nodes {
			if node.is_group {
				continue
			}
			node.seq = f64(i)
			node.span = min(node.w, node.h) - 8
		}
		edges := make([dynamic]CEdge)
		for b in to {
			for a in from {
				append(&edges, edge(a, b, 40, 16))
			}
		}
		compound_layout(nodes[:], edges[:], dir, OPTIONS)
		across := dir == .TB ? 0 : 1
		for e, i in edges {
			last := len(e.route) - 3
			k := 0
			for k < last && !on_border(nodes[1], e.route[k], e.route[k + 1]) {
				k += 3
			}
			testing.expectf(t, k < last, "%v edge %d enters its group", dir, i)
			testing.expectf(t, close_to(e.route[k + across], e.route[last + across]), "%v edge %d enters", dir, i)
			k = last
			for k > 0 && !on_border(nodes[0], e.route[k], e.route[k + 1]) {
				k -= 3
			}
			testing.expectf(t, k > 0, "%v edge %d leaves its group", dir, i)
			testing.expectf(t, close_to(e.route[k + across], e.route[across]), "%v edge %d leaves", dir, i)
		}
	}
}

@(test)
test_keeps_edges_straight_when_their_ends_are_less_than_a_twin_apart :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := []CNode{group(100), cnode(48, 48, 0), cnode(70, 66, 0), cnode(48, 48)}
	for &node, i in nodes {
		if i > 0 {
			node.seq = f64(i)
		}
	}
	nodes[1].span = 24
	nodes[2].span = 0.995
	nodes[3].span = 24
	edges := []CEdge{edge(1, 2, 40, 16), edge(2, 3), edge(3, 2)}
	compound_layout(nodes, edges, .TB, OPTIONS)
	for e in edges[1:] {
		first := e.route[0]
		last := e.route[len(e.route) - 3]
		lo := min(first, last)
		hi := max(first, last)
		for k := 0; k < len(e.route); k += 3 {
			testing.expect(t, e.route[k] >= lo - 1)
			testing.expect(t, e.route[k] <= hi + 1)
		}
	}
}

@(test)
test_runs_an_edge_into_a_group_straight_when_only_its_bends_need_to_move :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := make([dynamic]CNode)
	append(&nodes, group(100), group(101))
	leaf :: proc(nodes: ^[dynamic]CNode, parent: int) -> int {
		append(nodes, cnode(54, 48, parent))
		v := len(nodes) - 1
		nodes[v].seq = f64(v)
		nodes[v].span = 24
		return v
	}
	a1 := leaf(&nodes, 0)
	a2 := leaf(&nodes, 0)
	a3 := leaf(&nodes, 0)
	b1 := leaf(&nodes, 1)
	b2 := leaf(&nodes, 1)
	c := leaf(&nodes, -1)
	d := leaf(&nodes, -1)
	edges := []CEdge{edge(a1, a2), edge(a1, a3), edge(b1, b2), edge(a2, b1), edge(a3, b1), edge(b2, a1), edge(c, 0), edge(c, 1), edge(0, d), edge(1, d)}
	compound_layout(nodes[:], edges, .TB, OPTIONS)
	route := edges[7].route
	x := route[len(route) - 3]
	for k := 0; k < len(route); k += 3 {
		if route[k + 1] > nodes[c].y + nodes[c].h / 2 + 24 {
			testing.expect(t, close_to(route[k], x))
		}
	}
}

@(test)
test_orders_the_nodes_of_a_row_of_groups_as_one_drawing :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := make([dynamic]CNode)
	append(&nodes, group(100), group(101), group(102))
	stage :: proc(nodes: ^[dynamic]CNode, g: int) -> [5]int {
		out: [5]int
		for &v in out {
			append(nodes, cnode(80, 40, g))
			nodes[len(nodes) - 1].seq = f64(len(nodes))
			v = len(nodes) - 1
		}
		return out
	}
	a := stage(&nodes, 0)
	b := stage(&nodes, 1)
	c := stage(&nodes, 2)
	edges := make([dynamic]CEdge)
	for j, i in ([5]int{4, 2, 0, 3, 1}) {
		append(&edges, edge(a[i], b[j]))
	}
	for j, i in ([5]int{1, 3, 0, 4, 2}) {
		append(&edges, edge(b[i], c[j]))
	}
	compound_layout(nodes[:], edges[:], .LR, OPTIONS)
	testing.expect_value(t, route_crossings(nodes[:], edges[:]), 0)
}

@(test)
test_survives_groups_that_contain_each_other :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	a := cnode(0, 0, 1)
	b := cnode(0, 0, 0)
	a.is_group = true
	b.is_group = true
	nodes := []CNode{a, b, cnode(40, 40, 0), cnode(40, 40)}
	edges := []CEdge{edge(2, 3)}
	size := compound_layout(nodes, edges, .TB, OPTIONS)
	testing.expect(t, finite(size.width))
	testing.expect(t, len(edges[0].route) >= 6)
}
