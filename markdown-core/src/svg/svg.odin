// SVG drawings of three kinds: the ones that an export tool writes, with
// an animation in them (groups, paths, ellipses, circles, rectangles,
// transforms, gradients, masks of cover, a clip path, a drop shadow,
// and values that change with time: `animate`, `animateTransform`), the
// ones of diagrams (`pkg/diagram`): text, styles with custom properties,
// arcs, dashes, and the badges of a README. The system draws no animation of an SVG,
// draws the masks of such a file wrong, and reads no custom property,
// so the core reads the file itself (the XML reader of Odin), finds
// each value at a time, and draws with CoreGraphics and CoreText. No
// library draws these, and no view of a browser is used.
//
// This is a part of SVG, not all of it. `open` looks at each element and
// each attribute of a file and refuses a file with something that the
// code does not draw (`use`, a style sheet, a filter of another kind):
// the host draws that file with the system, as before.
//
// This file reads a drawing and finds its values at a time, with no
// type of a platform. `style.odin` finds the look of each element (CSS),
// and `draw_darwin.odin` (CoreGraphics) or `draw_linux.odin` (Cairo)
// draws it.
package svg

import "core:encoding/base64"
import "core:encoding/xml"
import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:mem"
import "core:mem/virtual"
import "core:strconv"
import "core:strings"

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
	// Its size in points: what its `width` and `height` say, or the
	// size of its view box.
	size:     [2]f64,
	// What the code that draws keeps for it (`platform_open`).
	platform: rawptr,
	// How many masks the draw is in, one in the other.
	masks:    int,
	failed:   bool,
	// Of the draw that goes on: its time, and the pixels of the picture.
	time:     f64,
	width:    int,
	height:   int,
	// What `open` did not understand, by its name: none for a drawing
	// that the code draws.
	unknown:  map[string]int,
	// The look of each element, by its id (`cascade`).
	styles:   []Style,
	// What the var() of its custom properties can still add, in bytes
	// (`resolve`): less than 0 when they are too large or too deep, and
	// `open` refuses the drawing then.
	expansion: int,
	// A picture (`<image>`) is an empty place, not a reason to refuse the
	// drawing: for a figure, whose pictures are on nodes of a diagram
	// (a flowchart with `img`), as the figure is code otherwise. Another
	// drawing with a picture is refused, so the host draws it with the
	// system, with the picture.
	empty_images: bool,
	images:    map[xml.Element_ID]^Svg,
	blurs:     int,
	masked:    int,
	viewport:  [2]f64,
	// The memory of the styles, which goes with the drawing.
	arena:     virtual.Arena,
	allocator: mem.Allocator,
	// The working memory of a call (`open`, `state`, `draw`,
	// `draw_into`): the temp memory of the call, which it frees at its
	// end. The drawing's own, so a call frees none of its caller's.
	scratch:   virtual.Arena,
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

// Where a number that starts at an offset of a text ends: the offset
// itself for no number. "1.5.5" is two numbers, and "-" none.
number_end :: proc(text: string, i: int) -> int {
	j := i
	if j < len(text) && (text[j] == '+' || text[j] == '-') {
		j += 1
	}
	digits := false
	for j < len(text) && text[j] >= '0' && text[j] <= '9' {
		j += 1
		digits = true
	}
	if j < len(text) && text[j] == '.' {
		j += 1
		for j < len(text) && text[j] >= '0' && text[j] <= '9' {
			j += 1
			digits = true
		}
	}
	if !digits {
		return i
	}
	if j < len(text) && (text[j] == 'e' || text[j] == 'E') {
		k := j + 1
		if k < len(text) && (text[k] == '+' || text[k] == '-') {
			k += 1
		}
		if k < len(text) && text[k] >= '0' && text[k] <= '9' {
			for k < len(text) && text[k] >= '0' && text[k] <= '9' {
				k += 1
			}
			j = k
		}
	}
	return j
}

// The numbers of a text: of a transform, of a path, of a list of values.
numbers :: proc(text: string, out: ^[dynamic]f64) {
	i := 0
	for i < len(text) {
		if j := number_end(text, i); j > i {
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
		if j := number_end(from, i); j > i {
			fmt.sbprintf(&out, "%v", a[n] + (b[n] - a[n]) * u)
			n += 1
			i = j
		} else {
			strings.write_byte(&out, from[i])
			i += 1
		}
	}
	return strings.to_string(out), true
}

// An attribute of an element at the time of the draw: what an animation
// in the element says of it, or what the element says.
live :: proc(s: ^Svg, id: xml.Element_ID, key: string) -> (string, bool) {
	if text, ok := animated_attr(s, id, key); ok {
		return text, true
	}
	return attr(s, id, key)
}

// The element is not drawn at the time of the draw (`display` is
// "none"): what an animation of it says, else what the style says, else
// the attribute, as CSS orders them (a declaration of the style wins
// over a presentation attribute).
hidden_now :: proc(s: ^Svg, id: xml.Element_ID) -> bool {
	if display, ok := animated_attr(s, id, "display"); ok {
		return display == "none"
	}
	if s.styles[id].display_in_style {
		return s.styles[id].hidden
	}
	display, has := attr(s, id, "display")
	return has && display == "none"
}

// What an animation in the element says of an attribute at the time of
// the draw; false when none does.
animated_attr :: proc(s: ^Svg, id: xml.Element_ID, key: string) -> (string, bool) {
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
	return "", false
}

// A transform: x' = a x + c y + tx, y' = b x + d y + ty.
Matrix :: struct {
	a, b, c, d, tx, ty: f64,
}

determinant :: proc(m: Matrix) -> f64 {
	return m.a * m.d - m.b * m.c
}

within :: proc(m, outer: Matrix) -> Matrix {
	return {
		m.a * outer.a + m.b * outer.c,
		m.a * outer.b + m.b * outer.d,
		m.c * outer.a + m.d * outer.c,
		m.c * outer.b + m.d * outer.d,
		m.tx * outer.a + m.ty * outer.c + outer.tx,
		m.tx * outer.b + m.ty * outer.d + outer.ty,
	}
}

transform_of :: proc(text: string) -> Matrix {
	t := Matrix{1, 0, 0, 1, 0, 0}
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
		m := Matrix{1, 0, 0, 1, 0, 0}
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
		case "skewX":
			if len(n) >= 1 {
				m.c = math.tan(n[0] * math.PI / 180)
			}
		case "skewY":
			if len(n) >= 1 {
				m.b = math.tan(n[0] * math.PI / 180)
			}
		case "rotate":
			if len(n) >= 1 {
				r := n[0] * math.PI / 180
				m = {math.cos(r), math.sin(r), -math.sin(r), math.cos(r), 0, 0}
				// Around a point: that point stays where it is.
				if len(n) >= 3 {
					m.tx = n[1] - m.a * n[1] - m.c * n[2]
					m.ty = n[2] - m.b * n[1] - m.d * n[2]
				}
			}
		}
		// The transform that is written first is the outer one.
		t = within(m, t)
		rest = rest[close + 1:]
	}
	return t
}

// One command of the text of a path: its letter, and its numbers.
Path_Command :: struct {
	letter:  u8,
	numbers: []f64,
}

@(private)
is_separator :: proc(ch: u8) -> bool {
	return ch == ' ' || ch == ',' || ch == '\n' || ch == '\t' || ch == '\r'
}

// The next command of the text of a path from an offset, which goes to
// its end. False at the end of the text, and for what is no command.
path_next :: proc(d: string, at: ^int, out: ^[dynamic]f64) -> (command: Path_Command, ok: bool) {
	i := at^
	for i < len(d) && is_separator(d[i]) {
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
	if letter == 'A' || letter == 'a' {
		arc_numbers(d[i + 1:j], out)
	} else {
		numbers(d[i + 1:j], out)
	}
	at^ = j
	return {letter, out[:]}, true
}

// The numbers of an arc: its two flags are one digit each, and need no
// space after them ("a5 5 0 0110 10" is a flag 0, a flag 1, then 10).
@(private)
arc_numbers :: proc(text: string, out: ^[dynamic]f64) {
	i := 0
	for k := 0; ; k += 1 {
		for i < len(text) && is_separator(text[i]) {
			i += 1
		}
		if i >= len(text) {
			return
		}
		if part := k % 7; part == 3 || part == 4 {
			if text[i] != '0' && text[i] != '1' {
				return
			}
			append(out, f64(text[i] - '0'))
			i += 1
			continue
		}
		j := number_end(text, i)
		if j == i {
			return
		}
		value, _ := strconv.parse_f64(text[i:j])
		append(out, value)
		i = j
	}
}

// How many numbers one use of a command of a path has; -1 for what is
// no command.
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
	case 'A', 'a':
		return 7
	case 'Z', 'z':
		return 0
	}
	return -1
}

