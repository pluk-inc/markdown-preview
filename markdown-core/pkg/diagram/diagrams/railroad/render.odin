// Port of src/diagrams/railroad/render.ts.
package diagram_railroad

import "core:math"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

@(private = "file")
Kind :: enum u8 {
	Terminal,
	NonTerminal,
	Special,
	Sequence,
	Choice,
	Bypass,
	Loop,
	Folded,
}

// A laid-out element. The track enters at the left edge and leaves at the right edge on one
// baseline, with `up` above it and `down` below it.
@(private = "file")
Box :: struct {
	kind:  Kind,
	width: f64,
	up:    f64,
	down:  f64,
	kids:  []^Box,
	// A leaf's text, or a loop's count.
	text:  string,
	// The name a non-terminal refers to.
	id:    string,
	// How far a bypass rises above the baseline, or a loop drops below it.
	reach: f64,
}

@(private = "file")
Metrics :: struct {
	measurer: shared.Text_Measurer,
	size:     f64,
	padding:  f64,
	height:   f64,
	// Space between elements in a sequence, and between stacked branches.
	gap:      f64,
	sep:      f64,
	arc:      f64,
}

@(private = "file")
LEAD :: 12
@(private = "file")
HEAD_GAP :: 6
@(private = "file")
RULE_GAP :: 18
@(private = "file")
COUNT_SIZE :: 12
@(private = "file")
ARROW :: 7

@(private = "file")
option :: proc(config: shared.Config, key: string, fallback: f64, max: f64) -> f64 {
	section, _ := shared.yaml_get(config, "railroad")
	railroad, _ := shared.yaml_record(section)
	value, _ := shared.yaml_get(railroad, key)
	n, ok := value.(f64)
	return ok && n >= 0 ? layout.js_min(n, max) : fallback
}

// const RE_CONTROL = /[\n\r\t]/g;
//
// Text is literal here: a terminal such as "<br>" or "*" is itself, not markup. Mermaid's `#35;`
// codes still stand for characters, and escapes that would be invisible are written out.
@(private = "file")
shown :: proc(text: string) -> string {
	s := text
	if strings.contains(text, shared.ENTITY_CLOSE) {
		s, _ = strings.replace_all(text, "&", "&amp;")
		s = shared.decode_entities(s)
	}
	if strings.index_any(s, "\n\r\t") < 0 {
		return s
	}
	b := strings.builder_make(0, len(s) + 8)
	for i in 0 ..< len(s) {
		switch s[i] {
		case '\n':
			strings.write_string(&b, `\n`)
		case '\r':
			strings.write_string(&b, `\r`)
		case '\t':
			strings.write_string(&b, `\t`)
		case:
			strings.write_byte(&b, s[i])
		}
	}
	return strings.to_string(b)
}

@(private = "file")
reverse :: proc(list: []$T, from: int) {
	for i, j := from, len(list) - 1; i < j; i, j = i + 1, j - 1 {
		list[i], list[j] = list[j], list[i]
	}
}

@(private = "file")
even :: proc(value: f64) -> f64 {
	return math.ceil(value / 2) * 2
}

@(private = "file")
box_of :: proc(box: Box) -> ^Box {
	out := new(Box)
	out^ = box
	return out
}

@(private = "file")
leaf :: proc(kind: Kind, text: string, id: string, style: shared.Style, m: ^Metrics) -> ^Box {
	half := m.height / 2
	width := layout.js_max(even(shared.measure(m.measurer, text, m.size, style) + 2 * m.padding), m.height)
	return box_of({kind = kind, width = width, up = half, down = half, text = text, id = id})
}

// `String(value)`, or ∞ for a count with no end.
@(private = "file")
count_text :: proc(value: f64) -> string {
	return math.is_inf(value) || math.is_nan(value) ? "∞" : shared.js_number(value)
}

@(private = "file")
count :: proc(min: f64, max: f64) -> string {
	if max == math.INF_F64 && min <= 1 {
		return ""
	}
	if min == max {
		return strings.concatenate({count_text(min), "×"})
	}
	if max == math.INF_F64 {
		return strings.concatenate({"≥", count_text(min), "×"})
	}
	return min == 0 ? strings.concatenate({"≤", count_text(max), "×"}) : strings.concatenate({count_text(min), "–", count_text(max), "×"})
}

