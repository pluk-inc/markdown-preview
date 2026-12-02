// Port of src/diagrams/timeline/render.ts.
package diagram_timeline

import "core:math"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

@(private = "file")
PAD_X :: 12
@(private = "file")
PAD_Y :: 8
@(private = "file")
MIN_TEXT :: 152
@(private = "file")
MAX_TEXT :: 216
@(private = "file")
EVENT_TEXT_TD :: 264
@(private = "file")
GAP :: 20
@(private = "file")
AXIS :: 20
@(private = "file")
SPINE :: 14
@(private = "file")
EVENT_GAP :: 8
@(private = "file")
SECTION_GAP :: 8
@(private = "file")
TAIL :: 12
@(private = "file")
ON_COLOR :: ` fill="var(--_bg)"`
@(private = "file")
LINE :: ` fill="none" stroke="var(--_b)"`

num :: shared.num
js_min :: layout.js_min
js_max :: layout.js_max

@(private = "file")
Group :: struct {
	section: int,
	periods: [dynamic]int,
}

@(private = "file")
box :: proc(x: f64, y: f64, w: f64, h: f64, attrs: string) -> string {
	return strings.concatenate({`<rect x="`, num(x), `" y="`, num(y), `" width="`, num(w), `" height="`, num(h), `"`, shared.rounded(attrs), "/>"})
}

