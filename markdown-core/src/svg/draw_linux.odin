package svg

import "../../pkg/cairo"
import "../base"
import "../text"
import "core:encoding/xml"
import "core:math"
import "core:mem/virtual"
import "core:strings"

Way :: enum {
	Fill,
	Fill_And_Keep,
	Stroke,
}

paint :: proc(s: ^Svg, cr: ^cairo.Context, id: xml.Element_ID, value: Paint, opacity: f64, way := Way.Fill) {
	switch value.kind {
	case .None:
		return
	case .Color:
		cairo.set_source_rgba(cr, value.rgba.r, value.rgba.g, value.rgba.b, value.rgba.a * opacity)
	case .Server:
		space, paints := gradient_space(s, value.server, id)
		gradient := paints ? gradient_of(s, value.server, opacity) : nil
		if gradient == nil {
			if way != .Fill_And_Keep {
				cairo.new_path(cr)
			}
			return
		}
		defer cairo.pattern_destroy(gradient)
		before: Matrix
		cairo.get_matrix(cr, &before)
		if !concat(cr, space) {
			return
		}
		cairo.set_source(cr, gradient)
		cairo.set_matrix(cr, &before)
	}
	switch way {
	case .Fill:
		cairo.fill(cr)
	case .Fill_And_Keep:
		cairo.fill_preserve(cr)
	case .Stroke:
		cairo.stroke(cr)
	}
}

gradient_of :: proc(s: ^Svg, id: xml.Element_ID, opacity: f64) -> ^cairo.Pattern {
	pattern: ^cairo.Pattern
	switch s.doc.elements[id].ident {
	case "linearGradient":
		pattern = cairo.pattern_create_linear(attr_number(s, id, "x1", 0), attr_number(s, id, "y1", 0), attr_number(s, id, "x2", 1), attr_number(s, id, "y2", 0))
	case "radialGradient":
		focus, center, r := radial_of(s, id)
		pattern = cairo.pattern_create_radial(focus.x, focus.y, 0, center.x, center.y, r)
	case:
		return nil
	}
	cairo.pattern_set_extend(pattern, .Pad)
	stops, last := 0, 0.0
	for value in s.doc.elements[id].value {
		stop, is_element := value.(xml.Element_ID)
		if !is_element || s.doc.elements[stop].ident != "stop" {
			continue
		}
		rgba := s.styles[stop].stop_color
		last = max(last, clamp(attr_number(s, stop, "offset", 0), 0, 1))
		cairo.pattern_add_color_stop_rgba(pattern, last, rgba.r, rgba.g, rgba.b, rgba.a * attr_number(s, stop, "stop-opacity", 1) * opacity)
		stops += 1
	}
	if stops == 0 {
		cairo.pattern_destroy(pattern)
		return nil
	}
	return pattern
}

stroke_setup :: proc(cr: ^cairo.Context, style: ^Style) {
	cairo.set_line_width(cr, style.stroke_width)
	cairo.set_line_cap(cr, i32(style.cap))
	cairo.set_line_join(cr, i32(style.join))
	cairo.set_miter_limit(cr, style.miter)
	cairo.set_dash(cr, raw_data(style.dashes), i32(len(style.dashes)), style.dash_offset)
}

concat :: proc(cr: ^cairo.Context, m: Matrix) -> bool {
	now: Matrix
	cairo.get_matrix(cr, &now)
	size := (now.a * now.d - now.b * now.c) * (m.a * m.d - m.b * m.c)
	if size == 0 || math.is_nan(size) || math.is_inf(size) {
		return false
	}
	m := m
	cairo.transform(cr, &m)
	return true
}

segments_add :: proc(cr: ^cairo.Context, segments: []Segment) {
	for segment in segments {
		p := segment.p
		switch segment.kind {
		case .Move:
			cairo.move_to(cr, p[0], p[1])
		case .Line:
			cairo.line_to(cr, p[0], p[1])
		case .Cubic:
			cairo.curve_to(cr, p[0], p[1], p[2], p[3], p[4], p[5])
		case .Close:
			cairo.close_path(cr)
		}
	}
}

