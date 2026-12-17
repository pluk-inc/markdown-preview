package layout

import "../base"
import "../document"
import "../text"
import "core:testing"

// The styles that only raw HTML gives: a line under the text, a color
// behind it, the look of a key, and text that is smaller, raised, or
// lowered.

@(private = "file")
Fixture :: struct {
	doc:   document.Document,
	style: base.Style,
	page:  Layout,
}

@(private = "file")
setup :: proc(f: ^Fixture, source: string, width: f32) {
	f.doc = document.parse(source)
	f.style = base.Style {
		body_font    = text.font_system(.Regular, 15),
		bold_font    = text.font_system(.Bold, 15),
		heading_font = text.font_system(.Semibold, 15),
		code_font    = text.font_system(.Mono, 15),
		body_size    = 15,
		line_height  = 1.6,
		page_padding = 40,
		// Colors that differ, so a test can tell which one a record has.
		text = {9, 9, 9, 255},
		code_background = {1, 1, 1, 255},
		rule = {4, 4, 4, 255},
	}
	begin(&f.page, &f.doc, f.style, width)
	lay_out(&f.page, -1e30, 1e30, 0)
}

@(private = "file")
teardown :: proc(f: ^Fixture) {
	destroy(&f.page)
	document.destroy(&f.doc)
	for font in ([4]base.Font{f.style.body_font, f.style.bold_font, f.style.heading_font, f.style.code_font}) {
		text.font_release(font)
	}
}

// The records of the first block.
@(private = "file")
decor_of :: proc(f: ^Fixture) -> []Decor {
	part := &f.page.parts[0]
	box := part.boxes[0]
	return part.decor[box.decor_first:box.decor_end]
}

@(test)
test_a_line_under_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "a <u>under</u> b\n", 600)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	decor := decor_of(&f)
	testing.expect_value(t, len(decor), 1)
	if len(decor) != 1 {
		return
	}
	line := decor[0]
	// Over the selection as the text is, in the color of the text, one
	// point thick, below the line that the text stands on.
	testing.expect(t, line.above)
	testing.expect_value(t, line.color, f.style.text)
	testing.expect_value(t, line.h, 1)
	testing.expect(t, line.w > 0)
	part := &f.page.parts[0]
	first := part.lines[part.boxes[0].line_first]
	baseline := line_baseline(first.top, first.height, first.line.ascent, first.line.descent)
	testing.expect(t, line.y > baseline, "below the line that the text stands on")
}

@(test)
test_a_color_behind_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "a <mark>marked</mark> b\n", 600)
	defer teardown(&f)
	decor := decor_of(&f)
	testing.expect_value(t, len(decor), 1)
	if len(decor) != 1 {
		return
	}
	// Behind the text, with no edge, in the web page's yellow when the
	// host gives no color.
	testing.expect(t, !decor[0].above)
	testing.expect_value(t, decor[0].kind, Decor_Kind.Fill)
	testing.expect_value(t, decor[0].color, HIGHLIGHT_COLOR)
	testing.expect_value(t, decor[0].edge, base.Color{})
}

// "<kbd>" is a group of inline code with the look of a key: a box with
// an edge on a box of the color of the edge, lower by a line.
@(test)
test_a_key :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Press <kbd>Cmd</kbd> now\n", 600)
	defer teardown(&f)
	decor := decor_of(&f)
	testing.expect_value(t, len(decor), 2)
	if len(decor) != 2 {
		return
	}
	under, key := decor[0], decor[1]
	testing.expect_value(t, under.color, f.style.rule)
	// With the edge too: its bottom shows below the edge of the key.
	testing.expect_value(t, under.edge, f.style.rule)
	testing.expect_value(t, key.color, f.style.code_background)
	testing.expect_value(t, key.edge, f.style.rule)
	testing.expect_value(t, under.x, key.x)
	testing.expect_value(t, under.w, key.w)
	testing.expect_value(t, under.y, key.y + 1)
	// And as inline code: the same box, with no key below it.
	code: Fixture
	setup(&code, "Press <code>Cmd</code> now\n", 600)
	defer teardown(&code)
	boxes := decor_of(&code)
	testing.expect_value(t, len(boxes), 1)
	if len(boxes) == 1 {
		testing.expect_value(t, boxes[0].x, key.x)
		testing.expect_value(t, boxes[0].w, key.w)
	}
}

// A line under text and a color behind it go on in each line that the
// text wraps to.
@(test)
test_styles_on_each_line :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "<u><mark>one two three four five six seven eight nine ten eleven twelve</mark></u>\n", 180)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	box := part.boxes[0]
	lines := box.line_end - box.line_first
	testing.expect(t, lines > 1)
	under, behind := 0, 0
	for d in decor_of(&f) {
		if d.above {
			under += 1
		} else {
			behind += 1
		}
	}
	testing.expect_value(t, under, lines)
	testing.expect_value(t, behind, lines)
}

