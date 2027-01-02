package layout

import "../base"
import "../document"
import "../text"
import "core:fmt"
import "core:math"
import "core:math/rand"
import "core:os"
import "core:strings"
import "core:testing"
import "core:unicode/utf8"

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
setup :: proc(f: ^Fixture, source: string, width: f32, paper: f64 = PAGE, scrolls := false) {
	f.doc = document.parse(source)
	f.style = base.Style {
		body_font    = text.font_system(.Regular, 12),
		bold_font    = text.font_system(.Bold, 12),
		heading_font = text.font_system(.Semibold, 12),
		code_font    = text.font_system(.Mono, 12),
		body_size    = 12,
		line_height  = 1.6,
		paper        = paper,
		paper_scrolls = scrolls,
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

// The right edge of the widest record of a box. The text of a table
// that paper makes smaller is that much narrower (`paper_table`).
@(private = "file")
right_of :: proc(part: ^Part, box: Box) -> (right: f32) {
	for d in part.decor[box.decor_first:box.decor_end] {
		right = max(right, d.x + d.w)
	}
	for line in part.lines[box.line_first:box.line_end] {
		right = max(right, line.x + line.line.width * box_scale(box))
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

@(test)
test_wide_blocks_move_on_paper_that_scrolls :: proc(t: ^testing.T) {
	row := strings.repeat("| a cell with words ", 12)
	defer delete(row)
	rule := strings.repeat("|---", 12)
	defer delete(rule)
	words := strings.repeat("word ", 80)
	defer delete(words)
	source := strings.concatenate({row, "|\n", rule, "|\n", row, "|\n\n> ", row, "|\n> ", rule, "|\n> ", row, "|\n\n1. ```\n   ", words, "\n   ```\n"})
	defer delete(source)
	f: Fixture
	setup(&f, source, 500, PAGE, true)
	defer teardown(&f)
	lay_out_all(&f.page)
	testing.expect_value(t, check(&f.page), "")
	found: [4]Code_Block
	count := code_blocks_between(&f.page, 0, 1e6, found[:])
	testing.expect_value(t, count, 2)
	lefts :: proc(ops: []Paper_Op, in_card := false) -> (least, most: f32, clipped: int) {
		least, most = 1e6, -1e6
		for op in ops {
			if o, is_text := op.(Paper_Text); is_text && (!in_card || o.sides != {}) {
				least, most = min(least, o.x), max(most, o.x + o.line.width)
				clipped += o.sides != {} ? 1 : 0
			}
		}
		return
	}
	for wide, n in found[:count] {
		testing.expect(t, wide.most_x > 100)
		before: [2]f32
		for moved in ([2]f32{0, 90}) {
			testing.expect_value(t, code_scroll_to(&f.page, wide.key, moved), moved > 0)
			ops := make([dynamic]Paper_Op, context.temp_allocator)
			left, drawn := paper_wide_ops(&f.page, wide.key, 0, wide.height, &ops)
			testing.expect(t, drawn)
			least, most, clipped := lefts(ops[:])
			least, most = least - left, most - left
			testing.expect(t, least >= 0 && most <= wide.width + wide.most_x)
			testing.expect_value(t, clipped, 0)
			if moved > 0 {
				testing.expect(t, abs(least - before[0]) < 0.01 && abs(most - before[1]) < 0.01)
			}
			before = {least, most}
			clear(&ops)
			paper_page_ops(&f.page, wide.top, wide.top + f64(wide.height), &ops)
			page_least, _, page_clipped := lefts(ops[:], n == 1)
			testing.expect(t, abs(page_least - (wide.left + least - moved)) < 0.01)
			testing.expect_value(t, page_clipped, n == 1 ? 1 : 0)
		}
	}
	ops := make([dynamic]Paper_Op, context.temp_allocator)
	_, drawn := paper_wide_ops(&f.page, {0, 1}, 0, 100, &ops)
	testing.expect(t, !drawn)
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

// A formula higher than a page is drawn smaller on paper, so its line is
// no higher than a page; on a view it keeps its size.
@(test)
test_a_formula_is_no_higher_than_a_page :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "$$\\begin{matrix}")
	for _ in 0 ..< 60 {
		strings.write_string(&b, "a \\\\ ")
	}
	strings.write_string(&b, "a\\end{matrix}$$\n")
	for paper in ([2]f64{0, PAGE}) {
		f: Fixture
		setup(&f, strings.to_string(b), 500, paper)
		lay_out_all(&f.page)
		tallest: f32
		for line in f.page.parts[0].lines {
			tallest = max(tallest, line.height)
		}
		if paper > 0 {
			testing.expectf(t, tallest <= f32(PAGE) + 0.01, "paper: no higher than a page: %v", tallest)
		} else {
			testing.expectf(t, tallest > f32(PAGE), "view: higher than a page: %v", tallest)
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
		style := f.page.style
		style.paper_scrolls = true
		begin(&f.page, &f.doc, style, 500)
		lay_out_all(&f.page)
		body = f.page.parts[0].boxes[1]
		testing.expect(t, body.bottom <= body.top, "closed where the reader can open it")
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

// Each line, row of a table, and drawing of a figure is wholly on one
// page; the pages go down the page with no overlap, from the top of the
// page, each at most a page high; what is between two pages has nothing
// drawn; and no page but the last ends with a heading after text.
@(private = "file")
expect_pages :: proc(t: ^testing.T, l: ^Layout, pages: []Paper_Page, loc := #caller_location) {
	page := l.style.paper
	if !testing.expect(t, len(pages) > 0, "no page", loc = loc) {
		return
	}
	testing.expect_value(t, pages[0].top, l.origin, loc)
	// The last page can end before the end of the page: the empty space
	// below the last record is on no page.
	testing.expect(t, pages[len(pages) - 1].bottom <= l.origin + l.content_height, loc = loc)
	// An empty document is one empty page.
	if l.content_height == 0 {
		testing.expect_value(t, len(pages), 1, loc = loc)
		return
	}
	for p, i in pages {
		testing.expectf(t, p.bottom > p.top && p.bottom - p.top <= page + 1e-6, "page %v: %v", i, p, loc = loc)
		if i > 0 {
			testing.expectf(t, p.top >= pages[i - 1].bottom, "page %v overlaps the one before", i, loc = loc)
		}
	}
	// The page that a range is on, or -1 when it is on none or on two.
	// The edges of records are sums of 32-bit numbers: a line can end a
	// little after the next one starts.
	on_page :: proc(pages: []Paper_Page, top, bottom: f64) -> int {
		for p, i in pages {
			if top >= p.top - 0.01 && bottom <= p.bottom + 0.01 {
				return i
			}
		}
		return -1
	}
	// Starts on a page, and ends inside its paper.
	on_sheet :: proc(pages: []Paper_Page, top, bottom, page: f64) -> bool {
		for p in pages {
			if top >= p.top - 0.01 && top < p.bottom && bottom <= p.top + page + 0.01 {
				return true
			}
		}
		return false
	}
	// In the room between two pages.
	between :: proc(pages: []Paper_Page, top, bottom: f64) -> bool {
		for i in 1 ..< len(pages) {
			if pages[i].top > pages[i - 1].bottom && top < pages[i].top && bottom > pages[i - 1].bottom {
				return true
			}
		}
		return false
	}
	// Of each page: its last block is a heading, and it has a block that
	// is not a heading (above the last one: with only headings, the cut
	// cannot go above them).
	for line in l.panel.lines {
		top := l.origin + f64(line.top)
		testing.expectf(t, on_page(pages, top, top + f64(panel_line_height(l, line))) >= 0, "a line of the panel at %v is cut", top, loc = loc)
	}
	task := f64(task_box_size(l.m))
	for &part in l.parts {
		for box in part.tasks {
			top := math.round(part.top + f64(box.y))
			testing.expectf(t, on_page(pages, top, top + task) >= 0, "a check box at %v is on no page", top, loc = loc)
		}
	}
	last_heading := make([]bool, len(pages), context.temp_allocator)
	has_text := make([]bool, len(pages), context.temp_allocator)
	for &part, p in l.parts {
		for d in part.decor {
			top := part.top + f64(d.y)
			if d.kind == .Picture {
				testing.expectf(t, on_page(pages, top, top + f64(d.h)) >= 0, "a figure at %v is cut", top, loc = loc)
			}
			testing.expectf(t, d.h <= 0 || !between(pages, top, top + f64(d.h)), "a record at %v is on no page", top, loc = loc)
		}
		for box, slot in part.boxes {
			tall := false
			for row in box.row_first ..< box.row_end {
				// A row higher than a page is cut between its lines.
				top, bottom := part.rows[row].top, row_edge(part.rows, part.decor, box, int(row) + 1).top
				tall ||= f64(bottom - top) > page
				testing.expectf(t, f64(bottom - top) > page || on_page(pages, part.top + f64(top), part.top + f64(bottom)) >= 0, "a row at %v is cut", part.top + f64(top), loc = loc)
			}
			for line in part.lines[box.line_first:box.line_end] {
				// In a row higher than a page whose cells' lines overlap,
				// a line can cross a cut: it ends inside the paper of the
				// page where it starts.
				top := part.top + f64(line.top)
				bottom := top + f64(line.height)
				whole := on_page(pages, top, bottom) >= 0 || (tall && on_sheet(pages, top, bottom, page))
				testing.expectf(t, whole, "a line at %v is cut", top, loc = loc)
			}
			heading := l.doc.parts[p].blocks[slot].kind == .Heading
			for line, i in part.lines[box.line_first:box.line_end] {
				if at := on_page(pages, part.top + f64(line.top), part.top + f64(line.top + line.height)); at >= 0 {
					if i == 0 {
						last_heading[at] = heading
					}
					has_text[at] |= !heading
				}
			}
		}
	}
	for heading, i in last_heading[:len(pages) - 1] {
		testing.expectf(t, !heading || !has_text[i], "page %v ends with a heading: %v", i, pages[i], loc = loc)
	}
}

@(test)
test_the_full_sample_breaks_into_pages :: proc(t: ^testing.T) {
	source := full_sample(t)
	defer delete(source)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	lay_out_all(&f.page)
	pages := paper_pages(&f.page, context.temp_allocator)
	testing.expect(t, len(pages) > 3)
	expect_pages(t, &f.page, pages)
}

// A cell higher than a page: its row goes on over pages, cut between
// its lines.
@(test)
test_a_row_higher_than_a_page_is_cut_between_lines :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "Before\n\n| a | b |\n|---|---|\n| x | ")
	for _ in 0 ..< 80 {
		strings.write_string(&b, "line<br>")
	}
	strings.write_string(&b, " |\n\nAfter\n")
	f: Fixture
	setup(&f, strings.to_string(b), 500)
	defer teardown(&f)
	lay_out_all(&f.page)
	pages := paper_pages(&f.page, context.temp_allocator)
	testing.expect(t, len(pages) > 2)
	expect_pages(t, &f.page, pages)
}

// A row higher than a page whose cells have their lines at other heights
// (a formula makes the first line of one cell higher): the lines of the
// two cells overlap all down the row, and there is no place between
// lines for a cut. Each line is still drawn, on one page.
@(test)
test_a_row_of_offset_lines_draws_each_line :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "| a | b |\n|---|---|\n| $\\dfrac{\\dfrac{1}{2}}{3}$ ")
	for _ in 0 ..< 80 {
		strings.write_string(&b, "line<br>")
	}
	strings.write_string(&b, " | ")
	for _ in 0 ..< 80 {
		strings.write_string(&b, "line<br>")
	}
	strings.write_string(&b, " |\n")
	f: Fixture
	setup(&f, strings.to_string(b), 500)
	defer teardown(&f)
	f.page.style.paper = PAGE
	lay_out_all(&f.page)
	pages := paper_pages(&f.page, context.temp_allocator)
	testing.expect(t, len(pages) > 2)
	lines := 0
	for &part in f.page.parts {
		lines += len(part.lines)
	}
	drawn := 0
	for page in pages {
		ops := make([dynamic]Paper_Op, context.temp_allocator)
		paper_page_ops(&f.page, page.top, page.bottom, &ops)
		for op in ops {
			if _, is_text := op.(Paper_Text); is_text {
				drawn += 1
			}
		}
	}
	testing.expect_value(t, drawn, lines)
	expect_pages(t, &f.page, pages)
}

// A value of front matter higher than a page: its row goes on over
// pages, cut between its lines. And empty tasks, each check box whole on
// a page.
@(test)
test_a_panel_row_and_empty_tasks_break_into_pages :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "---\nsummary: ")
	for _ in 0 ..< 1500 {
		strings.write_string(&b, "word ")
	}
	strings.write_string(&b, "\n---\n\n")
	for _ in 0 ..< 120 {
		strings.write_string(&b, "- [ ] \n")
	}
	f: Fixture
	setup(&f, strings.to_string(b), 500)
	defer teardown(&f)
	lay_out_all(&f.page)
	pages := paper_pages(&f.page, context.temp_allocator)
	testing.expect(t, len(f.page.panel.lines) > 40, "the value wraps")
	testing.expect(t, len(f.page.parts[0].tasks) > 0, "the tasks have boxes")
	testing.expect(t, len(pages) > 3)
	expect_pages(t, &f.page, pages)
}

