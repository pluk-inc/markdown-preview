// Port of src/diagrams/sankey/db.ts.
package diagram_sankey

Sankey_Node :: struct {
	id:    string,
	index: int,
}

Sankey_Link :: struct {
	source: ^Sankey_Node,
	target: ^Sankey_Node,
	value:  f64,
}

// The upstream's `SankeyModel` is the interface that `SankeyDb` implements: the port has the
// record only.
Sankey_Db :: struct {
	nodes:     [dynamic]^Sankey_Node,
	links:     [dynamic]Sankey_Link,
	title:     Maybe(string),
	acc_title: Maybe(string),
	acc_descr: Maybe(string),
	lookup:    map[string]^Sankey_Node,
}

find_or_create_node :: proc(db: ^Sankey_Db, id: string) -> ^Sankey_Node {
	node, ok := db.lookup[id]
	if !ok {
		node = new(Sankey_Node)
		node^ = {id, len(db.nodes)}
		db.lookup[id] = node
		append(&db.nodes, node)
	}
	return node
}

add_link :: proc(db: ^Sankey_Db, source: ^Sankey_Node, target: ^Sankey_Node, value: f64) {
	append(&db.links, Sankey_Link{source, target, value})
}
