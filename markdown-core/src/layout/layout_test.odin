package layout

import "../base"
import "../document"
import "../text"
import "core:fmt"
import "core:math"
import "core:math/rand"
import "core:strings"
import "core:testing"
import "core:unicode/utf8"

@(private = "file")
SOURCE :: "# Title\n\nFirst paragraph with `code` and some more words to wrap over lines.\n\n- one\n- two\n\n```\nline 1\n\n\n\n\nline 6\n```\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nLast é 😀 paragraph.\n"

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
		code_background = {1, 1, 1, 255},
		code_border = {2, 2, 2, 255},
		code_block = {3, 3, 3, 255},
		rule = {4, 4, 4, 255},
	}
	begin(&f.page, &f.doc, f.style, width)
}

@(private = "file")
teardown :: proc(f: ^Fixture) {
	destroy(&f.page)
	document.destroy(&f.doc)
	for font in ([4]base.Font{f.style.body_font, f.style.bold_font, f.style.heading_font, f.style.code_font}) {
		text.font_release(font)
	}
}

// Lays out from the top of the page down to a height, as a reader does
// who goes down the document.
@(private = "file")
step :: proc(l: ^Layout, until: f64) -> bool {
	return lay_out(l, -1e30, until, 0)
}

// The selection of all of the document.
@(private = "file")
all :: proc(l: ^Layout) -> document.Selection {
	return document.select_all(l.doc)
}

// The records of a document that has one part: its tops count from the
// top of the page.
@(private = "file")
only :: proc(l: ^Layout) -> ^Part {
	assert(len(l.parts) == 1)
	return &l.parts[0]
}

@(test)
test_boxes_go_down_the_page :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, SOURCE, 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	testing.expect(t, done(&f.page))
	testing.expect_value(t, len(only(&f.page).boxes), f.doc.count)
	bottom: f32
	for box in only(&f.page).boxes {
		testing.expect(t, box.top >= bottom)
		testing.expect(t, box.bottom > box.top)
		bottom = box.bottom
	}
	testing.expect(t, f.page.content_height > f64(bottom))
}

@(test)
test_steps_give_the_same_layout :: proc(t: ^testing.T) {
	whole, parts: Fixture
	setup(&whole, SOURCE, 600)
	defer teardown(&whole)
	setup(&parts, SOURCE, 600)
	defer teardown(&parts)
	step(&whole.page, 1e30)
	for until: f64 = 40; !done(&parts.page); until += 40 {
		step(&parts.page, until)
	}
	testing.expect_value(t, len(only(&parts.page).lines), len(only(&whole.page).lines))
	testing.expect_value(t, parts.page.content_height, whole.page.content_height)
}

@(test)
test_narrow_page_has_more_lines :: proc(t: ^testing.T) {
	wide, narrow: Fixture
	setup(&wide, SOURCE, 900)
	defer teardown(&wide)
	setup(&narrow, SOURCE, 260)
	defer teardown(&narrow)
	step(&wide.page, 1e30)
	step(&narrow.page, 1e30)
	testing.expect(t, len(only(&narrow.page).lines) > len(only(&wide.page).lines))
}

@(test)
test_select_all_copies_the_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, SOURCE, 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	out: [dynamic]u8
	defer delete(out)
	document.selection_text(&f.doc, all(&f.page), &out)
	expected := "Title\nFirst paragraph with code and some more words to wrap over lines.\none\ntwo\nline 1\n\n\n\n\nline 6\na\nb\n1\n2\nLast é 😀 paragraph."
	testing.expect_value(t, string(out[:]), expected)
}

@(test)
test_hit_test_finds_the_line :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, SOURCE, 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	// A point in the last line gives a position in the last paragraph, on a
	// character boundary of its UTF-8 text.
	last := only(&f.page).lines[len(only(&f.page).lines) - 1]
	para := &only(&f.page).paras[last.para]
	pos, ok := hit_test(&f.page, last.x + last.line.width - 1, f64(last.top + 2))
	testing.expect(t, ok)
	testing.expect(t, document.text_at(&f.doc, pos) == para.src)
	testing.expect(t, pos.byte > 0 && pos.byte <= len(para.src.bytes))
	// A point far below the page still gives the last line.
	below, _ := hit_test(&f.page, 0, f.page.content_height + 5000)
	testing.expect(t, document.text_at(&f.doc, below) == para.src)
}

@(test)
test_hit_test_looks_past_blocks_without_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "***\n\n***\n\ntext\n", 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	_, ok := hit_test(&f.page, 100, f64(only(&f.page).boxes[0].top))
	testing.expect(t, ok)
}

@(test)
test_marker_of_an_item_that_starts_with_code :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "1. ```\n   code\n   ```\n", 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	markers := 0
	for para in only(&f.page).paras {
		if para.src == nil {
			markers += 1
		}
	}
	testing.expect_value(t, markers, 1)
}

@(test)
test_display_makes_quads_only_for_the_range :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, SOURCE, 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, 2)
	rects, glyphs: [dynamic]base.Quad
	scratch: text.Glyph_Buffer
	defer delete(rects)
	defer delete(glyphs)
	defer text.glyph_buffer_destroy(&scratch)
	display(&f.page, &cache, 0, 1e30, 0, &rects, &glyphs, &scratch)
	all := len(glyphs)
	testing.expect(t, all > 60)
	testing.expect(t, len(rects) > 0)
	clear(&rects)
	clear(&glyphs)
	display(&f.page, &cache, 0, f64(only(&f.page).boxes[0].bottom), 0, &rects, &glyphs, &scratch)
	testing.expect(t, len(glyphs) > 0 && len(glyphs) < all)
	clear(&glyphs)
	display(&f.page, &cache, f.page.content_height + 10, f.page.content_height + 500, 0, &rects, &glyphs, &scratch)
	testing.expect_value(t, len(glyphs), 0)
}

@(private = "file")
shaped_lines :: proc(l: ^Layout) -> (count: int) {
	for part in l.parts {
		for line in part.lines {
			count += text.line_shaped(line.line) ? 1 : 0
		}
	}
	return
}

@(test)
test_only_the_window_keeps_shaped_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, SOURCE, 600)
	defer teardown(&f)
	// A window on the first block only; the steps release the rest.
	keep(&f.page, 0, 30)
	for until: f64 = 40; !done(&f.page); until += 40 {
		step(&f.page, until)
	}
	first := only(&f.page).boxes[0]
	testing.expect_value(t, shaped_lines(&f.page), first.line_end - first.line_first)
	for para in only(&f.page).paras {
		inside := para.src == &document.block_at(&f.doc, 0).text
		testing.expect_value(t, para.handle != nil, inside)
	}
	// The copied text needs no shaped text.
	out: [dynamic]u8
	defer delete(out)
	document.selection_text(&f.doc, all(&f.page), &out)
	testing.expect(t, len(out) > 100)
	// A point in a released line shapes that line.
	last := only(&f.page).lines[len(only(&f.page).lines) - 1]
	pos, ok := hit_test(&f.page, last.x + 20, f64(last.top + 2))
	testing.expect(t, ok)
	testing.expect(t, pos.byte > 0)
	testing.expect(t, text.line_shaped(only(&f.page).lines[len(only(&f.page).lines) - 1].line))
	// The window moves away: all of it is released.
	keep(&f.page, -20, -10)
	testing.expect_value(t, shaped_lines(&f.page), 0)
	for para in only(&f.page).paras {
		testing.expect(t, para.handle == nil)
	}
}

@(test)
test_a_long_code_block_is_released_line_by_line :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```\na\nb\nc\nd\ne\nf\ng\nh\n```\n", 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	testing.expect_value(t, shaped_lines(&f.page), 8)
	third := only(&f.page).lines[2]
	keep(&f.page, f64(third.top + 1), f64(third.top + 2))
	testing.expect_value(t, shaped_lines(&f.page), 1)
	testing.expect(t, text.line_shaped(only(&f.page).lines[2].line))
}

@(test)
test_released_text_has_the_same_glyphs_again :: proc(t: ^testing.T) {
	whole, windowed: Fixture
	setup(&whole, SOURCE, 600)
	defer teardown(&whole)
	setup(&windowed, SOURCE, 600)
	defer teardown(&windowed)
	step(&whole.page, 1e30)
	keep(&windowed.page, -20, -10) // nothing stays shaped
	step(&windowed.page, 1e30)
	testing.expect_value(t, shaped_lines(&windowed.page), 0)

	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, 2)
	rects, glyphs, restored: [dynamic]base.Quad
	scratch: text.Glyph_Buffer
	defer delete(rects)
	defer delete(glyphs)
	defer delete(restored)
	defer text.glyph_buffer_destroy(&scratch)
	display(&whole.page, &cache, 0, 1e30, 0, &rects, &glyphs, &scratch)
	display(&windowed.page, &cache, 0, 1e30, 0, &rects, &restored, &scratch)
	testing.expect_value(t, len(restored), len(glyphs))
	for quad, i in glyphs {
		testing.expect_value(t, restored[i].pos, quad.pos)
		testing.expect_value(t, restored[i].uv, quad.uv)
	}
}

@(test)
test_a_task_keeps_a_place_for_its_check_box :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "- [ ] one\n- [x] two\n- plain\n- [ ] three\n", 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	// The plain item has none.
	testing.expect_value(t, len(only(&f.page).tasks), 3)
	one, two := only(&f.page).tasks[0], only(&f.page).tasks[1]
	// A task knows its block, which has its line and its state.
	testing.expect_value(t, one.block, 0)
	testing.expect_value(t, two.block, 1)
	testing.expect_value(t, only(&f.page).tasks[2].block, 3)
	testing.expect(t, two.y > one.y)
	// The box stands left of the text of its item, and the layout draws
	// nothing in its place.
	first := only(&f.page).lines[only(&f.page).boxes[0].line_first]
	size := task_box_size(f.page.m)
	testing.expect(t, one.x + size < first.x)
	for task in ([]int{0, 1, 3}) {
		box := only(&f.page).boxes[task]
		testing.expect_value(t, box.decor_end, box.decor_first)
	}
	// The plain item has its bullet: a circle a quarter of the body size
	// across, a little in from the edge of the step of its list (where the
	// "-" of its "- " is), in the color of the text.
	// Its middle is a little above the middle of the small letters, and
	// the middle of a check box is at the same height in its line.
	plain := only(&f.page).boxes[2]
	testing.expect_value(t, plain.decor_end - plain.decor_first, 1)
	bullet := only(&f.page).decor[plain.decor_first]
	text_line := only(&f.page).lines[plain.line_first]
	body := f.page.m.body
	testing.expect_value(t, bullet.w, 0.25 * body)
	testing.expect_value(t, bullet.h, bullet.w)
	testing.expect_value(t, bullet.radius, bullet.w / 2)
	testing.expect_value(t, bullet.x, text_line.x - f.page.m.list_indent + 0.8 * body)
	line_height := only(&f.page).paras[text_line.para].line_height
	ascent, descent, x_height := text.font_metrics(f.style.body_font)
	baseline := (line_height - (ascent + descent)) / 2 + ascent
	middle := bullet.y + bullet.h / 2 - text_line.top
	testing.expect(t, abs(middle - (baseline - 0.6 * x_height)) < 0.01)
	testing.expect(t, middle > line_height / 2 && middle < baseline - x_height / 2)
	testing.expect(t, abs(one.y + size / 2 - first.top - middle) < 0.01)
	testing.expect_value(t, bullet.color, f.page.style.text)
	// It is drawn from the pixel of the line that its text stands on:
	// of one size and at one distance from that line, at each height of
	// the page. The line is the one of the text itself, which gets a
	// move down the page with an addition of its own: the distance that
	// the bullet keeps is not from a sum of its own.
	testing.expect(t, abs(bullet.y + bullet.to_baseline - text_line.top - baseline) < 0.01)
	testing.expect_value(t, mark_baseline(&f.page, 0, plain, bullet), line_baseline(text_line.top, line_height, text_line.line.ascent, text_line.line.descent))
	first_quad := mark_quad(bullet, text_line.top + baseline, bullet.color, 2, 0, 0)
	for step in 1 ..< 40 {
		moved := bullet
		moved.y += f32(step) * 0.37
		text_top := text_line.top + f32(step) * 0.37
		text_baseline := line_baseline(text_top, line_height, ascent, descent)
		for top in ([]f64{0, f64(step) * 0.13}) {
			quad := mark_quad(moved, text_baseline, bullet.color, 2, top, 0)
			testing.expect_value(t, quad.size, first_quad.size)
			testing.expect_value(t, page_pixel(top, text_baseline, 2) - f64(quad.pos.y), page_pixel(0, text_line.top + baseline, 2) - f64(first_quad.pos.y))
		}
	}
	testing.expect_value(t, first_quad.size.x, first_quad.size.y)
	// A list item that starts with code whose first lines are empty:
	// those lines have no record, and the bullet stays beside the first
	// of them, not beside the first line with text.
	code: Fixture
	setup(&code, "- ```\n\n\n  text\n  ```\n", 600)
	defer teardown(&code)
	step(&code.page, 1e30)
	code_box := only(&code.page).boxes[0]
	code_bullet := only(&code.page).decor[code_box.decor_end - 1]
	testing.expect(t, code_bullet.to_baseline > 0)
	code_line := only(&code.page).lines[code_box.line_first]
	testing.expect(t, code_line.top > code_bullet.y + code_bullet.h)
	testing.expect_value(t, mark_baseline(&code.page, 0, code_box, code_bullet), code_bullet.y + code_bullet.to_baseline)
	// Only the box that a range touches.
	found: [4]Task_Place
	testing.expect_value(t, tasks_between(&f.page, f64(two.y + 1), f64(two.y + size - 1), found[:]), 1)
	testing.expect(t, found[0].block == document.block_at(&f.doc, 1))
	// On a whole point of the page, for the control of the host.
	testing.expect_value(t, found[0].y, math.round(f64(two.y)))
	testing.expect_value(t, tasks_between(&f.page, 0, 1e30, found[:]), 3)
	testing.expect_value(t, tasks_between(&f.page, math.round(f64(only(&f.page).tasks[2].y)) + f64(size), 1e30, found[:]), 0)
	// All of them are counted when the caller has room for fewer.
	testing.expect_value(t, tasks_between(&f.page, 0, 1e30, found[:1]), 3)
}

@(test)
test_a_task_checked_in_place_draws_as_one_parsed_checked :: proc(t: ^testing.T) {
	// The text of a checked item is softer, also its line through text
	// and the text of a later paragraph of the item. A link keeps its color.
	OPEN :: "- [ ] one ~~two~~ [three](https://example.com)\n\n  more\n- [ ] other\n"
	DONE :: "- [x] one ~~two~~ [three](https://example.com)\n\n  more\n- [ ] other\n"
	changed, parsed: Fixture
	setup(&changed, OPEN, 600)
	defer teardown(&changed)
	setup(&parsed, DONE, 600)
	defer teardown(&parsed)
	for f in ([]^Fixture{&changed, &parsed}) {
		f.page.style.text = {0, 0, 0, 255}
		f.page.style.secondary = {200, 200, 200, 255}
		f.page.style.link = {0, 0, 255, 255}
		step(&f.page, 1e30)
	}
	// After the layout, with no new one.
	testing.expect(t, document.set_task_done(&changed.doc, 1, true))

	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, 2)
	rects, glyphs, want_rects, want_glyphs: [dynamic]base.Quad
	scratch: text.Glyph_Buffer
	defer delete(rects)
	defer delete(glyphs)
	defer delete(want_rects)
	defer delete(want_glyphs)
	defer text.glyph_buffer_destroy(&scratch)
	display(&changed.page, &cache, 0, 1e30, 0, &rects, &glyphs, &scratch)
	display(&parsed.page, &cache, 0, 1e30, 0, &want_rects, &want_glyphs, &scratch)
	testing.expect_value(t, len(glyphs), len(want_glyphs))
	soft := 0
	for quad, i in want_glyphs {
		testing.expect_value(t, glyphs[i].pos, quad.pos)
		testing.expect_value(t, glyphs[i].color, quad.color)
		soft += quad.color == mix(changed.page.style.secondary, changed.page.style.text, 0.3) ? 1 : 0
	}
	// The soft color is there: the item's text, the line through it, "more".
	testing.expect(t, soft > 8)
}

@(test)
test_the_page_width_is_the_wanted_part_of_the_view :: proc(t: ^testing.T) {
	testing.expect_value(t, page_width(800, 600), 600)
	testing.expect_value(t, page_width(800, 400), 400)
	// All of the view when the host wants no part, and never more than it.
	testing.expect_value(t, page_width(800, 0), 800)
	testing.expect_value(t, page_width(800, 900), 800)
	// The layout breaks its lines in that width.
	SOURCE :: "Words that fill more than one line of a narrow page, and one line of a wide one, we hope.\n"
	wide, narrow: Fixture
	setup(&wide, SOURCE, page_width(800, 0))
	defer teardown(&wide)
	setup(&narrow, SOURCE, page_width(800, 300))
	defer teardown(&narrow)
	step(&wide.page, 1e30)
	step(&narrow.page, 1e30)
	testing.expect(t, len(only(&narrow.page).lines) > len(only(&wide.page).lines))
	for line in only(&narrow.page).lines {
		testing.expect(t, line.x + line.line.width <= 300)
	}
}

