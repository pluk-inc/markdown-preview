// Port of src/diagrams/agentflow/types.ts.
package diagram_agentflow

import shared "../../shared"

Label_Type :: enum u8 {
	Text,
	String,
	Markdown,
}

LABEL_TYPE_NAMES := [Label_Type]string {
	.Text     = "text",
	.String   = "string",
	.Markdown = "markdown",
}

Flow_Text :: struct {
	text: string,
	type: Label_Type,
}

// A source span as Jison reports it: lines start at 1, columns at 0.
Loc :: struct {
	first_line:   int,
	first_column: int,
	last_line:    int,
	last_column:  int,
}

// A `Record<string, YamlValue>`.
Metadata :: ^shared.Yaml_Object

Vertex_Kind :: enum u8 {
	Tool,
	Action,
	Input,
	Refdoc,
	Decision,
	Connector,
	Task,
}

VERTEX_KIND_NAMES := [Vertex_Kind]string {
	.Tool      = "tool",
	.Action    = "action",
	.Input     = "input",
	.Refdoc    = "refdoc",
	.Decision  = "decision",
	.Connector = "connector",
	.Task      = "task",
}

Edge_Semantic :: enum u8 {
	Sequence,
	Reference,
	Failure,
}

EDGE_SEMANTIC_NAMES := [Edge_Semantic]string {
	.Sequence  = "sequence",
	.Reference = "reference",
	.Failure   = "failure",
}

// An optional field the upstream leaves `undefined` is a `Maybe` with no value, or a nil
// pointer. A node is shared by the maps and the list of the model, so it is a pointer.
Agent_Node :: struct {
	id:           string,
	text:         Maybe(string),
	label_type:   Label_Type,
	type:         Maybe(string),
	styles:       [dynamic]string,
	classes:      [dynamic]string,
	dir:          Maybe(string),
	// A `Record<string, string>`: a JavaScript object, so that its keys keep the order of
	// `Object.keys`. Each value is a string. Nil is `undefined`.
	props:        ^shared.Yaml_Object,
	link:         Maybe(string),
	link_target:  Maybe(string),
	metadata:     Metadata,
	is_connector: bool,
}

Agent_Edge :: struct {
	start:              string,
	end:                string,
	type:               Maybe(string),
	text:               string,
	label_type:         Label_Type,
	stroke:             Maybe(string),
	edge_semantic:      Maybe(Edge_Semantic),
	length:             Maybe(int),
	// One `linkStyle` statement gives the same array to each edge it names, and adds to it
	// after: the edges share it, so it is a pointer. Nil is `undefined`.
	style:              ^[dynamic]string,
	classes:            [dynamic]string,
	id:                 Maybe(string),
	is_user_defined_id: bool,
	// The upstream types `interpolate` as a string, but the metadata of an edge (`curve`)
	// stores any YAML value in it as it is. The union's nil is `undefined`.
	interpolate:        shared.Yaml_Value,
	animate:            shared.Yaml_Value,
	animation:          shared.Yaml_Value,
	metadata:           Metadata,
}

Agent_Class_Def :: struct {
	id:          string,
	styles:      [dynamic]string,
	text_styles: [dynamic]string,
}

Agent_Subgraph :: struct {
	id:         string,
	nodes:      [dynamic]string,
	title:      string,
	classes:    [dynamic]string,
	dir:        Maybe(string),
	label_type: Label_Type,
	// Always 'flow'.
	type:       string,
	metadata:   Metadata,
}

