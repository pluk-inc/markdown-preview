// The model of each input of diagrams/railroad/testdata/model.json, compared with the one the
// upstream parses, or the error: the notation, the titles and each rule with its tree of nodes.
// diagrams/railroad/testdata/make_model.mjs writes the file, and says how to run it. No
// upstream file.
package diagram

import "core:strings"
import "core:testing"
import railroad "diagrams/railroad"
import shared "shared"

@(private = "file")
RAILROAD_MODEL_JSON :: #load("diagrams/railroad/testdata/model.json", string)

@(private = "file")
NODE_TYPES := [railroad.Node_Type]string {
	.Terminal    = "terminal",
	.Nonterminal = "nonterminal",
	.Special     = "special",
	.Sequence    = "sequence",
	.Choice      = "choice",
	.Optional    = "optional",
	.Repetition  = "repetition",
}

// The generator's `node`.
@(private = "file")
dump_node :: proc(b: ^strings.Builder, n: ^railroad.Railroad_Node) {
	strings.write_byte(b, '{')
	maybe_string(b, "type", NODE_TYPES[n.type], true)
	list :: proc(b: ^strings.Builder, name: string, nodes: []^railroad.Railroad_Node) {
		key(b, name)
		strings.write_byte(b, '[')
		for kid, i in nodes {
			if i > 0 {
				strings.write_byte(b, ',')
			}
			dump_node(b, kid)
		}
		strings.write_byte(b, ']')
	}
	switch n.type {
	case .Terminal:
		maybe_string(b, "value", n.value)
	case .Nonterminal:
		maybe_string(b, "name", n.name)
	case .Special:
		maybe_string(b, "text", n.text)
	case .Sequence:
		list(b, "elements", n.elements)
	case .Choice:
		list(b, "alternatives", n.alternatives)
	case .Optional:
		key(b, "element")
		dump_node(b, n.element)
	case .Repetition:
		key(b, "element")
		dump_node(b, n.element)
		key(b, "min")
		strings.write_string(b, shared.dump_value(n.min))
		key(b, "max")
		strings.write_string(b, shared.dump_value(n.max))
	}
	strings.write_byte(b, '}')
}

// The generator's `dumpModel`.
@(private = "file")
dump_railroad_model :: proc(db: ^railroad.Railroad_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "notation", railroad.NOTATION_NAMES[db.notation], true)
	maybe_string(&b, "title", db.title)
	maybe_string(&b, "accTitle", db.acc_title)
	maybe_string(&b, "accDescr", db.acc_descr)
	key(&b, "rules")
	strings.write_byte(&b, '[')
	for rule, i in db.rules {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "name", rule.name, true)
		key(&b, "definition")
		dump_node(&b, rule.definition)
		key(&b, "current")
		current, _ := railroad.get_rule(db, rule.name)
		strings.write_string(&b, current.definition == rule.definition ? "true" : "false")
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "]}")
	return strings.to_string(b)
}

// The model of a railroad diagram, or the error, as its generator's `dump` writes it.
@(private = "file")
dump_railroad :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_railroad_model((^railroad.Railroad_Db)(parsed.model))
}

@(test)
railroad_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, RAILROAD_MODEL_JSON, dump_railroad)
}
