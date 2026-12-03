// Port of src/diagrams/c4/index.ts.
package diagram_c4

import shared "../../shared"

C4 :: shared.Diagram {
	type   = .C4,
	parse  = c4_parse,
	render = c4_render,
}

@(private = "file")
c4_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := c4_db_make()
	if t, ok := title.?; ok && t != "" {
		db.title = t
	}
	parse_c4(source, db) or_return
	return db, nil
}

// The model is the `C4_Db` that `c4_parse` returned.
@(private = "file")
c4_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_c4((^C4_Db)(model), config, options)
}