ellipse_add :: proc(cr: ^cairo.Context, cx, cy, rx, ry: f64) {
	if rx <= 0 || ry <= 0 {
		return
	}
	cairo.save(cr)
	defer cairo.restore(cr)
	if concat(cr, {rx, 0, 0, ry, cx, cy}) {
		cairo.new_sub_path(cr)
		cairo.arc(cr, 0, 0, 1, 0, math.TAU)
		cairo.close_path(cr)
	}
}

shape_add :: proc(s: ^Svg, cr: ^cairo.Context, id: xml.Element_ID) -> bool {
	segments: [dynamic]Segment
	segments.allocator = context.temp_allocator
	if shape_segments(s, id, &segments) {
		segments_add(cr, segments[:])
		return true
	}
	cx, _ := live_number(s, id, "cx")
	cy, _ := live_number(s, id, "cy")
	switch s.doc.elements[id].ident {
	case "ellipse":
		rx, _ := live_number(s, id, "rx")
		ry, _ := live_number(s, id, "ry")
		ellipse_add(cr, cx, cy, rx, ry)
	case "circle":
		r, _ := live_number(s, id, "r")
		ellipse_add(cr, cx, cy, r, r)
	case:
		return false
	}
	return true
}

shadow_draw :: proc(cr: ^cairo.Context, group: ^cairo.Pattern, shadow: Shadow, opacity: f64) -> bool {
	m: Matrix
	cairo.get_matrix(cr, &m)
	cairo.save(cr)
	defer cairo.restore(cr)
	cairo.identity_matrix(cr)
	x0, y0, x1, y1: f64
	cairo.clip_extents(cr, &x0, &y0, &x1, &y1)
	x0, y0 = math.floor(x0), math.floor(y0)
	w, h := int(math.ceil(x1 - x0)), int(math.ceil(y1 - y0))
	if w <= 0 || h <= 0 || w > 16384 || h > 16384 {
		return true
	}
	cover := cairo.image_surface_create(.A8, i32(w), i32(h))
	defer cairo.surface_destroy(cover)
	drawn := cairo.create(cover)
	m.tx -= x0
	m.ty -= y0
	cairo.set_matrix(drawn, &m)
	cairo.set_source(drawn, group)
	cairo.paint(drawn)
	failed := cairo.status(drawn) != 0
	cairo.destroy(drawn)
	cairo.surface_flush(cover)
	pixels := cairo.image_surface_get_data(cover)
	if failed || pixels == nil {
		return false
	}
	blur(pixels, w, h, 1, int(cairo.image_surface_get_stride(cover)), shadow.blur)
	cairo.surface_mark_dirty(cover)
	cairo.set_source_rgba(cr, shadow.color.r, shadow.color.g, shadow.color.b, shadow.color.a * opacity)
	cairo.mask_surface(cr, cover, x0 + shadow.dx, y0 + shadow.dy)
	return true
}

clip_to :: proc(cr: ^cairo.Context, place: [4]f64) {
	cairo.new_path(cr)
	cairo.rectangle(cr, place[0], place[1], place[2], place[3])
	cairo.clip(cr)
}

