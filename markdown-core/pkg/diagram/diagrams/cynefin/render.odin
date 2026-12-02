// Port of src/diagrams/cynefin/render.ts.
package diagram_cynefin

import "core:math"
import "core:strings"
import shared "../../shared"
import layout "../../layout"

// [domain, column, row, series color]
@(private = "file")
Quadrant :: struct {
	name:  Domain_Name,
	col:   f64,
	row:   f64,
	color: int,
}

@(private = "file")
QUADRANTS :: [4]Quadrant{{.Complex, 0, 0, 0}, {.Complicated, 1, 0, 1}, {.Chaotic, 0, 1, 3}, {.Clear, 1, 1, 2}}
@(private = "file")
CONFUSION_COLOR :: 4

// [name, decision model, kind of practice]
@(private = "file")
META := [Domain_Name][3]string {
	.Complex     = {"Complex", "Probe → Sense → Respond", "Emergent Practices"},
	.Complicated = {"Complicated", "Sense → Analyse → Respond", "Good Practices"},
	.Clear       = {"Clear", "Sense → Categorise → Respond", "Best Practices"},
	.Chaotic     = {"Chaotic", "Act → Sense → Respond", "Novel Practices"},
	.Confusion   = {"Confusion", "", "Disorder"},
}

@(private = "file")
MAX_CONFUSION_ITEMS :: 3
@(private = "file")
ITEM_MAX_WIDTH :: 200
@(private = "file")
ITEM_PAD_X :: 10
@(private = "file")
ITEM_PAD_Y :: 4
@(private = "file")
ITEM_GAP :: 6
@(private = "file")
HEAD_GAP :: 10
@(private = "file")
MARGIN :: 20
@(private = "file")
CLEARANCE :: 10

@(private = "file")
Badge :: struct {
	text:     string,
	label:    shared.Label,
	w:        f64,
	h:        f64,
	overflow: bool,
}

@(private = "file")
Block :: struct {
	name:      Domain_Name,
	title:     shared.Label,
	subtitles: [dynamic]shared.Label,
	badges:    [dynamic]Badge,
	w:         f64,
	h:         f64,
	cx:        f64,
	cy:        f64,
}

@(private = "file")
setting :: proc(config: shared.Config, key: string, fallback, min, max: f64) -> f64 {
	section, _ := shared.yaml_get(config, "cynefin")
	record, _ := shared.yaml_record(section)
	value, _ := shared.yaml_get(record, key)
	n, ok := value.(f64)
	return ok && n >= min && n <= max ? n : fallback
}

@(private = "file")
Render_State :: struct {
	measurer:          shared.Text_Measurer,
	size:              f64,
	small:             f64,
	item_size:         f64,
	item_line:         f64,
	show_descriptions: bool,
	model:             ^Cynefin_Model,
	icons:             Maybe(shared.Icon_Resolver),
}

@(private = "file")
badge :: proc(s: ^Render_State, text: string, overflow: bool) -> Badge {
	label := shared.layout_label(text, false, s.measurer, s.item_size, ITEM_MAX_WIDTH)
	return {
		text = text,
		label = label,
		w = label.width + 2 * ITEM_PAD_X,
		h = math.max(label.height, s.item_line) + 2 * ITEM_PAD_Y,
		overflow = overflow,
	}
}

@(private = "file")
block :: proc(s: ^Render_State, name: Domain_Name) -> ^Block {
	meta := META[name]
	title := shared.layout_label(meta[0], false, s.measurer, s.size, 4000, {.Bold})
	subtitles := make([dynamic]shared.Label)
	if s.show_descriptions {
		for text in ([2]string{meta[1], meta[2]}) {
			if text != "" {
				append(&subtitles, shared.layout_label(text, false, s.measurer, s.small, 4000, {.Italic}))
			}
		}
	}
	items: []Cynefin_Item
	if d, ok := domain_of(s.model.domains[:], name); ok {
		items = d.items[:]
	}
	shown := name == .Confusion && len(items) > MAX_CONFUSION_ITEMS ? MAX_CONFUSION_ITEMS : len(items)
	badges := make([dynamic]Badge)
	for i in 0 ..< shown {
		append(&badges, badge(s, items[i].label, false))
	}
	if shown < len(items) {
		append(&badges, badge(s, strings.concatenate({"+", shared.js_int(len(items) - shown), " more"}), true))
	}
	w := title.width
	h := title.height
	for sub in subtitles {
		w = math.max(w, sub.width)
		h += sub.height
	}
	if len(badges) > 0 {
		h += HEAD_GAP - ITEM_GAP
	}
	for b in badges {
		w = math.max(w, b.w)
		h += ITEM_GAP + b.h
	}
	out := new(Block)
	out^ = {name = name, title = title, subtitles = subtitles, badges = badges, w = w, h = h}
	return out
}

