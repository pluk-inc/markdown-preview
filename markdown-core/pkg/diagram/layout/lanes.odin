// Port of src/layout/lanes.ts.
package diagram_layout

// Layout for swimlanes. Every top-level group is a lane: a band that runs the length of the
// diagram along the flow. Ranks are shared by all lanes, so a step sits level with the steps
// that happen at the same time in other lanes, and each node stays inside its own lane.

@(private = "file")
LANE_HEAD :: 34.0
@(private = "file")
LANE_PAD :: 24.0
@(private = "file")
SWEEPS :: 8
@(private = "file")
LANE_MAX_DUMMIES :: 20000
@(private = "file")
MAX_HOPS :: 10000
@(private = "file")
ROUTE_BUDGET :: 2000000.0
// Parallel lines closer than this are drawn as one.
@(private = "file")
NEAR :: 4.0
@(private = "file")
ROUNDS :: 3
@(private = "file")
RELAY :: 8.0
@(private = "file")
TURN :: 20.0
// The room a lane keeps beside a handoff along its margin, and how much of it is between the
// handoff and the lane's items.
@(private = "file")
MARGIN :: 20.0
@(private = "file")
LEG :: 14.0
@(private = "file")
CLOSE :: 3.0

// What the upstream's closures share: the state of `laneLayout` that `place` reads.
@(private = "file")
Lanes :: struct {
	nodes:      []CNode,
	edges:      []CEdge,
	opt:        Layered_Options,
	sideways:   bool,
	flipped:    bool,
	lanes:      [dynamic]int,
	lane_count: int,
	lane_slot:  []int,
	lane_pads:  []f64,
	end_pad:    f64,
	item_of:    []int,
	real:       [dynamic]int,
	lnodes:     []LNode,
	ledges:     [dynamic]LEdge,
	edge_of:    [dynamic]int,
	step:       int,
	m:          int,
	item_lane:  []int,
}

@(private = "file")
Placed :: struct {
	width:   f64,
	height:  f64,
	routed:  []u8,
	margins: []u8,
	work:    f64,
}

// `Math.sign`: NaN for NaN, and a zero keeps its sign.
@(private = "file")
js_sign :: proc "contextless" (x: f64) -> f64 {
	if x != x || x == 0 {
		return x
	}
	return x > 0 ? 1 : -1
}

// The upstream's `lanePad = LANE_PAD`.
lane_layout :: proc(nodes: []CNode, edges: []CEdge, dir: Dir, opt: Layered_Options, lane_pad: f64 = LANE_PAD) -> Compound_Result {
	n := len(nodes)
	if n == 0 {
		return {width = 0, height = 0}
	}
	s := Lanes {
		nodes    = nodes,
		edges    = edges,
		opt      = opt,
		sideways = dir == .LR || dir == .RL,
		flipped  = dir == .BT || dir == .RL,
	}

	// Lanes in the order they were written. The graph lists groups last-declared first.
	s.lanes = make([dynamic]int)
	for i := n - 1; i >= 0; i -= 1 {
		if nodes[i].parent < 0 && nodes[i].is_group {
			append(&s.lanes, i)
		}
	}
	s.lane_count = max(1, len(s.lanes))
	s.lane_slot = make([]int, n)
	for &v in s.lane_slot {
		v = -1
	}
	for id, k in s.lanes {
		s.lane_slot[id] = k
	}
	has_child := make([]bool, n)
	for i in 0 ..< n {
		if nodes[i].parent >= 0 {
			has_child[nodes[i].parent] = true
		}
	}
	// Room a lane keeps around its items, so that the groups drawn around them stay inside it.
	s.lane_pads = make([]f64, s.lane_count)
	for &v in s.lane_pads {
		v = lane_pad
	}
	s.end_pad = lane_pad
	lane_of :: proc(s: ^Lanes, lane_pad: f64, i: int) -> int {
		nodes := s.nodes
		t := i
		room := lane_pad
		for hops := 0; nodes[t].parent >= 0 && hops < MAX_HOPS; hops += 1 {
			t = nodes[t].parent
			if s.lane_slot[t] < 0 {
				room += js_max(js_max(nodes[t].pad_x, nodes[t].pad_top), nodes[t].pad_bottom)
			}
		}
		lane := max(0, s.lane_slot[t])
		if room > s.lane_pads[lane] {
			s.lane_pads[lane] = room
		}
		if room > s.end_pad {
			s.end_pad = room
		}
		return lane
	}

	// What gets ranked and placed: nodes, and groups that are empty and so act as nodes.
	s.item_of = make([]int, n)
	for &v in s.item_of {
		v = -1
	}
	s.real = make([dynamic]int)
	for i in 0 ..< n {
		if s.lane_slot[i] >= 0 {
			continue
		}
		if !nodes[i].is_group || !has_child[i] {
			s.item_of[i] = len(s.real)
			append(&s.real, i)
		}
	}
	along :: proc(sideways: bool, c: CNode) -> f64 {
		return sideways ? c.w : c.h
	}
	cross :: proc(sideways: bool, c: CNode) -> f64 {
		return sideways ? c.h : c.w
	}

	s.lnodes = make([]LNode, len(s.real))
	for i, k in s.real {
		s.lnodes[k] = lnode(cross(s.sideways, nodes[i]), along(s.sideways, nodes[i]))
	}
	s.ledges = make([dynamic]LEdge)
	s.edge_of = make([dynamic]int)
	s.step = 1
	{
		seen := make(map[int]bool)
		for ei in 0 ..< len(edges) {
			e := edges[ei]
			a := s.item_of[e.src]
			b := s.item_of[e.dst]
			if a < 0 || b < 0 || a == b {
				continue
			}
			key := min(a, b) * len(s.real) + max(a, b)
			if e.label_w > 0 || key in seen {
				s.step = 2
			}
			seen[key] = true
			append(&s.ledges, ledge(a, b, e.minlen, s.sideways ? e.label_h : e.label_w, s.sideways ? e.label_w : e.label_h))
			append(&s.edge_of, ei)
		}
	}
	orient(s.lnodes, s.ledges[:])
	rank(s.lnodes, s.ledges[:], s.step)

	s.m = len(s.ledges)
	s.item_lane = make([]int, len(s.real))
	for i, k in s.real {
		s.item_lane[k] = lane_of(&s, lane_pad, i)
	}

	plain := make([]u8, s.m)
	margins := make([]u8, s.lane_count)
	placed := place(&s, plain, margins)
	// A handoff that was given a simple route needs no room kept for it through the ranks it
	// passes, so the lanes are laid out again without it. A handoff that then loses its route
	// goes back to the ranked one. Routing is most of the work, so a large graph is laid out once.
	for round := 0; round < ROUNDS && placed.work <= ROUTE_BUDGET / RELAY; round += 1 {
		next := placed.routed
		if round != 0 {
			next = make([]u8, s.m)
			for on, k in plain {
				next[k] = on & placed.routed[k]
			}
		}
		same := true
		for on, k in next {
			if on != plain[k] {
				same = false
				break
			}
		}
		if same {
			for on, k in placed.margins {
				if on != margins[k] {
					same = false
					break
				}
			}
		}
		if same {
			break
		}
		plain = next
		margins = placed.margins
		placed = place(&s, plain, margins)
	}
	for on, k in plain {
		if on != 0 && placed.routed[k] == 0 {
			placed = place(&s, make([]u8, s.m), make([]u8, s.lane_count))
			break
		}
	}
	return {width = placed.width, height = placed.height}
}

