package layout

import "../base"
import "../document"
import "../extension"
import "../text"
import "core:fmt"
import "core:mem"
import "core:strconv"
import "core:strings"
import "core:testing"
import "core:time"

// An extension for the tests, for the language "figure-test": the text
// "200 100" is a figure of that size, "measure" one as wide as the width
// of "Hello" in the fonts of the page, "error" a syntax error at line 2,
// column 3 (a message), no text a message of no text, "no svg" one whose
// markup is no SVG, and each other text stays code. The markup says the
// size of the text of the look.
@(private = "file")
test_figure :: proc(language, source: string, look: ^extension.Look, allocator: mem.Allocator) -> (extension.Figure, extension.Made) {
	if strings.has_prefix(source, "error") {
		return {failure = {kind = .Syntax, line = 2, column = 3}}, .Failed
	}
	if len(strings.trim_space(source)) == 0 {
		return {failure = {kind = .Empty}}, .Failed
	}
	svg := fmt.aprintf("<svg viewBox=\"0 0 10 10\" font-size=\"%v\"/>", look.font_size, allocator = allocator)
	if source == "measure" {
		return {width = look.measure.width(look.measure.data, "Hello", look.font_size, {}), height = 20, svg = svg}, .Drawn
	}
	if source == "no svg" {
		delete(svg, allocator)
		return {width = 100, height = 50, svg = strings.clone("<svg", allocator)}, .Drawn
	}
	words := strings.fields(source, context.temp_allocator)
	if len(words) == 2 {
		w, w_ok := strconv.parse_f32(words[0])
		h, h_ok := strconv.parse_f32(words[1])
		if w_ok && h_ok {
			return {width = w, height = h, svg = svg}, .Drawn
		}
	}
	delete(svg, allocator)
	return {}, .Code
}

@(private = "file")
EXTENSIONS := [?]extension.Block{{name = "test", languages = {"figure-test"}, figure = test_figure}}

@(private = "file")
Fixture :: struct {
	doc:      document.Document,
	style:    base.Style,
	page:     Layout,
	pictures: Pictures,
	zooms:    Zooms,
	colors:   Code_Colors,
}

@(private = "file")
setup :: proc(f: ^Fixture, source: string, width: f32, zoom: f64 = 1, view_height: f32 = 0) {
	extension.use(EXTENSIONS[:])
	// A color extension that knows the language of the figures too
	// (code_colors_test.odin).
	extension.use_colors(TEST_COLORS[:])
	f.doc = document.parse(source)
	size := f32(15 * zoom)
	f.style = base.Style {
		body_font    = text.font_system(.Regular, size),
		bold_font    = text.font_system(.Bold, size),
		heading_font = text.font_system(.Semibold, size),
		code_font    = text.font_system(.Mono, size),
		body_size    = f64(size),
		line_height  = 1.6,
		page_padding = 40,
		text         = {10, 20, 30, 255},
		zoom         = zoom,
	}
	f.page.pictures = &f.pictures
	f.page.zooms = &f.zooms
	f.page.colors = &f.colors
	f.page.view_height = view_height
	begin(&f.page, &f.doc, f.style, width)
	lay_out(&f.page, -1e30, 1e30, 0)
}

@(private = "file")
teardown :: proc(f: ^Fixture) {
	destroy(&f.page)
	pictures_destroy(&f.pictures)
	zooms_destroy(&f.zooms)
	code_colors_destroy(&f.colors)
	document.destroy(&f.doc)
	for font in ([4]base.Font{f.style.body_font, f.style.bold_font, f.style.heading_font, f.style.code_font}) {
		text.font_release(font)
	}
}

@(private = "file")
figure_of :: proc(f: ^Fixture, block: int) -> (frame, drawing: Decor, ok: bool) {
	p, slot := document.locate(&f.doc, block)
	part := &f.page.parts[p]
	box := part.boxes[slot]
	if !is_figure(part, box) {
		return
	}
	return part.decor[box.decor_first + 1], part.decor[box.decor_first], true
}

// A figure stands in a frame of the width of the text, as high as the
// drawing with its padding, with the drawing at its own size in the
// middle. The frame is a line with nothing in it, and the space above it
// is the one of a table (with no empty line above it).
@(test)
test_a_figure_in_its_frame :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "before\n```figure-test\n200 100\n```\nafter\n", 600)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	frame, drawing, ok := figure_of(&f, 1)
	testing.expect(t, ok)
	part := &f.page.parts[0]
	box := part.boxes[1]
	testing.expect_value(t, frame.x, f.page.column_x)
	testing.expect_value(t, frame.w, f.page.column)
	testing.expect_value(t, frame.h, 100 + 2 * FIGURE_PAD)
	testing.expect_value(t, box.bottom - box.top, frame.h)
	testing.expect_value(t, box.top - part.boxes[0].bottom, f.page.m.large_block)
	testing.expect_value(t, frame.kind, Decor_Kind.Fill)
	testing.expect_value(t, frame.radius, FIGURE_RADIUS)
	testing.expect_value(t, frame.color, base.Color{})
	testing.expect_value(t, frame.edge, base.Color{10, 20, 30, FIGURE_LINE_ALPHA})
	testing.expect_value(t, drawing.w, 200)
	testing.expect_value(t, drawing.h, 100)
	testing.expect_value(t, drawing.x, frame.x + (frame.w - 200) / 2)
	testing.expect_value(t, drawing.y, frame.y + FIGURE_PAD)
	testing.expect_value(t, box.line_end - box.line_first, 0)
	// The figure is a picture of the display list, with the pixels of
	// its place.
	rects, glyphs: [dynamic]base.Quad
	defer delete(rects)
	defer delete(glyphs)
	buffer: text.Glyph_Buffer
	defer text.glyph_buffer_destroy(&buffer)
	cache: text.Glyph_Cache
	text.cache_set_scale(&cache, 2)
	defer text.cache_destroy(&cache)
	display(&f.page, &cache, -1e30, 1e30, 0, &rects, &glyphs, &buffer)
	testing.expect_value(t, len(f.page.shown), 1)
	if len(f.page.shown) == 1 {
		shown := f.page.shown[0]
		record := picture_numbered(&f.pictures, shown.id)
		testing.expect(t, record.figure && record.state == .Sized)
		testing.expect_value(t, record.svg, "<svg viewBox=\"0 0 10 10\" font-size=\"15\"/>")
		testing.expect_value(t, shown.pixels, [2]i32{400, 200})
		testing.expect_value(t, shown.quad.kind, base.Quad_Kind.Picture)
	}
	// The host is asked for nothing.
	testing.expect_value(t, len(f.pictures.wanted), 0)
}

// The line of a frame is a box with an edge with no fill, as the one
// around a code card: only the ring of `pixels` whole pixels out of the
// frame's own whole pixels, as wide on all four sides, and no quad of a
// fill.
expect_frame_line :: proc(t: ^testing.T, f: ^Fixture, frame: Decor, scale, pixels: f32) {
	rects, glyphs: [dynamic]base.Quad
	defer delete(rects)
	defer delete(glyphs)
	buffer: text.Glyph_Buffer
	defer text.glyph_buffer_destroy(&buffer)
	cache: text.Glyph_Cache
	text.cache_set_scale(&cache, scale)
	defer text.cache_destroy(&cache)
	display(&f.page, &cache, -1e30, 1e30, 0, &rects, &glyphs, &buffer)
	inside := rect_quad(frame.x, frame.y, frame.w, frame.h, {}, frame.radius, scale, f.page.parts[0].top, 0)
	lines := 0
	for q in rects {
		// The line of this frame: other figures have one of the same color.
		if q.color == frame.edge && abs(q.pos.y + pixels - inside.pos.y) < 1 {
			lines += 1
			testing.expectf(t, q.pos + pixels == inside.pos && q.size - 2 * pixels == inside.size, "scale %v: line %v %v, frame %v %v", scale, q.pos, q.size, inside.pos, inside.size)
			testing.expect_value(t, q.uv, [2]f32{inside.uv.x + pixels, pixels})
		}
		testing.expect(t, q.color.a != 0)
	}
	testing.expect_value(t, lines, 1)
}

