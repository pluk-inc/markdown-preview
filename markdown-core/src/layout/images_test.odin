package layout

import "../base"
import "../document"
import "../text"
import "core:math"
import "core:testing"

@(private = "file")
Fixture :: struct {
	doc:      document.Document,
	style:    base.Style,
	page:     Layout,
	pictures: Pictures,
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
	}
	f.page.pictures = &f.pictures
	begin(&f.page, &f.doc, f.style, width)
}

@(private = "file")
teardown :: proc(f: ^Fixture) {
	destroy(&f.page)
	pictures_destroy(&f.pictures)
	document.destroy(&f.doc)
	for font in ([4]base.Font{f.style.body_font, f.style.bold_font, f.style.heading_font, f.style.code_font}) {
		text.font_release(font)
	}
}

@(private = "file")
all :: proc(l: ^Layout) {
	lay_out(l, -1e30, 1e30, 0)
}

@(private = "file")
sized :: proc(t: ^testing.T, f: ^Fixture, address: string, width, height: f32, loc := #caller_location) {
	// A file with as many pixels as the picture has points.
	picture_set(&f.pictures, address, .Sized, width, height, i32(width))
	pictures_apply(&f.page)
	testing.expect_value(t, check(&f.page), "", loc)
}

@(test)
test_last_image_removes_its_picture_and_requests :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "![](a.png) ![](a.png) ![](b.png)\n", 600)
	defer teardown(&f)
	all(&f.page)
	change := document.apply(&f.doc, {0, len(f.doc.source), "![](a.png)\n"})
	apply_change(&f.page, change)
	pictures_sweep(&f.pictures, &f.doc, images = change.removed_picture)
	testing.expect_value(t, len(f.pictures.by_address), 1)
	testing.expect(t, "a.png" in f.pictures.by_address)
	testing.expect_value(t, len(f.pictures.wanted), 1)
	testing.expect_value(t, len(f.pictures.removed), 1)
	if len(f.pictures.removed) == 1 {
		testing.expect_value(t, f.pictures.removed[0], "b.png")
	}
	change = document.apply(&f.doc, {0, len(f.doc.source), ""})
	apply_change(&f.page, change)
	pictures_sweep(&f.pictures, &f.doc, images = change.removed_picture)
	testing.expect_value(t, len(f.pictures.by_address), 0)
	testing.expect_value(t, len(f.pictures.wanted), 0)
	testing.expect_value(t, len(f.pictures.removed), 2)
}

// A paragraph with only an image is as high as its picture, and the
// blocks below it are below the picture.
@(test)
test_a_line_is_as_high_as_its_picture :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "before\n\n![a](a.png)\n\nafter\n", 600)
	defer teardown(&f)
	all(&f.page)
	part := &f.page.parts[0]
	// With no size yet: a small box, in a line of the usual height.
	testing.expect_value(t, len(f.pictures.wanted), 1)
	testing.expect_value(t, f.pictures.wanted[0].address, "a.png")
	testing.expect_value(t, text_height(&f.page, 1, part.boxes[1]), 24)
	after := part.boxes[2].top
	sized(t, &f, "a.png", 300, 200)
	testing.expect_value(t, check(&f.page), "")
	part = &f.page.parts[0]
	testing.expect_value(t, text_height(&f.page, 1, part.boxes[1]), 200)
	testing.expect_value(t, part.boxes[2].top - after, 200 - 24)
	testing.expect_value(t, part.lines[part.boxes[1].line_first].height, 200)
	// The same size again changes nothing.
	testing.expect(t, !picture_set(&f.pictures, "a.png", .Sized, 300, 200, 300))
}

// A "<picture>" with a source for a dark page asks for that picture on a
// dark page and for the "<img>" on a light one; an image with no dark
// picture asks for its own on both.
@(test)
test_a_dark_page_asks_for_the_dark_picture :: proc(t: ^testing.T) {
	SOURCE :: `<picture><source media="(prefers-color-scheme: dark)" srcset="dark.png"><img src="light.png"></picture>

![a](plain.png)
`
	for dark in ([]bool{false, true}) {
		f: Fixture
		f.doc = document.parse(SOURCE)
		f.style = base.Style {
			body_font    = text.font_system(.Regular, 15),
			bold_font    = text.font_system(.Bold, 15),
			heading_font = text.font_system(.Semibold, 15),
			code_font    = text.font_system(.Mono, 15),
			body_size    = 15,
			line_height  = 1.6,
			page_padding = 40,
			dark         = dark,
		}
		f.page.pictures = &f.pictures
		begin(&f.page, &f.doc, f.style, 600)
		all(&f.page)
		testing.expect_value(t, len(f.pictures.wanted), 2)
		if len(f.pictures.wanted) == 2 {
			testing.expect_value(t, f.pictures.wanted[0].address, dark ? "dark.png" : "light.png")
			testing.expect_value(t, f.pictures.wanted[1].address, "plain.png")
		}
		teardown(&f)
	}
}

