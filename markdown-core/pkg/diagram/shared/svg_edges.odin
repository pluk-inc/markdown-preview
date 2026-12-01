// Port of src/svg/edges.ts.
package diagram_shared

import "core:math"
import "core:strings"
import layout "../layout"

ARROW :: 8

// `tokens` is nil where the upstream leaves it out.
Edge_Path :: struct {
	d:      string,
	tokens: []f64,
	sx:     f64,
	sy:     f64,
	sdx:    f64,
	sdy:    f64,
	ex:     f64,
	ey:     f64,
	edx:    f64,
	edy:    f64,
}

// Marker types are Mermaid's: arrow_point, arrow_circle, arrow_cross; anything else draws nothing.

// The most a corner is rounded by in a stepped route.
@(private = "file")
CORNER :: 12
// How far the handles of a wide turn reach along its two legs. A little more than a circle's,
// which makes the turn fuller.
//
// A variable, not a constant: `1 - HANDLE` must be computed in doubles, as the upstream does,
// not exactly by the compiler.
@(private = "file")
HANDLE: f64 = 0.62
// How far an edge runs straight before a marker at its end, where it has the room.
LEAD :: 6

// How far from each side of each node the edges that meet it start to turn: as far as the
// largest marker there needs, for every edge on the side, so that none turns sooner than its
// neighbour and crosses it. `side_reach_add` takes a node, the side of it, and the marker of an
// end there.
//
// The upstream returns an object with `add` and `of`; the port has a record and two procedures.
Side_Reach :: struct {
	reach: map[int]f64,
}

side_reach :: proc() -> Side_Reach {
	return {reach = make(map[int]f64)}
}

side_reach_add :: proc(r: ^Side_Reach, node: int, side: int, type: string) {
	trim := marker_trim(type)
	if side >= 0 && trim > 0 && trim + LEAD > (r.reach[node * 4 + side] or_else 0) {
		r.reach[node * 4 + side] = trim + LEAD
	}
}

side_reach_of :: proc(r: Side_Reach, node: int, side: int) -> f64 {
	return side >= 0 ? (r.reach[node * 4 + side] or_else 0) : 0
}

// `Math.sign`: -0 and NaN are themselves.
@(private = "file")
js_sign :: proc "contextless" (x: f64) -> f64 {
	return x > 0 ? 1 : x < 0 ? -1 : x
}

// `Math.sign(x) || 1`.
@(private = "file")
sign_or_one :: proc "contextless" (x: f64) -> f64 {
	return x > 0 ? 1 : x < 0 ? -1 : 1
}

// The points of a route as it is built, read by the upstream's closures.
@(private = "file")
Router :: struct {
	xs:     [dynamic]f64,
	ys:     [dynamic]f64,
	axes:   [dynamic]f64,
	last:   int,
	linear: bool,
}

@(private = "file")
near :: proc "contextless" (ax, ay, bx, by: f64) -> bool {
	return abs(ax - bx) < 0.01 && abs(ay - by) < 0.01
}

// `list[i]` as JavaScript reads it: an index out of range gives `undefined`, which is NaN in
// arithmetic and equal to no number. A route of one point reads past both of its ends.
@(private = "file")
at :: proc "contextless" (list: [dynamic]f64, i: int) -> f64 {
	return i >= 0 && i < len(list) ? list[i] : math.nan_f64()
}

@(private = "file")
aligned :: proc(r: ^Router, i: int) -> bool {
	return abs(at(r.xs, i) - at(r.xs, i - 1)) < 0.01 || abs(at(r.ys, i) - at(r.ys, i - 1)) < 0.01
}

@(private = "file")
straight :: proc(r: ^Router, i: int) -> bool {
	return r.linear || aligned(r, i)
}

// The way the route heads from point i to point j: along the flow where an S joins them.
@(private = "file")
unit :: proc(r: ^Router, i, j: int, axis: f64) -> [2]f64 {
	if !straight(r, max(i, j)) {
		return axis == 0 ? {0, sign_or_one(at(r.ys, j) - at(r.ys, i))} : {sign_or_one(at(r.xs, j) - at(r.xs, i)), 0}
	}
	dx := at(r.xs, j) - at(r.xs, i)
	dy := at(r.ys, j) - at(r.ys, i)
	len := layout.js_or(layout.js_hypot(dx, dy), 1)
	return {dx / len, dy / len}
}

@(private = "file")
length :: proc(r: ^Router, i: int) -> f64 {
	return abs(at(r.xs, i) - at(r.xs, i - 1)) + abs(at(r.ys, i) - at(r.ys, i - 1))
}

