package renderer

import "../layout"
import "core:math"
import CG "core:sys/darwin/CoreGraphics"

Paper :: CG.ContextRef

@(private)
paper_save :: proc(cg: Paper) {
	CG.ContextSaveGState(cg)
}

@(private)
paper_restore :: proc(cg: Paper) {
	CG.ContextRestoreGState(cg)
}

@(private)
paper_move :: proc(cg: Paper, x, y: f64) {
	CG.ContextTranslateCTM(cg, x, y)
}

@(private)
paper_scale :: proc(cg: Paper, x, y: f64) {
	CG.ContextScaleCTM(cg, x, y)
}

@(private)
paper_path :: proc(cg: Paper) {
	CG.ContextBeginPath(cg)
}

@(private)
paper_fill_path :: proc(cg: Paper) {
	CG.ContextFillPath(cg)
}

@(private)
paper_stroke_path :: proc(cg: Paper, width: f64) {
	CG.ContextSetLineWidth(cg, width)
	CG.ContextStrokePath(cg)
}

// Clips to the page from `top` to `bottom`. A path, not
// CGContextClipToRect: the SVG package declares that function with a
// rectangle type of its own, and two declarations of one function with
// two types break the build.
@(private)
clip_to_page :: proc(cg: Paper, top, bottom: f32) {
	CG.ContextBeginPath(cg)
	CG.ContextMoveToPoint(cg, -1e6, f64(top))
	CG.ContextAddLineToPoint(cg, 1e6, f64(top))
	CG.ContextAddLineToPoint(cg, 1e6, f64(bottom))
	CG.ContextAddLineToPoint(cg, -1e6, f64(bottom))
	CG.ContextClosePath(cg)
	CG.ContextClip(cg)
}

@(private)
clip_to_sides :: proc(cg: Paper, x0, x1: f32) {
	CG.ContextBeginPath(cg)
	CG.ContextMoveToPoint(cg, f64(x0), -1e6)
	CG.ContextAddLineToPoint(cg, f64(x1), -1e6)
	CG.ContextAddLineToPoint(cg, f64(x1), 1e6)
	CG.ContextAddLineToPoint(cg, f64(x0), 1e6)
	CG.ContextClosePath(cg)
	CG.ContextClip(cg)
}

// A rectangle with its round corners, as a path of the context.
@(private)
rounded_rect :: proc(cg: Paper, x, y, w, h, radius: f64, corners: bit_set[layout.Corner;u8]) {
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

@(private)
paper_image :: proc(cg: Paper, pixels: []u8, w, h: int, x, y, width, height: f32) -> bool {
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
	CG.ContextTranslateCTM(cg, f64(x), f64(y + height))
	CG.ContextScaleCTM(cg, 1, -1)
	place: CG.Rect
	place.size.width, place.size.height = f64(width), f64(height)
	CG.ContextDrawImage(cg, place, image)
	CG.ContextRestoreGState(cg)
	return true
}
