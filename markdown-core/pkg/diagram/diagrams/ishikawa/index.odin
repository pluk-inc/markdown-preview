// Port of src/diagrams/ishikawa/index.ts.
package diagram_ishikawa

import shared "../../shared"

ISHIKAWA :: shared.Diagram {
	type   = .Ishikawa,
	parse  = ishikawa_parse,
	render = ishikawa_render,
}

@(private = "file")
ishikawa_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := new(Ishikawa_Db)
	db.title = title
	parse_ishikawa(source, db) or_return
	return db, nil
}

// The model is the `Ishikawa_Db` that `ishikawa_parse` returned.
@(private = "file")
ishikawa_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_ishikawa((^Ishikawa_Db)(model), config, options)
}
