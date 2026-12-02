// Port of tests/layout/lanes.test.ts, and the checks of components.ts and lanes.ts against the
// numbers of the upstream (lanes_cases_test.odin).
package diagram_layout

import "core:math"
import "core:mem/virtual"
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
group :: proc(parent := -1) -> CNode {
	node := cnode(0, 0, parent)
	node.is_group = true
	node.pad_x = 20
	node.pad_top = 36
	node.pad_bottom = 20
	node.min_w = 60
	return node
}

@(private = "file")
Sample :: struct {
	nodes:      [dynamic]CNode,
	edges:      [dynamic]CEdge,
	lanes:      [dynamic]int,
	leaves:     [dynamic]int,
	lane_of:    map[int]int,
	inner:      [dynamic]int,
	inner_lane: [dynamic]int,
	dir:        Dir,
}

@(private = "file")
random_graph :: proc(seed: int) -> Sample {
	r := Random{u32(seed)}
	s: Sample
	leaf_count := 1 + rnd_int(&r, 30)
	lane_count := 1 + rnd_int(&r, 5)
	// Leaves first, lanes after them, as the flowchart graph lists them.
	for i in 0 ..< leaf_count {
		w := f64(30 + rnd_int(&r, 120))
		h := f64(24 + rnd_int(&r, 60))
		append(&s.nodes, cnode(w, h))
		append(&s.leaves, i)
	}
	for _ in 0 ..< lane_count {
		append(&s.lanes, len(s.nodes))
		append(&s.nodes, group())
	}
	for k := 0; k < rnd_int(&r, 4); k += 1 {
		lane := s.lanes[rnd_int(&r, lane_count)]
		append(&s.inner, len(s.nodes))
		append(&s.inner_lane, lane)
		append(&s.nodes, group(lane))
	}
	for i in s.leaves {
		if len(s.inner) > 0 && rnd(&r) < 0.25 {
			g := rnd_int(&r, len(s.inner))
			s.nodes[i].parent = s.inner[g]
			s.lane_of[i] = s.inner_lane[g]
		} else {
			s.lane_of[i] = s.lanes[rnd_int(&r, lane_count)]
			s.nodes[i].parent = s.lane_of[i]
		}
	}
	count := rnd_int(&r, leaf_count * 2)
	for _ in 0 ..< count {
		labelled := rnd(&r) < 0.3
		src := rnd_int(&r, leaf_count)
		dst := rnd_int(&r, leaf_count)
		lw: f64 = labelled ? f64(20 + rnd_int(&r, 80)) : 0
		lh: f64 = labelled ? 18 : 0
		append(&s.edges, edge(src, dst, lw, lh))
	}
	if rnd(&r) < 0.3 {
		append(&s.edges, edge(s.lanes[0], s.leaves[0]))
	}
	dirs := DIRS
	s.dir = dirs[rnd_int(&r, 4)]
	return s
}

@(private = "file")
box :: proc(c: CNode) -> [4]f64 {
	return {c.x - c.w / 2, c.y - c.h / 2, c.x + c.w / 2, c.y + c.h / 2}
}

// endSide of src/svg/shapes.ts, which this package cannot import.
@(private = "file")
end_side :: proc(route: []f64, at: int, c: CNode) -> int {
	dx := route[at] - c.x
	dy := route[at + 1] - c.y
	if abs(abs(dy) - c.h / 2) < 0.5 {
		return dy < 0 ? 0 : 2
	}
	if abs(abs(dx) - c.w / 2) < 0.5 {
		return dx < 0 ? 3 : 1
	}
	return -1
}

@(private = "file")
finite :: proc(x: f64) -> bool {
	return !math.is_nan(x) && !math.is_inf(x)
}

@(private = "file")
close_to :: proc(a, b: f64) -> bool {
	// `toBeCloseTo(b, 6)`.
	return abs(a - b) < 5e-7
}

@(test)
test_lays_out_nothing :: proc(t: ^testing.T) {
	result := lane_layout({}, {}, .TB, OPTIONS)
	testing.expect(t, result == Compound_Result{0, 0})
}