// Whether the route turns a corner at point i, from running one way to running the other.
@(private = "file")
turns :: proc(r: ^Router, i: int) -> bool {
	return(
		!r.linear &&
		i > 0 &&
		i < r.last &&
		aligned(r, i) &&
		aligned(r, i + 1) &&
		length(r, i) >= 0.01 &&
		length(r, i + 1) >= 0.01 &&
		(abs(at(r.xs, i) - at(r.xs, i - 1)) < 0.01) != (abs(at(r.xs, i + 1) - at(r.xs, i)) < 0.01) \
	)
}

// An edge that curves into a marker runs straight for a little way first, where it has the
// room, so that the marker does not sit on the bend.
@(private = "file")
along :: proc(r: ^Router, i: int, ux, uy: f64) -> f64 {
	return abs(at(r.xs, i) - at(r.xs, i - 1)) * abs(ux) + abs(at(r.ys, i) - at(r.ys, i - 1)) * abs(uy)
}

// Of the way from the end of a run to where it turns, the part that makes up for a larger
// marker beside this one is kept where it can be, and the rest is at most a quarter of what
// is left, so that ends on one side of a node turn equally far from it.
@(private = "file")
lead :: proc "contextless" (reach, trim, run: f64) -> f64 {
	room := layout.js_min(layout.js_max(0, reach - LEAD - trim), run / 4)
	return room + layout.js_min(reach - trim - room, (run - room) / 4)
}

// The path text and its tokens as they are written.
@(private = "file")
Path_Writer :: struct {
	d:      strings.Builder,
	tokens: [dynamic]f64,
	at_x:   f64,
	at_y:   f64,
}

// Keep tokens to avoid parsing d when checking fills.
@(private = "file")
tok :: proc(p: ^Path_Writer, v: f64) {
	append(&p.tokens, written(v))
	strings.write_string(&p.d, num(v))
}

@(private = "file")
line_to :: proc(p: ^Path_Writer, x, y: f64) {
	if near(x, y, p.at_x, p.at_y) {
		return
	}
	append(&p.tokens, 76, 2)
	strings.write_byte(&p.d, 'L')
	tok(p, x)
	strings.write_byte(&p.d, ',')
	tok(p, y)
	p.at_x = x
	p.at_y = y
}

