// Port of src/diagrams/journey/render.ts.
package diagram_journey

import "core:math"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

@(private = "file")
PAD_X :: 10
@(private = "file")
PAD_Y :: 8
@(private = "file")
MIN_TEXT :: 124
@(private = "file")
MAX_TEXT :: 200
@(private = "file")
GAP :: 12
@(private = "file")
BAND_PAD :: 6
@(private = "file")
GUTTER :: 24
@(private = "file")
LEVEL :: 26
@(private = "file")
FACE :: 11
@(private = "file")
DOT :: 5
@(private = "file")
DOT_STEP :: 13
@(private = "file")
LEGEND_GAP :: 20

@(private = "file")
EYES :: `<circle cx="-3.6" cy="-2.8" r="1.3"/><circle cx="3.6" cy="-2.8" r="1.3"/>`

@(private = "file")
Mood :: enum {
	happy,
	neutral,
	sad,
}

@(private = "file")
MOUTHS := [Mood]string {
	.happy   = "M-5,2A6,6 0 0 0 5,2",
	.neutral = "M-4.5,4.5H4.5",
	.sad     = "M-5,6.5A6,6 0 0 1 5,6.5",
}

@(private = "file")
MOOD_NAMES := [Mood]string {
	.happy   = "happy",
	.neutral = "neutral",
	.sad     = "sad",
}

num :: shared.num
js_min :: layout.js_min
js_max :: layout.js_max

@(private = "file")
face :: proc(x: f64, y: f64, mood: Mood) -> string {
	return strings.concatenate(
		{
			`<g class="diagram-face diagram-face-`,
			MOOD_NAMES[mood],
			`" transform="translate(`,
			num(x),
			",",
			num(y),
			`)">`,
			`<circle r="11" fill="var(--_bg)" stroke="var(--_l)"/>`,
			`<g fill="var(--_l)">`,
			EYES,
			"</g>",
			`<path d="`,
			MOUTHS[mood],
			`" fill="none" stroke="var(--_l)" stroke-linecap="round"/>`,
			"</g>",
		},
	)
}

@(private = "file")
mood_of :: proc(score: f64) -> Mood {
	return score > 3 ? .happy : score < 3 ? .sad : .neutral
}

