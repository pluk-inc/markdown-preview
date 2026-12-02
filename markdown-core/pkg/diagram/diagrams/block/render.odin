// Port of src/diagrams/block/render.ts.
package diagram_block

import "core:math"
import "core:strings"
import layout_ "../../layout"
import shared "../../shared"
import common "../common"

@(private = "file")
GAP :: 12
@(private = "file")
WRAP :: 200
@(private = "file")
CORNER :: 8
@(private = "file")
SHAPE_ATTRS :: ` fill="var(--_s)" stroke="var(--_b)"`
@(private = "file")
LINE_ATTRS :: ` stroke="var(--_b)"`
// The upstream's NO_CLASSES, NO_BLOCKS, NO_HEIGHTS and NO_GAPS are nil lists here.
@(private = "file")
DEFAULT_CLASS := [1]string{"default"}
// Checking every edge against every block is quadratic, so large diagrams route without it.
@(private = "file")
OBSTACLE_BUDGET :: 2_000_000
@(private = "file")
LABEL_GAP :: 4

@(private = "file")
shape_of :: proc(type: string) -> (string, bool) {
	switch type {
	case "square":
		return "rect", true
	case "round":
		return "rounded", true
	case "circle":
		return "circle", true
	case "doublecircle":
		return "dbl-circ", true
	case "diamond":
		return "diam", true
	case "hexagon":
		return "hex", true
	case "stadium":
		return "stadium", true
	case "subroutine":
		return "fr-rect", true
	case "cylinder":
		return "cyl", true
	case "rect_left_inv_arrow":
		return "odd", true
	case "lean_right":
		return "lean-r", true
	case "lean_left":
		return "lean-l", true
	case "trapezoid":
		return "trap-b", true
	case "inv_trapezoid":
		return "trap-t", true
	}
	return "", false
}

// Shapes that keep their own size in a larger cell, where the others stretch to fill it.
@(private = "file")
is_fixed :: proc(shape: string) -> bool {
	return shape == "circle" || shape == "dbl-circ" || shape == "diam"
}

// Shapes that only widen, because their slants and curves are set by their height.
@(private = "file")
is_wide :: proc(shape: string) -> bool {
	switch shape {
	case "stadium", "hex", "odd", "lean-r", "lean-l", "trap-b", "trap-t":
		return true
	}
	return false
}

@(private = "file")
Kind :: enum u8 {
	Leaf,
	Arrow,
	Composite,
	Space,
}

// The upstream's `View extends Cell`: the cell comes first, so that a `^Cell` of the layout is
// the `^View` that holds it.
@(private = "file")
View :: struct {
	using cell: Cell,
	block:      ^Block,
	kind:       Kind,
	index:      int,
	shape:      string,
	label:      shared.Label,
	style:      shared.Resolved_Style,
	mask:       int,
	dx:         f64,
	dy:         f64,
	// Size as drawn, which for a fixed shape is smaller than its cell.
	bw:         f64,
	bh:         f64,
}

// A view, or a title (`view` nil): the upstream compares a box with the two blocks by identity.
@(private = "file")
Box :: struct {
	x:    f64,
	y:    f64,
	bw:   f64,
	bh:   f64,
	view: ^View,
}

@(private = "file")
Route :: struct {
	edge:   ^Block,
	// Two points for a straight line, three for a bend, none for a self-loop.
	points: [dynamic]f64,
	loop:   int,
	label:  shared.Label,
	lx:     f64,
	ly:     f64,
}

@(private = "file")
is_round :: proc(v: ^View) -> bool {
	return v.kind == .Leaf && (v.shape == "circle" || v.shape == "dbl-circ")
}

// Where a vertical line at x meets the outline, below the center (sign 1) or above it (sign -1).
@(private = "file")
edge_y :: proc(v: ^View, x: f64, sign: f64) -> f64 {
	hw := v.bw / 2
	hh := v.bh / 2
	dx := abs(x - v.x)
	reach := hh
	if is_round(v) {
		reach = math.sqrt(layout_.js_max(hw * hw - dx * dx, 0))
	} else if v.kind == .Leaf && v.shape == "diam" {
		reach = hh * layout_.js_max(1 - dx / hw, 0)
	} else if v.kind == .Leaf {
		reach = hh - shared.shape_inset(v.shape, v.bw, v.bh, sign > 0 ? 2 : 0)
	} else if v.kind == .Arrow && arrow_axis(v.mask) == 'x' {
		reach = hh - OVERHANG
	}
	return v.y + sign * reach
}

// Where a horizontal line at y meets the outline, right of the center (sign 1) or left of it (sign -1).
@(private = "file")
edge_x :: proc(v: ^View, y: f64, sign: f64) -> f64 {
	hw := v.bw / 2
	hh := v.bh / 2
	dy := abs(y - v.y)
	reach := hw
	if is_round(v) {
		reach = math.sqrt(layout_.js_max(hh * hh - dy * dy, 0))
	} else if v.kind == .Leaf && v.shape == "diam" {
		reach = hw * layout_.js_max(1 - dy / hh, 0)
	} else if v.kind == .Leaf {
		reach = hw - shared.shape_inset(v.shape, v.bw, v.bh, sign > 0 ? 1 : 3)
	} else if v.kind == .Arrow && arrow_axis(v.mask) == 'y' {
		reach = hw - OVERHANG
	}
	return v.x + sign * reach
}

