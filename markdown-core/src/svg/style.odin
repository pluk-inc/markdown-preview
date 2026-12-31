// The look of each element of a drawing, as CSS finds it: what its
// attributes say, what its `style` attribute says (a declaration there
// wins over an attribute), and what it takes from the element it is in.
// Custom properties (`--name: value`) go down the tree, and a value
// with `var(--name, fallback)` in it gets the value of that property.
// The drawings of diagrams give each color so (`fill="var(--_s)"`).
//
// `open` finds the look of each element one time (`cascade`): nothing
// of it changes with the time of an animation. No type of a platform.
package svg

import "core:encoding/xml"
import "core:fmt"
import "core:math"
import "core:strconv"
import "core:strings"

Paint_Kind :: enum u8 {
	None,
	Color,
	// A gradient: `Paint.server`.
	Server,
}

// What fills or strokes a shape.
Paint :: struct {
	kind:    Paint_Kind,
	rgba:    [4]f64,
	server:  xml.Element_ID,
	// `currentColor`: an element in it takes the word, not the color,
	// and `rgba` is the color of each element (`cascade`).
	current: bool,
}

Anchor :: enum u8 {
	Start,
	Middle,
	End,
}

Cap :: enum u8 {
	Butt,
	Round,
	Square,
}

Join :: enum u8 {
	Miter,
	Round,
	Bevel,
}

// The look of one element.
Style :: struct {
	// What the elements in it take from it.
	fill, stroke:                     Paint,
	fill_opacity, stroke_opacity:     f64,
	stroke_width, dash_offset, miter: f64,
	// The lengths of the dashes and the gaps of a stroke; none for a line
	// with no gaps.
	dashes:                           []f64,
	even_odd, clip_even_odd:          bool,
	cap:                              Cap,
	join:                             Join,
	// The color of `currentColor`.
	color:                            [4]f64,
	font_size:                        f64,
	weight:                           int,
	italic:                           bool,
	// The families of the font as the file says them, one after the other.
	family:                           string,
	anchor:                           Anchor,
	underline:                        bool,
	// `xml:space="preserve"`: each space of a text shows.
	preserve:                         bool,
	// How far its text is above the line of the text (`baseline-shift`,
	// with the one of the tspan it is in): `shift`, and `shift_height`
	// times the height of the font over its size (the platform knows the
	// font), which is how far "sub" and "super" move a text.
	shift, shift_height:              f64,
	// What it does not give to the elements in it.
	// The corners of a rectangle, when the style says them.
	rx, ry:                           f64,
	has_rx, has_ry:                   bool,
	opacity:                          f64,
	has_opacity:                      bool,
	hidden:                           bool,
	// The style says `display` (then `hidden` is what it says): a
	// declaration of the style wins over the attribute (`hidden_now`).
	display_in_style:                 bool,
	// The color of a `<stop>` of a gradient, its var() read in the
	// custom properties of the elements that it is in.
	stop_color:                       [4]f64,
}

// The look of the root before the file says anything. The font of a
// drawing with no font is the one that a browser gives it: serif.
@(rodata)
initial_style := Style {
	fill           = {kind = .Color, rgba = {0, 0, 0, 1}},
	fill_opacity   = 1,
	stroke_opacity = 1,
	stroke_width   = 1,
	miter          = 4,
	color          = {0, 0, 0, 1},
	font_size      = 16,
	weight         = 400,
	family         = "serif",
	opacity        = 1,
}

// One `name: value` of a `style` attribute.
Declaration :: struct {
	name, value: string,
}

// The declarations of the text of a `style` attribute, in their order.
declarations :: proc(text: string, out: ^[dynamic]Declaration) {
	rest := text
	for len(rest) > 0 {
		end := len(rest)
		level := 0
		scan: for i in 0 ..< len(rest) {
			switch rest[i] {
			case '(':
				level += 1
			case ')':
				level -= 1
			case ';':
				if level <= 0 {
					end = i
					break scan
				}
			}
		}
		part := rest[:end]
		rest = end < len(rest) ? rest[end + 1:] : ""
		colon := strings.index_byte(part, ':')
		if colon < 0 {
			continue
		}
		name := strings.trim_space(part[:colon])
		value := strings.trim_space(part[colon + 1:])
		value = strings.trim_space(strings.trim_suffix(value, "!important"))
		if name != "" {
			append(out, Declaration{name, value})
		}
	}
}

// The custom properties of an element and of the ones it is in: one for
// each declaration, the nearest first, and the last one of an element
// before its earlier ones. A value is made the first time that a value
// needs it (`var_value`): a property that no value uses costs nothing.
Vars :: struct {
	parent: ^Vars,
	name:   string,
	// The value as the declaration says it, and with each var() in it
	// replaced (`state` is `.Done`).
	raw:    string,
	value:  string,
	// What a var() in it reads: all of the properties of its element,
	// also the ones that it declares later (nil: this one and the ones
	// before it).
	scope:  ^Vars,
	state:  Var_State,
}

Var_State :: enum u8 {
	Raw,
	// Its value is being made: a var() that comes to it again is a loop.
	Making,
	Done,
	// A loop, or a var() with no value: a var() of it takes its fallback.
	Invalid,
}

// How many bytes the var() of a drawing can add in all, and how deep one
// can be in another (a fallback, or a property that another reads): a
// value of a few bytes that doubles at each step would be gigabytes. A
// drawing over them is refused (`Svg.expansion`). The drawings of the
// diagrams add less than a kilobyte (the oracle cases of the flowchart).
EXPANSION_MOST :: 16 * 1024 * 1024
EXPANSION_DEPTH :: 32

lookup :: proc(vars: ^Vars, name: string) -> ^Vars {
	for v := vars; v != nil; v = v.parent {
		if v.name == name {
			return v
		}
	}
	return nil
}

