// Port of src/diagrams/ishikawa/types.ts.
package diagram_ishikawa

Ishikawa_Node :: struct {
	text:     string,
	children: [dynamic]^Ishikawa_Node,
}

// The root is the effect; its children are the categories of causes, theirs the causes, and so
// on. The upstream's `IshikawaModel` is the record that `Ishikawa_Db` holds.