// A page of almost no height: the cut still goes down the document.
@(test)
test_a_tiny_page_ends :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "One\n\nTwo\n", 500)
	defer teardown(&f)
	f.page.style.paper = 1e-20
	lay_out_all(&f.page)
	pages := paper_pages(&f.page, context.temp_allocator)
	testing.expect(t, len(pages) > 1)
	testing.expect(t, len(pages) <= int(f.page.content_height) + 1)
}

// A table of 70 rows goes on over pages, and each row is whole.
@(test)
test_a_long_table_goes_over_pages :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "Before\n\n| a | b |\n|---|---|\n")
	for row in 0 ..< 70 {
		strings.write_string(&b, row % 7 == 0 ? "| a cell | with words that wrap over two lines or more in a narrow column of a narrow table |\n" : "| x | y |\n")
	}
	strings.write_string(&b, "\nAfter\n")
	f: Fixture
	setup(&f, strings.to_string(b), 300, 400)
	defer teardown(&f)
	lay_out_all(&f.page)
	pages := paper_pages(&f.page, context.temp_allocator)
	testing.expect(t, len(pages) >= 3)
	expect_pages(t, &f.page, pages)
	// The cuts in the table are at its rows: pages are full, and do not
	// skip the table to the next page.
	testing.expect(t, pages[0].bottom - pages[0].top > 300)
}

