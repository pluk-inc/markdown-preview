// The part of the SVG package that draws: with CoreGraphics. The types
// of the platform are in this file only (`svg.odin` has none).
package svg

import "core:c"
import "core:encoding/xml"
import "core:math"

foreign import cg "system:CoreGraphics.framework"

CGFloat :: f64
Point :: struct {x, y: CGFloat}
Size :: struct {w, h: CGFloat}
Rect :: struct {origin: Point, size: Size}
// A transform of CoreGraphics has the six numbers of `Matrix`.
Affine :: Matrix
Ref :: distinct rawptr

@(default_calling_convention = "c")
foreign cg {
	CGColorSpaceCreateDeviceRGB :: proc() -> Ref ---
	CGColorSpaceCreateDeviceGray :: proc() -> Ref ---
	CGColorSpaceRelease :: proc(space: Ref) ---
	CGBitmapContextCreate :: proc(data: rawptr, w, h, bits, row: c.size_t, space: Ref, info: u32) -> Ref ---
	CGBitmapContextGetData :: proc(ctx: Ref) -> [^]u8 ---
	CGContextRelease :: proc(ctx: Ref) ---
	CGContextSaveGState :: proc(ctx: Ref) ---
	CGContextRestoreGState :: proc(ctx: Ref) ---
	CGContextConcatCTM :: proc(ctx: Ref, t: Affine) ---
	CGContextGetCTM :: proc(ctx: Ref) -> Affine ---
	CGAffineTransformInvert :: proc(t: Affine) -> Affine ---
	CGContextBeginPath :: proc(ctx: Ref) ---
	CGContextMoveToPoint :: proc(ctx: Ref, x, y: CGFloat) ---
	CGContextAddLineToPoint :: proc(ctx: Ref, x, y: CGFloat) ---
	CGContextAddCurveToPoint :: proc(ctx: Ref, x1, y1, x2, y2, x, y: CGFloat) ---
	CGContextClosePath :: proc(ctx: Ref) ---
	CGContextAddEllipseInRect :: proc(ctx: Ref, r: Rect) ---
	CGContextAddRect :: proc(ctx: Ref, r: Rect) ---
	CGContextAddPath :: proc(ctx: Ref, path: Ref) ---
	CGPathCreateWithRoundedRect :: proc(r: Rect, cw, ch: CGFloat, t: rawptr) -> Ref ---
	CGPathRelease :: proc(path: Ref) ---
	CGContextSetRGBFillColor :: proc(ctx: Ref, r, g, b, a: CGFloat) ---
	CGContextSetRGBStrokeColor :: proc(ctx: Ref, r, g, b, a: CGFloat) ---
	CGContextSetLineWidth :: proc(ctx: Ref, w: CGFloat) ---
	CGContextFillPath :: proc(ctx: Ref) ---
	CGContextStrokePath :: proc(ctx: Ref) ---
	CGContextClip :: proc(ctx: Ref) ---
	CGContextReplacePathWithStrokedPath :: proc(ctx: Ref) ---
	CGGradientCreateWithColorComponents :: proc(space: Ref, components: [^]CGFloat, locations: [^]CGFloat, count: c.size_t) -> Ref ---
	CGGradientRelease :: proc(g: Ref) ---
	CGContextDrawLinearGradient :: proc(ctx: Ref, g: Ref, a, b: Point, options: u32) ---
	CGContextDrawRadialGradient :: proc(ctx: Ref, g: Ref, a: Point, ar: CGFloat, b: Point, br: CGFloat, options: u32) ---
	CGContextSetAlpha :: proc(ctx: Ref, a: CGFloat) ---
	CGContextBeginTransparencyLayer :: proc(ctx: Ref, info: rawptr) ---
	CGContextEndTransparencyLayer :: proc(ctx: Ref) ---
	CGColorCreate :: proc(space: Ref, components: [^]CGFloat) -> Ref ---
	CGColorRelease :: proc(color: Ref) ---
	CGContextSetShadowWithColor :: proc(ctx: Ref, offset: Size, blur: CGFloat, color: Ref) ---
	CGContextClipToMask :: proc(ctx: Ref, r: Rect, image: Ref) ---
	CGDataProviderCreateWithData :: proc(info: rawptr, data: rawptr, size: c.size_t, release: rawptr) -> Ref ---
	CGDataProviderRelease :: proc(p: Ref) ---
	CGImageCreate :: proc(w, h, bits, pixel_bits, row: c.size_t, space: Ref, info: u32, provider: Ref, decode: rawptr, interpolate: bool, intent: i32) -> Ref ---
	CGImageRelease :: proc(image: Ref) ---
}