// A picture that is wider than the text is as wide as the text, with
// its proportions.
@(test)
test_a_wide_picture_is_as_wide_as_the_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "![a](a.png)\n\n- ![b](a.png)\n", 600)
	defer teardown(&f)
	sized(t, &f, "a.png", 1040, 520)
	all(&f.page)
	part := &f.page.parts[0]
	// The column is 520 wide: half of the picture.
	testing.expect_value(t, f.page.column, 520)
	testing.expect_value(t, text_height(&f.page, 0, part.boxes[0]), 260)
	first := part.lines[part.boxes[0].line_first]
	testing.expect_value(t, first.line.width, 520)
	// In a list item the text has less room.
	item := part.lines[part.boxes[1].line_end - 1]
	testing.expect_value(t, item.line.width, 520 - f.page.m.list_indent)
	testing.expect_value(t, item.height, (520 - f.page.m.list_indent) / 2)
}

// Small pictures stand in a row in one line, between words.
@(test)
test_pictures_stand_in_a_row :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "a ![x](x.svg) ![y](y.svg) b\n", 600)
	defer teardown(&f)
	sized(t, &f, "x.svg", 90, 20)
	sized(t, &f, "y.svg", 60, 20)
	all(&f.page)
	part := &f.page.parts[0]
	testing.expect_value(t, part.boxes[0].line_end - part.boxes[0].line_first, 1)
	line := part.lines[0]
	// Not higher than a line of text: the pictures have room in it.
	testing.expect_value(t, line.height, 24)
	testing.expect(t, line.line.width > 150 && line.line.width < 200)
	// The caret after the first picture is 90 points after the one
	// before it.
	x0, _, _, _, _ := caret_place(&f.page, {block = 0, byte = 2})
	x1, _, _, _, _ := caret_place(&f.page, {block = 0, byte = 2 + len(document.OBJECT)})
	testing.expect_value(t, x1 - x0, 90)
}

// A picture with a size makes the estimate of a block that is not laid
// out higher, and a line that lost its shaped text gets the same line.
@(test)
test_the_estimate_knows_the_pictures :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "![a](a.png)\n", 600)
	defer teardown(&f)
	before := f.page.parts[0].height
	sized(t, &f, "a.png", 300, 200)
	testing.expect_value(t, f.page.parts[0].height - before, 200 - 24)
	all(&f.page)
	testing.expect_value(t, f.page.parts[0].height - before, 200 - 24)
	width := f.page.parts[0].lines[0].line.width
	keep(&f.page, 1e6, 2e6)
	testing.expect(t, !text.line_shaped(f.page.parts[0].lines[0].line))
	testing.expect_value(t, shaped_line(&f.page, 0, 0).line.width, width)
}

// The picture of a failed image is the small box again.
@(test)
test_a_failed_picture_has_the_small_box :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "![a](a.png)\n", 600)
	defer teardown(&f)
	sized(t, &f, "a.png", 300, 200)
	all(&f.page)
	testing.expect(t, picture_set(&f.pictures, "a.png", .Failed))
	testing.expect(t, pictures_apply(&f.page))
	testing.expect_value(t, check(&f.page), "")
	// And nothing is left to do.
	testing.expect(t, !pictures_apply(&f.page))
	testing.expect_value(t, f.page.parts[0].lines[0].height, 24)
}