// A heading near the bottom of a page goes to the next page, with the
// text after it.
@(test)
test_a_heading_goes_with_what_follows_it :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	for i in 0 ..< 40 {
		strings.write_string(&b, i % 5 == 4 ? "## A heading\n\n" : "A paragraph of some words, which is one line.\n\n")
	}
	f: Fixture
	setup(&f, strings.to_string(b), 500, 200)
	defer teardown(&f)
	lay_out_all(&f.page)
	expect_pages(t, &f.page, paper_pages(&f.page, context.temp_allocator))
}

// Documents of random blocks, at random page heights.
@(test)
test_random_documents_break_into_pages :: proc(t: ^testing.T) {
	pieces := [?]string {
		"# Heading\n\n",
		"### Small heading\n\n",
		"A short paragraph.\n\n",
		"A paragraph of many words that goes over more than one line in the column of the page, and then over one more line too, with **bold** and `code`.\n\n",
		"```\nlet a = 1\nlet b = 2\nlet c = 3\n```\n\n",
		"- one\n- two\n  - nested\n- three\n\n",
		"> A quote of words\n> over lines.\n\n",
		"> [!NOTE]\n> An alert.\n\n",
		"| a | b |\n|---|---|\n| 1 | 2 |\n| 3 | 4 |\n| 5 | 6 |\n\n",
		"---\n\n",
	}
	for _ in 0 ..< 40 {
		b := strings.builder_make()
		for _ in 0 ..< 10 + rand.int_max(60) {
			strings.write_string(&b, pieces[rand.int_max(len(pieces))])
		}
		f: Fixture
		setup(&f, strings.to_string(b), 300 + f32(rand.int_max(400)), 80 + f64(rand.int_max(600)))
		lay_out_all(&f.page)
		pages := paper_pages(&f.page, context.temp_allocator)
		expect_pages(t, &f.page, pages)
		teardown(&f)
		strings.builder_destroy(&b)
		free_all(context.temp_allocator)
	}
}