@(test)
test_small_raised_and_lowered_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "x\n", 600)
	defer teardown(&f)
	l := &f.page
	size :: proc(l: ^Layout, style: document.Inline_Set) -> f32 {
		return span_sized_font(l, style, 15, false).size
	}
	testing.expect_value(t, size(l, {.Super}), 15 * NOTE_SIZE)
	testing.expect_value(t, size(l, {.Sub}), 15 * NOTE_SIZE)
	testing.expect_value(t, size(l, {.Small}), 15 * SMALL_SIZE)
	testing.expect_value(t, size(l, {.Sub, .Code}), 15 * NOTE_SIZE * 0.9)
	testing.expect_value(t, span_raise({.Super}, 15), NOTE_RAISE * 15)
	testing.expect_value(t, span_raise({.Note}, 15), NOTE_RAISE * 15)
	testing.expect_value(t, span_raise({.Sub}, 15), -SUB_DROP * 15)
	testing.expect_value(t, span_raise({.Small}, 15), 0)
}

// One box behind the highlighted spans that touch, also over a change
// of style in the "<mark>".
@(test)
test_one_color_behind_a_mark_with_styles :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "a <mark>one <b>two</b> <i>three</i></mark> b\n", 600)
	defer teardown(&f)
	decor := decor_of(&f)
	testing.expect_value(t, len(decor), 1)
}

// The box of code in "<sup>" stands with its raised glyphs, not on the
// line of the text.
@(test)
test_a_raised_code_box :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "x<code>c</code>\n\nx<sup><code>c</code></sup>\n", 600)
	defer teardown(&f)
	part := &f.page.parts[0]
	plain := part.decor[part.boxes[0].decor_first]
	raised := part.decor[part.boxes[1].decor_first]
	plain_line := part.lines[part.boxes[0].line_first]
	raised_line := part.lines[part.boxes[1].line_first]
	plain_bottom := plain.y + plain.h - line_baseline(plain_line.top, plain_line.height, plain_line.line.ascent, plain_line.line.descent)
	raised_bottom := raised.y + raised.h - line_baseline(raised_line.top, raised_line.height, raised_line.line.ascent, raised_line.line.descent)
	testing.expect(t, raised_bottom < plain_bottom - 15 * NOTE_RAISE * 0.9, "above the line of the text")
}

// Two keys side by side are two keys.
@(test)
test_two_keys_side_by_side :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Press <kbd>Ctrl</kbd><kbd>C</kbd>\n", 600)
	defer teardown(&f)
	testing.expect_value(t, len(decor_of(&f)), 4)
}

// A line under one span in a "<mark>" ends with that span; the color
// behind goes on.
@(test)
test_a_line_under_part_of_a_mark :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "<mark><u>one</u> two three</mark>\n", 600)
	defer teardown(&f)
	decor := decor_of(&f)
	testing.expect_value(t, len(decor), 2)
	if len(decor) == 2 {
		behind, under := decor[0], decor[1]
		if behind.above {
			behind, under = under, behind
		}
		testing.expect(t, under.above && !behind.above)
		testing.expect(t, under.w < behind.w / 2, "the line is under \"one\" only")
	}
}

// Text that goes from right to left has its line under it and its color
// behind it at their full width.
@(test)
test_styles_of_right_to_left_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "<u>שלום עולם</u> <mark>مرحبا بالعالم</mark>\n", 600)
	defer teardown(&f)
	decor := decor_of(&f)
	testing.expect_value(t, len(decor), 2)
	for d in decor {
		testing.expect(t, d.w > 20, "as wide as the words")
	}
}

// Other styles in a key are in the same key: one box and the one under
// it.
@(test)
test_styles_in_a_key :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Press <kbd>A<b>B</b>C</kbd> and `x<b>`\n", 600)
	defer teardown(&f)
	decor := decor_of(&f)
	// The key (two boxes) and the box of the code.
	testing.expect_value(t, len(decor), 3)
}

// Inline code and a key in text that goes from right to left are as
// wide as their text.
@(test)
test_code_in_right_to_left_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "שלום `עולם` <kbd>مرحبا</kbd>\n", 600)
	defer teardown(&f)
	decor := decor_of(&f)
	testing.expect_value(t, len(decor), 3)
	for d in decor {
		testing.expect(t, d.w > 20, "as wide as the words")
	}
}

// The color behind highlighted text is over the box of code, in code
// and round it.
@(test)
test_a_mark_and_code :: proc(t: ^testing.T) {
	for source in ([]string{"<mark>a <code>b</code></mark>\n", "<mark><code>a</code> b</mark>\n", "<code>a <mark>b</mark></code>\n"}) {
		f: Fixture
		setup(&f, source, 600)
		decor := decor_of(&f)
		testing.expect_value(t, len(decor), 2)
		if len(decor) == 2 {
			testing.expect_value(t, decor[1].color, HIGHLIGHT_COLOR)
		}
		teardown(&f)
	}
}

// The box of code round raised text and text on the line covers both.
@(test)
test_a_box_of_code_round_raised_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "<code><sup>2</sup>x</code> and <code>x</code>\n", 600)
	defer teardown(&f)
	decor := decor_of(&f)
	testing.expect_value(t, len(decor), 2)
	if len(decor) == 2 {
		mixed, plain := decor[0], decor[1]
		testing.expect(t, mixed.y + mixed.h >= plain.y + plain.h - 0.01, "down to the bottom of the plain box")
		testing.expect(t, mixed.y < plain.y, "up over the raised text")
	}
}
