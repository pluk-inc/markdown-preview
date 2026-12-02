// Port of src/diagrams/sequence/colors.ts.
package diagram_sequence

import "core:strings"
import shared "../../shared"

// Mermaid asks the browser whether the first word of a box title is a color. The port has no browser,
// so it knows the color keywords and the rgb() and hsl() notations. Other functions, such as calc()
// and var(), are not recognized.
@(private = "file")
KEYWORDS :: [?]string {
	"aliceblue", "antiquewhite", "aqua", "aquamarine", "azure", "beige", "bisque", "black", "blanchedalmond", "blue", "blueviolet", "brown", "burlywood",
	"cadetblue", "chartreuse", "chocolate", "coral", "cornflowerblue", "cornsilk", "crimson", "cyan", "darkblue", "darkcyan", "darkgoldenrod", "darkgray",
	"darkgreen", "darkgrey", "darkkhaki", "darkmagenta", "darkolivegreen", "darkorange", "darkorchid", "darkred", "darksalmon", "darkseagreen",
	"darkslateblue", "darkslategray", "darkslategrey", "darkturquoise", "darkviolet", "deeppink", "deepskyblue", "dimgray", "dimgrey", "dodgerblue",
	"firebrick", "floralwhite", "forestgreen", "fuchsia", "gainsboro", "ghostwhite", "gold", "goldenrod", "gray", "green", "greenyellow", "grey", "honeydew",
	"hotpink", "indianred", "indigo", "ivory", "khaki", "lavender", "lavenderblush", "lawngreen", "lemonchiffon", "lightblue", "lightcoral", "lightcyan",
	"lightgoldenrodyellow", "lightgray", "lightgreen", "lightgrey", "lightpink", "lightsalmon", "lightseagreen", "lightskyblue", "lightslategray",
	"lightslategrey", "lightsteelblue", "lightyellow", "lime", "limegreen", "linen", "magenta", "maroon", "mediumaquamarine", "mediumblue",
	"mediumorchid", "mediumpurple", "mediumseagreen", "mediumslateblue", "mediumspringgreen", "mediumturquoise", "mediumvioletred",
	"midnightblue", "mintcream", "mistyrose", "moccasin", "navajowhite", "navy", "oldlace", "olive", "olivedrab", "orange", "orangered", "orchid",
	"palegoldenrod", "palegreen", "paleturquoise", "palevioletred", "papayawhip", "peachpuff", "peru", "pink", "plum", "powderblue", "purple",
	"rebeccapurple", "red", "rosybrown", "royalblue", "saddlebrown", "salmon", "sandybrown", "seagreen", "seashell", "sienna", "silver", "skyblue",
	"slateblue", "slategray", "slategrey", "snow", "springgreen", "steelblue", "tan", "teal", "thistle", "tomato", "turquoise", "violet", "wheat", "white",
	"whitesmoke", "yellow", "yellowgreen", "transparent", "currentcolor", "inherit", "initial", "unset", "revert",
	"accentcolor", "accentcolortext", "activetext", "buttonborder", "buttonface", "buttontext", "canvas", "canvastext", "field", "fieldtext",
	"graytext", "highlight", "highlighttext", "linktext", "mark", "marktext", "selecteditem", "selecteditemtext", "visitedtext",
	"activeborder", "activecaption", "appworkspace", "background", "buttonhighlight", "buttonshadow", "captiontext", "inactiveborder",
	"inactivecaption", "inactivecaptiontext", "infobackground", "infotext", "menu", "menutext", "scrollbar", "threeddarkshadow", "threedface",
	"threedhighlight", "threedlightshadow", "threedshadow", "window", "windowframe", "windowtext",
}

@(private = "file")
is_keyword :: proc(word: string) -> bool {
	for k in KEYWORDS {
		if k == word {
			return true
		}
	}
	return false
}

@(private = "file")
K :: enum u8 {
	Bad,
	Number,
	Percent,
	Angle,
	None,
}

// Whether `s` starts with `word`, in any case of ASCII.
@(private = "file")
fold_prefix :: proc(s: string, word: string) -> bool {
	return len(s) >= len(word) && strings.equal_fold(s[:len(word)], word)
}