// Builds the path for a route of x, y, axis triples, trimming both ends to leave room for markers.
// Between two points that are not in line, a route is one S that leaves and arrives along the
// flow, or a step in a stepped route. Where the route itself turns a corner, a stepped route
// rounds it a little, and any other but a linear one turns as widely as it can: the turn takes
// the whole of a leg that ends at a node and half of a leg it shares with the next turn.
// `start_reach` and `end_reach` say how far from its nodes the edge starts to turn, where the
// other edges on the same side of a node need it to; by default, far enough to clear its own marker.
//
// The upstream's `undefined` curve is "". A route has one point at least; a route of one point
// (ranks closer than 0.01) reads past its ends, as the upstream does, through `at`.
route_path :: proc(
	route: []f64,
	curve: string,
	start_trim: f64,
	end_trim: f64,
	start_reach: Maybe(f64) = nil,
	end_reach: Maybe(f64) = nil,
) -> Edge_Path {
	start_reach := start_reach.? or_else (start_trim > 0 ? start_trim + LEAD : 0)
	end_reach := end_reach.? or_else (end_trim > 0 ? end_trim + LEAD : 0)
	linear := curve == "linear"
	stepped := curve == "step" || curve == "stepBefore" || curve == "stepAfter"
	r := Router {
		xs     = make([dynamic]f64, 0, len(route) / 3 + 4),
		ys     = make([dynamic]f64, 0, len(route) / 3 + 4),
		axes   = make([dynamic]f64, 0, len(route) / 3 + 4),
		linear = linear,
	}
	for i := 0; i + 2 < len(route); i += 3 {
		x := route[i]
		y := route[i + 1]
		axis := route[i + 2]
		last := len(r.xs) - 1
		// A stepped route turns at right angles where a smooth one would curve.
		if stepped && last >= 0 && abs(x - r.xs[last]) >= 0.01 && abs(y - r.ys[last]) >= 0.01 {
			px := r.xs[last]
			py := r.ys[last]
			my := curve == "stepBefore" ? py : curve == "stepAfter" ? y : (py + y) / 2
			mx := curve == "stepBefore" ? px : curve == "stepAfter" ? x : (px + x) / 2
			corners := axis == 0 ? [4]f64{px, my, x, my} : [4]f64{mx, py, mx, y}
			for k := 0; k < 4; k += 2 {
				if near(corners[k], corners[k + 1], px, py) || near(corners[k], corners[k + 1], x, y) {
					continue
				}
				append(&r.xs, corners[k])
				append(&r.ys, corners[k + 1])
				append(&r.axes, axis)
			}
		}
		append(&r.xs, x)
		append(&r.ys, y)
		append(&r.axes, axis)
	}
	r.last = len(r.xs) - 1
	xs := &r.xs
	ys := &r.ys
	axes := &r.axes
	s := unit(&r, 0, 1, at(axes^, 1))
	sdx, sdy := s[0], s[1]
	e := unit(&r, r.last - 1, r.last, axes[r.last])
	edx, edy := e[0], e[1]
	sx := xs[0]
	sy := ys[0]
	ex := xs[r.last]
	ey := ys[r.last]
	xs[0] += sdx * start_trim
	ys[0] += sdy * start_trim
	xs[r.last] -= edx * end_trim
	ys[r.last] -= edy * end_trim
	arrives :=
		end_reach > end_trim && (!straight(&r, r.last) || turns(&r, r.last - 1)) ? lead(end_reach, end_trim, along(&r, r.last, edx, edy)) : 0
	leaves := start_reach > start_trim && (!straight(&r, 1) || turns(&r, 1)) ? lead(start_reach, start_trim, along(&r, 1, sdx, sdy)) : 0
	if arrives >= 1 {
		inject_at(xs, r.last, xs[r.last] - edx * arrives)
		inject_at(ys, r.last, ys[r.last] - edy * arrives)
		inject_at(axes, r.last, axes[r.last])
		r.last += 1
	}
	if leaves >= 1 {
		inject_at(xs, 1, xs[0] + sdx * leaves)
		inject_at(ys, 1, ys[0] + sdy * leaves)
		inject_at(axes, 1, axes[1])
		r.last += 1
	}

	// Keep tokens to avoid parsing d when checking fills.
	p := Path_Writer {
		d      = strings.builder_make(),
		tokens = make([dynamic]f64),
	}
	append(&p.tokens, 77, 2)
	strings.write_byte(&p.d, 'M')
	tok(&p, xs[0])
	strings.write_byte(&p.d, ',')
	tok(&p, ys[0])
	p.at_x = xs[0]
	p.at_y = ys[0]
	last := r.last
	keep := 1 - HANDLE
	for i := 1; i <= last; i += 1 {
		x := xs[i]
		y := ys[i]
		if !straight(&r, i) {
			down := axes[i] == 0
			along := down ? y - p.at_y : x - p.at_x
			k := abs(along) * layout.ease(down ? x - p.at_x : y - p.at_y, along)
			ux := down ? 0 : js_sign(along) * k
			uy := down ? js_sign(along) * k : 0
			append(&p.tokens, 67, 6)
			strings.write_byte(&p.d, 'C')
			tok(&p, p.at_x + ux)
			strings.write_byte(&p.d, ',')
			tok(&p, p.at_y + uy)
			strings.write_byte(&p.d, ' ')
			tok(&p, x - ux)
			strings.write_byte(&p.d, ',')
			tok(&p, y - uy)
			strings.write_byte(&p.d, ' ')
			tok(&p, x)
			strings.write_byte(&p.d, ',')
			tok(&p, y)
			p.at_x = x
			p.at_y = y
			continue
		}
		if !turns(&r, i) {
			// A point part of the way along one straight run adds nothing to the path.
			if i < last &&
			   aligned(&r, i) &&
			   aligned(&r, i + 1) &&
			   (x - xs[i - 1]) * (xs[i + 1] - x) + (y - ys[i - 1]) * (ys[i + 1] - y) > 0 {
				continue
			}
			line_to(&p, x, y)
			continue
		}
		// How much of the leg before the turn and of the leg after it the turn takes: all of one
		// that ends at a node, short of the straight run into a marker, and half of one it shares.
		before := turns(&r, i - 1) ? length(&r, i) / 2 : length(&r, i)
		after := turns(&r, i + 1) ? length(&r, i + 1) / 2 : length(&r, i + 1)
		if stepped {
			before = layout.js_min(layout.js_min(CORNER, before), after)
			after = before
		}
		u := unit(&r, i - 1, i, axes[i])
		v := unit(&r, i, i + 1, axes[i + 1])
		ux, uy := u[0], u[1]
		vx, vy := v[0], v[1]
		line_to(&p, x - ux * before, y - uy * before)
		p.at_x = x + vx * after
		p.at_y = y + vy * after
		if stepped {
			append(&p.tokens, 81, 4)
			strings.write_byte(&p.d, 'Q')
			tok(&p, x)
			strings.write_byte(&p.d, ',')
			tok(&p, y)
			strings.write_byte(&p.d, ' ')
			tok(&p, p.at_x)
			strings.write_byte(&p.d, ',')
			tok(&p, p.at_y)
		} else {
			append(&p.tokens, 67, 6)
			strings.write_byte(&p.d, 'C')
			tok(&p, x - ux * before * keep)
			strings.write_byte(&p.d, ',')
			tok(&p, y - uy * before * keep)
			strings.write_byte(&p.d, ' ')
			tok(&p, x + vx * after * keep)
			strings.write_byte(&p.d, ',')
			tok(&p, y + vy * after * keep)
			strings.write_byte(&p.d, ' ')
			tok(&p, p.at_x)
			strings.write_byte(&p.d, ',')
			tok(&p, p.at_y)
		}
	}
	return {
		d = strings.to_string(p.d),
		tokens = p.tokens[:],
		sx = sx,
		sy = sy,
		sdx = -sdx,
		sdy = -sdy,
		ex = ex,
		ey = ey,
		edx = edx,
		edy = edy,
	}
}