// The value of a custom property, made the first time. `loop` is the
// property where a loop starts when this one is in it: as in CSS, all of
// the properties of a loop are invalid, also one with a fallback that
// would end it, so no var() on the way back takes its fallback until the
// start of the loop is out.
var_value :: proc(v: ^Vars, left: ^int, depth: int) -> (value: string, ok: bool, loop: ^Vars) {
	switch v.state {
	case .Done:
		return v.value, true, nil
	case .Making:
		return "", false, v
	case .Invalid:
		return "", false, nil
	case .Raw:
	}
	v.state = .Making
	value, ok, loop = resolve_in(v.raw, v.scope != nil ? v.scope : v, left, depth + 1)
	v.value, v.state = value, ok ? .Done : .Invalid
	if loop == v {
		loop = nil
	}
	return
}

// The text of a value with each `var(--name, fallback)` in it replaced
// by the value of the property, or by its fallback (which can have a
// `var()` too). False for a `var()` with neither. `left` is what the
// var() can still add (`EXPANSION_MOST`): it is less than 0 after a
// value that would be larger or deeper, and the value is false then.
resolve :: proc(text: string, vars: ^Vars, left: ^int) -> (value: string, ok: bool) {
	value, ok, _ = resolve_in(text, vars, left, 0)
	return
}

// `resolve`, and the start of the loop that a property on the way is in
// (`var_value`).
resolve_in :: proc(text: string, vars: ^Vars, left: ^int, depth: int) -> (value: string, ok: bool, loop: ^Vars) {
	if strings.index(text, "var(") < 0 {
		return text, true, nil
	}
	if left^ < 0 {
		return "", false, nil
	}
	if depth > EXPANSION_DEPTH {
		left^ = -1
		return "", false, nil
	}
	out := strings.builder_make(context.temp_allocator)
	rest := text
	for {
		at := strings.index(rest, "var(")
		if at < 0 {
			strings.write_string(&out, rest)
			break
		}
		strings.write_string(&out, rest[:at])
		level, close, comma := 0, -1, -1
		scan: for i in at + 4 ..< len(rest) {
			switch rest[i] {
			case '(':
				level += 1
			case ')':
				if level == 0 {
					close = i
					break scan
				}
				level -= 1
			case ',':
				if level == 0 && comma < 0 {
					comma = i
				}
			}
		}
		if close < 0 {
			return "", false, nil
		}
		name := strings.trim_space(rest[at + 4:comma >= 0 ? comma : close])
		added: string
		found := false
		if v := lookup(vars, name); v != nil {
			added, found, loop = var_value(v, left, depth)
			if loop != nil {
				return "", false, loop
			}
		}
		if !found {
			if comma < 0 || left^ < 0 {
				return "", false, nil
			}
			added, found, loop = resolve_in(strings.trim_space(rest[comma + 1:close]), vars, left, depth + 1)
			if !found {
				return "", false, loop
			}
		}
		left^ -= len(added)
		if left^ < 0 {
			return "", false, nil
		}
		strings.write_string(&out, added)
		rest = rest[close + 1:]
	}
	return strings.to_string(out), true, nil
}

// How deep a `color-mix()` can be in another, and how many bytes all of
// the colors of one color can read together (each level reads its text
// again). A color over either is no color, and `open` refuses the
// drawing: a value that var() made large (`EXPANSION_MOST`) or a deep
// mix must not take the stack or time that grows with its depth.
COLOR_DEPTH :: 16
COLOR_WORK_MOST :: 64 * 1024

// A color of CSS: "#rgb", "#rgba", "#rrggbb", "#rrggbbaa", `rgb()` and
// `rgba()`, a name, "transparent", and `color-mix(in srgb, …)`. Red,
// green, blue, and alpha from 0 to 1, not multiplied by the alpha.
color_of :: proc(text: string) -> (rgba: [4]f64, ok: bool) {
	left := COLOR_WORK_MOST
	return color_in(text, &left, 0)
}

// `color_of`, with what the colors can still read (`left`, shared by all
// of the levels) and the depth of the mix.
@(private)
color_in :: proc(text: string, left: ^int, depth: int) -> (rgba: [4]f64, ok: bool) {
	left^ -= len(text)
	if left^ < 0 || depth > COLOR_DEPTH {
		return
	}
	t := strings.trim_space(text)
	if len(t) > 1 && t[0] == '#' {
		value, parsed := strconv.parse_u64_of_base(t[1:], 16)
		if !parsed {
			return
		}
		switch len(t) - 1 {
		case 3, 4:
			if len(t) == 4 {
				value = value << 4 | 15
			}
			return {f64(value >> 12 & 15) / 15, f64(value >> 8 & 15) / 15, f64(value >> 4 & 15) / 15, f64(value & 15) / 15}, true
		case 6, 8:
			if len(t) == 7 {
				value = value << 8 | 255
			}
			return {f64(value >> 24 & 255) / 255, f64(value >> 16 & 255) / 255, f64(value >> 8 & 255) / 255, f64(value & 255) / 255}, true
		}
		return
	}
	lower := strings.to_lower(t, context.temp_allocator)
	if strings.has_prefix(lower, "rgb(") || strings.has_prefix(lower, "rgba(") {
		if !strings.has_suffix(lower, ")") {
			return
		}
		inner := lower[strings.index_byte(lower, '(') + 1:len(lower) - 1]
		parts: [4]string
		n := 0
		for part in strings.fields_iterator(&inner) {
			for piece in strings.split(part, ",", context.temp_allocator) {
				if piece == "" || piece == "/" {
					continue
				}
				if n == 4 {
					return
				}
				parts[n] = piece
				n += 1
			}
		}
		if n < 3 {
			return
		}
		rgba = {0, 0, 0, 1}
		for i in 0 ..< n {
			p := strings.trim_prefix(parts[i], "/")
			percent := strings.has_suffix(p, "%")
			value := strconv.parse_f64(strings.trim_suffix(p, "%")) or_return
			if percent {
				value /= 100
			} else if i < 3 {
				value /= 255
			}
			rgba[i] = clamp(value, 0, 1)
		}
		return rgba, true
	}
	if strings.has_prefix(lower, "color-mix(") && strings.has_suffix(lower, ")") {
		return color_mix(lower[len("color-mix("):len(lower) - 1], left, depth)
	}
	if lower == "transparent" {
		return {0, 0, 0, 0}, true
	}
	for named in named_colors {
		if named.name == lower {
			return {f64(named.hex >> 16 & 255) / 255, f64(named.hex >> 8 & 255) / 255, f64(named.hex & 255) / 255, 1}, true
		}
	}
	return
}

