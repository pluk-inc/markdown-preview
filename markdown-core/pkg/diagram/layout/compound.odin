// Port of src/layout/compound.ts.
package diagram_layout

import "core:math"

Dir :: enum u8 {
	TB,
	BT,
	LR,
	RL,
}

// The direction a diagram names, or top to bottom for anything else.
direction :: proc(dir: string) -> Dir {
	switch dir {
	case "BT":
		return .BT
	case "LR":
		return .LR
	case "RL":
		return .RL
	}
	return .TB
}

CNode :: struct {
	w:          f64,
	h:          f64,
	parent:     int,
	is_group:   bool,
	dir:        Maybe(Dir),
	pad_x:      f64,
	pad_top:    f64,
	pad_bottom: f64,
	min_w:      f64,
	// Declaration order; a group takes the smallest value among its members.
	seq:        f64,
	// How much of a side its edges may spread along, measured across the flow; 0 keeps them at its middle.
	span:       f64,
	x:          f64,
	y:          f64,
}

CEdge :: struct {
	src:     int,
	dst:     int,
	minlen:  f64,
	label_w: f64,
	label_h: f64,
	// x, y, axis triples; axis is 0 where the edge runs vertically into the point, 1 horizontally.
	route:   [dynamic]f64,
	label_x: f64,
	label_y: f64,
}

Compound_Result :: struct {
	width:  f64,
	height: f64,
}

@(private)
Side :: enum u8 {
	Top,
	Right,
	Bottom,
	Left,
}

@(private)
Port_Edge :: struct {
	e:     int,
	inner: int,
	out:   bool,
	side:  Side,
	// Cross-flow position outside the group from a previous layout; NaN if unknown.
	hint:  f64,
	px:    f64,
	py:    f64,
	route: [dynamic]f64,
}

@(private)
Level_Edge :: struct {
	e: int,
	a: int,
	b: int,
}

@(private)
Level :: struct {
	id:      int,
	dir:     Dir,
	items:   [dynamic]int,
	edges:   [dynamic]Level_Edge,
	ports:   [dynamic]^Port_Edge,
	port_of: map[int]^Port_Edge,
	routes:  map[int][dynamic]f64,
	x:       f64,
	y:       f64,
}

@(private)
MAX_PORTS :: 40000

// Limit repeated layouts to small graphs.
@(private)
MAX_ORDERED_PORTS :: 400
@(private)
MAX_ORDERED_EDGES :: 500
// Crossing tolerance before trying independent group ordering.
@(private)
FLAT_SLACK :: 1.5
@(private)
FLAT_SPARE :: 4

@(private)
Snapshot :: struct {
	nodes:  [dynamic]f64,
	routes: [][dynamic]f64,
	labels: [dynamic]f64,
	levels: [dynamic]f64,
	total:  Compound_Result,
}

@(private)
snapshot :: proc(nodes: []CNode, edges: []CEdge, levels: []^Level, total: Compound_Result) -> Snapshot {
	at := make([dynamic]f64)
	for c in nodes {
		append(&at, c.x, c.y, c.w, c.h)
	}
	labels := make([dynamic]f64)
	for e in edges {
		append(&labels, e.label_x, e.label_y)
	}
	places := make([dynamic]f64)
	for level in levels {
		append(&places, level.x, level.y)
		for port in level.ports {
			append(&places, port.px, port.py)
		}
	}
	routes := make([][dynamic]f64, len(edges))
	for e, i in edges {
		routes[i] = e.route
	}
	return {nodes = at, routes = routes, labels = labels, levels = places, total = total}
}

@(private)
restore :: proc(s: Snapshot, nodes: []CNode, edges: []CEdge, levels: []^Level) -> Compound_Result {
	for &c, i in nodes {
		c.x = s.nodes[4 * i]
		c.y = s.nodes[4 * i + 1]
		c.w = s.nodes[4 * i + 2]
		c.h = s.nodes[4 * i + 3]
	}
	for &e, i in edges {
		e.route = s.routes[i]
		e.label_x = s.labels[2 * i]
		e.label_y = s.labels[2 * i + 1]
	}
	k := 0
	for level in levels {
		level.x = s.levels[k]
		k += 1
		level.y = s.levels[k]
		k += 1
		for port in level.ports {
			port.px = s.levels[k]
			k += 1
			port.py = s.levels[k]
			k += 1
		}
	}
	return s.total
}

