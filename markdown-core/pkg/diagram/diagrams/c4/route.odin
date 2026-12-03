// Port of src/diagrams/c4/route.ts.
package diagram_c4

import "core:math"
import "core:strings"
import shared "../../shared"
import layout "../../layout"

// A laid out shape or boundary: top-left corner, size, and the shared shape it is drawn as.
Box :: struct {
	x:    f64,
	y:    f64,
	w:    f64,
	h:    f64,
	form: string,
}

Route :: struct {
	d:      string,
	// Where the markers go: the tip, and the way it points.
	sx:     f64,
	sy:     f64,
	sdx:    f64,
	sdy:    f64,
	ex:     f64,
	ey:     f64,
	edx:    f64,
	edy:    f64,
	// The stretch the label may sit on.
	x0:     f64,
	y0:     f64,
	x1:     f64,
	y1:     f64,
	// The side of that stretch the label is pushed to, as a unit vector; zero centers it on the stretch.
	nx:     f64,
	ny:     f64,
	// When set, the label stays over the line and moves that way by at most this much.
	lean:   f64,
	// The widest the label should be.
	room:   f64,
	// The corners of the line, as x, y pairs.
	points: []f64,
}

@(private = "file")
LOOP :: 28
LANE :: 20
@(private = "file")
LANE_STEP :: 7
@(private = "file")
CORNER :: 8
// A wide label on an upright lane leans this far out from it, to the middle of the gap between columns.
@(private = "file")
LEAN :: 30
// Label widths that fit the gap between two columns, and where there is room to spare.
NARROW :: 88
@(private = "file")
WIDE :: 160
// The space a label's background adds to the width of its text.
LABEL_PAD :: 8
// The shared person shape: a head of radius 13 centered 14 below the top, over a body that starts 26 below it.
HEAD :: 26

@(private = "file")
INF :: math.INF_F64

// The cap radii drawShape uses for the two cylinders.
cyl_ry :: proc(w: f64) -> f64 {
	return layout.js_min(12, layout.js_max(6, w / 14))
}
queue_rx :: proc(h: f64) -> f64 {
	return layout.js_min(12, h / 4)
}


js_min :: layout.js_min
js_max :: layout.js_max

// How far along the segment from (px, py) by (dx, dy) it first meets the rectangle; Infinity when it misses.
@(private = "file")
hit_rect :: proc(x0, y0, x1, y1, px, py, dx, dy: f64) -> f64 {
	enter: f64 = 0
	leave: f64 = 1
	if dx == 0 {
		if px < x0 || px > x1 {
			return INF
		}
	} else {
		a := (x0 - px) / dx
		b := (x1 - px) / dx
		enter = js_max(enter, js_min(a, b))
		leave = js_min(leave, js_max(a, b))
	}
	if dy == 0 {
		if py < y0 || py > y1 {
			return INF
		}
	} else {
		a := (y0 - py) / dy
		b := (y1 - py) / dy
		enter = js_max(enter, js_min(a, b))
		leave = js_min(leave, js_max(a, b))
	}
	return enter <= leave ? enter : INF
}

@(private = "file")
hit_ellipse :: proc(cx, cy, rx, ry, px, py, dx, dy: f64) -> f64 {
	ux := dx / rx
	uy := dy / ry
	vx := (px - cx) / rx
	vy := (py - cy) / ry
	a := ux * ux + uy * uy
	b := 2 * (ux * vx + uy * vy)
	c := vx * vx + vy * vy - 1
	disc := b * b - 4 * a * c
	if a == 0 || disc < 0 {
		return INF
	}
	t := (-b - math.sqrt(disc)) / (2 * a)
	return t >= 0 && t <= 1 ? t : c <= 0 ? 0 : INF
}