// A part of the outline of a shape, with no type of a platform: a move
// to a point, a line to it, a cubic curve (two control points, then the
// point), or the end of a closed part.
Segment_Kind :: enum u8 {
	Move,
	Line,
	Cubic,
	Close,
}

Segment :: struct {
	kind: Segment_Kind,
	p:    [6]f64,
}

// The parts of the text of a path, all made of lines and cubic curves.
// A path stops at the first command that is wrong, as SVG says.
path_segments :: proc(d: string, out: ^[dynamic]Segment) {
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
			append(out, Segment{kind = .Close})
			x, y = start_x, start_y
			before = upper
			continue
		}
		if len(command.numbers) < count {
			return
		}
		for k := 0; k + count <= len(command.numbers); k += count {
			v := command.numbers[k:k + count]
			ox, oy := relative ? x : 0, relative ? y : 0
			switch upper {
			case 'M':
				x, y = ox + v[0], oy + v[1]
				if k == 0 {
					append(out, Segment{kind = .Move, p = {x, y, 0, 0, 0, 0}})
					start_x, start_y = x, y
				} else {
					append(out, Segment{kind = .Line, p = {x, y, 0, 0, 0, 0}})
				}
			case 'L':
				x, y = ox + v[0], oy + v[1]
				append(out, Segment{kind = .Line, p = {x, y, 0, 0, 0, 0}})
			case 'H':
				x = ox + v[0]
				append(out, Segment{kind = .Line, p = {x, y, 0, 0, 0, 0}})
			case 'V':
				y = oy + v[0]
				append(out, Segment{kind = .Line, p = {x, y, 0, 0, 0, 0}})
			case 'C':
				control_x, control_y = ox + v[2], oy + v[3]
				append(out, Segment{.Cubic, {ox + v[0], oy + v[1], control_x, control_y, ox + v[4], oy + v[5]}})
				x, y = ox + v[4], oy + v[5]
			case 'S':
				// The first control point is the one before, on the
				// other side of the point.
				first_x, first_y := x, y
				if before == 'C' || before == 'S' {
					first_x, first_y = 2 * x - control_x, 2 * y - control_y
				}
				control_x, control_y = ox + v[0], oy + v[1]
				append(out, Segment{.Cubic, {first_x, first_y, control_x, control_y, ox + v[2], oy + v[3]}})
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
				append(out, Segment{.Cubic, {x + 2.0 / 3 * (control_x - x), y + 2.0 / 3 * (control_y - y), end_x + 2.0 / 3 * (control_x - end_x), end_y + 2.0 / 3 * (control_y - end_y), end_x, end_y}})
				x, y = end_x, end_y
			case 'A':
				end_x, end_y := ox + v[5], oy + v[6]
				arc_segments(out, {x, y}, v[0], v[1], v[2], v[3] != 0, v[4] != 0, {end_x, end_y})
				x, y = end_x, end_y
			}
			before = upper
		}
	}
}

// An arc of an ellipse as cubic curves, from the point `from` to `to`,
// by the way that SVG says (its notes on the parameters of an arc): the
// center is found from the two ends and the flags, and radii too small
// to reach from one end to the other grow until they do.
arc_segments :: proc(out: ^[dynamic]Segment, from: [2]f64, radius_x, radius_y, angle: f64, large, sweep: bool, to: [2]f64) {
	if from == to {
		return
	}
	rx, ry := abs(radius_x), abs(radius_y)
	if rx == 0 || ry == 0 {
		append(out, Segment{kind = .Line, p = {to.x, to.y, 0, 0, 0, 0}})
		return
	}
	phi := angle * math.PI / 180
	cos, sin := math.cos(phi), math.sin(phi)
	// The middle of the two ends, in the turned space of the ellipse.
	half := (from - to) / 2
	x1 := cos * half.x + sin * half.y
	y1 := -sin * half.x + cos * half.y
	if lambda := x1 * x1 / (rx * rx) + y1 * y1 / (ry * ry); lambda > 1 {
		grow := math.sqrt(lambda)
		rx, ry = rx * grow, ry * grow
	}
	top := rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
	bottom := rx * rx * y1 * y1 + ry * ry * x1 * x1
	factor := math.sqrt(max(0, top / bottom))
	if large == sweep {
		factor = -factor
	}
	center_x1, center_y1 := factor * rx * y1 / ry, -factor * ry * x1 / rx
	middle := (from + to) / 2
	center := [2]f64{cos * center_x1 - sin * center_y1 + middle.x, sin * center_x1 + cos * center_y1 + middle.y}
	u := [2]f64{(x1 - center_x1) / rx, (y1 - center_y1) / ry}
	v := [2]f64{(-x1 - center_x1) / rx, (-y1 - center_y1) / ry}
	start := math.atan2(u.y, u.x)
	turn := math.atan2(u.x * v.y - u.y * v.x, u.x * v.x + u.y * v.y)
	if !sweep && turn > 0 {
		turn -= 2 * math.PI
	} else if sweep && turn < 0 {
		turn += 2 * math.PI
	}
	// One curve for each quarter of a turn at most.
	count := max(1, int(math.ceil(abs(turn) / (math.PI / 2) - 1e-9)))
	step := turn / f64(count)
	t := 4.0 / 3 * math.tan(step / 4)
	point :: proc(center: [2]f64, rx, ry, cos, sin: f64, unit: [2]f64) -> [2]f64 {
		return {center.x + rx * unit.x * cos - ry * unit.y * sin, center.y + rx * unit.x * sin + ry * unit.y * cos}
	}
	for i in 0 ..< count {
		a := start + f64(i) * step
		b := a + step
		p1 := [2]f64{math.cos(a), math.sin(a)}
		p2 := [2]f64{math.cos(b), math.sin(b)}
		c1 := point(center, rx, ry, cos, sin, p1 + t * [2]f64{-p1.y, p1.x})
		c2 := point(center, rx, ry, cos, sin, p2 - t * [2]f64{-p2.y, p2.x})
		end := i == count - 1 ? to : point(center, rx, ry, cos, sin, p2)
		append(out, Segment{.Cubic, {c1.x, c1.y, c2.x, c2.y, end.x, end.y}})
	}
}

