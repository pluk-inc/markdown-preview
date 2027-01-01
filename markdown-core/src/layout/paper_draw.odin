// What a page of paper draws (`paper_page_ops`): the records of the page
// as steps of drawing with no pixels in them, for a drawer of the
// platform (`renderer/paper_darwin.odin`) that draws them into a context
// of vector graphics (a PDF, a page of a printer). The display (`display`)
// makes quads for the GPU from the same records; this is the second reader
// of them, with the same rules: what it draws, and in which colors
// (`span_color`, `code_role_color`, `alert_color`).
//
// The heights are points from the top of the page of paper, and x is the
// x of the layout. Nothing is put on a whole pixel: paper has none.
package layout

import "core:unicode/utf8"
import "../base"
import "../document"
import "../extension"
import "../formula"
import "../text"

// A rectangle, all of `color`, round at `corners` (all four when the set
// is empty) by `radius`. With a `ring`, only a line of that width inside
// the rectangle.
Paper_Fill :: struct {
	x, y, w, h: f32,
	radius:     f32,
	corners:    bit_set[Corner;u8],
	ring:       f32,
	color:      base.Color,
	// Of a formula in a line: drawn with the line's text, not cut at the
	// cut of the page (`paper_draw`).
	in_line:    bool,
}

// A path of steps (an icon, a shape of a formula) in a box of `size`
// points from (x, y): filled, or a line along it.
Paper_Shape :: struct {
	x, y, size: f32,
	steps:      []base.Step,
	fill:       bool,
	color:      base.Color,
	// As `Paper_Fill.in_line`.
	in_line:    bool,
}

// One glyph of a font, with its pen at (x, y), y the line it stands on:
// the glyphs of a formula, which are no text of a paragraph.
Paper_Glyph :: struct {
	font:  base.Font,
	id:    u16,
	x, y:  f32,
	color: base.Color,
	// Of a table that paper makes smaller: the size of the glyph, from
	// its pen (`paper_table`). 0 for its own size.
	scale: f32,
}

// A line of text, its left at x and the line it stands on at `baseline`,
// with the colors of its pieces. The paragraphs of paper have a run for
// each piece (`paper_pieces`), so the drawer draws whole runs.
Paper_Text :: struct {
	line:     text.Line,
	x:        f32,
	baseline: f32,
	pieces:   []text.Color_Piece,
	// As `Paper_Glyph.scale`, from the start of the line on its
	// baseline.
	scale:    f32,
	sides:    [2]f32,
}

// The drawing of a figure: its markup (SVG) in the rectangle. Memory of
// the pictures.
Paper_Figure :: struct {
	svg:        string,
	x, y, w, h: f32,
}

// A picture of an image that the host has (the core keeps no pixels):
// its address, and its rectangle with round corners.
Paper_Image :: struct {
	address:    string,
	x, y, w, h: f32,
	radius:     f32,
}

// The text of a link on a line: its rectangle (the height of the line)
// and its number in the links of the document (`Document.links`). Not
// drawn: a host makes the link of a PDF from it. A link on two lines has
// a rectangle on each.
Paper_Link :: struct {
	x, y, w, h: f32,
	link:       int,
}

Paper_Op :: union {
	Paper_Fill,
	Paper_Shape,
	Paper_Glyph,
	Paper_Text,
	Paper_Figure,
	Paper_Image,
	Paper_Link,
}

// The pieces of the text of a paragraph of paper where its color can
// change: the starts and ends of its spans and of the runs of color of
// its code, from the start of the paragraph. The text system gives each
// piece runs of its own (`text.paragraph_create`).
@(private)
paper_pieces :: proc(l: ^Layout, part: int, para: ^Para) -> []int {
	from, to := para.base, para.base + para.len
	out := make([dynamic]int, 0, 16, context.temp_allocator)
	add :: proc(out: ^[dynamic]int, at, from, to: int) {
		if at > from && at < to && (len(out) == 0 || out[len(out) - 1] < at - from) {
			append(out, at - from)
		}
	}
	code_runs: []extension.Run
	if para.mono && para.block >= 0 {
		block := &l.doc.parts[part].blocks[para.block]
		code_runs, _ = code_colors_of(l.colors, l.doc.starts[part] + int(para.block), block)
	}
	r := code_run_after(code_runs, from)
	for span in para.src.spans {
		if span.end <= from {
			continue
		}
		if span.start >= to {
			break
		}
		// The runs of code in the span, then its end.
		for ; r < len(code_runs) && int(code_runs[r].start) < min(span.end, to); r += 1 {
			add(&out, int(code_runs[r].start), from, to)
			add(&out, int(code_runs[r].end), from, to)
		}
		add(&out, span.start, from, to)
		add(&out, span.end, from, to)
	}
	return out[:]
}