// An alert is one card on paper: the pieces of its title and of its
// body are one fill, with its four round corners, and it comes before the
// text that is on it.
@(test)
test_alert_is_one_card_on_paper :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "> [!WARNING]\n> An alert with a title and a body.\n", 504)
	defer teardown(&f)
	f.page.style.paper = PAGE
	lay_out_all(&f.page)
	ops := make([dynamic]Paper_Op, context.temp_allocator)
	paper_page_ops(&f.page, 0, PAGE, &ops)
	cards, text_seen := 0, false
	for op in ops {
		#partial switch o in op {
		case Paper_Text:
			text_seen = true
		case Paper_Fill:
			if o.w == 504 {
				cards += 1
				testing.expect(t, !text_seen, "a card after the text")
				testing.expect_value(t, o.corners, bit_set[Corner;u8]{.Top_Left, .Top_Right, .Bottom_Left, .Bottom_Right})
			}
		}
	}
	testing.expect_value(t, cards, 1)
	testing.expect(t, text_seen)
}

// The same formula with an error in a heading and in the text: two sizes
// of its error line, and the first one's fonts are still there when the
// page is drawn.
@(test)
test_a_formula_error_at_two_sizes_keeps_its_fonts_on_paper :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "# Head $\\nothing$\n\nText $\\nothing$\n", 504)
	defer teardown(&f)
	f.page.style.paper = PAGE
	lay_out_all(&f.page)
	ops := make([dynamic]Paper_Op, context.temp_allocator)
	paper_page_ops(&f.page, 0, PAGE, &ops)
	sizes := 0
	last: base.Font
	for op in ops {
		glyph, is_glyph := op.(Paper_Glyph)
		if !is_glyph || glyph.color != FORMULA_ERROR {
			continue
		}
		if glyph.font != last {
			sizes += 1
			last = glyph.font
		}
		kept := false
		for run in f.page.formulas.paper {
			kept ||= run.font == glyph.font
		}
		testing.expect(t, kept, "a font of an error is not kept for the page")
	}
	testing.expect(t, sizes >= 2, "the two errors have one font")
}