// The parts of a shape that is made of points and curves: a path, a
// rectangle, a line, a polyline, a polygon. False for another element.
shape_segments :: proc(s: ^Svg, id: xml.Element_ID, out: ^[dynamic]Segment) -> bool {
	get :: proc(s: ^Svg, id: xml.Element_ID, key: string) -> f64 {
		value, _ := live_number(s, id, key)
		return value
	}
	switch s.doc.elements[id].ident {
	case "path":
		d, _ := live(s, id, "d")
		path_segments(d, out)
	case "line":
		append(out, Segment{kind = .Move, p = {get(s, id, "x1"), get(s, id, "y1"), 0, 0, 0, 0}})
		append(out, Segment{kind = .Line, p = {get(s, id, "x2"), get(s, id, "y2"), 0, 0, 0, 0}})
	case "rect":
		// The way SVG makes the outline of a rectangle (its dashes start
		// there): from the end of the top left corner, to the right.
		x, y, w, h := get(s, id, "x"), get(s, id, "y"), get(s, id, "width"), get(s, id, "height")
		if w <= 0 || h <= 0 {
			return true
		}
		style := &s.styles[id]
		rx, ry := get(s, id, "rx"), get(s, id, "ry")
		_, has_rx := attr(s, id, "rx")
		_, has_ry := attr(s, id, "ry")
		has_rx ||= style.has_rx
		has_ry ||= style.has_ry
		// A corner that says one radius has it for both.
		if !has_ry {
			ry = rx
		} else if !has_rx {
			rx = ry
		}
		rx, ry = clamp(rx, 0, w / 2), clamp(ry, 0, h / 2)
		if rx == 0 || ry == 0 {
			append(out, Segment{kind = .Move, p = {x, y, 0, 0, 0, 0}})
			append(out, Segment{kind = .Line, p = {x + w, y, 0, 0, 0, 0}})
			append(out, Segment{kind = .Line, p = {x + w, y + h, 0, 0, 0, 0}})
			append(out, Segment{kind = .Line, p = {x, y + h, 0, 0, 0, 0}})
			append(out, Segment{kind = .Close})
			return true
		}
		append(out, Segment{kind = .Move, p = {x + rx, y, 0, 0, 0, 0}})
		append(out, Segment{kind = .Line, p = {x + w - rx, y, 0, 0, 0, 0}})
		arc_segments(out, {x + w - rx, y}, rx, ry, 0, false, true, {x + w, y + ry})
		append(out, Segment{kind = .Line, p = {x + w, y + h - ry, 0, 0, 0, 0}})
		arc_segments(out, {x + w, y + h - ry}, rx, ry, 0, false, true, {x + w - rx, y + h})
		append(out, Segment{kind = .Line, p = {x + rx, y + h, 0, 0, 0, 0}})
		arc_segments(out, {x + rx, y + h}, rx, ry, 0, false, true, {x, y + h - ry})
		append(out, Segment{kind = .Line, p = {x, y + ry, 0, 0, 0, 0}})
		arc_segments(out, {x, y + ry}, rx, ry, 0, false, true, {x + rx, y})
		append(out, Segment{kind = .Close})
	case "polyline", "polygon":
		text, _ := attr(s, id, "points")
		n: [dynamic]f64
		n.allocator = context.temp_allocator
		numbers(text, &n)
		for i := 0; i + 1 < len(n); i += 2 {
			append(out, Segment{kind = i == 0 ? .Move : .Line, p = {n[i], n[i + 1], 0, 0, 0, 0}})
		}
		if s.doc.elements[id].ident == "polygon" && len(n) >= 4 {
			append(out, Segment{kind = .Close})
		}
	case:
		return false
	}
	return true
}

// `preserveAspectRatio`: where a view box goes in a place of another
// shape, for each axis 0 at its start, 0.5 in the middle, 1 at its end,
// and if it covers the place (`slice`) or fits in it. "none" stretches
// it: then `align` is -1.
aspect_of :: proc(text: string) -> (align: [2]f64, slice: bool, ok: bool) {
	t := strings.trim_space(text)
	words := strings.fields(t, context.temp_allocator)
	if len(words) == 0 || len(words) > 2 {
		return
	}
	if len(words) == 2 {
		switch words[1] {
		case "meet":
		case "slice":
			slice = true
		case:
			return
		}
	}
	if words[0] == "none" {
		return {-1, -1}, slice, true
	}
	w := words[0]
	if len(w) != 8 || w[0] != 'x' || w[4] != 'Y' {
		return
	}
	part :: proc(text: string) -> (f64, bool) {
		switch text {
		case "Min":
			return 0, true
		case "Mid":
			return 0.5, true
		case "Max":
			return 1, true
		}
		return 0, false
	}
	align.x = part(w[1:4]) or_return
	align.y = part(w[5:8]) or_return
	return align, slice, true
}

// The transform that puts a view box into a place (x, y, width, height).
viewport_matrix :: proc(box: [4]f64, place: [4]f64, align: [2]f64, slice: bool) -> Matrix {
	if box[2] <= 0 || box[3] <= 0 {
		return {1, 0, 0, 1, place[0], place[1]}
	}
	sx, sy := place[2] / box[2], place[3] / box[3]
	if align.x < 0 {
		return {sx, 0, 0, sy, place[0] - box[0] * sx, place[1] - box[1] * sy}
	}
	scale := slice ? max(sx, sy) : min(sx, sy)
	tx := place[0] - box[0] * scale + align.x * (place[2] - box[2] * scale)
	ty := place[1] - box[1] * scale + align.y * (place[3] - box[3] * scale)
	return {scale, 0, 0, scale, tx, ty}
}

// A run of a text: the characters of a text or a tspan with one look.
Text_Run :: struct {
	// The element whose look it has.
	element:      xml.Element_ID,
	text:         string,
	// A place that the run starts at, when its element says one: it
	// starts a new chunk of text, which its anchor places as one.
	x, y:         f64,
	has_x, has_y: bool,
	dx, dy:       f64,
	// How wide it is (the platform measures it), and where its line
	// starts (`place_runs`).
	width:        f64,
	at:           [2]f64,
	length:       f64,
}

// The runs of a `<text>`, in their order, with their spaces as a
// browser shows them: each line break and tab is a space, and without
// `xml:space="preserve"` spaces in a row become one, and the ones at the
// start and the end of the text go.
text_runs :: proc(s: ^Svg, id: xml.Element_ID, out: ^[dynamic]Text_Run) {
	// A place that an element says, for the first run in it.
	Pending :: struct {
		x, y, dx, dy:               f64,
		has_x, has_y, has_d, ready: bool,
	}
	collect :: proc(s: ^Svg, id: xml.Element_ID, pending: ^Pending, out: ^[dynamic]Text_Run, space_before: ^bool) {
		el := &s.doc.elements[id]
		if hidden_now(s, id) {
			return
		}
		get :: proc(s: ^Svg, id: xml.Element_ID, key: string) -> (value: f64, ok: bool) {
			text := live(s, id, key) or_return
			n: [dynamic]f64
			n.allocator = context.temp_allocator
			numbers(text, &n)
			return len(n) > 0 ? n[0] : 0, len(n) > 0
		}
		if x, has := get(s, id, "x"); has {
			pending.x, pending.has_x, pending.ready = x, true, true
		}
		if y, has := get(s, id, "y"); has {
			pending.y, pending.has_y, pending.ready = y, true, true
		}
		if dx, has := get(s, id, "dx"); has {
			pending.dx, pending.has_d, pending.ready = pending.dx + dx, true, true
		}
		if dy, has := get(s, id, "dy"); has {
			pending.dy, pending.has_d, pending.ready = pending.dy + dy, true, true
		}
		preserve := s.styles[id].preserve
		for value in el.value {
			switch v in value {
			case xml.Element_ID:
				if s.doc.elements[v].ident == "tspan" || s.doc.elements[v].ident == "a" {
					collect(s, v, pending, out, space_before)
				}
			case string:
				b := strings.builder_make(context.temp_allocator)
				for i in 0 ..< len(v) {
					ch := v[i]
					if ch == '\t' || ch == '\n' || ch == '\r' {
						ch = ' '
					}
					if ch == ' ' && !preserve {
						if space_before^ {
							continue
						}
						space_before^ = true
					} else {
						space_before^ = false
					}
					strings.write_byte(&b, ch)
				}
				text := strings.to_string(b)
				if text == "" {
					continue
				}
				run := Text_Run {
					element = id,
					text    = text,
				}
				if pending.ready {
					run.x, run.y, run.has_x, run.has_y = pending.x, pending.y, pending.has_x, pending.has_y
					run.dx, run.dy = pending.dx, pending.dy
					pending^ = {}
				}
				append(out, run)
			}
		}
	}
	pending: Pending
	// The start of a text is as after a space: a space there goes.
	space_before := true
	start := len(out)
	collect(s, id, &pending, out, &space_before)
	if length, has := attr(s, id, "textLength"); has && len(out) == start + 1 {
		out[start].length = number(length)
	}
	// No space at the end of a text, unless it is kept.
	for i := len(out) - 1; i >= start; i -= 1 {
		run := &out[i]
		if s.styles[run.element].preserve {
			break
		}
		run.text = strings.trim_right(run.text, " ")
		if run.text != "" {
			break
		}
	}
}

