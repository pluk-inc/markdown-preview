package layout

import "../base"
import "../document"
import "../text"
import "core:testing"

@(private = "file")
BAR :: base.Color{9, 9, 9, 255}

// The bars of the quotes (`push_containers`) of a layout of a source:
// the box of each block, and the bars of each box.
@(private = "file")
quote_bars :: proc(t: ^testing.T, source: string, f: proc(t: ^testing.T, l: ^Layout)) {
	doc := document.parse(source)
	defer document.destroy(&doc)
	style := base.Style {
		body_font    = text.font_system(.Regular, 15),
		bold_font    = text.font_system(.Bold, 15),
		heading_font = text.font_system(.Semibold, 15),
		code_font    = text.font_system(.Mono, 15),
		body_size    = 15,
		line_height  = 1.6,
		page_padding = 40,
		quote_bar    = BAR,
	}
	defer for font in ([4]base.Font{style.body_font, style.bold_font, style.heading_font, style.code_font}) {
		text.font_release(font)
	}
	l: Layout
	begin(&l, &doc, style, 600)
	defer destroy(&l)
	lay_out(&l, -1e30, 1e9, 0)
	testing.expect_value(t, check(&l), "")
	f(t, &l)
}

// The bars of the box of a block.
@(private = "file")
bars_of :: proc(l: ^Layout, slot: int) -> [dynamic]Decor {
	part := &l.parts[0]
	box := part.boxes[slot]
	out := make([dynamic]Decor, context.temp_allocator)
	for d in part.decor[box.decor_first:box.decor_end] {
		if d.kind == .Bar {
			append(&out, d)
		}
	}
	return out
}

// A quote of two paragraphs has one bar: the bar of the second reaches up
// to the bottom of the first. Two quotes have two, with the space
// between them.
@(test)
test_a_quote_of_two_paragraphs_has_one_bar :: proc(t: ^testing.T) {
	quote_bars(t, "> a\n>\n> b\n", proc(t: ^testing.T, l: ^Layout) {
		first, second := bars_of(l, 0), bars_of(l, 1)
		if testing.expect(t, len(first) == 1 && len(second) == 1) {
			testing.expect(t, abs(second[0].y - (first[0].y + first[0].h)) < 0.01)
			// One bar: round at its top and at its bottom only.
			testing.expect_value(t, first[0].corners, bit_set[Corner;u8]{.Top_Left, .Top_Right})
			testing.expect_value(t, second[0].corners, bit_set[Corner;u8]{.Bottom_Left, .Bottom_Right})
			testing.expect_value(t, second[0].x, first[0].x)
		}
	})
	quote_bars(t, "> a\n\n> b\n", proc(t: ^testing.T, l: ^Layout) {
		first, second := bars_of(l, 0), bars_of(l, 1)
		if testing.expect(t, len(first) == 1 && len(second) == 1) {
			testing.expect(t, second[0].y - (first[0].y + first[0].h) > 1)
			testing.expect_value(t, first[0].corners, bit_set[Corner;u8]{.Top_Left, .Top_Right, .Bottom_Left, .Bottom_Right})
			testing.expect_value(t, second[0].corners, bit_set[Corner;u8]{.Top_Left, .Top_Right, .Bottom_Left, .Bottom_Right})
			testing.expect(t, abs(second[0].y - l.parts[0].boxes[1].top) < 0.01)
		}
	})
}

// A list in a quote has the bar of the quote at the left of its items, as
// a quote that is not in a list has it; a quote in a list has its bar
// inside the item.
@(test)
test_the_bar_of_a_quote_is_where_the_quote_starts :: proc(t: ^testing.T) {
	quote_bars(t, "> a\n>\n> - b\n", proc(t: ^testing.T, l: ^Layout) {
		para, item := bars_of(l, 0), bars_of(l, 1)
		if testing.expect(t, len(para) == 1 && len(item) == 1) {
			testing.expect_value(t, item[0].x, para[0].x)
			testing.expect_value(t, item[0].x, l.column_x)
		}
	})
	quote_bars(t, "- > a\n", proc(t: ^testing.T, l: ^Layout) {
		bars := bars_of(l, 0)
		if testing.expect(t, len(bars) == 1) {
			testing.expect_value(t, bars[0].x, l.column_x + l.m.list_indent)
		}
	})
}

// A block in more quotes than it knows the kinds of (`document.NEST_MOST`)
// has a bar for each quote: code in 40 quotes grows its card and all of
// its bars.
@(test)
test_code_in_many_quotes_has_a_bar_for_each :: proc(t: ^testing.T) {
	source := "> > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > ```\n> > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > > code\n"
	quote_bars(t, source, proc(t: ^testing.T, l: ^Layout) {
		testing.expect_value(t, len(bars_of(l, 0)), 40)
	})
}