// Where a segment from outside first meets the outline of a shape, as a fraction of the segment.
@(private = "file")
hit :: proc(box: ^Box, px, py, qx, qy: f64) -> f64 {
	x, y, w, h := box.x, box.y, box.w, box.h
	dx := qx - px
	dy := qy - py
	if box.form == "person" {
		return js_min(hit_rect(x, y + HEAD, x + w, y + h, px, py, dx, dy), hit_ellipse(x + w / 2, y + 14, 13, 13, px, py, dx, dy))
	}
	if box.form == "cyl" {
		ry := cyl_ry(w)
		return js_min(
			js_min(hit_rect(x, y + ry, x + w, y + h - ry, px, py, dx, dy), hit_ellipse(x + w / 2, y + ry, w / 2, ry, px, py, dx, dy)),
			hit_ellipse(x + w / 2, y + h - ry, w / 2, ry, px, py, dx, dy),
		)
	}
	if box.form == "h-cyl" {
		rx := queue_rx(h)
		return js_min(
			js_min(hit_rect(x + rx, y, x + w - rx, y + h, px, py, dx, dy), hit_ellipse(x + rx, y + h / 2, rx, h / 2, px, py, dx, dy)),
			hit_ellipse(x + w - rx, y + h / 2, rx, h / 2, px, py, dx, dy),
		)
	}
	return hit_rect(x, y, x + w, y + h, px, py, dx, dy)
}

crosses :: proc(points: []f64, x0, y0, x1, y1: f64) -> bool {
	for i := 2; i < len(points); i += 2 {
		px := points[i - 2]
		py := points[i - 1]
		if hit_rect(x0, y0, x1, y1, px, py, points[i] - px, points[i + 1] - py) <= 1 {
			return true
		}
	}
	return false
}

@(private = "file")
contains :: proc(outer: ^Box, inner: ^Box) -> bool {
	return outer.x <= inner.x && outer.y <= inner.y && outer.x + outer.w >= inner.x + inner.w && outer.y + outer.h >= inner.y + inner.h
}

// The straight line from a to b: x, y of its start, then of its end.
@(private = "file")
connect :: proc(a: ^Box, b: ^Box, shift: f64) -> [4]f64 {
	ax := a.x + a.w / 2
	ay := a.y + a.h / 2
	bx := b.x + b.w / 2
	by := b.y + b.h / 2
	down := contains(a, b)
	if down || contains(b, a) {
		// One holds the other: a short line from the nearest side of the outer box.
		outer := down ? a : b
		inner := down ? b : a
		ix := inner.x + inner.w / 2
		iy := inner.y + inner.h / 2
		left := inner.x - outer.x
		right := outer.x + outer.w - inner.x - inner.w
		top := inner.y - outer.y
		bottom := outer.y + outer.h - inner.y - inner.h
		least := js_min(js_min(left, right), js_min(top, bottom))
		ox := least == left ? outer.x : least == right ? outer.x + outer.w : ix
		oy := least == left || least == right ? iy : least == bottom ? outer.y + outer.h : outer.y
		t := js_min(hit(inner, ox, oy, ix, iy), 1)
		mx := ox + (ix - ox) * t
		my := oy + (iy - oy) * t
		return down ? {ox, oy, mx, my} : {mx, my, ox, oy}
	}

	px := ax
	py := ay
	qx := bx
	qy := by
	// Shapes that share a column or a row are joined by an upright or level line through the shared span.
	x0 := js_max(a.x, b.x)
	x1 := js_min(a.x + a.w, b.x + b.w)
	y0 := js_max(a.y, b.y)
	y1 := js_min(a.y + a.h, b.y + b.h)
	if x0 < x1 {
		px = (x0 + x1) / 2
		qx = px
	} else if y0 < y1 {
		py = (y0 + y1) / 2
		qy = py
	}
	len := layout.js_or(layout.js_hypot(qx - px, qy - py), 1)
	nx := (-(qy - py) / len) * shift
	ny := ((qx - px) / len) * shift
	ta := hit(a, qx + nx, qy + ny, px + nx, py + ny)
	tb := hit(b, px + nx, py + ny, qx + nx, qy + ny)
	if ta <= 1 && tb <= 1 {
		px += nx
		py += ny
		qx += nx
		qy += ny
	} else {
		px = ax
		py = ay
		qx = bx
		qy = by
		ta = js_min(hit(a, qx, qy, px, py), 1)
		tb = js_min(hit(b, px, py, qx, qy), 1)
	}
	return {qx + (px - qx) * ta, qy + (py - qy) * ta, px + (qx - px) * tb, py + (qy - py) * tb}
}