marker_trim :: proc(type: string) -> f64 {
	return type == "arrow_point" ? ARROW - 1 : type == "arrow_circle" ? ARROW : type == "arrow_cross" ? 4 : 0
}

// Draws a marker whose tip is at (x, y), pointing along (dx, dy).
marker :: proc(type: string, x, y, dx, dy: f64, color: string, stroke := "none") -> string {
	nx := -dy
	ny := dx
	if type == "arrow_point" {
		bx := x - dx * ARROW
		by := y - dy * ARROW
		half := ARROW * 0.42
		return strings.concatenate(
			{
				`<path class="diagram-marker" d="M`,
				num(x),
				",",
				num(y),
				"L",
				num(bx + nx * half),
				",",
				num(by + ny * half),
				"L",
				num(bx - nx * half),
				",",
				num(by - ny * half),
				`Z" fill="`,
				color,
				`" stroke="`,
				stroke,
				`"/>`,
			},
		)
	}
	if type == "arrow_circle" {
		return strings.concatenate(
			{
				`<circle class="diagram-marker" cx="`,
				num(x - dx * 4),
				`" cy="`,
				num(y - dy * 4),
				`" r="3.5" fill="`,
				color,
				`" stroke="`,
				stroke,
				`"/>`,
			},
		)
	}
	if type == "arrow_cross" {
		cx := x - dx * 4
		cy := y - dy * 4
		a := 3.5
		ux := (dx + nx) * a
		uy := (dy + ny) * a
		vx := (dx - nx) * a
		vy := (dy - ny) * a
		return strings.concatenate(
			{
				`<path class="diagram-marker" d="M`,
				num(cx - ux),
				",",
				num(cy - uy),
				"L",
				num(cx + ux),
				",",
				num(cy + uy),
				"M",
				num(cx - vx),
				",",
				num(cy - vy),
				"L",
				num(cx + vx),
				",",
				num(cy + vy),
				`"/>`,
			},
		)
	}
	return ""
}

@(private = "file")
TENS := [23]f64 {
	1e0,
	1e1,
	1e2,
	1e3,
	1e4,
	1e5,
	1e6,
	1e7,
	1e8,
	1e9,
	1e10,
	1e11,
	1e12,
	1e13,
	1e14,
	1e15,
	1e16,
	1e17,
	1e18,
	1e19,
	1e20,
	1e21,
	1e22,
}

// Samples curves and arcs; NaN separates subpaths.
@(private = "file")
path_points :: proc(d: string) -> []f64 {
	return sample(tokenize(d))
}

// `charCodeAt`; -1 for the NaN past the end, which no test below takes.
@(private = "file")
code_at :: proc "contextless" (d: string, i: int) -> int {
	return i >= 0 && i < len(d) ? int(d[i]) : -1
}

@(private = "file")
MAX_SAFE_INTEGER :: 9007199254740991

