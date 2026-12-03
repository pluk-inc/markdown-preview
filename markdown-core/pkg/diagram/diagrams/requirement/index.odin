// Port of src/diagrams/requirement/index.ts.
package diagram_requirement

import shared "../../shared"

REQUIREMENT :: shared.Diagram {
	type   = .Requirement,
	math   = true,
	parse  = requirement_parse,
	render = requirement_render,
}

@(private = "file")
requirement_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := requirement_db_make()
	if t, ok := title.?; ok && t != "" {
		db.title = t
	}
	parse_requirement(source, db) or_return
	return db, nil
}

// The model is the `Requirement_Db` that `requirement_parse` returned.
@(private = "file")
requirement_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_requirement(&(^Requirement_Db)(model).model, config, options)
}
