// The model of each input of diagrams/timeline/testdata/model.json, compared with the one the
// upstream parses, or the error: the title, the accessibility values, the direction, the
// sections and the periods. diagrams/timeline/testdata/make_model.mjs writes the file, and says
// how to run it. No upstream file.
package diagram

import "core:strings"
import "core:testing"
import timeline "diagrams/timeline"
import shared "shared"

@(private = "file")
TIMELINE_MODEL_JSON :: #load("diagrams/timeline/testdata/model.json", string)

@(private = "file")
strings_list :: proc(b: ^strings.Builder, list: []string) {
	strings.write_byte(b, '[')
	for item, i in list {
		if i > 0 {
			strings.write_byte(b, ',')
		}
		strings.write_string(b, shared.json_quote(item))
	}
	strings.write_byte(b, ']')
}

// The `dumpModel` of the generator.
@(private = "file")
dump_model :: proc(model: ^timeline.Timeline_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", model.title, true)
	maybe_string(&b, "accTitle", model.acc_title)
	maybe_string(&b, "accDescr", model.acc_descr)
	maybe_string(&b, "direction", model.direction)
	key(&b, "sections")
	strings_list(&b, model.sections[:])
	key(&b, "periods")
	strings.write_byte(&b, '[')
	for p, i in model.periods {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "text", p.text, true)
		key(&b, "events")
		strings_list(&b, p.events[:])
		maybe_string(&b, "section", p.section)
		value(&b, "sectionIndex", f64(p.section_index))
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a timeline diagram, or the error, as the generator's `dump` writes it.
@(private = "file")
dump :: proc(source: string, _: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^timeline.Timeline_Db)(parsed.model))
}

@(test)
timeline_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, TIMELINE_MODEL_JSON, dump)
}
