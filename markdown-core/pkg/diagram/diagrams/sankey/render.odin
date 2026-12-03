// Port of src/diagrams/sankey/render.ts.
package diagram_sankey

import "core:math"
import "core:strings"
import common "../common"
import shared "../../shared"

@(private = "file")
LABEL_GAP :: 6
@(private = "file")
VALUE_GAP :: 15
@(private = "file")
LABEL_ROOM :: 1.8
@(private = "file")
CAREFUL :: 300

// `(n >>> 0).toString(36)`.
@(private = "file")
base36 :: proc(n: u32) -> string {
	DIGITS := "0123456789abcdefghijklmnopqrstuvwxyz"
	buf: [8]u8
	i := len(buf)
	n := n
	for {
		i -= 1
		buf[i] = DIGITS[n % 36]
		n /= 36
		if n == 0 {
			break
		}
	}
	return strings.clone(string(buf[i:]))
}

// Two 32-bit hashes, so different gradients practically never share an id.
@(private = "file")
content_id :: proc(text: string) -> string {
	a: u32 = 0x811c9dc5
	b: u32 = 5381
	for c in shared.utf16_units(text) {
		a = (a ~ u32(c)) * 0x01000193
		b = b * 33 + u32(c)
	}
	return strings.concatenate({base36(a), base36(b)})
}

@(private = "file")
is_record :: proc(value: shared.Yaml_Value) -> (^shared.Yaml_Object, bool) {
	return shared.yaml_record(value)
}

@(private = "file")
number_option :: proc(conf: ^shared.Yaml_Object, key: string, fallback: f64, min_value: f64, max_value: f64) -> f64 {
	value, _ := shared.yaml_get(conf, key)
	if v, ok := value.(f64); ok && v >= min_value {
		return min(v, max_value)
	}
	return fallback
}

@(private = "file")
text_option :: proc(conf: ^shared.Yaml_Object, key: string) -> string {
	value, _ := shared.yaml_get(conf, key)
	#partial switch v in value {
	case string:
		return v
	case f64:
		if !math.is_nan(v) && !math.is_inf(v) {
			return shared.js_number(v)
		}
	}
	return ""
}

// Two decimals, as Mermaid shows values; numbers too large for that are left as they are.
@(private = "file")
rounded :: proc(value: f64) -> f64 {
	return abs(value) < 1e15 ? shared.js_round(value * 100) / 100 : value
}

// A colour from the configuration, as an inline style that overrides the series colour.
@(private = "file")
fill_style :: proc(color: shared.Yaml_Value) -> string {
	if c, ok := color.(string); ok {
		return shared.resolve_style({strings.concatenate({"fill:", c})}).shape
	}
	return ""
}

render_sankey :: proc(model: ^Sankey_Db, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	section, _ := shared.yaml_get(config, "sankey")
	conf, ok := is_record(section)
	if !ok {
		conf = shared.yaml_object_make()
	}
	natural := number_option(conf, "width", 600, 1, 10000)
	d := Draw{model, conf, options, natural}
	return common.fit_width(options, natural, 160, proc(data: rawptr, chart_width: f64, _: bool) -> (shared.Rendered, ^shared.Error) {
			d := (^Draw)(data)
			return draw(d.model, d.conf, d.options, chart_width, d.natural)
		}, &d)
}

// What the upstream's callback of `fitWidth` captures.
@(private = "file")
Draw :: struct {
	model:   ^Sankey_Db,
	conf:    ^shared.Yaml_Object,
	options: shared.Render_Options,
	natural: f64,
}

@(private = "file")
Label_Place :: struct {
	value: string,
	width: f64,
	after: bool,
	left:  f64,
	y:     f64,
}

