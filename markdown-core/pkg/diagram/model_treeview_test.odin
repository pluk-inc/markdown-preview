// The model of each input of diagrams/treeview/testdata/model.json, compared with the one the
// upstream parses, or the error: the title, the accessible title and description, the count of
// nodes, and the tree. diagrams/treeview/testdata/make_model.mjs writes the file, and says how to
// run it. No upstream file.
package diagram

import "core:strings"
import "core:testing"
import treeview "diagrams/treeview"
import shared "shared"

@(private = "file")
MODEL_JSON :: #load("diagrams/treeview/testdata/model.json", string)

@(private = "file")
maybe_number :: proc(b: ^strings.Builder, name: string, v: int) {
	key(b, name)
	strings.write_string(b, shared.dump_value(f64(v)))
}

// The generator's `dumpNode`.
@(private = "file")
dump_node :: proc(b: ^strings.Builder, n: ^treeview.Tree_Node) {
	strings.write_byte(b, '{')
	key(b, "id", true)
	strings.write_string(b, shared.dump_value(f64(n.id)))
	maybe_number(b, "level", n.level)
	maybe_string(b, "name", n.name)
	maybe_string(b, "nodeType", n.node_type == .Directory ? "directory" : "file")
	maybe_string(b, "icon", n.icon)
	maybe_string(b, "cssClass", n.css_class)
	maybe_string(b, "description", n.description)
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
dump_model :: proc(m: ^treeview.Tree_View_Model) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", m.title, true)
	maybe_string(&b, "accTitle", m.acc_title)
	maybe_string(&b, "accDescr", m.acc_descr)
	maybe_number(&b, "count", m.count)
	key(&b, "root")
	dump_node(&b, m.root)
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

@(private = "file")
dump :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^treeview.Tree_View_Model)(parsed.model))
}

@(test)
treeview_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, MODEL_JSON, dump)
}
