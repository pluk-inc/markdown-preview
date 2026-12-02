// Port of src/diagrams/treemap/index.ts.
package diagram_treemap

import shared "../../shared"

TREEMAP :: shared.Diagram {
	type   = .Treemap,
	parse  = treemap_parse,
	render = treemap_render,
}

@(private = "file")
treemap_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	ast := parse_treemap(source) or_return
	return build_treemap(ast, title), nil
}

// The model is the `Treemap_Model` that `treemap_parse` returned.
@(private = "file")
treemap_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_treemap((^Treemap_Model)(model), config, options)
}