// `color-mix(in srgb, A p%, B q%)`: the two colors with their alpha, in
// parts that a missing percent makes up to 100.
@(private)
color_mix :: proc(inner: string, left: ^int, depth: int) -> (rgba: [4]f64, ok: bool) {
	args: [3]string
	n, level, start := 0, 0, 0
	for i in 0 ..= len(inner) {
		if i < len(inner) {
			switch inner[i] {
			case '(':
				level += 1
				continue
			case ')':
				level -= 1
				continue
			case ',':
				if level != 0 {
					continue
				}
			case:
				continue
			}
		}
		if n == 3 {
			return
		}
		args[n] = strings.trim_space(inner[start:i])
		n += 1
		start = i + 1
	}
	if n != 3 || args[0] != "in srgb" {
		return
	}
	color_and_part :: proc(text: string, left: ^int, depth: int) -> (rgba: [4]f64, part: f64, has_part: bool, ok: bool) {
		// The percent is the last word, when it ends with "%".
		t := text
		if space := strings.last_index_byte(t, ' '); space >= 0 && strings.has_suffix(t, "%") {
			value := strconv.parse_f64(t[space + 1:len(t) - 1]) or_return
			part, has_part = value / 100, true
			t = strings.trim_space(t[:space])
		}
		rgba = color_in(t, left, depth + 1) or_return
		return rgba, part, has_part, true
	}
	a, p, has_p := color_and_part(args[1], left, depth) or_return
	b, q, has_q := color_and_part(args[2], left, depth) or_return
	if !has_p && !has_q {
		p, q = 0.5, 0.5
	} else if !has_q {
		q = 1 - p
	} else if !has_p {
		p = 1 - q
	}
	if p + q <= 0 {
		return
	}
	// Parts that sum to less than 100% leave the rest transparent: the
	// alpha of the mix is multiplied by their sum (CSS Color 5).
	sum := p + q
	p, q = p / sum, q / sum
	alpha := a.a * p + b.a * q
	if alpha <= 0 {
		return {0, 0, 0, 0}, true
	}
	for i in 0 ..< 3 {
		rgba[i] = (a[i] * a.a * p + b[i] * b.a * q) / alpha
	}
	rgba.a = alpha * min(sum, 1)
	return rgba, true
}

// The id in "url(#id)", also with quotes and spaces around the address
// (`url('#id')`, `url( "#id" )`).
url_of :: proc(text: string) -> (string, bool) {
	t := strings.trim_space(text)
	if !strings.has_prefix(t, "url(") || !strings.has_suffix(t, ")") {
		return "", false
	}
	inner := strings.trim_space(t[4:len(t) - 1])
	if len(inner) >= 2 && (inner[0] == '"' || inner[0] == '\'') && inner[len(inner) - 1] == inner[0] {
		inner = strings.trim_space(inner[1:len(inner) - 1])
	}
	if !strings.has_prefix(inner, "#") {
		return "", false
	}
	return inner[1:], true
}

// A paint: "none", a color, `currentColor`, or a gradient of the file,
// with a fallback after it (`url(#id) #f58518`) that is the paint when
// the file has no gradient of that id. The keywords are in any case, as
// in CSS.
paint_of :: proc(s: ^Svg, text: string, current: [4]f64) -> (paint: Paint, ok: bool) {
	t := strings.trim_space(text)
	if strings.has_prefix(t, "url(") {
		if close := strings.index_byte(t, ')'); close >= 0 && close < len(t) - 1 {
			fallback := strings.trim_space(t[close + 1:])
			if strings.has_prefix(fallback, "url(") {
				return
			}
			if name, is_url := url_of(t[:close + 1]); is_url {
				if id, has := s.ids[name]; has {
					ident := s.doc.elements[id].ident
					if ident == "linearGradient" || ident == "radialGradient" {
						return {kind = .Server, server = id}, true
					}
				}
			}
			return paint_of(s, fallback, current)
		}
	}
	if strings.equal_fold(t, "none") {
		return {}, true
	}
	if strings.equal_fold(t, "currentcolor") {
		return {kind = .Color, rgba = current, current = true}, true
	}
	if name, is_url := url_of(t); is_url {
		id := s.ids[name] or_return
		ident := s.doc.elements[id].ident
		if ident != "linearGradient" && ident != "radialGradient" {
			return
		}
		return {kind = .Server, server = id}, true
	}
	rgba := color_of(t) or_return
	return {kind = .Color, rgba = rgba}, true
}

// A length in the units of the drawing: a number, or one with "px",
// "pt", or "em" (of the size of the font), or `min()` or `max()` of
// lengths (`rx:min(var(--_r),0.5px)`).
length_of :: proc(text: string, font_size: f64) -> (f64, bool) {
	return length_in(text, font_size, 0)
}

// How deep a `min()` or `max()` can be in another.
LENGTH_DEPTH :: 16

@(private)
length_in :: proc(text: string, font_size: f64, depth: int) -> (f64, bool) {
	t := strings.trim_space(text)
	if (strings.has_prefix(t, "min(") || strings.has_prefix(t, "max(")) && strings.has_suffix(t, ")") {
		if depth >= LENGTH_DEPTH {
			return 0, false
		}
		is_min := t[1] == 'i'
		inner := t[4:len(t) - 1]
		result: f64
		count, level, start := 0, 0, 0
		for i in 0 ..= len(inner) {
			if i < len(inner) {
				switch inner[i] {
				case '(':
					level += 1
					continue
				case ')':
					level -= 1
					if level < 0 {
						return 0, false
					}
					continue
				case ',':
					if level != 0 {
						continue
					}
				case:
					continue
				}
			}
			value, ok := length_in(inner[start:i], font_size, depth + 1)
			if !ok {
				return 0, false
			}
			result = count == 0 ? value : is_min ? min(result, value) : max(result, value)
			count += 1
			start = i + 1
		}
		return result, count > 0 && level == 0
	}
	scale := 1.0
	switch {
	case strings.has_suffix(t, "px"):
		t = t[:len(t) - 2]
	case strings.has_suffix(t, "pt"):
		t, scale = t[:len(t) - 2], 4.0 / 3
	case strings.has_suffix(t, "em"):
		t, scale = t[:len(t) - 2], font_size
	}
	value, ok := strconv.parse_f64(strings.trim_space(t))
	return value * scale, ok && !math.is_nan(value) && !math.is_inf(value)
}

