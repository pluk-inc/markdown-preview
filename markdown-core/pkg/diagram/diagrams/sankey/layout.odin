// Port of src/diagrams/sankey/layout.ts.
package diagram_sankey

import "core:math"
import "core:strings"
import shared "../../shared"
import layout "../../layout"

Alignment :: enum {
	justify,
	left,
	right,
	center,
}

Layout_Options :: struct {
	width:        f64,
	height:       f64,
	node_width:   f64,
	node_padding: f64,
	// Height of a label line; thin nodes are kept at least this far apart where there is room.
	label_height: f64,
	alignment:    Alignment,
}

Placed_Node :: struct {
	layer:  int,
	// Total flow through the node, in the diagram's units.
	value:  f64,
	x:      f64,
	y:      f64,
	height: f64,
}

Placed_Link :: struct {
	source:    int,
	target:    int,
	value:     f64,
	thickness: f64,
	// Vertical centers of the band where it leaves its source and where it enters its target.
	source_y:  f64,
	target_y:  f64,
}

Sankey_Layout :: struct {
	nodes: []Placed_Node,
	links: []Placed_Link,
}

@(private = "file")
PASSES :: 6

// What the upstream's closures in `layoutSankey` share. The comparators of the sorts are such
// closures: `layout.js_sort` passes them the layout as its `user`. Each is a total order (ties go
// by index), so the stable sort gives the order of the upstream's.
@(private = "file")
Layout_State :: struct {
	options:       Layout_Options,
	nodes:         []Placed_Node,
	links:         []Placed_Link,
	outgoing:      [][dynamic]int,
	incoming:      [][dynamic]int,
	margin:        []f64,
	source_offset: []f64,
	target_offset: []f64,
	gap:           f64,
}

@(private = "file")
center :: proc(l: ^Layout_State, i: int) -> f64 {
	return l.nodes[i].y + l.nodes[i].height / 2
}

@(private = "file")
by_target :: proc(a, b: int, user: rawptr) -> f64 {
	l := (^Layout_State)(user)
	return layout.js_or(center(l, l.links[a].target) - center(l, l.links[b].target), f64(a - b))
}

@(private = "file")
by_source :: proc(a, b: int, user: rawptr) -> f64 {
	l := (^Layout_State)(user)
	return layout.js_or(center(l, l.links[a].source) - center(l, l.links[b].source), f64(a - b))
}

@(private = "file")
by_center :: proc(a, b: int, user: rawptr) -> f64 {
	l := (^Layout_State)(user)
	return layout.js_or(center(l, a) - center(l, b), f64(a - b))
}

@(private = "file")
stack_out :: proc(l: ^Layout_State, i: int) {
	y: f64 = 0
	layout.js_sort(l.outgoing[i][:], by_target, l)
	for k in l.outgoing[i] {
		l.source_offset[k] = y + l.links[k].thickness / 2
		y += l.links[k].thickness
	}
}

@(private = "file")
stack_in :: proc(l: ^Layout_State, i: int) {
	y: f64 = 0
	layout.js_sort(l.incoming[i][:], by_source, l)
	for k in l.incoming[i] {
		l.target_offset[k] = y + l.links[k].thickness / 2
		y += l.links[k].thickness
	}
}

@(private = "file")
stack_all :: proc(l: ^Layout_State) {
	for i in 0 ..< len(l.nodes) {
		stack_out(l, i)
		stack_in(l, i)
	}
}

