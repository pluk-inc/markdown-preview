// The model of each input of diagrams/ishikawa/testdata/model.json, compared with the one the
// upstream parses, or the error: the title and the tree of causes.
// diagrams/ishikawa/testdata/make_model.mjs writes the file, and says how to run it. No upstream
// file.
package diagram

import "core:strings"
import "core:testing"
import ishikawa "diagrams/ishikawa"
import shared "shared"

@(private = "file")
MODEL_JSON :: #load("diagrams/ishikawa/testdata/model.json", string)

// The generator's `dumpNode`.
@(private = "file")
dump_node :: proc(b: ^strings.Builder, n: ^ishikawa.Ishikawa_Node) {
	strings.write_byte(b, '{')
	maybe_string(b, "text", n.text, true)
	key(b, "children")
	strings.write_byte(b, '[')
	for child, i in n.children {
		if i > 0 {
			strings.write_byte(b, ',')
		}
		dump_node(b, child)
	}
	strings.write_string(b, "]}")
}

// The generator's `dumpModel`.
@(private = "file")
dump_model :: proc(m: ^ishikawa.Ishikawa_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", m.title, true)
	key(&b, "root")
	if m.root == nil {
		strings.write_string(&b, "undefined")
	} else {
		dump_node(&b, m.root)
	}
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

@(private = "file")
dump :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^ishikawa.Ishikawa_Db)(parsed.model))
}

@(test)
ishikawa_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, MODEL_JSON, dump)
}
