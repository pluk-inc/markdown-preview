// The model of each input of diagrams/sankey/testdata/model.json, compared with the one the
// upstream parses, or the error: the nodes and the links. diagrams/sankey/testdata/make_model.mjs
// writes the file, and says how to run it. No upstream file.
package diagram

import "core:strings"
import "core:testing"
import sankey "diagrams/sankey"
import shared "shared"

@(private = "file")
SANKEY_MODEL_JSON :: #load("diagrams/sankey/testdata/model.json", string)

// The `dumpModel` of the generator.
@(private = "file")
dump_model :: proc(db: ^sankey.Sankey_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", db.title, true)
	maybe_string(&b, "accTitle", db.acc_title)
	maybe_string(&b, "accDescr", db.acc_descr)
	key(&b, "nodes")
	strings.write_byte(&b, '[')
	for n, i in db.nodes {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", n.id, true)
		number(&b, "index", f64(n.index))
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "links")
	strings.write_byte(&b, '[')
	for l, i in db.links {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		number(&b, "source", f64(l.source.index), true)
		number(&b, "target", f64(l.target.index))
		number(&b, "value", l.value)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a sankey diagram, or the error, as the generator's `dump` writes it.
@(private = "file")
dump :: proc(source: string, _: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^sankey.Sankey_Db)(parsed.model))
}

@(test)
sankey_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, SANKEY_MODEL_JSON, dump)
}
