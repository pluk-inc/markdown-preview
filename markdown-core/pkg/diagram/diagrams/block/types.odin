// Port of src/diagrams/block/types.ts.
package diagram_block

// One shape for blocks, edges, and the statements that set columns, classes, and styles, as in Mermaid.
//
// A field the upstream leaves `undefined` is a `Maybe` with no value; a list that is
// `undefined` there is nil here (a list the upstream sets is never empty where nil could be
// mistaken for it). `children` is what the parser gives (`inner`, statements) and, after
// `set_hierarchy`, the blocks (`children`).
Block :: struct {
	id:               Maybe(string),
	type:             string,
	label:            Maybe(string),
	inner:            [dynamic]Statement,
	children:         [dynamic]^Block,
	columns:          Maybe(f64),
	width_in_columns: Maybe(f64),
	// Number of cells a `space` statement asked for.
	width:            Maybe(f64),
	directions:       []string,
	classes:          [dynamic]string,
	styles:           []string,
	color_index:      Maybe(int),
	start:            Maybe(string),
	end:              Maybe(string),
	arrow_type_start: Maybe(string),
	arrow_type_end:   Maybe(string),
	thickness:        Maybe(string),
	pattern:          Maybe(string),
	css:              Maybe(string),
	style_class:      Maybe(string),
	styles_str:       Maybe(string),
}

// A statement with links is a list: block, edge, block, and so on.
Statement :: union {
	^Block,
	[dynamic]^Block,
}

Block_Class_Def :: struct {
	id:          string,
	styles:      [dynamic]string,
	text_styles: [dynamic]string,
}

// The upstream's `BlockModel` is the interface that `Block_Db` implements: the port reads the
// db (db.odin). `accTitle` and `accDescr` are never set: the grammar reads them but has no
// statement that accepts them.