@(test)
test_only_a_line_of_text_is_text_for_the_pointer :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "First paragraph.\n\n- [ ] a task\n\nLast paragraph.\n", 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	first := only(&f.page).lines[only(&f.page).boxes[0].line_first]
	item := only(&f.page).lines[only(&f.page).boxes[1].line_first]
	mid :: proc(l: ^Layout, line: Line) -> f64 {
		return f64(line.top + only(l).paras[line.para].line_height / 2)
	}
	// On the text, and right of its end on the same line.
	testing.expect(t, text_at(&f.page, first.x + 5, mid(&f.page, first)))
	testing.expect(t, text_at(&f.page, first.x + first.line.width + 50, mid(&f.page, first)))
	// Not in the margin right of the column.
	testing.expect(t, text_at(&f.page, f.page.column_x + f.page.column - 1, mid(&f.page, first)))
	testing.expect(t, !text_at(&f.page, f.page.column_x + f.page.column + 5, mid(&f.page, first)))
	// Not in the margin left of it, and not in the empty line between
	// two blocks.
	testing.expect(t, !text_at(&f.page, first.x - 5, mid(&f.page, first)))
	testing.expect_value(t, int(document.block_at(&f.doc, 0).empties), 1)
	gap := f64(only(&f.page).boxes[0].bottom - empty_height(&f.page) / 2)
	testing.expect(t, !text_at(&f.page, first.x + 5, gap))
	// Not at the check box of the task, which is left of its text.
	box := only(&f.page).tasks[0]
	testing.expect(t, !text_at(&f.page, box.x + 2, mid(&f.page, item)))
	testing.expect(t, text_at(&f.page, item.x + 2, mid(&f.page, item)))
	// In a code block of many lines, and in a table: the same answers as
	// a look at each line.
	{
		g: Fixture
		setup(&g, "```\none\ntwo\nthree\nfour\nfive\n```\n\n| a | b |\n| - | - |\n| 1 | 2 |\n| 3 | 4 |\n\n- item\n", 600)
		defer teardown(&g)
		step(&g.page, 1e30)
		for box in only(&g.page).boxes {
			for line in only(&g.page).lines[box.line_first:box.line_end] {
				para := &only(&g.page).paras[line.para]
				at := f64(line.top + para.line_height / 2)
				testing.expect_value(t, text_at(&g.page, line.x + 1, at), para.src != nil)
				testing.expect(t, !text_at(&g.page, 2, at))
			}
		}
	}
	// A long number: its line comes before the text of the item and is no
	// text for the pointer.
	{
		g: Fixture
		setup(&g, "123456789. first line of the item\n   second paragraph of it\n", 600)
		defer teardown(&g)
		step(&g.page, 1e30)
		texts, marker_lines := 0, 0
		for box in only(&g.page).boxes {
			for line in only(&g.page).lines[box.line_first:box.line_end] {
				para := &only(&g.page).paras[line.para]
				if para.src == nil {
					marker_lines += 1
					continue
				}
				texts += 1
				testing.expect(t, text_at(&g.page, line.x + 1, f64(line.top + para.line_height / 2)))
			}
		}
		testing.expect(t, texts >= 1)
		testing.expect(t, marker_lines >= 1)
	}
	// Not above the page and not below it.
	testing.expect(t, !text_at(&f.page, first.x + 5, -10))
	testing.expect(t, !text_at(&f.page, first.x + 5, f.page.content_height + 100))
}

@(test)
test_a_place_is_the_same_text_at_another_width :: proc(t: ^testing.T) {
	// Long paragraphs, so the lines break at other bytes in another width.
	source := strings.repeat("One two three four five six seven eight nine ten eleven twelve. ", 12)
	defer delete(source)
	// The title right over the first paragraph: no empty line, so the
	// two have the space between two blocks.
	doc := strings.concatenate({"# Title\n", source, "\n\n- item ", source, "\n\n---\n\n| a | b |\n| - | - |\n| 1 | 2 |\n\n", source, "\n"})
	defer delete(doc)
	wide, narrow: Fixture
	setup(&wide, doc, 900)
	defer teardown(&wide)
	setup(&narrow, doc, 420)
	defer teardown(&narrow)
	step(&wide.page, 1e30)
	// Not in a layout that did not reach the block yet.
	_, early := place_y(&narrow.page, Place{at = {block = len(only(&wide.page).boxes) - 1}})
	testing.expect(t, !early)
	for line in only(&wide.page).lines {
		para := &only(&wide.page).paras[line.para]
		if para.src == nil {
			continue
		}
		// A height in the line: the place is that line.
		y := f64(line.top + para.line_height * 0.25)
		place, ok := place_at(&wide.page, y)
		testing.expect(t, ok)
		if document.block_at(&wide.doc, place.block).kind != .Table {
			testing.expect_value(t, place.byte, para.base + line.line.start)
			testing.expect(t, document.text_at(&wide.doc, place.at) == para.src)
		} else {
			// The first cell of the row at that height.
			testing.expect(t, document.text_at(&wide.doc, place.at) != nil)
		}
		// The same layout gives the height back.
		back, back_ok := place_y(&wide.page, place)
		testing.expect(t, back_ok)
		testing.expect(t, abs(back - y) < 0.01)
		// In another width: the line that has the same byte.
		lay_out_block(&narrow.page, place.block)
		there, there_ok := place_y(&narrow.page, place)
		testing.expect(t, there_ok)
		again, again_ok := place_at(&narrow.page, there)
		testing.expect(t, again_ok)
		testing.expect_value(t, again.block, place.block)
		testing.expect_value(t, again.cell, place.cell)
		testing.expect(t, again.byte <= place.byte)
	}
	// Between two blocks: the next line, from above it. Below the page: none.
	gap := f64(only(&wide.page).boxes[0].bottom + only(&wide.page).boxes[1].top) / 2
	between, _ := place_at(&wide.page, gap)
	testing.expect_value(t, between.block, 1)
	testing.expect(t, between.fraction < 0)
	_, below := place_at(&wide.page, wide.page.content_height + 100)
	testing.expect(t, !below)
}

@(test)
test_a_place_in_blank_lines_of_code_keeps_its_height :: proc(t: ^testing.T) {
	// Blank lines of a code block have no line of their own.
	f: Fixture
	setup(&f, "```\nA\n\n\n\n\n\n\n\n\n\n\n\n\nB\n```\n", 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	box := only(&f.page).boxes[0]
	testing.expect_value(t, box.line_end - box.line_first, 2)
	a, b := only(&f.page).lines[box.line_first], only(&f.page).lines[box.line_first + 1]
	height := only(&f.page).paras[a.para].line_height
	testing.expect(t, b.top - a.top > 10 * height)
	// Near the start of the blank run, far above B.
	y := f64(a.top + 2.5 * height)
	place, ok := place_at(&f.page, y)
	testing.expect(t, ok)
	back, back_ok := place_y(&f.page, place)
	testing.expect(t, back_ok)
	testing.expect(t, abs(back - y) < 0.01)
}

@(test)
test_a_place_is_the_same_text_when_a_block_before_it_got_a_line :: proc(t: ^testing.T) {
	// Another app adds a line to a code block above the reader. The block
	// of the place and its text are as they were.
	TAIL :: "\n\nSome words of the paragraph that the reader is in, enough of them for more than one line of text in this width, and some more.\n"
	before, after: Fixture
	setup(&before, "```\none\ntwo\n```" + TAIL, 300)
	defer teardown(&before)
	setup(&after, "```\none\n\ninserted\ntwo\n```" + TAIL, 300)
	defer teardown(&after)
	step(&before.page, 1e30)
	step(&after.page, 1e30)
	// The last line of the paragraph.
	last := only(&before.page).lines[len(only(&before.page).lines) - 1]
	height := only(&before.page).paras[last.para].line_height
	place, ok := place_at(&before.page, f64(last.top + height / 2))
	testing.expect(t, ok)
	testing.expect_value(t, place.block, 1)
	there, there_ok := place_y(&after.page, place)
	testing.expect(t, there_ok)
	same := only(&after.page).lines[len(only(&after.page).lines) - 1]
	testing.expect(t, abs(there - f64(same.top + height / 2)) < 0.01)
}

// The height of the box of a block without the empty lines after it,
// which are at the bottom of the box.
@(private)
text_height :: proc(l: ^Layout, block: int, box: Box) -> f32 {
	return box.bottom - box.top - f32(document.block_at(l.doc, block).empties) * empty_height(l)
}

// Words of wide letters, more than the mean width of a letter that an
// estimate takes (`estimate_block`).
@(private = "file")
WIDE_WORDS :: "MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM MMMM."

// A document of more parts than one: paragraphs that wrap, some headings,
// tasks, a table, and a code block, many times.
@(private = "file")
long_source :: proc(sections: int) -> string {
	b := strings.builder_make()
	for i in 0 ..< sections {
		fmt.sbprintf(&b, "## Section %d\n\n", i)
		// Wide letters: the estimate of the paragraph is lower than its
		// layout, so a part that is laid out moves the parts below it.
		fmt.sbprintf(&b, "Paragraph %d with enough words in it to go over the end of a line in a narrow page, and `code`. %s\n\n", i, WIDE_WORDS)
		fmt.sbprintf(&b, "- [ ] open task %d\n- [x] done task %d\n- plain %d\n\n", i, i, i)
		fmt.sbprintf(&b, "| a%d | b |\n| - | - |\n| 1 | 2 |\n\n", i)
		fmt.sbprintf(&b, "```\ncode %d\n\nmore\n```\n\n", i)
	}
	return strings.to_string(b)
}

// Blocks for each section of `long_source`.
@(private = "file")
SECTION_BLOCKS :: 7

@(private = "file")
expect_ok :: proc(t: ^testing.T, l: ^Layout, loc := #caller_location) {
	testing.expect_value(t, check(l), "", loc)
}

@(test)
test_a_long_document_has_its_records_in_parts :: proc(t: ^testing.T) {
	source := long_source(40)
	defer delete(source)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	testing.expect_value(t, f.doc.count, 40 * SECTION_BLOCKS)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	// A part of the layout for each part of the document, with a box for
	// each of its blocks, and each part starts where the one before ends.
	testing.expect_value(t, len(f.page.parts), len(f.doc.parts))
	testing.expect(t, len(f.page.parts) >= 4)
	for part, p in f.page.parts {
		testing.expect_value(t, len(part.boxes), f.doc.parts[p].count)
		testing.expect(t, part.height > 0)
		if p > 0 {
			before := f.page.parts[p - 1]
			testing.expect_value(t, part.top, before.top + f64(before.height))
		}
	}
	last := f.page.parts[len(f.page.parts) - 1]
	testing.expect_value(t, f.page.content_height, last.top + f64(last.height) + f64(f.page.m.page_pad))
}

@(test)
test_the_room_above_the_first_block :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, SOURCE, 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	testing.expect_value(t, only(&f.page).boxes[0].top, f.page.m.page_pad * TOP_PAD)
	height := f.page.content_height
	// A host gives the room of the sides of the page: the page is that
	// much higher, and nothing else changes.
	f.style.page_top = f.style.page_padding
	begin(&f.page, &f.doc, f.style, 600)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	testing.expect_value(t, only(&f.page).boxes[0].top, f.page.m.page_pad)
	testing.expect_value(t, f.page.content_height, height + f64(f.page.m.page_pad * (1 - TOP_PAD)))
	// At a zoom that gives a part of a point, the room above is still
	// the room at the left of the column.
	f.style.page_padding, f.style.page_top = 38.8, 38.8
	begin(&f.page, &f.doc, f.style, 600)
	step(&f.page, 1e30)
	testing.expect_value(t, only(&f.page).boxes[0].top, f.page.column_x)
	testing.expect_value(t, f.page.column_x, 38)
}

@(test)
test_small_steps_give_the_same_parts :: proc(t: ^testing.T) {
	source := long_source(30)
	defer delete(source)
	whole, stepped: Fixture
	setup(&whole, source, 500)
	defer teardown(&whole)
	setup(&stepped, source, 500)
	defer teardown(&stepped)
	step(&whole.page, 1e30)
	// Steps that end in the middle of parts, and of code blocks.
	for until: f64 = 25; !done(&stepped.page); until += 25 {
		step(&stepped.page, until)
		expect_ok(t, &stepped.page)
	}
	testing.expect_value(t, stepped.page.content_height, whole.page.content_height)
	testing.expect_value(t, len(stepped.page.parts), len(whole.page.parts))
	for part, p in whole.page.parts {
		other := stepped.page.parts[p]
		testing.expect_value(t, other.top, part.top)
		testing.expect_value(t, other.height, part.height)
		testing.expect_value(t, len(other.lines), len(part.lines))
		testing.expect_value(t, len(other.decor), len(part.decor))
		testing.expect_value(t, len(other.tasks), len(part.tasks))
		for box, i in part.boxes {
			testing.expect_value(t, other.boxes[i], box)
		}
		for line, i in part.lines {
			testing.expect_value(t, other.lines[i].top, line.top)
			testing.expect_value(t, other.lines[i].x, line.x)
		}
	}
}

@(test)
test_a_place_in_a_later_part_has_the_number_of_its_block :: proc(t: ^testing.T) {
	source := long_source(40)
	defer delete(source)
	wide, narrow: Fixture
	setup(&wide, source, 800)
	defer teardown(&wide)
	setup(&narrow, source, 300)
	defer teardown(&narrow)
	step(&wide.page, 1e30)
	for &part, p in wide.page.parts {
		for box, i in part.boxes {
			block := wide.doc.starts[p] + i
			b := document.block_at(&wide.doc, block)
			if b.kind == .Table {
				continue
			}
			// The first line of the text of the block.
			line := part.lines[text_first(&part, box)]
			para := &part.paras[line.para]
			y := part.top + f64(line.top + para.line_height / 2)
			place, ok := place_at(&wide.page, y)
			testing.expect(t, ok)
			testing.expect_value(t, place.block, block)
			back, back_ok := place_y(&wide.page, place)
			testing.expect(t, back_ok)
			testing.expect(t, abs(back - y) < 0.01)
			testing.expect(t, text_at(&wide.page, line.x + 1, y))
			// The caret there is in the paragraph of that line.
			pos, hit := hit_test(&wide.page, line.x + 1, y)
			testing.expect(t, hit)
			testing.expect(t, document.text_at(&wide.doc, pos) == para.src)
		}
	}
	// The narrow layout is laid out only down to the place, in a later
	// part, and has the same text there.
	block := 3 * document.PART_BLOCKS + 1
	_, early := place_y(&narrow.page, Place{at = {block = block}})
	testing.expect(t, !early)
	lay_out_block(&narrow.page, block)
	expect_ok(t, &narrow.page)
	y, ok := place_y(&narrow.page, Place{at = {block = block}})
	testing.expect(t, ok)
	again, again_ok := place_at(&narrow.page, y)
	testing.expect(t, again_ok)
	testing.expect_value(t, again.block, block)
	testing.expect(t, !done(&narrow.page))
}

@(test)
test_the_tasks_of_all_parts_go_down_the_page :: proc(t: ^testing.T) {
	SECTIONS :: 40
	source := long_source(SECTIONS)
	defer delete(source)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	step(&f.page, 1e30)
	found := make([]Task_Place, 2 * SECTIONS + 8)
	defer delete(found)
	testing.expect_value(t, tasks_between(&f.page, 0, 1e30, found), 2 * SECTIONS)
	size := f64(task_box_size(f.page.m))
	for task, i in found[:2 * SECTIONS] {
		// Open and done in turn, as the source has them.
		testing.expect_value(t, task.block.marker, i % 2 == 0 ? document.Marker.Task_Open : document.Marker.Task_Done)
		testing.expect_value(t, task.y, math.round(task.y))
		if i > 0 {
			testing.expect(t, task.y > found[i - 1].y)
		}
		// A range that has only this box gives only it, in each part.
		one: [2]Task_Place
		testing.expect_value(t, tasks_between(&f.page, task.y + 1, task.y + size - 1, one[:]), 1)
		testing.expect(t, one[0].block == task.block)
	}
	// A range over the border of two parts has the tasks of the two: from
	// the last task above the border to the first one below it.
	border := f.page.parts[1].top
	above := 0
	for found[above + 1].y < border {
		above += 1
	}
	two: [4]Task_Place
	testing.expect_value(t, tasks_between(&f.page, found[above].y, found[above + 1].y + size, two[:]), 2)
	testing.expect(t, two[0].block == found[above].block && two[1].block == found[above + 1].block)
}

@(test)
test_the_text_of_all_parts_is_copied_in_order :: proc(t: ^testing.T) {
	source := long_source(30)
	defer delete(source)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	step(&f.page, 1e30)
	out: [dynamic]u8
	defer delete(out)
	document.selection_text(&f.doc, all(&f.page), &out)
	copied := string(out[:])
	at := 0
	for i in 0 ..< 30 {
		for want in ([]string{fmt.tprintf("Section %d\n", i), fmt.tprintf("open task %d\n", i), fmt.tprintf("a%d\n", i), fmt.tprintf("code %d\n\nmore", i)}) {
			found := strings.index(copied[at:], want)
			testing.expect(t, found >= 0)
			at += max(found, 0)
		}
	}
}

