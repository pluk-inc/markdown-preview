// The extension for Mermaid diagrams: a fenced code block of the
// language "mermaid" is a figure, which the diagram library
// (`pkg/diagram`) makes from its text as SVG. The core draws the SVG
// (`extension.Figure`). A text that the library cannot draw is a message
// in the place of the figure (an error, no text), or a code block (a type
// of diagram that the library knows but has not ported: none now, as all
// the types of the upstream are ported).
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
import "core:hash"
import "core:mem"
import "core:os"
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

// Makes the figure of the text of a block (`extension.Block.figure`). A
// text with an error, with no text, or of no type is a message in the
// place of the figure, as the web page shows it; a type that the library
// knows but has not ported yet stays code (the web page draws it: a
// message would say that the text is wrong).
figure :: proc(language, source: string, look: ^extension.Look, allocator: mem.Allocator) -> (made: extension.Figure, result: extension.Made) {
	sync.once_do(&registered, diagram.register_all)
	if len(strings.trim_space(source)) == 0 {
		made.failure.kind = .Empty
		return made, .Failed
	}
	options := diagram.Render_Options {
		measurer       = diagram.Text_Measurer{width = measure, data = look},
		font_family    = look.font_family,
		font_size      = f64(look.font_size),
		// The web page keeps the direction of the author: a figure is
		// made smaller to fit, not laid out again for a narrow window.
		auto_direction = false,
		// The ids of the drawing (gradients, clips, the seed of a
		// cynefin diagram), as the web page gives them, but from the
		// text of the block, so that a block keeps them at each draw.
		id_prefix      = fmt.tprintf("mdp-diagram-%x-", hash.fnv32a(transmute([]u8)source)),
		// Dates of a gantt chart in the zone of the system, as the web
		// page reads them.
		time_zone      = system_zone(),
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
		_, named := failed.type.?
		code, line, column := failed.code, failed.line, failed.column
		diagram.error_free(failed, context.temp_allocator)
		if code == .Unsupported_Diagram && named {
			return made, .Code
		}
		made.failure = {kind = failure_kind(code), line = line, column = column}
		return made, .Failed
	}
	ok: bool
	made.width, made.height, ok = view_box(svg)
	if !ok {
		return made, .Failed
	}
	made.svg = themed(svg, look, allocator)
	return made, .Drawn
}

// The kind of the message for the code of an error of the library: the
// ones that the web page has words for, and the words for all others.
@(private = "file")
failure_kind :: proc(code: diagram.Error_Code) -> extension.Failure_Kind {
	switch code {
	case .Unsupported_Diagram:
		return .Unsupported
	case .Syntax:
		return .Syntax
	case .Semantic:
		return .Semantic
	case .Limit:
		return .Limit
	case .Plain:
	}
	return .Other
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
// accent. The series of charts and the color of a critical part are the
// colors of the look that the host gave (the code colors of the web
// page); one with alpha 0 keeps the color of the library.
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
// A tone is written as the web page writes it, `color-mix(in srgb, text
// p%, background)`, and not as the color that the mix makes: the SVG
// package mixes it as WebKit does, with no step to 8 bits, so a tone with
// an opacity (a group at half of its color) is the same on the two pages.
// A tone that was rounded to 8 bits here was one step lighter there.
@(private = "file")
variables :: proc(b: ^strings.Builder, look: ^extension.Look) {
	TONES :: [?]struct {
		name:    string,
		percent: int, // of the text in the background; < 0 for the color of a link
	}{{"bg", 0}, {"fg", 100}, {"muted", 60}, {"line", 50}, {"surface", 3}, {"surface-alt", 5}, {"border", 20}, {"accent", -1}}
	for tone in TONES {
		fmt.sbprintf(b, "--diagram-%s:", tone.name)
		switch tone.percent {
		case -1:
			css_color(b, look.link)
		case 0:
			css_color(b, look.background)
		case 100:
			css_color(b, look.text)
		case:
			strings.write_string(b, "color-mix(in srgb, ")
			css_color(b, look.text)
			fmt.sbprintf(b, " %d%%, ", tone.percent)
			css_color(b, look.background)
			strings.write_byte(b, ')')
		}
		strings.write_byte(b, ';')
	}
	for c, i in look.chart {
		if c.a == 0 do continue
		fmt.sbprintf(b, "--diagram-series-%d:", i + 1)
		css_color(b, c)
		strings.write_byte(b, ';')
	}
	if look.critical.a != 0 {
		strings.write_string(b, "--diagram-critical:")
		css_color(b, look.critical)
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

// A color as CSS writes it: "#rrggbb", or "rgba(...)" with an alpha.
@(private = "file")
css_color :: proc(b: ^strings.Builder, c: base.Color) {
	if c.a == 255 {
		fmt.sbprintf(b, "#%02x%02x%02x", c.r, c.g, c.b)
	} else {
		fmt.sbprintf(b, "rgba(%d,%d,%d,%.6f)", c.r, c.g, c.b, f64(c.a) / 255)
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

// The time zone of the system, as JavaScript finds it: `TZ`, else the
// file /etc/localtime.
@(private = "file")
system_zone :: proc() -> string {
	if name, ok := os.lookup_env("TZ", context.temp_allocator); ok {
		return strings.trim_prefix(name, ":")
	}
	return "/etc/localtime"
}