// Parallel stretches closer than this read as one line, and a line this close to a boundary's frame
// reads as part of it.
@(private = "file")
NEAR :: 6
@(private = "file")
FRAME_NEAR :: 3
@(private = "file")
PORT_STEP :: 12

// What the routes drawn so far take up, so that the next keeps apart from them: upright stretches
// as x, top, bottom; level ones as y, left, right; and where lines leave or reach each side of a shape.
Lanes :: struct {
	upright:  [dynamic]f64,
	level:    [dynamic]f64,
	frames:   [2][dynamic]f64,
	taken:    map[^Box][dynamic]f64,
	// Routes that found no lane of their own: a line left straight behind a shape, or a lane that
	// runs along another.
	squeezed: int,
}

lanes_make :: proc() -> ^Lanes {
	l := new(Lanes)
	l.upright = make([dynamic]f64)
	l.level = make([dynamic]f64)
	l.frames = {make([dynamic]f64), make([dynamic]f64)}
	l.taken = make(map[^Box][dynamic]f64)
	return l
}

lanes_free :: proc(l: ^Lanes, upright: bool, at: f64, a0, a1: f64) -> bool {
	lo := js_min(a0, a1)
	hi := js_max(a0, a1)
	near :: proc(list: []f64, gap: f64, at, lo, hi: f64) -> bool {
		for i := 0; i < len(list); i += 3 {
			if abs(list[i] - at) < gap && list[i + 1] < hi && list[i + 2] > lo {
				return true
			}
		}
		return false
	}
	return !near(upright ? l.upright[:] : l.level[:], NEAR, at, lo, hi) && !near(l.frames[upright ? 0 : 1][:], FRAME_NEAR, at, lo, hi)
}

lanes_crossings :: proc(l: ^Lanes, points: []f64) -> int {
	count := 0
	for i := 2; i < len(points); i += 2 {
		upright := points[i] == points[i - 2]
		at := upright ? points[i] : points[i + 1]
		lo := js_min(upright ? points[i - 1] : points[i - 2], upright ? points[i + 1] : points[i])
		hi := js_max(upright ? points[i - 1] : points[i - 2], upright ? points[i + 1] : points[i])
		list := upright ? l.level[:] : l.upright[:]
		for j := 0; j < len(list); j += 3 {
			if list[j] > lo && list[j] < hi && list[j + 1] < at && list[j + 2] > at {
				count += 1
			}
		}
	}
	return count
}

lanes_frame :: proc(l: ^Lanes, box: ^Box) {
	append(&l.frames[0], box.x, box.y, box.y + box.h, box.x + box.w, box.y, box.y + box.h)
	append(&l.frames[1], box.y, box.x, box.x + box.w, box.y + box.h, box.x, box.x + box.w)
}

lanes_take :: proc(l: ^Lanes, points: []f64) {
	for i := 2; i < len(points); i += 2 {
		if points[i] == points[i - 2] {
			append(&l.upright, points[i], js_min(points[i - 1], points[i + 1]), js_max(points[i - 1], points[i + 1]))
		} else if points[i + 1] == points[i - 1] {
			append(&l.level, points[i + 1], js_min(points[i - 2], points[i]), js_max(points[i - 2], points[i]))
		}
	}
}