// Where the next branch of a choice sits below the baseline, given the one above it.
@(private = "file")
below :: proc(offset: f64, above: ^Box, branch: ^Box, m: ^Metrics) -> f64 {
	return layout.js_max(offset + above.down + m.sep + branch.up, 2 * m.arc)
}

@(private = "file")
bypass :: proc(kid: ^Box, m: ^Metrics) -> ^Box {
	reach := layout.js_max(kid.up + m.sep, 2 * m.arc)
	kids := make([]^Box, 1)
	kids[0] = kid
	return box_of({kind = .Bypass, width = kid.width + 4 * m.arc, up = reach, down = kid.down, kids = kids, reach = reach})
}

// What the upstream's `build` closure reads.
@(private = "file")
Measure :: struct {
	budgets: map[^Railroad_Node]f64,
	m:       ^Metrics,
}

@(private = "file")
row_box :: proc(row: []^Box, width: f64) -> ^Box {
	up, down: f64
	for kid in row {
		up = layout.js_max(up, kid.up)
		down = layout.js_max(down, kid.down)
	}
	return box_of({kind = .Sequence, width = width, up = up, down = down, kids = row})
}

@(private = "file")
build :: proc(node: ^Railroad_Node, kids: []^Box, data: rawptr) -> ^Box {
	d := (^Measure)(data)
	m := d.m
	room, has_room := d.budgets[node]
	if !has_room {
		room = math.INF_F64
	}
	switch node.type {
	case .Terminal:
		text := shown(node.value)
		all_spaces := len(text) > 0
		for i in 0 ..< len(text) {
			if text[i] != ' ' {
				all_spaces = false
				break
			}
		}
		return leaf(.Terminal, all_spaces ? strings.repeat("␣", len(text)) : text, "", {.Mono}, m)
	case .Nonterminal:
		return leaf(.NonTerminal, shown(node.name), node.name, {}, m)
	case .Special:
		return leaf(.Special, strings.concatenate({"? ", shown(node.text), " ?"}), "", {.Italic}, m)
	case .Sequence:
		width := f64(max(0, len(kids) - 1)) * m.gap
		up, down: f64
		for kid in kids {
			width += kid.width
			up = layout.js_max(up, kid.up)
			down = layout.js_max(down, kid.down)
		}
		sequence := box_of({kind = .Sequence, width = width, up = up, down = down, kids = kids})
		if width <= room || len(kids) < 2 {
			return sequence
		}
		rows := make([dynamic]^Box)
		row := make([dynamic]^Box)
		row_w: f64 = 0
		for kid in kids {
			if len(row) > 0 && row_w + m.gap + kid.width > layout.js_max(40, room - 6 * m.arc) {
				append(&rows, row_box(row[:], row_w))
				row = make([dynamic]^Box)
				row_w = 0
			}
			row_w += (len(row) > 0 ? m.gap : 0) + kid.width
			append(&row, kid)
		}
		append(&rows, row_box(row[:], row_w))
		if len(rows) < 2 {
			return sequence
		}
		folded_width, offset: f64
		for i in 0 ..< len(rows) {
			folded_width = layout.js_max(folded_width, rows[i].width)
			if i > 0 {
				offset += rows[i - 1].down + layout.js_max(m.sep, 2 * m.arc) + rows[i].up
			}
		}
		return box_of(
			{kind = .Folded, width = folded_width + 6 * m.arc, up = rows[0].up, down = offset + rows[len(rows) - 1].down, kids = rows[:]},
		)
	case .Choice:
		inner: f64 = 0
		offset: f64 = 0
		for i in 0 ..< len(kids) {
			inner = layout.js_max(inner, kids[i].width)
			if i > 0 {
				offset = below(offset, kids[i - 1], kids[i], m)
			}
		}
		last := len(kids) > 0 ? kids[len(kids) - 1] : nil
		return box_of(
			{
				kind = .Choice,
				width = inner + 4 * m.arc,
				up = len(kids) > 0 ? kids[0].up : 0,
				down = last != nil ? offset + last.down : 0,
				kids = kids,
			},
		)
	case .Optional:
		return bypass(kids[0], m)
	case .Repetition:
		min, max := node.min, node.max
		kid := kids[0]
		if min == 1 && max == 1 {
			return kid
		}
		text := count(min, max)
		reach := layout.js_max(kid.down + m.sep, 2 * m.arc)
		label := text == "" ? 0 : even(shared.measure(m.measurer, text, COUNT_SIZE, {}))
		loop_kids := make([]^Box, 1)
		loop_kids[0] = kid
		loop := box_of(
			{
				kind = .Loop,
				width = layout.js_max(kid.width, label) + 2 * m.arc,
				up = kid.up,
				down = reach + (text == "" ? ARROW / 2.0 + 1 : COUNT_SIZE + 6),
				kids = loop_kids,
				text = text,
				reach = reach,
			},
		)
		return min == 0 ? bypass(loop, m) : loop
	}
	return nil
}