// The state of one `place`: the arrays its closures read.
@(private = "file")
Place :: struct {
	s:          ^Lanes,
	RANK:       []int,
	LANE:       []int,
	SIZE:       []f64,
	DEPTH:      []f64,
	DUMMY:      []bool,
	key:        []f64,
	pos:        []f64,
	pad:        []f64,
	lane_start: []f64,
	C:          []f64,
	want:       []f64,
	band_start: []f64,
	band_end:   []f64,
}

@(private = "file")
settle :: proc(p: ^Place, row: []int) {
	js_sort(row, proc(a, b: int, user: rawptr) -> f64 {
		p := (^Place)(user)
		return js_or(js_or(f64(p.LANE[a] - p.LANE[b]), p.key[a] - p.key[b]), f64(a - b))
	}, p)
	for k in 0 ..< len(row) {
		p.pos[row[k]] = f64(k)
	}
}

@(private = "file")
gap :: proc(p: ^Place, a, b: int) -> f64 {
	return p.DUMMY[a] || p.DUMMY[b] ? p.s.opt.edge_sep : p.s.opt.node_sep
}

// The items of one rank that share a lane sit side by side as a run: the end of the run that
// starts at `from`.
@(private = "file")
run_end :: proc(p: ^Place, row: []int, from: int) -> int {
	to := from
	for to + 1 < len(row) && p.LANE[row[to + 1]] == p.LANE[row[from]] {
		to += 1
	}
	return to
}

@(private = "file")
run_size :: proc(p: ^Place, row: []int, from, to: int) -> f64 {
	size := p.SIZE[row[from]]
	for k in from ..< to {
		size += gap(p, row[k], row[k + 1]) + p.SIZE[row[k + 1]]
	}
	return size
}

@(private = "file")
center :: proc(p: ^Place, row: []int, from, to: int) {
	lane := p.LANE[row[from]]
	at := (p.lane_start[lane] + p.pad[lane] + (p.lane_start[lane + 1] - p.pad[lane]) - run_size(p, row, from, to)) / 2
	for k := from; k <= to; k += 1 {
		p.C[row[k]] = at + p.SIZE[row[k]] / 2
		if k < to {
			at += p.SIZE[row[k]] + gap(p, row[k], row[k + 1])
		}
	}
}

