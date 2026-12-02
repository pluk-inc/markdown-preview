// Port of src/diagrams/class/types.ts.
package diagram_class

import shared "../../shared"

// `number | 'none'`: nil is 'none'.
Relation_End :: Maybe(int)

Class_Node :: struct {
	id:            string,
	type:          string,
	label:         string,
	css_classes:   string,
	methods:       [dynamic]^Class_Member,
	members:       [dynamic]^Class_Member,
	annotations:   [dynamic]string,
	styles:        [dynamic]string,
	parent:        Maybe(string),
	link:          Maybe(string),
	link_target:   Maybe(string),
	have_callback: Maybe(bool),
	tooltip:       Maybe(string),
}

Relation :: struct {
	type1:     Relation_End,
	type2:     Relation_End,
	line_type: int,
}

Class_Relation :: struct {
	id1:             string,
	id2:             string,
	relation_title1: string,
	relation_title2: string,
	title:           Maybe(string),
	relation:        Relation,
}

Class_Note :: struct {
	id:     string,
	class:  Maybe(string),
	text:   string,
	index:  int,
	parent: Maybe(string),
}

Class_Interface :: struct {
	id:       string,
	label:    string,
	class_id: string,
}

Namespace_Node :: struct {
	id:       string,
	label:    string,
	classes:  shared.Ordered(string, ^Class_Node),
	notes:    shared.Ordered(string, ^Class_Note),
	children: shared.Ordered(string, ^Namespace_Node),
	parent:   Maybe(string),
	// False for the ancestors created on the way to a dotted name such as `A.B.C`.
	explicit: bool,
}

Style_Class :: struct {
	id:          string,
	styles:      [dynamic]string,
	text_styles: [dynamic]string,
}

// The upstream's `ClassModel` is the interface that `ClassDb` implements: the port has the
// struct only (`Class_Db`, in db.odin).
