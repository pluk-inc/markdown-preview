// Port of src/diagrams/gantt/render.ts.
package diagram_gantt

import "core:math"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

@(private = "file")
WIDTH :: 800
@(private = "file")
MIN_PLOT :: 240
@(private = "file")
LABEL_GAP :: 8

js_max :: layout.js_max
js_min :: layout.js_min
num :: shared.num

@(private = "file")
gantt_value :: proc(config: shared.Config, key: string) -> shared.Yaml_Value {
	section, _ := shared.yaml_get(config, "gantt")
	o, ok := shared.yaml_record(section)
	if !ok {
		return nil
	}
	value, _ := shared.yaml_get(o, key)
	return value
}

@(private = "file")
setting :: proc(config: shared.Config, key: string, least, most: f64) -> Maybe(f64) {
	value, ok := gantt_value(config, key).(f64)
	return ok && layout.is_finite(value) ? js_min(most, js_max(least, value)) : nil
}

@(private = "file")
text :: proc(config: shared.Config, key: string) -> Maybe(string) {
	value, ok := gantt_value(config, key).(string)
	return ok ? value : nil
}

@(private = "file")
flag :: proc(config: shared.Config, key: string) -> bool {
	value, ok := gantt_value(config, key).(bool)
	return ok && value
}

// const RE_BREAK = /<br\s*\/?>/gi;
@(private = "file")
replace_breaks :: proc(raw: string) -> string {
	b := strings.builder_make(0, len(raw))
	for i := 0; i < len(raw); {
		if raw[i] == '<' && common.word_at(raw, i + 1, "br") {
			e := i + 3
			for e < len(raw) {
				r, w := shared.decode_at(raw, e)
				if !shared.is_space(r) {
					break
				}
				e += w
			}
			if e < len(raw) && raw[e] == '/' {
				e += 1
			}
			if e < len(raw) && raw[e] == '>' {
				strings.write_byte(&b, ' ')
				i = e + 1
				continue
			}
		}
		strings.write_byte(&b, raw[i])
		i += 1
	}
	return strings.to_string(b)
}

// A task label sits on one row, so only its first line is kept.
@(private = "file")
one_line :: proc(raw: string, measurer: shared.Text_Measurer, size: f64) -> shared.Label {
	label := shared.layout_label(replace_breaks(raw), false, measurer, size, 4000)
	if len(label.lines) <= 1 {
		return label
	}
	label.lines = label.lines[:1]
	label.widths = label.widths[:1]
	label.width = label.widths[0]
	label.height = label.line_height
	return label
}

// Whether scheduling gave the task a start and an end. One that waits on a task that never resolves has neither.
@(private = "file")
scheduled :: proc(task: ^Gantt_Task) -> bool {
	start, has_start := task.start_time.?
	end, has_end := task.end_time.?
	return has_start && has_end && layout.is_finite(start) && layout.is_finite(end)
}

// Mermaid's compact mode: within a section, a task goes on the first row that is free when it starts.
@(private = "file")
pack_rows :: proc(tasks: []^Gantt_Task, offset: int, row_of: ^map[^Gantt_Task]int) -> int {
	sorted := make([dynamic]^Gantt_Task)
	for task in tasks {
		if scheduled(task) {
			append(&sorted, task)
		}
	}
	layout.js_sort(sorted[:], proc(a, b: ^Gantt_Task, _: rawptr) -> f64 {
		d := a.start_time.? - b.start_time.?
		return d != 0 && !math.is_nan(d) ? d : f64(a.order - b.order)
	}, nil)
	free := make([dynamic]f64)
	for task in sorted {
		start := task.start_time.?
		row := 0
		for row < len(free) && start < free[row] {
			row += 1
		}
		if row == len(free) {
			append(&free, task.end_time.?)
		} else {
			free[row] = task.end_time.?
		}
		row_of[task] = offset + row
	}
	rows := len(free)
	for task in tasks {
		if task not_in row_of {
			row_of[task] = offset + rows
			rows += 1
		}
	}
	return max(rows, 1)
}

