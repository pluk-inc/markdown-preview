// Port of src/diagrams/flowchart/graph.ts.
package diagram_flowchart

import "core:strconv"
import "core:strings"
import shared "../../shared"

// An optional field the upstream leaves `undefined` is a `Maybe` with no value, or a nil
// pointer.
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
	icon:                Maybe(string),
	pos:                 Maybe(string),
	img:                 Maybe(string),
	asset_width:         Maybe(f64),
	asset_height:        Maybe(f64),
	constraint:          Maybe(string),
	color_index:         Maybe(int),
	metadata:            ^shared.Yaml_Object,
}

// The upstream's `curve` is the edge's `interpolate`, which the metadata of an edge can set to
// any YAML value. Only a string names a curve: the port keeps any other value that is true
// as "", which draws as no curve name does.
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
	curve:               string,
}

Flow_Graph :: struct {
	nodes: [dynamic]Graph_Node,
	edges: [dynamic]Graph_Edge,
}

// `value` is set and not "": what the upstream tests for truth.
@(private = "file")
truthy :: proc(value: Maybe(string)) -> bool {
	s, ok := value.?
	return ok && s != ""
}

@(private = "file")
shape_of :: proc(vertex: ^Flow_Node) -> string {
	if truthy(vertex.img) {
		return "imageSquare"
	}
	if truthy(vertex.icon) {
		form := vertex.form.? or_else ""
		if form == "circle" {
			return "iconCircle"
		}
		if form == "square" {
			return "iconSquare"
		}
		if form == "rounded" {
			return "iconRounded"
		}
		return "icon"
	}
	type, ok := vertex.type.?
	if !ok {
		return "squareRect"
	}
	switch type {
	case "square":
		return "squareRect"
	case "round":
		return "roundedRect"
	case:
		return type
	}
}

@(private = "file")
arrows :: proc(type: Maybe(string)) -> [2]string {
	type := type.? or_else ""
	switch type {
	case "arrow_point", "arrow_circle", "arrow_cross":
		return {"none", type}
	case "double_arrow_point", "double_arrow_circle", "double_arrow_cross":
		single := type[len("double_"):]
		return {single, single}
	}
	return {"none", "arrow_point"}
}

// The edge's `interpolate || defaultInterpolate || defaultCurve`.
@(private = "file")
edge_curve :: proc(interpolate: shared.Yaml_Value, default_interpolate: Maybe(string), default_curve: Maybe(string)) -> string {
	if shared.yaml_truthy(interpolate) {
		s, _ := interpolate.(string)
		return s
	}
	if truthy(default_interpolate) {
		return default_interpolate.?
	}
	return default_curve.? or_else ""
}

// `metadata?.view === 'collapsed'`.
@(private = "file")
collapsed_view :: proc(metadata: ^shared.Yaml_Object) -> bool {
	view, _ := shared.yaml_get(metadata, "view")
	s, ok := view.(string)
	return ok && s == "collapsed"
}

