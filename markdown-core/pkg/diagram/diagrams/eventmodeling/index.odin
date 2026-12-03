// Port of src/diagrams/eventmodeling/index.ts.
package diagram_eventmodeling

import shared "../../shared"

EVENTMODELING :: shared.Diagram {
	type          = .Eventmodeling,
	keep_comments = true,
	parse         = eventmodeling_parse,
	render        = eventmodeling_render,
}

@(private = "file")
eventmodeling_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	ast := parse_event_model(source) or_return
	return build_event_model(ast, title)
}

// The model is the `Event_Modeling_Model` that `eventmodeling_parse` returned.
@(private = "file")
eventmodeling_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_event_model((^Event_Modeling_Model)(model), config, options)
}