// Where the line from the center toward (tx, ty) leaves the outline.
@(private = "file")
border :: proc(v: ^View, tx: f64, ty: f64, out: ^[dynamic]f64) {
	dx := tx - v.x
	dy := ty - v.y
	hw := v.bw / 2
	hh := v.bh / 2
	k: f64
	if is_round(v) {
		k = hw / layout_.js_or(layout_.js_hypot(dx, dy), 1)
	} else if v.kind == .Leaf && v.shape == "diam" {
		k = 1 / layout_.js_or(abs(dx) / hw + abs(dy) / hh, 1)
	} else {
		k = layout_.js_min(dx == 0 ? math.INF_F64 : hw / abs(dx), dy == 0 ? math.INF_F64 : hh / abs(dy))
	}
	if k == math.INF_F64 {
		k = 0
	}
	append(out, v.x + dx * k, v.y + dy * k)
}

@(private = "file")
crosses_box :: proc(x1, y1, x2, y2: f64, v: ^View) -> bool {
	l := v.x - v.bw / 2 + 1
	r := v.x + v.bw / 2 - 1
	t := v.y - v.bh / 2 + 1
	b := v.y + v.bh / 2 - 1
	if (x1 < l && x2 < l) || (x1 > r && x2 > r) || (y1 < t && y2 < t) || (y1 > b && y2 > b) {
		return false
	}
	if x1 == x2 || y1 == y2 {
		return true
	}
	// The segment is diagonal and its bounding box overlaps: the box is hit unless all four corners are on one side.
	dx := x2 - x1
	dy := y2 - y1
	side :: proc(x, y, x1, y1, dx, dy: f64) -> f64 {
		return layout_.js_sign(dx * (y - y1) - dy * (x - x1))
	}
	first := side(l, t, x1, y1, dx, dy)
	// `!==` on numbers: NaN is never equal.
	return(
		first == 0 ||
		!(side(r, t, x1, y1, dx, dy) == first) ||
		!(side(r, b, x1, y1, dx, dy) == first) ||
		!(side(l, b, x1, y1, dx, dy) == first) \
	)
}

@(private = "file")
hits :: proc(points: []f64, s, t: ^View, obstacles: []^View) -> int {
	count := 0
	for v in obstacles {
		if v == s || v == t {
			continue
		}
		for i := 0; i + 3 < len(points); i += 2 {
			if crosses_box(points[i], points[i + 1], points[i + 2], points[i + 3], v) {
				count += 1
				break
			}
		}
	}
	return count
}

@(private = "file")
points_of :: proc(values: ..f64) -> [dynamic]f64 {
	out := make([dynamic]f64, 0, len(values))
	append(&out, ..values)
	return out
}

// A straight line where the two blocks share a row or a column, otherwise one bend between facing sides.
//
// The upstream's `undefined` obstacles: `checking` false.
@(private = "file")
route_edge :: proc(s, t: ^View, shift: f64, obstacles: []^View, checking: bool) -> [dynamic]f64 {
	sl := s.x - s.bw / 2
	sr := s.x + s.bw / 2
	st := s.y - s.bh / 2
	sb := s.y + s.bh / 2
	tl := t.x - t.bw / 2
	tr := t.x + t.bw / 2
	tt := t.y - t.bh / 2
	tb := t.y + t.bh / 2
	x1 := layout_.js_max(sl, tl)
	x2 := layout_.js_min(sr, tr)
	y1 := layout_.js_max(st, tt)
	y2 := layout_.js_min(sb, tb)
	over_x := x2 - x1 > 6
	over_y := y2 - y1 > 6

	if over_x && over_y {
		// One block is inside the other: join the inner one to the nearest side of the outer one.
		inner := s.bw * s.bh <= t.bw * t.bh ? s : t
		outer := inner == s ? t : s
		up := inner.y - inner.bh / 2 - (outer.y - outer.bh / 2)
		down := outer.y + outer.bh / 2 - (inner.y + inner.bh / 2)
		left := inner.x - inner.bw / 2 - (outer.x - outer.bw / 2)
		right := outer.x + outer.bw / 2 - (inner.x + inner.bw / 2)
		least := layout_.js_min(layout_.js_min(up, down), layout_.js_min(left, right))
		points: [dynamic]f64
		if least == down {
			points = points_of(inner.x, edge_y(inner, inner.x, 1), inner.x, outer.y + outer.bh / 2)
		} else if least == up {
			points = points_of(inner.x, edge_y(inner, inner.x, -1), inner.x, outer.y - outer.bh / 2)
		} else if least == right {
			points = points_of(edge_x(inner, inner.y, 1), inner.y, outer.x + outer.bw / 2, inner.y)
		} else {
			points = points_of(edge_x(inner, inner.y, -1), inner.y, outer.x - outer.bw / 2, inner.y)
		}
		return inner == s ? points : points_of(points[2], points[3], points[0], points[1])
	}
	if over_x {
		margin := layout_.js_min(6, (x2 - x1) / 2)
		x := layout_.js_min(layout_.js_max((x1 + x2) / 2 + shift, x1 + margin), x2 - margin)
		down: f64 = t.y > s.y ? 1 : -1
		return points_of(x, edge_y(s, x, down), x, edge_y(t, x, -down))
	}
	if over_y {
		margin := layout_.js_min(6, (y2 - y1) / 2)
		y := layout_.js_min(layout_.js_max((y1 + y2) / 2 + shift, y1 + margin), y2 - margin)
		right: f64 = t.x > s.x ? 1 : -1
		return points_of(edge_x(s, y, right), y, edge_x(t, y, -right), y)
	}

	right: f64 = t.x > s.x ? 1 : -1
	down: f64 = t.y > s.y ? 1 : -1
	across := points_of(edge_x(s, s.y, right), s.y, t.x, s.y, t.x, edge_y(t, t.x, -down))
	along := points_of(s.x, edge_y(s, s.x, down), s.x, t.y, edge_x(t, t.y, -right), t.y)
	wide := abs(t.x - s.x) >= abs(t.y - s.y)
	best := wide ? across : along
	if !checking {
		return best
	}
	least := hits(best[:], s, t, obstacles)
	if least == 0 {
		return best
	}
	other := wide ? along : across
	count := hits(other[:], s, t, obstacles)
	if count < least {
		best = other
		least = count
	}
	if least == 0 {
		return best
	}
	direct := make([dynamic]f64, 0, 4)
	border(s, t.x, t.y, &direct)
	border(t, s.x, s.y, &direct)
	return hits(direct[:], s, t, obstacles) < least ? direct : best
}