// The size of a font, from the size of the one it is in.
font_size_of :: proc(text: string, parent: f64) -> (f64, bool) {
	t := strings.trim_space(text)
	switch t {
	case "smaller":
		return parent / 1.2, true
	case "larger":
		return parent * 1.2, true
	case "xx-small":
		return 9, true
	case "x-small":
		return 10, true
	case "small":
		return 13, true
	case "medium":
		return 16, true
	case "large":
		return 18, true
	case "x-large":
		return 24, true
	case "xx-large":
		return 32, true
	}
	if strings.has_suffix(t, "%") {
		value, ok := strconv.parse_f64(t[:len(t) - 1])
		return parent * value / 100, ok && value >= 0
	}
	value, ok := length_of(t, parent)
	return value, ok && value >= 0
}

font_weight_of :: proc(text: string, parent: int) -> (int, bool) {
	switch strings.trim_space(text) {
	case "normal":
		return 400, true
	case "bold":
		return 700, true
	case "bolder":
		return parent < 400 ? 400 : parent < 600 ? 700 : 900, true
	case "lighter":
		return parent < 600 ? 100 : parent < 800 ? 400 : 700, true
	}
	value, ok := strconv.parse_int(strings.trim_space(text))
	return value, ok && value >= 1 && value <= 1000
}

// The parts of the `font` shorthand: "[style] [weight] size[/line] family".
// A part that it does not say is "".
@(private)
font_parts :: proc(text: string) -> (style, weight, size, family: string, ok: bool) {
	rest := strings.trim_space(text)
	for len(rest) > 0 {
		end := strings.index_any(rest, " \t")
		word := end < 0 ? rest : rest[:end]
		after := end < 0 ? "" : strings.trim_space(rest[end:])
		switch word {
		case "normal", "small-caps":
		case "italic", "oblique":
			style = word
		case "bold", "bolder", "lighter":
			weight = word
		case:
			if word[0] >= '1' && word[0] <= '9' && len(word) == 3 && strings.has_suffix(word, "00") {
				weight = word
			} else if (word[0] >= '0' && word[0] <= '9') || word[0] == '.' || strings.has_suffix(word, "small") || strings.has_suffix(word, "large") || word == "medium" || word == "smaller" || word == "larger" {
				size = word
				if slash := strings.index_byte(size, '/'); slash >= 0 {
					size = size[:slash]
				} else if strings.has_prefix(after, "/") {
					// "16px / 1.5 family": the height of a line goes.
					after = strings.trim_space(after[1:])
					space := strings.index_any(after, " \t")
					after = space < 0 ? "" : strings.trim_space(after[space:])
				}
				family = after
				return style, weight, size, family, family != ""
			} else {
				return
			}
		}
		rest = after
	}
	return
}