// The place of each run, from the widths of the runs: each run goes on
// after the one before it, and each chunk (from a run that says an x or
// a y to the next one that does) moves by its anchor: by its width for
// "end", by half of it for "middle".
place_runs :: proc(s: ^Svg, runs: []Text_Run) {
	x, y: f64
	chunk_start := 0
	finish :: proc(s: ^Svg, runs: []Text_Run) {
		if len(runs) == 0 {
			return
		}
		width := runs[len(runs) - 1].at.x + runs[len(runs) - 1].width - runs[0].at.x
		move := 0.0
		switch s.styles[runs[0].element].anchor {
		case .Start:
		case .Middle:
			move = -width / 2
		case .End:
			move = -width
		}
		for &run in runs {
			run.at.x += move
		}
	}
	for &run, i in runs {
		if (run.has_x || run.has_y) && i > 0 {
			finish(s, runs[chunk_start:i])
			chunk_start = i
		}
		if run.has_x {
			x = run.x
		}
		if run.has_y {
			y = run.y
		}
		x += run.dx
		y += run.dy
		run.at = {x, y}
		x += run.width
	}
	finish(s, runs[chunk_start:])
}

// The attributes that the code reads, for each element that it draws,
// beside the ones of its look (`presentation`) and the ones that say
// nothing to a picture (`ignored`). A file with another element, or
// with another attribute of one of these, is not drawn by this code
// (`open`).
@(private, rodata)
known := [?]struct {
	element:    string,
	attributes: []string,
	// It is drawn, and takes the attributes of a look.
	drawn:      bool,
} {
	{"svg", {"viewBox", "width", "height", "x", "y", "preserveAspectRatio"}, true},
	{"defs", {}, true},
	{"title", {}, false},
	{"desc", {}, false},
	{"metadata", {}, false},
	{"g", {}, true},
	// A link is a group: the picture has no click.
	{"a", {"href", "xlink:href"}, true},
	{"path", {"d"}, true},
	{"ellipse", {"cx", "cy", "rx", "ry"}, true},
	{"circle", {"cx", "cy", "r"}, true},
	{"rect", {"x", "y", "width", "height", "rx", "ry"}, true},
	{"line", {"x1", "y1", "x2", "y2"}, true},
	{"polyline", {"points"}, true},
	{"polygon", {"points"}, true},
	{"text", {"x", "y", "dx", "dy", "textLength", "lengthAdjust"}, true},
	{"tspan", {"x", "y", "dx", "dy"}, true},
	// A picture from a file or the web is not drawn: the place stays
	// empty in a figure, and `open` refuses any other drawing with one
	// (`Svg.empty_images`). An SVG in the file is (`Svg.images`).
	{"image", {"x", "y", "width", "height", "href", "xlink:href", "preserveAspectRatio"}, true},
	{"linearGradient", {"gradientUnits", "gradientTransform", "spreadMethod", "x1", "y1", "x2", "y2"}, false},
	{"radialGradient", {"gradientUnits", "gradientTransform", "spreadMethod", "cx", "cy", "r", "fx", "fy"}, false},
	{"stop", {"offset", "stop-color", "stop-opacity"}, false},
	{"mask", {"x", "y", "width", "height", "maskUnits", "maskContentUnits", "style", "mask-type"}, false},
	{"clipPath", {}, false},
	{"filter", {"x", "y", "width", "height", "filterUnits"}, false},
	{"feGaussianBlur", {"stdDeviation", "in", "result"}, false},
	{"style", {"type"}, false},
	{"feDropShadow", {"dx", "dy", "stdDeviation", "flood-color", "flood-opacity", "result", "in"}, false},
	{"feColorMatrix", {"type", "values", "result", "in"}, false},
	{"animate", {"attributeName", "dur", "begin", "calcMode", "values", "keyTimes", "keySplines", "fill", "repeatCount"}, false},
	{"animateTransform", {"attributeName", "type", "dur", "begin", "calcMode", "values", "keyTimes", "keySplines", "fill", "repeatCount"}, false},
}

// The attributes of the look of an element that is drawn (`cascade`
// reads them), and the ones of its place.
@(private, rodata)
presentation := [?]string {
	"style", "transform", "opacity", "display", "mask", "filter", "clip-path", "fill", "stroke", "stroke-width",
	"stroke-dasharray", "stroke-dashoffset", "stroke-linecap", "stroke-linejoin", "stroke-miterlimit",
	"fill-opacity", "stroke-opacity", "color", "font-size", "font-family", "font-weight", "font-style",
	"text-anchor", "text-decoration", "baseline-shift", "xml:space", "fill-rule", "clip-rule",
}

// What an attribute that says nothing to the picture is: a name, a class
// of CSS (the file has no style sheet to give it a meaning), what a
// screen reader or a script reads.
@(private)
ignored :: proc(key: string) -> bool {
	switch key {
	case "id", "class", "role", "version", "rel", "target", "xmlns", "focusable", "tabindex", "lang", "xml:lang",
	     "text-rendering", "shape-rendering", "image-rendering", "line-height":
		return true
	}
	return strings.has_prefix(key, "xmlns:") || strings.has_prefix(key, "data-") || strings.has_prefix(key, "aria-")
}

@(private)
unknown :: proc(s: ^Svg, what: string) {
	if what in s.unknown {
		s.unknown[what] += 1
		return
	}
	s.unknown[strings.clone(what)] = 1
}

Mask_Kind :: enum {
	None,
	Cover,
	Light,
}

mask_kind :: proc(s: ^Svg, id: xml.Element_ID) -> Mask_Kind {
	type, _ := attr(s, id, "mask-type")
	if style, _ := attr(s, id, "style"); strings.contains(style, "mask-type") {
		type = style
	}
	return strings.contains(type, "alpha") ? .Cover : .Light
}

@(private)
BLURS_MOST :: 32
@(private)
MASKED_MOST :: 128

@(private)
check_region :: proc(s: ^Svg, id: xml.Element_ID, units_key: string) {
	if _, has := region_of(s, id, units_key); has {
		return
	}
	for key in ([4]string{"x", "y", "width", "height"}) {
		if _, says := attr(s, id, key); says {
			unknown(s, "bounds that are not four numbers in the units of the drawing")
			return
		}
	}
}

@(private)
check_blur :: proc(s: ^Svg, id: xml.Element_ID, masked: Mask_Kind) {
	s.blurs += 1
	if s.blurs > BLURS_MOST {
		return
	}
	if masked != .None {
		unknown(s, "a blur in a mask")
	}
	if id != 0 && in_blur(s, s.doc.elements[id].parent) {
		unknown(s, "a blur in a blur")
	}
}

@(private)
in_blur :: proc(s: ^Svg, id: xml.Element_ID) -> bool {
	for e := id; ; e = s.doc.elements[e].parent {
		if _, blurred := blur_part(s, e); blurred {
			return true
		}
		if e == 0 {
			return false
		}
	}
}

@(private)
only_hover :: proc(sheet: string) -> bool {
	rest := sheet
	for rule in strings.split_iterator(&rest, "}") {
		if strings.trim_space(rule) == "" {
			continue
		}
		open := strings.index_byte(rule, '{')
		if open < 0 {
			return false
		}
		selectors := rule[:open]
		for selector in strings.split_iterator(&selectors, ",") {
			if !strings.contains(selector, ":hover") || strings.contains(selector, "(") {
				return false
			}
		}
	}
	return true
}

