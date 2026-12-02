// The extension for Mermaid diagrams: a fenced code block of the
// language "mermaid" is a figure, which the diagram library
// (`pkg/diagram`) makes from its text as SVG. The core draws the SVG
// (`extension.Figure`). A text that the library cannot draw (an error, a
// type of diagram that is not ported yet: only flowcharts are) is no
// figure: the block stays a code block.
//
// The figure is made as the web page makes it
// (`md-preview/Rendering/MarkdownHTML+Mermaid.swift`): the text of the
// page at its size, the direction of the author kept, and the colors of
// the theme in the variables that the SVG reads, with the recipe of the
// web page (`MarkdownHTML.diagramColorVariables`).
package mermaid

import "../../pkg/diagram"
import shared "../../pkg/diagram/shared"
import "../../src/base"
import "../../src/extension"
import "core:fmt"
import "core:mem"
import "core:strconv"
import "core:strings"
import "core:sync"

BLOCK := extension.Block {
	name      = "mermaid",
	languages = {"mermaid"},
	figure    = figure,
}

// The types of diagram are given to the library one time, at the first
// figure.
@(private = "file")
registered: sync.Once

// Makes the figure of the text of a block (`extension.Block.figure`).
figure :: proc(language, source: string, look: ^extension.Look, allocator: mem.Allocator) -> (made: extension.Figure, ok: bool) {
	sync.once_do(&registered, diagram.register_all)
	if len(strings.trim_space(source)) == 0 {
		return
	}
	options := diagram.Render_Options {
		measurer       = diagram.Text_Measurer{width = measure, data = look},
		font_family    = look.font_family,
		font_size      = f64(look.font_size),
		// The web page keeps the direction of the author: a figure is
		// made smaller to fit, not laid out again for a narrow window.
		auto_direction = false,
	}
	svg, failed := diagram.render_into(source, options, context.temp_allocator)
	// The library keeps an arena for each thread that renders, until the
	// thread frees it. The core makes a figure on the threads of its host
	// (the main thread, and the queue of the frames: a thread of a pool,
	// which the system ends when it is idle), and only one time for each
	// block and style, so the arena goes after each figure and no thread
	// takes its arena with it when it ends.
	diagram.render_free()
	if failed != nil {
		diagram.error_free(failed, context.temp_allocator)
		return
	}
	made.width, made.height = view_box(svg) or_return
	made.svg = themed(svg, look, allocator)
	return made, true
}

// The width of a text of a diagram, with the measurer of the core: the
// data is the look. The library's sizes are of CSS pixels, which are the
// points of the page.
@(private = "file")
measure :: proc(data: rawptr, text: string, size: f64, style: shared.Style) -> f64 {
	look := (^extension.Look)(data)
	styles: extension.Text_Styles
	if .Bold in style {
		styles += {.Bold}
	}
	if .Italic in style {
		styles += {.Italic}
	}
	if .Mono in style {
		styles += {.Mono}
	}
	size := size
	if style & {.Sub, .Sup} != {} {
		size /= shared.SMALLER
	}
	return f64(look.measure.width(look.measure.data, text, f32(size), styles))
}

// The size of a drawing: the width and the height of the view box of its
// root.
@(private = "file")
view_box :: proc(svg: string) -> (width, height: f32, ok: bool) {
	MARK :: `viewBox="`
	start := strings.index(svg, MARK)
	if start < 0 {
		return
	}
	rest := svg[start + len(MARK):]
	end := strings.index_byte(rest, '"')
	if end < 0 {
		return
	}
	numbers := strings.fields(rest[:end], context.temp_allocator)
	if len(numbers) != 4 {
		return
	}
	width = strconv.parse_f32(numbers[2]) or_return
	height = strconv.parse_f32(numbers[3]) or_return
	return width, height, width > 0 && height > 0
}

