// Port of src/diagrams/railroad/index.ts.
package diagram_railroad

import shared "../../shared"

RAILROAD :: shared.Diagram {
	type   = .Railroad,
	parse  = railroad_parse,
	render = railroad_render,
}

@(private = "file")
railroad_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	return parse_railroad(source, title)
}

// The model is the `Railroad_Db` that `railroad_parse` returned.
@(private = "file")
railroad_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_railroad((^Railroad_Db)(model), config, options)
}