@(private = "file")
align :: proc(p: ^Place, row: []int, from, to: int) {
	lane := p.LANE[row[from]]
	floor := p.lane_start[lane] + p.pad[lane]
	for k := from; k <= to; k += 1 {
		i := row[k]
		p.C[i] = js_max(p.want[i], floor + p.SIZE[i] / 2)
		if k < to {
			floor = p.C[i] + p.SIZE[i] / 2 + gap(p, i, row[k + 1])
		}
	}
	ceil := p.lane_start[lane + 1] - p.pad[lane]
	for k := to; k >= from; k -= 1 {
		i := row[k]
		p.C[i] = js_min(p.C[i], ceil - p.SIZE[i] / 2)
		if k > from {
			ceil = p.C[i] - p.SIZE[i] / 2 - gap(p, row[k - 1], i)
		}
	}
}

// Lays the ranked items out and routes the relations. A plain relation is a handoff that takes
// a simple route of its own, and so keeps no room through the ranks it passes.
@(private = "file")
place :: proc(s: ^Lanes, plain: []u8, margins: []u8) -> Placed {
	nodes := s.nodes
	edges := s.edges
	opt := s.opt
	real := s.real[:]
	lnodes := s.lnodes
	ledges := s.ledges[:]
	m := s.m
	step := s.step
	lane_count := s.lane_count
	sideways := s.sideways
	p := Place {
		s = s,
	}
	p.pad = make([]f64, lane_count)
	for room, lane in s.lane_pads {
		p.pad[lane] = margins[lane] != 0 ? js_max(room, MARGIN) : room
	}
	pad := p.pad
	used := make([]u8, lane_count)
	// Items: the real ones, then a dummy for every rank an edge passes through.
	dummies := 0
	span := make([]int, m)
	for k in 0 ..< m {
		span[k] = abs(lnodes[ledges[k].head].rank - lnodes[ledges[k].tail].rank)
		if plain[k] == 0 {
			dummies += span[k] - 1
		}
	}
	direct := dummies > LANE_MAX_DUMMIES
	total := len(real) + (direct ? 0 : dummies)
	p.RANK = make([]int, total)
	p.LANE = make([]int, total)
	p.SIZE = make([]f64, total)
	p.DEPTH = make([]f64, total)
	p.DUMMY = make([]bool, total)
	RANK, LANE, SIZE, DEPTH, DUMMY := p.RANK, p.LANE, p.SIZE, p.DEPTH, p.DUMMY
	max_rank := 0
	for k in 0 ..< len(real) {
		RANK[k] = lnodes[k].rank
		LANE[k] = s.item_lane[k]
		SIZE[k] = lnodes[k].w
		DEPTH[k] = lnodes[k].h
		if RANK[k] > max_rank {
			max_rank = RANK[k]
		}
	}
	first_dummy := make([]int, m)
	label_item := make([]int, m)
	for k in 0 ..< m {
		first_dummy[k] = -1
		label_item[k] = -1
	}
	links := make([dynamic]int)
	{
		next := len(real)
		for k in 0 ..< m {
			e := ledges[k]
			a := e.reversed ? e.head : e.tail
			b := e.reversed ? e.tail : e.head
			if direct || span[k] < 2 || plain[k] != 0 {
				append(&links, a, b)
				continue
			}
			ra := RANK[a]
			rb := RANK[b]
			label_rank := -1
			if e.label_w > 0 {
				label_rank = ra + ((rb - ra) >> 1)
				if step == 2 && (label_rank & 1) == 0 {
					label_rank -= 1
				}
			}
			first_dummy[k] = next
			prev := a
			for r := ra + 1; r < rb; r += 1 {
				d := next
				next += 1
				RANK[d] = r
				// The edge crosses from its first lane to its last one evenly along the way.
				LANE[d] = LANE[a] + js_to_int32(js_round(f64((LANE[b] - LANE[a]) * (r - ra)) / f64(rb - ra)))
				DUMMY[d] = true
				if r == label_rank {
					SIZE[d] = e.label_w
					DEPTH[d] = e.label_h
					label_item[k] = d
				}
				append(&links, prev, d)
				prev = d
			}
			append(&links, prev, b)
		}
	}

	up_start := make([]int, total + 1)
	down_start := make([]int, total + 1)
	for k := 0; k < len(links); k += 2 {
		down_start[links[k] + 1] += 1
		up_start[links[k + 1] + 1] += 1
	}
	for i in 0 ..< total {
		up_start[i + 1] += up_start[i]
		down_start[i + 1] += down_start[i]
	}
	up := make([]int, len(links) / 2)
	down := make([]int, len(links) / 2)
	{
		uf := make([]int, total)
		df := make([]int, total)
		copy(uf, up_start[:total])
		copy(df, down_start[:total])
		for k := 0; k < len(links); k += 2 {
			down[df[links[k]]] = links[k + 1]
			df[links[k]] += 1
			up[uf[links[k + 1]]] = links[k]
			uf[links[k + 1]] += 1
		}
	}

	// Order within each rank: by lane first, then by where the item's neighbours sit.
	rows := make([][dynamic]int, max_rank + 1)
	for i in 0 ..< total {
		append(&rows[RANK[i]], i)
	}
	p.pos = make([]f64, total)
	p.key = make([]f64, total)
	pos, key := p.pos, p.key
	for row in rows {
		for k in 0 ..< len(row) {
			key[row[k]] = f64(k)
		}
		settle(&p, row[:])
	}
	for sweep := 0; sweep < SWEEPS && max_rank > 0; sweep += 1 {
		downward := (sweep & 1) == 0
		for r in 1 ..= max_rank {
			row := rows[downward ? r : max_rank - r][:]
			start := downward ? up_start : down_start
			list := downward ? up : down
			for i in row {
				sum: f64 = 0
				count := start[i + 1] - start[i]
				for k in start[i] ..< start[i + 1] {
					sum += pos[list[k]]
				}
				key[i] = count > 0 ? sum / f64(count) : pos[i]
			}
			settle(&p, row)
		}
	}

	// Lane breadth: enough for its fullest rank, and for its title.
	breadth := make([]f64, lane_count)
	head: f64 = len(s.lanes) > 0 ? LANE_HEAD : 0
	for k in 0 ..< len(s.lanes) {
		lane := nodes[s.lanes[k]]
		breadth[k] = js_max(0, lane.min_w - 2 * pad[k])
		if lane.pad_top > head {
			head = lane.pad_top
		}
	}
	for row in rows {
		for from := 0; from < len(row); {
			to := run_end(&p, row[:], from)
			size := run_size(&p, row[:], from, to)
			if size > breadth[LANE[row[from]]] {
				breadth[LANE[row[from]]] = size
			}
			from = to + 1
		}
	}
	p.lane_start = make([]f64, lane_count + 1)
	lane_start := p.lane_start
	for k in 0 ..< lane_count {
		lane_start[k + 1] = lane_start[k] + breadth[k] + 2 * pad[k]
	}

	// Across the flow: each lane's items start centered, then line up with their neighbours in
	// the same lane as far as the lane and the items beside them allow.
	p.C = make([]f64, total)
	p.want = make([]f64, total)
	C, want := p.C, p.want
	for row in rows {
		for from := 0; from < len(row); {
			to := run_end(&p, row[:], from)
			center(&p, row[:], from, to)
			from = to + 1
		}
	}
	for pass := 0; pass < 4 && max_rank > 0; pass += 1 {
		downward := (pass & 1) == 0
		for r in 1 ..= max_rank {
			row := rows[downward ? r : max_rank - r][:]
			start := downward ? up_start : down_start
			list := downward ? up : down
			for i in row {
				sum: f64 = 0
				count := 0
				for k in start[i] ..< start[i + 1] {
					if LANE[list[k]] != LANE[i] {
						continue
					}
					sum += C[list[k]]
					count += 1
				}
				want[i] = count > 0 ? sum / f64(count) : C[i]
			}
			for from := 0; from < len(row); {
				to := run_end(&p, row, from)
				align(&p, row, from, to)
				from = to + 1
			}
		}
	}

	// Along the flow: one band per rank, after the lane titles.
	p.band_start = make([]f64, max_rank + 1)
	p.band_end = make([]f64, max_rank + 1)
	band_start, band_end := p.band_start, p.band_end
	// The room after a rank is for the relations that turn there or are only as long as they
	// were asked to be. Where just plain handoffs and straight lines pass, the ranks close up,
	// as far as the label of a handoff between them leaves it a line to sit on.
	sep := make([]f64, max_rank + 1)
	for &v in sep {
		v = opt.rank_sep / f64(step)
	}
	any_plain := false
	for on in plain {
		if on == 1 {
			any_plain = true
			break
		}
	}
	if any_plain {
		full := opt.rank_sep / f64(step)
		for &v in sep {
			v = full / CLOSE
		}
		for k in 0 ..< m {
			e := ledges[k]
			a := e.reversed ? e.head : e.tail
			b := e.reversed ? e.tail : e.head
			if plain[k] != 0 {
				if e.label_h <= 0 || span[k] > step {
					continue
				}
				room := js_min(full, (e.label_h + 2 * TURN - js_min(DEPTH[a], DEPTH[b]) / 2) / f64(span[k]))
				for r := RANK[a]; r < RANK[b]; r += 1 {
					if room > sep[r] {
						sep[r] = room
					}
				}
				continue
			}
			d0 := first_dummy[k]
			if d0 < 0 || f64(span[k]) <= f64(step) * e.minlen {
				for r := RANK[a]; r < RANK[b]; r += 1 {
					sep[r] = full
				}
				continue
			}
			for d := d0 - 1; d < d0 + span[k] - 1; d += 1 {
				u := d < d0 ? a : d
				v := d + 1 < d0 + span[k] - 1 ? d + 1 : b
				if LANE[u] != LANE[v] || abs(C[u] - C[v]) >= 0.5 {
					sep[RANK[u]] = full
				}
			}
		}
	}
	at := head + s.end_pad
	for r in 0 ..= max_rank {
		depth: f64 = 0
		for i in rows[r] {
			if DEPTH[i] > depth {
				depth = DEPTH[i]
			}
		}
		band_start[r] = at
		band_end[r] = at + depth
		at += depth + (r == max_rank ? 0 : sep[r])
	}
	length := at + s.end_pad
	breadth_total := lane_start[lane_count]
	flip :: proc(s: ^Lanes, head, length, a: f64) -> f64 {
		return s.flipped ? head + length - a : a
	}
	px :: proc(s: ^Lanes, head, length, c, a: f64) -> f64 {
		return s.sideways ? flip(s, head, length, a) : c
	}
	py :: proc(s: ^Lanes, head, length, c, a: f64) -> f64 {
		return s.sideways ? c : flip(s, head, length, a)
	}
	axis: f64 = sideways ? 1 : 0

	for k in 0 ..< len(real) {
		node := &nodes[real[k]]
		a := (band_start[RANK[k]] + band_end[RANK[k]]) / 2
		node.x = px(s, head, length, C[k], a)
		node.y = py(s, head, length, C[k], a)
	}
	for k in 0 ..< len(s.lanes) {
		lane := &nodes[s.lanes[k]]
		c := (lane_start[k] + lane_start[k + 1]) / 2
		size := lane_start[k + 1] - lane_start[k]
		lane.x = sideways ? length / 2 : c
		lane.y = sideways ? c : length / 2
		lane.w = sideways ? length : size
		lane.h = sideways ? size : length
		lane.pad_top = head
	}

	// Groups inside a lane are drawn around their members, deepest first.
	n := len(nodes)
	depth_of := make([]int, n)
	inner := make([dynamic]int)
	for i in 0 ..< n {
		if !nodes[i].is_group || s.lane_slot[i] >= 0 || s.item_of[i] >= 0 {
			continue
		}
		d := 0
		for q := nodes[i].parent; q >= 0 && d < MAX_HOPS; q = nodes[q].parent {
			d += 1
		}
		depth_of[i] = d
		append(&inner, i)
	}
	js_sort(inner[:], proc(a, b: int, user: rawptr) -> f64 {
		depth_of := (^[]int)(user)^
		return js_or(f64(depth_of[b] - depth_of[a]), f64(a - b))
	}, &depth_of)
	box := make([]f64, n * 4)
	for i in 0 ..< n {
		box[i * 4] = INF
		box[i * 4 + 1] = INF
		box[i * 4 + 2] = -INF
		box[i * 4 + 3] = -INF
	}
	grow :: proc(box: []f64, g: int, c: CNode) {
		if c.x - c.w / 2 < box[g * 4] {
			box[g * 4] = c.x - c.w / 2
		}
		if c.y - c.h / 2 < box[g * 4 + 1] {
			box[g * 4 + 1] = c.y - c.h / 2
		}
		if c.x + c.w / 2 > box[g * 4 + 2] {
			box[g * 4 + 2] = c.x + c.w / 2
		}
		if c.y + c.h / 2 > box[g * 4 + 3] {
			box[g * 4 + 3] = c.y + c.h / 2
		}
	}
	for i in real {
		if nodes[i].parent >= 0 && s.lane_slot[nodes[i].parent] < 0 {
			grow(box, nodes[i].parent, nodes[i])
		}
	}
	for g in inner {
		c := &nodes[g]
		if box[g * 4] == INF {
			continue
		}
		w := js_max(box[g * 4 + 2] - box[g * 4] + 2 * c.pad_x, c.min_w)
		c.x = (box[g * 4] + box[g * 4 + 2]) / 2
		c.w = w
		c.y = (box[g * 4 + 1] - c.pad_top + box[g * 4 + 3] + c.pad_bottom) / 2
		c.h = box[g * 4 + 3] - box[g * 4 + 1] + c.pad_top + c.pad_bottom
		if c.parent >= 0 && s.lane_slot[c.parent] < 0 {
			grow(box, c.parent, c^)
		}
	}

	for &e in edges {
		e.route = make([dynamic]f64)
	}
	for k in 0 ..< m {
		e := ledges[k]
		out := &edges[s.edge_of[k]]
		a := e.reversed ? e.head : e.tail
		b := e.reversed ? e.tail : e.head
		pts := make([dynamic]f64)
		append(&pts, C[a], band_end[RANK[a]] - (band_end[RANK[a]] - band_start[RANK[a]] - DEPTH[a]) / 2)
		d0 := first_dummy[k]
		if d0 >= 0 {
			for d := d0; d < d0 + span[k] - 1; d += 1 {
				append(&pts, C[d], band_start[RANK[d]])
				if band_end[RANK[d]] > band_start[RANK[d]] {
					append(&pts, C[d], band_end[RANK[d]])
				}
			}
		}
		append(&pts, C[b], band_start[RANK[b]] + (band_end[RANK[b]] - band_start[RANK[b]] - DEPTH[b]) / 2)
		route := make([dynamic]f64, 0, len(pts) / 2 * 3)
		for q := 0; q < len(pts); q += 2 {
			append(&route, px(s, head, length, pts[q], pts[q + 1]), py(s, head, length, pts[q], pts[q + 1]), axis)
		}
		if e.reversed {
			for i, j := 0, len(route) - 3; i < j; i, j = i + 3, j - 3 {
				for t in 0 ..< 2 {
					keep := route[i + t]
					route[i + t] = route[j + t]
					route[j + t] = keep
				}
			}
		}
		out.route = route
		label := label_item[k]
		if label >= 0 {
			mid := (band_start[RANK[label]] + band_end[RANK[label]]) / 2
			out.label_x = px(s, head, length, C[label], mid)
			out.label_y = py(s, head, length, C[label], mid)
		} else {
			out.label_x = (route[0] + route[len(route) - 3]) / 2
			out.label_y = (route[1] + route[len(route) - 2]) / 2
		}
	}

	// An edge that starts or ends at a lane or a group runs straight to its border.
	for &e in edges {
		if len(e.route) > 0 || e.src == e.dst {
			continue
		}
		a := nodes[e.src]
		b := nodes[e.dst]
		ab := border(a, b)
		ba := border(b, a)
		ax, ay := ab[0], ab[1]
		bx, by := ba[0], ba[1]
		flat: f64 = abs(bx - ax) > abs(by - ay) ? 1 : 0
		append(&e.route, ax, ay, flat, bx, by, flat)
		e.label_x = (ax + bx) / 2
		e.label_y = (ay + by) / 2
	}

	// A handoff can leave towards the other lane, then arrive along the flow (or vice versa).
	// In particular, a decision's return branch must not leave through its incoming side and
	// retrace the path past the preceding step. Try the two single-corner routes, keeping the
	// ranked route when a node or another label blocks them.
	routed := make([]u8, m)
	route_points: f64 = 0
	for edge in edges {
		route_points += f64(len(edge.route)) / 3
	}
	work := f64(m) * (f64(len(real)) + f64(len(edges)) + route_points)
	if work <= ROUTE_BUDGET {
		r := Router {
			p             = &p,
			head          = head,
			length        = length,
			breadth_total = breadth_total,
			axis          = axis,
		}
		r.labels = make([][2]f64, len(edges))
		for e, i in edges {
			r.labels[i] = {sideways ? e.label_y : e.label_x, flip(s, head, length, sideways ? e.label_x : e.label_y)}
		}
		for k in 0 ..< m {
			e := ledges[k]
			ei := s.edge_of[k]
			out := &edges[ei]
			a := e.tail
			b := e.head
			if LANE[a] == LANE[b] || abs(C[b] - C[a]) < 1 {
				continue
			}
			ac, bc, aa, ba := C[a], C[b], amid(&r, a), amid(&r, b)
			dc := js_sign(bc - ac)
			da := js_sign(ba - aa)
			r.k, r.e, r.ei, r.out, r.a, r.b = k, e, ei, out, a, b
			if attempt(&r, routed, {ac + dc * SIZE[a] / 2, aa, bc, aa, bc, ba - da * DEPTH[b] / 2}, 2) {
				continue
			}
			if attempt(&r, routed, {ac, aa + da * DEPTH[a] / 2, ac, ba, bc - dc * SIZE[b] / 2, ba}, 2) {
				continue
			}
			// With both corners blocked, as for a return past the steps between, the handoff goes
			// around: out to the margin of a lane, along it, and back in level with its end. It
			// takes the margin that crosses the fewest other relations and shares the fewest ends
			// with them, then the shortest way.
			if work > ROUTE_BUDGET / RELAY {
				continue
			}
			Way :: struct {
				pts:  []f64,
				cost: f64,
				lane: int,
			}
			around := make([dynamic]Way)
			lanes_of := LANE[a] < LANE[b] ? [2]int{LANE[b], LANE[a]} : [2]int{LANE[a], LANE[b]}
			for lane in lanes_of {
				// A lane that keeps no margin yet has less room there, and the handoff stays inside it.
				inset := js_max(pad[lane] - LEG, js_min(pad[lane] / 2, MARGIN - LEG))
				for ch in ([2]f64{lane_start[lane] + inset, lane_start[lane + 1] - inset}) {
					if abs(ch - ac) < SIZE[a] / 2 + 4 || abs(ch - bc) < SIZE[b] / 2 + 4 {
						continue
					}
					pts := make([]f64, 8)
					pts[0], pts[1] = ac + js_sign(ch - ac) * SIZE[a] / 2, aa
					pts[2], pts[3] = ch, aa
					pts[4], pts[5] = ch, ba
					pts[6], pts[7] = bc + js_sign(ch - bc) * SIZE[b] / 2, ba
					cost := f64(meets(&r, rpx(&r, pts[0], pts[1]), rpy(&r, pts[0], pts[1]), ei) + meets(&r, rpx(&r, pts[6], pts[7]), rpy(&r, pts[6], pts[7]), ei)) * 1e6
					for q := 2; q < len(pts); q += 2 {
						x0, y0 := rpx(&r, pts[q - 2], pts[q - 1]), rpy(&r, pts[q - 2], pts[q - 1])
						x1, y1 := rpx(&r, pts[q], pts[q + 1]), rpy(&r, pts[q], pts[q + 1])
						cost +=
							f64(crossings(&r, js_min(x0, x1), js_min(y0, y1), js_max(x0, x1), js_max(y0, y1), ei)) * 1e6 +
							abs(x1 - x0) +
							abs(y1 - y0)
					}
					append(&around, Way{pts, cost, lane})
				}
			}
			js_sort(around[:], proc(p, q: Way, _: rawptr) -> f64 {
				return p.cost - q.cost
			}, nil)
			for way in around {
				if !attempt(&r, routed, way.pts, 1) {
					continue
				}
				used[way.lane] = 1
				break
			}
		}
	}

	return {width = sideways ? length : breadth_total, height = sideways ? breadth_total : length, routed = routed, margins = used, work = work}
}

