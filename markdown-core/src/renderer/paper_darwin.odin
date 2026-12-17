// Paper for Apple systems: the steps of a page of paper
// (`layout.paper_page_ops`) drawn into a context of CoreGraphics, as
// vector graphics and text (a PDF, a page of a printer, or the pixels of
// the preview of the print panel).
package renderer

import "../base"
import "../layout"
import "../svg"
import "../text"
import "core:math"
import CG "core:sys/darwin/CoreGraphics"

// Draws the steps into `ctx`, a context of CoreGraphics whose user space
// is the page of paper: points, x from the left of the layout, y down
// from the top of the page. The pictures of images are not drawn: the
// host has their pixels and draws them after (`Paper_Image`). Nothing but
// the lines of the page (their text and formulas) is drawn above the page
// or below `height`:
// a record that crosses a cut is cut there.
paper_draw :: proc(ops: []layout.Paper_Op, ctx: rawptr, height: f32) {
	cg := CG.ContextRef(ctx)
	CG.ContextSaveGState(cg)
	defer CG.ContextRestoreGState(cg)
	// The lines of the page are not clipped, with their formulas: a line
	// that crosses the cut of a row whose cells' lines overlap ends inside
	// the paper of the page (`layout.paper_pages`), and is drawn whole.
	// The rest is cut at the cut.
	clipped := false
	defer if clipped {
		CG.ContextRestoreGState(cg)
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
			CG.ContextRestoreGState(cg)
			clipped = false
		} else if !in_line && !clipped {
			CG.ContextSaveGState(cg)
			clip_to_page(cg, height)
			clipped = true
		}
		switch o in op {
		case layout.Paper_Fill:
			paper_fill(cg, o)
		case layout.Paper_Shape:
			paper_shape(cg, o)
		case layout.Paper_Glyph:
			x, y := scaled(cg, o.x, o.y, o.scale)
			defer if o.scale > 0 {
				CG.ContextRestoreGState(cg)
			}
			text.paper_draw_glyph(o.font, o.id, ctx, x, y, o.color)
		case layout.Paper_Text:
			x, y := scaled(cg, o.x, o.baseline, o.scale)
			defer if o.scale > 0 {
				CG.ContextRestoreGState(cg)
			}
			text.paper_draw_line(o.line, ctx, x, y, o.pieces)
		case layout.Paper_Figure:
			figure_draw(rawptr(cg), o)
		case layout.Paper_Image, layout.Paper_Link:
		}
	}
}

// Where to draw what stands at (x, y) with a `scale` (0 for none): with
// one, the state of the context is saved, and what is drawn at (0, 0) is
// `scale` of its size at (x, y), the text of a table that paper makes
// smaller (`layout.paper_table`). The caller then restores the state.
@(private = "file")
scaled :: proc(cg: CG.ContextRef, x, y, scale: f32) -> (f32, f32) {
	if scale <= 0 {
		return x, y
	}
	CG.ContextSaveGState(cg)
	CG.ContextTranslateCTM(cg, f64(x), f64(y))
	CG.ContextScaleCTM(cg, f64(scale), f64(scale))
	return 0, 0
}

// Clips to the page from its top to `height`. A path, not
// CGContextClipToRect: the SVG package declares that function with a
// rectangle type of its own, and two declarations of one function with
// two types break the build.
@(private = "file")
clip_to_page :: proc(cg: CG.ContextRef, height: f32) {
	CG.ContextBeginPath(cg)
	CG.ContextMoveToPoint(cg, -1e6, 0)
	CG.ContextAddLineToPoint(cg, 1e6, 0)
	CG.ContextAddLineToPoint(cg, 1e6, f64(height))
	CG.ContextAddLineToPoint(cg, -1e6, f64(height))
	CG.ContextClosePath(cg)
	CG.ContextClip(cg)
}

// A rectangle with its round corners, as a path of the context.
@(private = "file")
rounded_rect :: proc(cg: CG.ContextRef, x, y, w, h, radius: f64, corners: bit_set[layout.Corner;u8]) {
	r := math.min(radius, w / 2, h / 2)
	round :: proc(corners: bit_set[layout.Corner;u8], c: layout.Corner, r: f64) -> f64 {
		return corners == {} || c in corners ? r : 0
	}
	tl, tr := round(corners, .Top_Left, r), round(corners, .Top_Right, r)
	bl, br := round(corners, .Bottom_Left, r), round(corners, .Bottom_Right, r)
	CG.ContextMoveToPoint(cg, x + tl, y)
	CG.ContextAddArcToPoint(cg, x + w, y, x + w, y + h, tr)
	CG.ContextAddArcToPoint(cg, x + w, y + h, x, y + h, br)
	CG.ContextAddArcToPoint(cg, x, y + h, x, y, bl)
	CG.ContextAddArcToPoint(cg, x, y, x + w, y, tl)
	CG.ContextClosePath(cg)
}