// const RE_TERM = /^[+-]?(?:\d+(?:\.\d+)?|\.\d+)(?:e[+-]?\d+)?(%|deg|grad|rad|turn)?$/i;
// Gives the unit (`""` for none), or false where the term does not match.
@(private = "file")
RE_TERM :: proc(term: string) -> (unit: string, ok: bool) {
	digits :: proc(s: string, i: int) -> int {
		j := i
		for j < len(s) && s[j] >= '0' && s[j] <= '9' {
			j += 1
		}
		return j
	}
	n := len(term)
	i := 0
	if i < n && (term[i] == '+' || term[i] == '-') {
		i += 1
	}
	if j := digits(term, i); j > i {
		i = j
		if i + 1 < n && term[i] == '.' && term[i + 1] >= '0' && term[i + 1] <= '9' {
			i = digits(term, i + 1)
		}
	} else if i + 1 < n && term[i] == '.' && term[i + 1] >= '0' && term[i + 1] <= '9' {
		i = digits(term, i + 1)
	} else {
		return "", false
	}
	if i < n && (term[i] == 'e' || term[i] == 'E') {
		k := i + 1
		if k < n && (term[k] == '+' || term[k] == '-') {
			k += 1
		}
		if e := digits(term, k); e > k {
			i = e
		}
	}
	rest := term[i:]
	if rest == "" {
		return "", true
	}
	for u in ([?]string{"%", "deg", "grad", "rad", "turn"}) {
		if len(rest) == len(u) && fold_prefix(rest, u) {
			return rest, true
		}
	}
	return "", false
}

@(private = "file")
kind :: proc(term: string) -> K {
	if len(term) == 4 && fold_prefix(term, "none") {
		return .None
	}
	unit, ok := RE_TERM(term)
	if !ok {
		return .Bad
	}
	return unit == "" ? .Number : unit == "%" ? .Percent : .Angle
}

@(private = "file")
is_alpha :: proc(term: string, modern: bool) -> bool {
	k := kind(term)
	return k == .Number || k == .Percent || (modern && k == .None)
}

// `split(/\s+/)`.
@(private = "file")
split_spaces :: proc(s: string) -> [dynamic]string {
	out := make([dynamic]string)
	from := 0
	i := 0
	for i < len(s) {
		r, w := shared.decode_at(s, i)
		if !shared.is_space(r) {
			i += w
			continue
		}
		append(&out, s[from:i])
		for i < len(s) {
			r2, w2 := shared.decode_at(s, i)
			if !shared.is_space(r2) {
				break
			}
			i += w2
		}
		from = i
	}
	append(&out, s[from:])
	return out
}

@(private = "file")
is_function :: proc(color: string) -> bool {
	hsl := strings.has_prefix(color, "hsl")
	open := strings.index_byte(color, '(')
	name := color[:open]
	if name != "rgb" && name != "rgba" && name != "hsl" && name != "hsla" {
		return false
	}
	if shared.utf16_len(color) > 120 || strings.index_byte(color, ')') != len(color) - 1 {
		return false
	}
	inner := shared.js_trim(color[open + 1:len(color) - 1])
	parts: [dynamic]string
	alpha: Maybe(string)
	legacy := strings.contains_rune(inner, ',')
	if legacy {
		parts = make([dynamic]string)
		for s in strings.split(inner, ",") {
			append(&parts, shared.js_trim(s))
		}
		if len(parts) == 4 {
			alpha = pop(&parts)
		}
	} else {
		slash := strings.split(inner, "/")
		if len(slash) > 2 {
			return false
		}
		parts = split_spaces(shared.js_trim(slash[0]))
		if len(slash) == 2 {
			alpha = shared.js_trim(slash[1])
		}
	}
	if len(parts) != 3 {
		return false
	}
	if a, ok := alpha.?; ok && !is_alpha(a, !legacy) {
		return false
	}
	kinds: [3]K
	for p, i in parts {
		kinds[i] = kind(p)
	}
	if legacy {
		if hsl {
			return (kinds[0] == .Number || kinds[0] == .Angle) && kinds[1] == .Percent && kinds[2] == .Percent
		}
		return (kinds[0] == .Number || kinds[0] == .Percent) && kinds[1] == kinds[0] && kinds[2] == kinds[0]
	}
	for i in 0 ..< 3 {
		k := kinds[i]
		ok := k == .Number || k == .None || ((hsl && i == 0) ? k == .Angle : k == .Percent)
		if !ok {
			return false
		}
	}
	return true
}

is_css_color :: proc(color: string) -> bool {
	if strings.contains_rune(color, '(') {
		return is_function(color)
	}
	return is_keyword(shared.js_lower(color))
}