// Where on one side of a shape (0 left, 1 right, 2 top, 3 bottom) a line can leave or arrive,
// between lo and hi: the places clear of the lines already there, nearest `want` first.
lanes_ports :: proc(l: ^Lanes, box: ^Box, side: int, want: f64, lo, hi: f64) -> []f64 {
	used := l.taken[box][:]
	out := make([dynamic]f64)
	for k := 0; k < 9 && len(out) < 4; k += 1 {
		at := want + f64(k & 1 != 0 ? 1 : -1) * math.ceil(f64(k) / 2) * PORT_STEP
		if at < lo || at > hi {
			continue
		}
		clear := true
		for i := 0; i < len(used); i += 2 {
			if used[i] == f64(side) && abs(used[i + 1] - at) < PORT_STEP {
				clear = false
			}
		}
		if clear {
			append(&out, at)
		}
	}
	if len(out) == 0 {
		append(&out, want)
	}
	return out[:]
}

lanes_claim :: proc(l: ^Lanes, box: ^Box, side: int, at: f64) {
	if used, ok := &l.taken[box]; ok {
		append(used, f64(side), at)
	} else {
		list := make([dynamic]f64)
		append(&list, f64(side), at)
		l.taken[box] = list
	}
}

@(private = "file")
path :: proc(points: []f64, start_trim, end_trim: f64) -> string {
	n := len(points)
	ux := layout.js_sign(points[2] - points[0])
	uy := layout.js_sign(points[3] - points[1])
	b := strings.builder_make()
	strings.write_string(&b, "M")
	strings.write_string(&b, shared.num(points[0] + ux * start_trim))
	strings.write_string(&b, ",")
	strings.write_string(&b, shared.num(points[1] + uy * start_trim))
	for i := 2; i < n - 2; i += 2 {
		x := points[i]
		y := points[i + 1]
		ix := layout.js_sign(x - points[i - 2])
		iy := layout.js_sign(y - points[i - 1])
		ox := layout.js_sign(points[i + 2] - x)
		oy := layout.js_sign(points[i + 3] - y)
		r := js_min(js_min(CORNER, abs(x - points[i - 2] + y - points[i - 1]) / 2), abs(points[i + 2] - x + points[i + 3] - y) / 2)
		// NaN is false in the upstream's test.
		if ix != 0 && ix == ix {
			strings.write_string(&b, "H")
			strings.write_string(&b, shared.num(x - ix * r))
		} else {
			strings.write_string(&b, "V")
			strings.write_string(&b, shared.num(y - iy * r))
		}
		strings.write_string(&b, "Q")
		strings.write_string(&b, shared.num(x))
		strings.write_string(&b, ",")
		strings.write_string(&b, shared.num(y))
		strings.write_string(&b, " ")
		strings.write_string(&b, shared.num(x + ox * r))
		strings.write_string(&b, ",")
		strings.write_string(&b, shared.num(y + oy * r))
	}
	lx := layout.js_sign(points[n - 2] - points[n - 4])
	ly := layout.js_sign(points[n - 1] - points[n - 3])
	if lx != 0 && lx == lx {
		strings.write_string(&b, "H")
		strings.write_string(&b, shared.num(points[n - 2] - lx * end_trim))
	} else {
		strings.write_string(&b, "V")
		strings.write_string(&b, shared.num(points[n - 1] - ly * end_trim))
	}
	return strings.to_string(b)
}

@(private = "file")
clear_of :: proc(points: []f64, others: []^Box, a: ^Box, b: ^Box) -> bool {
	for other in others {
		if other != a && other != b && crosses(points, other.x, other.y, other.x + other.w, other.y + other.h) {
			return false
		}
	}
	return true
}