// Each command stores its character code, argument count, and arguments.
@(private = "file")
tokenize :: proc(d: string) -> []f64 {
	out := make([dynamic]f64)
	at := -1
	for i := 0; i < len(d); {
		c := int(d[i])
		if c >= 65 && c <= 90 && c != 69 {
			at = len(out) + 1
			append(&out, f64(c), 0)
			i += 1
		} else if c == 45 || c == 46 || (c >= 48 && c <= 57) {
			// Scale exact integers to match Number() rounding; otherwise use Number().
			j := c == 45 ? i + 1 : i
			m: f64 = 0
			places := -1
			for k := code_at(d, j); (k >= 48 && k <= 57) || (k == 46 && places < 0); {
				if k == 46 {
					places = 0
				} else {
					m = m * 10 + f64(k) - 48
					if places >= 0 {
						places += 1
					}
				}
				j += 1
				k = code_at(d, j)
			}
			v: f64
			if (code_at(d, j) | 32) == 101 || m > MAX_SAFE_INTEGER || places > 22 {
				for k := code_at(d, j);
				    k == 46 || k == 101 || k == 69 || (k >= 48 && k <= 57) || ((k == 45 || k == 43) && (code_at(d, j - 1) | 32) == 101); {
					j += 1
					k = code_at(d, j)
				}
				v = js_string_to_number(d[i:j])
			} else {
				v = places > 0 ? m / TENS[places] : m
				if c == 45 {
					v = -v
				}
			}
			if at >= 0 {
				append(&out, v)
				out[at] += 1
			}
			i = j
		} else {
			i += 1
		}
	}
	return out[:]
}

// Match the value parsed from num() output.
@(private = "file")
written :: proc "contextless" (v: f64) -> f64 {
	n := js_round(v * 100)
	return n == 0 ? 0 : n / 100
}

@(private = "file")
sample :: proc(tokens: []f64) -> []f64 {
	out := make([dynamic]f64)
	x: f64 = 0
	y: f64 = 0
	for i := 0; i < len(tokens); {
		cmd := tokens[i]
		count := int(tokens[i + 1])
		s := i + 2
		e := s + count
		i = e
		if cmd == 72 || cmd == 86 {
			for k in s ..< e {
				if cmd == 72 {
					x = tokens[k]
				} else {
					y = tokens[k]
				}
				append(&out, x, y)
			}
		} else if cmd == 67 || cmd == 81 {
			cubic := cmd == 67
			step := cubic ? 6 : 4
			for k := s; k + step <= e; k += step {
				x1 := tokens[k]
				y1 := tokens[k + 1]
				x2 := tokens[k + 2]
				y2 := tokens[k + 3]
				x3 := cubic ? tokens[k + 4] : x2
				y3 := cubic ? tokens[k + 5] : y2
				for t := 0.125; t <= 1; t += 0.125 {
					// Preserve the original De Casteljau operation order to keep rounding unchanged.
					ax := x + (x1 - x) * t
					ay := y + (y1 - y) * t
					bx := x1 + (x2 - x1) * t
					by := y1 + (y2 - y1) * t
					if cubic {
						cx := x2 + (x3 - x2) * t
						cy := y2 + (y3 - y2) * t
						ax += (bx - ax) * t
						ay += (by - ay) * t
						bx += (cx - bx) * t
						by += (cy - by) * t
					}
					append(&out, ax + (bx - ax) * t, ay + (by - ay) * t)
				}
				x = x3
				y = y3
			}
		} else if cmd == 65 {
			for k := s; k + 7 <= e; k += 7 {
				arc(&out, x, y, tokens[k], tokens[k + 1], tokens[k + 3], tokens[k + 4], tokens[k + 5], tokens[k + 6])
				x = tokens[k + 5]
				y = tokens[k + 6]
			}
		} else {
			for k := s; k + 2 <= e; k += 2 {
				if cmd == 77 && k == s && len(out) > 0 {
					append(&out, math.nan_f64(), math.nan_f64())
				}
				x = tokens[k]
				y = tokens[k + 1]
				append(&out, x, y)
			}
		}
	}
	return out[:]
}

// `if (n)` of a number: not 0 and not NaN.
@(private = "file")
truthy :: proc "contextless" (n: f64) -> bool {
	return n != 0 && n == n
}