// Builds the path through two or three points, rounding the bend and leaving room for markers.
@(private = "file")
trace :: proc(p: []f64, start_trim: f64, end_trim: f64) -> shared.Edge_Path {
	start_trim, end_trim := start_trim, end_trim
	n := len(p)
	sx := p[0]
	sy := p[1]
	ex := p[n - 2]
	ey := p[n - 1]
	ax := p[2] - sx
	ay := p[3] - sy
	first := layout_.js_hypot(ax, ay)
	ax /= layout_.js_or(first, 1)
	ay /= layout_.js_or(first, 1)
	bx := ex - p[n - 4]
	by := ey - p[n - 3]
	last := layout_.js_hypot(bx, by)
	bx /= layout_.js_or(last, 1)
	by /= layout_.js_or(last, 1)
	if n == 4 && start_trim + end_trim > first {
		scale := first / (start_trim + end_trim)
		start_trim *= scale
		end_trim *= scale
	}
	start_trim = layout_.js_min(start_trim, first)
	end_trim = layout_.js_min(end_trim, last)
	b := strings.builder_make()
	strings.write_byte(&b, 'M')
	strings.write_string(&b, shared.num(sx + ax * start_trim))
	strings.write_byte(&b, ',')
	strings.write_string(&b, shared.num(sy + ay * start_trim))
	if n == 6 {
		r := layout_.js_max(0, layout_.js_min(layout_.js_min(CORNER, first - start_trim), last - end_trim))
		strings.write_byte(&b, 'L')
		strings.write_string(&b, shared.num(p[2] - ax * r))
		strings.write_byte(&b, ',')
		strings.write_string(&b, shared.num(p[3] - ay * r))
		strings.write_byte(&b, 'Q')
		strings.write_string(&b, shared.num(p[2]))
		strings.write_byte(&b, ',')
		strings.write_string(&b, shared.num(p[3]))
		strings.write_byte(&b, ' ')
		strings.write_string(&b, shared.num(p[2] + bx * r))
		strings.write_byte(&b, ',')
		strings.write_string(&b, shared.num(p[3] + by * r))
	}
	strings.write_byte(&b, 'L')
	strings.write_string(&b, shared.num(ex - bx * end_trim))
	strings.write_byte(&b, ',')
	strings.write_string(&b, shared.num(ey - by * end_trim))
	return {d = strings.to_string(b), sx = sx, sy = sy, sdx = -ax, sdy = -ay, ex = ex, ey = ey, edx = bx, edy = by}
}

// A self-loop is an arc around the top right corner of the block, or around the matching point on a
// round or diamond outline. Gives the arc's center and radius and the angles where it leaves and returns.
@(private = "file")
loop_arc :: proc(v: ^View, k: int) -> [5]f64 {
	hw := v.bw / 2
	hh := v.bh / 2
	r := layout_.js_max(1, layout_.js_min(layout_.js_min(10 + 5 * f64(k - 1), hw), hh))
	if is_round(v) {
		px := v.x + hw * math.SQRT_TWO / 2
		py := v.y - hw * math.SQRT_TWO / 2
		half := 2 * shared.js_asin(layout_.js_min(1, r / (2 * hw)))
		angle :: proc(v: ^View, hw, px, py, at: f64) -> f64 {
			return shared.js_atan2(v.y - hw * shared.js_sin(at) - py, v.x + hw * shared.js_cos(at) - px)
		}
		return {px, py, r, angle(v, hw, px, py, math.PI / 4 + half), angle(v, hw, px, py, math.PI / 4 - half)}
	}
	if v.kind == .Leaf && v.shape == "diam" {
		slope := shared.js_atan2(hh, hw)
		return {v.x + hw / 2, v.y - hh / 2, r, slope + math.PI, slope}
	}
	return {v.x + hw, v.y - hh, r, math.PI, math.PI / 2}
}

@(private = "file")
loop_path :: proc(v: ^View, k: int, start_trim: f64, end_trim: f64) -> shared.Edge_Path {
	arc := loop_arc(v, k)
	px, py, r, a1, a2 := arc[0], arc[1], arc[2], arc[3], arc[4]
	from := a1 + start_trim / r
	to := a2 - end_trim / r
	sweep := math.mod(to - from, 2 * math.PI)
	if sweep <= 0 {
		sweep += 2 * math.PI
	}
	x1 := px + r * shared.js_cos(from)
	y1 := py + r * shared.js_sin(from)
	x2 := px + r * shared.js_cos(to)
	y2 := py + r * shared.js_sin(to)
	sx := px + r * shared.js_cos(a1)
	sy := py + r * shared.js_sin(a1)
	ex := px + r * shared.js_cos(a2)
	ey := py + r * shared.js_sin(a2)
	// Each marker lies along the chord it covers, so it follows the curve instead of the tangent at its tip.
	sl := layout_.js_hypot(sx - x1, sy - y1)
	el := layout_.js_hypot(ex - x2, ey - y2)
	return {
		d = strings.concatenate(
			{
				"M",
				shared.num(x1),
				",",
				shared.num(y1),
				"A",
				shared.num(r),
				",",
				shared.num(r),
				" 0 ",
				sweep > math.PI ? "1" : "0",
				" 1 ",
				shared.num(x2),
				",",
				shared.num(y2),
			},
		),
		sx = sx,
		sy = sy,
		sdx = sl > 0 ? (sx - x1) / sl : shared.js_sin(a1),
		sdy = sl > 0 ? (sy - y1) / sl : -shared.js_cos(a1),
		ex = ex,
		ey = ey,
		edx = el > 0 ? (ex - x2) / el : -shared.js_sin(a2),
		edy = el > 0 ? (ey - y2) / el : shared.js_cos(a2),
	}
}

