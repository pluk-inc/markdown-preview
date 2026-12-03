// Port of src/diagrams/timeline/index.ts.
package diagram_timeline

import shared "../../shared"

TIMELINE :: shared.Diagram {
	type   = .Timeline,
	parse  = timeline_parse,
	render = timeline_render,
}

@(private = "file")
timeline_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := timeline_db_make()
	db.title = title
	parse_timeline(source, db) or_return
	return db, nil
}

// The model is the `Timeline_Db` that `timeline_parse` returned.
@(private = "file")
timeline_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_timeline((^Timeline_Db)(model), config, options)
}