@(test)
test_puts_lanes_side_by_side_in_the_order_written :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	for dir in DIRS {
		nodes := []CNode{cnode(60, 30), cnode(60, 30), group(), group()}
		nodes[0].parent = 3
		nodes[1].parent = 2
		result := lane_layout(nodes, []CEdge{edge(0, 1)}, dir, OPTIONS)
		first := nodes[3]
		second := nodes[2]
		if dir == .TB || dir == .BT {
			testing.expect(t, first.x < second.x)
			testing.expect_value(t, first.h, result.height)
			testing.expect(t, close_to(first.w + second.w, result.width))
		} else {
			testing.expect(t, first.y < second.y)
			testing.expect_value(t, first.w, result.width)
			testing.expect(t, close_to(first.h + second.h, result.height))
		}
	}
}

@(test)
test_runs_the_flow_in_the_direction_asked_for :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	at :: proc(dir: Dir) -> []CNode {
		nodes := make([]CNode, 3)
		nodes[0], nodes[1], nodes[2] = cnode(60, 30), cnode(60, 30), group()
		nodes[0].parent = 2
		nodes[1].parent = 2
		edges := make([]CEdge, 1)
		edges[0] = edge(0, 1)
		lane_layout(nodes, edges, dir, OPTIONS)
		return nodes
	}
	testing.expect(t, at(.TB)[0].y < at(.TB)[1].y)
	testing.expect(t, at(.BT)[0].y > at(.BT)[1].y)
	testing.expect(t, at(.LR)[0].x < at(.LR)[1].x)
	testing.expect(t, at(.RL)[0].x > at(.RL)[1].x)
}

@(test)
test_keeps_a_chain_in_one_lane_on_a_straight_line :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := []CNode{cnode(50, 30), cnode(120, 30), cnode(70, 30), group()}
	for i in 0 ..< 3 {
		nodes[i].parent = 3
	}
	edges := []CEdge{edge(0, 1), edge(1, 2)}
	lane_layout(nodes, edges, .TB, OPTIONS)
	testing.expect(t, close_to(nodes[0].x, nodes[1].x))
	testing.expect(t, close_to(nodes[1].x, nodes[2].x))
}

@(test)
test_separates_an_approval_decisions_paths :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	for dir in DIRS {
		nodes := []CNode{cnode(60, 40), cnode(80, 40), cnode(70, 70), cnode(80, 40), cnode(80, 40), cnode(60, 40), group(), group(), group()}
		nodes[0].parent, nodes[5].parent = 8, 8
		nodes[1].parent, nodes[2].parent = 7, 7
		nodes[3].parent, nodes[4].parent = 6, 6
		edges := []CEdge{edge(0, 1, 70, 20), edge(1, 2), edge(2, 3, 50, 20), edge(3, 4), edge(4, 5), edge(2, 0, 70, 20)}
		lane_layout(nodes, edges, dir, OPTIONS)
		incoming := end_side(edges[1].route[:], len(edges[1].route) - 3, nodes[2])
		accepted := end_side(edges[2].route[:], 0, nodes[2])
		returned := end_side(edges[5].route[:], 0, nodes[2])
		testing.expectf(t, incoming != accepted && accepted != returned && incoming != returned, "%v: sides %d %d %d", dir, incoming, accepted, returned)
		testing.expect(t, incoming != -1 && accepted != -1 && returned != -1)
		back := edges[5]
		corners := 0
		for p := 6; p < len(back.route); p += 3 {
			if (back.route[p] == back.route[p - 3]) != (back.route[p - 3] == back.route[p - 6]) {
				corners += 1
			}
		}
		testing.expectf(t, corners == 1, "%v: %d corners", dir, corners)
		for p := 3; p < len(back.route); p += 3 {
			testing.expect(t, back.route[p] == back.route[p - 3] || back.route[p + 1] == back.route[p - 2])
		}
		for node in nodes[:6] {
			b := box(node)
			clear :=
				back.label_x + back.label_w / 2 <= b[0] ||
				back.label_x - back.label_w / 2 >= b[2] ||
				back.label_y + back.label_h / 2 <= b[1] ||
				back.label_y - back.label_h / 2 >= b[3]
			testing.expectf(t, clear, "%v: the label of the return covers a node", dir)
		}
	}
}