@(private = "file")
measure :: proc(root: ^Railroad_Node, m: ^Metrics, room := math.INF_F64) -> ^Box {
	d := Measure {
		budgets = make(map[^Railroad_Node]f64),
		m       = m,
	}
	Pending :: struct {
		node:  ^Railroad_Node,
		width: f64,
	}
	pending := make([dynamic]Pending)
	append(&pending, Pending{root, room})
	for i := 0; room != math.INF_F64 && i < len(pending); i += 1 {
		node, width := pending[i].node, pending[i].width
		d.budgets[node] = width
		// A sequence that folds puts its rows inside rails, so its parts are sized for those rows.
		around: f64
		#partial switch node.type {
		case .Choice, .Optional:
			around = 4 * m.arc
		case .Repetition:
			around = (node.min == 0 ? 6 : 2) * m.arc
		case .Sequence:
			around = 6 * m.arc
		}
		for child in parts(node) {
			append(&pending, Pending{child, layout.js_max(40, width - around)})
		}
	}
	return fold(root, node_parts, build, &d)
}

render_railroad :: proc(model: ^Railroad_Db, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	Args :: struct {
		model:   ^Railroad_Db,
		config:  shared.Config,
		options: shared.Render_Options,
	}
	tightened :: proc(data: rawptr, tight: bool) -> (shared.Rendered, ^shared.Error) {
		a := (^Args)(data)
		return draw(a.model, a.config, a.options, tight), nil
	}
	args := Args{model, config, options}
	return common.tighten(options, tightened, &args)
}

// What the upstream's closures in `draw` share.
@(private = "file")
Draw :: struct {
	m:      ^Metrics,
	track:  strings.Builder,
	arrows: strings.Builder,
	nodes:  strings.Builder,
}

@(private = "file")
line :: proc(d: ^Draw, x1: f64, y: f64, x2: f64) {
	if x2 > x1 {
		strings.write_string(&d.track, strings.concatenate({"M", shared.num(x1), ",", shared.num(y), "H", shared.num(x2)}))
	}
}

