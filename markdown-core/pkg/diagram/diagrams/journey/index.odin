// Port of src/diagrams/journey/index.ts.
package diagram_journey

import shared "../../shared"

JOURNEY :: shared.Diagram {
	type   = .Journey,
	parse  = journey_parse,
	render = journey_render,
}

@(private = "file")
journey_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := new(Journey_Db)
	db.title = title
	parse_journey(source, db) or_return
	return db, nil
}

// The model is the `Journey_Db` that `journey_parse` returned.
@(private = "file")
journey_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_journey((^Journey_Db)(model), config, options)
}
