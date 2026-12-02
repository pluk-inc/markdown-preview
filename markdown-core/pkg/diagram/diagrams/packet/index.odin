// Port of src/diagrams/packet/index.ts.
package diagram_packet

import shared "../../shared"

PACKET :: shared.Diagram {
	type   = .Packet,
	parse  = packet_parse,
	render = packet_render,
}

@(private = "file")
packet_parse :: proc(
	source: string,
	config: shared.Config,
	title: Maybe(string),
	_line_offset: int,
	_limits: shared.Parse_Limits,
) -> (
	model: rawptr,
	err: ^shared.Error,
) {
	ast := parse_packet(source) or_return
	return build_packet(ast, config, title) or_return, nil
}

// The model is the `Packet_Model` that `packet_parse` returned.
@(private = "file")
packet_render :: proc(model: rawptr, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	return render_packet((^Packet_Model)(model), config, options)
}