ALPHA_PREMULTIPLIED_FIRST :: 2
ALPHA_ONLY :: 7
ALPHA_NONE :: 0
BYTE_ORDER_32_LITTLE :: 2 << 12
GRADIENT_PAD :: 1 | 2 // draws before the start and after the end

// Fills the path of the context with a paint: a color, or a gradient.
paint :: proc(s: ^Svg, ctx: Ref, value: string) {
	if value == "" || value == "none" {
		CGContextBeginPath(ctx)
		return
	}
	if rgb, ok := color_of(value); ok {
		CGContextSetRGBFillColor(ctx, rgb.r, rgb.g, rgb.b, 1)
		CGContextFillPath(ctx)
		return
	}
	name, is_url := url_of(value)
	id, known := s.ids[name]
	if !is_url || !known {
		CGContextBeginPath(ctx)
		return
	}
	components, locations: [dynamic]CGFloat
	components.allocator, locations.allocator = context.temp_allocator, context.temp_allocator
	for value in s.doc.elements[id].value {
		stop, is_element := value.(xml.Element_ID)
		if !is_element || s.doc.elements[stop].ident != "stop" {
			continue
		}
		offset, _ := attr(s, stop, "offset")
		color, _ := attr(s, stop, "stop-color")
		opacity, has_opacity := attr(s, stop, "stop-opacity")
		rgb, _ := color_of(color)
		append(&components, rgb.r, rgb.g, rgb.b, has_opacity ? number(opacity, 1) : 1)
		append(&locations, number(offset))
	}
	if len(locations) == 0 {
		CGContextBeginPath(ctx)
		return
	}
	gradient := CGGradientCreateWithColorComponents(Ref(s.platform), raw_data(components), raw_data(locations), c.size_t(len(locations)))
	defer CGGradientRelease(gradient)
	get :: proc(s: ^Svg, id: xml.Element_ID, key: string, fallback: f64) -> f64 {
		text, has := attr(s, id, key)
		return has ? number(text, fallback) : fallback
	}
	CGContextSaveGState(ctx)
	CGContextClip(ctx)
	switch s.doc.elements[id].ident {
	case "linearGradient":
		CGContextDrawLinearGradient(ctx, gradient, {get(s, id, "x1", 0), get(s, id, "y1", 0)}, {get(s, id, "x2", 1), get(s, id, "y2", 0)}, GRADIENT_PAD)
	case "radialGradient":
		cx, cy, r := get(s, id, "cx", 0), get(s, id, "cy", 0), get(s, id, "r", 1)
		CGContextDrawRadialGradient(ctx, gradient, {get(s, id, "fx", cx), get(s, id, "fy", cy)}, 0, {cx, cy}, r, GRADIENT_PAD)
	}
	CGContextRestoreGState(ctx)
}

