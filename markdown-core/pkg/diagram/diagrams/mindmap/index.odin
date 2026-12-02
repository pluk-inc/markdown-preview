// Port of src/diagrams/mindmap/index.ts.
package diagram_mindmap

import shared "../../shared"

MINDMAP :: shared.Diagram {
	type   = .Mindmap,
	math   = true,
	parse  = mindmap_parse,
	render = mindmap_render,
}

@(private = "file")
mindmap_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := new(Mindmap_Db)
	db.title = title
	parse_mindmap(source, mindmap_outline_db(db)) or_return
	return db, nil
}

// The model is the `Mindmap_Db` that `mindmap_parse` returned.
@(private = "file")
mindmap_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_mindmap((^Mindmap_Db)(model), config, options), nil
}