// The look of each element: `Svg.styles`. What the file says that the
// code cannot read is noted (`unknown`).
cascade :: proc(s: ^Svg, id: xml.Element_ID, parent: ^Style, parent_vars: ^Vars) {
	el := &s.doc.elements[id]
	if el.kind != .Element {
		return
	}
	style := &s.styles[id]
	style^ = parent^
	style.rx, style.ry, style.has_rx, style.has_ry = 0, 0, false, false
	style.opacity, style.has_opacity, style.hidden, style.display_in_style = 1, false, false, false
	vars := parent_vars
	defer for value in el.value {
		if child, is_element := value.(xml.Element_ID); is_element {
			cascade(s, child, style, vars)
		}
	}
	switch el.ident {
	case "svg", "g", "a", "path", "rect", "circle", "ellipse", "line", "polyline", "polygon", "text", "tspan", "image", "defs", "mask", "clipPath":
	case "stop":
		style.stop_color = {0, 0, 0, 1}
		if text, has := attr(s, id, "stop-color"); has {
			value, resolved := resolve(text, vars, &s.expansion)
			rgba, is_color := color_of(value)
			if !resolved || !is_color {
				unknown(s, fmt.tprintf("the color %s", text))
			}
			style.stop_color = rgba
		}
		return
	case:
		// The elements that are no shape (a gradient, an animation) use
		// their attributes in their own way.
		return
	}
	decls: [dynamic]Declaration
	decls.allocator = context.temp_allocator
	if text, has := attr(s, id, "style"); has {
		declarations(text, &decls)
	}
	// The custom properties: all of the element's first, then their
	// values, when a value needs them. A var() in one reads the others
	// of the element, also a later one.
	own := make([dynamic]^Vars, context.temp_allocator)
	for d in decls {
		if !strings.has_prefix(d.name, "--") {
			continue
		}
		node := new(Vars, context.temp_allocator)
		node.parent, node.name, node.raw = vars, d.name, d.value
		vars = node
		append(&own, node)
	}
	for node in own {
		node.scope = vars
	}
	// A declaration that is no valid CSS for its property is left out, as
	// CSS does when it reads the style: an earlier one or the attribute
	// says the property then. Not one with a var(): its value is known
	// only now, and the code below reads it.
	{
		kept := make([dynamic]Declaration, 0, len(decls), context.temp_allocator)
		for d in decls {
			if strings.has_prefix(d.name, "--") || strings.contains(d.value, "var(") || valid_declaration(d.name, strings.trim_space(d.value)) {
				append(&kept, d)
			}
		}
		decls = kept
	}
	// Where the element says a property: in its style (the last one wins)
	// or in an attribute. `at` is 0 for an attribute and more for a place
	// in the style, -1 for no place.
	find :: proc(s: ^Svg, id: xml.Element_ID, decls: []Declaration, name: string) -> (value: string, at: int) {
		#reverse for d, i in decls {
			if d.name == name {
				return d.value, i + 1
			}
		}
		if text, has := attr(s, id, name); has {
			return text, 0
		}
		return "", -1
	}
	get :: proc(s: ^Svg, id: xml.Element_ID, decls: []Declaration, vars: ^Vars, name: string) -> (value: string, ok: bool) {
		text, at := find(s, id, decls, name)
		if at < 0 {
			return
		}
		value, ok = resolve(text, vars, &s.expansion)
		if !ok {
			unknown(s, fmt.tprintf("a var() with no value in %s", name))
			return
		}
		value = strings.trim_space(value)
		return value, value != "inherit"
	}
	bad :: proc(s: ^Svg, name, value: string) {
		unknown(s, fmt.tprintf("%s %s", name, value))
	}
	known_properties :: [?]string {
		"fill", "stroke", "stroke-width", "stroke-dasharray", "stroke-dashoffset", "stroke-linecap", "stroke-linejoin",
		"stroke-miterlimit", "fill-opacity", "stroke-opacity", "opacity", "color", "font", "font-size", "font-family",
		"font-weight", "font-style", "text-anchor", "text-decoration", "baseline-shift", "display", "rx", "ry",
		"max-width", "height", "width", "letter-spacing", "word-spacing", "text-transform", "direction", "mask-type",
		"fill-rule", "clip-rule",
	}
	for d in decls {
		if strings.has_prefix(d.name, "--") {
			continue
		}
		has := false
		for name in known_properties {
			has ||= name == d.name
		}
		if !has {
			unknown(s, fmt.tprintf("the style %s", d.name))
		}
		// What only places the drawing on a page, or what says what is
		// there anyway.
		value, _ := resolve(d.value, vars, &s.expansion)
		switch d.name {
		case "letter-spacing", "word-spacing":
			if value != "normal" && value != "0" {
				bad(s, d.name, value)
			}
		case "text-transform":
			if value != "none" {
				bad(s, d.name, value)
			}
		case "direction":
			if value != "ltr" {
				bad(s, d.name, value)
			}
		case "height", "width":
			if value != "auto" && id != 0 {
				bad(s, d.name, value)
			}
		}
	}

	if value, ok := get(s, id, decls[:], vars, "color"); ok {
		if strings.equal_fold(value, "currentcolor") {
		} else if rgba, is_color := color_of(value); is_color {
			style.color = rgba
		} else {
			bad(s, "color", value)
		}
	}

	// The font: the `font` shorthand says each of its parts, and the one
	// of the two that comes later wins.
	shorthand_style, shorthand_weight, shorthand_size, shorthand_family: string
	_, shorthand_at := find(s, id, decls[:], "font")
	if shorthand_at >= 0 {
		text, _ := get(s, id, decls[:], vars, "font")
		parts_ok: bool
		shorthand_style, shorthand_weight, shorthand_size, shorthand_family, parts_ok = font_parts(text)
		if !parts_ok {
			bad(s, "font", text)
			shorthand_at = -1
		}
		if shorthand_style == "" {
			shorthand_style = "normal"
		}
		if shorthand_weight == "" {
			shorthand_weight = "normal"
		}
	}
	font_value :: proc(s: ^Svg, id: xml.Element_ID, decls: []Declaration, vars: ^Vars, name, shorthand: string, shorthand_at: int) -> (string, bool) {
		if _, at := find(s, id, decls, name); shorthand_at >= 0 && shorthand_at > at {
			return shorthand, true
		}
		return get(s, id, decls, vars, name)
	}
	if value, ok := font_value(s, id, decls[:], vars, "font-size", shorthand_size, shorthand_at); ok {
		if size, is_size := font_size_of(value, parent.font_size); is_size {
			style.font_size = size
		} else {
			bad(s, "font-size", value)
		}
	}
	if value, ok := font_value(s, id, decls[:], vars, "font-weight", shorthand_weight, shorthand_at); ok {
		if weight, is_weight := font_weight_of(value, parent.weight); is_weight {
			style.weight = weight
		} else {
			bad(s, "font-weight", value)
		}
	}
	if value, ok := font_value(s, id, decls[:], vars, "font-style", shorthand_style, shorthand_at); ok {
		switch value {
		case "normal":
			style.italic = false
		case "italic", "oblique":
			style.italic = true
		case:
			bad(s, "font-style", value)
		}
	}
	if value, ok := font_value(s, id, decls[:], vars, "font-family", shorthand_family, shorthand_at); ok {
		style.family = strings.clone(value, s.allocator)
	}

	if value, ok := get(s, id, decls[:], vars, "fill"); ok {
		if paint, is_paint := paint_of(s, value, style.color); is_paint {
			style.fill = paint
		} else {
			unknown(s, fmt.tprintf("the color %s", value))
		}
	}
	if value, ok := get(s, id, decls[:], vars, "stroke"); ok {
		if paint, is_paint := paint_of(s, value, style.color); is_paint {
			style.stroke = paint
		} else {
			unknown(s, fmt.tprintf("the color %s", value))
		}
	}
	// `currentColor`, said here or by an element that this one is in,
	// is the color of this element.
	if style.fill.current {
		style.fill.rgba = style.color
	}
	if style.stroke.current {
		style.stroke.rgba = style.color
	}
	opacity_of :: proc(text: string) -> (f64, bool) {
		t := strings.trim_space(text)
		percent := strings.has_suffix(t, "%")
		value, ok := strconv.parse_f64(strings.trim_suffix(t, "%"))
		if percent {
			value /= 100
		}
		return clamp(value, 0, 1), ok
	}
	if value, ok := get(s, id, decls[:], vars, "fill-opacity"); ok {
		style.fill_opacity = opacity_of(value) or_else 1
	}
	if value, ok := get(s, id, decls[:], vars, "stroke-opacity"); ok {
		style.stroke_opacity = opacity_of(value) or_else 1
	}
	// An opacity in an attribute can move (`live`); only one of the style
	// is read here.
	if text, at := find(s, id, decls[:], "opacity"); at > 0 {
		value, _ := resolve(text, vars, &s.expansion)
		if opacity, ok := opacity_of(value); ok {
			style.opacity, style.has_opacity = opacity, true
		} else {
			bad(s, "opacity", value)
		}
	}
	if value, ok := get(s, id, decls[:], vars, "stroke-width"); ok {
		if width, is_length := length_of(value, style.font_size); is_length && width >= 0 {
			style.stroke_width = width
		} else {
			bad(s, "stroke-width", value)
		}
	}
	if value, ok := get(s, id, decls[:], vars, "stroke-dasharray"); ok {
		style.dashes = nil
		if value != "none" {
			lengths: [dynamic]f64
			lengths.allocator = s.allocator
			sum := 0.0
			words := value
			for word in strings.fields_iterator(&words) {
				for piece in strings.split(word, ",", context.temp_allocator) {
					if piece == "" {
						continue
					}
					dash, is_length := length_of(piece, style.font_size)
					if !is_length || dash < 0 {
						bad(s, "stroke-dasharray", value)
						break
					}
					append(&lengths, dash)
					sum += dash
				}
			}
			// An odd list is said two times.
			if count := len(lengths); count % 2 == 1 {
				for i in 0 ..< count {
					append(&lengths, lengths[i])
				}
			}
			if sum > 0 {
				style.dashes = lengths[:]
			}
		}
	}
	if value, ok := get(s, id, decls[:], vars, "stroke-dashoffset"); ok {
		if offset, is_length := length_of(value, style.font_size); is_length {
			style.dash_offset = offset
		} else {
			bad(s, "stroke-dashoffset", value)
		}
	}
	rules := [2]struct {
		name:     string,
		even_odd: ^bool,
	}{{"fill-rule", &style.even_odd}, {"clip-rule", &style.clip_even_odd}}
	for rule in rules {
		if value, ok := get(s, id, decls[:], vars, rule.name); ok {
			switch value {
			case "nonzero":
				rule.even_odd^ = false
			case "evenodd":
				rule.even_odd^ = true
			case:
				bad(s, rule.name, value)
			}
		}
	}
	if value, ok := get(s, id, decls[:], vars, "stroke-linecap"); ok {
		switch value {
		case "butt":
			style.cap = .Butt
		case "round":
			style.cap = .Round
		case "square":
			style.cap = .Square
		case:
			bad(s, "stroke-linecap", value)
		}
	}
	if value, ok := get(s, id, decls[:], vars, "stroke-linejoin"); ok {
		switch value {
		case "miter":
			style.join = .Miter
		case "round":
			style.join = .Round
		case "bevel":
			style.join = .Bevel
		case:
			bad(s, "stroke-linejoin", value)
		}
	}
	if value, ok := get(s, id, decls[:], vars, "stroke-miterlimit"); ok {
		if limit, is_number := strconv.parse_f64(value); is_number && limit >= 1 {
			style.miter = limit
		} else {
			bad(s, "stroke-miterlimit", value)
		}
	}
	if value, ok := get(s, id, decls[:], vars, "text-anchor"); ok {
		switch value {
		case "start":
			style.anchor = .Start
		case "middle":
			style.anchor = .Middle
		case "end":
			style.anchor = .End
		case:
			bad(s, "text-anchor", value)
		}
	}
	if value, ok := get(s, id, decls[:], vars, "text-decoration"); ok {
		switch value {
		case "none":
			style.underline = false
		case "underline":
			style.underline = true
		case:
			bad(s, "text-decoration", value)
		}
	}
	if value, ok := get(s, id, decls[:], vars, "baseline-shift"); ok {
		// As the engines of browsers move it: by half of the height of
		// its font, from the top of its letters to the bottom.
		switch value {
		case "baseline":
		case "sub":
			style.shift_height -= style.font_size / 2
		case "super":
			style.shift_height += style.font_size / 2
		case:
			if strings.has_suffix(value, "%") {
				percent, is_number := strconv.parse_f64(value[:len(value) - 1])
				style.shift += percent / 100 * style.font_size
				if !is_number {
					bad(s, "baseline-shift", value)
				}
			} else if shift, is_length := length_of(value, style.font_size); is_length {
				style.shift += shift
			} else {
				bad(s, "baseline-shift", value)
			}
		}
	}
	if text, has := attr(s, id, "xml:space"); has {
		style.preserve = text == "preserve"
	}
	if text, at := find(s, id, decls[:], "display"); at > 0 {
		value, _ := resolve(text, vars, &s.expansion)
		style.hidden = value == "none"
		style.display_in_style = true
	}
	// The corners of a rectangle: what a style says, or an attribute with
	// a var(). A plain attribute is read when the shape is drawn, because
	// an animation can move it. In a style a length needs its unit: CSS
	// drops "rx:10", and an earlier declaration counts.
	corner :: proc(s: ^Svg, id: xml.Element_ID, decls: []Declaration, vars: ^Vars, name: string, font_size: f64) -> (value: f64, has: bool) {
		#reverse for d in decls {
			if d.name != name {
				continue
			}
			resolved, _ := resolve(d.value, vars, &s.expansion)
			resolved = strings.trim_space(resolved)
			if resolved == "auto" {
				return
			}
			if _, is_number := strconv.parse_f64(resolved); is_number && resolved != "0" {
				continue
			}
			value, has = length_of(resolved, font_size)
			if !has {
				unknown(s, fmt.tprintf("%s %s", name, resolved))
			}
			return
		}
		text, has_attribute := attr(s, id, name)
		if !has_attribute || strings.index(text, "var(") < 0 {
			return
		}
		resolved, _ := resolve(text, vars, &s.expansion)
		resolved = strings.trim_space(resolved)
		if resolved == "auto" {
			return
		}
		value, has = length_of(resolved, font_size)
		if !has {
			unknown(s, fmt.tprintf("%s %s", name, resolved))
		}
		return
	}
	style.rx, style.has_rx = corner(s, id, decls[:], vars, "rx", style.font_size)
	style.ry, style.has_ry = corner(s, id, decls[:], vars, "ry", style.font_size)
}

