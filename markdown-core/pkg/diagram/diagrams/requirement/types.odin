// Port of src/diagrams/requirement/types.ts.
package diagram_requirement

// A requirement and an element are shared by the map and the graph, so they are pointers.
Requirement :: struct {
	name:           string,
	type:           string,
	requirement_id: string,
	text:           string,
	risk:           string,
	verify_method:  string,
	css_styles:     [dynamic]string,
	classes:        [dynamic]string,
}

Requirement_Element :: struct {
	name:       string,
	type:       string,
	doc_ref:    string,
	css_styles: [dynamic]string,
	classes:    [dynamic]string,
}

Relation :: struct {
	type: string,
	src:  string,
	dst:  string,
}

Requirement_Class :: struct {
	id:          string,
	styles:      [dynamic]string,
	text_styles: [dynamic]string,
}

// The `Map`s keep their keys in the order they were added, in `*_keys`.
Requirement_Model :: struct {
	direction:        string,
	requirements:     map[string]^Requirement,
	requirement_keys: [dynamic]string,
	elements:         map[string]^Requirement_Element,
	element_keys:     [dynamic]string,
	relations:        [dynamic]Relation,
	classes:          map[string]^Requirement_Class,
	class_keys:       [dynamic]string,
	title:            Maybe(string),
	acc_title:        Maybe(string),
	acc_descr:        Maybe(string),
}
