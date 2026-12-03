// Port of src/diagrams/agentflow/graph.ts.
package diagram_agentflow

import "core:strings"
import shared "../../shared"

Graph_Node :: struct {
	id:                  string,
	label:               Maybe(string),
	label_type:          Label_Type,
	shape:               string,
	is_group:            bool,
	parent_id:           Maybe(string),
	css_styles:          []string,
	css_compiled_styles: []string,
	css_classes:         string,
	dir:                 Maybe(string),
	link:                Maybe(string),
	link_target:         Maybe(string),
	tooltip:             Maybe(string),
	// Palette slot of a container.
	color_index:         Maybe(int),
	// What a node is, which picks its palette slot.
	kind:                Maybe(string),
	metadata:            Metadata,
}

Graph_Edge :: struct {
	id:                  string,
	is_user_defined_id:  bool,
	start:               string,
	end:                 string,
	type:                string,
	label:               string,
	label_type:          Label_Type,
	thickness:           Maybe(string),
	pattern:             Maybe(string),
	minlen:              Maybe(int),
	arrow_type_start:    string,
	arrow_type_end:      string,
	css_compiled_styles: []string,
	style:               []string,
	classes:             string,
	animate:             shared.Yaml_Value,
	animation:           shared.Yaml_Value,
	// A string, or a YAML value of the metadata that is not one (the port keeps "" for it,
	// which draws as no curve name does).
	curve:               string,
	metadata:            Metadata,
}

Agent_Graph :: struct {
	nodes: [dynamic]Graph_Node,
	edges: [dynamic]Graph_Edge,
}

// The upstream's `Map<string, number>` of the order of the containers.
Container_Order :: shared.Ordered(string, int)

// The upstream's `kindOf` callback.
vertex_kind_of :: proc(db: ^Agentflow_Db, id: string) -> Maybe(string) {
	if id in db.connectors {
		return "connector"
	}
	if vertex := db.nodes[id]; vertex != nil {
		return VERTEX_KIND_NAMES[vertex_kind(db, vertex)]
	}
	return nil
}

// `metadata?.view === 'collapsed'`.
@(private = "file")
collapsed_view :: proc(metadata: Metadata) -> bool {
	view, _ := shared.yaml_get(metadata, "view")
	s, ok := view.(string)
	return ok && s == "collapsed"
}

@(private = "file")
compiled :: proc(db: ^Agentflow_Db, class_names: ..string) -> []string {
	out := make([dynamic]string)
	for name in class_names {
		def := db.classes[name] or_else nil
		if def == nil {
			continue
		}
		for s in def.styles {
			append(&out, shared.js_trim(s))
		}
		for s in def.text_styles {
			append(&out, shared.js_trim(s))
		}
	}
	return out[:]
}