@(private = "file")
square :: proc "contextless" (x: f64) -> f64 {
	return x * x
}

@(private = "file")
draw_block :: proc(s: ^Render_State, b: ^Block) -> string {
	out := strings.builder_make()
	y := b.cy - b.h / 2
	strings.write_string(&out, shared.label_svg(b.title, b.cx, y + b.title.height / 2, ` class="diagram-label" font-weight="var(--_hw)"`))
	y += b.title.height
	small := shared.js_number(s.small)
	for sub in b.subtitles {
		strings.write_string(
			&out,
			shared.label_svg(
				sub,
				b.cx,
				y + sub.height / 2,
				strings.concatenate({` class="diagram-cynefin-subtitle" font-size="`, small, `" font-style="italic" fill="var(--_m)"`}),
			),
		)
		y += sub.height
	}
	y += HEAD_GAP - ITEM_GAP
	item_size := shared.js_number(s.item_size)
	for item in b.badges {
		y += ITEM_GAP
		strings.write_string(&out, `<g class="diagram-node`)
		if item.overflow {
			strings.write_string(&out, ` diagram-cynefin-overflow"`)
		} else {
			strings.write_string(&out, `" data-id="`)
			strings.write_string(&out, shared.esc_text(item.text))
			strings.write_string(&out, `"`)
		}
		strings.write_string(&out, `><rect x="`)
		strings.write_string(&out, shared.num(b.cx - item.w / 2))
		strings.write_string(&out, `" y="`)
		strings.write_string(&out, shared.num(y))
		strings.write_string(&out, `" width="`)
		strings.write_string(&out, shared.num(item.w))
		strings.write_string(&out, `" height="`)
		strings.write_string(&out, shared.num(item.h))
		strings.write_string(&out, `" fill="var(--_bg)" stroke="var(--_b)"`)
		if item.overflow {
			strings.write_string(&out, ` stroke-dasharray="3 2"`)
		}
		strings.write_string(&out, shared.ROUNDED)
		strings.write_string(&out, "/>")
		strings.write_string(
			&out,
			shared.label_svg(
				item.label,
				b.cx,
				y + item.h / 2,
				strings.concatenate({` class="diagram-label" font-size="`, item_size, `"`, item.overflow ? ` fill="var(--_m)"` : ""}),
				s.icons,
			),
		)
		strings.write_string(&out, "</g>")
		y += item.h
	}
	return strings.concatenate({`<g class="diagram-cynefin-domain" data-id="`, DOMAIN_NAMES[b.name], `">`, strings.to_string(out), "</g>"})
}

// The curve of a transition, and what its closures read.
@(private = "file")
Curve :: struct {
	from, to, confusion: ^Block,
	px, py:              f64,
	cx, cy, rx, ry:      f64,
}

@(private = "file")
inside :: proc(c: ^Curve, b: ^Block, p: [2]f64) -> bool {
	x, y := p[0], p[1]
	if b == c.confusion {
		return square((x - c.cx) / (c.rx + 4)) + square((y - c.cy) / (c.ry + 4)) <= 1
	}
	return abs(x - b.cx) <= b.w / 2 + 8 && abs(y - b.cy) <= b.h / 2 + 8
}

@(private = "file")
point :: proc(c: ^Curve, t: f64) -> [2]f64 {
	u := 1 - t
	return {u * u * c.from.cx + 2 * u * t * c.px + t * t * c.to.cx, u * u * c.from.cy + 2 * u * t * c.py + t * t * c.to.cy}
}