@(private = "file")
SPOTS := [?]f64{0.5, 0.3, 0.7, 0.15, 0.85}

// The upstream takes one list of boxes, of views or of views and titles: the port takes the
// views and the titles apart.
@(private = "file")
covers :: proc(x, y, w, h: f64, s, t: ^View, views: []^View, titles: []Box, checking: bool) -> bool {
	if !checking {
		return false
	}
	for v in views {
		if v != s && v != t && abs(x - v.x) < (w + v.bw) / 2 && abs(y - v.y) < (h + v.bh) / 2 {
			return true
		}
	}
	for v in titles {
		if abs(x - v.x) < (w + v.bw) / 2 && abs(y - v.y) < (h + v.bh) / 2 {
			return true
		}
	}
	return false
}

// Picks the point on a leg where a label of the given size covers no block other than the two it joins.
@(private = "file")
label_spot :: proc(p: []f64, at: int, w, h: f64, s, t: ^View, obstacles: []^View, checking: bool) -> f64 {
	if !checking {
		return 0.5
	}
	for spot in SPOTS {
		x := p[at] + (p[at + 2] - p[at]) * spot
		y := p[at + 1] + (p[at + 3] - p[at + 1]) * spot
		if !covers(x, y, w, h, s, t, obstacles, nil, true) {
			return spot
		}
	}
	return 0.5
}

// Stacks overlapping labels along their shared line, if they fit between its markers and cover no other block or title.
// Returns the extra length needed to fit the labels.
@(private = "file")
stack_labels :: proc(
	stack: []int,
	routes: []Route,
	legs: [][4]f64,
	s, t: ^View,
	views: []^View,
	titles: []Box,
	checking: bool,
) -> f64 {
	vertical := legs[stack[0]][0] == legs[stack[0]][2]
	lo := math.NEG_INF_F64
	hi := math.INF_F64
	need: f64 = -LABEL_GAP
	crowded := false
	for a in 0 ..< len(stack) {
		leg := legs[stack[a]]
		if vertical ? leg[0] != leg[2] : leg[1] != leg[3] {
			return 0
		}
		lo = layout_.js_max(lo, vertical ? layout_.js_min(leg[1], leg[3]) : layout_.js_min(leg[0], leg[2]))
		hi = layout_.js_min(hi, vertical ? layout_.js_max(leg[1], leg[3]) : layout_.js_max(leg[0], leg[2]))
		p := &routes[stack[a]]
		need += (vertical ? p.label.height : p.label.width + 8) + LABEL_GAP
		for b in 0 ..< a {
			q := &routes[stack[b]]
			if abs(p.lx - q.lx) < (p.label.width + q.label.width) / 2 + 8 && abs(p.ly - q.ly) < (p.label.height + q.label.height) / 2 {
				crowded = true
			}
		}
	}
	if !crowded {
		return 0
	}
	if need > hi - lo - 2 * shared.ARROW {
		return need - (hi - lo - 2 * shared.ARROW)
	}
	along := make([dynamic]f64, 0, len(stack))
	next := (lo + hi - need) / 2
	for i in stack {
		r := &routes[i]
		size := vertical ? r.label.height : r.label.width + 8
		at := next + size / 2
		if covers(vertical ? r.lx : at, vertical ? at : r.ly, r.label.width + 8, r.label.height, s, t, views, titles, checking) {
			return 0
		}
		append(&along, at)
		next += size + LABEL_GAP
	}
	for i, k in stack {
		if vertical {
			routes[i].ly = along[k]
		} else {
			routes[i].lx = along[k]
		}
	}
	return 0
}

// The gaps of one list as they were when the labels were measured: by the view that holds the
// list and its axis, which is the list (the upstream keys its `Map` by the list).
@(private = "file")
Gap_Key :: struct {
	index:    int,
	vertical: bool,
}

// Widens the gap in the blocks' nearest shared container.
// `base` keeps the gaps as they were when the labels were measured.
@(private = "file")
widen :: proc(parents: []^View, s, t: ^View, vertical: bool, short: f64, base: ^map[Gap_Key][dynamic]f64) -> bool {
	chain := make(map[^View]bool)
	for v := s; v != nil; v = parents[v.index] {
		chain[v] = true
	}
	tb: ^View
	box := t
	for box != nil && !(box in chain) {
		tb = box
		box = parents[box.index]
	}
	if box == nil || tb == nil || box == s {
		return false
	}
	sb := s
	for parents[sb.index] != box {
		sb = parents[sb.index]
	}
	at: int
	if vertical {
		if sb.row == tb.row {
			return false
		}
		at = int(layout_.js_max(sb.row, tb.row)) - 1
	} else {
		l, r := sb.col < tb.col ? sb : tb, sb.col < tb.col ? tb : sb
		if r.col < l.col + l.span {
			return false
		}
		at = int(r.col) - 1
	}
	gaps := vertical ? &box.row_gaps : &box.col_gaps
	key := Gap_Key{box.index, vertical}
	if key not_in base {
		copy := make([dynamic]f64, len(gaps))
		for g, i in gaps {
			copy[i] = g
		}
		base[key] = copy
	}
	if at >= len(gaps) {
		resize(gaps, at + 1)
	}
	gaps[at] = layout_.js_max(gaps[at], gap_at(base[key], at) + short)
	return true
}

