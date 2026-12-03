package mermaid

import "../../pkg/diagram"
import "../../src/extension"
import "core:strings"
import "core:testing"

// A measurer of the tests: half of the size for each character.
@(private = "file")
half :: proc(data: rawptr, text: string, size: f32, style: extension.Text_Styles) -> f32 {
	return f32(strings.rune_count(text)) * size * (.Bold in style ? 0.6 : 0.5)
}

@(private = "file")
test_look :: proc() -> extension.Look {
	return {
		measure = {half, nil},
		font_size = 15,
		font_family = "Test Sans",
		mono_family = "Test Mono",
		text = {0, 0, 0, 255},
		background = {0xf9, 0xf9, 0xf9, 255},
		link = {0, 104, 218, 255},
	}
}

@(test)
test_a_flowchart_is_a_figure :: proc(t: ^testing.T) {
	look := test_look()
	made, result := figure("mermaid", "flowchart LR\n  A[Start] --> B{Is it?}\n  B -->|Yes| C[OK]\n", &look, context.allocator)
	defer delete(made.svg)
	testing.expect_value(t, result, extension.Made.Drawn)
	testing.expect(t, made.width > 100 && made.height > 40)
	testing.expect(t, strings.has_prefix(made.svg, "<svg "))
	// The colors of the theme, with the recipe of the web page, at the
	// start of the style of the root.
	style := made.svg[strings.index(made.svg, `style="`):]
	// A tone is the mix of the web page, which the SVG package makes with
	// no step to 8 bits, as WebKit does.
	testing.expect(t, strings.has_prefix(style, `style="--diagram-bg:#f9f9f9;--diagram-fg:#000000;--diagram-muted:color-mix(in srgb, #000000 60%, #f9f9f9);--diagram-line:color-mix(in srgb, #000000 50%, #f9f9f9);`))
	testing.expect(t, strings.contains(style, "--diagram-surface:color-mix(in srgb, #000000 3%, #f9f9f9);--diagram-surface-alt:color-mix(in srgb, #000000 5%, #f9f9f9);--diagram-border:color-mix(in srgb, #000000 20%, #f9f9f9);--diagram-accent:#0068da;"))
	testing.expect(t, strings.contains(style, "--diagram-font:'Test Sans', sans-serif;--diagram-font-mono:'Test Mono', monospace;"))
	// One root only, and the style that the library wrote is still there.
	testing.expect_value(t, strings.count(made.svg, "<svg"), 1)
	testing.expect(t, strings.contains(made.svg, "--_bg:var(--diagram-bg,"))
	// Wider text is a wider figure: the widths are the measurer's.
	wide, wide_result := figure("mermaid", "flowchart LR\n  A[Start with a much longer label] --> B{Is it?}\n  B -->|Yes| C[OK]\n", &look, context.allocator)
	defer delete(wide.svg)
	testing.expect(t, wide_result == .Drawn && wide.width > made.width)
}

// The chart colors of the look are the series variables, and a color
// with alpha 0 keeps the library's: no variable for it.
@(test)
test_the_chart_colors_are_the_series_variables :: proc(t: ^testing.T) {
	look := test_look()
	look.chart[0] = {0, 104, 218, 255}
	look.chart[2] = {0x32, 0x6d, 0x74, 255}
	look.critical = {0xc4, 0x1a, 0x16, 255}
	made, result := figure("mermaid", "sequenceDiagram\n  A->>B: hi\n", &look, context.allocator)
	defer delete(made.svg)
	testing.expect_value(t, result, extension.Made.Drawn)
	testing.expect(t, strings.contains(made.svg, "--diagram-series-1:#0068da;--diagram-series-3:#326d74;--diagram-critical:#c41a16;--diagram-radius:"))
	testing.expect(t, !strings.contains(made.svg, "--diagram-series-2:"))
	// No chart colors: no series variables.
	plain := test_look()
	none, _ := figure("mermaid", "sequenceDiagram\n  A->>B: hi\n", &plain, context.allocator)
	defer delete(none.svg)
	testing.expect(t, !strings.contains(none.svg, "--diagram-series-1:") && !strings.contains(none.svg, "--diagram-critical:"))
}

// A sequence diagram is a figure too: each type of the library is one.
@(test)
test_a_sequence_diagram_is_a_figure :: proc(t: ^testing.T) {
	look := test_look()
	made, result := figure("mermaid", "sequenceDiagram\n  A->>B: hi\n", &look, context.allocator)
	defer delete(made.svg)
	testing.expect(t, result == .Drawn && made.width > 0 && made.height > 0)
}

@(test)
test_what_is_no_figure :: proc(t: ^testing.T) {
	look := test_look()
	// A type that is not ported is a code block: the web page draws it. A type that is ported
	// is not, so the check holds while the types are ported one by one.
	for source in ([?]string{"classDiagram\n  class A\n", "gantt\n  title T\n", "wardley-beta\n", "venn-beta\n", "usecase-beta\n", "cynefin-beta\n"}) {
		type, ok, _ := diagram.detect_type(source)
		testing.expect(t, ok, source)
		made, result := figure("mermaid", source, &look, context.allocator)
		if diagram.registered(type) {
			testing.expectf(t, result != .Code, "%q: a ported type is not a code block", source)
		} else {
			testing.expectf(t, result == .Code && made.svg == "", "%q: a type that is not ported is a code block", source)
		}
		delete(made.svg)
	}
	made: extension.Figure
	result: extension.Made
	// An error: a message, with its place, as the web page has it.
	made, result = figure("mermaid", "flowchart LR\n  A -->\n", &look, context.allocator)
	testing.expect_value(t, result, extension.Made.Failed)
	testing.expect_value(t, made.failure, extension.Failure{kind = .Syntax, line = 2, column = 8})
	// A text of no type, and no text.
	made, result = figure("mermaid", "hello there\n", &look, context.allocator)
	testing.expect(t, result == .Failed && made.failure.kind == .Unsupported)
	for source in ([?]string{"", "  \n"}) {
		made, result = figure("mermaid", source, &look, context.allocator)
		testing.expect(t, result == .Failed && made.failure.kind == .Empty && made.svg == "")
	}
}
