// Port of src/diagrams/venn/layout.ts.
package diagram_venn

import "core:math"
import "core:slice"
import "core:strings"
import layout "../../layout"
import shared "../../shared"

Circle :: struct {
	id: string,
	x:  f64,
	y:  f64,
	r:  f64,
}

// Where the content of a region goes: the point inside all of `inside` and outside every other
// circle that is farthest from their outlines, and how far that is. A margin of 0 or less means
// the circles as placed leave the region empty.
Spot :: struct {
	x:      f64,
	y:      f64,
	margin: f64,
}

@(private = "file")
TAU :: math.PI * 2

// `JSON.stringify` of a list of ids: a key for it.
@(private = "file")
json_key :: proc(ids: []string) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '[')
	for id, i in ids {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_string(&b, shared.json_quote(id))
	}
	strings.write_byte(&b, ']')
	return strings.to_string(b)
}

@(private = "file")
sorted_copy :: proc(ids: []string) -> []string {
	out := slice.clone(ids)
	slice.stable_sort_by(out, proc(a, b: string) -> bool {return shared.utf16_less(a, b)})
	return out
}

// For every overlap of three or more sets, adds the pairwise overlaps it implies and the diagram
// does not state, a quarter of the smaller set each, so that the circles are drawn overlapping.
// Returns the list it was given when there is nothing to add.
//
// The upstream's loops go over all the pairs of the members, also the ones of an id that an
// overlap names many times. Here they go over each pair of different members one time, and
// over the pair of an id with itself when the overlap names it more than once: the same pairs
// in the same order, because equal ids are next to each other after the sort and a pair that
// comes again is in `present` already. The pairs grow with the square of the members, so a
// short source can ask for millions of them: more than `PAIR_LIMIT` is a limit error, which
// the upstream does not have.
PAIR_LIMIT :: 100_000

ensure_pairwise_subsets :: proc(subsets: []Venn_Subset) -> (all: []Venn_Subset, err: ^shared.Error) {
	present := make(map[string]bool)
	sizes := make(map[string]f64)
	for subset in subsets {
		present[json_key(sorted_copy(subset.sets))] = true
		if len(subset.sets) == 1 {
			sizes[subset.sets[0]] = subset.size
		}
	}
	added := make([dynamic]Venn_Subset)
	work := 0
	for subset in subsets {
		if len(subset.sets) < 3 {
			continue
		}
		sorted := sorted_copy(subset.sets)
		members := make([dynamic]string, 0, len(sorted))
		repeated := make([dynamic]bool, 0, len(sorted))
		for id, i in sorted {
			if i > 0 && sorted[i - 1] == id {
				repeated[len(repeated) - 1] = true
				continue
			}
			append(&members, id)
			append(&repeated, false)
		}
		work += len(members) * (len(members) + 1) / 2
		if work > PAIR_LIMIT {
			return nil, shared.new_error("The venn diagram has too many overlapping sets to lay out.", .Limit, {type = "venn"})
		}
		for i in 0 ..< len(members) {
			for j in (repeated[i] ? i : i + 1) ..< len(members) {
				key := json_key({members[i], members[j]})
				if key in present {
					continue
				}
				present[key] = true
				pair := slice.clone([]string{members[i], members[j]})
				a, has_a := sizes[pair[0]]
				b, has_b := sizes[pair[1]]
				append(&added, Venn_Subset{sets = pair, size = has_a && has_b ? layout.js_min(a, b) / 4 : 2.5, label = ""})
			}
		}
	}
	if len(added) == 0 {
		return subsets, nil
	}
	all = make([]Venn_Subset, len(subsets) + len(added))
	copy(all, subsets)
	copy(all[len(subsets):], added[:])
	return all, nil
}