// What the closures of the routing in `place` share.
@(private = "file")
Router :: struct {
	p:             ^Place,
	head:          f64,
	length:        f64,
	breadth_total: f64,
	axis:          f64,
	labels:        [][2]f64,
	// The relation being routed.
	k:             int,
	e:             LEdge,
	ei:            int,
	out:           ^CEdge,
	a:             int,
	b:             int,
}

@(private = "file")
rflip :: proc(r: ^Router, a: f64) -> f64 {
	return r.p.s.flipped ? r.head + r.length - a : a
}

@(private = "file")
rpx :: proc(r: ^Router, c, a: f64) -> f64 {
	return r.p.s.sideways ? rflip(r, a) : c
}

@(private = "file")
rpy :: proc(r: ^Router, c, a: f64) -> f64 {
	return r.p.s.sideways ? c : rflip(r, a)
}

@(private = "file")
amid :: proc(r: ^Router, i: int) -> f64 {
	p := r.p
	return (p.band_start[p.RANK[i]] + p.band_end[p.RANK[i]]) / 2
}

@(private = "file")
overlaps :: proc "contextless" (c0, a0, c1, a1, lc, la, cw, ah: f64) -> bool {
	return c1 > lc - cw / 2 && c0 < lc + cw / 2 && a1 > la - ah / 2 && a0 < la + ah / 2
}