// At 1x the line of the frame shows on all four sides, one pixel wide,
// wherever the figure is between two pixels: the frame is drawn as a box
// with an edge (`edged_quads`).
@(test)
test_the_frame_line_is_whole_pixels :: proc(t: ^testing.T) {
	for above in ([]string{"", "a\n\n", "a\nb\nc\n\n"}) {
		f: Fixture
		source := strings.concatenate({above, "```figure-test\n200 100\n```\n"}, context.temp_allocator)
		setup(&f, source, 600)
		testing.expect_value(t, check(&f.page), "")
		frame, _, ok := figure_of(&f, len(above) > 0 ? 1 : 0)
		if testing.expect(t, ok) {
			expect_frame_line(t, &f, frame, 1, 1)
			expect_frame_line(t, &f, frame, 1.5, 1)
			expect_frame_line(t, &f, frame, 2, 1)
		}
		teardown(&f)
	}
}

// A drawing that is wider than the text is as wide as the text, and the
// frame is as high as the proportions give; never larger than its size.
@(test)
test_a_wide_figure_is_smaller :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```figure-test\n1040 400\n```\n\n```figure-test\n300 3000\n```\n\n```figure-test\n20000 100\n```\n", 600)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	// 520 points of text: half of the width, so the frame is 200 high,
	// and the drawing is in it with its padding.
	frame, drawing, ok := figure_of(&f, 0)
	testing.expect(t, ok)
	testing.expect_value(t, frame.h, 200)
	scale := min(f32(520 - 2 * FIGURE_PAD) / 1040, f32(200 - 2 * FIGURE_PAD) / 400)
	testing.expect(t, abs(drawing.w - 1040 * scale) < 0.01 && abs(drawing.h - 400 * scale) < 0.01)
	// A high one: no higher than the limit.
	frame, drawing, ok = figure_of(&f, 1)
	testing.expect(t, ok)
	testing.expect_value(t, frame.h, FIGURE_MOST)
	testing.expect(t, abs(drawing.h - (FIGURE_MOST - 2 * FIGURE_PAD)) < 0.01)
	// A very flat one gets the room of its width.
	frame, drawing, ok = figure_of(&f, 2)
	testing.expect(t, ok)
	testing.expect(t, abs(drawing.w - (520 - 2 * FIGURE_PAD)) < 0.01)
	testing.expect(t, abs(frame.h - (drawing.h + 2 * FIGURE_PAD)) < 0.01)
}

// With a zoom the figure is made at the sizes of a page with no zoom and
// is that much larger; its text is measured with the fonts of the page.
@(test)
test_a_figure_with_a_zoom :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```figure-test\n200 100\n```\n\n```figure-test\nmeasure\n```\n", 1200, zoom = 2)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	frame, drawing, ok := figure_of(&f, 0)
	testing.expect(t, ok)
	testing.expect_value(t, drawing.w, 400)
	testing.expect_value(t, frame.h, 2 * (100 + 2 * FIGURE_PAD))
	testing.expect_value(t, frame.radius, 2 * FIGURE_RADIUS)
	expect_frame_line(t, &f, frame, 1, 1)
	expect_frame_line(t, &f, frame, 2, 2)
	record := picture_numbered(&f.pictures, f.page.parts[0].decor[f.page.parts[0].boxes[0].decor_first].picture)
	testing.expect_value(t, record.svg, "<svg viewBox=\"0 0 10 10\" font-size=\"15\"/>")
	_, drawing, ok = figure_of(&f, 1)
	testing.expect(t, ok)
	hello := text.text_width("Hello", font(&f.page, .Regular, 15))
	testing.expect(t, hello > 20 && hello < 60)
	testing.expect_value(t, drawing.w, 2 * hello)
}

// A copy is of what shows: a figure that shows as a drawing as the
// Markdown that makes it, with its fences, and one that failed as its
// code, as each code block is copied. The document alone does not know
// which one failed.
@(test)
test_a_copy_of_a_figure_is_what_shows :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```figure-test\nnot a figure\n```\n\n```figure-test\n200 100\n```\n", 600)
	defer teardown(&f)
	out: [dynamic]u8
	defer delete(out)
	selection_text(&f.page, &f.doc, f.style, document.select_all(&f.doc), &out)
	testing.expect_value(t, string(out[:]), "not a figure\n```figure-test\n200 100\n```")
	clear(&out)
	document.selection_text(&f.doc, document.select_all(&f.doc), &out)
	testing.expect_value(t, string(out[:]), "```figure-test\nnot a figure\n```\n```figure-test\n200 100\n```")
	// A figure with a message above its code copies as its code too.
	g: Fixture
	setup(&g, "```figure-test\nerror here\n```\n", 600)
	defer teardown(&g)
	clear(&out)
	selection_text(&g.page, &g.doc, g.style, document.select_all(&g.doc), &out)
	testing.expect_value(t, string(out[:]), "error here")
}

// A copy needs no layout: before the first one, and after a new style
// took it away, the figures copy as the next layout will show them.
@(test)
test_a_copy_with_no_layout :: proc(t: ^testing.T) {
	source := "Some text.\n\n```figure-test\nnot a figure\n```\n\n```figure-test\n200 100\n```\n"
	want := "Some text.\nnot a figure\n```figure-test\n200 100\n```"
	out: [dynamic]u8
	defer delete(out)
	// Before the first layout: a page with no style yet.
	{
		f: Fixture
		setup(&f, source, 600)
		defer teardown(&f)
		destroy(&f.page)
		pictures_destroy(&f.pictures)
		f.page, f.pictures = {}, {}
		f.page.pictures = &f.pictures
		selection_text(&f.page, &f.doc, f.style, document.select_all(&f.doc), &out)
		testing.expect_value(t, string(out[:]), want)
		// The figure was made with the style of the next layout.
		record := picture_numbered(&f.pictures, 2)
		testing.expect(t, strings.contains(record.svg, "font-size=\"15\""))
	}
	// After a new style: the page has no document until the next layout.
	{
		f: Fixture
		setup(&f, source, 600)
		defer teardown(&f)
		figures_forget(&f.pictures)
		begin(&f.page, nil, f.style, 0)
		clear(&out)
		selection_text(&f.page, &f.doc, f.style, document.select_all(&f.doc), &out)
		testing.expect_value(t, string(out[:]), want)
		// And the next layout uses the figures that the copy made.
		made := f.pictures.made
		begin(&f.page, &f.doc, f.style, 600)
		lay_out(&f.page, -1e30, 1e30, 0)
		testing.expect_value(t, check(&f.page), "")
		testing.expect_value(t, f.pictures.made, made)
		_, _, ok := figure_of(&f, 2)
		testing.expect(t, ok)
	}
}

// A figure that fails, and a block whose code shows at the caret, are
// code blocks; a figure keeps its record through a new layout.
@(test)
test_a_figure_that_shows_as_code :: proc(t: ^testing.T) {
	f: Fixture
	source := "```figure-test\nnot a figure\n```\n```figure-test\n200 100\n```\n"
	setup(&f, source, 600)
	defer teardown(&f)
	_, _, failed := figure_of(&f, 0)
	testing.expect(t, !failed)
	box := f.page.parts[0].boxes[0]
	testing.expect_value(t, box.line_end - box.line_first, 1)
	_, _, ok := figure_of(&f, 1)
	testing.expect(t, ok)
	made := len(f.pictures.addresses)
	// A new width makes no figure again.
	begin(&f.page, &f.doc, f.style, 700)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	testing.expect_value(t, len(f.pictures.addresses), made)
	// The second make of the view: the first one failed.
	record := picture_numbered(&f.pictures, 2)
	testing.expect_value(t, record.made, 2)
	// The caret in the second one: code, at the same place on the page.
	top := f.page.parts[0].boxes[1].top
	at := len("```figure-test\nnot a figure\n```\n") + 16
	places, change := document.reveal_block(&f.doc, 1, at)
	delete(places)
	apply_change(&f.page, change)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	_, _, ok = figure_of(&f, 1)
	testing.expect(t, !ok)
	box = f.page.parts[0].boxes[1]
	testing.expect_value(t, box.line_end - box.line_first, 1)
	// The space of a code block above it.
	testing.expect_value(t, box.top, top - f.page.m.large_block + f.page.m.paragraph)
	// And out of it: the figure again, with no new make.
	places, change = document.reveal_block(&f.doc, 1, nil)
	delete(places)
	apply_change(&f.page, change)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	_, _, ok = figure_of(&f, 1)
	testing.expect(t, ok)
	testing.expect_value(t, record.made, 2)
	// A new style makes it again (after the one that failed).
	figures_forget(&f.pictures)
	begin(&f.page, &f.doc, f.style, 700)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, picture_numbered(&f.pictures, 2).made, 4)
	testing.expect(t, picture_numbered(&f.pictures, 2).stale)
}

