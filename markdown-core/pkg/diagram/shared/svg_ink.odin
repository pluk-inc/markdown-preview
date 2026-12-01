// Port of src/svg/ink.ts.
package diagram_shared

import "core:math"
import "core:strconv"
import "core:strings"
import layout "../layout"

// Named colors that #fff contrasts with more than #1f1f1f does, and the rest.
@(private = "file")
is_dark :: proc(name: string) -> bool {
	switch name {
	case "black", "blue", "blueviolet", "brown", "crimson", "darkblue", "darkcyan", "darkgreen", "darkmagenta",
	     "darkolivegreen", "darkorchid", "darkred", "darkslateblue", "darkslategray", "darkviolet", "dimgray",
	     "firebrick", "forestgreen", "green", "indigo", "maroon", "mediumblue", "mediumslateblue",
	     "mediumvioletred", "midnightblue", "navy", "olive", "purple", "rebeccapurple", "royalblue",
	     "saddlebrown", "seagreen", "sienna", "slateblue", "steelblue", "teal":
		return true
	}
	return false
}

@(private = "file")
is_light :: proc(name: string) -> bool {
	switch name {
	case "aliceblue", "antiquewhite", "aqua", "aquamarine", "azure", "beige", "bisque", "blanchedalmond",
	     "burlywood", "cadetblue", "chartreuse", "chocolate", "coral", "cornflowerblue", "cornsilk", "cyan",
	     "darkgoldenrod", "darkgray", "darkkhaki", "darkorange", "darksalmon", "darkseagreen", "darkturquoise",
	     "deeppink", "deepskyblue", "dodgerblue", "floralwhite", "fuchsia", "gainsboro", "ghostwhite", "gold",
	     "goldenrod", "gray", "greenyellow", "honeydew", "hotpink", "indianred", "ivory", "khaki", "lavender",
	     "lavenderblush", "lawngreen", "lemonchiffon", "lightblue", "lightcoral", "lightcyan",
	     "lightgoldenrodyellow", "lightgray", "lightgreen", "lightpink", "lightsalmon", "lightseagreen",
	     "lightskyblue", "lightslategray", "lightsteelblue", "lightyellow", "lime", "limegreen", "linen",
	     "magenta", "mediumaquamarine", "mediumorchid", "mediumpurple", "mediumseagreen", "mediumspringgreen",
	     "mediumturquoise", "mintcream", "mistyrose", "moccasin", "navajowhite", "oldlace", "olivedrab", "orange",
	     "orangered", "orchid", "palegoldenrod", "palegreen", "paleturquoise", "palevioletred", "papayawhip",
	     "peachpuff", "peru", "pink", "plum", "powderblue", "red", "rosybrown", "salmon", "sandybrown", "seashell",
	     "silver", "skyblue", "slategray", "snow", "springgreen", "tan", "thistle", "tomato", "turquoise", "violet",
	     "wheat", "white", "whitesmoke", "yellow", "yellowgreen":
		return true
	}
	return false
}

ON_LIGHT :: "var(--diagram-fg-on-light,#1f1f1f)"
ON_DARK :: "var(--diagram-fg-on-dark,#fff)"

// const RE_FILL = /[";]fill:([^;"]*)/;
// The value of the first `fill:` after a quote or a semicolon, and whether there is one.
fill_value :: proc(s: string) -> (string, bool) {
	for i in 0 ..< len(s) {
		if (s[i] == '"' || s[i] == ';') && strings.has_prefix(s[i + 1:], "fill:") {
			start := i + 6
			end := strings.index_any(s[start:], ";\"")
			return s[start:end < 0 ? len(s) : start + end], true
		}
	}
	return "", false
}

// const RE_OPACITIES = /[";](?:fill-)?opacity:([^;"]*)/g;
// const RE_HEX = /^#(?:[\da-f]{3,4}|[\da-f]{6}|[\da-f]{8})$/i;
@(private = "file")
is_hex_color :: proc(s: string) -> bool {
	if len(s) == 0 || s[0] != '#' {
		return false
	}
	n := len(s) - 1
	if n != 3 && n != 4 && n != 6 && n != 8 {
		return false
	}
	for c in transmute([]u8)s[1:] {
		if !is_hex(rune(c)) {
			return false
		}
	}
	return true
}

// const RE_FUNCTION = /^(rgba?|hsla?)\(([^()]*)\)$/i;
// Applied to text in lower case, so the name is too.
@(private = "file")
match_function :: proc(s: string) -> (name: string, body: string, ok: bool) {
	open := strings.index_byte(s, '(')
	if open < 0 {
		return
	}
	name = s[:open]
	if name != "rgb" && name != "rgba" && name != "hsl" && name != "hsla" {
		return "", "", false
	}
	if len(s) < open + 2 || s[len(s) - 1] != ')' {
		return "", "", false
	}
	body = s[open + 1:len(s) - 1]
	if strings.contains_any(body, "()") {
		return "", "", false
	}
	return name, body, true
}

