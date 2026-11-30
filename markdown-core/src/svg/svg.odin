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
//
// This file reads a drawing and finds its values at a time, with no
// type of a platform. `draw_darwin.odin` draws it with CoreGraphics.
package svg

import "core:encoding/xml"
import "core:fmt"
import "core:math"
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

// A transform: x' = a x + c y + tx, y' = b x + d y + ty.
Matrix :: struct {
	a, b, c, d, tx, ty: f64,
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
					// The path of a clip is made with no transform of
					// its shapes.
					if _, moved := attr(s, child, "transform"); moved {
						unknown(s, "a shape of a clip path with a transform")
					}
				case:
					unknown(s, "a clip path with more than shapes")
				}
			}
		}
	}
	// A gradient with no units has them as parts of the shape, which
	// the code does not draw.
	if el.ident == "linearGradient" || el.ident == "radialGradient" {
		if _, has_units := attr(s, id, "gradientUnits"); !has_units {
			unknown(s, "a gradient in parts of its shape")
		}
	}
	// A mask in a mask can be the same mask again, with no end.
	if masked {
		if _, has_mask := attr(s, id, "mask"); has_mask {
			unknown(s, "a mask in a mask")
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
	platform_open(s)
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
	check(s, 0, false)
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