// A figure is one thing for a caret and a selection: its start in its
// upper half, its end in its lower half; a selection of all of it
// colors its frame.
@(test)
test_a_figure_is_one_thing :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "before\n\n```figure-test\n200 100\n```\n\nafter\n", 600)
	defer teardown(&f)
	frame, _, ok := figure_of(&f, 1)
	testing.expect(t, ok)
	top := f.page.parts[0].top
	upper := top + f64(frame.y + 10)
	lower := top + f64(frame.y + frame.h - 10)
	at, hit := hit_test(&f.page, frame.x + 5, upper)
	testing.expect(t, hit)
	testing.expect_value(t, at, document.Address{block = 1})
	at, hit = hit_test(&f.page, frame.x + 300, lower)
	testing.expect_value(t, at, document.Address{block = 1, byte = len("200 100")})
	caret, _, caret_ok := caret_hit(&f.page, frame.x + 5, lower)
	testing.expect(t, caret_ok)
	testing.expect_value(t, caret, document.Address{block = 1, byte = len("200 100")})
	// The caret has a place there (a window with no keys shows the
	// figure with the caret in it), and none at a byte between the two
	// ends; a match of Find there goes to the frame.
	_, y, _, placed := caret_y(&f.page, caret, false)
	testing.expect(t, placed && y > upper)
	_, _, _, placed = caret_y(&f.page, {block = 1, byte = 2}, false)
	testing.expect(t, !placed)
	frame_y, frame_h, framed := figure_y(&f.page, 1)
	testing.expect(t, framed)
	testing.expect_value(t, frame_y, top + f64(frame.y))
	testing.expect_value(t, frame_h, frame.h)
	_, _, framed = figure_y(&f.page, 0)
	testing.expect(t, !framed)
	// Down from the empty line above goes to its start.
	first, _, _ := document.text_ends(&f.doc)
	empty, _, _ := caret_line_step(&f.page, first, false, frame.x, true)
	testing.expect_value(t, document.empty_of(&f.doc, empty), 1)
	next, _, stepped := caret_line_step(&f.page, empty, false, frame.x, true)
	testing.expect(t, stepped)
	testing.expect_value(t, next, document.Address{block = 1})
	quads: [dynamic]base.Quad
	defer delete(quads)
	all := document.Selection{anchor = {block = 0}, focus = {block = 2, byte = 5}, active = true}
	selection_quads(&f.page, all, -1e30, 1e30, 2, 0, &quads)
	colored := false
	for q in quads {
		colored ||= q.size[0] == frame.w * 2 && q.color == f.style.selection
	}
	testing.expect(t, colored)
	// The place of a reader in it stays in it.
	place, placed_ok := place_at(&f.page, upper)
	testing.expect(t, placed_ok && place.block == 1)
	y, placed = place_y(&f.page, place)
	testing.expect(t, placed && abs(y - upper) < 0.01)
}

// Up from the line below a figure: in the lines that show, the line
// above is the figure, whose lower half is the end of its code. With the
// caret there the code shows, and the end of the code is not at the x
// of the caret. One line up from the place that the caret left, in the
// lines of the code, is the last line of the code at that x
// (`line_again` in mdcore.odin). Down out of the code again: the figure
// has another height than the code, and the paragraph below moves by as
// much as the end of the page (a smaller figure puts it higher than the
// line of code that the caret left, which the caret walk of the
// benchmark allows for).
@(test)
test_a_line_up_into_a_figure :: proc(t: ^testing.T) {
	f: Fixture
	source := "before\n\n```figure-test\n200\n100\n```\nafter\n"
	setup(&f, source, 600)
	defer teardown(&f)
	_, _, ok := figure_of(&f, 1)
	testing.expect(t, ok)
	below := document.Address{block = 2}
	goal := f.page.column_x + 2
	next, next_upstream, stepped := caret_line_step(&f.page, below, false, goal, false)
	testing.expect(t, stepped)
	testing.expect_value(t, next, document.Address{block = 1, byte = len("200\n100")})
	// The caret there: the code shows.
	code := strings.index(source, "200")
	places, change := document.reveal_block(&f.doc, 1, code + next.byte)
	delete(places)
	apply_change(&f.page, change)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	_, _, ok = figure_of(&f, 1)
	testing.expect(t, !ok)
	end_x, end_y, _, _ := caret_y(&f.page, next, next_upstream)
	again, again_upstream, again_ok := caret_line_step(&f.page, below, false, goal, false)
	testing.expect(t, again_ok)
	testing.expect_value(t, again, document.Address{block = 1, byte = len("200\n")})
	x, y, _, _ := caret_y(&f.page, again, again_upstream)
	testing.expect_value(t, y, end_y)
	testing.expect(t, abs(x - goal) < abs(end_x - goal))
	// Down from the last line of the code goes to the paragraph below.
	down, down_upstream, down_ok := caret_line_step(&f.page, again, again_upstream, goal, true)
	testing.expect(t, down_ok)
	testing.expect_value(t, down.block, 2)
	page_end := f.page.origin + f.page.content_height
	_, after_y, _, _ := caret_y(&f.page, down, down_upstream)
	// The caret there: the figure again.
	places, change = document.reveal_block(&f.doc, 1, nil)
	delete(places)
	apply_change(&f.page, change)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	_, _, ok = figure_of(&f, 1)
	testing.expect(t, ok)
	_, after_y_now, _, _ := caret_y(&f.page, down, down_upstream)
	moved := f.page.origin + f.page.content_height - page_end
	testing.expect(t, abs(after_y_now - (after_y + moved)) < 0.01)
}

// A figure that fails shows its message, an empty line, and its code in
// a frame with no fill, as the web page shows it; the message is no text
// of the source, and the code is code that a selection is in.
@(test)
test_a_figure_that_fails_shows_its_message :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "before\n```figure-test\nerror here\n  two\n\n```\n```figure-test\n```\nafter\n", 600)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	box := part.boxes[1]
	testing.expect(t, !is_figure(part, box))
	frame := part.decor[box.decor_first]
	testing.expect_value(t, frame.kind, Decor_Kind.Fill)
	testing.expect_value(t, frame.radius, FIGURE_RADIUS)
	testing.expect_value(t, frame.color.a, u8(0))
	testing.expect_value(t, frame.edge, base.Color{10, 20, 30, FIGURE_LINE_ALPHA})
	testing.expect(t, is_message(part, box))
	testing.expect_value(t, frame.y, box.top)
	testing.expect_value(t, frame.h, box.bottom - box.top)
	testing.expect_value(t, box.top - part.boxes[0].bottom, f.page.m.large_block)
	// The message in the font of code, then the two lines of the code
	// with no empty line at their end.
	testing.expect_value(t, box.line_end - box.line_first, 3)
	message := part.lines[box.line_first]
	para := part.paras[message.para]
	testing.expect(t, para.src == nil && para.mono && para.unsourced == .Message)
	testing.expect_value(t, para.size, MESSAGE_SIZE * 15)
	testing.expect_value(t, figure_message(&f.page, picture_numbered(&f.pictures, 1).failure), "The diagram has a syntax error. Line 2, column 3")
	testing.expect_value(t, message.top, box.top + MESSAGE_PAD_Y)
	testing.expect_value(t, message.x, frame.x + MESSAGE_PAD_X)
	lh := f32(MESSAGE_SIZE * 15 * 1.6)
	code := part.lines[box.line_first + 1]
	testing.expect(t, part.paras[code.para].src != nil)
	testing.expect(t, abs(code.top - (message.top + 2 * lh)) < 0.01)
	testing.expect(t, abs(box.bottom - (box.top + 2 * MESSAGE_PAD_Y + 4 * lh)) < 0.01)
	// The words of the host.
	words := extension.MESSAGES
	words.kinds[.Syntax] = "Fehler."
	words.position = "Zeile %d, Spalte %d"
	f.page.words = &words
	testing.expect_value(t, figure_message(&f.page, picture_numbered(&f.pictures, 1).failure), "Fehler. Zeile 2, Spalte 3")
	f.page.words = nil
	// No text: the message alone, in the color of secondary text.
	empty := part.boxes[2]
	testing.expect_value(t, empty.line_end - empty.line_first, 1)
	testing.expect(t, part.paras[part.lines[empty.line_first].para].quote)
	testing.expect(t, abs(empty.bottom - empty.top - (2 * MESSAGE_PAD_Y + lh)) < 0.01)
	// A selection of all: the code is text of the page, the message not.
	copied: [dynamic]u8
	defer delete(copied)
	document.text_between(&f.doc, {block = 0}, {block = 3, byte = 5}, &copied)
	testing.expect(t, strings.contains(string(copied[:]), "error here\n  two"))
	testing.expect(t, !strings.contains(string(copied[:]), "syntax"))
}

