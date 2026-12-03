// Port of src/diagrams/c4/types.ts.
package diagram_c4

import shared "../../shared"

// A `$key="value"` argument.
C4_Named :: struct {
	key:   string,
	value: string,
}

// nil is the upstream's undefined: an argument that was not given.
C4_Attr :: union {
	string,
	C4_Named,
}

// Named arguments that set no known field: a `Map`, with its keys in the order they were added.
C4_Extra :: shared.Ordered(string, string)

// The upstream's `C4Element`, and its `C4Shape` and `C4Boundary`, which add one field each: a
// record of the port is all three, with `kind` set on a shape and `node_type` on a deployment node.
C4_Element :: struct {
	alias:         string,
	label:         string,
	// A named argument written where the alias or the label belongs. It is applied to the field it names.
	alias_attr:    Maybe(C4_Named),
	label_attr:    Maybe(C4_Named),
	parent:        ^C4_Element,
	type:          Maybe(string),
	descr:         Maybe(string),
	techn:         Maybe(string),
	sprite:        Maybe(string),
	tags:          Maybe(string),
	link:          Maybe(string),
	bg_color:      Maybe(string),
	font_color:    Maybe(string),
	border_color:  Maybe(string),
	shadowing:     Maybe(string),
	shape:         Maybe(string),
	legend_text:   Maybe(string),
	legend_sprite: Maybe(string),
	// Named arguments that set no known field.
	extra:         ^C4_Extra,
	// Mermaid's typeC4Shape: person, external_system_db, container_queue and so on.
	kind:          string,
	// Set on deployment nodes: node, nodeL or nodeR.
	node_type:     Maybe(string),
}

C4_Shape :: C4_Element
C4_Boundary :: C4_Element

C4_Rel :: struct {
	type:       string,
	from:       string,
	to:         string,
	label:      string,
	from_attr:  Maybe(C4_Named),
	to_attr:    Maybe(C4_Named),
	label_attr: Maybe(C4_Named),
	techn:      Maybe(string),
	descr:      Maybe(string),
	sprite:     Maybe(string),
	tags:       Maybe(string),
	link:       Maybe(string),
	text_color: Maybe(string),
	line_color: Maybe(string),
	offset_x:   Maybe(f64),
	offset_y:   Maybe(f64),
	extra:      ^C4_Extra,
}

// The upstream's `C4Model` is the fields of `C4_Db` (db.odin).