draw_element :: proc(s: ^Svg, cr: ^cairo.Context, id: xml.Element_ID) {
	el := &s.doc.elements[id]
	style := &s.styles[id]
	MASKS_MOST :: 4
	switch el.ident {
	case "defs", "linearGradient", "radialGradient", "mask", "clipPath", "filter", "animate", "animateTransform", "title", "desc", "metadata", "style":
		return
	}
	outside := cr
	cr := cr
	opacity := opacity_at(s, id)
	if opacity <= 0 || hidden_now(s, id) {
		return
	}
	cairo.save(outside)
	defer cairo.restore(outside)
	if written, has := live(s, id, "transform"); has && !concat(cr, transform_of(written)) {
		return
	}
	if clip, known := referred(s, id, "clip-path"); known {
		cairo.new_path(cr)
		any := false
		for value in s.doc.elements[clip].value {
			if child, is_element := value.(xml.Element_ID); is_element && shape_add(s, cr, child) {
				any = true
				if s.styles[child].clip_even_odd {
					cairo.set_fill_rule(cr, .Even_Odd)
				}
			}
		}
		if any {
			cairo.clip(cr)
		}
		cairo.set_fill_rule(cr, .Winding)
	}
	cover: ^cairo.Surface
	if mask, known := referred(s, id, "mask"); known && s.masks < MASKS_MOST {
		s.masks += 1
		defer s.masks -= 1
		light := mask_kind(s, mask) == .Light
		cover = cairo.image_surface_create(light ? .Argb32 : .A8, i32(s.width), i32(s.height))
		inner := cairo.create(cover)
		defer {
			s.failed |= cairo.status(inner) != 0
			cairo.destroy(inner)
		}
		m: Matrix
		cairo.get_matrix(cr, &m)
		cairo.set_matrix(inner, &m)
		if region, has := region_of(s, mask, "maskUnits"); has {
			clip_to(inner, region)
		}
		for value in s.doc.elements[mask].value {
			if child, is_element := value.(xml.Element_ID); is_element {
				draw_element(s, inner, child)
			}
		}
		if light {
			cairo.surface_flush(cover)
			if pixels := cairo.image_surface_get_data(cover); pixels != nil {
				row := int(cairo.image_surface_get_stride(cover))
				light_of(pixels, s.width, s.height, row, pixels[3:], 4, row)
				cairo.surface_mark_dirty(cover)
			}
		}
		cairo.push_group(cr)
	}
	defer if cover != nil {
		cairo.pop_group_to_source(outside)
		cairo.identity_matrix(outside)
		cairo.mask_surface(outside, cover, 0, 0)
		cairo.surface_destroy(cover)
	}
	m: Matrix
	cairo.get_matrix(cr, &m)
	region, bounded := blur_region(s, id)
	if bounded {
		clip_to(cr, region)
	}
	deviation, blurred := blur_of(s, m, id)
	soft: ^cairo.Surface
	if blurred {
		soft = cairo.image_surface_create(.Argb32, i32(s.width), i32(s.height))
		cr = cairo.create(soft)
		cairo.set_matrix(cr, &m)
		if bounded {
			clip_to(cr, region)
		}
	}
	defer if blurred {
		s.failed |= cairo.status(cr) != 0
		cairo.destroy(cr)
		cairo.surface_flush(soft)
		if pixels := cairo.image_surface_get_data(soft); pixels != nil {
			blur_colors(pixels, s.width, s.height, int(cairo.image_surface_get_stride(soft)), deviation)
			cairo.surface_mark_dirty(soft)
		}
		cairo.identity_matrix(outside)
		cairo.set_source_surface(outside, soft, 0, 0)
		cairo.paint(outside)
		cairo.surface_destroy(soft)
	}
	shadow, shadowed := shadow_of(s, m, id)
	layered := shadowed || opacity < 1
	if layered {
		cairo.push_group(cr)
	}
	defer if layered {
		group := cairo.pop_group(cr)
		if shadowed && !shadow_draw(cr, group, shadow, opacity) {
			s.failed = true
		}
		cairo.set_source(cr, group)
		cairo.paint_with_alpha(cr, opacity)
		cairo.pattern_destroy(group)
	}

	switch el.ident {
	case "svg", "g", "a":
		around := s.viewport
		defer s.viewport = around
		if id == 0 {
			s.viewport = {s.box[2], s.box[3]}
		} else if el.ident == "svg" {
			place, inner, view := viewport_of(s, id) or_break
			s.viewport = view
			clip_to(cr, place)
			if !concat(cr, inner) {
				return
			}
		}
		for value in el.value {
			if child, is_element := value.(xml.Element_ID); is_element {
				draw_element(s, cr, child)
			}
		}
	case "image":
		image, place, inner := image_of(s, id) or_break
		clip_to(cr, place)
		if !concat(cr, inner) {
			return
		}
		image.failed = false
		draw_element(image, cr, 0)
		s.failed |= image.failed
	case "text":
		draw_text(s, cr, id)
	case "path", "ellipse", "circle", "rect", "line", "polyline", "polygon":
		filled, stroked := style.fill.kind != .None, style.stroke.kind != .None && style.stroke_width > 0
		cairo.new_path(cr)
		if !(filled || stroked) || !shape_add(s, cr, id) {
			return
		}
		if filled {
			cairo.set_fill_rule(cr, style.even_odd ? .Even_Odd : .Winding)
			paint(s, cr, id, style.fill, style.fill_opacity, stroked ? .Fill_And_Keep : .Fill)
			cairo.set_fill_rule(cr, .Winding)
		}
		if stroked {
			stroke_setup(cr, style)
			paint(s, cr, id, style.stroke, style.stroke_opacity, .Stroke)
		}
	}
}