// A frame is no higher than 70 % of the view, as the web page has it
// (`min(70vh, 720px)`), and a view of another height lays out again only
// the figures that it changes.
@(test)
test_a_figure_no_higher_than_the_view :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```figure-test\n300 3000\n```\n\n```figure-test\n200 100\n```\n", 600, view_height = 400)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	frame, drawing, ok := figure_of(&f, 0)
	testing.expect(t, ok)
	testing.expect_value(t, frame.h, FIGURE_VIEW * 400)
	testing.expect(t, abs(drawing.h - (FIGURE_VIEW * 400 - 2 * FIGURE_PAD)) < 0.01)
	small, _, _ := figure_of(&f, 1)
	testing.expect_value(t, small.h, 100 + 2 * FIGURE_PAD)
	small_top := f.page.parts[0].boxes[1].top
	// A higher view: the high one is higher, up to the fixed limit, and
	// the one below it moves down by as much.
	testing.expect(t, figures_refit(&f.page, 1000))
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	frame, _, _ = figure_of(&f, 0)
	testing.expect_value(t, frame.h, FIGURE_VIEW * 1000)
	testing.expect(t, abs(f.page.parts[0].boxes[1].top - (small_top + FIGURE_VIEW * 600)) < 0.01)
	testing.expect(t, figures_refit(&f.page, 2000))
	lay_out(&f.page, -1e30, 1e30, 0)
	frame, _, _ = figure_of(&f, 0)
	testing.expect_value(t, frame.h, FIGURE_MOST)
	// No change for no figure: the same view, or one that changes no
	// frame.
	testing.expect(t, !figures_refit(&f.page, 2000))
	testing.expect(t, !figures_refit(&f.page, 3000))
	testing.expect_value(t, check(&f.page), "")
}

// A drawing stays in its frame however high it is: the limit of the
// view can ask for a scale far below a hundredth.
@(test)
test_a_very_high_figure_stays_in_its_frame :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```figure-test\n200 40000\n```\n", 600, view_height = 500)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	frame, drawing, ok := figure_of(&f, 0)
	testing.expect(t, ok)
	testing.expect_value(t, frame.h, FIGURE_VIEW * 500)
	testing.expect(t, drawing.h > 0 && drawing.h <= frame.h - 2 * FIGURE_PAD + 0.01)
	testing.expect(t, drawing.y >= frame.y && drawing.y + drawing.h <= frame.y + frame.h)
	// And a frame with no room in its padding shows a point in it.
	small, picture := figure_frame(&f.page, {width = 200, height = 40000}, 0, 0, 20)
	testing.expect(t, picture[2] > 0 && picture[2] <= small[2] && picture[3] > 0 && picture[3] <= small[3])
	// A frame whose padding is all of the room of a low view is never
	// less than no height.
	f.page.view_height = 10
	low, low_picture := figure_frame(&f.page, {width = 200, height = 600}, 0, 0, 20)
	testing.expect(t, low[3] >= 0 && low_picture[3] <= low[3] && low_picture[1] >= low[1])
}

// A view of another height makes no figure that has no records yet: it
// is made, with the new height, when its part is laid out.
@(test)
test_a_new_view_height_makes_no_unseen_figure :: proc(t: ^testing.T) {
	f: Fixture
	source := strings.concatenate({strings.repeat("Some text.\n\n", 3 * document.PART_BLOCKS, context.temp_allocator), "```figure-test\n300 3000\n```\n"}, context.temp_allocator)
	setup(&f, source, 600, view_height = 400)
	defer teardown(&f)
	last := f.doc.count - 1
	// A new layout of the top alone, with no figure made yet.
	figures_forget(&f.pictures)
	begin(&f.page, &f.doc, f.style, 600)
	lay_out(&f.page, 0, 100, 0)
	testing.expect(t, len(f.page.parts[len(f.page.parts) - 1].boxes) == 0)
	made := f.pictures.made
	testing.expect(t, !figures_refit(&f.page, 1000))
	testing.expect_value(t, f.pictures.made, made)
	// Its layout has the new height.
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	frame, _, ok := figure_of(&f, last)
	testing.expect(t, ok)
	testing.expect_value(t, frame.h, FIGURE_VIEW * 1000)
}

// The zoom of a figure: steps at a point, the limits, the middle at 100 %
// or less, a move, the picture of all of the frame, and the state
// through a change of the document.
@(test)
test_the_zoom_of_a_figure :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "before\n\n```figure-test\n200 100\n```\n\nafter\n", 600)
	defer teardown(&f)
	frame, drawing, ok := figure_place(&f.page, 1)
	testing.expect(t, ok)
	testing.expect_value(t, figure_percent(&f.page, 1), 100)
	middle_x, middle_y := f32(frame[0] + frame[2] / 2), frame[1] + frame[3] / 2
	testing.expect(t, figure_zoom(&f.page, 1, ZOOM_IN, middle_x, middle_y))
	testing.expect_value(t, figure_percent(&f.page, 1), 125)
	zoom_id :: proc(f: ^Fixture) -> u32 {
		return f.pictures.by_address[zoom_key(f.zooms.by_block[1])].id
	}
	z := f.zooms.by_block[1]
	// The point stays where it is: the middle of the frame.
	testing.expect(t, abs(z.x - f32(frame[2] / 2) * (1 - 1.25)) < 0.01)
	// The picture of the zoom is all of the frame, and shows the part of
	// the drawing that is in it.
	rects, glyphs: [dynamic]base.Quad
	defer delete(rects)
	defer delete(glyphs)
	buffer: text.Glyph_Buffer
	defer text.glyph_buffer_destroy(&buffer)
	cache: text.Glyph_Cache
	text.cache_set_scale(&cache, 2)
	defer text.cache_destroy(&cache)
	display(&f.page, &cache, -1e30, 1e30, 0, &rects, &glyphs, &buffer)
	testing.expect_value(t, len(f.page.shown), 1)
	shown := f.page.shown[0]
	z = f.zooms.by_block[1]
	testing.expect_value(t, shown.id, zoom_id(&f))
	testing.expect_value(t, shown.view, base.ALL_PIXELS)
	testing.expect_value(t, shown.pixels, [2]i32{i32(frame[2] * 2), i32(frame[3] * 2)})
	testing.expect_value(t, shown.quad.uv[0], FIGURE_RADIUS * 2)
	record := picture_numbered(&f.pictures, zoom_id(&f))
	testing.expect(t, record.figure && record.stale && record.source != 0)
	first_picture := zoom_id(&f)
	// The drawing is 1.25 of its size from the middle: the frame shows
	// its middle 0.8 across (it is narrower than the frame).
	zw := 1.25 * f32(drawing[2])
	testing.expect(t, abs(record.view[2] - f32(frame[2]) / zw) < 0.001)
	testing.expect(t, abs(record.view[0] + record.view[2] / 2 - 0.5) < 0.001)
	// The same view again makes no new pixels.
	made := record.made
	display(&f.page, &cache, -1e30, 1e30, 0, &rects, &glyphs, &buffer)
	testing.expect_value(t, record.made, made)
	// A new look: a draw of the zoom that started before it is not
	// taken (its markup is of the look before).
	figures_forget(&f.pictures)
	testing.expect(t, record.made != made && record.stale)
	begin(&f.page, &f.doc, f.style, 600)
	lay_out(&f.page, -1e30, 1e30, 0)
	// A sweep keeps the picture of a zoom that a figure has.
	f.pictures.figures_new = true
	pictures_sweep(&f.pictures, &f.doc, &f.zooms)
	testing.expect_value(t, len(f.pictures.gone), 0)
	testing.expect(t, picture_numbered(&f.pictures, first_picture) == record)
	// A move, and the limit of 800 %.
	testing.expect(t, figure_pan(&f.page, 1, 10, -5))
	testing.expect_value(t, f.zooms.by_block[1].x, z.x + 10)
	for _ in 0 ..< 20 {
		figure_zoom(&f.page, 1, ZOOM_IN, middle_x, middle_y)
	}
	testing.expect_value(t, figure_percent(&f.page, 1), 800)
	testing.expect(t, !figure_zoom(&f.page, 1, ZOOM_IN, middle_x, middle_y))
	// 100 % or less: in the middle of the frame, wherever the point is.
	// A reset frees its picture at once (`test_a_reset_frees_the_picture_of_a_zoom`).
	testing.expect(t, figure_unzoom(&f.page, 1))
	clear(&f.pictures.gone)
	testing.expect(t, figure_zoom(&f.page, 1, ZOOM_OUT, f32(frame[0]) + 5, frame[1] + 5))
	z = f.zooms.by_block[1]
	testing.expect_value(t, figure_percent(&f.page, 1), 80)
	testing.expect(t, abs(z.x - f32(frame[2]) * 0.1) < 0.01 && abs(z.y - f32(frame[3]) * 0.1) < 0.01)
	for _ in 0 ..< 20 {
		figure_zoom(&f.page, 1, ZOOM_OUT, middle_x, middle_y)
	}
	testing.expect_value(t, figure_percent(&f.page, 1), 25)
	show_figures(&f, -1e30, 1e30)
	second_picture := zoom_id(&f)
	// A point on the drawing is on the figure; a point on text is not.
	block, on := figure_at(&f.page, middle_x, middle_y)
	testing.expect(t, on && block == 1)
	_, on = figure_at(&f.page, middle_x, f.page.parts[0].top + f64(f.page.parts[0].boxes[0].top) + 2)
	testing.expect(t, !on)
	// A change above the figure moves its zoom to its new number; a
	// change of its block takes it away.
	zooms_moved(&f.zooms, document.Change{first = 0, removed = 1, added = 2, count = 4})
	_, kept := f.zooms.by_block[2]
	testing.expect(t, kept && len(f.zooms.by_block) == 1)
	zooms_moved(&f.zooms, document.Change{first = 2, removed = 1, added = 1, count = 4})
	testing.expect_value(t, len(f.zooms.by_block), 0)
	// The drawing as the frame shows it: no state.
	testing.expect(t, !figure_unzoom(&f.page, 1))
	testing.expect_value(t, figure_markup(&f.page, 1), "<svg viewBox=\"0 0 10 10\" font-size=\"15\"/>")
	// With no zoom, a sweep frees the picture of the zoom that went.
	f.pictures.figures_new = true
	pictures_sweep(&f.pictures, &f.doc, &f.zooms)
	testing.expect(t, len(f.pictures.gone) == 1 && f.pictures.gone[0] == second_picture)
	testing.expect(t, picture_numbered(&f.pictures, second_picture) == nil)
	testing.expect_value(t, figure_markup(&f.page, 0), "")
}

