// The model of each input of diagrams/treemap/testdata/model.json, compared with the one
// the upstream parses, or the error: the title, the tree of nodes with their values and classes,
// and the class definitions. diagrams/treemap/testdata/make_model.mjs writes the file, and says
// how to run it.
// No upstream file.
package diagram

import "core:strings"
import "core:testing"
import treemap "diagrams/treemap"
import shared "shared"

@(private = "file")
MODEL_JSON :: #load("diagrams/treemap/testdata/model.json", string)

@(private = "file")
string_list :: proc(b: ^strings.Builder, list: []string) {
	strings.write_byte(b, '[')
	for s, i in list {
		if i > 0 {
			strings.write_byte(b, ',')
		}
		strings.write_string(b, shared.json_quote(s))
	}
	strings.write_byte(b, ']')
}

// The `dumpModel` of the generator.
@(private = "file")
dump_node :: proc(b: ^strings.Builder, n: ^treemap.Treemap_Node) {
	strings.write_byte(b, '{')
	maybe_string(b, "name", n.name, true)
	key(b, "children")
	if !n.section {
		strings.write_string(b, "undefined")
	} else {
		strings.write_byte(b, '[')
		for child, i in n.children {
			if i > 0 {
				strings.write_byte(b, ',')
			}
			dump_node(b, child)
		}
		strings.write_byte(b, ']')
	}
	key(b, "value")
	if v, ok := n.value.?; ok {
		strings.write_string(b, shared.dump_value(v))
	} else {
		strings.write_string(b, "undefined")
	}
	maybe_string(b, "classSelector", n.class_selector)
	key(b, "cssCompiledStyles")
	if n.css_compiled_styles == nil {
		strings.write_string(b, "undefined")
	} else {
		string_list(b, n.css_compiled_styles)
	}
	strings.write_byte(b, '}')
}

@(private = "file")
dump_model :: proc(m: ^treemap.Treemap_Model) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", m.title, true)
	maybe_string(&b, "accTitle", m.acc_title)
	maybe_string(&b, "accDescr", m.acc_descr)
	key(&b, "roots")
	strings.write_byte(&b, '[')
	for root, i in m.roots {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		dump_node(&b, root)
	}
	strings.write_byte(&b, ']')
	// A `Map` as a list of its entries, in order.
	key(&b, "classes")
	strings.write_byte(&b, '[')
	for name, i in m.class_names {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '[')
		strings.write_string(&b, shared.json_quote(name))
		strings.write_byte(&b, ',')
		string_list(&b, m.classes[name][:])
		strings.write_byte(&b, ']')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a treemap, or the error, as the generator's `dump` writes it.
@(private = "file")
dump :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^treemap.Treemap_Model)(parsed.model))
}

@(test)
treemap_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, MODEL_JSON, dump)
}
