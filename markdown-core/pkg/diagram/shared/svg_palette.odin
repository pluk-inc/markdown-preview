// Port of src/svg/palette.ts.
package diagram_shared

import "core:strings"

@(private = "file")
Palette_Vars :: struct {
	prefix: string,
	first:  int,
	repeat: bool,
}

// Mermaid's palette theme variables, which set a diagram's own series colors. `first` is the
// number of the variable for the first series. Mindmap branches start at cScale1, as cScale0
// is the root's in Mermaid's styles. A venn palette repeats the colors it sets, as in Mermaid.
@(private = "file")
palette_vars :: proc(type: Diagram_Type) -> (Palette_Vars, bool) {
	#partial switch type {
	case .Pie:
		return {"pie", 1, false}, true
	case .Git_Graph:
		return {"git", 0, false}, true
	case .Timeline:
		return {"cScale", 0, false}, true
	case .Radar:
		return {"cScale", 0, false}, true
	case .Treemap:
		return {"cScale", 0, false}, true
	case .Mindmap:
		return {"cScale", 1, false}, true
	case .Venn:
		return {"venn", 1, true}, true
	}
	return {}, false
}

SLOTS :: 8
// const RE_CHARS = /^[\w\s#%.,+\-/()]{1,200}$/;
// const RE_FUNCTION = /([\w-]*)\s*\(/g;
// const RE_VAR = /var\(\s*([\w-]*)/gi;
@(private = "file")
is_function :: proc(name: string) -> bool {
	switch name {
	case "rgb", "rgba", "hsl", "hsla", "hwb", "lab", "lch", "oklab", "oklch", "color", "color-mix", "light-dark", "var":
		return true
	}
	return false
}

@(private = "file")
record :: proc(value: Yaml_Value) -> Config {
	o, ok := is_record(value)
	return ok ? o : nil
}

// RE_CHARS: every character one of the set, and 1 to 200 UTF-16 units (all of the set are in
// the BMP).
@(private = "file")
safe_chars :: proc(color: string) -> bool {
	n := 0
	for r in color {
		if !(is_word(r) || is_space(r) || strings.contains_rune("#%.,+-/()", r)) {
			return false
		}
		n += 1
	}
	return n >= 1 && n <= 200
}

// A color that can't load a resource, end its declaration or read the page's own variables.
// Values outside functions are checked as colors, so a typo keeps the theme color.
@(private = "file")
safe_color :: proc(value: Yaml_Value) -> Maybe(string) {
	text, is_text := value.(string)
	if !is_text {
		return nil
	}
	color := js_trim(text)
	if !safe_chars(color) {
		return nil
	}
	if !strings.contains(color, "(") {
		return plain_color(color) ? color : nil
	}
	depth := 0
	for i in 0 ..< len(color) {
		if color[i] == '(' {
			depth += 1
		} else if color[i] == ')' {
			depth -= 1
			if depth < 0 {
				return nil
			}
		}
	}
	if depth != 0 {
		return nil
	}
	// RE_FUNCTION: at each place, the longest run of [\w-] then blanks then "(".
	for i := 0; i < len(color); {
		j := i
		for j < len(color) && (is_word(rune(color[j])) || color[j] == '-') {
			j += 1
		}
		k := j
		for k < len(color) && is_space(rune_at(color, k)) {
			k += len_rune(rune_at(color, k))
		}
		if k < len(color) && color[k] == '(' {
			if !is_function(js_lower(color[i:j])) {
				return nil
			}
			i = k + 1
			continue
		}
		i += len_rune(rune_at(color, i))
	}
	// RE_VAR: "var(" in any case, blanks, and the name.
	for i := 0; i + 4 <= len(color); {
		if !strings.equal_fold(color[i:i + 4], "var(") {
			i += 1
			continue
		}
		j := i + 4
		for j < len(color) && is_space(rune_at(color, j)) {
			j += len_rune(rune_at(color, j))
		}
		k := j
		for k < len(color) && (is_word(rune(color[k])) || color[k] == '-') {
			k += 1
		}
		if !strings.has_prefix(color[j:k], "--diagram-") {
			return nil
		}
		i = k
	}
	return color
}

