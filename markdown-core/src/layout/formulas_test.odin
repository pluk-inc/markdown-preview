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
	cache:    text.Glyph_Cache,
	rects:    [dynamic]base.Quad,
	glyphs:   [dynamic]base.Quad,
	scratch:  text.Glyph_Buffer,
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
		text         = {10, 20, 30, 255},
	}
	f.page.pictures = &f.pictures
	begin(&f.page, &f.doc, f.style, width)
	lay_out(&f.page, -1e30, 1e30, 0)
	text.cache_set_scale(&f.cache, 2)
}

@(private = "file")
show :: proc(f: ^Fixture) {
	clear(&f.rects)
	clear(&f.glyphs)
	display(&f.page, &f.cache, 0, 1e30, 0, &f.rects, &f.glyphs, &f.scratch)
}

@(private = "file")
teardown :: proc(f: ^Fixture) {
	destroy(&f.page)
	pictures_destroy(&f.pictures)
	document.destroy(&f.doc)
	text.cache_destroy(&f.cache)
	text.glyph_buffer_destroy(&f.scratch)
	delete(f.rects)
	delete(f.glyphs)
	for font in ([4]base.Font{f.style.body_font, f.style.bold_font, f.style.heading_font, f.style.code_font}) {
		text.font_release(font)
	}
}

// A formula in a line has the room of its box, asks the host for no
// picture, and shows its glyphs and the line of its fraction.
@(test)
test_a_formula_has_its_room_in_a_line :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "a $\\frac{x}{y}$ b\n", 600)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	testing.expect_value(t, len(f.pictures.wanted), 0)
	testing.expect_value(t, len(f.pictures.by_address), 0)
	part := &f.page.parts[0]
	// A fraction is higher than a line of the text.
	testing.expect(t, part.lines[0].height >= 24)
	show(&f)
	// "a", "b", "x", "y", and the line of the fraction in the color of
	// the text.
	testing.expect_value(t, len(f.glyphs), 4)
	rules := 0
	for quad in f.rects {
		rules += int(quad.color == f.style.text)
	}
	testing.expect_value(t, rules, 1)
}

// A formula that stands alone is in the middle of the column, and is
// larger than the same formula in a line.
@(test)
test_a_formula_alone_is_in_the_middle :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "$$x$$\n\ntext $x$\n\n```math\nx\n```\n", 600)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	alone, in_text, fenced := part.lines[part.boxes[0].line_first], part.lines[part.boxes[1].line_first], part.lines[part.boxes[2].line_first]
	testing.expect(t, alone.x > in_text.x + 100)
	testing.expect_value(t, fenced.x, alone.x)
	testing.expect(t, abs(alone.x + alone.line.width / 2 - 300) < 1)
}

// A formula alone on the first line of a list item stands beside its
// marker, where the text of the item starts; one under the first line
// is in the middle of the room of the item.
@(test)
test_a_formula_beside_a_marker_is_not_in_the_middle :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "- [ ] $$x^2$$\n- $$x$$\n- text\n\n  $$x$$\n", 600)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	task, bullet := part.lines[part.boxes[0].line_first], part.lines[part.boxes[1].line_first]
	text_line, under := part.lines[part.boxes[2].line_first], part.lines[part.boxes[3].line_first]
	testing.expect(t, abs(task.x - text_line.x) < 1)
	testing.expect(t, abs(bullet.x - text_line.x) < 1)
	testing.expect(t, under.x > text_line.x + 100)
}

// A formula alone in a cell of a table that starts a list item is in
// the middle of its cell: only the text of the item is beside the
// marker.
@(test)
test_a_formula_in_a_table_of_a_list_item_is_in_the_middle :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "- | a wide header of the column |\n  | --- |\n  | $$x$$ |\n", 600)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	block := &f.doc.parts[0].blocks[0]
	testing.expect_value(t, block.kind, document.Block_Kind.Table)
	testing.expect_value(t, block.marker, document.Marker.Bullet)
	// The header is at the start of the cell, the formula under it.
	part := &f.page.parts[0]
	header, cell := part.lines[part.boxes[0].line_first], part.lines[len(part.lines) - 1]
	testing.expect(t, cell.x > header.x + 50)
}

// The source of a formula with an error keeps the characters of another
// script, in a font that has them.
@(test)
test_an_error_keeps_another_script :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "$\\text{\u4e2d\u6587}\\nothing$\n", 600)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	show(&f)
	testing.expect_value(t, len(f.glyphs), len("$\\text{}\\nothing$") + 2)
}