Link_Info :: struct {
	type:          string,
	stroke:        string,
	length:        Maybe(int),
	edge_semantic: Maybe(Edge_Semantic),
	text:          Maybe(Flow_Text),
	id:            Maybe(string),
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

Element_Position :: struct {
	start_line:   int,
	start_column: int,
	end_line:     int,
	end_column:   int,
	start_index:  int,
	end_index:    int,
}

Statement_Type :: enum u8 {
	Vertex,
	Edge,
	Subgraph,
	Connector,
	Attachment,
}

STATEMENT_TYPE_NAMES := [Statement_Type]string {
	.Vertex     = "vertex",
	.Edge       = "edge",
	.Subgraph   = "subgraph",
	.Connector  = "connector",
	.Attachment = "attachment",
}

Element_Mapping :: struct {
	id:       string,
	type:     Statement_Type,
	position: Element_Position,
}

Diagnostic_Id :: enum u8 {
	SHAPE_UNSUPPORTED,
	SHAPE_REMOVED,
	EDGE_OPERATOR_UNSUPPORTED,
	REFERENCE_EDGE_LABEL_REJECTED,
	CONNECTOR_REF_UNRESOLVED,
	CONNECTOR_REF_NOT_A_CONNECTOR,
	METADATA_KEY_MISAPPLIED,
	DUPLICATE_ID_NODE,
	RESERVED_SYNTHETIC_ID,
	CONTAINMENT_VIOLATION,
	EDGE_SEMANTIC_CONTRADICTION,
	FLOW_NO_INPUT,
}

Severity :: enum u8 {
	Warning,
	Error,
}

SEVERITY_NAMES := [Severity]string {
	.Warning = "warning",
	.Error   = "error",
}

Diagnostic :: struct {
	id:       Diagnostic_Id,
	severity: Severity,
	message:  string,
	node_id:  Maybe(string),
	edge_id:  Maybe(string),
	// The position of the first mapping of the node or the edge: shared with it, as in the
	// upstream, so that a later change of the mapping shows here too.
	position: ^Element_Position,
}

Semantic_Vertex :: struct {
	id:          string,
	label:       Maybe(string),
	shape:       Maybe(string),
	vertex_kind: Maybe(Vertex_Kind),
	metadata:    Metadata,
}

Semantic_Edge :: struct {
	start:         string,
	end:           string,
	id:            Maybe(string),
	label:         Maybe(string),
	type:          Maybe(string),
	stroke:        Maybe(string),
	edge_semantic: Maybe(Edge_Semantic),
	length:        Maybe(int),
	metadata:      Metadata,
}

Semantic_Subgraph :: struct {
	id:        string,
	type:      Maybe(string),
	title:     Maybe(string),
	nodes:     []string,
	metadata:  Metadata,
	direction: Maybe(string),
}

Semantic_Connector :: struct {
	id:       string,
	title:    Maybe(string),
	metadata: Metadata,
}

// The diagram with presentation-only controls left out, for tools that read what it means.
Semantic_Model :: struct {
	direction:   Maybe(string),
	vertices:    []Semantic_Vertex,
	edges:       []Semantic_Edge,
	sub_graphs:  []Semantic_Subgraph,
	connectors:  []Semantic_Connector,
	diagnostics: []^Diagnostic,
}

// A `Map` keeps the order in which keys were added, and an Odin `map` has none: each map
// has a list beside it in that order, which is what the upstream iterates.
Agentflow_Model :: struct {
	direction:           Maybe(string),
	nodes:               map[string]^Agent_Node,
	node_list:           [dynamic]^Agent_Node,
	edges:               [dynamic]^Agent_Edge,
	subgraphs:           [dynamic]^Agent_Subgraph,
	connectors:          map[string]^Agent_Node,
	connector_list:      [dynamic]^Agent_Node,
	classes:             map[string]^Agent_Class_Def,
	class_list:          [dynamic]^Agent_Class_Def,
	tooltips:            shared.Ordered(string, string),
	default_edge_style:  ^[dynamic]string,
	default_interpolate: Maybe(string),
	// Where each statement sits in the source, in the order the statements were read.
	mappings:            [dynamic]^Element_Mapping,
	diagnostics:         [dynamic]^Diagnostic,
	title:               Maybe(string),
	acc_title:           Maybe(string),
	acc_descr:           Maybe(string),
}
