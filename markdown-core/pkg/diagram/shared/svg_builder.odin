// Port of src/svg/builder.ts.
package diagram_shared

import "core:strings"

// /[&<>"\x00-\x08\x0b\x0c\x0e-\x1f\x7f\ud800-\udfff\ufffe\uffff]/u tests for what esc()
// changes, and /[&<>"]|[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\ud800-\udfff\ufffe\uffff]+/gu is
// what it replaces: the four characters by their entities, and the others by nothing.
// A lone surrogate is three bytes of WTF-8 in the port (see `is_surrogate_at`).

// Removing these characters in esc() can make validated values unsafe.
// /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\ud800-\udfff\ufffe\uffff]/u
is_invalid_xml :: proc "contextless" (c: rune) -> bool {
	return(
		(c >= 0 && c <= 0x08) ||
		c == 0x0b ||
		c == 0x0c ||
		(c >= 0x0e && c <= 0x1f) ||
		c == 0x7f ||
		(c >= 0xd800 && c <= 0xdfff) ||
		c == 0xfffe ||
		c == 0xffff \
	)
}

@(private = "file")
needs_esc :: proc "contextless" (text: string) -> bool {
	for i in 0 ..< len(text) {
		c := text[i]
		switch c {
		case '&', '<', '>', '"', 0x00 ..= 0x08, 0x0b, 0x0c, 0x0e ..= 0x1f, 0x7f:
			return true
		case 0xef:
			// U+FFFE and U+FFFF are EF BF BE and EF BF BF.
			if i + 2 < len(text) && text[i + 1] == 0xbf && (text[i + 2] == 0xbe || text[i + 2] == 0xbf) {
				return true
			}
		case 0xed:
			if is_surrogate_at(text, i) {
				return true
			}
		}
	}
	return false
}

// Escapes text for XML and drops invalid XML characters and DEL.
esc :: proc(text: string) -> string {
	if !needs_esc(text) {
		return text
	}
	b := strings.builder_make(0, len(text) + 16)
	it := Runes{s = text}
	for r in next_rune(&it) {
		switch r {
		case '&':
			strings.write_string(&b, "&amp;")
		case '<':
			strings.write_string(&b, "&lt;")
		case '>':
			strings.write_string(&b, "&gt;")
		case '"':
			strings.write_string(&b, "&quot;")
		case:
			if !is_invalid_xml(r) {
				strings.write_rune(&b, r)
			}
		}
	}
	return strings.to_string(b)
}

// Escapes text that is only ever read as text: a tooltip, an accessible name, a `data-id`. Entity
// codes are turned into their characters first. A value that was checked before it is written,
// such as a style, a colour or a URL, must go through esc() instead, so that what was checked is
// what is written.
esc_text :: proc(text: string) -> string {
	return esc(decode_entities(text))
}

// The two decimals of a coordinate, by hundredths. Building the string from integers is much
// faster than converting a double.
//
// The upstream keeps the 100 endings in a table (FRACTION): "" for 0, ".5" for 50, ".05" for
// 5, ".25" for 25. The port writes the same ending.
@(private = "file")
write_fraction :: proc(b: ^strings.Builder, i: int) {
	if i == 0 {
		return
	}
	strings.write_byte(b, '.')
	if i % 10 == 0 {
		strings.write_byte(b, u8('0' + i / 10))
	} else {
		strings.write_byte(b, u8('0' + i / 10))
		strings.write_byte(b, u8('0' + i % 10))
	}
}

num :: proc(value: f64) -> string {
	n := js_round(value * 100)
	if n == 0 {
		return "0"
	}
	if n > 0 {
		if n < 1e11 {
			return hundredths(int(n), false)
		}
	} else if n > -1e11 {
		return hundredths(int(-n), true)
	}
	return js_number(n / 100)
}

// `q + FRACTION[n - q * 100]` for a count of hundredths under 1e11, with a minus before it
// for a negative number.
@(private = "file")
hundredths :: proc(n: int, negative: bool) -> string {
	q := n / 100
	b := strings.builder_make(0, 16)
	if negative {
		strings.write_byte(&b, '-')
	}
	strings.write_int(&b, q)
	write_fraction(&b, n - q * 100)
	return strings.to_string(b)
}

