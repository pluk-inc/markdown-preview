// Port of src/diagrams/er/markers.ts.
package diagram_er

import "core:strings"
import shared "../../shared"

// How far a marker reaches back along its line from the box it touches.
MARKER_LENGTH :: 18

@(private = "file")
BAR :: 5
@(private = "file")
FOOT :: 6
@(private = "file")
FOOT_LENGTH :: 10
@(private = "file")
RING :: 3.5

// What the upstream's closures share.
@(private = "file")
Marker_At :: struct {
	x, y, dx, dy: f64,
}

@(private = "file")
at :: proc(m: Marker_At, back: f64, side: f64) -> string {
	return strings.concatenate({shared.num(m.x - m.dx * back - m.dy * side), ",", shared.num(m.y - m.dy * back + m.dx * side)})
}

@(private = "file")
bar :: proc(m: Marker_At, back: f64) -> string {
	return strings.concatenate({"M", at(m, back, -BAR), "L", at(m, back, BAR)})
}

@(private = "file")
ring :: proc(m: Marker_At, back: f64) -> string {
	return strings.concatenate(
		{
			`<circle class="diagram-marker" cx="`,
			shared.num(m.x - m.dx * back),
			`" cy="`,
			shared.num(m.y - m.dy * back),
			`" r="`,
			shared.js_number(RING),
			`" fill="var(--_bg)"/>`,
		},
	)
}

@(private = "file")
path :: proc(d: string) -> string {
	return strings.concatenate({`<path class="diagram-marker" d="`, d, `"/>`})
}

// Draws a crow's foot cardinality marker over the end of a line that meets a box at (x, y)
// while travelling along the unit vector (dx, dy). Types are Mermaid's lower-cased cardinalities.
er_marker :: proc(type: string, x, y, dx, dy: f64) -> string {
	m := Marker_At{x, y, dx, dy}
	foot :: proc(m: Marker_At) -> string {
		return strings.concatenate({"M", at(m, 0, -FOOT), "L", at(m, FOOT_LENGTH, 0), "L", at(m, 0, FOOT)})
	}

	switch type {
	case "only_one":
		return path(strings.concatenate({bar(m, 6), bar(m, 10)}))
	case "zero_or_one":
		return strings.concatenate({path(bar(m, 6)), ring(m, 13.5)})
	case "one_or_more":
		return path(strings.concatenate({foot(m), bar(m, FOOT_LENGTH + 3.5)}))
	case "zero_or_more":
		return strings.concatenate({path(foot(m)), ring(m, FOOT_LENGTH + RING + 0.5)})
	case "md_parent":
		return strings.concatenate({`<path class="diagram-marker" d="M`, at(m, 0, 0), "L", at(m, 6, 4), "L", at(m, 12, 0), "L", at(m, 6, -4), `Z" fill="var(--_bg)"/>`})
	}
	return ""
}
