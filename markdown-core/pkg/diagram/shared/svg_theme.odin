// Port of src/svg/theme.ts.
package diagram_shared

import "core:strings"
import "core:unicode"

// Private aliases set once on the root element, so each use is short and the public
// --diagram-* tokens keep their fallbacks. The text color is set as well: an icon is drawn in
// currentColor, which would otherwise be whatever color the page gives the diagram's container.
ROOT_STYLE ::
	"--_bg:var(--diagram-bg,#fff);--_fg:var(--diagram-fg,#1f1f1f);--_m:var(--diagram-muted,#6e6e6e);" +
	"--_l:var(--diagram-line,#1f1f1f);--_s:var(--diagram-surface,#f3f3f3);--_a:var(--diagram-surface-alt,#e6e6e6);" +
	"--_b:var(--diagram-border,#8a8a8a);--_c:var(--diagram-accent,#5b7bd5);color:var(--_fg)"

FONT_MONO :: "var(--_fm)"
RADIUS :: "var(--diagram-radius,4px)"

// Use CSS for rx variables to support older browsers. Put the default first so
// diagram styles can override it.
ROUNDED :: ` style="rx:var(--_r)"`

// const RE_FILL = /[";]fill:/;
@(private = "file")
has_fill :: proc(s: string) -> bool {
	return strings.contains(s, `"fill:`) || strings.contains(s, ";fill:")
}

// Expects a shape style from resolveStyle().
sets_fill :: proc(shape: string) -> bool {
	return has_fill(shape)
}

rounded :: proc(attrs: string) -> string {
	at := strings.index(attrs, ` style="`)
	return at < 0 ? strings.concatenate({attrs, ROUNDED}) : strings.concatenate({attrs[:at + 8], "rx:var(--_r);", attrs[at + 8:]})
}
// The color of what a diagram marks as critical. It is not one of the series colors, as a theme
// may put those in any order.
CRITICAL :: "var(--diagram-critical,#e45756)"

// A list of font names, quoted or not, and nothing that could end the declaration it is put in.
// const FAMILY = String.raw`(?:"[^"'\\\n<>{}();:@]*"|'[^"'\\\n<>{}();:@]*'|[\p{L}\p{N}_-][\p{L}\p{N}_ .-]*)`;
// const RE_FAMILIES = new RegExp(String.raw`^\s*${FAMILY}(?:\s*,\s*${FAMILY})*\s*$`, 'u');
//
// The unquoted form ends where its characters end: giving back spaces to the `\s*` after it
// changes nothing, so the greedy run is the only one to try.
@(private = "file")
match_family :: proc(s: string, at: int) -> int {
	first := rune_at(s, at)
	if first == '"' || first == '\'' {
		i := at + 1
		for i < len(s) {
			r := rune_at(s, i)
			if r == first {
				return i + 1
			}
			switch r {
			case '"', '\'', '\\', '\n', '<', '>', '{', '}', '(', ')', ';', ':', '@':
				return -1
			}
			i += len_rune(r)
		}
		return -1
	}
	if !(unicode.is_letter(first) || unicode.is_number(first) || first == '_' || first == '-') {
		return -1
	}
	i := at + len_rune(first)
	for i < len(s) {
		r := rune_at(s, i)
		if !(unicode.is_letter(r) || unicode.is_number(r) || r == '_' || r == ' ' || r == '.' || r == '-') {
			break
		}
		i += len_rune(r)
	}
	return i
}

@(private = "file")
skip_space :: proc(s: string, at: int) -> int {
	i := at
	for i < len(s) {
		r := rune_at(s, i)
		if !is_space(r) {
			break
		}
		i += len_rune(r)
	}
	return i
}

@(private = "file")
is_families :: proc(s: string) -> bool {
	i := skip_space(s, 0)
	for {
		i = match_family(s, i)
		if i < 0 {
			return false
		}
		i = skip_space(s, i)
		if i == len(s) {
			return true
		}
		if s[i] != ',' {
			return false
		}
		i = skip_space(s, i + 1)
	}
}

// `undefined` is a `Maybe` with no value.
@(private = "file")
families :: proc(list: Maybe(string), generic: string) -> string {
	l, ok := list.?
	return ok && l != "" && is_families(l) ? l : generic
}