render_block :: proc(db: ^Block_Db, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	Args :: struct {
		db:      ^Block_Db,
		config:  shared.Config,
		options: shared.Render_Options,
	}
	tightened :: proc(data: rawptr, tight: bool) -> (shared.Rendered, ^shared.Error) {
		a := (^Args)(data)
		return draw(a.db, a.config, a.options, tight)
	}
	args := Args{db, config, options}
	return common.tighten(options, tightened, &args)
}

@(private = "file")
text_style_of :: proc(style: shared.Resolved_Style) -> shared.Style {
	out: shared.Style
	if style.bold {
		out += {.Bold}
	}
	if style.italic {
		out += {.Italic}
	}
	return out
}

@(private = "file")
style_of :: proc(db: ^Block_Db, block: ^Block) -> shared.Resolved_Style {
	declarations := make([dynamic]string)
	// A style list is split on commas only, so one entry can still hold several declarations.
	add :: proc(declarations: ^[dynamic]string, styles: []string) {
		for style in styles {
			for part in strings.split(style, ";") {
				append(declarations, part)
			}
		}
	}
	names := len(block.classes) > 0 ? block.classes[:] : DEFAULT_CLASS[:]
	for name in names {
		if def, ok := db.classes[name]; ok {
			add(&declarations, def.styles[:])
		}
	}
	if block.styles != nil {
		add(&declarations, block.styles)
	}
	return shared.resolve_style(declarations[:])
}

// What the upstream's closures in `draw` share.
@(private = "file")
Drawing :: struct {
	db:          ^Block_Db,
	options:     shared.Render_Options,
	measurer:    shared.Text_Measurer,
	size:        f64,
	edge_size:   f64,
	gap:         f64,
	wrap:        f64,
	tight:       bool,
	root:        ^View,
	order:       [dynamic]^View,
	parents:     [dynamic]^View,
	by_id:       map[string]^View,
	obstacles:   [dynamic]^View,
	titles:      [dynamic]Box,
	widths:      [dynamic]f64,
	content_w:   f64,
	content_h:   f64,
	pairs:       map[int]int,
	labelled:    map[int]bool,
	ends:        [dynamic][2]^View,
	drawn:       [dynamic]^Block,
	check:       bool,
	routes:      [dynamic]Route,
	stacks:      map[int][dynamic]int,
	stack_keys:  [dynamic]int,
	legs:        [dynamic][4]f64,
	min_x:       f64,
	min_y:       f64,
	max_x:       f64,
	max_y:       f64,
}

@(private = "file")
view :: proc(d: ^Drawing, block: ^Block, index: int) -> ^View {
	type := block.type
	style := type == "space" ? shared.resolve_style(nil) : style_of(d.db, block)
	text_style := text_style_of(style)
	font_size := style.font_size.? or_else d.size
	kind := Kind.Leaf
	shape := ""
	label: shared.Label
	nw: f64 = 0
	nh: f64 = 0
	head: f64 = 0
	mask := 0
	dx: f64 = 0
	dy: f64 = 0
	if type == "space" {
		kind = .Space
		label = shared.layout_label("", false, d.measurer, font_size, d.wrap)
	} else if type == "composite" {
		kind = .Composite
		label = shared.layout_label(
			block.label.? or_else "",
			false,
			d.measurer,
			font_size,
			d.tight ? common.title_room(d.options) : 4000,
			text_style,
		)
		head = label.height > 0 ? label.height + 4 : 0
		nw = label.width + 2 * d.gap
		nh = head + 2 * d.gap
	} else if type == "block_arrow" {
		kind = .Arrow
		label = shared.layout_label(block.label.? or_else "", false, d.measurer, font_size, d.wrap, text_style)
		blank := true
		for line in label.lines {
			for part in line {
				if part.icon != nil || shared.js_trim(part.text) != "" {
					blank = false
				}
			}
		}
		mask = arrow_mask(block.directions)
		s := blank ? arrow_size(mask, 0, 0) : arrow_size(mask, label.width, label.height)
		nw = s.w
		nh = s.h
		dx = s.dx
		dy = s.dy
	} else {
		found: bool
		shape, found = shape_of(type)
		if !found {
			shape = "rect"
		}
		label = shared.layout_label(block.label.? or_else "", false, d.measurer, font_size, d.wrap, text_style)
		s := shared.shape_size(shape, label.width, label.height)
		nw = s.w
		// A cylinder's caps deepen as it widens, so it is sized for the deepest ones.
		nh = shape == "cyl" ? layout_.js_max(s.h, label.height + 40) : s.h
		dy = s.dy
	}
	v := new(View)
	v^ = {
		cell = {
			columns = kind == .Composite ? (block.columns.? or_else -1) : -1,
			span = kind == .Space ? 1 : (block.width_in_columns.? or_else 1),
			space = kind == .Space,
			head = head,
			nw = nw,
			nh = nh,
		},
		block = block,
		kind = kind,
		index = index,
		shape = shape,
		label = label,
		style = style,
		mask = mask,
		dx = dx,
		dy = dy,
	}
	return v
}

@(private = "file")
place :: proc(d: ^Drawing) -> ^shared.Error {
	for v in d.order {
		v.nw = d.widths[v.index]
	}
	d.content_w, d.content_h = layout(&d.root.cell, d.gap) or_return
	clear(&d.obstacles)
	clear(&d.titles)
	for v in d.order {
		if v.kind == .Leaf && is_fixed(v.shape) {
			v.bw = v.nw
			v.bh = v.nh
		} else if v.kind == .Arrow {
			v.bw = v.span > 1 ? v.w : v.nw
			v.bh = v.nh
		} else {
			v.bw = v.w
			v.bh = v.kind == .Leaf && is_wide(v.shape) ? v.nh : v.h
		}
		if v.kind == .Leaf && v.shape == "cyl" {
			v.dy = layout_.js_min(12, layout_.js_max(6, v.bw / 14)) / 2
		}
		if v.kind == .Leaf || v.kind == .Arrow {
			append(&d.obstacles, v)
		} else if v.head > 0 {
			append(&d.titles, Box{x = v.x, y = v.y - v.h / 2 + (v.head + d.gap) / 2 + 2, bw = v.label.width, bh = v.label.height})
		}
	}
	return nil
}

