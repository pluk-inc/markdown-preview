// SVG drawings with an animation in them, of the kind that an export
// tool writes: groups, paths, ellipses, circles, rectangles, transforms,
// gradients, masks of cover, a clip path, a drop shadow, and values that
// change with time (`animate`, `animateTransform`). The system draws no
// animation of an SVG, and draws the masks of such a file wrong, so the
// core reads the file itself (the XML reader of Odin), finds each value
// at a time, and draws with CoreGraphics. No library draws these, and no
// view of a browser is used.
//
// This is a part of SVG, not all of it. `open` looks at each element and
// each attribute of a file and refuses a file with something that the
// code does not draw (text, styles, `use`, an arc in a path, a mask of
// light): the host draws that file with the system, as before.
package svg

import "core:c"
import "core:encoding/xml"
import "core:fmt"
import "core:math"
import "core:strconv"
import "core:strings"

foreign import cg "system:CoreGraphics.framework"

CGFloat :: f64
Point :: struct {x, y: CGFloat}
Size :: struct {w, h: CGFloat}
Rect :: struct {origin: Point, size: Size}
Affine :: struct {a, b, c, d, tx, ty: CGFloat}
Ref :: distinct rawptr

@(default_calling_convention = "c")
foreign cg {
	CGColorSpaceCreateDeviceRGB :: proc() -> Ref ---
	CGColorSpaceCreateDeviceGray :: proc() -> Ref ---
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

// A drawing that is open, and what a draw of it needs.
Svg :: struct {
	doc:      ^xml.Document,
	ids:      map[string]xml.Element_ID,
	// The view box: what of the drawing shows, in its own units.
	box:      [4]f64,
	// How long its animation is in seconds, 0 for a drawing that does
	// not move, and if the animation starts again at its end.
	duration: f64,
	repeats:  bool,
	rgb:      Ref,
	// Of the draw that goes on: its time, and the pixels of the picture.
	time:     f64,
	width:    int,
	height:   int,
	// What `open` did not understand, by its name: none for a drawing
	// that the code draws.
	unknown:  map[string]int,
}

attr :: proc(s: ^Svg, id: xml.Element_ID, key: string) -> (string, bool) {
	for a in s.doc.elements[id].attribs {
		if a.key == key {
			return a.val, true
		}
	}
	return "", false
}

number :: proc(text: string, fallback: f64 = 0) -> f64 {
	t := strings.trim_space(text)
	if strings.has_suffix(t, "px") {
		t = t[:len(t) - 2]
	}
	if strings.has_suffix(t, "%") {
		value, ok := strconv.parse_f64(t[:len(t) - 1])
		return ok ? value / 100 : fallback
	}
	value, ok := strconv.parse_f64(t)
	return ok ? value : fallback
}

// The numbers of a text: of a transform, of a path, of a list of values.
numbers :: proc(text: string, out: ^[dynamic]f64) {
	i := 0
	for i < len(text) {
		ch := text[i]
		if (ch >= '0' && ch <= '9') || ch == '-' || ch == '+' || ch == '.' {
			j := i + 1
			for j < len(text) {
				d := text[j]
				if (d >= '0' && d <= '9') || d == '.' || ((d == '-' || d == '+') && (text[j - 1] == 'e' || text[j - 1] == 'E')) || d == 'e' || d == 'E' {
					j += 1
				} else {
					break
				}
			}
			value, _ := strconv.parse_f64(text[i:j])
			append(out, value)
			i = j
		} else {
			i += 1
		}
	}
}

// y of a cubic curve of time from (0,0) to (1,1) at x: the easing of a
// part of an animation ("keySplines").
ease :: proc(x1, y1, x2, y2, x: f64) -> f64 {
	bezier :: proc(a, b, t: f64) -> f64 {
		u := 1 - t
		return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
	}
	low, high := 0.0, 1.0
	for _ in 0 ..< 40 {
		mid := (low + high) / 2
		if bezier(x1, x2, mid) < x {
			low = mid
		} else {
			high = mid
		}
	}
	return bezier(y1, y2, (low + high) / 2)
}

// The value of an animation element at the time of the draw: the text
// of a value, made from the two values around the time. False for one
// that says nothing at this time.
animated :: proc(s: ^Svg, id: xml.Element_ID) -> (value: string, ok: bool) {
	values_text := attr(s, id, "values") or_return
	values := strings.split(values_text, ";", context.temp_allocator)
	if len(values) == 0 {
		return
	}
	begin_text, _ := attr(s, id, "begin")
	dur_text, _ := attr(s, id, "dur")
	begin := number(strings.trim_suffix(strings.trim_space(begin_text), "s"))
	dur := number(strings.trim_suffix(strings.trim_space(dur_text), "s"), 1)
	_, repeats := attr(s, id, "repeatCount")
	fill, _ := attr(s, id, "fill")
	local := s.time - begin
	if local < 0 {
		return
	}
	part := local / dur
	if repeats {
		part -= math.floor(part)
	} else if part >= 1 {
		if fill != "freeze" {
			return
		}
		return strings.trim_space(values[len(values) - 1]), true
	}
	times: [dynamic]f64
	times.allocator = context.temp_allocator
	if text, has := attr(s, id, "keyTimes"); has {
		numbers(text, &times)
	}
	if len(times) != len(values) {
		clear(&times)
		for i in 0 ..< len(values) {
			append(&times, len(values) > 1 ? f64(i) / f64(len(values) - 1) : 0)
		}
	}
	at := 0
	for at + 1 < len(times) && part >= times[at + 1] {
		at += 1
	}
	mode, _ := attr(s, id, "calcMode")
	if mode == "discrete" || at + 1 >= len(values) {
		return strings.trim_space(values[at]), true
	}
	u := (part - times[at]) / max(times[at + 1] - times[at], 1e-9)
	if mode == "spline" {
		if text, has := attr(s, id, "keySplines"); has {
			splines: [dynamic]f64
			splines.allocator = context.temp_allocator
			numbers(text, &splines)
			if len(splines) >= (at + 1) * 4 {
				k := splines[at * 4:]
				u = ease(k[0], k[1], k[2], k[3], u)
			}
		}
	}
	// Each number of the value before, moved to the same number of the
	// value after; the text between the numbers stays (the letters of
	// a path).
	from, to := strings.trim_space(values[at]), strings.trim_space(values[at + 1])
	a, b: [dynamic]f64
	a.allocator, b.allocator = context.temp_allocator, context.temp_allocator
	numbers(from, &a)
	numbers(to, &b)
	if len(a) != len(b) {
		return from, true
	}
	out := strings.builder_make(context.temp_allocator)
	n := 0
	for i := 0; i < len(from); {
		ch := from[i]
		if (ch >= '0' && ch <= '9') || ch == '-' || ch == '+' || ch == '.' {
			j := i + 1
			for j < len(from) && ((from[j] >= '0' && from[j] <= '9') || from[j] == '.' || from[j] == 'e' || from[j] == 'E' || ((from[j] == '-' || from[j] == '+') && (from[j - 1] == 'e' || from[j - 1] == 'E'))) {
				j += 1
			}
			fmt.sbprintf(&out, "%v", a[n] + (b[n] - a[n]) * u)
			n += 1
			i = j
		} else {
			strings.write_byte(&out, ch)
			i += 1
		}
	}
	return strings.to_string(out), true
}

// An attribute of an element at the time of the draw: what an animation
// in the element says of it, or what the element says.
live :: proc(s: ^Svg, id: xml.Element_ID, key: string) -> (string, bool) {
	for value in s.doc.elements[id].value {
		child, is_element := value.(xml.Element_ID)
		if !is_element {
			continue
		}
		ident := s.doc.elements[child].ident
		if ident != "animate" && ident != "animateTransform" {
			continue
		}
		if name, _ := attr(s, child, "attributeName"); name != key {
			continue
		}
		if text, ok := animated(s, child); ok {
			if ident == "animateTransform" {
				type, _ := attr(s, child, "type")
				return fmt.tprintf("%s(%s)", type, text), true
			}
			return text, true
		}
	}
	return attr(s, id, key)
}

transform_of :: proc(text: string) -> Affine {
	t := Affine{1, 0, 0, 1, 0, 0}
	rest := text
	for {
		open := strings.index(rest, "(")
		if open < 0 {
			break
		}
		close := strings.index(rest, ")")
		if close < open {
			break
		}
		name := strings.trim(rest[:open], " ,\t\n")
		n: [dynamic]f64
		n.allocator = context.temp_allocator
		numbers(rest[open + 1:close], &n)
		m := Affine{1, 0, 0, 1, 0, 0}
		switch name {
		case "translate":
			if len(n) >= 1 {
				m.tx = n[0]
				m.ty = len(n) >= 2 ? n[1] : 0
			}
		case "scale":
			if len(n) >= 1 {
				m.a = n[0]
				m.d = len(n) >= 2 ? n[1] : n[0]
			}
		case "matrix":
			if len(n) >= 6 {
				m = {n[0], n[1], n[2], n[3], n[4], n[5]}
			}
		case "rotate":
			if len(n) >= 1 {
				r := n[0] * math.PI / 180
				m = {math.cos(r), math.sin(r), -math.sin(r), math.cos(r), 0, 0}
			}
		}
		// The transform that is written first is the outer one.
		t = {
			m.a * t.a + m.b * t.c,
			m.a * t.b + m.b * t.d,
			m.c * t.a + m.d * t.c,
			m.c * t.b + m.d * t.d,
			m.tx * t.a + m.ty * t.c + t.tx,
			m.tx * t.b + m.ty * t.d + t.ty,
		}
		rest = rest[close + 1:]
	}
	return t
}

color_of :: proc(text: string) -> (rgb: [3]f64, ok: bool) {
	t := strings.trim_space(text)
	if len(t) == 7 && t[0] == '#' {
		value, parsed := strconv.parse_u64_of_base(t[1:], 16)
		if parsed {
			return {f64(value >> 16 & 255) / 255, f64(value >> 8 & 255) / 255, f64(value & 255) / 255}, true
		}
	}
	if len(t) == 4 && t[0] == '#' {
		value, parsed := strconv.parse_u64_of_base(t[1:], 16)
		if parsed {
			return {f64(value >> 8 & 15) / 15, f64(value >> 4 & 15) / 15, f64(value & 15) / 15}, true
		}
	}
	for named in named_colors {
		if named.name == t {
			return named.rgb, true
		}
	}
	return {}, false
}

// The id in "url(#id)".
url_of :: proc(text: string) -> (string, bool) {
	t := strings.trim_space(text)
	if strings.has_prefix(t, "url(#") && strings.has_suffix(t, ")") {
		return t[5:len(t) - 1], true
	}
	return "", false
}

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
	gradient := CGGradientCreateWithColorComponents(s.rgb, raw_data(components), raw_data(locations), c.size_t(len(locations)))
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

// One command of the text of a path: its letter, and its numbers.
Path_Command :: struct {
	letter:  u8,
	numbers: []f64,
}

// The next command of the text of a path from an offset, which goes to
// its end. False at the end of the text, and for what is no command.
path_next :: proc(d: string, at: ^int, out: ^[dynamic]f64) -> (command: Path_Command, ok: bool) {
	i := at^
	for i < len(d) && (d[i] == ' ' || d[i] == ',' || d[i] == '\n' || d[i] == '\t' || d[i] == '\r') {
		i += 1
	}
	if i >= len(d) {
		return
	}
	letter := d[i]
	if !((letter >= 'a' && letter <= 'z') || (letter >= 'A' && letter <= 'Z')) {
		return
	}
	j := i + 1
	for j < len(d) && !((d[j] >= 'a' && d[j] <= 'z' && d[j] != 'e') || (d[j] >= 'A' && d[j] <= 'Z' && d[j] != 'E')) {
		j += 1
	}
	clear(out)
	numbers(d[i + 1:j], out)
	at^ = j
	return {letter, out[:]}, true
}

// How many numbers one use of a command of a path has; -1 for a command
// that the code does not draw (an arc).
path_count :: proc(letter: u8) -> int {
	switch letter {
	case 'M', 'm', 'L', 'l', 'T', 't':
		return 2
	case 'H', 'h', 'V', 'v':
		return 1
	case 'C', 'c':
		return 6
	case 'S', 's', 'Q', 'q':
		return 4
	case 'Z', 'z':
		return 0
	}
	return -1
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
			if mask, known := s.ids[name]; known {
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
						color := CGColorCreate(s.rgb, raw_data(components[:]))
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

// The white of a color: the names that drawings use beside "#rrggbb".
@(private)
named_colors := [?]struct {
	name: string,
	rgb:  [3]f64,
} {
	{"black", {0, 0, 0}},
	{"white", {1, 1, 1}},
	{"red", {1, 0, 0}},
	{"gray", {0.5, 0.5, 0.5}},
	{"grey", {0.5, 0.5, 0.5}},
}

// The attributes that the code reads, for each element that it draws.
// A file with another element, or with another attribute of one of
// these, is not drawn by this code (`open`).
@(private)
known := [?]struct {
	element:    string,
	attributes: []string,
} {
	{"svg", {"xmlns", "xmlns:xlink", "version", "viewBox", "width", "height", "fill", "id", "preserveAspectRatio"}},
	{"defs", {"id"}},
	{"title", {"id"}},
	{"desc", {"id"}},
	{"g", {"id", "transform", "opacity", "fill", "mask", "filter", "clip-path", "display"}},
	{"path", {"id", "d", "fill", "stroke", "stroke-width", "transform", "opacity", "display"}},
	{"ellipse", {"id", "cx", "cy", "rx", "ry", "fill", "stroke", "stroke-width", "transform", "opacity", "display"}},
	{"circle", {"id", "cx", "cy", "r", "fill", "stroke", "stroke-width", "transform", "opacity", "display"}},
	{"rect", {"id", "x", "y", "width", "height", "rx", "ry", "fill", "stroke", "stroke-width", "transform", "opacity", "display"}},
	{"linearGradient", {"id", "gradientUnits", "spreadMethod", "x1", "y1", "x2", "y2"}},
	{"radialGradient", {"id", "gradientUnits", "spreadMethod", "cx", "cy", "r", "fx", "fy"}},
	{"stop", {"offset", "stop-color", "stop-opacity"}},
	{"mask", {"id", "x", "y", "width", "height", "maskUnits", "maskContentUnits", "style", "mask-type"}},
	{"clipPath", {"id"}},
	{"filter", {"id", "x", "y", "width", "height", "filterUnits"}},
	{"feDropShadow", {"dx", "dy", "stdDeviation", "flood-color", "flood-opacity", "result", "in"}},
	{"feColorMatrix", {"type", "values", "result", "in"}},
	{"animate", {"attributeName", "dur", "begin", "calcMode", "values", "keyTimes", "keySplines", "fill", "repeatCount"}},
	{"animateTransform", {"attributeName", "type", "dur", "begin", "calcMode", "values", "keyTimes", "keySplines", "fill", "repeatCount"}},
}

@(private)
unknown :: proc(s: ^Svg, what: string) {
	if what in s.unknown {
		s.unknown[what] += 1
		return
	}
	s.unknown[strings.clone(what)] = 1
}

// Looks at an element and at all in it: what the code does not draw is
// noted (`Svg.unknown`). `masked`: the element is in a mask.
@(private)
check :: proc(s: ^Svg, id: xml.Element_ID, masked: bool) {
	el := &s.doc.elements[id]
	if el.kind != .Element {
		return
	}
	attributes: []string
	found := false
	for entry in known {
		if entry.element == el.ident {
			attributes, found = entry.attributes, true
			break
		}
	}
	if !found {
		unknown(s, fmt.tprintf("<%s>", el.ident))
		return
	}
	for a in el.attribs {
		has := false
		for name in attributes {
			has ||= name == a.key
		}
		if !has {
			unknown(s, fmt.tprintf("%s of <%s>", a.key, el.ident))
		}
		switch a.key {
		case "fill", "stroke", "stop-color", "flood-color":
			_, is_color := color_of(a.val)
			_, is_url := url_of(a.val)
			is_freeze := a.val == "freeze" && (el.ident == "animate" || el.ident == "animateTransform")
			if !is_color && !is_url && a.val != "none" && !is_freeze && a.val != "remove" {
				unknown(s, fmt.tprintf("the color %s", a.val))
			}
		case "transform":
			rest := a.val
			for {
				open := strings.index(rest, "(")
				if open < 0 {
					break
				}
				switch strings.trim(rest[:open], " ,\t\n") {
				case "translate", "scale", "matrix", "rotate":
				case:
					unknown(s, fmt.tprintf("the transform %s", strings.trim(rest[:open], " ,\t\n")))
				}
				close := strings.index(rest, ")")
				if close < 0 {
					break
				}
				rest = rest[close + 1:]
			}
		case "d":
			n: [dynamic]f64
			n.allocator = context.temp_allocator
			at := 0
			for {
				command, ok := path_next(a.val, &at, &n)
				if !ok {
					if at < len(strings.trim_right(a.val, " \n\t\r,")) {
						unknown(s, "a path that is no path")
					}
					break
				}
				if path_count(command.letter) < 0 {
					unknown(s, fmt.tprintf("the path command %c", command.letter))
					break
				}
			}
		case "gradientUnits", "maskUnits", "maskContentUnits":
			if a.val != "userSpaceOnUse" {
				unknown(s, fmt.tprintf("%s %s", a.key, a.val))
			}
		case "spreadMethod":
			if a.val != "pad" {
				unknown(s, fmt.tprintf("spreadMethod %s", a.val))
			}
		case "mask-type":
			if a.val != "alpha" {
				unknown(s, "a mask of light")
			}
		case "style":
			if strings.trim_space(a.val) != "mask-type: alpha" && strings.trim_space(a.val) != "mask-type:alpha" {
				unknown(s, "a style")
			}
		case "filter":
			// A color matrix is read only where its colors are not: in a
			// mask of cover.
			if name, is_url := url_of(a.val); is_url {
				if filter, has_filter := s.ids[name]; has_filter {
					for value in s.doc.elements[filter].value {
						if part, is_element := value.(xml.Element_ID); is_element && s.doc.elements[part].ident == "feColorMatrix" && !masked {
							unknown(s, "a color matrix out of a mask")
						}
					}
				}
			}
		case "attributeName":
			if el.ident == "animateTransform" && a.val != "transform" {
				unknown(s, fmt.tprintf("an animation of %s", a.val))
			}
			if el.ident == "animate" {
				switch a.val {
				case "display", "d", "opacity", "cx", "cy", "rx", "ry", "r", "x", "y", "width", "height":
				case:
					unknown(s, fmt.tprintf("an animation of %s", a.val))
				}
			}
		case "repeatCount":
			if a.val != "indefinite" {
				unknown(s, "an animation that plays a number of times")
			}
		case "calcMode":
			if a.val != "discrete" && a.val != "spline" && a.val != "linear" {
				unknown(s, fmt.tprintf("calcMode %s", a.val))
			}
		}
	}
	if el.ident == "mask" {
		// A mask of cover says so; one that says nothing is of light.
		type, has_type := attr(s, id, "mask-type")
		style, _ := attr(s, id, "style")
		if !(has_type && type == "alpha") && !strings.contains(style, "alpha") {
			unknown(s, "a mask of light")
		}
	}
	if el.ident == "clipPath" {
		for value in el.value {
			if child, is_element := value.(xml.Element_ID); is_element {
				switch s.doc.elements[child].ident {
				case "rect", "ellipse", "circle", "path":
				case:
					unknown(s, "a clip path with more than shapes")
				}
			}
		}
	}
	for value in el.value {
		switch v in value {
		case xml.Element_ID:
			check(s, v, masked || el.ident == "mask")
		case string:
			if strings.trim_space(v) != "" && el.ident != "title" && el.ident != "desc" {
				unknown(s, "text")
			}
		}
	}
}

// Opens a drawing from the bytes of its file. False, with nothing open,
// for what is no SVG and for a drawing with a part that this code does
// not draw: the caller draws that one in another way.
open :: proc(bytes: []u8) -> (s: ^Svg, ok: bool) {
	doc, err := xml.parse_bytes(bytes, xml.Options{flags = {.Ignore_Unsupported}})
	if err != nil || doc == nil || doc.element_count == 0 || doc.elements[0].ident != "svg" {
		if doc != nil {
			xml.destroy(doc)
		}
		return nil, false
	}
	s = new(Svg)
	s.doc = doc
	s.rgb = CGColorSpaceCreateDeviceRGB()
	for el, id in doc.elements[:doc.element_count] {
		for a in el.attribs {
			if a.key == "id" {
				s.ids[a.val] = xml.Element_ID(id)
			}
		}
	}
	box: [dynamic]f64
	defer delete(box)
	if text, has := attr(s, 0, "viewBox"); has {
		numbers(text, &box)
	}
	if len(box) == 4 && box[2] > 0 && box[3] > 0 {
		s.box = {box[0], box[1], box[2], box[3]}
	} else {
		unknown(s, "no view box")
	}
	check(s, 0, false)
	// The time of its animation: of the longest one that starts again,
	// or the end of the last one that plays one time.
	for el, id in doc.elements[:doc.element_count] {
		if el.ident != "animate" && el.ident != "animateTransform" {
			continue
		}
		begin_text, _ := attr(s, xml.Element_ID(id), "begin")
		dur_text, _ := attr(s, xml.Element_ID(id), "dur")
		begin := number(strings.trim_suffix(strings.trim_space(begin_text), "s"))
		dur := number(strings.trim_suffix(strings.trim_space(dur_text), "s"))
		if dur <= 0 {
			unknown(s, "an animation with no time")
			continue
		}
		if _, repeats := attr(s, xml.Element_ID(id), "repeatCount"); repeats {
			s.repeats = true
			s.duration = max(s.duration, dur)
		} else if !s.repeats {
			s.duration = max(s.duration, begin + dur)
		}
	}
	if len(s.unknown) > 0 {
		close(s)
		return nil, false
	}
	return s, true
}

close :: proc(s: ^Svg) {
	if s == nil {
		return
	}
	for name in s.unknown {
		delete(name)
	}
	delete(s.unknown)
	delete(s.ids)
	xml.destroy(s.doc)
	free(s)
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
	ctx := CGBitmapContextCreate(pixels, c.size_t(width), c.size_t(height), 8, c.size_t(row), s.rgb, ALPHA_PREMULTIPLIED_FIRST | BYTE_ORDER_32_LITTLE)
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

@(private)
set_time :: proc(s: ^Svg, time: f64) {
	s.time = time
	if s.repeats && s.duration > 0 {
		s.time = time - math.floor(time / s.duration) * s.duration
	}
}

// A number for all that the animation says at a time: the same number
// at two times is the same picture. Much of an animation is a wait with
// nothing that moves, and a host that knows it draws no picture then.
state :: proc(s: ^Svg, time: f64) -> u64 {
	if s == nil {
		return 0
	}
	set_time(s, time)
	hash: u64 = 14695981039346656037
	mix :: proc(hash: ^u64, bytes: []u8) {
		for b in bytes {
			hash^ = (hash^ ~ u64(b)) * 1099511628211
		}
	}
	for el, id in s.doc.elements[:s.doc.element_count] {
		if el.ident != "animate" && el.ident != "animateTransform" {
			continue
		}
		value, ok := animated(s, xml.Element_ID(id))
		mix(&hash, {ok ? 1 : 0})
		mix(&hash, transmute([]u8)value)
		mix(&hash, {0})
	}
	free_all(context.temp_allocator)
	return hash
}
