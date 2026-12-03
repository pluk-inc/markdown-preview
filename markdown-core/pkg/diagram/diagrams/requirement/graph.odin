// Port of src/diagrams/requirement/graph.ts.
package diagram_requirement

import "core:strings"
import shared "../../shared"

Graph_Node :: struct {
	id:          string,
	requirement: ^Requirement,
	element:     ^Requirement_Element,
	css_styles:  []string,
	css_classes: string,
}

// `start` and `end` are nil where the upstream's are undefined.
Graph_Edge :: struct {
	id:       string,
	start:    Maybe(string),
	end:      Maybe(string),
	type:     string,
	contains: bool,
}

Requirement_Graph :: struct {
	nodes:     []Graph_Node,
	edges:     []Graph_Edge,
	direction: string,
}

// The nodes and edges to lay out: requirements first, then elements, as Mermaid orders them.
build_requirement_graph :: proc(model: ^Requirement_Model) -> Requirement_Graph {
	nodes := make([dynamic]Graph_Node, 0, len(model.requirement_keys) + len(model.element_keys))
	for key in model.requirement_keys {
		requirement := model.requirements[key]
		append(
			&nodes,
			Graph_Node {
				id = requirement.name,
				requirement = requirement,
				element = nil,
				css_styles = requirement.css_styles[:],
				css_classes = strings.join(requirement.classes[:], " "),
			},
		)
	}
	for key in model.element_keys {
		element := model.elements[key]
		append(
			&nodes,
			Graph_Node {
				id = element.name,
				requirement = nil,
				element = element,
				css_styles = element.css_styles[:],
				css_classes = strings.join(element.classes[:], " "),
			},
		)
	}
	has :: proc(model: ^Requirement_Model, id: string) -> Maybe(string) {
		return id in model.requirements || id in model.elements ? id : nil
	}
	edges := make([]Graph_Edge, len(model.relations))
	for relation, index in model.relations {
		edges[index] = {
			id       = strings.concatenate({relation.src, "-", relation.dst, "-", shared.js_int(index)}),
			start    = has(model, relation.src),
			end      = has(model, relation.dst),
			type     = relation.type,
			contains = relation.type == RELATIONSHIPS.CONTAINS,
		}
	}
	return {nodes[:], edges, model.direction}
}