// The route for a line with corners through `points`, from a's outline to b's. `along` is the
// stretch its label sits on. The upstream's `label` is the fields after it, which it spreads
// over the defaults.
@(private = "file")
bent :: proc(points: []f64, along: int, start_trim, end_trim: f64, room: f64, nx: f64 = 0, lean: f64 = 0) -> Route {
	n := len(points)
	return {
		d = path(points, start_trim, end_trim),
		sx = points[0],
		sy = points[1],
		sdx = -layout.js_sign(points[2] - points[0]),
		sdy = -layout.js_sign(points[3] - points[1]),
		ex = points[n - 2],
		ey = points[n - 1],
		edx = layout.js_sign(points[n - 2] - points[n - 4]),
		edy = layout.js_sign(points[n - 1] - points[n - 3]),
		x0 = points[along],
		y0 = points[along + 1],
		x1 = points[along + 2],
		y1 = points[along + 3],
		nx = nx,
		ny = 0,
		lean = lean,
		room = room,
		points = points,
	}
}

@(private = "file")
across :: proc(lo, hi: f64) -> []f64 {
	out := make([dynamic]f64)
	mid := (lo + hi) / 2
	step := js_max(LANE_STEP, (hi - lo) / 4)
	for k := 0; k < 9; k += 1 {
		at := mid + f64(k & 1 != 0 ? 1 : -1) * math.ceil(f64(k) / 2) * step
		if at >= lo + NEAR && at <= hi - NEAR {
			append(&out, at)
		}
	}
	return out[:]
}

@(private = "file")
Elbow :: struct {
	points:  []f64,
	cost:    f64,
	upright: bool,
	sides:   [2]int,
}

@(private = "file")
Elbow_Search :: struct {
	a, b:   ^Box,
	others: []^Box,
	lanes:  ^Lanes,
	best:   Maybe(Elbow),
}

@(private = "file")
consider :: proc(s: ^Elbow_Search, points: []f64, upright: bool, sides: [2]int) -> bool {
	if !clear_of(points, s.others, s.a, s.b) {
		return false
	}
	for i := 2; i < len(points); i += 2 {
		up := points[i] == points[i - 2]
		if !lanes_free(s.lanes, up, up ? points[i] : points[i + 1], up ? points[i - 1] : points[i - 2], up ? points[i + 1] : points[i]) {
			return false
		}
	}
	cost := f64(lanes_crossings(s.lanes, points)) * 1e6
	for i := 2; i < len(points); i += 2 {
		cost += abs(points[i] - points[i - 2]) + abs(points[i + 1] - points[i - 1])
	}
	best, has := s.best.?
	if !has || cost < best.cost {
		s.best = Elbow{points, cost, upright, sides}
		return true
	}
	return false
}

