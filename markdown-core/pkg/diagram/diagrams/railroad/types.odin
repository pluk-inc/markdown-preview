// Port of src/diagrams/railroad/types.ts.
package diagram_railroad

// The upstream's `type` of a node.
Node_Type :: enum u8 {
	Terminal,
	Nonterminal,
	Special,
	Sequence,
	Choice,
	Optional,
	Repetition,
}

// A node uses the fields of its type: `value` (a terminal), `name` (a non-terminal), `text` (a
// special), `elements` (a sequence), `alternatives` (a choice), `element` (an optional or a
// repetition), and `min` and `max` (a repetition).
Railroad_Node :: struct {
	type:         Node_Type,
	value:        string,
	name:         string,
	text:         string,
	elements:     []^Railroad_Node,
	alternatives: []^Railroad_Node,
	element:      ^Railroad_Node,
	min:          f64,
	// max is Infinity when the count has no upper bound.
	max:          f64,
}

Railroad_Rule :: struct {
	name:       string,
	definition: ^Railroad_Node,
}

// Which of Mermaid's four grammars the text was written in.
Notation :: enum u8 {
	Railroad,
	Ebnf,
	Abnf,
	Peg,
}

NOTATION_NAMES := [Notation]string {
	.Railroad = "railroad",
	.Ebnf     = "ebnf",
	.Abnf     = "abnf",
	.Peg      = "peg",
}