// The area two circles share when their centers are d apart.
lens_area :: proc(r1, r2, d: f64) -> f64 {
	if d >= r1 + r2 {
		return 0
	}
	small := layout.js_min(r1, r2)
	if d <= abs(r1 - r2) {
		return math.PI * small * small
	}
	a1 := r1 * r1 * shared.js_acos((d * d + r1 * r1 - r2 * r2) / (2 * d * r1))
	a2 := r2 * r2 * shared.js_acos((d * d + r2 * r2 - r1 * r1) / (2 * d * r2))
	a3 := 0.5 * math.sqrt(layout.js_max((-d + r1 + r2) * (d + r1 - r2) * (d - r1 + r2) * (d + r1 + r2), 0))
	return a1 + a2 - a3
}

// How far apart two circles sit for their overlap to have the given area. The area falls as the
// distance grows, so bisection finds it.
distance_for_overlap :: proc(r1, r2, area: f64) -> f64 {
	low := abs(r1 - r2)
	high := r1 + r2
	if !(area > 0) {
		return high
	}
	m := layout.js_min(r1, r2)
	if area >= math.PI * (m * m) {
		return low
	}
	for _ in 0 ..< 48 {
		middle := (low + high) / 2
		if lens_area(r1, r2, middle) > area {
			low = middle
		} else {
			high = middle
		}
	}
	return (low + high) / 2
}

// How far a point is from the nearest outline it must stay within or without. Gives up, with
// some value below `floor`, as soon as the point cannot reach `floor`.
@(private = "file")
margin :: proc(circles: []Circle, inside: []int, outside: []int, x, y: f64, floor: f64) -> f64 {
	best := math.INF_F64
	for i in inside {
		c := circles[i]
		dx := x - c.x
		dy := y - c.y
		room := c.r - math.sqrt(dx * dx + dy * dy)
		if room < best {
			if room < floor {
				return room
			}
			best = room
		}
	}
	for i in outside {
		c := circles[i]
		dx := x - c.x
		dy := y - c.y
		room := math.sqrt(dx * dx + dy * dy) - c.r
		if room < best {
			if room < floor {
				return room
			}
			best = room
		}
	}
	return best
}

// The variables that the upstream's `consider` closes over.
@(private = "file")
Search :: struct {
	circles:         []Circle,
	inside, outside: []int,
	cx, cy, r:       f64,
	x, y, best, off: f64,
}

@(private = "file")
consider :: proc(s: ^Search, px, py: f64) -> bool {
	m := margin(s.circles, s.inside, s.outside, px, py, s.best - s.r * 1e-9)
	if !(m > s.best - s.r * 1e-9) {
		return false
	}
	distance := layout.js_hypot(px - s.cx, py - s.cy)
	if m > s.best + s.r * 1e-9 || distance < s.off - s.r * 1e-9 {
		s.best = m
		s.off = distance
		s.x = px
		s.y = py
		return true
	}
	return false
}

// Finds the roomiest point of a region by sampling the smallest of its circles on a grid and then
// walking uphill from the best sample. Ties go to the point nearest the middle of the region, so
// a symmetric arrangement gets symmetric labels.
find_spot :: proc(circles: []Circle, inside: []int, outside: []int) -> Spot {
	cx: f64 = 0
	cy: f64 = 0
	smallest := circles[inside[0]]
	for i in inside {
		c := circles[i]
		cx += c.x / f64(len(inside))
		cy += c.y / f64(len(inside))
		if c.r < smallest.r {
			smallest = c
		}
	}
	r := smallest.r
	s := Search {
		circles = circles,
		inside  = inside,
		outside = outside,
		cx      = cx,
		cy      = cy,
		r       = r,
		x       = cx,
		y       = cy,
	}
	s.best = margin(circles, inside, outside, s.x, s.y, math.inf_f64(-1))
	s.off = 0
	GRID :: 10
	for gy := -GRID; gy <= GRID; gy += 1 {
		for gx := -GRID; gx <= GRID; gx += 1 {
			if gx * gx + gy * gy <= GRID * GRID {
				consider(&s, smallest.x + (f64(gx) * r) / GRID, smallest.y + (f64(gy) * r) / GRID)
			}
		}
	}
	step := r / GRID
	for round := 0; round < 40 && step > r * 1e-6; round += 1 {
		moved := false
		for k in 0 ..< 8 {
			angle := (f64(k) * TAU) / 8
			if consider(&s, s.x + shared.js_cos(angle) * step, s.y + shared.js_sin(angle) * step) {
				moved = true
			}
		}
		if !moved {
			step /= 2
		}
	}
	return {s.x, s.y, s.best}
}