@(private = "file")
clear :: proc(r: ^Router, c0, a0, c1, a1: f64, src, dst, ei: int) -> bool {
	p := r.p
	s := p.s
	for i in 0 ..< len(s.real) {
		if i != src && i != dst && overlaps(c0, a0, c1, a1, p.C[i], amid(r, i), p.SIZE[i] + 8, p.DEPTH[i] + 8) {
			return false
		}
	}
	for i in 0 ..< len(s.edges) {
		e := s.edges[i]
		// A step's own loop keeps its label inside the step's box, and has no place here.
		if i != ei &&
		   e.label_w > 0 &&
		   e.src != e.dst &&
		   overlaps(c0, a0, c1, a1, r.labels[i][0], r.labels[i][1], s.sideways ? e.label_h : e.label_w, s.sideways ? e.label_w : e.label_h) {
			return false
		}
	}
	return true
}

// How many other relations have a stretch inside a box. A stretch's whole box counts,
// including its curve.
@(private = "file")
crossings :: proc(r: ^Router, x0, y0, x1, y1: f64, ei: int) -> int {
	edges := r.p.s.edges
	count := 0
	for i in 0 ..< len(edges) {
		if i == ei {
			continue
		}
		route := edges[i].route
		for j := 3; j < len(route); j += 3 {
			if js_max(route[j - 3], route[j]) > x0 &&
			   js_min(route[j - 3], route[j]) < x1 &&
			   js_max(route[j - 2], route[j + 1]) > y0 &&
			   js_min(route[j - 2], route[j + 1]) < y1 {
				count += 1
				break
			}
		}
	}
	return count
}