// A link on paper has the rectangle of its text, as a point of the view
// finds it (`link_at`), and a link in two spans (a bold word in it) one.
@(test)
test_a_link_on_paper_has_the_rectangle_of_its_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Text with [a **bold** link](https://example.com/a) and [two][r] here.\n\n[r]: other.md#part\n", 504)
	defer teardown(&f)
	f.page.style.paper = PAGE
	lay_out_all(&f.page)
	ops := make([dynamic]Paper_Op, context.temp_allocator)
	paper_page_ops(&f.page, 0, PAGE, &ops)
	links := make([dynamic]Paper_Link, context.temp_allocator)
	for op in ops {
		if link, ok := op.(Paper_Link); ok {
			append(&links, link)
		}
	}
	if !testing.expect_value(t, len(links), 2) {
		return
	}
	for name, n in ([]string{"a bold link", "two"}) {
		link := links[n]
		testing.expect_value(t, link.link, n)
		// The page of paper starts at the top of the layout.
		found, on := link_at(&f.page, link.x + link.w / 2, f64(link.y + link.h / 2))
		testing.expect(t, on && found == n, "the middle of the rectangle is not on its link")
		_, before := link_at(&f.page, link.x - 6, f64(link.y + link.h / 2))
		_, after := link_at(&f.page, link.x + link.w + 6, f64(link.y + link.h / 2))
		testing.expect(t, !before && !after, "the rectangle is not as wide as the text of its link")
	}
}

// A link with text of the other direction in it has all of its text in
// its rectangles: the edges of the ends of a range leave out the part of
// the other direction.
@(test)
test_a_link_of_two_directions_has_all_of_its_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Start [abc \u05e9\u05dc\u05d5\u05dd \u05e2\u05d5\u05dc\u05dd](https://example.com) end\n", 504)
	defer teardown(&f)
	f.page.style.paper = PAGE
	lay_out_all(&f.page)
	ops := make([dynamic]Paper_Op, context.temp_allocator)
	paper_page_ops(&f.page, 0, PAGE, &ops)
	links := make([dynamic]Paper_Link, context.temp_allocator)
	for op in ops {
		if link, ok := op.(Paper_Link); ok {
			append(&links, link)
		}
	}
	b := document.block_at(&f.doc, 0)
	p, slot := document.locate(&f.doc, 0)
	part := &f.page.parts[p]
	line := shaped_line(&f.page, p, part.boxes[slot].line_first)^
	bytes := b.text.bytes[:]
	checked := 0
	for at := line.line.start; at < line.line.end; {
		_, size := utf8.decode_rune(bytes[at:])
		lo, hi := text.line_char_edges(line.line, at, at + size)
		middle := line.x + (lo + hi) / 2
		if .Link in document.span_at(&b.text, at).style && bytes[at] != ' ' {
			inside := false
			for link in links {
				inside ||= middle >= link.x && middle <= link.x + link.w
			}
			testing.expectf(t, inside, "the character at byte %d is in no rectangle of the link", at)
			checked += 1
		}
		at += size
	}
	testing.expect(t, checked == 11, "the link does not have its 11 letters")
}

// The tops of all of the headings in one walk are the tops that each
// heading has on its own.
@(test)
test_the_tops_of_all_headings_are_the_top_of_each :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "# One\n\nText.\n\n## Two\n\n- list\n\n### Three\n\nMore text.\n\n## Four\n", 504)
	defer teardown(&f)
	f.page.style.paper = PAGE
	lay_out_all(&f.page)
	tops: [8]f64
	count, _ := heading_tops(&f.page, tops[:])
	if !testing.expect_value(t, count, 4) {
		return
	}
	for n in 0 ..< count {
		top, _, ok := heading_top(&f.page, n)
		testing.expect(t, ok && top == tops[n], "a heading has another top in the walk of all of them")
	}
	short: [2]f64
	all, _ := heading_tops(&f.page, short[:])
	testing.expect_value(t, all, 4)
	testing.expect_value(t, short[1], tops[1])

	folded: Fixture
	setup(&folded, "# One\n\n> [!faq]- Why?\n> ## Two\n\n## Three\n", 504, PAGE, true)
	defer teardown(&folded)
	lay_out_all(&folded.page)
	height := folded.page.content_height
	count, _ = heading_tops(&folded.page, tops[:])
	testing.expect_value(t, count, 3)
	testing.expect(t, tops[0] < tops[1] && tops[1] < tops[2], "in their order")
	testing.expect_value(t, folded.page.content_height, height)
	heading_top(&folded.page, 1)
	testing.expect(t, folded.page.content_height > height, "the alert was not closed")
}

