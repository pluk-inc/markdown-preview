// Port of src/diagrams/mindmap/db.ts.
package diagram_mindmap

import "core:strings"
import shared "../../shared"
import common "../common"

Mindmap_Node :: struct {
	id:       int,
	node_id:  string,
	level:    int,
	descr:    string,
	type:     int,
	children: [dynamic]^Mindmap_Node,
	is_root:  bool,
	// Index of the first-level branch the node belongs to, wrapping after eleven as in Mermaid.
	section:  Maybe(int),
	class:    Maybe(string),
	icon:     Maybe(string),
}

// The upstream's `MindmapModel` is the database itself: its `title` and `nodes`.

@(private = "file")
SECTIONS :: 11

Mindmap_Db :: struct {
	title:      Maybe(string),
	// In source order, which is depth-first. The first node is the root.
	nodes:      [dynamic]^Mindmap_Node,
	base_level: int,
	// The chain of nodes that can still take children, with strictly increasing levels.
	open:       [dynamic]^Mindmap_Node,
}

// The database as the outline grammar calls it: `getType` is the shared one.
mindmap_outline_db :: proc(db: ^Mindmap_Db) -> common.Outline_Db {
	return {
		data = db,
		add_node = proc(data: rawptr, level: int, id: string, descr: string, type: int, _shape_data: Maybe(string)) -> ^shared.Error {
			return add_node((^Mindmap_Db)(data), level, id, descr, type)
		},
		decorate_node = proc(data: rawptr, decoration: common.Decoration) {
			decorate_node((^Mindmap_Db)(data), decoration)
		},
	}
}

add_node :: proc(db: ^Mindmap_Db, level: int, id: string, descr: string, type: int) -> ^shared.Error {
	level := level
	is_root := len(db.nodes) == 0
	if is_root {
		db.base_level = level
	}
	level -= db.base_level

	// Mermaid's parent is the last node with a smaller indentation, wherever it is in the tree.
	depth := len(db.open)
	for depth > 0 && db.open[depth - 1].level >= level {
		depth -= 1
	}
	parent := depth > 0 ? db.open[depth - 1] : nil
	if parent == nil && !is_root {
		return shared.new_error(
			strings.concatenate({`There can be only one root. No parent could be found for ("`, descr, `")`}),
			.Semantic,
			{type = "mindmap"},
		)
	}
	node := new(Mindmap_Node)
	node^ = {
		id       = len(db.nodes),
		node_id  = id,
		level    = level,
		descr    = descr,
		type     = type,
		children = make([dynamic]^Mindmap_Node),
		is_root  = is_root,
	}
	if parent != nil {
		node.section = parent.is_root ? len(parent.children) % SECTIONS : parent.section
		append(&parent.children, node)
	}
	resize(&db.open, depth)
	append(&db.open, node)
	append(&db.nodes, node)
	return nil
}

// Mermaid throws a TypeError when a decoration comes before any node. Here it is ignored.
decorate_node :: proc(db: ^Mindmap_Db, decoration: common.Decoration) {
	if len(db.nodes) == 0 {
		return
	}
	node := db.nodes[len(db.nodes) - 1]
	if icon, ok := decoration.icon.?; ok && icon != "" {
		node.icon = icon
	}
	if class, ok := decoration.class.?; ok && class != "" {
		node.class = class
	}
}
