// Port of src/diagrams/eventmodeling/render.ts.
package diagram_eventmodeling

import "core:math"
import "core:slice"
import "core:strings"
import shared "../../shared"
import common "../common"

// Series slot for each kind of entity. A UI has none and is drawn plain.
@(private = "file")
series_of :: proc(kind: Entity_Kind) -> (int, bool) {
	#partial switch kind {
	case .command:
		return 0, true
	case .event:
		return 1, true
	case .readmodel:
		return 2, true
	case .processor:
		return 6, true
	}
	return 0, false
}

@(private = "file")
BOX_PAD_X :: 12
@(private = "file")
BOX_PAD_Y :: 10
@(private = "file")
BOX_MIN_WIDTH :: 96
@(private = "file")
BOX_GAP :: 16
@(private = "file")
STAGGER :: 80
@(private = "file")
LANE_PAD :: 12
@(private = "file")
LANE_GAP :: 8
@(private = "file")
DATA_COLUMNS :: 48
@(private = "file")
NOTE_COLUMNS :: 80
@(private = "file")
CARD_GAP :: 8

@(private = "file")
Placed :: struct {
	box:  ^Em_Box,
	name: shared.Label,
	data: []string,
	x:    f64,
	y:    f64,
	w:    f64,
	h:    f64,
}

@(private = "file")
Band :: struct {
	lane:  ^Em_Lane,
	label: shared.Label,
	right: f64,
	y:     f64,
	h:     f64,
}

// Splits text into lines of at most `columns` characters, keeping its own line breaks.
@(private = "file")
hard_wrap :: proc(text: string, columns: int) -> []string {
	out := make([dynamic]string)
	for line in strings.split(shared.decode_entities(text), "\n") {
		if shared.utf16_len(line) <= columns {
			append(&out, line)
			continue
		}
		starts := make([dynamic]int)
		for i := 0; i < len(line); i += shared.width_at(line, i) {
			append(&starts, i)
		}
		if len(starts) <= columns {
			append(&out, line)
			continue
		}
		append(&starts, len(line))
		count := len(starts) - 1
		for i := 0; i < count; i += columns {
			append(&out, line[starts[i]:starts[min(i + columns, count)]])
		}
	}
	return out[:]
}

@(private = "file")
lines :: proc(rows: []string, x: f64, y: f64, step: f64, attrs: string) -> string {
	body := strings.builder_make()
	for row, i in rows {
		if row != "" {
			strings.write_string(&body, `<tspan x="`)
			strings.write_string(&body, shared.num(x))
			strings.write_string(&body, `" y="`)
			strings.write_string(&body, shared.num(y + f64(i) * step))
			strings.write_string(&body, `">`)
			strings.write_string(&body, shared.esc(row))
			strings.write_string(&body, "</tspan>")
		}
	}
	if strings.builder_len(body) == 0 {
		return ""
	}
	return strings.concatenate({"<text", attrs, ` xml:space="preserve">`, strings.to_string(body), "</text>"})
}

@(private = "file")
Drawn :: struct {
	model:   ^Event_Modeling_Model,
	options: shared.Render_Options,
}

render_event_model :: proc(model: ^Event_Modeling_Model, _config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	drawn := Drawn{model, options}
	return common.turn_to_fit(options, proc(data: rawptr, down: bool) -> (shared.Rendered, ^shared.Error) {
			d := (^Drawn)(data)
			return draw(d.model, d.options, down), nil
		}, &drawn)
}

@(private = "file")
measurer_of :: proc(options: shared.Render_Options) -> shared.Text_Measurer {
	return options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
}

@(private = "file")
widest :: proc(measurer: shared.Text_Measurer, rows: []string, font_size: f64, style: shared.Style) -> f64 {
	width: f64 = 0
	for row in rows {
		width = max(width, shared.measure(measurer, row, font_size, style))
	}
	return width
}

@(private = "file")
accessible :: proc(model: ^Event_Modeling_Model) -> shared.Accessible {
	return {acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""}
}