// Ignore crossings within this distance of a shared node.
@(private)
FAN :: 24.0
// Tolerance for collinear points. (The same value as in layered.odin, which this package shares.)
// IN_LINE :: 0.5
@(private)
CURVE_PIECES :: 3
@(private)
CORNER_PIECES :: 2
// Allow for a step, an S-curve, or a straight segment plus a rounded corner.
@(private)
STEP_PIECES :: max(3, CURVE_PIECES, CORNER_PIECES + 1)
// Match the renderer's corner handles.
@(private)
HANDLE :: 0.62
@(private)
MAX_INSERT :: 128
Style :: enum u8 {
	Curved,
	Stepped,
	Linear,
}
style_of :: proc(opt: Layered_Options) -> Style {
	return opt.tracks ? .Stepped : opt.straight ? .Linear : .Curved
}
route_crossings :: proc(nodes: []CNode, edges: []CEdge, style := Style.Curved) -> int {
	size := 0
	for &e in edges {
		if e.src != e.dst && len(e.route) > 3 {
			size += (len(e.route) / 3 - 1) * STEP_PIECES
		}
	}
	Segments :: struct {
		ax:     []f64,
		ay:     []f64,
		bx:     []f64,
		by:     []f64,
		low:    []f64,
		high:   []f64,
		owner:  []int,
		// Endpoint flags: 1 for the first segment, 2 for the last.
		ends:   []int,
		count:  int,
		top:    f64,
		bottom: f64,
		from_x: f64,
		from_y: f64,
		to_x:   f64,
		to_y:   f64,
	}
	sg := Segments {
		ax     = make([]f64, size),
		ay     = make([]f64, size),
		bx     = make([]f64, size),
		by     = make([]f64, size),
		low    = make([]f64, size),
		high   = make([]f64, size),
		owner  = make([]int, size),
		ends   = make([]int, size),
		count  = 0,
		top    = INF,
		bottom = -INF,
		from_x = NAN,
		from_y = NAN,
		to_x   = NAN,
		to_y   = NAN,
	}
	add :: proc(s: ^Segments, ei: int, part: int, x0, y0, x1, y1: f64) {
		x0, y0 := x0, y0
		p := s.count - 1
		on := x0 == s.to_x && y0 == s.to_y && ((y1 == y0 && s.from_y == y0) || (x1 == x0 && s.from_x == x0))
		// `p` is never -1 here when `on` holds, as `to_x` starts NaN; the upstream reads
		// `undefined` there, which compares false.
		if on && p >= 0 && s.owner[p] == ei && s.ends[p] == part && (x0 - s.from_x) * (x1 - x0) + (y0 - s.from_y) * (y1 - y0) > 0 {
			s.count -= 1
			x0 = s.from_x
			y0 = s.from_y
		}
		s.from_x = x0
		s.from_y = y0
		s.to_x = x1
		s.to_y = y1
		c := s.count
		s.ends[c] = part
		s.ax[c] = js_min(x0, x1)
		s.bx[c] = js_max(x0, x1)
		s.ay[c] = x0 <= x1 ? y0 : y1
		s.by[c] = x0 <= x1 ? y1 : y0
		s.low[c] = js_min(y0, y1)
		s.high[c] = js_max(y0, y1)
		if s.low[c] < s.top {
			s.top = s.low[c]
		}
		if s.high[c] > s.bottom {
			s.bottom = s.high[c]
		}
		s.owner[c] = ei
		s.count += 1
	}
	aligned :: proc(r: []f64, k: int) -> bool {
		return abs(r[k] - r[k - 3]) < 0.01 || abs(r[k + 1] - r[k - 2]) < 0.01
	}
	length :: proc(r: []f64, k: int) -> f64 {
		return abs(r[k] - r[k - 3]) + abs(r[k + 1] - r[k - 2])
	}
	turns :: proc(r: []f64, k: int, style: Style) -> bool {
		return(
			style == .Curved &&
			k > 0 &&
			k < len(r) - 3 &&
			aligned(r, k) &&
			aligned(r, k + 3) &&
			length(r, k) >= 0.01 &&
			length(r, k + 3) >= 0.01 &&
			(abs(r[k] - r[k - 3]) < 0.01) != (abs(r[k + 3] - r[k]) < 0.01) \
		)
	}
	for ei in 0 ..< len(edges) {
		e := &edges[ei]
		if e.src == e.dst {
			continue
		}
		r := e.route[:]
		at_x := len(r) > 0 ? r[0] : NAN
		at_y := len(r) > 1 ? r[1] : NAN
		for k := 3; k < len(r); k += 3 {
			part := (k == 3 ? 1 : 0) | (k == len(r) - 3 ? 2 : 0)
			x0 := at_x
			y0 := at_y
			x1 := r[k]
			y1 := r[k + 1]
			at_x = x1
			at_y = y1
			if aligned(r, k) || style == .Linear {
				if !turns(r, k, style) {
					add(&sg, ei, part, x0, y0, x1, y1)
					continue
				}
				// Adjacent corners share a leg, so each gets half.
				before := turns(r, k - 3, style) ? length(r, k) / 2 : length(r, k)
				after := turns(r, k + 3, style) ? length(r, k + 3) / 2 : length(r, k + 3)
				ux := (x1 - r[k - 3]) / length(r, k)
				uy := (y1 - r[k - 2]) / length(r, k)
				vx := (r[k + 3] - x1) / length(r, k + 3)
				vy := (r[k + 4] - y1) / length(r, k + 3)
				sx := x1 - ux * before
				sy := y1 - uy * before
				add(&sg, ei, part, x0, y0, sx, sy)
				c1x := x1 - ux * before * (1 - HANDLE)
				c1y := y1 - uy * before * (1 - HANDLE)
				c2x := x1 + vx * after * (1 - HANDLE)
				c2y := y1 + vy * after * (1 - HANDLE)
				at_x = x1 + vx * after
				at_y = y1 + vy * after
				turn := part | (k + 3 == len(r) - 3 ? 2 : 0)
				px := sx
				py := sy
				for i := 1; i <= CORNER_PIECES; i += 1 {
					t := f64(i) / CORNER_PIECES
					u := 1 - t
					x := u * u * u * sx + 3 * u * u * t * c1x + 3 * u * t * t * c2x + t * t * t * at_x
					y := u * u * u * sy + 3 * u * u * t * c1y + 3 * u * t * t * c2y + t * t * t * at_y
					add(&sg, ei, turn, px, py, x, y)
					px = x
					py = y
				}
				continue
			}
			if style == .Stepped {
				down := r[k + 2] == 0
				mx := down ? x0 : (x0 + x1) / 2
				my := down ? (y0 + y1) / 2 : y0
				add(&sg, ei, part, x0, y0, mx, my)
				add(&sg, ei, part, mx, my, down ? x1 : mx, down ? my : y1)
				add(&sg, ei, part, down ? x1 : mx, down ? my : y1, x1, y1)
				continue
			}
			// Approximate the rendered S-curve with straight segments.
			down := r[k + 2] == 0
			c := down ? ease(x1 - x0, y1 - y0) : ease(y1 - y0, x1 - x0)
			px := x0
			py := y0
			for i := 1; i <= CURVE_PIECES; i += 1 {
				t := f64(i) / CURVE_PIECES
				u := 1 - t
				across := t * t * (3 - 2 * t)
				along := 3 * c * t * u * u + 3 * (1 - c) * t * t * u + t * t * t
				x := x0 + (x1 - x0) * (down ? across : along)
				y := y0 + (y1 - y0) * (down ? along : across)
				add(&sg, ei, part, px, py, x, y)
				px = x
				py = y
			}
		}
	}
	count := sg.count
	top := sg.top
	bottom := sg.bottom
	ax := sg.ax
	ay := sg.ay
	bx := sg.bx
	by := sg.by
	low := sg.low
	high := sg.high
	owner := sg.owner
	ends := sg.ends
	// Count each pair only in the first band shared by both segments.
	bands := bottom > top ? int(js_round(math.sqrt(f64(count)))) : 1
	scale := bottom > top ? f64(bands) / (bottom - top) : 0
	band_of :: proc(y, top, scale: f64, bands: int) -> int {
		// Stored in an `Int32Array` upstream, which keeps a NaN as 0.
		return js_to_int32(js_min(f64(bands - 1), math.floor((y - top) * scale)))
	}
	first := make([]int, count)
	band_start := make([]int, bands + 1)
	for p in 0 ..< count {
		first[p] = band_of(low[p], top, scale, bands)
		for b, last := first[p], band_of(high[p], top, scale, bands); b <= last; b += 1 {
			band_start[b + 1] += 1
		}
	}
	for b in 0 ..< bands {
		band_start[b + 1] += band_start[b]
	}
	fill := make([]int, bands)
	copy(fill, band_start[:bands])
	in_band := make([]int, band_start[bands])
	for p in 0 ..< count {
		for b, last := first[p], band_of(high[p], top, scale, bands); b <= last; b += 1 {
			in_band[fill[b]] = p
			fill[b] += 1
		}
	}
	// Edges merging into a shared endpoint run do not count as crossings.
	runs := make([]f64, len(edges) * 8)
	in_line :: proc(r: []f64, a, b, c: int) -> bool {
		return(
			(abs(r[a] - r[b]) < IN_LINE && abs(r[a] - r[c]) < IN_LINE) ||
			(abs(r[a + 1] - r[b + 1]) < IN_LINE && abs(r[a + 1] - r[c + 1]) < IN_LINE) \
		)
	}
	for ei in 0 ..< len(edges) {
		r := edges[ei].route[:]
		if len(r) < 6 {
			continue
		}
		k := 3
		for k + 3 < len(r) && in_line(r, 0, k, k + 3) {
			k += 3
		}
		last := len(r) - 3
		j := last - 3
		for j >= 3 && in_line(r, last, j, j - 3) {
			j -= 3
		}
		copy(runs[ei * 8:], []f64{r[0], r[1], r[k], r[k + 1], r[j], r[j + 1], r[last], r[last + 1]})
	}
	on_run :: proc(runs: []f64, ei: int, end: int, x, y: f64) -> bool {
		o := ei * 8 + (end == 1 ? 0 : 4)
		x0 := runs[o]
		y0 := runs[o + 1]
		dx := runs[o + 2] - x0
		dy := runs[o + 3] - y0
		length := dx * dx + dy * dy
		t := length > 0 ? js_max(0, js_min(1, ((x - x0) * dx + (y - y0) * dy) / length)) : 0
		return js_hypot(x - x0 - t * dx, y - y0 - t * dy) < IN_LINE
	}
	// Exclude fan-in and fan-out at shared nodes.
	fan :: proc(nodes: []CNode, runs: []f64, ends, owner: []int, p, q: int, x, y: f64, v: int, pe, qe: int) -> bool {
		return(
			((ends[p] & pe) != 0 && (ends[q] & qe) != 0) ||
			(abs(x - nodes[v].x) < nodes[v].w / 2 + FAN && abs(y - nodes[v].y) < nodes[v].h / 2 + FAN) ||
			(on_run(runs, owner[p], pe, x, y) && on_run(runs, owner[q], qe, x, y)) \
		)
	}
	total := 0
	for band in 0 ..< bands {
		band_end := band_start[band + 1]
		if band_end - band_start[band] > MAX_INSERT {
			js_sort(in_band[band_start[band]:band_end], proc(p, q: int, user: rawptr) -> f64 {
				ax := (^[]f64)(user)^
				return js_or(ax[p] - ax[q], f64(p - q))
			}, &ax)
		} else {
			for i := band_start[band] + 1; i < band_end; i += 1 {
				p := in_band[i]
				j := i
				for ; j > band_start[band] && ax[in_band[j - 1]] > ax[p]; j -= 1 {
					in_band[j] = in_band[j - 1]
				}
				in_band[j] = p
			}
		}
		for s := band_start[band]; s < band_end; s += 1 {
			p := in_band[s]
			dx := bx[p] - ax[p]
			dy := by[p] - ay[p]
			here := first[p] == band
			for t := s + 1; t < band_end; t += 1 {
				q := in_band[t]
				if ax[q] > bx[p] {
					break
				}
				if high[q] < low[p] || low[q] > high[p] || owner[p] == owner[q] || (!here && first[q] != band) {
					continue
				}
				d1 := dx * (ay[q] - ay[p]) - dy * (ax[q] - ax[p])
				d2 := dx * (by[q] - ay[p]) - dy * (bx[q] - ax[p])
				// Treat points on the line as one side to count segment-boundary crossings once.
				if (d1 > 0) == (d2 > 0) {
					continue
				}
				ex := bx[q] - ax[q]
				ey := by[q] - ay[q]
				d3 := ex * (ay[p] - ay[q]) - ey * (ax[p] - ax[q])
				d4 := ex * (by[p] - ay[q]) - ey * (bx[p] - ax[q])
				if (d3 > 0) == (d4 > 0) {
					continue
				}
				ep := &edges[owner[p]]
				eq := &edges[owner[q]]
				at := d3 / (d3 - d4)
				x := ax[p] + at * dx
				y := ay[p] + at * dy
				if ep.src == eq.src && fan(nodes, runs, ends, owner, p, q, x, y, ep.src, 1, 1) {
					continue
				}
				if ep.src == eq.dst && fan(nodes, runs, ends, owner, p, q, x, y, ep.src, 1, 2) {
					continue
				}
				if ep.dst == eq.src && fan(nodes, runs, ends, owner, p, q, x, y, ep.dst, 2, 1) {
					continue
				}
				if ep.dst == eq.dst && fan(nodes, runs, ends, owner, p, q, x, y, ep.dst, 2, 2) {
					continue
				}
				total += 1
			}
		}
	}
	return total
}

