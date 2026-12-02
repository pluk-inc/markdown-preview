// The model of each input of diagrams/mindmap/testdata/model.json, compared with the one the
// upstream parses, or the error: the title and the nodes, with their children, branches and
// decorations. diagrams/mindmap/testdata/make_model.mjs writes the file. No upstream file.
package diagram

import "core:strings"
import "core:testing"
import mindmap "diagrams/mindmap"
import shared "shared"

@(private = "file")
MINDMAP_MODEL_JSON :: #load("diagrams/mindmap/testdata/model.json", string)

// The `dumpModel` of the mindmap generator.
@(private = "file")
dump_mindmap_model :: proc(db: ^mindmap.Mindmap_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", db.title, true)
	key(&b, "nodes")
	strings.write_byte(&b, '[')
	for n, i in db.nodes {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		value(&b, "id", f64(n.id), true)
		maybe_string(&b, "nodeId", n.node_id)
		value(&b, "level", f64(n.level))
		maybe_string(&b, "descr", n.descr)
		value(&b, "type", f64(n.type))
		key(&b, "children")
		strings.write_byte(&b, '[')
		for c, k in n.children {
			if k > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_string(&b, shared.dump_value(f64(c.id)))
		}
		strings.write_byte(&b, ']')
		value(&b, "isRoot", n.is_root)
		section: Maybe(f64)
		if s, ok := n.section.?; ok {
			section = f64(s)
		}
		maybe_number(&b, "section", section)
		maybe_string(&b, "class", n.class)
		maybe_string(&b, "icon", n.icon)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

@(private = "file")
dump_mindmap :: proc(source: string, _config: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_mindmap_model((^mindmap.Mindmap_Db)(parsed.model))
}

@(test)
mindmap_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, MINDMAP_MODEL_JSON, dump_mindmap)
}
