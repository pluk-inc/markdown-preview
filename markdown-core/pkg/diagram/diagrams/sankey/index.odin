// Port of src/diagrams/sankey/index.ts.
package diagram_sankey

import shared "../../shared"

SANKEY :: shared.Diagram {
	type   = .Sankey,
	parse  = sankey_parse,
	render = sankey_render,
}

@(private = "file")
sankey_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := new(Sankey_Db)
	if t, ok := title.?; ok && t != "" {
		db.title = t
	}
	parse_sankey(prepare_text_for_parsing(source), db, source) or_return
	return db, nil
}

// The model is the `Sankey_Db` that `sankey_parse` returned.
@(private = "file")
sankey_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_sankey((^Sankey_Db)(model), config, options)
}