// Paper has the room of the page between the panel of front matter and
// the first block, as the screen has it: the paper's margin is the room
// above the panel only.
@(test)
test_paper_has_the_room_below_the_panel_of_the_screen :: proc(t: ^testing.T) {
	source := "---\ntitle: A\n---\n\n# Heading\n\nText.\n"
	// The page with the padding of the screen's page, on paper or not.
	lay_out :: proc(f: ^Fixture, paper: f64) -> (above, below: f64) {
		style := f.style
		style.page_padding = 40
		style.paper = paper
		begin(&f.page, &f.doc, style, f.page.width)
		lay_out_all(&f.page)
		card := f.page.panel.decor[0]
		part := &f.page.parts[0]
		first := part.top + f64(part.boxes[0].top)
		return f64(card.y), first - f64(card.y + card.h)
	}
	screen: Fixture
	setup(&screen, source, 584)
	defer teardown(&screen)
	paper: Fixture
	setup(&paper, source, 504)
	defer teardown(&paper)
	screen_above, screen_below := lay_out(&screen, 0)
	paper_above, paper_below := lay_out(&paper, PAGE)
	testing.expect(t, screen_above > 0 && screen_below > 0, "the screen has no room around the panel")
	testing.expect_value(t, paper_below, screen_below)
	testing.expect_value(t, paper_above, 0)
	// The column of the paper is all of its width; the screen's is the
	// page but its padding.
	testing.expect_value(t, paper.page.column, 504)
	testing.expect_value(t, screen.page.column, 504)
}

// A picture in a link (a badge) is a link on paper, as wide as the
// picture.
@(test)
test_a_picture_in_a_link_is_a_link_on_paper :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Badge [![build](b.svg)](https://example.com) here.\n", 504)
	defer teardown(&f)
	lay_out_all(&f.page)
	ops := make([dynamic]Paper_Op, context.temp_allocator)
	paper_page_ops(&f.page, 0, PAGE, &ops)
	links := make([dynamic]Paper_Link, context.temp_allocator)
	picture: Maybe(Paper_Fill)
	for op in ops {
		#partial switch o in op {
		case Paper_Link:
			append(&links, o)
		case Paper_Fill:
			if o.in_line && o.w > 0 {
				picture = o
			}
		case Paper_Image:
			picture = Paper_Fill{x = o.x, y = o.y, w = o.w, h = o.h}
		}
	}
	if !testing.expect_value(t, len(links), 1) {
		return
	}
	box, ok := picture.?
	testing.expect(t, ok, "the picture has no place on paper")
	testing.expect_value(t, links[0].link, 0)
	testing.expect(t, abs(links[0].x - box.x) < 0.5 && abs(links[0].w - box.w) < 0.5, "the link is not as wide as its picture")
}

// The bar of a fraction and the sign of a root belong to their line: they
// are drawn with its text, not cut at the cut of the page.
@(test)
test_the_shapes_of_a_formula_go_with_its_line :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Text $\\frac{1}{2} + \\sqrt{3}$ text\n", 504)
	defer teardown(&f)
	f.page.style.paper = PAGE
	lay_out_all(&f.page)
	ops := make([dynamic]Paper_Op, context.temp_allocator)
	paper_page_ops(&f.page, 0, PAGE, &ops)
	parts := 0
	for op in ops {
		#partial switch o in op {
		case Paper_Fill:
			testing.expect(t, o.in_line, "a fill of the paragraph is not of its line")
			parts += 1
		case Paper_Shape:
			testing.expect(t, o.in_line, "a shape of the paragraph is not of its line")
			parts += 1
		}
	}
	testing.expect(t, parts > 0, "the formula has no bar and no sign")
}

