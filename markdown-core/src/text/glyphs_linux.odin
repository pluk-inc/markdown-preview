package text

import "../../pkg/cairo"
import "../base"
import "base:runtime"
import "core:math"
import "core:strings"
import "core:sync"

TEXTURE_MOST :: 4096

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
	cairo.new_path(cr)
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

Line_Way :: enum {
	Nothing,
	Glyphs,
	Outlines,
}

@(private)
line_way :: proc(cr: ^cairo.Context, size: f32, color: bool) -> Line_Way {
	PIXELS_LEAST :: 0.5
	PIXELS_MOST :: 512
	m: [6]f64
	cairo.get_matrix(cr, &m)
	across, down := math.hypot(m[0], m[1]) * f64(size), math.hypot(m[2], m[3]) * f64(size)
	if !(min(across, down) >= PIXELS_LEAST) {
		return .Nothing
	}
	upright := m[1] == 0 && m[2] == 0
	square := abs(m[0] * m[2] + m[1] * m[3]) * f64(size) * f64(size) < 0.01 * across * down && abs(across - down) < 0.01 * across
	return max(across, down) <= PIXELS_MOST && (upright || square || color) ? .Glyphs : .Outlines
}

@(private)
glyphs_show :: proc(cr: ^cairo.Context, font: ^Font, glyphs: []cairo.Glyph) {
	if len(glyphs) == 0 {
		return
	}
	switch line_way(cr, font.size, font.face.color) {
	case .Nothing:
	case .Outlines:
		cairo.new_path(cr)
		glyphs_path(cr, font, glyphs)
		cairo.fill(cr)
	case .Glyphs:
		cairo.set_font_face(cr, face_cairo(font.face))
		cairo.set_font_size(cr, f64(font.size))
		cairo.show_glyphs(cr, raw_data(glyphs), i32(len(glyphs)))
	}
}

@(private)
glyphs_path :: proc(cr: ^cairo.Context, font: ^Font, glyphs: []cairo.Glyph) {
	steps := make([dynamic]base.Step, context.temp_allocator)
	for g in glyphs {
		clear(&steps)
		glyph_steps(font, u32(g.index), &steps)
		cairo.save(cr)
		cairo.translate(cr, g.x, g.y)
		steps_path(cr, steps[:])
		cairo.restore(cr)
	}
}

@(private)
visual_glyphs :: proc(v: Visual, x, y: f64, out: ^[dynamic]cairo.Glyph) {
	clear(out)
	pen := x + v.x
	for g in v.glyphs {
		append(out, cairo.Glyph{uint(g.id), pen + f64(g.dx), y - f64(g.dy)})
		pen += f64(g.advance)
	}
}

line_show :: proc(line: Line, cr: ^cairo.Context, x, y: f64) {
	if line.handle == nil {
		return
	}
	options_set(cr)
	glyphs := make([dynamic]cairo.Glyph, context.temp_allocator)
	for v in line.handle.visuals {
		if item := line.para.items[v.item]; item.kind == .Text {
			visual_glyphs(v, x, y, &glyphs)
			glyphs_show(cr, item.font, glyphs[:])
		}
	}
}

line_path :: proc(line: Line, cr: ^cairo.Context, x, y: f64) {
	if line.handle == nil {
		return
	}
	glyphs := make([dynamic]cairo.Glyph, context.temp_allocator)
	for v in line.handle.visuals {
		if item := line.para.items[v.item]; item.kind == .Text {
			visual_glyphs(v, x, y, &glyphs)
			glyphs_path(cr, item.font, glyphs[:])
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
				paper_show(cr, item.font, pieces, piece, glyphs[:])
				clear(&glyphs)
				piece = own
			}
			append(&glyphs, cairo.Glyph{uint(g.id), pen + f64(g.dx), f64(baseline - pieces[own].raise - g.dy)})
			pen += f64(g.advance)
		}
		paper_show(cr, item.font, pieces, piece, glyphs[:])
	}
}