// Samples an unrotated arc from (x1, y1), after SVG's conversion from end points to a center.
@(private = "file")
arc :: proc(out: ^[dynamic]f64, x1, y1: f64, rx, ry: f64, large, sweep: f64, x2, y2: f64) {
	rx, ry := rx, ry
	hx := (x1 - x2) / 2
	hy := (y1 - y2) / 2
	if rx == 0 || ry == 0 || (hx == 0 && hy == 0) {
		append(out, x2, y2)
		return
	}
	scale := layout.js_max(1, math.sqrt((hx * hx) / (rx * rx) + (hy * hy) / (ry * ry)))
	rx *= scale
	ry *= scale
	k :=
		(large == sweep ? -1.0 : 1.0) *
		math.sqrt(layout.js_max(0, (rx * rx * ry * ry - rx * rx * hy * hy - ry * ry * hx * hx) / (rx * rx * hy * hy + ry * ry * hx * hx)))
	cx := (k * rx * hy) / ry + (x1 + x2) / 2
	cy := (-k * ry * hx) / rx + (y1 + y2) / 2
	from := math.atan2((y1 - cy) / ry, (x1 - cx) / rx)
	turn := math.atan2((y2 - cy) / ry, (x2 - cx) / rx) - from
	if truthy(sweep) && turn < 0 {
		turn += 2 * math.PI
	} else if !truthy(sweep) && turn > 0 {
		turn -= 2 * math.PI
	}
	for i in 1 ..= 8 {
		append(out, cx + rx * math.cos(from + (turn * f64(i)) / 8), cy + ry * math.sin(from + (turn * f64(i)) / 8))
	}
}

// Test segment overlap with the box using Liang-Barsky clipping.
@(private = "file")
clips :: proc "contextless" (x, y, dx, dy, l, t, r, b: f64) -> bool {
	lo: f64 = 0
	hi: f64 = 1
	for side in 0 ..< 4 {
		p := side == 0 ? -dx : side == 1 ? dx : side == 2 ? -dy : dy
		q := side == 0 ? x - l : side == 1 ? r - x : side == 2 ? y - t : b - y
		if p == 0 {
			if q < 0 {
				hi = -1
			}
		} else if p < 0 {
			lo = layout.js_max(lo, q / p)
		} else {
			hi = layout.js_min(hi, q / p)
		}
	}
	return lo < hi
}

@(private = "file")
enters :: proc "contextless" (points: []f64, l, t, r, b: f64) -> bool {
	for k := 0; k + 3 < len(points); k += 2 {
		x := points[k]
		y := points[k + 1]
		x2 := points[k + 2]
		y2 := points[k + 3]
		if (x < l && x2 < l) || (x > r && x2 > r) || (y < t && y2 < t) || (y > b && y2 > b) {
			continue
		}
		if clips(x, y, x2 - x, y2 - y, l, t, r, b) {
			return true
		}
	}
	return false
}

// Fill bounds are [left, top, right, bottom].
Fill :: struct {
	box:   [4]f64,
	shape: string,
}

// The innermost fill holding the whole edge and its marker tips, `crossed` (the upstream's '')
// when it crosses a border, or neither off fills (the upstream's undefined).
fill_under :: proc(d: string, tips: []f64, fills: []Fill, tokens: []f64 = nil) -> (holder: Maybe(Fill), crossed: bool) {
	if len(fills) == 0 {
		return nil, false
	}
	points := tokens != nil ? sample(tokens) : path_points(d)
	min_x := math.INF_F64
	min_y := math.INF_F64
	max_x := math.NEG_INF_F64
	max_y := math.NEG_INF_F64
	for k := 0; k < len(points) + len(tips); k += 2 {
		x := k < len(points) ? points[k] : tips[k - len(points)]
		y := k < len(points) ? points[k + 1] : tips[k + 1 - len(points)]
		if x < min_x {min_x = x}
		if x > max_x {max_x = x}
		if y < min_y {min_y = y}
		if y > max_y {max_y = y}
	}
	least := math.INF_F64
	for fill in fills {
		l, t, r, b := fill.box[0], fill.box[1], fill.box[2], fill.box[3]
		if max_x < l + 0.5 || min_x > r - 0.5 || max_y < t + 0.5 || min_y > b - 0.5 {
			continue
		}
		touched := enters(points, l + 0.5, t + 0.5, r - 0.5, b - 0.5)
		for k := 0; k < len(tips) && !touched; k += 2 {
			touched = tips[k] > l + 0.5 && tips[k] < r - 0.5 && tips[k + 1] > t + 0.5 && tips[k + 1] < b - 0.5
		}
		if !touched {
			continue
		}
		if min_x < l || max_x > r || min_y < t || max_y > b {
			return nil, true
		}
		area := (r - l) * (b - t)
		if area < least {
			least = area
			holder = fill
		}
	}
	return holder, false
}

// /[";]stroke:/
@(private = "file")
sets_stroke :: proc(line: string) -> bool {
	return strings.contains(line, `"stroke:`) || strings.contains(line, ";stroke:")
}

// The fill's ink for an edge on it, or '' for a casing when unknown or when the line style sets a stroke.
edge_ink :: proc(fill: Fill, line := "") -> string {
	if sets_stroke(line) {
		return ""
	}
	return ink(fill.shape).? or_else ""
}

