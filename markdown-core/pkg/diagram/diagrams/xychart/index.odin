// Port of src/diagrams/xychart/index.ts.
package diagram_xychart

import shared "../../shared"

XYCHART :: shared.Diagram {
	type    = .Xychart,
	section = "xyChart",
	parse   = xychart_parse,
	render  = xychart_render,
}

@(private = "file")
xychart_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := xy_chart_db_make()
	db.title = title
	parse_xy_chart(source, db) or_return
	return db, nil
}

// The model is the `Xy_Chart_Db` that `xychart_parse` returned.
@(private = "file")
xychart_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_xy_chart((^Xy_Chart_Db)(model), config, options)
}