// A figure has no buttons of code: the host finds no code block on it.
// With the caret in it, it is a code block, with the buttons of one. A
// formula of math beside two figures stands between them, each block
// below the one before.
@(test)
test_a_figure_beside_code_and_math :: proc(t: ^testing.T) {
	f: Fixture
	source := "```figure-test\n200 100\n```\n\n$$\nx^2 + y^2\n$$\n\n```figure-test\n300 80\n```\n\n```\ncode\n```\n"
	setup(&f, source, 600)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	testing.expect_value(t, len(part.boxes), 4)
	for i in 1 ..< len(part.boxes) {
		testing.expectf(t, part.boxes[i].top >= part.boxes[i - 1].bottom, "block %d is above the end of the one before it", i)
	}
	frame, _, ok := figure_of(&f, 0)
	testing.expect(t, ok)
	_, ok = code_block_at(&f.page, frame.x + frame.w / 2, part.top + f64(frame.y + frame.h / 2))
	testing.expect(t, !ok)
	second, _, second_ok := figure_of(&f, 2)
	testing.expect(t, second_ok)
	_, ok = code_block_at(&f.page, second.x + second.w / 2, part.top + f64(second.y + second.h / 2))
	testing.expect(t, !ok)
	// The code block has its buttons.
	card := part.decor[part.boxes[3].decor_first]
	found, code_ok := code_block_at(&f.page, card.x + 4, part.top + f64(card.y + card.h / 2))
	testing.expect(t, code_ok)
	code, _ := code_text(&f.page, found.key)
	testing.expect_value(t, string(code), "code")
	// The caret in the first figure: a code block with its buttons.
	places, change := document.reveal_block(&f.doc, 0, 16)
	delete(places)
	apply_change(&f.page, change)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	part = &f.page.parts[0]
	_, _, ok = figure_of(&f, 0)
	testing.expect(t, !ok)
	card = part.decor[part.boxes[0].decor_first]
	found, code_ok = code_block_at(&f.page, card.x + 4, part.top + f64(card.y + card.h / 2))
	testing.expect(t, code_ok)
	code, _ = code_text(&f.page, found.key)
	testing.expect_value(t, string(code), "200 100")
	for i in 1 ..< len(part.boxes) {
		testing.expectf(t, part.boxes[i].top >= part.boxes[i - 1].bottom, "with the caret: block %d is above the end of the one before it", i)
	}
}

// The message of a figure that failed has no buttons of code, and its
// code wraps in its frame.
@(test)
test_a_message_has_no_buttons_of_code :: proc(t: ^testing.T) {
	f: Fixture
	long := strings.repeat("word ", 60, context.temp_allocator)
	setup(&f, fmt.tprintf("```figure-test\nerror %s\n```\n", long), 600)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	box := part.boxes[0]
	testing.expect(t, is_message(part, box) && !is_figure(part, box))
	frame := part.decor[box.decor_first]
	_, ok := code_block_at(&f.page, frame.x + frame.w / 2, part.top + f64(frame.y + frame.h / 2))
	testing.expect(t, !ok)
	// The message, and the code in more than one line, none past the frame.
	testing.expect(t, box.line_end - box.line_first > 2)
	for line in part.lines[box.line_first:box.line_end] {
		testing.expect(t, line.x + line.line.width <= frame.x + frame.w)
	}
	listed: [2]Code_Block
	testing.expect_value(t, code_blocks_between(&f.page, 0, 1e30, listed[:]), 0)
	// A code block whose card has a clear fill and an edge (a host's
	// style) is no message: it has its buttons.
	g: Fixture
	setup(&g, "```\ncode\n```\n", 600)
	defer teardown(&g)
	g.style.code_background = {}
	g.style.code_border = {10, 20, 30, 255}
	begin(&g.page, &g.doc, g.style, 600)
	lay_out(&g.page, -1e30, 1e30, 0)
	part = &g.page.parts[0]
	card := part.decor[part.boxes[0].decor_first]
	testing.expect(t, !is_message(part, part.boxes[0]))
	_, ok = code_block_at(&g.page, card.x + 4, part.top + f64(card.y + card.h / 2))
	testing.expect(t, ok)
}

// Up from the first line of the code of a figure, from a byte that is
// not its start: the line above is the paragraph, and with the caret
// there the figure shows again. The place that the caret left is a byte
// of the code, in the drawing now: it has no place, so the core does
// not look for a line next to it again (`line_again` in mdcore.odin,
// which this test follows), and the caret stays in the paragraph for
// each number of its steps. When such a byte had the place of the end
// of the figure, one step up from it went to the start of the figure,
// the code showed again, and the next step went to the paragraph: the
// caret was right only after an even number of steps.
@(test)
test_up_out_of_the_first_line_of_a_figure :: proc(t: ^testing.T) {
	source := "before\n\n```figure-test\n200\n100\n```\n\nafter\n"
	code := strings.index(source, "200")
	for byte in ([2]int{2, 3}) {
		for steps in 1 ..= 3 {
			f: Fixture
			setup(&f, source, 600)
			defer teardown(&f)
			show :: proc(f: ^Fixture, reveal: Maybe(int)) {
				places, change := document.reveal_block(&f.doc, 1, reveal)
				delete(places)
				apply_change(&f.page, change)
				lay_out(&f.page, -1e30, 1e30, 0)
			}
			show(&f, code + byte)
			left := document.Address{block = 1, byte = byte}
			goal := f.page.column_x + 2
			caret, _, ok := caret_line_step(&f.page, left, false, goal, false)
			testing.expect(t, ok)
			testing.expect_value(t, caret.block, 0)
			show(&f, nil)
			_, _, _, placed := caret_y(&f.page, left, false)
			testing.expectf(t, !placed, "byte %d of the code has a place in the drawing", byte)
			for _ in 0 ..< steps {
				if _, _, _, has := caret_y(&f.page, left, false); !has {
					break
				}
				next, _, found := caret_line_step(&f.page, left, false, goal, false)
				if !found {
					break
				}
				caret = next
				show(&f, caret.block == 1 ? code + caret.byte : nil)
			}
			testing.expectf(t, caret.block == 0, "byte %d, %d steps: the caret is in block %d", byte, steps, caret.block)
		}
	}
}