@(private = "file")
pair_key :: proc(d: ^Drawing, s, t: ^View) -> int {
	return min(s.index, t.index) * len(d.order) + max(s.index, t.index)
}

@(private = "file")
route :: proc(d: ^Drawing) {
	seen := make(map[int]int)
	clear(&d.routes)
	clear(&d.stacks)
	clear(&d.stack_keys)
	for i in 0 ..< len(d.drawn) {
		s, t := d.ends[i][0], d.ends[i][1]
		key := pair_key(d, s, t)
		total := d.pairs[key] or_else 1
		k := seen[key] or_else 0
		seen[key] = k + 1
		label := shared.layout_label(d.drawn[i].label.? or_else "", false, d.measurer, d.edge_size, WRAP)
		points: [dynamic]f64
		lx, ly: f64
		if s == t {
			arc := loop_arc(s, k + 1)
			lx = arc[0] + arc[2] + 6 + label.width / 2
			ly = arc[1] - arc[2] / 2
		} else {
			step: f64 = key in d.labelled ? shared.js_round(d.edge_size * 1.5) + 2 : 14
			points = route_edge(s, t, (f64(k) - f64(total - 1) / 2) * step, d.obstacles[:], d.check)
			n := len(points)
			// The label goes on the longer leg.
			first_leg := abs(points[2] - points[0]) + abs(points[3] - points[1])
			last_leg := abs(points[n - 2] - points[n - 4]) + abs(points[n - 1] - points[n - 3])
			at := n == 6 && last_leg > first_leg ? 2 : 0
			spot := label.width > 0 ? label_spot(points[:], at, label.width + 8, label.height, s, t, d.obstacles[:], d.check) : 0.5
			lx = points[at] + (points[at + 2] - points[at]) * spot
			ly = points[at + 1] + (points[at + 3] - points[at + 1]) * spot
			if label.width > 0 && total > 1 {
				d.legs[i] = {points[at], points[at + 1], points[at + 2], points[at + 3]}
				if stack, ok := &d.stacks[key]; ok {
					append(stack, i)
				} else {
					list := make([dynamic]int)
					append(&list, i)
					d.stacks[key] = list
					append(&d.stack_keys, key)
				}
			}
		}
		append(&d.routes, Route{edge = d.drawn[i], points = points, loop = s == t ? k + 1 : 0, label = label, lx = lx, ly = ly})
	}
}

@(private = "file")
settle :: proc(d: ^Drawing, grow: bool) -> bool {
	route(d)
	base := make(map[Gap_Key][dynamic]f64)
	grown := false
	for key in d.stack_keys {
		stack := d.stacks[key]
		if len(stack) < 2 {
			continue
		}
		s, t := d.ends[stack[0]][0], d.ends[stack[0]][1]
		short := stack_labels(stack[:], d.routes[:], d.legs[:], s, t, d.obstacles[:], d.titles[:], d.check)
		vertical := d.legs[stack[0]][0] == d.legs[stack[0]][2]
		// Keep columns narrow to fit the host in tight layouts.
		if grow && short > 0 && (vertical || !d.tight) && widen(d.parents[:], s, t, vertical, math.ceil(short), &base) {
			grown = true
		}
	}
	return grown
}

@(private = "file")
overlap :: proc(d: ^Drawing) -> f64 {
	area: f64 = 0
	for i in 0 ..< len(d.routes) {
		p := &d.routes[i]
		for j in i + 1 ..< len(d.routes) {
			q := &d.routes[j]
			pw := (p.label.width + 8) / 2
			qw := (q.label.width + 8) / 2
			w := layout_.js_min(p.lx + pw, q.lx + qw) - layout_.js_max(p.lx - pw, q.lx - qw)
			h :=
				layout_.js_min(p.ly + p.label.height / 2, q.ly + q.label.height / 2) -
				layout_.js_max(p.ly - p.label.height / 2, q.ly - q.label.height / 2)
			if p.label.width > 0 && q.label.width > 0 && w > 0 && h > 0 {
				area += w * h
			}
		}
	}
	return area
}

@(private = "file")
grow_to :: proc(d: ^Drawing, x, y, w, h: f64) {
	if x - w / 2 < d.min_x {
		d.min_x = x - w / 2
	}
	if x + w / 2 > d.max_x {
		d.max_x = x + w / 2
	}
	if y - h / 2 < d.min_y {
		d.min_y = y - h / 2
	}
	if y + h / 2 > d.max_y {
		d.max_y = y + h / 2
	}
}

// Finds the drawing's extent and gives its width.
@(private = "file")
bound :: proc(d: ^Drawing) -> f64 {
	d.min_x = 0
	d.min_y = 0
	d.max_x = d.content_w
	d.max_y = d.content_h
	for i in 0 ..< len(d.routes) {
		r := &d.routes[i]
		if r.loop > 0 {
			arc := loop_arc(d.ends[i][0], r.loop)
			grow_to(d, arc[0], arc[1], 2 * arc[2] + 2, 2 * arc[2] + 2)
		}
		if r.label.width > 0 {
			grow_to(d, r.lx, r.ly, r.label.width + 8, r.label.height)
		}
	}
	return d.max_x - d.min_x
}

