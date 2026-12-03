// Port of src/diagrams/venn/render.ts.
package diagram_venn

import "core:math"
import "core:slice"
import "core:strings"
import layout "../../layout"
import shared "../../shared"

@(private = "file")
RADIUS :: 100
@(private = "file")
MAX_GROWTH :: 1.6
// The upstream's `NO_STYLE`, `resolveStyle([])`: the zero value.
@(private = "file")
NO_STYLE :: shared.Resolved_Style{}

@(private = "file")
Line :: struct {
	id:    Maybe(string),
	raw:   string,
	size:  f64,
	base:  shared.Style,
	label: shared.Label,
}

@(private = "file")
Region :: struct {
	sets:   []string,
	inside: []int,
	spot:   Spot,
	// What is written in the region: its label first, then its texts. The id is that of a text.
	lines:  [dynamic]Line,
	style:  shared.Resolved_Style,
	// Whether its text is written across other circles.
	across: bool,
}

// One key for a list of set ids. Ids may hold any character, so they are not simply joined.
@(private = "file")
key_of :: proc(ids: []string) -> string {
	if len(ids) == 1 {
		return ids[0]
	}
	b := strings.builder_make()
	strings.write_byte(&b, '[')
	for id, i in ids {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_string(&b, shared.json_quote(id))
	}
	strings.write_byte(&b, ']')
	return strings.to_string(b)
}

// The merged styles: a `Map` of `Map`s, each with its keys in order.
@(private = "file")
Styles :: shared.Ordered(string, ^[dynamic][2]string)

@(private = "file")
style_of :: proc(styles: ^Styles, key: string) -> shared.Resolved_Style {
	declared, ok := shared.ordered_get(styles, key)
	if !ok {
		return NO_STYLE
	}
	list := make([dynamic]string)
	for entry in declared {
		append(&list, strings.concatenate({entry[0], ":", entry[1]}))
	}
	return shared.resolve_style(list[:])
}