// The fonts the labels were measured in are the ones they are drawn in, unless the page names
// others. The rest of what text inherits is pinned, as none of it was measured.
font_style :: proc(size: f64, family: Maybe(string), mono: Maybe(string)) -> string {
	return strings.concatenate(
		{
			";--_fm:var(--diagram-font-mono,",
			families(mono, "monospace"),
			");font:",
			js_number(size),
			"px sans-serif;",
			"letter-spacing:normal;word-spacing:normal;text-transform:none;direction:ltr;",
			"font-family:var(--diagram-font,",
			families(family, "sans-serif"),
			")",
		},
	)
}

@(private = "file")
is_shape_prop :: proc(prop: string) -> bool {
	switch prop {
	case "fill",
	     "fill-opacity",
	     "stroke",
	     "stroke-width",
	     "stroke-dasharray",
	     "stroke-dashoffset",
	     "stroke-linecap",
	     "stroke-linejoin",
	     "stroke-opacity",
	     "opacity",
	     "rx",
	     "ry":
		return true
	}
	return false
}

@(private = "file")
is_text_prop :: proc(prop: string) -> bool {
	switch prop {
	case "color",
	     "font-size",
	     "font-family",
	     "font-weight",
	     "font-style",
	     "text-decoration",
	     "letter-spacing",
	     "word-spacing",
	     "opacity":
		return true
	}
	return false
}

// ASCII letters in lower case. A pattern with the `i` flag and no `u` flag matches no other
// character to an ASCII one, so this is what such a pattern compares.
@(private = "file")
ascii_lower :: proc(s: string) -> string {
	for i in 0 ..< len(s) {
		if s[i] >= 'A' && s[i] <= 'Z' {
			b := transmute([]u8)strings.clone(s)
			for j in i ..< len(b) {
				if b[j] >= 'A' && b[j] <= 'Z' {
					b[j] += 32
				}
			}
			return string(b)
		}
	}
	return s
}

// `word` followed by `\s*\(` somewhere in `s`.
@(private = "file")
has_call :: proc(s: string, word: string) -> bool {
	from := 0
	for {
		at := index_from(s, word, from)
		if at < 0 {
			return false
		}
		if rune_at(s, skip_space(s, at + len(word))) == '(' {
			return true
		}
		from = at + 1
	}
}

// const RE_UNSAFE = /url\s*\(|expression\s*\(|javascript:|[<>{};\\]|@import|image-set|\/\*/i;
@(private = "file")
is_unsafe :: proc(value: string) -> bool {
	v := ascii_lower(value)
	if strings.contains_any(v, "<>{};\\") {
		return true
	}
	return(
		strings.contains(v, "javascript:") ||
		strings.contains(v, "@import") ||
		strings.contains(v, "image-set") ||
		strings.contains(v, "/*") ||
		has_call(v, "url") ||
		has_call(v, "expression") \
	)
}

// `RE_INVALID_XML.test(value)`.
@(private = "file")
has_invalid_xml :: proc(value: string) -> bool {
	for r in value {
		if is_invalid_xml(r) {
			return true
		}
	}
	return false
}

// `.replace(/!important/gi, '')`.
@(private = "file")
drop_important :: proc(value: string) -> string {
	lower := ascii_lower(value)
	if !strings.contains(lower, "!important") {
		return value
	}
	b := strings.builder_make(0, len(value))
	i := 0
	for i < len(value) {
		if strings.has_prefix(lower[i:], "!important") {
			i += len("!important")
			continue
		}
		strings.write_byte(&b, value[i])
		i += 1
	}
	return strings.to_string(b)
}

// /^[\d.]+(px)?$/
@(private = "file")
is_px :: proc(s: string) -> bool {
	i := 0
	for i < len(s) && ((s[i] >= '0' && s[i] <= '9') || s[i] == '.') {
		i += 1
	}
	return i > 0 && (i == len(s) || s[i:] == "px")
}

Resolved_Style :: struct {
	shape:     string,
	line:      string,
	text:      string,
	stroke:    Maybe(string),
	bold:      bool,
	italic:    bool,
	font_size: Maybe(f64),
}

// The zero value is the upstream's NONE.

// A `Map` of properties: the keys in the order they were first set.
@(private = "file")
Prop :: struct {
	name:  string,
	value: string,
}

