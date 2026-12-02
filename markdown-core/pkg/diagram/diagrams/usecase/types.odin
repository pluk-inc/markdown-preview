// Port of src/diagrams/usecase/types.ts.
package diagram_usecase

import shared "../../shared"

Label_Type :: enum u8 {
	Text,
	Markdown,
}

LABEL_TYPE_NAMES := [Label_Type]string {
	.Text     = "text",
	.Markdown = "markdown",
}

Actor_Type :: enum u8 {
	Normal,
	Hollow,
	Awesome,
	Icon,
}

ACTOR_TYPE_NAMES := [Actor_Type]string {
	.Normal  = "normal",
	.Hollow  = "hollow",
	.Awesome = "awesome",
	.Icon    = "icon",
}

Use_Case_Shape :: enum u8 {
	Ellipse,
	Rect,
}

USE_CASE_SHAPE_NAMES := [Use_Case_Shape]string {
	.Ellipse = "ellipse",
	.Rect    = "rect",
}

Boundary_Type :: enum u8 {
	Rect,
	Package,
}

BOUNDARY_TYPE_NAMES := [Boundary_Type]string {
	.Rect    = "rect",
	.Package = "package",
}

Relationship_Type :: enum u8 {
	Association,
	Include,
	Extend,
	Generalization,
}

RELATIONSHIP_TYPE_NAMES := [Relationship_Type]string {
	.Association    = "association",
	.Include        = "include",
	.Extend         = "extend",
	.Generalization = "generalization",
}

Animation :: enum u8 {
	Fast,
	Slow,
}

ANIMATION_NAMES := [Animation]string {
	.Fast = "fast",
	.Slow = "slow",
}

// 'TB' | 'TD' | 'BT' | 'RL' | 'LR', as written.
Direction :: string

Symbol_Kind :: enum u8 {
	Actor,
	Usecase,
	Boundary,
	Json,
	Edge,
}

SYMBOL_KIND_NAMES := [Symbol_Kind]string {
	.Actor    = "actor",
	.Usecase  = "usecase",
	.Boundary = "boundary",
	.Json     = "json",
	.Edge     = "edge",
}

// Start and end offsets in the source, end exclusive.
//
// The port's offsets are bytes; the model test turns them into the upstream's UTF-16 units.
Span :: [2]int

// An optional field the upstream leaves `undefined` is a `Maybe` with no value. The maps of
// the model share their values with the code that builds them, so the values are pointers.
Actor :: struct {
	id:         string,
	label:      string,
	label_type: Label_Type,
	type:       Actor_Type,
	icon:       Maybe(string),
	business:   bool,
	stereotype: Maybe(string),
	parent_id:  Maybe(string),
	classes:    [dynamic]string,
	styles:     [dynamic]string,
}

Use_Case :: struct {
	id:         string,
	label:      string,
	label_type: Label_Type,
	shape:      Use_Case_Shape,
	business:   bool,
	stereotype: Maybe(string),
	parent_id:  Maybe(string),
	classes:    [dynamic]string,
	styles:     [dynamic]string,
}

System_Boundary :: struct {
	id:         string,
	label:      string,
	label_type: Label_Type,
	type:       Boundary_Type,
	members:    [dynamic]string,
	classes:    [dynamic]string,
	styles:     [dynamic]string,
}

Arrow :: enum u8 {
	SOLID_ARROW,
	BACK_ARROW,
	LINE_SOLID,
	CIRCLE_ARROW,
	CROSS_ARROW,
	CIRCLE_ARROW_REVERSED,
	CROSS_ARROW_REVERSED,
}

Relationship :: struct {
	id:          string,
	explicit_id: bool,
	source:      string,
	target:      string,
	type:        Relationship_Type,
	arrow_type:  Arrow,
	label:       Maybe(string),
	label_type:  Maybe(Label_Type),
	minlen:      f64,
	classes:     [dynamic]string,
	styles:      [dynamic]string,
	animate:     bool,
	animation:   Maybe(Animation),
}

Usecase_Note :: struct {
	id:         string,
	target:     string,
	label:      string,
	label_type: Label_Type,
}