// const RE_NUMBER = /^[+-]?(?:\d+(?:\.\d+)?|\.\d+)(?:e[+-]?\d+)?(%|deg|grad|rad|turn)?$/i;
// `ok` false is no match; `unit` is the unit as written, "" for none.
@(private = "file")
match_number :: proc(s: string) -> (unit: string, ok: bool) {
	i := 0
	if i < len(s) && (s[i] == '+' || s[i] == '-') {
		i += 1
	}
	digits :: proc(s: string, i: int) -> int {
		j := i
		for j < len(s) && s[j] >= '0' && s[j] <= '9' {
			j += 1
		}
		return j
	}
	j := digits(s, i)
	if j > i {
		i = j
		if i < len(s) && s[i] == '.' {
			k := digits(s, i + 1)
			if k > i + 1 {
				i = k
			}
		}
	} else if i < len(s) && s[i] == '.' {
		k := digits(s, i + 1)
		if k == i + 1 {
			return "", false
		}
		i = k
	} else {
		return "", false
	}
	if i < len(s) && (s[i] == 'e' || s[i] == 'E') {
		k := i + 1
		if k < len(s) && (s[k] == '+' || s[k] == '-') {
			k += 1
		}
		e := digits(s, k)
		if e > k {
			i = e
		}
	}
	rest := s[i:]
	if rest == "" {
		return "", true
	}
	switch ascii_lower_copy(rest) {
	case "%", "deg", "grad", "rad", "turn":
		return rest, true
	}
	return "", false
}

@(private = "file")
ascii_lower_copy :: proc(s: string) -> string {
	b := make([]u8, len(s))
	for i in 0 ..< len(s) {
		c := s[i]
		b[i] = c >= 'A' && c <= 'Z' ? c + 32 : c
	}
	return string(b)
}

@(private = "file")
linear :: proc "contextless" (c: f64) -> f64 {
	return c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4)
}

@(private = "file")
luminance :: proc "contextless" (r, g, b: f64) -> f64 {
	return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
}

@(private = "file")
clamp01 :: proc(n: f64) -> f64 {
	return layout.js_min(layout.js_max(n, 0), 1)
}

// Luminance where #1f1f1f and #fff have equal contrast.
@(private = "file")
EVEN: f64

@(init, private = "file")
init_even :: proc "contextless" () {
	c := f64(31) / f64(255)
	EVEN = math.sqrt(1.05 * (luminance(c, c, c) + 0.05)) - 0.05
}

@(private = "file")
amount :: proc(raw: string, full: f64) -> f64 {
	unit, ok := match_number(raw)
	if !ok || (unit != "" && unit != "%") {
		return math.nan_f64()
	}
	return clamp01(js_parse_float(raw) / (unit != "" ? 100 : full))
}

@(private = "file")
hue :: proc(raw: string) -> f64 {
	unit, ok := match_number(raw)
	if !ok || unit == "%" {
		return math.nan_f64()
	}
	u := ascii_lower_copy(unit)
	n := js_parse_float(raw)
	switch u {
	case "turn":
		return n * 360
	case "rad":
		return (n * 180) / math.PI
	case "grad":
		return n * 0.9
	}
	return n
}

// `split` of text that was trimmed, by /\s*,\s*/ or /\s+/.
@(private = "file")
split_list :: proc(main: string, legacy: bool) -> [dynamic]string {
	out := make([dynamic]string)
	if legacy {
		start := 0
		for i in 0 ..< len(main) {
			if main[i] == ',' {
				append(&out, js_trim(main[start:i]))
				start = i + 1
			}
		}
		append(&out, js_trim(main[start:]))
		return out
	}
	if main == "" {
		append(&out, "")
		return out
	}
	i := 0
	start := 0
	for i < len(main) {
		r := rune_at(main, i)
		if is_space(r) {
			append(&out, main[start:i])
			for i < len(main) && is_space(rune_at(main, i)) {
				i += len_rune(rune_at(main, i))
			}
			start = i
			continue
		}
		i += len_rune(r)
	}
	append(&out, main[start:])
	return out
}

// The comma syntax takes no `none`, rgb() channels all or none in %, and hsl() saturation and lightness in %.
@(private = "file")
args :: proc(body: string, hsl: bool) -> ([]string, bool) {
	legacy := strings.contains(body, ",")
	main := body
	alpha: Maybe(string)
	if !legacy {
		parts := strings.split(body, "/")
		if len(parts) > 2 {
			return nil, false
		}
		main = parts[0]
		if len(parts) == 2 {
			alpha = parts[1]
		}
	}
	list := split_list(js_trim(main), legacy)
	if legacy ? len(list) < 3 || len(list) > 4 : len(list) != 3 {
		return nil, false
	}
	if a, ok := alpha.?; ok {
		append(&list, js_trim(a))
	}
	if !legacy {
		for &c in list {
			if c == "none" {
				c = "0"
			}
		}
		return list[:], true
	}
	percent := 0
	for c in list[hsl ? 1 : 0:3] {
		if strings.has_suffix(c, "%") {
			percent += 1
		}
	}
	return list[:], percent == (hsl ? 2 : 3) || (!hsl && percent == 0)
}

