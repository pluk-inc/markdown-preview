// The model of each input of diagrams/journey/testdata/model.json, compared with the one the
// upstream parses, or the error: the title, the accessibility values, the sections and the
// tasks. diagrams/journey/testdata/make_model.mjs writes the file, and says how to run it. No
// upstream file.
package diagram

import "core:strings"
import "core:testing"
import journey "diagrams/journey"
import shared "shared"

@(private = "file")
JOURNEY_MODEL_JSON :: #load("diagrams/journey/testdata/model.json", string)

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
dump_model :: proc(model: ^journey.Journey_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", model.title, true)
	maybe_string(&b, "accTitle", model.acc_title)
	maybe_string(&b, "accDescr", model.acc_descr)
	key(&b, "sections")
	strings_list(&b, model.sections[:])
	key(&b, "tasks")
	strings.write_byte(&b, '[')
	for t, i in model.tasks {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "task", t.task, true)
		value(&b, "score", t.score)
		key(&b, "people")
		strings_list(&b, t.people)
		maybe_string(&b, "section", t.section)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a journey diagram, or the error, as the generator's `dump` writes it.
@(private = "file")
dump :: proc(source: string, _: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^journey.Journey_Db)(parsed.model))
}

@(test)
journey_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, JOURNEY_MODEL_JSON, dump)
}