// The value is valid CSS for the property, as far as the code can say:
// a value that is valid but not drawn here (a color function, a unit,
// or a keyword that the code does not read) is valid, so the drawing is
// refused, not drawn wrong. Only a value that a browser drops also is
// not valid. A property that is not checked here is valid. Keywords and
// units are in any case, as in CSS.
@(private)
valid_declaration :: proc(name, text: string) -> bool {
	value := strings.to_lower(text, context.temp_allocator)
	switch value {
	case "inherit", "initial", "unset", "revert", "revert-layer":
		return true
	}
	// A length of CSS has no space in it: "2 px" is not one. One with a
	// unit that `length_of` does not read ("1cm", "2%") is a length.
	length :: proc(text: string) -> bool {
		for function in ([?]string{"min(", "max(", "calc(", "clamp("}) {
			if strings.has_prefix(text, function) {
				return true
			}
		}
		end := css_number_end(text)
		if end == 0 {
			return false
		}
		unit := text[end:]
		if unit == "" || unit == "%" {
			return true
		}
		for known in css_length_units {
			if known == unit {
				return true
			}
		}
		return false
	}
	number :: proc(text: string) -> bool {
		end := css_number_end(text)
		return end > 0 && (text[end:] == "" || text[end:] == "%")
	}
	switch name {
	case "fill", "stroke":
		return valid_paint(value)
	case "color":
		return value == "currentcolor" || valid_color(value)
	case "stroke-width", "stroke-dashoffset":
		return length(value)
	case "stroke-dasharray":
		if value == "none" {
			return true
		}
		count := 0
		words := value
		for word in strings.fields_iterator(&words) {
			for piece in strings.split(word, ",", context.temp_allocator) {
				if piece == "" {
					continue
				}
				if !length(piece) {
					return false
				}
				count += 1
			}
		}
		return count > 0
	case "stroke-miterlimit", "fill-opacity", "stroke-opacity", "opacity":
		return number(value)
	case "stroke-linecap":
		return value == "butt" || value == "round" || value == "square"
	case "stroke-linejoin":
		return value == "miter" || value == "round" || value == "bevel" || value == "miter-clip" || value == "arcs"
	case "fill-rule", "clip-rule":
		return value == "nonzero" || value == "evenodd"
	case "text-anchor":
		return value == "start" || value == "middle" || value == "end"
	}
	return true
}

