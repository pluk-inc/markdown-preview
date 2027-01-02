package layout

import "../base"
import "../document"
import "../text"
import "core:math"
import "core:testing"

@(private = "file")
NOTES :: `<div class="mdp-release-notes"></div>

# 2026
## December
December 23, 2026
### One
` + "`v2`" + `

Intro.

- **Big**

  Text of big.

  <span class="mdp-rn-highlight"></span>

- **A**

  Text of a, which is long enough for two lines in a column of the page, so that the item beside it is lower.

  <span class="mdp-rn-shipped"><img src="a.png" alt="">Shipped by <span class="mdp-rn-name">Ann</span></span>

  <span class="mdp-rn-links">[#1](u/pull/1) [#2](u/issues/2) [+3](u/releases/tag/v2)</span>

- **B**

  Text of b.

  <span class="mdp-rn-links">[#4](u/pull/4)</span>

- **C**

  ![Shot](shot.png) Text of c.

Thanks to [@c](c).
`

@(private = "file")
Fixture :: struct {
	doc:      document.Document,
	style:    base.Style,
	page:     Layout,
	pictures: Pictures,
}

@(private = "file")
setup :: proc(f: ^Fixture, width: f32) {
	f.doc.release = true
	document.apply(&f.doc, {0, 0, NOTES})
	heading := text.font_system(.Semibold, 15)
	f.style = base.Style {
		body_font    = text.font_system(.Regular, 15),
		bold_font    = text.font_system(.Bold, 15),
		heading_font = heading,
		code_font    = text.font_system(.Mono, 15),
		title_font   = heading,
		medium_font  = heading,
		body_size    = 15,
		line_height  = 1.6,
		page_padding = 40,
		text         = {0, 0, 0, 255},
	}
	f.page.pictures = &f.pictures
	begin(&f.page, &f.doc, f.style, width)
	lay_out(&f.page, -1e30, 1e30, 0)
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
GRID :: 7

@(test)
test_the_items_of_release_notes_are_side_by_side :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, 780)
	defer teardown(&f)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	testing.expect_value(t, part.boxes[0].bottom, part.boxes[0].top)
	testing.expect_value(t, part.boxes[2].top, part.boxes[1].bottom)
	box := part.boxes[GRID]
	testing.expect_value(t, box.across, 2)
	grid := &f.page.parts[0]
	for span in box_spans(grid, box, grid.rows[box.row_first].top + 1, box.bottom).decor {
		testing.expect(t, span.first <= span.end && !span.pinned, "a grid has the spans of a table header")
	}
	testing.expect_value(t, box.row_end - box.row_first, 2)
	a, _ := block_frame(&f.page, GRID, 0)
	b, _ := block_frame(&f.page, GRID, 1)
	c, _ := block_frame(&f.page, GRID, 2)
	testing.expect(t, a.exact && b.exact && c.exact)
	testing.expect_value(t, a.y, b.y)
	testing.expect(t, b.x > a.x + a.width && c.y > a.y + a.height)
	testing.expect_value(t, c.x, a.x)

	narrow: Fixture
	setup(&narrow, 480)
	defer teardown(&narrow)
	testing.expect_value(t, check(&narrow.page), "")
	testing.expect_value(t, narrow.page.parts[0].boxes[GRID].across, 1)
}

@(test)
test_a_point_beside_an_item_of_release_notes_is_in_its_column :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, 780)
	defer teardown(&f)
	a, _ := block_frame(&f.page, GRID, 0)
	b, _ := block_frame(&f.page, GRID, 1)
	at, _ := hit_test(&f.page, f32(b.x) + 3, a.y + a.height - 2)
	testing.expect_value(t, at.block, GRID)
	testing.expect_value(t, at.cell, 1)
	at, _ = hit_test(&f.page, f32(a.x) + 3, a.y + a.height - 2)
	testing.expect_value(t, at.cell, 0)

	c, _ := block_frame(&f.page, GRID, 2)
	at, _ = hit_test(&f.page, f32(c.x) + 3, c.y - 1)
	testing.expect_value(t, at.cell, 2)
	at, _ = hit_test(&f.page, f32(a.x) + 3, a.y + a.height + 1)
	testing.expect_value(t, at.cell, 0)
}