// Resolves a parsed flowchart into the nodes and edges that are actually drawn:
// group membership, collapsed subgraphs, class styles and edge defaults.
build_flow_graph :: proc(model: ^Flow_Db, default_curve: Maybe(string) = nil) -> Flow_Graph {
	nodes := make([dynamic]Graph_Node)
	edges := make([dynamic]Graph_Edge)
	subgraphs := model.subgraphs[:]

	compiled :: proc(model: ^Flow_Db, class_names: []string) -> []string {
		out := make([dynamic]string)
		for name in class_names {
			def := model.classes[name] or_else nil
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

	subgraph_parent := make(map[string]string)
	for sg in subgraphs {
		for child_id in sg.nodes {
			if subgraph(model, child_id) != nil {
				subgraph_parent[child_id] = sg.id
			}
		}
	}

	declaration_index := make(map[string]int)
	children_of := make(map[string][dynamic]string)
	for sg in subgraphs {
		parent, ok := subgraph_parent[sg.id]
		if !ok {
			continue
		}
		if kids, has := &children_of[parent]; has {
			append(kids, sg.id)
		} else {
			list := make([dynamic]string)
			append(&list, sg.id)
			children_of[parent] = list
		}
	}
	next_index := 0
	for sg in subgraphs {
		if sg.id in subgraph_parent {
			continue
		}
		pending := make([dynamic]string)
		append(&pending, sg.id)
		for len(pending) > 0 {
			id := pop(&pending)
			if id in declaration_index {
				continue
			}
			declaration_index[id] = next_index
			next_index += 1
			if kids, has := children_of[id]; has {
				for i := len(kids) - 1; i >= 0; i -= 1 {
					append(&pending, kids[i])
				}
			}
		}
	}

	is_collapsed :: proc(model: ^Flow_Db, id: string) -> bool {
		sg := subgraph(model, id)
		return sg != nil && collapsed_view(sg.metadata)
	}
	any_collapsed := false
	for sg in subgraphs {
		if collapsed_view(sg.metadata) {
			any_collapsed = true
		}
	}
	// The outermost collapsed subgraph around each subgraph, resolved once per chain of parents.
	// The upstream's `undefined` is "": a subgraph id is never empty.
	outermost := make(map[string]string)
	outermost_collapsed :: proc(model: ^Flow_Db, outermost: ^map[string]string, subgraph_parent: map[string]string, id: string) -> string {
		chain := make([dynamic]string)
		seen := make(map[string]struct{})
		current, has := id, true
		for has && !(current in outermost) && !(current in seen) {
			seen[current] = {}
			append(&chain, current)
			current, has = subgraph_parent[current]
		}
		result := has ? outermost[current] : ""
		for i := len(chain) - 1; i >= 0; i -= 1 {
			if result == "" && is_collapsed(model, chain[i]) {
				result = chain[i]
			}
			outermost[chain[i]] = result
		}
		return result
	}

	hidden := make(map[string]struct{})
	collapsed_into := make(map[string]string)
	if any_collapsed {
		for sg in subgraphs {
			ancestor := outermost_collapsed(model, &outermost, subgraph_parent, sg.id)
			if ancestor == "" {
				continue
			}
			if sg.id != ancestor {
				hidden[sg.id] = {}
				collapsed_into[sg.id] = ancestor
			}
			for child_id in sg.nodes {
				if child_id == ancestor {
					continue
				}
				hidden[child_id] = {}
				collapsed_into[child_id] = ancestor
			}
		}
	}

	parent_of := make(map[string]string)
	groups := make(map[string]struct{})
	for i := len(subgraphs) - 1; i >= 0; i -= 1 {
		sg := subgraphs[i]
		if sg.id in hidden {
			continue
		}
		if len(sg.nodes) > 0 {
			groups[sg.id] = {}
		}
		for id in sg.nodes {
			parent_of[id] = sg.id
		}
	}

	// `byId`: the index of each subgraph's node in `nodes`.
	by_id := make(map[string]int)
	for i := len(subgraphs) - 1; i >= 0; i -= 1 {
		sg := subgraphs[i]
		if sg.id in hidden {
			continue
		}
		collapsed := collapsed_view(sg.metadata)
		parent, has_parent := parent_of[sg.id]
		color_index, has_index := declaration_index[sg.id]
		node := Graph_Node {
			id                  = sg.id,
			label               = sg.title,
			label_type          = sg.label_type,
			parent_id           = has_parent ? Maybe(string)(parent) : nil,
			css_styles          = {},
			css_compiled_styles = compiled(model, sg.classes[:]),
			css_classes         = strings.join(sg.classes[:], " "),
			shape               = collapsed ? "collapsedGroup" : "rect",
			dir                 = sg.dir,
			is_group            = !collapsed,
			color_index         = has_index ? Maybe(int)(color_index) : nil,
		}
		if !collapsed {
			node.metadata = sg.metadata
		}
		append(&nodes, node)
		by_id[sg.id] = len(nodes) - 1
	}

	for vertex in model.node_list {
		if vertex.id in hidden {
			continue
		}
		if at, ok := by_id[vertex.id]; ok {
			existing := &nodes[at]
			existing.css_styles = vertex.styles[:]
			existing.css_compiled_styles = compiled(model, vertex.classes[:])
			existing.css_classes = strings.join(vertex.classes[:], " ")
			continue
		}
		is_group := vertex.id in groups
		parent, has_parent := parent_of[vertex.id]
		tooltip, has_tooltip := model.tooltips[vertex.id]
		class_list := make([dynamic]string, 0, len(vertex.classes) + 2)
		append(&class_list, "default", "node")
		append(&class_list, ..vertex.classes[:])
		node := Graph_Node {
			id                  = vertex.id,
			label               = vertex.text,
			label_type          = vertex.label_type,
			parent_id           = has_parent ? Maybe(string)(parent) : nil,
			css_styles          = vertex.styles[:],
			css_compiled_styles = compiled(model, class_list[:]),
			css_classes         = strings.concatenate({"default ", strings.join(vertex.classes[:], " ")}),
			dir                 = vertex.dir,
			link                = vertex.link,
			link_target         = vertex.link_target,
			tooltip             = has_tooltip ? Maybe(string)(tooltip) : nil,
			icon                = vertex.icon,
			pos                 = vertex.pos,
			img                 = vertex.img,
			asset_width         = vertex.asset_width,
			asset_height        = vertex.asset_height,
			constraint          = vertex.constraint,
			is_group            = is_group,
			shape               = is_group ? "rect" : shape_of(vertex),
		}
		append(&nodes, node)
	}

	for raw, index in model.edges {
		start := collapsed_into[raw.start] or_else raw.start
		end := collapsed_into[raw.end] or_else raw.end
		if start == end && (raw.start in collapsed_into || raw.end in collapsed_into) {
			continue
		}

		arrow := arrows(raw.type)
		styles := make([dynamic]string)
		if model.default_edge_style != nil {
			append(&styles, ..model.default_edge_style[:])
		}
		if raw.style != nil {
			append(&styles, ..raw.style[:])
		}
		stroke := raw.stroke.? or_else ""
		plain := stroke == "invisible" || (raw.type.? or_else "") == "arrow_open"
		id := raw.id.? or_else ""
		if id == "" {
			buf: [32]u8
			id = strings.concatenate({"L_", start, "_", end, "_", strings.clone(strconv.write_int(buf[:], i64(index), 10))})
		}
		append(
			&edges,
			Graph_Edge {
				id = id,
				is_user_defined_id = raw.is_user_defined_id,
				start = start,
				end = end,
				type = raw.type.? or_else "normal",
				label = raw.text,
				label_type = raw.label_type,
				thickness = raw.stroke,
				pattern = raw.stroke,
				minlen = raw.length,
				classes = stroke == "invisible" ? "" : "edge-thickness-normal edge-pattern-solid flowchart-link",
				arrow_type_start = plain ? "none" : arrow[0],
				arrow_type_end = plain ? "none" : arrow[1],
				css_compiled_styles = compiled(model, raw.classes[:]),
				style = styles[:],
				animate = raw.animate,
				animation = raw.animation,
				curve = edge_curve(raw.interpolate, model.default_interpolate, default_curve),
			},
		)
	}

	return {nodes, edges}
}
