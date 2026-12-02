// Port of src/diagrams/info/index.ts.
package diagram_info

import shared "../../shared"

INFO :: shared.Diagram {
	type   = .Info,
	parse  = info_parse,
	render = info_render,
}

@(private = "file")
info_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	ast := parse_info(source) or_return
	return build_info(ast, title), nil
}

// The model is the `Info_Model` that `info_parse` returned.
@(private = "file")
info_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_info((^Info_Model)(model), config, options), nil
}