// Resolves a parsed agentflow into the nodes and edges that are drawn: flow membership, collapsed
// flows, shapes reduced to the ones agentflow has, class styles and palette slots. Shape and
// containment problems are reported on the model as diagnostics.
build_agent_graph :: proc(db: ^Agentflow_Db, palette_length: int, default_curve: Maybe(string) = nil) -> Agent_Graph {
	nodes := make([dynamic]Graph_Node)
	edges := make([dynamic]Graph_Edge)
	subgraphs := db.subgraphs[:]

	// Everything inside a collapsed flow is hidden, and stands for its outermost collapsed flow.
	// Mermaid walks the whole inside of each collapsed flow, in the order the flows closed, and the
	// last walk to reach a thing wins. A thing has one container, so a later walk can only enter an
	// earlier one through its root: it stops there, and the root's owner is followed afterwards.
	hidden := make(map[string]struct{})
	hidden_order := make([dynamic]string)
	owner := make(map[string]string)
	walked := make(map[string]struct{})
	for sg in subgraphs {
		if !collapsed_view(sg.metadata) || sg.id in hidden {
			continue
		}
		pending := make([dynamic]string)
		append(&pending, sg.id)
		for len(pending) > 0 {
			inner := subgraph(db, pop(&pending))
			if inner == nil {
				continue
			}
			for child_id in inner.nodes {
				if child_id == sg.id || child_id in hidden {
					continue
				}
				hidden[child_id] = {}
				append(&hidden_order, child_id)
				owner[child_id] = sg.id
				if !(child_id in walked) {
					append(&pending, child_id)
				}
			}
		}
		walked[sg.id] = {}
	}
	collapsed_into := make(map[string]string)
	for id in hidden_order {
		path := make([dynamic]string)
		append(&path, id)
		top := owner[id]
		for {
			known, has_known := collapsed_into[top]
			up, has_up := known, has_known
			if !has_known {
				up, has_up = owner[top]
			}
			if !has_up {
				break
			}
			if !has_known {
				append(&path, top)
			}
			top = up
			if has_known {
				break
			}
		}
		for p in path {
			collapsed_into[p] = top
		}
	}

	position := make(map[string]int)
	for sg, i in subgraphs {
		position[sg.id] = i
	}

	// Two flows can each name the other. The nesting that would close the loop is dropped.
	parent_of := make(map[string]string)
	closes_loop :: proc(position: map[string]int, parent_of: map[string]string, count: int, child_id, parent_id: string, at: int) -> bool {
		// Only a flow handled earlier in this pass can already be above the parent.
		child_at, ok := position[child_id]
		if !ok || child_at < at {
			return false
		}
		current, has := parent_id, true
		for hops := 0; has && hops <= count; hops += 1 {
			if current == child_id {
				return true
			}
			current, has = parent_of[current]
		}
		return false
	}
	for i := len(subgraphs) - 1; i >= 0; i -= 1 {
		sg := subgraphs[i]
		if sg.id in hidden {
			continue
		}
		for id in sg.nodes {
			if closes_loop(position, parent_of, len(subgraphs), id, sg.id, i) {
				emit_warning(
					db,
					.CONTAINMENT_VIOLATION,
					concat(
						"Container \"",
						sg.id,
						"\" cannot contain \"",
						id,
						"\" because \"",
						id,
						"\" already contains it. The nesting that would close the loop is dropped.",
					),
					node_id = id,
				)
				continue
			}
			parent_of[id] = sg.id
		}
	}

	by_id := make(map[string]int)
	for i := len(subgraphs) - 1; i >= 0; i -= 1 {
		sg := subgraphs[i]
		if sg.id in hidden {
			continue
		}
		collapsed := collapsed_view(sg.metadata)
		metadata := sg.metadata
		if collapsed {
			metadata = shared.yaml_object_make()
			for entry in shared.yaml_entries(sg.metadata) {
				shared.yaml_set(metadata, entry.key, entry.value)
			}
			shared.yaml_set(metadata, "containerType", sg.type)
		}
		parent, has_parent := parent_of[sg.id]
		append(
			&nodes,
			Graph_Node {
				id = sg.id,
				label = sg.title,
				label_type = sg.label_type,
				parent_id = has_parent ? Maybe(string)(parent) : nil,
				css_styles = {},
				css_compiled_styles = compiled(db, ..sg.classes[:]),
				css_classes = strings.join(sg.classes[:], " "),
				shape = collapsed ? "collapsedGroup" : "flowGroup",
				dir = sg.dir,
				is_group = !collapsed,
				metadata = metadata,
			},
		)
		by_id[sg.id] = len(nodes) - 1
	}

	for vertex in db.node_list {
		if vertex.id in hidden {
			continue
		}
		if at, ok := by_id[vertex.id]; ok {
			existing := &nodes[at]
			existing.css_styles = vertex.styles[:]
			existing.css_compiled_styles = compiled(db, ..vertex.classes[:])
			existing.css_classes = strings.join(vertex.classes[:], " ")
			continue
		}
		type := resolve_shape_alias(vertex.type)
		names := make([dynamic]string, 0, len(vertex.classes) + 2)
		append(&names, "default", "node")
		append(&names, ..vertex.classes[:])
		parent, has_parent := parent_of[vertex.id]
		tooltip, has_tooltip := shared.ordered_get(&db.tooltips, vertex.id)
		shape, has_type := type.?
		if !has_type || shape == "square" {
			shape = "squareRect"
		}
		append(
			&nodes,
			Graph_Node {
				id = vertex.id,
				label = vertex.text,
				label_type = vertex.label_type,
				parent_id = has_parent ? Maybe(string)(parent) : nil,
				css_styles = vertex.styles[:],
				css_compiled_styles = compiled(db, ..names[:]),
				css_classes = concat("default ", strings.join(vertex.classes[:], " ")),
				dir = vertex.dir,
				link = vertex.link,
				link_target = vertex.link_target,
				tooltip = has_tooltip ? Maybe(string)(tooltip) : nil,
				metadata = vertex.metadata,
				is_group = false,
				shape = shape,
			},
		)
		by_id[vertex.id] = len(nodes) - 1
	}

	for raw, index in db.edges {
		start := collapsed_into[raw.start] or_else raw.start
		end := collapsed_into[raw.end] or_else raw.end
		// An edge between two things inside one collapsed flow has nothing left to connect.
		if start == end && raw.start != raw.end {
			continue
		}
		styles := make([dynamic]string)
		if db.default_edge_style != nil {
			append(&styles, ..db.default_edge_style[:])
		}
		if raw.style != nil {
			append(&styles, ..raw.style[:])
		}
		raw_type, has_type := raw.type.?
		arrow := "arrow_point"
		if has_type {
			if raw_type == "arrow_open" {
				arrow = "none"
			} else if raw_type == "arrow_cross" || raw_type == "arrow_point" {
				arrow = raw_type
			}
		}
		id := raw.id.? or_else ""
		if id == "" {
			id = concat("L_", start, "_", end, "_", shared.js_int(index))
		}
		// `raw.interpolate || db.defaultInterpolate || defaultCurve`
		curve := ""
		if shared.yaml_truthy(raw.interpolate) {
			curve, _ = raw.interpolate.(string)
		} else if d, ok := db.default_interpolate.?; ok && d != "" {
			curve = d
		} else {
			curve = default_curve.? or_else ""
		}
		append(
			&edges,
			Graph_Edge {
				id = id,
				is_user_defined_id = raw.is_user_defined_id,
				start = start,
				end = end,
				type = has_type ? raw_type : "normal",
				label = raw.text,
				label_type = raw.label_type,
				thickness = raw.stroke,
				pattern = raw.stroke,
				minlen = raw.length,
				classes = "edge-thickness-normal edge-pattern-solid flowchart-link",
				arrow_type_start = "none",
				arrow_type_end = arrow,
				css_compiled_styles = compiled(db, ..raw.classes[:]),
				style = styles[:],
				animate = raw.animate,
				animation = raw.animation,
				curve = curve,
				metadata = raw.metadata,
			},
		)
	}

	normalise_node_shapes(nodes[:], db)

	// Containers are numbered in the order they were written: a walk of the nesting, parents first.
	// `subgraphs` itself is in the order the blocks closed, with a nested flow before its parent.
	children := make(map[string][dynamic]string)
	for sg in subgraphs {
		parent, ok := parent_of[sg.id]
		if !ok {
			continue
		}
		if kids, has := &children[parent]; has {
			append(kids, sg.id)
		} else {
			list := make([dynamic]string)
			append(&list, sg.id)
			children[parent] = list
		}
	}
	order: Container_Order
	for sg in subgraphs {
		if sg.id in parent_of {
			continue
		}
		pending := make([dynamic]string)
		append(&pending, sg.id)
		for len(pending) > 0 {
			id := pop(&pending)
			if shared.ordered_has(&order, id) {
				continue
			}
			shared.ordered_set(&order, id, shared.ordered_len(&order))
			if kids, has := children[id]; has {
				#reverse for kid in kids {
					append(&pending, kid)
				}
			}
		}
	}

	assign_color_slots(nodes[:], db, &order, palette_length)

	return {nodes, edges}
}