// The display list has a picture for each image with a size, with the
// pixels that its place shows, and a box for each other image; the
// character of an image has no glyph.
@(test)
test_the_display_list_has_the_pictures :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "a\n\n![a](a.png)\n\n![b](b.png)\n\n![c](c.png)\n\n![d](d.svg)\n", 600)
	defer teardown(&f)
	// Wider than the text (520 points), and smaller; "c.png" has no
	// size; "d.svg" has as many pixels as are asked for.
	sized(t, &f, "a.png", 2000, 1000)
	sized(t, &f, "b.png", 100, 50)
	picture_set(&f.pictures, "d.svg", .Sized, 100, 50)
	pictures_apply(&f.page)
	all(&f.page)
	testing.expect_value(t, check(&f.page), "")
	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, 2)
	rects, glyphs: [dynamic]base.Quad
	scratch: text.Glyph_Buffer
	defer delete(rects)
	defer delete(glyphs)
	defer text.glyph_buffer_destroy(&scratch)
	display(&f.page, &cache, 0, 1e30, 0, &rects, &glyphs, &scratch)
	// Only the letter "a" has a glyph, and only "c.png" a box.
	testing.expect_value(t, len(glyphs), 1)
	testing.expect_value(t, len(rects), 1)
	testing.expect_value(t, len(f.page.shown), 3)
	a, b, d := f.page.shown[0], f.page.shown[1], f.page.shown[2]
	testing.expect_value(t, a.id, f.pictures.by_address["a.png"].id)
	testing.expect_value(t, a.quad.kind, base.Quad_Kind.Picture)
	// 520 points on a display of 2 px for a point.
	testing.expect_value(t, a.quad.size, [2]f32{1040, 520})
	testing.expect_value(t, a.pixels, [2]i32{1040, 520})
	// Not more pixels than the file has.
	testing.expect_value(t, b.quad.size, [2]f32{200, 100})
	testing.expect_value(t, b.pixels, [2]i32{100, 50})
	testing.expect_value(t, d.pixels, [2]i32{200, 100})
}

// A picture in a table is not wider than its cell, so two wide pictures
// in two cells stand side by side.
@(test)
test_a_picture_in_a_table_is_as_wide_as_its_cell :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "| a | b |\n|---|---|\n| ![x](x.png) | ![y](x.png) |\n", 600)
	defer teardown(&f)
	sized(t, &f, "x.png", 1000, 500)
	all(&f.page)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	box := part.boxes[0]
	left, right := part.lines[box.line_end - 2], part.lines[box.line_end - 1]
	// Two columns in 520 points, each with its padding.
	pad_x, _ := cell_pad(&f.page)
	cell := (520 - 4 * pad_x) / 2
	testing.expect(t, abs(left.line.width - cell) < 0.5)
	testing.expect(t, abs(right.line.width - cell) < 0.5)
	testing.expect(t, right.x >= left.x + left.line.width)
	testing.expect(t, abs(left.height - math.ceil(cell / 2)) <= 1)
}

// The number of a list item goes down with the text of a first line
// that a picture made higher, and so does the check box of a task.
@(test)
test_the_mark_of_an_item_stays_at_its_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "1. text ![a](a.png)\n\n- [ ] task ![a](a.png)\n", 600)
	defer teardown(&f)
	all(&f.page)
	part := &f.page.parts[0]
	number_top := part.lines[part.boxes[0].line_first].top - part.boxes[0].top
	task_top := part.tasks[0].y - part.boxes[1].top
	sized(t, &f, "a.png", 200, 200)
	part = &f.page.parts[0]
	testing.expect_value(t, check(&f.page), "")
	number, words := part.lines[part.boxes[0].line_first], part.lines[part.boxes[0].line_first + 1]
	testing.expect_value(t, words.height, 200)
	// As far below the top of its block as the text of the line is
	// lower than in a line with no picture.
	down := number.top - part.boxes[0].top - number_top
	testing.expect(t, down > 60 && down < 110)
	testing.expect(t, abs(part.tasks[0].y - part.boxes[1].top - task_top - down) < 0.5)
}

@(test)
test_only_a_large_picture_has_round_corners :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "![a](a.png) ![b](b.png) ![c](c.png) ![d](d.png) ![e](e.png) <img src=\"f.png\" width=\"50%\"> ![g](g.png)\n", 600)
	defer teardown(&f)
	for c in ([][2]f64{{1, 0}, {1.5, 0}, {1, 800}, {1.5, 800}}) {
		style := f.style
		style.zoom, style.paper = c[0], c[1]
		begin(&f.page, &f.doc, style, 600)
		sized(t, &f, "a.png", 22, 22)
		sized(t, &f, "b.png", 120, 63)
		sized(t, &f, "c.png", 64, 64)
		sized(t, &f, "e.png", 2000, 250)
		sized(t, &f, "f.png", 400, 100)
		sized(t, &f, "g.png", 100, 1000)
		all(&f.page)
		look := f.page.parts[0].paras[0].look
		seen := 0
		for span in document.block_at(&f.doc, 0).text.spans {
			if !document.is_object(span) {
				continue
			}
			seen += 1
			_, _, _, radius, known := image_box(&f.page, look, span)
			target, _ := document.image_target(&f.doc, span)
			testing.expect_value(t, known, target.address != "d.png")
			switch target.address {
			case "a.png", "b.png":
				testing.expect_value(t, radius, 0)
			case "c.png", "e.png", "f.png", "g.png":
				testing.expect_value(t, radius, IMAGE_RADIUS)
			case "d.png":
				testing.expect(t, radius > 0)
			}
		}
		testing.expect_value(t, seen, 7)
	}
}

