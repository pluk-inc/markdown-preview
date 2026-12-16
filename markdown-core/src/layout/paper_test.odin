package layout

import "../base"
import "../document"
import "../text"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"

// The height of the printable area of a page of the tests: a Letter page
// with the margins of the app's print style.
@(private = "file")
PAGE :: 712.8

// The full sample of the repository, for the caller to delete. Read when
// the test runs: the build of the core has no folder `samples` beside its
// copy of the source. Not in the working memory: the layout frees it.
@(private = "file")
full_sample :: proc(t: ^testing.T) -> string {
	data, err := os.read_entire_file_from_path(fmt.tprintf("%s/../../../samples/full.md", #directory), context.allocator)
	testing.expect(t, err == nil, "samples/full.md is not there")
	return string(data)
}

@(private = "file")
Fixture :: struct {
	doc:      document.Document,
	style:    base.Style,
	page:     Layout,
	pictures: Pictures,
}

// `paper`: the height of a page, 0 for a view.
@(private = "file")
setup :: proc(f: ^Fixture, source: string, width: f32, paper: f64 = PAGE) {
	f.doc = document.parse(source)
	f.style = base.Style {
		body_font    = text.font_system(.Regular, 12),
		bold_font    = text.font_system(.Bold, 12),
		heading_font = text.font_system(.Semibold, 12),
		code_font    = text.font_system(.Mono, 12),
		body_size    = 12,
		line_height  = 1.6,
		paper        = paper,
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

// The right edge of the widest record of a box.
@(private = "file")
right_of :: proc(part: ^Part, box: Box) -> (right: f32) {
	for d in part.decor[box.decor_first:box.decor_end] {
		right = max(right, d.x + d.w)
	}
	for line in part.lines[box.line_first:box.line_end] {
		right = max(right, line.x + line.line.width)
	}
	return
}

// A paper layout of the full sample has all of its records, and code
// that wraps: no code block is wider than its card or moved sideways,
// and no table goes past the column of text.
@(test)
test_paper_lays_out_all_of_a_document :: proc(t: ^testing.T) {
	source := full_sample(t)
	defer delete(source)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	lay_out_all(&f.page)
	testing.expect_value(t, check(&f.page), "")
	right := f.page.column_x + f.page.column
	for &part, p in f.page.parts {
		testing.expect(t, part.complete)
		for box, slot in part.boxes {
			b := &f.doc.parts[p].blocks[slot]
			testing.expect_value(t, box.code_x, 0)
			if b.kind == .Code {
				testing.expect(t, box.widest <= 0, "code wraps on paper")
			}
			if b.kind == .Table {
				testing.expect(t, right_of(&part, box) <= right + 0.5, "a table stays in the column")
			}
		}
	}
	// It has nothing left to lay out.
	testing.expect(t, !lay_out_all(&f.page))
}

// A table of many wide columns: a view lets it be wider than the column
// and scroll; paper fits it into the column.
@(test)
test_a_wide_table_fits_the_column_on_paper :: proc(t: ^testing.T) {
	// Not working memory, which a layout frees.
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	for row in 0 ..< 3 {
		for _ in 0 ..< 12 {
			strings.write_string(&b, row == 1 ? "|---" : "| a cell with words")
		}
		strings.write_string(&b, "|\n")
	}
	source := strings.to_string(b)
	for paper in ([2]f64{0, PAGE}) {
		f: Fixture
		setup(&f, source, 500, paper)
		lay_out_all(&f.page)
		testing.expect_value(t, check(&f.page), "")
		part := &f.page.parts[0]
		right := right_of(part, part.boxes[0])
		edge := f.page.column_x + f.page.column
		if paper > 0 {
			testing.expect(t, right <= edge + 0.5, "paper: in the column")
		} else {
			testing.expect(t, right > edge + 50, "view: wider than the column")
		}
		teardown(&f)
	}
}

// A code block with a line longer than its card: a view keeps it one
// line; paper wraps it.
@(test)
test_code_wraps_on_paper :: proc(t: ^testing.T) {
	// Not working memory, which a layout frees.
	words := strings.repeat("word ", 80)
	defer delete(words)
	source := strings.concatenate({"```\n", words, "\n```\n"})
	defer delete(source)
	for paper in ([2]f64{0, PAGE}) {
		f: Fixture
		setup(&f, source, 500, paper)
		lay_out_all(&f.page)
		part := &f.page.parts[0]
		lines := part.boxes[0].line_end - part.boxes[0].line_first
		if paper > 0 {
			testing.expect(t, lines > 1)
			testing.expect_value(t, part.boxes[0].widest, -1)
		} else {
			testing.expect_value(t, lines, 1)
		}
		teardown(&f)
	}
}

// A picture higher than a page takes the height of a page, with its
// proportions; on a view it keeps its height.
@(test)
test_a_picture_is_no_higher_than_a_page :: proc(t: ^testing.T) {
	for paper in ([2]f64{0, PAGE}) {
		f: Fixture
		setup(&f, "![tall](tall.png)\n\nAfter\n", 500, paper)
		lay_out_all(&f.page)
		testing.expect(t, pictures_waiting(&f.pictures), "the picture waits for its size")
		picture_set(&f.pictures, "tall.png", .Sized, 300, 3000, 300)
		pictures_apply(&f.page)
		lay_out_all(&f.page)
		testing.expect(t, !pictures_waiting(&f.pictures))
		testing.expect_value(t, check(&f.page), "")
		part := &f.page.parts[0]
		tallest: f32
		for line in part.lines {
			tallest = max(tallest, line.height)
		}
		if paper > 0 {
			testing.expectf(t, tallest <= f32(PAGE) + 0.01, "paper: no higher than a page: %v", tallest)
			testing.expect(t, tallest > f32(PAGE) - 30, "paper: about a page high")
		} else {
			testing.expect(t, tallest > f32(PAGE) * 2)
		}
		teardown(&f)
	}
}

// A picture that failed, with a size from its tag that is higher than a
// page, is no higher than a page either.
@(test)
test_a_failed_picture_is_no_higher_than_a_page :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "<img src=\"missing.png\" width=\"100\" height=\"3000\">\n\nAfter\n", 500, PAGE)
	defer teardown(&f)
	lay_out_all(&f.page)
	picture_set(&f.pictures, "missing.png", .Failed, 0, 0, 0)
	pictures_apply(&f.page)
	lay_out_all(&f.page)
	testing.expect(t, !pictures_waiting(&f.pictures))
	tallest: f32
	for line in f.page.parts[0].lines {
		tallest = max(tallest, line.height)
	}
	testing.expectf(t, tallest <= f32(PAGE) + 0.01, "no higher than a page: %v", tallest)
	testing.expect(t, tallest > f32(PAGE) - 30, "about a page high")
}

// A figure is no higher than a page on paper.
@(test)
test_a_figure_is_no_higher_than_a_page :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Text\n", 500, 300)
	defer teardown(&f)
	testing.expect_value(t, figure_most(&f.page), 300)
	f.page.style.paper = 300.5
	testing.expect_value(t, figure_most(&f.page), 300)
}

// An alert that is closed in the source shows open on paper: paper has no
// way to open it.
@(test)
test_a_closed_alert_shows_open_on_paper :: proc(t: ^testing.T) {
	source := "> [!faq]- Why?\n> Because.\n>\n> More.\n\nAfter\n"
	for paper in ([2]f64{0, PAGE}) {
		f: Fixture
		setup(&f, source, 500, paper)
		lay_out_all(&f.page)
		body := f.page.parts[0].boxes[1]
		testing.expect_value(t, body.bottom > body.top, paper > 0)
		teardown(&f)
	}
	// The same layout back on a view: closed again.
	f: Fixture
	setup(&f, source, 500, PAGE)
	defer teardown(&f)
	lay_out_all(&f.page)
	view := f.page.style
	view.paper = 0
	begin(&f.page, &f.doc, view, 500)
	lay_out_all(&f.page)
	body := f.page.parts[0].boxes[1]
	testing.expect(t, body.bottom <= body.top, "closed on the view")
}