@(private = "file")
paper_fill :: proc(cg: CG.ContextRef, f: layout.Paper_Fill) {
	if f.color.a == 0 || f.w <= 0 || f.h <= 0 {
		return
	}
	text.paper_set_color(cg, f.color)
	x, y, w, h := f64(f.x), f64(f.y), f64(f.w), f64(f.h)
	CG.ContextBeginPath(cg)
	if f.ring > 0 {
		// A line of the ring's width inside the rectangle.
		half := f64(f.ring) / 2
		rounded_rect(cg, x + half, y + half, w - 2 * half, h - 2 * half, math.max(f64(f.radius) - half, 0), f.corners)
		CG.ContextSetLineWidth(cg, f64(f.ring))
		CG.ContextStrokePath(cg)
		return
	}
	rounded_rect(cg, x, y, w, h, f64(f.radius), f.corners)
	CG.ContextFillPath(cg)
}

// A path of steps in a box of `size` points (`text.rasterize_shape` has
// the same numbers): filled, or a line along it as wide as the lines of a
// formula.
@(private = "file")
paper_shape :: proc(cg: CG.ContextRef, s: layout.Paper_Shape) {
	if len(s.steps) == 0 || s.size <= 0 {
		return
	}
	text.paper_set_color(cg, s.color)
	CG.ContextSaveGState(cg)
	defer CG.ContextRestoreGState(cg)
	CG.ContextTranslateCTM(cg, f64(s.x), f64(s.y))
	CG.ContextScaleCTM(cg, f64(s.size), f64(s.size))
	text.steps_path(cg, s.steps)
	if s.fill {
		CG.ContextFillPath(cg)
	} else {
		CG.ContextSetLineWidth(cg, f64(layout.shape_line_width(s.size) / s.size))
		CG.ContextStrokePath(cg)
	}
}

// The drawing of a figure in a context whose y goes down, as lines and
// text; one with a mask as pixels at three times its size
// (`svg.draw_into`). False for markup that the core cannot draw.
figure_draw :: proc(ctx: rawptr, f: layout.Paper_Figure) -> bool {
	cg := CG.ContextRef(ctx)
	// An image in a figure shows as nothing, as on the view.
	drawing, ok := svg.open(transmute([]u8)f.svg, empty_images = true)
	if !ok {
		return false
	}
	defer svg.close(drawing)
	if svg.draw_into(drawing, rawptr(cg), f64(f.x), f64(f.y), f64(f.w), f64(f.h)) {
		return true
	}
	SCALE :: 3
	w, h := int(math.ceil(f.w * SCALE)), int(math.ceil(f.h * SCALE))
	pixels := make([]u8, w * h * 4)
	defer delete(pixels)
	if !svg.draw(drawing, 0, w, h, raw_data(pixels), w * 4) {
		return false
	}
	space := CG.ColorSpaceCreateWithName(CG.ColorSpaceSRGB)
	defer CG.ColorSpaceRelease(space)
	bitmap := CG.BitmapContextCreate(raw_data(pixels), uint(w), uint(h), 8, uint(w * 4), space, CG.BitmapInfo(u32(CG.ImageAlphaInfo.PremultipliedFirst) | u32(CG.BitmapInfo.ByteOrder32Little)))
	if bitmap == nil {
		return false
	}
	defer CG.ContextRelease(bitmap)
	image := CG.BitmapContextCreateImage(bitmap)
	defer CG.ImageRelease(image)
	// The image stands up in a context whose y goes down.
	CG.ContextSaveGState(cg)
	CG.ContextTranslateCTM(cg, f64(f.x), f64(f.y + f.h))
	CG.ContextScaleCTM(cg, 1, -1)
	place: CG.Rect
	place.size.width, place.size.height = f64(f.w), f64(f.h)
	CG.ContextDrawImage(cg, place, image)
	CG.ContextRestoreGState(cg)
	return true
}
