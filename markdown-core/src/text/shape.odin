// Shapes of an outline, for the formulas of math: a shape that no font
// has (a tall root, a long brace) is drawn from its outline.
package text

import "../base"
import "core:math"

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
	stroke := fill ? 0 : max(0.04 * size, 1)
	pad := stroke / 2 + 1
	left := int(math.floor(x0 * size - pad)) + from
	top := int(math.floor(y0 * size - pad))
	w := min(int(math.ceil(x1 * size + pad)) - left, most_wide)
	h := min(int(math.ceil(y1 * size + pad)) - top, 4096)
	if w <= 0 || h <= 0 {
		return
	}
	bitmap = Bitmap{pixels = raw_data(make([]u8, w * h)), stride = w, w = w, h = h, left = left, top = -top}
	if !shape_draw(bitmap, steps, size, stroke) {
		shape_free(bitmap)
		return {}, false
	}
	return bitmap, true
}

@(private)
shape_free :: proc(bitmap: Bitmap) {
	delete(bitmap.pixels[:bitmap.w * bitmap.h])
}