// Where a number of CSS ends at the start of the text: a sign, digits
// with a point in or before them, and an exponent. 0 for no number.
@(private)
css_number_end :: proc(text: string) -> int {
	digits :: proc(text: string, at: int) -> int {
		i := at
		for i < len(text) && text[i] >= '0' && text[i] <= '9' {
			i += 1
		}
		return i
	}
	i := 0
	if i < len(text) && (text[i] == '+' || text[i] == '-') {
		i += 1
	}
	whole := digits(text, i)
	end := whole
	if whole < len(text) && text[whole] == '.' {
		end = digits(text, whole + 1)
		if end == whole + 1 {
			// "5." has no digit after the point: the number ends before it.
			end = whole
		}
	}
	if end == i {
		return 0
	}
	if end < len(text) && text[end] == 'e' {
		sign := end + 1
		if sign < len(text) && (text[sign] == '+' || text[sign] == '-') {
			sign += 1
		}
		if exponent := digits(text, sign); exponent > sign {
			end = exponent
		}
	}
	return end
}

// The units of a length of CSS, in small letters.
@(private, rodata)
css_length_units := [?]string {
	"px", "pt", "pc", "in", "cm", "mm", "q", "em", "rem", "ex", "rex", "ch", "rch", "cap", "rcap", "ic", "ric", "lh", "rlh",
	"vw", "vh", "vi", "vb", "vmin", "vmax", "svw", "svh", "svi", "svb", "svmin", "svmax", "lvw", "lvh", "lvi", "lvb", "lvmin",
	"lvmax", "dvw", "dvh", "dvi", "dvb", "dvmin", "dvmax", "cqw", "cqh", "cqi", "cqb", "cqmin", "cqmax",
}

// The colors of the system that CSS names, in small letters. The code
// draws none of them.
@(private, rodata)
css_system_colors := [?]string {
	"accentcolor", "accentcolortext", "activetext", "buttonborder", "buttonface", "buttontext", "canvas", "canvastext",
	"field", "fieldtext", "graytext", "highlight", "highlighttext", "linktext", "mark", "marktext", "selecteditem",
	"selecteditemtext", "visitedtext", "activeborder", "activecaption", "appworkspace", "background", "buttonhighlight",
	"buttonshadow", "captiontext", "inactiveborder", "inactivecaption", "inactivecaptiontext", "infobackground", "infotext",
	"menu", "menutext", "scrollbar", "threeddarkshadow", "threedface", "threedhighlight", "threedlightshadow", "threedshadow",
	"window", "windowframe", "windowtext",
}

// The value (in small letters) is a color of CSS: one that `color_of`
// reads, or a color of the system or a function (`hsl(…)`, `oklch(…)`)
// that it does not, which is a color too.
@(private)
valid_color :: proc(value: string) -> bool {
	if _, ok := color_of(value); ok {
		return true
	}
	for name in css_system_colors {
		if name == value {
			return true
		}
	}
	open := strings.index_byte(value, '(')
	if open <= 0 || !strings.has_suffix(value, ")") {
		return false
	}
	for c in value[:open] {
		if !(c >= 'a' && c <= 'z' || c == '-') {
			return false
		}
	}
	level := 0
	for c, i in value[open:] {
		switch c {
		case '(':
			level += 1
		case ')':
			level -= 1
			if level == 0 && open + i != len(value) - 1 {
				return false
			}
		}
	}
	return level == 0
}

// The value (in small letters) is a paint of CSS: "none",
// `currentColor`, a color, or `url(…)` with "none" or a color after it,
// or nothing.
@(private)
valid_paint :: proc(value: string) -> bool {
	if value == "none" || value == "currentcolor" {
		return true
	}
	if strings.has_prefix(value, "url(") {
		close := strings.index_byte(value, ')')
		if close < 0 {
			return false
		}
		fallback := strings.trim_space(value[close + 1:])
		return fallback == "" || fallback == "none" || fallback == "currentcolor" || valid_color(fallback)
	}
	return valid_color(value)
}