@(private = "file")
Draw_Data :: struct {
	model:   ^Journey_Db,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_journey :: proc(model: ^Journey_Db, _config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	data := Draw_Data{model, _config, options}
	return common.turn_to_fit(options, proc(data: rawptr, down: bool) -> (shared.Rendered, ^shared.Error) {
			d := (^Draw_Data)(data)
			return draw(d.model, d.config, d.options, down), nil
		}, &data)
}

@(private = "file")
Legend_Item :: struct {
	name:  string,
	label: shared.Label,
	x:     f64,
	y:     f64,
	h:     f64,
}

@(private = "file")
Run :: struct {
	start: int,
	count: int,
	label: Maybe(shared.Label),
}

// The names that are not empty, and the place of each in that list.
@(private = "file")
named :: proc(tasks: []Journey_Task) -> (names: [dynamic]string, actor: map[string]int) {
	names = make([dynamic]string)
	actor = make(map[string]int)
	for name in journey_actors(tasks) {
		if name != "" {
			actor[name] = len(names)
			append(&names, name)
		}
	}
	return
}

@(private = "file")
draw :: proc(model: ^Journey_Db, _config: shared.Config, options: shared.Render_Options, down: bool) -> shared.Rendered {
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.875)
	tiny := shared.js_round(size * 0.75)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	if down {
		return vertical_journey(model, options)
	}
	tasks := model.tasks[:]
	n := len(tasks)

	// `Task: 5:` names an actor with no name; Mermaid gives it a dot and an empty legend row.
	names, actor := named(tasks)

	// Cards widen, up to a point, for a word that would not fit; past that the word is cut.
	text_w: f64 = MIN_TEXT
	labels := make([]shared.Label, n)
	for task, i in tasks {
		labels[i] = common.plain_label(task.task, measurer, small, text_w)
	}
	widest: f64 = 0
	for label in labels {
		widest = js_max(widest, label.width)
	}
	if widest > text_w {
		text_w = js_min(math.ceil(widest), MAX_TEXT)
		for task, i in tasks {
			labels[i] = common.fit_label(task.task, measurer, small, text_w)
		}
	}

	card_w := text_w + 2 * PAD_X
	pitch := card_w + GAP
	plot_w := n > 0 ? f64(n) * pitch - GAP : 0

	line_h := shared.js_round(small * 1.5)
	limit := js_max(plot_w, 240)
	legend := make([dynamic]Legend_Item)
	legend_w: f64 = 0
	legend_h: f64 = 0
	lx: f64 = 0
	for name in names {
		label := common.fit_label(name, measurer, small, limit - 2 * DOT - 6)
		w := 2 * DOT + 6 + label.width
		if lx > 0 && lx + w > limit {
			lx = 0
			legend_h += 4
		}
		y := lx > 0 ? legend[len(legend) - 1].y : legend_h
		h := js_max(label.height, line_h)
		append(&legend, Legend_Item{name, label, lx, y, h})
		lx += w
		legend_w = js_max(legend_w, lx)
		legend_h = js_max(legend_h, y + h)
		lx += LEGEND_GAP
	}

	body_w := n > 0 ? GUTTER + plot_w : 0
	title := common.fit_label(model.title.? or_else "", measurer, size, js_max(body_w, 320), {.Bold})
	title_h := title.height > 0 ? title.height + 16 : 0
	width := js_max(js_max(body_w, title.width), n > 0 ? GUTTER + legend_w : 0)
	left := pad + (width - body_w) / 2 + GUTTER
	top := pad + title_h

	// A band covers a run of tasks that share a section, as in Mermaid; a section with no tasks draws nothing.
	runs := make([dynamic]Run)
	band_h: f64 = 0
	for i := 0; i < n; {
		end := i + 1
		for end < n && tasks[end].section == tasks[i].section {
			end += 1
		}
		label: Maybe(shared.Label)
		if tasks[i].section != "" {
			l := common.fit_label(tasks[i].section, measurer, small, f64(end - i) * pitch - GAP - 2 * PAD_X, {.Bold})
			label = l
			band_h = js_max(band_h, js_max(l.height, line_h) + 2 * BAND_PAD)
		}
		append(&runs, Run{i, end - i, label})
		i = end
	}

	text_h := line_h
	for label in labels {
		text_h = js_max(text_h, label.height)
	}
	dots_h: f64 = len(names) > 0 ? 2 * DOT + 6 : 0
	card_h := text_h + dots_h + 2 * PAD_Y
	cards_y := top + (band_h > 0 ? band_h + BAND_PAD : 0)
	chart_top := cards_y + card_h + FACE + 16
	chart_bottom := chart_top + 4 * LEVEL
	right := left + plot_w

	body := strings.builder_make()
	bottom := top
	if n > 0 {
		grid := strings.builder_make()
		scale := strings.builder_make()
		for score := 5; score >= 1; score -= 1 {
			y := chart_top + f64((5 - score) * LEVEL)
			strings.write_string(&grid, "M")
			strings.write_string(&grid, num(left - 6))
			strings.write_string(&grid, ",")
			strings.write_string(&grid, num(y))
			strings.write_string(&grid, "H")
			strings.write_string(&grid, num(right))
			strings.write_string(&scale, `<text x="`)
			strings.write_string(&scale, num(left - 12))
			strings.write_string(&scale, `" y="`)
			strings.write_string(&scale, num(y + tiny * 0.35))
			strings.write_string(&scale, `">`)
			strings.write_string(&scale, shared.js_int(score))
			strings.write_string(&scale, "</text>")
		}
		strings.write_string(&body, `<path class="diagram-grid" d="`)
		strings.write_string(&body, strings.to_string(grid))
		strings.write_string(&body, `" fill="none" stroke="var(--_a)"/>`)
		strings.write_string(&body, `<g class="diagram-scale" font-size="`)
		strings.write_string(&body, shared.js_number(tiny))
		strings.write_string(&body, `" text-anchor="end" fill="var(--_m)">`)
		strings.write_string(&body, strings.to_string(scale))
		strings.write_string(&body, "</g>")

		line := strings.builder_make()
		stems := strings.builder_make()
		faces := strings.builder_make()
		cards := make([]string, n)
		for task, i in tasks {
			x := left + f64(i) * pitch
			cx := x + card_w / 2
			score := task.score
			level := math.is_nan(score) ? 3 : js_min(5, js_max(1, score))
			y := chart_top + (5 - level) * LEVEL
			strings.write_string(&line, i == 0 ? "M" : "L")
			strings.write_string(&line, num(cx))
			strings.write_string(&line, ",")
			strings.write_string(&line, num(y))
			strings.write_string(&stems, "M")
			strings.write_string(&stems, num(cx))
			strings.write_string(&stems, ",")
			strings.write_string(&stems, num(cards_y + card_h))
			strings.write_string(&stems, "V")
			strings.write_string(&stems, num(y - FACE))
			strings.write_string(&faces, face(cx, y, mood_of(score)))

			dots := strings.builder_make()
			people := make([dynamic]string)
			for name in task.people {
				if name != "" {
					append(&people, name)
				}
			}
			step := js_min(DOT_STEP, (card_w - 2 * PAD_X - 2 * DOT) / f64(max(len(people) - 1, 1)))
			for name, k in people {
				strings.write_string(&dots, `<circle class="diagram-actor" cx="`)
				strings.write_string(&dots, num(cx + (f64(k) - f64(len(people) - 1) / 2) * step))
				strings.write_string(&dots, `" cy="`)
				strings.write_string(&dots, num(cards_y + card_h - PAD_Y - DOT))
				strings.write_string(&dots, `" r="5" fill="`)
				strings.write_string(&dots, shared.series_color(actor[name] or_else 0))
				strings.write_string(&dots, `" stroke="var(--_s)"><title>`)
				strings.write_string(&dots, shared.esc_text(name))
				strings.write_string(&dots, "</title></circle>")
			}
			cards[i] = strings.concatenate(
				{
					`<g class="diagram-node diagram-task" data-id="`,
					shared.esc_text(shared.js_trim(task.task)),
					`">`,
					`<rect x="`,
					num(x),
					`" y="`,
					num(cards_y),
					`" width="`,
					num(card_w),
					`" height="`,
					num(card_h),
					`" fill="var(--_s)" stroke="var(--_b)"`,
					shared.ROUNDED,
					"/>",
					shared.label_svg(labels[i], cx, cards_y + PAD_Y + text_h / 2, strings.concatenate({` font-size="`, shared.js_number(small), `"`})),
					strings.to_string(dots),
					"</g>",
				},
			)
		}
		strings.write_string(&body, `<path class="diagram-stems" d="`)
		strings.write_string(&body, strings.to_string(stems))
		strings.write_string(&body, `" fill="none" stroke="var(--_b)" stroke-dasharray="2 3"/>`)
		if n > 1 {
			strings.write_string(&body, `<path class="diagram-edge" d="`)
			strings.write_string(&body, strings.to_string(line))
			strings.write_string(&body, `" fill="none" stroke="var(--_l)" stroke-linejoin="round"/>`)
		}
		strings.write_string(&body, strings.to_string(faces))

		for run in runs {
			members := strings.concatenate(cards[run.start:run.start + run.count])
			label, has_label := run.label.?
			if !has_label {
				strings.write_string(&body, members)
				continue
			}
			x := left + f64(run.start) * pitch
			w := f64(run.count) * pitch - GAP
			strings.write_string(&body, `<g class="diagram-cluster diagram-section" data-id="`)
			strings.write_string(&body, shared.esc_text(shared.js_trim(tasks[run.start].section)))
			strings.write_string(&body, `"><rect x="`)
			strings.write_string(&body, num(x))
			strings.write_string(&body, `" y="`)
			strings.write_string(&body, num(top))
			strings.write_string(&body, `" width="`)
			strings.write_string(&body, num(w))
			strings.write_string(&body, `" height="`)
			strings.write_string(&body, num(band_h))
			strings.write_string(&body, `" fill="var(--_a)"`)
			strings.write_string(&body, shared.ROUNDED)
			strings.write_string(&body, "/>")
			strings.write_string(&body, shared.label_svg(label, x + w / 2, top + band_h / 2, strings.concatenate({` font-size="`, shared.js_number(small), `" font-weight="var(--_hw)"`})))
			strings.write_string(&body, members)
			strings.write_string(&body, "</g>")
		}
		bottom = chart_bottom + FACE

		if len(legend) > 0 {
			x0 := left + (plot_w - legend_w) / 2
			y0 := bottom + 16
			items := strings.builder_make()
			for item in legend {
				cy := y0 + item.y + item.h / 2
				strings.write_string(&items, `<g class="diagram-legend-item" data-id="`)
				strings.write_string(&items, shared.esc_text(item.name))
				strings.write_string(&items, `"><circle cx="`)
				strings.write_string(&items, num(x0 + item.x + DOT))
				strings.write_string(&items, `" cy="`)
				strings.write_string(&items, num(cy))
				strings.write_string(&items, `" r="5" fill="`)
				strings.write_string(&items, shared.series_color(actor[item.name] or_else 0))
				strings.write_string(&items, `"/>`)
				strings.write_string(&items, shared.label_svg(item.label, x0 + item.x + 2 * DOT + 6 + item.label.width / 2, cy, ""))
				strings.write_string(&items, "</g>")
			}
			strings.write_string(&body, `<g class="diagram-legend" font-size="`)
			strings.write_string(&body, shared.js_number(small))
			strings.write_string(&body, `">`)
			strings.write_string(&body, strings.to_string(items))
			strings.write_string(&body, "</g>")
			bottom = y0 + legend_h
		}
	}

	total_width := math.ceil(width + 2 * pad)
	total_height := math.ceil(js_max(bottom, pad) + pad)
	content := strings.concatenate(
		{shared.label_svg(title, pad + width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`), strings.to_string(body)},
	)
	return {
		svg = shared.svg_document("journey", total_width, total_height, size, options, {acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""}, content),
		width = total_width,
		height = total_height,
	}
}

@(private = "file")
Person :: struct {
	name:  string,
	label: shared.Label,
}

@(private = "file")
vertical_journey :: proc(model: ^Journey_Db, options: shared.Render_Options) -> shared.Rendered {
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	room := js_max(140, (options.max_width.? or_else 320) - 2 * pad)
	title := common.fit_label(model.title.? or_else "", measurer, size, room, {.Bold})
	_, actors := named(model.tasks[:])
	y := pad + (title.height != 0 ? title.height + 16 : 0)
	section: Maybe(string)
	body := strings.builder_make()
	width := title.width
	small_text := shared.js_number(small)
	for task, index in model.tasks {
		if s, ok := section.?; !ok || task.section != s {
			section = task.section
			head := common.fit_label(task.section, measurer, size, room - 16, {.Bold})
			if head.height != 0 {
				strings.write_string(&body, shared.label_svg(head, pad + 8 + head.width / 2, y + head.height / 2, ` class="diagram-cluster-label" font-weight="var(--_hw)"`))
				width = js_max(width, head.width + 16)
				y += head.height + 8
			}
		}
		label := common.fit_label(task.task, measurer, small, room - 72)
		people := make([dynamic]Person)
		for name in task.people {
			if name != "" {
				append(&people, Person{name, common.fit_label(name, measurer, small, room - 44)})
			}
		}
		text_h := js_max(label.height, 42)
		h := 2 * PAD_Y + text_h
		for person in people {
			h += js_max(16, person.label.height) + 4
		}
		w := js_max(room, label.width + 72)
		strings.write_string(&body, `<g class="diagram-node diagram-journey-step" data-id="`)
		strings.write_string(&body, shared.js_int(index))
		strings.write_string(&body, `"><rect x="`)
		strings.write_string(&body, num(pad))
		strings.write_string(&body, `" y="`)
		strings.write_string(&body, num(y))
		strings.write_string(&body, `" width="`)
		strings.write_string(&body, num(w))
		strings.write_string(&body, `" height="`)
		strings.write_string(&body, num(h))
		strings.write_string(&body, `" fill="var(--_s)" stroke="var(--_b)"`)
		strings.write_string(&body, shared.ROUNDED)
		strings.write_string(&body, "/>")
		strings.write_string(&body, shared.label_svg(label, pad + PAD_X + label.width / 2, y + PAD_Y + label.height / 2, ` class="diagram-label"`))
		cx := pad + w - 28
		strings.write_string(&body, face(cx, y + PAD_Y + FACE, mood_of(task.score)))
		if !math.is_nan(task.score) {
			strings.write_string(&body, `<text class="diagram-journey-score" x="`)
			strings.write_string(&body, num(cx))
			strings.write_string(&body, `" y="`)
			strings.write_string(&body, num(y + PAD_Y + 2 * FACE + small))
			strings.write_string(&body, `" font-size="`)
			strings.write_string(&body, small_text)
			strings.write_string(&body, `" text-anchor="middle">`)
			strings.write_string(&body, num(js_min(5, js_max(1, task.score))))
			strings.write_string(&body, "</text>")
		}
		py := y + PAD_Y + text_h + 4
		for person in people {
			ph := js_max(16, person.label.height)
			strings.write_string(&body, `<circle class="diagram-actor" cx="`)
			strings.write_string(&body, num(pad + 16))
			strings.write_string(&body, `" cy="`)
			strings.write_string(&body, num(py + ph / 2))
			strings.write_string(&body, `" r="5" fill="`)
			strings.write_string(&body, shared.series_color(actors[person.name]))
			strings.write_string(&body, `"/>`)
			strings.write_string(
				&body,
				shared.label_svg(person.label, pad + 28 + person.label.width / 2, py + ph / 2, strings.concatenate({` class="diagram-journey-actor" font-size="`, small_text, `"`})),
			)
			py += ph + 4
		}
		strings.write_string(&body, "</g>")
		y += h
		if index + 1 < len(model.tasks) {
			strings.write_string(&body, `<path class="diagram-edge" d="M`)
			strings.write_string(&body, num(pad + w / 2))
			strings.write_string(&body, ",")
			strings.write_string(&body, num(y))
			strings.write_string(&body, `v16" fill="none" stroke="var(--_l)"/>`)
		}
		y += 16
		width = js_max(width, w)
	}
	total_width := math.ceil(width + 2 * pad)
	height := math.ceil(js_max(pad + title.height, y - (len(model.tasks) > 0 ? 16 : 0)) + pad)
	content := strings.concatenate(
		{shared.label_svg(title, total_width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`), strings.to_string(body)},
	)
	return {
		svg = shared.svg_document("journey", total_width, height, size, options, {acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""}, content),
		width = total_width,
		height = height,
	}
}
