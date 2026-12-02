// Port of src/diagrams/packet/model.ts.
package diagram_packet

import "core:math"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

Packet_Block :: struct {
	start: f64,
	end:   f64,
	// As Mermaid counts it: one less than the width for the pieces of a field split across rows.
	bits:  f64,
	label: string,
}

// The upstream's `accTitle` and `accDescr` are undefined where the port's are "".
Packet_Model :: struct {
	title:        Maybe(string),
	acc_title:    string,
	acc_descr:    string,
	bits_per_row: f64,
	rows:         [dynamic][dynamic]Packet_Block,
}

@(private = "file")
MAX_ROWS :: 10_000

// `(config.packet as Config | undefined)?.[key]`: a value of the section when it is an object.
packet_value :: proc(config: shared.Config, key: string) -> shared.Yaml_Value {
	section, _ := shared.yaml_get(config, "packet")
	o, ok := shared.yaml_record(section)
	if !ok {
		return nil
	}
	value, _ := shared.yaml_get(o, key)
	return value
}

packet_option :: proc(config: shared.Config, key: string, fallback: f64, min: f64, max: f64) -> f64 {
	value, ok := packet_value(config, key).(f64)
	return ok && value >= min ? layout.js_min(value, max) : fallback
}

@(private = "file")
invalid :: proc(message: string) -> ^shared.Error {
	return shared.new_error(message, .Semantic, {type = "packet"})
}

build_packet :: proc(ast: Packet_Ast, config: shared.Config, title: Maybe(string)) -> (model: ^Packet_Model, err: ^shared.Error) {
	bits_per_row := math.floor(packet_option(config, "bitsPerRow", 32, 1, 4096))
	rows := make([dynamic][dynamic]Packet_Block)
	last_bit: f64 = -1
	word := make([dynamic]Packet_Block)
	row: f64 = 1

	for block in ast.blocks {
		start_m, end_m, bits_m := block.start, block.end, block.bits
		if s, ok := start_m.?; ok {
			if e, ok2 := end_m.?; ok2 && e < s {
				return nil, invalid(strings.concatenate({"Packet block ", shared.js_number(s), " - ", shared.js_number(e), " is invalid. End must be greater than start."}))
			}
		}
		start := start_m.? or_else last_bit + 1
		if start != last_bit + 1 {
			return nil, invalid(
				strings.concatenate(
					{"Packet block ", shared.js_number(start), " - ", shared.js_number(end_m.? or_else start), " is not contiguous. It should start from ", shared.js_number(last_bit + 1), "."},
				),
			)
		}
		if b, ok := bits_m.?; ok && b == 0 {
			return nil, invalid(strings.concatenate({"Packet block ", shared.js_number(start), " is invalid. Cannot have a zero bit field."}))
		}
		end := end_m.? or_else start + (bits_m.? or_else 1) - 1
		bits := bits_m.? or_else end - start + 1
		last_bit = end

		for f64(len(word)) <= bits_per_row + 1 && len(rows) < MAX_ROWS {
			row_end := row * bits_per_row - 1
			if end <= row_end {
				append(&word, Packet_Block{start, end, bits, block.label})
				if end == row_end {
					append(&rows, word)
					word = make([dynamic]Packet_Block)
					row += 1
				}
				break
			}
			append(&word, Packet_Block{start, row_end, row_end - start, block.label})
			append(&rows, word)
			word = make([dynamic]Packet_Block)
			row += 1
			start = row_end + 1
			bits = end - start
		}
	}
	if len(word) > 0 {
		append(&rows, word)
	}

	model = new(Packet_Model)
	model^ = {
		title        = title,
		bits_per_row = bits_per_row,
		rows         = rows,
	}
	if t, ok := ast.title.?; ok && t != "" {
		model.title = t
	}
	if t, ok := ast.acc_title.?; ok && t != "" {
		model.acc_title = shared.js_trim_start(t)
	}
	if t, ok := ast.acc_descr.?; ok && t != "" {
		model.acc_descr = common.collapse_indents(t)
	}
	return model, nil
}