@(private = "file")
draw :: proc(model: ^Railroad_Db, config: shared.Config, options: shared.Render_Options, tight: bool) -> shared.Rendered {
	num :: shared.num
	base := options.font_size.? or_else 16
	font_size := option(config, "fontSize", 0, 200)
	size := font_size != 0 ? font_size : shared.js_round(base * 0.875)
	head_size := font_size != 0 ? font_size : base
	padding := option(config, "padding", -1, 200)
	line_height := shared.js_round(size * 1.5)
	m := new(Metrics)
	m^ = Metrics {
		measurer = options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace"),
		size     = size,
		padding  = padding < 0 ? 12 : padding,
		height   = even(line_height + (padding < 0 ? 9 : 2 * padding)),
		gap      = layout.js_min(option(config, "horizontalSeparation", 16, 500), tight ? 12 : math.INF_F64),
		sep      = option(config, "verticalSeparation", 10, 500),
		arc      = layout.js_min(option(config, "arcRadius", 10, 200), tight ? 6 : math.INF_F64),
	}
	section, _ := shared.yaml_get(config, "railroad")
	railroad, _ := shared.yaml_record(section)
	show_markers, _ := shared.yaml_get(railroad, "showMarkers")
	hidden, is_bool := show_markers.(bool)
	radius := is_bool && hidden == false ? 0 : option(config, "markerRadius", 4, 50)
	stroke_width := option(config, "strokeWidth", 0, 20)
	stroke := stroke_width > 0 ? strings.concatenate({` stroke-width="`, num(stroke_width), `"`}) : ""
	pad := options.padding.? or_else 8
	arc := m.arc

	A := num(arc)
	turn :: proc(a: string, sweep: string, dx: string, dy: string) -> string {
		return strings.concatenate({"a", a, ",", a, " 0 0 ", sweep, " ", dx, a, ",", dy, a})
	}
	east_to_south := turn(A, "1", "", "")
	south_to_east := turn(A, "0", "", "")
	east_to_north := turn(A, "0", "", "-")
	north_to_east := turn(A, "1", "", "-")
	loop_down := turn(A, "0", "-", "")
	loop_up := turn(A, "0", "-", "-")

	title := shared.layout_label(model.title.? or_else "", false, m.measurer, base, tight ? common.title_room(options) : 4000, {.Bold})
	title_height := title.height > 0 ? title.height + 16 : 0
	head_height := shared.js_round(head_size * 1.5)
	text_shift := size * 0.35
	box_top := m.height / 2

	d := Draw {
		m = m,
	}

	place :: proc(
		d: ^Draw,
		root: ^Box,
		left: f64,
		baseline: f64,
		turns: [6]string,
		box_top: f64,
		text_shift: f64,
		stroke: string,
	) {
		num :: shared.num
		east_to_south, south_to_east, east_to_north, north_to_east, loop_down, loop_up := turns[0], turns[1], turns[2], turns[3], turns[4], turns[5]
		m := d.m
		arc := m.arc
		track := &d.track
		boxes := make([dynamic]^Box)
		append(&boxes, root)
		at := make([dynamic]f64)
		append(&at, left, baseline)
		for len(boxes) > 0 {
			box := pop(&boxes)
			y := pop(&at)
			x := pop(&at)
			kids := box.kids
			right := x + box.width
			switch box.kind {
			case .Sequence:
				kx := right
				for i := len(kids) - 1; i >= 0; i -= 1 {
					kx -= kids[i].width
					append(&boxes, kids[i])
					append(&at, kx, y)
					if i > 0 {
						line(d, kx - m.gap, y, kx)
					}
					kx -= m.gap
				}
			case .Folded:
				start := x + 2 * arc
				from := len(boxes)
				offset: f64 = 0
				line(d, x, y, start)
				for i in 0 ..< len(kids) {
					kid := kids[i]
					ky := y + offset
					append(&boxes, kid)
					append(&at, ky, start)
					if i + 1 < len(kids) {
						next := kids[i + 1]
						next_offset := offset + kid.down + layout.js_max(m.sep, 2 * arc) + next.up
						mid := y + offset + kid.down + layout.js_max(m.sep, 2 * arc) / 2
						strings.write_string(
							track,
							strings.concatenate(
								{
									"M", num(start + kid.width), ",", num(ky), "H", num(right - 2 * arc), "V", num(mid), "H", num(x + arc), "V",
									num(y + next_offset), "H", num(start),
								},
							),
						)
						strings.write_string(
							&d.arrows,
							strings.concatenate({"M", num(start - ARROW), ",", num(y + next_offset - ARROW / 2.0), "l7,3.5l-7,3.5z"}),
						)
						offset = next_offset
					} else {
						strings.write_string(
							track,
							strings.concatenate({"M", num(start + kid.width), ",", num(ky), "H", num(right - arc), "V", num(y), "H", num(right)}),
						)
					}
				}
				reverse(boxes[:], from)
				reverse(at[:], 2 * from)
			case .Choice:
				inner := box.width - 4 * arc
				rail_in := x + arc
				rail_out := right - arc
				from := len(boxes)
				offset: f64 = 0
				for i in 0 ..< len(kids) {
					kid := kids[i]
					if i > 0 {
						offset = below(offset, kids[i - 1], kid, m)
					}
					ky := y + offset
					kx := x + 2 * arc + (inner - kid.width) / 2
					last := i == len(kids) - 1
					if i == 0 {
						line(d, x, y, kx)
						line(d, kx + kid.width, y, right)
					} else {
						if last {
							strings.write_string(track, strings.concatenate({"M", num(x), ",", num(y), east_to_south, "V", num(ky - arc)}))
						} else {
							strings.write_string(track, strings.concatenate({"M", num(rail_in), ",", num(ky - arc)}))
						}
						strings.write_string(track, south_to_east)
						if kx > rail_in + arc {
							strings.write_string(track, strings.concatenate({"H", num(kx)}))
						}
						strings.write_string(track, strings.concatenate({"M", num(kx + kid.width), ",", num(ky)}))
						if kx > rail_in + arc {
							strings.write_string(track, strings.concatenate({"H", num(rail_out - arc)}))
						}
						strings.write_string(track, east_to_north)
						if last {
							strings.write_string(track, strings.concatenate({"V", num(y + arc), north_to_east}))
						}
					}
					append(&boxes, kid)
					append(&at, ky, kx)
				}
				// Reversed, so that the branches come off the stack top to bottom.
				reverse(boxes[:], from)
				reverse(at[:], 2 * from)
			case .Bypass:
				kid := kids[0]
				kx := x + 2 * arc
				line(d, x, y, kx)
				line(d, kx + kid.width, y, right)
				strings.write_string(
					track,
					strings.concatenate(
						{
							"M", num(x), ",", num(y), east_to_north, "V", num(y - box.reach + arc), north_to_east, "H", num(right - 2 * arc),
							east_to_south, "V", num(y - arc), south_to_east,
						},
					),
				)
				append(&boxes, kid)
				append(&at, kx, y)
			case .Loop:
				kid := kids[0]
				kx := x + (box.width - kid.width) / 2
				loop_y := y + box.reach
				middle := x + box.width / 2
				line(d, x, y, kx)
				line(d, kx + kid.width, y, right)
				strings.write_string(
					track,
					strings.concatenate(
						{
							"M", num(x + arc), ",", num(y), loop_down, "V", num(loop_y - arc), south_to_east, "H", num(right - arc), east_to_north,
							"V", num(y + arc), loop_up,
						},
					),
				)
				strings.write_string(&d.arrows, strings.concatenate({"M", num(middle - ARROW / 2.0), ",", num(loop_y), "l7,-3.5v7z"}))
				if box.text != "" {
					strings.write_string(
						&d.nodes,
						strings.concatenate(
							{
								`<text class="diagram-edge-label diagram-count" x="`, num(middle), `" y="`, num(loop_y + COUNT_SIZE + 3),
								`" font-size="12" fill="var(--_m)">`, shared.esc(box.text), "</text>",
							},
						),
					)
				}
				append(&boxes, kid)
				append(&at, kx, y)
			case .Terminal, .NonTerminal, .Special:
				text := box.text
				space :=
					strings.has_prefix(text, " ") || strings.has_suffix(text, " ") || strings.contains(text, "  ") ? ` xml:space="preserve"` : ""
				shape := strings.concatenate(
					{`<rect x="`, num(x), `" y="`, num(y - box_top), `" width="`, num(box.width), `" height="`, num(m.height), `"`},
				)
				label := strings.concatenate({`<text x="`, num(x + box.width / 2), `" y="`, num(y + text_shift), `"`, space})
				if box.kind == .Terminal {
					strings.write_string(
						&d.nodes,
						strings.concatenate(
							{
								`<g class="diagram-node diagram-terminal">`, shape, ` rx="`, num(box_top), `" fill="var(--_s)" stroke="var(--_b)"`, stroke,
								"/>", label, ` font-family="`, shared.FONT_MONO, `">`, shared.esc(text), "</text></g>",
							},
						),
					)
				} else if box.kind == .NonTerminal {
					strings.write_string(
						&d.nodes,
						strings.concatenate(
							{
								`<g class="diagram-node diagram-nonterminal" data-id="`, shared.esc_text(box.id), `">`, shape,
								` fill="var(--_bg)" stroke="var(--_b)"`, stroke, shared.ROUNDED, "/>", label, ">", shared.esc(text), "</text></g>",
							},
						),
					)
				} else {
					strings.write_string(
						&d.nodes,
						strings.concatenate(
							{
								`<g class="diagram-node diagram-special">`, shape, ` fill="var(--_bg)" stroke="var(--_b)" stroke-dasharray="4 3"`, stroke,
								shared.ROUNDED, "/>", label, ` font-style="italic"><tspan fill="var(--_m)">? </tspan>`, shared.esc(text[2:len(text) - 2]),
								`<tspan fill="var(--_m)"> ?</tspan></text></g>`,
							},
						),
					)
				}
			}
		}
	}

	turns := [6]string{east_to_south, south_to_east, east_to_north, north_to_east, loop_down, loop_up}
	rules := strings.builder_make()
	width := title.width
	top := pad + title_height
	bottom := pad + title.height
	for rule in model.rules {
		box := measure(
			rule.definition,
			m,
			tight ? layout.js_max(80, (options.max_width.? or_else 320) - 2 * pad - 4 * radius - 2 * LEAD - 1) : math.INF_F64,
		)
		name := shown(rule.name)
		baseline := top + head_height + HEAD_GAP + box.up
		start := pad + 2 * radius
		left := start + LEAD
		end := left + box.width + LEAD
		strings.builder_reset(&d.track)
		strings.builder_reset(&d.arrows)
		strings.builder_reset(&d.nodes)
		d.track = strings.builder_make()
		d.arrows = strings.builder_make()
		d.nodes = strings.builder_make()
		line(&d, start, baseline, left)
		line(&d, left + box.width, baseline, end)
		place(&d, box, left, baseline, turns, box_top, text_shift, stroke)
		markers :=
			radius > 0 \
			? strings.concatenate(
				{
					`<circle class="diagram-marker diagram-start" cx="`, num(pad + radius), `" cy="`, num(baseline), `" r="`, num(radius),
					`" fill="var(--_l)"/>`, `<circle class="diagram-marker diagram-end" cx="`, num(end + radius), `" cy="`, num(baseline),
					`" r="`, num(radius), `" fill="var(--_l)"/>`,
				},
			) \
			: ""
		arrows := strings.to_string(d.arrows)
		strings.write_string(
			&rules,
			strings.concatenate(
				{
					`<g class="diagram-rule" data-id="`, shared.esc_text(rule.name), `">`, `<text class="diagram-rule-name" x="`, num(pad), `" y="`,
					num(top + head_height / 2 + head_size * 0.35), `" font-size="`, num(head_size),
					`" font-weight="var(--_hw)" text-anchor="start">`, shared.esc(name), "</text>",
					`<path class="diagram-edge diagram-track" d="`, strings.to_string(d.track), `" fill="none" stroke="var(--_l)"`, stroke, "/>",
					arrows != "" ? strings.concatenate({`<path class="diagram-marker" d="`, arrows, `" fill="var(--_l)"/>`}) : "", markers,
					strings.to_string(d.nodes), "</g>",
				},
			),
		)
		width = layout.js_max(
			layout.js_max(width, end + 2 * radius - pad),
			shared.measure(m.measurer, name, head_size, {.Bold}),
		)
		bottom = baseline + box.down
		top = bottom + m.sep + RULE_GAP
	}

	total_width := math.ceil(width + 2 * pad)
	total_height := math.ceil(bottom + pad)
	rules_text := strings.to_string(rules)
	content := strings.concatenate(
		{
			shared.label_svg(title, total_width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
			rules_text != "" ? strings.concatenate({`<g class="diagram-rules" transform="translate(0.5,0.5)" font-size="`, num(size), `" text-anchor="middle">`, rules_text, "</g>"}) : "",
		},
	)
	return {
		svg = shared.svg_document(
			"railroad",
			total_width,
			total_height,
			base,
			options,
			{acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""},
			content,
		),
		width = total_width,
		height = total_height,
	}
}