// Down from a line that a picture made high goes to the next line, also
// to a block with no text right below it.
@(test)
test_down_from_a_high_line_leaves_no_line_out :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "![a](a.png)\n\n#\n\nlast\n", 600)
	defer teardown(&f)
	sized(t, &f, "a.png", 500, 1000)
	all(&f.page)
	testing.expect_value(t, f.page.parts[0].lines[0].height, 1000)
	// Down from the picture: its empty line, then the heading.
	next, _, ok := caret_line_step(&f.page, {block = 0, byte = 0}, false, 0, true)
	testing.expect(t, ok)
	testing.expect_value(t, [2]int{next.block, next.empty}, [2]int{0, 1})
	next, _, ok = caret_line_step(&f.page, next, false, 0, true)
	testing.expect(t, ok)
	testing.expect_value(t, [2]int{next.block, next.empty}, [2]int{1, 0})
	back, _, back_ok := caret_line_step(&f.page, {block = 2, byte = 0}, false, 0, false)
	testing.expect(t, back_ok)
	testing.expect_value(t, [2]int{back.block, back.empty}, [2]int{1, 1})
	back, _, back_ok = caret_line_step(&f.page, back, false, 0, false)
	testing.expect(t, back_ok)
	testing.expect_value(t, [2]int{back.block, back.empty}, [2]int{1, 0})
}

// The image under a point: its character in the document and its place.
@(test)
test_the_image_at_a_point :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "a ![x](x.png) b\n\n| h |\n|---|\n| ![y](x.png) |\n", 600)
	defer teardown(&f)
	sized(t, &f, "x.png", 100, 60)
	all(&f.page)
	part := &f.page.parts[0]
	line := part.lines[0]
	x0, _, _, _, _ := caret_place(&f.page, {block = 0, byte = 2})
	middle := part.top + f64(line.top + line.height / 2)
	at, left, _, width, height, ok := image_at(&f.page, x0 + 50, middle)
	testing.expect(t, ok)
	testing.expect_value(t, at, document.Address{block = 0, byte = 2})
	testing.expect_value(t, left, x0)
	testing.expect_value(t, [2]f32{width, height}, [2]f32{100, 60})
	// Not on the letters beside it.
	_, _, _, _, _, before := image_at(&f.page, x0 - 3, middle)
	_, _, _, _, _, after := image_at(&f.page, x0 + 103, middle)
	testing.expect(t, !before && !after)
	// In the second row of a table: its cell.
	cell := part.lines[part.boxes[1].line_end - 1]
	at, _, _, _, _, ok = image_at(&f.page, cell.x + 10, part.top + f64(cell.top + cell.height / 2))
	testing.expect(t, ok)
	testing.expect_value(t, at, document.Address{block = 1, cell = 1, byte = 0})
}

// An image of raw HTML has the size that its tag asks for: with a width
// or a height only, the proportions of its picture; with a part of the
// width of the text, that part; and never wider than the text.
@(test)
test_an_image_of_html_has_the_size_of_its_tag :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "<p><img src=\"a.png\" width=\"100\"></p>\n\n<p><img src=\"a.png\" height=\"50\"></p>\n\n<p><img src=\"a.png\" width=\"50%\"></p>\n\n<p><img src=\"a.png\" width=\"2000\" height=\"10\"></p>\n\n<p><img src=\"b.png\" width=\"60\" height=\"30\"></p>\n", 600)
	defer teardown(&f)
	all(&f.page)
	testing.expect_value(t, check(&f.page), "")
	sized(t, &f, "a.png", 400, 200)
	part := &f.page.parts[0]
	high :: proc(l: ^Layout, part: ^Part, block: int) -> f32 {
		return text_height(l, block, part.boxes[block])
	}
	testing.expect_value(t, high(&f.page, part, 0), 50)
	testing.expect_value(t, high(&f.page, part, 1), 50)
	// The text is 520 wide (600 with a padding of 40): a half is 260 by 130.
	testing.expect_value(t, high(&f.page, part, 2), 130)
	// 2000 by 10 in 520: 520 by 2.6.
	testing.expect(t, high(&f.page, part, 3) < 30)
	// With the two sizes, the place is right before the picture is there.
	testing.expect_value(t, high(&f.page, part, 4), 30)
}

