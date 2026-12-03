// Port of src/diagrams/c4/render.ts.
package diagram_c4

import "core:math"
import "core:strings"
import common "../common"
import shared "../../shared"
import layout "../../layout"

@(private = "file")
PAIR_SHIFT :: 7
@(private = "file")
NARROW_GAP :: 36
@(private = "file")
WIDEN :: 24
@(private = "file")
MAX_OFFSET :: 2000
// A label may cover this much of a shape's edge, where there is no text.
@(private = "file")
EDGE :: 8
// Places along a relation to try for its label, nearest the middle first.
@(private = "file")
SLIDE := [?]f64{0.5, 0.4, 0.6, 0.3, 0.7, 0.2, 0.8}
// Above this many box comparisons, labels stay at the middle and lines are not steered around shapes.
@(private = "file")
CARE_BUDGET :: 2000000

@(private = "file")
user_style :: proc(fill: Maybe(string), stroke: Maybe(string), color: Maybe(string)) -> shared.Resolved_Style {
	declarations := make([dynamic]string)
	if f, ok := fill.?; ok && f != "" {
		append(&declarations, strings.concatenate({"fill:", f}))
	}
	if s, ok := stroke.?; ok && s != "" {
		append(&declarations, strings.concatenate({"stroke:", s}))
	}
	if c, ok := color.?; ok && c != "" {
		append(&declarations, strings.concatenate({"color:", c}))
	}
	return shared.resolve_style(declarations[:])
}

// url.replace(/ﬂ°°?/g, '#').replace(/¶ß/g, ';')
@(private = "file")
restore_codes :: proc(url: string) -> string {
	b := strings.builder_make()
	i := 0
	for i < len(url) {
		if strings.has_prefix(url[i:], "ﬂ°") {
			strings.write_byte(&b, '#')
			i += len("ﬂ°")
			if strings.has_prefix(url[i:], "°") {
				i += len("°")
			}
			continue
		}
		strings.write_byte(&b, url[i])
		i += 1
	}
	out, _ := strings.replace_all(strings.to_string(b), "¶ß", ";")
	return out
}

@(private = "file")
link :: proc(body: string, url: Maybe(string), id: string, links: ^[dynamic]shared.Link_Info, options: shared.Render_Options) -> string {
	u, ok := url.?
	if !ok || u == "" {
		return body
	}
	// Entity encoding has hidden any `#name;` in the address. Put it back, so that the check sees what a browser would.
	return shared.linked(body, shared.sanitize_url(strings.contains(u, "¶ß") ? restore_codes(u) : u), id, links, options)
}