@(private = "file")
Draw_Data :: struct {
	model:   ^Timeline_Db,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_timeline :: proc(model: ^Timeline_Db, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	if model.direction == "TD" {
		return draw(model, config, options, true), nil
	}
	data := Draw_Data{model, config, options}
	return common.turn_to_fit(options, proc(data: rawptr, down: bool) -> (shared.Rendered, ^shared.Error) {
			d := (^Draw_Data)(data)
			return draw(d.model, d.config, d.options, down), nil
		}, &data)
}

// What the upstream's closures inside `draw` read.
@(private = "file")
Scope :: struct {
	model:         ^Timeline_Db,
	measurer:      shared.Text_Measurer,
	size:          f64,
	small:         f64,
	has_sections:  bool,
	multicolor:    bool,
	line_height:   f64,
	col_w:         f64,
	event_w:       f64,
	period_labels: []shared.Label,
}

@(private = "file")
chip_height :: proc(s: ^Scope, label: shared.Label) -> f64 {
	return js_max(label.height, s.line_height) + 2 * PAD_Y
}

@(private = "file")
event_height :: proc(s: ^Scope, label: shared.Label) -> f64 {
	return js_max(label.height, shared.js_round(s.small * 1.5)) + 2 * PAD_Y
}

@(private = "file")
series_of :: proc(s: ^Scope, group: ^Group, period: int) -> Maybe(int) {
	if group.section >= 0 {
		return group.section
	}
	if s.has_sections {
		return nil
	}
	return s.multicolor ? period : 0
}

@(private = "file")
color_of :: proc(s: ^Scope, group: ^Group, period: int) -> string {
	series, ok := series_of(s, group, period).?
	return !ok ? "var(--_m)" : shared.series_color(series)
}

@(private = "file")
on_color :: proc(series: Maybe(int)) -> string {
	n, ok := series.?
	fill := ok ? shared.series_ink_fill(n) : ""
	return fill != "" ? fill : ON_COLOR
}

@(private = "file")
section_label :: proc(s: ^Scope, group: ^Group, w: f64) -> shared.Label {
	return common.fit_label(s.model.sections[group.section], s.measurer, s.size, w - 2 * PAD_X, {.Bold})
}

@(private = "file")
header :: proc(group: ^Group, label: shared.Label, x: f64, y: f64, w: f64, h: f64) -> string {
	return strings.concatenate(
		{
			box(x, y, w, h, strings.concatenate({` fill="`, shared.series_color(group.section), `"`})),
			shared.label_svg(label, x + w / 2, y + h / 2, strings.concatenate({` font-weight="var(--_hw)"`, on_color(group.section)})),
		},
	)
}

@(private = "file")
period :: proc(s: ^Scope, i: int, group: ^Group, color: string, x: f64, y: f64, h: f64) -> string {
	return strings.concatenate(
		{
			box(x, y, s.col_w, h, strings.concatenate({` fill="`, color, `"`})),
			shared.label_svg(s.period_labels[i], x + s.col_w / 2, y + h / 2, on_color(series_of(s, group, i))),
		},
	)
}

@(private = "file")
event :: proc(s: ^Scope, label: shared.Label, color: string, x: f64, y: f64, h: f64) -> string {
	return strings.concatenate(
		{
			`<g class="diagram-node diagram-event">`,
			box(x, y, s.event_w, h, strings.concatenate({` fill="`, color, `" fill-opacity="0.16"`})),
			shared.label_svg(label, x + s.event_w / 2, y + h / 2, strings.concatenate({` font-size="`, shared.js_number(s.small), `"`})),
			"</g>",
		},
	)
}

@(private = "file")
dot :: proc(x: f64, y: f64, color: string) -> string {
	return strings.concatenate(
		{`<circle class="diagram-dot" cx="`, num(x), `" cy="`, num(y), `" r="4" fill="`, color, `" stroke="var(--_bg)" stroke-width="2"/>`},
	)
}

@(private = "file")
open :: proc(s: ^Scope, group: ^Group) -> string {
	if group.section < 0 {
		return ""
	}
	return strings.concatenate({`<g class="diagram-cluster diagram-section" data-id="`, shared.esc_text(shared.js_trim(s.model.sections[group.section])), `">`})
}

@(private = "file")
open_period :: proc(s: ^Scope, i: int) -> string {
	return strings.concatenate({`<g class="diagram-node diagram-period" data-id="`, shared.esc_text(shared.js_trim(s.model.periods[i].text)), `">`})
}

@(private = "file")
draw :: proc(model: ^Timeline_Db, config: shared.Config, options: shared.Render_Options, vertical: bool) -> shared.Rendered {
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	multicolor := true
	{
		section, _ := shared.yaml_get(config, "timeline")
		if record, ok := shared.yaml_record(section); ok {
			value, _ := shared.yaml_get(record, "disableMulticolor")
			if b, is_bool := value.(bool); is_bool && b {
				multicolor = false
			}
		}
	}
	periods := model.periods[:]
	has_sections := len(model.sections) > 0

	// Mermaid draws nothing for periods that come before the first section; here they lead, in a neutral color.
	listed := make([dynamic]Group, len(model.sections))
	for &group, section in listed {
		group.section = section
	}
	leading := Group {
		section = -1,
	}
	for p, i in periods {
		if p.section_index >= 0 && p.section_index < len(listed) {
			append(&listed[p.section_index].periods, i)
		} else {
			append(&leading.periods, i)
		}
	}
	if len(leading.periods) > 0 {
		inject_at(&listed, 0, leading)
	}
	groups := listed[:]

	// Columns widen, up to a point, for a word that would not fit; past that the word is cut.
	// Running down, the two columns share the width the host has.
	max_width, has_max_width := options.max_width.?
	room := vertical && has_max_width && max_width > 0 ? max_width - 2 * pad : math.inf_f64(1)
	taken: f64 = AXIS + SPINE * 2 + 4 * PAD_X
	period_text := js_min(MIN_TEXT, js_max(80, shared.js_round((room - taken) * 0.38)))
	event_text := js_min(EVENT_TEXT_TD, js_max(110, room - taken - period_text))
	text_w := period_text
	event_text_w :: proc(vertical: bool, event_text, text_w: f64) -> f64 {
		return vertical ? event_text : text_w
	}
	period_labels := make([]shared.Label, len(periods))
	event_labels := make([][]shared.Label, len(periods))
	for p, i in periods {
		period_labels[i] = common.plain_label(p.text, measurer, size, text_w)
	}
	for p, i in periods {
		event_labels[i] = make([]shared.Label, len(p.events))
		for e, k in p.events {
			event_labels[i][k] = common.plain_label(e, measurer, small, event_text_w(vertical, event_text, text_w))
		}
	}
	widest: f64 = 0
	for label in period_labels {
		widest = js_max(widest, label.width)
	}
	if !vertical {
		for labels in event_labels {
			for label in labels {
				widest = js_max(widest, label.width)
			}
		}
	}
	overflow := widest > text_w
	if vertical {
		for labels in event_labels {
			for label in labels {
				overflow ||= label.width > event_text
			}
		}
	}
	if overflow {
		text_w = js_min(js_max(math.ceil(widest), period_text), math.is_inf(room, 1) ? MAX_TEXT : period_text)
		for p, i in periods {
			period_labels[i] = common.fit_label(p.text, measurer, size, text_w)
		}
		for p, i in periods {
			for e, k in p.events {
				event_labels[i][k] = common.fit_label(e, measurer, small, event_text_w(vertical, event_text, text_w))
			}
		}
	}

	line_height := shared.js_round(size * 1.5)
	col_w := text_w + 2 * PAD_X
	event_w := event_text_w(vertical, event_text, text_w) + 2 * PAD_X
	s := Scope {
		model         = model,
		measurer      = measurer,
		size          = size,
		small         = small,
		has_sections  = has_sections,
		multicolor    = multicolor,
		line_height   = line_height,
		col_w         = col_w,
		event_w       = event_w,
		period_labels = period_labels,
	}

	has_events := false
	for labels in event_labels {
		if len(labels) > 0 {
			has_events = true
		}
	}
	slots := 0
	for group in groups {
		slots += max(len(group.periods), 1)
	}

	pitch := col_w + GAP
	drawn := len(periods) > 0
	body_w: f64
	if vertical {
		body_w = col_w + (has_events ? AXIS + SPINE * 2 + event_w : drawn ? AXIS + TAIL : 0)
	} else if slots > 0 {
		body_w = f64(slots) * pitch - GAP + (drawn ? TAIL + shared.ARROW : 0)
	}
	title := common.fit_label(model.title.? or_else "", measurer, size, js_max(body_w, 320), {.Bold})
	title_h := title.height > 0 ? title.height + 16 : 0
	width := js_max(body_w, title.width)
	left := pad + (width - body_w) / 2
	top := pad + title_h

	body := strings.builder_make()
	height: f64

	if vertical {
		axis_x := left + col_w + AXIS
		spine_x := axis_x + SPINE
		events_x := spine_x + SPINE
		y := top
		for &group in groups {
			strings.write_string(&body, open(&s, &group))
			if group.section >= 0 {
				label := section_label(&s, &group, body_w)
				h := chip_height(&s, label)
				strings.write_string(&body, header(&group, label, left, y, body_w, h))
				y += h + SECTION_GAP + 4
			}
			for i in group.periods {
				color := color_of(&s, &group, i)
				h := chip_height(&s, period_labels[i])
				// A period and its first event share one center line, so the line between them runs straight.
				first := len(event_labels[i]) > 0 ? event_height(&s, event_labels[i][0]) : h
				cy := y + js_max(h, first) / 2
				d := strings.builder_make()
				strings.write_string(&d, "M")
				strings.write_string(&d, num(left + col_w))
				strings.write_string(&d, ",")
				strings.write_string(&d, num(cy))
				strings.write_string(&d, "H")
				strings.write_string(&d, num(axis_x))
				cards := strings.builder_make()
				ey := cy - first / 2
				last := cy
				for label in event_labels[i] {
					eh := event_height(&s, label)
					last = ey + eh / 2
					strings.write_string(&d, "M")
					strings.write_string(&d, num(spine_x))
					strings.write_string(&d, ",")
					strings.write_string(&d, num(last))
					strings.write_string(&d, "H")
					strings.write_string(&d, num(events_x))
					strings.write_string(&cards, event(&s, label, color, events_x, ey, eh))
					ey += eh + EVENT_GAP
				}
				if strings.builder_len(cards) > 0 {
					strings.write_string(&d, "M")
					strings.write_string(&d, num(axis_x))
					strings.write_string(&d, ",")
					strings.write_string(&d, num(cy))
					strings.write_string(&d, "H")
					strings.write_string(&d, num(spine_x))
					strings.write_string(&d, "V")
					strings.write_string(&d, num(last))
				}
				strings.write_string(&body, open_period(&s, i))
				strings.write_string(&body, period(&s, i, &group, color, left, cy - h / 2, h))
				strings.write_string(&body, `<path class="diagram-edge" d="`)
				strings.write_string(&body, strings.to_string(d))
				strings.write_string(&body, `"`)
				strings.write_string(&body, LINE)
				strings.write_string(&body, "/>")
				strings.write_string(&body, dot(axis_x, cy, color))
				strings.write_string(&body, strings.to_string(cards))
				strings.write_string(&body, "</g>")
				y = js_max(cy + h / 2, ey - EVENT_GAP) + GAP
			}
			if len(group.periods) == 0 {
				y += GAP - SECTION_GAP - 4
			}
			if group.section >= 0 {
				strings.write_string(&body, "</g>")
			}
		}
		if len(groups) > 0 {
			y -= GAP
		}
		if drawn {
			tip := y + TAIL + shared.ARROW
			head := strings.concatenate(
				{
					`<path class="diagram-axis" d="M`,
					num(axis_x),
					",",
					num(top),
					"V",
					num(tip - shared.ARROW + 1),
					`" fill="none" stroke="var(--_l)"/>`,
					shared.marker("arrow_point", axis_x, tip, 0, 1, "var(--_l)"),
				},
			)
			rest := strings.to_string(body)
			body = strings.builder_make()
			strings.write_string(&body, head)
			strings.write_string(&body, rest)
			y = tip
		}
		height = y + pad
	} else {
		header_h: f64 = 0
		section_labels := make([]Maybe(shared.Label), len(groups))
		for &group, g in groups {
			if group.section < 0 {
				continue
			}
			label := section_label(&s, &group, f64(max(len(group.periods), 1)) * pitch - GAP)
			header_h = js_max(header_h, chip_height(&s, label))
			section_labels[g] = label
		}
		chip_h: f64 = 0
		for label in period_labels {
			chip_h = js_max(chip_h, chip_height(&s, label))
		}
		periods_y := top + (has_sections ? header_h + SECTION_GAP : 0)
		axis_y := periods_y + chip_h + (chip_h > 0 ? AXIS : 0)
		events_y := axis_y + AXIS
		bottom := drawn ? axis_y + TAIL : top + header_h
		slot := 0
		for &group, g in groups {
			span := max(len(group.periods), 1)
			gx := left + f64(slot) * pitch
			strings.write_string(&body, open(&s, &group))
			if label, ok := section_labels[g].?; ok {
				strings.write_string(&body, header(&group, label, gx, top, f64(span) * pitch - GAP, header_h))
			}
			for i, k in group.periods {
				color := color_of(&s, &group, i)
				x := gx + f64(k) * pitch
				cx := x + col_w / 2
				d := strings.builder_make()
				strings.write_string(&d, "M")
				strings.write_string(&d, num(cx))
				strings.write_string(&d, ",")
				strings.write_string(&d, num(periods_y + chip_h))
				strings.write_string(&d, "V")
				strings.write_string(&d, num(len(event_labels[i]) > 0 ? events_y : axis_y))
				cards := strings.builder_make()
				ey := events_y
				for event_label in event_labels[i] {
					eh := event_height(&s, event_label)
					if ey > events_y {
						strings.write_string(&d, "M")
						strings.write_string(&d, num(cx))
						strings.write_string(&d, ",")
						strings.write_string(&d, num(ey - EVENT_GAP))
						strings.write_string(&d, "V")
						strings.write_string(&d, num(ey))
					}
					strings.write_string(&cards, event(&s, event_label, color, x, ey, eh))
					ey += eh + EVENT_GAP
				}
				bottom = js_max(bottom, ey - EVENT_GAP)
				strings.write_string(&body, open_period(&s, i))
				strings.write_string(&body, period(&s, i, &group, color, x, periods_y, chip_h))
				strings.write_string(&body, `<path class="diagram-edge" d="`)
				strings.write_string(&body, strings.to_string(d))
				strings.write_string(&body, `"`)
				strings.write_string(&body, LINE)
				strings.write_string(&body, "/>")
				strings.write_string(&body, dot(cx, axis_y, color))
				strings.write_string(&body, strings.to_string(cards))
				strings.write_string(&body, "</g>")
			}
			if group.section >= 0 {
				strings.write_string(&body, "</g>")
			}
			slot += span
		}
		if drawn {
			tip := left + body_w
			head := strings.concatenate(
				{
					`<path class="diagram-axis" d="M`,
					num(left),
					",",
					num(axis_y),
					"H",
					num(tip - shared.ARROW + 1),
					`" fill="none" stroke="var(--_l)"/>`,
					shared.marker("arrow_point", tip, axis_y, 1, 0, "var(--_l)"),
				},
			)
			rest := strings.to_string(body)
			body = strings.builder_make()
			strings.write_string(&body, head)
			strings.write_string(&body, rest)
		}
		height = bottom + pad
	}

	total_width := math.ceil(width + 2 * pad)
	total_height := math.ceil(js_max(height, pad * 2))
	content := strings.concatenate(
		{shared.label_svg(title, total_width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`), strings.to_string(body)},
	)
	return {
		svg = shared.svg_document("timeline", total_width, total_height, size, options, {acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""}, content),
		width = total_width,
		height = total_height,
	}
}
