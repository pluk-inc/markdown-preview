// Port of src/diagrams/kanban/index.ts.
package diagram_kanban

import shared "../../shared"

KANBAN :: shared.Diagram {
	type   = .Kanban,
	math   = true,
	parse  = kanban_parse,
	render = kanban_render,
}

@(private = "file")
kanban_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := new(Kanban_Db)
	db.title = title
	parse_kanban(source, kanban_outline_db(db)) or_return
	return db, nil
}

// The model is the `Kanban_Db` that `kanban_parse` returned.
@(private = "file")
kanban_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_kanban((^Kanban_Db)(model), config, options), nil
}