@(private = "file")
set_prop :: proc(props: ^[dynamic]Prop, name, value: string) {
	for &p in props {
		if p.name == name {
			p.value = value
			return
		}
	}
	append(props, Prop{name, value})
}

@(private = "file")
get_prop :: proc(props: []Prop, name: string) -> (string, bool) {
	for p in props {
		if p.name == name {
			return p.value, true
		}
	}
	return "", false
}

// Splits Mermaid style declarations into what applies to a shape and what applies to its text.
resolve_style :: proc(declarations: []string) -> Resolved_Style {
	if len(declarations) == 0 {
		return {}
	}
	shape := make([dynamic]Prop)
	text := make([dynamic]Prop)
	for decl in declarations {
		at := strings.index_byte(decl, ':')
		if at <= 0 {
			continue
		}
		prop := js_lower(js_trim(decl[:at]))
		value := js_trim(drop_important(decl[at + 1:]))
		if value == "" || is_unsafe(value) || has_invalid_xml(value) {
			continue
		}
		if is_shape_prop(prop) {
			set_prop(&shape, prop, value)
		}
		if is_text_prop(prop) {
			set_prop(&text, prop == "color" ? "fill" : prop, value)
		}
	}
	if len(shape) == 0 && len(text) == 0 {
		return {}
	}
	shape_css := strings.builder_make()
	line_css := strings.builder_make()
	for p in shape {
		strings.write_string(&shape_css, p.name)
		strings.write_byte(&shape_css, ':')
		strings.write_string(&shape_css, p.value)
		strings.write_byte(&shape_css, ';')
		if p.name != "fill" && p.name != "fill-opacity" {
			strings.write_string(&line_css, p.name)
			strings.write_byte(&line_css, ':')
			strings.write_string(&line_css, p.value)
			strings.write_byte(&line_css, ';')
		}
	}
	text_css := strings.builder_make()
	for p in text {
		strings.write_string(&text_css, p.name)
		strings.write_byte(&text_css, ':')
		strings.write_string(&text_css, p.value)
		strings.write_byte(&text_css, ';')
	}
	weight, has_weight := get_prop(text[:], "font-weight")
	size, has_size := get_prop(text[:], "font-size")
	px: Maybe(f64)
	if has_size && size != "" && is_px(size) {
		px = js_parse_float(size)
	}
	styled :: proc(css: string) -> string {
		return css != "" ? strings.concatenate({` style="`, esc(css), `"`}) : ""
	}
	result := Resolved_Style {
		shape  = styled(strings.to_string(shape_css)),
		line   = styled(strings.to_string(line_css)),
		text   = styled(strings.to_string(text_css)),
		bold   = has_weight && (weight == "bold" || weight == "bolder" || js_string_to_number(weight) >= 600),
		italic = false,
	}
	if stroke, ok := get_prop(shape[:], "stroke"); ok {
		result.stroke = stroke
	}
	if style, ok := get_prop(text[:], "font-style"); ok {
		result.italic = style == "italic"
	}
	if v, ok := px.?; ok && v > 0 && v <= 200 {
		result.font_size = v
	}
	return result
}

// const RE_CLASS = /[^\w-]+/g;
class_names :: proc(raw: string) -> string {
	b := strings.builder_make(0, len(raw))
	gap := false
	for r in raw {
		if is_word(r) || r == '-' {
			if gap && strings.builder_len(b) > 0 {
				strings.write_byte(&b, ' ')
			}
			gap = false
			strings.write_rune(&b, r)
		} else {
			gap = true
		}
	}
	// What `trim()` leaves: the gaps at the ends are dropped above.
	cleaned := strings.to_string(b)
	return cleaned == "" ? "" : strings.concatenate({" ", cleaned})
}

@(private = "file")
SERIES := [8]string{"#4c78a8", "#f58518", "#54a24b", "#e45756", "#72b7b2", "#eeca3b", "#b279a2", "#9d755d"}

// Color for the nth data series in a chart, cycling through eight tokens.
series_color :: proc(index: int) -> string {
	k := ((index % 8) + 8) % 8
	return strings.concatenate({"var(--diagram-series-", js_number(f64(k + 1)), ",", SERIES[k], ")"})
}