@(private = "file")
edge_open :: proc(b: ^strings.Builder, source, target: ^Em_Box) {
	strings.write_string(b, `<g class="diagram-edge" data-id="`)
	strings.write_string(b, shared.esc_text(source.id))
	strings.write_byte(b, '-')
	strings.write_string(b, shared.esc_text(target.id))
	strings.write_string(b, `"><path d="`)
}

@(private = "file")
draw :: proc(model: ^Event_Modeling_Model, options: shared.Render_Options, down: bool) -> shared.Rendered {
	if down {
		return vertical_event_model(model, options)
	}
	size := options.font_size.? or_else 16
	name_size := shared.js_round(size * 0.875)
	small := shared.js_round(size * 0.8125)
	mono := shared.js_round(size * 0.75)
	mono_step := shared.js_round(mono * 1.4)
	small_step := shared.js_round(small * 1.5)
	measurer := measurer_of(options)
	pad := options.padding.? or_else 8

	bands := make([]Band, len(model.lanes))
	band_of := make(map[^Em_Lane]int)
	label_column: f64 = 0
	for lane, i in model.lanes {
		label := shared.layout_label(lane.label, false, measurer, small, 4000, {.Bold})
		label_column = max(label_column, label.width)
		bands[i] = {lane, label, math.inf_f64(-1), 0, 0}
		band_of[lane] = i
	}
	label_column += 2 * LANE_PAD

	// Time runs left to right. A frame in a new lane starts under the end of the one before it,
	// so the arrow between them can drop straight down; a frame in the same lane follows on.
	placed := make([]Placed, len(model.boxes))
	by_box := make(map[^Em_Box]int)
	previous: ^Placed
	for box, k in model.boxes {
		band := &bands[band_of[box.lane]]
		name := shared.layout_label(box.name, false, measurer, name_size, 4000, {.Bold})
		data: []string
		if d, ok := box.data.?; ok && d != "" {
			data = hard_wrap(d, DATA_COLUMNS)
		}
		w := max(f64(BOX_MIN_WIDTH), max(name.width, widest(measurer, data, mono, {.Mono})) + 2 * BOX_PAD_X)
		h := 2 * BOX_PAD_Y + name.height + (len(data) > 0 ? 6 + f64(len(data)) * mono_step : 0)
		x: f64 = 0
		if previous != nil {
			stagger := previous.x + max(previous.w / 2, previous.w - STAGGER)
			x = previous.box.lane == box.lane ? band.right + BOX_GAP : max(stagger, band.right + BOX_GAP)
		}
		placed[k] = {box, name, data, x, 0, w, h}
		band.right = x + w
		band.h = max(band.h, h)
		by_box[box] = k
		previous = &placed[k]
	}

	content_right: f64 = 0
	for item in placed {
		content_right = max(content_right, item.x + item.w)
	}
	lane_width := label_column + content_right + LANE_PAD

	title := shared.layout_label(model.title.? or_else "", false, measurer, size, 4000, {.Bold})
	title_height := title.height > 0 ? title.height + 12 : 0
	left := pad
	top := pad + title_height

	y := top
	lanes := strings.builder_make()
	small_text := shared.js_number(small)
	for &band in bands {
		band.y = y
		band.h += 2 * LANE_PAD
		strings.write_string(&lanes, `<g class="diagram-cluster diagram-em-lane" data-id="`)
		strings.write_string(&lanes, shared.esc_text(band.lane.label))
		strings.write_string(&lanes, `"><rect x="`)
		strings.write_string(&lanes, shared.num(left))
		strings.write_string(&lanes, `" y="`)
		strings.write_string(&lanes, shared.num(y))
		strings.write_string(&lanes, `" width="`)
		strings.write_string(&lanes, shared.num(lane_width))
		strings.write_string(&lanes, `" height="`)
		strings.write_string(&lanes, shared.num(band.h))
		strings.write_string(&lanes, `" fill="var(--_s)"`)
		strings.write_string(&lanes, shared.ROUNDED)
		strings.write_string(&lanes, "/>")
		strings.write_string(
			&lanes,
			shared.label_svg(
				band.label,
				left + LANE_PAD + band.label.width / 2,
				y + band.h / 2,
				strings.concatenate({` class="diagram-cluster-label" font-size="`, small_text, `" font-weight="var(--_hw)" fill="var(--_m)"`}),
			),
		)
		strings.write_string(&lanes, "</g>")
		y += band.h + LANE_GAP
	}
	bottom := len(bands) > 0 ? y - LANE_GAP : top

	nodes := strings.builder_make()
	name_attrs := strings.concatenate({` class="diagram-label" font-size="`, shared.js_number(name_size), `" font-weight="var(--_hw)"`})
	data_attrs := strings.concatenate({` class="diagram-em-data" font-family="`, shared.FONT_MONO, `" font-size="`, shared.js_number(mono), `"`})
	for &item in placed {
		band := &bands[band_of[item.box.lane]]
		item.x += left + label_column
		item.y = band.y + (band.h - item.h) / 2
		series, has_series := series_of(item.box.kind)
		frame := strings.concatenate(
			{`x="`, shared.num(item.x), `" y="`, shared.num(item.y), `" width="`, shared.num(item.w), `" height="`, shared.num(item.h), `"`},
		)
		shape: string
		if !has_series {
			shape = strings.concatenate({"<rect ", frame, ` fill="var(--_bg)" stroke="var(--_b)"`, shared.ROUNDED, "/>"})
		} else {
			color := shared.series_color(series)
			shape = strings.concatenate(
				{
					"<rect ",
					frame,
					` fill="var(--_bg)"`,
					shared.ROUNDED,
					"/><rect ",
					frame,
					` fill="`,
					color,
					`" fill-opacity="0.22" stroke="`,
					color,
					`"`,
					shared.ROUNDED,
					"/>",
				},
			)
		}
		name_y := item.y + BOX_PAD_Y + item.name.height / 2
		text := strings.concatenate(
			{
				shared.label_svg(item.name, item.x + item.w / 2, name_y, name_attrs),
				lines(item.data, item.x + BOX_PAD_X, item.y + BOX_PAD_Y + item.name.height + 6 + mono_step / 2 + mono * 0.35, mono_step, data_attrs),
			},
		)
		strings.write_string(&nodes, `<g class="diagram-node diagram-em-`)
		strings.write_string(&nodes, ENTITY_KIND_NAMES[item.box.kind])
		strings.write_string(&nodes, item.box.reset ? ` diagram-em-reset" data-id="` : `" data-id="`)
		strings.write_string(&nodes, shared.esc_text(item.box.id))
		strings.write_string(&nodes, `">`)
		strings.write_string(&nodes, shape)
		strings.write_string(&nodes, text)
		strings.write_string(&nodes, "</g>")
	}

	edges := strings.builder_make()
	trim := shared.marker_trim("arrow_point")
	for relation in model.relations {
		si, has_s := by_box[relation.source]
		ti, has_t := by_box[relation.target]
		if !has_s || !has_t || si == ti {
			continue
		}
		s := &placed[si]
		t := &placed[ti]
		d: string
		head: string
		if s.box.lane == t.box.lane {
			// Along the lane, from the side of one box to the side of the other.
			forward := t.x >= s.x
			sx := forward ? s.x + s.w : s.x
			tx := forward ? t.x : t.x + t.w
			sy := s.y + s.h / 2
			ty := t.y + t.h / 2
			dir: f64 = tx >= sx ? 1 : -1
			d = strings.concatenate({"M", shared.num(sx), ",", shared.num(sy), "L", shared.num(tx - dir * trim), ",", shared.num(ty)})
			head = shared.marker("arrow_point", tx, ty, dir, 0, "var(--_l)")
		} else {
			// Between lanes, straight down or up where the boxes overlap, else in an S.
			going_down := t.y > s.y
			from := max(s.x, t.x)
			to := min(s.x + s.w, t.x + t.w)
			inset :: proc(w: f64) -> f64 {
				return min(24, w / 4)
			}
			sx := to - from >= 16 ? (from + to) / 2 : t.x > s.x ? s.x + s.w - inset(s.w) : s.x + inset(s.w)
			tx := to - from >= 16 ? sx : t.x > s.x ? t.x + inset(t.w) : t.x + t.w - inset(t.w)
			sy := going_down ? s.y + s.h : s.y
			ty := going_down ? t.y : t.y + t.h
			dir: f64 = going_down ? 1 : -1
			end := ty - dir * trim
			mid := (sy + end) / 2
			if sx == tx {
				d = strings.concatenate({"M", shared.num(sx), ",", shared.num(sy), "V", shared.num(end)})
			} else {
				d = strings.concatenate(
					{
						"M",
						shared.num(sx),
						",",
						shared.num(sy),
						"C",
						shared.num(sx),
						",",
						shared.num(mid),
						" ",
						shared.num(tx),
						",",
						shared.num(mid),
						" ",
						shared.num(tx),
						",",
						shared.num(end),
					},
				)
			}
			head = shared.marker("arrow_point", tx, ty, 0, dir, "var(--_l)")
		}
		edge_open(&edges, relation.source, relation.target)
		strings.write_string(&edges, d)
		strings.write_string(&edges, `" fill="none" stroke="var(--_l)"/>`)
		strings.write_string(&edges, head)
		strings.write_string(&edges, "</g>")
	}

	// Notes and given/when/then specifications, listed under the lanes with the frame they belong to.
	names := make(map[string]string)
	for box in model.boxes {
		names[box.id] = box.name
	}
	Cards :: struct {
		out:         strings.Builder,
		right:       f64,
		bottom:      ^f64,
		bands:       int,
		measurer:    shared.Text_Measurer,
		names:       ^map[string]string,
		small:       f64,
		small_step:  f64,
		left:        f64,
	}
	cards := Cards {
		out        = strings.builder_make(),
		bottom     = &bottom,
		bands      = len(bands),
		measurer   = measurer,
		names      = &names,
		small      = small,
		small_step = small_step,
		left       = left,
	}
	card :: proc(c: ^Cards, kind: string, heading: string, frame: string, rows: []string) {
		known, has := c.names[frame]
		head := shared.layout_label(
			strings.concatenate({heading, " · ", frame, has ? strings.concatenate({" ", known}) : ""}),
			false,
			c.measurer,
			c.small,
			4000,
			{.Bold},
		)
		w := max(head.width, widest(c.measurer, rows, c.small, {})) + 2 * BOX_PAD_X
		h := 2 * BOX_PAD_Y + head.height + f64(len(rows)) * c.small_step
		cy := c.bottom^ + (strings.builder_len(c.out) == 0 && c.bands == 0 ? 0 : CARD_GAP)
		small := shared.js_number(c.small)
		strings.write_string(&c.out, `<g class="diagram-em-`)
		strings.write_string(&c.out, kind)
		strings.write_string(&c.out, `" data-id="`)
		strings.write_string(&c.out, shared.esc_text(frame))
		strings.write_string(&c.out, `"><rect x="`)
		strings.write_string(&c.out, shared.num(c.left))
		strings.write_string(&c.out, `" y="`)
		strings.write_string(&c.out, shared.num(cy))
		strings.write_string(&c.out, `" width="`)
		strings.write_string(&c.out, shared.num(w))
		strings.write_string(&c.out, `" height="`)
		strings.write_string(&c.out, shared.num(h))
		strings.write_string(&c.out, `" fill="var(--_bg)" stroke="var(--_b)"`)
		strings.write_string(&c.out, shared.ROUNDED)
		strings.write_string(&c.out, "/>")
		strings.write_string(
			&c.out,
			shared.label_svg(
				head,
				c.left + BOX_PAD_X + head.width / 2,
				cy + BOX_PAD_Y + head.height / 2,
				strings.concatenate({` font-size="`, small, `" font-weight="var(--_hw)"`}),
			),
		)
		strings.write_string(
			&c.out,
			lines(
				rows,
				c.left + BOX_PAD_X,
				cy + BOX_PAD_Y + head.height + c.small_step / 2 + c.small * 0.35,
				c.small_step,
				strings.concatenate({` font-size="`, small, `"`}),
			),
		)
		strings.write_string(&c.out, "</g>")
		c.bottom^ = cy + h
		c.right = max(c.right, w)
	}
	for note in model.notes {
		card(&cards, "note", "Note", note.frame, hard_wrap(note.text, NOTE_COLUMNS))
	}
	for spec in model.specifications {
		rows := make([dynamic]string)
		append(&rows, strings.concatenate({"Given  ", strings.join(spec.given, ", ")}))
		if len(spec.when_) > 0 {
			append(&rows, strings.concatenate({"When  ", strings.join(spec.when_, ", ")}))
		}
		append(&rows, strings.concatenate({"Then  ", strings.join(spec.then, ", ")}))
		wrapped := make([dynamic]string)
		for row in rows {
			append(&wrapped, ..hard_wrap(row, NOTE_COLUMNS))
		}
		card(&cards, "specification", "Given / When / Then", spec.frame, wrapped[:])
	}

	width := max(len(bands) > 0 ? lane_width : 0, cards.right, title.width)
	total_width := math.ceil(width + 2 * pad)
	total_height := math.ceil(bottom + pad)
	content := strings.concatenate(
		{
			shared.label_svg(title, total_width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
			strings.to_string(lanes),
			strings.to_string(edges),
			strings.to_string(nodes),
			strings.to_string(cards.out),
		},
	)

	return {
		svg = shared.svg_document("eventmodeling", total_width, total_height, size, options, accessible(model), content),
		width = total_width,
		height = total_height,
	}
}

@(private = "file")
RAIL_GAP :: 8
@(private = "file")
CARD_MIN :: 120
@(private = "file")
ARROW_ROOM :: 20

@(private = "file")
Run :: struct {
	target:   ^Em_Box,
	from, to: int,
}

@(private = "file")
Card_Place :: struct {
	y, h, w: f64,
	index:   int,
	lane:    f64,
}

@(private = "file")
spans_text :: proc(label: shared.Label) -> []string {
	out := make([]string, len(label.lines))
	for line, i in label.lines {
		b := strings.builder_make()
		for span in line {
			strings.write_string(&b, span.text)
		}
		out[i] = strings.to_string(b)
	}
	return out
}

@(private = "file")
vertical_event_model :: proc(model: ^Event_Modeling_Model, options: shared.Render_Options) -> shared.Rendered {
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.875)
	mono := shared.js_round(size * 0.75)
	pad := options.padding.? or_else 8
	measurer := measurer_of(options)
	room := max(160, (options.max_width.? or_else 320) - 2 * pad)
	// A relation that skips a card runs down a rail beside the cards. Relations into one card
	// share a rail; others whose runs overlap take the next rail out, so that no two follow the
	// same line.
	order := make(map[^Em_Box]int)
	for box, index in model.boxes {
		order[box] = index
	}
	runs := make([dynamic]Run)
	run_of := make(map[^Em_Box]int)
	// A relation between neighbouring cards passes the lower card's lane heading.
	passed := make(map[^Em_Box]bool)
	for relation in model.relations {
		s, has_s := order[relation.source]
		t, has_t := order[relation.target]
		if !has_s || !has_t || s == t {
			continue
		}
		if abs(s - t) < 2 {
			passed[model.boxes[max(s, t)]] = true
			continue
		}
		if k, ok := run_of[relation.target]; ok {
			runs[k].from = min(runs[k].from, s)
			runs[k].to = max(runs[k].to, s)
		} else {
			run_of[relation.target] = len(runs)
			append(&runs, Run{relation.target, min(s, t), max(s, t)})
		}
	}
	rail_of := make(map[^Em_Box]int)
	rail_ends := make([dynamic]int)
	sorted := slice.clone(runs[:])
	slice.stable_sort_by(sorted, proc(a, b: Run) -> bool {
		return a.from < b.from
	})
	for run in sorted {
		rail := -1
		for end, i in rail_ends {
			if end < run.from {
				rail = i
				break
			}
		}
		if rail < 0 {
			rail = len(rail_ends)
			append(&rail_ends, run.to)
		} else {
			rail_ends[rail] = run.to
		}
		rail_of[run.target] = rail
	}
	gutter := 24 + RAIL_GAP * f64(max(0, len(rail_ends) - 1))
	// Rails are never shared to save room: past what the width allows, the drawing is wider.
	card_width := max(CARD_MIN, room - gutter)
	text_room := card_width - 2 * BOX_PAD_X
	title := shared.layout_label(model.title.? or_else "", false, measurer, size, room, {.Bold})
	y := pad + (title.height != 0 ? title.height + 12 : 0)
	bottom := pad + title.height
	width := max(title.width, card_width + gutter)
	nodes := strings.builder_make()
	edges := strings.builder_make()
	cards := strings.builder_make()
	placed := make(map[^Em_Box]Card_Place)
	text :: proc(raw: string, measurer: shared.Text_Measurer, font_size: f64, text_room: f64, style := shared.Style{}) -> shared.Label {
		return common.literal_label(shared.decode_entities(raw), measurer, font_size, text_room, style)
	}
	small_text := shared.js_number(small)
	mono_text := shared.js_number(mono)
	for box, index in model.boxes {
		lane_room := box in passed ? text_room - ARROW_ROOM : text_room
		lane := common.break_label(shared.layout_label(box.lane.label, false, measurer, small, lane_room, {.Bold}), measurer, lane_room)
		name := shared.layout_label(box.name, false, measurer, small, text_room - 36, {.Bold})
		data: Maybe(shared.Label)
		if d, ok := box.data.?; ok && d != "" {
			data = text(d, measurer, mono, text_room, {.Mono})
		}
		data_label, has_data := data.?
		w := max(card_width, lane.width + 2 * BOX_PAD_X, name.width + 2 * BOX_PAD_X + 36, (has_data ? data_label.width : 0) + 2 * BOX_PAD_X)
		head_h := lane.height + 12
		h := 2 * BOX_PAD_Y + name.height + (has_data ? data_label.height + 6 : 0)
		series, has_series := series_of(box.kind)
		cy := y + head_h
		frame := strings.concatenate({`x="`, shared.num(pad), `" y="`, shared.num(cy), `" width="`, shared.num(w), `" height="`, shared.num(h), `"`})
		strings.write_string(&nodes, `<g class="diagram-cluster diagram-em-lane" data-id="`)
		strings.write_string(&nodes, shared.esc_text(box.lane.label))
		strings.write_string(&nodes, `">`)
		strings.write_string(
			&nodes,
			common.left_label_svg(
				lane,
				pad + BOX_PAD_X,
				y,
				strings.concatenate({` class="diagram-cluster-label" font-size="`, small_text, `" font-weight="var(--_hw)" fill="var(--_m)"`}),
			),
		)
		strings.write_string(&nodes, `<g class="diagram-node diagram-em-`)
		strings.write_string(&nodes, ENTITY_KIND_NAMES[box.kind])
		strings.write_string(&nodes, box.reset ? ` diagram-em-reset" data-id="` : `" data-id="`)
		strings.write_string(&nodes, shared.esc_text(box.id))
		strings.write_string(&nodes, `"><rect `)
		strings.write_string(&nodes, frame)
		strings.write_string(&nodes, ` fill="var(--_bg)" stroke="var(--_b)"`)
		strings.write_string(&nodes, shared.ROUNDED)
		strings.write_string(&nodes, "/>")
		if has_series {
			color := shared.series_color(series)
			strings.write_string(&nodes, "<rect ")
			strings.write_string(&nodes, frame)
			strings.write_string(&nodes, ` fill="`)
			strings.write_string(&nodes, color)
			strings.write_string(&nodes, `" fill-opacity="0.22" stroke="`)
			strings.write_string(&nodes, color)
			strings.write_string(&nodes, `"`)
			strings.write_string(&nodes, shared.ROUNDED)
			strings.write_string(&nodes, "/>")
		}
		strings.write_string(
			&nodes,
			shared.label_svg(
				name,
				pad + BOX_PAD_X + name.width / 2,
				cy + BOX_PAD_Y + name.height / 2,
				strings.concatenate({` class="diagram-label" font-size="`, small_text, `" font-weight="var(--_hw)"`}),
			),
		)
		strings.write_string(&nodes, `<text class="diagram-em-frame" x="`)
		strings.write_string(&nodes, shared.num(pad + w - BOX_PAD_X))
		strings.write_string(&nodes, `" y="`)
		strings.write_string(&nodes, shared.num(cy + BOX_PAD_Y + small))
		strings.write_string(&nodes, `" text-anchor="end" font-size="`)
		strings.write_string(&nodes, mono_text)
		strings.write_string(&nodes, `" fill="var(--_m)">`)
		strings.write_string(&nodes, shared.esc(box.id))
		strings.write_string(&nodes, "</text>")
		if has_data {
			strings.write_string(
				&nodes,
				lines(
					spans_text(data_label),
					pad + BOX_PAD_X,
					cy + BOX_PAD_Y + name.height + 6 + data_label.line_height / 2 + mono * 0.35,
					data_label.line_height,
					strings.concatenate({` class="diagram-em-data" font-family="`, shared.FONT_MONO, `" font-size="`, mono_text, `"`}),
				),
			)
		}
		strings.write_string(&nodes, "</g></g>")
		placed[box] = {cy, h, w, index, lane.width}
		width = max(width, w + gutter)
		bottom = cy + h
		y = bottom + 28
	}
	trim := shared.marker_trim("arrow_point")
	for relation in model.relations {
		s, has_s := placed[relation.source]
		t, has_t := placed[relation.target]
		if !has_s || !has_t || relation.source == relation.target {
			continue
		}
		going_down := t.y > s.y
		dir: f64 = going_down ? 1 : -1
		sy := going_down ? s.y + s.h : s.y
		ty := going_down ? t.y : t.y + t.h
		d, head: string
		if abs(s.index - t.index) == 1 {
			// The lower card's lane heading sits in the gap, and wraps to leave the arrow room beside it.
			cx := pad + max(min(s.w, t.w) / 2, BOX_PAD_X + (going_down ? t : s).lane + 16)
			d = strings.concatenate({"M", shared.num(cx), ",", shared.num(sy), "V", shared.num(ty - dir * trim)})
			head = shared.marker("arrow_point", cx, ty, 0, dir, "var(--_l)")
		} else {
			rail := pad + width - gutter + 12 + RAIL_GAP * f64(rail_of[relation.target] or_else 0)
			// A card can send one relation and receive another: they leave above and arrive below its middle.
			from := s.y + s.h / 2 - 5
			to := t.y + t.h / 2 + 5
			d = strings.concatenate(
				{
					"M",
					shared.num(pad + s.w),
					",",
					shared.num(from),
					"H",
					shared.num(rail),
					"V",
					shared.num(to),
					"H",
					shared.num(pad + t.w + trim),
				},
			)
			head = shared.marker("arrow_point", pad + t.w, to, -1, 0, "var(--_l)")
		}
		edge_open(&edges, relation.source, relation.target)
		strings.write_string(&edges, d)
		strings.write_string(&edges, `" fill="none" stroke="var(--_l)"/>`)
		strings.write_string(&edges, head)
		strings.write_string(&edges, "</g>")
	}
	names := make(map[string]string)
	for box in model.boxes {
		names[box.id] = box.name
	}
	Card_State :: struct {
		out:       ^strings.Builder,
		y:         ^f64,
		bottom:    ^f64,
		width:     ^f64,
		names:     ^map[string]string,
		measurer:  shared.Text_Measurer,
		small:     f64,
		pad:       f64,
		card_w:    f64,
		text_room: f64,
	}
	state := Card_State{&cards, &y, &bottom, &width, &names, measurer, small, pad, card_width, text_room}
	card :: proc(c: ^Card_State, kind: string, heading: string, frame: string, raw: string) {
		known, has := c.names[frame]
		head := shared.layout_label(
			strings.concatenate({heading, " · ", frame, has ? strings.concatenate({" ", known}) : ""}),
			false,
			c.measurer,
			c.small,
			c.text_room,
			{.Bold},
		)
		body := common.literal_label(shared.decode_entities(raw), c.measurer, c.small, c.text_room)
		w := max(c.card_w, head.width + 2 * BOX_PAD_X, body.width + 2 * BOX_PAD_X)
		h := 2 * BOX_PAD_Y + head.height + body.height
		y := c.y^
		small := shared.js_number(c.small)
		out := c.out
		strings.write_string(out, `<g class="diagram-em-`)
		strings.write_string(out, kind)
		strings.write_string(out, `" data-id="`)
		strings.write_string(out, shared.esc_text(frame))
		strings.write_string(out, `"><rect x="`)
		strings.write_string(out, shared.num(c.pad))
		strings.write_string(out, `" y="`)
		strings.write_string(out, shared.num(y))
		strings.write_string(out, `" width="`)
		strings.write_string(out, shared.num(w))
		strings.write_string(out, `" height="`)
		strings.write_string(out, shared.num(h))
		strings.write_string(out, `" fill="var(--_bg)" stroke="var(--_b)"`)
		strings.write_string(out, shared.ROUNDED)
		strings.write_string(out, "/>")
		strings.write_string(
			out,
			shared.label_svg(
				head,
				c.pad + BOX_PAD_X + head.width / 2,
				y + BOX_PAD_Y + head.height / 2,
				strings.concatenate({` font-size="`, small, `" font-weight="var(--_hw)"`}),
			),
		)
		strings.write_string(
			out,
			lines(
				spans_text(body),
				c.pad + BOX_PAD_X,
				y + BOX_PAD_Y + head.height + body.line_height / 2 + c.small * 0.35,
				body.line_height,
				strings.concatenate({` font-size="`, small, `"`}),
			),
		)
		strings.write_string(out, "</g>")
		c.bottom^ = y + h
		c.y^ = c.bottom^ + CARD_GAP
		c.width^ = max(c.width^, w)
	}
	for note in model.notes {
		card(&state, "note", "Note", note.frame, note.text)
	}
	for spec in model.specifications {
		rows := make([dynamic]string)
		append(&rows, strings.concatenate({"Given  ", strings.join(spec.given, ", ")}))
		if len(spec.when_) > 0 {
			append(&rows, strings.concatenate({"When  ", strings.join(spec.when_, ", ")}))
		}
		append(&rows, strings.concatenate({"Then  ", strings.join(spec.then, ", ")}))
		card(&state, "specification", "Given / When / Then", spec.frame, strings.join(rows[:], "\n"))
	}
	total_width := math.ceil(width + 2 * pad)
	height := math.ceil(bottom + pad)
	content := strings.concatenate(
		{
			shared.label_svg(title, total_width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
			strings.to_string(edges),
			strings.to_string(nodes),
			strings.to_string(cards),
		},
	)
	return {
		svg = shared.svg_document("eventmodeling", total_width, height, size, options, accessible(model), content),
		width = total_width,
		height = height,
	}
}
