// Port of src/diagrams/venn/index.ts.
package diagram_venn

import shared "../../shared"

VENN :: shared.Diagram {
	type   = .Venn,
	parse  = venn_parse,
	render = venn_render,
}

@(private = "file")
venn_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := new(Venn_Db)
	db.known = make(map[string]bool)
	if t, ok := title.?; ok && t != "" {
		db.title = t
	}
	parse_venn(source, db) or_return
	return db, nil
}

// The model is the `Venn_Db` that `venn_parse` returned.
@(private = "file")
venn_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_venn((^Venn_Db)(model), config, options)
}