@(test)
test_a_range_in_a_later_part_shows_and_keeps_only_that_part :: proc(t: ^testing.T) {
	source := long_source(40)
	defer delete(source)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	// The window is in the third part; the steps release the rest.
	step(&f.page, 1e30)
	third := f.page.parts[2]
	from, to := third.top + 10, third.top + f64(third.height) - 10
	keep(&f.page, from, to)
	expect_ok(t, &f.page)
	for part, p in f.page.parts {
		shaped := 0
		for line in part.lines {
			shaped += text.line_shaped(line.line) ? 1 : 0
		}
		testing.expect_value(t, shaped > 0, p == 2)
	}
	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, 2)
	rects, glyphs: [dynamic]base.Quad
	scratch: text.Glyph_Buffer
	defer delete(rects)
	defer delete(glyphs)
	defer text.glyph_buffer_destroy(&scratch)
	// The quads count from the origin, whatever the height of the page.
	origin := math.floor(from * 2)
	display(&f.page, &cache, from, to, origin, &rects, &glyphs, &scratch)
	testing.expect(t, len(glyphs) > 100)
	for quad in glyphs {
		testing.expect(t, quad.pos.y > -100 && f64(quad.pos.y) < (to - from) * 2 + 100)
	}
	expect_ok(t, &f.page)
}

@(test)
test_a_check_box_that_reaches_out_of_its_part_is_found :: proc(t: ^testing.T) {
	// One task for each block, and lines that are lower than a check box:
	// the box of the last task of a part ends below the part.
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	COUNT :: 2 * document.PART_BLOCKS + 3
	for i in 0 ..< COUNT {
		fmt.sbprintf(&b, "- [ ] task %d\n", i)
	}
	f: Fixture
	setup(&f, strings.to_string(b), 500)
	defer teardown(&f)
	f.style.line_height = 0.6
	begin(&f.page, &f.doc, f.style, 500)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	found := make([]Task_Place, COUNT)
	defer delete(found)
	testing.expect_value(t, tasks_between(&f.page, 0, 1e30, found), COUNT)
	size := f64(task_box_size(f.page.m))
	first := f.page.parts[0]
	last := found[document.PART_BLOCKS - 1]
	testing.expect(t, last.y + size > first.top + f64(first.height))
	// Each box is found by its last point and by its first one.
	for task in found {
		one: [4]Task_Place
		count := tasks_between(&f.page, task.y + size - 1, task.y + size - 0.5, one[:])
		testing.expect(t, count >= 1 && one[0].block == task.block)
		count = tasks_between(&f.page, task.y, task.y + 0.5, one[:])
		testing.expect(t, count >= 1 && one[count - 1].block == task.block)
	}
}

// The lines of all parts, with their tops on the page from the top of
// the page.
@(private = "file")
page_lines :: proc(l: ^Layout) -> (lines: [dynamic]f64) {
	for part in l.parts {
		for line in part.lines {
			append(&lines, part.top - l.origin + f64(line.top), f64(line.x), f64(line.line.width))
		}
	}
	return
}

@(test)
test_a_new_layout_has_a_height_for_each_part_and_no_records :: proc(t: ^testing.T) {
	source := long_source(60)
	defer delete(source)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	expect_ok(t, &f.page)
	testing.expect_value(t, len(f.page.parts), len(f.doc.parts))
	for part in f.page.parts {
		testing.expect(t, part.height > 0)
		testing.expect_value(t, len(part.boxes), 0)
	}
	estimated := f.page.content_height
	step(&f.page, 1e30)
	// The estimate is near the real height: the scroll bar of a document
	// that nobody went through is near the real one.
	testing.expect(t, abs(estimated - f.page.content_height) < 0.2 * f.page.content_height)
}

@(test)
test_a_view_far_down_lays_out_only_what_it_shows :: proc(t: ^testing.T) {
	source := long_source(60)
	defer delete(source)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	// A view of 600 points at the middle of the page.
	y := f.page.content_height / 2
	testing.expect(t, lay_out(&f.page, y, y + 600, y))
	expect_ok(t, &f.page)
	with_records := 0
	for part in f.page.parts {
		with_records += len(part.boxes) > 0 ? 1 : 0
	}
	testing.expect(t, with_records >= 1 && with_records <= 3)
	testing.expect_value(t, len(f.page.parts[0].boxes), 0)
	// Text is there, and a caret in it.
	place, ok := place_at(&f.page, y + 300)
	testing.expect(t, ok)
	testing.expect(t, place.block > 0)
	_, hit := hit_test(&f.page, 200, y + 300)
	testing.expect(t, hit)
	// The same range again is no work.
	testing.expect(t, laid_out(&f.page, y, y + 600))
	testing.expect(t, !laid_out(&f.page, y, y + 6000))
	testing.expect(t, !lay_out(&f.page, y, y + 600, y))
	// The end of the document, with the view where it is: the last parts
	// get their real heights, and the text of the view stays.
	top := f.page.parts[part_at(&f.page, y)].top
	testing.expect(t, lay_out_end(&f.page, 1200, y))
	expect_ok(t, &f.page)
	last := f.page.parts[len(f.page.parts) - 1]
	testing.expect(t, last.complete)
	testing.expect_value(t, f.page.parts[part_at(&f.page, y)].top, top)
	testing.expect_value(t, f.page.origin, 0)
	testing.expect(t, !lay_out_end(&f.page, 1200, y))
}

@(test)
test_a_part_above_the_view_moves_the_top_of_the_page_not_the_view :: proc(t: ^testing.T) {
	source := long_source(60)
	defer delete(source)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	y := f.page.content_height / 2
	lay_out(&f.page, y, y + 600, y)
	anchor := part_at(&f.page, y)
	top := f.page.parts[anchor].top
	bottom := f.page.origin + f.page.content_height
	testing.expect_value(t, f.page.origin, 0)
	// The reader goes up: the range now has the part above.
	above := f.page.parts[anchor - 1]
	testing.expect(t, lay_out(&f.page, above.top + f64(above.height) - 10, y + 600, y))
	expect_ok(t, &f.page)
	testing.expect(t, f.page.parts[anchor - 1].complete)
	// The part of the view and the end of the page are where they were.
	testing.expect_value(t, f.page.parts[anchor].top, top)
	testing.expect_value(t, f.page.origin + f.page.content_height, bottom)
	// The top of the page took the difference.
	testing.expect_value(t, f.page.origin, f64(above.height) - f64(f.page.parts[anchor - 1].height))
	testing.expect_value(t, f.page.parts[0].top, f.page.origin)
}

@(test)
test_parts_laid_out_in_any_order_give_the_same_page :: proc(t: ^testing.T) {
	source := long_source(40)
	defer delete(source)
	down, up, mixed: Fixture
	setup(&down, source, 500)
	defer teardown(&down)
	setup(&up, source, 500)
	defer teardown(&up)
	setup(&mixed, source, 500)
	defer teardown(&mixed)
	step(&down.page, 1e30)
	// From the last part to the first, with the view at the end.
	end: f64
	for p := len(up.page.parts) - 1; p >= 0; p -= 1 {
		lay_out_part(&up.page, p, len(up.page.parts) - 1)
		expect_ok(t, &up.page)
		if p == len(up.page.parts) - 1 {
			// The end of the page with the real height of the last part.
			end = up.page.origin + up.page.content_height
		}
	}
	// Some of one part, then another part, then the rest of the first:
	// the part goes out of work and comes back.
	lay_out(&mixed.page, 0, 150, 0)
	testing.expect(t, !mixed.page.parts[0].complete && len(mixed.page.parts[0].boxes) > 0)
	lay_out_part(&mixed.page, 2, 0)
	expect_ok(t, &mixed.page)
	testing.expect(t, mixed.page.parts[0].memory != nil)
	lay_out_part(&mixed.page, 0, 0)
	step(&mixed.page, 1e30)
	expect_ok(t, &mixed.page)

	want := page_lines(&down.page)
	defer delete(want)
	for f in ([]^Fixture{&up, &mixed}) {
		testing.expect(t, done(&f.page))
		testing.expect(t, abs(f.page.content_height - down.page.content_height) < 0.01)
		got := page_lines(&f.page)
		defer delete(got)
		testing.expect_value(t, len(got), len(want))
		for value, i in want {
			testing.expect(t, abs(got[i] - value) < 0.01)
		}
		// The text that is copied is the same too.
		a, b: [dynamic]u8
		defer delete(a)
		defer delete(b)
		document.selection_text(&down.doc, all(&down.page), &a)
		document.selection_text(&f.doc, all(&f.page), &b)
		testing.expect_value(t, string(b[:]), string(a[:]))
	}
	// With the view at the end, the end stayed where it was after the
	// last part, and the top of the page moved.
	testing.expect_value(t, up.page.origin + up.page.content_height, end)
	testing.expect(t, up.page.origin != 0)
}

@(test)
test_a_long_code_block_is_laid_out_down_to_the_view_only :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "```\n")
	for i in 0 ..< 3000 {
		fmt.sbprintf(&b, "line %d\n", i)
	}
	strings.write_string(&b, "```\n\nafter\n")
	f: Fixture
	setup(&f, strings.to_string(b), 500)
	defer teardown(&f)
	estimated := f.page.content_height
	lay_out(&f.page, 0, 600, 0)
	expect_ok(t, &f.page)
	part := f.page.parts[0]
	testing.expect(t, !part.complete)
	testing.expect(t, len(part.lines) > 10 && len(part.lines) < 200)
	// The card of the block is there for what is laid out of it.
	testing.expect_value(t, len(part.decor), 1)
	card := part.decor[0].h
	testing.expect(t, part.decor[0].y + card >= part.y)
	// The rest of the block is in the height as an estimate.
	testing.expect(t, abs(f.page.content_height - estimated) < 0.05 * estimated)
	// Farther down the same block: it goes on where it was.
	lay_out(&f.page, 3000, 3600, 3000)
	expect_ok(t, &f.page)
	testing.expect(t, len(f.page.parts[0].lines) > len(part.lines))
	testing.expect(t, f.page.parts[0].decor[0].h > card)
	step(&f.page, 1e30)
	testing.expect(t, done(&f.page))
	testing.expect_value(t, len(f.page.parts[0].lines), 3001)
	testing.expect(t, abs(f.page.content_height - estimated) < 0.05 * estimated)
}

@(test)
test_a_selection_needs_no_layout :: proc(t: ^testing.T) {
	source := long_source(40)
	defer delete(source)
	whole, far: Fixture
	setup(&whole, source, 500)
	defer teardown(&whole)
	setup(&far, source, 300)
	defer teardown(&far)
	step(&whole.page, 1e30)
	// A selection made in one layout: from a line of part 1 to a line of
	// part 3.
	a, _ := hit_test(&whole.page, 120, whole.page.parts[1].top + 40)
	b, _ := hit_test(&whole.page, 300, whole.page.parts[3].top + 200)
	testing.expect(t, document.before(a, b))
	selection := document.Selection{active = true, anchor = b, focus = a}
	want, got: [dynamic]u8
	defer delete(want)
	defer delete(got)
	document.selection_text(&whole.doc, selection, &want)
	testing.expect(t, len(want) > 500)
	// The same addresses with a layout of another width that has no
	// records: the same text, and still no records.
	document.selection_text(&far.doc, selection, &got)
	testing.expect_value(t, string(got[:]), string(want[:]))
	for part in far.page.parts {
		testing.expect_value(t, len(part.boxes), 0)
	}
	// The highlight is made for the lines that a view shows, in a part
	// between the two ends: all of each line of text there.
	y := far.page.parts[2].top + 100
	lay_out(&far.page, y, y + 400, y)
	expect_ok(t, &far.page)
	quads: [dynamic]base.Quad
	defer delete(quads)
	selection_quads(&far.page, selection, y, y + 400, 2, 0, &quads)
	testing.expect(t, len(quads) > 5)
	// And none for a view outside the selection.
	clear(&quads)
	lay_out(&far.page, 0, 200, 0)
	expect_ok(t, &far.page)
	selection_quads(&far.page, selection, 0, 200, 2, 0, &quads)
	testing.expect_value(t, len(quads), 0)
}

@(test)
test_select_all_is_all_of_the_text_with_no_layout :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, SOURCE, 600)
	defer teardown(&f)
	all_text := document.select_all(&f.doc)
	testing.expect(t, all_text.active)
	testing.expect_value(t, all_text.anchor, document.Address{block = 0})
	// The last block is the paragraph after the table.
	last := f.doc.count - 1
	testing.expect_value(t, all_text.focus, document.Address{block = last, byte = len(document.block_at(&f.doc, last).text.bytes)})
	testing.expect_value(t, len(only(&f.page).boxes), 0)
	// A document with no text has no selection.
	empty: Fixture
	setup(&empty, "***\n\n***\n", 500)
	defer teardown(&empty)
	testing.expect(t, !document.select_all(&empty.doc).active)
}

@(test)
test_a_new_layout_puts_the_readers_place_at_the_height_it_had :: proc(t: ^testing.T) {
	source := long_source(60)
	defer delete(source)
	f: Fixture
	setup(&f, source, 800)
	defer teardown(&f)
	// A reader far down the page.
	y := f.page.content_height * 0.6
	lay_out(&f.page, y, y + 600, y)
	kept := take_place(&f.page, y)
	testing.expect(t, kept.known)
	testing.expect_value(t, kept.y, y)
	// Some widths one after the other, as a live resize gives them. The
	// place is taken one time, so the steps do not add up.
	for width in ([]f32{640, 500, 380, 300, 420, 800}) {
		begin(&f.page, &f.doc, f.style, width)
		restore_place(&f.page, kept)
		expect_ok(t, &f.page)
		// The same text is at the same height of the page, so a view at
		// the same offset shows it.
		at, ok := place_y(&f.page, kept.place)
		testing.expect(t, ok)
		testing.expect(t, abs(at - y) < 0.01)
		lay_out(&f.page, y, y + 600, y)
		again, found := place_at(&f.page, y)
		testing.expect(t, found)
		testing.expect_value(t, again.block, kept.place.block)
		testing.expect_value(t, again.cell, kept.place.cell)
		testing.expect(t, again.byte <= kept.place.byte)
		// Only the part of the place and what the view shows has records.
		testing.expect_value(t, len(f.page.parts[0].boxes), 0)
	}
	// The top of the page moved for it.
	testing.expect(t, f.page.origin != 0)
	testing.expect_value(t, f.page.parts[0].top, f.page.origin)
}

@(test)
test_a_reader_at_the_top_stays_at_the_top :: proc(t: ^testing.T) {
	source := long_source(20)
	defer delete(source)
	f: Fixture
	setup(&f, source, 800)
	defer teardown(&f)
	lay_out(&f.page, 0, 600, 0)
	// At the top, and a little into the room above the first line.
	testing.expect(t, !take_place(&f.page, 0).known)
	testing.expect(t, !take_place(&f.page, 0.4).known)
	kept := take_place(&f.page, 0)
	begin(&f.page, &f.doc, f.style, 300)
	restore_place(&f.page, kept)
	expect_ok(t, &f.page)
	testing.expect_value(t, f.page.origin, 0)
	// Below all of the text there is no place, and nothing moves.
	lay_out_end(&f.page, 600, 0)
	below := take_place(&f.page, f.page.origin + f.page.content_height + 50)
	testing.expect(t, !below.known)
}

@(test)
test_a_new_layout_keeps_the_top_of_the_page :: proc(t: ^testing.T) {
	source := long_source(60)
	defer delete(source)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	// The top of the page moved: a part above the view got its height.
	y := f.page.content_height / 2
	lay_out(&f.page, y, y + 600, y)
	anchor := part_at(&f.page, y)
	lay_out_part(&f.page, anchor - 1, anchor)
	origin := f.page.origin
	testing.expect(t, origin != 0)
	// A new layout with no place (a new document) starts where it was.
	begin(&f.page, &f.doc, f.style, 400)
	expect_ok(t, &f.page)
	testing.expect_value(t, f.page.origin, origin)
	testing.expect_value(t, f.page.parts[0].top, origin)
}

// Makes the document of a fixture the one of another source, in place.
@(private = "file")
change_to :: proc(f: ^Fixture, source: string) -> document.Change {
	change := document.apply(&f.doc, document.edit_between(f.doc.source, source))
	apply_change(&f.page, change)
	return change
}