@(test)
test_keeps_a_handoff_into_a_step_apart_from_the_handoff_out_of_it :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	for dir in DIRS {
		nodes := []CNode{cnode(110, 38), cnode(110, 38), cnode(100, 38), cnode(110, 38), group(), group()}
		nodes[0].parent, nodes[1].parent = 5, 5
		nodes[2].parent, nodes[3].parent = 4, 4
		edges := []CEdge{edge(2, 3), edge(0, 3), edge(3, 1)}
		lane_layout(nodes, edges, dir, OPTIONS)
		into, out := edges[1].route[:], edges[2].route[:]
		testing.expect(t, end_side(into, len(into) - 3, nodes[3]) != end_side(out, 0, nodes[3]))
		for p := 3; p < len(into); p += 3 {
			for q := 3; q < len(out); q += 3 {
				upright := into[p] == into[p - 3] && out[q] == out[q - 3] && into[p] == out[q]
				level := into[p + 1] == into[p - 2] && out[q + 1] == out[q - 2] && into[p + 1] == out[q + 1]
				k := upright ? 1 : 0
				shared :=
					js_min(js_max(into[p + k], into[p - 3 + k]), js_max(out[q + k], out[q - 3 + k])) -
					js_max(js_min(into[p + k], into[p - 3 + k]), js_min(out[q + k], out[q - 3 + k]))
				if upright || level {
					testing.expectf(t, shared <= 0, "%v: the handoffs share %v", dir, shared)
				}
			}
		}
	}
}

@(test)
test_takes_a_return_past_the_steps_between_around_the_margin_of_its_lane :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	for dir in DIRS {
		nodes := []CNode{cnode(140, 44), cnode(140, 44), cnode(140, 44), cnode(120, 76), cnode(140, 44), cnode(140, 44), group(), group(), group()}
		nodes[0].parent, nodes[1].parent = 8, 8
		nodes[2].parent, nodes[3].parent = 7, 7
		nodes[4].parent, nodes[5].parent = 6, 6
		edges := []CEdge{edge(0, 1), edge(1, 2), edge(2, 3), edge(3, 4, 30, 20), edge(4, 5), edge(3, 0, 30, 20)}
		lane_layout(nodes, edges, dir, OPTIONS)
		sideways := dir == .LR || dir == .RL
		across := proc(c: CNode, sideways: bool) -> f64 {return sideways ? c.y : c.x}
		along := proc(c: CNode, sideways: bool) -> f64 {return sideways ? c.x : c.y}
		depth := proc(c: CNode, sideways: bool) -> f64 {return sideways ? c.w : c.h}
		testing.expect(t, close_to(across(nodes[0], sideways), across(nodes[1], sideways)))
		testing.expect(t, close_to(across(nodes[4], sideways), across(nodes[5], sideways)))
		back := edges[5].route[:]
		sides := [3]int {
			end_side(edges[2].route[:], len(edges[2].route) - 3, nodes[3]),
			end_side(edges[3].route[:], 0, nodes[3]),
			end_side(back, 0, nodes[3]),
		}
		testing.expectf(t, sides[0] != sides[1] && sides[1] != sides[2] && sides[0] != sides[2], "%v: sides %v", dir, sides)
		testing.expect(t, end_side(back, len(back) - 3, nodes[0]) != end_side(edges[0].route[:], 0, nodes[0]))
		for p := 3; p < len(back); p += 3 {
			testing.expect(t, back[p] == back[p - 3] || back[p + 1] == back[p - 2])
			for node, i in nodes[:6] {
				if i == 0 || i == 3 {
					continue
				}
				b := box(node)
				testing.expectf(
					t,
					js_max(back[p], back[p - 3]) <= b[0] ||
					js_min(back[p], back[p - 3]) >= b[2] ||
					js_max(back[p + 1], back[p - 2]) <= b[1] ||
					js_min(back[p + 1], back[p - 2]) >= b[3],
					"%v: the return crosses node %d",
					dir,
					i,
				)
			}
		}
		gap :: proc(nodes: []CNode, a, b: int, sideways: bool) -> f64 {
			along := sideways ? nodes[b].x - nodes[a].x : nodes[b].y - nodes[a].y
			depth := sideways ? nodes[a].w + nodes[b].w : nodes[a].h + nodes[b].h
			return abs(along) - depth / 2
		}
		_, _ = along, depth
		testing.expect(t, gap(nodes, 1, 2, sideways) < gap(nodes, 0, 1, sideways))
		testing.expect(t, close_to(gap(nodes, 0, 1, sideways), OPTIONS.rank_sep))
	}
}