// Writes a measured label as SVG text centered on (cx, cy).
label_svg :: proc(label: Label, cx, cy: f64, attrs: string, icons: Maybe(Icon_Resolver) = nil) -> string {
	lines := label.lines
	if len(lines) == 0 {
		return ""
	}
	lh := label.line_height
	heights := label.heights
	shift := label.size * 0.35
	top := cy - label.height / 2

	if len(lines) == 1 && len(lines[0]) == 1 {
		only := lines[0][0]
		if only.icon == nil && only.math == nil && only.style == {} {
			return strings.concatenate(
				{
					"<text",
					attrs,
					` x="`,
					num(cx),
					`" y="`,
					num(top + lh / 2 + shift),
					`" text-anchor="middle">`,
					esc(only.text),
					"</text>",
				},
			)
		}
	}

	shared := shared_style(label)
	given := attrs
	math: Maybe(Math_Look)
	styled := text_style(attrs, shared)
	body := strings.builder_make()
	extra := strings.builder_make()
	for line, i in lines {
		h := len(heights) > 0 ? heights[i] : lh
		mid := top + h / 2
		y := mid + shift
		placed := false
		for span in line {
			if span.icon != nil || span.math != nil {
				placed = true
			}
		}
		if placed {
			x := cx - label.widths[i] / 2
			for span in line {
				if m, ok := span.math.?; ok {
					box := strings.concatenate(
						{
							`x="`,
							num(x),
							`" y="`,
							num(mid - m.height / 2),
							`" width="`,
							num(m.width),
							`" height="`,
							num(m.height),
							`"`,
						},
					)
					if math == nil {
						math = math_look(given)
					}
					look := math.?
					if halo, has_halo := look.halo.?; has_halo {
						strings.write_string(&extra, "<rect ")
						strings.write_string(&extra, box)
						strings.write_string(&extra, ` rx="2" fill="`)
						strings.write_string(&extra, halo)
						strings.write_string(&extra, `"/>`)
					} else {
						strings.write_string(&extra, math_svg(m, box, label.size, look.attrs))
					}
				} else if icon, has_icon := span.icon.?; has_icon {
					side := label.size * 1.1
					inner := ""
					if resolver, has := icons.?; has {
						inner, _ = resolver.resolve(resolver.data, icon)
					}
					strings.write_string(&extra, `<svg class="diagram-icon" data-icon="`)
					strings.write_string(&extra, esc_text(icon))
					strings.write_string(&extra, `" x="`)
					strings.write_string(&extra, num(x))
					strings.write_string(&extra, `" y="`)
					strings.write_string(&extra, num(mid - side / 2))
					strings.write_string(&extra, `" width="`)
					strings.write_string(&extra, num(side))
					strings.write_string(&extra, `" height="`)
					strings.write_string(&extra, num(side))
					strings.write_string(
						&extra,
						`" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">`,
					)
					strings.write_string(&extra, inner)
					strings.write_string(&extra, "</svg>")
				} else if span.text != "" {
					strings.write_string(&body, `<tspan x="`)
					strings.write_string(&body, num(x))
					strings.write_string(&body, `" y="`)
					strings.write_string(&body, num(y))
					strings.write_string(&body, `" text-anchor="start"`)
					strings.write_string(&body, span_style(span.style - shared))
					strings.write_byte(&body, '>')
					strings.write_string(&body, esc(span.text))
					strings.write_string(&body, "</tspan>")
				}
				x += span.width
			}
		} else {
			for span, j in line {
				strings.write_string(&body, "<tspan")
				if j == 0 {
					strings.write_string(&body, ` x="`)
					strings.write_string(&body, num(cx))
					strings.write_string(&body, `" y="`)
					strings.write_string(&body, num(y))
					strings.write_byte(&body, '"')
				}
				strings.write_string(&body, span_style(span.style - shared))
				strings.write_byte(&body, '>')
				strings.write_string(&body, esc(span.text))
				strings.write_string(&body, "</tspan>")
			}
			if len(line) == 0 {
				strings.write_string(&body, `<tspan x="`)
				strings.write_string(&body, num(cx))
				strings.write_string(&body, `" y="`)
				strings.write_string(&body, num(y))
				strings.write_string(&body, `"> </tspan>`)
			}
		}
		top += h
	}
	return strings.concatenate(
		{"<text", styled, ` text-anchor="middle" xml:space="preserve">`, strings.to_string(body), "</text>", strings.to_string(extra)},
	)
}

// / fill="([^"]*)"/ and / stroke="([^"]*)"/ and / style="([^"]*)"/: the value of the first
// attribute of that name (with the space before it), or false.
@(private = "file")
attr_value :: proc(attrs: string, prefix: string) -> (string, bool) {
	from := 0
	for {
		at := index_from(attrs, prefix, from)
		if at == -1 {
			return "", false
		}
		start := at + len(prefix)
		end := strings.index_byte(attrs[start:], '"')
		if end != -1 {
			return attrs[start:start + end], true
		}
		from = at + 1
	}
}

