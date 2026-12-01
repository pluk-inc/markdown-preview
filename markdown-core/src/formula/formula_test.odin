package formula

import "../base"
import "core:strings"
import "core:testing"

@(test)
a_fraction_has_glyphs_and_its_line :: proc(t: ^testing.T) {
	f, ok := layout(`\frac{a}{b}`, false)
	defer destroy(&f)
	testing.expect(t, ok)
	testing.expect_value(t, len(f.glyphs), 2)
	testing.expect_value(t, len(f.rects), 1)
	testing.expect(t, f.rects[0].rule)
	testing.expect(t, f.width > 0 && f.height > 0 && f.depth > 0)
	// The letters are of the italic font of math, in the color of the
	// text, and "a" is above the line of the fraction.
	testing.expect_value(t, f.glyphs[0].font, Font.Math_Italic)
	testing.expect_value(t, f.glyphs[0].char, 'a')
	testing.expect(t, themed(f.glyphs[0].color))
	testing.expect(t, f.glyphs[0].y < f.rects[0].y && f.rects[0].y < f.glyphs[1].y)
}

@(test)
the_display_style_is_larger :: proc(t: ^testing.T) {
	small, _ := layout(`\sum_{i=1}^{n} i`, false)
	large, _ := layout(`\sum_{i=1}^{n} i`, true)
	defer destroy(&small)
	defer destroy(&large)
	testing.expect(t, large.height + large.depth > small.height + small.depth)
}

@(test)
a_color_of_the_formula_stays :: proc(t: ^testing.T) {
	f, ok := layout(`\textcolor{red}{x} y`, false)
	defer destroy(&f)
	testing.expect(t, ok)
	testing.expect_value(t, f.glyphs[0].color, [4]u8{255, 0, 0, 255})
	testing.expect(t, themed(f.glyphs[1].color))
}

@(test)
a_long_brace_is_a_path :: proc(t: ^testing.T) {
	f, ok := layout(`\underbrace{a+b+c}_{n}`, true)
	defer destroy(&f)
	testing.expect(t, ok)
	testing.expect(t, len(f.paths) > 0)
	testing.expect(t, len(f.paths[0].commands) > 2)
	testing.expect_value(t, f.paths[0].commands[0].op, base.Step_Op.Move)
}

@(test)
the_forms_of_a_course_have_a_layout :: proc(t: ^testing.T) {
	for latex in ([]string {
			`x^2 + y_i`,
			`\frac{-b \pm \sqrt{b^2-4ac}}{2a}`,
			`\int_0^\infty e^{-x^2}\,dx = \frac{\sqrt{\pi}}{2}`,
			`\begin{pmatrix} a & b \\ c & d \end{pmatrix}`,
			`\begin{aligned} a &= b + c \\ &= d \end{aligned}`,
			`f(x) = \begin{cases} 1 & x > 0 \\ 0 & \text{otherwise} \end{cases}`,
			`\left( \frac{a}{b} \right)^{2} \hat{x} \vec{v} \mathbb{R} \mathcal{L}`,
			`\lim_{x \to 0} \frac{\sin x}{x} = 1`,
			`\ce{H2SO4 + 2NaOH -> Na2SO4 + 2H2O}`,
			`\nabla \times \mathbf{E} = -\frac{\partial \mathbf{B}}{\partial t}`,
		}) {
		f, ok := layout(latex, true)
		testing.expectf(t, ok, "%s: %s", latex, f.error)
		destroy(&f)
	}
}

@(test)
an_error_has_words_and_no_layout :: proc(t: ^testing.T) {
	for latex in ([]string{`\frac{1}{`, `\notacommand{x}`, `}{`, `\left( x`, "\xff\xfe"}) {
		f, ok := layout(latex, false)
		testing.expectf(t, !ok, "%s", latex)
		testing.expect(t, len(f.error) > 0)
		testing.expect_value(t, len(f.glyphs), 0)
		destroy(&f)
	}
	f, _ := layout(`\notacommand{x}`, false)
	defer destroy(&f)
	testing.expect(t, strings.contains(f.error, `\notacommand`))
}

@(test)
no_formula_is_an_empty_box :: proc(t: ^testing.T) {
	f, ok := layout("", false)
	defer destroy(&f)
	testing.expect(t, ok)
	testing.expect_value(t, f.width, 0)
}

@(test)
a_formula_that_is_too_long_is_an_error :: proc(t: ^testing.T) {
	latex := strings.repeat("x", MAX_SOURCE + 1)
	defer delete(latex)
	f, ok := layout(latex, false)
	defer destroy(&f)
	testing.expect(t, !ok)
}

@(test)
bytes_of_a_bad_form_are_refused :: proc(t: ^testing.T) {
	bytes :: proc(words: ..u32) -> []u8 {
		out := make([]u8, len(words) * 4, context.temp_allocator)
		for w, i in words {
			out[i * 4], out[i * 4 + 1], out[i * 4 + 2], out[i * 4 + 3] = u8(w), u8(w >> 8), u8(w >> 16), u8(w >> 24)
		}
		return out
	}
	f: Formula
	// A count of items with no item; a count of commands that the bytes
	// cannot hold; and more glyphs than the list said.
	testing.expect(t, !read(&f, bytes(0, 0, 0, 9, 0, 0, 0, 9), context.allocator))
	destroy(&f)
	testing.expect(t, !read(&f, bytes(0, 0, 0, 0, 0, 1, 0x7fffffff, 1, 3, 0, 0, 1, 0, 0x7fffffff), context.allocator))
	destroy(&f)
	testing.expect(t, !read(&f, bytes(0, 0, 0, 1, 1, 0, 0, 2, 0, 7, 97, 0, 0, 0, 0, 0, 7, 97, 0, 0, 0, 0), context.allocator))
	destroy(&f)
}

// Each example of the list of functions that KaTeX supports
// (docs/supported.md of KaTeX, one formula in a line) has a layout, but
// the ones with a command of `MISSING`. A formula that the web renderer
// of the app shows must show in the native page: a new version of the
// library that loses one fails here, and one that gains a command of
// `MISSING` says so.
@(test)
the_examples_of_katex_have_a_layout :: proc(t: ^testing.T) {
	// Not in the library. The web renderer has the first three, and
	// refuses "\includegraphics" (it gives KaTeX no `trust` option).
	// (The examples with "\VERT" are not in the file: that is a macro
	// that the page of the list defines for all of its formulas.)
	MISSING :: [?]string{`\reflectbox`, `\mathreflectbox`, `\mapsfrom`, `\includegraphics`}
	examples := string(#load("katex_supported.txt"))
	count := 0
	for latex in strings.split_lines_iterator(&examples) {
		if len(latex) == 0 {
			continue
		}
		count += 1
		expected := true
		for command in MISSING {
			expected &&= !strings.contains(latex, command)
		}
		f, ok := layout(latex, true)
		testing.expectf(t, ok == expected, "%s: %s", latex, ok ? "has a layout now: take its command out of MISSING" : f.error)
		destroy(&f)
	}
	testing.expect(t, count > 900)
}