// The steps that draw the range of the page from `top` to `bottom` (a
// page of `paper_pages`), with y from `top`, in `out`, in the order of
// drawing: the panel of front matter, then each box (the cards of its
// alerts, its other records, its text, its pictures). The steps hold
// memory of the layout and of the working memory: use them before the
// next change of the layout.
paper_page_ops :: proc(l: ^Layout, top, bottom: f64, out: ^[dynamic]Paper_Op) {
	// The steps of the page before are drawn: their fonts and the shaped
	// text of the other pages can go.
	formula_runs_drop(&l.formulas.paper)
	keep(l, top, bottom)
	paper_panel_ops(l, top, bottom, out)
	zoom := zoom_of(l)
	// The boxes on the page.
	Shown :: struct {
		part, slot: int,
	}
	shown := make([dynamic]Shown, 0, 64, context.temp_allocator)
	for p in first_part_below(l, top - OVERHANG) ..< len(l.parts) {
		part := &l.parts[p]
		if part.top - OVERHANG >= bottom {
			break
		}
		from, to := f32(top - part.top), f32(bottom - part.top)
		for box, slot in part.boxes {
			if box.bottom + OVERHANG < from {
				continue
			}
			if box.top - OVERHANG > to {
				break
			}
			append(&shown, Shown{p, slot})
		}
	}
	// The cards of the alerts first, as one fill for each card: a card has
	// a piece in each box of the alert, and the other records are on it.
	// A piece that is drawn after the text of the box above covers that
	// text where it is lower than its line, and two pieces of a color
	// with alpha show the line where they meet.
	// The cards of alerts in alerts are open at the same time: a piece
	// joins the card above it of its own place and color, and the cards
	// are drawn in the order they start (an alert before the ones in it).
	cards := make([dynamic]Decor, 0, 8, context.temp_allocator)
	for s in shown {
		part := &l.parts[s.part]
		box := part.boxes[s.slot]
		next: for d in part.decor[box.decor_first:box.decor_end] {
			if d.kind != .Card {
				continue
			}
			d := d
			d.y += f32(part.top - top)
			if !overlaps(d.y, d.h, 0, f32(bottom - top)) {
				continue
			}
			#reverse for &card in cards {
				if card.x == d.x && card.w == d.w && card.color == d.color && abs(card.y + card.h - d.y) < 0.01 {
					card.h = d.y + d.h - card.y
					card.corners += d.corners
					continue next
				}
			}
			append(&cards, d)
		}
	}
	for card in cards {
		paper_card(l, card, zoom, out)
	}
	for s in shown {
		paper_box(l, s.part, s.slot, top, bottom, out)
	}
}