// The lines of a paragraph of raw HTML stand where its tag says.
@(test)
test_the_lines_of_a_block_stand_where_its_tag_says :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "left\n\n<p align=\"center\">mid</p>\n\n<p align=\"right\">end</p>\n\n<div align=\"center\">\n\nin a div\n\n</div>\n", 600)
	defer teardown(&f)
	all(&f.page)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	line :: proc(part: ^Part, block: int) -> Line {
		return part.lines[part.boxes[block].line_first]
	}
	left := line(part, 0).x
	mid, end, in_div := line(part, 1), line(part, 2), line(part, 3)
	testing.expect(t, abs((mid.x - left) + mid.line.width / 2 - 260) < 0.5)
	testing.expect(t, abs((end.x - left) + end.line.width - 520) < 0.5)
	testing.expect(t, abs((in_div.x - left) + in_div.line.width / 2 - 260) < 0.5)
}

// The source of a block of HTML (the caret is in it) shows in the card
// of a code block: one card around all of its lines, with the text in
// from its edge.
@(test)
test_the_source_of_html_is_in_a_card :: proc(t: ^testing.T) {
	f: Fixture
	source := "before\n\n<p align=\"center\">\n  text\n</p>\n\nafter\n"
	f.doc = document.parse(source)
	// As the core does for a caret in the block: the same source again,
	// with the offset of the caret.
	start, end := document.block_source(&f.doc, 1)
	pending := document.prepare(&f.doc, {start, end, source[start:end]}, start + 3)
	document.commit(&f.doc, &pending)
	document.discard(&pending)
	f.style = base.Style {
		body_font    = text.font_system(.Regular, 15),
		bold_font    = text.font_system(.Bold, 15),
		heading_font = text.font_system(.Semibold, 15),
		code_font    = text.font_system(.Mono, 15),
		body_size    = 15,
		line_height  = 1.6,
		page_padding = 40,
	}
	f.page.pictures = &f.pictures
	begin(&f.page, &f.doc, f.style, 600)
	defer teardown(&f)
	all(&f.page)
	testing.expect_value(t, check(&f.page), "")
	testing.expect(t, document.block_at(&f.doc, 1).card)
	part := &f.page.parts[0]
	box := part.boxes[1]
	// Three lines of source, and the card around them.
	testing.expect_value(t, box.line_end - box.line_first, 3)
	card := part.decor[box.decor_first]
	testing.expect_value(t, card.y, box.top)
	testing.expect_value(t, card.h, text_height(&f.page, 1, box))
	first := part.lines[box.line_first]
	testing.expect(t, first.x > card.x && first.top > card.y)
	testing.expect(t, part.lines[box.line_end - 1].top + part.lines[box.line_end - 1].height < card.y + card.h)
}

// A picture is larger with the zoom of the page, as its text is: the
// sizes of a picture and of its tag are of a page with no zoom.
@(test)
test_a_picture_grows_with_the_zoom :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "![a](a.png) <img src=\"b.png\" width=\"40\">\n", 600)
	defer teardown(&f)
	style := f.style
	style.zoom = 1.5
	begin(&f.page, &f.doc, style, 600)
	all(&f.page)
	sized(t, &f, "a.png", 100, 50)
	sized(t, &f, "b.png", 80, 20)
	all(&f.page)
	block := document.block_at(&f.doc, 0)
	look := f.page.parts[0].paras[0].look
	seen := 0
	for span in block.text.spans {
		if _, is_formula := document.formula_target(&f.doc, span); !document.is_object(span) || is_formula {
			continue
		}
		_, room, high, _, known := image_box(&f.page, look, span)
		testing.expect(t, known)
		target, _ := document.image_target(&f.doc, span)
		seen += 1
		switch target.address {
		case "a.png":
			testing.expect_value(t, room.width, 150)
			testing.expect_value(t, high, 75)
		case "b.png":
			testing.expect_value(t, room.width, 60)
			testing.expect_value(t, high, 15)
		}
	}
	testing.expect_value(t, seen, 2)
}