// An alert in an alert: each is one card, the outer one first.
@(test)
test_nested_alerts_are_two_cards_on_paper :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "> [!NOTE]\n> Outer text.\n>\n> > [!WARNING]\n> > Inner text.\n>\n> More outer text.\n", 504)
	defer teardown(&f)
	f.page.style.paper = PAGE
	lay_out_all(&f.page)
	ops := make([dynamic]Paper_Op, context.temp_allocator)
	paper_page_ops(&f.page, 0, PAGE, &ops)
	ALL :: bit_set[Corner;u8]{.Top_Left, .Top_Right, .Bottom_Left, .Bottom_Right}
	widths := make([dynamic]f32, context.temp_allocator)
	for op in ops {
		if fill, ok := op.(Paper_Fill); ok && fill.corners == ALL {
			append(&widths, fill.w)
		}
	}
	testing.expect_value(t, len(widths), 2)
	if len(widths) == 2 {
		testing.expect(t, widths[0] > widths[1], "the outer card is not first")
	}
}

// A page draws no record of the next page: the records of each page are
// inside it, but for the line out of their edge, and no record is drawn on
// two pages unless the cut goes through it.
@(test)
test_a_page_draws_only_its_own_records :: proc(t: ^testing.T) {
	source := full_sample(t)
	defer delete(source)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	f.page.style.paper = PAGE
	lay_out_all(&f.page)
	pages := paper_pages(&f.page, context.temp_allocator)
	for page in pages {
		ops := make([dynamic]Paper_Op, context.temp_allocator)
		paper_page_ops(&f.page, page.top, page.bottom, &ops)
		height := f32(page.bottom - page.top)
		for op in ops {
			#partial switch o in op {
			case Paper_Fill:
				testing.expectf(t, o.y < height && o.y + o.h > 0, "a fill of another page: %v on a page of %v", o, height)
			case Paper_Text:
				testing.expectf(t, o.baseline > 0 && o.baseline < height + 1, "a line of another page at %v on a page of %v", o.baseline, height)
			}
		}
		for &part in f.page.parts {
			for first := 0; first < len(part.lines); {
				end := first + 1
				for end < len(part.lines) && part.lines[end].para == part.lines[first].para {
					end += 1
				}
				last := part.lines[end - 1]
				on := part.top + f64(last.top + last.height) > page.top - OVERHANG && part.top + f64(part.lines[first].top) < page.bottom + OVERHANG
				testing.expect(t, on || !text.line_shaped(part.lines[first].line), "the shaped text of another page stays")
				first = end
			}
		}
	}
}

// A table of many columns whose words do not fit in the column of
// paper at their least widths: paper makes all of it smaller, as one
// piece, and breaks no word. The text before and after it keeps its
// size, and the text after it comes right below its smaller frame.
@(test)
test_a_dense_table_is_smaller_on_paper :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "Before the table.\n\n")
	for row in 0 ..< 4 {
		for column in 0 ..< 30 {
			if row == 1 {
				strings.write_string(&b, "|---")
			} else {
				fmt.sbprintf(&b, "| cell%02d", column)
			}
		}
		strings.write_string(&b, "|\n")
	}
	strings.write_string(&b, "\nAfter the table.\n")
	f: Fixture
	setup(&f, strings.to_string(b), 500)
	defer teardown(&f)
	lay_out_all(&f.page)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	before, table, after := part.boxes[0], part.boxes[1], part.boxes[2]
	testing.expect(t, table.scale > 0 && table.scale < 1, "the table is smaller")
	edge := f.page.column_x + f.page.column
	testing.expect(t, right_of(part, table) <= edge + 0.5, "in the column")
	// Each cell is one word on one line: 30 columns of 3 rows.
	testing.expect_value(t, table.line_end - table.line_first, 90)
	// The frame ends at the bottom of the box (above its empty line), and
	// the text after it starts below that, with the size of the text
	// before.
	frame := part.decor[table.decor_first + FRAME_AROUND]
	testing.expect(t, abs(frame.y + frame.h - (table.top + text_height(&f.page, 1, table))) < 1, "the box ends with its frame")
	testing.expect(t, after.top >= table.bottom)
	testing.expect_value(t, part.lines[after.line_first].height, part.lines[before.line_first].height)
	// Its text is drawn smaller, by the scale of the table.
	ops := make([dynamic]Paper_Op, context.temp_allocator)
	paper_page_ops(&f.page, f.page.origin, f.page.origin + f64(f.page.content_height), &ops)
	scaled, plain := 0, 0
	for op in ops {
		if o, is_text := op.(Paper_Text); is_text {
			if o.scale == table.scale {
				scaled += 1
			} else if o.scale == 0 {
				plain += 1
			}
		}
	}
	testing.expect_value(t, scaled, 90)
	testing.expect_value(t, plain, 2)

	for line in table.line_end - 30 ..< table.line_end {
		para := &part.paras[part.lines[line].para]
		b := &f.page.doc.parts[0].blocks[1]
		at := document.Address{block = f.page.doc.starts[0] + 1, cell = document.cell_of(b, para.src), byte = para.base + 4}
		rects := make([dynamic]Page_Rect, context.temp_allocator)
		range_rects(&f.page, at.block, at.cell, at.byte, at.byte + 2, &rects)
		testing.expect_value(t, len(rects), 1)
		if len(rects) != 1 {
			continue
		}
		shaped := shaped_line(&f.page, 0, line)
		testing.expect(t, rects[0].x + rects[0].width <= f64(shaped.x + shaped.line.width * table.scale) + 0.5, "the range is in its text")
		x, _, _, _, found := caret_place(&f.page, at)
		testing.expect(t, found && abs(f64(x) - rects[0].x) < 0.01, "the caret is at the start of the range")
		hit, ok := hit_test(&f.page, f32(rects[0].x) + 0.1, rects[0].y + rects[0].height / 2)
		testing.expect(t, ok && hit == at, "a point there is at the start of the range")
	}
}