@(private)
paper_show :: proc(cr: ^cairo.Context, font: ^Font, pieces: []Color_Piece, piece: int, glyphs: []cairo.Glyph) {
	if len(glyphs) > 0 {
		paper_set_color(cr, pieces[piece].color)
		glyphs_show(cr, font, glyphs)
	}
}

paper_draw_glyph :: proc(font: base.Font, glyph: u16, ctx: rawptr, x, baseline: f32, color: base.Color) {
	cr := cast(^cairo.Context)ctx
	options_set(cr)
	paper_set_color(cr, color)
	glyphs_show(cr, font_of(font), {{uint(glyph), f64(x), f64(baseline)}})
}

paper_set_color :: proc(cr: ^cairo.Context, c: base.Color) {
	cairo.set_source_rgba(cr, f64(c.r) / 255, f64(c.g) / 255, f64(c.b) / 255, f64(c.a) / 255)
}

@(private)
outline_funcs: rawptr
@(private)
outline_once: sync.Once

@(private)
glyph_steps :: proc(font: ^Font, glyph: u32, out: ^[dynamic]base.Step) {
	add :: proc "contextless" (out: rawptr, step: base.Step) {
		context = runtime.default_context()
		append(cast(^[dynamic]base.Step)out, step)
	}
	sync.once_do(&outline_once, proc() {
		outline_funcs = hb_draw_funcs_create()
		hb_draw_funcs_set_move_to_func(outline_funcs, proc "c" (_, out, _: rawptr, x, y: f32, _: rawptr) {
			add(out, {op = .Move, x = x * UNIT, y = -y * UNIT})
		}, nil, nil)
		hb_draw_funcs_set_line_to_func(outline_funcs, proc "c" (_, out, _: rawptr, x, y: f32, _: rawptr) {
			add(out, {op = .Line, x = x * UNIT, y = -y * UNIT})
		}, nil, nil)
		hb_draw_funcs_set_quadratic_to_func(outline_funcs, proc "c" (_, out, _: rawptr, x1, y1, x, y: f32, _: rawptr) {
			add(out, {op = .Quad, x1 = x1 * UNIT, y1 = -y1 * UNIT, x = x * UNIT, y = -y * UNIT})
		}, nil, nil)
		hb_draw_funcs_set_cubic_to_func(outline_funcs, proc "c" (_, out, _: rawptr, x1, y1, x2, y2, x, y: f32, _: rawptr) {
			add(out, {op = .Cubic, x1 = x1 * UNIT, y1 = -y1 * UNIT, x2 = x2 * UNIT, y2 = -y2 * UNIT, x = x * UNIT, y = -y * UNIT})
		}, nil, nil)
		hb_draw_funcs_set_close_path_func(outline_funcs, proc "c" (_, out, _: rawptr, _: rawptr) {
			add(out, {op = .Close})
		}, nil, nil)
		hb_draw_funcs_make_immutable(outline_funcs)
	})
	hb_font_draw_glyph(font.hb, glyph, outline_funcs, out)
}

glyph_svg_path :: proc(font: base.Font, glyph: u16, x, y: f32, out: ^strings.Builder) {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	steps := make([dynamic]base.Step, context.temp_allocator)
	glyph_steps(font_of(font), u32(glyph), &steps)
	for step in steps {
		points := [3][2]f32{{step.x1, step.y1}, {step.x2, step.y2}, {step.x, step.y}}
		letter: u8
		used: []int
		switch step.op {
		case .Move:
			letter, used = 'M', {2}
		case .Line:
			letter, used = 'L', {2}
		case .Quad:
			letter, used = 'Q', {0, 2}
		case .Cubic:
			letter, used = 'C', {0, 1, 2}
		case .Close:
			letter = 'Z'
		}
		strings.write_byte(out, letter)
		for k in used {
			base.write_number(out, f64(x) + f64(points[k].x))
			strings.write_byte(out, ' ')
			base.write_number(out, f64(y) + f64(points[k].y))
			strings.write_byte(out, ' ')
		}
	}
}
