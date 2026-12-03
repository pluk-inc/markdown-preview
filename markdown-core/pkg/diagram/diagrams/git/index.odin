// Port of src/diagrams/git/index.ts.
package diagram_git

import shared "../../shared"

GIT_GRAPH :: shared.Diagram {
	type   = .Git_Graph,
	parse  = git_parse,
	render = git_render,
}

@(private = "file")
git_parse :: proc(
	source: string,
	config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	return build_git(parse_git(source) or_return, config, title)
}

// The model is the `Git_Model` that `git_parse` returned.
@(private = "file")
git_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_git((^Git_Model)(model), config, options)
}