// The SVG with the colors and the fonts of the look in the style of its
// root, which its shapes read (`--diagram-bg`, ...): the recipe of the
// web page. Each color is the color of the text mixed into the
// background of code at a fixed weight; the color of a link is the one
// accent. The series of charts and the color of a critical part read the
// colors of code (syntax colors) in the web page, which the style of the
// core does not have yet: they keep the colors of the library.
themed :: proc(svg: string, look: ^extension.Look, allocator: mem.Allocator) -> string {
	b := strings.builder_make(0, len(svg) + 512, allocator)
	ROOT :: `style="`
	at := strings.index(svg, ROOT)
	root_end := strings.index_byte(svg, '>')
	if at < 0 || (root_end >= 0 && at > root_end) {
		// A root with no style: one, after its name.
		at = strings.index(svg, "<svg")
		if at < 0 {
			strings.write_string(&b, svg)
			return strings.to_string(b)
		}
		at += len("<svg")
		strings.write_string(&b, svg[:at])
		strings.write_string(&b, ` style="`)
		variables(&b, look)
		strings.write_byte(&b, '"')
		strings.write_string(&b, svg[at:])
		return strings.to_string(b)
	}
	at += len(ROOT)
	strings.write_string(&b, svg[:at])
	variables(&b, look)
	strings.write_string(&b, svg[at:])
	return strings.to_string(b)
}

// The declarations of the variables of a look, each with a ";" after it.
@(private = "file")
variables :: proc(b: ^strings.Builder, look: ^extension.Look) {
	fg, bg := look.text, look.background
	COLORS :: [?]struct {
		name:   string,
		weight: f32, // of the text in the background; < 0 for the color of a link
	}{{"bg", 0}, {"fg", 1}, {"muted", 0.6}, {"line", 0.5}, {"surface", 0.03}, {"surface-alt", 0.05}, {"border", 0.2}, {"accent", -1}}
	for c in COLORS {
		color := c.weight < 0 ? look.link : mix(fg, bg, c.weight)
		fmt.sbprintf(b, "--diagram-%s:", c.name)
		css_color(b, color)
		strings.write_byte(b, ';')
	}
	// The other values of the web page: corners between those of inline
	// code and of a code block, and the weight of the headings of tables.
	strings.write_string(b, "--diagram-radius:6px;--diagram-title-weight:600;--diagram-heading-weight:600;")
	if len(look.font_family) > 0 {
		strings.write_string(b, "--diagram-font:")
		family(b, look.font_family, "sans-serif")
		strings.write_byte(b, ';')
	}
	if len(look.mono_family) > 0 {
		strings.write_string(b, "--diagram-font-mono:")
		family(b, look.mono_family, "monospace")
		strings.write_byte(b, ';')
	}
}

// `color-mix(in srgb, a weight, b)`: the two colors with their alpha,
// as CSS mixes them.
mix :: proc(a, b: base.Color, weight: f32) -> base.Color {
	alpha := f32(a.a) * weight + f32(b.a) * (1 - weight)
	if alpha <= 0 {
		return {}
	}
	out: base.Color
	for i in 0 ..< 3 {
		value := (f32(a[i]) * f32(a.a) * weight + f32(b[i]) * f32(b.a) * (1 - weight)) / alpha
		out[i] = u8(clamp(value + 0.5, 0, 255))
	}
	out.a = u8(clamp(alpha + 0.5, 0, 255))
	return out
}

// A color as CSS writes it: "#rrggbb", or "rgba(...)" with an alpha.
@(private = "file")
css_color :: proc(b: ^strings.Builder, c: base.Color) {
	if c.a == 255 {
		fmt.sbprintf(b, "#%02x%02x%02x", c.r, c.g, c.b)
	} else {
		fmt.sbprintf(b, "rgba(%d,%d,%d,%.3f)", c.r, c.g, c.b, f32(c.a) / 255)
	}
}

// A family of fonts in a style sheet: its name in quotes, and a family
// of CSS after it for a system that does not have the font. The quotes of
// the name and the marks of XML are written so that the value stays in
// the attribute.
@(private = "file")
family :: proc(b: ^strings.Builder, name, generic: string) {
	strings.write_byte(b, '\'')
	for r in name {
		switch r {
		case '\'', '\\':
			strings.write_byte(b, '\\')
			strings.write_rune(b, r)
		case '"':
			strings.write_string(b, "&quot;")
		case '&':
			strings.write_string(b, "&amp;")
		case '<':
			strings.write_string(b, "&lt;")
		case:
			strings.write_rune(b, r)
		}
	}
	strings.write_string(b, "', ")
	strings.write_string(b, generic)
}