@(test)
test_a_changed_block_lays_out_its_part_again_and_keeps_the_others :: proc(t: ^testing.T) {
	SECTIONS :: 60
	before := long_source(SECTIONS)
	defer delete(before)
	// A paragraph of four lines more, in the middle.
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	half := strings.index(before, "## Section 30\n")
	strings.write_string(&b, before[:half])
	strings.write_string(&b, "A new paragraph that goes over more than one line of this narrow page, so that the text below it goes down by some lines, and then some more words.\n\n")
	strings.write_string(&b, before[half:])
	after := strings.to_string(b)

	f, fresh: Fixture
	setup(&f, before, 500)
	defer teardown(&f)
	setup(&fresh, after, 500)
	defer teardown(&fresh)
	step(&f.page, 1e30)
	step(&fresh.page, 1e30)
	memory := make([]rawptr, len(f.page.parts))
	defer delete(memory)
	for part, p in f.page.parts {
		memory[p] = part.memory
	}
	// A reader below the change.
	y := f.page.content_height * 0.8
	kept := take_place(&f.page, y)

	change := change_to(&f, after)
	expect_ok(t, &f.page)
	testing.expect_value(t, change.removed, 0)
	testing.expect_value(t, change.added, 1)
	testing.expect_value(t, change.parts_removed, 1)
	// Only the part of the change has no records; each other part has
	// the records it had, in the memory it had.
	for part, p in f.page.parts {
		if p == change.part_first || (change.parts_added == 2 && p == change.part_first + 1) {
			testing.expect_value(t, len(part.boxes), 0)
			continue
		}
		old := p < change.part_first ? p : p - change.parts_added + change.parts_removed
		testing.expect(t, part.complete)
		testing.expect(t, part.memory == memory[old])
	}
	// The reader's place, with the number that its block has now, is put
	// back at the height it had: the text of their view did not move.
	now, same := document.moved(change, kept.place.at)
	testing.expect(t, same)
	testing.expect_value(t, now.block, kept.place.block + 1)
	kept.place.at = now
	restore_place(&f.page, kept)
	expect_ok(t, &f.page)
	at, found := place_y(&f.page, kept.place)
	testing.expect(t, found)
	testing.expect(t, abs(at - y) < 0.01)
	// With the changed part laid out, the page is the one that a new
	// layout of the new text gives.
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	testing.expect(t, abs(f.page.content_height - fresh.page.content_height) < 0.01)
	want, got := page_lines(&fresh.page), page_lines(&f.page)
	defer delete(want)
	defer delete(got)
	testing.expect_value(t, len(got), len(want))
	for value, i in want {
		testing.expect(t, abs(got[i] - value) < 0.01)
	}
}

@(test)
test_a_change_while_a_part_is_in_work_and_of_all_of_the_document :: proc(t: ^testing.T) {
	before, after := long_source(30), long_source(12)
	defer delete(before)
	defer delete(after)
	f, fresh: Fixture
	setup(&f, before, 500)
	defer teardown(&f)
	setup(&fresh, after, 500)
	defer teardown(&fresh)
	// Some of the first part is laid out and is in work.
	lay_out(&f.page, 0, 150, 0)
	testing.expect(t, f.page.open == 0)
	// Fewer sections: the end of the document goes.
	change_to(&f, after)
	expect_ok(t, &f.page)
	testing.expect_value(t, len(f.page.parts), len(f.doc.parts))
	step(&f.page, 1e30)
	step(&fresh.page, 1e30)
	expect_ok(t, &f.page)
	testing.expect(t, abs(f.page.content_height - fresh.page.content_height) < 0.01)
	// To an empty document, and to one with no block in common.
	change_to(&f, "")
	expect_ok(t, &f.page)
	testing.expect_value(t, len(f.page.parts), 0)
	change_to(&f, "# Other\n\nText.\n")
	expect_ok(t, &f.page)
	step(&f.page, 1e30)
	testing.expect_value(t, len(only(&f.page).boxes), 2)
	// The same text again changes nothing.
	memory := only(&f.page).memory
	same := change_to(&f, "# Other\n\nText.\n")
	testing.expect_value(t, same.parts_removed + same.parts_added, 0)
	testing.expect(t, only(&f.page).memory == memory)
}

@(test)
test_a_place_on_a_rule_or_in_blank_code_lines_is_the_text_below :: proc(t: ^testing.T) {
	// A view whose first height is on a rule, with text far below it.
	f: Fixture
	setup(&f, "First.\n\n---\n\n```\n\n\n\n\n\n\n\n\ncode\n```\n\nLast.\n", 500)
	defer teardown(&f)
	lay_out(&f.page, 0, 90, 0)
	expect_ok(t, &f.page)
	rule := only(&f.page).boxes[1]
	// With records only down to the rule there is no line below it yet.
	y := f64(rule.top)
	early := take_place(&f.page, y)
	// With the block below it laid out, the place is its first line of
	// text, from far above it.
	lay_out(&f.page, y, y + 600, y)
	expect_ok(t, &f.page)
	kept := take_place(&f.page, y)
	testing.expect(t, kept.known)
	testing.expect_value(t, kept.place.block, 2)
	testing.expect(t, kept.place.fraction < 0)
	testing.expect(t, !early.known || early.place == kept.place)
	begin(&f.page, &f.doc, f.style, 300)
	restore_place(&f.page, kept)
	expect_ok(t, &f.page)
	at, ok := place_y(&f.page, kept.place)
	testing.expect(t, ok)
	testing.expect(t, abs(at - y) < 0.01)
}

// The empty lines at the end of a part are the space above the first
// block of the next one. With them out, a next part with no records has
// the estimate of a new layout, with the space between two blocks.
@(test)
test_the_estimate_of_the_next_part_knows_the_empty_lines_above_it :: proc(t: ^testing.T) {
	// Fenced code only: with no empty line after an end fence, the next
	// block is a block of its own still.
	before := strings.repeat("```\ncode\n```\n\n", 2000)
	defer delete(before)
	f: Fixture
	setup(&f, before, 500)
	defer teardown(&f)
	lay_out(&f.page, 0, 300, 0)
	last := -1
	for p in 1 ..< len(f.doc.parts) {
		before := document.block_at(&f.doc, f.doc.starts[p] - 1)
		if len(f.page.parts[p].boxes) == 0 && before.kind == .Code && before.empties > 0 {
			last = f.doc.starts[p] - 1
			break
		}
	}
	testing.expect(t, last >= 0)
	if last < 0 {
		return
	}
	// All of the empty lines of the last block of the first part go.
	start := document.empty_offset(&f.doc, last, 1)
	_, end := document.empty_range(&f.doc, last, int(document.block_at(&f.doc, last).empties))
	now := document.edited(f.doc.source, {start = start, end = end})
	defer delete(now)
	change_to(&f, string(now))
	expect_ok(t, &f.page)
	testing.expect(t, !after_empty(&f.page, last + 1))
	fresh: Fixture
	setup(&fresh, string(f.doc.source), 500)
	defer teardown(&fresh)
	for p in 1 ..< len(f.page.parts) {
		if len(f.page.parts[p].boxes) == 0 {
			testing.expect_value(t, f.page.parts[p].height, fresh.page.parts[p].height)
		}
	}
}

@(test)
test_a_layout_after_edits_is_the_layout_of_its_source :: proc(t: ^testing.T) {
	PIECES := []string{"x", "\n\n", "# ", "- ", "> ", "```\n", "| a |\n| - |\n", "\n\nA new paragraph with some words in it.\n\n"}
	// Keys of an editor: most give a block other text and leave the
	// number of blocks, so only the records of that block are made
	// again; some words more make its text one line higher.
	KEYS := []string{"x", " ", "word ", "*", "`", "some words more that make this text a line longer than it was, ", "\n", "é", "| "}
	// The first run compares each tenth edit, the second one each edit.
	for each, run in ([]int{10, 1}) {
		before := long_source(30)
		defer delete(before)
		f: Fixture
		setup(&f, before, 500)
		defer teardown(&f)
		lay_out(&f.page, 0, 600, 0)
		// The same numbers each run.
		state := rand.create(0x9e3779b97f4a7c15 + u64(run))
		context.random_generator = rand.default_random_generator(&state)
		in_place := 0
		for edit in 0 ..< (run == 0 ? 80 : 160) {
			e: document.Edit
			e.start = rand.int_max(len(f.doc.source) + 1)
			e.end = e.start
			if run == 1 {
				if rand.int_max(5) == 0 {
					e.end = min(e.start + rand.int_max(4), len(f.doc.source))
				} else {
					e.text = KEYS[rand.int_max(len(KEYS))]
				}
			} else if rand.int_max(2) == 0 {
				e.text = PIECES[rand.int_max(len(PIECES))]
			} else {
				e.end = min(e.start + rand.int_max(30), len(f.doc.source))
			}
			now := document.edited(f.doc.source, e)
			defer delete(now)
			change := change_to(&f, string(now))
			in_place += int(change.added > 0 && change.parts_added == 0)
			expect_ok(t, &f.page)
			// A view at some height of the page, as after a scroll.
			y := f.page.origin + f64(rand.int_max(1000)) / 1000 * f.page.content_height
			lay_out(&f.page, y, y + 600, y)
			expect_ok(t, &f.page)
			// Each tenth edit: all of it laid out has the lines of a new
			// layout of the same source, at the same places. The edits
			// between leave parts with no records and parts with records
			// of before, as a view that scrolls does.
			if edit % each != each - 1 {
				continue
			}
			step(&f.page, 1e30)
			expect_ok(t, &f.page)
			fresh: Fixture
			setup(&fresh, string(f.doc.source), 500)
			defer teardown(&fresh)
			step(&fresh.page, 1e30)
			testing.expect(t, abs(f.page.content_height - fresh.page.content_height) < 0.01)
			want, got := page_lines(&fresh.page), page_lines(&f.page)
			defer delete(want)
			defer delete(got)
			testing.expect_value(t, len(got), len(want))
			for value, i in want[:min(len(want), len(got))] {
				testing.expect(t, abs(got[i] - value) < 0.01)
			}
		}
		// Many of the keys changed a block in its place.
		if run == 1 {
			testing.expect(t, in_place > 60, fmt.tprintf("%d edits in place", in_place))
		}
	}
}

@(test)
test_a_caret_has_the_place_of_its_address :: proc(t: ^testing.T) {
	// A paragraph of some lines, a code block with an empty line, a rule.
	f: Fixture
	setup(&f, "One paragraph with enough words in it to go over the end of a line in a narrow page, and then some.\n\n```\nfirst\n\nthird\n```\n\n---\n", 300)
	defer teardown(&f)
	expect_ok(t, &f.page)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	place :: proc(f: ^Fixture, at: document.Address) -> (x, top, height: f32, ok: bool) {
		x, top, height, _, ok = caret_place(&f.page, at)
		return
	}
	// Along a line the caret goes right; at the start of the next line
	// it is at the left again, one line lower.
	x0, top0, height, ok0 := place(&f, {block = 0})
	x5, top5, _, ok5 := place(&f, {block = 0, byte = 5})
	testing.expect(t, ok0 && ok5)
	testing.expect(t, x5 > x0 && top5 == top0 && height > 0)
	second := f.page.parts[0].lines[1]
	x, top, _, _ := place(&f, {block = 0, byte = second.line.start})
	testing.expect_value(t, x, second.x)
	testing.expect_value(t, top, second.top)
	testing.expect(t, top > top0)
	// The end of the text is at the end of its last line.
	last := f.page.parts[0].lines[f.page.parts[0].boxes[0].line_end - 1]
	x, top, _, _ = place(&f, {block = 0, byte = len(document.block_at(&f.doc, 0).text.bytes)})
	testing.expect(t, top == last.top && x > last.x)
	// "first\n\nthird": the empty line has no line record, and the caret
	// is one line below "first" on it, and "third" one more.
	_, first, line, _ := place(&f, {block = 1})
	x, top, _, _ = place(&f, {block = 1, byte = 6})
	testing.expect(t, abs(top - (first + line)) < 0.01)
	_, third, _, _ := place(&f, {block = 1, byte = 7})
	testing.expect(t, abs(third - (first + 2 * line)) < 0.01)
	// A rule has no text, and so no caret.
	_, _, _, ok := place(&f, {block = 2})
	testing.expect(t, !ok)
	// A block with no records has none either.
	g: Fixture
	setup(&g, "Not laid out.\n", 300)
	defer teardown(&g)
	expect_ok(t, &g.page)
	_, _, _, ok = place(&g, {block = 0})
	testing.expect(t, !ok)
}

@(test)
test_the_caret_of_an_empty_document_is_where_its_first_text_starts :: proc(t: ^testing.T) {
	empty: Fixture
	setup(&empty, "", 300)
	defer teardown(&empty)
	step(&empty.page, 1e30)
	expect_ok(t, &empty.page)
	x, top, height := caret_place_empty(&empty.page)
	out: [dynamic]base.Quad
	defer delete(out)
	caret_quad_empty(&empty.page, 2, 0, &out)
	testing.expect_value(t, len(out), 1)
	// The same place as the caret before the first character typed.
	typed: Fixture
	setup(&typed, "a\n", 300)
	defer teardown(&typed)
	step(&typed.page, 1e30)
	expect_ok(t, &typed.page)
	tx, ttop, theight, p, ok := caret_place(&typed.page, {block = 0})
	testing.expect(t, ok)
	testing.expect_value(t, x, tx)
	testing.expect_value(t, empty.page.origin + f64(top), typed.page.parts[p].top + f64(ttop))
	testing.expect_value(t, height, theight)
}

// The top of the line of a caret, as a height of the page.
@(private = "file")
caret_top :: proc(t: ^testing.T, f: ^Fixture, at: document.Address, upstream := false, loc := #caller_location) -> f64 {
	_, y, _, ok := caret_y(&f.page, at, upstream)
	testing.expect(t, ok, loc = loc)
	return y
}

@(test)
test_a_caret_goes_up_and_down_by_one_line :: proc(t: ^testing.T) {
	// A paragraph of some lines, a short one, and a code block with an
	// empty line.
	f: Fixture
	setup(&f, "One paragraph with enough words in it to go over the end of a line in a narrow page, and then some.\n\nSecond.\n\n```\nfirst\n\nthird\n```\n", 300)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	Stop :: struct {
		at:       document.Address,
		upstream: bool,
	}
	// Down from the start, with the x of a place in the first line: each
	// step is one line lower, and no line is left out.
	x, _, _, _, _ := caret_place(&f.page, {block = 0, byte = 6})
	path: [dynamic]Stop
	defer delete(path)
	append(&path, Stop{{block = 0, byte = 6}, false})
	for len(path) < 40 {
		last := path[len(path) - 1]
		next, upstream := caret_line_step(&f.page, last.at, last.upstream, x, true) or_break
		testing.expect(t, caret_top(t, &f, next, upstream) > caret_top(t, &f, last.at, last.upstream))
		append(&path, Stop{next, upstream})
	}
	first_lines := 0
	for stop in path {
		first_lines += int(stop.at.block == 0)
	}
	testing.expect(t, first_lines >= 3)
	// The empty line after the paragraph (in `first_lines`), the short
	// paragraph and its empty line, and the three lines of the code
	// block: the empty one between two with text too.
	testing.expect_value(t, len(path), first_lines + 5)
	testing.expect_value(t, path[first_lines].at.block, 1)
	testing.expect_value(t, path[first_lines + 3].at, document.Address{block = 2, byte = 6})
	testing.expect_value(t, path[len(path) - 1].at.block, 2)
	// And up again, through the same lines.
	at := path[len(path) - 1]
	for i := len(path) - 2; i >= 0; i -= 1 {
		next, upstream, ok := caret_line_step(&f.page, at.at, at.upstream, x, false)
		testing.expect(t, ok)
		testing.expect_value(t, caret_top(t, &f, next, upstream), caret_top(t, &f, path[i].at, path[i].upstream))
		at = {next, upstream}
	}
	_, _, ok := caret_line_step(&f.page, at.at, at.upstream, x, false)
	testing.expect(t, !ok)
}

@(test)
test_a_caret_goes_through_each_block_with_no_text :: proc(t: ^testing.T) {
	// Six headings with no text between two paragraphs, with an empty
	// line after each block: each is a line for the caret, down and up.
	f: Fixture
	setup(&f, "a\n\n# \n\n# \n\n# \n\n# \n\n# \n\n# \n\nz\n", 300)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	at := document.Address{block = 0}
	for block in 1 ..= 7 {
		empty, _, ok := caret_line_step(&f.page, at, false, 40, true)
		testing.expect(t, ok)
		testing.expect_value(t, [2]int{empty.block, document.empty_of(f.page.doc, empty)}, [2]int{block - 1, 1})
		next, _, next_ok := caret_line_step(&f.page, empty, false, 40, true)
		testing.expect(t, next_ok)
		testing.expect_value(t, [2]int{next.block, next.empty}, [2]int{block, 0})
		at = next
	}
	for block := 6; block >= 0; block -= 1 {
		empty, _, ok := caret_line_step(&f.page, at, false, 40, false)
		testing.expect(t, ok)
		testing.expect_value(t, [2]int{empty.block, document.empty_of(f.page.doc, empty)}, [2]int{block, 1})
		next, _, next_ok := caret_line_step(&f.page, empty, false, 40, false)
		testing.expect(t, next_ok)
		testing.expect_value(t, [2]int{next.block, next.empty}, [2]int{block, 0})
		at = next
	}
}

