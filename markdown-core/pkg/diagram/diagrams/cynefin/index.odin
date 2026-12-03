// Port of src/diagrams/cynefin/index.ts.
package diagram_cynefin

import shared "../../shared"

CYNEFIN :: shared.Diagram {
	type   = .Cynefin,
	parse  = cynefin_parse,
	render = cynefin_render,
}

@(private = "file")
cynefin_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	ast := parse_cynefin(source) or_return
	return build_cynefin(ast, title), nil
}

// The model is the `Cynefin_Model` that `cynefin_parse` returned.
@(private = "file")
cynefin_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_cynefin((^Cynefin_Model)(model), config, options), nil
}