render_venn :: proc(model: ^Venn_Db, _config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.875)
	tiny := shared.js_round(size * 0.8125)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8

	circles, layout_err := layout_circles(model.subsets[:])
	if layout_err != nil {
		return {}, layout_err
	}
	index := make(map[string]int)
	for c, i in circles {
		index[c.id] = i
	}

	// Styles for the same targets add up, later declarations winning.
	styles: Styles
	for s in model.styles {
		key := key_of(s.targets)
		merged, ok := shared.ordered_get(&styles, key)
		if !ok {
			merged = new([dynamic][2]string)
			shared.ordered_set(&styles, key, merged)
		}
		for entry in s.styles {
			found := false
			for &m in merged {
				if m[0] == entry[0] {
					m[1] = entry[1]
					found = true
					break
				}
			}
			if !found {
				append(merged, entry)
			}
		}
	}

	// Circles that touch each circle; only those can cut into a region of it.
	neighbors := make([][dynamic]int, len(circles))
	for a in 0 ..< len(circles) {
		for b in a + 1 ..< len(circles) {
			if layout.js_hypot(circles[a].x - circles[b].x, circles[a].y - circles[b].y) < circles[a].r + circles[b].r {
				append(&neighbors[a], b)
				append(&neighbors[b], a)
			}
		}
	}

	// One region for each set and each stated overlap; a later statement about the same sets replaces an earlier one.
	stated_keys := make([dynamic]string)
	stated := make(map[string]Venn_Subset)
	for subset in model.subsets {
		key := key_of(subset.sets)
		if !(key in stated) {
			append(&stated_keys, key)
		}
		stated[key] = subset
	}
	region_keys := make([dynamic]string)
	regions := make(map[string]^Region)
	for key in stated_keys {
		subset := stated[key]
		sets := make([dynamic]string)
		for id in subset.sets {
			if !slice.contains(sets[:], id) {
				append(&sets, id)
			}
		}
		inside := make([]int, len(sets))
		for id, i in sets {
			inside[i] = index[id]
		}
		smallest := inside[0]
		for i in inside {
			if circles[i].r < circles[smallest].r {
				smallest = i
			}
		}
		style := style_of(&styles, key)
		text: Maybe(string) = subset.label
		if text == nil && len(subset.sets) == 1 {
			text = subset.sets[0]
		}
		base: shared.Style
		if style.bold {
			base += {.Bold}
		}
		if style.italic {
			base += {.Italic}
		}
		others := make([dynamic]int)
		for i in neighbors[smallest] {
			found := false
			for j in inside {
				if j == i {
					found = true
					break
				}
			}
			if !found {
				append(&others, i)
			}
		}
		spot := find_spot(circles, inside, others[:])
		// A region that other circles cover, or all but cover, is written across them instead.
		across := len(others) > 0 && spot.margin < circles[smallest].r * 0.2
		if across {
			spot = find_spot(circles, inside, {})
		}
		region := new(Region)
		region^ = {
			sets   = sets[:],
			inside = inside,
			spot   = spot,
			style  = style,
			across = across,
		}
		if t, ok := text.?; ok && t != "" {
			font_size := len(sets) == 1 ? size : small
			append(&region.lines, Line{id = nil, raw = t, size = font_size, base = base, label = shared.layout_label(t, false, measurer, font_size, 4000, base)})
		}
		if !(key in regions) {
			append(&region_keys, key)
		}
		regions[key] = region
	}
	for node in model.text_nodes {
		raw := node.label.? or_else node.id
		if region, ok := regions[key_of(node.sets)]; ok {
			append(&region.lines, Line{id = node.id, raw = raw, size = tiny, base = {}, label = shared.layout_label(raw, false, measurer, tiny, 4000)})
		}
	}

	// Lengths so far are in units of the layout. The scale gives the largest circle a set radius,
	// and grows, within limits, until every region holds what is written in it.
	largest: f64 = 0
	for c in circles {
		if c.r > largest {
			largest = c.r
		}
	}
	scale: f64 = largest > 0 ? RADIUS / largest : 1
	growth: f64 = 1
	for key in region_keys {
		region := regions[key]
		if region.spot.margin <= 0 {
			continue
		}
		width: f64 = 0
		height: f64 = 0
		for line in region.lines {
			width = layout.js_max(width, line.label.width)
			height += line.label.height
		}
		need := layout.js_hypot(width, height) / 2 + 4
		growth = layout.js_max(growth, layout.js_min(need / (region.spot.margin * scale), MAX_GROWTH))
	}
	scale *= growth

	// What is still too wide for its region is wrapped to it.
	for key in region_keys {
		region := regions[key]
		room := layout.js_max(region.spot.margin * scale * 1.8, 72)
		for &line in region.lines {
			if line.label.width > room {
				line.label = shared.layout_label(line.raw, false, measurer, line.size, room, line.base)
			}
		}
	}

	min_x := math.INF_F64
	min_y := math.INF_F64
	max_x := math.inf_f64(-1)
	max_y := math.inf_f64(-1)
	for c in circles {
		min_x = layout.js_min(min_x, (c.x - c.r) * scale)
		min_y = layout.js_min(min_y, (c.y - c.r) * scale)
		max_x = layout.js_max(max_x, (c.x + c.r) * scale)
		max_y = layout.js_max(max_y, (c.y + c.r) * scale)
	}
	for key in region_keys {
		region := regions[key]
		wide: f64 = 0
		tall: f64 = 0
		for line in region.lines {
			wide = layout.js_max(wide, line.label.width)
			tall += line.label.height
		}
		min_x = layout.js_min(min_x, region.spot.x * scale - wide / 2)
		max_x = layout.js_max(max_x, region.spot.x * scale + wide / 2)
		min_y = layout.js_min(min_y, region.spot.y * scale - tall / 2)
		max_y = layout.js_max(max_y, region.spot.y * scale + tall / 2)
	}
	if len(circles) == 0 {
		min_x, min_y, max_x, max_y = 0, 0, 0, 0
	}

	title_text := ""
	if t, ok := model.title.?; ok && t != "" {
		title_text = normalize_text(t)
	}
	title := shared.layout_label(title_text, false, measurer, size, 4000, {.Bold})
	title_height := title.height > 0 ? title.height + 12 : 0
	inner := layout.js_max(max_x - min_x, title.width)
	ox := pad + (inner - (max_x - min_x)) / 2 - min_x
	oy := pad + title_height - min_y
	width := math.ceil(inner + 2 * pad)
	height := math.ceil(max_y - min_y + title_height + 2 * pad)
	placed := make([]Circle, len(circles))
	for c, i in circles {
		placed[i] = {id = c.id, x = c.x * scale + ox, y = c.y * scale + oy, r = c.r * scale}
	}

	sets := strings.builder_make()
	for c, i in placed {
		color := shared.series_color(i)
		style := NO_STYLE
		if region, ok := regions[c.id]; ok {
			style = region.style
		}
		strings.write_string(&sets, `<circle class="diagram-venn-set" data-id="`)
		strings.write_string(&sets, shared.esc_text(c.id))
		strings.write_string(&sets, `" cx="`)
		strings.write_string(&sets, shared.num(c.x))
		strings.write_string(&sets, `" cy="`)
		strings.write_string(&sets, shared.num(c.y))
		strings.write_string(&sets, `" r="`)
		strings.write_string(&sets, shared.num(c.r))
		strings.write_string(&sets, `" fill="`)
		strings.write_string(&sets, color)
		strings.write_string(&sets, `" fill-opacity="0.2" stroke="`)
		strings.write_string(&sets, color)
		strings.write_string(&sets, `"`)
		strings.write_string(&sets, style.shape)
		strings.write_string(&sets, "/>")
	}

	painted := make([dynamic]^Region)
	for key in region_keys {
		r := regions[key]
		if len(r.sets) > 1 && r.style.shape != "" {
			append(&painted, r)
		}
	}
	// The fill under a region's text is the last overlap drawn over all of it, or its own circle when the style sets an opacity.
	under :: proc(region: ^Region, painted: []^Region) -> string {
		if region.across {
			return ""
		}
		fill := len(region.sets) == 1 && shared.sets_property(region.style.shape, "fill-opacity") ? region.style.shape : ""
		for other in painted {
			every := true
			for id in other.sets {
				if !slice.contains(region.sets, id) {
					every = false
					break
				}
			}
			if every {
				fill = other.style.shape
			}
		}
		return fill
	}

	overlaps := strings.builder_make()
	labels := strings.builder_make()
	for key in region_keys {
		region := regions[key]
		id := shared.esc_text(strings.join(region.sets, "|"))
		// An overlap is only drawn when a style gives it a look of its own; otherwise the circles show it.
		if len(region.sets) > 1 && region.style.shape != "" {
			in_region := make([]Circle, len(region.inside))
			for i, k in region.inside {
				in_region[k] = placed[i]
			}
			d := region_path(in_region, shared.num)
			if d != "" {
				strings.write_string(&overlaps, `<path class="diagram-venn-overlap" data-id="`)
				strings.write_string(&overlaps, id)
				strings.write_string(&overlaps, `" d="`)
				strings.write_string(&overlaps, d)
				strings.write_string(&overlaps, `" fill="none"`)
				strings.write_string(&overlaps, region.style.shape)
				strings.write_string(&overlaps, "/>")
			}
		}
		total: f64 = 0
		for line in region.lines {
			total += line.label.height
		}
		if total == 0 {
			continue
		}
		x := region.spot.x * scale + ox
		y := region.spot.y * scale + oy - total / 2
		fill := under(region, painted[:])
		content := strings.builder_make()
		for line in region.lines {
			line_id, is_text := line.id.?
			own := is_text ? style_of(&styles, line_id).text : region.style.text
			color := shared.ink(fill, own)
			attrs: string
			if !is_text {
				font := line.size == size ? "" : strings.concatenate({` font-size="`, shared.js_number(line.size), `"`})
				fill_attr := ""
				if c, ok := color.?; ok && c != "" {
					fill_attr = strings.concatenate({` fill="`, c, `"`})
				}
				attrs = strings.concatenate({` class="diagram-label"`, font, fill_attr, own})
			} else {
				attrs = strings.concatenate(
					{
						` class="diagram-venn-text" data-id="`,
						shared.esc_text(line_id),
						`" font-size="`,
						shared.js_number(tiny),
						`" fill="`,
						color.? or_else "var(--_m)",
						`"`,
						own,
					},
				)
			}
			strings.write_string(&content, shared.label_svg(line.label, x, y + line.label.height / 2, attrs))
			y += line.label.height
		}
		strings.write_string(&labels, `<g class="diagram-venn-region" data-id="`)
		strings.write_string(&labels, id)
		strings.write_string(&labels, `">`)
		strings.write_string(&labels, strings.to_string(content))
		strings.write_string(&labels, "</g>")
	}

	overlaps_text := strings.to_string(overlaps)
	labels_text := strings.to_string(labels)
	svg := shared.svg_document(
		"venn",
		width,
		height,
		size,
		options,
		{},
		strings.concatenate(
			{
				shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
				`<g class="diagram-venn-sets">`,
				strings.to_string(sets),
				"</g>",
				overlaps_text != "" ? strings.concatenate({`<g class="diagram-venn-overlaps">`, overlaps_text, "</g>"}) : "",
				labels_text != "" ? strings.concatenate({`<g class="diagram-venn-labels">`, labels_text, "</g>"}) : "",
			},
		),
	)
	return {svg = svg, width = width, height = height, links = {}}, nil
}
