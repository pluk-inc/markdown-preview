// What the grammars of style sheets share: a port of
// `src/languages/lib/css-shared.js` of the upstream. Its lists are
// here as that file gives them: the upstream sorts all but the tags and
// then turns them around, so that a longer word like `font-weight` is
// tried before `font`.
package syntax

// The shared modes (`MODES`). Each grammar gets its own set.
Css_Modes :: struct {
	IMPORTANT:               ^Mode,
	BLOCK_COMMENT:           ^Mode,
	HEXCOLOR:                ^Mode,
	UNICODE_RANGE:           ^Mode,
	FUNCTION_DISPATCH:       ^Mode,
	ATTRIBUTE_SELECTOR_MODE: ^Mode,
	CSS_NUMBER_MODE:         ^Mode,
	CSS_VARIABLE:            ^Mode,
}

// `#(([0-9a-fA-F]{3,4})|(([0-9a-fA-F]{2}){3,4}))\b`: the longer form
// of each kind first.
@(private = "file")
hexcolor :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '#' {
		return at, false
	}
	digits := at + 1
	for digits < len(text) && digits < at + 9 && is_hex(text[digits]) {
		digits += 1
	}
	for count in ([?]int{4, 3, 8, 6}) {
		if digits - at - 1 >= count && word_boundary(text, at + 1 + count) {
			return at + 1 + count, true
		}
	}
	return at, false
}

// `\b[Uu]\+[0-9A-Fa-f][0-9A-Fa-f?]{0,5}(-[0-9A-Fa-f][0-9A-Fa-f]{0,5})?`
@(private = "file")
unicode_range :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 2 >= len(text) || lower(text[at]) != 'u' || text[at + 1] != '+' || !is_hex(text[at + 2]) || !word_boundary(text, at) {
		return at, false
	}
	end = at + 3
	for end < len(text) && end < at + 8 && (is_hex(text[end]) || text[end] == '?') {
		end += 1
	}
	if end + 1 < len(text) && text[end] == '-' && is_hex(text[end + 1]) {
		last := end + 2
		for last < len(text) && last < end + 7 && is_hex(text[last]) {
			last += 1
		}
		end = last
	}
	return end, true
}

// `[\w-]+(?=\()`: the name of a function. The expression is tried at
// each character of a name, and the answer is the same for each: what
// is after the name. The answer is kept for the name.
@(private = "file")
function_dispatch :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !css_is_name(text[at]) {
		return at, false
	}
	owner := rawptr(function_dispatch)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	end = at + 1
	for end < len(text) && css_is_name(text[end]) {
		end += 1
	}
	ok = end < len(text) && text[end] == '('
	memo_set(m, owner, text, at, end, end, ok)
	return ok ? end : at, ok
}

// The units of a number, in the order of the expression.
@(private = "file")
UNITS := [?]string {
	"%", "em", "ex", "ch", "rem", "vw", "vh", "vmin", "vmax", "cm", "mm", "in", "pt", "pc", "px", "deg",
	"grad", "rad", "turn", "s", "ms", "Hz", "kHz", "dpi", "dpcm", "dppx",
}

// `NUMBER_RE` and then
// `(%|em|ex|ch|rem|vw|vh|vmin|vmax|cm|mm|in|pt|pc|px|deg|grad|rad|turn|s|ms|Hz|kHz|dpi|dpcm|dppx)?`
@(private = "file")
css_number :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end, ok = number_re(text, at, m)
	if !ok {
		return at, false
	}
	for unit in UNITS {
		if after := word_end_at(text, end, unit, m.pattern.fold); after >= 0 {
			return after, true
		}
	}
	return end, true
}

// `--[A-Za-z_][A-Za-z0-9_-]*`
@(private = "file")
css_variable :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "--") || at + 2 >= len(text) || !(is_letter(text[at + 2]) || text[at + 2] == '_') {
		return at, false
	}
	end = at + 3
	for end < len(text) && css_is_name(text[end]) {
		end += 1
	}
	return end, true
}

// `[\w-]`: a character of a name.
css_is_name :: #force_inline proc "contextless" (b: u8) -> bool {
	return is_word(b) || b == '-'
}

// `:(` the pseudo classes `)`: the words of the index of the pattern.
css_pseudo_class :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != ':' {
		return at, false
	}
	end = indexed_word_end(text, at + 1, m.pattern.index, m.pattern.fold, false)
	return end >= 0 ? end : at, end >= 0
}

