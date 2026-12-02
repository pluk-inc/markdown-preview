// Port of src/diagrams/architecture/index.ts.
package diagram_architecture

import shared "../../shared"

ARCHITECTURE :: shared.Diagram {
	type   = .Architecture,
	parse  = architecture_parse,
	render = architecture_render,
}

@(private = "file")
architecture_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := architecture_db_make()
	if t, ok := title.?; ok && t != "" {
		db.title = t
	}
	populate(parse_architecture(source) or_return, db) or_return
	return db, nil
}

// The model is the `Architecture_Db` that `architecture_parse` returned.
@(private = "file")
architecture_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_architecture((^Architecture_Db)(model), config, options)
}
