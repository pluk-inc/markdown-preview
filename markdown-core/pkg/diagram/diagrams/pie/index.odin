// Port of src/diagrams/pie/index.ts.
package diagram_pie

import shared "../../shared"

PIE :: shared.Diagram {
	type   = .Pie,
	parse  = pie_parse,
	render = pie_render,
}

@(private = "file")
pie_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	ast := parse_pie(source) or_return
	return build_pie(ast, title) or_return, nil
}

// The model is the `Pie_Model` that `pie_parse` returned.
@(private = "file")
pie_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_pie((^Pie_Model)(model), config, options)
}
