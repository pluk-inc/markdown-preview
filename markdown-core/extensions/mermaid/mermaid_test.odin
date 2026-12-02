package mermaid

import "../../src/base"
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
	made, ok := figure("mermaid", "flowchart LR\n  A[Start] --> B{Is it?}\n  B -->|Yes| C[OK]\n", &look, context.allocator)
	defer delete(made.svg)
	testing.expect(t, ok)
	testing.expect(t, made.width > 100 && made.height > 40)
	testing.expect(t, strings.has_prefix(made.svg, "<svg "))
	// The colors of the theme, with the recipe of the web page, at the
	// start of the style of the root.
	style := made.svg[strings.index(made.svg, `style="`):]
	testing.expect(t, strings.has_prefix(style, `style="--diagram-bg:#f9f9f9;--diagram-fg:#000000;--diagram-muted:#646464;--diagram-line:#7d7d7d;`))
	testing.expect(t, strings.contains(style, "--diagram-surface:#f2f2f2;--diagram-surface-alt:#ededed;--diagram-border:#c7c7c7;--diagram-accent:#0068da;"))
	testing.expect(t, strings.contains(style, "--diagram-font:'Test Sans', sans-serif;--diagram-font-mono:'Test Mono', monospace;"))
	// One root only, and the style that the library wrote is still there.
	testing.expect_value(t, strings.count(made.svg, "<svg"), 1)
	testing.expect(t, strings.contains(made.svg, "--_bg:var(--diagram-bg,"))
	// Wider text is a wider figure: the widths are the measurer's.
	wide, wide_ok := figure("mermaid", "flowchart LR\n  A[Start with a much longer label] --> B{Is it?}\n  B -->|Yes| C[OK]\n", &look, context.allocator)
	defer delete(wide.svg)
	testing.expect(t, wide_ok && wide.width > made.width)
}

// A sequence diagram is a figure too: each type of the library is one.
@(test)
test_a_sequence_diagram_is_a_figure :: proc(t: ^testing.T) {
	look := test_look()
	made, ok := figure("mermaid", "sequenceDiagram\n  A->>B: hi\n", &look, context.allocator)
	defer delete(made.svg)
	testing.expect(t, ok && made.width > 0 && made.height > 0)
}

@(test)
test_what_is_no_figure :: proc(t: ^testing.T) {
	look := test_look()
	// A type that is not ported, an error, and no text: code blocks.
	for source in ([?]string{"classDiagram\n  class A\n", "flowchart LR\n  A-->\n", "", "  \n"}) {
		made, ok := figure("mermaid", source, &look, context.allocator)
		testing.expectf(t, !ok && made.svg == "", "a figure of %q", source)
	}
}

@(test)
test_the_mix_of_two_colors :: proc(t: ^testing.T) {
	testing.expect_value(t, mix({0, 0, 0, 255}, {255, 255, 255, 255}, 0.5), base.Color{128, 128, 128, 255})
	testing.expect_value(t, mix({200, 100, 0, 255}, {0, 0, 0, 255}, 1), base.Color{200, 100, 0, 255})
	// A clear color gives no color of its own.
	testing.expect_value(t, mix({255, 0, 0, 0}, {0, 0, 255, 255}, 0.5), base.Color{0, 0, 255, 128})
}
