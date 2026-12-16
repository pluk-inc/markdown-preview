package layout

import "../base"
import "../document"
import "../extension"
import "../text"
import "core:math"

// The first part that ends below the height y of the page, or len(parts).
@(private)
first_part_below :: proc(l: ^Layout, y: f64) -> int {
	lo, hi := 0, len(l.parts)
	for lo < hi {
		mid := (lo + hi) / 2
		if l.parts[mid].top + f64(l.parts[mid].height) <= y {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

// The first box of a part that ends below y, or len(boxes). y counts from
// the top of the part.
@(private)
first_box_below :: proc(part: ^Part, y: f32) -> int {
	lo, hi := 0, len(part.boxes)
	for lo < hi {
		mid := (lo + hi) / 2
		if part.boxes[mid].bottom <= y {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

// A corner of a rectangle, for a radius at some corners only: the bits of
// `Quad.uvsize.y` in the shader (shaders/quad.metal).
Corner :: enum u8 {
	Top_Left,
	Top_Right,
	Bottom_Left,
	Bottom_Right,
}

// A second radius, in pixels, at some corners of the quad of a rectangle;
// the radius of the quad is at the others.
round_corners :: proc(q: ^base.Quad, radius: f32, corners: bit_set[Corner;u8]) {
	q.uvsize = {radius, f32(transmute(u8)corners)}
}

// The quad of the bar of a quote (`Decor_Kind.Bar`): round at its
// corners that say so, square at the others.
@(private)
bar_quad :: proc(d: Decor, scale: f32, top, origin_y: f64) -> base.Quad {
	quad := rect_quad(d.x, d.y, d.w, d.h, d.color, 0, scale, top, origin_y)
	round_corners(&quad, d.radius * scale, d.corners)
	return quad
}

// The quads of the slice of the card of an alert (`Decor_Kind.Card`):
// its line, then its fill, as a box with an edge (`edged_quads`), with
// round corners only where the alert starts and ends. The line is at the
// two sides, and at the top and the bottom only there: the slices of an
// alert meet in one card. Under a fill with an alpha the line is two
// lines at the sides, with none at the ends (a ring would cross the card
// where two slices meet).
@(private)
append_card :: proc(l: ^Layout, rects: ^[dynamic]base.Quad, d: Decor, scale, zoom: f32, top, origin_y: f64) {
	fill := rect_quad(d.x, d.y, d.w, d.h, d.color, 0, scale, top, origin_y)
	round_corners(&fill, d.radius * scale, d.corners)
	line := edge_pixels(scale, zoom)
	edge := fill
	edge.color = l.style.code_border
	if d.color.a == 255 {
		edge.pos.x -= line
		edge.size.x += 2 * line
		if .Top_Left in d.corners {
			edge.pos.y -= line
			edge.size.y += line
		}
		if .Bottom_Left in d.corners {
			edge.size.y += line
		}
		round_corners(&edge, d.radius * scale + line, d.corners)
		append(rects, edge, fill)
		return
	}
	side := edge
	side.size.x = line
	side.uvsize = {}
	side.pos.x = fill.pos.x - line
	append(rects, side)
	side.pos.x = fill.pos.x + fill.size.x
	append(rects, side, fill)
}

// The whole pixel of the page for a height of a part. `top` is the top of
// the part on the page. Each edge that must be sharp goes through this:
// on a whole pixel of the page, not of the part, so it is the same pixel
// wherever the part is.
@(private)
page_pixel :: proc(top: f64, y, scale: f32) -> f64 {
	return math.round((top + f64(y)) * f64(scale))
}

// The quad of a rectangle of a part. `top` is the top of the part on the
// page.
@(private)
rect_quad :: proc(x, y, w, h: f32, color: base.Color, radius, scale: f32, top, origin_y: f64) -> base.Quad {
	x0, x1 := math.round(x * scale), math.round((x + w) * scale)
	y0, y1 := page_pixel(top, y, scale), page_pixel(top, y + h, scale)
	return base.Quad{pos = {x0, f32(y0 - origin_y)}, size = {max(x1 - x0, 1), f32(max(y1 - y0, 1))}, uv = {radius * scale, 0}, color = color, kind = .Rect}
}

// How wide the line around a box with an edge is (`Decor.edge`), in
// points of a page with no zoom: what the border of the web renderer is.
// With a zoom it is that much wider, as a web page draws it.
EDGE :: 0.5

// True for a record with a line around it (`Decor.edge`).
@(private)
has_edge :: proc "contextless" (d: Decor) -> bool {
	return d.kind == .Fill && d.edge.a != 0
}

// How wide the line of a box with an edge is, in pixels: `EDGE` points of
// the page in whole pixels, one pixel at least.
@(private)
edge_pixels :: proc "contextless" (scale: f32, zoom: f32 = 1) -> f32 {
	return max(1, math.round(EDGE * zoom * scale))
}

// How far the line of a box with an edge reaches out of the box, in
// points.
@(private)
edge_out :: proc "contextless" (scale: f32, zoom: f32 = 1) -> f32 {
	return edge_pixels(scale, zoom) / scale
}

// The quads of a box with an edge (`Decor.edge`): the line, then the
// fill over it. The fill goes to its whole pixels, and the line is that
// rectangle with `edge_pixels` more on each side: so it shows on all
// four sides, as wide on each, at each scale, and its corners are the
// ones of the fill with the line around them. Under a fill that is all
// color the line is a whole rectangle, so no light seam shows where the
// two round corners meet; under a fill that is not (the frame of a
// figure has none) it is only the ring out of the fill, so it does not
// tint the fill. A fill with no alpha has no quad to show (`display`
// leaves it out).
@(private)
edged_quads :: proc(d: Decor, color: base.Color, scale: f32, top, origin_y: f64, zoom: f32 = 1) -> [2]base.Quad {
	fill := rect_quad(d.x, d.y, d.w, d.h, color, d.radius, scale, top, origin_y)
	line := edge_pixels(scale, zoom)
	edge := fill
	edge.pos -= line
	edge.size += 2 * line
	edge.uv.x += line
	edge.uv.y = color.a == 255 ? 0 : line
	edge.color = d.edge
	return {edge, fill}
}

// The quad of a mark that stands beside text (`Decor.to_baseline`, a
// `.Mark`): from
// the whole pixel of the line that the text stands on (`baseline`, the
// one that the text itself is drawn from), as the text is drawn, with a
// size in whole pixels. Each edge of `rect_quad` goes to
// its own whole pixel, so a mark of 3.75 points is 7 or 8 or 9 pixels
// high there, a pixel higher or lower beside its text from line to line.
@(private)
mark_quad :: proc(d: Decor, baseline: f32, color: base.Color, scale: f32, top, origin_y: f64) -> base.Quad {
	w, h := max(math.round(d.w * scale), 1), max(math.round(d.h * scale), 1)
	y := page_pixel(top, baseline, scale) - f64(math.round(d.to_baseline * scale))
	// A circle stays a circle in its whole pixels.
	radius := d.radius * 2 >= min(d.w, d.h) ? min(w, h) / 2 : d.radius * scale
	return base.Quad{pos = {math.round(d.x * scale), f32(y - origin_y)}, size = {w, h}, uv = {radius, 0}, color = color, kind = .Rect}
}

// The line that the text beside a mark of a box stands on: the one of
// the first line of text of the box, as the text is drawn (the heights
// of its shaped line, which a font of another script makes larger, and
// its top, which moved with the box). The line that the mark was placed
// for when the first line of text is not the line of the mark: a box
// with no line of text yet, and code that starts with empty lines,
// which have no record.
@(private)
mark_baseline :: proc(l: ^Layout, p: int, box: Box, d: Decor) -> f32 {
	part := &l.parts[p]
	placed := d.y + d.to_baseline
	for i in box.line_first ..< box.line_end {
		if para := &part.paras[part.lines[i].para]; para.src != nil {
			line := shaped_line(l, p, i)
			if placed < line.top || placed >= line.top + line.height {
				break
			}
			return line_baseline(line.top, line.height, line.line.ascent, line.line.descent)
		}
	}
	return placed
}

// Makes the quads of the range of the page between y0 and y1 (points).
// `origin_y` (device pixels) is taken from every y, so the numbers stay
// small on a long page. `buffer` is working memory that the caller keeps.
display :: proc(
	l: ^Layout,
	cache: ^text.Glyph_Cache,
	y0, y1: f64,
	origin_y: f64,
	rects, glyphs: ^[dynamic]base.Quad,
	buffer: ^text.Glyph_Buffer,
) {
	clear(&l.shown)
	panel_display(l, cache, y0, y1, origin_y, rects, glyphs, buffer)
	// A box with an edge (`edged_quads`) shows its line out of the box,
	// so the parts and boxes a little above the view count too.
	for p in first_part_below(l, y0 - f64(edge_out(cache.scale, zoom_of(l)))) ..< len(l.parts) {
		part := &l.parts[p]
		display_part(l, cache, p, f32(y0 - part.top), f32(y1 - part.top), origin_y, rects, glyphs, buffer)
		// The first part below the view has its first box in it too, for
		// the bars that reach up from that box (`display_part`).
		if part.top >= y1 {
			break
		}
	}
}

// The quads of one part. `from` and `to` are the range from the top of
// the part.
@(private)
display_part :: proc(
	l: ^Layout,
	cache: ^text.Glyph_Cache,
	p: int,
	from, to: f32,
	origin_y: f64,
	rects, glyphs: ^[dynamic]base.Quad,
	buffer: ^text.Glyph_Buffer,
) {
	scale := cache.scale
	zoom := zoom_of(l)
	part := &l.parts[p]
	first := first_box_below(part, from - edge_out(scale, zoom))
	for box, i in part.boxes[first:] {
		// Of a table, the records of the rows in the view only: a table of
		// many rows has many more.
		spans := box_spans(part, box, from - edge_out(scale, zoom), to + edge_out(scale, zoom))
		if box.top >= to {
			// The bars of the quotes of the first box below the view reach
			// up through the space above it (`push_containers`), into the
			// view.
			for span in spans.decor {
				for d in part.decor[span[0]:span[1]] {
					if d.kind == .Card && d.y < to {
						append_card(l, rects, d, scale, zoom, part.top, origin_y)
					}
				}
			}
			for span in spans.decor {
				for d in part.decor[span[0]:span[1]] {
					if d.kind == .Bar && d.y < to {
						append(rects, bar_quad(d, scale, part.top, origin_y))
					}
				}
			}
			break
		}
		block := &l.doc.parts[p].blocks[first + i]
		done := block.done
		// The runs of color of a code block that shows as code
		// (code_colors.odin). The text of a checked task is all in its
		// soft color.
		code_runs: []extension.Run
		tinted := false // a run has a tint behind it (`code_tints`)
		if block.kind == .Code && !done && !is_message(part, box) {
			code_flags: extension.Run_Flags
			code_runs, code_flags = code_colors_of(l.colors, l.doc.starts[p] + first + i, block)
			tinted = code_flags & {.Added, .Deleted} != {}
		}
		// The place in the runs of the glyph that was shown last, for
		// all of the lines of the box, which come in the order of the
		// text. The bytes from `code_from` to `code_to` have the color
		// that is there now (a run, or the text between two runs, in the
		// color of the span), and `code_run` is the first run that ends
		// after `code_from`: the run of a later byte is that run or one
		// of the next ones, and the run of a byte before `code_from` is
		// looked for in all of them. So is the run of the first glyph.
		code_run, code_from, code_to := 0, max(int), max(int)
		// How high the tints of the box are (`code_tint_height`).
		tint_ascent, tint_descent: f32
		// The cards of the alerts of the box first: the records of its
		// blocks are on them (`Decor_Kind.Card`).
		if block.quote_depth > 0 {
			out := edge_out(scale, zoom)
			for span in spans.decor {
				for d in part.decor[span[0]:span[1]] {
					if d.kind == .Card && d.y + d.h + out >= from && d.y - out <= to {
						append_card(l, rects, d, scale, zoom, part.top, origin_y)
					}
				}
			}
		}
		for span in spans.decor do for d in part.decor[span[0]:span[1]] {
			if d.kind == .Card {
				continue
			}
			edged := has_edge(d)
			out := edged ? edge_out(scale, zoom) : 0
			// The drawing of a figure with a zoom shows in all of its
			// frame (`zoom_show`): the frame, the record after it, is in
			// the view or not.
			c := d.kind == .Picture ? part.decor[box.decor_first + 1] : d
			if c.y + c.h + out < from || c.y - out > to {
				continue
			}
			color := d.soft_done && done ? done_color(l) : d.color
			switch d.kind {
			case .Picture:
				// The frame is the record after the drawing.
				figure_show(l, d, part.decor[box.decor_first + 1], l.doc.starts[p] + first + i, scale, part.top, origin_y)
			case .Mark:
				append(d.above ? glyphs : rects, mark_quad(d, mark_baseline(l, p, box, d), color, scale, part.top, origin_y))
			case .Grid:
				quad := rect_quad(d.x, d.y, d.w, d.h, color, d.radius, scale, part.top, origin_y)
				if d.radius > 0 {
					quad.uv.y = max(1, math.round(scale)) // the frame: a line of one point
				}
				append(rects, quad)
			case .Bar:
				append(rects, bar_quad(d, scale, part.top, origin_y))
			case .Card:
			case .Icon:
				shown := d
				if l.turns && d.icon >= ICON_CLOSED && l.turn_title == l.doc.starts[p] + first + i {
					shown.icon = l.turn_icon
				}
				if quad, ok := icon_quad(l, cache, shown, part.top, origin_y); ok {
					append(glyphs, quad)
				}
			case .Fill:
				if edged {
					quads := edged_quads(d, color, scale, part.top, origin_y, zoom)
					append(rects, quads[0])
					if color.a != 0 {
						append(rects, quads[1])
					}
				} else {
					append(d.above ? glyphs : rects, rect_quad(d.x, d.y, d.w, d.h, color, d.radius, scale, part.top, origin_y))
				}
			}
		}
		// The text of a code block shows only in its card; the number of
		// a list item beside it is no text of the block, and stays.
		clip_x0, clip_x1, clipped := code_clip(l, part, first + i, scale)
		for span in spans.lines do for i in span[0] ..< span[1] {
			line := part.lines[i]
			para := &part.paras[line.para]
			if line.top + line.height < from || line.top > to {
				continue
			}
			// A line of a table that scrolls sideways (or of a code block)
			// can be out of the view at a side: it is not shaped, and has
			// no quads. The room is for a glyph that goes out of the
			// width of its line.
			if l.width > 0 && (line.x - LINE_SIDE_ROOM >= l.width || line.x + line.line.width + LINE_SIDE_ROOM <= 0) {
				continue
			}
			glyph_first := len(glyphs)
			defer if clipped && para.src != nil {
				clip_x(glyphs, glyph_first, clip_x0, clip_x1)
			}
			line = shaped_line(l, p, i)^
			baseline := line_baseline(line.top, line.height, line.line.ascent, line.line.descent)
			if tinted && para.src == &block.text {
				if tint_ascent == 0 {
					tint_ascent, tint_descent = code_tint_height(l, para.size)
				}
				tint_first := len(rects)
				code_tints(l, code_runs, para, &line, baseline, tint_ascent, tint_descent, span_color(l, para, {}, false), scale, part.top, origin_y, rects)
				if clipped {
					clip_x(rects, tint_first, clip_x0, clip_x1)
				}
			}
			text.line_glyphs(line.line, buffer)
			// Glyphs come in runs of one span, so the color is looked up
			// only when the span changes.
			span: ^document.Span
			raise: f32
			object := false // the span is the character of an image
			color := plain_line_color(l, para)
			// Code with colors: the glyphs of a run of the code have the
			// color of its role, and the text between two runs has the
			// color of its span, `plain`.
			colored := len(code_runs) > 0 && para.src == &block.text
			plain := color
			// The whole pixel of the line that the text stands on: most
			// glyphs stand on it.
			row := f32(page_pixel(part.top, baseline, scale) - origin_y)
			// Room for a quad of each glyph of the line, one time; the
			// array grows as `append` makes it grow, not to the exact
			// size.
			count := len(glyphs)
			if need := count + len(buffer.glyphs); cap(glyphs^) < need {
				reserve(glyphs, max(need, 2 * cap(glyphs^)))
			}
			non_zero_resize(glyphs, count + len(buffer.glyphs))
			// The glyphs come in runs of one font, so the font is looked
			// up for a run.
			for run in buffer.runs {
				font := text.font_id(cache, run.font)
				#no_bounds_check for k in run.first ..< run.end {
					if para.src != nil {
						index := para.base + buffer.glyphs.index[k]
						if span == nil || index < span.start || index >= span.end {
							span = document.span_at(para.src, index)
							color = span_color(l, para, span.style, done)
							// The color of the code is taken again, over
							// the color of the span: no bytes have it.
							plain, code_to = color, code_from
							// The number of a footnote stands above the line.
							raise = .Note in span.style ? NOTE_RAISE * para.size : 0
							// An image: its picture in the room of its
							// character, which has no glyph to draw.
							object = document.is_object(span^)
							if object {
								if target, is_formula := document.formula_target(l.doc, span^); is_formula {
									formula_show(l, cache, para.look, target, line.x + f32(buffer.glyphs.at[k].x), baseline, color, scale, part.top, origin_y, rects)
								} else {
									image_show(l, para.look, span^, line.x + f32(buffer.glyphs.at[k].x), baseline, scale, part.top, origin_y, rects)
								}
							}
						}
						if object {
							continue
						}
						if colored && (index < code_from || index >= code_to) {
							if index < code_from {
								code_run = code_run_after(code_runs, index)
							} else {
								for code_run < len(code_runs) && int(code_runs[code_run].end) <= index {
									code_run += 1
								}
							}
							color = plain
							if code_run < len(code_runs) && int(code_runs[code_run].start) <= index {
								run := code_runs[code_run]
								code_from, code_to = int(run.start), int(run.end)
								color = code_role_color(l, run.role, plain)
							} else {
								code_from = code_run > 0 ? int(code_runs[code_run - 1].end) : 0
								code_to = code_run < len(code_runs) ? int(code_runs[code_run].start) : max(int)
							}
						}
					}
					at := buffer.glyphs.at[k]
					px := (line.x + f32(at.x)) * scale
					py := at.y == 0 && raise == 0 ? row : f32(page_pixel(part.top, baseline - raise - f32(at.y), scale) - origin_y)
					if quad, ok := glyph_quad(cache, font, buffer.glyphs.id[k], px, py, color); ok {
						glyphs[count] = quad
						count += 1
					}
				}
			}
			// A glyph with no pixels gave its room back.
			non_zero_resize(glyphs, count)
			// The glyphs of the formulas of the line.
			if len(l.formulas.quads) > 0 {
				append(glyphs, ..l.formulas.quads[:])
				clear(&l.formulas.quads)
			}
		}
	}
}

// The quad of a glyph of a font of the cache, with its pen at `px` and
// the line that it stands on at the whole pixel `py` (device pixels).
// False for a glyph with no pixels. Inline by force: it is the work of
// the loop over the glyphs of a frame.
glyph_quad :: #force_inline proc(cache: ^text.Glyph_Cache, font: u16, id: u16, px, py: f32, color: base.Color) -> (quad: base.Quad, ok: bool) {
	fx := math.floor(px)
	bin := u8(clamp((px - fx) * text.SUBPIXEL_BINS, 0, text.SUBPIXEL_BINS - 1))
	e := text.cache_get(cache, font, id, bin)
	if e.w == 0 {
		return
	}
	return entry_quad(e, fx, py, color), true
}

// The quad of pixels of the atlas (a glyph, a shape of a formula) with
// their origin at the whole pixels `fx`, `py`.
entry_quad :: #force_inline proc(e: text.Glyph_Entry, fx, py: f32, color: base.Color) -> base.Quad {
	return {
		pos = {fx + f32(e.left), py - f32(e.top)},
		size = {f32(e.w), f32(e.h)},
		uv = {f32(e.x), f32(e.y)},
		uvsize = {f32(e.w), f32(e.h)},
		color = color,
		kind = e.is_color ? .Color_Glyph : .Gray_Glyph,
	}
}

// The color of the text of a paragraph with no spans to say it. The
// number of a list item has the color of the text of the item, as the
// circle of a bullet has (softer in a quote); text with no span is soft.
// The title of an alert with no title of its own has the color of its
// kind.
@(private)
plain_line_color :: proc(l: ^Layout, para: ^Para) -> base.Color {
	if para.tint > 0 {
		return alert_color(l, document.Alert_Kind(para.tint - 1))
	}
	return para.src == nil && !para.quote ? l.style.text : l.style.secondary
}