@(private = "file")
paper_box :: proc(l: ^Layout, p, slot: int, top, bottom: f64, out: ^[dynamic]Paper_Op) {
	zoom := zoom_of(l)
	part := &l.parts[p]
	box := part.boxes[slot]
	// From the top of the page of paper.
	dy := f32(part.top - top)
	from, to := f32(top - part.top), f32(bottom - part.top)
	block := &l.doc.parts[p].blocks[slot]
	number := l.doc.starts[p] + slot
	done := block.done
	for d in part.decor[box.decor_first:box.decor_end] {
		// A record that only its edge puts on the page (a box that
		// starts at the cut) is of the next page.
		if d.kind != .Mark && !overlaps(d.y, d.h, from, to) {
			continue
		}
		color := d.soft_done && done ? done_color(l) : d.color
		switch d.kind {
		case .Card:
		case .Picture:
			// A figure shows as the reader sees it with no zoom:
			// paper has no zoom and no move.
			if record := l.pictures == nil ? nil : picture_numbered(l.pictures, d.picture); record != nil && record.svg != "" {
				append(out, Paper_Figure{record.svg, d.x, d.y + dy, d.w, d.h})
			}
		case .Mark:
			y := mark_baseline(l, p, box, d) - d.to_baseline
			if overlaps(y, d.h, from, to) {
				// The drawer makes a radius of half the side a circle.
				append(out, Paper_Fill{x = d.x, y = y + dy, w = d.w, h = d.h, radius = d.radius, color = color})
			}
		case .Grid:
			// With a radius, the frame of the table: a line of one
			// point.
			append(out, Paper_Fill{x = d.x, y = d.y + dy, w = d.w, h = d.h, radius = d.radius, ring = d.radius > 0 ? box_scale(box) : 0, color = color})
		case .Bar:
			// Square at each end that goes on: with no round corner,
			// no radius at all.
			append(out, Paper_Fill{x = d.x, y = d.y + dy, w = d.w, h = d.h, radius = d.corners == {} ? 0 : d.radius, corners = d.corners, color = color})
		case .Icon:
			append(out, Paper_Shape{d.x, d.y + dy, d.w, alert_icon(l, d.icon), true, color, false})
		case .Fill:
			paper_edged(d, color, dy, zoom, out)
		}
	}
	sides: [2]f32
	if x0, x1, clipped := code_clip(l, part, slot, 1); clipped {
		sides = {x0, x1}
	}
	paper_lines(l, p, box, block, number, done, dy, from, to, sides, out)
}

paper_wide_ops :: proc(l: ^Layout, key: Code_Key, top, bottom: f32, out: ^[dynamic]Paper_Op) -> (left: f32, ok: bool) {
	formula_runs_drop(&l.formulas.paper)
	slot := block_slot(l, key) or_return
	part := &l.parts[key.part]
	box := part.boxes[slot]
	block := &l.doc.parts[key.part].blocks[slot]
	left = -box.code_x
	#partial switch block.kind {
	case .Table:
		frame := table_frame_of(part, box, block) or_return
		from := part.top + f64(frame[FRAME_AROUND].y)
		keep_also(l, from + f64(top), from + f64(bottom))
		paper_box(l, key.part, slot, from + f64(top), from + f64(bottom), out)
	case .Code:
		if box.widest <= 0 {
			return
		}
		card := code_card(part, box) or_return
		from := part.top + f64(card.y)
		keep_also(l, from + f64(top), from + f64(bottom))
		first, last := max(top, 0), min(bottom, card.h)
		append(out, Paper_Fill{x = card.x + left, y = first - top, w = card.w + code_most_x(l, box, card.w), h = last - first, color = card.color})
		paper_lines(l, key.part, box, block, l.doc.starts[key.part] + slot, block.done, -card.y - top, card.y + top, card.y + bottom, {}, out, alone = true)
		left += card.x
	case:
		return
	}
	return left, true
}

// A fill (`edged_quads`): with an edge, the line out of the box first
// (a whole rectangle under a fill that is all color, only the ring under
// one that is not), then the fill over it. The drawer leaves out a fill
// with no alpha.
@(private = "file")
paper_edged :: proc(d: Decor, color: base.Color, dy, zoom: f32, out: ^[dynamic]Paper_Op) {
	if has_edge(d) {
		line := EDGE * zoom
		append(out, Paper_Fill{x = d.x - line, y = d.y + dy - line, w = d.w + 2 * line, h = d.h + 2 * line, radius = d.radius + line, ring = color.a == 255 ? 0 : line, color = d.edge})
	}
	append(out, Paper_Fill{x = d.x, y = d.y + dy, w = d.w, h = d.h, radius = d.radius, color = color})
}

