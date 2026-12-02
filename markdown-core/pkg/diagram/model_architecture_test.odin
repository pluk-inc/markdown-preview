// The model of each input of diagrams/architecture/testdata/model.json, compared with the one the
// upstream parses, or the error: the nodes, groups, edges and alignments.
// diagrams/architecture/testdata/make_model.mjs writes the file, and says how to run it. No
// upstream file.
package diagram

import "core:strings"
import "core:testing"
import architecture "diagrams/architecture"
import shared "shared"

@(private = "file")
ARCHITECTURE_MODEL_JSON :: #load("diagrams/architecture/testdata/model.json", string)

// The `dumpModel` of the architecture generator.
@(private = "file")
dump_architecture_model :: proc(db: ^architecture.Architecture_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", db.title, true)
	maybe_string(&b, "accTitle", db.acc_title)
	maybe_string(&b, "accDescr", db.acc_descr)
	key(&b, "nodes")
	strings.write_byte(&b, '[')
	for n, i in db.node_list {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "key", n.id, true)
		maybe_string(&b, "id", n.id)
		maybe_string(&b, "type", n.junction ? "junction" : "service")
		maybe_string(&b, "icon", n.icon)
		maybe_string(&b, "iconText", n.icon_text)
		maybe_string(&b, "title", n.title)
		maybe_string(&b, "in", n.in_)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "groups")
	strings.write_byte(&b, '[')
	for g, i in db.group_list {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "key", g.id, true)
		maybe_string(&b, "id", g.id)
		maybe_string(&b, "icon", g.icon)
		maybe_string(&b, "title", g.title)
		maybe_string(&b, "in", g.in_)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "edges")
	strings.write_byte(&b, '[')
	for e, i in db.edges {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "lhsId", e.lhs_id, true)
		maybe_string(&b, "lhsDir", architecture.SIDE_NAMES[e.lhs_dir])
		maybe_bool(&b, "lhsInto", e.lhs_into)
		maybe_bool(&b, "lhsGroup", e.lhs_group)
		maybe_string(&b, "rhsId", e.rhs_id)
		maybe_string(&b, "rhsDir", architecture.SIDE_NAMES[e.rhs_dir])
		maybe_bool(&b, "rhsInto", e.rhs_into)
		maybe_bool(&b, "rhsGroup", e.rhs_group)
		maybe_string(&b, "title", e.title)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "layoutHints")
	strings.write_byte(&b, '[')
	for h, i in db.layout_hints {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "direction", h.direction, true)
		strings_field(&b, "members", h.members)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of an architecture diagram, or the error, as its generator's `dump` writes it.
@(private = "file")
dump_architecture :: proc(source: string, _config: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_architecture_model((^architecture.Architecture_Db)(parsed.model))
}

@(test)
architecture_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, ARCHITECTURE_MODEL_JSON, dump_architecture)
}
