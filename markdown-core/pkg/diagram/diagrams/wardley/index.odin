// Port of src/diagrams/wardley/index.ts.
package diagram_wardley

import shared "../../shared"

WARDLEY :: shared.Diagram {
	type    = .Wardley,
	section = "wardley-beta",
	parse   = wardley_parse,
	render  = wardley_render,
}

@(private = "file")
wardley_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	ast := parse_wardley(source) or_return
	return build_wardley(ast, title)
}

// The model is the `Wardley_Model` that `wardley_parse` returned.
@(private = "file")
wardley_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_wardley((^Wardley_Model)(model), config, options)
}
