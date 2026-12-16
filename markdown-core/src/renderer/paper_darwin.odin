// Paper for Apple systems: the steps of a page of paper
// (`layout.paper_page_ops`) drawn into a context of CoreGraphics, as
// vector graphics and text (a PDF, a page of a printer, or the pixels of
// the preview of the print panel).
package renderer

import "../base"
import "../layout"
import "../svg"
import "../text"
import "base:runtime"
import "core:math"
import CG "core:sys/darwin/CoreGraphics"
import CT "core:sys/darwin/CoreText"

// Draws the steps into `ctx`, a context of CoreGraphics whose user space
// is the page of paper: points, x from the left of the layout, y down
// from the top of the page. The pictures of images are not drawn: the
// host has their pixels and draws them after (`Paper_Image`). Nothing is
// drawn above the page or below `height`: a record that crosses a cut is
// cut there.
paper_draw :: proc(ops: []layout.Paper_Op, ctx: rawptr, height: f32) {
	cg := CG.ContextRef(ctx)
	CG.ContextSaveGState(cg)
	defer CG.ContextRestoreGState(cg)
	// A path, not CGContextClipToRect: the SVG package declares that
	// function with a rectangle type of its own, and two declarations of
	// one function with two types break the build.
	CG.ContextBeginPath(cg)
	CG.ContextMoveToPoint(cg, -1e6, 0)
	CG.ContextAddLineToPoint(cg, 1e6, 0)
	CG.ContextAddLineToPoint(cg, 1e6, f64(height))
	CG.ContextAddLineToPoint(cg, -1e6, f64(height))
	CG.ContextClosePath(cg)
	CG.ContextClip(cg)
	// The SVG package frees the working memory of the call at each
	// drawing (`svg.open`, `svg.draw`): a memory of its own, not the one
	// that has the steps.
	figure_scratch: runtime.Default_Temp_Allocator
	figure_scratch_made := false
	defer if figure_scratch_made {
		runtime.default_temp_allocator_destroy(&figure_scratch)
	}
	for op in ops {
		switch o in op {
		case layout.Paper_Fill:
			paper_fill(cg, o)
		case layout.Paper_Shape:
			paper_shape(cg, o)
		case layout.Paper_Glyph:
			// The glyph stands up by a flip of the CTM at its place. Not by
			// the text matrix: PDFKit finds no text in a glyph drawn so.
			// The text matrix and the text position are no part of the
			// state that is saved: the ones of a line before flip the
			// glyph, and move its text in the PDF.
			set_fill(cg, o.color)
			CG.ContextSaveGState(cg)
			CG.ContextSetTextMatrix(cg, CG.AffineTransform{1, 0, 0, 1, 0, 0})
			CG.ContextSetTextPosition(cg, 0, 0)
			CG.ContextScaleCTM(cg, 1, -1)
			id := CG.Glyph(o.id)
			at := CG.Point{f64(o.x), -f64(o.y)}
			CT.FontDrawGlyphs(CT.FontRef(rawptr(o.font)), &id, &at, 1, cg)
			CG.ContextRestoreGState(cg)
		case layout.Paper_Text:
			text.paper_draw_line(o.line, ctx, o.x, o.baseline, o.pieces)
		case layout.Paper_Figure:
			if !figure_scratch_made {
				runtime.default_temp_allocator_init(&figure_scratch, 64 * 1024, context.allocator)
				figure_scratch_made = true
			}
			context.temp_allocator = runtime.default_temp_allocator(&figure_scratch)
			paper_figure(cg, o)
		case layout.Paper_Image:
		}
	}
}

@(private = "file")
set_fill :: proc(cg: CG.ContextRef, c: base.Color) {
	color := CG.ColorCreateSRGB(f64(c.r) / 255, f64(c.g) / 255, f64(c.b) / 255, f64(c.a) / 255)
	CG.ContextSetFillColorWithColor(cg, color)
	CG.ContextSetStrokeColorWithColor(cg, color)
	CG.ColorRelease(color)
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
	set_fill(cg, f.color)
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
	set_fill(cg, s.color)
	CG.ContextSaveGState(cg)
	defer CG.ContextRestoreGState(cg)
	CG.ContextTranslateCTM(cg, f64(s.x), f64(s.y))
	CG.ContextScaleCTM(cg, f64(s.size), f64(s.size))
	CG.ContextBeginPath(cg)
	for step in s.steps {
		switch step.op {
		case .Move:
			CG.ContextMoveToPoint(cg, f64(step.x), f64(step.y))
		case .Line:
			CG.ContextAddLineToPoint(cg, f64(step.x), f64(step.y))
		case .Cubic:
			CG.ContextAddCurveToPoint(cg, f64(step.x1), f64(step.y1), f64(step.x2), f64(step.y2), f64(step.x), f64(step.y))
		case .Quad:
			CG.ContextAddQuadCurveToPoint(cg, f64(step.x1), f64(step.y1), f64(step.x), f64(step.y))
		case .Close:
			CG.ContextClosePath(cg)
		}
	}
	if s.fill {
		CG.ContextFillPath(cg)
	} else {
		CG.ContextSetLineWidth(cg, f64(math.max(0.04 * s.size, 0.5) / s.size))
		CG.ContextStrokePath(cg)
	}
}

// The drawing of a figure, as lines and text; one with a mask as pixels at
// three times its size (`svg.draw_into`).
@(private = "file")
paper_figure :: proc(cg: CG.ContextRef, f: layout.Paper_Figure) {
	drawing, ok := svg.open(transmute([]u8)f.svg)
	if !ok {
		return
	}
	defer svg.close(drawing)
	if svg.draw_into(drawing, rawptr(cg), f64(f.x), f64(f.y), f64(f.w), f64(f.h)) {
		return
	}
	SCALE :: 3
	w, h := int(math.ceil(f.w * SCALE)), int(math.ceil(f.h * SCALE))
	pixels := make([]u8, w * h * 4)
	defer delete(pixels)
	if !svg.draw(drawing, 0, w, h, raw_data(pixels), w * 4) {
		return
	}
	space := CG.ColorSpaceCreateWithName(CG.ColorSpaceSRGB)
	defer CG.ColorSpaceRelease(space)
	bitmap := CG.BitmapContextCreate(raw_data(pixels), uint(w), uint(h), 8, uint(w * 4), space, CG.BitmapInfo(u32(CG.ImageAlphaInfo.PremultipliedFirst) | u32(CG.BitmapInfo.ByteOrder32Little)))
	if bitmap == nil {
		return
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
}
