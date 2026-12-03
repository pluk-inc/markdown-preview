// Port of tests/layout/layered.test.ts.
package diagram_layout

import "core:mem/virtual"
import "core:testing"

@(test)
test_orders_a_flat_graph_with_groups_side_by_side :: proc(t: ^testing.T) {
	// Orders a flat graph with groups side by side, and counts the crossings of that order.
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)

	nodes := make([]LNode, 6)
	for &node in nodes {
		node = lnode(40, 40)
	}
	of := []int{0, 1, 0, -1, 0, -1}
	edges := []LEdge{ledge(0, 4), ledge(1, 4), ledge(2, 5), ledge(3, 4), ledge(3, 5)}
	result := layered(
		nodes,
		edges,
		{node_sep = 40, edge_sep = 16, rank_sep = 48, port_sep = 20, groups = Layered_Groups{of, []int{-1, -1}}, order_only = true},
	)
	// Points are (rank, cross-flow position) pairs.
	pieces := make([dynamic][3]f64)
	for e in edges {
		for k := 2; k < len(e.points); k += 2 {
			append(&pieces, [3]f64{e.points[k - 2], e.points[k - 1], e.points[k + 1]})
		}
	}
	crossed := 0
	for i in 0 ..< len(pieces) {
		for j in i + 1 ..< len(pieces) {
			r, a0, a1 := pieces[i][0], pieces[i][1], pieces[i][2]
			s, b0, b1 := pieces[j][0], pieces[j][1], pieces[j][2]
			if r == s && (a0 - b0) * (a1 - b1) < 0 {
				crossed += 1
			}
		}
	}
	testing.expect_value(t, result.crossings, crossed)
	for i in 0 ..< len(nodes) {
		for j in 0 ..< len(nodes) {
			if of[i] < 0 || of[j] != of[i] || nodes[i].rank != nodes[j].rank || nodes[i].x >= nodes[j].x {
				continue
			}
			for k in 0 ..< len(nodes) {
				between := nodes[k].rank == nodes[i].rank && nodes[k].x > nodes[i].x && nodes[k].x < nodes[j].x
				testing.expectf(t, !(between && of[k] != of[i]), "node %d between %d and %d", k, i, j)
			}
		}
	}
}

@(test)
test_js_helpers :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)
	testing.expect_value(t, js_round(2.5), 3)
	testing.expect_value(t, js_round(-2.5), -2)
	testing.expect_value(t, js_round(-2.6), -3)
	testing.expect_value(t, js_to_int32(3.9), 3)
	testing.expect_value(t, js_to_int32(-3.9), -3)
	testing.expect_value(t, js_to_int32(4294967297), 1)
	testing.expect_value(t, js_or(NAN, 2), 2)
	testing.expect_value(t, js_or(0, 2), 2)
	testing.expect_value(t, js_or(-1, 2), -1)
	testing.expect(t, object_is(NAN, NAN))
	testing.expect(t, !object_is(0, -0.0))
	testing.expect_value(t, js_hypot(3, 4), 5)
	testing.expect(t, js_min(1, NAN) != js_min(1, NAN))
	// A stable sort: equal keys keep their order.
	list := []int{3, 1, 4, 1, 5, 9, 2, 6, 5, 3, 5, 8, 9, 7, 9, 3, 2, 3, 8, 4}
	ids := make([]int, len(list))
	for i in 0 ..< len(ids) {
		ids[i] = i
	}
	js_sort(ids, proc(a, b: int, user: rawptr) -> f64 {
		list := (^[]int)(user)^
		return f64(list[a] - list[b])
	}, &list)
	for i in 1 ..< len(ids) {
		testing.expect(t, list[ids[i - 1]] < list[ids[i]] || (list[ids[i - 1]] == list[ids[i]] && ids[i - 1] < ids[i]))
	}
	// A comparator that gives NaN ends the run that descends: `[3, 2, NaN].sort((a, b) => a - b)`
	// is `[2, 3, NaN]` in the engine.
	mixed := []f64{3, 2, NAN}
	js_sort_v8(mixed, proc(a, b: f64, _: rawptr) -> f64 {return a - b}, nil)
	testing.expect(t, mixed[0] == 2 && mixed[1] == 3 && mixed[2] != mixed[2])
}