@(private = "file")
draw :: proc(db: ^Block_Db, config: shared.Config, options: shared.Render_Options, tight: bool) -> (result: shared.Rendered, err: ^shared.Error) {
	size := options.font_size.? or_else 16
	edge_size := shared.js_round(size * 0.875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	icons := options.icons
	section_value, _ := shared.yaml_get(config, "block")
	section, _ := shared.yaml_record(section_value)
	configured_value, _ := shared.yaml_get(section, "padding")
	configured, is_number := configured_value.(f64)
	gap := layout_.js_min(is_number && configured >= 0 ? layout_.js_min(configured, 200) : GAP, tight ? 6 : math.INF_F64)
	wrap: f64 = tight ? 80 : WRAP

	d := new(Drawing)
	d^ = {
		db        = db,
		options   = options,
		measurer  = measurer,
		size      = size,
		edge_size = edge_size,
		gap       = gap,
		wrap      = wrap,
		tight     = tight,
	}

	root := view(d, db.root, 0)
	root.nw = 0
	root.nh = 0
	d.root = root
	d.order = make([dynamic]^View)
	append(&d.order, root)
	d.parents = make([dynamic]^View)
	append(&d.parents, nil)
	d.by_id = make(map[string]^View)
	for i := 0; i < len(d.order); i += 1 {
		parent := d.order[i]
		if parent.kind != .Composite {
			continue
		}
		for child in parent.block.children {
			v := view(d, child, len(d.order))
			append(&parent.children, &v.cell)
			append(&d.parents, parent)
			append(&d.order, v)
			if v.kind != .Space {
				d.by_id[child.id.? or_else ""] = v
			}
		}
	}

	d.obstacles = make([dynamic]^View)
	d.titles = make([dynamic]Box)
	// Layout keeps the widest a container has been, so each run starts from the widths it needs.
	d.widths = make([dynamic]f64, len(d.order))
	for v in d.order {
		d.widths[v.index] = v.nw
	}
	place(d) or_return

	// Edges between the same two blocks are spread apart instead of drawn on top of each other.
	d.pairs = make(map[int]int)
	d.labelled = make(map[int]bool)
	d.ends = make([dynamic][2]^View)
	d.drawn = make([dynamic]^Block)
	for edge in db.edges {
		s, has_s := d.by_id[edge.start.? or_else ""]
		t, has_t := d.by_id[edge.end.? or_else ""]
		if !has_s || !has_t {
			continue
		}
		key := pair_key(d, s, t)
		d.pairs[key] = (d.pairs[key] or_else 0) + 1
		if label, ok := edge.label.?; ok && label != "" {
			d.labelled[key] = true
		}
		append(&d.ends, [2]^View{s, t})
		append(&d.drawn, edge)
	}
	d.check = f64(len(d.drawn)) * f64(len(d.obstacles)) <= OBSTACLE_BUDGET
	d.routes = make([dynamic]Route)
	d.stacks = make(map[int][dynamic]int)
	d.stack_keys = make([dynamic]int)
	d.legs = make([dynamic][4]f64, len(d.drawn))

	if settle(d, f64(len(d.drawn)) * f64(len(d.drawn)) <= OBSTACLE_BUDGET) {
		before := overlap(d)
		narrow := bound(d)
		// A container stretched by its row gives some of a new gap back, so the gap may take a few rounds.
		grown := true
		for round := 0; round < 3 && grown; round += 1 {
			place(d) or_return
			grown = settle(d, round < 2)
		}
		// The drawing only grows if that leaves less of the labels covering each other, and within maxWidth.
		wide := bound(d)
		max_width, has_max := options.max_width.?
		room := has_max && max_width > 0 ? max_width : math.INF_F64
		if overlap(d) > before - 1 || (wide > narrow && math.ceil(wide + 2 * pad) > room) {
			for v in d.order {
				v.row_gaps = nil
				v.col_gaps = nil
			}
			place(d) or_return
			settle(d, false)
		}
	}

	bound(d)

	title := shared.title_label(db.title.? or_else "", measurer, size, tight ? common.title_room(options) : 4000)
	title_height := title.height > 0 ? title.height + 12 : 0
	inner := layout_.js_max(d.max_x - d.min_x, title.width)
	ox := pad - d.min_x + (inner - (d.max_x - d.min_x)) / 2
	oy := pad + title_height - d.min_y
	for v in d.order {
		v.x += ox
		v.y += oy
	}
	width := math.ceil(inner + 2 * pad)
	height := math.ceil(d.max_y - d.min_y + title_height + 2 * pad)

	clusters := strings.builder_make()
	nodes := strings.builder_make()
	fills := make([dynamic]shared.Fill)
	for i in 1 ..< len(d.order) {
		v := d.order[i]
		if v.kind == .Space {
			continue
		}
		classes := shared.class_names(strings.join(v.block.classes[:], " "))
		id := shared.esc_text(v.block.id.? or_else "")
		if v.kind == .Composite {
			top := v.y - v.h / 2
			if shared.paints(v.style.shape) {
				append(&fills, shared.Fill{box = {v.x - v.w / 2, top, v.x + v.w / 2, top + v.h}, shape = v.style.shape})
			}
			strings.write_string(&clusters, `<g class="diagram-cluster`)
			strings.write_string(&clusters, classes)
			strings.write_string(&clusters, `" data-id="`)
			strings.write_string(&clusters, id)
			strings.write_string(&clusters, `"><rect x="`)
			strings.write_string(&clusters, shared.num(v.x - v.w / 2))
			strings.write_string(&clusters, `" y="`)
			strings.write_string(&clusters, shared.num(top))
			strings.write_string(&clusters, `" width="`)
			strings.write_string(&clusters, shared.num(v.w))
			strings.write_string(&clusters, `" height="`)
			strings.write_string(&clusters, shared.num(v.h))
			strings.write_string(&clusters, `" fill="var(--_a)"`)
			strings.write_string(&clusters, shared.sets_fill(v.style.shape) ? "" : ` fill-opacity="0.5"`)
			strings.write_string(&clusters, ` stroke="var(--_b)"`)
			strings.write_string(&clusters, shared.rounded(v.style.shape))
			strings.write_string(&clusters, "/>")
			strings.write_string(
				&clusters,
				shared.label_svg(
					v.label,
					v.x,
					top + (v.head + gap) / 2 + 2,
					strings.concatenate({` class="diagram-cluster-label"`, shared.ink_fill(v.style, "var(--_m)"), v.style.text}),
					icons,
				),
			)
			strings.write_string(&clusters, "</g>")
			continue
		}
		arrow := v.kind == .Arrow
		label := v.label
		// Reuse a wider cell without changing the node size or the routes computed from it.
		if v.span > 1 && v.label.width > 0 && len(v.label.lines) > 1 && v.bw > v.nw && (arrow || !is_fixed(v.shape)) {
			room := v.label.width + (v.bw - v.nw)
			label = shared.layout_label(v.block.label.? or_else "", false, measurer, v.label.size, room, text_style_of(v.style))
		}
		strings.write_string(&nodes, `<g class="diagram-node diagram-shape-`)
		strings.write_string(&nodes, arrow ? "block-arrow" : v.shape)
		strings.write_string(&nodes, classes)
		strings.write_string(&nodes, `" data-id="`)
		strings.write_string(&nodes, id)
		strings.write_string(&nodes, `" transform="translate(`)
		strings.write_string(&nodes, shared.num(v.x))
		strings.write_byte(&nodes, ',')
		strings.write_string(&nodes, shared.num(v.y))
		strings.write_string(&nodes, `)">`)
		strings.write_string(
			&nodes,
			arrow ? draw_arrow(v.mask, v.bw, v.bh, strings.concatenate({SHAPE_ATTRS, v.style.shape})) : shared.draw_shape(v.shape, v.bw, v.bh, strings.concatenate({SHAPE_ATTRS, v.style.shape}), strings.concatenate({LINE_ATTRS, v.style.line})),
		)
		strings.write_string(
			&nodes,
			shared.label_svg(
				label,
				v.dx,
				v.dy,
				strings.concatenate({` class="diagram-label"`, arrow || shared.shape_filled(v.shape) ? shared.ink_fill(v.style) : "", v.style.text}),
				icons,
			),
		)
		strings.write_string(&nodes, "</g>")
	}

	casings := strings.builder_make()
	edges := strings.builder_make()
	labels := strings.builder_make()
	for i in 0 ..< len(d.routes) {
		r := &d.routes[i]
		edge := r.edge
		start_type := edge.arrow_type_start.? or_else ""
		end_type := edge.arrow_type_end.? or_else ""
		path: shared.Edge_Path
		if r.loop > 0 {
			path = loop_path(d.ends[i][0], r.loop, shared.marker_trim(start_type), shared.marker_trim(end_type))
		} else {
			for k := 0; k < len(r.points); k += 2 {
				r.points[k] += ox
				r.points[k + 1] += oy
			}
			path = trace(r.points[:], shared.marker_trim(start_type), shared.marker_trim(end_type))
		}
		tips := [4]f64{path.sx, path.sy, path.ex, path.ey}
		over, has_over := shared.over_fills(path.d, tips[:], fills[:]).?
		thick := (edge.thickness.? or_else "") == "thick"
		if has_over && over == "" {
			strings.write_string(&casings, shared.edge_casing(path, start_type, end_type, "", thick))
		}
		id := shared.esc_text(edge.id.? or_else "")
		truthy := has_over && over != ""
		color := truthy ? over : "var(--_l)"
		strings.write_string(&edges, `<g class="diagram-edge" data-id="`)
		strings.write_string(&edges, id)
		strings.write_byte(&edges, '"')
		if truthy {
			strings.write_string(&edges, ` stroke="`)
			strings.write_string(&edges, over)
			strings.write_byte(&edges, '"')
		}
		strings.write_string(&edges, `><path d="`)
		strings.write_string(&edges, path.d)
		strings.write_byte(&edges, '"')
		if thick {
			strings.write_string(&edges, ` stroke-width="2.5"`)
		}
		if (edge.pattern.? or_else "") == "dotted" {
			strings.write_string(&edges, ` stroke-dasharray="3 4"`)
		}
		strings.write_string(&edges, "/>")
		strings.write_string(&edges, shared.marker(start_type, path.sx, path.sy, path.sdx, path.sdy, color))
		strings.write_string(&edges, shared.marker(end_type, path.ex, path.ey, path.edx, path.edy, color))
		strings.write_string(&edges, "</g>")
		if r.label.width > 0 {
			x := r.lx + ox
			y := r.ly + oy
			strings.write_string(&labels, shared.edge_label_svg(edge.id.? or_else "", r.label, x, y, "", icons))
		}
	}

	cluster_text := strings.to_string(clusters)
	edge_text := strings.to_string(edges)
	label_text := strings.to_string(labels)
	svg := shared.svg_document(
		"block",
		width,
		height,
		size,
		options,
		{},
		strings.concatenate(
			{
				shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
				cluster_text != "" ? strings.concatenate({`<g class="diagram-clusters">`, cluster_text, "</g>"}) : "",
				shared.casings_svg(strings.to_string(casings)),
				edge_text != "" ? strings.concatenate({`<g class="diagram-edges" fill="none" stroke="var(--_l)" stroke-linecap="round">`, edge_text, "</g>"}) : "",
				`<g class="diagram-nodes">`,
				strings.to_string(nodes),
				"</g>",
				label_text != "" ? strings.concatenate({`<g class="diagram-edge-labels" font-size="`, shared.js_number(edge_size), `">`, label_text, "</g>"}) : "",
			},
		),
	)

	return {svg = svg, width = width, height = height}, nil
}
