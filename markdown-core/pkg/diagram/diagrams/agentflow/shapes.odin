// Port of src/diagrams/agentflow/shapes.ts.
package diagram_agentflow

import "core:slice"
import flowchart "../flowchart"

// Author-facing names for the shapes that carry meaning in an agentflow.
SHAPE_ALIASES := [?][2]string {
	{"task", "roundedRect"},
	{"tool", "subroutine"},
	{"input", "lean-right"},
	{"decision", "diamond"},
	{"refdoc", "lin-doc"},
	{"action", "hexagon"},
	{"round", "rect"},
}

REMOVED_SHAPES := [?]string {
	"doc",
	"stadium",
	"terminal",
	"circle",
	"trapezoid",
	"inv_trapezoid",
	"inv-trapezoid",
	"doublecircle",
	"double-circle",
	"typeDeclaration",
	"procs",
	"lean_left",
	"lean-left",
	"in-out",
	"cylinder",
	"ellipse",
	"odd",
	"tag-rect",
	"tagged-rectangle",
	"delay",
	"half-rounded-rectangle",
	"lin-rect",
	"lined-rectangle",
	"win-pane",
	"window-pane",
	"curv-trap",
	"curved-trapezoid",
}

ALLOWED_SHAPES := [?]string {
	"roundedRect",
	"subroutine",
	"subprocess",
	"subproc",
	"framed-rectangle",
	"lean-right",
	"diamond",
	"lin-doc",
	"lined-document",
	"hexagon",
	"hex",
	"connector",
	"collapsedGroup",
}

DEFAULT_SHAPE :: "roundedRect"

resolve_shape_alias :: proc(shape: Maybe(string)) -> Maybe(string) {
	name, ok := shape.?
	if !ok || name == "" {
		return shape
	}
	for alias in SHAPE_ALIASES {
		if alias[0] == name {
			return alias[1]
		}
	}
	return name
}

// Mermaid looks a shape name up with `in` on a plain object, so `constructor` passes there too.
is_valid_shape :: proc(name: string) -> bool {
	return flowchart.is_valid_shape(name) || name == "constructor"
}


// Reduces every node's shape to one agentflow draws, reporting the removed and unsupported ones.
normalise_node_shapes :: proc(nodes: []Graph_Node, sink: ^Agentflow_Db) {
	for &node in nodes {
		if node.is_group {
			continue
		}
		if node.shape == "" || node.shape == "squareRect" || node.shape == "rect" {
			node.shape = DEFAULT_SHAPE
		}
		if slice.contains(REMOVED_SHAPES[:], node.shape) {
			emit_error(
				sink,
				.SHAPE_REMOVED,
				concat("shape \"", node.shape, "\" was removed in v0.8.1, using \"", DEFAULT_SHAPE, "\""),
				node_id = node.id,
			)
			node.shape = DEFAULT_SHAPE
		} else if !slice.contains(ALLOWED_SHAPES[:], node.shape) {
			emit_warning(
				sink,
				.SHAPE_UNSUPPORTED,
				concat("shape \"", node.shape, "\" is not supported, using \"", DEFAULT_SHAPE, "\""),
				node_id = node.id,
			)
			node.shape = DEFAULT_SHAPE
		}
	}
}
