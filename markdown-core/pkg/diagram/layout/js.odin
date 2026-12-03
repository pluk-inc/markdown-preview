// What the layout needs to give the same numbers as JavaScript: how
// `Math.round`, `Math.min`, `Math.max` and `Math.hypot` treat their numbers,
// `Object.is`, `||` on numbers, and a stable sort by a comparator that
// returns a number. No upstream file: see "How the port is written" in
// README.md. The layout package imports nothing of the library, so it keeps
// its own copy of what it needs.
package diagram_layout

import "core:math"

INF :: math.INF_F64
NAN :: math.QNAN_F64

// `Math.round`: halves go up, also for a negative number (-2.5 is -2).
js_round :: proc "contextless" (x: f64) -> f64 {
	if math.is_nan(x) || math.is_inf(x) {
		return x
	}
	r := math.floor(x)
	if x - r >= 0.5 {
		r += 1
	}
	// -0.4 rounds to -0, as in JavaScript.
	if r == 0 && math.sign_bit(x) {
		return -0.0
	}
	return r
}

// `Math.min(a, b)`: NaN if either is NaN, and -0 is less than +0.
js_min :: proc "contextless" (a, b: f64) -> f64 {
	if a != a || b != b {
		return NAN
	}
	if a == 0 && b == 0 {
		return math.sign_bit(a) ? a : b
	}
	return a < b ? a : b
}

// `Math.max(a, b)`: NaN if either is NaN, and +0 is more than -0.
js_max :: proc "contextless" (a, b: f64) -> f64 {
	if a != a || b != b {
		return NAN
	}
	if a == 0 && b == 0 {
		return math.sign_bit(a) ? b : a
	}
	return a > b ? a : b
}

// `Math.hypot(x, y)` as V8 computes it: the values scaled by the larger,
// summed with Kahan's compensation. A plain `sqrt(x*x + y*y)` can differ in
// the last bit, and the layout compares the result with a limit.
js_hypot :: proc "contextless" (x, y: f64) -> f64 {
	ax := abs(x)
	ay := abs(y)
	nan := false
	max: f64 = 0
	if x != x {
		nan = true
	} else if ax > max {
		max = ax
	}
	if y != y {
		nan = true
	} else if ay > max {
		max = ay
	}
	if max == INF {
		return INF
	}
	if nan {
		return NAN
	}
	if max == 0 {
		return 0
	}
	sum: f64 = 0
	compensation: f64 = 0
	for v in ([2]f64{ax, ay}) {
		n := v / max
		summand := n * n - compensation
		preliminary := sum + summand
		compensation = (preliminary - sum) - summand
		sum = preliminary
	}
	return math.sqrt(sum) * max
}

// `a || b` on two numbers: `a` unless it is 0 or NaN.
js_or :: proc "contextless" (a, b: f64) -> f64 {
	return a != 0 && a == a ? a : b
}

// `Object.is(a, b)` on two numbers: NaN is itself, and +0 is not -0.
object_is :: proc "contextless" (a, b: f64) -> bool {
	if a != a {
		return b != b
	}
	return a == b && math.sign_bit(a) == math.sign_bit(b)
}

// `ToInt32`, as a store into an `Int32Array` does it.
js_to_int32 :: proc "contextless" (x: f64) -> int {
	if x != x || math.is_inf(x) {
		return 0
	}
	t := math.trunc(x)
	m := math.mod(t, 4294967296.0)
	if m < 0 {
		m += 4294967296.0
	}
	u := u32(m)
	return int(i32(u))
}

// `Math.sign`: NaN for NaN, and a zero keeps its sign.
js_sign :: proc "contextless" (x: f64) -> f64 {
	return x > 0 ? 1 : x < 0 ? -1 : x
}

// `Number.isFinite`.
is_finite :: proc "contextless" (x: f64) -> bool {
	return !math.is_nan(x) && !math.is_inf(x)
}

// `Array.prototype.sort(cmp)`: stable, and a comparator that gives NaN
// counts as 0. The comparators of the layout are consistent, so any stable
// sort gives the order that V8's TimSort gives.
js_sort :: proc(data: []$E, cmp: proc(a, b: E, user: rawptr) -> f64, user: rawptr) {
	count := len(data)
	if count < 2 {
		return
	}
	RUN :: 8
	for s := 0; s < count; s += RUN {
		end := min(count, s + RUN)
		for i := s + 1; i < end; i += 1 {
			item := data[i]
			j := i - 1
			for j >= s && cmp(data[j], item, user) > 0 {
				data[j + 1] = data[j]
				j -= 1
			}
			data[j + 1] = item
		}
	}
	if count <= RUN {
		return
	}
	from := data
	to := make([]E, count)
	for width := RUN; width < count; width *= 2 {
		for s := 0; s < count; s += 2 * width {
			mid := min(count, s + width)
			end := min(count, s + 2 * width)
			i, j, k := s, mid, s
			for i < mid && j < end {
				if cmp(from[i], from[j], user) > 0 {
					to[k] = from[j]
					j += 1
				} else {
					to[k] = from[i]
					i += 1
				}
				k += 1
			}
			for i < mid {
				to[k] = from[i]
				i += 1
				k += 1
			}
			for j < end {
				to[k] = from[j]
				j += 1
				k += 1
			}
		}
		from, to = to, from
	}
	if raw_data(from) != raw_data(data) {
		copy(data, from)
	}
}

// `Array.prototype.sort(cmp)` as V8 runs it, also for a comparator that is not consistent (one
// that gives NaN, where `js_sort` gives another order): on an array of fewer than 64 items, the
// run at the start (reversed when it descends), then a binary insertion of the rest. A longer
// array is merged by `js_sort`, which gives V8's order for a consistent comparator.
js_sort_v8 :: proc(data: []$E, cmp: proc(a, b: E, user: rawptr) -> f64, user: rawptr) {
	n := len(data)
	if n < 2 {
		return
	}
	if n >= 64 {
		js_sort(data, cmp, user)
		return
	}
	// CountAndMakeRun.
	run := 2
	descending := cmp(data[1], data[0], user) < 0
	previous := data[1]
	for i := 2; i < n; i += 1 {
		order := cmp(data[i], previous, user)
		// A NaN counts as 0, which ends a run that descends.
		if descending ? !(order < 0) : order < 0 {
			break
		}
		previous = data[i]
		run += 1
	}
	if descending {
		for i, j := 0, run - 1; i < j; i, j = i + 1, j - 1 {
			data[i], data[j] = data[j], data[i]
		}
	}
	// BinaryInsertionSort.
	for start := run; start < n; start += 1 {
		left, right := 0, start
		pivot := data[start]
		for left < right {
			mid := left + ((right - left) >> 1)
			if cmp(pivot, data[mid], user) < 0 {
				right = mid
			} else {
				left = mid + 1
			}
		}
		for p := start; p > left; p -= 1 {
			data[p] = data[p - 1]
		}
		data[left] = pivot
	}
}
