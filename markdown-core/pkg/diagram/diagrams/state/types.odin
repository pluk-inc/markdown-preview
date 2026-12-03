// Port of src/diagrams/state/types.ts.
package diagram_state

// An optional field the upstream leaves `undefined` is a `Maybe` with no value, or a nil
// pointer. A statement is shared by the documents and the steps that change it (`translate`
// gives each `[*]` its id), so it is a pointer.

State_Note :: struct {
	position: Maybe(string),
	text:     string,
}

// `string | string[]`: nil is `undefined`.
Description :: union {
	string,
	[]string,
}

State_Stmt :: struct {
	id:           string,
	type:         Maybe(string),
	description:  Description,
	descriptions: ^[dynamic]string,
	doc:          ^[dynamic]Stmt,
	note:         ^State_Note,
	start:        Maybe(bool),
	classes:      ^[dynamic]string,
	styles:       ^[dynamic]string,
	text_styles:  ^[dynamic]string,
}

Relation_Stmt :: struct {
	state1:      ^State_Stmt,
	state2:      ^State_Stmt,
	description: Maybe(string),
}

Class_Def_Stmt :: struct {
	id:      string,
	classes: string,
}

Style_Stmt :: struct {
	id:          string,
	style_class: string,
}

Apply_Class_Stmt :: struct {
	id:          string,
	style_class: string,
}

Direction_Stmt :: struct {
	value: string,
}

// The upstream's `id` is `StateStmt | string`; its parser only makes the statement.
Click_Stmt :: struct {
	id:      ^State_Stmt,
	url:     string,
	tooltip: string,
}

// Mermaid's grammar also leaves the text of statements that have no effect in a document
// (`hide empty description`, `scale`, a bare `state name`, a floating note); those are the strings.
Stmt :: union {
	string,
	^State_Stmt,
	^Relation_Stmt,
	^Class_Def_Stmt,
	^Style_Stmt,
	^Apply_Class_Stmt,
	^Direction_Stmt,
	^Click_Stmt,
}

State_Relation :: struct {
	id1:            string,
	id2:            string,
	relation_title: Maybe(string),
}

State_Class_Def :: struct {
	id:          string,
	styles:      [dynamic]string,
	text_styles: [dynamic]string,
}

State_Link :: struct {
	url:     string,
	tooltip: string,
}

// The upstream's `StateModel` is the interface that `State_Db` implements: the port has the
// record only.