@(private = "file")
meets :: proc(r: ^Router, x, y: f64, ei: int) -> int {
	edges := r.p.s.edges
	count := 0
	for i in 0 ..< len(edges) {
		route := edges[i].route
		if i == ei || len(route) == 0 {
			continue
		}
		last := len(route) - 3
		if (abs(route[0] - x) < 1 && abs(route[1] - y) < 1) || (abs(route[last] - x) < 1 && abs(route[last + 1] - y) < 1) {
			count += 1
		}
	}
	return count
}

// Two relations drawn along one line read as a single path. Those that leave the same step
// or arrive at the same step may share a trunk; any other pair must not.
@(private = "file")
retraces :: proc(r: ^Router, x0, y0, x1, y1: f64, ei: int) -> bool {
	edges := r.p.s.edges
	upright := abs(x1 - x0) < 0.5
	lo := upright ? js_min(y0, y1) : js_min(x0, x1)
	hi := upright ? js_max(y0, y1) : js_max(x0, x1)
	line := upright ? x0 : y0
	for i in 0 ..< len(edges) {
		other := edges[i]
		if i == ei || other.src == edges[ei].src || other.dst == edges[ei].dst {
			continue
		}
		route := other.route
		for j := 3; j < len(route); j += 3 {
			u0 := route[j - 3 + (upright ? 0 : 1)]
			u1 := route[j + (upright ? 0 : 1)]
			if abs(u0 - line) >= NEAR || abs(u1 - line) >= NEAR {
				continue
			}
			v0 := route[j - 3 + (upright ? 1 : 0)]
			v1 := route[j + (upright ? 1 : 0)]
			if js_min(hi, js_max(v0, v1)) - js_max(lo, js_min(v0, v1)) > 1 {
				return true
			}
		}
	}
	return false
}