// /(?:^|;)\s*fill:([^;]*)/ and /(?:^|;)\s*opacity:([^;]*)/: the value of the first
// declaration of that name, or false.
@(private = "file")
style_value :: proc(style: string, name: string) -> (string, bool) {
	at := 0
	for {
		i := at
		for i < len(style) {
			r := rune_at(style, i)
			if !is_space(r) {
				break
			}
			i += len_rune(r)
		}
		if strings.has_prefix(style[i:], name) && i + len(name) < len(style) + 1 && strings.has_prefix(style[i + len(name):], ":") {
			start := i + len(name) + 1
			end := strings.index_byte(style[start:], ';')
			return style[start:end == -1 ? len(style) : start + end], true
		}
		next := strings.index_byte(style[at:], ';')
		if next == -1 {
			return "", false
		}
		at += next + 1
	}
}

// The bytes of a rune in UTF-8.
len_rune :: proc "contextless" (r: rune) -> int {
	switch {
	case r < 0x80:
		return 1
	case r < 0x800:
		return 2
	case r < 0x10000:
		return 3
	}
	return 4
}

// Copy only color and opacity to preserve measured math dimensions.
// Use a solid patch for the cluster title's outline to hide edges behind math.
Math_Look :: struct {
	attrs: string,
	halo:  Maybe(string),
}

@(private = "file")
math_look :: proc(attrs: string) -> Math_Look {
	style, _ := attr_value(attrs, ` style="`)
	fill, found := style_value(style, "fill")
	if !found {
		fill, _ = attr_value(attrs, ` fill="`)
	}
	fill = js_trim(fill)
	if fill == "none" {
		stroke, has_stroke := attr_value(attrs, ` stroke="`)
		return {attrs = "", halo = has_stroke ? stroke : "none"}
	}
	opacity, _ := style_value(style, "opacity")
	opacity = js_trim(opacity)
	return {
		attrs = strings.concatenate(
			{
				fill == "" ? "" : ` color="`,
				fill,
				fill == "" ? "" : `"`,
				opacity != "" ? ` opacity="` : "",
				opacity,
				opacity != "" ? `"` : "",
			},
		),
	}
}

// Resolver markup is trusted.
@(private = "file")
math_svg :: proc(math: Math_Markup, box: string, size: f64, attrs: string) -> string {
	if !math.html {
		return strings.concatenate({`<svg class="diagram-math" `, box, ` overflow="visible"`, attrs, ">", math.markup, "</svg>"})
	}
	return strings.concatenate(
		{
			`<foreignObject class="diagram-math" `,
			box,
			` overflow="visible"`,
			attrs,
			">",
			`<div xmlns="http://www.w3.org/1999/xhtml" style="display:flex;align-items:center;justify-content:center;width:100%;height:100%;font-size:`,
			num(size),
			`px;line-height:normal;white-space:nowrap">`,
			math.markup,
			"</div>",
			"</foreignObject>",
		},
	)
}

@(private = "file")
BOLD_ATTR :: ` font-weight="var(--_w)"`
@(private = "file")
ITALIC_ATTR :: ` font-style="italic"`
@(private = "file")
UNDERLINE_ATTR :: ` text-decoration="underline"`
@(private = "file")
MONO_ATTR :: ` font-family="var(--_fm)"`
@(private = "file")
SUB_ATTR :: ` baseline-shift="sub" font-size="smaller"`
@(private = "file")
SUP_ATTR :: ` baseline-shift="super" font-size="smaller"`

span_style :: proc(style: Style) -> string {
	if style == {} {
		return ""
	}
	return strings.concatenate(
		{
			.Bold in style ? BOLD_ATTR : "",
			.Italic in style ? ITALIC_ATTR : "",
			.Mono in style ? MONO_ATTR : "",
			.Underline in style ? UNDERLINE_ATTR : "",
			.Sub in style ? SUB_ATTR : .Sup in style ? SUP_ATTR : "",
		},
	)
}

// The emphasis every span of a label has. It is written once, on the text element, where a
// CSS rule for the label reaches it.
shared_style :: proc(label: Label) -> Style {
	shared := Style{.Bold, .Italic, .Mono}
	any := false
	for line in label.lines {
		for span in line {
			if span.icon != nil || span.text == "" {
				continue
			}
			shared &= span.style
			any = true
		}
	}
	return any ? shared : {}
}

// Adds that emphasis to a text element's attributes, unless they give a weight of their own.
text_style :: proc(attrs: string, shared: Style) -> string {
	if shared == {} {
		return attrs
	}
	return strings.concatenate(
		{
			attrs,
			.Bold in shared && !strings.contains(attrs, ` font-weight="`) ? BOLD_ATTR : "",
			.Italic in shared && !strings.contains(attrs, ` font-style="`) ? ITALIC_ATTR : "",
			.Mono in shared && !strings.contains(attrs, ` font-family="`) ? MONO_ATTR : "",
		},
	)
}
