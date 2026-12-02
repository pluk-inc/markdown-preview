// Port of src/svg/root.ts.
package diagram_shared

import "core:strings"

// The weights of bold text, each set only in a diagram that has such text.
@(private = "file")
WEIGHTS := [3][2]string{{"tw", "title"}, {"hw", "heading"}, {"w", "bold"}}

// const RE_USED = /var\(--_(r|tw|hw|w)\)/g;
@(private = "file")
Used :: enum u8 {
	R,
	Tw,
	Hw,
	W,
}

@(private = "file")
used_aliases :: proc(content: string) -> bit_set[Used] {
	used: bit_set[Used]
	count := 0
	from := 0
	for {
		at := index_from(content, "var(--_", from)
		if at < 0 {
			break
		}
		rest := content[at + 7:]
		found: Maybe(Used)
		length := 0
		switch {
		case strings.has_prefix(rest, "r)"):
			found, length = .R, 2
		case strings.has_prefix(rest, "tw)"):
			found, length = .Tw, 3
		case strings.has_prefix(rest, "hw)"):
			found, length = .Hw, 3
		case strings.has_prefix(rest, "w)"):
			found, length = .W, 2
		}
		if name, ok := found.?; ok {
			if name not_in used {
				used += {name}
				count += 1
				if count == 4 {
					break
				}
			}
			from = at + 7 + length
		} else {
			from = at + 1
		}
	}
	return used
}

// The upstream's optional `accTitle` and `accDescr`: "" is absent, as the upstream tests
// them for truth.
Accessible :: struct {
	acc_title: string,
	acc_descr: string,
}

svg_document :: proc(
	type: string,
	width: f64,
	height: f64,
	font_size: f64,
	options: Render_Options,
	acc: Accessible,
	content: string,
) -> string {
	prefix := esc(options.id_prefix.? or_else "diagram")
	head := strings.builder_make()
	aria := strings.builder_make()
	if acc.acc_title != "" {
		strings.write_string(&head, `<title id="`)
		strings.write_string(&head, prefix)
		strings.write_string(&head, `-title">`)
		strings.write_string(&head, esc_text(acc.acc_title))
		strings.write_string(&head, "</title>")
		strings.write_string(&aria, ` aria-labelledby="`)
		strings.write_string(&aria, prefix)
		strings.write_string(&aria, `-title"`)
	}
	if acc.acc_descr != "" {
		strings.write_string(&head, `<desc id="`)
		strings.write_string(&head, prefix)
		strings.write_string(&head, `-desc">`)
		strings.write_string(&head, esc_text(acc.acc_descr))
		strings.write_string(&head, "</desc>")
		strings.write_string(&aria, ` aria-describedby="`)
		strings.write_string(&aria, prefix)
		strings.write_string(&aria, `-desc"`)
	}
	responsive, has_responsive := options.responsive.?
	fit := has_responsive && responsive == false ? "" : "max-width:100%;height:auto;"
	used := used_aliases(content)
	weights := strings.builder_make()
	if .R in used {
		strings.write_string(&weights, ";--_r:")
		strings.write_string(&weights, RADIUS)
	}
	ALIASES := [3]Used{.Tw, .Hw, .W}
	for alias, i in ALIASES {
		if alias in used {
			strings.write_string(&weights, ";--_")
			strings.write_string(&weights, WEIGHTS[i][0])
			strings.write_string(&weights, ":var(--diagram-")
			strings.write_string(&weights, WEIGHTS[i][1])
			strings.write_string(&weights, "-weight,bold)")
		}
	}
	w := js_number(width)
	h := js_number(height)
	return strings.concatenate(
		{
			`<svg xmlns="http://www.w3.org/2000/svg" class="diagram diagram-`,
			type,
			`" viewBox="0 0 `,
			w,
			" ",
			h,
			`" width="`,
			w,
			`" height="`,
			h,
			`" style="`,
			fit,
			ROOT_STYLE,
			strings.to_string(weights),
			esc(font_style(font_size, options.font_family, options.font_family_mono)),
			palette_style(),
			`" fill="var(--_fg)" role="graphics-document document" aria-roledescription="`,
			type,
			`"`,
			strings.to_string(aria),
			">",
			strings.to_string(head),
			content,
			"</svg>",
		},
	)
}