@(private = "file")
attempt :: proc(r: ^Router, routed: []u8, pts: []f64, margin: f64) -> bool {
	a, b, ei, out, e := r.a, r.b, r.ei, r.out, r.e
	for q := 2; q < len(pts); q += 2 {
		if !clear(
			r,
			js_min(pts[q - 2], pts[q]) - margin,
			js_min(pts[q - 1], pts[q + 1]) - margin,
			js_max(pts[q - 2], pts[q]) + margin,
			js_max(pts[q - 1], pts[q + 1]) + margin,
			a,
			b,
			ei,
		) {
			return false
		}
		if retraces(r, rpx(r, pts[q - 2], pts[q - 1]), rpy(r, pts[q - 2], pts[q - 1]), rpx(r, pts[q], pts[q + 1]), rpy(r, pts[q], pts[q + 1]), ei) {
			return false
		}
	}
	lc, la, longest: f64 = 0, 0, -1
	if out.label_w > 0 {
		cw, ah := e.label_w, e.label_h
		for q := 2; q < len(pts); q += 2 {
			cc := (pts[q - 2] + pts[q]) / 2
			ca := (pts[q - 1] + pts[q + 1]) / 2
			across := abs(pts[q] - pts[q - 2])
			along := abs(pts[q + 1] - pts[q - 1])
			run := across + along
			if run <= longest || (across > 0 ? across < cw + 8 : along < ah + 8) {
				continue
			}
			if cc - cw / 2 < 0 || cc + cw / 2 > r.breadth_total || ca - ah / 2 < 0 || ca + ah / 2 > r.length {
				continue
			}
			// Include the ends here: the label must clear both shapes it connects.
			if !clear(r, cc - cw / 2, ca - ah / 2, cc + cw / 2, ca + ah / 2, -1, -1, ei) {
				continue
			}
			// A label moved onto a handoff must not cover a return path that keeps its
			// ranked route. A segment's whole box is kept clear, including its curve.
			lx := rpx(r, cc, ca)
			ly := rpy(r, cc, ca)
			if crossings(r, lx - out.label_w / 2, ly - out.label_h / 2, lx + out.label_w / 2, ly + out.label_h / 2, ei) > 0 {
				continue
			}
			lc = cc
			la = ca
			longest = run
		}
		if longest < 0 {
			return false
		}
	}
	// A point short of each corner and one past it keep the turn close to the corner, so
	// that the line stays under its label and the handoff takes little room.
	way := make([dynamic]f64)
	append(&way, pts[0], pts[1])
	for q := 2; q < len(pts); q += 2 {
		dx := pts[q] - pts[q - 2]
		dy := pts[q + 1] - pts[q - 1]
		run := abs(dx) + abs(dy)
		first: f64 = q > 2 ? TURN : 0
		last: f64 = q + 2 < len(pts) ? TURN : 0
		if run > first + last + 1 {
			if first != 0 {
				append(&way, pts[q - 2] + (dx / run) * first, pts[q - 1] + (dy / run) * first)
			}
			if last != 0 {
				append(&way, pts[q] - (dx / run) * last, pts[q + 1] - (dy / run) * last)
			}
		}
		append(&way, pts[q], pts[q + 1])
	}
	out.route = make([dynamic]f64, 0, len(way) / 2 * 3)
	for q := 0; q < len(way); q += 2 {
		crosswise := q == 0 ? way[0] != way[2] : way[q] != way[q - 2]
		append(&out.route, rpx(r, way[q], way[q + 1]), rpy(r, way[q], way[q + 1]), crosswise ? 1 - r.axis : r.axis)
	}
	if out.label_w > 0 {
		out.label_x = rpx(r, lc, la)
		out.label_y = rpy(r, lc, la)
		r.labels[ei] = {lc, la}
	}
	routed[r.k] = 1
	return true
}

// The point where the line from one box's center to another's leaves the first box. When the
// other center is inside the box, the point is on the nearest side instead.
@(private = "file")
border :: proc(from: CNode, to: CNode) -> [2]f64 {
	dx := to.x - from.x
	dy := to.y - from.y
	hw := js_max(from.w / 2, 0.5)
	hh := js_max(from.h / 2, 0.5)
	if abs(dx) < hw && abs(dy) < hh {
		to_side := hw - abs(dx)
		to_end := hh - abs(dy)
		return to_side < to_end ? {from.x + (dx < 0 ? -hw : hw), to.y} : {to.x, from.y + (dy < 0 ? -hh : hh)}
	}
	scale := js_min(dx != 0 ? hw / abs(dx) : INF, dy != 0 ? hh / abs(dy) : INF)
	return {from.x + dx * scale, from.y + dy * scale}
}