// A table with a word wider than all of the column (an address): the
// word breaks in its cell, and the table keeps the size of its text.
@(test)
test_a_table_with_a_long_word_keeps_its_size_on_paper :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "| Name | Address |\n|---|---|\n| Home | https://")
	for _ in 0 ..< 20 {
		strings.write_string(&b, "averyveryverylongpathname/")
	}
	strings.write_string(&b, " |\n")
	f: Fixture
	setup(&f, strings.to_string(b), 500)
	defer teardown(&f)
	lay_out_all(&f.page)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	table := part.boxes[0]
	testing.expect_value(t, table.scale, 0)
	testing.expect(t, right_of(part, table) <= f.page.column_x + f.page.column + 0.5, "in the column")
	// Two cells of one line, and the address on more lines.
	testing.expect(t, table.line_end - table.line_first > 4, "the word breaks")
}

// A dense table of many rows, measured with no shaping: its pages are cut
// between its smaller rows, and each line of its cells is drawn on one
// page only, smaller.
@(test)
test_a_dense_table_goes_over_pages :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "Before\n\n")
	for row in 0 ..< 302 {
		for column in 0 ..< 20 {
			if row == 1 {
				strings.write_string(&b, "|---")
			} else {
				fmt.sbprintf(&b, "| value%02d", column)
			}
		}
		strings.write_string(&b, "|\n")
	}
	strings.write_string(&b, "\nAfter\n")
	f: Fixture
	setup(&f, strings.to_string(b), 500, 400)
	defer teardown(&f)
	lay_out_all(&f.page)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	table := part.boxes[1]
	testing.expect(t, table.scale > 0 && table.scale < 1, "the table is smaller")
	testing.expect_value(t, table.line_end - table.line_first, 301 * 20)
	pages := paper_pages(&f.page, context.temp_allocator)
	testing.expect(t, len(pages) >= 3)
	expect_pages(t, &f.page, pages)
	drawn := 0
	for page in pages {
		ops := make([dynamic]Paper_Op, context.temp_allocator)
		paper_page_ops(&f.page, page.top, page.bottom, &ops)
		for op in ops {
			if o, is_text := op.(Paper_Text); is_text && o.scale == table.scale {
				drawn += 1
			}
		}
	}
	testing.expect_value(t, drawn, 301 * 20)
}

// A table with a picture wider than the paper: the picture is no wider
// than its cell, and the line of the picture is as high as the picture
// at that width.
@(test)
test_a_wide_picture_in_a_table_fits_its_cell_on_paper :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "| Name | Picture |\n|---|---|\n| a | ![wide](wide.png) |\n", 500)
	defer teardown(&f)
	lay_out_all(&f.page)
	picture_set(&f.pictures, "wide.png", .Sized, 10000, 100, 10000)
	pictures_apply(&f.page)
	lay_out_all(&f.page)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	table := part.boxes[0]
	testing.expect(t, right_of(part, table) <= f.page.column_x + f.page.column + 0.5, "in the column")
	for line in part.lines[table.line_first:table.line_end] {
		testing.expectf(t, line.height < 40, "a line no higher than the picture at its width: %v", line.height)
	}
	ops := make([dynamic]Paper_Op, context.temp_allocator)
	paper_page_ops(&f.page, f.page.origin, f.page.origin + f64(f.page.content_height), &ops)
	for op in ops {
		if o, is_image := op.(Paper_Image); is_image {
			testing.expect(t, o.x + o.w <= f.page.column_x + f.page.column + 0.5, "the picture is in its cell")
		}
	}
}