// A figure whose markup the SVG package does not read is a code block,
// as one that failed: its frame would stay empty.
@(test)
test_a_figure_with_no_svg_is_code :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```figure-test\nno svg\n```\n", 600)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	_, _, ok := figure_of(&f, 0)
	testing.expect(t, !ok)
	testing.expect_value(t, picture_numbered(&f.pictures, 1).state, Picture_State.Failed)
}

// The pixels of a drawing are the size that it shows at, and no more
// than `FIGURE_PIXELS_MOST`: a larger one keeps its proportions.
@(test)
test_the_pixels_of_a_large_figure :: proc(t: ^testing.T) {
	testing.expect_value(t, figure_pixel_size({800, 600}), [2]i32{800, 600})
	big := figure_pixel_size({6000, 4000})
	testing.expect(t, int(big[0]) * int(big[1]) <= FIGURE_PIXELS_MOST)
	testing.expect(t, int(big[0]) * int(big[1]) > FIGURE_PIXELS_MOST * 99 / 100)
	testing.expect(t, abs(f32(big[0]) / f32(big[1]) - 1.5) < 0.01)
	// A figure at a large zoom on a wide page: the display list asks for
	// no more.
	f: Fixture
	setup(&f, "```figure-test\n2000 1000\n```\n", 3000, zoom = 3)
	defer teardown(&f)
	clear(&f.page.shown)
	frame, drawing, ok := figure_of(&f, 0)
	testing.expect(t, ok)
	figure_show(&f.page, drawing, frame, 0, 2, f.page.parts[0].top, 0)
	testing.expect_value(t, len(f.page.shown), 1)
	pixels := f.page.shown[0].pixels
	testing.expect(t, drawing.w * drawing.h * 4 > FIGURE_PIXELS_MOST)
	testing.expect(t, int(pixels[0]) * int(pixels[1]) <= FIGURE_PIXELS_MOST)
	// The picture of a zoom, which is all of the frame, has the same
	// limit.
	middle_x, middle_y := frame.x + frame.w / 2, f.page.parts[0].top + f64(frame.y + frame.h / 2)
	testing.expect(t, figure_zoom(&f.page, 0, ZOOM_IN, middle_x, middle_y))
	clear(&f.page.shown)
	figure_show(&f.page, drawing, frame, 0, 2, f.page.parts[0].top, 0)
	testing.expect_value(t, len(f.page.shown), 1)
	testing.expect(t, f.page.shown[0].id != drawing.picture)
	pixels = f.page.shown[0].pixels
	testing.expect(t, int(pixels[0]) * int(pixels[1]) <= FIGURE_PIXELS_MOST)
}

// A figure that no block has after a change of the document goes, with
// its text and its markup: its number is a place that the next new
// picture takes, and the owner hears of it for its pixels. The number of
// a make only grows, also when the pictures are forgotten: pixels that a
// draw made before are of no record that has that number then.
@(test)
test_figures_that_no_block_has_go :: proc(t: ^testing.T) {
	f: Fixture
	source := "```figure-test\n200 100\n```\n\n```figure-test\n300 80\n```\n"
	setup(&f, source, 600)
	defer teardown(&f)
	testing.expect_value(t, len(f.pictures.addresses), 2)
	edit :: proc(f: ^Fixture, from, to: int, text: string) {
		pending := document.prepare(&f.doc, {from, to, text})
		change := document.commit(&f.doc, &pending)
		document.discard(&pending)
		apply_change(&f.page, change)
	}
	// The second one gets another text: its figure is new, and the one
	// of before is no block's.
	at := strings.index(source, "300")
	edit(&f, at, at + 3, "310")
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	testing.expect_value(t, len(f.pictures.addresses), 3)
	testing.expect_value(t, f.pictures.made, 3)
	edit(&f, 0, 0, "x\n\n")
	pictures_sweep(&f.pictures, &f.doc)
	testing.expect_value(t, len(f.pictures.gone), 1)
	testing.expect_value(t, f.pictures.gone[0], 2)
	testing.expect(t, picture_numbered(&f.pictures, 2) == nil)
	testing.expect_value(t, len(f.pictures.by_address), 2)
	// No figure was made since: nothing to look at.
	clear(&f.pictures.gone)
	pictures_sweep(&f.pictures, &f.doc)
	testing.expect_value(t, len(f.pictures.gone), 0)
	// A new figure takes the free number.
	at = strings.index(string(f.doc.source[:]), "310")
	edit(&f, at, at + 3, "320")
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	testing.expect_value(t, len(f.pictures.addresses), 3)
	record := picture_numbered(&f.pictures, 2)
	testing.expect(t, record != nil && record.made == 4)
	frame, _, ok := figure_of(&f, 2)
	testing.expect(t, ok)
	testing.expect_value(t, frame.h, 80 + 2 * FIGURE_PAD)
	// Forgotten pictures (a document of another folder): the numbers
	// start again, the makes do not.
	pictures_forget(&f.page)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, picture_numbered(&f.pictures, 1).made, 5)
}

// A figure is made again for a style with other fonts or colors, and not
// for another zoom alone: the size of the text of a page with no zoom is
// the same, and the layout gives the figure its larger frame.
@(test)
test_a_zoom_alone_makes_no_figure_again :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```figure-test\n200 100\n```\n", 600)
	defer teardown(&f)
	zoomed := f.style
	zoomed.zoom = 2
	zoomed.body_size *= 2
	zoomed.body_font = text.font_system(.Regular, 30)
	defer text.font_release(zoomed.body_font)
	testing.expect(t, figure_look_same(f.style, zoomed))
	colored := f.style
	colored.link = {1, 2, 3, 255}
	testing.expect(t, !figure_look_same(f.style, colored))
	larger := f.style
	larger.body_size = 18
	testing.expect(t, !figure_look_same(f.style, larger))
	mono := f.style
	mono.body_font = f.style.code_font
	testing.expect(t, !figure_look_same(f.style, mono))
	// With the zoom the figure is the one of before, in a larger frame.
	begin(&f.page, &f.doc, zoomed, 1000)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	_, drawing, ok := figure_of(&f, 0)
	testing.expect(t, ok)
	testing.expect_value(t, drawing.w, 400)
	testing.expect_value(t, f.pictures.made, 1)
}

// The empty lines after a figure are lines of their own at the bottom of
// its box: a click there puts the caret in that line, not at the figure.
@(test)
test_the_empty_lines_after_a_figure :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "before\n\n```figure-test\n200 100\n```\n\n\n\nafter\n", 600)
	defer teardown(&f)
	frame, _, ok := figure_of(&f, 1)
	testing.expect(t, ok)
	b := document.block_at(&f.doc, 1)
	testing.expect_value(t, int(b.empties), 3)
	p, slot := document.locate(&f.doc, 1)
	part := &f.page.parts[p]
	box := part.boxes[slot]
	each := empty_height(&f.page)
	testing.expect(t, box.bottom - 3 * each >= frame.y + frame.h)
	for n in 1 ..= 3 {
		y := part.top + f64(box.bottom - f32(3 - n) * each - each / 2)
		want, has := document.empty_address(&f.doc, 1, n)
		testing.expect(t, has)
		at, _, hit := caret_hit(&f.page, frame.x + 5, y)
		testing.expect(t, hit)
		testing.expectf(t, at == want, "a click in empty line %d: %v, not %v", n, at, want)
		_, on := figure_hit(&f.page, y)
		testing.expectf(t, !on, "empty line %d is the figure", n)
	}
	// The lower half of the frame is still the end of the figure.
	at, _, hit := caret_hit(&f.page, frame.x + 5, part.top + f64(frame.y + frame.h - 2))
	testing.expect(t, hit)
	testing.expect_value(t, at, document.Address{block = 1, byte = len("200 100")})
}