@(private = "file")
elbow :: proc(a: ^Box, b: ^Box, others: []^Box, lanes: ^Lanes, start_trim, end_trim: f64) -> (Route, bool) {
	ax := a.x + a.w / 2
	ay := a.y + a.h / 2
	bx := b.x + b.w / 2
	by := b.y + b.h / 2
	s := Elbow_Search {
		a      = a,
		b      = b,
		others = others,
		lanes  = lanes,
	}
	if a.x + a.w <= b.x || b.x + b.w <= a.x {
		right := bx > ax
		down := layout.js_sign(by - ay)
		sides: [2]int = right ? {1, 0} : {0, 1}
		lanes_across := across(right ? a.x + a.w : b.x + b.w, right ? b.x : a.x)
		search: for y0 in lanes_ports(lanes, a, sides[0], ay + (down * a.h) / 4, a.y + 8, a.y + a.h - 8) {
			for y1 in lanes_ports(lanes, b, sides[1], by - (down * b.h) / 4, b.y + 8, b.y + b.h - 8) {
				for lane in lanes_across {
					x0 := lane + (ax - lane) * js_min(hit(a, lane, y0, ax, y0), 1)
					x1 := lane + (bx - lane) * js_min(hit(b, lane, y1, bx, y1), 1)
					points := make([]f64, 8)
					points[0], points[1], points[2], points[3] = x0, y0, lane, y0
					points[4], points[5], points[6], points[7] = lane, y1, x1, y1
					if consider(&s, points, true, sides) {
						break search
					}
				}
			}
		}
	}
	if a.y + a.h <= b.y || b.y + b.h <= a.y {
		below := by > ay
		sideways := layout.js_sign(bx - ax)
		sides: [2]int = below ? {3, 2} : {2, 3}
		lanes_across := across(below ? a.y + a.h : b.y + b.h, below ? b.y : a.y)
		search2: for x0 in lanes_ports(lanes, a, sides[0], ax + (sideways * a.w) / 4, a.x + 8, a.x + a.w - 8) {
			for x1 in lanes_ports(lanes, b, sides[1], bx - (sideways * b.w) / 4, b.x + 8, b.x + b.w - 8) {
				for lane in lanes_across {
					y0 := lane + (ay - lane) * js_min(hit(a, x0, lane, x0, ay), 1)
					y1 := lane + (by - lane) * js_min(hit(b, x1, lane, x1, by), 1)
					points := make([]f64, 8)
					points[0], points[1], points[2], points[3] = x0, y0, x0, lane
					points[4], points[5], points[6], points[7] = x1, lane, x1, y1
					if consider(&s, points, false, sides) {
						break search2
					}
				}
			}
		}
	}
	best, ok := s.best.?
	if !ok {
		return {}, false
	}
	points, upright, sides := best.points, best.upright, best.sides
	lanes_take(lanes, points)
	lanes_claim(lanes, a, sides[0], upright ? points[1] : points[0])
	lanes_claim(lanes, b, sides[1], upright ? points[7] : points[6])
	// The label sits on the middle stretch, across the gap.
	return bent(points, 2, start_trim, end_trim, upright ? NARROW : WIDE), true
}

// The route on one side of a detour (`along` in the upstream's `route`).
@(private = "file")
Way :: struct {
	points: []f64,
	side:   int,
	p0:     f64,
	p1:     f64,
	step:   int,
}

// The data of the upstream's closures in the detour of `route`.
@(private = "file")
Detour :: struct {
	a, b:           ^Box,
	others:         []^Box,
	lanes:          ^Lanes,
	upright:        bool,
	sx, sy, ex, ey: f64,
	lo, hi:         f64,
	ax, ay, bx, by: f64,
	towards:        f64,
}

@(private = "file")
lane_on :: proc(d: ^Detour, forward: bool) -> f64 {
	lane := forward ? -INF : INF
	widen :: proc(d: ^Detour, lane: ^f64, forward: bool, box: ^Box) {
		edge := d.upright ? box.x : box.y
		lane^ = forward ? js_max(lane^, edge + (d.upright ? box.w : box.h)) : js_min(lane^, edge)
	}
	widen(d, &lane, forward, d.a)
	widen(d, &lane, forward, d.b)
	for other in d.others {
		if other != d.a &&
		   other != d.b &&
		   hit_rect(other.x, other.y, other.x + other.w, other.y + other.h, d.sx, d.sy, d.ex - d.sx, d.ey - d.sy) <= 1 {
			widen(d, &lane, forward, other)
		}
	}
	return lane
}

@(private = "file")
outside :: proc(d: ^Detour, forward: bool, lane: f64) -> bool {
	for other in d.others {
		if other == d.a || other == d.b {
			continue
		}
		near := d.upright ? other.y < d.hi && other.y + other.h > d.lo : other.x < d.hi && other.x + other.w > d.lo
		start := d.upright ? other.x : other.y
		end := start + (d.upright ? other.w : other.h)
		if near && (forward ? end > lane : start < lane) {
			return false
		}
	}
	return true
}