@(private = "file")
crossing :: proc(c: ^Curve, b: ^Block, lo, hi: f64, leaving: bool) -> f64 {
	lo, hi := lo, hi
	for _ in 0 ..< 16 {
		mid := (lo + hi) / 2
		if inside(c, b, point(c, mid)) == leaving {
			lo = mid
		} else {
			hi = mid
		}
	}
	return (lo + hi) / 2
}

render_cynefin :: proc(model: ^Cynefin_Model, config: shared.Config, options: shared.Render_Options) -> shared.Rendered {
	size := options.font_size.? or_else 16
	small := layout.js_round(size * 0.8125)
	item_size := layout.js_round(size * 0.875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	icons := options.icons
	section, _ := shared.yaml_get(config, "cynefin")
	record, _ := shared.yaml_record(section)
	show_value, _ := shared.yaml_get(record, "showDomainDescriptions")
	shown_false, is_bool := show_value.(bool)
	show_descriptions := !(is_bool && !shown_false)
	amplitude := setting(config, "boundaryAmplitude", 8, 0, 50)
	// The upstream's default id prefix is its own name.
	id_seed := hash_string(options.id_prefix.? or_else shared.upstream_field("name"))
	configured := setting(config, "seed", 0, -1e15, 1e15)
	seed := configured != 0 ? configured : id_seed
	item_line := layout.js_round(item_size * 1.5)

	s := Render_State {
		measurer          = measurer,
		size              = size,
		small             = small,
		item_size         = item_size,
		item_line         = item_line,
		show_descriptions = show_descriptions,
		model             = model,
		icons             = icons,
	}

	quads := QUADRANTS
	quadrants: [4]^Block
	for q, i in quads {
		quadrants[i] = block(&s, q.name)
	}
	confusion := block(&s, .Confusion)
	rx := math.max(88, confusion.w * 0.71 + 8)
	ry := math.max(64, confusion.h * 0.71 + 6)

	quad_w := setting(config, "width", 640, 100, 10000) / 2
	quad_h := setting(config, "height", 440, 100, 10000) / 2
	for b in quadrants {
		quad_w = math.max(quad_w, b.w + 2 * MARGIN)
		quad_h = math.max(quad_h, b.h + 2 * MARGIN)
	}
	// A block sits in the middle of its quadrant, so its inner corner must stay clear of the ellipse.
	for b in quadrants {
		dx := (quad_w - b.w) / 2
		dy := (quad_h - b.h) / 2
		if square(dx / (rx + CLEARANCE)) + square(dy / (ry + CLEARANCE)) >= 1 {
			continue
		}
		wider := b.w + 2 * (rx + CLEARANCE)
		taller := b.h + 2 * (ry + CLEARANCE)
		if wider * quad_h <= quad_w * taller {
			quad_w = math.max(quad_w, wider)
		} else {
			quad_h = math.max(quad_h, taller)
		}
	}

	title := shared.layout_label(model.title.? or_else "", false, measurer, size, 4000, {.Bold})
	title_height := title.height > 0 ? title.height + 12 : 0
	width := 2 * quad_w
	height := 2 * quad_h
	x0 := pad
	y0 := pad + title_height
	cx := x0 + quad_w
	cy := y0 + quad_h
	right := x0 + width
	bottom := y0 + height

	fold_options := FOLD
	fold_options.segments = 4
	fold_options.pin_end = true
	fold := wave(y0, cy, cx, seed, amplitude, fold_options)
	west_options := HORIZON
	west_options.segments = 4
	west_options.pin_end = true
	west := wave(x0, cx, cy, seed + 100, amplitude, west_options)
	east_options := HORIZON
	east_options.segments = 4
	east_options.pin_start = true
	east := wave(cx, right, cy, seed + 200, amplitude, east_options)
	drop := cliff(cx, cy, bottom, width * 0.03)
	at :: proc(curve: []f64, end: bool) -> string {
		if end {
			return strings.concatenate({shared.num(curve[len(curve) - 2]), ",", shared.num(curve[len(curve) - 1])})
		}
		return strings.concatenate({shared.num(curve[0]), ",", shared.num(curve[1])})
	}

	regions: [Domain_Name]string
	regions[.Complex] = strings.concatenate({"M", shared.num(x0), ",", shared.num(y0), "L", at(fold, false), forward(fold), backward(west), "Z"})
	regions[.Complicated] = strings.concatenate(
		{"M", at(fold, false), "L", shared.num(right), ",", shared.num(y0), "L", at(east, true), backward(east), backward(fold), "Z"},
	)
	regions[.Chaotic] = strings.concatenate({"M", at(west, false), forward(west), forward(drop), "L", shared.num(x0), ",", shared.num(bottom), "Z"})
	regions[.Clear] = strings.concatenate(
		{"M", at(east, false), forward(east), "L", shared.num(right), ",", shared.num(bottom), "L", at(drop, true), backward(drop), "Z"},
	)

	fills := strings.builder_make()
	for q in quads {
		strings.write_string(&fills, `<path class="diagram-cynefin-region" data-id="`)
		strings.write_string(&fills, DOMAIN_NAMES[q.name])
		strings.write_string(&fills, `" d="`)
		strings.write_string(&fills, regions[q.name])
		strings.write_string(&fills, `" fill="`)
		strings.write_string(&fills, shared.series_color(q.color))
		strings.write_string(&fills, `" fill-opacity="0.14"/>`)
	}
	boundaries := strings.concatenate(
		{
			`<g class="diagram-cynefin-boundaries" fill="none" stroke="var(--_b)" stroke-dasharray="6 3">`,
			`<path d="`,
			curve_path(fold),
			`"/><path d="`,
			curve_path(west),
			`"/><path d="`,
			curve_path(east),
			`"/>`,
			`<path class="diagram-cynefin-cliff" d="`,
			curve_path(drop),
			`" stroke="var(--_l)" stroke-width="2" stroke-dasharray="none" stroke-linecap="round"/></g>`,
		},
	)
	oval := ellipse_path(cx, cy, rx, ry)
	ellipse := strings.concatenate(
		{
			`<path d="`,
			oval,
			`" fill="var(--_bg)"/>`,
			`<path class="diagram-cynefin-region" data-id="confusion" d="`,
			oval,
			`" fill="`,
			shared.series_color(CONFUSION_COLOR),
			`" fill-opacity="0.18" stroke="var(--_b)" stroke-dasharray="4 2"/>`,
		},
	)

	blocks: [Domain_Name]^Block
	domains := strings.builder_make()
	for q, index in quads {
		b := quadrants[index]
		b.cx = x0 + quad_w * (q.col + 0.5)
		b.cy = y0 + quad_h * (q.row + 0.5)
		blocks[q.name] = b
		strings.write_string(&domains, draw_block(&s, b))
	}
	confusion.cx = cx
	confusion.cy = cy
	blocks[.Confusion] = confusion
	strings.write_string(&domains, draw_block(&s, confusion))

	edges := strings.builder_make()
	// `seen`, by the pair of domains.
	seen: [Domain_Name][Domain_Name]int
	for transition in model.transitions {
		from := blocks[transition.from]
		to := blocks[transition.to]
		if from == nil || to == nil || from == to {
			continue
		}
		a, b := transition.from, transition.to
		if DOMAIN_NAMES[b] < DOMAIN_NAMES[a] || DOMAIN_NAMES[a] == DOMAIN_NAMES[b] {
			a, b = b, a
		}
		repeat := seen[a][b]
		seen[a][b] = repeat + 1

		dx := to.cx - from.cx
		dy := to.cy - from.cy
		len_ := layout.js_or(layout.js_hypot(dx, dy), 1)
		mx := (from.cx + to.cx) / 2
		my := (from.cy + to.cy) / 2
		// Curves bow away from the middle of the diagram, which keeps them off the ellipse.
		outward: f64 = -dy * (mx - cx) + dx * (my - cy) >= 0 ? 1 : -1
		nx := (-dy / len_) * outward
		ny := (dx / len_) * outward
		// A diagonal runs through the middle, so it bows far enough to pass the ellipse.
		diagonal := from != confusion && to != confusion && abs(dx) > 1 && abs(dy) > 1
		bow := (diagonal ? 2 * (layout.js_hypot(rx * nx, ry * ny) + 16) : len_ * 0.15) + f64(repeat) * 56
		c := Curve {
			from      = from,
			to        = to,
			confusion = confusion,
			px        = mx + nx * bow,
			py        = my + ny * bow,
			cx        = cx,
			cy        = cy,
			rx        = rx,
			ry        = ry,
		}
		STEPS :: 48
		i := 1
		for i <= STEPS && inside(&c, from, point(&c, f64(i) / STEPS)) {
			i += 1
		}
		if i > STEPS {
			continue
		}
		t0 := crossing(&c, from, f64(i - 1) / STEPS, f64(i) / STEPS, true)
		for i <= STEPS && !inside(&c, to, point(&c, f64(i) / STEPS)) {
			i += 1
		}
		t1: f64 = i > STEPS ? 1 : crossing(&c, to, f64(i - 1) / STEPS, f64(i) / STEPS, false)

		start := point(&c, t0)
		sx, sy := start[0], start[1]
		end := point(&c, t1)
		ex, ey := end[0], end[1]
		blossom :: proc(t0, t1, a, b, c: f64) -> f64 {
			return (1 - t0) * (1 - t1) * a + ((1 - t0) * t1 + t0 * (1 - t1)) * b + t0 * t1 * c
		}
		qx := blossom(t0, t1, from.cx, c.px, to.cx)
		qy := blossom(t0, t1, from.cy, c.py, to.cy)
		el := layout.js_or(layout.js_hypot(ex - qx, ey - qy), 1)
		ux := (ex - qx) / el
		uy := (ey - qy) / el
		head := shared.marker("arrow_point", ex, ey, ux, uy, "var(--_l)")
		ex -= ux * shared.marker_trim("arrow_point")
		ey -= uy * shared.marker_trim("arrow_point")

		text := ""
		if label_text, ok := transition.label.?; ok && label_text != "" {
			label := shared.layout_label(label_text, false, measurer, small, ITEM_MAX_WIDTH)
			mid := point(&c, (t0 + t1) / 2)
			lx, ly := mid[0], mid[1]
			away := (abs(nx) * label.width) / 2 + (abs(ny) * label.height) / 2 + 6
			half := label.width / 2 + 4
			tx := layout.js_min(layout.js_max(lx + nx * away, x0 + half), layout.js_max(right - half, x0 + half))
			text = shared.label_svg(
				label,
				tx,
				ly + ny * away,
				strings.concatenate({` class="diagram-edge-label" font-size="`, shared.js_number(small), `"`}),
				icons,
			)
		}
		strings.write_string(&edges, `<g class="diagram-edge" data-id="`)
		strings.write_string(&edges, DOMAIN_NAMES[transition.from])
		strings.write_string(&edges, "-")
		strings.write_string(&edges, DOMAIN_NAMES[transition.to])
		strings.write_string(&edges, `"><path d="M`)
		strings.write_string(&edges, shared.num(sx))
		strings.write_string(&edges, ",")
		strings.write_string(&edges, shared.num(sy))
		strings.write_string(&edges, "Q")
		strings.write_string(&edges, shared.num(qx))
		strings.write_string(&edges, ",")
		strings.write_string(&edges, shared.num(qy))
		strings.write_string(&edges, " ")
		strings.write_string(&edges, shared.num(ex))
		strings.write_string(&edges, ",")
		strings.write_string(&edges, shared.num(ey))
		strings.write_string(&edges, `" fill="none" stroke="var(--_l)"/>`)
		strings.write_string(&edges, head)
		strings.write_string(&edges, text)
		strings.write_string(&edges, "</g>")
	}

	total_width := math.ceil(layout.js_max(width, title.width) + 2 * pad)
	total_height := math.ceil(height + title_height + 2 * pad)
	edge_text := strings.to_string(edges)
	content := strings.concatenate(
		{
			shared.label_svg(title, x0 + width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
			`<g class="diagram-cynefin-regions">`,
			strings.to_string(fills),
			"</g>",
			boundaries,
			ellipse,
			strings.to_string(domains),
			edge_text != "" ? strings.concatenate({`<g class="diagram-edges">`, edge_text, "</g>"}) : "",
		},
	)

	return {
		svg = shared.svg_document(
			"cynefin",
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