@(test)
test_a_caret_goes_to_the_two_ends_of_its_line :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "One paragraph with enough words in it to go over the end of a line in a narrow page, and then some.\n\n```\nfirst\n\nthird  \n```\n", 300)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	// In the second line of the paragraph: the two ends are in that
	// line, the start at the left and the end right of each place of it.
	second, second_up, found := caret_line_step(&f.page, {block = 0, byte = 6}, false, 60, true)
	testing.expect(t, found)
	start, start_up, _ := caret_line_end(&f.page, second, second_up, false)
	end, end_up, _ := caret_line_end(&f.page, second, second_up, true)
	top := caret_top(t, &f, second, second_up)
	testing.expect(t, start.byte > 0 && end.byte > start.byte)
	testing.expect_value(t, caret_top(t, &f, start, start_up), top)
	testing.expect_value(t, caret_top(t, &f, end, end_up), top)
	sx, _, _, _, _ := caret_place(&f.page, start, start_up)
	ex, _, _, _, _ := caret_place(&f.page, end, end_up)
	x0, _, _, _, _ := caret_place(&f.page, {block = 0})
	testing.expect_value(t, sx, x0)
	testing.expect(t, ex > sx + 100)
	// The end of the line is the byte where the next line starts: the
	// same address is at the start of that line with no side, and the
	// two ends of the line from there are the same two.
	testing.expect(t, end_up && !start_up)
	testing.expect(t, caret_top(t, &f, end, false) > top)
	again, again_up, _ := caret_line_end(&f.page, end, end_up, true)
	testing.expect(t, again == end && again_up)
	back, _, _ := caret_line_end(&f.page, end, end_up, false)
	testing.expect_value(t, back, start)
	// A click right of the text of the first line is at the end of that
	// line, not at the start of the next one.
	first_top := caret_top(t, &f, {block = 0})
	right, right_up, hit := caret_hit(&f.page, 290, first_top + 4)
	testing.expect(t, hit && right_up)
	testing.expect_value(t, caret_top(t, &f, right, right_up), first_top)
	testing.expect_value(t, right, start)
	// The first line starts at the start of the text.
	first, _, _ := caret_line_end(&f.page, {block = 0, byte = 6}, false, false)
	testing.expect_value(t, first, document.Address{block = 0})
	// A line of code ends before its line break, after the spaces that
	// it ends with; an empty line is its own two ends.
	code_end, code_up, _ := caret_line_end(&f.page, {block = 1, byte = 2}, false, true)
	testing.expect_value(t, code_end, document.Address{block = 1, byte = 5})
	testing.expect(t, !code_up)
	code_start, _, _ := caret_line_end(&f.page, {block = 1, byte = 9}, false, false)
	testing.expect_value(t, code_start, document.Address{block = 1, byte = 7})
	spaces_end, _, _ := caret_line_end(&f.page, {block = 1, byte = 9}, false, true)
	testing.expect_value(t, spaces_end, document.Address{block = 1, byte = 14})
	for end_of in ([]bool{false, true}) {
		empty, _, _ := caret_line_end(&f.page, {block = 1, byte = 6}, false, end_of)
		testing.expect_value(t, empty, document.Address{block = 1, byte = 6})
	}
}

@(test)
test_the_end_of_a_line_with_no_space_is_in_that_line :: proc(t: ^testing.T) {
	// Text that a line cuts between two characters: the end of the
	// first line is the start of the second one, and the caret shows at
	// the end of the first.
	f: Fixture
	setup(&f, "\u65e5\u672c\u8a9e\u306e\u6587\u7ae0\u304c\u3053\u3053\u306b\u3042\u308a\u307e\u3059\u3002\u65e5\u672c\u8a9e\u306e\u6587\u7ae0\u304c\u3053\u3053\u306b\u3042\u308a\u307e\u3059\u3002\u65e5\u672c\u8a9e\u306e\u6587\u7ae0\u304c\u3053\u3053\u306b\u3042\u308a\u307e\u3059\u3002\n", 200)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	top := caret_top(t, &f, {block = 0, byte = 3})
	end, upstream, ok := caret_line_end(&f.page, {block = 0, byte = 3}, false, true)
	testing.expect(t, ok && upstream && end.byte > 3)
	testing.expect_value(t, caret_top(t, &f, end, upstream), top)
	// The end again from there is the same place, not the next line's.
	again, again_up, _ := caret_line_end(&f.page, end, upstream, true)
	testing.expect(t, again == end && again_up)
}

@(test)
test_each_empty_paragraph_shows_as_a_line :: proc(t: ^testing.T) {
	// The same two paragraphs with one empty line between, and with
	// more: each line more is a line of the page, so what is after it
	// is lower.
	reader, editor: Fixture
	setup(&reader, "first\n\nsecond\n", 300)
	defer teardown(&reader)
	step(&reader.page, 1e30)
	expect_ok(t, &reader.page)
	setup(&editor, "first\n\n\n\nsecond\n\n", 300)
	defer teardown(&editor)
	step(&editor.page, 1e30)
	expect_ok(t, &editor.page)
	testing.expect_value(t, int(document.block_at(editor.page.doc, 0).empties), 3)
	testing.expect_value(t, int(document.block_at(reader.page.doc, 0).empties), 1)
	testing.expect_value(t, int(document.block_at(editor.page.doc, 1).empties), 1)
	each := f64(empty_height(&editor.page))
	testing.expect_value(t, caret_top(t, &editor, {block = 1}), caret_top(t, &reader, {block = 1}) + 2 * each)
	testing.expect_value(t, editor.page.content_height, reader.page.content_height + 3 * each)
	// The caret goes down through "first", its three empty lines,
	// "second", and the one after it; a click in each line is that line.
	path := []document.Address{{block = 0, byte = 2}, {block = 0, byte = 5, empty = 1}, {block = 0, byte = 5, empty = 2}, {block = 0, byte = 5, empty = 3}, {block = 1, byte = 2}, {block = 1, byte = 6, empty = 1}}
	x, _, _, _ := caret_y(&editor.page, path[0], false)
	for at, i in path {
		cx, y, height, ok := caret_y(&editor.page, at, false)
		testing.expect(t, ok)
		hit, _, found := caret_hit(&editor.page, cx + 1, y + f64(height) / 2)
		testing.expect(t, found)
		testing.expect_value(t, hit, at)
		if i + 1 < len(path) {
			next, _, moved := caret_line_step(&editor.page, at, false, x, true)
			testing.expect(t, moved)
			testing.expect_value(t, next.block, path[i + 1].block)
			testing.expect_value(t, document.empty_of(editor.page.doc, next), document.empty_of(editor.page.doc, path[i + 1]))
			testing.expect(t, caret_top(t, &editor, next) > y)
		}
	}
	// And up again.
	at := path[len(path) - 1]
	for i := len(path) - 2; i >= 0; i -= 1 {
		next, _, moved := caret_line_step(&editor.page, at, false, x, false)
		testing.expect(t, moved)
		testing.expect_value(t, caret_top(t, &editor, next), caret_top(t, &editor, path[i]))
		at = next
	}
	// An empty line is a line with one place.
	for end in ([]bool{false, true}) {
		same, _, ok := caret_line_end(&editor.page, {block = 0, byte = 5, empty = 1}, false, end)
		testing.expect(t, ok)
		testing.expect_value(t, same, document.Address{block = 0, byte = 5, empty = 1})
	}
}

@(test)
test_a_click_puts_a_caret_at_text_with_no_line :: proc(t: ^testing.T) {
	// A code block with empty lines, at its start and between two lines
	// with text, and a list item with nothing in it.
	f: Fixture
	setup(&f, "```\n\nfirst\n\n\nfourth\n```\n\n- \n- item\n", 300)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	// A point in the middle of the line of each address is that address.
	for at in ([]document.Address{{block = 0}, {block = 0, byte = 7}, {block = 0, byte = 8}, {block = 1}}) {
		x, top, height, p, ok := caret_place(&f.page, at)
		testing.expect(t, ok)
		hit, _, found := caret_hit(&f.page, x + 1, f.page.parts[p].top + f64(top + height / 2))
		testing.expect(t, found)
		testing.expect_value(t, hit, at)
	}
	// A point in a line with text is in that text, as before.
	x, top, height, p, _ := caret_place(&f.page, {block = 0, byte = 3})
	hit, _, found := caret_hit(&f.page, x, f.page.parts[p].top + f64(top + height / 2))
	testing.expect(t, found && hit.block == 0 && hit.byte >= 1 && hit.byte <= 6)
}

@(test)
test_a_mark_that_shows_has_the_secondary_color :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "text\n", 500)
	defer teardown(&f)
	f.page.style.text = {20, 20, 20, 255}
	f.page.style.secondary = {120, 120, 120, 255}
	f.page.style.link = {0, 0, 255, 255}
	para: Para
	// A mark of the source that shows at the caret, also the mark of a
	// link and one in a task that is done.
	testing.expect_value(t, span_color(&f.page, &para, {.Mark}, false), f.page.style.secondary)
	testing.expect_value(t, span_color(&f.page, &para, {.Mark}, true), f.page.style.secondary)
	// Each other span as before.
	testing.expect_value(t, span_color(&f.page, &para, {.Link}, false), f.page.style.link)
	testing.expect_value(t, span_color(&f.page, &para, {}, false), f.page.style.text)
	testing.expect_value(t, span_color(&f.page, &para, {}, true), done_color(&f.page))
}

// The number of an item is one line right-aligned to its text, also with
// many digits: it does not break into a second line.
@(test)
test_the_number_of_an_item_is_one_line :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "123456. many digits\n124. b\n", 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	page := only(&f.page)
	for i in 0 ..< 2 {
		box := page.boxes[i]
		// The lines of the box: its text, and its number, which has no
		// source.
		numbers, text_top, number_top := 0, f32(-1), f32(-1)
		for line in page.lines[box.line_first:box.line_end] {
			if page.paras[line.para].src == nil {
				numbers += 1
				number_top = line.top
			} else if text_top < 0 {
				text_top = line.top
			}
		}
		testing.expect_value(t, numbers, 1)
		testing.expect(t, abs(number_top - text_top) < 1, "the number is on the line of the text")
	}
}

// The panel of front matter is an area above the first part: a text for
// each key and each value, pills for the items of a sequence, and a
// hairline below. The page is as much higher, each part is as much
// lower, and no text of the panel is text that a caret or a selection
// can be in.
@(test)
test_front_matter_is_a_panel_above_the_first_part :: proc(t: ^testing.T) {
	plain: Fixture
	setup(&plain, "# Title\n\nText.\n", 600)
	defer teardown(&plain)
	step(&plain.page, 1e30)
	f: Fixture
	setup(&f, "---\ntitle: A draft\ntags: [one, two]\nempty:\n---\n# Title\n\nText.\n", 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	panel := &f.page.panel
	testing.expect(t, panel.height > 3 * f.page.m.body)
	testing.expect_value(t, f.page.parts[0].top, f.page.origin + f64(panel.height))
	testing.expect_value(t, f.page.content_height, plain.page.content_height + f64(panel.height))
	// The records of the first part are the ones of a page with no panel.
	testing.expect_value(t, only(&f.page).boxes[0].top, only(&plain.page).boxes[0].top)
	testing.expect_value(t, len(only(&f.page).lines), len(only(&plain.page).lines))
	// Three keys, a value, two items, and the dash of a value that is
	// empty: one line each. The card, and a token behind each item.
	testing.expect_value(t, len(panel.texts), 7)
	testing.expect_value(t, len(panel.lines), 7)
	testing.expect_value(t, len(panel.decor), 3)
	card := panel.decor[0]
	testing.expect(t, card.radius > 0 && has_edge(card))
	testing.expect_value(t, card.w, f.page.column)
	testing.expect_value(t, card.y + card.h, panel.height)
	for line in panel.lines {
		testing.expect(t, line.top > card.y && line.top + line.line.ascent < card.y + card.h)
		testing.expect(t, line.x > card.x && line.x + line.line.width < card.x + card.w)
	}
	// The two items are in one row, beside each other, right of the keys.
	testing.expect_value(t, len(panel.items), 2)
	one, two := panel.items[0], panel.items[1]
	testing.expect(t, one.w > 0 && one.y == two.y && two.x > one.x + one.w)
	testing.expect(t, one.x > f.page.column_x + panel.lines[0].line.width)
	// Each item is on a token. The token below the pointer is darker,
	// and the page has the same height. The pointer on no item makes
	// it as the others again.
	token := panel.decor[2]
	testing.expect(t, token.radius > 0 && token.x < two.x && token.x + token.w > two.x + two.w)
	testing.expect_value(t, token.color, f.page.style.token)
	high := panel.height
	testing.expect(t, panel_point(&f.page, two.x + 1, f.page.origin + f64(two.y) + 2, true))
	testing.expect_value(t, len(f.page.panel.decor), 3)
	testing.expect_value(t, f.page.panel.decor[2].color, f.page.style.token_hover)
	testing.expect_value(t, f.page.panel.decor[1].color, f.page.style.token)
	testing.expect_value(t, f.page.panel.height, high)
	testing.expect(t, !panel_point(&f.page, two.x + 1, f.page.origin + f64(two.y) + 2, true))
	testing.expect(t, panel_point(&f.page, 0, 0, false))
	testing.expect_value(t, f.page.panel.decor[2].color, f.page.style.token)
	// A closed panel has its first row only, and is lower.
	f.page.panel_closed = true
	panel_remake(&f.page)
	testing.expect_value(t, len(f.page.panel.lines), 2)
	testing.expect_value(t, len(f.page.panel.decor), 1)
	testing.expect(t, f.page.panel.height < high)
	testing.expect_value(t, f.page.panel.entries, 3)
	f.page.panel_closed = false
	panel_remake(&f.page)
	panel = &f.page.panel
	// A point on a text of the panel is on no text of the document, and
	// a caret there goes to the text of the document.
	key := panel.lines[0]
	testing.expect(t, !text_at(&f.page, key.x + 2, f.page.origin + f64(key.top) + 4))
	at, _, placed := caret_hit(&f.page, key.x + 2, f.page.origin + f64(key.top) + 4)
	testing.expect(t, placed && at.block == 0)
	// A narrow page: the items are in rows of their own, in the column.
	narrow: Fixture
	setup(&narrow, "---\ntags: [a long first tag, a long second tag, third]\n---\nText.\n", 260)
	defer teardown(&narrow)
	step(&narrow.page, 1e30)
	rows := 0
	last: f32 = -1
	for d in narrow.page.panel.items {
		testing.expect(t, d.x + d.w <= narrow.page.column_x + narrow.page.column + 0.5)
		rows += int(d.y != last)
		last = d.y
	}
	testing.expect(t, rows >= 2)
	// Front matter with no entry, and front matter that nothing closes
	// (it is Markdown then), make no panel. Front matter with no block
	// after it has its panel.
	for source in ([]string{"---\n---\n# Title\n", "---\ntitle: x\n\n# Title\n"}) {
		g: Fixture
		setup(&g, source, 600)
		step(&g.page, 1e30)
		testing.expect_value(t, g.page.panel.height, f32(0))
		teardown(&g)
	}
	alone: Fixture
	setup(&alone, "---\ntitle: x\n---\n", 600)
	defer teardown(&alone)
	step(&alone.page, 1e30)
	testing.expect(t, alone.page.panel.height > 0)
	testing.expect(t, alone.page.content_height >= f64(alone.page.panel.height))
	// The line of its caret is in the page, below the panel.
	_, caret_top, caret_height := caret_place_empty(&alone.page)
	testing.expect(t, caret_top >= alone.page.panel.height)
	testing.expect(t, f64(caret_top + caret_height) <= alone.page.content_height)
}

// A point on the number of a footnote in the text, and one on the number
// mark of the text of a footnote, are on that footnote; each other
// point is on none. The block of each has a height of the page.
@(test)
test_a_point_is_on_a_footnote :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Text with a note[^a] and more[^b] text.\n\nPlain.\n\n[^a]: The first.\n[^b]: The second.\n", 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	part := only(&f.page)
	src := &f.page.doc.parts[0].blocks[0].text
	seen := 0
	for span in src.spans {
		if .Note not_in span.style {
			continue
		}
		seen += 1
		x0, top, height, _, _ := caret_place(&f.page, {block = 0, byte = span.start})
		x1, _, _, _, _ := caret_place(&f.page, {block = 0, byte = span.end}, true)
		y := part.top + f64(top + height / 2)
		number, definition, ok := note_at(&f.page, (x0 + x1) / 2, y)
		testing.expect(t, ok && !definition)
		testing.expect_value(t, number, span.link)
		// Beside the number, on the text: none.
		_, _, before := note_at(&f.page, x0 - 6, y)
		_, _, after := note_at(&f.page, x1 + 6, y)
		testing.expect(t, !before && !after)
	}
	testing.expect_value(t, seen, 2)
	// The mark of the text of the second footnote, and the text beside it.
	second := part.boxes[3]
	text_x := f.page.column_x + f.page.m.list_indent
	number, definition, ok := note_at(&f.page, text_x - 8, part.top + f64(second.top) + 6)
	testing.expect(t, ok && definition)
	testing.expect_value(t, number, 2)
	_, _, in_text := note_at(&f.page, text_x + 20, part.top + f64(second.top) + 6)
	_, _, in_plain := note_at(&f.page, f.page.column_x + 5, part.top + f64(part.boxes[1].top) + 6)
	testing.expect(t, !in_text && !in_plain)
	// The blocks of a footnote, and their heights of the page.
	definition_block, has := document.note_block(f.page.doc, 2, 0)
	reference_block, has_reference := document.note_block(f.page.doc, 2, 1)
	_, none := document.note_block(f.page.doc, 3, 0)
	testing.expect(t, has && has_reference && !none)
	testing.expect_value(t, definition_block, 3)
	testing.expect_value(t, reference_block, 0)
	y, _, placed := block_top(&f.page, definition_block)
	testing.expect(t, placed)
	testing.expect_value(t, y, part.top + f64(second.top))
}

