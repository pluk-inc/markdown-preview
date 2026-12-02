// Port of src/diagrams/class/markers.ts.
package diagram_class

import "core:strings"
import shared "../../shared"

@(private = "file")
TRIANGLE :: 12
@(private = "file")
DIAMOND :: 16
@(private = "file")
HALF :: 6
@(private = "file")
RING :: 5

// How far the line stops short of the node so that it meets the back of the marker.
class_marker_trim :: proc(type: End_Marker) -> f64 {
	switch type {
	case "extension":
		return TRIANGLE
	case "composition", "aggregation":
		return DIAMOND
	case "lollipop":
		return 2 * RING
	case "dependency":
		return shared.marker_trim("arrow_point")
	}
	return 0
}

// Draws an end marker whose tip is at (x, y), pointing along (dx, dy).
class_marker :: proc(type: End_Marker, x, y, dx, dy: f64, color: string) -> string {
	num :: shared.num
	nx := -dy
	ny := dx
	switch type {
	case "extension":
		bx := x - dx * TRIANGLE
		by := y - dy * TRIANGLE
		return strings.concatenate(
			{
				`<path class="diagram-marker" d="M`,
				num(x),
				",",
				num(y),
				"L",
				num(bx + nx * HALF),
				",",
				num(by + ny * HALF),
				"L",
				num(bx - nx * HALF),
				",",
				num(by - ny * HALF),
				`Z" stroke-linejoin="round"/>`,
			},
		)
	case "composition", "aggregation":
		mx := x - (dx * DIAMOND) / 2
		my := y - (dy * DIAMOND) / 2
		half: f64 = HALF - 1
		return strings.concatenate(
			{
				`<path class="diagram-marker" d="M`,
				num(x),
				",",
				num(y),
				"L",
				num(mx + nx * half),
				",",
				num(my + ny * half),
				"L",
				num(x - dx * DIAMOND),
				",",
				num(y - dy * DIAMOND),
				"L",
				num(mx - nx * half),
				",",
				num(my - ny * half),
				`Z" stroke-linejoin="round"`,
				type == "composition" ? strings.concatenate({` fill="`, color, `"`}) : "",
				"/>",
			},
		)
	case "lollipop":
		return strings.concatenate(
			{`<circle class="diagram-marker" cx="`, num(x - dx * RING), `" cy="`, num(y - dy * RING), `" r="`, shared.js_int(RING), `"/>`},
		)
	case "dependency":
		return shared.marker("arrow_point", x, y, dx, dy, color)
	}
	return ""
}
