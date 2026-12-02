// Port of src/diagrams/flowchart/types.ts.
package diagram_flowchart

import shared "../../shared"

Label_Type :: enum u8 {
	Text,
	String,
	Markdown,
}

// The type as the upstream writes it.
LABEL_TYPE_NAMES := [Label_Type]string {
	.Text     = "text",
	.String   = "string",
	.Markdown = "markdown",
}

Flow_Text :: struct {
	text: string,
	type: Label_Type,
}

// An optional field the upstream leaves `undefined` is a `Maybe` with no value, or a nil
// pointer. A node is shared by the map and the list of the model, so it is a pointer.
Flow_Node :: struct {
	id:           string,
	text:         Maybe(string),
	label_type:   Label_Type,
	type:         Maybe(string),
	styles:       [dynamic]string,
	classes:      [dynamic]string,
	dir:          Maybe(string),
	// A `Record<string, string>`: a JavaScript object, so that its keys keep the order of
	// `Object.keys`. Each value is a string.
	props:        ^shared.Yaml_Object,
	link:         Maybe(string),
	link_target:  Maybe(string),
	icon:         Maybe(string),
	form:         Maybe(string),
	pos:          Maybe(string),
	img:          Maybe(string),
	constraint:   Maybe(string),
	asset_width:  Maybe(f64),
	asset_height: Maybe(f64),
}

Flow_Edge :: struct {
	start:              string,
	end:                string,
	type:               Maybe(string),
	text:               string,
	label_type:         Label_Type,
	stroke:             Maybe(string),
	length:             Maybe(int),
	// One `linkStyle` statement gives the same array to each edge it names, and adds to it
	// after: the edges share it, so it is a pointer. Nil is `undefined`.
	style:              ^[dynamic]string,
	classes:            [dynamic]string,
	id:                 Maybe(string),
	is_user_defined_id: bool,
	// The upstream types these three as a string and a boolean, but the metadata of an edge
	// (`curve`, `animate`, `animation`) stores any YAML value in them as it is. The union's nil
	// is `undefined`.
	interpolate:        shared.Yaml_Value,
	animate:            shared.Yaml_Value,
	animation:          shared.Yaml_Value,
}

Flow_Class_Def :: struct {
	id:          string,
	styles:      [dynamic]string,
	text_styles: [dynamic]string,
}

Flow_Subgraph :: struct {
	id:         string,
	nodes:      [dynamic]string,
	title:      string,
	classes:    [dynamic]string,
	dir:        Maybe(string),
	label_type: Label_Type,
	// Nil is `undefined`.
	metadata:   ^shared.Yaml_Object,
}

Link_Info :: struct {
	type:   string,
	stroke: string,
	length: Maybe(int),
	text:   Maybe(Flow_Text),
	id:     Maybe(string),
}

// The upstream's `{ stmt: 'dir'; value: string }`.
Doc_Dir :: struct {
	value: string,
}

Doc_Item :: union {
	string,
	[]string,
	Doc_Dir,
}

// A `Map` keeps the order in which keys were added, and an Odin `map` has none: each map
// has a list beside it in that order, which is what the upstream iterates.
Flowchart_Model :: struct {
	direction:           Maybe(string),
	nodes:               map[string]^Flow_Node,
	node_list:           [dynamic]^Flow_Node,
	edges:               [dynamic]^Flow_Edge,
	subgraphs:           [dynamic]^Flow_Subgraph,
	classes:             map[string]^Flow_Class_Def,
	class_list:          [dynamic]^Flow_Class_Def,
	tooltips:            map[string]string,
	tooltip_keys:        [dynamic]string,
	default_edge_style:  ^[dynamic]string,
	default_interpolate: Maybe(string),
	title:               Maybe(string),
	acc_title:           Maybe(string),
	acc_descr:           Maybe(string),
}
