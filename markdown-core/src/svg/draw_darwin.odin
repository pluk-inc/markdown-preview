// The part of the SVG package that draws: with CoreGraphics, and text
// with CoreText. The types of the platform are in this file only
// (`svg.odin` and `style.odin` have none).
package svg

import "core:c"
import "core:encoding/xml"
import "core:math"
import "core:mem/virtual"
import "core:strings"
import CF "core:sys/darwin/CoreFoundation"
import CG "core:sys/darwin/CoreGraphics"
import CT "core:sys/darwin/CoreText"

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
	CGColorSpaceCreateDeviceGray :: proc() -> Ref ---
	CGColorSpaceRelease :: proc(space: Ref) ---
	CGBitmapContextCreate :: proc(data: rawptr, w, h, bits, row: c.size_t, space: Ref, info: u32) -> Ref ---
	CGBitmapContextGetData :: proc(ctx: Ref) -> [^]u8 ---
	CGContextSetShouldSmoothFonts :: proc(ctx: Ref, should: bool) ---
	CGContextSetAllowsFontSubpixelPositioning :: proc(ctx: Ref, allows: bool) ---
	CGContextSetShouldSubpixelPositionFonts :: proc(ctx: Ref, should: bool) ---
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
	CGContextSetRGBFillColor :: proc(ctx: Ref, r, g, b, a: CGFloat) ---
	CGContextSetRGBStrokeColor :: proc(ctx: Ref, r, g, b, a: CGFloat) ---
	CGContextSetLineWidth :: proc(ctx: Ref, w: CGFloat) ---
	CGContextSetLineCap :: proc(ctx: Ref, cap: c.int) ---
	CGContextSetLineJoin :: proc(ctx: Ref, join: c.int) ---
	CGContextSetMiterLimit :: proc(ctx: Ref, limit: CGFloat) ---
	CGContextSetLineDash :: proc(ctx: Ref, phase: CGFloat, lengths: [^]CGFloat, count: c.size_t) ---
	CGContextClipToRect :: proc(ctx: Ref, r: Rect) ---
	CGContextFillRect :: proc(ctx: Ref, r: Rect) ---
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
// `opacity` is the one of the fill or of the stroke.
paint :: proc(s: ^Svg, ctx: Ref, value: Paint, opacity: f64) {
	switch value.kind {
	case .None:
		CGContextBeginPath(ctx)
		return
	case .Color:
		CGContextSetRGBFillColor(ctx, value.rgba.r, value.rgba.g, value.rgba.b, value.rgba.a * opacity)
		CGContextFillPath(ctx)
		return
	case .Server:
	}
	id := value.server
	components, locations: [dynamic]CGFloat
	components.allocator, locations.allocator = context.temp_allocator, context.temp_allocator
	for value in s.doc.elements[id].value {
		stop, is_element := value.(xml.Element_ID)
		if !is_element || s.doc.elements[stop].ident != "stop" {
			continue
		}
		offset, _ := attr(s, stop, "offset")
		stop_opacity, has_opacity := attr(s, stop, "stop-opacity")
		rgba := s.styles[stop].stop_color
		append(&components, rgba.r, rgba.g, rgba.b, rgba.a * (has_opacity ? number(stop_opacity, 1) : 1) * opacity)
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

// The width, the ends, the corners, and the dashes of a stroke.
stroke_setup :: proc(ctx: Ref, style: ^Style) {
	CGContextSetLineWidth(ctx, style.stroke_width)
	CGContextSetLineCap(ctx, c.int(style.cap))
	CGContextSetLineJoin(ctx, c.int(style.join))
	CGContextSetMiterLimit(ctx, style.miter)
	if len(style.dashes) > 0 {
		CGContextSetLineDash(ctx, style.dash_offset, raw_data(style.dashes), c.size_t(len(style.dashes)))
	} else {
		CGContextSetLineDash(ctx, 0, nil, 0)
	}
}

// Strokes the path of the context.
stroke :: proc(s: ^Svg, ctx: Ref, style: ^Style) {
	stroke_setup(ctx, style)
	if style.stroke.kind == .Color {
		rgba := style.stroke.rgba
		CGContextSetRGBStrokeColor(ctx, rgba.r, rgba.g, rgba.b, rgba.a * style.stroke_opacity)
		CGContextStrokePath(ctx)
	} else {
		CGContextReplacePathWithStrokedPath(ctx)
		paint(s, ctx, style.stroke, style.stroke_opacity)
	}
}

// Adds the parts of an outline to the path of the context.
segments_add :: proc(ctx: Ref, segments: []Segment) {
	for segment in segments {
		p := segment.p
		switch segment.kind {
		case .Move:
			CGContextMoveToPoint(ctx, p[0], p[1])
		case .Line:
			CGContextAddLineToPoint(ctx, p[0], p[1])
		case .Cubic:
			CGContextAddCurveToPoint(ctx, p[0], p[1], p[2], p[3], p[4], p[5])
		case .Close:
			CGContextClosePath(ctx)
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
	segments: [dynamic]Segment
	segments.allocator = context.temp_allocator
	if shape_segments(s, id, &segments) {
		segments_add(ctx, segments[:])
		return true
	}
	switch s.doc.elements[id].ident {
	case "ellipse":
		cx, cy, rx, ry := get(s, id, "cx"), get(s, id, "cy"), get(s, id, "rx"), get(s, id, "ry")
		CGContextAddEllipseInRect(ctx, {{cx - rx, cy - ry}, {2 * rx, 2 * ry}})
	case "circle":
		cx, cy, r := get(s, id, "cx"), get(s, id, "cy"), get(s, id, "r")
		CGContextAddEllipseInRect(ctx, {{cx - r, cy - r}, {2 * r, 2 * r}})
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

draw_element :: proc(s: ^Svg, ctx: Ref, id: xml.Element_ID) {
	el := &s.doc.elements[id]
	style := &s.styles[id]
	// `open` takes no mask in a mask; this is the limit for a file that
	// gets past it.
	MASKS_MOST :: 4
	switch el.ident {
	case "defs", "linearGradient", "radialGradient", "mask", "clipPath", "filter", "animate", "animateTransform", "title", "desc", "metadata", "image":
		return
	}
	if hidden_now(s, id) {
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
						draw_element(s, cover, child)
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
	opacity := opacity_at(s, id)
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
						rgba, _ := color_of(flood)
						components := [4]CGFloat{rgba.r, rgba.g, rgba.b, rgba.a * get(s, part, "flood-opacity", 1)}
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

	switch el.ident {
	case "svg", "g", "a":
		if el.ident == "svg" && id != 0 {
			// An SVG in the drawing: its view box in its place, which
			// clips it.
			get :: proc(s: ^Svg, id: xml.Element_ID, key: string) -> (f64, bool) {
				text, has := live(s, id, key)
				return number(text), has
			}
			x, _ := get(s, id, "x")
			y, _ := get(s, id, "y")
			width, has_width := get(s, id, "width")
			height, has_height := get(s, id, "height")
			box: [dynamic]f64
			box.allocator = context.temp_allocator
			if text, has := attr(s, id, "viewBox"); has {
				numbers(text, &box)
			}
			if !has_width {
				width = len(box) == 4 ? box[2] : 0
			}
			if !has_height {
				height = len(box) == 4 ? box[3] : 0
			}
			if width <= 0 || height <= 0 {
				return
			}
			CGContextClipToRect(ctx, {{x, y}, {width, height}})
			if len(box) == 4 {
				align, slice := [2]f64{0.5, 0.5}, false
				if text, has := attr(s, id, "preserveAspectRatio"); has {
					align, slice, _ = aspect_of(text)
				}
				CGContextConcatCTM(ctx, viewport_matrix({box[0], box[1], box[2], box[3]}, {x, y, width, height}, align, slice))
			} else {
				CGContextConcatCTM(ctx, {1, 0, 0, 1, x, y})
			}
		}
		for value in el.value {
			if child, is_element := value.(xml.Element_ID); is_element {
				draw_element(s, ctx, child)
			}
		}
	case "text":
		draw_text(s, ctx, id)
	case "path", "ellipse", "circle", "rect", "line", "polyline", "polygon":
		if shape(s, ctx, id) {
			paint(s, ctx, style.fill, style.fill_opacity)
		}
		if style.stroke.kind != .None && style.stroke_width > 0 && shape(s, ctx, id) {
			stroke(s, ctx, style)
		}
	case:
	}
}

// The opacity of an element: of its style, or of its attribute at the
// time of the draw.
opacity_at :: proc(s: ^Svg, id: xml.Element_ID) -> f64 {
	if s.styles[id].has_opacity {
		return s.styles[id].opacity
	}
	if text, has := live(s, id, "opacity"); has {
		return clamp(number(text, 1), 0, 1)
	}
	return 1
}

// A font for the look of a text: the first of its families that the
// system has, with its weight and slant. The caller owns the result.
font_of :: proc(style: ^Style) -> CT.FontRef {
	size := CG.Float(style.font_size)
	UTF8 :: CF.StringEncoding(CF.StringBuiltInEncodings.UTF8)
	named :: proc(name: string, size: CG.Float) -> CT.FontRef {
		cf_name := CF.StringCreateWithBytes(nil, raw_data(name), CF.Index(len(name)), UTF8, false)
		if cf_name == nil {
			return nil
		}
		defer CF.Release(CF.TypeRef(cf_name))
		return CT.FontCreateWithName(cf_name, size, nil)
	}
	font: CT.FontRef
	families := style.family
	for part in strings.split_iterator(&families, ",") {
		name := strings.trim(strings.trim_space(part), "\"'")
		switch strings.to_lower(name, context.temp_allocator) {
		case "sans-serif", "system-ui", "-apple-system", "blinkmacsystemfont", "ui-sans-serif":
			font = CT.FontCreateUIFontForLanguage(.System, size, nil)
		case "monospace", "ui-monospace":
			font = named(".AppleSystemUIFontMonospaced-Regular", size)
		case "serif", "ui-serif":
			font = named("Times", size)
		case "cursive", "fantasy":
			font = CT.FontCreateUIFontForLanguage(.System, size, nil)
		case "":
			continue
		case:
			// The system gives a font for each name: one of another family
			// when it has none of that name.
			font = named(name, size)
			if font != nil {
				family := CT.FontCopyFamilyName(font)
				wanted := CF.StringCreateWithBytes(nil, raw_data(name), CF.Index(len(name)), UTF8, false)
				same := family != nil && wanted != nil && CF.StringCompare(family, wanted, {.CaseInsensitive}) == .EqualTo
				if family != nil {
					CF.Release(CF.TypeRef(family))
				}
				if wanted != nil {
					CF.Release(CF.TypeRef(wanted))
				}
				if !same {
					CF.Release(CF.TypeRef(font))
					font = nil
				}
			}
		}
		if font != nil {
			break
		}
	}
	if font == nil {
		font = CT.FontCreateUIFontForLanguage(.System, size, nil)
	}
	traits: CT.FontSymbolicTraits
	if style.weight >= 600 {
		traits += {.Bold}
	}
	if style.italic {
		traits += {.Italic}
	}
	if traits != {} {
		if changed := CT.FontCreateCopyWithSymbolicTraits(font, size, nil, traits, traits); changed != nil {
			CF.Release(CF.TypeRef(font))
			font = changed
		}
	}
	return font
}

// Draws a `<text>`: its runs, each in its font, placed by `place_runs`.
draw_text :: proc(s: ^Svg, ctx: Ref, id: xml.Element_ID) {
	runs: [dynamic]Text_Run
	runs.allocator = context.temp_allocator
	text_runs(s, id, &runs)
	if len(runs) == 0 {
		return
	}
	UTF8 :: CF.StringEncoding(CF.StringBuiltInEncodings.UTF8)
	lines := make([]CT.LineRef, len(runs), context.temp_allocator)
	fonts := make([]CT.FontRef, len(runs), context.temp_allocator)
	defer for i in 0 ..< len(runs) {
		if lines[i] != nil {
			CF.Release(CF.TypeRef(lines[i]))
		}
		if fonts[i] != nil {
			CF.Release(CF.TypeRef(fonts[i]))
		}
	}
	for &run, i in runs {
		fonts[i] = font_of(&s.styles[run.element])
		str := CF.StringCreateWithBytes(nil, raw_data(run.text), CF.Index(len(run.text)), UTF8, false)
		if str == nil {
			continue
		}
		keys := [2]rawptr{rawptr(CT.kFontAttributeName), rawptr(CT.kForegroundColorFromContextAttributeName)}
		values := [2]rawptr{rawptr(fonts[i]), rawptr(CF.kBooleanTrue)}
		attributes := CF.DictionaryCreate(nil, raw_data(keys[:]), raw_data(values[:]), 2, &CF.kTypeDictionaryKeyCallBacks, &CF.kTypeDictionaryValueCallBacks)
		text := CF.AttributedStringCreate(nil, str, attributes)
		lines[i] = CT.LineCreateWithAttributedString(text)
		CF.Release(CF.TypeRef(text))
		CF.Release(CF.TypeRef(attributes))
		CF.Release(CF.TypeRef(str))
		run.width = f64(CT.LineGetTypographicBounds(lines[i], nil, nil, nil))
	}
	place_runs(s, runs[:])
	cg_ctx := CG.ContextRef(rawptr(ctx))
	// The y of the drawing goes down, and glyphs stand up in it.
	CG.ContextSetTextMatrix(cg_ctx, {1, 0, 0, -1, 0, 0})
	for &run, i in runs {
		if lines[i] == nil {
			continue
		}
		style := &s.styles[run.element]
		shift := style.shift
		if style.shift_height != 0 {
			height := f64(CT.FontGetAscent(fonts[i]) + CT.FontGetDescent(fonts[i]))
			shift += style.shift_height * height / max(style.font_size, 1e-6)
		}
		x, y := run.at.x, run.at.y - shift
		// The opacity of the tspans that the run is in, as a shape gets
		// its own: the run as one thing, with that cover. The one of the
		// text and of the groups around it is on all of the text
		// (`draw_element`).
		opacity := 1.0
		for e := run.element; e != id && e != 0; e = s.doc.elements[e].parent {
			opacity *= opacity_at(s, e)
		}
		if opacity <= 0 {
			continue
		}
		if opacity < 1 {
			CGContextSaveGState(ctx)
			CGContextSetAlpha(ctx, opacity)
			CGContextBeginTransparencyLayer(ctx, nil)
		}
		defer if opacity < 1 {
			CGContextEndTransparencyLayer(ctx)
			CGContextRestoreGState(ctx)
		}
		if style.fill.kind == .Color {
			rgba := style.fill.rgba
			CGContextSetRGBFillColor(ctx, rgba.r, rgba.g, rgba.b, rgba.a * style.fill_opacity)
			CG.ContextSetTextDrawingMode(cg_ctx, .Fill)
			CG.ContextSetTextPosition(cg_ctx, x, y)
			CT.LineDraw(lines[i], cg_ctx)
		}
		if style.stroke.kind == .Color && style.stroke_width > 0 {
			rgba := style.stroke.rgba
			CGContextSetRGBStrokeColor(ctx, rgba.r, rgba.g, rgba.b, rgba.a * style.stroke_opacity)
			stroke_setup(ctx, style)
			CG.ContextSetTextDrawingMode(cg_ctx, .Stroke)
			CG.ContextSetTextPosition(cg_ctx, x, y)
			CT.LineDraw(lines[i], cg_ctx)
			CG.ContextSetTextDrawingMode(cg_ctx, .Fill)
		}
		if style.underline && style.fill.kind == .Color {
			// The line under the text: where the font says, below the
			// line of the text (the y of the font goes up).
			position := f64(CT.FontGetUnderlinePosition(fonts[i]))
			thickness := max(f64(CT.FontGetUnderlineThickness(fonts[i])), 1)
			CGContextFillRect(ctx, {{x, y - position - thickness / 2}, {run.width, thickness}})
		}
	}
}

// Draws the drawing at a time of its animation into pixels: `width` by
// `height` of them, rows from the top down, 4 bytes for each (blue,
// green, red, alpha, the colors multiplied by the alpha), `row` bytes
// from one row to the next. The pixels are clear where the drawing has
// nothing. `view`: the part of the view box that the pixels show (x, y,
// width, height, in parts of the view box; all of it by default), for a
// drawing that is zoomed and moved in a frame: what is out of the view
// box shows too, as it does in an SVG that is larger than its view box.
draw :: proc(s: ^Svg, time: f64, width, height: int, pixels: [^]u8, row: int, view := [4]f64{0, 0, 1, 1}) -> bool {
	if s == nil || width <= 0 || height <= 0 || pixels == nil || row < width * 4 {
		return false
	}
	context.temp_allocator = virtual.arena_allocator(&s.scratch)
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
	// Text as the page and the web page draw it: no smoothing of the
	// font, which makes each glyph darker and thicker, and glyphs at
	// their exact place. For each drawing: a figure, and an SVG image of
	// the host (`mdcore_svg_draw`) too.
	CGContextSetShouldSmoothFonts(ctx, false)
	CGContextSetAllowsFontSubpixelPositioning(ctx, true)
	CGContextSetShouldSubpixelPositionFonts(ctx, true)
	s.width, s.height = width, height
	set_time(s, time)
	// The view box in all of the pixels; the y of an SVG goes down.
	box := [4]f64{s.box[0] + view[0] * s.box[2], s.box[1] + view[1] * s.box[3], view[2] * s.box[2], view[3] * s.box[3]}
	sx, sy := f64(width) / box[2], f64(height) / box[3]
	CGContextConcatCTM(ctx, {sx, 0, 0, -sy, -box[0] * sx, f64(height) + box[1] * sy})
	draw_element(s, ctx, 0)
	free_all(context.temp_allocator)
	return true
}

// Draws the view box into the rectangle (x, y, w, h) of a context of
// the caller whose y goes down (a page of paper), as lines, shapes, and
// text, not pixels. False, with nothing drawn, for a drawing with a mask:
// a mask is a picture of pixels of the size of the drawing
// (`alpha_context`), so the caller draws that one as pixels (`draw`).
draw_into :: proc(s: ^Svg, ctx: rawptr, x, y, w, h: f64) -> bool {
	if s == nil || w <= 0 || h <= 0 || s.box[2] <= 0 || s.box[3] <= 0 {
		return false
	}
	for _, id in s.doc.elements[:s.doc.element_count] {
		if _, has := attr(s, xml.Element_ID(id), "mask"); has {
			return false
		}
	}
	context.temp_allocator = virtual.arena_allocator(&s.scratch)
	cg := Ref(ctx)
	CGContextSaveGState(cg)
	defer CGContextRestoreGState(cg)
	set_time(s, 0)
	// The size of the drawing for what is made of pixels in it (a
	// filter): its points.
	s.width, s.height = int(math.ceil(w)), int(math.ceil(h))
	sx, sy := w / s.box[2], h / s.box[3]
	CGContextConcatCTM(cg, {sx, 0, 0, sy, x - s.box[0] * sx, y - s.box[1] * sy})
	draw_element(s, cg, 0)
	free_all(context.temp_allocator)
	return true
}

// The colors of a drawing are of one color space, made one time: sRGB,
// the space of the colors of SVG and of the layer of the renderer that
// shows the pixels. (Measured on macOS 27: the pixels of fills, of a fill
// with an alpha, and of text are the same bytes as with the device's RGB
// space before.)
platform_open :: proc(s: ^Svg) {
	s.platform = rawptr(CG.ColorSpaceCreateWithName(CG.ColorSpaceSRGB))
}

platform_close :: proc(s: ^Svg) {
	if s.platform != nil {
		CGColorSpaceRelease(Ref(s.platform))
		s.platform = nil
	}
}