// The bar of a caret is as high as the font of the text of its line, on
// the line that the text stands on: higher in a heading than in a
// paragraph, and less than the line with a wide line spacing.
@(test)
test_the_caret_is_as_high_as_the_text_of_its_line :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "# Heading\n\nA paragraph.\n", 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	_, heading_y, heading_line, _ := caret_y(&f.page, {block = 0, byte = 2}, false)
	_, heading_bar_y, heading_bar, _ := caret_bar_y(&f.page, {block = 0, byte = 2}, false)
	_, body_y, body_line, _ := caret_y(&f.page, {block = 1, byte = 2}, false)
	_, body_bar_y, body_bar, _ := caret_bar_y(&f.page, {block = 1, byte = 2}, false)
	ascent, descent, _ := text.font_metrics(f.style.body_font)
	testing.expect(t, abs(body_bar - (ascent + descent)) < 0.01)
	testing.expect(t, body_bar < body_line && heading_bar <= heading_line)
	testing.expect(t, heading_bar > body_bar * 1.5)
	// On the line that the glyphs of its line stand on: the top of the
	// bar is the ascent of the font above the baseline of the shaped line.
	part := &f.page.parts[0]
	for line in part.lines {
		if part.paras[line.para].src != &f.page.doc.parts[0].blocks[1].text {
			continue
		}
		baseline := line_baseline(line.top, body_line, line.line.ascent, line.line.descent)
		testing.expect(t, abs(f32(body_bar_y - part.top) + ascent - baseline) < 0.01)
	}
	testing.expect(t, abs((heading_bar_y - heading_y) - f64(heading_line - heading_bar) / 2) < 0.01)
	// The quad that is drawn is the same bar, on whole pixels.
	quads: [dynamic]base.Quad
	defer delete(quads)
	caret_quad(&f.page, {block = 1, byte = 2}, false, -1e30, 1e30, 1, 0, &quads)
	if testing.expect_value(t, len(quads), 1) {
		testing.expect(t, abs(quads[0].size[1] - body_bar) < 1 && quads[0].size[1] < body_line - 2)
	}
	// An empty line after a heading is a line of body text: the same
	// bar, at the same place in its line.
	g: Fixture
	setup(&g, "# Heading\n\n\n\nText.\n", 600)
	defer teardown(&g)
	step(&g.page, 1e30)
	expect_ok(t, &g.page)
	if empty, has := document.empty_address(g.page.doc, 0, 1); testing.expect(t, has) {
		_, empty_y, _, _ := caret_y(&g.page, empty, false)
		_, empty_bar_y, empty_bar, _ := caret_bar_y(&g.page, empty, false)
		testing.expect(t, abs(empty_bar - body_bar) < 0.01)
		testing.expect(t, abs((empty_bar_y - empty_y) - (body_bar_y - body_y)) < 0.01)
	}
	// A heading with no text has the bar of a heading with text, at the
	// same place: the first character does not move the caret.
	h: Fixture
	setup(&h, "#\n\nText.\n", 600)
	defer teardown(&h)
	step(&h.page, 1e30)
	expect_ok(t, &h.page)
	if testing.expect_value(t, h.page.doc.parts[0].blocks[0].kind, document.Block_Kind.Heading) {
		_, bare_bar_y, bare_bar, _ := caret_bar_y(&h.page, {block = 0}, false)
		testing.expect(t, abs(bare_bar - heading_bar) < 0.01)
		testing.expect(t, abs(bare_bar_y - heading_bar_y) < 0.01)
	}
}

// The card of a code block: its fill, with the line of half a point
// around it as its edge, and the round corners of the card of the web
// renderer. The fill is a color of its own, not the background of inline
// code. One record: the display makes the line from it
// (`test_an_edge_is_whole_pixels_on_each_side`).
@(test)
test_the_card_of_code_has_round_corners :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```\ncode\n```\n", 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	part := only(&f.page)
	box := part.boxes[0]
	if !testing.expect(t, box.decor_end - box.decor_first >= 1) {
		return
	}
	card := part.decor[box.decor_first]
	testing.expect_value(t, card.radius, f32(16))
	testing.expect_value(t, card.color, f.style.code_block)
	testing.expect_value(t, card.edge, f.style.code_border)
}

// The line around a box with an edge (the card of a code block, inline
// code) is as wide on all four sides: the quad of the line is the quad
// of the fill with the same whole pixels more on each side, wherever the
// box is between two pixels, at 1x, 2x, and a zoom between. At 1x two
// records that each went to their own pixels lost the line on two sides.
@(test)
test_an_edge_is_whole_pixels_on_each_side :: proc(t: ^testing.T) {
	expect_edge :: proc(t: ^testing.T, edge, fill: base.Quad, scale: f32) {
		line := max(1, math.round(0.5 * scale))
		testing.expectf(t, edge.pos + line == fill.pos && edge.size - 2 * line == fill.size, "scale %v: edge %v %v, fill %v %v", scale, edge.pos, edge.size, fill.pos, fill.size)
		testing.expect_value(t, edge.uv.x, fill.uv.x + line)
		for v in ([4]f32{fill.pos.x, fill.pos.y, fill.size.x, fill.size.y}) {
			testing.expect_value(t, v, math.round(v))
		}
	}
	for scale in ([]f32{1, 1.5, 2, 3}) {
		for fraction in ([]f32{0, 0.2, 0.25, 0.5, 0.6, 0.75}) {
			d := Decor{x = 40 + fraction, y = 10 + 2 * fraction, w = 300.4 + fraction, h = 50.3 + fraction, color = {5, 5, 5, 255}, radius = 16, edge = {2, 2, 2, 255}}
			quads := edged_quads(d, d.color, scale, 123.37 + f64(fraction), 7)
			expect_edge(t, quads[0], quads[1], scale)
			testing.expect_value(t, quads[0].color, d.edge)
			testing.expect_value(t, quads[1].color, d.color)
		}
	}
	// In the display: the cards of code blocks at other fractions of the
	// page, and inline code; each line has its fill right after it.
	f: Fixture
	setup(&f, "Some `code` here.\n\n```\none\n```\n\nText with `more` code.\n\n```\na\nb\nc\n```\n\n> `x`\n\n```\nx\ny\n```\n", 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	for scale in ([]f32{1, 2}) {
		cache: text.Glyph_Cache
		defer text.cache_destroy(&cache)
		text.cache_set_scale(&cache, scale)
		rects, glyphs: [dynamic]base.Quad
		buffer: text.Glyph_Buffer
		defer delete(rects)
		defer delete(glyphs)
		defer text.glyph_buffer_destroy(&buffer)
		display(&f.page, &cache, 0, 1e30, 0, &rects, &glyphs, &buffer)
		edges := 0
		for q, i in rects {
			// The cards have the border of code, inline code the color of
			// the lines of a table.
			if q.color != f.style.code_border && q.color != f.style.rule {
				continue
			}
			edges += 1
			if testing.expect(t, i + 1 < len(rects)) {
				expect_edge(t, q, rects[i + 1], scale)
			}
		}
		// Three cards and three spans of inline code.
		testing.expect_value(t, edges, 6)
	}
}

// The line around a card shows while the view starts in it, below the
// fill: at 2x the line is half a point under the fill.
@(test)
test_the_edge_of_a_card_shows_below_its_fill :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Text.\n\n```\none\n```\n\nMore text.\n", 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	part := &f.page.parts[0]
	bottom: f32 = -1
	for d in part.decor {
		if has_edge(d) {
			bottom = d.y + d.h
		}
	}
	if !testing.expect(t, bottom > 0) {
		return
	}
	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, 2)
	rects, glyphs: [dynamic]base.Quad
	buffer: text.Glyph_Buffer
	defer delete(rects)
	defer delete(glyphs)
	defer text.glyph_buffer_destroy(&buffer)
	from := part.top + f64(bottom) + 0.25
	display(&f.page, &cache, from, from + 400, 0, &rects, &glyphs, &buffer)
	edges := 0
	for q in rects {
		if q.color == f.style.code_border {
			edges += 1
		}
	}
	testing.expect_value(t, edges, 1)
}

// The highlight of Find: one quad for each part of a match in a line
// that shows, the match that the reader is at in its own color, and none
// for a match outside the range.
@(test)
test_the_quads_of_the_matches_of_find :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "A word and a word.\n\n| word | b |\n|---|---|\n| c | Word |\n\nNo match here.\n\nThe last word.\n", 500)
	defer teardown(&f)
	f.style.find, f.style.find_active = {1, 2, 3, 255}, {4, 5, 6, 255}
	f.page.style = f.style
	step(&f.page, 1e30)
	needle := document.find_needle(transmute([]u8)string("word"), context.temp_allocator)
	matches: [dynamic]document.Match
	defer delete(matches)
	document.find_all(&f.doc, needle, false, &matches)
	testing.expect_value(t, len(matches), 5)
	quads: [dynamic]base.Quad
	defer delete(quads)
	find_quads(&f.page, matches[:], 1, 0, f.page.content_height, 2, 0, &quads)
	testing.expect_value(t, len(quads), 5)
	active := 0
	for quad, i in quads {
		testing.expect(t, quad.size.x > 10)
		if quad.color == f.style.find_active {
			active += 1
			testing.expect_value(t, i, 1)
		}
	}
	testing.expect_value(t, active, 1)
	// The two in the first line are side by side.
	testing.expect(t, quads[0].pos.y == quads[1].pos.y && quads[0].pos.x + quads[0].size.x < quads[1].pos.x)
	// Only the ones of the lines in the range.
	clear(&quads)
	find_quads(&f.page, matches[:], -1, 0, 10, 2, 0, &quads)
	testing.expect(t, len(quads) <= 2)
	clear(&quads)
	find_quads(&f.page, nil, -1, 0, f.page.content_height, 2, 0, &quads)
	testing.expect_value(t, len(quads), 0)
}

// The link under a point of the page, and where a heading starts.
@(test)
test_the_link_at_a_point_and_the_top_of_a_heading :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "# One\n\nText with [a link](https://example.com/a) and [two][r] here.\n\n## Two\n\nMore text.\n\n[r]: other.md#part\n", 500)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	testing.expect_value(t, len(f.doc.links), 2)
	// The place of the text of each link, from the carets at its ends.
	text := string(document.block_at(&f.doc, 1).text.bytes[:])
	for name, n in ([]string{"a link", "two"}) {
		at := strings.index(text, name)
		x0, top, height, part := caret_place(&f.page, {block = 1, byte = at}) or_continue
		x1, _, _, _, _ := caret_place(&f.page, {block = 1, byte = at + len(name)}, true)
		y := f.page.parts[part].top + f64(top + height / 2)
		link, on_link := link_at(&f.page, (x0 + x1) / 2, y)
		testing.expect(t, on_link)
		testing.expect_value(t, link, n)
		// And none right before it and right after it.
		_, before := link_at(&f.page, x0 - 6, y)
		_, after := link_at(&f.page, x1 + 6, y)
		testing.expect(t, !before && !after)
	}
	testing.expect_value(t, f.doc.links[0].address, "https://example.com/a")
	testing.expect_value(t, f.doc.links[1].address, "other.md#part")
	// The headings, in their order.
	first, _, has_first := heading_top(&f.page, 0)
	second, _, has_second := heading_top(&f.page, 1)
	_, _, has_third := heading_top(&f.page, 2)
	testing.expect(t, has_first && has_second && !has_third)
	testing.expect(t, second > first + 40)
	top, _, _ := block_top(&f.page, 2)
	testing.expect_value(t, second, top)
	expect_ok(t, &f.page)
}

@(test)
test_the_top_of_a_place_that_raw_html_names :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Intro.\n\n<a id=\"title\"></a>\n### Title\n\n| a |\n|---|\n| b |\n| <a id=\"row\"></a>c |\n\n<details><summary>More</summary>\n\n<a id=\"in\"></a>\n\nHidden.\n\n</details>\n\nOne<br>two<br><a id=\"line\"></a>three\n\n<a id=\"end\"></a>\n", 500)
	defer teardown(&f)
	step(&f.page, 1e30)
	title, _, has_title := anchor_top(&f.page, "title")
	heading, _, _ := heading_top(&f.page, 0)
	testing.expect(t, has_title)
	testing.expect_value(t, title, heading)
	row, _, has_row := anchor_top(&f.page, "row")
	at := document.address_of(&f.doc, strings.index(string(f.doc.source), "c |"))
	_, cell, _, _ := caret_y(&f.page, at, false)
	testing.expect(t, has_row && at.cell == 2)
	testing.expect_value(t, row, cell)
	_, opened, has_hidden := anchor_top(&f.page, "in")
	testing.expect(t, has_hidden && opened)
	last, _, _ := block_top(&f.page, f.doc.count - 2)
	line, _, has_line := anchor_top(&f.page, "line")
	testing.expect(t, has_line && line > last + 30)
	end, _, has_end := anchor_top(&f.page, "end")
	testing.expect(t, has_end && end >= line)
	_, _, has_none := anchor_top(&f.page, "none")
	testing.expect(t, !has_none)
	expect_ok(t, &f.page)
}

// The heading that a height of the page is in: the last one that starts
// at it or above it, also with parts of the page that have no records.
@(test)
test_the_heading_at_a_height_of_the_page :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Intro text.\n\n# One\n\nText.\n\n## Two\n\nMore text.\n\n### Three\n\nThe end.\n", 500)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	tops: [3]f64
	for &top, n in tops {
		top, _, _ = heading_top(&f.page, n)
	}
	testing.expect_value(t, heading_at(&f.page, 0), -1)
	testing.expect_value(t, heading_at(&f.page, tops[0] - 1), -1)
	testing.expect_value(t, heading_at(&f.page, tops[0]), 0)
	testing.expect_value(t, heading_at(&f.page, tops[1] - 1), 0)
	testing.expect_value(t, heading_at(&f.page, tops[1] + 5), 1)
	testing.expect_value(t, heading_at(&f.page, tops[2]), 2)
	testing.expect_value(t, heading_at(&f.page, f.page.content_height + 1000), 2)
	// A long document: the parts above the height count with no records.
	source := long_source(40)
	defer delete(source)
	far: Fixture
	setup(&far, source, 500)
	defer teardown(&far)
	testing.expect(t, len(far.page.parts) > 3)
	y := far.page.parts[3].top + 1
	lay_out(&far.page, y, y + 400, y)
	expect_ok(t, &far.page)
	before := 0
	for part in far.doc.parts[:3] {
		for &b in document.part_blocks(part) {
			before += int(b.kind == .Heading)
		}
	}
	testing.expect(t, before > 0)
	testing.expect(t, heading_at(&far.page, y) >= before - 1)
	testing.expect_value(t, len(far.page.parts[0].boxes), 0)
}

// A link that goes on in the next line is found on each of its lines,
// and a point below the last line or right of it is on no link.
@(test)
test_a_link_over_two_lines_and_points_beside_a_link :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Start words here [a long link text that wraps to the next line still](https://w.example) end.\n\nPara.\n\n[last](u.md)\n", 260)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	part := &f.page.parts[0]
	first := part.boxes[0]
	testing.expect(t, first.line_end - first.line_first >= 2)
	shown := string(document.block_at(&f.doc, 0).text.bytes[:])
	from, to := strings.index(shown, "a long"), strings.index(shown, " end.")
	on, off := 0, 0
	for i in first.line_first ..< first.line_end {
		line := shaped_line(&f.page, 0, i)^
		y := part.top + f64(line.top + part.paras[line.para].line_height / 2)
		for byte in line.line.start ..< line.line.end {
			x0 := line.x + text.line_x_for_index(line.line, byte)
			x1 := line.x + text.line_x_for_index(line.line, byte + 1)
			// Not the space that a line ends with: it is past the end
			// of the text of the line.
			if x1 <= x0 + 1 || (x0 + x1) / 2 > line.x + line.line.width {
				continue
			}
			_, found := link_at(&f.page, (x0 + x1) / 2, y)
			if byte >= from && byte < to {
				on += int(found)
				testing.expectf(t, found, "byte %d of the link is on no link", byte)
			} else {
				off += int(found)
			}
		}
	}
	testing.expect(t, on > 30)
	testing.expect_value(t, off, 0)
	// The link in the last line of the page.
	x, top, height, p, placed := caret_place(&f.page, {block = 2, byte = 2})
	testing.expect(t, placed)
	y := f.page.parts[p].top + f64(top + height / 2)
	_, on_last := link_at(&f.page, x, y)
	testing.expect(t, on_last)
	for below in ([]f64{f64(height), 200, 2000}) {
		_, found := link_at(&f.page, x, y + below)
		testing.expectf(t, !found, "a point %v below the link is on it", below)
	}
	_, above := link_at(&f.page, x, y - f64(height))
	_, right := link_at(&f.page, x + 200, y)
	testing.expect(t, !above && !right)
}

