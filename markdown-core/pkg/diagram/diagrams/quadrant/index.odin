// Port of src/diagrams/quadrant/index.ts.
package diagram_quadrant

import shared "../../shared"

QUADRANT_CHART :: shared.Diagram {
	type   = .Quadrant_Chart,
	parse  = quadrant_parse,
	render = quadrant_render,
}

@(private = "file")
quadrant_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := quadrant_db_make()
	db.title = title
	parse_quadrant(source, db) or_return
	return db, nil
}

// The model is the `Quadrant_Db` that `quadrant_parse` returned.
@(private = "file")
quadrant_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_quadrant((^Quadrant_Db)(model), config, options)
}