// The colors that CSS names.
@(private, rodata)
named_colors := [?]struct {
	name: string,
	hex:  u32,
} {
	{"aliceblue", 0xf0f8ff}, {"antiquewhite", 0xfaebd7}, {"aqua", 0x00ffff}, {"aquamarine", 0x7fffd4},
	{"azure", 0xf0ffff}, {"beige", 0xf5f5dc}, {"bisque", 0xffe4c4}, {"black", 0x000000},
	{"blanchedalmond", 0xffebcd}, {"blue", 0x0000ff}, {"blueviolet", 0x8a2be2}, {"brown", 0xa52a2a},
	{"burlywood", 0xdeb887}, {"cadetblue", 0x5f9ea0}, {"chartreuse", 0x7fff00}, {"chocolate", 0xd2691e},
	{"coral", 0xff7f50}, {"cornflowerblue", 0x6495ed}, {"cornsilk", 0xfff8dc}, {"crimson", 0xdc143c},
	{"cyan", 0x00ffff}, {"darkblue", 0x00008b}, {"darkcyan", 0x008b8b}, {"darkgoldenrod", 0xb8860b},
	{"darkgray", 0xa9a9a9}, {"darkgreen", 0x006400}, {"darkgrey", 0xa9a9a9}, {"darkkhaki", 0xbdb76b},
	{"darkmagenta", 0x8b008b}, {"darkolivegreen", 0x556b2f}, {"darkorange", 0xff8c00}, {"darkorchid", 0x9932cc},
	{"darkred", 0x8b0000}, {"darksalmon", 0xe9967a}, {"darkseagreen", 0x8fbc8f}, {"darkslateblue", 0x483d8b},
	{"darkslategray", 0x2f4f4f}, {"darkslategrey", 0x2f4f4f}, {"darkturquoise", 0x00ced1}, {"darkviolet", 0x9400d3},
	{"deeppink", 0xff1493}, {"deepskyblue", 0x00bfff}, {"dimgray", 0x696969}, {"dimgrey", 0x696969},
	{"dodgerblue", 0x1e90ff}, {"firebrick", 0xb22222}, {"floralwhite", 0xfffaf0}, {"forestgreen", 0x228b22},
	{"fuchsia", 0xff00ff}, {"gainsboro", 0xdcdcdc}, {"ghostwhite", 0xf8f8ff}, {"gold", 0xffd700},
	{"goldenrod", 0xdaa520}, {"gray", 0x808080}, {"green", 0x008000}, {"greenyellow", 0xadff2f},
	{"grey", 0x808080}, {"honeydew", 0xf0fff0}, {"hotpink", 0xff69b4}, {"indianred", 0xcd5c5c},
	{"indigo", 0x4b0082}, {"ivory", 0xfffff0}, {"khaki", 0xf0e68c}, {"lavender", 0xe6e6fa},
	{"lavenderblush", 0xfff0f5}, {"lawngreen", 0x7cfc00}, {"lemonchiffon", 0xfffacd}, {"lightblue", 0xadd8e6},
	{"lightcoral", 0xf08080}, {"lightcyan", 0xe0ffff}, {"lightgoldenrodyellow", 0xfafad2}, {"lightgray", 0xd3d3d3},
	{"lightgreen", 0x90ee90}, {"lightgrey", 0xd3d3d3}, {"lightpink", 0xffb6c1}, {"lightsalmon", 0xffa07a},
	{"lightseagreen", 0x20b2aa}, {"lightskyblue", 0x87cefa}, {"lightslategray", 0x778899}, {"lightslategrey", 0x778899},
	{"lightsteelblue", 0xb0c4de}, {"lightyellow", 0xffffe0}, {"lime", 0x00ff00}, {"limegreen", 0x32cd32},
	{"linen", 0xfaf0e6}, {"magenta", 0xff00ff}, {"maroon", 0x800000}, {"mediumaquamarine", 0x66cdaa},
	{"mediumblue", 0x0000cd}, {"mediumorchid", 0xba55d3}, {"mediumpurple", 0x9370db}, {"mediumseagreen", 0x3cb371},
	{"mediumslateblue", 0x7b68ee}, {"mediumspringgreen", 0x00fa9a}, {"mediumturquoise", 0x48d1cc}, {"mediumvioletred", 0xc71585},
	{"midnightblue", 0x191970}, {"mintcream", 0xf5fffa}, {"mistyrose", 0xffe4e1}, {"moccasin", 0xffe4b5},
	{"navajowhite", 0xffdead}, {"navy", 0x000080}, {"oldlace", 0xfdf5e6}, {"olive", 0x808000},
	{"olivedrab", 0x6b8e23}, {"orange", 0xffa500}, {"orangered", 0xff4500}, {"orchid", 0xda70d6},
	{"palegoldenrod", 0xeee8aa}, {"palegreen", 0x98fb98}, {"paleturquoise", 0xafeeee}, {"palevioletred", 0xdb7093},
	{"papayawhip", 0xffefd5}, {"peachpuff", 0xffdab9}, {"peru", 0xcd853f}, {"pink", 0xffc0cb},
	{"plum", 0xdda0dd}, {"powderblue", 0xb0e0e6}, {"purple", 0x800080}, {"rebeccapurple", 0x663399},
	{"red", 0xff0000}, {"rosybrown", 0xbc8f8f}, {"royalblue", 0x4169e1}, {"saddlebrown", 0x8b4513},
	{"salmon", 0xfa8072}, {"sandybrown", 0xf4a460}, {"seagreen", 0x2e8b57}, {"seashell", 0xfff5ee},
	{"sienna", 0xa0522d}, {"silver", 0xc0c0c0}, {"skyblue", 0x87ceeb}, {"slateblue", 0x6a5acd},
	{"slategray", 0x708090}, {"slategrey", 0x708090}, {"snow", 0xfffafa}, {"springgreen", 0x00ff7f},
	{"steelblue", 0x4682b4}, {"tan", 0xd2b48c}, {"teal", 0x008080}, {"thistle", 0xd8bfd8},
	{"tomato", 0xff6347}, {"turquoise", 0x40e0d0}, {"violet", 0xee82ee}, {"wheat", 0xf5deb3},
	{"white", 0xffffff}, {"whitesmoke", 0xf5f5f5}, {"yellow", 0xffff00}, {"yellowgreen", 0x9acd32},
}
