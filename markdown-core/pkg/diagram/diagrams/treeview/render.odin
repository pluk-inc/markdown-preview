// Port of src/diagrams/treeview/render.ts.
package diagram_treeview

import "core:math"
import "core:strings"
import shared "../../shared"
import layout "../../layout"
import common "../common"

@(private = "file")
ICON_GAP :: 6
@(private = "file")
DESC_GAP :: 16
@(private = "file")
GUIDE_INSET :: 7
@(private = "file")
ELBOW :: 4
@(private = "file")
HIGHLIGHT_OVERHANG :: 4

@(private = "file")
setting :: proc(config: shared.Config, key: string, fallback, min, max: f64) -> f64 {
	section, _ := shared.yaml_get(config, "treeView")
	record, _ := shared.yaml_record(section)
	value, _ := shared.yaml_get(record, key)
	n, ok := value.(f64)
	return ok && n >= min && n <= max ? n : fallback
}

Tree_Settings :: struct {
	padding_x:      f64,
	padding_y:      f64,
	row_indent:     f64,
	line_thickness: f64,
}

// Mermaid's layout options, with the port's defaults.
tree_settings :: proc(config: shared.Config) -> Tree_Settings {
	return {
		padding_x = setting(config, "paddingX", 5, 0, 100),
		padding_y = setting(config, "paddingY", 2, 0, 100),
		row_indent = setting(config, "rowIndent", 15, 0, 400),
		line_thickness = setting(config, "lineThickness", 1, 0.25, 12),
	}
}

@(private = "file")
Row :: struct {
	node:        ^Tree_Node,
	x:           f64,
	cy:          f64,
	icon:        Maybe(string),
	text:        string,
	label_x:     f64,
	highlighted: bool,
	label:       Maybe(shared.Label),
	description: Maybe(shared.Label),
	top:         f64,
	height:      f64,
}

