// Paper: the steps of a page of paper (`layout.paper_page_ops`) drawn
// into a context of the system, as vector graphics and text (a PDF, a
// page of a printer, or the pixels of the preview of the print panel).
package renderer

import "../layout"
import "../svg"
import "../text"
import "core:math"

// Draws the steps into `ctx`, a context of the system (CoreGraphics, Cairo) whose
// user space is the page of paper: points, x from the left of the layout, y down
// from the top of the page. The pictures of images are not drawn: the
// host has their pixels and draws them after (`Paper_Image`). Nothing but
// the lines of the page (their text and formulas) is drawn above the page
// or below `height`:
// a record that crosses a cut is cut there. `above` and `below` are more
// points to draw in where the page has no cut: the outer half of the edge
// of a box that starts or ends the document.
paper_draw :: proc(ops: []layout.Paper_Op, ctx: rawptr, height: f32, left: f32 = 0, above: f32 = 0, below: f32 = 0) {
	paper := Paper(ctx)
	paper_save(paper)
	defer paper_restore(paper)
	paper_move(paper, -f64(left), 0)
	// The lines of the page are not clipped, with their formulas: a line
	// that crosses the cut of a row whose cells' lines overlap ends inside
	// the paper of the page (`layout.paper_pages`), and is drawn whole.
	// The rest is cut at the cut.
	clipped := false
	defer if clipped {
		paper_restore(paper)
	}
	for op in ops {
		in_line := false
		#partial switch o in op {
		case layout.Paper_Image, layout.Paper_Link:
			// The host draws pictures; a link is no drawing.
			continue
		case layout.Paper_Text, layout.Paper_Glyph:
			in_line = true
		case layout.Paper_Fill:
			in_line = o.in_line
		case layout.Paper_Shape:
			in_line = o.in_line
		}
		if in_line && clipped {
			paper_restore(paper)
			clipped = false
		} else if !in_line && !clipped {
			paper_save(paper)
			clip_to_page(paper, -above, height + below)
			clipped = true
		}
		switch o in op {
		case layout.Paper_Fill:
			paper_fill(paper, o)
		case layout.Paper_Shape:
			paper_shape(paper, o)
		case layout.Paper_Glyph:
			x, y := scaled(paper, o.x, o.y, o.scale)
			defer if o.scale > 0 {
				paper_restore(paper)
			}
			text.paper_draw_glyph(o.font, o.id, ctx, x, y, o.color)
		case layout.Paper_Text:
			x, y := scaled(paper, o.x, o.baseline, o.scale)
			defer if o.scale > 0 {
				paper_restore(paper)
			}
			if o.sides != {} {
				paper_save(paper)
				clip_to_sides(paper, o.sides[0], o.sides[1])
			}
			defer if o.sides != {} {
				paper_restore(paper)
			}
			text.paper_draw_line(o.line, ctx, x, y, o.pieces)
		case layout.Paper_Figure:
			figure_draw(ctx, o)
		case layout.Paper_Image, layout.Paper_Link:
		}
	}
}

// Where to draw what stands at (x, y) with a `scale` (0 for none): with
// one, the state of the context is saved, and what is drawn at (0, 0) is
// `scale` of its size at (x, y), the text of a table that paper makes
// smaller (`layout.paper_table`). The caller then restores the state.
@(private = "file")
scaled :: proc(paper: Paper, x, y, scale: f32) -> (f32, f32) {
	if scale <= 0 {
		return x, y
	}
	paper_save(paper)
	paper_move(paper, f64(x), f64(y))
	paper_scale(paper, f64(scale), f64(scale))
	return 0, 0
}

@(private = "file")
paper_fill :: proc(paper: Paper, f: layout.Paper_Fill) {
	if f.color.a == 0 || f.w <= 0 || f.h <= 0 {
		return
	}
	text.paper_set_color(paper, f.color)
	x, y, w, h := f64(f.x), f64(f.y), f64(f.w), f64(f.h)
	paper_path(paper)
	if f.ring > 0 {
		// A line of the ring's width inside the rectangle.
		half := f64(f.ring) / 2
		rounded_rect(paper, x + half, y + half, w - 2 * half, h - 2 * half, math.max(f64(f.radius) - half, 0), f.corners)
		paper_stroke_path(paper, f64(f.ring))
		return
	}
	rounded_rect(paper, x, y, w, h, f64(f.radius), f.corners)
	paper_fill_path(paper)
}

// A path of steps in a box of `size` points (`text.rasterize_shape` has
// the same numbers): filled, or a line along it as wide as the lines of a
// formula.
@(private = "file")
paper_shape :: proc(paper: Paper, s: layout.Paper_Shape) {
	if len(s.steps) == 0 || s.size <= 0 {
		return
	}
	text.paper_set_color(paper, s.color)
	paper_save(paper)
	defer paper_restore(paper)
	paper_move(paper, f64(s.x), f64(s.y))
	paper_scale(paper, f64(s.size), f64(s.size))
	paper_path(paper)
	text.steps_path(paper, s.steps)
	if s.fill {
		paper_fill_path(paper)
	} else {
		paper_stroke_path(paper, f64(layout.shape_line_width(s.size) / s.size))
	}
}

// The drawing of a figure in a context whose y goes down, as lines and
// text; one with a mask as pixels at three times its size
// (`svg.draw_into`). False for markup that the core cannot draw.
figure_draw :: proc(ctx: rawptr, f: layout.Paper_Figure) -> bool {
	paper := Paper(ctx)
	// An image in a figure shows as nothing, as on the view.
	drawing, ok := svg.open(transmute([]u8)f.svg, empty_images = true)
	if !ok {
		return false
	}
	defer svg.close(drawing)
	if svg.draw_into(drawing, ctx, f64(f.x), f64(f.y), f64(f.w), f64(f.h)) {
		return true
	}
	SCALE :: 3
	w, h := int(math.ceil(f.w * SCALE)), int(math.ceil(f.h * SCALE))
	pixels := make([]u8, w * h * 4)
	defer delete(pixels)
	if !svg.draw(drawing, 0, w, h, raw_data(pixels), w * 4) {
		return false
	}
	return paper_image(paper, pixels, w, h, f.x, f.y, f.w, f.h)
}