@(test)
test_draws_a_link_asked_to_be_longer_at_its_length_beside_a_handoff :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	for dir in DIRS {
		nodes := []CNode{cnode(80, 40), cnode(80, 40), cnode(80, 40), cnode(80, 40), group(), group()}
		nodes[0].parent, nodes[1].parent, nodes[2].parent = 5, 5, 5
		nodes[3].parent = 4
		longer := edge(0, 1)
		longer.minlen = 2
		edges := []CEdge{longer, edge(1, 2), edge(2, 3)}
		lane_layout(nodes, edges, dir, OPTIONS)
		sideways := dir == .LR || dir == .RL
		gap :: proc(nodes: []CNode, a, b: int, sideways: bool) -> f64 {
			return abs(sideways ? nodes[b].x - nodes[a].x : nodes[b].y - nodes[a].y) - (sideways ? 80 : 40)
		}
		testing.expectf(t, close_to(gap(nodes, 0, 1, sideways), 2 * OPTIONS.rank_sep), "%v: %v", dir, gap(nodes, 0, 1, sideways))
		testing.expectf(t, close_to(gap(nodes, 1, 2, sideways), OPTIONS.rank_sep), "%v: %v", dir, gap(nodes, 1, 2, sideways))
	}
}

@(test)
test_routes_a_handoff_by_where_the_label_of_a_relation_to_a_lane_is :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	nodes := []CNode{cnode(110, 38), cnode(110, 38), cnode(110, 38), cnode(110, 38), cnode(110, 38), cnode(110, 38), group(), group()}
	nodes[0].parent = 7
	for i in 1 ..< 6 {
		nodes[i].parent = 6
	}
	edges := []CEdge{edge(0, 1), edge(1, 2), edge(2, 3), edge(3, 4), edge(4, 5), edge(6, 5, 400, 200)}
	lane_layout(nodes, edges, .TB, OPTIONS)
	handoff := edges[0].route[:]
	testing.expect(t, len(handoff) > 6)
	for p := 3; p < len(handoff); p += 3 {
		testing.expect(t, handoff[p] == handoff[p - 3] || handoff[p + 1] == handoff[p - 2])
	}
	for p := 1; p < len(handoff); p += 3 {
		testing.expect(t, abs(handoff[p] - edges[5].label_y) > 100)
	}
}

