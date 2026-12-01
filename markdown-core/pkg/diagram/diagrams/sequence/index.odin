// Port of src/diagrams/sequence/index.ts.
package diagram_sequence

import shared "../../shared"

SEQUENCE :: shared.Diagram {
	type   = .Sequence,
	math   = true,
	parse  = sequence_parse,
	render = sequence_render,
}

@(private = "file")
sequence_parse :: proc(
	source: string,
	config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	section, _ := shared.yaml_get(config, "sequence")
	seq, _ := shared.yaml_record(section)
	wrap_value, _ := shared.yaml_get(config, "wrap")
	seq_wrap_value, _ := shared.yaml_get(seq, "wrap")
	wrap: Maybe(bool)
	if w, ok := wrap_value.(bool); ok {
		wrap = w
	}
	seq_wrap, is_bool := seq_wrap_value.(bool)
	db := seq_db_make({wrap = wrap, sequence_wrap = is_bool && seq_wrap})
	if t, ok := title.?; ok && t != "" {
		set_diagram_title(db, t)
	}
	parse_sequence(source, db) or_return
	return db, nil
}

// The model is the `Seq_Db` that `sequence_parse` returned.
@(private = "file")
sequence_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_sequence((^Seq_Db)(model), config, options)
}