// Splits at the commas between colors, not those inside rgb() and other functions.
@(private = "file")
split_colors :: proc(value: string) -> []Yaml_Value {
	parts := make([dynamic]Yaml_Value)
	depth := 0
	start := 0
	for i in 0 ..< len(value) {
		switch value[i] {
		case '(':
			depth += 1
		case ')':
			depth -= 1
		case ',':
			if depth == 0 {
				append(&parts, js_trim(value[start:i]))
				start = i + 1
			}
		}
	}
	append(&parts, js_trim(value[start:]))
	return parts[:]
}

@(private = "file")
entries :: proc(type: Diagram_Type, vars: Config) -> (list: []Yaml_Value, repeat: bool, ok: bool) {
	if type == .Xychart {
		xy, _ := yaml_get(vars, "xyChart")
		palette_list, _ := yaml_get(record(xy), "plotColorPalette")
		text, is_text := palette_list.(string)
		if !is_text {
			return nil, false, false
		}
		return split_colors(text), true, true
	}
	palette, found := palette_vars(type)
	if !found {
		return nil, false, false
	}
	out := make([dynamic]Yaml_Value)
	for i in 0 ..< SLOTS {
		value, _ := yaml_get(vars, strings.concatenate({palette.prefix, js_number(f64(palette.first + i))}))
		if palette.repeat {
			_, is_null := value.(Yaml_Null)
			text, is_text := value.(string)
			if value == nil || is_null || (is_text && text == "") {
				continue
			}
		}
		append(&out, value)
	}
	return out[:], palette.repeat, true
}

Palette :: struct {
	style: string,
	// Label colors for text on each series, where the contrast of its color is known.
	inks:  [SLOTS]Maybe(string),
}

// The zero value is the upstream's NONE.

// The --diagram-series-* declarations for the palette a diagram's theme variables set. An entry
// that isn't a usable color leaves its series in the theme's color.
palette :: proc(type: Diagram_Type, config: Config) -> Palette {
	theme, _ := yaml_get(config, "themeVariables")
	list, repeat, found := entries(type, record(theme))
	if !found || len(list) == 0 {
		return {}
	}
	style := strings.builder_make()
	inks: [SLOTS]Maybe(string)
	for i in 0 ..< SLOTS {
		if !repeat && i >= len(list) {
			break
		}
		color, ok := safe_color(list[i % len(list)]).?
		if !ok {
			continue
		}
		strings.write_string(&style, ";--diagram-series-")
		strings.write_int(&style, i + 1)
		strings.write_byte(&style, ':')
		strings.write_string(&style, color)
		inks[i] = ink(strings.concatenate({";fill:", color}))
	}
	text := strings.to_string(style)
	return text == "" ? {} : {style = esc(text), inks = inks}
}

// The palette of the render in progress. A package variable, as in the upstream, but one for
// each thread, so that renders on two threads do not share it.
@(private = "file", thread_local)
current: Palette

// `withPalette(next, run)`: `with_palette(next)` sets the palette, and the end of the caller's
// scope restores the outer one.
@(deferred_out = with_palette_end)
with_palette :: proc(next: Palette) -> (outer: Palette) {
	outer = current
	current = next
	return
}

with_palette_end :: proc(outer: Palette) {
	current = outer
}

palette_style :: proc() -> string {
	return current.style
}

// A fill for a label on the series color, when the palette sets one that needs it.
series_ink_fill :: proc(index: int) -> string {
	color, ok := current.inks[((index % SLOTS) + SLOTS) % SLOTS].?
	return ok && color != "" ? strings.concatenate({` fill="`, color, `"`}) : ""
}