// A draw of a figure that gave no pixels is asked again, after a wait
// that doubles with each failure, to the most; a newer ask is kept, and
// a draw that gives pixels makes the wait short again.
@(test)
test_a_failed_figure_draw_is_asked_again :: proc(t: ^testing.T) {
	record := Picture {
		figure = true,
		stale  = true,
		made   = 3,
	}
	start := time.tick_now()
	at :: proc(start: time.Tick, wait: time.Duration) -> time.Tick {
		return time.tick_add(start, wait)
	}
	size := [2]i32{400, 200}
	// The first ask: the pixels are of no look yet.
	testing.expect(t, figure_ask(&record, true, size, start))
	testing.expect_value(t, record.asked, size)
	testing.expect(t, !record.stale)
	// The same size again: asked, so not again.
	testing.expect(t, !figure_ask(&record, false, size, start))
	// A draw of a make before, or of a size that a newer ask replaced,
	// changes nothing.
	figure_draw_failed(&record, 2, size, start)
	figure_draw_failed(&record, 3, {800, 400}, start)
	testing.expect_value(t, record.asked, size)
	testing.expect_value(t, record.failures, 0)
	// The draw failed: no pixels are installed, so the figure is asked
	// again, but not before the wait.
	figure_draw_failed(&record, 3, size, start)
	testing.expect_value(t, record.failures, 1)
	testing.expect_value(t, record.asked, [2]i32{})
	testing.expect(t, record.stale)
	testing.expect(t, !figure_ask(&record, false, size, start))
	testing.expect(t, !figure_ask(&record, false, size, at(start, FIGURE_RETRY_FIRST - time.Millisecond)))
	now := at(start, FIGURE_RETRY_FIRST)
	testing.expect(t, figure_ask(&record, false, size, now))
	// Each failure doubles the wait, to the most.
	figure_draw_failed(&record, 3, size, now)
	testing.expect(t, !figure_ask(&record, false, size, at(now, FIGURE_RETRY_FIRST)))
	now = at(now, 2 * FIGURE_RETRY_FIRST)
	testing.expect(t, figure_ask(&record, false, size, now))
	for _ in 0 ..< 300 {
		figure_draw_failed(&record, 3, size, now)
		now = at(now, FIGURE_RETRY_MOST)
		testing.expect(t, figure_ask(&record, false, size, now))
	}
	figure_draw_failed(&record, 3, size, now)
	testing.expect_value(t, record.failures, 255)
	testing.expect(t, !figure_ask(&record, false, size, at(now, FIGURE_RETRY_MOST - time.Millisecond)))
	now = at(now, FIGURE_RETRY_MOST)
	testing.expect(t, figure_ask(&record, false, size, now))
	// Pixels at last: the next failure waits the shortest time.
	figure_drawn(&record, 3, base.ALL_PIXELS)
	testing.expect_value(t, record.failures, 0)
	figure_draw_failed(&record, 3, size, now)
	testing.expect(t, figure_ask(&record, false, size, at(now, FIGURE_RETRY_FIRST)))
}

// The time of the next ask of a figure whose draw gave no pixels: the
// owner draws a frame then, also on a page that nothing else changes. The
// earliest of the figures that wait, and none when no figure waits.
@(test)
test_the_time_of_the_next_figure_retry :: proc(t: ^testing.T) {
	pictures: Pictures
	defer pictures_destroy(&pictures)
	start := time.tick_now()
	_, waits := figures_retry_at(&pictures, start, start)
	testing.expect(t, !waits, "a retry with no figure")
	size := [2]i32{400, 200}
	for name, i in ([?]string{"a\x00mermaid", "b\x00mermaid", "c.png"}) {
		// The record's memory: `pictures_destroy` frees it.
		key := strings.clone(name)
		pictures.by_address[key] = Picture {
			figure = i < 2,
			stale  = true,
			made   = u32(i + 1),
		}
		append(&pictures.addresses, key)
	}
	for i in 0 ..< 2 {
		record := picture_numbered(&pictures, u32(i + 1))
		testing.expect(t, figure_ask(record, true, size, start))
	}
	// The second one failed first: it waits less. No display list since
	// the start (`shown_at`).
	figure_draw_failed(picture_numbered(&pictures, 2), 2, size, start)
	later := time.tick_add(start, 100 * time.Millisecond)
	figure_draw_failed(picture_numbered(&pictures, 1), 1, size, later)
	at, has := figures_retry_at(&pictures, later, start)
	testing.expect(t, has)
	testing.expect_value(t, at, time.tick_add(start, FIGURE_RETRY_FIRST))
	// Past both times with no display list since: both wait, and their
	// time is now (a failure that came back after its time gets its frame).
	past := time.tick_add(later, 2 * FIGURE_RETRY_FIRST)
	at, has = figures_retry_at(&pictures, past, start)
	testing.expect(t, has)
	testing.expect_value(t, at, past)
	// The display list of that frame asks the first one again; the second
	// one is out of the view and is not asked: neither waits after it, so
	// no frame follows another for a figure that nobody sees.
	testing.expect(t, figure_ask(picture_numbered(&pictures, 1), true, size, past))
	_, waits = figures_retry_at(&pictures, past, past)
	testing.expect(t, !waits)
}

// Counts the bytes that are asked of an allocator, and gives the work to
// the allocator under it.
@(private = "file")
Counted :: struct {
	under: mem.Allocator,
	bytes: int,
}

@(private = "file")
counted_proc :: proc(data: rawptr, mode: mem.Allocator_Mode, size, alignment: int, old_memory: rawptr, old_size: int, location := #caller_location) -> ([]byte, mem.Allocator_Error) {
	c := (^Counted)(data)
	if mode == .Alloc || mode == .Alloc_Non_Zeroed || mode == .Resize || mode == .Resize_Non_Zeroed {
		c.bytes += size
	}
	return c.under.procedure(c.under.data, mode, size, alignment, old_memory, old_size, location)
}

// The code of a long figure that failed is laid out in steps, as the
// lines of a code block. A step goes on with the figure of the block in
// progress: it does not look for the figure again by its key, which is a
// copy of all of the code.
@(test)
test_a_long_message_goes_on_with_no_copy_of_its_code :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "```figure-test\nerror\n")
	for i in 0 ..< 20000 {
		fmt.sbprintf(&b, "line %d of the code of a diagram\n", i)
	}
	strings.write_string(&b, "```\n\nafter\n")
	source := strings.to_string(b)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	// A new layout, down to the view only: the block is in progress.
	begin(&f.page, &f.doc, f.style, 500)
	lay_out(&f.page, 0, 600, 0)
	testing.expect(t, f.page.parts[0].in_block)
	testing.expect(t, is_message(&f.page.parts[0], f.page.parts[0].boxes[0]))
	counted := Counted{under = context.temp_allocator}
	{
		context.temp_allocator = {counted_proc, &counted}
		for y in ([?]f64{4000, 8000, 12000, 16000, 20000}) {
			lay_out(&f.page, y, y + 600, y)
		}
	}
	testing.expect_value(t, check(&f.page), "")
	testing.expect(t, f.page.parts[0].in_block)
	// Five steps: less than one copy of the code in all.
	testing.expectf(t, counted.bytes < len(source), "%d bytes in steps of a code of %d", counted.bytes, len(source))
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect(t, f.page.parts[0].complete)
	testing.expect(t, is_message(&f.page.parts[0], f.page.parts[0].boxes[0]))
}

// The display list of a figure, at a scale of 2.
@(private = "file")
show_figures :: proc(f: ^Fixture, y0, y1: f64) {
	rects, glyphs: [dynamic]base.Quad
	defer delete(rects)
	defer delete(glyphs)
	buffer: text.Glyph_Buffer
	defer text.glyph_buffer_destroy(&buffer)
	cache: text.Glyph_Cache
	text.cache_set_scale(&cache, 2)
	defer text.cache_destroy(&cache)
	display(&f.page, &cache, y0, y1, 0, &rects, &glyphs, &buffer)
}

// The record of the picture of the zoom of a block.
@(private = "file")
zoom_record :: proc(f: ^Fixture, block: int) -> ^Picture {
	z, has := f.zooms.by_block[block]
	if !has {
		return nil
	}
	return &f.pictures.by_address[zoom_key(z)]
}