// The upstream's `lay` closure.
@(private = "file")
lay :: proc(
	model: ^Sankey_Db,
	conf: ^shared.Yaml_Object,
	chart_width, chart_height, node_width: f64,
	show_values: bool,
	alignment: Alignment,
	label_size: f64,
) -> (
	Sankey_Layout,
	^shared.Error,
) {
	return layout_sankey(
		model,
		{
			width = chart_width,
			height = chart_height,
			node_width = node_width,
			node_padding = number_option(conf, "nodePadding", 12, 0, 200) + (show_values ? VALUE_GAP : 0),
			label_height = label_size * 1.15,
			alignment = alignment,
		},
	)
}

// /^ style="fill:(.*);"$/.exec(style)?.[1]: `.` is any character but a line terminator.
@(private = "file")
RE_FILL :: proc(style: string) -> (string, bool) {
	HEAD :: ` style="fill:`
	TAIL :: `;"`
	if !strings.has_prefix(style, HEAD) || !strings.has_suffix(style, TAIL) || len(style) < len(HEAD) + len(TAIL) {
		return "", false
	}
	inner := style[len(HEAD):len(style) - len(TAIL)]
	it := shared.Runes{s = inner}
	for r in shared.next_rune(&it) {
		if shared.is_line_end(r) {
			return "", false
		}
	}
	return inner, true
}