// Match Mermaid: groups crossed by edges inherit their parent's direction.
inherit_crossed_directions :: proc(nodes: []CNode, ends: [][2]int) {
	ancestors :: proc(nodes: []CNode, i: int) -> [dynamic]int {
		set := make([dynamic]int)
		for p := nodes[i].parent; p >= 0 && !contains(set[:], p); p = nodes[p].parent {
			append(&set, p)
		}
		return set
	}
	contains :: proc(set: []int, v: int) -> bool {
		for x in set {
			if x == v {
				return true
			}
		}
		return false
	}
	for end in ends {
		src := end[0]
		dst := end[1]
		if src < 0 || dst < 0 || src == dst {
			continue
		}
		a := ancestors(nodes, src)
		b := ancestors(nodes, dst)
		for g in a {
			if !contains(b[:], g) {
				nodes[g].dir = nil
			}
		}
		for g in b {
			if !contains(a[:], g) {
				nodes[g].dir = nil
			}
		}
	}
}

shift_layout :: proc(nodes: []CNode, edges: []CEdge, ox, oy: f64) {
	for &c in nodes {
		c.x += ox
		c.y += oy
	}
	for &e in edges {
		for k := 0; k < len(e.route); k += 3 {
			e.route[k] += ox
			e.route[k + 1] += oy
		}
		e.label_x += ox
		e.label_y += oy
	}
}