@(test)
test_keeps_random_lane_graphs_well_formed :: proc(t: ^testing.T) {
	for lane_pad in ([2]f64{24, 12}) {
		for seed in 1 ..= 300 {
			arena: virtual.Arena
			context.allocator = virtual.arena_allocator(&arena)
			defer virtual.arena_destroy(&arena)
			s := random_graph(seed)
			nodes := s.nodes[:]
			result := lane_layout(nodes, s.edges[:], s.dir, OPTIONS, lane_pad)
			testing.expectf(t, finite(result.width) && finite(result.height), "seed %d", seed)
			for c in nodes {
				testing.expectf(t, finite(c.x) && finite(c.y) && finite(c.w) && finite(c.h), "seed %d", seed)
			}
			inside :: proc(a, b: [4]f64) -> bool {
				return a[0] >= b[0] - 0.01 && a[2] <= b[2] + 0.01 && a[1] >= b[1] - 0.01 && a[3] <= b[3] + 0.01
			}
			for i in s.leaves {
				testing.expectf(t, inside(box(nodes[i]), box(nodes[s.lane_of[i]])), "seed %d: node %d in its lane", seed, i)
			}
			for g, k in s.inner {
				has := false
				for i in s.leaves {
					if nodes[i].parent == g {
						has = true
					}
				}
				if !has {
					continue
				}
				testing.expectf(t, inside(box(nodes[g]), box(nodes[s.inner_lane[k]])), "seed %d: group %d in its lane", seed, g)
				for i in s.leaves {
					if nodes[i].parent == g {
						testing.expectf(t, inside(box(nodes[i]), box(nodes[g])), "seed %d: node %d in its group", seed, i)
					}
				}
			}
			apart :: proc(a, b: [4]f64) -> bool {
				return a[2] <= b[0] + 0.01 || b[2] <= a[0] + 0.01 || a[3] <= b[1] + 0.01 || b[3] <= a[1] + 0.01
			}
			for a in 0 ..< len(s.leaves) {
				for b in a + 1 ..< len(s.leaves) {
					testing.expectf(t, apart(box(nodes[s.leaves[a]]), box(nodes[s.leaves[b]])), "seed %d: nodes %d and %d overlap", seed, a, b)
				}
			}
			for a in 0 ..< len(s.lanes) {
				l := box(nodes[s.lanes[a]])
				testing.expectf(t, l[0] >= -0.01 && l[1] >= -0.01 && l[2] <= result.width + 0.01 && l[3] <= result.height + 0.01, "seed %d: lane inside", seed)
				for k in a + 1 ..< len(s.lanes) {
					testing.expectf(t, apart(l, box(nodes[s.lanes[k]])), "seed %d: lanes overlap", seed)
				}
			}
			for e in s.edges {
				if e.src == e.dst {
					continue
				}
				testing.expectf(t, len(e.route) >= 6 && len(e.route) % 3 == 0, "seed %d: route", seed)
				for v in e.route {
					testing.expectf(t, finite(v), "seed %d: route value", seed)
				}
				for p := 0; p < len(e.route); p += 3 {
					testing.expectf(
						t,
						e.route[p] >= -0.01 && e.route[p] <= result.width + 0.01 && e.route[p + 1] >= -0.01 && e.route[p + 1] <= result.height + 0.01,
						"seed %d: route inside the lanes",
						seed,
					)
				}
				testing.expectf(t, finite(e.label_x) && finite(e.label_y), "seed %d: label", seed)
			}
		}
	}
}

@(test)
test_gives_the_same_lane_layout_every_time :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	a := random_graph(42)
	b := random_graph(42)
	lane_layout(a.nodes[:], a.edges[:], a.dir, OPTIONS)
	lane_layout(b.nodes[:], b.edges[:], b.dir, OPTIONS)
	for i in 0 ..< len(a.nodes) {
		testing.expect(t, a.nodes[i].x == b.nodes[i].x && a.nodes[i].y == b.nodes[i].y && a.nodes[i].w == b.nodes[i].w && a.nodes[i].h == b.nodes[i].h)
	}
	for i in 0 ..< len(a.edges) {
		testing.expect(t, len(a.edges[i].route) == len(b.edges[i].route))
		for v, k in a.edges[i].route {
			testing.expect(t, v == b.edges[i].route[k])
		}
	}
}

// ---------------------------------------------------------------- the upstream's numbers

// The FNV-1a hash of the bits of the numbers, as the generator makes it.
@(private = "file")
Hash :: struct {
	h: u64,
	n: int,
}

@(private = "file")
hash_add :: proc(h: ^Hash, x: f64) {
	v := transmute(u64)x
	for _ in 0 ..< 8 {
		h.h ~= v & 0xff
		h.h *= 0x100000001b3
		v >>= 8
	}
	h.n += 1
}

@(private = "file")
hash_layout :: proc(h: ^Hash, nodes: []CNode, edges: []CEdge) {
	for c in nodes {
		hash_add(h, c.x)
		hash_add(h, c.y)
		hash_add(h, c.w)
		hash_add(h, c.h)
		hash_add(h, c.pad_top)
	}
	for e in edges {
		hash_add(h, f64(len(e.route)))
		for v in e.route {
			hash_add(h, v)
		}
		hash_add(h, e.label_x)
		hash_add(h, e.label_y)
	}
}

