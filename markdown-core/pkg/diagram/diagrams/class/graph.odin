// Port of src/diagrams/class/graph.ts.
package diagram_class

import "core:strings"
import shared "../../shared"

Node_Shape :: enum u8 {
	rect,
	classBox,
	note,
	interface,
}

// 'aggregation' | 'extension' | 'composition' | 'dependency' | 'lollipop' | 'none'
End_Marker :: string

Graph_Node :: struct {
	id:          string,
	label:       string,
	is_group:    bool,
	shape:       Node_Shape,
	parent_id:   Maybe(string),
	// Index of the namespace node this one is drawn in, or -1.
	parent:      int,
	class_node:  ^Class_Node,
	// Position among the classes, in declaration order. Namespaces and notes have none.
	color_index: Maybe(int),
}

Edge_Pattern :: enum u8 {
	solid,
	dashed,
	dotted,
}

Graph_Edge :: struct {
	id:                string,
	start:             string,
	end:               string,
	// Indexes into the node list. Ids alone are ambiguous: a class may be named `note0` or `interface0`.
	source:            int,
	target:            int,
	label:             Maybe(string),
	arrow_type_start:  End_Marker,
	arrow_type_end:    End_Marker,
	start_label_right: string,
	end_label_left:    string,
	pattern:           Edge_Pattern,
	classes:           string,
}

Class_Graph :: struct {
	nodes: [dynamic]Graph_Node,
	edges: [dynamic]Graph_Edge,
}

@(private = "file")
MARKERS := [5]End_Marker{"aggregation", "extension", "composition", "dependency", "lollipop"}

@(private = "file")
marker :: proc(type: Relation_End) -> End_Marker {
	if t, ok := type.?; ok && t >= 0 && t < len(MARKERS) {
		return MARKERS[t]
	}
	return "none"
}

// What the upstream's closure `declaredAncestor` shares.
@(private = "file")
Ancestors :: struct {
	model:        ^Class_Db,
	hierarchical: bool,
	declared:     map[string]Maybe(string),
}

@(private = "file")
declared_ancestor :: proc(a: ^Ancestors, id: Maybe(string)) -> Maybe(string) {
	start, ok := id.?
	if a.hierarchical || !ok {
		return id
	}
	chain := make([dynamic]string)
	current: Maybe(string) = start
	found: Maybe(string)
	for {
		c, has := current.?
		if !has || c == "" {
			break
		}
		if d, seen := a.declared[c]; seen {
			found = d
			break
		}
		ns, known := a.model.namespaces.values[c]
		if !known {
			break
		}
		if ns.explicit {
			found = c
			break
		}
		append(&chain, c)
		current = ns.parent
	}
	for visited in chain {
		a.declared[visited] = found
	}
	return found
}

@(private = "file")
group :: proc(namespace_at: ^map[string]int, id: Maybe(string)) -> int {
	s, ok := id.?
	if !ok {
		return -1
	}
	return namespace_at[s] or_else -1
}

// Resolves a parsed class diagram into the nodes and edges that are drawn. With `hierarchical`
// off, only namespaces the source declares are kept and each is labeled with its full name.
build_class_graph :: proc(model: ^Class_Db, hierarchical := true) -> Class_Graph {
	nodes := make([dynamic]Graph_Node)
	edges := make([dynamic]Graph_Edge)
	namespace_at := make(map[string]int)
	class_at := make(map[string]int)
	interface_at := make(map[string]int)

	ancestors := Ancestors {
		model        = model,
		hierarchical = hierarchical,
		declared     = make(map[string]Maybe(string)),
	}

	for key in model.namespaces.keys {
		ns := model.namespaces.values[key]
		if !hierarchical && !ns.explicit {
			continue
		}
		namespace_at[ns.id] = len(nodes)
		append(
			&nodes,
			Graph_Node {
				id = ns.id,
				label = hierarchical ? ns.label : ns.id,
				is_group = true,
				shape = .rect,
				parent_id = hierarchical ? ns.parent : nil,
				parent = -1,
			},
		)
	}
	for &node in nodes {
		node.parent = group(&namespace_at, node.parent_id)
	}

	color_index := 0
	for key in model.classes.keys {
		class_node := model.classes.values[key]
		parent_id := declared_ancestor(&ancestors, class_node.parent)
		class_at[class_node.id] = len(nodes)
		append(
			&nodes,
			Graph_Node {
				id = class_node.id,
				label = class_node.label,
				is_group = false,
				shape = .classBox,
				parent_id = parent_id,
				parent = group(&namespace_at, parent_id),
				class_node = class_node,
				color_index = color_index,
			},
		)
		color_index += 1
	}

	for key in model.notes.keys {
		note := model.notes.values[key]
		parent_id := declared_ancestor(&ancestors, note.parent)
		target := -1
		if class, ok := note.class.?; ok {
			target = class_at[class] or_else -1
		}
		if target != -1 {
			append(
				&edges,
				Graph_Edge {
					id = strings.concatenate({"edgeNote", shared.js_int(note.index)}),
					start = note.id,
					end = nodes[target].id,
					source = len(nodes),
					target = target,
					label = nil,
					arrow_type_start = "none",
					arrow_type_end = "none",
					start_label_right = "",
					end_label_left = "",
					pattern = .dotted,
					classes = "relation",
				},
			)
		}
		append(
			&nodes,
			Graph_Node{id = note.id, label = note.text, is_group = false, shape = .note, parent_id = parent_id, parent = group(&namespace_at, parent_id)},
		)
	}

	// Mermaid leaves every lollipop interface outside the namespaces. Here it stays beside its class.
	for item in model.interfaces {
		owner, has_owner := class_at[item.class_id]
		interface_at[item.id] = len(nodes)
		append(
			&nodes,
			Graph_Node {
				id = item.id,
				label = item.label,
				is_group = false,
				shape = .interface,
				parent_id = nil,
				parent = !has_owner ? -1 : nodes[owner].parent,
			},
		)
	}

	count := 0
	for relation in model.relations {
		count += 1
		type1 := relation.relation.type1
		type2 := relation.relation.type2
		// addRelation swaps in an interface for the lollipop end of a relation with no other marker.
		t1, has1 := type1.?
		t2, has2 := type2.?
		start_is_interface := has1 && t1 == RELATION_TYPE_LOLLIPOP && !has2
		end_is_interface := !start_is_interface && has2 && t2 == RELATION_TYPE_LOLLIPOP && !has1
		start_at := start_is_interface ? &interface_at : &class_at
		end_at := end_is_interface ? &interface_at : &class_at
		append(
			&edges,
			Graph_Edge {
				id = strings.concatenate({"id_", relation.id1, "_", relation.id2, "_", shared.js_int(count)}),
				start = relation.id1,
				end = relation.id2,
				source = start_at[relation.id1] or_else -1,
				target = end_at[relation.id2] or_else -1,
				label = relation.title,
				arrow_type_start = marker(type1),
				arrow_type_end = marker(type2),
				start_label_right = relation.relation_title1 == "none" ? "" : relation.relation_title1,
				end_label_left = relation.relation_title2 == "none" ? "" : relation.relation_title2,
				pattern = relation.relation.line_type == 1 ? .dashed : .solid,
				classes = "relation",
			},
		)
	}

	return {nodes, edges}
}