cnode :: proc(w, h: f64, parent := -1) -> CNode {
	return CNode{w = w, h = h, parent = parent, is_group = false, dir = nil, pad_x = 0, pad_top = 0, pad_bottom = 0, min_w = 0, seq = 0, span = 0, x = 0, y = 0}
}

@(private)
start_side :: proc(dir: Dir) -> Side {
	return dir == .TB ? .Top : dir == .BT ? .Bottom : dir == .LR ? .Left : .Right
}

@(private)
opposite :: proc(side: Side) -> Side {
	return Side((u8(side) + 2) & 3)
}

// Lays out a graph whose nodes may be nested in groups. Each group is laid out on its own,
// in its own direction, and then placed in its parent as a single box. An edge that crosses
// a group's border passes through a port on the side facing its other end.
compound_layout :: proc(nodes: []CNode, edges: []CEdge, root_dir: Dir, opt: Layered_Options) -> Compound_Result {
	n := len(nodes)
	// What the upstream's closures share.
	Laid :: struct {
		given:  [dynamic]f64,
		lnodes: []LNode,
		ledges: []LEdge,
		size:   Layered_Result,
	}
	Built :: struct {
		lnodes:  []LNode,
		ledges:  []LEdge,
		dummies: []int,
	}
	Compound :: struct {
		nodes:          []CNode,
		edges:          []CEdge,
		opt:            Layered_Options,
		root_dir:       Dir,
		level_of:       map[int]^Level,
		order:          [dynamic]^Level,
		children:       [][dynamic]int,
		depth:          []int,
		placed:         []bool,
		local:          []int,
		key:            []f64,
		keyed:          bool,
		// Whether the upstream's `farHint` is set, and what it reads.
		far_hint:       bool,
		ledge_of:       []int,
		flat_ledges:    []LEdge,
		last:           []int,
		ordered:        bool,
		laid:           map[int][dynamic]^Laid,
		total:          Compound_Result,
	}
	c := new(Compound)
	c.nodes = nodes
	c.edges = edges
	c.opt = opt
	c.root_dir = root_dir
	c.level_of = make(map[int]^Level)
	c.order = make([dynamic]^Level)
	make_level :: proc(c: ^Compound, id: int, dir: Dir) -> ^Level {
		level := new(Level)
		level.id = id
		level.dir = dir
		level.port_of = make(map[int]^Port_Edge)
		level.routes = make(map[int][dynamic]f64)
		c.level_of[id] = level
		return level
	}
	root := make_level(c, -1, root_dir)

	c.children = make([][dynamic]int, n)
	root_items := make([dynamic]int)
	for i in 0 ..< n {
		p := nodes[i].parent
		if p >= 0 && p < n && p != i && nodes[p].is_group {
			append(&c.children[p], i)
		} else {
			nodes[i].parent = -1
			append(&root_items, i)
		}
	}
	root.items = root_items
	append(&c.order, root)
	c.depth = make([]int, n)
	c.placed = make([]bool, n)
	descend :: proc(c: ^Compound, from: int) {
		nodes := c.nodes
		for q := from; q < len(c.order); q += 1 {
			level := c.order[q]
			for item in level.items {
				c.placed[item] = true
				c.depth[item] = level.id < 0 ? 0 : c.depth[level.id] + 1
				if nodes[item].is_group {
					child := make_level(c, item, nodes[item].dir.? or_else level.dir)
					child.items = c.children[item]
					append(&c.order, child)
				}
			}
		}
	}
	descend(c, 0)
	// Groups that contain each other are unreachable from the root; lift them out.
	for i in 0 ..< n {
		if c.placed[i] {
			continue
		}
		former := nodes[i].parent
		kept := make([dynamic]int)
		for ch in c.children[former] {
			if ch != i {
				append(&kept, ch)
			}
		}
		c.children[former] = kept
		nodes[i].parent = -1
		append(&root.items, i)
		c.placed[i] = true
		c.depth[i] = 0
		if nodes[i].is_group {
			from := len(c.order)
			child := make_level(c, i, nodes[i].dir.? or_else root_dir)
			child.items = c.children[i]
			append(&c.order, child)
			descend(c, from)
		}
	}
	order := c.order[:]
	depth := c.depth

	for q := len(order) - 1; q > 0; q -= 1 {
		level := order[q]
		seq := INF
		for item in level.items {
			if nodes[item].seq < seq {
				seq = nodes[item].seq
			}
		}
		if seq != INF {
			nodes[level.id].seq = seq
		}
	}
	for level in order {
		js_sort(level.items[:], proc(a, b: int, user: rawptr) -> f64 {
			nodes := (^[]CNode)(user)^
			return js_or(nodes[a].seq - nodes[b].seq, f64(a - b))
		}, &c.nodes)
	}

	// Every group border an edge crosses costs a port. Past the budget, an edge is drawn between
	// the groups that hold its ends, at the level they share.
	ports := 0
	for &e in edges {
		a := e.src
		b := e.dst
		crossed := 0
		for ; depth[a] > depth[b]; crossed += 1 {
			a = nodes[a].parent
		}
		for ; depth[b] > depth[a]; crossed += 1 {
			b = nodes[b].parent
		}
		for ; a != b && nodes[a].parent != nodes[b].parent; crossed += 2 {
			a = nodes[a].parent
			b = nodes[b].parent
		}
		if a == b {
			continue
		}
		if ports + crossed > MAX_PORTS {
			e.src = a
			e.dst = b
		} else {
			ports += crossed
		}
	}

	loops := make([dynamic]int)
	stray := make([dynamic]int)
	for ei in 0 ..< len(edges) {
		e := &edges[ei]
		e.route = make([dynamic]f64)
		if e.src == e.dst {
			append(&loops, ei)
			continue
		}
		a := e.src
		b := e.dst
		a_path := make([dynamic]int)
		b_path := make([dynamic]int)
		for depth[a] > depth[b] {
			append(&a_path, a)
			a = nodes[a].parent
		}
		for depth[b] > depth[a] {
			append(&b_path, b)
			b = nodes[b].parent
		}
		if a == b {
			append(&stray, ei)
			continue
		}
		for nodes[a].parent != nodes[b].parent {
			append(&a_path, a)
			append(&b_path, b)
			a = nodes[a].parent
			b = nodes[b].parent
		}
		append(&c.level_of[nodes[a].parent].edges, Level_Edge{e = ei, a = a, b = b})
		Path :: struct {
			path: []int,
			out:  bool,
		}
		for pair in ([2]Path{{a_path[:], true}, {b_path[:], false}}) {
			for inner in pair.path {
				level := c.level_of[nodes[inner].parent]
				port := new(Port_Edge)
				port^ = Port_Edge {
					e     = ei,
					inner = inner,
					out   = pair.out,
					side  = .Top,
					hint  = NAN,
					px    = 0,
					py    = 0,
					route = make([dynamic]f64),
				}
				append(&level.ports, port)
				level.port_of[ei * 2 + (pair.out ? 0 : 1)] = port
			}
		}
	}

	c.local = make([]int, n)
	endpoint_below :: proc(item: int, e: ^CEdge, out: bool) -> bool {
		return (out ? e.src : e.dst) != item
	}

	// The upstream's `farHint`: order outgoing ports at the group's last rank; break ties
	// using the next rank. Set (`c.far_hint`) once the flat layout has run.
	far_hint :: proc(c: ^Compound, level: ^Level, port: ^Port_Edge) -> f64 {
		le := c.ledge_of[port.e]
		if le < 0 || level.id < 0 || !port.out || port.side != opposite(start_side(level.dir)) {
			return NAN
		}
		points := c.flat_ledges[le].points[:]
		inside := c.key[c.edges[port.e].src]
		outside: f64 = 0
		for k := 0; k < len(points); k += 2 {
			if points[k] == f64(c.last[level.id]) {
				inside = points[k + 1]
			}
			if points[k] == f64(c.last[level.id] + 1) {
				outside = points[k + 1]
			}
		}
		return inside + outside * 1e-6
	}

	build :: proc(c: ^Compound, level: ^Level, sized: bool) -> Built {
		nodes := c.nodes
		edges := c.edges
		local := c.local
		vertical := level.dir == .TB || level.dir == .BT
		start := start_side(level.dir)
		lnodes := make([dynamic]LNode)
		ledges := make([dynamic]LEdge)
		for item, i in level.items {
			local[item] = i
			node := &nodes[item]
			ln := sized ? lnode(vertical ? node.w : node.h, vertical ? node.h : node.w) : lnode(0, 0)
			ln.span = node.is_group ? js_min(node.span, ln.w - 2 * node.pad_x) : node.span
			ln.key = c.keyed ? c.key[item] : NAN
			append(&lnodes, ln)
		}
		held :: proc(c: ^Compound, item: int, ei: int, out: bool) -> bool {
			return c.nodes[item].is_group && endpoint_below(item, &c.edges[ei], out)
		}
		offset :: proc(c: ^Compound, sized: bool, vertical: bool, item: int, ei: int, out: bool) -> f64 {
			if !sized || !c.nodes[item].is_group || !endpoint_below(item, &c.edges[ei], out) {
				return 0
			}
			port := c.level_of[item].port_of[ei * 2 + (out ? 0 : 1)]
			return vertical ? port.px - c.nodes[item].w / 2 : port.py - c.nodes[item].h / 2
		}
		for le in level.edges {
			e := &edges[le.e]
			edge := ledge(local[le.a], local[le.b], e.minlen)
			if sized {
				edge.label_w = vertical ? e.label_w : e.label_h
				edge.label_h = vertical ? e.label_h : e.label_w
				edge.tail_dx = offset(c, sized, vertical, le.a, le.e, true)
				edge.head_dx = offset(c, sized, vertical, le.b, le.e, false)
				edge.tail_fixed = held(c, le.a, le.e, true)
				edge.head_fixed = held(c, le.b, le.e, false)
			}
			append(&ledges, edge)
		}
		dummies := make([]int, len(level.ports))
		for &d in dummies {
			d = -1
		}
		for port, i in level.ports {
			if port.side == start || port.side == opposite(start) {
				d := len(lnodes)
				ln := lnode(0, 0, port.side == start ? .Start_Port : .End_Port)
				ln.key = c.keyed ? c.key[port.out ? edges[port.e].dst : edges[port.e].src] : NAN
				ln.hint = math.is_nan(port.hint) && c.keyed && c.far_hint ? far_hint(c, level, port) : port.hint
				append(&lnodes, ln)
				dummies[i] = d
				edge := port.out ? ledge(local[port.inner], d) : ledge(d, local[port.inner])
				if port.out {
					edge.tail_dx = offset(c, sized, vertical, port.inner, port.e, true)
					edge.tail_fixed = held(c, port.inner, port.e, true)
				} else {
					edge.head_dx = offset(c, sized, vertical, port.inner, port.e, false)
					edge.head_fixed = held(c, port.inner, port.e, false)
				}
				append(&ledges, edge)
			} else {
				lnodes[local[port.inner]].pin = port.side == .Top || port.side == .Left ? -1 : 1
			}
		}
		return {lnodes = lnodes[:], ledges = ledges[:], dummies = dummies}
	}

	c.ordered = ports > 1 && ports <= MAX_ORDERED_PORTS && len(edges) <= MAX_ORDERED_EDGES

	// Use a flat layout to coordinate node and port order across groups.
	c.key = make([]f64, n)
	for &k in c.key {
		k = NAN
	}
	c.keyed = false
	flat_crossings := 0
	c.far_hint = false
	flat := len(order) > 1 && c.ordered
	for level in order {
		if level.dir != root_dir {
			flat = false
		}
	}
	if flat {
		vertical := root_dir == .TB || root_dir == .BT
		leaf := make([]int, n)
		group := make([]int, n)
		for i in 0 ..< n {
			leaf[i] = -1
			group[i] = -1
		}
		lnodes := make([dynamic]LNode)
		of := make([dynamic]int)
		parent := make([dynamic]int)
		for i in 0 ..< n {
			if !nodes[i].is_group {
				continue
			}
			group[i] = len(parent)
			append(&parent, -1)
		}
		for i in 0 ..< n {
			p := nodes[i].parent
			if nodes[i].is_group {
				parent[group[i]] = p >= 0 ? group[p] : -1
			} else {
				leaf[i] = len(lnodes)
				append(&lnodes, lnode(vertical ? nodes[i].w : nodes[i].h, vertical ? nodes[i].h : nodes[i].w))
				append(&of, p >= 0 ? group[p] : -1)
			}
		}
		ledges := make([dynamic]LEdge)
		c.ledge_of = make([]int, len(edges))
		for &l in c.ledge_of {
			l = -1
		}
		for &e, ei in edges {
			if e.src == e.dst || leaf[e.src] < 0 || leaf[e.dst] < 0 {
				continue
			}
			c.ledge_of[ei] = len(ledges)
			append(&ledges, ledge(leaf[e.src], leaf[e.dst], e.minlen, vertical ? e.label_w : e.label_h, vertical ? e.label_h : e.label_w))
		}
		flat_opt := opt
		flat_opt.groups = Layered_Groups{of[:], parent[:]}
		flat_opt.order_only = true
		flat_layout := layered(lnodes[:], ledges[:], flat_opt)
		flat_crossings = min(flat_layout.crossings, flat_layout.declared)
		sum := make([]f64, n)
		count := make([]int, n)
		// Last rank occupied by each group.
		c.last = make([]int, n)
		for &l in c.last {
			l = -1
		}
		for i in 0 ..< n {
			if leaf[i] < 0 {
				continue
			}
			c.key[i] = lnodes[leaf[i]].x
			for p := nodes[i].parent; p >= 0; p = nodes[p].parent {
				sum[p] += c.key[i]
				count[p] += 1
				c.last[p] = max(c.last[p], lnodes[leaf[i]].rank)
			}
		}
		for i in 0 ..< n {
			if count[i] > 0 {
				c.key[i] = sum[i] / f64(count[i])
			}
		}
		c.flat_ledges = ledges[:]
		c.far_hint = true
	}

	// Reuse unchanged levels across layout attempts.
	c.laid = make(map[int][dynamic]^Laid)
	lay_out :: proc(c: ^Compound, level: ^Level, lnodes: []LNode, ledges: []LEdge) -> ^Laid {
		if !c.ordered {
			done := new(Laid)
			done.lnodes = lnodes
			done.ledges = ledges
			done.size = layered(lnodes, ledges, c.opt)
			return done
		}
		given := make([dynamic]f64)
		for ln in lnodes {
			append(&given, ln.w, ln.h, f64(u8(ln.kind)), ln.pin, ln.hint, ln.key, ln.span)
		}
		for le in ledges {
			append(&given, f64(le.tail), f64(le.head), le.minlen, le.label_w, le.label_h, le.tail_dx, le.head_dx, le.tail_fixed ? 1.0 : 0.0, le.head_fixed ? 1.0 : 0.0)
		}
		past := c.laid[level.id] or_else make([dynamic]^Laid)
		for p in past {
			same := len(p.given) == len(given)
			for i := 0; same && i < len(given); i += 1 {
				same = object_is(p.given[i], given[i])
			}
			if same {
				return p
			}
		}
		done := new(Laid)
		done.given = given
		done.lnodes = lnodes
		done.ledges = ledges
		done.size = layered(lnodes, ledges, c.opt)
		append(&past, done)
		c.laid[level.id] = past
		return done
	}

	// The upstream's `place` closure.
	place :: proc(c: ^Compound) {
		nodes := c.nodes
		edges := c.edges
		order := c.order[:]
		// Rank parents first to determine which group sides edges cross.
		for level in order {
			for port in level.ports {
				if nodes[port.inner].is_group && endpoint_below(port.inner, &edges[port.e], port.out) {
					c.level_of[port.inner].port_of[port.e * 2 + (port.out ? 0 : 1)].side = port.side
				}
			}
			if len(level.edges) == 0 {
				continue
			}
			needed := false
			for le in level.edges {
				e := &edges[le.e]
				if (nodes[le.a].is_group && e.src != le.a) || (nodes[le.b].is_group && e.dst != le.b) {
					needed = true
				}
			}
			if !needed {
				continue
			}
			built := build(c, level, false)
			orient(built.lnodes, built.ledges)
			rank(built.lnodes, built.ledges, 1)
			start := start_side(level.dir)
			for le, i in level.edges {
				e := &edges[le.e]
				a_above := !built.ledges[i].reversed
				if nodes[le.a].is_group && e.src != le.a {
					c.level_of[le.a].port_of[le.e * 2].side = a_above ? opposite(start) : start
				}
				if nodes[le.b].is_group && e.dst != le.b {
					c.level_of[le.b].port_of[le.e * 2 + 1].side = a_above ? start : opposite(start)
				}
			}
		}

		// Lay out children first so their sizes are known.
		for q := len(order) - 1; q >= 0; q -= 1 {
			level := order[q]
			group: ^CNode = level.id >= 0 ? &nodes[level.id] : nil
			vertical := level.dir == .TB || level.dir == .BT
			flip := level.dir == .BT || level.dir == .RL
			built := build(c, level, true)
			laid := lay_out(c, level, built.lnodes, built.ledges)
			lnodes := laid.lnodes
			ledges := laid.ledges
			size := laid.size
			dummies := built.dummies
			content_w := vertical ? size.width : size.height
			content_h := vertical ? size.height : size.width
			pad_x := group != nil ? group.pad_x : 0
			pad_top := group != nil ? group.pad_top : 0
			box_w := js_max(content_w + 2 * pad_x, group != nil ? group.min_w : 0)
			box_h := content_h + pad_top + (group != nil ? group.pad_bottom : 0)
			off_x := (box_w - content_w) / 2
			off_y := pad_top
			Transform :: struct {
				off_x, off_y: f64,
				vertical:     bool,
				flip:         bool,
				height:       f64,
				axis:         f64,
			}
			tf := Transform{off_x, off_y, vertical, flip, size.height, vertical ? 0 : 1}
			tx :: proc(t: ^Transform, lx, ly: f64) -> f64 {
				return t.off_x + (t.vertical ? lx : t.flip ? t.height - ly : ly)
			}
			ty :: proc(t: ^Transform, lx, ly: f64) -> f64 {
				return t.off_y + (t.vertical ? (t.flip ? t.height - ly : ly) : lx)
			}
			convert :: proc(t: ^Transform, points: []f64) -> [dynamic]f64 {
				out := make([dynamic]f64)
				for i := 0; i < len(points); i += 2 {
					append(&out, tx(t, points[i], points[i + 1]), ty(t, points[i], points[i + 1]), t.axis)
				}
				return out
			}
			axis := tf.axis

			for item, i in level.items {
				nodes[item].x = tx(&tf, lnodes[i].x, lnodes[i].y)
				nodes[item].y = ty(&tf, lnodes[i].x, lnodes[i].y)
			}
			for le, i in level.edges {
				edge := &ledges[i]
				level.routes[le.e] = convert(&tf, edge.points[:])
				e := &edges[le.e]
				if e.label_w > 0 {
					e.label_x = tx(&tf, edge.label_x, edge.label_y)
					e.label_y = ty(&tf, edge.label_x, edge.label_y)
				}
			}
			k := len(level.edges)
			for port, i in level.ports {
				item := &nodes[port.inner]
				if dummies[i] >= 0 {
					route := convert(&tf, ledges[k].points[:])
					k += 1
					at := port.out ? len(route) - 3 : 0
					bx := route[at]
					by := route[at + 1]
					if port.side == .Top {
						by = 0
					} else if port.side == .Bottom {
						by = box_h
					} else if port.side == .Left {
						bx = 0
					} else {
						bx = box_w
					}
					if port.out {
						append(&route, bx, by, axis)
					} else {
						inject_at(&route, 0, bx, by, axis)
					}
					port.px = bx
					port.py = by
					port.route = route
					continue
				}
				ix := item.x
				iy := item.y
				if item.is_group && endpoint_below(port.inner, &edges[port.e], port.out) {
					inner := c.level_of[port.inner].port_of[port.e * 2 + (port.out ? 0 : 1)]
					ix += inner.px - item.w / 2
					iy += inner.py - item.h / 2
				} else if port.side == .Top {
					iy -= item.h / 2
				} else if port.side == .Bottom {
					iy += item.h / 2
				} else if port.side == .Left {
					ix -= item.w / 2
				} else {
					ix += item.w / 2
				}
				bx := ix
				by := iy
				if port.side == .Top {
					by = 0
				} else if port.side == .Bottom {
					by = box_h
				} else if port.side == .Left {
					bx = 0
				} else {
					bx = box_w
				}
				a: f64 = port.side == .Top || port.side == .Bottom ? 0 : 1
				port.px = bx
				port.py = by
				route := make([dynamic]f64)
				if port.out {
					append(&route, ix, iy, a, bx, by, a)
				} else {
					append(&route, bx, by, a, ix, iy, a)
				}
				port.route = route
			}

			if group != nil {
				group.w = box_w
				group.h = box_h
			} else {
				c.total = {width = box_w, height = box_h}
			}
		}

		for level in order {
			ox := level.x
			oy := level.y
			for item in level.items {
				node := &nodes[item]
				node.x += ox
				node.y += oy
				if node.is_group {
					child := c.level_of[item]
					child.x = node.x - node.w / 2
					child.y = node.y - node.h / 2
				}
			}
		}

		append_route :: proc(route: ^[dynamic]f64, part: []f64, ox, oy: f64) {
			for i := 0; i < len(part); i += 3 {
				x := part[i] + ox
				y := part[i + 1] + oy
				l := len(route)
				if l >= 3 && abs(route[l - 3] - x) < 0.01 && abs(route[l - 2] - y) < 0.01 {
					continue
				}
				append(route, x, y, part[i + 2])
			}
		}

		for level in order {
			for le in level.edges {
				e := &edges[le.e]
				route := make([dynamic]f64)
				outward := make([dynamic]^Level)
				for item := e.src; nodes[item].parent != level.id; item = nodes[item].parent {
					append(&outward, c.level_of[nodes[item].parent])
				}
				for lv in outward {
					append_route(&route, lv.port_of[le.e * 2].route[:], lv.x, lv.y)
				}
				append_route(&route, level.routes[le.e][:], level.x, level.y)
				inward := make([dynamic]^Level)
				for item := e.dst; nodes[item].parent != level.id; item = nodes[item].parent {
					append(&inward, c.level_of[nodes[item].parent])
				}
				for i := len(inward) - 1; i >= 0; i -= 1 {
					append_route(&route, inward[i].port_of[le.e * 2 + 1].route[:], inward[i].x, inward[i].y)
				}
				e.route = route
				if e.label_w > 0 {
					e.label_x += level.x
					e.label_y += level.y
				}
			}
		}
	}
	// The flat layout ignores group boxes, so independent ordering may yield fewer crossings.
	style := style_of(opt)
	c.keyed = flat
	place(c)
	crossings := -1
	if flat {
		crossings = route_crossings(nodes, edges, style)
		if f64(crossings) > f64(flat_crossings) * FLAT_SLACK + FLAT_SPARE {
			first := snapshot(nodes, edges, order, c.total)
			c.keyed = false
			place(c)
			own := route_crossings(nodes, edges, style)
			if own >= crossings {
				c.keyed = true
				c.total = restore(first, nodes, edges, order)
			} else {
				crossings = own
			}
		}
	}

	// Refine port order using routes outside each group. Skip this if independent ordering won;
	// it rarely helps enough to justify another layout.
	if c.keyed == flat && c.ordered {
		again := false
		for level in order {
			if level.id < 0 {
				continue
			}
			box := &nodes[level.id]
			vertical := level.dir == .TB || level.dir == .BT
			end := opposite(start_side(level.dir))
			seen := make([dynamic][2]f64)
			for port in level.ports {
				if port.side != end {
					continue
				}
				// Skip the straight run out of the port to find where the edge turns.
				route := edges[port.e].route[:]
				bx := level.x + port.px
				by := level.y + port.py
				at := -1
				for k := 0; k < len(route) && (at < 0 || port.out); k += 3 {
					if abs(route[k] - bx) < 0.01 && abs(route[k + 1] - by) < 0.01 {
						at = k
					}
				}
				if at < 0 {
					continue
				}
				a := vertical ? 0 : 1
				next := port.out ? at + 3 : at - 3
				for next >= 0 && next < len(route) && abs(route[next + a] - route[at + a]) < IN_LINE {
					next += port.out ? 3 : -3
				}
				if next < 0 || next >= len(route) {
					continue
				}
				port.hint = route[next + a] - (vertical ? box.x - box.w / 2 : box.y - box.h / 2)
				append(&seen, [2]f64{vertical ? port.px : port.py, port.hint})
			}
			js_sort(seen[:], proc(p, q: [2]f64, _: rawptr) -> f64 {
				return p[0] - q[0]
			}, nil)
			for i := 1; i < len(seen); i += 1 {
				if seen[i - 1][1] > seen[i][1] {
					again = true
				}
			}
		}
		if again {
			before := crossings >= 0 ? crossings : route_crossings(nodes, edges, style)
			if before > 0 {
				first := snapshot(nodes, edges, order, c.total)
				place(c)
				if route_crossings(nodes, edges, style) >= before {
					c.total = restore(first, nodes, edges, order)
				}
			}
		}
	}

	for ei in stray {
		e := &edges[ei]
		a := &nodes[e.src]
		b := &nodes[e.dst]
		route := make([dynamic]f64)
		append(&route, a.x, a.y, 0, b.x, b.y, 0)
		e.route = route
		e.label_x = (a.x + b.x) / 2
		e.label_y = (a.y + b.y) / 2
	}
	for ei in loops {
		e := &edges[ei]
		node := &nodes[e.src]
		e.label_x = node.x + node.w / 2 + 28 + e.label_w / 2
		e.label_y = node.y
	}

	return c.total
}