// `text.replace(/ fill="var\(--_bg\)"/g, replacement)`, with the `$` patterns of a replacement
// string (the pattern has no groups).
@(private = "file")
replace_bg_fills :: proc(text: string, replacement: string) -> string {
	PATTERN :: ` fill="var(--_bg)"`
	b := strings.builder_make()
	from := 0
	for {
		at := index_from(text, PATTERN, from)
		if at < 0 {
			break
		}
		strings.write_string(&b, text[from:at])
		end := at + len(PATTERN)
		for i := 0; i < len(replacement); i += 1 {
			c := replacement[i]
			if c == '$' && i + 1 < len(replacement) {
				switch replacement[i + 1] {
				case '$':
					strings.write_byte(&b, '$')
					i += 1
					continue
				case '&':
					strings.write_string(&b, PATTERN)
					i += 1
					continue
				case '`':
					strings.write_string(&b, text[:at])
					i += 1
					continue
				case '\'':
					strings.write_string(&b, text[end:])
					i += 1
					continue
				}
			}
			strings.write_byte(&b, c)
		}
		from = end
	}
	if from == 0 {
		return text
	}
	strings.write_string(&b, text[from:])
	return strings.to_string(b)
}

// Markers with the page color inside them, with the fill's color there instead.
hollow_on :: proc(markers: string, fill: Fill) -> string {
	raw, found := fill_value(fill.shape)
	color := js_trim(raw)
	return found && color != "" ? replace_bg_fills(markers, strings.concatenate({` fill="`, color, `"`})) : markers
}

// The ink of the innermost fill that holds the whole edge, '' for a casing where it crosses a border, or nil off fills.
over_fills :: proc(d: string, tips: []f64, fills: []Fill, line := "", tokens: []f64 = nil) -> Maybe(string) {
	holder, crossed := fill_under(d, tips, fills, tokens)
	if fill, ok := holder.?; ok {
		return edge_ink(fill, line)
	}
	return crossed ? "" : nil
}

@(private = "file")
CASE :: 4

// new RegExp(`[";]${prop}:([^;"]+);`).exec(line)?.[1].trim(), where the line holds `prop`.
@(private = "file")
decl :: proc(line: string, prop: string) -> Maybe(string) {
	if !strings.contains(line, prop) {
		return nil
	}
	for i in 0 ..< len(line) {
		if line[i] != '"' && line[i] != ';' {
			continue
		}
		rest := line[i + 1:]
		if !strings.has_prefix(rest, prop) || !strings.has_prefix(rest[len(prop):], ":") {
			continue
		}
		start := i + 1 + len(prop) + 1
		end := start
		for end < len(line) && line[end] != ';' && line[end] != '"' {
			end += 1
		}
		if end > start && end < len(line) && line[end] == ';' {
			return js_trim(line[start:end])
		}
	}
	return nil
}

// /^[\d.]+(?:px)?$/
@(private = "file")
is_length :: proc(s: string) -> bool {
	i := 0
	for i < len(s) && ((s[i] >= '0' && s[i] <= '9') || s[i] == '.') {
		i += 1
	}
	return i > 0 && (i == len(s) || s[i:] == "px")
}

// `markers.replace(/ class="diagram-marker"/g, '')`.
@(private = "file")
drop_marker_class :: proc(markers: string) -> string {
	out, _ := strings.replace_all(markers, ` class="diagram-marker"`, "")
	return out
}

// A wider page-colored stroke under an edge, as faint as it; markers drop their class so marker styles skip it.
casing :: proc(d: string, markers: string, line := "", thick := false) -> string {
	stroke := decl(line, "stroke")
	if s, ok := stroke.?; ok && (s == "none" || s == "transparent") {
		return ""
	}
	width := thick ? Maybe(string)("2.5") : decl(line, "stroke-width")
	attrs := ""
	style := strings.builder_make()
	w, has_width := width.?
	if has_width && is_length(w) {
		if js_parse_float(w) != 1 {
			attrs = strings.concatenate({` stroke-width="`, num(js_parse_float(w) + CASE), `"`})
		}
	} else if has_width {
		strings.write_string(&style, "stroke-width:calc(")
		strings.write_string(&style, w)
		strings.write_string(&style, " + ")
		strings.write_int(&style, CASE)
		strings.write_string(&style, "px);")
	}
	for prop in ([2]string{"opacity", "stroke-opacity"}) {
		if value, ok := decl(line, prop).?; ok {
			strings.write_string(&style, prop)
			strings.write_byte(&style, ':')
			strings.write_string(&style, value)
			strings.write_byte(&style, ';')
		}
	}
	body := strings.concatenate({`<path d="`, d, `"/>`, drop_marker_class(markers)})
	style_text := strings.to_string(style)
	if attrs == "" && style_text == "" {
		return body
	}
	return strings.concatenate(
		{"<g", attrs, style_text != "" ? ` style="` : "", style_text, style_text != "" ? `"` : "", ">", body, "</g>"},
	)
}