// `:(:)?(` the pseudo elements `)`: with the second colon first.
css_pseudo_element :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != ':' {
		return at, false
	}
	if at + 1 < len(text) && text[at + 1] == ':' {
		if end = indexed_word_end(text, at + 2, m.pattern.index, m.pattern.fold, false); end >= 0 {
			m.groups[1] = {at + 1, at + 2}
			return end, true
		}
	}
	end = indexed_word_end(text, at + 1, m.pattern.index, m.pattern.fold, false)
	return end >= 0 ? end : at, end >= 0
}

// `(url|data-uri)\(`
css_url_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	for word in ([?]string{"url", "data-uri"}) {
		end = fold_end(text, at, word, .ASCII)
		if end >= 0 && end < len(text) && text[end] == '(' {
			return end + 1, true
		}
	}
	return at, false
}

// `[a-z-]+` from a place: where it ends.
css_letters_and_dashes_end :: #force_inline proc "contextless" (text: string, at: int) -> int {
	end := at
	for end < len(text) && (is_letter(text[end]) || text[end] == '-') {
		end += 1
	}
	return end
}

// `[a-z-]+`: what a keyword of a media query can be.
css_letters_and_dashes :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = css_letters_and_dashes_end(text, at)
	return end, end > at
}

// `[a-z-]+(?=:)`: the name of a feature before its value. The answer is
// the same at each character of a name, and it is kept for the name.
css_feature_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !(is_letter(text[at]) || text[at] == '-') {
		return at, false
	}
	owner := rawptr(css_feature_name)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	end = css_letters_and_dashes_end(text, at)
	ok = end < len(text) && text[end] == ':'
	memo_set(m, owner, text, at, end, end, ok)
	return ok ? end : at, ok
}

css_modes :: proc(shared: ^Common) -> ^Css_Modes {
	modes := new(Css_Modes)
	modes.IMPORTANT = mode({scope = {.Meta}, begin = lit("!important")})
	modes.BLOCK_COMMENT = shared.C_BLOCK_COMMENT_MODE
	modes.HEXCOLOR = mode({scope = {.Number}, begin = {match = hexcolor, first = set("#")}})
	modes.UNICODE_RANGE = mode({scope = {.Number}, begin = {match = unicode_range, before = .Word, first = set("Uu")}})
	modes.FUNCTION_DISPATCH = mode({scope = {.Built_In}, begin = {match = function_dispatch, first = set("\\w\\-")}})
	modes.ATTRIBUTE_SELECTOR_MODE = mode(
		{
			scope = {.Selector_Attr},
			begin = lit("["),
			end = lit("]"),
			illegal = LINE_END,
			contains = list(shared.APOS_STRING_MODE, shared.QUOTE_STRING_MODE),
		},
	)
	modes.CSS_NUMBER_MODE = mode({scope = {.Number}, begin = {match = css_number, first = set("\\d")}})
	modes.CSS_VARIABLE = mode({scope = {.Attr}, begin = {match = css_variable, first = set("\\-")}})
	return modes
}

CSS_TAGS := [?]string {
	"a", "abbr", "address", "article", "aside", "audio", "b", "blockquote", "body", "button",
	"canvas", "caption", "cite", "code", "dd", "del", "details", "dfn", "div", "dl", "dt", "em",
	"fieldset", "figcaption", "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6",
	"header", "hgroup", "html", "i", "iframe", "img", "input", "ins", "kbd", "label", "legend", "li",
	"main", "mark", "menu", "nav", "object", "ol", "optgroup", "option", "p", "picture", "q", "quote",
	"samp", "section", "select", "source", "span", "strong", "summary", "sup", "table", "tbody", "td",
	"textarea", "tfoot", "th", "thead", "time", "tr", "ul", "var", "video", "defs", "g", "marker",
	"mask", "pattern", "svg", "switch", "symbol", "feBlend", "feColorMatrix", "feComponentTransfer",
	"feComposite", "feConvolveMatrix", "feDiffuseLighting", "feDisplacementMap", "feFlood",
	"feGaussianBlur", "feImage", "feMerge", "feMorphology", "feOffset", "feSpecularLighting",
	"feTile", "feTurbulence", "linearGradient", "radialGradient", "stop", "circle", "ellipse",
	"image", "line", "path", "polygon", "polyline", "rect", "text", "use", "textPath", "tspan",
	"foreignObject", "clipPath",
}

