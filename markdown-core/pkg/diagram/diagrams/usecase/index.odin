// Port of src/diagrams/usecase/index.ts.
package diagram_usecase

import shared "../../shared"

USECASE :: shared.Diagram {
	type   = .Usecase,
	math   = true,
	parse  = usecase_parse,
	render = usecase_render,
}

@(private = "file")
usecase_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	return parse_usecase(source, title)
}

// The model is the `Usecase_Model` that `usecase_parse` returned.
@(private = "file")
usecase_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_usecase((^Usecase_Model)(model), config, options)
}
