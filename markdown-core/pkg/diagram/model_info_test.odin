// The model of each input of diagrams/info/testdata/model.json, compared with the one the
// upstream parses, or the error: the title and the accessible title and description.
// diagrams/info/testdata/make_model.mjs writes the file, and says how to run it. No upstream
// file.
package diagram

import "core:strings"
import "core:testing"
import info "diagrams/info"
import shared "shared"

@(private = "file")
MODEL_JSON :: #load("diagrams/info/testdata/model.json", string)

// The generator's `dumpModel`.
@(private = "file")
dump_model :: proc(m: ^info.Info_Model) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", m.title, true)
	maybe_string(&b, "accTitle", m.acc_title)
	maybe_string(&b, "accDescr", m.acc_descr)
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

@(private = "file")
dump :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^info.Info_Model)(parsed.model))
}

@(test)
info_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, MODEL_JSON, dump)
}
