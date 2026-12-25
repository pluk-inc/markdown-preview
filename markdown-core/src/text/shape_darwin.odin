package text

import "../base"
import CG "core:sys/darwin/CoreGraphics"

@(private)
shape_draw :: proc(bitmap: Bitmap, steps: []base.Step, size, stroke: f32) -> bool {
	space := CG.ColorSpaceCreateDeviceGray()
	defer CG.ColorSpaceRelease(space)
	cg := CG.BitmapContextCreate(bitmap.pixels, uint(bitmap.w), uint(bitmap.h), 8, uint(bitmap.stride), space, CG.BitmapInfo(u32(CG.ImageAlphaInfo.None)))
	if cg == nil {
		return false
	}
	defer CG.ContextRelease(cg)
	// The points go down from the top; the context goes up from the
	// bottom.
	CG.ContextTranslateCTM(cg, f64(-bitmap.left), f64(bitmap.h - bitmap.top))
	CG.ContextScaleCTM(cg, f64(size), -f64(size))
	CG.ContextSetGrayFillColor(cg, 1, 1)
	CG.ContextSetGrayStrokeColor(cg, 1, 1)
	steps_path(cg, steps)
	if stroke == 0 {
		CG.ContextFillPath(cg)
	} else {
		CG.ContextSetLineWidth(cg, f64(stroke / size))
		CG.ContextStrokePath(cg)
	}
	return true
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