// A drag or a zoom whose draw is slower than its steps: the pixels of the
// view before are kept (the same number of the make), the record stays
// stale so that the newest view is drawn next, and the quad shows those
// pixels moved and scaled to where that view is now. Before the first
// pixels of the zoom, the quad shows the pixels of the figure, its whole
// drawing, the same way.
@(test)
test_late_pixels_of_a_zoom_show_moved :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```figure-test\n200 100\n```\n", 600)
	defer teardown(&f)
	frame, _, ok := figure_place(&f.page, 0)
	testing.expect(t, ok)
	middle_x, middle_y := f32(frame[0] + frame[2] / 2), frame[1] + frame[3] / 2
	changed := figure_zoom(&f.page, 0, 2, middle_x, middle_y)
	testing.expect(t, changed)
	show_figures(&f, -1e30, 1e30)
	record := zoom_record(&f, 0)
	testing.expect(t, record != nil && record.stale)
	source := record.source
	testing.expect(t, source != 0)
	first := record.view
	made := record.made
	testing.expect(t, figure_ask(record, true, {100, 100}, time.tick_now()))
	// No pixels of the zoom yet: the ones of the figure, at the view.
	shown := f.page.shown[0]
	testing.expect(t, zoom_pixels(record, &shown, false, true))
	testing.expect_value(t, shown.id, source)
	testing.expect_value(t, shown.view, first)
	testing.expect(t, !zoom_pixels(record, &shown, false, false))
	// A move while the first view draws: the same make, a new view.
	testing.expect(t, figure_pan(&f.page, 0, 30, -20))
	show_figures(&f, -1e30, 1e30)
	testing.expect_value(t, record.made, made)
	testing.expect(t, record.stale)
	testing.expect(t, record.view != first)
	// The draw of the first view ends: its pixels are taken, for that
	// view, and the next draw is of the newest one.
	testing.expect(t, figure_drawn(record, made, first))
	testing.expect_value(t, record.drawn, first)
	testing.expect(t, record.stale)
	shown = f.page.shown[0]
	testing.expect(t, zoom_pixels(record, &shown, true, true))
	testing.expect_value(t, shown.id, f.page.shown[0].id)
	// The frame shows the view of now: 30 points to the right is a part
	// of the drawn view to the left of it.
	v, d := record.view, record.drawn
	testing.expect(t, abs(shown.view[0] - (v[0] - d[0]) / d[2]) < 1e-5)
	testing.expect(t, shown.view[0] < 0 && shown.view[1] > 0)
	testing.expect(t, abs(shown.view[2] - 1) < 1e-5 && abs(shown.view[3] - 1) < 1e-5)
	// A draw of a make before (another look) is not taken.
	testing.expect(t, !figure_drawn(record, made + 100, record.view))
}

// The picture of a zoom is all of the frame: it shows when the frame is
// in the view, also with the drawing (its record) out of it.
@(test)
test_a_zoom_shows_with_its_drawing_out_of_view :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```figure-test\n200 100\n```\n", 600)
	defer teardown(&f)
	frame, drawing, ok := figure_place(&f.page, 0)
	testing.expect(t, ok)
	changed := figure_zoom(&f.page, 0, 2, f32(frame[0] + frame[2] / 2), frame[1] + frame[3] / 2)
	testing.expect(t, changed)
	// Only the padding below the drawing is in the view.
	bottom := frame[1] + frame[3]
	testing.expect(t, drawing[1] + drawing[3] < bottom - 4)
	show_figures(&f, bottom - 4, bottom + 100)
	testing.expect_value(t, len(f.page.shown), 1)
}

// A reset frees the picture of the zoom at once (Read mode has no change
// of the document, so no sweep), and so does a zoom back to 100 %: a
// wheel whose steps round to 100 % is no zoom.
@(test)
test_a_reset_frees_the_picture_of_a_zoom :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```figure-test\n200 100\n```\n", 600)
	defer teardown(&f)
	frame, _, _ := figure_place(&f.page, 0)
	middle_x, middle_y := f32(frame[0] + frame[2] / 2), frame[1] + frame[3] / 2
	figure_zoom(&f.page, 0, ZOOM_IN, middle_x, middle_y)
	show_figures(&f, -1e30, 1e30)
	id := zoom_record(&f, 0).id
	testing.expect(t, figure_unzoom(&f.page, 0))
	testing.expect(t, picture_numbered(&f.pictures, id) == nil)
	testing.expect(t, len(f.pictures.gone) == 1 && f.pictures.gone[0] == id)
	clear(&f.pictures.gone)
	// A wheel: 125 % and a step that rounds to 100 %.
	figure_zoom(&f.page, 0, ZOOM_IN, middle_x, middle_y)
	show_figures(&f, -1e30, 1e30)
	id = zoom_record(&f, 0).id
	changed := figure_zoom(&f.page, 0, 1 / 1.249, middle_x + 7, middle_y)
	testing.expect(t, changed)
	_, zoomed := f.zooms.by_block[0]
	testing.expect(t, !zoomed)
	testing.expect_value(t, figure_percent(&f.page, 0), 100)
	testing.expect(t, picture_numbered(&f.pictures, id) == nil)
	testing.expect(t, len(f.pictures.gone) == 1 && f.pictures.gone[0] == id)
	// From 100 %, a step that rounds to 100 % changes nothing.
	changed = figure_zoom(&f.page, 0, 1.004, middle_x, middle_y)
	testing.expect(t, !changed)
}

// A draw of a zoom that a reset freed while the draw was on its way does
// not pass as one of the next zoom, also when that one gets the same
// number of picture: each new zoom picture has a make number of its own.
@(test)
test_an_old_draw_does_not_reach_a_new_zoom :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```figure-test\n200 100\n```\n", 600)
	defer teardown(&f)
	frame, _, _ := figure_place(&f.page, 0)
	middle_x, middle_y := f32(frame[0] + frame[2] / 2), frame[1] + frame[3] / 2
	figure_zoom(&f.page, 0, ZOOM_IN, middle_x, middle_y)
	show_figures(&f, -1e30, 1e30)
	first := zoom_record(&f, 0)
	old_id, old_made := first.id, first.made
	testing.expect(t, figure_unzoom(&f.page, 0))
	clear(&f.pictures.gone)
	figure_zoom(&f.page, 0, ZOOM_IN, middle_x, middle_y)
	show_figures(&f, -1e30, 1e30)
	second := zoom_record(&f, 0)
	testing.expect(t, second.made != old_made, "a new zoom picture has a new make number")
	if second.id == old_id {
		testing.expect(t, !figure_drawn(second, old_made, {0, 0, 1, 1}), "the old draw is refused")
	}
}

// The code under the message of a figure that failed has no colors of
// code, also when a color extension knows its language; a block of that
// language that shows as code (`Made.Code`) has them.
@(test)
test_the_code_of_a_message_is_plain_and_a_figure_as_code_has_colors :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```figure-test\nerror 12\n```\n", 600)
	defer teardown(&f)
	f.page.style.code[int(extension.Role.Number) - 1] = {0, 0, 200, 255}
	_, slot := document.locate(&f.doc, 0)
	testing.expect(t, is_message(&f.page.parts[0], f.page.parts[0].boxes[slot]))
	testing.expect_value(t, len(f.colors.blocks), 0)
	colors := shown_colors(&f.page)
	testing.expect(t, len(colors) > 7)
	for color in colors {
		testing.expect(t, color != base.Color{0, 0, 200, 255})
	}

	code: Fixture
	setup(&code, "```figure-test\nab 12\n```\n", 600)
	defer teardown(&code)
	code.page.style.code[int(extension.Role.Number) - 1] = {0, 0, 200, 255}
	testing.expect(t, !is_message(&code.page.parts[0], code.page.parts[0].boxes[0]))
	shown := shown_colors(&code.page)
	testing.expect_value(t, len(shown), 4)
	if len(shown) == 4 {
		testing.expect_value(t, shown[1], base.Color{10, 20, 30, 255})
		testing.expect_value(t, shown[2], base.Color{0, 0, 200, 255})
		testing.expect_value(t, shown[3], base.Color{0, 0, 200, 255})
	}
}

// A figure shows as a drawing until its drawing failed: one with an error
// in its text (a message above its code) and one that the extension does
// not draw (code) are code for a reader who does not see the page.
@(test)
test_a_figure_that_failed_shows_as_code :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```figure-test\n200 100\n```\n\n```figure-test\nerror\n```\n\n```figure-test\nnot drawn here\n```\n", 600)
	defer teardown(&f)
	testing.expect(t, figure_shows(&f.page, document.block_at(&f.doc, 0)))
	testing.expect(t, !figure_shows(&f.page, document.block_at(&f.doc, 1)))
	testing.expect(t, !figure_shows(&f.page, document.block_at(&f.doc, 2)))
}

// The drawing of a figure for a picture of its own (a book,
// `figure_drawing`) has the size the page shows it at: its own size, or
// the width of the text for a drawing wider than it. A block that is not
// a figure gives none.
@(test)
test_a_figure_drawing_has_the_size_of_the_page :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```figure-test\n200 100\n```\n\n```figure-test\n2000 400\n```\n\ntext\n", 600)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	markup, width, height, ok := figure_drawing(&f.page, 0)
	testing.expect(t, ok && markup != "")
	testing.expect_value(t, width, 200)
	testing.expect_value(t, height, 100)
	_, drawing, _ := figure_of(&f, 1)
	markup, width, height, ok = figure_drawing(&f.page, 1)
	testing.expect(t, ok && markup != "")
	testing.expect_value(t, width, drawing.w)
	testing.expect_value(t, height, drawing.h)
	testing.expect(t, width < 600 && abs(height - width / 5) < 0.5)
	_, _, _, ok = figure_drawing(&f.page, 2)
	testing.expect(t, !ok)
}