// Moves each node of a column towards where its bands would run level, then restores the
// order and the gaps. `forward` looks at the bands coming in, otherwise at those going out.
@(private = "file")
settle :: proc(l: ^Layout_State, column: []int, pull: f64, forward: bool) {
	nodes := l.nodes
	links := l.links
	for i in column {
		list := forward ? l.incoming[i][:] : l.outgoing[i][:]
		if len(list) == 0 {
			continue
		}
		if forward {
			stack_in(l, i)
		} else {
			stack_out(l, i)
		}
		weighted: f64 = 0
		weight: f64 = 0
		plain: f64 = 0
		for k in list {
			level :=
				forward ? nodes[links[k].source].y + l.source_offset[k] - l.target_offset[k] : nodes[links[k].target].y + l.target_offset[k] - l.source_offset[k]
			weighted += level * links[k].thickness
			weight += links[k].thickness
			plain += center(l, forward ? links[k].source : links[k].target) - nodes[i].height / 2
		}
		wanted := weight > 0 ? weighted / weight : plain / f64(len(list))
		nodes[i].y += (wanted - nodes[i].y) * pull
	}
	layout.js_sort(column, by_center, l)
	y: f64 = 0
	for i in column {
		if nodes[i].y - l.margin[i] < y {
			nodes[i].y = y + l.margin[i]
		}
		y = nodes[i].y + nodes[i].height + l.margin[i] + l.gap
	}
	y = l.options.height
	for k := len(column) - 1; k >= 0; k -= 1 {
		i := column[k]
		if nodes[i].y + nodes[i].height + l.margin[i] > y {
			nodes[i].y = y - nodes[i].height - l.margin[i]
		}
		y = nodes[i].y - l.margin[i] - l.gap
	}
}

// `Math.pow(0.99, pass)` for the passes: the values of JavaScript, written out, so that no
// library's `pow` can differ in the last bit.
@(private = "file")
PULLS := [PASSES]f64{1, 0.99, 0.9801, 0.970299, 0.96059601, 0.9509900498999999}

// The flows of a column, scaled by `s`, with the room each node claims, fit the height.
@(private = "file")
fits :: proc(columns: [][dynamic]int, flow: []f64, gap, claim, height, s: f64) -> bool {
	for column in columns {
		extent := f64(len(column) - 1) * gap
		for i in column {
			extent += max(flow[i] * s, claim)
		}
		if extent > height + 1e-6 {
			return false
		}
	}
	return true
}