@(private = "file")
points_at :: proc(d: ^Detour, at, p0, p1: f64) -> []f64 {
	a, b := d.a, d.b
	out := make([]f64, 8)
	if d.upright {
		x0 := at + (d.ax - at) * js_min(hit(a, at, p0, d.ax, p0), 1)
		x1 := at + (d.bx - at) * js_min(hit(b, at, p1, d.bx, p1), 1)
		out[0], out[1], out[2], out[3], out[4], out[5], out[6], out[7] = x0, p0, at, p0, at, p1, x1, p1
		return out
	}
	y0 := at + (d.ay - at) * js_min(hit(a, p0, at, p0, d.ay), 1)
	y1 := at + (d.by - at) * js_min(hit(b, p1, at, p1, d.by), 1)
	out[0], out[1], out[2], out[3], out[4], out[5], out[6], out[7] = p0, y0, p0, at, p1, at, p1, y1
	return out
}

// The route on one side: each end leaves its shape a quarter of the way from the middle towards
// the other, clear of the straight lines that meet the middle of that side and of other routes
// there. The lane runs a little further out for each route already along that gap, and never
// behind a shape. `step` is how many lanes out it went; 5 when none was free.
@(private = "file")
way_along :: proc(d: ^Detour, forward: bool) -> Way {
	a, b, lanes := d.a, d.b, d.lanes
	lane := lane_on(d, forward)
	sgn: f64 = forward ? 1 : -1
	side := d.upright ? (forward ? 1 : 0) : forward ? 3 : 2
	p0 :=
		d.upright ? lanes_ports(lanes, a, side, d.ay + (d.towards * a.h) / 4, a.y + 8, a.y + a.h - 8)[0] : lanes_ports(lanes, a, side, d.ax + (d.towards * a.w) / 4, a.x + 8, a.x + a.w - 8)[0]
	p1 :=
		d.upright ? lanes_ports(lanes, b, side, d.by - (d.towards * b.h) / 4, b.y + 8, b.y + b.h - 8)[0] : lanes_ports(lanes, b, side, d.bx - (d.towards * b.w) / 4, b.x + 8, b.x + b.w - 8)[0]
	points := points_at(d, lane + sgn * LANE, p0, p1)
	for k := 0; k <= 4; k += 1 {
		at := lane + sgn * (LANE + f64(k) * LANE_STEP)
		tried := points_at(d, at, p0, p1)
		if !clear_of(tried, d.others, a, b) {
			continue
		}
		points = tried
		if lanes_free(lanes, d.upright, at, p0, p1) {
			return {points, side, p0, p1, k}
		}
	}
	return {points, side, p0, p1, 5}
}