@(private = "file")
Draw_Data :: struct {
	model:   ^Tree_View_Model,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_tree_view :: proc(model: ^Tree_View_Model, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	data := Draw_Data{model, config, options}
	return common.tighten(options, proc(data: rawptr, tight: bool) -> (shared.Rendered, ^shared.Error) {
			d := (^Draw_Data)(data)
			return draw(d.model, d.config, d.options, tight), nil
		}, &data)
}

// `cssClass.split(/\s+/).includes('highlight')`.
@(private = "file")
has_highlight :: proc(css_class: string) -> bool {
	i := 0
	for i <= len(css_class) {
		j := i
		for j < len(css_class) && !shared.is_space(shared.rune_at(css_class, j)) {
			j += shared.width_at(css_class, j)
		}
		if css_class[i:j] == "highlight" {
			return true
		}
		if j >= len(css_class) {
			break
		}
		i = shared.skip_spaces(css_class, j)
	}
	return false
}

@(private = "file")
draw :: proc(model: ^Tree_View_Model, config: shared.Config, options: shared.Render_Options, tight: bool) -> shared.Rendered {
	size := options.font_size.? or_else 16
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	icons := icon_config(config)
	parts, has_parts := options.monospace.?
	mono := has_parts && .Files in parts
	family := mono ? strings.concatenate({` font-family="`, shared.FONT_MONO, `"`}) : ""

	settings := tree_settings(config)
	padding_x, padding_y, row_indent, line_thickness := settings.padding_x, settings.padding_y, settings.row_indent, settings.line_thickness
	max_depth := 0
	Depth :: struct {
		node:  ^Tree_Node,
		depth: int,
	}
	depths := make([dynamic]Depth, 0, len(model.root.children))
	for node in model.root.children {
		append(&depths, Depth{node, 0})
	}
	for i := 0; tight && i < len(depths); i += 1 {
		node, depth := depths[i].node, depths[i].depth
		max_depth = max(max_depth, depth)
		for child in node.children {
			append(&depths, Depth{child, depth + 1})
		}
	}
	max_width := options.max_width.? or_else 320
	step :=
		tight ? layout.js_min(row_indent + padding_x, layout.js_max(2, (max_width - 120) / f64(max(1, max_depth)))) : row_indent + padding_x
	row_height := layout.js_round(size * 1.5) + 2 * padding_y
	icon_size := size

	title := shared.layout_label(model.title.? or_else "", false, measurer, size, tight ? common.title_room(options) : 4000, {.Bold})
	title_height := title.height > 0 ? title.height + 12 : 0

	// Siblings line up: when one entry of a folder has an icon, the others leave room for one.
	has_icon :: proc(list: []^Tree_Node, icons: Icon_Config) -> bool {
		for child in list {
			if get_node_icon(child, icons) != nil {
				return true
			}
		}
		return false
	}
	rows := make([dynamic]^Row)
	row_of := make(map[^Tree_Node]^Row)
	Pending :: struct {
		node:  ^Tree_Node,
		depth: int,
		slot:  bool,
	}
	pending := make([dynamic]Pending)
	push :: proc(pending: ^[dynamic]Pending, list: []^Tree_Node, depth: int, icons: Icon_Config) {
		slot := has_icon(list, icons)
		for i := len(list) - 1; i >= 0; i -= 1 {
			append(pending, Pending{list[i], depth, slot})
		}
	}
	push(&pending, model.root.children[:], 0, icons)
	label_right: f64 = 0
	any_highlight := false
	rows_height: f64 = 0
	for len(pending) > 0 {
		p := pop(&pending)
		node, depth, slot := p.node, p.depth, p.slot
		x := f64(depth) * step
		text := shared.decode_entities(node.name)
		label_x := x + (slot ? icon_size + ICON_GAP : 0)
		room := layout.js_max(40, max_width - 2 * pad - 2 * HIGHLIGHT_OVERHANG - label_x)
		style := shared.Style{}
		if node.node_type == .Directory {
			style += {.Bold}
		}
		if mono {
			style += {.Mono}
		}
		label: Maybe(shared.Label)
		if tight {
			label = common.literal_label(text, measurer, size, room, style)
		}
		description: Maybe(shared.Label)
		if desc, ok := node.description.?; tight && ok && desc != "" {
			description = common.literal_label(shared.decode_entities(desc), measurer, size, room, {.Italic})
		}
		width: f64
		if l, ok := label.?; ok {
			width = l.width
		} else {
			width = shared.measure(measurer, text, size, style)
		}
		if label_x + width > label_right {
			label_right = label_x + width
		}
		highlighted := false
		if css, ok := node.css_class.?; ok && has_highlight(css) {
			highlighted = true
		}
		if highlighted {
			any_highlight = true
		}
		label_height: f64 = 0
		if l, ok := label.?; ok {
			label_height = l.height
		}
		description_height: f64 = 0
		if l, ok := description.?; ok {
			description_height = l.height
		}
		height := tight ? layout.js_max(row_height, label_height + description_height + 2 * padding_y) : row_height
		cy := rows_height + (tight ? padding_y + layout.js_max(icon_size, label_height) / 2 : height / 2)
		row := new(Row)
		row^ = {
			node        = node,
			x           = x,
			cy          = cy,
			icon        = get_node_icon(node, icons),
			text        = text,
			label_x     = label_x,
			highlighted = highlighted,
			label       = label,
			description = description,
			top         = rows_height,
			height      = height,
		}
		rows_height += height
		append(&rows, row)
		row_of[node] = row
		push(&pending, node.children[:], depth + 1, icons)
	}

	desc_x := label_right + DESC_GAP
	width := label_right
	for row in rows {
		description, ok := row.node.description.?
		if !ok || description == "" {
			continue
		}
		w: f64
		if l, has := row.description.?; has {
			w = l.width
		} else {
			w = shared.measure(measurer, shared.decode_entities(description), size, {.Italic})
		}
		width = layout.js_max(width, (tight ? row.label_x : desc_x) + w)
	}
	width = layout.js_max(width, title.width)
	inset := pad + (any_highlight ? HIGHLIGHT_OVERHANG : 0)
	top := pad + title_height
	total_width := math.ceil(width + 2 * inset)
	total_height := math.ceil(top + rows_height + pad)

	guides := strings.builder_make()
	for row in rows {
		children := row.node.children
		if len(children) == 0 {
			continue
		}
		gx := inset + row.x + GUIDE_INSET
		tick := layout.js_max(gx, inset + row.x + step - padding_x)
		last := top + row_of[children[len(children) - 1]].cy
		r := layout.js_min(ELBOW, tick - gx)
		strings.write_string(&guides, `<path d="M`)
		strings.write_string(&guides, shared.num(gx))
		strings.write_byte(&guides, ',')
		strings.write_string(&guides, shared.num(top + row.top + row.height - 2))
		strings.write_byte(&guides, 'V')
		strings.write_string(&guides, shared.num(last - r))
		if r > 0 {
			strings.write_byte(&guides, 'Q')
			strings.write_string(&guides, shared.num(gx))
			strings.write_byte(&guides, ',')
			strings.write_string(&guides, shared.num(last))
			strings.write_byte(&guides, ' ')
			strings.write_string(&guides, shared.num(gx + r))
			strings.write_byte(&guides, ',')
			strings.write_string(&guides, shared.num(last))
			strings.write_byte(&guides, 'H')
			strings.write_string(&guides, shared.num(tick))
		}
		for i := 0; i < len(children) - 1 && tick > gx; i += 1 {
			strings.write_byte(&guides, 'M')
			strings.write_string(&guides, shared.num(gx))
			strings.write_byte(&guides, ',')
			strings.write_string(&guides, shared.num(top + row_of[children[i]].cy))
			strings.write_byte(&guides, 'H')
			strings.write_string(&guides, shared.num(tick))
		}
		strings.write_string(&guides, `"/>`)
	}

	baseline := size * 0.35
	body := strings.builder_make()
	for row in rows {
		node := row.node
		cy := top + row.cy
		directory := node.node_type == .Directory
		inner := strings.builder_make()
		if row.highlighted {
			x := inset + row.x - HIGHLIGHT_OVERHANG
			strings.write_string(&inner, `<rect class="diagram-tree-highlight" x="`)
			strings.write_string(&inner, shared.num(x))
			strings.write_string(&inner, `" y="`)
			strings.write_string(&inner, shared.num(top + row.top + 1))
			strings.write_string(&inner, `" width="`)
			strings.write_string(&inner, shared.num(total_width - inset + HIGHLIGHT_OVERHANG - x))
			strings.write_string(&inner, `" height="`)
			strings.write_string(&inner, shared.num(row.height - 2))
			strings.write_string(&inner, `" fill="var(--_c)" fill-opacity="0.14"`)
			strings.write_string(&inner, shared.ROUNDED)
			strings.write_string(&inner, "/>")
		}
		if icon, ok := row.icon.?; ok {
			name := strings.has_prefix(icon, BUILTIN_PACK + ":") ? icon[len(BUILTIN_PACK) + 1:] : ""
			outline, found := glyph(name)
			if !found {
				outline, _ = glyph(directory ? "folder" : "file")
			}
			drawn := ""
			resolved := false
			if resolver, has := options.icons.?; has {
				drawn, resolved = resolver.resolve(resolver.data, shared.usv(icon))
			}
			if !resolved {
				drawn = strings.concatenate({`<path d="`, outline, `" stroke="var(--_m)" stroke-width="1.5"/>`})
			}
			strings.write_string(&inner, `<svg class="diagram-icon" data-icon="`)
			strings.write_string(&inner, shared.esc_text(icon))
			strings.write_string(&inner, `" x="`)
			strings.write_string(&inner, shared.num(inset + row.x))
			strings.write_string(&inner, `" y="`)
			strings.write_string(&inner, shared.num(cy - icon_size / 2))
			strings.write_string(&inner, `" width="`)
			strings.write_string(&inner, shared.num(icon_size))
			strings.write_string(&inner, `" height="`)
			strings.write_string(&inner, shared.num(icon_size))
			strings.write_string(
				&inner,
				`" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">`,
			)
			strings.write_string(&inner, drawn)
			strings.write_string(&inner, "</svg>")
		}
		weight := directory ? ` font-weight="var(--_hw)"` : ""
		label_height: f64 = 0
		if label, ok := row.label.?; ok {
			label_height = label.height
			strings.write_string(
				&inner,
				common.left_label_svg(label, inset + row.label_x, top + row.top + padding_y, strings.concatenate({` class="diagram-label"`, weight, family})),
			)
		} else if row.text != "" {
			strings.write_string(&inner, `<text class="diagram-label" x="`)
			strings.write_string(&inner, shared.num(inset + row.label_x))
			strings.write_string(&inner, `" y="`)
			strings.write_string(&inner, shared.num(cy + baseline))
			strings.write_string(&inner, `"`)
			strings.write_string(&inner, weight)
			strings.write_string(&inner, family)
			strings.write_string(&inner, ` xml:space="preserve">`)
			strings.write_string(&inner, shared.esc(row.text))
			strings.write_string(&inner, "</text>")
		}
		if description, ok := row.description.?; ok {
			strings.write_string(
				&inner,
				common.left_label_svg(
					description,
					inset + row.label_x,
					top + row.top + padding_y + label_height,
					` class="diagram-tree-description" font-style="italic" fill="var(--_m)"`,
				),
			)
		} else if desc, has := node.description.?; has && desc != "" {
			strings.write_string(&inner, `<text class="diagram-tree-description" x="`)
			strings.write_string(&inner, shared.num(inset + desc_x))
			strings.write_string(&inner, `" y="`)
			strings.write_string(&inner, shared.num(cy + baseline))
			strings.write_string(&inner, `" font-style="italic" fill="var(--_m)" xml:space="preserve">`)
			strings.write_string(&inner, shared.esc(shared.decode_entities(desc)))
			strings.write_string(&inner, "</text>")
		}
		strings.write_string(&body, `<g class="diagram-node diagram-tree-`)
		strings.write_string(&body, directory ? "dir" : "file")
		strings.write_string(&body, shared.class_names(node.css_class.? or_else ""))
		strings.write_string(&body, `" data-id="`)
		strings.write_string(&body, shared.esc_text(node.name))
		strings.write_string(&body, `">`)
		strings.write_string(&body, strings.to_string(inner))
		strings.write_string(&body, "</g>")
	}

	guide_text := strings.to_string(guides)
	content := strings.concatenate(
		{
			shared.label_svg(title, total_width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
			guide_text != "" \
			? strings.concatenate(
				{`<g class="diagram-tree-guides" fill="none" stroke="var(--_b)" stroke-width="`, shared.num(line_thickness), `">`, guide_text, "</g>"},
			) \
			: "",
			strings.to_string(body),
		},
	)

	return {
		svg = shared.svg_document(
			"treeView",
			total_width,
			total_height,
			size,
			options,
			{acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""},
			content,
		),
		width = total_width,
		height = total_height,
	}
}