// Places nodes in columns by their distance from a source, sizes them by their flow, and
// then lets each column settle next to its neighbours so that the bands cross less.
layout_sankey :: proc(model: ^Sankey_Db, options: Layout_Options) -> (Sankey_Layout, ^shared.Error) {
	n := len(model.nodes)
	links := make([]Placed_Link, len(model.links))
	for link, k in model.links {
		links[k] = {
			source = link.source.index,
			target = link.target.index,
			value  = !math.is_nan(link.value) && !math.is_inf(link.value) && link.value > 0 ? link.value : 0,
		}
	}
	outgoing := make([][dynamic]int, n)
	incoming := make([][dynamic]int, n)
	for link, k in links {
		append(&outgoing[link.source], k)
		append(&incoming[link.target], k)
	}

	// Longest distance from a source, in topological order; what is left over lies on a cycle.
	depth := make([]i32, n)
	pending := make([]i32, n)
	order := make([dynamic]int)
	for i in 0 ..< n {
		pending[i] = i32(len(incoming[i]))
		if pending[i] == 0 {
			append(&order, i)
		}
	}
	for q := 0; q < len(order); q += 1 {
		i := order[q]
		for k in outgoing[i] {
			t := links[k].target
			if depth[t] < depth[i] + 1 {
				depth[t] = depth[i] + 1
			}
			pending[t] -= 1
			if pending[t] == 0 {
				append(&order, t)
			}
		}
	}
	if len(order) < n {
		// Every node left over has a predecessor that is left over too; walking back finds the loop.
		stuck := 0
		for pending[stuck] == 0 {
			stuck += 1
		}
		seen := make([]u8, n)
		for seen[stuck] == 0 {
			seen[stuck] = 1
			for k in incoming[stuck] {
				if pending[links[k].source] > 0 {
					stuck = links[k].source
					break
				}
			}
		}
		return {}, shared.new_error(
			strings.concatenate({`Sankey diagrams cannot have circular links, and "`, model.nodes[stuck].id, `" is part of one.`}),
			.Semantic,
			{type = "sankey"},
		)
	}
	layers := 1
	for i in 0 ..< n {
		if int(depth[i]) + 1 > layers {
			layers = int(depth[i]) + 1
		}
	}
	reach := make([]i32, n)
	for q := n - 1; q >= 0; q -= 1 {
		i := order[q]
		for k in outgoing[i] {
			if reach[i] < reach[links[k].target] + 1 {
				reach[i] = reach[links[k].target] + 1
			}
		}
	}

	// Flows are scaled to the largest one, so that sums of huge values stay finite.
	largest: f64 = 0
	for link in links {
		if link.value > largest {
			largest = link.value
		}
	}
	unit: f64 = largest > 0 ? 1 / largest : 0

	nodes := make([]Placed_Node, n)
	flow := make([]f64, n)
	columns := make([][dynamic]int, layers)
	step: f64 = layers > 1 ? (options.width - options.node_width) / f64(layers - 1) : 0
	for i in 0 ..< n {
		layer: int
		switch options.alignment {
		case .left:
			layer = int(depth[i])
		case .right:
			layer = layers - 1 - int(reach[i])
		case .center:
			layer = int(depth[i])
			if len(incoming[i]) == 0 && len(outgoing[i]) > 0 {
				layer = layers
				for k in outgoing[i] {
					if int(depth[links[k].target]) - 1 < layer {
						layer = int(depth[links[k].target]) - 1
					}
				}
			}
		case .justify:
			layer = len(outgoing[i]) > 0 ? int(depth[i]) : layers - 1
		}
		into: f64 = 0
		out: f64 = 0
		value: f64 = 0
		value_out: f64 = 0
		for k in incoming[i] {
			into += links[k].value * unit
			value += links[k].value
		}
		for k in outgoing[i] {
			out += links[k].value * unit
			value_out += links[k].value
		}
		flow[i] = max(into, out)
		nodes[i] = {
			layer = layer,
			value = max(value, value_out),
			x     = f64(layer) * step,
		}
		append(&columns[layer], i)
	}

	tallest := 1
	for column in columns {
		if len(column) > tallest {
			tallest = len(column)
		}
	}
	gap := tallest > 1 ? min(options.node_padding, options.height / f64(tallest - 1)) : options.node_padding
	scale := math.inf_f64(1)
	for column in columns {
		sum: f64 = 0
		for i in column {
			sum += flow[i]
		}
		if sum > 0 {
			scale = min(scale, (options.height - f64(len(column) - 1) * gap) / sum)
		}
	}
	if math.is_nan(scale) || math.is_inf(scale) || scale < 0 {
		scale = 0
	}

	// A thin node still needs room for its label. Where every column can afford it, each node
	// claims at least a label's height, and the flows are scaled down to make that fit.
	claim := max(0, options.label_height - gap)
	if claim > 0 && !fits(columns, flow, gap, claim, options.height, scale) {
		if fits(columns, flow, gap, claim, options.height, 0) {
			low: f64 = 0
			for _ in 0 ..< 40 {
				mid := (low + scale) / 2
				if fits(columns, flow, gap, claim, options.height, mid) {
					low = mid
				} else {
					scale = mid
				}
			}
			scale = low
		} else {
			claim = 0
		}
	}

	// The room a node keeps clear above and below itself.
	margin := make([]f64, n)
	for &link in links {
		link.thickness = link.value * unit * scale
	}
	for column in columns {
		y: f64 = 0
		for i in column {
			nodes[i].height = flow[i] * scale
			margin[i] = max(0, claim - nodes[i].height) / 2
			nodes[i].y = y + margin[i]
			y += nodes[i].height + 2 * margin[i] + gap
		}
		// Spare room is shared out between the nodes of a column.
		spare := (options.height - y + gap) / f64(len(column) + 1)
		for i, k in column {
			nodes[i].y += spare * f64(k + 1)
		}
	}

	// Bands leave and enter a node in the order of where they go, so they do not cross at it.
	// These are the offsets of each band's middle from the top of the node at either end.
	l := Layout_State {
		options       = options,
		nodes         = nodes,
		links         = links,
		outgoing      = outgoing,
		incoming      = incoming,
		margin        = margin,
		source_offset = make([]f64, len(links)),
		target_offset = make([]f64, len(links)),
		gap           = gap,
	}

	stack_all(&l)
	for pass in 0 ..< PASSES {
		pull := PULLS[pass]
		for c := layers - 2; c >= 0; c -= 1 {
			settle(&l, columns[c][:], pull, false)
		}
		stack_all(&l)
		for c := 1; c < layers; c += 1 {
			settle(&l, columns[c][:], pull, true)
		}
		stack_all(&l)
	}
	for k in 0 ..< len(links) {
		links[k].source_y = nodes[links[k].source].y + l.source_offset[k]
		links[k].target_y = nodes[links[k].target].y + l.target_offset[k]
	}

	return {nodes, links}, nil
}
