// Port of src/diagrams/xychart/ticks.ts.
package diagram_xychart

import "core:math"
import layout "../../layout"
import shared "../../shared"

// A step of 1, 2 or 5 times a power of ten that divides `span` into about `count` parts.
// A step below one comes back as the negative of its inverse, which is a whole number, so that
// tick values are found by division and print without rounding noise (0.3, not 0.30000000000000004).
tick_step :: proc(span: f64, count: f64) -> f64 {
	raw := span / layout.js_max(count, 1)
	power := math.floor(shared.js_log10(raw))
	unit := raw / shared.power_of_ten(power)
	factor: f64 = unit >= 7.07 ? 10 : unit >= 3.16 ? 5 : unit >= 1.41 ? 2 : 1
	return power < 0 ? -shared.power_of_ten(-power) / factor : factor * shared.power_of_ten(power)
}

tick_index :: proc(step: f64, value: f64) -> f64 {
	return step > 0 ? value / step : value * -step
}

tick_value :: proc(step: f64, index: f64) -> f64 {
	return step > 0 ? index * step : index / -step
}

// The multiples of a step from `lo` to `hi`, both included.
ticks_between :: proc(lo: f64, hi: f64, step: f64) -> []f64 {
	first := shared.js_round(tick_index(step, lo))
	if tick_value(step, first) < lo {
		first += 1
	}
	last := shared.js_round(tick_index(step, hi))
	if tick_value(step, last) > hi {
		last -= 1
	}
	out := make([dynamic]f64)
	for i := first; i <= last && len(out) < 100; i += 1 {
		append(&out, tick_value(step, i))
	}
	return out[:]
}
