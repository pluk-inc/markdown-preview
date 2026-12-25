package text

import "../../pkg/cairo"
import "../base"
import "base:runtime"
import "core:math"
import "core:strings"
import "core:sync"

@(private)
SCRATCH :: 256

Rasterizer :: struct {
	gray, color: ^cairo.Context,
	gray_image:  ^cairo.Surface,
	color_image: ^cairo.Surface,
	scale:       f32,
}

rasterizer_destroy :: proc(r: ^Rasterizer) {
	if r.gray != nil {
		cairo.destroy(r.gray)
		cairo.destroy(r.color)
		cairo.surface_destroy(r.gray_image)
		cairo.surface_destroy(r.color_image)
	}
	r^ = {}
}

rasterizer_set_scale :: proc(r: ^Rasterizer, scale: f32) {
	rasterizer_destroy(r)
	r.scale = scale
	r.gray_image = cairo.image_surface_create(.A8, SCRATCH, SCRATCH)
	r.color_image = cairo.image_surface_create(.Argb32, SCRATCH, SCRATCH)
	r.gray, r.color = cairo.create(r.gray_image), cairo.create(r.color_image)
	options_set(r.gray)
	options_set(r.color)
}

@(private)
options_set :: proc(cr: ^cairo.Context) {
	options := cairo.font_options_create()
	defer cairo.font_options_destroy(options)
	cairo.font_options_set_antialias(options, .Gray)
	cairo.font_options_set_hint_style(options, .None)
	cairo.font_options_set_hint_metrics(options, .Off)
	cairo.set_font_options(cr, options)
}

rasterize :: proc(r: ^Rasterizer, font: base.Font, glyph: u16, bin: u8, is_color: bool) -> (bitmap: Bitmap, ok: bool) {
	f := font_of(font)
	surface := is_color ? r.color_image : r.gray_image
	cr := is_color ? r.color : r.gray
	cairo.set_font_face(cr, face_cairo(f.face))
	cairo.set_font_size(cr, f64(f.size * r.scale))
	sub := f64(bin) / SUBPIXEL_BINS
	one := cairo.Glyph{index = uint(glyph)}
	box: cairo.Text_Extents
	cairo.glyph_extents(cr, &one, 1, &box)
	if box.width <= 0 || box.height <= 0 {
		return
	}
	x0, y0 := math.floor(box.x_bearing + sub) - 1, math.floor(box.y_bearing) - 1
	x1, y1 := math.ceil(box.x_bearing + box.width + sub) + 1, math.ceil(box.y_bearing + box.height) + 1
	w, h := min(int(x1 - x0), SCRATCH), min(int(y1 - y0), SCRATCH)
	cairo.set_operator(cr, .Clear)
	cairo.paint(cr)
	cairo.set_operator(cr, .Over)
	one.x, one.y = sub - x0, -y0
	cairo.show_glyphs(cr, &one, 1)
	cairo.surface_flush(surface)
	return Bitmap{pixels = cairo.image_surface_get_data(surface), stride = int(cairo.image_surface_get_stride(surface)), w = w, h = h, left = int(x0), top = int(-y0)}, true
}

@(private)
shape_draw :: proc(bitmap: Bitmap, steps: []base.Step, size, stroke: f32) -> bool {
	surface := cairo.image_surface_create(.A8, i32(bitmap.w), i32(bitmap.h))
	defer cairo.surface_destroy(surface)
	cr := cairo.create(surface)
	defer cairo.destroy(cr)
	if cairo.status(cr) != 0 {
		return false
	}
	cairo.translate(cr, f64(-bitmap.left), f64(bitmap.top))
	cairo.scale(cr, f64(size), f64(size))
	steps_path(cr, steps)
	if stroke == 0 {
		cairo.fill(cr)
	} else {
		cairo.set_line_width(cr, f64(stroke / size))
		cairo.stroke(cr)
	}
	cairo.surface_flush(surface)
	from, stride := cairo.image_surface_get_data(surface), int(cairo.image_surface_get_stride(surface))
	for row in 0 ..< bitmap.h {
		copy(bitmap.pixels[row * bitmap.stride:][:bitmap.w], from[row * stride:][:bitmap.w])
	}
	return true
}

steps_path :: proc(cr: ^cairo.Context, steps: []base.Step) {
	cairo.new_path(cr)
	for step in steps {
		x, y := f64(step.x), f64(step.y)
		switch step.op {
		case .Move:
			cairo.move_to(cr, x, y)
		case .Line:
			cairo.line_to(cr, x, y)
		case .Cubic:
			cairo.curve_to(cr, f64(step.x1), f64(step.y1), f64(step.x2), f64(step.y2), x, y)
		case .Quad:
			x0, y0: f64
			cairo.get_current_point(cr, &x0, &y0)
			cx, cy := f64(step.x1), f64(step.y1)
			cairo.curve_to(cr, x0 + (cx - x0) * 2 / 3, y0 + (cy - y0) * 2 / 3, x + (cx - x) * 2 / 3, y + (cy - y) * 2 / 3, x, y)
		case .Close:
			cairo.close_path(cr)
		}
	}
}