// What the upstream's closure passes to `draw`.
@(private = "file")
Draw_Args :: struct {
	db:      ^C4_Db,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_c4 :: proc(db: ^C4_Db, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	tightened :: proc(data: rawptr, tight: bool) -> (shared.Rendered, ^shared.Error) {
		a := (^Draw_Args)(data)
		if !tight {
			best, _, err := draw(a.db, a.config, a.options, false)
			return best, err
		}
		best, squeezed, err := draw(a.db, a.config, a.options, true, NARROW_GAP)
		if err != nil {
			return {}, err
		}
		for gap := NARROW_GAP + WIDEN; squeezed > 0 && gap <= NARROW_GAP + 3 * WIDEN; gap += WIDEN {
			wider, left, wider_err := draw(a.db, a.config, a.options, true, f64(gap))
			if wider_err != nil {
				return {}, wider_err
			}
			if left < squeezed {
				best, squeezed = wider, left
			}
		}
		return best, nil
	}
	args := Draw_Args{db, config, options}
	return common.tighten(options, tightened, &args)
}

// The upstream's `covered` closure: the area of the rectangle that the boxes of `taken` cover.
@(private = "file")
covered :: proc(taken: []f64, x0, y0, x1, y1: f64) -> f64 {
	area: f64 = 0
	for i := 0; i < len(taken); i += 4 {
		w := layout.js_min(x1, taken[i + 2]) - layout.js_max(x0, taken[i])
		if w <= 0 {
			continue
		}
		h := layout.js_min(y1, taken[i + 3]) - layout.js_max(y0, taken[i + 1])
		if h > 0 {
			area += w * h
		}
	}
	return area
}

@(private = "file")
offset :: proc(value: Maybe(f64)) -> f64 {
	v, ok := value.?
	// NaN and 0 are false.
	return ok && v == v && v != 0 ? layout.js_max(-MAX_OFFSET, layout.js_min(MAX_OFFSET, v)) : 0
}

// The upstream's `grow` closure: the bounds of the drawing.
@(private = "file")
Bounds :: struct {
	min_x, min_y, max_x, max_y: f64,
}

@(private = "file")
grow :: proc(b: ^Bounds, x0, y0, x1, y1: f64) {
	b.min_x = layout.js_min(b.min_x, x0)
	b.min_y = layout.js_min(b.min_y, y0)
	b.max_x = layout.js_max(b.max_x, x1)
	b.max_y = layout.js_max(b.max_y, y1)
}

@(private = "file")
draw :: proc(
	db: ^C4_Db,
	_config: shared.Config,
	options: shared.Render_Options,
	tight: bool,
	gap: f64 = NARROW_GAP,
) -> (
	rendered: shared.Rendered,
	squeezed: int,
	err: ^shared.Error,
) {
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.8125)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	links := make([dynamic]shared.Link_Info)
	room: Maybe(f64)
	if tight {
		room = layout.js_max(80, (options.max_width.? or_else 320) - 2 * pad)
	}
	laid := layout_c4(db, measurer, size, small, room, gap)
	order, boxes := laid.order, laid.boxes
	root := order[0]

	bounds := Bounds{0, 0, root.w, root.h}

	ends := make([dynamic]^Box)
	pairs := make(map[^Box]map[^Box]bool)
	for rel in db.rels {
		from := rel.from_attr != nil ? nil : get_c4_shape(db, rel.from)
		to := rel.to_attr != nil ? nil : get_c4_shape(db, rel.to)
		a := from != nil ? boxes[from] : nil
		b := to != nil ? boxes[to] : nil
		if a == nil || b == nil {
			return {}, 0, shared.new_error(
				strings.concatenate({`C4 rel "`, rel.from, `" -> "`, rel.to, `" references an unknown shape or boundary`}),
				.Semantic,
				{type = "c4"},
			)
		}
		append(&ends, a, b)
		if a not_in pairs {
			pairs[a] = make(map[^Box]bool)
		}
		targets := &pairs[a]
		targets^[b] = true
	}

	// What a relation's label should not cover: shapes, arrowheads, boundary headings, and the labels placed before it.
	nodes := make([dynamic]^Box)
	taken := make([dynamic]f64)
	for group in order {
		for node in group.nodes {
			append(&nodes, &node.box)
			append(&taken, node.x + EDGE, node.y + EDGE, node.x + node.w - EDGE, node.y + node.h - EDGE)
		}
	}
	rel_count := f64(len(db.rels))
	careful := rel_count * (f64(len(nodes)) + f64(len(order)) + 3 * rel_count) <= CARE_BUDGET

	// Every line is drawn before any label is placed, so that labels can keep off the arrowheads.
	casings := strings.builder_make()
	edges_out := strings.builder_make()
	trim := shared.marker_trim("arrow_point")
	fills := make([dynamic]shared.Fill)
	for group in order {
		if group == root {
			continue
		}
		shape := user_style(group.boundary.bg_color, nil, nil).shape
		if shared.paints(shape) {
			append(&fills, shared.Fill{box = {group.x, group.y, group.x + group.w, group.y + group.h}, shape = shape})
		}
	}
	lanes := lanes_make()
	for group in order {
		if group != root {
			lanes_frame(lanes, &group.box)
		}
	}
	routes := make([]Route, len(db.rels))
	for rel, index in db.rels {
		a := ends[index * 2]
		b := ends[index * 2 + 1]
		style := user_style(nil, rel.line_color, nil)
		start_arrow := rel.type == "birel" || rel.type == "rel_b"
		end_arrow := rel.type != "rel_b"
		reverse := false
		if a != b {
			if back, ok := pairs[b]; ok {
				reverse = back[a]
			}
		}
		r := route(a, b, reverse ? PAIR_SHIFT : 0, careful, nodes[:], lanes, start_arrow ? trim : 0, end_arrow ? trim : 0)
		grow(&bounds, layout.js_min(r.x0, r.x1), layout.js_min(r.y0, r.y1), layout.js_max(r.x0, r.x1), layout.js_max(r.y0, r.y1))
		if start_arrow && careful {
			append(&taken, r.sx - shared.ARROW, r.sy - shared.ARROW, r.sx + shared.ARROW, r.sy + shared.ARROW)
		}
		if end_arrow && careful {
			append(&taken, r.ex - shared.ARROW, r.ey - shared.ARROW, r.ex + shared.ARROW, r.ey + shared.ARROW)
		}
		tips := [4]f64{r.sx, r.sy, r.ex, r.ey}
		over_value, over_known := shared.over_fills(r.d, tips[:], fills[:], style.line).?
		over := over_known ? over_value : ""
		color := over
		if color == "" {
			stroke, has_stroke := style.stroke.?
			color = has_stroke && stroke != "" ? shared.esc(stroke) : "var(--_l)"
		}
		path := shared.Edge_Path {
			d   = r.d,
			sx  = r.sx,
			sy  = r.sy,
			sdx = r.sdx,
			sdy = r.sdy,
			ex  = r.ex,
			ey  = r.ey,
			edx = r.edx,
			edy = r.edy,
		}
		if over_known && over_value == "" {
			strings.write_string(&casings, shared.edge_casing(path, start_arrow ? "arrow_point" : "none", end_arrow ? "arrow_point" : "none", style.line))
		}
		strings.write_string(&edges_out, `<g class="diagram-edge" data-id="`)
		strings.write_string(&edges_out, shared.esc_text(strings.concatenate({rel.from, "-", rel.to})))
		strings.write_string(&edges_out, `"`)
		if over != "" {
			strings.write_string(&edges_out, ` stroke="`)
			strings.write_string(&edges_out, over)
			strings.write_string(&edges_out, `"`)
		}
		strings.write_string(&edges_out, style.line)
		strings.write_string(&edges_out, `><path d="`)
		strings.write_string(&edges_out, r.d)
		strings.write_string(&edges_out, `"/>`)
		if start_arrow {
			strings.write_string(&edges_out, shared.marker("arrow_point", r.sx, r.sy, r.sdx, r.sdy, color))
		}
		if end_arrow {
			strings.write_string(&edges_out, shared.marker("arrow_point", r.ex, r.ey, r.edx, r.edy, color))
		}
		strings.write_string(&edges_out, "</g>")
		routes[index] = r
	}

	// A boundary's heading goes at the left, the middle or the right of its top edge: the first of them no line crosses.
	for group in order {
		if !careful || group.head_w == 0 {
			continue
		}
		top := group.y + HEAD_TOP
		bottom := group.y + group.head - LANE
		fewest := math.INF_F64
		places := [3]f64{HEAD_LEFT, (group.w - group.head_w) / 2, group.w - HEAD_LEFT - group.head_w}
		for x in places {
			count: f64 = 0
			for r in routes {
				if crosses(r.points, group.x + x - 4, top, group.x + x + group.head_w + 4, bottom) {
					count += 1
				}
			}
			if count < fewest {
				fewest = count
				group.head_x = x
			}
			if count == 0 {
				break
			}
		}
		append(&taken, group.x + group.head_x - 4, top, group.x + group.head_x + group.head_w + 4, bottom)
	}

	labels_out := strings.builder_make()
	for rel, index in db.rels {
		r := routes[index]
		id := strings.concatenate({rel.from, "-", rel.to})
		style := user_style(nil, nil, rel.text_color)
		c4_type, _ := db.c4_type.?
		text := strings.concatenate({c4_type == "C4Dynamic" ? strings.concatenate({shared.js_int(index + 1), ": "}) : "", rel.label})
		label := shared.layout_label(text, false, measurer, small, r.room)
		techn, has_techn := rel.techn.?
		techn_label := shared.layout_label(
			has_techn && techn != "" ? strings.concatenate({"[", techn, "]"}) : "",
			false,
			measurer,
			small,
			r.room,
			{.Italic},
		)
		lw := layout.js_max(label.width, techn_label.width) + LABEL_PAD
		lh := label.height + techn_label.height
		if lh == 0 {
			continue
		}

		// The label sits on the line, or just beside it when another relation runs the opposite way.
		beside := abs(r.nx) * (lw / 2) + abs(r.ny) * (lh / 2) + 2
		aside := r.lean != 0 && r.lean == r.lean ? layout.js_max(0, layout.js_min(r.lean, beside - 14)) : beside
		// Manual offsets are tuned to the original spacing. Reposition compact labels beside
		// their routed arrows so an offset cannot leave them floating outside a boundary.
		dx := r.nx * aside + (tight ? 0 : offset(rel.offset_x))
		dy := r.ny * aside + (tight ? 0 : offset(rel.offset_y))
		at: f64 = 0.5
		if careful {
			// Slide along the line to the spot that covers least. Offsets from the diagram are kept unless a spot
			// on the line itself covers less than any they lead to: they are often tuned for Mermaid's spacing.
			least := math.INF_F64
			moved := dx != r.nx * aside || dy != r.ny * aside
			for pass := 0; pass < (moved ? 2 : 1) && least > 0; pass += 1 {
				px := pass != 0 ? r.nx * aside : dx
				py := pass != 0 ? r.ny * aside : dy
				for t in SLIDE {
					cx := r.x0 + (r.x1 - r.x0) * t + px
					cy := r.y0 + (r.y1 - r.y0) * t + py
					area := covered(taken[:], cx - lw / 2, cy - lh / 2, cx + lw / 2, cy + lh / 2)
					if area < least {
						least = area
						at = t
						dx = px
						dy = py
					}
					if area == 0 {
						break
					}
				}
			}
		}
		cx := r.x0 + (r.x1 - r.x0) * at + dx
		top := r.y0 + (r.y1 - r.y0) * at + dy - lh / 2
		if careful {
			append(&taken, cx - lw / 2, top, cx + lw / 2, top + lh)
		}
		grow(&bounds, cx - lw / 2, top, cx + lw / 2, top + lh)
		strings.write_string(&labels_out, `<g class="diagram-edge-label" data-id="`)
		strings.write_string(&labels_out, shared.esc_text(id))
		strings.write_string(&labels_out, `">`)
		if descr, ok := rel.descr.?; ok && descr != "" {
			strings.write_string(&labels_out, "<title>")
			strings.write_string(&labels_out, shared.esc_text(descr))
			strings.write_string(&labels_out, "</title>")
		}
		strings.write_string(
			&labels_out,
			strings.concatenate(
				{
					`<rect x="`,
					shared.num(cx - lw / 2),
					`" y="`,
					shared.num(top),
					`" width="`,
					shared.num(lw),
					`" height="`,
					shared.num(lh),
					`" rx="3" fill="var(--_bg)"/>`,
				},
			),
		)
		strings.write_string(
			&labels_out,
			link(
				strings.concatenate(
					{
						shared.label_svg(label, cx, top + label.height / 2, style.text),
						shared.label_svg(
							techn_label,
							cx,
							top + label.height + techn_label.height / 2,
							strings.concatenate({` class="diagram-c4-techn" fill="var(--_m)"`, style.text}),
						),
					},
				),
				rel.link,
				id,
				&links,
				options,
			),
		)
		strings.write_string(&labels_out, "</g>")
	}

	clusters := strings.builder_make()
	nodes_out := strings.builder_make()
	small_text := shared.js_number(small)
	for group in order {
		if group != root {
			boundary := group.boundary
			style := user_style(boundary.bg_color, boundary.border_color, boundary.font_color)
			x := group.x + group.head_x
			y := group.y + HEAD_TOP
			color := strings.concatenate({shared.ink_fill(style), style.text})
			muted := strings.concatenate({shared.ink_fill(style, "var(--_m)"), style.text})
			text := common.left_label_svg(
				group.labels[0],
				x,
				y,
				strings.concatenate({` class="diagram-cluster-label" font-weight="var(--_hw)"`, color}),
			)
			y += group.labels[0].height
			text = strings.concatenate(
				{text, common.left_label_svg(group.labels[1], x, y, strings.concatenate({` class="diagram-c4-type" font-size="`, small_text, `"`, muted}))},
			)
			y += group.labels[1].height
			text = strings.concatenate(
				{text, common.left_label_svg(group.labels[2], x, y, strings.concatenate({` class="diagram-c4-descr" font-size="`, small_text, `"`, muted}))},
			)
			_, is_node := boundary.node_type.?
			strings.write_string(
				&clusters,
				strings.concatenate(
					{
						`<g class="diagram-cluster diagram-c4-`,
						is_node ? "node" : "boundary",
						`" data-id="`,
						shared.esc_text(boundary.alias),
						`"><rect x="`,
						shared.num(group.x),
						`" y="`,
						shared.num(group.y),
						`" width="`,
						shared.num(group.w),
						`" height="`,
						shared.num(group.h),
						`" fill="none" stroke="var(--_b)"`,
						is_node ? "" : ` stroke-dasharray="6 4"`,
						shared.rounded(style.shape),
						"/>",
						link(text, boundary.link, boundary.alias, &links, options),
						"</g>",
					},
				),
			)
		}
		for node in group.nodes {
			shape := node.shape
			external := strings.has_prefix(shape.kind, "external")
			style := user_style(shape.bg_color, shape.border_color, shape.font_color)
			stroke := strings.concatenate({` stroke="var(--_b)"`, external ? ` stroke-dasharray="4 3"` : ""})
			w, h, form := node.w, node.h, node.form
			labels := &node.labels
			dx: f64 = form == "h-cyl" ? -queue_rx(h) / 2 : 0
			dy: f64 = form == "person" ? HEAD / 2 : form == "cyl" ? cyl_ry(w) / 2 : 0
			color := strings.concatenate({shared.ink_fill(style), style.text})
			muted := strings.concatenate({shared.ink_fill(style, "var(--_m)"), style.text})
			y := dy - node.text_h / 2
			text := shared.label_svg(
				labels[0],
				dx,
				y + labels[0].height / 2,
				strings.concatenate({` class="diagram-c4-type" font-size="`, shared.js_number(small - 1), `"`, muted}),
			)
			y += labels[0].height
			text = strings.concatenate(
				{text, shared.label_svg(labels[1], dx, y + labels[1].height / 2, strings.concatenate({` class="diagram-label" font-weight="var(--_hw)"`, color}))},
			)
			y += labels[1].height
			text = strings.concatenate(
				{
					text,
					shared.label_svg(
						labels[2],
						dx,
						y + labels[2].height / 2,
						strings.concatenate({` class="diagram-c4-techn" font-size="`, small_text, `"`, muted}),
					),
				},
			)
			y += labels[2].height + 4
			text = strings.concatenate(
				{
					text,
					shared.label_svg(
						labels[3],
						dx,
						y + labels[3].height / 2,
						strings.concatenate({` class="diagram-c4-descr" font-size="`, small_text, `"`, color}),
					),
				},
			)
			strings.write_string(
				&nodes_out,
				strings.concatenate(
					{
						`<g class="diagram-node diagram-shape-`,
						form,
						" diagram-c4-",
						shape.kind,
						external ? " diagram-c4-external" : "",
						`" data-id="`,
						shared.esc_text(shape.alias),
						`" transform="translate(`,
						shared.num(node.x + w / 2),
						",",
						shared.num(node.y + h / 2),
						`)">`,
						link(
							strings.concatenate(
								{
									shared.draw_shape(
										form,
										w,
										h,
										strings.concatenate({` fill="var(`, external ? "--_bg" : "--_s", `)"`, stroke, style.shape}),
										strings.concatenate({stroke, style.line}),
									),
									text,
								},
							),
							shape.link,
							shape.alias,
							&links,
							options,
						),
						"</g>",
					},
				),
			)
		}
	}

	title := shared.layout_label(db.title.? or_else "", false, measurer, size, tight ? common.title_room(options) : 4000, {.Bold})
	title_height := title.height > 0 ? title.height + 12 : 0
	inner := layout.js_max(bounds.max_x - bounds.min_x, title.width)
	width := math.ceil(inner + 2 * pad)
	height := math.ceil(bounds.max_y - bounds.min_y + title_height + 2 * pad)
	ox := pad - bounds.min_x + (inner - (bounds.max_x - bounds.min_x)) / 2
	oy := pad + title_height - bounds.min_y

	clusters_text := strings.to_string(clusters)
	edges_text := strings.to_string(edges_out)
	nodes_text := strings.to_string(nodes_out)
	labels_text := strings.to_string(labels_out)
	svg := shared.svg_document(
		"c4",
		width,
		height,
		size,
		options,
		{acc_title = db.acc_title.? or_else "", acc_descr = db.acc_descr.? or_else ""},
		strings.concatenate(
			{
				shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
				`<g transform="translate(`,
				shared.num(ox),
				",",
				shared.num(oy),
				`)">`,
				clusters_text != "" ? strings.concatenate({`<g class="diagram-clusters">`, clusters_text, "</g>"}) : "",
				shared.casings_svg(strings.to_string(casings)),
				edges_text != "" ? strings.concatenate({`<g class="diagram-edges" fill="none" stroke="var(--_l)" stroke-linecap="round">`, edges_text, "</g>"}) : "",
				nodes_text != "" ? strings.concatenate({`<g class="diagram-nodes">`, nodes_text, "</g>"}) : "",
				labels_text != "" ? strings.concatenate({`<g class="diagram-edge-labels" font-size="`, small_text, `">`, labels_text, "</g>"}) : "",
				"</g>",
			},
		),
	)
	return {svg, width, height, links[:]}, lanes.squeezed, nil
}