// Routes a relation from a to b. `shift` moves the line sideways when another runs the opposite way.
// `others` are the shapes to steer clear of; with `careful` false the upstream's undefined, which
// skips that check. `lanes` holds what the routes before it take up, so that this one keeps apart
// from them.
route :: proc(a: ^Box, b: ^Box, shift: f64, careful: bool, others: []^Box, lanes: ^Lanes, start_trim, end_trim: f64) -> Route {
	if a == b {
		spread := js_min(a.h / 2 - 4, 10)
		len := layout.js_hypot(LOOP, spread)
		x := a.x + a.w
		cy := a.y + a.h / 2
		ux := LOOP / len
		uy := spread / len
		return {
			d = strings.concatenate(
				{
					"M",
					shared.num(x + ux * start_trim),
					",",
					shared.num(cy - spread - uy * start_trim),
					"C",
					shared.num(x + LOOP),
					",",
					shared.num(cy - spread * 2),
					" ",
					shared.num(x + LOOP),
					",",
					shared.num(cy + spread * 2),
					" ",
					shared.num(x + ux * end_trim),
					",",
					shared.num(cy + spread + uy * end_trim),
				},
			),
			sx = x,
			sy = cy - spread,
			sdx = -ux,
			sdy = uy,
			ex = x,
			ey = cy + spread,
			edx = -ux,
			edy = -uy,
			x0 = x + LOOP + 4,
			y0 = cy,
			x1 = x + LOOP + 4,
			y1 = cy,
			nx = 1,
			ny = 0,
			lean = 0,
			room = 64,
			points = {},
		}
	}

	line := connect(a, b, shift)
	sx, sy, ex, ey := line[0], line[1], line[2], line[3]
	upright := sx == ex
	blocked := false
	if careful && !contains(a, b) && !contains(b, a) {
		for other in others {
			if other != a && other != b && hit_rect(other.x, other.y, other.x + other.w, other.y + other.h, sx, sy, ex - sx, ey - sy) <= 1 {
				blocked = true
			}
		}
	}
	if careful && blocked && !upright && sy != ey {
		if around, ok := elbow(a, b, others, lanes, start_trim, end_trim); ok {
			return around
		}
		lanes.squeezed += 1
	}
	if careful && blocked && (upright || sy == ey) {
		d := Detour {
			a       = a,
			b       = b,
			others  = others,
			lanes   = lanes,
			upright = upright,
			sx      = sx,
			sy      = sy,
			ex      = ex,
			ey      = ey,
			lo      = upright ? js_min(a.y, b.y) : js_min(a.x, b.x),
			hi      = upright ? js_max(a.y + a.h, b.y + b.h) : js_max(a.x + a.w, b.x + b.w),
			ax      = a.x + a.w / 2,
			ay      = a.y + a.h / 2,
			bx      = b.x + b.w / 2,
			by      = b.y + b.h / 2,
		}
		d.towards = upright ? layout.js_sign(d.by - d.ay) : layout.js_sign(d.bx - d.ax)
		// A detour takes the outside of the drawing when only one side is outside, leaving the gaps
		// between columns and rows to the relations that cross them. Otherwise it takes the side where
		// it crosses fewer lines, then the one where it runs nearer its shapes, so that detours spread
		// over both sides.
		natural := upright ? ey > sy : ex < sx
		out := outside(&d, natural, lane_on(&d, natural))
		back := outside(&d, !natural, lane_on(&d, !natural))
		first := way_along(&d, natural)
		other: Maybe(Way)
		if out == back {
			other = way_along(&d, !natural)
		}
		cost :: proc(lanes: ^Lanes, way: Way) -> int {
			return lanes_crossings(lanes, way.points) * 8 + way.step
		}
		forward := natural
		if back && !out {
			forward = !natural
		} else if o, ok := other.?; ok && cost(lanes, o) < cost(lanes, first) {
			forward = !natural
		}
		way: Way
		if forward == natural {
			way = first
		} else if o, ok := other.?; ok {
			way = o
		} else {
			way = way_along(&d, !natural)
		}
		sgn: f64 = forward ? 1 : -1
		if way.step > 4 {
			lanes.squeezed += 1
		}
		lanes_take(lanes, way.points)
		lanes_claim(lanes, a, way.side, way.p0)
		lanes_claim(lanes, b, way.side, way.p1)
		if upright {
			return bent(way.points, 2, start_trim, end_trim, NARROW, sgn, LEAN)
		}
		return bent(way.points, 2, start_trim, end_trim, WIDE)
	}

	len := layout.js_or(layout.js_hypot(ex - sx, ey - sy), 1)
	dx := (ex - sx) / len
	dy := (ey - sy) / len
	points := make([]f64, 4)
	points[0], points[1], points[2], points[3] = sx, sy, ex, ey
	if upright || sy == ey {
		lanes_take(lanes, points)
	}
	return {
		d = strings.concatenate(
			{
				"M",
				shared.num(sx + dx * start_trim),
				",",
				shared.num(sy + dy * start_trim),
				"L",
				shared.num(ex - dx * end_trim),
				",",
				shared.num(ey - dy * end_trim),
			},
		),
		sx = sx,
		sy = sy,
		sdx = -dx,
		sdy = -dy,
		ex = ex,
		ey = ey,
		edx = dx,
		edy = dy,
		x0 = sx,
		y0 = sy,
		x1 = ex,
		y1 = ey,
		nx = shift != 0 ? -dy : 0,
		ny = shift != 0 ? dx : 0,
		lean = 0,
		room = abs(dx) > abs(dy) ? NARROW : WIDE,
		points = points,
	}
}
