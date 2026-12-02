// Port of src/diagrams/flowchart/index.ts.
package diagram_flowchart

import shared "../../shared"

FLOWCHART :: shared.Diagram {
	type   = .Flowchart,
	math   = true,
	parse  = flowchart_parse,
	render = flowchart_render,
}

@(private = "file")
flowchart_parse :: proc(
	source: string,
	config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	section, _ := shared.yaml_get(config, "flowchart")
	flow, _ := shared.yaml_record(section)
	inherit, _ := shared.yaml_get(flow, "inheritDir")
	inherit_dir, is_bool := inherit.(bool)
	db := flow_db_make({inherit_dir = is_bool && inherit_dir, max_edges = limits.max_edges})
	if t, ok := title.?; ok && t != "" {
		db.title = t
	}
	parse_flowchart(source, db) or_return
	return db, nil
}

// The model is the `Flow_Db` that `flowchart_parse` returned.
@(private = "file")
flowchart_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_flowchart((^Flow_Db)(model), config, options)
}
