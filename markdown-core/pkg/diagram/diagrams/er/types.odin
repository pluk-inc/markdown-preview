// Port of src/diagrams/er/types.ts.
package diagram_er

// 'ZERO_OR_ONE' | 'ZERO_OR_MORE' | 'ONE_OR_MORE' | 'ONLY_ONE' | 'MD_PARENT'.
Cardinality :: string
// 'NON_IDENTIFYING' | 'IDENTIFYING'.
Identification :: string

Er_Attribute :: struct {
	type:    string,
	name:    string,
	keys:    []string,
	comment: string,
}

// What the parser hands over for one attribute; keys and comment are present only when written.
Parsed_Attribute :: struct {
	type:    string,
	name:    string,
	keys:    Maybe([]string),
	comment: Maybe(string),
}

Er_Entity :: struct {
	id:          string,
	label:       string,
	alias:       string,
	attributes:  [dynamic]Er_Attribute,
	css_classes: string,
	css_styles:  [dynamic]string,
}

// cardB sits at entityA's end of the line and cardA at entityB's, as in Mermaid.
Rel_Spec :: struct {
	card_a:   Cardinality,
	rel_type: Identification,
	card_b:   Cardinality,
}

// entityA and entityB hold an entity's id, or a subgraph's id when the name was a subgraph at the time.
Er_Relationship :: struct {
	entity_a: string,
	role_a:   string,
	entity_b: string,
	rel_spec: Rel_Spec,
}

Er_Class_Def :: struct {
	id:          string,
	styles:      [dynamic]string,
	text_styles: [dynamic]string,
}

// 'text' | 'string' | 'markdown'.
Label_Type :: string

Er_Subgraph :: struct {
	id:         string,
	nodes:      [dynamic]string,
	title:      string,
	classes:    [dynamic]string,
	css_styles: [dynamic]string,
	dir:        Maybe(string),
	label_type: Label_Type,
}

// `{ stmt: 'dir'; value: string }`.
Dir_Stmt :: struct {
	value: string,
}

Doc_Item :: union {
	string,
	Dir_Stmt,
}

// The upstream's `ErModel` is the interface of `ErDb`; the port has the one record, `Er_Db`.