// The card of an alert (`append_card`): its line, at the two
// sides and at the ends where the alert starts and ends, then its fill.
@(private = "file")
paper_card :: proc(l: ^Layout, d: Decor, zoom: f32, out: ^[dynamic]Paper_Op) {
	line := EDGE * zoom
	fill := Paper_Fill{x = d.x, y = d.y, w = d.w, h = d.h, radius = d.radius, corners = d.corners, color = d.color}
	if fill.corners == {} {
		fill.radius = 0
	}
	if d.color.a == 255 {
		edge := fill
		edge.color = l.style.code_border
		edge.x -= line
		edge.w += 2 * line
		if .Top_Left in d.corners {
			edge.y -= line
			edge.h += line
		}
		if .Bottom_Left in d.corners {
			edge.h += line
		}
		if edge.radius > 0 {
			edge.radius += line
		}
		append(out, edge, fill)
		return
	}
	side := Paper_Fill{x = d.x - line, y = d.y, w = line, h = d.h, color = l.style.code_border}
	append(out, side)
	side.x = d.x + d.w
	append(out, side, fill)
}

// The text of a box: each line with the colors of its pieces, the
// pictures and formulas in it, and the rectangles of its links.
@(private = "file")
paper_lines :: proc(l: ^Layout, p: int, box: Box, block: ^document.Block, number: int, done: bool, dy, from, to: f32, sides: [2]f32, out: ^[dynamic]Paper_Op, alone := false) {
	part := &l.parts[p]
	code_runs: []extension.Run
	if block.kind == .Code && !done && !is_message(part, box) {
		code_runs, _ = code_colors_of(l.colors, number, block)
	}
	for i in box.line_first ..< box.line_end {
		// A line on the page where it starts, and on no other: the text
		// of a line of the next page drawn under the clip would still be
		// text of this page in a PDF. A cut goes through a line only in
		// a row whose cells' lines overlap all down it (`paper_pages`).
		if !on_page(part.lines[i].top, from, to) {
			continue
		}
		if alone && part.paras[part.lines[i].para].src == nil {
			continue
		}
		line := shaped_line(l, p, i)^
		para := &part.paras[line.para]
		// A line of a table that paper made smaller: its steps are made
		// at the size of its text, from its top left, and then made
		// smaller from there (`paper_table_scale`).
		scale := i >= table_first_line(part.rows, box) ? box.scale : 0
		first_op := len(out)
		if scale > 0 {
			line.height /= scale
		}
		defer if scale > 0 {
			paper_scale_ops(out[first_op:], line.x, line.top + dy, scale)
		}
		baseline := line_baseline(line.top, line.height, line.line.ascent, line.line.descent)
		color := plain_line_color(l, para)
		pieces := make([dynamic]text.Color_Piece, 0, 4, context.temp_allocator)
		// The text of the line comes before the steps of its objects: a
		// PDF has its text in the order of the steps, and the text of a
		// formula is then at its place in the line.
		text_step := len(out)
		append(out, Paper_Text{})
		// The rectangle of the last link of the line: the next span of the
		// same link (a bold word in it) makes it wider.
		last_link := -1
		if para.src == nil {
			append(&pieces, text.Color_Piece{0, color, 0})
		} else {
			colored := len(code_runs) > 0 && para.src == &block.text
			from_byte, to_byte := para.base + line.line.start, para.base + line.line.end
			r := colored ? code_run_after(code_runs, from_byte) : 0
			// Spans are in text order: from the first one that reaches the
			// line, as `decorate_line` (0 when there is none).
			for span in para.src.spans[document.span_index(para.src, from_byte):] {
				if span.start >= to_byte {
					break
				}
				plain := span_color(l, para, span.style, done)
				// As `display`: "<sup>" above the line, "<sub>" below it.
				raise := span_raise(span.style, para.size)
				if document.is_object(span) {
					paper_object(l, para, line, span, baseline + dy, plain, out)
					// A picture in a link (a badge) is a link of its width.
					if link, linked := span_link(l, span); linked && span.start >= from_byte && span.end <= to_byte {
						left, right := text.line_char_edges(line.line, span.start - para.base, span.end - para.base)
						paper_link(out, &last_link, {line.x + left, line.top + dy, right - left, line.height, link})
					}
					continue
				}
				at := max(span.start, from_byte)
				end := min(span.end, to_byte)
				if link, linked := span_link(l, span); linked && at < end {
					// Each character, as `link_at` finds them: the edges of
					// a range are of its two ends, and text of the other
					// direction can be between them. A character next to
					// the last rectangle of the link makes it wider.
					bytes := para.src.bytes[:]
					for char := at; char < end; {
						_, size := utf8.decode_rune(bytes[char:end])
						left, right := text.line_char_edges(line.line, char - para.base, char + size - para.base)
						char += size
						paper_link(out, &last_link, {line.x + left, line.top + dy, right - left, line.height, link})
					}
				}
				for at < end {
					// The run of code at `at`, or the text before the next one.
					for colored && r < len(code_runs) && int(code_runs[r].end) <= at {
						r += 1
					}
					piece_color, piece_end := plain, end
					if colored && r < len(code_runs) {
						run := code_runs[r]
						if int(run.start) <= at {
							piece_color, piece_end = code_role_color(l, run.role, plain), min(end, int(run.end))
						} else {
							piece_end = min(end, int(run.start))
						}
					}
					append(&pieces, text.Color_Piece{at - para.base, piece_color, raise})
					at = piece_end
				}
			}
		}
		out[text_step] = Paper_Text{line = line.line, x = line.x, baseline = baseline + dy, pieces = pieces[:], sides = para.src == &block.text ? sides : {}}
	}
}

