// The swimlane model test: the flowchart model that the port parses from a swimlane diagram,
// beside the upstream's (testdata/model.json of the swimlane diagram, which make_model.mjs
// writes). No upstream file.
package diagram

import "core:testing"
import flowchart "diagrams/flowchart"
import shared "shared"

@(private = "file")
SWIMLANE_MODEL_JSON :: #load("diagrams/swimlane/testdata/model.json", string)

// The flowchart model of the source (`dump_model` of model_test.odin), or the error.
@(private = "file")
dump :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^flowchart.Flow_Db)(parsed.model))
}

@(test)
swimlane_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, SWIMLANE_MODEL_JSON, dump)
}