// Looks at an element and at all in it: what the code does not draw is
// noted (`Svg.unknown`). `masked`: the element is in a mask; `in_text`:
// it is in a `<text>`.
@(private)
check :: proc(s: ^Svg, id: xml.Element_ID, masked: Mask_Kind, in_text := false) {
	el := &s.doc.elements[id]
	if el.kind != .Element {
		return
	}
	attributes: []string
	found, drawn := false, false
	for entry in known {
		if entry.element == el.ident {
			attributes, found, drawn = entry.attributes, true, entry.drawn
			break
		}
	}
	if !found || (el.ident == "image" && !s.empty_images && id not_in s.images) {
		unknown(s, fmt.tprintf("<%s>", el.ident))
		return
	}
	for a in el.attribs {
		has := ignored(a.key)
		for name in attributes {
			has ||= name == a.key
		}
		if drawn {
			for name in presentation {
				has ||= name == a.key
			}
		}
		if !has {
			unknown(s, fmt.tprintf("%s of <%s>", a.key, el.ident))
		}
		switch a.key {
		case "stop-color", "flood-color":
			// The one of a stop can have a var(): `cascade` reads it.
			if el.ident == "stop" {
				break
			}
			if _, is_color := color_of(a.val); !is_color {
				unknown(s, fmt.tprintf("the color %s", a.val))
			}
		case "fill":
			// The fill of an animation says what stays after its end; the
			// one of a shape is read by `cascade`.
			if !drawn && a.val != "freeze" && a.val != "remove" {
				unknown(s, fmt.tprintf("the fill %s", a.val))
			}
		case "transform", "gradientTransform":
			rest := a.val
			for {
				open := strings.index(rest, "(")
				if open < 0 {
					break
				}
				switch strings.trim(rest[:open], " ,\t\n") {
				case "translate", "scale", "matrix", "rotate", "skewX", "skewY":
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
				// A letter that is no command of a path is an error of
				// the path, which SVG draws up to it (`path_segments`
				// stops there too): the diagram library writes "NaN"
				// where its JavaScript original does, and a browser
				// draws the path to that point.
				if path_count(command.letter) < 0 {
					break
				}
			}
		case "gradientUnits":
			if a.val != "userSpaceOnUse" && a.val != "objectBoundingBox" {
				unknown(s, fmt.tprintf("%s %s", a.key, a.val))
			}
		case "maskUnits", "maskContentUnits":
			if a.val != "userSpaceOnUse" {
				unknown(s, fmt.tprintf("%s %s", a.key, a.val))
			}
		case "textLength":
			t := strings.trim_space(strings.trim_suffix(strings.trim_space(a.val), "px"))
			length, is_number := strconv.parse_f64(t)
			has_parts := len(el.value) > 1
			if len(el.value) == 1 {
				_, has_parts = el.value[0].(xml.Element_ID)
			}
			if !is_number || !(length >= 0) || has_parts {
				unknown(s, "a length of a text that is not one number for one run")
			}
		case "lengthAdjust":
			if a.val != "spacing" {
				unknown(s, fmt.tprintf("lengthAdjust %s", a.val))
			}
		case "in":
			if el.ident == "feGaussianBlur" && a.val != "SourceGraphic" {
				unknown(s, fmt.tprintf("a blur of %s", a.val))
			}
		case "stdDeviation":
			if deviation, is_number := strconv.parse_f64(strings.trim_space(a.val)); !is_number || !(deviation >= 0) {
				unknown(s, "a blur that is not one number")
			}
		case "spreadMethod":
			if a.val != "pad" {
				unknown(s, fmt.tprintf("spreadMethod %s", a.val))
			}
		case "mask-type":
			if a.val != "alpha" && a.val != "luminance" {
				unknown(s, fmt.tprintf("mask-type %s", a.val))
			}
		case "style":
			// The style of a shape is read by `cascade`; a mask says only
			// of what it is a mask.
			if !drawn {
				switch strings.trim_space(a.val) {
				case "mask-type: alpha", "mask-type:alpha", "mask-type: luminance", "mask-type:luminance":
				case:
					unknown(s, "a style")
				}
			}
		case "x", "y", "dx", "dy":
			// A text can give each of its characters a place, and a place
			// in other units: the code places a run of text at one number
			// (or one in "px").
			if el.ident == "text" || el.ident == "tspan" {
				t := strings.trim_space(a.val)
				t = strings.trim_space(strings.trim_suffix(t, "px"))
				if _, ok := strconv.parse_f64(t); !ok {
					unknown(s, "a place of a text that is not one number")
				}
			}
		case "preserveAspectRatio":
			if id != 0 && (el.ident == "svg" || el.ident == "image") {
				if _, _, ok := aspect_of(a.val); !ok {
					unknown(s, fmt.tprintf("preserveAspectRatio %s", a.val))
				}
			}
		case "filter":
			// A color matrix is read only where its colors are not: in a
			// mask of cover.
			if name, is_url := url_of(a.val); is_url {
				if filter, has_filter := s.ids[name]; has_filter {
					for value in s.doc.elements[filter].value {
						if part, is_element := value.(xml.Element_ID); is_element && s.doc.elements[part].ident == "feColorMatrix" && masked != .Cover {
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
	for target in ([3][2]string{{"mask", "mask"}, {"filter", "filter"}, {"clip-path", "clipPath"}}) {
		if element, known := referred(s, id, target[0]); known && s.doc.elements[element].ident != target[1] {
			unknown(s, fmt.tprintf("a %s that is another element", target[0]))
		}
	}
	if _, has_mask := referred(s, id, "mask"); has_mask {
		s.masked += 1
	}
	switch el.ident {
	case "rect", "circle", "ellipse", "line", "image", "svg", "linearGradient", "radialGradient":
		for key in ([15]string{"x", "y", "width", "height", "rx", "ry", "cx", "cy", "r", "x1", "y1", "x2", "y2", "fx", "fy"}) {
			if key == "rx" && s.styles[id].has_rx || key == "ry" && s.styles[id].has_ry {
				continue
			}
			text, has := attr(s, id, key)
			t := strings.trim_space(text)
			t = strings.trim_suffix(strings.trim_suffix(t, "px"), "%")
			if _, is_number := strconv.parse_f64(t); id != 0 && has && !is_number {
				unknown(s, fmt.tprintf("%s %s", key, text))
			}
		}
	}
	if _, blurred := blur_part(s, id); blurred {
		check_blur(s, id, masked)
	}
	if image, has := s.images[id]; has {
		s.blurs += image.blurs
		s.masked += image.masked
		if masked != .None && needs_pixels(image) {
			unknown(s, "an image with a mask or a blur in a mask")
		}
		if image.blurs > 0 && in_blur(s, id) {
			unknown(s, "an image with a blur in a blur")
		}
	}
	if el.ident == "filter" {
		blurs := false
		for value in el.value {
			if part, is_element := value.(xml.Element_ID); is_element {
				blurs ||= s.doc.elements[part].ident == "feGaussianBlur"
			}
		}
		if blurs && len(el.value) > 1 {
			unknown(s, "a blur with other filters")
		}
		if blurs {
			check_region(s, id, "filterUnits")
		}
	}
	if el.ident == "mask" && mask_kind(s, id) == .Light {
		check_region(s, id, "maskUnits")
	}
	// A run of a text is drawn with its text (`draw_text`), not as an
	// element of its own: a clip, a mask, a filter, or a transform of an
	// element in a text (a `<tspan>`, an `<a>`) is not drawn, nor an
	// animation of that transform. The ones of the text are
	// (`draw_element`), and the ones of a link around shapes.
	if in_text {
		for key in ([]string{"clip-path", "mask", "filter", "transform"}) {
			if _, has := attr(s, id, key); has {
				unknown(s, fmt.tprintf("%s in a <text>", key))
			}
		}
		if el.ident == "animateTransform" && s.doc.elements[el.parent].ident != "text" {
			unknown(s, "transform in a <text>")
		}
	}
	if el.ident == "text" || el.ident == "tspan" {
		style := &s.styles[id]
		if style.fill.kind == .Server || style.stroke.kind == .Server {
			unknown(s, "a text with a gradient")
		}
	}
	if el.ident == "clipPath" {
		for value in el.value {
			if child, is_element := value.(xml.Element_ID); is_element {
				switch s.doc.elements[child].ident {
				case "rect", "ellipse", "circle", "path":
					// The path of a clip is made with no transform of
					// its shapes.
					if _, moved := attr(s, child, "transform"); moved {
						unknown(s, "a shape of a clip path with a transform")
					}
					if s.styles[child].clip_even_odd && len(el.value) > 1 {
						unknown(s, "a clip path of more shapes with the even-odd rule")
					}
				case:
					unknown(s, "a clip path with more than shapes")
				}
			}
		}
	}
	// A mask in a mask can be the same mask again, with no end.
	if masked != .None {
		if _, has_mask := attr(s, id, "mask"); has_mask {
			unknown(s, "a mask in a mask")
		}
	}
	for value in el.value {
		switch v in value {
		case xml.Element_ID:
			inside := masked
			if el.ident == "mask" {
				inside = mask_kind(s, id)
			}
			check(s, v, inside, in_text || el.ident == "text")
		case string:
			if el.ident == "style" {
				if !only_hover(v) {
					unknown(s, "a style sheet")
				}
			} else if strings.trim(v, " \t\r\n") != "" && el.ident != "title" && el.ident != "desc" && el.ident != "text" && el.ident != "tspan" {
				unknown(s, "text")
			}
		}
	}
}

// A copy of the bytes of a file in which each space, tab, or line break
// at an end of a text is its character reference (`&#32;`), and in a
// `<text>` also each one of a text of only spaces (`<tspan> </tspan>`):
// the XML reader of some releases takes them off a text, and drops a
// text of only spaces, but keeps a reference, which it makes the
// character again. A text of only spaces outside a `<text>` stays as it
// is. The length of the longest value or text of the copy that the
// reader keeps in its blocks.
@(private)
keep_end_spaces :: proc(bytes: []u8, out: ^[dynamic]u8) -> (longest: int) {
	note :: proc(longest: ^int, length: int) {
		if length < mem.DYNAMIC_ARENA_OUT_OF_BAND_SIZE_DEFAULT {
			longest^ = max(longest^, length)
		}
	}
	space :: proc(b: u8) -> bool {
		return b == ' ' || b == '\t' || b == '\n' || b == '\r'
	}
	// The spaces of an end of a text as references. A line end is one
	// LF, as XML reads a CR LF or a CR alone before the rest: a
	// reference to a CR would be a character of its own.
	references :: proc(out: ^[dynamic]u8, edge: []u8) {
		for b, i in edge {
			switch b {
			case '\t':
				append(out, "&#9;")
			case '\n':
				append(out, "&#10;")
			case '\r':
				if i + 1 == len(edge) || edge[i + 1] != '\n' {
					append(out, "&#10;")
				}
			case:
				append(out, "&#32;")
			}
		}
	}
	// How many `<text>` elements the bytes are in, and the end of what
	// the copy has of them.
	in_text := 0
	copied := 0
	i := 0
	for i < len(bytes) {
		if bytes[i] == '<' {
			// A comment, a CDATA, or a tag, with the quotes of its values.
			rest := string(bytes[i:])
			switch {
			case strings.has_prefix(rest, "<!--"):
				end := strings.index(rest, "-->")
				i = end < 0 ? len(bytes) : i + end + 3
			case strings.has_prefix(rest, "<![CDATA["):
				end := strings.index(rest, "]]>")
				i = end < 0 ? len(bytes) : i + end + 3
			case:
				start := i
				quote: u8 = 0
				quote_start := 0
				i += 1
				for i < len(bytes) {
					b := bytes[i]
					i += 1
					if quote != 0 {
						if b == quote {
							quote = 0
							note(&longest, i - quote_start)
						}
					} else if b == '"' || b == '\'' {
						quote, quote_start = b, i
					} else if b == '>' {
						break
					}
				}
				tag := string(bytes[start:i])
				name_end := 1
				if name_end < len(tag) && tag[name_end] == '/' {
					name_end += 1
				}
				for name_end < len(tag) && !space(tag[name_end]) && tag[name_end] != '>' && tag[name_end] != '/' {
					name_end += 1
				}
				switch tag[1:name_end] {
				case "text":
					if !strings.has_suffix(tag, "/>") {
						in_text += 1
					}
				case "/text":
					in_text = max(in_text - 1, 0)
				}
			}
			continue
		}
		start := i
		for i < len(bytes) && bytes[i] != '<' {
			i += 1
		}
		first, last := start, i
		for first < last && space(bytes[first]) {
			first += 1
		}
		for last > first && space(bytes[last - 1]) {
			last -= 1
		}
		if (first == last && in_text == 0) || (first == start && last == i) {
			note(&longest, i - start)
			continue
		}
		append(out, ..bytes[copied:start])
		text_start := len(out)
		references(out, bytes[start:first])
		append(out, ..bytes[first:last])
		references(out, bytes[last:i])
		copied = i
		note(&longest, len(out) - text_start)
	}
	append(out, ..bytes[copied:])
	return
}

// Opens a drawing from the bytes of its file. False, with nothing open,
// for what is no SVG and for a drawing with a part that this code does
// not draw: the caller draws that one in another way.
open :: proc(bytes: []u8, empty_images := false, in_image := false) -> (s: ^Svg, ok: bool) {
	// The XML reader of some releases takes the spaces off the ends of a
	// text, and a text of SVG can need them ("6H" then " + 6H" in another
	// tspan): the copy has them as character references, which the
	// reader makes spaces again (`keep_end_spaces`). The reader is given
	// no leave to change its input, so it reads a copy of its own, which
	// it owns and frees in `xml.destroy`, in each release: this one goes
	// after the parse.
	//
	// The reader keeps short texts in blocks of a fourth of the size of
	// its input, and loses the memory of a text longer than a block and
	// shorter than what it puts out of the blocks (6554 bytes): the style
	// of the root of a diagram is such a text. Spaces after the drawing
	// make the blocks large enough.
	input := make([dynamic]u8, 0, len(bytes) + 64)
	defer delete(input)
	longest := keep_end_spaces(bytes, &input)
	if need := 4 * (longest + 64); need > len(input) {
		end := len(input)
		resize(&input, need)
		for &b in input[end:] {
			b = ' '
		}
	}
	doc, err := xml.parse_bytes(input[:], xml.Options{flags = {.Ignore_Unsupported, .Decode_SGML_Entities}})
	if err != nil || doc == nil || doc.element_count == 0 || doc.elements[0].ident != "svg" {
		if doc != nil {
			xml.destroy(doc)
		}
		return nil, false
	}
	s = new(Svg)
	s.doc = doc
	if virtual.arena_init_growing(&s.scratch, 64 * mem.Kilobyte) != nil {
		xml.destroy(doc)
		free(s)
		return nil, false
	}
	context.temp_allocator = virtual.arena_allocator(&s.scratch)
	s.empty_images = empty_images
	platform_open(s)
	for el, id in doc.elements[:doc.element_count] {
		for a in el.attribs {
			if a.key == "id" {
				s.ids[a.val] = xml.Element_ID(id)
			}
		}
	}
	box, has_box := view_box_of(s, 0)
	if has_box && box[2] > 0 && box[3] > 0 {
		s.box = box
	}
	// Its size: what it says in points, or its view box ("100%" and
	// other units say nothing here).
	s.size = {s.box[2], s.box[3]}
	points :: proc(s: ^Svg, key: string) -> (f64, bool) {
		text, has := attr(s, 0, key)
		t := strings.trim_space(text)
		if !has || strings.has_suffix(t, "%") {
			return 0, false
		}
		value, ok := strconv.parse_f64(strings.trim_suffix(t, "px"))
		return value, ok && value > 0
	}
	if width, has_width := points(s, "width"); has_width {
		if height, has_height := points(s, "height"); has_height {
			s.size = {width, height}
		}
	}
	if _, says := attr(s, 0, "viewBox"); !says && s.size.x > 0 {
		s.box = {0, 0, s.size.x, s.size.y}
	}
	s.viewport = {s.box[2], s.box[3]}
	if s.box[2] <= 0 {
		unknown(s, "no view box")
	}
	if virtual.arena_init_growing(&s.arena, 64 * mem.Kilobyte) != nil {
		unknown(s, "no memory")
	}
	s.allocator = virtual.arena_allocator(&s.arena)
	s.styles = make([]Style, doc.element_count, s.allocator)
	s.expansion = EXPANSION_MOST
	cascade(s, 0, &initial_style, nil)
	if s.expansion < 0 {
		unknown(s, "custom properties that are too large or too deep")
	}
	if !empty_images && !in_image && len(s.unknown) == 0 {
		images_open(s)
	}
	check(s, 0, .None)
	if s.blurs > BLURS_MOST {
		unknown(s, "many blurs")
	}
	if s.masked > MASKED_MOST {
		unknown(s, "many masks")
	}
	// The time of its animation. All that start again have one time (a
	// loop), and one that plays one time is at its end before the loop
	// starts: then a time of the loop says all. Each other mix of times
	// has no loop that this code plays.
	MOST :: 600
	once_end := 0.0
	for el, id in doc.elements[:doc.element_count] {
		if el.ident != "animate" && el.ident != "animateTransform" {
			continue
		}
		begin_text, _ := attr(s, xml.Element_ID(id), "begin")
		dur_text, _ := attr(s, xml.Element_ID(id), "dur")
		begin := number(strings.trim_suffix(strings.trim_space(begin_text), "s"))
		dur := number(strings.trim_suffix(strings.trim_space(dur_text), "s"))
		if !(dur > 0 && dur <= MOST) || !(begin >= -MOST && begin <= MOST) {
			unknown(s, "an animation with no time, or a very long one")
			continue
		}
		if _, repeats := attr(s, xml.Element_ID(id), "repeatCount"); repeats {
			if s.repeats && abs(s.duration - dur) > 1e-6 {
				unknown(s, "loops of two lengths")
			}
			if begin != 0 {
				unknown(s, "a loop that does not start at the start")
			}
			s.repeats, s.duration = true, dur
		} else {
			once_end = max(once_end, begin + dur)
		}
	}
	if s.repeats && once_end > 0 {
		unknown(s, "an animation that plays one time beside a loop")
	}
	if !s.repeats {
		s.duration = max(once_end, 0)
	}
	free_all(context.temp_allocator)
	if len(s.unknown) > 0 {
		close(s)
		return nil, false
	}
	return s, true
}

@(private)
images_open :: proc(s: ^Svg) {
	IMAGES_MOST :: 64
	for el, id in s.doc.elements[:s.doc.element_count] {
		if el.ident != "image" || len(s.images) == IMAGES_MOST {
			continue
		}
		id := xml.Element_ID(id)
		href, has := attr(s, id, "href")
		if !has {
			href, _ = attr(s, id, "xlink:href")
		}
		PREFIX :: "data:image/svg+xml;base64,"
		if !strings.has_prefix(href, PREFIX) {
			continue
		}
		bytes, err := base64.decode(strings.trim_space(href[len(PREFIX):]), allocator = context.temp_allocator)
		if err != nil {
			continue
		}
		image := open(bytes, in_image = true) or_continue
		if image.duration > 0 {
			close(image)
			continue
		}
		s.images[id] = image
	}
}

needs_pixels :: proc(s: ^Svg) -> bool {
	for el, id in s.doc.elements[:s.doc.element_count] {
		if _, has := attr(s, xml.Element_ID(id), "mask"); has || el.ident == "feGaussianBlur" {
			return true
		}
	}
	for _, image in s.images {
		if needs_pixels(image) {
			return true
		}
	}
	return false
}

image_of :: proc(s: ^Svg, id: xml.Element_ID) -> (image: ^Svg, place: [4]f64, inner: Matrix, ok: bool) {
	image = s.images[id] or_return
	x, _ := live_number(s, id, "x")
	y, _ := live_number(s, id, "y")
	width, has_width := live_number(s, id, "width")
	height, has_height := live_number(s, id, "height")
	switch {
	case !has_width && !has_height:
		width, height = image.size.x, image.size.y
	case !has_width:
		width = height * image.size.x / image.size.y
	case !has_height:
		height = width * image.size.y / image.size.x
	}
	if width <= 0 || height <= 0 {
		return
	}
	image.width, image.height = s.width, s.height
	place = {x, y, width, height}
	return image, place, fitted(s, id, image.box, place), true
}

bounds_of :: proc(s: ^Svg, id: xml.Element_ID) -> (low, high: [2]f64) {
	switch s.doc.elements[id].ident {
	case "circle", "ellipse":
		cx, _ := live_number(s, id, "cx")
		cy, _ := live_number(s, id, "cy")
		rx, is_circle := live_number(s, id, "r")
		ry := rx
		if !is_circle {
			rx, _ = live_number(s, id, "rx")
			ry, _ = live_number(s, id, "ry")
		}
		return {cx - rx, cy - ry}, {cx + rx, cy + ry}
	}
	segments := make([dynamic]Segment, context.temp_allocator)
	shape_segments(s, id, &segments)
	low, high = max(f64), min(f64)
	last, start: [2]f64
	for segment in segments {
		p := segment.p
		switch segment.kind {
		case .Close:
			last = start
		case .Move, .Line:
			last = {p[0], p[1]}
			if segment.kind == .Move {
				start = last
			}
			low, high = linalg.min(low, last), linalg.max(high, last)
		case .Cubic:
			end := [2]f64{p[4], p[5]}
			low, high = linalg.min(low, end), linalg.max(high, end)
			for axis in 0 ..< 2 {
				p0, p1, p2, p3 := last[axis], p[axis], p[2 + axis], p[4 + axis]
				a, b, c := p3 - 3 * p2 + 3 * p1 - p0, 2 * (p2 - 2 * p1 + p0), p1 - p0
				turns: [2]f64
				if abs(a) < 1e-9 {
					turns = b != 0 ? -c / b : 0
				} else {
					root := math.sqrt(max(b * b - 4 * a * c, 0))
					turns = {(-b + root) / (2 * a), (-b - root) / (2 * a)}
				}
				for t in turns {
					if t > 0 && t < 1 {
						u := 1 - t
						at := u * u * u * p0 + 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t * p3
						low[axis], high[axis] = min(low[axis], at), max(high[axis], at)
					}
				}
			}
			last = end
		}
	}
	return
}

gradient_space :: proc(s: ^Svg, gradient, shape: xml.Element_ID) -> (m: Matrix, ok: bool) {
	written, _ := attr(s, gradient, "gradientTransform")
	m = transform_of(written)
	if in_parts(s, gradient) {
		low, high := bounds_of(s, shape)
		size := high - low
		if !(size.x > 0 && size.y > 0) {
			return
		}
		m = within(m, {size.x, 0, 0, size.y, low.x, low.y})
	}
	size := determinant(m)
	return m, size != 0 && !math.is_nan(size) && !math.is_inf(size)
}

in_parts :: proc(s: ^Svg, gradient: xml.Element_ID) -> bool {
	units, has := attr(s, gradient, "gradientUnits")
	return !has || units == "objectBoundingBox"
}

radial_of :: proc(s: ^Svg, gradient: xml.Element_ID) -> (focus, center: [2]f64, r: f64) {
	center = {gradient_number(s, gradient, "cx", 0.5), gradient_number(s, gradient, "cy", 0.5)}
	focus = center
	if _, has := attr(s, gradient, "fx"); has {
		focus.x = gradient_number(s, gradient, "fx", 0)
	}
	if _, has := attr(s, gradient, "fy"); has {
		focus.y = gradient_number(s, gradient, "fy", 0)
	}
	return focus, center, gradient_number(s, gradient, "r", 0.5)
}

close :: proc(s: ^Svg) {
	if s == nil {
		return
	}
	for name in s.unknown {
		delete(name)
	}
	for _, image in s.images {
		close(image)
	}
	delete(s.images)
	delete(s.unknown)
	delete(s.ids)
	virtual.arena_destroy(&s.arena)
	virtual.arena_destroy(&s.scratch)
	platform_close(s)
	xml.destroy(s.doc)
	free(s)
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
	context.temp_allocator = virtual.arena_allocator(&s.scratch)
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

viewport_of :: proc(s: ^Svg, id: xml.Element_ID) -> (place: [4]f64, inner: Matrix, view: [2]f64, ok: bool) {
	x, _ := live_number(s, id, "x")
	y, _ := live_number(s, id, "y")
	width, has_width := live_number(s, id, "width")
	height, has_height := live_number(s, id, "height")
	if !has_width {
		width = s.viewport.x
	}
	if !has_height {
		height = s.viewport.y
	}
	if width <= 0 || height <= 0 {
		return
	}
	place = {x, y, width, height}
	box, has_box := view_box_of(s, id)
	if !has_box {
		return place, {1, 0, 0, 1, x, y}, {width, height}, true
	}
	if box[2] <= 0 || box[3] <= 0 {
		return
	}
	return place, fitted(s, id, box, place), {box[2], box[3]}, true
}

view_box_of :: proc(s: ^Svg, id: xml.Element_ID) -> (box: [4]f64, ok: bool) {
	text := attr(s, id, "viewBox") or_return
	n := make([dynamic]f64, context.temp_allocator)
	numbers(text, &n)
	if len(n) != 4 {
		return
	}
	return {n[0], n[1], n[2], n[3]}, true
}

fitted :: proc(s: ^Svg, id: xml.Element_ID, box, place: [4]f64) -> Matrix {
	align, slice := [2]f64{0.5, 0.5}, false
	if text, has := attr(s, id, "preserveAspectRatio"); has {
		align, slice, _ = aspect_of(text)
	}
	return viewport_matrix(box, place, align, slice)
}

attr_number :: proc(s: ^Svg, id: xml.Element_ID, key: string, fallback: f64) -> f64 {
	value, has := attr(s, id, key)
	return has ? number(value, fallback) : fallback
}

live_number :: proc(s: ^Svg, id: xml.Element_ID, key: string) -> (value: f64, has: bool) {
	style := &s.styles[id]
	if key == "rx" && style.has_rx {
		return style.rx, true
	}
	if key == "ry" && style.has_ry {
		return style.ry, true
	}
	text := live(s, id, key) or_return
	value = number(text)
	if strings.has_suffix(strings.trim_space(text), "%") {
		value *= extent_of(s, key)
	}
	return value, true
}

extent_of :: proc(s: ^Svg, key: string) -> f64 {
	switch key {
	case "x", "x1", "x2", "cx", "fx", "rx", "width":
		return s.viewport.x
	case "y", "y1", "y2", "cy", "fy", "ry", "height":
		return s.viewport.y
	}
	return math.hypot(s.viewport.x, s.viewport.y) / math.SQRT_TWO
}

gradient_number :: proc(s: ^Svg, gradient: xml.Element_ID, key: string, part: f64) -> f64 {
	text, has := attr(s, gradient, key)
	value := has ? number(text) : part
	if !in_parts(s, gradient) && (!has || strings.has_suffix(strings.trim_space(text), "%")) {
		value *= extent_of(s, key)
	}
	return value
}

gradient_line :: proc(s: ^Svg, gradient: xml.Element_ID) -> (from, to: [2]f64) {
	from = {gradient_number(s, gradient, "x1", 0), gradient_number(s, gradient, "y1", 0)}
	to = {gradient_number(s, gradient, "x2", 1), gradient_number(s, gradient, "y2", 0)}
	return
}

referred :: proc(s: ^Svg, id: xml.Element_ID, key: string) -> (element: xml.Element_ID, known: bool) {
	written := attr(s, id, key) or_return
	name := url_of(written) or_return
	return s.ids[name]
}

blur_part :: proc(s: ^Svg, id: xml.Element_ID) -> (part: xml.Element_ID, has: bool) {
	filter := referred(s, id, "filter") or_return
	for value in s.doc.elements[filter].value {
		if part, is_element := value.(xml.Element_ID); is_element && s.doc.elements[part].ident == "feGaussianBlur" {
			return part, true
		}
	}
	return
}

blur_of :: proc(s: ^Svg, m: Matrix, id: xml.Element_ID) -> (deviation: [2]f64, has: bool) {
	part := blur_part(s, id) or_return
	deviation = attr_number(s, part, "stdDeviation", 0) * [2]f64{math.hypot(m.a, m.c), math.hypot(m.b, m.d)}
	return deviation, blur_size(max(deviation.x, deviation.y)) >= 2
}

blur_region :: proc(s: ^Svg, id: xml.Element_ID) -> (region: [4]f64, has: bool) {
	blur_part(s, id) or_return
	filter := referred(s, id, "filter") or_return
	return region_of(s, filter, "filterUnits")
}

region_of :: proc(s: ^Svg, id: xml.Element_ID, units_key: string) -> (region: [4]f64, has: bool) {
	units, _ := attr(s, id, units_key)
	if units != "userSpaceOnUse" {
		return
	}
	for key, i in ([4]string{"x", "y", "width", "height"}) {
		text := attr(s, id, key) or_return
		region[i] = strconv.parse_f64(text) or_return
	}
	return region, true
}

blur_size :: proc(deviation: f64) -> int {
	return int(math.floor(min(deviation, 16384) * 3 * math.sqrt(math.TAU) / 4 + 0.5))
}

blur_colors :: proc(pixels: [^]u8, w, h, row: int, deviation: [2]f64) {
	x0, y0, x1, y1 := w, h, 0, 0
	for y in 0 ..< h {
		line := ([^]u32)(pixels[y * row:])[:w]
		for pixel, x in line {
			if pixel != 0 {
				x0, x1 = min(x0, x), max(x1, x + 1)
				y0, y1 = min(y0, y), y + 1
			}
		}
	}
	if x1 <= x0 {
		return
	}
	reach := [2]int{int(math.ceil(min(deviation.x * 3, f64(w)))) + 2, int(math.ceil(min(deviation.y * 3, f64(h)))) + 2}
	x0, y0, x1, y1 = max(x0 - reach.x, 0), max(y0 - reach.y, 0), min(x1 + reach.x, w), min(y1 + reach.y, h)
	for channel in 0 ..< 4 {
		blur(pixels[y0 * row + x0 * 4 + channel:], x1 - x0, y1 - y0, 4, row, deviation)
	}
}

light_of :: proc(pixels: [^]u8, w, h, row: int, out: [^]u8, step, out_row: int) {
	for y in 0 ..< h {
		for x in 0 ..< w {
			p := pixels[y * row + x * 4:]
			out[y * out_row + x * step] = u8((18 * u32(p[0]) + 183 * u32(p[1]) + 55 * u32(p[2]) + 128) >> 8)
		}
	}
}

blur :: proc(pixels: [^]u8, w, h, step, stride: int, deviation: [2]f64) {
	line := make([]u8, max(w, h), context.temp_allocator)
	pass :: proc(pixels: [^]u8, count, step: int, line: []u8, before, after: int) {
		sum := 0
		for i in 0 ..< min(after, count) {
			sum += int(pixels[i * step])
		}
		size := before + after + 1
		for i in 0 ..< count {
			if i + after < count {
				sum += int(pixels[(i + after) * step])
			}
			line[i] = u8(sum / size)
			if i - before >= 0 {
				sum -= int(pixels[(i - before) * step])
			}
		}
		for i in 0 ..< count {
			pixels[i * step] = line[i]
		}
	}
	passes_of :: proc(deviation: f64) -> (passes: [3][2]int, some: bool) {
		size := blur_size(deviation)
		half := size / 2
		odd := size & 1 == 1
		return {{half, odd ? half : half - 1}, {odd ? half : half - 1, half}, {half, half}}, size >= 2
	}
	if passes, some := passes_of(min(deviation.x, f64(max(w, h)))); some {
		for p in passes {
			for y in 0 ..< h {
				pass(pixels[y * stride:], w, step, line, p[0], p[1])
			}
		}
	}
	if passes, some := passes_of(min(deviation.y, f64(max(w, h)))); some {
		for p in passes {
			for x in 0 ..< w {
				pass(pixels[x * step:], h, stride, line, p[0], p[1])
			}
		}
	}
}

Shadow :: struct {
	dx, dy, blur: f64,
	color:        [4]f64,
}

shadow_of :: proc(s: ^Svg, m: Matrix, id: xml.Element_ID) -> (shadow: Shadow, has: bool) {
	filter := referred(s, id, "filter") or_return
	for value in s.doc.elements[filter].value {
		part, is_element := value.(xml.Element_ID)
		if !is_element || s.doc.elements[part].ident != "feDropShadow" {
			continue
		}
		flood, _ := attr(s, part, "flood-color")
		rgba, _ := color_of(flood)
		dx, dy := attr_number(s, part, "dx", 0), attr_number(s, part, "dy", 0)
		shadow = {
			dx    = dx * m.a + dy * m.c,
			dy    = dx * m.b + dy * m.d,
			blur  = attr_number(s, part, "stdDeviation", 0) * math.sqrt(abs(determinant(m))),
			color = {rgba.r, rgba.g, rgba.b, rgba.a * attr_number(s, part, "flood-opacity", 1)},
		}
		has = true
	}
	return
}
