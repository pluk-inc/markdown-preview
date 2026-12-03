// Port of src/diagrams/state/index.ts.
package diagram_state

import shared "../../shared"

STATE :: shared.Diagram {
	type   = .State,
	math   = true,
	parse  = state_parse,
	render = state_render,
}

@(private = "file")
state_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := state_db_make()
	if t, ok := title.?; ok && t != "" {
		db.title = t
	}
	parse_state(source, db) or_return
	return db, nil
}

// The model is the `State_Db` that `state_parse` returned.
@(private = "file")
state_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_state((^State_Db)(model), config, options)
}
