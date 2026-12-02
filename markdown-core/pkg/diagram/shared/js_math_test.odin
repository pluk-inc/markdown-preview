// The test of js_math.odin: the bits of each result, compared with Node's. No upstream file.
package diagram_shared

import "core:testing"

@(test)
js_math_matches_node :: proc(t: ^testing.T) {
	same :: proc(got, want: f64) -> bool {
		// NaN has more than one encoding.
		return got != got ? want != want : transmute(u64)got == transmute(u64)want
	}
	failed := 0
	for c in math_cases() {
		a, b, x := transmute(f64)c[0], transmute(f64)c[1], transmute(f64)c[2]
		if !same(js_cos(a), transmute(f64)c[3]) || !same(js_sin(a), transmute(f64)c[4]) || !same(js_atan2(a, b), transmute(f64)c[5]) || !same(js_acos(x), transmute(f64)c[6]) {
			failed += 1
			if failed <= 5 {
				testing.expectf(t, false, "a %v b %v x %v: cos %v sin %v atan2 %v acos %v", a, b, x, js_cos(a), js_sin(a), js_atan2(a, b), js_acos(x))
			}
		}
	}
	testing.expectf(t, failed == 0, "%d of %d rows differ", failed, len(math_cases()))
}

@(test)
js_log_matches_node :: proc(t: ^testing.T) {
	same :: proc(got, want: f64) -> bool {
		return got != got ? want != want : transmute(u64)got == transmute(u64)want
	}
	failed: [4]int
	names := [4]string{"log", "log10", "log2", "asin"}
	for c in log_cases() {
		y, x := transmute(f64)c[0], transmute(f64)c[1]
		got := [4]f64{js_log(y), js_log10(y), js_log2(y), js_asin(x)}
		for g, i in got {
			if !same(g, transmute(f64)c[2 + i]) {
				failed[i] += 1
				if failed[i] <= 3 {
					testing.expectf(t, false, "%s(%v): %v, not %v", names[i], i == 3 ? x : y, g, transmute(f64)c[2 + i])
				}
			}
		}
	}
	testing.expectf(t, failed == {}, "rows that differ: log %d, log10 %d, log2 %d, asin %d, of %d", failed[0], failed[1], failed[2], failed[3], len(log_cases()))
}
