// Port of src/diagrams/treeview/index.ts.
package diagram_treeview

import shared "../../shared"

TREE_VIEW :: shared.Diagram {
	type   = .Tree_View,
	parse  = tree_view_parse,
	render = tree_view_render,
}

@(private = "file")
tree_view_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	ast := read_tree_view(source) or_return
	return build_tree_view(ast, title), nil
}

// The model is the `Tree_View_Model` that `tree_view_parse` returned.
@(private = "file")
tree_view_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_tree_view((^Tree_View_Model)(model), config, options)
}