// Makes steps `scale` of their size, from (x, y).
@(private = "file")
paper_scale_ops :: proc(ops: []Paper_Op, x, y, scale: f32) {
	at :: proc(px, py: ^f32, x, y, scale: f32) {
		px^, py^ = x + (px^ - x) * scale, y + (py^ - y) * scale
	}
	for &op in ops {
		switch &o in op {
		case Paper_Fill:
			at(&o.x, &o.y, x, y, scale)
			o.w, o.h, o.radius, o.ring = o.w * scale, o.h * scale, o.radius * scale, o.ring * scale
		case Paper_Shape:
			at(&o.x, &o.y, x, y, scale)
			o.size *= scale
		case Paper_Glyph:
			at(&o.x, &o.y, x, y, scale)
			o.scale = scale
		case Paper_Text:
			at(&o.x, &o.baseline, x, y, scale)
			o.scale = scale
		case Paper_Figure:
			at(&o.x, &o.y, x, y, scale)
			o.w, o.h = o.w * scale, o.h * scale
		case Paper_Image:
			at(&o.x, &o.y, x, y, scale)
			o.w, o.h, o.radius = o.w * scale, o.h * scale, o.radius * scale
		case Paper_Link:
			at(&o.x, &o.y, x, y, scale)
			o.w, o.h = o.w * scale, o.h * scale
		}
	}
}

// A rectangle from `top` and `height` high has a part on the page from
// `from` to `to`, more than the error of the sums of its edges.
@(private = "file")
overlaps :: proc(top, height, from, to: f32) -> bool {
	return top < to - 0.01 && top + height > from + 0.01
}

// A line that starts at `top` is on the page from `from` to `to`, in the
// same space, when it starts there. The edges of records are sums of
// 32-bit numbers: a line can end a little after the next one starts. A
// line higher than a page is cut at its bottom; one that crosses a cut
// ends inside the paper of its page, and is drawn whole (`paper_draw`).
@(private = "file")
on_page :: proc(top, from, to: f32) -> bool {
	return top >= from - 0.01 && top < to - 0.01
}

// Adds the rectangle of a piece of a link: the last rectangle of the same
// link on its line gets wider when the piece is next to it, on either
// side (a character of the other direction is at its left).
@(private = "file")
paper_link :: proc(out: ^[dynamic]Paper_Op, last: ^int, rect: Paper_Link) {
	before := last^ >= 0 ? &out[last^].(Paper_Link) : nil
	if before != nil && before.link == rect.link && before.y == rect.y &&
	   rect.x <= before.x + before.w + 0.5 && rect.x + rect.w >= before.x - 0.5 {
		right := max(before.x + before.w, rect.x + rect.w)
		before.x = min(before.x, rect.x)
		before.w = right - before.x
	} else if rect.w > 0 {
		last^ = len(out)
		append(out, rect)
	}
}

