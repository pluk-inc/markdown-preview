// Port of src/diagrams/common/fit-width.ts.
package diagram_common

import shared "../../shared"

// The upstream's `draw` callbacks are closures. The port passes a procedure and its data; a
// callback returns an error where the drawing can fail.
Draw_Plot :: proc(data: rawptr, plot: f64, narrow: bool) -> (shared.Rendered, ^shared.Error)
Draw_Turned :: proc(data: rawptr, down: bool) -> (shared.Rendered, ^shared.Error)

// `available !== undefined && available > 0`: the host's width, when it gives one.
@(private = "file")
host_width :: proc(options: shared.Render_Options) -> (f64, bool) {
	available, ok := options.max_width.?
	return available, ok && available > 0
}

// Draws a chart whose plot can be any width, and tries to make the whole diagram fit the width
// the host has. What surrounds the plot (labels, a legend) is only known once it is drawn, so
// the plot gives up the overflow and is drawn again. `narrow` tells the chart that it did not
// fit at its own width, for a chart that then arranges itself differently.
//
// The fit is not certain: the plot is never narrower than `least` (or `natural`, when that is
// smaller), and it is drawn again at most three times. A result can still be wider than the
// host's width; a caller that needs it to fit checks `result.width`.
fit_width :: proc(
	options: shared.Render_Options,
	natural: f64,
	least: f64,
	draw: Draw_Plot,
	data: rawptr,
) -> (
	result: shared.Rendered,
	err: ^shared.Error,
) {
	result = draw(data, natural, false) or_return
	available, ok := host_width(options)
	if !ok || result.width <= available {
		return
	}
	floor := min(least, natural)
	plot := natural
	result = draw(data, plot, true) or_return
	for round := 0; round < 3 && result.width > available && plot > floor; round += 1 {
		plot = max(floor, plot - (result.width - available))
		result = draw(data, plot, true) or_return
	}
	return
}

// The width a title may take before it wraps.
title_room :: proc(options: shared.Render_Options) -> f64 {
	available, ok := host_width(options)
	return ok ? max(80, available - 2 * (options.padding.? or_else 8)) : 4000
}

// For a chart that is drawn to a set width: its own, or the host's when that is smaller.
// `around` is what the chart adds outside that width.
cap_width :: proc(options: shared.Render_Options, natural: f64, least: f64, around: f64 = 0) -> f64 {
	available, ok := host_width(options)
	if !ok {
		return natural
	}
	return max(min(least, natural), min(natural, available - around))
}

@(private = "file")
BREAKPOINT :: 640

// For a diagram that can run across or down: draws it across, and down instead when the host
// allows it, the width it has is under the breakpoint, across does not fit, and down is narrower.
turn_to_fit :: proc(options: shared.Render_Options, draw: Draw_Turned, data: rawptr) -> (result: shared.Rendered, err: ^shared.Error) {
	across := draw(data, false) or_return
	available, ok := host_width(options)
	auto, has_auto := options.auto_direction.?
	if (has_auto && auto == false) || !ok || across.width <= available {
		return across, nil
	}
	breakpoint, has_breakpoint := options.direction_breakpoint.?
	if available >= (has_breakpoint && breakpoint > 0 ? breakpoint : BREAKPOINT) {
		return across, nil
	}
	down := draw(data, true) or_return
	return down.width < across.width ? down : across, nil
}

runs_across :: proc(direction: Maybe(string)) -> bool {
	d, ok := direction.?
	return ok && (d == "LR" || d == "RL")
}

// Draws a diagram with room to spare, and tightly instead when that does not fit the width the
// host has and tight is narrower.
tighten :: proc(options: shared.Render_Options, draw: Draw_Turned, data: rawptr) -> (result: shared.Rendered, err: ^shared.Error) {
	loose := draw(data, false) or_return
	available, ok := host_width(options)
	if !ok || loose.width <= available {
		return loose, nil
	}
	tight := draw(data, true) or_return
	return tight.width < loose.width ? tight : loose, nil
}
