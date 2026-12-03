// The model of each input of diagrams/pie/testdata/model.json, compared with the one the
// upstream parses, or the error: the title, the accessibility values, `showData` and the
// sections. diagrams/pie/testdata/make_model.mjs writes the file, and says how to run it. No
// upstream file.
package diagram

import "core:strings"
import "core:testing"
import pie "diagrams/pie"
import shared "shared"

@(private = "file")
PIE_MODEL_JSON :: #load("diagrams/pie/testdata/model.json", string)

// The `dumpModel` of the generator.
@(private = "file")
dump_model :: proc(model: ^pie.Pie_Model) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", model.title, true)
	maybe_string(&b, "accTitle", model.acc_title)
	maybe_string(&b, "accDescr", model.acc_descr)
	value(&b, "showData", model.show_data)
	key(&b, "sections")
	strings.write_byte(&b, '[')
	for label, i in model.labels {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '[')
		strings.write_string(&b, shared.json_quote(label))
		strings.write_byte(&b, ',')
		strings.write_string(&b, shared.dump_value(model.sections[label]))
		strings.write_byte(&b, ']')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a pie chart, or the error, as the generator's `dump` writes it.
@(private = "file")
dump :: proc(source: string, _: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^pie.Pie_Model)(parsed.model))
}

@(test)
pie_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, PIE_MODEL_JSON, dump)
}