// Places one circle per set, with areas in proportion to the sizes of the sets and each pair as
// far apart as its overlap asks: one, two and three sets exactly, more by relaxing a ring of
// circles toward those distances. Lengths are in units of the square root of a size.
layout_circles :: proc(subsets: []Venn_Subset) -> (placed: []Circle, err: ^shared.Error) {
	// A `Map` of sizes: its keys in order beside it.
	order := make([dynamic]string)
	sizes := make(map[string]f64)
	for subset in subsets {
		for id in subset.sets {
			if !(id in sizes) {
				sizes[id] = 10
				append(&order, id)
			}
		}
	}
	for subset in subsets {
		if len(subset.sets) == 1 {
			sizes[subset.sets[0]] = subset.size
		}
	}

	index := make(map[string]int)
	circles := make([dynamic]Circle)
	largest: f64 = 0
	for id in order {
		size := sizes[id]
		if !math.is_inf(size) && !math.is_nan(size) && size > largest {
			largest = size
		}
	}
	if largest == 0 {
		largest = 10
	}
	widest := math.sqrt(largest / math.PI)
	for id in order {
		size := sizes[id]
		index[id] = len(circles)
		// A set too small to hold its name, or with no size at all, still gets a circle that shows.
		r := !math.is_inf(size) && !math.is_nan(size) && size > 0 ? math.sqrt(size / math.PI) : 0
		append(&circles, Circle{id = id, x = 0, y = 0, r = layout.js_max(r, widest * 0.3)})
	}
	n := len(circles)
	if n < 2 {
		return circles[:], nil
	}

	// The overlap each pair was given, by the indexes of its circles. The upstream's `overlaps`
	// is only read through `wanted`, so `wanted` is made from it as it is filled.
	overlaps := make(map[int]f64)
	for subset in ensure_pairwise_subsets(subsets) or_return {
		if len(subset.sets) != 2 {
			continue
		}
		a := index[subset.sets[0]]
		b := index[subset.sets[1]]
		if a != b {
			overlaps[min(a, b) * n + max(a, b)] = subset.size
		}
	}
	// How far apart each overlapping pair should be. Pairs that do not overlap only have to keep a gap.
	wanted := make(map[int]f64)
	for key, area in overlaps {
		wanted[key] = distance_for_overlap(circles[key / n].r, circles[key % n].r, area)
	}
	gap := widest * 0.15
	distance :: proc(circles: []Circle, wanted: map[int]f64, n: int, gap: f64, a, b: int) -> f64 {
		if d, ok := wanted[a * n + b]; ok {
			return d
		}
		return circles[a].r + circles[b].r + gap
	}

	if n == 2 {
		circles[1].x = distance(circles[:], wanted, n, gap, 0, 1)
		return circles[:], nil
	}

	if n == 3 {
		// Two sets side by side and the third below, the corners of a triangle whose sides are the
		// three distances. An overlap of all three has to exist, so the triangle shrinks until it does.
		ab := distance(circles[:], wanted, n, gap, 0, 1)
		ac := distance(circles[:], wanted, n, gap, 0, 2)
		bc := distance(circles[:], wanted, n, gap, 1, 2)
		triple := false
		for subset in subsets {
			if distinct_count(subset.sets) == 3 {
				triple = true
				break
			}
		}
		for attempt := 0; attempt < 40; attempt += 1 {
			x := ab > 0 ? (ab * ab + ac * ac - bc * bc) / (2 * ab) : 0
			circles[1].x = ab
			circles[2].x = layout.js_max(-ac, layout.js_min(ac, x))
			circles[2].y = math.sqrt(layout.js_max(ac * ac - x * x, 0))
			if !triple || find_spot(circles[:], {0, 1, 2}, {}).margin > widest * 0.12 {
				break
			}
			ab *= 0.94
			ac *= 0.94
			bc *= 0.94
		}
		return circles[:], nil
	}

	total: f64 = 0
	for c in circles {
		total += 2 * c.r + gap
	}
	rounds := min(300, int(math.floor(3e6 / f64(n * n))))
	if n <= 64 {
		ring := total / TAU
		for &c, i in circles {
			angle := (f64(i) * TAU) / f64(n) - math.PI / 2
			c.x = shared.js_cos(angle) * ring
			c.y = shared.js_sin(angle) * ring
		}
	} else {
		columns := int(math.ceil(math.sqrt(f64(n))))
		cell := 2 * widest + gap
		for &c, i in circles {
			c.x = f64(i % columns) * cell
			c.y = math.floor(f64(i) / f64(columns)) * cell
		}
	}
	dx := make([]f64, n)
	dy := make([]f64, n)
	pulls := make([]int, n)
	for _ in 0 ..< rounds {
		slice.fill(dx, 0)
		slice.fill(dy, 0)
		slice.fill(pulls, 0)
		for a in 0 ..< n {
			for b in a + 1 ..< n {
				overlap, has_overlap := wanted[a * n + b]
				apart := circles[a].r + circles[b].r + gap
				ux := circles[b].x - circles[a].x
				uy := circles[b].y - circles[a].y
				length := layout.js_hypot(ux, uy)
				if !has_overlap && length >= apart {
					continue
				}
				if length < 1e-9 {
					ux = shared.js_cos(f64(a + b))
					uy = shared.js_sin(f64(a + b))
					length = 1
				}
				move := (length - (has_overlap ? overlap : apart)) / 2 / length
				dx[a] += ux * move
				dy[a] += uy * move
				dx[b] -= ux * move
				dy[b] -= uy * move
				pulls[a] += 1
				pulls[b] += 1
			}
		}
		for i in 0 ..< n {
			if pulls[i] == 0 {
				continue
			}
			circles[i].x += dx[i] / f64(pulls[i])
			circles[i].y += dy[i] / f64(pulls[i])
		}
	}
	return circles[:], nil
}