FONT_SIZE_MOST :: 2048

font_grows :: proc(style: ^Style) -> f64 {
	return max(style.font_size / FONT_SIZE_MOST, 1)
}

font_of :: proc(style: ^Style) -> base.Font {
	size := f32(style.font_size / font_grows(style))
	families := style.family
	for part in strings.split_iterator(&families, ",") {
		name := strings.trim(strings.trim_space(part), "\"'")
		switch strings.to_lower(name, context.temp_allocator) {
		case "":
			continue
		case "sans-serif", "system-ui", "-apple-system", "blinkmacsystemfont", "ui-sans-serif", "cursive", "fantasy":
			return text.font_styled("sans-serif", size, i32(style.weight), style.italic)
		case "monospace", "ui-monospace":
			return text.font_styled("monospace", size, i32(style.weight), style.italic)
		case "serif", "ui-serif":
			return text.font_styled("serif", size, i32(style.weight), style.italic)
		}
		font := text.font_styled(name, size, i32(style.weight), style.italic)
		if strings.equal_fold(text.font_family(font, context.temp_allocator), name) {
			return font
		}
		text.font_release(font)
	}
	return text.font_styled("sans-serif", size, i32(style.weight), style.italic)
}

draw_text :: proc(s: ^Svg, cr: ^cairo.Context, id: xml.Element_ID) {
	runs: [dynamic]Text_Run
	runs.allocator = context.temp_allocator
	text_runs(s, id, &runs)
	if len(runs) == 0 {
		return
	}
	Shaped :: struct {
		font:    base.Font,
		para:    ^text.Paragraph,
		stretch: f64,
	}
	shaped := make([]Shaped, len(runs), context.temp_allocator)
	defer for one in shaped {
		text.paragraph_destroy(one.para)
		text.font_release(one.font)
	}
	for &run, i in runs {
		one := &shaped[i]
		one.font = font_of(&s.styles[run.element])
		for separator in ([?]string{"\u0085", "\u2028", "\u2029"}) {
			run.text, _ = strings.replace_all(run.text, separator, " ", context.temp_allocator)
		}
		one.para = text.paragraph_create(run.text, {{start = 0, end = len(run.text), font = one.font}})
		run.width = f64(text.paragraph_natural_width(one.para)) * font_grows(&s.styles[run.element])
		one.stretch = 1
		if run.length > 0 && run.width > 0 {
			one.stretch = run.length / run.width
			run.width = run.length
		}
	}
	place_runs(s, runs[:])
	for run, i in runs {
		style := &s.styles[run.element]
		shift := style.shift
		if style.shift_height != 0 {
			ascent, descent, _ := text.font_metrics(shaped[i].font)
			shift += style.shift_height * f64(ascent + descent) * font_grows(style) / max(style.font_size, 1e-6)
		}
		opacity := 1.0
		for e := run.element; e != id && e != 0; e = s.doc.elements[e].parent {
			opacity *= opacity_at(s, e)
		}
		if opacity <= 0 {
			continue
		}
		if opacity < 1 {
			cairo.push_group(cr)
		}
		draw_run(s, cr, style, shaped[i].font, shaped[i].para, run.at.x, run.at.y - shift, run.width, shaped[i].stretch)
		if opacity < 1 {
			cairo.pop_group_to_source(cr)
			cairo.paint_with_alpha(cr, opacity)
		}
	}
}

