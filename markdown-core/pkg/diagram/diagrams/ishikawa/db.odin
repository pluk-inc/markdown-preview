// Port of src/diagrams/ishikawa/db.ts.
package diagram_ishikawa

@(private = "file")
Stacked :: struct {
	level: int,
	node:  ^Ishikawa_Node,
}

Ishikawa_Db :: struct {
	title:      Maybe(string),
	root:       ^Ishikawa_Node,
	// The line of ancestors of the last node, each with its level.
	stack:      [dynamic]Stacked,
	base_level: Maybe(int),
}

// The first line is the effect. Every later line is a cause, nested by its indentation relative
// to the first cause, so the effect itself may be indented more than the causes.
add_node :: proc(db: ^Ishikawa_Db, raw_level: int, text: string) {
	node := new(Ishikawa_Node)
	node.text = text
	if db.root == nil {
		db.root = node
		db.stack = make([dynamic]Stacked)
		append(&db.stack, Stacked{level = 0, node = node})
		return
	}
	if db.base_level == nil {
		db.base_level = raw_level
	}
	level := max(raw_level - db.base_level.? + 1, 1)
	for len(db.stack) > 1 && db.stack[len(db.stack) - 1].level >= level {
		pop(&db.stack)
	}
	append(&db.stack[len(db.stack) - 1].node.children, node)
	append(&db.stack, Stacked{level = level, node = node})
}