// `value.replace('grey', 'gray')`: the first one only.
@(private = "file")
gray :: proc(value: string) -> string {
	at := strings.index(value, "grey")
	if at < 0 {
		return value
	}
	return strings.concatenate({value[:at], "gray", value[at + 4:]})
}

// A hex color or one of CSS's named colors.
plain_color :: proc(raw: string) -> bool {
	value := js_lower(js_trim(raw))
	name := gray(value)
	return is_hex_color(value) || is_dark(name) || is_light(name) || value == "transparent" || value == "currentcolor"
}

// Luminance and alpha; named colors use 0 or 1 to preserve the contrast choice.
@(private = "file")
color :: proc(raw: string) -> (lum: f64, alpha: f64, ok: bool) {
	value := js_lower(js_trim(raw))
	name := gray(value)
	if is_dark(name) {
		return 0, 1, true
	}
	if is_light(name) {
		return 1, 1, true
	}
	if is_hex_color(value) {
		digits := value[1:]
		if len(value) < 6 {
			b := strings.builder_make()
			for c in transmute([]u8)digits {
				strings.write_byte(&b, c)
				strings.write_byte(&b, c)
			}
			digits = strings.to_string(b)
		}
		n :: proc(digits: string, i: int) -> f64 {
			v, _ := strconv.parse_int(digits[2 * i:2 * i + 2], 16)
			return f64(v) / 255
		}
		return luminance(n(digits, 0), n(digits, 1), n(digits, 2)), len(digits) == 8 ? n(digits, 3) : 1, true
	}
	fname, body, is_fn := match_function(value)
	hsl := is_fn && strings.has_prefix(fname, "hsl")
	if !is_fn {
		return 0, 0, false
	}
	list, has_list := args(body, hsl)
	if !has_list {
		return 0, 0, false
	}
	alpha = len(list) == 4 ? amount(list[3], 1) : 1
	rgb: [3]f64
	if !hsl {
		for i in 0 ..< 3 {
			rgb[i] = amount(list[i], 255)
		}
	} else {
		h := math.mod(math.mod(hue(list[0]), 360) + 360, 360) / 30
		s := amount(list[1], 100)
		l := amount(list[2], 100)
		a := s * layout.js_min(l, 1 - l)
		ks := [3]f64{0, 8, 4}
		for k, i in ks {
			t := math.mod(k + h, 12)
			rgb[i] = l - a * layout.js_max(-1, layout.js_min(layout.js_min(t - 3, 9 - t), 1))
		}
	}
	lum = luminance(rgb[0], rgb[1], rgb[2])
	if math.is_nan(lum + alpha) {
		return 0, 0, false
	}
	return lum, alpha, true
}

// How opaque a style's fill-opacity and opacity leave its fill, or NaN when either isn't a plain number.
@(private = "file")
opacity :: proc(shape: string) -> f64 {
	product: f64 = 1
	i := 0
	for i < len(shape) {
		if shape[i] == '"' || shape[i] == ';' {
			start := -1
			if strings.has_prefix(shape[i + 1:], "fill-opacity:") {
				start = i + 1 + len("fill-opacity:")
			} else if strings.has_prefix(shape[i + 1:], "opacity:") {
				start = i + 1 + len("opacity:")
			}
			if start >= 0 {
				end := strings.index_any(shape[start:], ";\"")
				end = end < 0 ? len(shape) : start + end
				product *= amount(js_trim(shape[start:end]), 1)
				i = end
				continue
			}
		}
		i += 1
	}
	return product
}

// Styles come from resolveStyle(). Fills below half opacity depend on an unknown background.
//
// The upstream keeps the answers in a cache of up to 1000 entries. The port keeps none: a
// render's memory is freed after it, and the cache only saves time.
ink :: proc(shape: string, text := "") -> Maybe(string) {
	return pick(shape, text)
}

@(private = "file")
pick :: proc(shape: string, text: string) -> Maybe(string) {
	fill, has_fill := fill_value(shape)
	_, text_fill := fill_value(text)
	if !has_fill || text_fill {
		return nil
	}
	lum, alpha, found := color(fill)
	if !found {
		return nil
	}
	// An opacity that isn't a plain number, such as calc() or var(), may still be low.
	if !(alpha * opacity(shape) >= 0.5) {
		return nil
	}
	return lum > EVEN ? ON_LIGHT : ON_DARK
}

// Unknown fill colors and opacities are treated as opaque.
paints :: proc(shape: string) -> bool {
	raw, has := fill_value(shape)
	if !has {
		return false
	}
	fill := js_lower(js_trim(raw))
	if fill == "" || fill == "none" || fill == "transparent" {
		return false
	}
	scale := opacity(shape)
	_, alpha, known := color(fill)
	return (known ? alpha : 1) * (math.is_nan(scale) ? 1 : scale) > 0
}

ink_fill :: proc(style: Resolved_Style, fallback: Maybe(string) = nil) -> string {
	c, ok := ink(style.shape, style.text).?
	if !ok {
		c, ok = fallback.?
	}
	return ok && c != "" ? strings.concatenate({` fill="`, c, `"`}) : ""
}
