// Port of src/diagrams/class/index.ts.
package diagram_class

import shared "../../shared"

CLASS :: shared.Diagram {
	type   = .Class,
	math   = true,
	parse  = class_parse,
	render = class_render,
}

@(private = "file")
class_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := class_db_make()
	if t, ok := title.?; ok && t != "" {
		db.title = t
	}
	parse_class_diagram(source, db) or_return
	return db, nil
}

// The model is the `Class_Db` that `class_parse` returned.
@(private = "file")
class_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_class((^Class_Db)(model), config, options)
}
