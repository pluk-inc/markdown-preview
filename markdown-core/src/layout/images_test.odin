package layout

import "../base"
import "../document"
import "../text"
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
sized :: proc(f: ^Fixture, address: string, width, height: f32) {
	if picture_set(&f.pictures, address, .Sized, width, height) {
		picture_changed(&f.page, address)
	}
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
	testing.expect_value(t, part.boxes[1].bottom - part.boxes[1].top, 24)
	after := part.boxes[2].top
	sized(&f, "a.png", 300, 200)
	testing.expect_value(t, check(&f.page), "")
	part = &f.page.parts[0]
	testing.expect_value(t, part.boxes[1].bottom - part.boxes[1].top, 200)
	testing.expect_value(t, part.boxes[2].top - after, 200 - 24)
	testing.expect_value(t, part.lines[part.boxes[1].line_first].height, 200)
	// The same size again changes nothing.
	testing.expect(t, !picture_set(&f.pictures, "a.png", .Sized, 300, 200))
}

// A picture that is wider than the text is as wide as the text, with
// its proportions.
@(test)
test_a_wide_picture_is_as_wide_as_the_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "![a](a.png)\n\n- ![b](a.png)\n", 600)
	defer teardown(&f)
	sized(&f, "a.png", 1040, 520)
	all(&f.page)
	part := &f.page.parts[0]
	// The column is 520 wide: half of the picture.
	testing.expect_value(t, f.page.column, 520)
	testing.expect_value(t, part.boxes[0].bottom - part.boxes[0].top, 260)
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
	sized(&f, "x.svg", 90, 20)
	sized(&f, "y.svg", 60, 20)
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
	sized(&f, "a.png", 300, 200)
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
	sized(&f, "a.png", 300, 200)
	all(&f.page)
	if picture_set(&f.pictures, "a.png", .Failed) {
		testing.expect(t, picture_changed(&f.page, "a.png"))
	}
	testing.expect_value(t, f.page.parts[0].lines[0].height, 24)
}

// The display list has a box for a picture with no pixels and asks for
// its pixels at the size that it shows at; with pixels, it has the
// picture, and no glyph for the character of the image.
@(test)
test_the_display_list_has_the_picture :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "a\n\n![a](a.png)\n\n![b](b.png)\n", 600)
	defer teardown(&f)
	// Wider than the text (520 points), and smaller.
	sized(&f, "a.png", 2000, 1000)
	sized(&f, "b.png", 100, 50)
	all(&f.page)
	clear(&f.pictures.wanted)
	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, 2)
	rects, glyphs: [dynamic]base.Quad
	scratch: text.Glyph_Buffer
	defer delete(rects)
	defer delete(glyphs)
	defer text.glyph_buffer_destroy(&scratch)
	display(&f.page, &cache, 0, 1e30, 0, &rects, &glyphs, &scratch)
	// Only the letter "a" has a glyph.
	testing.expect_value(t, len(glyphs), 1)
	testing.expect_value(t, len(rects), 2)
	testing.expect_value(t, len(f.page.shown), 0)
	// The pixels of 520 points on a display of 2 px for a point, and
	// not more than the file has.
	testing.expect_value(t, len(f.pictures.wanted), 2)
	testing.expect_value(t, f.pictures.wanted[0], Wanted{"a.png", {1040, 520}})
	testing.expect_value(t, f.pictures.wanted[1], Wanted{"b.png", {100, 50}})
	// With its pixels at the renderer: the picture, and no second ask.
	clear(&f.pictures.wanted)
	record := &f.pictures.by_address["a.png"]
	record.drawn = true
	clear(&rects)
	clear(&glyphs)
	display(&f.page, &cache, 0, 1e30, 0, &rects, &glyphs, &scratch)
	testing.expect_value(t, len(rects), 1)
	testing.expect_value(t, len(f.page.shown), 1)
	testing.expect_value(t, f.page.shown[0].id, record.id)
	testing.expect_value(t, f.page.shown[0].quad.kind, base.Quad_Kind.Picture)
	testing.expect_value(t, f.page.shown[0].quad.size, [2]f32{1040, 520})
	testing.expect_value(t, len(f.pictures.wanted), 0)
}