// A link in text that reads from right to left: each letter of it is on
// the link over all of its width, and the spaces beside it are on none.
@(test)
test_a_link_in_text_from_right_to_left :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "\u05e9\u05dc\u05d5\u05dd [\u05e2\u05d5\u05dc\u05dd \u05d9\u05e4\u05d4](u.md) \u05e1\u05d5\u05e3.\n\nStart [\u05e9\u05dc\u05d5\u05dd \u05e2\u05d5\u05dc\u05dd](v.md) end\n", 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	for block in 0 ..< 2 {
		b := document.block_at(&f.doc, block)
		p, slot := document.locate(&f.doc, block)
		part := &f.page.parts[p]
		box := part.boxes[slot]
		line := shaped_line(&f.page, p, box.line_first)^
		y := part.top + f64(line.top + part.paras[line.para].line_height / 2)
		bytes := b.text.bytes[:]
		for at := line.line.start; at < line.line.end; {
			_, size := utf8.decode_rune(bytes[at:])
			lo, hi := text.line_char_edges(line.line, at, at + size)
			lo, hi = line.x + lo, line.x + hi
			linked := .Link in document.span_at(&b.text, at).style
			if hi - lo > 2 {
				for part_of in ([]f32{0.1, 0.5, 0.9}) {
					_, found := link_at(&f.page, lo + (hi - lo) * part_of, y)
					testing.expectf(t, found == linked, "block %d, byte %d at %v of its width: on a link is %v, not %v", block, at, part_of, found, linked)
				}
			}
			at += size
		}
	}
}

// The marks of code show at a caret at their start, and take room in
// its line: a word at the end of that line goes to the next line. One
// line down, in the lines with the marks, is that word; with the caret
// there the marks go, and the word is in the line of the code again,
// the line that the caret left. One line down from the place that the
// caret left, in the lines that show after the move, is the next line
// (`line_again` in mdcore.odin). The caret walk of the benchmark
// stopped at this ("a line down that is not lower").
@(test)
test_a_line_down_from_marks_that_go :: proc(t: ^testing.T) {
	found := false
	// Text before the code of a length that puts a word at the end of
	// its line that the marks push into the next line.
	for words := 0; words < 120 && !found; words += 1 {
		b := strings.builder_make()
		defer strings.builder_destroy(&b)
		for i in 0 ..< words {
			strings.write_string(&b, i % 3 == 0 ? "is " : "word ")
		}
		strings.write_string(&b, "`some code` and the words after it, as many as go over the end of two lines of this narrow page.\n")
		source := strings.to_string(b)
		f: Fixture
		setup(&f, source, 400)
		step(&f.page, 1e30)
		code := strings.index_byte(source, '`')
		// The caret before the code: its marks show.
		places, change := document.reveal_block(&f.doc, 0, code)
		apply_change(&f.page, change)
		step(&f.page, 1e30)
		expect_ok(t, &f.page)
		from := document.address_for(&f.doc, places[:], 0, code)
		next, next_upstream, stepped := caret_line_step(&f.page, from, false, f.page.column_x, true)
		went, placed := document.place_of(&f.doc, places[:], next)
		delete(places)
		// The caret there: no marks.
		places, change = document.reveal_block(&f.doc, 0, nil)
		apply_change(&f.page, change)
		step(&f.page, 1e30)
		expect_ok(t, &f.page)
		left := document.address_for(&f.doc, places[:], 0, code)
		there := document.address_for(&f.doc, places[:], 0, went)
		delete(places)
		_, left_y, _, left_ok := caret_y(&f.page, left, false)
		_, y, _, y_ok := caret_y(&f.page, there, next_upstream)
		if stepped && placed && left_ok && y_ok && y <= left_y {
			found = true
			// From the place that the caret left, in these lines: the
			// next line, at its start.
			again, again_upstream, again_ok := caret_line_step(&f.page, left, false, f.page.column_x, true)
			_, lower, _, _ := caret_y(&f.page, again, again_upstream)
			testing.expect(t, again_ok && lower > left_y)
			testing.expect(t, again.byte > there.byte)
			x, _, _, _, _ := caret_place(&f.page, again, again_upstream)
			testing.expect_value(t, x, f.page.column_x)
		}
		teardown(&f)
	}
	testing.expect(t, found)
}

// The code block under a point, for the buttons of the host: on its
// card only, with the text of the code, and not on the paragraph above it.
@(test)
test_the_code_block_at_a_point :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Text\n\n```swift\nlet a = 1\nlet b = 2\n```\n\n- item\n\n  ```\n  in a list\n  ```\n", 600)
	defer teardown(&f)
	lay_out(&f.page, -1e30, 1e30, 0)
	part := &f.page.parts[0]
	box := part.boxes[1]
	card := part.decor[box.decor_first]
	middle := part.top + f64(card.y + card.h / 2)
	found, ok := code_block_at(&f.page, card.x + 10, middle)
	testing.expect(t, ok)
	code, _ := code_text(&f.page, found.key)
	testing.expect_value(t, string(code), "let a = 1\nlet b = 2")
	testing.expect_value(t, [4]f32{found.left, f32(found.top - part.top), found.width, found.height}, [4]f32{card.x, card.y, card.w, card.h})
	testing.expect_value(t, found.most_x, 0)
	// Beside the card, and on the paragraph above it.
	_, beside := code_block_at(&f.page, card.x - 2, middle)
	_, above := code_block_at(&f.page, card.x + 10, part.top + f64(part.boxes[0].top + 2))
	testing.expect(t, !beside && !above)
	// In a list item: the indented card.
	inner := part.decor[part.boxes[3].decor_first]
	found, ok = code_block_at(&f.page, inner.x + 4, part.top + f64(inner.y + inner.h / 2))
	testing.expect(t, ok)
	code, _ = code_text(&f.page, found.key)
	testing.expect_value(t, string(code), "in a list")
	testing.expect(t, found.left > card.x)
	// No text for a key of no code block.
	_, none := code_text(&f.page, {0, 1})
	testing.expect(t, !none)
}

// A long line of code is one line past the edge of its card. The block
// moves sideways where the host's scroll view is, also past its edges
// for a bounce; a new layout puts it back between them. A wrapped block
// has the line in lines of the card again.
@(test)
test_a_code_block_that_moves_sideways_and_wraps :: proc(t: ^testing.T) {
	long := strings.repeat("word ", 60, context.temp_allocator)
	source := fmt.tprintf("```\nshort\n%s\n```\n\nAfter\n", long)
	f: Fixture
	setup(&f, source, 400)
	defer teardown(&f)
	lay_out(&f.page, -1e30, 1e30, 0)
	part := &f.page.parts[0]
	box := part.boxes[0]
	card := part.decor[box.decor_first]
	testing.expect_value(t, box.line_end - box.line_first, 2)
	x0 := part.lines[box.line_first].x
	testing.expect(t, part.lines[box.line_first + 1].line.width > card.w)
	middle := part.top + f64(card.y + card.h / 2)
	found, _ := code_block_at(&f.page, card.x + 20, middle)
	testing.expect(t, found.most_x > 0)
	// The block is in the list of the blocks that scroll, and the
	// paragraph after it is not.
	listed: [4]Code_Block
	testing.expect_value(t, code_blocks_between(&f.page, 0, 1e30, listed[:]), 1)
	testing.expect_value(t, listed[0].key, found.key)
	// Sideways: each line starts that much further left.
	testing.expect(t, code_scroll_to(&f.page, found.key, 30))
	testing.expect_value(t, check(&f.page), "")
	testing.expect_value(t, part.lines[box.line_first].x, x0 - 30)
	testing.expect_value(t, part.lines[box.line_first + 1].x, x0 - 30)
	testing.expect(t, !code_scroll_to(&f.page, found.key, 30))
	// To the end: the end of the widest line, with the padding, at the
	// right of the card.
	testing.expect(t, code_scroll_to(&f.page, found.key, found.most_x))
	widest := part.lines[box.line_first + 1]
	testing.expect(t, abs(widest.x + widest.line.width + CODE_PAD - (card.x + card.w)) <= 1)
	// The text out of the card shows nothing out of it.
	glyphs, rects: [dynamic]base.Quad
	defer delete(glyphs)
	defer delete(rects)
	buffer: text.Glyph_Buffer
	defer text.glyph_buffer_destroy(&buffer)
	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, 1)
	display(&f.page, &cache, 0, 1e30, 0, &rects, &glyphs, &buffer)
	testing.expect(t, len(glyphs) > 0)
	for q in glyphs {
		if q.pos.y > card.y + card.h {
			continue // the paragraph below
		}
		testing.expectf(t, q.pos.x >= math.round(card.x) && q.pos.x + q.size.x <= math.round(card.x + card.w), "q %v %v card %v %v", q.pos, q.size, card.x, card.w)
	}
	// Past the end in a bounce; a new layout puts it back at the end.
	testing.expect(t, code_scroll_to(&f.page, found.key, found.most_x + 40))
	remake_blocks(&f.page, 0, 0, 1)
	testing.expect_value(t, check(&f.page), "")
	part = &f.page.parts[0]
	testing.expect_value(t, f.page.code_views[found.key].x, found.most_x)
	testing.expect_value(t, part.boxes[0].code_x, found.most_x)
	// Wrapped: the long line is lines in the card, at its left edge, and
	// the block is higher; the text below it went down.
	after := part.boxes[1].top
	testing.expect(t, code_set_wrapped(&f.page, found.key, true))
	testing.expect_value(t, check(&f.page), "")
	part = &f.page.parts[0]
	box = part.boxes[0]
	testing.expect(t, box.line_end - box.line_first > 2)
	testing.expect_value(t, part.lines[box.line_first].x, x0)
	testing.expect(t, part.boxes[1].top > after)
	testing.expect(t, !code_scroll_to(&f.page, found.key, 30))
	testing.expect_value(t, code_blocks_between(&f.page, 0, 1e30, listed[:]), 0)
	found, _ = code_block_at(&f.page, card.x + 20, middle)
	testing.expect(t, found.wrapped)
	// And back: one line, at the left edge.
	testing.expect(t, code_set_wrapped(&f.page, found.key, false))
	testing.expect_value(t, check(&f.page), "")
	box = f.page.parts[0].boxes[0]
	testing.expect_value(t, box.line_end - box.line_first, 2)
}

// A caret at the end of a long line of code moves its block sideways for
// it to show, and one at the start moves it back.
@(test)
test_a_caret_in_a_long_line_of_code :: proc(t: ^testing.T) {
	long := strings.repeat("word ", 60, context.temp_allocator)
	f: Fixture
	setup(&f, fmt.tprintf("```\n%s\n```\n", long), 400)
	defer teardown(&f)
	lay_out(&f.page, -1e30, 1e30, 0)
	part := &f.page.parts[0]
	card := part.decor[part.boxes[0].decor_first]
	end := document.Address{block = 0, byte = len(f.doc.parts[0].blocks[0].text.bytes)}
	moved := code_reveal(&f.page, end, false)
	testing.expect(t, moved > 0)
	testing.expect_value(t, check(&f.page), "")
	x, _, _, _, _ := caret_place(&f.page, end)
	testing.expectf(t, x <= card.x + card.w - CODE_PAD && x > card.x, "x %v", x)
	testing.expect_value(t, code_reveal(&f.page, end, false), 0)
	// The start of the line: out of the card now, and back.
	testing.expect(t, code_hides(&f.page, {block = 0, byte = 0}, false))
	testing.expect_value(t, code_reveal(&f.page, {block = 0, byte = 0}, false), -moved)
	testing.expect(t, !code_hides(&f.page, {block = 0, byte = 0}, false))
	testing.expect_value(t, f.page.code_views[{0, f.doc.parts[0].blocks[0].source}], Code_View{})
}

// A code block that moved keeps its place when an edit above it gives it
// another key, and another document forgets what the reader did.
@(test)
test_a_code_block_keeps_its_place_in_an_edit_above_it :: proc(t: ^testing.T) {
	long := strings.repeat("word ", 60, context.temp_allocator)
	f: Fixture
	setup(&f, fmt.tprintf("Text\n\n```\n%s\n```\n", long), 400)
	defer teardown(&f)
	lay_out(&f.page, -1e30, 1e30, 0)
	card := f.page.parts[0].decor[f.page.parts[0].boxes[1].decor_first]
	middle := f.page.parts[0].top + f64(card.y + card.h / 2)
	found, _ := code_block_at(&f.page, card.x + 20, middle)
	testing.expect(t, code_scroll_to(&f.page, found.key, 40))
	x := f.page.parts[0].lines[f.page.parts[0].boxes[1].line_first].x
	// One more letter in the paragraph above: the code block has another
	// start, and its records stay.
	change := document.apply(&f.doc, {0, 0, "A"})
	apply_change(&f.page, change)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	moved, _ := code_block_at(&f.page, card.x + 20, middle)
	testing.expect(t, moved.key != found.key)
	testing.expect_value(t, moved.x, 40)
	testing.expect_value(t, f.page.parts[0].lines[f.page.parts[0].boxes[1].line_first].x, x)
	// A scroll from there goes from where the lines are.
	testing.expect(t, code_scroll_to(&f.page, moved.key, 0))
	testing.expect_value(t, f.page.parts[0].lines[f.page.parts[0].boxes[1].line_first].x, x + 40)
	// Another document: wrapped and moved blocks are new ones again.
	testing.expect(t, code_set_wrapped(&f.page, moved.key, true))
	testing.expect(t, code_views_forget(&f.page))
	testing.expect_value(t, check(&f.page), "")
	testing.expect_value(t, len(f.page.code_views), 0)
	again, _ := code_block_at(&f.page, card.x + 20, middle)
	testing.expect(t, !again.wrapped)
}

// The number of a list item that starts with a wide code block is no text
// of the block: the cut at the card leaves it.
@(test)
test_the_number_beside_a_wide_code_block_shows :: proc(t: ^testing.T) {
	long := strings.repeat("word ", 60, context.temp_allocator)
	f: Fixture
	setup(&f, fmt.tprintf("1. ```\n   %s\n   ```\n", long), 400)
	defer teardown(&f)
	lay_out(&f.page, -1e30, 1e30, 0)
	part := &f.page.parts[0]
	card := part.decor[part.boxes[0].decor_first]
	glyphs, rects: [dynamic]base.Quad
	defer delete(glyphs)
	defer delete(rects)
	buffer: text.Glyph_Buffer
	defer text.glyph_buffer_destroy(&buffer)
	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, 1)
	display(&f.page, &cache, 0, 1e30, 0, &rects, &glyphs, &buffer)
	left_of_card := 0
	for q in glyphs {
		if q.pos.x + q.size.x <= card.x {
			left_of_card += 1
		}
	}
	testing.expect(t, left_of_card > 0)
}

// A long code block that is laid out in steps keeps its lines together
// when an edit above it gives it another key between two steps.
@(test)
test_a_code_block_in_progress_keeps_its_place_in_an_edit_above_it :: proc(t: ^testing.T) {
	b: strings.Builder
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "Text\n\n```\n")
	for i in 0 ..< 400 {
		fmt.sbprintf(&b, "line %d %s\n", i, strings.repeat("word ", 30, context.temp_allocator))
	}
	strings.write_string(&b, "```\n")
	f: Fixture
	setup(&f, strings.to_string(b), 400)
	defer teardown(&f)
	// Only the first view of the block.
	step(&f.page, 300)
	testing.expect_value(t, check(&f.page), "")
	testing.expect(t, !f.page.parts[0].complete)
	card := f.page.parts[0].decor[f.page.parts[0].boxes[1].decor_first]
	found, _ := code_block_at(&f.page, card.x + 20, f.page.parts[0].top + f64(card.y + 30))
	testing.expect(t, code_scroll_to(&f.page, found.key, 40))
	testing.expect_value(t, check(&f.page), "")
	change := document.apply(&f.doc, {0, 0, "A"})
	apply_change(&f.page, change)
	testing.expect_value(t, check(&f.page), "")
	// The rest of it.
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	box := part.boxes[1]
	first := part.lines[box.line_first].x
	for line in part.lines[box.line_first:box.line_end] {
		testing.expect_value(t, line.x, first)
	}
	testing.expect_value(t, box.code_x, 40)
}

// A caret after many spaces at the end of a line that fits moves its
// block; the text of the block is cut at its card all the same.
@(test)
test_a_moved_block_that_fits_is_cut_at_its_card :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, fmt.tprintf("```\nshort%s\n```\n", strings.repeat(" ", 200, context.temp_allocator)), 400)
	defer teardown(&f)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	end := document.Address{block = 0, byte = len(f.doc.parts[0].blocks[0].text.bytes)}
	testing.expect(t, code_reveal(&f.page, end, false) > 0)
	testing.expect_value(t, check(&f.page), "")
	_, _, clipped := code_clip(&f.page, &f.page.parts[0], 0, 1)
	testing.expect(t, clipped)
}

