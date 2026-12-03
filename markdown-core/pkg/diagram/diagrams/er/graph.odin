// Port of src/diagrams/er/graph.ts.
package diagram_er

import "core:strings"
import shared "../../shared"

Er_Graph_Node :: struct {
	id:                  string,
	label:               string,
	alias:               string,
	attributes:          []Er_Attribute,
	is_group:            bool,
	parent_id:           Maybe(string),
	css_styles:          []string,
	css_compiled_styles: []string,
	css_classes:         string,
	dir:                 Maybe(string),
	label_type:          string,
}

Er_Graph_Edge :: struct {
	id:               string,
	start:            string,
	end:              string,
	label:            string,
	arrow_type_start: string,
	arrow_type_end:   string,
	// 'solid' | 'dashed'
	pattern:          string,
}

Er_Graph :: struct {
	nodes: [dynamic]Er_Graph_Node,
	edges: [dynamic]Er_Graph_Edge,
}

// Resolves a parsed ER diagram into what is drawn: subgraphs as groups, entities as nodes with
// their class styles, and relationships as edges with a marker type at each end.
// The declarations that `build_er_graph` copies onto the nodes, counted before it copies one:
// past `MAX_STYLE_COPIES` the diagram is refused.
check_style_copies :: proc(model: ^Er_Db) -> ^shared.Error {
	count_of :: proc(model: ^Er_Db, class_names: []string) -> int {
		n := 0
		for name in class_names {
			if def, found := model.classes[name]; found {
				n += len(def.styles) + len(def.text_styles)
			}
		}
		return n
	}
	total := 0
	for subgraph in model.subgraphs {
		total += count_of(model, subgraph.classes[:])
		if total > MAX_STYLE_COPIES {
			return too_many_styles()
		}
	}
	for key in model.entity_keys {
		entity := model.entities[key] or_continue
		// The names between single spaces, as `build_er_graph` splits them, with no array.
		rest := entity.css_classes
		for {
			at := strings.index_byte(rest, ' ')
			name := at < 0 ? rest : rest[:at]
			if def, found := model.classes[name]; found {
				total += len(def.styles) + len(def.text_styles)
				if total > MAX_STYLE_COPIES {
					return too_many_styles()
				}
			}
			if at < 0 {
				break
			}
			rest = rest[at + 1:]
		}
	}
	return nil
}

build_er_graph :: proc(model: ^Er_Db) -> Er_Graph {
	nodes := make([dynamic]Er_Graph_Node, 0, len(model.subgraphs) + len(model.entity_keys))
	edges := make([dynamic]Er_Graph_Edge, 0, len(model.relationships))
	subgraphs := model.subgraphs

	compiled :: proc(model: ^Er_Db, class_names: []string) -> []string {
		out := make([dynamic]string)
		for name in class_names {
			def, found := model.classes[name]
			if !found {
				continue
			}
			for style in def.styles {
				append(&out, shared.js_trim(style))
			}
			for style in def.text_styles {
				append(&out, shared.js_trim(style))
			}
		}
		return out[:]
	}

	parent_of := make(map[string]string)
	subgraph_ids := make(map[string]bool)
	for i := len(subgraphs) - 1; i >= 0; i -= 1 {
		subgraph := subgraphs[i]
		subgraph_ids[subgraph.id] = true
		for id in subgraph.nodes {
			parent_of[id] = subgraph.id
		}
	}

	parent :: proc(parent_of: map[string]string, id: string) -> Maybe(string) {
		p, ok := parent_of[id]
		return ok ? Maybe(string)(p) : nil
	}

	for i := len(subgraphs) - 1; i >= 0; i -= 1 {
		subgraph := subgraphs[i]
		append(
			&nodes,
			Er_Graph_Node {
				id = subgraph.id,
				label = subgraph.title,
				alias = "",
				attributes = nil,
				is_group = true,
				parent_id = parent(parent_of, subgraph.id),
				css_styles = subgraph.css_styles[:],
				css_compiled_styles = compiled(model, subgraph.classes[:]),
				css_classes = strings.join(subgraph.classes[:], " "),
				dir = subgraph.dir,
				label_type = subgraph.label_type,
			},
		)
	}

	// A name that is also a subgraph id stands for the subgraph. Mermaid drops such an entity and
	// leaves relationships written before the subgraph pointing at nothing; here they follow it.
	moved := make(map[string]string)
	for name in model.entity_keys {
		entity := model.entities[name]
		if name in subgraph_ids {
			moved[entity.id] = name
			continue
		}
		append(
			&nodes,
			Er_Graph_Node {
				id = entity.id,
				label = entity.label,
				alias = entity.alias,
				attributes = entity.attributes[:],
				is_group = false,
				parent_id = parent(parent_of, name),
				css_styles = entity.css_styles[:],
				css_compiled_styles = compiled(model, strings.split(entity.css_classes, " ")),
				css_classes = entity.css_classes,
				dir = nil,
				label_type = "markdown",
			},
		)
	}

	for relationship, index in model.relationships {
		append(
			&edges,
			Er_Graph_Edge {
				id = strings.concatenate({"id_", relationship.entity_a, "_", relationship.entity_b, "_", shared.js_int(index)}),
				start = moved[relationship.entity_a] or_else relationship.entity_a,
				end = moved[relationship.entity_b] or_else relationship.entity_b,
				label = relationship.role_a,
				arrow_type_start = strings.to_lower(relationship.rel_spec.card_b),
				arrow_type_end = strings.to_lower(relationship.rel_spec.card_a),
				pattern = relationship.rel_spec.rel_type == "IDENTIFYING" ? "solid" : "dashed",
			},
		)
	}

	return {nodes, edges}
}
