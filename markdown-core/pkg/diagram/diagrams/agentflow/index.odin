// Port of src/diagrams/agentflow/index.ts.
package diagram_agentflow

import shared "../../shared"

AGENTFLOW :: shared.Diagram {
	type          = .Agentflow,
	keep_comments = true,
	parse         = agentflow_parse,
	render        = agentflow_render,
}

@(private = "file")
agentflow_parse :: proc(
	source: string,
	config: shared.Config,
	title: Maybe(string),
	line_offset: int,
	limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	// Mermaid reads this setting from the flowchart section for agentflow too.
	section, _ := shared.yaml_get(config, "flowchart")
	flow, _ := shared.yaml_record(section)
	inherit, _ := shared.yaml_get(flow, "inheritDir")
	inherit_dir, is_bool := inherit.(bool)
	direction_value, _ := shared.yaml_get(config, "direction")
	direction: Maybe(string)
	if d, ok := direction_value.(string); ok {
		direction = d
	}
	db := agentflow_db_make(
		{
			inherit_dir = is_bool && inherit_dir,
			direction = direction,
			line_offset = line_offset,
			source = source,
			max_edges = limits.max_edges,
		},
	)
	if t, ok := title.?; ok && t != "" {
		db.title = t
	}
	parse_agentflow(source, db) or_return
	agent_graph(db, config)
	return db, nil
}

// The model is the `Agentflow_Db` that `agentflow_parse` returned.
@(private = "file")
agentflow_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_agentflow((^Agentflow_Db)(model), config, options)
}
