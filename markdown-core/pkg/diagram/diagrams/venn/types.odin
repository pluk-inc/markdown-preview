// Port of src/diagrams/venn/types.ts.
package diagram_venn

// A set (one id) or an overlap of sets (two or more ids, sorted), with its relative area.
Venn_Subset :: struct {
	sets:  []string,
	size:  f64,
	label: Maybe(string),
}

// A line of text shown inside the region of the given sets.
Venn_Text :: struct {
	sets:  []string,
	id:    string,
	label: Maybe(string),
}

// Targets are the sorted ids of a set or overlap, or the id of a text.
// `styles` is the upstream's `Map`: its entries in the order of their keys' first `set`.
Venn_Style :: struct {
	targets: []string,
	styles:  [dynamic][2]string,
}

// The upstream's `VennModel` is the fields of `Venn_Db` that are not private.