// A formula with an error shows as its source, in the color of an error.
@(test)
test_a_formula_with_an_error_is_its_source :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "$\\nothing$\n", 600)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	show(&f)
	testing.expect_value(t, len(f.glyphs), len("$\\nothing$"))
	for quad in f.glyphs {
		testing.expect_value(t, quad.color, FORMULA_ERROR)
	}
}

// A formula that is wider than the column is drawn smaller, and a long
// brace is a shape of the atlas.
@(test)
test_a_wide_formula_is_smaller :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "$$\\underbrace{a+b+c+d+e+f+g+h+i+j+k+l+m}_{13}$$\n", 300)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	line := f.page.parts[0].lines[0]
	testing.expect(t, line.line.width <= f.page.column + 0.5)
	show(&f)
	testing.expect(t, len(f.cache.shapes) > 0)
	for _, kept in f.cache.shapes {
		testing.expect(t, kept.entry.w > 0 && kept.entry.h > 0)
	}
}

// A shape that is wider than a piece of the atlas is whole, in pieces
// that stand side by side.
@(test)
test_a_wide_shape_is_in_pieces :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "$$\\overbrace{a+b+c+d+e+f+g+h+i+j+k+l+m+n+o+p+q+r+s+t+u+v+w+x+y+z}$$\n", 900)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	show(&f)
	pieces, right := 0, f32(0)
	for key, kept in f.cache.shapes {
		pieces = max(pieces, key.piece + 1)
		testing.expect(t, int(kept.entry.w) <= text.SHAPE_PIECE)
	}
	testing.expect(t, pieces >= 2)
	// The quads of the pieces: the left edge of one is the right edge
	// of the one before it.
	for quad in f.glyphs {
		if quad.size.x == text.SHAPE_PIECE {
			right = quad.pos.x + quad.size.x
		}
	}
	found := false
	for quad in f.glyphs {
		found ||= right > 0 && quad.pos.x == right
	}
	testing.expect(t, found)
}

// A character that the fonts of the formulas have not shows with a font
// that has it.
@(test)
test_a_character_of_another_script_shows :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "$\\text{中文}$\n", 600)
	defer teardown(&f)
	show(&f)
	testing.expect_value(t, len(f.glyphs), 2)
	testing.expect_value(t, len(f.page.formulas.others), 2)
	for other in f.page.formulas.others {
		testing.expect(t, other.glyph != 0)
	}
}

// A formula as a picture of its own (a book, `formula_picture`): its
// glyphs and the line of its fraction, in the color of the text, inside
// the size it gives in em; a formula with an error gives none.
@(test)
test_a_formula_picture_has_its_ops_in_its_size :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "a $\\frac{x}{y}$ b $\\nosuchcommand$\n", 600)
	defer teardown(&f)
	b := document.block_at(&f.doc, 0)
	ops := make([dynamic]Paper_Op)
	defer delete(ops)
	formulas := 0
	for span in b.text.spans {
		target, is_formula := document.formula_target(&f.doc, span)
		if !is_formula {
			continue
		}
		clear(&ops)
		width, height, depth, ok := formula_picture(&f.page, target, &ops)
		formulas += 1
		if formulas == 2 {
			testing.expect(t, !ok)
			testing.expect_value(t, len(ops), 0)
			continue
		}
		testing.expect(t, ok)
		// A fraction is higher than the text, and goes below its line.
		testing.expect(t, width > 0.5 && height > 0.5 && depth > 0.1)
		right, bottom := width * PICTURE_EM, (height + depth) * PICTURE_EM
		glyphs, lines := 0, 0
		for op in ops {
			#partial switch o in op {
			case Paper_Glyph:
				glyphs += 1
				testing.expect_value(t, o.color, f.style.text)
				testing.expect(t, o.x >= 0 && o.x < right && o.y > 0 && o.y <= bottom)
			case Paper_Fill:
				lines += 1
				testing.expect_value(t, o.color, f.style.text)
				testing.expect(t, o.x >= 0 && o.x + o.w <= right + 0.5 && o.y > 0 && o.y + o.h < bottom)
			case Paper_Shape:
				lines += 1
			}
		}
		testing.expect_value(t, glyphs, 2)
		testing.expect_value(t, lines, 1)
	}
	testing.expect_value(t, formulas, 2)
}
