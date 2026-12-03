// Port of src/diagrams/radar/index.ts.
package diagram_radar

import shared "../../shared"

RADAR :: shared.Diagram {
	type   = .Radar,
	parse  = radar_parse,
	render = radar_render,
}

@(private = "file")
radar_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	ast := parse_radar(source) or_return
	return build_radar(ast, title) or_return, nil
}

// The model is the `Radar_Model` that `radar_parse` returned.
@(private = "file")
radar_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_radar((^Radar_Model)(model), config, options)
}