@(private = "file")
Bar :: struct {
	task:    ^Gantt_Task,
	label:   shared.Label,
	row:     int,
	x0:      f64,
	x1:      f64,
	label_x: f64,
	inside:  bool,
}

@(private = "file")
Scale :: struct {
	left, plot_width, start, scale: f64,
}

@(private = "file")
x_of :: proc(s: Scale, t: f64) -> f64 {
	return s.scale == 0 ? s.left + s.plot_width / 2 : s.left + (t - s.start) * s.scale
}

render_gantt :: proc(model: ^Gantt_Db, config: shared.Config, options: shared.Render_Options) -> (rendered: shared.Rendered, err: ^shared.Error) {
	size := options.font_size.? or_else 16
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	now := clock(options.now)
	// Dates are local times of the zone of the options, for this render.
	outer_zone := zone_in_use()
	use_zone(options.time_zone)
	defer restore_zone(outer_zone)

	label_size := setting(config, "fontSize", 4, 72).? or_else shared.js_round(size * 0.8125)
	section_size := setting(config, "sectionFontSize", 4, 72).? or_else label_size
	tick_size := shared.js_round(size * 0.75)
	bar_height := setting(config, "barHeight", 4, 400).? or_else shared.js_round(label_size * 1.85)
	bar_gap := setting(config, "barGap", 0, 400).? or_else shared.js_round(bar_height / 4)
	row_height := bar_height + bar_gap
	section_styles := shared.js_round(setting(config, "numberSectionStyles", 1, 1000).? or_else 4)
	compact := model.display_mode == "compact"
	top_axis := model.top_axis || flag(config, "topAxis")

	tasks := get_tasks(model, now) or_return
	row_tasks := make([dynamic]^Gantt_Task)
	verts := make([dynamic]^Gantt_Task)
	for task in tasks {
		if !task.vert {
			append(&row_tasks, task)
		} else if scheduled(task) {
			append(&verts, task)
		}
	}

	categories := make(map[string]int)
	category_keys := make([dynamic]string)
	for task in row_tasks {
		if task.section not_in categories {
			categories[task.section] = len(category_keys)
			append(&category_keys, task.section)
		}
	}

	row_of := make(map[^Gantt_Task]int)
	row_section := make([dynamic]string)
	if compact {
		groups := make(map[string][dynamic]^Gantt_Task)
		group_keys := make([dynamic]string)
		for task in row_tasks {
			if task.section not_in groups {
				groups[task.section] = make([dynamic]^Gantt_Task)
				append(&group_keys, task.section)
			}
			append(&groups[task.section], task)
		}
		for section in group_keys {
			rows := pack_rows(groups[section][:], len(row_section), &row_of)
			for _ in 0 ..< rows {
				append(&row_section, section)
			}
		}
	} else {
		for task in row_tasks {
			row_of[task] = len(row_section)
			append(&row_section, task.section)
		}
	}
	row_count := len(row_section)

	start := math.inf_f64(1)
	stop := math.inf_f64(-1)
	for task in tasks {
		if !scheduled(task) {
			continue
		}
		start = js_min(start, task.start_time.?)
		stop = js_max(stop, task.end_time.?)
	}
	has_plot := start <= stop

	title := shared.layout_label(model.title.? or_else "", false, measurer, size, 4000, {.Bold})
	title_height := title.height > 0 ? title.height + 16 : 0
	acc := shared.Accessible {
		acc_title = model.acc_title.? or_else "",
		acc_descr = model.acc_descr.? or_else "",
	}

	if !has_plot {
		width := math.ceil(js_max(title.width, 1) + 2 * pad)
		height := math.ceil(js_max(title.height, 1) + 2 * pad)
		content := shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`)
		return {shared.svg_document("gantt", width, height, size, options, acc, content), width, height, nil}, nil
	}

	section_labels := make(map[string]shared.Label)
	section_width: f64 = 0
	for section in category_keys {
		label := shared.layout_label(section, false, measurer, section_size, 180)
		section_labels[section] = label
		section_width = js_max(section_width, label.width)
	}

	axis_format := model.axis_format
	if axis_format == "" {
		axis_format = model.date_format == "D" ? "%d" : (text(config, "axisFormat").? or_else "%Y-%m-%d")
	}
	sample_width := js_max(
		shared.measure(measurer, time_format(axis_format, start), tick_size, {}),
		shared.measure(measurer, time_format(axis_format, stop), tick_size, {}),
	)

	left := pad + (setting(config, "leftPadding", 0, 2000).? or_else js_max(section_width > 0 ? section_width + 24 : 0, sample_width / 2))
	right_padding := setting(config, "rightPadding", 0, 2000).? or_else js_max(16, sample_width / 2)
	target := common.cap_width(options, setting(config, "useWidth", 100, 20000).? or_else WIDTH, 280)
	plot_width := js_max(MIN_PLOT, target - left - right_padding - pad)
	right := left + plot_width
	scale := Scale {
		left       = left,
		plot_width = plot_width,
		start      = start,
		scale      = stop > start ? plot_width / (stop - start) : 0,
	}

	tick_height := shared.js_round(tick_size * 1.75)
	top_padding := setting(config, "topPadding", 0, 2000)
	grid_start := setting(config, "gridLineStartPadding", 0, 2000)
	head_height := pad + title_height + (top_axis ? tick_height : 0)
	plot_top := js_max(head_height, top_padding.? or_else 0)
	// Mermaid starts its grid lines above the first row by the difference between these two settings.
	// Here that only uses room a larger `topPadding` leaves free.
	grid_lead: f64 = 0
	if tp, ok := top_padding.?; ok {
		if gs, has := grid_start.?; has {
			grid_lead = js_max(0, js_min(tp - gs, plot_top - head_height))
		}
	}
	plot_height := f64(max(row_count, 1)) * row_height
	plot_bottom := plot_top + plot_height

	// Bars and where their labels go: inside when they fit, otherwise beside the bar on the side with room.
	bars := make([dynamic]Bar)
	extent := right + right_padding
	for task in row_tasks {
		label := one_line(task.task, measurer, label_size)
		row := row_of[task]
		if !scheduled(task) {
			label_x := left + LABEL_GAP + label.width / 2
			extent = js_max(extent, label_x + label.width / 2)
			append(&bars, Bar{task, label, row, math.nan_f64(), math.nan_f64(), label_x, false})
			continue
		}
		x0 := x_of(scale, task.start_time.?)
		x1 := js_max(x_of(scale, task.render_end_time.? or_else task.end_time.?), x0 + (task.milestone ? 0 : 2))
		if task.milestone {
			mid := x0 + (x_of(scale, task.end_time.?) - x0) / 2
			x0 = mid - bar_height / 2
			x1 = mid + bar_height / 2
		}
		inside := !task.milestone && label.width + 2 * LABEL_GAP <= x1 - x0
		label_x := (x0 + x1) / 2
		if !inside {
			fits_right := x1 + LABEL_GAP + label.width <= right + right_padding
			fits_left := x0 - LABEL_GAP - label.width >= left
			label_x = fits_right || !fits_left ? x1 + LABEL_GAP + label.width / 2 : x0 - LABEL_GAP - label.width / 2
			extent = js_max(extent, label_x + label.width / 2)
		}
		append(&bars, Bar{task, label, row, x0, x1, label_x, inside})
	}

	interval := model.tick_interval.? or_else ""
	if interval == "" {
		interval = text(config, "tickInterval").? or_else ""
	}
	weekday := model.weekday.? or_else (text(config, "weekday").? or_else "sunday")
	count := js_max(2, js_min(10, math.floor(plot_width / (sample_width + 24))))
	ticks, has_ticks := interval_ticks(interval, weekday, start, stop, math.ceil(plot_width / 3))
	if !has_ticks {
		ticks = auto_ticks(start, stop, count)
	}

	grid := strings.builder_make()
	axis_bottom := strings.builder_make()
	axis_top := strings.builder_make()
	last_right := math.inf_f64(-1)
	last_label := ""
	bottom_y := plot_bottom + tick_height / 2 + 2
	top_y := plot_top - grid_lead - tick_height / 2 - 2
	for t in ticks {
		tx := x_of(scale, t)
		strings.write_string(&grid, strings.concatenate({"M", num(tx), ",", num(plot_top - grid_lead), "V", num(plot_bottom)}))
		label := time_format(axis_format, t)
		width := shared.measure(measurer, label, tick_size, {})
		// A label is skipped when it would run into the one before it or only repeat it; its grid line stays.
		if tx - width / 2 < last_right + 8 || label == last_label {
			continue
		}
		last_right = tx + width / 2
		last_label = label
		extent = js_max(extent, last_right)
		body := strings.concatenate({`text-anchor="middle">`, shared.esc(label), "</text>"})
		strings.write_string(&axis_bottom, strings.concatenate({`<text x="`, num(tx), `" y="`, num(bottom_y + tick_size * 0.35), `" `, body}))
		if top_axis {
			strings.write_string(&axis_top, strings.concatenate({`<text x="`, num(tx), `" y="`, num(top_y + tick_size * 0.35), `" `, body}))
		}
	}

	// Vertical markers take no row. Their labels go under the axis, on as many lines as it takes to keep them apart.
	vert_lines := strings.builder_make()
	vert_labels := strings.builder_make()
	vert_ends := make([dynamic]f64)
	vert_top := plot_bottom + tick_height + 4
	vert_line := shared.js_round(label_size * 1.5)
	sorted_verts := make([]^Gantt_Task, len(verts))
	copy(sorted_verts, verts[:])
	layout.js_sort(sorted_verts, proc(a, b: ^Gantt_Task, _: rawptr) -> f64 {
		return a.start_time.? - b.start_time.?
	}, nil)
	for task in sorted_verts {
		vx := x_of(scale, task.start_time.?)
		label := one_line(task.task, measurer, label_size)
		cx := js_max(pad + label.width / 2, vx)
		line := 0
		for line < len(vert_ends) && cx - label.width / 2 < vert_ends[line] + 8 {
			line += 1
		}
		if line == len(vert_ends) {
			append(&vert_ends, cx + label.width / 2)
		} else {
			vert_ends[line] = cx + label.width / 2
		}
		extent = js_max(extent, vert_ends[line])
		strings.write_string(
			&vert_lines,
			strings.concatenate(
				{`<path class="diagram-vert" data-id="`, shared.esc_text(task.id), `" d="M`, num(vx), ",", num(plot_top - grid_lead), "V", num(plot_bottom), `"/>`},
			),
		)
		strings.write_string(
			&vert_labels,
			shared.label_svg(
				label,
				cx,
				vert_top + f64(line) * vert_line + vert_line / 2,
				strings.concatenate({` class="diagram-vert-label" data-id="`, shared.esc_text(task.id), `"`}),
			),
		)
	}

	width := math.ceil(js_max(extent, pad + title.width) + pad)
	height := math.ceil(plot_bottom + tick_height + (len(vert_ends) > 0 ? 4 + f64(len(vert_ends)) * vert_line : 0) + pad)

	// Section bands, one per run of rows that share a section, shaded on alternate sections.
	bands := strings.builder_make()
	section_out := strings.builder_make()
	for row := 0; row < row_count; {
		section := row_section[row]
		end := row + 1
		for end < row_count && row_section[end] == section {
			end += 1
		}
		index := math.mod(f64(categories[section]), section_styles)
		y := plot_top + f64(row) * row_height
		h := f64(end - row) * row_height
		if len(category_keys) > 1 || section != "" {
			strings.write_string(
				&bands,
				strings.concatenate(
					{
						`<rect class="diagram-section diagram-section-`,
						shared.js_number(index),
						`" x="0" y="`,
						num(y),
						`" width="`,
						shared.js_number(width),
						`" height="`,
						num(h),
						`" fill="`,
						math.mod(index, 2) == 0 ? "var(--_s)" : "none",
						`"/>`,
					},
				),
			)
		}
		label := section_labels[section]
		strings.write_string(
			&section_out,
			shared.label_svg(
				label,
				pad + 8 + label.width / 2,
				y + h / 2,
				strings.concatenate({` class="diagram-section-label" data-id="`, shared.esc_text(section), `"`}),
				options.icons,
			),
		)
		row = end
	}

	// Excluded days, as Mermaid marks them: a day at a time from the first task's start, and not at all
	// when the chart spans more than five years.
	excluded := strings.builder_make()
	if (len(model.excludes) > 0 || len(model.includes) > 0) && add(time_clip(start), 6, .y) > stop {
		from, to: Maybe(f64)
		flush :: proc(from, to: ^Maybe(f64), excluded: ^strings.Builder, scale: Scale, left, right, plot_top, plot_height: f64) {
			f, has_from := from.?
			t, has_to := to.?
			if !has_from || !has_to {
				return
			}
			day_start := set_hours(f, 0, 0, 0, 0)
			day_end := set_hours(t, 23, 59, 59, 999)
			ex0 := js_max(left, x_of(scale, day_start))
			ex1 := js_min(right, x_of(scale, day_end))
			if ex1 > ex0 {
				strings.write_string(
					excluded,
					strings.concatenate({`<rect x="`, num(ex0), `" y="`, num(plot_top), `" width="`, num(ex1 - ex0), `" height="`, num(plot_height), `"/>`}),
				)
			}
			from^ = nil
			to^ = nil
		}
		for day := time_clip(start); day <= stop; day = add_days(day, 1) {
			invalid := is_invalid_date(model, day) or_return
			if invalid {
				if from == nil {
					from = day
				}
				to = day
			} else {
				flush(&from, &to, &excluded, scale, left, right, plot_top, plot_height)
			}
		}
		flush(&from, &to, &excluded, scale, left, right, plot_top, plot_height)
	}

	links := make([dynamic]shared.Link_Info)
	tasks_out := strings.builder_make()
	for bar in bars {
		task := bar.task
		cy := plot_top + f64(bar.row) * row_height + row_height / 2
		state := task.active ? "active" : task.done ? "done" : ""
		classes := strings.builder_make()
		strings.write_string(&classes, "diagram-task")
		if state != "" {
			strings.write_string(&classes, " diagram-")
			strings.write_string(&classes, state)
		}
		if task.crit {
			strings.write_string(&classes, " diagram-crit")
		}
		if task.milestone {
			strings.write_string(&classes, " diagram-milestone")
		}
		for c in task.classes {
			if c == "clickable" {
				strings.write_string(&classes, " diagram-clickable")
				break
			}
		}

		shape := ""
		text_fill := ""
		if math.is_nan(bar.x0) {
			strings.write_string(&classes, " diagram-unscheduled")
			text_fill = ` fill="var(--_m)"`
		} else {
			// A critical task takes the critical color in place of the accent. Done, it keeps the fill
			// of finished work and only its border is in that color.
			color := task.crit ? shared.CRITICAL : "var(--_c)"
			paint :=
				state == "done" ? `fill="var(--_a)"` : state == "active" ? strings.concatenate({`fill="`, color, `" fill-opacity="0.25"`}) : strings.concatenate({`fill="`, color, `"`})
			stroke := strings.concatenate({`stroke="`, state == "done" && !task.crit ? "var(--_b)" : color, `"`})
			if task.milestone {
				cx := (bar.x0 + bar.x1) / 2
				r := bar_height / 2
				shape = strings.concatenate(
					{
						`<path d="M`,
						num(cx),
						",",
						num(cy - r),
						"L",
						num(cx + r),
						",",
						num(cy),
						"L",
						num(cx),
						",",
						num(cy + r),
						"L",
						num(cx - r),
						",",
						num(cy),
						`Z" `,
						paint,
						" ",
						stroke,
						` stroke-linejoin="round"/>`,
					},
				)
			} else {
				shape = strings.concatenate(
					{
						`<rect x="`,
						num(bar.x0),
						`" y="`,
						num(cy - bar_height / 2),
						`" width="`,
						num(bar.x1 - bar.x0),
						`" height="`,
						num(bar_height),
						`" `,
						paint,
						" ",
						stroke,
						shared.ROUNDED,
						"/>",
					},
				)
			}
			if bar.inside {
				text_fill = state == "" ? ` fill="var(--_bg)"` : ""
			} else if state == "done" {
				text_fill = ` fill="var(--_m)"`
			}
		}

		body := strings.concatenate({shape, shared.label_svg(bar.label, bar.label_x, cy, strings.concatenate({` class="diagram-label"`, text_fill}))})
		if url, ok := model.links[task.id]; ok {
			body = shared.linked(body, url, task.id, &links, options)
		}
		strings.write_string(
			&tasks_out,
			strings.concatenate({`<g class="`, strings.to_string(classes), `" data-id="`, shared.esc_text(task.id), `">`, body, "</g>"}),
		)
	}

	today := ""
	if model.today_marker != "off" && now >= start && now <= stop && stop > start {
		tx := x_of(scale, now)
		top := plot_top - grid_lead
		style := model.today_marker != "" ? shared.resolve_style(strings.split(model.today_marker, ",")).line : ""
		today = strings.concatenate(
			{
				`<g class="diagram-today"><path d="M`,
				num(tx),
				",",
				num(top),
				"V",
				num(plot_bottom),
				`" fill="none" stroke="var(--_c)" stroke-width="2"`,
				style,
				"/>",
				style != "" ? "" : strings.concatenate({`<path d="M`, num(tx - 4), ",", num(top - 5), "H", num(tx + 4), "L", num(tx), ",", num(top + 1), `Z" fill="var(--_c)"/>`}),
				"</g>",
			},
		)
	}

	axis_line := strings.concatenate(
		{
			"M",
			num(left),
			",",
			num(plot_bottom),
			"H",
			num(right),
			top_axis ? strings.concatenate({"M", num(left), ",", num(plot_top - grid_lead), "H", num(right)}) : "",
		},
	)
	content := strings.builder_make()
	strings.write_string(&content, shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`))
	if strings.builder_len(bands) > 0 {
		strings.write_string(&content, `<g class="diagram-sections">`)
		strings.write_string(&content, strings.to_string(bands))
		strings.write_string(&content, "</g>")
	}
	if strings.builder_len(excluded) > 0 {
		strings.write_string(&content, `<g class="diagram-excluded" fill="var(--_a)">`)
		strings.write_string(&content, strings.to_string(excluded))
		strings.write_string(&content, "</g>")
	}
	strings.write_string(&content, `<g class="diagram-grid" fill="none"><path d="`)
	strings.write_string(&content, strings.to_string(grid))
	strings.write_string(&content, `" stroke="var(--_b)" stroke-dasharray="1 3"/><path d="`)
	strings.write_string(&content, axis_line)
	strings.write_string(&content, `" stroke="var(--_b)"/></g>`)
	if strings.builder_len(vert_lines) > 0 {
		strings.write_string(&content, `<g class="diagram-verts" fill="none" stroke="var(--_l)" stroke-width="1.5" stroke-dasharray="4 3">`)
		strings.write_string(&content, strings.to_string(vert_lines))
		strings.write_string(&content, "</g>")
	}
	strings.write_string(&content, today)
	strings.write_string(&content, strings.concatenate({`<g class="diagram-tasks" font-size="`, num(label_size), `">`, strings.to_string(tasks_out), "</g>"}))
	strings.write_string(
		&content,
		strings.concatenate({`<g class="diagram-section-labels" font-size="`, num(section_size), `">`, strings.to_string(section_out), "</g>"}),
	)
	strings.write_string(
		&content,
		strings.concatenate(
			{`<g class="diagram-axis" font-size="`, shared.js_number(tick_size), `" fill="var(--_m)">`, strings.to_string(axis_bottom), strings.to_string(axis_top), "</g>"},
		),
	)
	if strings.builder_len(vert_labels) > 0 {
		strings.write_string(&content, strings.concatenate({`<g class="diagram-vert-labels" font-size="`, num(label_size), `">`, strings.to_string(vert_labels), "</g>"}))
	}

	return {shared.svg_document("gantt", width, height, size, options, acc, strings.to_string(content)), width, height, links[:]}, nil
}
