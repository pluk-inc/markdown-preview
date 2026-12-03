// Port of src/diagrams/packet/render.ts.
package diagram_packet

import "core:math"
import "core:strings"
import common "../common"
import layout "../../layout"
import shared "../../shared"

// What the upstream's `draw` closure captures.
@(private = "file")
Draw_Data :: struct {
	model:   ^Packet_Model,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_packet :: proc(model: ^Packet_Model, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	data := Draw_Data{model, config, options}
	return common.turn_to_fit(options, proc(data: rawptr, down: bool) -> (shared.Rendered, ^shared.Error) {
		d := (^Draw_Data)(data)
		return draw(d.model, d.config, d.options, down), nil
	}, &data)
}

// A block of a row, with the label that a drawing down gives it (the upstream's `labels` map).
@(private = "file")
Placed :: struct {
	block: Packet_Block,
	label: shared.Label,
}

@(private = "file")
draw :: proc(model: ^Packet_Model, config: shared.Config, options: shared.Render_Options, down: bool) -> shared.Rendered {
	size := options.font_size.? or_else 16
	label_size := shared.js_round(size * 0.875)
	bit_size := shared.js_round(size * 0.625)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8

	row_height := packet_option(config, "rowHeight", 32, 1, 400)
	bit_width := packet_option(config, "bitWidth", 32, 1, 400)
	padding_x := packet_option(config, "paddingX", 5, 0, 400)
	padding_y := packet_option(config, "paddingY", 5, 0, 400)
	show_value, has_show := packet_value(config, "showBits").(bool)
	show_bits := !(has_show && show_value == false)
	order, has_order := packet_value(config, "bitOrder").(string)
	descending := has_order && order == "descending"
	bits_per_row := model.bits_per_row
	rows := make([dynamic][dynamic]Placed)
	if !down {
		for row in model.rows {
			placed := make([dynamic]Placed, 0, len(row))
			for block in row {
				append(&placed, Placed{block = block})
			}
			append(&rows, placed)
		}
	} else {
		max_width := options.max_width.? or_else 320
		count := layout.js_max(1, math.floor((max_width - 2 * pad) / layout.js_min(bit_width, 18)))
		// A byte is the shortest row. Below that every label is one character to a line, and a long
		// packet is a row to a bit.
		bits_per_row = layout.js_min(bits_per_row, layout.js_max(8, math.pow(2, math.floor(shared.js_log2(count)))))
		last: f64 = 0
		if len(model.rows) > 0 {
			last_row := model.rows[len(model.rows) - 1]
			if len(last_row) > 0 {
				last = last_row[len(last_row) - 1].end
			}
		}
		if math.ceil((last + 1) / bits_per_row) > 10000 {
			bits_per_row = model.bits_per_row
		}
		bit_width = layout.js_min(bit_width, layout.js_max(18, (max_width - 2 * pad) / bits_per_row))
		// The model has split each field at its own rows. Its pieces are joined again first, so that
		// a field is only split where one of the new rows ends. A piece counts one bit short.
		piece :: proc(block: Packet_Block) -> bool {
			return block.bits == block.end - block.start
		}
		whole := make([dynamic]Packet_Block)
		for row in model.rows {
			for block in row {
				if len(whole) > 0 {
					prev := &whole[len(whole) - 1]
					if piece(prev^) && piece(block) && prev.label == block.label && block.start == prev.end + 1 && math.mod(block.start, model.bits_per_row) == 0 {
						prev.end = block.end
						prev.bits = prev.end - prev.start
						continue
					}
				}
				append(&whole, block)
			}
		}
		for block in whole {
			for start := block.start; start <= block.end; {
				end := layout.js_min(block.end, (math.floor(start / bits_per_row) + 1) * bits_per_row - 1)
				index := int(math.floor(start / bits_per_row))
				for len(rows) <= index {
					append(&rows, make([dynamic]Placed))
				}
				b := block
				b.start = start
				b.end = end
				append(&rows[index], Placed{block = b})
				start = end + 1
			}
		}
		for &row in rows {
			for &p in row {
				room := layout.js_max(1, (p.block.end - p.block.start + 1) * bit_width - layout.js_min(padding_x, bit_width - 1) - 6)
				p.label = common.literal_label(shared.js_trim(shared.decode_entities(p.block.label)), measurer, label_size, room)
			}
		}
	}
	// Bit numbers sit above each row and need room of their own.
	numbers := show_bits ? bit_size + 4 : 0
	row_heights := make([]f64, len(rows))
	for row, i in rows {
		height := row_height
		if down {
			for p in row {
				height = layout.js_max(height, p.label.height + 10)
			}
		}
		row_heights[i] = height
	}
	tops := make([]f64, len(rows))
	rows_height: f64 = 0
	for height, i in row_heights {
		tops[i] = rows_height
		rows_height += numbers + height + padding_y
	}
	if len(rows) > 0 {
		rows_height -= padding_y
	}

	gap := layout.js_min(padding_x, bit_width - 1)
	width := len(rows) > 0 ? bits_per_row * bit_width - gap : 0
	title := shared.layout_label(model.title.? or_else "", false, measurer, size, down ? common.title_room(options) : 4000, {.Bold})
	title_height := title.height > 0 ? title.height + (rows_height > 0 ? 12 : 0) : 0

	// The pieces of a field split across rows share its label; the upstream fits each width once.
	fit :: proc(label: string, max: f64, label_size: f64, size: f64, measurer: shared.Text_Measurer) -> (common.Fitted, bool) {
		return common.fit_text(shared.js_trim(shared.decode_entities(label)), max, label_size, shared.js_round(size * 0.5), measurer)
	}

	left := pad + layout.js_max(0, (title.width - width) / 2)
	fields := strings.builder_make()
	bits := strings.builder_make()
	for row, index in rows {
		y := pad + tops[index] + numbers
		row_height := row_heights[index]
		for p in row {
			block := p.block
			count := block.end - block.start + 1
			first := math.mod(block.start, bits_per_row)
			x := left + (descending ? bits_per_row - first - count : first) * bit_width
			w := count * bit_width - gap
			strings.write_string(&fields, `<g class="diagram-node" data-id="`)
			strings.write_string(&fields, shared.js_number(block.start))
			strings.write_string(&fields, "-")
			strings.write_string(&fields, shared.js_number(block.end))
			strings.write_string(&fields, `"><rect x="`)
			strings.write_string(&fields, shared.num(x))
			strings.write_string(&fields, `" y="`)
			strings.write_string(&fields, shared.num(y))
			strings.write_string(&fields, `" width="`)
			strings.write_string(&fields, shared.num(w))
			strings.write_string(&fields, `" height="`)
			strings.write_string(&fields, shared.num(row_height))
			strings.write_string(&fields, `" fill="var(--_s)" stroke="var(--_b)"`)
			strings.write_string(&fields, shared.ROUNDED)
			strings.write_string(&fields, "/>")
			if down {
				strings.write_string(&fields, shared.label_svg(p.label, x + w / 2, y + row_height / 2, ""))
			} else if text, ok := fit(block.label, w - 6, label_size, size, measurer); ok && text.size <= row_height {
				strings.write_string(&fields, `<text x="`)
				strings.write_string(&fields, shared.num(x + w / 2))
				strings.write_string(&fields, `" y="`)
				strings.write_string(&fields, shared.num(y + row_height / 2 + text.size * 0.35))
				strings.write_string(&fields, `"`)
				if text.size != label_size {
					strings.write_string(&fields, ` font-size="`)
					strings.write_string(&fields, shared.num(text.size))
					strings.write_string(&fields, `"`)
				}
				strings.write_string(&fields, ">")
				strings.write_string(&fields, shared.esc(text.text))
				strings.write_string(&fields, "</text>")
			}
			strings.write_string(&fields, "</g>")
			if !show_bits {
				continue
			}
			leading := shared.js_number(descending ? block.end : block.start)
			trailing := shared.js_number(descending ? block.start : block.end)
			if count == 1 {
				strings.write_string(&bits, `<text x="`)
				strings.write_string(&bits, shared.num(x + w / 2))
				strings.write_string(&bits, `" y="`)
				strings.write_string(&bits, shared.num(y - 4))
				strings.write_string(&bits, `" text-anchor="middle">`)
				strings.write_string(&bits, leading)
				strings.write_string(&bits, "</text>")
			} else {
				strings.write_string(&bits, `<text x="`)
				strings.write_string(&bits, shared.num(x))
				strings.write_string(&bits, `" y="`)
				strings.write_string(&bits, shared.num(y - 4))
				strings.write_string(&bits, `">`)
				strings.write_string(&bits, leading)
				strings.write_string(&bits, `</text><text x="`)
				strings.write_string(&bits, shared.num(x + w))
				strings.write_string(&bits, `" y="`)
				strings.write_string(&bits, shared.num(y - 4))
				strings.write_string(&bits, `" text-anchor="end">`)
				strings.write_string(&bits, trailing)
				strings.write_string(&bits, "</text>")
			}
		}
	}

	total_width := math.ceil(layout.js_max(width, title.width) + 2 * pad)
	total_height := math.ceil(rows_height + title_height + 2 * pad)
	fields_text := strings.to_string(fields)
	bits_text := strings.to_string(bits)
	content := strings.concatenate(
		{
			fields_text != "" ? strings.concatenate({`<g class="diagram-packet-fields" font-size="`, shared.js_number(label_size), `" text-anchor="middle">`, fields_text, "</g>"}) : "",
			bits_text != "" ? strings.concatenate({`<g class="diagram-packet-bits" font-size="`, shared.js_number(bit_size), `" fill="var(--_m)">`, bits_text, "</g>"}) : "",
			// Mermaid puts a packet's title under it.
			shared.label_svg(title, total_width / 2, total_height - pad - title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
		},
	)

	return {
		svg = shared.svg_document("packet", total_width, total_height, size, options, {acc_title = model.acc_title, acc_descr = model.acc_descr}, content),
		width = total_width,
		height = total_height,
		links = {},
	}
}