Usecase_Json_Node :: struct {
	id:             string,
	value:          ^shared.Yaml_Object,
	// The keys of each object in the order they were written, by JSON Pointer.
	property_order: ^shared.Ordered(string, [dynamic]string),
	classes:        [dynamic]string,
	styles:         [dynamic]string,
}

Class_Def :: struct {
	id:     string,
	styles: [dynamic]string,
}

Metadata_Occurrence :: struct {
	key:        string,
	span:       Span,
	key_span:   Span,
	value_span: Span,
}

Node_Occurrence :: struct {
	id:              string,
	span:            Span,
	id_span:         Span,
	label_span:      Maybe(Span),
	defines:         bool,
	stereotype_span: Maybe(Span),
	metadata:        Maybe([]Metadata_Occurrence),
	class_spans:     Maybe([]Span),
}

Edge_Occurrence :: struct {
	id:         string,
	span:       Span,
	label_span: Maybe(Span),
	id_span:    Maybe(Span),
	metadata:   Maybe([]Metadata_Occurrence),
}

Statement_Kind :: enum u8 {
	Node,
	Edge,
	Group,
	Note,
	Json,
	Metadata,
	Edge_Metadata,
	Class_Def,
	Class_Assign,
	Style,
	Direction,
	Acc_Title,
	Acc_Descr,
	Comment,
	Blank,
}

STATEMENT_KIND_NAMES := [Statement_Kind]string {
	.Node          = "node",
	.Edge          = "edge",
	.Group         = "group",
	.Note          = "note",
	.Json          = "json",
	.Metadata      = "metadata",
	.Edge_Metadata = "edgeMetadata",
	.Class_Def     = "classDef",
	.Class_Assign  = "classAssign",
	.Style         = "style",
	.Direction     = "direction",
	.Acc_Title     = "accTitle",
	.Acc_Descr     = "accDescr",
	.Comment       = "comment",
	.Blank         = "blank",
}

// One statement of the source with the positions of its parts, as in Mermaid's use case AST.
Graph_Statement :: struct {
	kind:        Statement_Kind,
	span:        Span,
	nodes:       Maybe([]Node_Occurrence),
	edges:       Maybe([]Edge_Occurrence),
	group:       Maybe(string),
	id_span:     Maybe(Span),
	title_span:  Maybe(Span),
	end_span:    Maybe(Span),
	ref:         Maybe(string),
	ref_span:    Maybe(Span),
	children:    Maybe([]^Graph_Statement),
	metadata:    Maybe([]Metadata_Occurrence),
	class_spans: Maybe([]Span),
}

Usecase_Model :: struct {
	actors:            ^shared.Ordered(string, ^Actor),
	use_cases:         ^shared.Ordered(string, ^Use_Case),
	system_boundaries: ^shared.Ordered(string, ^System_Boundary),
	relationships:     [dynamic]^Relationship,
	notes:             ^shared.Ordered(string, ^Usecase_Note),
	json_nodes:        ^shared.Ordered(string, ^Usecase_Json_Node),
	class_defs:        ^shared.Ordered(string, ^Class_Def),
	direction:         Direction,
	title:             Maybe(string),
	acc_title:         string,
	acc_descr:         string,
	// The accessible description as written, before the indentation of its lines is dropped.
	acc_description:   string,
	source:            string,
	header_span:       Span,
	statements:        []^Graph_Statement,
}

empty_model :: proc() -> ^Usecase_Model {
	m := new(Usecase_Model)
	m^ = {
		actors            = shared.ordered_make(string, ^Actor),
		use_cases         = shared.ordered_make(string, ^Use_Case),
		system_boundaries = shared.ordered_make(string, ^System_Boundary),
		relationships     = make([dynamic]^Relationship),
		notes             = shared.ordered_make(string, ^Usecase_Note),
		json_nodes        = shared.ordered_make(string, ^Usecase_Json_Node),
		class_defs        = shared.ordered_make(string, ^Class_Def),
		direction         = "LR",
		title             = nil,
		acc_title         = "",
		acc_descr         = "",
		acc_description   = "",
		source            = "",
		header_span       = {0, 0},
		statements        = {},
	}
	return m
}