// Adds the path of a text of a path to the path of the context.
path_add :: proc(ctx: Ref, d: string) {
	n: [dynamic]f64
	n.allocator = context.temp_allocator
	at := 0
	// The point that the path is at, where its part started, and the
	// control point before, for the short forms of a curve.
	x, y, start_x, start_y: f64
	control_x, control_y: f64
	before: u8
	for {
		command := path_next(d, &at, &n) or_break
		count := path_count(command.letter)
		if count < 0 {
			return
		}
		relative := command.letter >= 'a'
		upper := relative ? command.letter - ('a' - 'A') : command.letter
		if count == 0 {
			CGContextClosePath(ctx)
			x, y = start_x, start_y
			before = upper
			continue
		}
		for k := 0; k + count <= len(command.numbers); k += count {
			v := command.numbers[k:k + count]
			ox, oy := relative ? x : 0, relative ? y : 0
			switch upper {
			case 'M':
				x, y = ox + v[0], oy + v[1]
				if k == 0 {
					CGContextMoveToPoint(ctx, x, y)
					start_x, start_y = x, y
				} else {
					CGContextAddLineToPoint(ctx, x, y)
				}
			case 'L':
				x, y = ox + v[0], oy + v[1]
				CGContextAddLineToPoint(ctx, x, y)
			case 'H':
				x = ox + v[0]
				CGContextAddLineToPoint(ctx, x, y)
			case 'V':
				y = oy + v[0]
				CGContextAddLineToPoint(ctx, x, y)
			case 'C':
				control_x, control_y = ox + v[2], oy + v[3]
				CGContextAddCurveToPoint(ctx, ox + v[0], oy + v[1], control_x, control_y, ox + v[4], oy + v[5])
				x, y = ox + v[4], oy + v[5]
			case 'S':
				// The first control point is the one before, on the
				// other side of the point.
				first_x, first_y := x, y
				if before == 'C' || before == 'S' {
					first_x, first_y = 2 * x - control_x, 2 * y - control_y
				}
				control_x, control_y = ox + v[0], oy + v[1]
				CGContextAddCurveToPoint(ctx, first_x, first_y, control_x, control_y, ox + v[2], oy + v[3])
				x, y = ox + v[2], oy + v[3]
			case 'Q', 'T':
				end_x, end_y: f64
				if upper == 'Q' {
					control_x, control_y = ox + v[0], oy + v[1]
					end_x, end_y = ox + v[2], oy + v[3]
				} else {
					if before == 'Q' || before == 'T' {
						control_x, control_y = 2 * x - control_x, 2 * y - control_y
					} else {
						control_x, control_y = x, y
					}
					end_x, end_y = ox + v[0], oy + v[1]
				}
				// A curve with one control point as one with two.
				CGContextAddCurveToPoint(ctx, x + 2.0 / 3 * (control_x - x), y + 2.0 / 3 * (control_y - y), end_x + 2.0 / 3 * (control_x - end_x), end_y + 2.0 / 3 * (control_y - end_y), end_x, end_y)
				x, y = end_x, end_y
			}
			before = upper
		}
	}
}

// Adds the path of a shape to the path of the context. False for what
// is no shape.
shape_add :: proc(s: ^Svg, ctx: Ref, id: xml.Element_ID) -> bool {
	get :: proc(s: ^Svg, id: xml.Element_ID, key: string) -> f64 {
		text, _ := live(s, id, key)
		return number(text)
	}
	switch s.doc.elements[id].ident {
	case "path":
		d, _ := live(s, id, "d")
		path_add(ctx, d)
	case "ellipse":
		cx, cy, rx, ry := get(s, id, "cx"), get(s, id, "cy"), get(s, id, "rx"), get(s, id, "ry")
		CGContextAddEllipseInRect(ctx, {{cx - rx, cy - ry}, {2 * rx, 2 * ry}})
	case "circle":
		cx, cy, r := get(s, id, "cx"), get(s, id, "cy"), get(s, id, "r")
		CGContextAddEllipseInRect(ctx, {{cx - r, cy - r}, {2 * r, 2 * r}})
	case "rect":
		x, y, w, h := get(s, id, "x"), get(s, id, "y"), get(s, id, "width"), get(s, id, "height")
		rx, ry := get(s, id, "rx"), get(s, id, "ry")
		if rx <= 0 && ry <= 0 {
			CGContextAddRect(ctx, {{x, y}, {w, h}})
		} else {
			rx = rx > 0 ? rx : ry
			ry = ry > 0 ? ry : rx
			path := CGPathCreateWithRoundedRect({{x, y}, {w, h}}, min(rx, w / 2), min(ry, h / 2), nil)
			CGContextAddPath(ctx, path)
			CGPathRelease(path)
		}
	case:
		return false
	}
	return true
}

// The path of a shape, as the path of the context.
shape :: proc(s: ^Svg, ctx: Ref, id: xml.Element_ID) -> bool {
	CGContextBeginPath(ctx)
	return shape_add(s, ctx, id)
}

