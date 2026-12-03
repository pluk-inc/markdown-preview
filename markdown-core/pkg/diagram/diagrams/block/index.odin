// Port of src/diagrams/block/index.ts.
package diagram_block

import shared "../../shared"

BLOCK :: shared.Diagram {
	type   = .Block,
	math   = true,
	parse  = block_parse,
	render = block_render,
}

@(private = "file")
block_parse :: proc(
	source: string,
	_config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	db := block_db_make()
	db.title = title
	parse_block(source, db) or_return
	return db, nil
}

// The model is the `Block_Db` that `block_parse` returned.
@(private = "file")
block_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_block((^Block_Db)(model), config, options)
}