// The picture of an image, or the formula, of a span of a line.
@(private = "file")
paper_object :: proc(l: ^Layout, para: ^Para, line: Line, span: document.Span, baseline: f32, color: base.Color, out: ^[dynamic]Paper_Op) {
	// Its left edge, as the view has it: in text of the other direction
	// the caret before it is at its right.
	left, _ := text.line_char_edges(line.line, span.start - para.base, span.end - para.base)
	x := line.x + left
	if target, is_formula := document.formula_target(l.doc, span); is_formula {
		paper_formula(l, para.look, target, x, baseline, color, out)
		return
	}
	_, room, high, radius, known := image_box(l, para.look, span)
	if !known {
		append(out, Paper_Fill{x = x, y = baseline - room.ascent, w = room.width, h = high, radius = radius, color = l.style.code_background, in_line = true})
		return
	}
	target, _ := document.image_target(l.doc, span)
	append(out, Paper_Image{image_address(l, target), x, baseline - room.ascent, room.width, high, radius})
}

// A formula whose room starts at `x` on a line that stands at `baseline`
// (`formula_show`): its rules and boxes, its glyphs, and its shapes.
@(private = "file")
paper_formula :: proc(l: ^Layout, look: Text_Look, target: document.Target, x, baseline: f32, color: base.Color, out: ^[dynamic]Paper_Op) {
	record := formula_record(l, target)
	if !record.ok {
		formula_error_line(l, look, target, record)
		for run in record.wrong.runs {
			// The same formula at another size on this page drops the
			// record's runs before the page is drawn.
			append(&l.formulas.paper, Formula_Run{text.font_retain(run.font), run.first, run.end})
			for k in run.first ..< run.end {
				at := record.wrong.at[k]
				append(out, Paper_Glyph{font = run.font, id = record.wrong.ids[k], x = x + at.x, y = baseline - at.y, color = FORMULA_ERROR})
			}
		}
		return
	}
	em := formula_em(l, look, record)
	formula_ops(l, record, x, baseline - record.height * em, em, color, out)
}

// The ops of a formula with a layout whose box has its top left corner
// at (x, box), at `em` points to the em of the formula.
formula_ops :: proc(l: ^Layout, record: ^Formula_Record, x, box, em: f32, color: base.Color, out: ^[dynamic]Paper_Op) {
	for r in record.rects {
		append(out, Paper_Fill{x = x + r.x * em, y = box + r.y * em, w = r.w * em, h = r.h * em, color = formula_tint(r.color, color), in_line = true})
	}
	last, last_size, face := formula.Font.Other, f32(-1), base.Font(nil)
	for g, i in record.glyphs {
		size := g.scale * em
		id := record.ids[i]
		if g.font == .Other {
			face, id = formula_other(l, g.char, size)
			last_size = -1
		} else if g.font != last || size != last_size {
			face, last, last_size = formula_font(l, g.font, size), g.font, size
		}
		if id == 0 {
			continue
		}
		append(out, Paper_Glyph{font = face, id = id, x = x + g.x * em, y = box + g.y * em, color = formula_tint(g.color, color)})
	}
	for path in record.paths {
		append(out, Paper_Shape{x + path.x * em, box + path.y * em, em, path.commands, path.fill, formula_tint(path.color, color), true})
	}
}

// The panel of front matter (`panel_display`): its records, and its text.
@(private = "file")
paper_panel_ops :: proc(l: ^Layout, top, bottom: f64, out: ^[dynamic]Paper_Op) {
	panel := &l.panel
	if panel.height == 0 || l.origin + f64(panel.height) <= top || l.origin >= bottom {
		return
	}
	dy := f32(l.origin - top)
	from, to := f32(top - l.origin), f32(bottom - l.origin)
	for d in panel.decor {
		// At no zoom, as the display has the panel (`panel_display`).
		if overlaps(d.y, d.h, from, to) {
			paper_edged(d, d.color, dy, 1, out)
		}
	}
	for placed in panel.lines {
		shown := &panel.texts[placed.of]
		if shown.hidden || !on_page(placed.top, from, to) {
			continue
		}
		baseline := line_baseline(placed.top, shown.line_height, placed.line.ascent, placed.line.descent)
		pieces := make([]text.Color_Piece, 1, context.temp_allocator)
		pieces[0] = {0, shown.color, 0}
		append(out, Paper_Text{line = placed.line, x = placed.x, baseline = baseline + dy, pieces = pieces})
	}
}
