// The model of each input of diagrams/kanban/testdata/model.json, compared with the one the
// upstream parses, or the error: the title and the columns with their cards and metadata.
// diagrams/kanban/testdata/make_model.mjs writes the file. No upstream file.
package diagram

import "core:strings"
import "core:testing"
import kanban "diagrams/kanban"
import shared "shared"

@(private = "file")
KANBAN_MODEL_JSON :: #load("diagrams/kanban/testdata/model.json", string)

// The fields of a column or a card, as the generator's `NODE_FIELDS`.
@(private = "file")
kanban_fields :: proc(b: ^strings.Builder, n: ^kanban.Kanban_Node) {
	maybe_string(b, "id", n.id, true)
	value(b, "level", f64(n.level))
	maybe_string(b, "label", n.label)
	maybe_string(b, "icon", n.icon)
	maybe_string(b, "assigned", n.assigned)
	maybe_string(b, "ticket", n.ticket)
	maybe_string(b, "priority", n.priority)
	maybe_string(b, "cssClasses", n.css_classes)
}

// The `dumpModel` of the kanban generator.
@(private = "file")
dump_kanban_model :: proc(db: ^kanban.Kanban_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", db.title, true)
	key(&b, "sections")
	strings.write_byte(&b, '[')
	for s, i in db.sections {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		kanban_fields(&b, s)
		key(&b, "items")
		strings.write_byte(&b, '[')
		for n, k in s.items {
			if k > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_byte(&b, '{')
			kanban_fields(&b, n)
			strings.write_byte(&b, '}')
		}
		strings.write_byte(&b, ']')
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

@(private = "file")
dump_kanban :: proc(source: string, _config: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_kanban_model((^kanban.Kanban_Db)(parsed.model))
}

@(test)
kanban_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, KANBAN_MODEL_JSON, dump_kanban)
}