draw_run :: proc(s: ^Svg, cr: ^cairo.Context, style: ^Style, font: base.Font, para: ^text.Paragraph, x, y, width, stretch: f64) {
	line, ok := text.paragraph_next_line(para, 0, max(f32))
	if !ok {
		return
	}
	defer text.line_destroy(line)
	before: Matrix
	cairo.get_matrix(cr, &before)
	grows := font_grows(style)
	larger := Matrix{grows * stretch, 0, 0, grows, x, y}
	if style.fill.kind == .Color {
		rgba := style.fill.rgba
		cairo.set_source_rgba(cr, rgba.r, rgba.g, rgba.b, rgba.a * style.fill_opacity)
		cairo.transform(cr, &larger)
		text.line_show(line, cr, 0, 0)
		cairo.set_matrix(cr, &before)
	}
	if style.stroke.kind == .Color && style.stroke_width > 0 {
		cairo.new_path(cr)
		cairo.transform(cr, &larger)
		text.line_path(line, cr, 0, 0)
		cairo.set_matrix(cr, &before)
		stroke_setup(cr, style)
		paint(s, cr, 0, style.stroke, style.stroke_opacity, .Stroke)
	}
	if style.underline && style.fill.kind == .Color {
		top, thickness := text.font_underline(font)
		cairo.new_path(cr)
		cairo.rectangle(cr, x, y - f64(top) * grows, width, max(f64(thickness) * grows, 1))
		paint(s, cr, 0, style.fill, style.fill_opacity)
	}
}

draw :: proc(s: ^Svg, time: f64, width, height: int, pixels: [^]u8, row: int, view := [4]f64{0, 0, 1, 1}) -> bool {
	if s == nil || width <= 0 || height <= 0 || pixels == nil || row < width * 4 {
		return false
	}
	context.temp_allocator = virtual.arena_allocator(&s.scratch)
	defer free_all(context.temp_allocator)
	for y in 0 ..< height {
		for &b in pixels[y * row:y * row + width * 4] {
			b = 0
		}
	}
	surface := cairo.image_surface_create_for_data(pixels, .Argb32, i32(width), i32(height), i32(row))
	defer cairo.surface_destroy(surface)
	cr := cairo.create(surface)
	defer cairo.destroy(cr)
	if cairo.status(cr) != 0 {
		return false
	}
	s.width, s.height = width, height
	s.failed = false
	set_time(s, time)
	box := [4]f64{s.box[0] + view[0] * s.box[2], s.box[1] + view[1] * s.box[3], view[2] * s.box[2], view[3] * s.box[3]}
	sx, sy := f64(width) / box[2], f64(height) / box[3]
	if !concat(cr, {sx, 0, 0, sy, -box[0] * sx, -box[1] * sy}) {
		return false
	}
	draw_element(s, cr, 0)
	cairo.surface_flush(surface)
	return cairo.status(cr) == 0 && !s.failed
}

draw_into :: proc(s: ^Svg, ctx: rawptr, x, y, w, h: f64) -> bool {
	if s == nil || w <= 0 || h <= 0 || s.box[2] <= 0 || s.box[3] <= 0 {
		return false
	}
	if needs_pixels(s) {
		return false
	}
	context.temp_allocator = virtual.arena_allocator(&s.scratch)
	defer free_all(context.temp_allocator)
	cr := cast(^cairo.Context)ctx
	cairo.save(cr)
	defer cairo.restore(cr)
	set_time(s, 0)
	s.width, s.height = int(math.ceil(w)), int(math.ceil(h))
	s.failed = false
	sx, sy := w / s.box[2], h / s.box[3]
	if !concat(cr, {sx, 0, 0, sy, x - s.box[0] * sx, y - s.box[1] * sy}) {
		return false
	}
	draw_element(s, cr, 0)
	return cairo.status(cr) == 0 && !s.failed
}

platform_open :: proc(s: ^Svg) {}

platform_close :: proc(s: ^Svg) {}
