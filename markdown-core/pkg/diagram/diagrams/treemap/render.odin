// Port of src/diagrams/treemap/render.ts.
package diagram_treemap

import "core:math"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

@(private = "file")
HEADER :: 28
@(private = "file")
SHORT_HEADER :: 18
@(private = "file")
SIDE :: 6
@(private = "file")
LINE :: 1.25

@(private = "file")
title_part :: proc(raw: string) -> string {
	return shared.js_trim(shared.esc(shared.js_trim(shared.decode_entities(raw))))
}

@(private = "file")
leaf_count :: proc(roots: []^Treemap_Node) -> int {
	count := 0
	stack := make([dynamic]^Treemap_Node)
	append(&stack, ..roots)
	for len(stack) > 0 {
		node := pop(&stack)
		if node.section {
			append(&stack, ..node.children[:])
		} else if v, ok := node.value.?; ok && layout.is_finite(v) && v > 0 {
			count += 1
		}
	}
	return count
}

// Caps corners at a quarter of a small box's shorter side; 4px is the default radius.
@(private = "file")
corners :: proc(attrs: string, b: ^Box) -> string {
	cap := layout.js_min(b.w, b.h) / 4
	if cap < 4 {
		out, _ := strings.replace(shared.rounded(attrs), "rx:var(--_r)", strings.concatenate({"rx:min(var(--_r),", shared.num(cap), "px)"}), 1)
		return out
	}
	return shared.rounded(attrs)
}

// `config.treemap` as an object, or nil.
@(private = "file")
section_of :: proc(config: shared.Config) -> ^shared.Yaml_Object {
	value, _ := shared.yaml_get(config, "treemap")
	record, _ := shared.yaml_record(value)
	return record
}

@(private = "file")
option :: proc(config: shared.Config, key: string, fallback: f64, min: f64, max: f64) -> f64 {
	section := section_of(config)
	if section == nil {
		return fallback
	}
	value, _ := shared.yaml_get(section, key)
	n, ok := value.(f64)
	return ok && n >= min ? layout.js_min(n, max) : fallback
}

@(private = "file")
font_size_attr :: proc(size: f64) -> string {
	return strings.concatenate({` font-size="`, shared.js_number(size), `"`})
}