@(test)
test_a_picture_in_the_text_of_an_item_is_no_avatar :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, 780)
	defer teardown(&f)
	shipped := 0
	for para in f.page.parts[0].paras {
		shipped += int(para.src != nil && para.release == .Shipped)
	}
	testing.expect_value(t, shipped, 1)
}

@(test)
test_release_notes_with_no_fonts_of_their_own_take_the_one_of_headings :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, 780)
	defer teardown(&f)
	f.style.title_font, f.style.medium_font = nil, nil
	page: Layout
	defer destroy(&page)
	page.pictures = &f.pictures
	begin(&page, &f.doc, f.style, 780)
	lay_out(&page, -1e30, 1e30, 0)
	testing.expect_value(t, page.parts[0].boxes[3].bottom, f.page.parts[0].boxes[3].bottom)
}

@(test)
test_the_pills_of_release_notes_are_links_with_a_gap :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, 780)
	defer teardown(&f)
	part := &f.page.parts[0]
	box := part.boxes[GRID]
	pills: [dynamic]Decor
	defer delete(pills)
	icons := 0
	for d in part.decor[box.decor_first:box.decor_end] {
		if d.kind == .Grid {
			append(&pills, d)
		}
		icons += int(d.kind == .Icon)
	}
	testing.expect_value(t, len(pills), 4)
	testing.expect_value(t, icons, 3)
	testing.expect(t, abs(pills[0].x - f.page.column_x) < 0.01)
	for i in 0 ..< 2 {
		gap := pills[i + 1].x - (pills[i].x + pills[i].w)
		testing.expectf(t, math.abs(gap - RELEASE_PILL_GAP * 15) < 0.6, "the gap is %v", gap)
	}
	for want, i in ([4]string{"u/pull/1", "u/issues/2", "u/releases/tag/v2", "u/pull/4"}) {
		d := pills[i]
		for x in ([2]f32{d.x + 2, d.x + d.w - 2}) {
			link, ok := link_at(&f.page, x, part.top + f64(d.y + d.h / 2))
			testing.expect(t, ok)
			testing.expect_value(t, f.doc.links[link].address, want)
		}
	}
	_, ok := link_at(&f.page, pills[0].x + pills[0].w + 2, part.top + f64(pills[0].y + pills[0].h / 2))
	testing.expect(t, !ok)
}

@(test)
test_an_avatar_of_release_notes_is_a_square_with_a_gap_after_it :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, 780)
	defer teardown(&f)
	picture_set(&f.pictures, "a.png", .Sized, 200, 100)
	pictures_apply(&f.page)
	lay_out(&f.page, -1e30, 1e30, 0)
	part := &f.page.parts[0]
	for para in part.paras {
		if para.src == nil || para.release != .Shipped {
			continue
		}
		_, room, high, radius, known := image_box(&f.page, para.look, document.span_at(para.src, para.base)^)
		testing.expect(t, known)
		testing.expect_value(t, room.width, high)
		testing.expect_value(t, radius, high / 2)
		testing.expect_value(t, avatar_view(200, 100), [4]f32{0.25, 0, 0.5, 1})
		for line, i in part.lines {
			if part.paras[line.para].src == para.src && part.paras[line.para].base == para.base {
				shaped := shaped_line(&f.page, 0, i)
				start := len("\uFFFC")
				gap := text.line_x_for_index(shaped.line, start) - high
				testing.expectf(t, math.abs(gap - 0.7 * para.size) < 0.6, "the gap is %v", gap)
				return
			}
		}
	}
	testing.expect(t, false, "no line of who shipped it")
}