CSS_MEDIA_FEATURES := [?]string {
	"width", "update", "scripting", "scan", "resolution", "prefers-reduced-transparency",
	"prefers-reduced-motion", "prefers-contrast", "prefers-color-scheme", "pointer",
	"overflow-inline", "overflow-block", "orientation", "monochrome", "min-width", "min-height",
	"max-width", "max-height", "inverted-colors", "hover", "height", "grid", "forced-colors",
	"display-mode", "device-width", "device-height", "device-aspect-ratio", "color-index",
	"color-gamut", "color", "aspect-ratio", "any-pointer", "any-hover",
}

CSS_PSEUDO_CLASSES := [?]string {
	"where", "visited", "valid", "user-invalid", "target-within", "target", "scope", "root", "right",
	"required", "read-write", "read-only", "placeholder-shown", "past", "out-of-range", "optional",
	"only-of-type", "only-child", "nth-of-type", "nth-last-of-type", "nth-last-col", "nth-last-child",
	"nth-col", "nth-child", "not", "local-link", "link", "left", "last-of-type", "last-child", "lang",
	"is", "invalid", "indeterminate", "in-range", "hover", "host-context", "host", "has", "future",
	"fullscreen", "focus-within", "focus-visible", "focus", "first-of-type", "first-child", "first",
	"enabled", "empty", "drop", "disabled", "dir", "defined", "default", "current", "checked",
	"blank", "any-link", "active",
}

CSS_PSEUDO_ELEMENTS := [?]string {
	"spelling-error", "slotted", "selection", "placeholder", "part", "marker", "grammar-error",
	"first-line", "first-letter", "cue-region", "cue", "before", "backdrop", "after",
}

