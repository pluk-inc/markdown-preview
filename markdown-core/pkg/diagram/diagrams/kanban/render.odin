// Port of src/diagrams/kanban/render.ts.
package diagram_kanban

import "core:math"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

@(private = "file")
COLUMN_GAP :: 12
@(private = "file")
COLUMN_PAD :: 8
@(private = "file")
CARD_PAD :: 10
@(private = "file")
CARD_GAP :: 8
@(private = "file")
META_GAP :: 4
@(private = "file")
ICON_GAP :: 6

// Mermaid names five priorities and gives Medium no color. Matching here ignores case. The high
// ones are marked in the critical color and the low ones in the muted one, the nearer to Medium
// the fainter. They are not series colors, as a theme may put those in any order.
@(private = "file")
priority_color :: proc(priority: string) -> (string, bool) {
	switch priority {
	case "very high":
		return `stroke="` + shared.CRITICAL + `"`, true
	case "high":
		return `stroke="` + shared.CRITICAL + `" opacity="0.5"`, true
	case "low":
		return `stroke="var(--_m)" opacity="0.5"`, true
	case "very low":
		return `stroke="var(--_m)"`, true
	}
	return "", false
}

// Lays out text for a fixed width. A word too long for a line is broken between characters,
// because a card cannot grow sideways to hold it.
@(private = "file")
fit_label :: proc(
	raw: string,
	markdown: bool,
	measurer: shared.Text_Measurer,
	size: f64,
	max: f64,
	base := shared.Style{},
) -> shared.Label {
	label := shared.layout_label(raw, markdown, measurer, size, max, base)
	if label.width <= max {
		return label
	}
	Fit :: struct {
		lines:  [dynamic][]shared.Span,
		widths: [dynamic]f64,
		widest: f64,
		line:   [dynamic]shared.Span,
		width:  f64,
	}
	f := Fit {
		lines  = make([dynamic][]shared.Span),
		widths = make([dynamic]f64),
		line   = make([dynamic]shared.Span),
	}
	commit :: proc(f: ^Fit) {
		append(&f.lines, f.line[:])
		append(&f.widths, f.width)
		f.widest = layout.js_max(f.widest, f.width)
		f.line = make([dynamic]shared.Span)
		f.width = 0
	}
	for i in 0 ..< len(label.lines) {
		if label.widths[i] <= max {
			append(&f.line, ..label.lines[i])
			f.width = label.widths[i]
			commit(&f)
			continue
		}
		for span in label.lines[i] {
			_, has_icon := span.icon.?
			_, has_math := span.math.?
			if has_icon || has_math {
				if f.width > 0 && f.width + span.width > max {
					commit(&f)
				}
				append(&f.line, span)
				f.width += span.width
				continue
			}
			text_start := 0
			text_end := 0
			from := f.width
			it := shared.Runes {
				s = span.text,
			}
			for _, at in shared.next_rune(&it) {
				next := it.at
				ch := span.text[at:next]
				w := shared.measure(measurer, ch, size, span.style)
				if f.width > 0 && f.width + w > max {
					if text_end > text_start {
						append(&f.line, shared.Span{text = span.text[text_start:text_end], style = span.style, width = f.width - from})
					}
					commit(&f)
					text_start = at
					text_end = at
					from = 0
				}
				text_end = next
				f.width += w
			}
			if text_end > text_start {
				append(&f.line, shared.Span{text = span.text[text_start:text_end], style = span.style, width = f.width - from})
			}
		}
		commit(&f)
	}
	fitted := label
	fitted.lines = f.lines[:]
	fitted.widths = f.widths[:]
	fitted.width = f.widest
	fitted.height = f64(len(f.lines)) * label.line_height
	return len(label.heights) > 0 ? shared.with_heights(fitted) : fitted
}

// Writes a label with every line starting at x, or ending there, and the first line's box starting at y.
@(private = "file")
text_block :: proc(label: shared.Label, x: f64, y: f64, attrs: string, icons: Maybe(shared.Icon_Resolver), end := false) -> string {
	out := strings.builder_make()
	for line, i in label.lines {
		cy := y + shared.line_middle(label, i)
		if len(line) == 1 && line[0].icon == nil && line[0].math == nil && line[0].style & {.Sub, .Sup, .Underline} == {} {
			strings.write_string(&out, "<text")
			strings.write_string(&out, shared.text_style(attrs, line[0].style))
			strings.write_string(&out, ` x="`)
			strings.write_string(&out, shared.num(x))
			strings.write_string(&out, `" y="`)
			strings.write_string(&out, shared.num(cy + label.size * 0.35))
			strings.write_byte(&out, '"')
			if end {
				strings.write_string(&out, ` text-anchor="end"`)
			}
			strings.write_byte(&out, '>')
			strings.write_string(&out, shared.esc(line[0].text))
			strings.write_string(&out, "</text>")
		} else {
			width := label.widths[i]
			strings.write_string(&out, shared.label_svg(shared.label_line(label, i), x + (end ? -width : width) / 2, cy, attrs, icons))
		}
	}
	return strings.to_string(out)
}