// The random parts of the generator: nodes and edges at random places, with routes.
@(private = "file")
component_graph :: proc(seed: int) -> (nodes: [dynamic]CNode, edges: [dynamic]CEdge, width: f64, gap: f64) {
	r := Random{u32(seed)}
	count := 1 + rnd_int(&r, 20)
	for i in 0 ..< count {
		w := f64(10 + rnd_int(&r, 100))
		h := f64(10 + rnd_int(&r, 60))
		parent := -1
		if i > 0 && rnd(&r) < 0.2 {
			parent = rnd_int(&r, i)
		}
		c := cnode(w, h, parent)
		c.x = f64(rnd_int(&r, 800)) - 100
		c.x += rnd(&r)
		c.y = f64(rnd_int(&r, 600)) - 50
		append(&nodes, c)
	}
	m := rnd_int(&r, count)
	for _ in 0 ..< m {
		route := make([dynamic]f64)
		points := 2 + rnd_int(&r, 3)
		for _ in 0 ..< points {
			x := f64(rnd_int(&r, 900)) - 100
			x += rnd(&r)
			y := f64(rnd_int(&r, 700)) - 50
			axis := f64(rnd_int(&r, 2))
			append(&route, x, y, axis)
		}
		labelled := rnd(&r) < 0.3
		src := rnd_int(&r, count)
		dst := rnd_int(&r, count)
		lw: f64 = labelled ? f64(20 + rnd_int(&r, 80)) : 0
		lh: f64 = labelled ? 18 : 0
		lx := f64(rnd_int(&r, 800))
		ly := f64(rnd_int(&r, 600))
		append(&edges, CEdge{src = src, dst = dst, minlen = 1, label_w = lw, label_h = lh, route = route, label_x = lx, label_y = ly})
	}
	widths := [4]f64{100, 300, 800, 2000}
	gaps := [3]f64{0, 10, 24.5}
	width = widths[rnd_int(&r, 4)]
	gap = gaps[rnd_int(&r, 3)]
	return
}

@(test)
test_wrap_components_matches_upstream :: proc(t: ^testing.T) {
	for c in COMPONENTS_CASES {
		arena: virtual.Arena
		context.allocator = virtual.arena_allocator(&arena)
		defer virtual.arena_destroy(&arena)
		nodes, edges, width, gap := component_graph(c.seed)
		result, wrapped := wrap_components(nodes[:], edges[:], width, gap)
		h := Hash{0xcbf29ce484222325, 0}
		if wrapped {
			hash_add(&h, result.width)
			hash_add(&h, result.height)
		}
		hash_layout(&h, nodes[:], edges[:])
		testing.expectf(t, wrapped == c.wrapped && h.h == c.hash && h.n == c.count, "seed %d: wrapped %v, %x (%d numbers), want %v, %x (%d)", c.seed, wrapped, h.h, h.n, c.wrapped, c.hash, c.count)
	}
}

@(test)
test_lane_layout_matches_upstream :: proc(t: ^testing.T) {
	for c in LANES_CASES {
		arena: virtual.Arena
		context.allocator = virtual.arena_allocator(&arena)
		defer virtual.arena_destroy(&arena)
		s := random_graph(c.seed)
		result := lane_layout(s.nodes[:], s.edges[:], s.dir, OPTIONS, c.pad)
		h := Hash{0xcbf29ce484222325, 0}
		hash_add(&h, result.width)
		hash_add(&h, result.height)
		hash_layout(&h, s.nodes[:], s.edges[:])
		testing.expectf(t, h.h == c.hash && h.n == c.count, "seed %d, pad %v: %x (%d numbers), want %x (%d)", c.seed, c.pad, h.h, h.n, c.hash, c.count)
	}
	for c in LANES_BITS {
		arena: virtual.Arena
		context.allocator = virtual.arena_allocator(&arena)
		defer virtual.arena_destroy(&arena)
		s := random_graph(c.seed)
		result := lane_layout(s.nodes[:], s.edges[:], s.dir, OPTIONS)
		values := make([dynamic]f64)
		append(&values, result.width, result.height)
		for n in s.nodes {
			append(&values, n.x, n.y, n.w, n.h, n.pad_top)
		}
		for e in s.edges {
			append(&values, f64(len(e.route)))
			append(&values, ..e.route[:])
			append(&values, e.label_x, e.label_y)
		}
		testing.expectf(t, len(values) == len(c.bits), "seed %d: %d numbers, want %d", c.seed, len(values), len(c.bits))
		for v, i in values {
			if i < len(c.bits) && transmute(u64)v != c.bits[i] {
				testing.expectf(t, false, "seed %d: number %d is %v (%x), want %v (%x)", c.seed, i, v, transmute(u64)v, transmute(f64)c.bits[i], c.bits[i])
				break
			}
		}
	}
}
