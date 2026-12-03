// The model of each input of diagrams/packet/testdata/model.json, compared with the one the
// upstream parses, or the error: the title, the accessibility lines, the bits of a row and the
// fields of each row. diagrams/packet/testdata/make_model.mjs writes the file, and says how to
// run it. No upstream file.
package diagram

import "core:strings"
import "core:testing"
import packet "diagrams/packet"
import shared "shared"

@(private = "file")
PACKET_MODEL_JSON :: #load("diagrams/packet/testdata/model.json", string)

// The `dumpModel` of the packet generator. An empty `accTitle` or `accDescr` is undefined.
@(private = "file")
dump_packet_model :: proc(model: ^packet.Packet_Model) -> string {
	optional :: proc(s: string) -> Maybe(string) {
		return s == "" ? nil : s
	}
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", model.title, true)
	maybe_string(&b, "accTitle", optional(model.acc_title))
	maybe_string(&b, "accDescr", optional(model.acc_descr))
	key(&b, "bitsPerRow")
	strings.write_string(&b, shared.dump_value(model.bits_per_row))
	key(&b, "rows")
	strings.write_byte(&b, '[')
	for row, i in model.rows {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '[')
		for block, k in row {
			if k > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_byte(&b, '{')
			key(&b, "start", true)
			strings.write_string(&b, shared.dump_value(block.start))
			key(&b, "end")
			strings.write_string(&b, shared.dump_value(block.end))
			key(&b, "bits")
			strings.write_string(&b, shared.dump_value(block.bits))
			maybe_string(&b, "label", block.label)
			strings.write_byte(&b, '}')
		}
		strings.write_byte(&b, ']')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a packet diagram, or the error, as its generator's `dump` writes it.
@(private = "file")
dump_packet :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_packet_model((^packet.Packet_Model)(parsed.model))
}

@(test)
packet_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, PACKET_MODEL_JSON, dump_packet)
}
