// Port of src/diagrams/swimlane/index.ts.
package diagram_swimlane

import "core:strings"
import layout "../../layout"
import shared "../../shared"
import flowchart "../flowchart"

Swimlane_Model :: flowchart.Flow_Db

@(private = "file")
DEFAULT_LANE :: "__swimlane_default__"

// Nodes outside every lane share one unnamed lane, as in Mermaid. Lanes all run the same way,
// so a `direction` inside a subgraph has no effect.
@(private = "file")
prepare :: proc(_data: rawptr, graph: ^flowchart.Flow_Graph) {
	loose := false
	for &node in graph.nodes {
		if node.is_group {
			node.dir = nil
		} else if node.parent_id == nil {
			loose = true
		}
	}
	if !loose {
		return
	}
	for &node in graph.nodes {
		if !node.is_group && node.parent_id == nil {
			node.parent_id = DEFAULT_LANE
		}
	}
	append(
		&graph.nodes,
		flowchart.Graph_Node {
			id = DEFAULT_LANE,
			label = nil,
			label_type = .Text,
			shape = "rect",
			is_group = true,
			parent_id = nil,
			css_styles = {},
			css_compiled_styles = {},
			css_classes = "",
			dir = nil,
		},
	)
}

// A lane: an outline the length of the diagram, with its title in a band at the start.
@(private = "file")
draw_lane :: proc(
	_data: rawptr,
	c: layout.CNode,
	label: shared.Label,
	style: shared.Resolved_Style,
	classes: string,
	id: string,
	dir: layout.Dir,
	icons: Maybe(shared.Icon_Resolver),
) -> string {
	left := c.x - c.w / 2
	top := c.y - c.h / 2
	sideways := dir == .LR || dir == .RL
	cx := sideways ? left + c.pad_top / 2 : c.x
	cy := sideways ? c.y : top + c.pad_top / 2
	text := shared.label_svg(
		label,
		cx,
		cy,
		strings.concatenate({` class="diagram-cluster-label"`, shared.ink_fill(style, "var(--_m)"), style.text}),
		icons,
	)
	b := strings.builder_make()
	strings.write_string(&b, `<g class="diagram-cluster diagram-lane`)
	strings.write_string(&b, classes)
	strings.write_string(&b, `" data-id="`)
	strings.write_string(&b, id)
	strings.write_string(&b, `">`)
	strings.write_string(&b, `<rect x="`)
	strings.write_string(&b, shared.num(left))
	strings.write_string(&b, `" y="`)
	strings.write_string(&b, shared.num(top))
	strings.write_string(&b, `" width="`)
	strings.write_string(&b, shared.num(c.w))
	strings.write_string(&b, `" height="`)
	strings.write_string(&b, shared.num(c.h))
	strings.write_string(&b, `" fill="none" stroke="var(--_b)"/>`)
	strings.write_string(&b, `<rect x="`)
	strings.write_string(&b, shared.num(left))
	strings.write_string(&b, `" y="`)
	strings.write_string(&b, shared.num(top))
	strings.write_string(&b, `" width="`)
	strings.write_string(&b, shared.num(sideways ? c.pad_top : c.w))
	strings.write_string(&b, `" height="`)
	strings.write_string(&b, shared.num(sideways ? c.h : c.pad_top))
	strings.write_string(&b, `" fill="var(--_a)" stroke="var(--_b)"`)
	strings.write_string(&b, style.shape)
	strings.write_string(&b, `/>`)
	if sideways && text != "" {
		strings.write_string(&b, `<g transform="rotate(-90 `)
		strings.write_string(&b, shared.num(cx))
		strings.write_string(&b, ` `)
		strings.write_string(&b, shared.num(cy))
		strings.write_string(&b, `)">`)
		strings.write_string(&b, text)
		strings.write_string(&b, `</g>`)
	} else {
		strings.write_string(&b, text)
	}
	strings.write_string(&b, `</g>`)
	return strings.to_string(b)
}

@(private = "file")
lane_band :: proc(_data: rawptr, c: layout.CNode, dir: layout.Dir) -> [4]f64 {
	left := c.x - c.w / 2
	top := c.y - c.h / 2
	return dir == .LR || dir == .RL ? {left, top, left + c.pad_top, top + c.h} : {left, top, left + c.w, top + c.pad_top}
}

@(private = "file")
lanes :: proc(
	_data: rawptr,
	nodes: []layout.CNode,
	edges: []layout.CEdge,
	dir: layout.Dir,
	options: layout.Layered_Options,
	tight: bool,
) -> layout.Compound_Result {
	// The upstream passes `undefined` when it is not tight: the layout's own default.
	if tight {
		return layout.lane_layout(nodes, edges, dir, options, 12)
	}
	return layout.lane_layout(nodes, edges, dir, options)
}

@(private = "file")
variant := flowchart.Flow_Variant {
	type       = "swimlane",
	prepare    = prepare,
	layout     = lanes,
	draw_group = draw_lane,
	filled_box = lane_band,
}

// A swimlane diagram is a flowchart whose top-level subgraphs are lanes: same syntax, same model.
SWIMLANE :: shared.Diagram {
	type   = .Swimlane,
	math   = true,
	parse  = flowchart.FLOWCHART.parse,
	render = swimlane_render,
}

// The model is the `Flow_Db` that the flowchart's `parse` returned.
@(private = "file")
swimlane_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	v := variant
	return flowchart.render_flowchart((^flowchart.Flow_Db)(model), config, options, &v)
}