paper_draw_line :: proc(line: Line, ctx: rawptr, x, baseline: f32, pieces: []Color_Piece) {
	if line.handle == nil || len(pieces) == 0 {
		return
	}
	cr := cast(^cairo.Context)ctx
	options_set(cr)
	glyphs := make([dynamic]cairo.Glyph, context.temp_allocator)
	for v in line.handle.visuals {
		item := line.para.items[v.item]
		if item.kind != .Text {
			continue
		}
		cairo.set_font_face(cr, face_cairo(item.font.face))
		cairo.set_font_size(cr, f64(item.font.size))
		clear(&glyphs)
		piece := -1
		pen := f64(x) + v.x
		own := 0
		for g in v.glyphs {
			if pieces[own].start > int(g.cluster) {
				own = 0
			}
			for own + 1 < len(pieces) && pieces[own + 1].start <= int(g.cluster) {
				own += 1
			}
			if own != piece {
				paper_show(cr, pieces, piece, glyphs[:])
				clear(&glyphs)
				piece = own
			}
			append(&glyphs, cairo.Glyph{uint(g.id), pen + f64(g.dx), f64(baseline - pieces[own].raise - g.dy)})
			pen += f64(g.advance)
		}
		paper_show(cr, pieces, piece, glyphs[:])
	}
}

@(private)
paper_show :: proc(cr: ^cairo.Context, pieces: []Color_Piece, piece: int, glyphs: []cairo.Glyph) {
	if len(glyphs) > 0 {
		paper_set_color(cr, pieces[piece].color)
		cairo.show_glyphs(cr, raw_data(glyphs), i32(len(glyphs)))
	}
}

paper_draw_glyph :: proc(font: base.Font, glyph: u16, ctx: rawptr, x, baseline: f32, color: base.Color) {
	cr := cast(^cairo.Context)ctx
	options_set(cr)
	paper_set_color(cr, color)
	cairo.set_font_face(cr, face_cairo(font_of(font).face))
	cairo.set_font_size(cr, f64(font_of(font).size))
	one := cairo.Glyph{uint(glyph), f64(x), f64(baseline)}
	cairo.show_glyphs(cr, &one, 1)
}

paper_set_color :: proc(cr: ^cairo.Context, c: base.Color) {
	cairo.set_source_rgba(cr, f64(c.r) / 255, f64(c.g) / 255, f64(c.b) / 255, f64(c.a) / 255)
}

@(private)
outline_funcs: rawptr
@(private)
outline_once: sync.Once

@(private)
Outline :: struct {
	out:  ^strings.Builder,
	x, y: f64,
}

glyph_svg_path :: proc(font: base.Font, glyph: u16, x, y: f32, out: ^strings.Builder) {
	step :: proc(data: rawptr, letter: u8, points: ..[2]f32) {
		o := cast(^Outline)data
		strings.write_byte(o.out, letter)
		for p in points {
			base.write_number(o.out, o.x + f64(p.x) * UNIT)
			strings.write_byte(o.out, ' ')
			base.write_number(o.out, o.y - f64(p.y) * UNIT)
			strings.write_byte(o.out, ' ')
		}
	}
	sync.once_do(&outline_once, proc() {
		outline_funcs = hb_draw_funcs_create()
		hb_draw_funcs_set_move_to_func(outline_funcs, proc "c" (_, data, _: rawptr, x, y: f32, _: rawptr) {
			context = runtime.default_context()
			step(data, 'M', [2]f32{x, y})
		}, nil, nil)
		hb_draw_funcs_set_line_to_func(outline_funcs, proc "c" (_, data, _: rawptr, x, y: f32, _: rawptr) {
			context = runtime.default_context()
			step(data, 'L', [2]f32{x, y})
		}, nil, nil)
		hb_draw_funcs_set_quadratic_to_func(outline_funcs, proc "c" (_, data, _: rawptr, x1, y1, x, y: f32, _: rawptr) {
			context = runtime.default_context()
			step(data, 'Q', [2]f32{x1, y1}, [2]f32{x, y})
		}, nil, nil)
		hb_draw_funcs_set_cubic_to_func(outline_funcs, proc "c" (_, data, _: rawptr, x1, y1, x2, y2, x, y: f32, _: rawptr) {
			context = runtime.default_context()
			step(data, 'C', [2]f32{x1, y1}, [2]f32{x2, y2}, [2]f32{x, y})
		}, nil, nil)
		hb_draw_funcs_set_close_path_func(outline_funcs, proc "c" (_, data, _: rawptr, _: rawptr) {
			context = runtime.default_context()
			step(data, 'Z')
		}, nil, nil)
		hb_draw_funcs_make_immutable(outline_funcs)
	})
	outline := Outline{out, f64(x), f64(y)}
	hb_font_draw_glyph(font_of(font).hb, u32(glyph), outline_funcs, &outline)
}