// A block in progress that moved sideways and then has a wider card,
// where its lines that are laid out fit: they go back to their place,
// because the host has no scroll view for a block whose lines fit.
@(test)
test_a_wider_card_puts_back_a_block_in_progress :: proc(t: ^testing.T) {
	b: strings.Builder
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "```\n")
	for i in 0 ..< 400 {
		fmt.sbprintf(&b, "line %d %s\n", i, strings.repeat("word ", 12, context.temp_allocator))
	}
	strings.write_string(&b, "```\n")
	f: Fixture
	setup(&f, strings.to_string(b), 400)
	defer teardown(&f)
	step(&f.page, 300)
	testing.expect_value(t, check(&f.page), "")
	card := f.page.parts[0].decor[f.page.parts[0].boxes[0].decor_first]
	found, _ := code_block_at(&f.page, card.x + 20, f.page.parts[0].top + f64(card.y + 30))
	testing.expect(t, found.most_x > 0)
	testing.expect(t, code_scroll_to(&f.page, found.key, found.most_x))
	testing.expect_value(t, check(&f.page), "")
	// A layout of a wide page, of its first view only.
	begin(&f.page, &f.doc, f.style, 2000)
	step(&f.page, 300)
	testing.expect_value(t, check(&f.page), "")
	testing.expect(t, !f.page.parts[0].complete)
	box := f.page.parts[0].boxes[0]
	testing.expect_value(t, box.code_x, 0)
	_, _, clipped := code_clip(&f.page, &f.page.parts[0], 0, 1)
	testing.expect(t, !clipped)
}

// The edges of the cells of a table as two lists (`Table_Grid`): the
// top of each row that is laid out, and the bottom of the last one.
grid_edges :: proc(part: ^Part, box: Box, b: ^document.Block) -> (xs, ys: []f32, ok: bool) {
	g := table_grid(part, box, b) or_return
	ys = make([]f32, len(g.rows) + 1, context.temp_allocator)
	for &y, row in ys {
		y = grid_top(g, row)
	}
	return g.xs, ys, true
}

@(test)
test_selected_cells_of_a_table_are_one_box_on_the_grid :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "| A | B | C |\n|---|---|---|\n| a1 | b1 | c1 |\n| a2 | b2 | c2 |\n", 600)
	defer teardown(&f)
	f.page.style.selection = {9, 9, 9, 255}
	f.page.style.selection_edge = {8, 8, 8, 255}
	testing.expect(t, step(&f.page, 1e30))
	expect_ok(t, &f.page)
	part := &f.page.parts[0]
	box := part.boxes[0]
	xs, ys, ok := grid_edges(part, box, &f.doc.parts[0].blocks[0])
	testing.expect(t, ok)
	testing.expect_value(t, len(ys), 4)
	// The grid goes left to right and down, and holds the text of each
	// cell.
	for i in 1 ..< len(xs) {
		testing.expect(t, xs[i] > xs[i - 1])
	}
	for i in 1 ..< len(ys) {
		testing.expect(t, ys[i] > ys[i - 1])
	}
	testing.expect_value(t, ys[0], box.top)
	testing.expect_value(t, ys[3], box.bottom)
	for line in part.lines[box.line_first:box.line_end] {
		cell := document.cell_of(&f.doc.parts[0].blocks[0], part.paras[line.para].src)
		row, column := cell / 3, cell % 3
		testing.expect(t, line.x >= xs[column] && line.x < xs[column + 1])
		testing.expect(t, line.top >= ys[row] && line.top + line.height <= ys[row + 1])
	}
	// From a1 down to a2: the fill and the line of one box over the
	// first column of the two rows, and no highlight of text.
	quads: [dynamic]base.Quad
	defer delete(quads)
	s := document.Selection{active = true, anchor = {cell = 3}, focus = {cell = 6, byte = 1}}
	selection_quads(&f.page, s, -1e30, 1e30, 1, 0, &quads)
	testing.expect_value(t, len(quads), 2)
	if len(quads) == 2 {
		testing.expect_value(t, quads[0].color, base.Color{8, 8, 8, 25})
		testing.expect_value(t, quads[1].color, base.Color{8, 8, 8, 255})
		// The box is over the line above it (of the row before) and the
		// line of the frame at its left, and out of them by CELLS_OUTSET
		// pixels (a point at this scale).
		testing.expect_value(t, quads[0].pos, [2]f32{math.round(xs[0] - 1), f32(math.round(f64(ys[1] - 2) + part.top))})
		// And over the line right of it (of the next column).
		testing.expect_value(t, quads[0].size.x, math.round(xs[1] + 2) - math.round(xs[0] - 1))
		// Its line is over all of each line of the grid along it.
		testing.expect_value(t, quads[1].uv.y, 2)
		// The first column of the last two rows: round as the table at
		// its bottom left corner only, on the center of the frame's curve.
		testing.expect_value(t, quads[0].uvsize, [2]f32{TABLE_RADIUS + 1, 4})
		testing.expect_value(t, quads[0].uv.x, f32(CELLS_RADIUS))
	}
	// In one cell: the text.
	clear(&quads)
	s.focus = {cell = 3, byte = 1}
	selection_quads(&f.page, s, -1e30, 1e30, 1, 0, &quads)
	testing.expect_value(t, len(quads), 1)
	testing.expect_value(t, quads[0].uv.y, 0)
}

@(test)
test_a_cell_that_ends_with_a_break_has_an_empty_line_after_it :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "| a | b |\n|---|---|\n| c<br> | d |\n", 600)
	defer teardown(&f)
	testing.expect(t, step(&f.page, 1e30))
	expect_ok(t, &f.page)
	part := &f.page.parts[0]
	box := part.boxes[0]
	// The header, the line of "c", and the empty line after the break.
	testing.expect_value(t, box.line_end - box.line_first, 5)
	// The caret after the break is in the empty line, below "c".
	_, c_top, _, ok1 := caret_y(&f.page, {cell = 2, byte = 1}, false)
	_, end_top, _, ok2 := caret_y(&f.page, {cell = 2, byte = 2}, false)
	testing.expect(t, ok1 && ok2)
	testing.expect(t, end_top > c_top)
}

@(test)
test_a_click_in_a_cell_with_no_text_is_in_that_cell :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "| a | |\n|---|---|\n|  | d |\n", 600)
	defer teardown(&f)
	testing.expect(t, step(&f.page, 1e30))
	expect_ok(t, &f.page)
	part := &f.page.parts[0]
	box := part.boxes[0]
	xs, ys, ok := grid_edges(part, box, &f.doc.parts[0].blocks[0])
	testing.expect(t, ok)
	// The middle of the second cell of the header, and of the first cell
	// of the second row: no line is there.
	at, _, hit := caret_hit(&f.page, (xs[1] + xs[2]) / 2, part.top + f64(ys[0] + ys[1]) / 2)
	testing.expect(t, hit)
	testing.expect_value(t, at, document.Address{cell = 1})
	at, _, hit = caret_hit(&f.page, (xs[0] + xs[1]) / 2, part.top + f64(ys[1] + ys[2]) / 2)
	testing.expect_value(t, at, document.Address{cell = 2})
	// A cell with text: its text, as before.
	at, _, hit = caret_hit(&f.page, xs[2] - 2, part.top + f64(ys[1] + ys[2]) / 2)
	testing.expect_value(t, at.cell, 3)
}

// Inline code that goes on over lines: on each line its background is
// as far from the ink of the first character there as from the ink of
// the first character of the code, whatever character starts the line.
@(test)
test_wrapped_inline_code_has_the_same_room_on_each_line :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "`iiiiiii WWWWWWW iiiiiii WWWWWWW`\n", 120)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	part := &f.page.parts[0]
	side := code_side(f.page.m.body)
	code_font := span_font(&f.page, {.Code}, f.page.m.body, false)
	buf: text.Glyph_Buffer
	defer text.glyph_buffer_destroy(&buf)
	lines := 0
	for ln in part.lines {
		para := &part.paras[ln.para]
		text.line_glyphs(ln.line, &buf)
		// The ink of the first character of the line that is not a space.
		ink: f32
		found := false
		for run in buf.runs {
			for k in run.first ..< run.end {
				char := rune(para.src.bytes[para.base + buf.glyphs.index[k]])
				if char == ' ' || char == '`' {
					continue
				}
				left, _ := text.glyph_side_room(code_font, char)
				ink = ln.x + f32(buf.glyphs.at[k].x) + left
				found = true
				break
			}
			if found {
				break
			}
		}
		if !found {
			continue
		}
		for d in part.decor {
			if d.color == f.style.code_background && abs(d.y - (ln.top + ln.height / 2)) < ln.height / 2 {
				testing.expectf(t, abs(ink - d.x - side) < 0.01, "line %d: room %v, not %v", lines, ink - d.x, side)
				lines += 1
			}
		}
	}
	testing.expect(t, lines >= 2)
}

// A drag selects whole rows of the panel, as the cells of a table: a
// point of the card is in a row, the highlight is over the rows, and
// the copy of rows is the lines of their entries.
@(test)
test_rows_of_the_front_matter_panel_are_selected_as_cells :: proc(t: ^testing.T) {
	source :: "---\ntitle: A draft\ntags:\n  - one\n  - two\nempty:\n---\n# Title\n\nText.\n"
	f: Fixture
	setup(&f, source, 600)
	defer teardown(&f)
	step(&f.page, 1e30)
	panel := &f.page.panel
	testing.expect_value(t, len(panel.rows), 3)
	card := panel.decor[0]
	x := card.x + card.w / 2
	for r, i in panel.rows {
		row, ok := panel_row_at(&f.page, x, f.page.origin + f64(r.y + r.h / 2))
		testing.expect(t, ok)
		testing.expect_value(t, row, i)
	}
	// The room of the card above the first row is of that row, and a
	// point out of the card is in no row, but for a drag.
	row, ok := panel_row_at(&f.page, x, f.page.origin + f64(card.y + 1))
	testing.expect(t, ok && row == 0)
	_, ok = panel_row_at(&f.page, card.x - 4, f.page.origin + f64(panel.rows[1].y + 1))
	testing.expect(t, !ok)
	row, ok = panel_row_at(&f.page, card.x - 4, f.page.origin + f64(panel.rows[1].y + 1), true)
	testing.expect(t, ok && row == 1)
	_, ok = panel_row_at(&f.page, x, f.page.origin + f64(panel.height + 1), true)
	testing.expect(t, !ok)
	// The lines of the entries, with the lines of the items.
	testing.expect_value(t, string(panel_rows_source(&f.page, 1, 2)), "tags:\n  - one\n  - two\n")
	testing.expect_value(t, string(panel_rows_source(&f.page, 0, 2)), "title: A draft\ntags:\n  - one\n  - two\n")
	// All of the rows: the front matter with its marks.
	testing.expect_value(t, string(panel_rows_source(&f.page, 0, 3)), "---\ntitle: A draft\ntags:\n  - one\n  - two\nempty:\n---\n")
	testing.expect_value(t, len(panel_rows_source(&f.page, 2, 2)), 0)
	// One highlight over the rows, in the card.
	quads: [dynamic]base.Quad
	defer delete(quads)
	panel_rows_quad(&f.page, 1, 3, 1, 0, &quads)
	testing.expect_value(t, len(quads), 1)
	testing.expect(t, quads[0].pos.x > card.x && quads[0].pos.x + quads[0].size.x < card.x + card.w)
	testing.expect_value(t, quads[0].color, f.page.style.selection)
	panel_rows_quad(&f.page, 1, 4, 1, 0, &quads)
	testing.expect_value(t, len(quads), 1)
}

// A selection over empty lines marks each that it goes over, at its
// caret place and as high as its line, as a line break that is selected;
// not the one where it ends (the caret is there), and not the text
// lines, which have their highlight of text.
@(test)
test_a_selection_marks_the_empty_lines_that_it_goes_over :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "ab\n\n\n\ncd\n", 400)
	defer teardown(&f)
	step(&f.page, 1e30)
	testing.expect_value(t, int(document.block_at(&f.doc, 0).empties), 3)
	quads: [dynamic]base.Quad
	defer delete(quads)
	// From the end of "ab" to empty line 2: line 1 only.
	s := document.Selection{active = true, anchor = {byte = 2}, focus = {byte = 2, empty = 2}}
	selection_quads(&f.page, s, -1e30, 1e30, 1, 0, &quads)
	testing.expect_value(t, len(quads), 1)
	if len(quads) == 1 {
		x, top, height, _, ok := caret_place(&f.page, {byte = 2, empty = 1})
		testing.expect(t, ok)
		testing.expect_value(t, quads[0].pos, [2]f32{math.round(x), math.round(top)})
		testing.expect_value(t, quads[0].size.y, math.round(top + height) - math.round(top))
	}
	// From "b" over all three to "c": the text of the two lines, and the
	// three marks.
	clear(&quads)
	s = document.Selection{active = true, anchor = {byte = 1}, focus = {block = 1, byte = 1}}
	selection_quads(&f.page, s, -1e30, 1e30, 1, 0, &quads)
	testing.expect_value(t, len(quads), 5)
}

// The empty line after a closed alert is laid out with the hidden block:
// it goes out of the estimate of the rest of the part, so a layout that
// stops in a long code block after it counts it one time.
@(test)
test_the_empty_line_after_a_closed_alert_counts_one_time :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "> [!faq]- Why?\n> Because.\n\n```\n")
	for i in 0 ..< 4000 {
		strings.write_string(&b, "a line of code\n")
	}
	strings.write_string(&b, "```\n\nAfter\n")
	f: Fixture
	setup(&f, strings.to_string(b), 500)
	defer teardown(&f)
	lay_out(&f.page, 0, 200, 0)
	part := &f.page.parts[0]
	testing.expect(t, part.in_block && len(part.boxes) == 3)
	testing.expect(t, block_hidden(&f.page, 1, document.block_at(&f.doc, 1)))
	testing.expect(t, abs(part.rest - estimate(&f.page, 0, len(part.boxes))) < 0.01)
}

// An empty line above an alert is the space above its card, as the empty
// line below it is the space below: no gap of a large block on top.
@(test)
test_an_empty_line_above_an_alert_is_its_space :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Intro.\n\n> [!note] Title\n> Text.\n\nAfter.\n", 500)
	defer teardown(&f)
	lay_out(&f.page, 0, 2000, 0)
	boxes := f.page.parts[0].boxes
	_, pad, _ := alert_pad(&f.page)
	line := empty_height(&f.page)
	card := boxes[1].top - pad
	// The empty line is in the box of the paragraph above the card.
	testing.expect_value(t, card, boxes[0].bottom)
	// Below: the card's padding, then one empty line, then the paragraph.
	testing.expect_value(t, boxes[3].top - (boxes[2].bottom - line), line)
}

// The empty lines after a rule are lines of the page, as after other
// blocks: an empty line above and below a rule is the same space on its
// two sides, and the caret goes down and up through each line below it,
// where a click puts it too.
@(test)
test_the_empty_lines_after_a_rule_are_lines_of_the_page :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "ab\n\n---\n\n\ncd\n", 400)
	defer teardown(&f)
	step(&f.page, 1e30)
	expect_ok(t, &f.page)
	boxes := f.page.parts[0].boxes
	line := empty_height(&f.page)
	testing.expect_value(t, int(document.block_at(&f.doc, 1).empties), 2)
	// Above: the empty line of "ab", and the rule right below it. Below:
	// the rule's two empty lines, and "cd" right below them.
	testing.expect_value(t, boxes[1].top, boxes[0].bottom)
	testing.expect_value(t, boxes[2].top - (boxes[1].top + 1), 2 * line)
	path := []document.Address{{block = 0, byte = 2}, {block = 0, byte = 2, empty = 1}, {block = 1, empty = 1}, {block = 1, empty = 2}, {block = 2, byte = 2}}
	x, _, _, _ := caret_y(&f.page, path[0], false)
	for at, i in path {
		cx, y, height, ok := caret_y(&f.page, at, false)
		testing.expect(t, ok)
		hit, _, found := caret_hit(&f.page, cx + 1, y + f64(height) / 2)
		testing.expect(t, found)
		testing.expect_value(t, hit, at)
		if i + 1 < len(path) {
			next, _, moved := caret_line_step(&f.page, at, false, x, true)
			testing.expect(t, moved)
			testing.expect_value(t, [2]int{next.block, document.empty_of(f.page.doc, next)}, [2]int{path[i + 1].block, path[i + 1].empty})
		}
	}
	at := path[len(path) - 1]
	for i := len(path) - 2; i >= 0; i -= 1 {
		next, _, moved := caret_line_step(&f.page, at, false, x, false)
		testing.expect(t, moved)
		testing.expect_value(t, caret_top(t, &f, next), caret_top(t, &f, path[i]))
		at = next
	}
}
