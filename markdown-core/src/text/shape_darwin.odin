// Shapes of an outline, for the formulas of math: a shape that no font
// has (a tall root, a long brace) is drawn from its outline.
package text

import "../base"
import "core:math"
import CG "core:sys/darwin/CoreGraphics"

// The pixels of a piece of a shape (`cache_shape`), the columns from
// `from` of its width and `most_wide` of them at the most: one byte for
// each pixel, rows from the top down. False for a piece after the last. `left` is the pixels from the origin of the points
// to the left edge, `top` the pixels from the origin up to the top
// edge. The caller frees them with `shape_free`.
@(private)
rasterize_shape :: proc(steps: []base.Step, size: f32, fill: bool, from, most_wide: int) -> (bitmap: Bitmap, ok: bool) {
	if len(steps) == 0 || size <= 0 {
		return
	}
	// The box of all points; a curve stays in the box of its points.
	x0, y0 := max(f32), max(f32)
	x1, y1 := min(f32), min(f32)
	for step in steps {
		points: [][2]f32
		switch step.op {
		case .Move, .Line:
			points = {{step.x, step.y}}
		case .Cubic:
			points = {{step.x1, step.y1}, {step.x2, step.y2}, {step.x, step.y}}
		case .Quad:
			points = {{step.x1, step.y1}, {step.x, step.y}}
		case .Close:
		}
		for p in points {
			x0, y0 = min(x0, p.x), min(y0, p.y)
			x1, y1 = max(x1, p.x), max(y1, p.y)
		}
	}
	if x1 < x0 || y1 < y0 {
		return
	}
	// A line along the path is as wide as the lines of a formula.
	line := max(0.04 * size, 1)
	pad := fill ? f32(1) : line / 2 + 1
	left := int(math.floor(x0 * size - pad)) + from
	top := int(math.floor(y0 * size - pad))
	w := min(int(math.ceil(x1 * size + pad)) - left, most_wide)
	h := min(int(math.ceil(y1 * size + pad)) - top, 4096)
	if w <= 0 || h <= 0 {
		return
	}
	space := CG.ColorSpaceCreateDeviceGray()
	defer CG.ColorSpaceRelease(space)
	pixels := make([]u8, w * h)
	cg := CG.BitmapContextCreate(raw_data(pixels), uint(w), uint(h), 8, uint(w), space, CG.BitmapInfo(u32(CG.ImageAlphaInfo.None)))
	if cg == nil {
		delete(pixels)
		return
	}
	defer CG.ContextRelease(cg)
	// The points go down from the top; the context goes up from the
	// bottom.
	CG.ContextTranslateCTM(cg, f64(-left), f64(h + top))
	CG.ContextScaleCTM(cg, f64(size), -f64(size))
	CG.ContextSetGrayFillColor(cg, 1, 1)
	CG.ContextSetGrayStrokeColor(cg, 1, 1)
	steps_path(cg, steps)
	if fill {
		CG.ContextFillPath(cg)
	} else {
		CG.ContextSetLineWidth(cg, f64(line / size))
		CG.ContextStrokePath(cg)
	}
	return Bitmap{pixels = raw_data(pixels), stride = w, w = w, h = h, left = left, top = -top}, true
}

@(private)
shape_free :: proc(bitmap: Bitmap) {
	delete(bitmap.pixels[:bitmap.w * bitmap.h])
}

// The steps of a shape as the path of a context of CoreGraphics, in the
// units of the steps (a context of the screen's pixels of a shape, and
// one of paper).
steps_path :: proc(cg: CG.ContextRef, steps: []base.Step) {
	CG.ContextBeginPath(cg)
	for step in steps {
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
}