render_treemap :: proc(model: ^Treemap_Model, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.875)
	tiny := shared.js_round(size * 0.75)
	least := shared.js_round(size * 0.5625)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	treemap := section_of(config)
	pad := options.padding.? or_else option(config, "diagramPadding", 8, 0, 2000)

	// Mermaid sizes the diagram as ten times `nodeWidth` by ten times `nodeHeight`.
	width := shared.js_round(common.cap_width(options, option(config, "nodeWidth", 64, 1, 400) * 10, 200, 2 * pad))
	height := shared.js_round(option(config, "nodeHeight", 40, 1, 400) * 10)
	show_values := true
	spec := ","
	if treemap != nil {
		show, _ := shared.yaml_get(treemap, "showValues")
		if b, ok := show.(bool); ok && b == false {
			show_values = false
		}
		value_format, _ := shared.yaml_get(treemap, "valueFormat")
		if s, ok := value_format.(string); ok {
			spec = s
		}
	}
	format_spec := formatter(spec)
	// Reduce gaps and insets as average leaf area shrinks.
	crowd := layout.js_min(1, layout.js_max(0, shared.js_log10((width * height) / layout.js_max(1, f64(leaf_count(model.roots))) / 800)))
	boxes := layout_treemap(
		model.roots,
		width,
		height,
		{gap = option(config, "padding", shared.js_round(2 + 2 * crowd), 0, 200), header = HEADER, short = SHORT_HEADER, side = shared.js_round(3 + 3 * crowd)},
	)

	title := shared.layout_label(model.title.? or_else "", false, measurer, size, common.title_room(options), {.Bold})
	title_height := title.height > 0 ? title.height + 8 : 0
	left := pad + layout.js_max(0, (title.width - width) / 2)
	top := pad + title_height

	sections := strings.builder_make()
	leaves := strings.builder_make()
	for b in boxes {
		node := b.node
		style := shared.resolve_style(node.css_compiled_styles)
		color := shared.series_color(b.series)
		x := left + b.x
		y := top + b.y
		name := shared.js_trim(shared.decode_entities(node.name))
		value := show_values ? format(format_spec, b.value) : ""
		group := strings.concatenate({`data-id="`, shared.esc_text(node.name), `">`})
		// Include headerless ancestors in tooltips because their children cover them.
		own := title_part(node.name)
		path := make([dynamic]string)
		if own != "" {
			append(&path, own)
		}
		for p := b.parent; p != nil && !p.headed; p = p.parent {
			section := title_part(p.node.name)
			if section != "" {
				inject_at(&path, 0, section)
			}
		}
		full := strings.join(path[:], " › ")
		tooltip :: proc(full, own, name: string, drawn: Maybe(string)) -> string {
			d, ok := drawn.?
			if full == "" || (ok && d == name && full == own) {
				return ""
			}
			return strings.concatenate({"<title>", full, "</title>"})
		}
		rect := strings.concatenate(
			{`<rect x="`, shared.num(x), `" y="`, shared.num(y), `" width="`, shared.num(b.w), `" height="`, shared.num(b.h), `" fill="`, color, `"`},
		)
		// Inline font sizes override SVG attributes, so truncate instead of shrinking.
		fixed, has_fixed := style.font_size.?
		text_style: shared.Style
		if style.bold {
			text_style += {.Bold}
		}
		if style.italic {
			text_style += {.Italic}
		}
		ink := shared.sets_fill(style.shape) ? shared.ink_fill(style) : shared.series_ink_fill(b.series)

		if node.section {
			text := strings.builder_make()
			drawn: Maybe(string)
			if b.headed {
				short := b.header < HEADER
				label_size := has_fixed ? fixed : (short ? tiny : small)
				value_size := has_fixed ? fixed : tiny
				room := b.w - 2 * SIDE - 4
				value_width := value != "" ? shared.measure(measurer, value, value_size, text_style) : 0
				with_value := !short && value_width > 0 && room - value_width - 12 >= 3 * label_size
				label: Maybe(common.Fitted)
				if label_size * LINE < b.header {
					if fitted, ok := common.fit_text(name, with_value ? room - value_width - 12 : room, label_size, label_size, measurer, text_style + {.Bold}); ok {
						label = fitted
					}
				}
				baseline := y + b.header / 2 + 1
				if l, ok := label.?; ok {
					drawn = l.text
					strings.write_string(&text, `<text x="`)
					strings.write_string(&text, shared.num(x + SIDE + 2))
					strings.write_string(&text, `" y="`)
					strings.write_string(&text, shared.num(baseline + label_size * 0.35))
					strings.write_string(&text, `" font-weight="var(--_hw)"`)
					if short {
						strings.write_string(&text, font_size_attr(label_size))
					}
					strings.write_string(&text, ink)
					strings.write_string(&text, style.text)
					strings.write_byte(&text, '>')
					strings.write_string(&text, shared.esc(l.text))
					strings.write_string(&text, "</text>")
				}
				if with_value && value_size * LINE <= HEADER {
					strings.write_string(&text, `<text class="diagram-value" x="`)
					strings.write_string(&text, shared.num(x + b.w - SIDE - 2))
					strings.write_string(&text, `" y="`)
					strings.write_string(&text, shared.num(baseline + value_size * 0.35))
					strings.write_string(&text, `"`)
					strings.write_string(&text, font_size_attr(tiny))
					strings.write_string(&text, ` text-anchor="end"`)
					strings.write_string(&text, ink != "" ? ink : ` fill="var(--_m)"`)
					strings.write_string(&text, style.text)
					strings.write_byte(&text, '>')
					strings.write_string(&text, shared.esc(value))
					strings.write_string(&text, "</text>")
				}
			}
			// A section is a tint of its color, unless a class gives it a fill of its own. Headerless
			// sections draw no box, so their children blend into the grid.
			tint := shared.has_fill(style.shape) ? "" : ` fill-opacity="0.12"`
			shape: string
			if b.headed {
				shape = strings.concatenate({rect, corners(strings.concatenate({tint, ` stroke="`, color, `"`, style.shape}), b), "/>"})
			} else {
				shape = strings.concatenate(
					{`<rect x="`, shared.num(x), `" y="`, shared.num(y), `" width="`, shared.num(b.w), `" height="`, shared.num(b.h), `" fill="none"/>`},
				)
			}
			strings.write_string(&sections, `<g class="diagram-node diagram-section`)
			strings.write_string(&sections, shared.class_names(node.class_selector.? or_else ""))
			strings.write_string(&sections, `" `)
			strings.write_string(&sections, group)
			strings.write_string(&sections, tooltip(full, own, name, drawn))
			strings.write_string(&sections, shape)
			strings.write_string(&sections, strings.to_string(text))
			strings.write_string(&sections, "</g>")
			continue
		}

		text := ""
		room := b.w - 8
		smallest := has_fixed ? fixed : least
		tallest: f64
		if !has_fixed {
			tallest = layout.js_min(size, math.floor((b.h - 4) / LINE))
		} else {
			tallest = fixed * LINE <= b.h - 4 ? fixed : 0
		}
		label: Maybe(common.Fitted)
		if tallest >= smallest {
			if fitted, ok := common.fit_text(name, room, tallest, smallest, measurer, text_style); ok {
				label = fitted
			}
		}
		drawn: Maybe(string)
		if l, ok := label.?; ok {
			drawn = l.text
			cx := shared.num(x + b.w / 2)
			cy := y + b.h / 2
			value_size := has_fixed ? fixed : layout.js_max(least, shared.js_round(l.size * 0.8))
			lines := (l.size + value_size) * LINE
			if value != "" && lines <= b.h - 4 && shared.measure(measurer, value, value_size, text_style) <= room {
				first := cy - lines / 2 + (l.size * LINE) / 2
				second := cy + lines / 2 - (value_size * LINE) / 2
				text = strings.concatenate(
					{
						`<text x="`,
						cx,
						`" y="`,
						shared.num(first + l.size * 0.35),
						`" font-size="`,
						shared.num(l.size),
						`"`,
						ink,
						style.text,
						">",
						shared.esc(l.text),
						`</text><text class="diagram-value" x="`,
						cx,
						`" y="`,
						shared.num(second + value_size * 0.35),
						`" font-size="`,
						shared.num(value_size),
						`"`,
						ink,
						style.text,
						">",
						shared.esc(value),
						"</text>",
					},
				)
			} else {
				text = strings.concatenate(
					{
						`<text x="`,
						cx,
						`" y="`,
						shared.num(cy + l.size * 0.35),
						`" font-size="`,
						shared.num(l.size),
						`"`,
						ink,
						style.text,
						">",
						shared.esc(l.text),
						"</text>",
					},
				)
			}
		}
		strings.write_string(&leaves, `<g class="diagram-node diagram-leaf`)
		strings.write_string(&leaves, shared.class_names(node.class_selector.? or_else ""))
		strings.write_string(&leaves, `" `)
		strings.write_string(&leaves, group)
		strings.write_string(&leaves, tooltip(full, own, name, drawn))
		strings.write_string(&leaves, rect)
		strings.write_string(&leaves, corners(style.shape, b))
		strings.write_string(&leaves, "/>")
		strings.write_string(&leaves, text)
		strings.write_string(&leaves, "</g>")
	}

	total_width := math.ceil(layout.js_max(width, title.width) + 2 * pad)
	total_height := math.ceil(height + title_height + 2 * pad)
	content := strings.builder_make()
	strings.write_string(&content, shared.label_svg(title, total_width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`))
	if strings.builder_len(sections) > 0 {
		strings.write_string(&content, `<g class="diagram-sections" font-size="`)
		strings.write_string(&content, shared.js_number(small))
		strings.write_string(&content, `">`)
		strings.write_string(&content, strings.to_string(sections))
		strings.write_string(&content, "</g>")
	}
	if strings.builder_len(leaves) > 0 {
		strings.write_string(&content, `<g class="diagram-leaves" text-anchor="middle" fill="var(--_bg)">`)
		strings.write_string(&content, strings.to_string(leaves))
		strings.write_string(&content, "</g>")
	}

	return {
			svg = shared.svg_document(
				"treemap",
				total_width,
				total_height,
				size,
				options,
				{acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""},
				strings.to_string(content),
			),
			width = total_width,
			height = total_height,
		},
		nil
}