@(private = "file")
draw :: proc(model: ^Sankey_Db, conf: ^shared.Yaml_Object, options: shared.Render_Options, chart_width: f64, natural: f64) -> (rendered: shared.Rendered, err: ^shared.Error) {
	size := options.font_size.? or_else 16
	least := shared.js_round(size * 0.625)
	// Labels shrink with a chart narrowed to fit, as they would if the whole picture were scaled down.
	small := max(least, shared.js_round(size * 0.875 * min(1, chart_width / natural)))
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8

	chart_height := number_option(conf, "height", 400, 1, 10000)
	node_width := min(number_option(conf, "nodeWidth", 10, 1, 200), chart_width)
	show_values_value, _ := shared.yaml_get(conf, "showValues")
	show_values := true
	if b, is_bool := show_values_value.(bool); is_bool && !b {
		show_values = false
	}
	prefix := shared.decode_entities(text_option(conf, "prefix"))
	suffix := shared.decode_entities(text_option(conf, "suffix"))
	label_style, _ := shared.yaml_get(conf, "labelStyle")
	outlined_text, outlined_is_text := label_style.(string)
	outlined := outlined_is_text && outlined_text == "outlined"
	alignment := Alignment.justify
	node_alignment, _ := shared.yaml_get(conf, "nodeAlignment")
	if a, is_text := node_alignment.(string); is_text {
		switch a {
		case "left":
			alignment = .left
		case "right":
			alignment = .right
		case "center":
			alignment = .center
		}
	}
	link_color_value, _ := shared.yaml_get(conf, "linkColor")
	link_color, link_color_is_text := link_color_value.(string)
	if !link_color_is_text {
		link_color = "gradient"
	}

	layout := lay(model, conf, chart_width, chart_height, node_width, show_values, alignment, small) or_return
	// Labels also shrink with the most crowded column, so each keeps about LABEL_ROOM lines.
	rows := make(map[int]int)
	fullest := 1
	for node in layout.nodes {
		count := rows[node.layer] + 1
		rows[node.layer] = count
		if count > fullest {
			fullest = count
		}
	}
	crowded := max(least, shared.js_round(chart_height / f64(fullest) / LABEL_ROOM))
	if crowded < small {
		small = crowded
		layout = lay(model, conf, chart_width, chart_height, node_width, show_values, alignment, small) or_return
	}
	nodes := layout.nodes
	links := layout.links
	line_height := small * 1.5

	custom := make(map[string]string)
	if colors, is_object := is_record(shared.yaml_get(conf, "nodeColors") or_else nil); is_object {
		for entry in shared.yaml_entries(colors) {
			style := fill_style(entry.value)
			if style != "" {
				custom[entry.key] = style
			}
		}
	}
	node_style :: proc(custom: map[string]string, model: ^Sankey_Db, i: int) -> string {
		return custom[model.nodes[i].id] or_else ""
	}
	// Match the whole fill to preserve semicolons in escaped entities.
	node_color :: proc(custom: map[string]string, model: ^Sankey_Db, i: int) -> string {
		if fill, ok := RE_FILL(node_style(custom, model, i)); ok {
			return fill
		}
		return shared.series_color(i)
	}

	// Labels sit beside the bars, on the side that faces the middle of the chart unless that
	// side is crowded.
	central := 0
	most: f64 = 0
	for node in nodes {
		if node.value > most {
			most = node.value
			central = node.layer
		}
	}
	min_x: f64 = 0
	max_x := chart_width
	min_y: f64 = 0
	max_y := chart_height
	labels := make([]Label_Place, len(nodes))
	for node, i in nodes {
		name := shared.decode_entities(model.nodes[i].id)
		value := show_values ? strings.concatenate({prefix, shared.js_number(rounded(node.value)), suffix}) : ""
		width := shared.measure(measurer, value != "" ? strings.concatenate({name, " ", value}) : name, small, {})
		after := outlined ? node.layer >= central : node.x < chart_width / 2
		x := after ? node.x + node_width + LABEL_GAP : node.x - LABEL_GAP
		y := node.y + node.height / 2
		min_x = min(min_x, after ? x : x - width)
		max_x = max(max_x, after ? x + width : x)
		min_y = min(min_y, y - small * 0.75)
		max_y = max(max_y, y + small * 0.75)
		labels[i] = {value, width, after, after ? x : x - width, y}
	}
	// A label moves at most one line; retain two bands on each side.
	//
	// The bands hold the index of each label; the keys are whole numbers.
	bands := make(map[f64][dynamic]int)
	if len(nodes) <= CAREFUL {
		for label, index in labels {
			band := math.floor(label.y / line_height)
			for near in ([5]f64{band - 2, band - 1, band, band + 1, band + 2}) {
				// -0 and 0 are one key of a `Map`.
				key := near + 0
				nearby, has := &bands[key]
				if has {
					append(nearby, index)
				} else {
					list := make([dynamic]int)
					append(&list, index)
					bands[key] = list
				}
			}
		}
	}
	overlaps_label :: proc(bands: ^map[f64][dynamic]int, labels: []Label_Place, line_height: f64, own: int, left, y: f64) -> bool {
		key := math.floor(y / line_height) + 0
		list, ok := bands[key]
		if !ok {
			return false
		}
		label := labels[own]
		for k in list {
			other := labels[k]
			if k != own && abs(other.y - y) < line_height && left < other.left + other.width + LABEL_GAP && left + label.width > other.left - LABEL_GAP {
				return true
			}
		}
		return false
	}
	labels_out := strings.builder_make()
	nodes_out := strings.builder_make()
	for node, i in nodes {
		id := model.nodes[i].id
		name := shared.decode_entities(id)
		height := max(node.height, 1)
		strings.write_string(&nodes_out, `<rect class="diagram-sankey-node" data-id="`)
		strings.write_string(&nodes_out, shared.esc_text(id))
		strings.write_string(&nodes_out, `" x="`)
		strings.write_string(&nodes_out, shared.num(node.x))
		strings.write_string(&nodes_out, `" y="`)
		strings.write_string(&nodes_out, shared.num(node.y))
		strings.write_string(&nodes_out, `" width="`)
		strings.write_string(&nodes_out, shared.num(node_width))
		strings.write_string(&nodes_out, `" height="`)
		strings.write_string(&nodes_out, shared.num(height))
		strings.write_string(&nodes_out, `" rx="`)
		strings.write_string(&nodes_out, shared.num(min(2, height / 2)))
		strings.write_string(&nodes_out, `" fill="`)
		strings.write_string(&nodes_out, shared.series_color(i))
		strings.write_string(&nodes_out, `"`)
		strings.write_string(&nodes_out, node_style(custom, model, i))
		strings.write_string(&nodes_out, `/>`)

		label := &labels[i]
		// Try the other side, then an adjacent line when both sides are crowded.
		if len(nodes) <= CAREFUL && overlaps_label(&bands, labels, line_height, i, label.left, label.y) {
			place: for dy in ([3]f64{0, -line_height, line_height}) {
				for after in ([2]bool{label.after, !label.after}) {
					left := after ? node.x + node_width + LABEL_GAP : node.x - LABEL_GAP - label.width
					y := label.y + dy
					if overlaps_label(&bands, labels, line_height, i, left, y) ||
					   left < min_x ||
					   left + label.width > max_x ||
					   y - small * 0.75 < min_y ||
					   y + small * 0.75 > max_y {
						continue
					}
					hit := false
					for bar, j in nodes {
						if j != i &&
						   left < bar.x + node_width + LABEL_GAP &&
						   left + label.width > bar.x - LABEL_GAP &&
						   y - small * 0.75 < bar.y + bar.height &&
						   y + small * 0.75 > bar.y {
							hit = true
							break
						}
					}
					if hit {
						continue
					}
					// A label stays nearer its own bar than any other in the column, so it can't name that one.
					own := max(0, node.y - y, y - node.y - node.height)
					for bar, j in nodes {
						if j != i && bar.x == node.x && max(0, bar.y - y, y - bar.y - bar.height) <= own {
							hit = true
							break
						}
					}
					if hit {
						continue
					}
					label.left = left
					label.y = y
					label.after = after
					break place
				}
			}
		}
		value, after, y := label.value, label.after, label.y
		x := after ? node.x + node_width + LABEL_GAP : node.x - LABEL_GAP
		position := strings.concatenate({` x="`, shared.num(x), `" y="`, shared.num(y + small * 0.35), `" text-anchor="`, after ? "start" : "end", `"`})
		text := strings.concatenate(
			{
				shared.esc(name),
				value != "" ? strings.concatenate({` <tspan class="diagram-sankey-value" fill="var(--_m)">`, shared.esc(value), "</tspan>"}) : "",
			},
		)
		strings.write_string(&labels_out, `<g class="diagram-label" data-id="`)
		strings.write_string(&labels_out, shared.esc_text(id))
		strings.write_string(&labels_out, `">`)
		if outlined {
			strings.write_string(&labels_out, "<text")
			strings.write_string(&labels_out, position)
			strings.write_string(&labels_out, ` fill="none" stroke="var(--_bg)" stroke-width="3" stroke-linejoin="round">`)
			strings.write_string(&labels_out, shared.esc(name))
			if value != "" {
				strings.write_string(&labels_out, " ")
				strings.write_string(&labels_out, shared.esc(value))
			}
			strings.write_string(&labels_out, "</text>")
		}
		strings.write_string(&labels_out, "<text")
		strings.write_string(&labels_out, position)
		strings.write_string(&labels_out, ">")
		strings.write_string(&labels_out, text)
		strings.write_string(&labels_out, "</text></g>")
	}

	fixed := link_color == "gradient" || link_color == "source" || link_color == "target" ? "" : fill_style(link_color)
	// Without an idPrefix diagrams share gradient ids, and Chrome then uses a hidden or differently
	// themed copy's gradient. Other characters would end the url() and void the whole fill.
	id_prefix := options.id_prefix.? or_else ""
	gradient := link_color == "gradient" && is_id_prefix(id_prefix)
	gradients := make(map[string]string)
	gradient_ids := make([dynamic]string)
	links_out := strings.builder_make()
	for link in links {
		end := link_color == "target" ? link.target : link.source
		half := max(link.thickness, 1) / 2
		x0 := nodes[link.source].x + node_width
		x1 := nodes[link.target].x
		paint := strings.concatenate({`fill="`, shared.series_color(end), `"`, fixed != "" ? fixed : node_style(custom, model, end)})
		if gradient {
			// Ids come from the gradient itself, so diagrams sharing a prefix agree on them. The colour
			// after the url() is the fallback.
			stops := strings.concatenate(
				{
					`x1="`,
					shared.num(x0),
					`" x2="`,
					shared.num(x1),
					`"><stop offset="0" stop-color="`,
					node_color(custom, model, link.source),
					`"/>`,
					`<stop offset="1" stop-color="`,
					node_color(custom, model, link.target),
					`"/>`,
				},
			)
			id := strings.concatenate({id_prefix, "-sankey-", content_id(stops)})
			if id not_in gradients {
				append(&gradient_ids, id)
			}
			gradients[id] = strings.concatenate({`<linearGradient id="`, id, `" gradientUnits="userSpaceOnUse" `, stops, "</linearGradient>"})
			paint = strings.concatenate({`fill="url(#`, id, ") ", node_color(custom, model, link.source), `"`})
		}
		mid := shared.num((x0 + x1) / 2)
		from := shared.esc_text(model.nodes[link.source].id)
		to := shared.esc_text(model.nodes[link.target].id)
		strings.write_string(&links_out, `<path class="diagram-sankey-link" data-id="`)
		for part in ([?]string {
				from,
				"-&gt;",
				to,
				`" d="M`,
				shared.num(x0),
				",",
				shared.num(link.source_y - half),
				"C",
				mid,
				",",
				shared.num(link.source_y - half),
				" ",
				mid,
				",",
				shared.num(link.target_y - half),
				" ",
				shared.num(x1),
				",",
				shared.num(link.target_y - half),
				"L",
				shared.num(x1),
				",",
				shared.num(link.target_y + half),
				"C",
				mid,
				",",
				shared.num(link.target_y + half),
				" ",
				mid,
				",",
				shared.num(link.source_y + half),
				" ",
				shared.num(x0),
				",",
				shared.num(link.source_y + half),
				`Z" `,
				paint,
				">",
				"<title>",
				from,
				" → ",
				to,
				": ",
				shared.esc(prefix),
				shared.js_number(rounded(link.value)),
				shared.esc(suffix),
				"</title></path>",
			}) {
			strings.write_string(&links_out, part)
		}
	}

	title := shared.layout_label(model.title.? or_else "", false, measurer, size, common.title_room(options), {.Bold})
	title_height := title.height > 0 ? title.height + 12 : 0
	inner := max(max_x - min_x, title.width)
	ox := pad - min_x + (inner - (max_x - min_x)) / 2
	oy := pad + title_height - min_y
	width := math.ceil(inner + 2 * pad)
	height := math.ceil(max_y - min_y + title_height + 2 * pad)

	defs := ""
	if len(gradient_ids) > 0 {
		b := strings.builder_make()
		strings.write_string(&b, "<defs>")
		for id in gradient_ids {
			strings.write_string(&b, gradients[id])
		}
		strings.write_string(&b, "</defs>")
		defs = strings.to_string(b)
	}
	svg := shared.svg_document(
		"sankey",
		width,
		height,
		size,
		options,
		{acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""},
		strings.concatenate(
			{
				shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
				`<g transform="translate(`,
				shared.num(ox),
				",",
				shared.num(oy),
				`)">`,
				defs,
				`<g class="diagram-sankey-links" fill-opacity="0.4">`,
				strings.to_string(links_out),
				"</g>",
				`<g class="diagram-sankey-nodes">`,
				strings.to_string(nodes_out),
				"</g>",
				`<g class="diagram-labels" font-size="`,
				shared.js_number(small),
				`">`,
				strings.to_string(labels_out),
				"</g>",
				"</g>",
			},
		),
	)

	return {svg = svg, width = width, height = height}, nil
}

// /^[\w-]+$/
@(private = "file")
is_id_prefix :: proc(text: string) -> bool {
	if text == "" {
		return false
	}
	for i in 0 ..< len(text) {
		if !shared.is_word(rune(text[i])) && text[i] != '-' {
			return false
		}
	}
	return true
}