// A context of the size of the picture with only how much each pixel is
// covered: for a mask.
alpha_context :: proc(s: ^Svg) -> Ref {
	return CGBitmapContextCreate(nil, c.size_t(s.width), c.size_t(s.height), 8, c.size_t(s.width), nil, ALPHA_ONLY)
}

draw_element :: proc(s: ^Svg, ctx: Ref, id: xml.Element_ID, inherited_fill: string) {
	el := &s.doc.elements[id]
	// `open` takes no mask in a mask; this is the limit for a file that
	// gets past it.
	MASKS_MOST :: 4
	switch el.ident {
	case "defs", "linearGradient", "radialGradient", "mask", "clipPath", "filter", "animate", "animateTransform", "title", "desc", "metadata":
		return
	}
	if display, has := live(s, id, "display"); has && display == "none" {
		return
	}
	CGContextSaveGState(ctx)
	defer CGContextRestoreGState(ctx)
	if text, has := live(s, id, "transform"); has {
		CGContextConcatCTM(ctx, transform_of(text))
	}
	// A clip path and a mask of the element, in its own space.
	if text, has := attr(s, id, "clip-path"); has {
		if name, is_url := url_of(text); is_url {
			if clip, known := s.ids[name]; known {
				CGContextBeginPath(ctx)
				any := false
				for value in s.doc.elements[clip].value {
					if child, is_element := value.(xml.Element_ID); is_element {
						// The path of each shape of the clip path, one
						// after the other in the same path.
						if shape_add(s, ctx, child) {
							any = true
						}
					}
				}
				if any {
					CGContextClip(ctx)
				}
			}
		}
	}
	mask_data: Ref
	if text, has := attr(s, id, "mask"); has {
		if name, is_url := url_of(text); is_url {
			if mask, known := s.ids[name]; known && s.masks < MASKS_MOST {
				s.masks += 1
				defer s.masks -= 1
				// What the mask has, drawn with the transform of this
				// element into a picture of how much each pixel is
				// covered; this element then shows only there.
				cover := alpha_context(s)
				CGContextConcatCTM(cover, CGContextGetCTM(ctx))
				for value in s.doc.elements[mask].value {
					if child, is_element := value.(xml.Element_ID); is_element {
						draw_element(s, cover, child, "#000000")
					}
				}
				provider := CGDataProviderCreateWithData(nil, CGBitmapContextGetData(cover), c.size_t(s.width * s.height), nil)
				gray := CGColorSpaceCreateDeviceGray()
				image := CGImageCreate(c.size_t(s.width), c.size_t(s.height), 8, 8, c.size_t(s.width), gray, ALPHA_NONE, provider, nil, false, 0)
				now := CGContextGetCTM(ctx)
				CGContextConcatCTM(ctx, CGAffineTransformInvert(now))
				CGContextClipToMask(ctx, {{0, 0}, {f64(s.width), f64(s.height)}}, image)
				CGContextConcatCTM(ctx, now)
				CGImageRelease(image)
				CGDataProviderRelease(provider)
				CGColorSpaceRelease(gray)
				mask_data = cover
			}
		}
	}
	defer if mask_data != nil {
		CGContextRelease(mask_data)
	}
	// The element as one thing: for its opacity and its shadow.
	layered := false
	opacity := 1.0
	if text, has := live(s, id, "opacity"); has {
		opacity = clamp(number(text, 1), 0, 1)
	}
	if text, has := attr(s, id, "filter"); has {
		if name, is_url := url_of(text); is_url {
			if filter, known := s.ids[name]; known {
				for value in s.doc.elements[filter].value {
					part, is_element := value.(xml.Element_ID)
					if !is_element {
						continue
					}
					switch s.doc.elements[part].ident {
					case "feDropShadow":
						get :: proc(s: ^Svg, id: xml.Element_ID, key: string, fallback: f64) -> f64 {
							text, has := attr(s, id, key)
							return has ? number(text, fallback) : fallback
						}
						flood, _ := attr(s, part, "flood-color")
						rgb, _ := color_of(flood)
						components := [4]CGFloat{rgb.r, rgb.g, rgb.b, get(s, part, "flood-opacity", 1)}
						color := CGColorCreate(Ref(s.platform), raw_data(components[:]))
						// The offset and the blur of a shadow are in the
						// pixels of the picture, not in the units of
						// the drawing.
						m := CGContextGetCTM(ctx)
						scale := math.sqrt(abs(m.a * m.d - m.b * m.c))
						dx, dy := get(s, part, "dx", 0), get(s, part, "dy", 0)
						CGContextSetShadowWithColor(ctx, {dx * m.a + dy * m.c, dx * m.b + dy * m.d}, 2 * get(s, part, "stdDeviation", 0) * scale, color)
						CGColorRelease(color)
						layered = true
					case "feColorMatrix":
						// In this kind of file: all colors white with the
						// same cover, for a mask of cover. Nothing to do
						// where only the cover is drawn.
					case:
					}
				}
			}
		}
	}
	if opacity < 1 {
		CGContextSetAlpha(ctx, opacity)
		layered = true
	}
	if layered {
		CGContextBeginTransparencyLayer(ctx, nil)
	}
	defer if layered {
		CGContextEndTransparencyLayer(ctx)
	}

	fill := inherited_fill
	if text, has := attr(s, id, "fill"); has {
		fill = text
	}
	switch el.ident {
	case "svg", "g":
		for value in el.value {
			if child, is_element := value.(xml.Element_ID); is_element {
				draw_element(s, ctx, child, fill)
			}
		}
	case "path", "ellipse", "circle", "rect":
		if shape(s, ctx, id) {
			paint(s, ctx, fill)
					}
		if stroke, has := attr(s, id, "stroke"); has && stroke != "none" {
			width := 1.0
			if text, has_width := attr(s, id, "stroke-width"); has_width {
				width = number(text, 1)
			}
			if shape(s, ctx, id) {
				if rgb, ok := color_of(stroke); ok {
					CGContextSetRGBStrokeColor(ctx, rgb.r, rgb.g, rgb.b, 1)
					CGContextSetLineWidth(ctx, width)
					CGContextStrokePath(ctx)
				} else {
					CGContextSetLineWidth(ctx, width)
					CGContextReplacePathWithStrokedPath(ctx)
					paint(s, ctx, stroke)
				}
			}
		}
	case:
	}
}