CSS_ATTRIBUTES := [?]string {
	"zoom", "z-index", "y", "x", "writing-mode", "word-wrap", "word-spacing", "word-break",
	"will-change", "width", "widows", "white-space-collapse", "white-space", "voice-volume",
	"voice-stress", "voice-rate", "voice-range", "voice-pitch", "voice-family", "voice-duration",
	"voice-balance", "visibility", "view-transition-name", "view-timeline-name",
	"view-timeline-inset", "view-timeline-axis", "view-timeline", "vertical-align", "vector-effect",
	"user-select", "user-modify", "unicode-range", "unicode-bidi", "translate",
	"transition-timing-function", "transition-property", "transition-duration", "transition-delay",
	"transition-behavior", "transition", "transform-style", "transform-origin", "transform-box",
	"transform", "touch-action", "top", "timeline-scope", "text-wrap-style", "text-wrap-mode",
	"text-wrap", "text-underline-position", "text-underline-offset", "text-transform",
	"text-size-adjust", "text-shadow", "text-rendering", "text-overflow", "text-orientation",
	"text-justify", "text-indent", "text-emphasis-style", "text-emphasis-position",
	"text-emphasis-color", "text-emphasis", "text-decoration-thickness", "text-decoration-style",
	"text-decoration-skip-ink", "text-decoration-skip", "text-decoration-line",
	"text-decoration-color", "text-decoration", "text-combine-upright", "text-anchor",
	"text-align-last", "text-align-all", "text-align", "table-layout", "tab-size", "stroke-width",
	"stroke-opacity", "stroke-miterlimit", "stroke-linejoin", "stroke-linecap", "stroke-dashoffset",
	"stroke-dasharray", "stroke", "stop-opacity", "stop-color", "src", "speak-as", "speak",
	"shape-rendering", "shape-outside", "shape-margin", "shape-image-threshold", "scrollbar-width",
	"scrollbar-gutter", "scrollbar-color", "scroll-timeline-name", "scroll-timeline-axis",
	"scroll-timeline", "scroll-snap-type", "scroll-snap-stop", "scroll-snap-align",
	"scroll-padding-top", "scroll-padding-right", "scroll-padding-left",
	"scroll-padding-inline-start", "scroll-padding-inline-end", "scroll-padding-inline",
	"scroll-padding-bottom", "scroll-padding-block-start", "scroll-padding-block-end",
	"scroll-padding-block", "scroll-padding", "scroll-margin-top", "scroll-margin-right",
	"scroll-margin-left", "scroll-margin-inline-start", "scroll-margin-inline-end",
	"scroll-margin-inline", "scroll-margin-bottom", "scroll-margin-block-start",
	"scroll-margin-block-end", "scroll-margin-block", "scroll-margin", "scroll-behavior", "scale",
	"ruby-position", "ruby-align", "row-gap", "rotate", "right", "rest-before", "rest-after", "rest",
	"resize", "r", "quotes", "print-color-adjust", "position-visibility", "position-anchor",
	"position", "pointer-events", "place-self", "place-items", "place-content", "perspective-origin",
	"perspective", "pause-before", "pause-after", "pause", "paint-order", "page-break-inside",
	"page-break-before", "page-break-after", "page", "padding-top", "padding-right", "padding-left",
	"padding-inline-start", "padding-inline-end", "padding-inline", "padding-bottom",
	"padding-block-start", "padding-block-end", "padding-block", "padding", "overscroll-behavior-y",
	"overscroll-behavior-x", "overscroll-behavior-inline", "overscroll-behavior-block",
	"overscroll-behavior", "overlay", "overflow-y", "overflow-x", "overflow-wrap", "overflow-inline",
	"overflow-clip-margin", "overflow-block", "overflow-anchor", "overflow", "outline-width",
	"outline-style", "outline-offset", "outline-color", "outline", "orphans", "order", "opacity",
	"offset-rotate", "offset-position", "offset-path", "offset-distance", "offset-anchor", "offset",
	"object-position", "object-fit", "normal", "none", "nav-up", "nav-right", "nav-left", "nav-index",
	"nav-down", "mix-blend-mode", "min-width", "min-inline-size", "min-height", "min-block-size",
	"max-width", "max-inline-size", "max-height", "max-block-size", "math-style", "math-shift",
	"math-depth", "masonry-auto-flow", "mask-type", "mask-size", "mask-repeat", "mask-position",
	"mask-origin", "mask-mode", "mask-image", "mask-composite", "mask-clip", "mask-border-width",
	"mask-border-source", "mask-border-slice", "mask-border-repeat", "mask-border-outset",
	"mask-border-mode", "mask-border", "mask", "marks", "marker-start", "marker-mid", "marker-end",
	"marker", "margin-trim", "margin-top", "margin-right", "margin-left", "margin-inline-start",
	"margin-inline-end", "margin-inline", "margin-bottom", "margin-block-start", "margin-block-end",
	"margin-block", "margin", "list-style-type", "list-style-position", "list-style-image",
	"list-style", "line-height-step", "line-height", "line-break", "lighting-color", "letter-spacing",
	"left", "kerning", "justify-self", "justify-items", "justify-content", "isolation",
	"inset-inline-start", "inset-inline-end", "inset-inline", "inset-block-start", "inset-block-end",
	"inset-block", "inset-area", "inset", "inline-size", "initial-letter-align", "initial-letter",
	"ime-mode", "image-resolution", "image-rendering", "image-orientation", "icon", "hyphens",
	"hyphenate-limit-chars", "hyphenate-character", "height", "hanging-punctuation",
	"grid-template-rows", "grid-template-columns", "grid-template-areas", "grid-template",
	"grid-row-start", "grid-row-end", "grid-row", "grid-gap", "grid-column-start", "grid-column-end",
	"grid-column", "grid-auto-rows", "grid-auto-flow", "grid-auto-columns", "grid-area", "grid",
	"glyph-orientation-vertical", "glyph-orientation-horizontal", "gap", "forced-color-adjust",
	"font-weight", "font-variation-settings", "font-variant-position", "font-variant-numeric",
	"font-variant-ligatures", "font-variant-emoji", "font-variant-east-asian", "font-variant-caps",
	"font-variant-alternates", "font-variant", "font-synthesis-weight", "font-synthesis-style",
	"font-synthesis-small-caps", "font-synthesis-position", "font-synthesis", "font-style",
	"font-stretch", "font-smoothing", "font-smooth", "font-size-adjust", "font-size", "font-palette",
	"font-optical-sizing", "font-language-override", "font-kerning", "font-feature-settings",
	"font-family", "font-display", "font", "flow", "flood-opacity", "flood-color", "float",
	"flex-wrap", "flex-shrink", "flex-grow", "flex-flow", "flex-direction", "flex-basis", "flex",
	"filter", "fill-rule", "fill-opacity", "fill", "field-sizing", "enable-background", "empty-cells",
	"dominant-baseline", "display", "direction", "cy", "cx", "cursor", "cue-before", "cue-after",
	"cue", "counter-set", "counter-reset", "counter-increment", "corner-top-right-shape",
	"corner-top-left-shape", "corner-shape", "corner-bottom-right-shape", "corner-bottom-left-shape",
	"content-visibility", "content", "container-type", "container-name", "container",
	"contain-intrinsic-width", "contain-intrinsic-size", "contain-intrinsic-inline-size",
	"contain-intrinsic-height", "contain-intrinsic-block-size", "contain", "columns", "column-width",
	"column-span", "column-rule-width", "column-rule-style", "column-rule-color", "column-rule",
	"column-gap", "column-fill", "column-count", "color-scheme", "color-rendering", "color-profile",
	"color-interpolation-filters", "color-interpolation", "color", "clip-rule", "clip-path", "clip",
	"clear", "caret-color", "caption-side", "break-inside", "break-before", "break-after",
	"box-sizing", "box-shadow", "box-pack", "box-orient", "box-ordinal-group", "box-lines",
	"box-flex-group", "box-flex", "box-direction", "box-decoration-break", "box-align", "bottom",
	"border-width", "border-top-width", "border-top-style", "border-top-right-radius",
	"border-top-left-radius", "border-top-color", "border-top", "border-style",
	"border-start-start-radius", "border-start-end-radius", "border-spacing", "border-right-width",
	"border-right-style", "border-right-color", "border-right", "border-radius", "border-left-width",
	"border-left-style", "border-left-color", "border-left", "border-inline-width",
	"border-inline-style", "border-inline-start-width", "border-inline-start-style",
	"border-inline-start-color", "border-inline-start", "border-inline-end-width",
	"border-inline-end-style", "border-inline-end-color", "border-inline-end", "border-inline-color",
	"border-inline", "border-image-width", "border-image-source", "border-image-slice",
	"border-image-repeat", "border-image-outset", "border-image", "border-end-start-radius",
	"border-end-end-radius", "border-color", "border-collapse", "border-bottom-width",
	"border-bottom-style", "border-bottom-right-radius", "border-bottom-left-radius",
	"border-bottom-color", "border-bottom", "border-block-width", "border-block-style",
	"border-block-start-width", "border-block-start-style", "border-block-start-color",
	"border-block-start", "border-block-end-width", "border-block-end-style",
	"border-block-end-color", "border-block-end", "border-block-color", "border-block", "border",
	"block-size", "baseline-shift", "background-size", "background-repeat", "background-position-y",
	"background-position-x", "background-position", "background-origin", "background-image",
	"background-color", "background-clip", "background-blend-mode", "background-attachment",
	"background", "backface-visibility", "backdrop-filter", "aspect-ratio", "appearance",
	"animation-timing-function", "animation-timeline", "animation-range-start", "animation-range-end",
	"animation-range", "animation-play-state", "animation-name", "animation-iteration-count",
	"animation-fill-mode", "animation-duration", "animation-direction", "animation-delay",
	"animation-composition", "animation", "anchor-name", "all", "alignment-baseline", "align-self",
	"align-items", "align-content", "accent-color",
}

CSS_PSEUDO_SELECTORS := [?]string {
	"where", "visited", "valid", "user-invalid", "target-within", "target", "spelling-error",
	"slotted", "selection", "scope", "root", "right", "required", "read-write", "read-only",
	"placeholder-shown", "placeholder", "past", "part", "out-of-range", "optional", "only-of-type",
	"only-child", "nth-of-type", "nth-last-of-type", "nth-last-col", "nth-last-child", "nth-col",
	"nth-child", "not", "marker", "local-link", "link", "left", "last-of-type", "last-child", "lang",
	"is", "invalid", "indeterminate", "in-range", "hover", "host-context", "host", "has",
	"grammar-error", "future", "fullscreen", "focus-within", "focus-visible", "focus",
	"first-of-type", "first-line", "first-letter", "first-child", "first", "enabled", "empty", "drop",
	"disabled", "dir", "defined", "default", "current", "cue-region", "cue", "checked", "blank",
	"before", "backdrop", "any-link", "after", "active",
}