@(private = "file")
Card :: struct {
	item:     ^Kanban_Node,
	label:    shared.Label,
	ticket:   shared.Label,
	assigned: shared.Label,
	// Height of the rows under the text that hold the ticket and the assignee.
	meta:     f64,
	height:   f64,
}

@(private = "file")
has :: proc(name: Maybe(string)) -> bool {
	n, ok := name.?
	return ok && n != "" && shared.icon_markup(n) != ""
}

// Math can't break across lines, so columns widen to hold the widest expression.
@(private = "file")
holds :: proc(math_width: ^f64, raw: Maybe(string), measurer: shared.Text_Measurer, font_size: f64, reserved: f64) {
	text, ok := raw.?
	if !ok || text == "" || !strings.contains(text, "$$") {
		return
	}
	for spans in shared.layout_label(text, true, measurer, font_size, math.INF_F64).lines {
		for span in spans {
			if m, has_math := span.math.?; has_math {
				math_width^ = layout.js_max(math_width^, m.width + reserved)
			}
		}
	}
}

render_kanban :: proc(model: ^Kanban_Db, config: shared.Config, options: shared.Render_Options) -> shared.Rendered {
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.875)
	line := shared.js_round(size * 1.5)
	small_line := shared.js_round(small * 1.5)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	icons := options.icons
	section_value, _ := shared.yaml_get(config, "kanban")
	conf, _ := shared.yaml_record(section_value)
	section_width_value, _ := shared.yaml_get(conf, "sectionWidth")
	section_width, section_width_is_number := section_width_value.(f64)
	glyph := small * 1.25
	math_width: f64 = 0
	for section in model.sections {
		count := shared.measure(measurer, shared.js_int(len(section.items)), small, {})
		holds(&math_width, section.label, measurer, size, 2 * COLUMN_PAD + 8 + count + 12 + (has(section.icon) ? glyph + ICON_GAP : 0))
		for item in section.items {
			reserved: f64 = 2 * (COLUMN_PAD + CARD_PAD)
			holds(&math_width, item.label, measurer, small, reserved + (has(item.icon) ? glyph + ICON_GAP : 0))
			holds(&math_width, item.ticket, measurer, small, reserved)
			holds(&math_width, item.assigned, measurer, small, reserved)
		}
	}
	own_width := layout.js_max(
		section_width_is_number && section_width > 0 ? layout.js_min(layout.js_max(section_width, 80), 2000) : 200,
		math.ceil(math_width),
	)
	// A board wider than the width the host has is folded into rows of columns, which then
	// share the row between them.
	room := math.INF_F64
	if max_width, ok := options.max_width.?; ok && max_width > 0 {
		room = max_width - 2 * pad
	}
	count := f64(len(model.sections))
	fits := count * (own_width + COLUMN_GAP) - COLUMN_GAP <= room
	per_row: f64 = fits ? layout.js_max(count, 1) : layout.js_max(1, math.floor((room + COLUMN_GAP) / (own_width + COLUMN_GAP)))
	column_width :=
		fits ? own_width : layout.js_max(layout.js_max(layout.js_min(own_width, room), layout.js_min(math.floor((room + COLUMN_GAP) / per_row) - COLUMN_GAP, own_width * 2)), math.ceil(math_width))
	base_value, _ := shared.yaml_get(conf, "ticketBaseUrl")
	base_url, _ := base_value.(string)
	card_width := column_width - 2 * COLUMN_PAD
	text_width := card_width - 2 * CARD_PAD
	links := make([dynamic]shared.Link_Info)

	sections := model.sections[:]
	titles := make([dynamic]shared.Label)
	count_widths := make([dynamic]f64)
	cards := make([dynamic][]Card)
	head_height := line
	body_heights := make([dynamic]f64)
	for section in sections {
		count_width := shared.measure(measurer, shared.js_int(len(section.items)), small, {})
		reserved := count_width + 12 + (has(section.icon) ? glyph + ICON_GAP : 0)
		title := fit_label(section.label, true, measurer, size, card_width - 8 - reserved, {.Bold})
		head_height = layout.js_max(head_height, title.height)
		append(&count_widths, count_width)
		append(&titles, title)

		list := make([dynamic]Card)
		height: f64 = 0
		for item in section.items {
			label := fit_label(item.label, true, measurer, small, text_width - (has(item.icon) ? glyph + ICON_GAP : 0))
			ticket := fit_label(item.ticket.? or_else "", false, measurer, small, text_width)
			assigned := fit_label(item.assigned.? or_else "", false, measurer, small, text_width)
			meta :=
				ticket.width + assigned.width + 8 > text_width ? ticket.height + assigned.height : layout.js_max(ticket.height, assigned.height)
			card_height := 2 * CARD_PAD + layout.js_max(label.height, small_line) + (meta != 0 && !math.is_nan(meta) ? META_GAP + meta : 0)
			append(&list, Card{item, label, ticket, assigned, meta, card_height})
			height += card_height + CARD_GAP
		}
		append(&cards, list[:])
		append(&body_heights, height)
	}
	head_height += 2 * COLUMN_PAD
	per := int(per_row)
	row_heights := make([dynamic]f64)
	row_tops := make([dynamic]f64)
	for first, y := 0, f64(0); first < len(sections); first += per {
		tallest: f64 = CARD_GAP
		for index in first ..< min(first + per, len(sections)) {
			tallest = layout.js_max(tallest, body_heights[index])
		}
		append(&row_tops, y)
		append(&row_heights, head_height + tallest)
		y += head_height + tallest + COLUMN_GAP
	}
	board_height := len(row_heights) > 0 ? row_tops[len(row_tops) - 1] + row_heights[len(row_heights) - 1] : 0

	title := shared.title_label(model.title.? or_else "", measurer, size, common.title_room(options))
	title_height := title.height > 0 ? title.height + 16 : 0
	board_width := layout.js_max(layout.js_min(f64(len(sections)), per_row) * (column_width + COLUMN_GAP) - COLUMN_GAP, 0)
	width := layout.js_max(board_width, title.width)
	left := pad + (width - board_width) / 2
	edge := column_width - COLUMN_PAD - 4

	out := strings.builder_make()
	for section, index in sections {
		row := index / per
		body := strings.builder_make()
		strings.write_string(&body, `<rect width="`)
		strings.write_string(&body, shared.js_number(column_width))
		strings.write_string(&body, `" height="`)
		strings.write_string(&body, shared.num(row_heights[row]))
		strings.write_string(&body, `" fill="var(--_s)"`)
		strings.write_string(&body, shared.ROUNDED)
		strings.write_string(&body, "/>")
		strings.write_string(&body, text_block(titles[index], COLUMN_PAD + 4, COLUMN_PAD, ` class="diagram-cluster-label" font-weight="var(--_hw)"`, icons))
		strings.write_string(&body, `<text class="diagram-count" x="`)
		strings.write_string(&body, shared.js_number(edge))
		strings.write_string(&body, `" y="`)
		strings.write_string(&body, shared.num(COLUMN_PAD + line / 2 + small * 0.35))
		strings.write_string(&body, `" text-anchor="end" font-size="`)
		strings.write_string(&body, shared.js_number(small))
		strings.write_string(&body, `" fill="var(--_m)">`)
		strings.write_string(&body, shared.js_int(len(section.items)))
		strings.write_string(&body, "</text>")
		if has(section.icon) {
			strings.write_string(
				&body,
				common.icon_svg(section.icon.?, edge - count_widths[index] - ICON_GAP - glyph, COLUMN_PAD + (line - glyph) / 2, glyph, icons),
			)
		}

		y := head_height
		for card in cards[index] {
			item := card.item
			priority := shared.js_lower(shared.js_trim(item.priority.? or_else ""))
			color, has_color := priority_color(priority)
			inner := strings.builder_make()
			strings.write_string(&inner, `<rect width="`)
			strings.write_string(&inner, shared.js_number(card_width))
			strings.write_string(&inner, `" height="`)
			strings.write_string(&inner, shared.num(card.height))
			strings.write_string(&inner, `" fill="var(--_bg)" stroke="var(--_b)"`)
			strings.write_string(&inner, shared.ROUNDED)
			strings.write_string(&inner, "/>")
			if has_color {
				strings.write_string(&inner, `<path class="diagram-priority" d="M2.5,5V`)
				strings.write_string(&inner, shared.num(card.height - 5))
				strings.write_string(&inner, `" fill="none" `)
				strings.write_string(&inner, color)
				strings.write_string(&inner, ` stroke-width="3" stroke-linecap="round"/>`)
			}
			strings.write_string(&inner, text_block(card.label, CARD_PAD, CARD_PAD, ` class="diagram-label"`, icons))
			if has(item.icon) {
				strings.write_string(&inner, common.icon_svg(item.icon.?, card_width - CARD_PAD - glyph, CARD_PAD + (small_line - glyph) / 2, glyph, icons))
			}
			bottom := card.height - CARD_PAD
			if ticket, ok := item.ticket.?; ok && ticket != "" {
				top := bottom - card.meta
				href: string
				linked := false
				if base_url != "" {
					// `replace('#TICKET#', () => ticket)`: the first one, with the ticket as it is.
					url := base_url
					if at := strings.index(base_url, "#TICKET#"); at >= 0 {
						url = strings.concatenate({base_url[:at], ticket, base_url[at + len("#TICKET#"):]})
					}
					href, linked = shared.link_url(shared.safe_url(url), options)
				}
				if !linked {
					strings.write_string(&inner, text_block(card.ticket, CARD_PAD, top, ` class="diagram-ticket" fill="var(--_m)"`, icons))
				} else {
					strings.write_string(&inner, `<a href="`)
					strings.write_string(&inner, shared.esc(href))
					strings.write_string(&inner, `" target="_blank"`)
					strings.write_string(&inner, shared.rel_attr(options))
					strings.write_byte(&inner, '>')
					strings.write_string(&inner, text_block(card.ticket, CARD_PAD, top, ` class="diagram-ticket" fill="var(--_c)"`, icons))
					strings.write_string(&inner, "</a>")
					append(&links, shared.Link_Info{id = item.id, href = href, internal = false})
				}
			}
			if assigned, ok := item.assigned.?; ok && assigned != "" {
				strings.write_string(
					&inner,
					text_block(card.assigned, card_width - CARD_PAD, bottom - card.assigned.height, ` class="diagram-assigned" fill="var(--_m)"`, icons, true),
				)
			}
			strings.write_string(&body, `<g class="diagram-node diagram-card`)
			if has_color {
				strings.write_string(&body, " diagram-priority-")
				// `replace(' ', '-')`: the first space.
				if at := strings.index_byte(priority, ' '); at >= 0 {
					strings.write_string(&body, priority[:at])
					strings.write_byte(&body, '-')
					strings.write_string(&body, priority[at + 1:])
				} else {
					strings.write_string(&body, priority)
				}
			}
			strings.write_string(&body, shared.class_names(item.css_classes.? or_else ""))
			strings.write_string(&body, `" data-id="`)
			strings.write_string(&body, shared.esc_text(item.id))
			strings.write_string(&body, `" transform="translate(`)
			strings.write_string(&body, shared.js_number(COLUMN_PAD))
			strings.write_byte(&body, ',')
			strings.write_string(&body, shared.num(y))
			strings.write_string(&body, `)" font-size="`)
			strings.write_string(&body, shared.js_number(small))
			strings.write_string(&body, `">`)
			strings.write_string(&body, strings.to_string(inner))
			strings.write_string(&body, "</g>")
			y += card.height + CARD_GAP
		}

		strings.write_string(&out, `<g class="diagram-cluster diagram-column`)
		strings.write_string(&out, shared.class_names(section.css_classes.? or_else ""))
		strings.write_string(&out, `" data-id="`)
		strings.write_string(&out, shared.esc_text(section.id))
		strings.write_string(&out, `" transform="translate(`)
		strings.write_string(&out, shared.num(left + f64(index % per) * (column_width + COLUMN_GAP)))
		strings.write_byte(&out, ',')
		strings.write_string(&out, shared.num(pad + title_height + row_tops[row]))
		strings.write_string(&out, `)">`)
		strings.write_string(&out, strings.to_string(body))
		strings.write_string(&out, "</g>")
	}

	total_width := math.ceil(width + 2 * pad)
	total_height := math.ceil(board_height + title_height + 2 * pad)
	content := strings.concatenate(
		{
			shared.label_svg(title, total_width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
			strings.to_string(out),
		},
	)

	return {
		svg = shared.svg_document("kanban", total_width, total_height, size, options, {}, content),
		width = total_width,
		height = total_height,
		links = links[:],
	}
}