edge_casing :: proc(path: Edge_Path, start_type, end_type: string, line := "", thick := false) -> string {
	return casing(
		path.d,
		strings.concatenate(
			{
				marker(start_type, path.sx, path.sy, path.sdx, path.sdy, "var(--_bg)", "var(--_bg)"),
				marker(end_type, path.ex, path.ey, path.edx, path.edy, "var(--_bg)", "var(--_bg)"),
			},
		),
		line,
		thick,
	)
}

casings_svg :: proc(casings: string) -> string {
	if casings == "" {
		return ""
	}
	return strings.concatenate(
		{
			`<g class="diagram-casings" fill="none" stroke="var(--_bg)" stroke-width="`,
			js_number(1 + CASE),
			`" stroke-linecap="round" stroke-linejoin="round" pointer-events="none">`,
			casings,
			"</g>",
		},
	)
}

// An edge label on a patch of the background, so the line does not run through the text.
edge_label_svg :: proc(id: string, label: Label, x, y: f64, attrs: string, icons: Maybe(Icon_Resolver) = nil) -> string {
	w := label.width + 8
	h := label.height
	return strings.concatenate(
		{
			`<g class="diagram-edge-label" data-id="`,
			esc_text(id),
			`">`,
			`<rect x="`,
			num(x - w / 2),
			`" y="`,
			num(y - h / 2),
			`" width="`,
			num(w),
			`" height="`,
			num(h),
			`" rx="3" fill="var(--_bg)"/>`,
			label_svg(label, x, y, attrs, icons),
			"</g>",
		},
	)
}

// A self-loop beside a node of drawn size w by h: out of the side that lies across the flow and
// back in. `k` counts the loops already on the node, so each one reaches a little further.
// Also places the edge's label beyond the loop.
//
// The upstream takes any record with x and y, and one with the label's size and place; the
// port takes the layout's node and edge.
loop_path :: proc(
	c: layout.CNode,
	w: f64,
	h: f64,
	k: int,
	sideways: bool,
	base: f64,
	trim: f64,
	e: ^layout.CEdge,
) -> Edge_Path {
	k := f64(k)
	half := (sideways ? w : h) / 2
	spread := layout.js_min(half - 4, 8 + k * 6)
	reach := base + k * 8
	len := layout.js_or(layout.js_hypot(reach, spread), 1)
	// Local frame: `out` points away from the node, `along` runs along its side.
	at :: proc(c: layout.CNode, w, h: f64, sideways: bool, out, along: f64) -> string {
		return(
			sideways \
			? strings.concatenate({num(c.x + along), ",", num(c.y + h / 2 + out)}) \
			: strings.concatenate({num(c.x + w / 2 + out), ",", num(c.y + along)}) \
		)
	}
	tx := (reach / len) * trim
	ty := (spread / len) * trim
	if sideways {
		e.label_x = c.x
		e.label_y = c.y + h / 2 + reach + 4 + e.label_h / 2
	} else {
		e.label_x = c.x + w / 2 + reach + 4 + e.label_w / 2
		e.label_y = c.y
	}
	return {
		d = strings.concatenate(
			{
				"M",
				at(c, w, h, sideways, 0, -spread),
				"C",
				at(c, w, h, sideways, reach, -spread * 2),
				" ",
				at(c, w, h, sideways, reach, spread * 2),
				" ",
				at(c, w, h, sideways, tx, spread + ty),
			},
		),
		sx = sideways ? c.x - spread : c.x + w / 2,
		sy = sideways ? c.y + h / 2 : c.y - spread,
		sdx = sideways ? 0 : -1,
		sdy = sideways ? -1 : 0,
		ex = sideways ? c.x + spread : c.x + w / 2,
		ey = sideways ? c.y + h / 2 : c.y + spread,
		edx = sideways ? -spread / len : -reach / len,
		edy = sideways ? -reach / len : -spread / len,
	}
}

// For the tests: the points that `fill_under` samples from a path text and from its tokens.
@(private)
edge_path_points :: proc(d: string) -> []f64 {
	return path_points(d)
}

@(private)
edge_sample :: proc(tokens: []f64) -> []f64 {
	return sample(tokens)
}
