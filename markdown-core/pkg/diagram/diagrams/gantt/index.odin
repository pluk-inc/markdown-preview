// Port of src/diagrams/gantt/index.ts.
package diagram_gantt

import shared "../../shared"

GANTT :: shared.Diagram {
	type   = .Gantt,
	parse  = gantt_parse,
	render = gantt_render,
}

@(private = "file")
gantt_parse :: proc(
	source: string,
	config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := gantt_db_make()
	if t, ok := title.?; ok && t != "" {
		db.title = t
	}
	section, _ := shared.yaml_get(config, "gantt")
	if gantt, ok := shared.yaml_record(section); ok {
		if mode, is_string := shared.yaml_get(gantt, "displayMode"); is_string {
			if m, is_mode := mode.(string); is_mode {
				db.display_mode = m
			}
		}
	}
	parse_gantt(source, db) or_return
	return db, nil
}

// The model is the `Gantt_Db` that `gantt_parse` returned.
@(private = "file")
gantt_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_gantt((^Gantt_Db)(model), config, options)
}
