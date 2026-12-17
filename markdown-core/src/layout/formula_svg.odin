package layout

import "../document"

// A formula as a picture of its own, for a book (EPUB): the ops that
// paper draws for it (`formula_ops`), which `renderer.ops_svg` writes as
// SVG. No text and no font is in such a file, so each reader shows the
// formula as the page does.

// The points of such a picture to the em of the text around the
// formula: a picture has no em of the text that shows it, so the host
// gives its size in em (`formula_picture`).
PICTURE_EM :: 16

// The ops of a formula of a text (`formula_target`) at the top left of a
// picture, in the color of the text of the look, and the size of the
// picture in em of the text around it: `height` above the line that the
// text stands on, `depth` below. False for a formula with no layout
// (an error).
formula_picture :: proc(l: ^Layout, target: document.Target, out: ^[dynamic]Paper_Op) -> (width, height, depth: f32, ok: bool) {
	record := formula_record(l, target)
	if !record.ok {
		return
	}
	formula_ops(l, record, 0, 0, PICTURE_EM * FORMULA_SIZE, l.style.text, out)
	return record.width * FORMULA_SIZE, record.height * FORMULA_SIZE, record.depth * FORMULA_SIZE, true
}

// The width of the line along a shape that is not filled: a part of its
// size, and never thinner than half a point.
shape_line_width :: proc(size: f32) -> f32 {
	return max(0.04 * size, 0.5)
}