// Draws the drawing at a time of its animation into pixels: `width` by
// `height` of them, rows from the top down, 4 bytes for each (blue,
// green, red, alpha, the colors multiplied by the alpha), `row` bytes
// from one row to the next. The pixels are clear where the drawing has
// nothing.
draw :: proc(s: ^Svg, time: f64, width, height: int, pixels: [^]u8, row: int) -> bool {
	if s == nil || width <= 0 || height <= 0 || pixels == nil || row < width * 4 {
		return false
	}
	for y in 0 ..< height {
		for &b in pixels[y * row:y * row + width * 4] {
			b = 0
		}
	}
	ctx := CGBitmapContextCreate(pixels, c.size_t(width), c.size_t(height), 8, c.size_t(row), Ref(s.platform), ALPHA_PREMULTIPLIED_FIRST | BYTE_ORDER_32_LITTLE)
	if ctx == nil {
		return false
	}
	defer CGContextRelease(ctx)
	s.width, s.height = width, height
	set_time(s, time)
	// The view box in all of the pixels; the y of an SVG goes down.
	sx, sy := f64(width) / s.box[2], f64(height) / s.box[3]
	CGContextConcatCTM(ctx, {sx, 0, 0, -sy, -s.box[0] * sx, f64(height) + s.box[1] * sy})
	root_fill, has_fill := attr(s, 0, "fill")
	draw_element(s, ctx, 0, has_fill ? root_fill : "#000000")
	free_all(context.temp_allocator)
	return true
}

// The colors of a drawing are of one color space, made one time.
platform_open :: proc(s: ^Svg) {
	s.platform = rawptr(CGColorSpaceCreateDeviceRGB())
}

platform_close :: proc(s: ^Svg) {
	if s.platform != nil {
		CGColorSpaceRelease(Ref(s.platform))
		s.platform = nil
	}
}
