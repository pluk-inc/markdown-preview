package renderer

import "../../pkg/cairo"
import "../layout"
import "core:math"

Paper :: ^cairo.Context

@(private)
paper_save :: proc(cr: Paper) {
	cairo.save(cr)
}

@(private)
paper_restore :: proc(cr: Paper) {
	cairo.restore(cr)
}

@(private)
paper_move :: proc(cr: Paper, x, y: f64) {
	cairo.translate(cr, x, y)
}

@(private)
paper_scale :: proc(cr: Paper, x, y: f64) {
	cairo.scale(cr, x, y)
}

@(private)
paper_path :: proc(cr: Paper) {
	cairo.new_path(cr)
}

@(private)
paper_fill_path :: proc(cr: Paper) {
	cairo.fill(cr)
}

@(private)
paper_stroke_path :: proc(cr: Paper, width: f64) {
	cairo.set_line_width(cr, width)
	cairo.stroke(cr)
}

@(private)
clip_to_page :: proc(cr: Paper, top, bottom: f32) {
	cairo.new_path(cr)
	cairo.rectangle(cr, -1e6, f64(top), 2e6, f64(bottom - top))
	cairo.clip(cr)
}

@(private)
clip_to_sides :: proc(cr: Paper, x0, x1: f32) {
	cairo.new_path(cr)
	cairo.rectangle(cr, f64(x0), -1e6, f64(x1 - x0), 2e6)
	cairo.clip(cr)
}

@(private)
rounded_rect :: proc(cr: Paper, x, y, w, h, radius: f64, corners: bit_set[layout.Corner;u8]) {
	r := math.min(radius, w / 2, h / 2)
	places := [4]struct {
		corner: layout.Corner,
		x, y:   f64,
	}{{.Top_Left, x + r, y + r}, {.Top_Right, x + w - r, y + r}, {.Bottom_Right, x + w - r, y + h - r}, {.Bottom_Left, x + r, y + h - r}}
	cairo.new_sub_path(cr)
	for place, i in places {
		if r > 0 && (corners == {} || place.corner in corners) {
			cairo.arc(cr, place.x, place.y, r, math.PI + f64(i) * math.PI / 2, math.PI * 1.5 + f64(i) * math.PI / 2)
		} else {
			cairo.line_to(cr, i == 0 || i == 3 ? x : x + w, i < 2 ? y : y + h)
		}
	}
	cairo.close_path(cr)
}

@(private)
paper_image :: proc(cr: Paper, pixels: []u8, w, h: int, x, y, width, height: f32) -> bool {
	image := cairo.image_surface_create_for_data(raw_data(pixels), .Argb32, i32(w), i32(h), i32(w * 4))
	defer cairo.surface_destroy(image)
	cairo.save(cr)
	defer cairo.restore(cr)
	cairo.translate(cr, f64(x), f64(y))
	cairo.scale(cr, f64(width) / f64(w), f64(height) / f64(h))
	cairo.set_source_surface(cr, image, 0, 0)
	cairo.paint(cr)
	cairo.surface_finish(image)
	return cairo.status(cr) == 0
}
