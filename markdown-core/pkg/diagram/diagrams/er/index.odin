// Port of src/diagrams/er/index.ts.
package diagram_er

import shared "../../shared"

ER :: shared.Diagram {
	type   = .Er,
	math   = true,
	parse  = er_parse,
	render = er_render,
}

@(private = "file")
er_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := er_db_make()
	if t, ok := title.?; ok && t != "" {
		db.title = t
	}
	parse_er(source, db) or_return
	return db, nil
}

// The model is the `Er_Db` that `er_parse` returned.
@(private = "file")
er_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_er((^Er_Db)(model), config, options)
}