// `new Set(sets).size`.
@(private = "file")
distinct_count :: proc(sets: []string) -> int {
	count := 0
	for id, i in sets {
		seen := false
		for other in sets[:i] {
			if other == id {
				seen = true
				break
			}
		}
		if !seen {
			count += 1
		}
	}
	return count
}

@(private = "file")
Corner :: struct {
	x, y: f64,
	// The two circles, by their index in the list.
	a, b: int,
}

@(private = "file")
whole :: proc(c: Circle, format: proc(value: f64) -> string) -> string {
	return strings.concatenate(
		{
			"M",
			format(c.x - c.r),
			",",
			format(c.y),
			"A",
			format(c.r),
			",",
			format(c.r),
			" 0 1 1 ",
			format(c.x + c.r),
			",",
			format(c.y),
			"A",
			format(c.r),
			",",
			format(c.r),
			" 0 1 1 ",
			format(c.x - c.r),
			",",
			format(c.y),
			"Z",
		},
	)
}

@(private = "file")
within :: proc(circles: []Circle, x, y: f64, skip, other: int) -> bool {
	for c, i in circles {
		if i != skip && i != other && layout.js_hypot(x - c.x, y - c.y) > c.r * (1 + 1e-9) {
			return false
		}
	}
	return true
}

// The outline of the region all the given circles share, as an SVG path, or '' if they share none.
region_path :: proc(circles: []Circle, format: proc(value: f64) -> string) -> string {
	if len(circles) == 1 {
		return whole(circles[0], format)
	}
	// The corners of the region: where two outlines cross inside all the other circles.
	corners := make([dynamic]Corner)
	for i in 0 ..< len(circles) {
		for j in i + 1 ..< len(circles) {
			a := circles[i]
			b := circles[j]
			d := layout.js_hypot(b.x - a.x, b.y - a.y)
			if d >= a.r + b.r || d <= abs(a.r - b.r) || d == 0 {
				continue
			}
			along := (a.r * a.r - b.r * b.r + d * d) / (2 * d)
			up := math.sqrt(layout.js_max(a.r * a.r - along * along, 0))
			mx := a.x + ((b.x - a.x) * along) / d
			my := a.y + ((b.y - a.y) * along) / d
			for sign in ([2]f64{1, -1}) {
				x := mx + (sign * up * (b.y - a.y)) / d
				y := my - (sign * up * (b.x - a.x)) / d
				if within(circles, x, y, i, j) {
					append(&corners, Corner{x, y, i, j})
				}
			}
		}
	}
	if len(corners) < 2 {
		// No corners: either one circle lies inside all the others, or there is nothing shared.
		smallest := 0
		for c, i in circles {
			if c.r < circles[smallest].r {
				smallest = i
			}
		}
		s := circles[smallest]
		for c, i in circles {
			if i != smallest && layout.js_hypot(c.x - s.x, c.y - s.y) + s.r > c.r * (1 + 1e-9) {
				return ""
			}
		}
		return whole(s, format)
	}
	cx: f64 = 0
	cy: f64 = 0
	for p in corners {
		cx += p.x / f64(len(corners))
		cy += p.y / f64(len(corners))
	}
	// The comparator is the difference of the angles: a stable sort by the angle.
	Keyed :: struct {
		angle:  f64,
		corner: Corner,
	}
	keyed := make([]Keyed, len(corners))
	for p, i in corners {
		keyed[i] = {shared.js_atan2(p.y - cy, p.x - cx), p}
	}
	slice.stable_sort_by(keyed, proc(p, q: Keyed) -> bool {
		return p.angle < q.angle
	})
	sorted := make([]Corner, len(corners))
	for k, i in keyed {
		sorted[i] = k.corner
	}
	b := strings.builder_make()
	for i in 0 ..< len(sorted) {
		from := sorted[i]
		to := sorted[(i + 1) % len(sorted)]
		if i == 0 {
			strings.write_string(&b, "M")
			strings.write_string(&b, format(from.x))
			strings.write_string(&b, ",")
			strings.write_string(&b, format(from.y))
		}
		// The side between two corners is an arc of a circle that passes through both; of those, the
		// one whose arc stays inside the others.
		arc := -1
		large := 0
		narrowest := math.INF_F64
		for k in ([2]int{from.a, from.b}) {
			if k != to.a && k != to.b {
				continue
			}
			c := circles[k]
			start := shared.js_atan2(from.y - c.y, from.x - c.x)
			sweep := shared.js_atan2(to.y - c.y, to.x - c.x) - start
			if sweep <= 0 {
				sweep += TAU
			}
			mx := c.x + c.r * shared.js_cos(start + sweep / 2)
			my := c.y + c.r * shared.js_sin(start + sweep / 2)
			width := layout.js_hypot(mx - (from.x + to.x) / 2, my - (from.y + to.y) / 2)
			if width < narrowest {
				narrowest = width
				arc = k
				large = sweep > math.PI ? 1 : 0
			}
		}
		if arc == -1 {
			strings.write_string(&b, "L")
			strings.write_string(&b, format(to.x))
			strings.write_string(&b, ",")
			strings.write_string(&b, format(to.y))
		} else {
			r := format(circles[arc].r)
			strings.write_string(&b, "A")
			strings.write_string(&b, r)
			strings.write_string(&b, ",")
			strings.write_string(&b, r)
			strings.write_string(&b, large == 1 ? " 0 1 1 " : " 0 0 1 ")
			strings.write_string(&b, format(to.x))
			strings.write_string(&b, ",")
			strings.write_string(&b, format(to.y))
		}
	}
	strings.write_string(&b, "Z")
	return strings.to_string(b)
}
