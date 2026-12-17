package layout

import "../base"
import "../document"
import "../text"
import "core:fmt"
import "core:strings"
import "core:testing"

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

// Sections of a heading, a paragraph that wraps, a list, a table, and
// code: a document of many parts. The paragraphs are of wide letters,
// so a part that is laid out is much higher than its estimate, which
// takes a letter as half of its size.
@(private = "file")
sections :: proc(count: int) -> string {
	b := strings.builder_make()
	for i in 0 ..< count {
		fmt.sbprintf(&b, "## Section %d\n\n", i)
		fmt.sbprintf(&b, "WWWWW %d WWWWWW MMMMM WWWW MMMMMM WWWWW MMMM WWWWWW MMMMM WWWW MMMMMM WWWWW MMMMM WWWWWW MMMM.\n\n", i)
		fmt.sbprintf(&b, "- one %d\n- two %d\n\n", i, i)
		fmt.sbprintf(&b, "| a%d | b |\n| - | - |\n| 1 | 2 |\n\n", i)
		fmt.sbprintf(&b, "```\ncode %d\nmore\n```\n\n", i)
	}
	return strings.to_string(b)
}

@(test)
test_a_frame_is_exact_after_its_layout_and_in_its_part_before :: proc(t: ^testing.T) {
	source := sections(40)
	defer delete(source)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	testing.expect(t, len(f.page.parts) >= 4)
	// A block of a part that has no records: an estimate, in its part.
	block := f.doc.starts[2] + 10
	before, ok := block_frame(&f.page, block, -1)
	exact := before.exact
	testing.expect(t, ok)
	testing.expect(t, !exact)
	part := f.page.parts[2]
	testing.expect(t, before.y >= part.top && before.y + before.height <= part.top + f64(part.height) + 0.01)
	testing.expect(t, before.height > 0)
	// After a layout of all of it: the box of the block.
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	after, _ := block_frame(&f.page, block, -1)
	testing.expect(t, after.exact)
	p, slot := document.locate(&f.doc, block)
	box := f.page.parts[p].boxes[slot]
	testing.expect_value(t, after.y, f.page.parts[p].top + f64(box.top))
	testing.expect_value(t, after.height, f64(box.bottom - box.top))
	// No such block, no such cell.
	_, ok = block_frame(&f.page, f.doc.count, -1)
	testing.expect(t, !ok)
	_, ok = block_frame(&f.page, 0, 3)
	testing.expect(t, !ok)
}

@(test)
test_a_cell_frame_is_in_its_table :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "| left | right |\n| - | - |\n| one | two |\n", 500)
	defer teardown(&f)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	table, _ := block_frame(&f.page, 0, -1)
	head, ok := block_frame(&f.page, 0, 1)
	testing.expect(t, ok && head.exact)
	body, _ := block_frame(&f.page, 0, 3)
	// The right column, the header above the row of the body.
	testing.expect_value(t, body.x, head.x)
	testing.expect(t, head.y < body.y)
	testing.expect(t, head.x > table.x)
	testing.expect(t, body.y + body.height <= table.y + table.height + 0.01)
	_, ok = block_frame(&f.page, 0, 4)
	testing.expect(t, !ok)
}

@(test)
test_a_layout_for_a_block_above_the_view_keeps_the_view :: proc(t: ^testing.T) {
	source := sections(40)
	defer delete(source)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	// The reader is in the last part, and nothing above it is laid out.
	view := f.page.parts[len(f.page.parts) - 1].top + 20
	lay_out(&f.page, view, view + 400, view)
	testing.expect_value(t, check(&f.page), "")
	kept := take_place(&f.page, view)
	testing.expect(t, kept.known)
	before, _ := place_y(&f.page, kept.place)
	// The last block of the first part, which has an estimated height:
	// its layout gives the part its real height.
	block := f.doc.starts[1] - 1
	frame, _ := block_frame(&f.page, block, -1)
	testing.expect(t, !frame.exact)
	estimated := f.page.parts[0].height
	testing.expect(t, lay_out_block(&f.page, block, view))
	frame, _ = block_frame(&f.page, block, -1)
	testing.expect(t, frame.exact)
	// The part got its real height, and the text of the view stayed.
	testing.expect(t, f.page.parts[0].height - estimated > 50)
	after, _ := place_y(&f.page, kept.place)
	testing.expect_value(t, after, before)
	testing.expect_value(t, check(&f.page), "")
}

@(test)
test_a_layout_for_a_block_opens_no_closed_alert :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "Before.\n\n> [!NOTE]-\n> Body of the alert.\n\nAfter.\n", 500)
	defer teardown(&f)
	title := 1
	body := 2
	testing.expect(t, alert_closed(&f.page, title, document.block_at(&f.doc, title)))
	lay_out_block(&f.page, body, 0)
	testing.expect_value(t, check(&f.page), "")
	testing.expect(t, alert_closed(&f.page, title, document.block_at(&f.doc, title)))
	testing.expect(t, block_hidden(&f.page, body, document.block_at(&f.doc, body)))
}

@(test)
test_range_rects_are_the_lines_of_the_selection :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "# Title\n\nA paragraph with enough words in it to go over the end of a line in a narrow page, three times or more if the page is narrow.\n", 260)
	defer teardown(&f)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	from, to := 10, 90
	rects: [dynamic]Page_Rect
	defer delete(rects)
	range_rects(&f.page, 1, 0, from, to, &rects)
	testing.expect(t, len(rects) >= 2)
	quads: [dynamic]base.Quad
	defer delete(quads)
	s := document.Selection{active = true, anchor = {block = 1, byte = from}, focus = {block = 1, byte = to}}
	selection_quads(&f.page, s, -1e30, 1e30, 1, 0, &quads)
	testing.expect_value(t, len(rects), len(quads))
	for r, i in rects {
		if i >= len(quads) {
			break
		}
		q := quads[i]
		// The quads are on whole points at a scale of 1.
		testing.expect(t, abs(r.x - f64(q.pos.x)) <= 1)
		testing.expect(t, abs(r.y - f64(q.pos.y)) <= 1)
		testing.expect(t, abs(r.width - f64(q.size.x)) <= 2)
		testing.expect(t, r.height > 0)
	}
	// An empty range: one rectangle with no width, at the caret's line.
	clear(&rects)
	range_rects(&f.page, 1, 0, 0, 0, &rects)
	testing.expect_value(t, len(rects), 1)
	testing.expect_value(t, rects[0].width, 0)
	// No such cell: a heading has one text.
	clear(&rects)
	range_rects(&f.page, 0, 1, 0, 1, &rects)
	testing.expect_value(t, len(rects), 0)
}

// A range over an empty line of code has a rectangle on that line too,
// between the lines around it.
@(test)
test_a_range_over_an_empty_code_line_has_its_rectangle :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "```\na\n\nb\n```\n", 500)
	defer teardown(&f)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	rects: [dynamic]Page_Rect
	defer delete(rects)
	range_rects(&f.page, 0, 0, 2, 3, &rects)
	testing.expect_value(t, len(rects), 1)
	clear(&rects)
	range_rects(&f.page, 0, 0, 0, 4, &rects)
	if !testing.expect_value(t, len(rects), 3) {
		return
	}
	testing.expect(t, rects[0].y < rects[1].y && rects[1].y < rects[2].y)
	testing.expect_value(t, rects[1].width, 0)
	// A run of empty lines: each at the place of a caret on it.
	g: Fixture
	setup(&g, "```\na\n\n\n\nb\n```\n", 500)
	defer teardown(&g)
	lay_out(&g.page, -1e30, 1e30, 0)
	clear(&rects)
	range_rects(&g.page, 0, 0, 0, 6, &rects)
	if !testing.expect_value(t, len(rects), 5) {
		return
	}
	for k in 2 ..= 4 {
		_, top, _, p, _ := caret_place(&g.page, {block = 0, byte = k})
		testing.expect_value(t, rects[k - 1].y, g.page.parts[p].top + f64(top))
	}
}

// The lines of a text start where the page breaks it: each one where
// the rectangles of the text have a line, also for text from right to
// left and an empty line of code; a cell has its own lines.
@(test)
test_the_line_starts_are_the_lines_of_the_page :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "A paragraph with enough words in it to go over the end of a line in a narrow page, three times or more if the page is narrow.\n\nنص عربي طويل بما يكفي ليلتف على أكثر من سطر واحد في الصفحة عندما تكون ضيقة.\n\n```\na\n\nb\n```\n\n| left | right |\n| - | - |\n| one | two |\n", 260)
	defer teardown(&f)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	starts: [dynamic]int
	defer delete(starts)
	rects: [dynamic]Page_Rect
	defer delete(rects)
	for block in 0 ..< 2 {
		clear(&starts)
		clear(&rects)
		line_starts(&f.page, block, 0, &starts)
		src := document.text_at(&f.doc, {block = block})
		range_rects(&f.page, block, 0, 0, len(src.bytes), &rects)
		testing.expect(t, len(starts) >= 2)
		testing.expect_value(t, len(starts), len(rects))
		testing.expect_value(t, starts[0], 0)
	}
	// The code: "a", the empty line, "b".
	clear(&starts)
	line_starts(&f.page, 2, 0, &starts)
	testing.expect_value(t, len(starts), 3)
	if len(starts) == 3 {
		testing.expect_value(t, starts[1], 2)
		testing.expect_value(t, starts[2], 3)
	}
	// A cell: its one line.
	clear(&starts)
	line_starts(&f.page, 3, 3, &starts)
	testing.expect_value(t, len(starts), 1)
}

// The line breaks of a long text are found 16 bytes in a step: the
// same starts as a loop over each byte, for breaks at each place of a
// step.
@(test)
test_the_line_starts_of_long_code_are_after_each_break :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "```\n")
	for i in 0 ..< 200 {
		for _ in 0 ..< i % 37 {
			strings.write_byte(&b, 'x')
		}
		strings.write_byte(&b, '\n')
	}
	strings.write_string(&b, "end\n```\n")
	f: Fixture
	setup(&f, strings.to_string(b), 2000)
	defer teardown(&f)
	lay_out(&f.page, -1e30, 1e30, 0)
	starts: [dynamic]int
	defer delete(starts)
	line_starts(&f.page, 0, 0, &starts)
	src := document.text_at(&f.doc, {block = 0}).bytes
	want: [dynamic]int
	append(&want, 0)
	defer delete(want)
	for c, i in src {
		if c == '\n' {
			append(&want, i + 1)
		}
	}
	testing.expect_value(t, len(starts), len(want))
	for w, i in want {
		if i < len(starts) && starts[i] != w {
			testing.expectf(t, false, "line %d starts at %d, not %d", i, starts[i], w)
			break
		}
	}
}

@(test)
test_a_cell_range_is_on_the_line_of_its_cell :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "| left | right |\n| - | - |\n| one | two |\n", 500)
	defer teardown(&f)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	rects: [dynamic]Page_Rect
	defer delete(rects)
	range_rects(&f.page, 0, 3, 0, 3, &rects)
	testing.expect_value(t, len(rects), 1)
	cell, _ := block_frame(&f.page, 0, 3)
	testing.expect(t, rects[0].x >= cell.x && rects[0].x + rects[0].width <= cell.x + cell.width + 0.01)
	testing.expect(t, rects[0].y >= cell.y && rects[0].y < cell.y + cell.height)
}

@(test)
test_the_frames_of_all_blocks_are_the_frame_of_each :: proc(t: ^testing.T) {
	source := sections(20)
	defer delete(source)
	f: Fixture
	setup(&f, source, 500)
	defer teardown(&f)
	// Some parts laid out, some to the middle, some not at all.
	lay_out(&f.page, -1e30, f.page.parts[1].top + 200, 0)
	testing.expect_value(t, check(&f.page), "")
	frames := make([]Block_Frame, f.doc.count + 5)
	defer delete(frames)
	testing.expect_value(t, block_frames(&f.page, 0, frames), f.doc.count)
	exact, estimated := 0, 0
	for block in 0 ..< f.doc.count {
		one, _ := block_frame(&f.page, block, -1)
		testing.expect_value(t, frames[block], one)
		if one.exact {
			exact += 1
		} else {
			estimated += 1
		}
	}
	testing.expect(t, exact > 0 && estimated > 0)
	// From a block in the middle of a part, and past the end.
	testing.expect_value(t, block_frames(&f.page, 70, frames[:3]), 3)
	one, _ := block_frame(&f.page, 71, -1)
	testing.expect_value(t, frames[1], one)
	testing.expect_value(t, block_frames(&f.page, f.doc.count, frames), 0)
}

// A table laid out only to some rows: the blocks below it are below its
// estimated height, not inside it; a cell of a row that is laid out has
// an exact frame, one of a row that is not has the table's.
@(test)
test_the_frames_below_a_table_in_progress_are_below_it :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "| Name | Word |\n|---|---|\n")
	for row in 0 ..< 700 {
		fmt.sbprintf(&b, "| row %d | word %d |\n", row, row)
	}
	strings.write_string(&b, "\nAfter the table.\n")
	f: Fixture
	setup(&f, strings.to_string(b), 500)
	defer teardown(&f)
	lay_out(&f.page, 0, 600, 0)
	testing.expect_value(t, check(&f.page), "")
	part := &f.page.parts[0]
	testing.expect(t, part.in_block)
	table, _ := block_frame(&f.page, 0, -1)
	after, _ := block_frame(&f.page, 1, -1)
	testing.expect(t, !table.exact && !after.exact)
	// The rows that are not laid out yet are in its height.
	testing.expect(t, table.height > f64(part.boxes[0].bottom - part.boxes[0].top) + 1000)
	testing.expect(t, after.y >= table.y + table.height - 0.01)
	head, _ := block_frame(&f.page, 0, 1)
	testing.expect(t, head.exact)
	last, _ := block_frame(&f.page, 0, 2 * 700 + 1)
	testing.expect(t, !last.exact)
	testing.expect_value(t, last.rect, table.rect)
}

// A code block that is laid out to a line has the same estimate for the
// rest of it as its part's height: its frame ends where the part does,
// also after a long first line.
@(test)
test_the_frame_of_code_in_progress_ends_with_its_part :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "```\n")
	for _ in 0 ..< 4000 {
		strings.write_byte(&b, 'x')
	}
	strings.write_byte(&b, '\n')
	for line in 0 ..< 3000 {
		fmt.sbprintf(&b, "line %d\n", line)
	}
	strings.write_string(&b, "```\n")
	f: Fixture
	setup(&f, strings.to_string(b), 500)
	defer teardown(&f)
	lay_out(&f.page, 0, 600, 0)
	part := &f.page.parts[0]
	testing.expect(t, part.in_block)
	code, _ := block_frame(&f.page, 0, -1)
	testing.expect(t, !code.exact)
	bottom := code.y + code.height
	want := part.top + f64(part.height)
	testing.expectf(t, abs(bottom - want) < 0.5, "the frame ends at %v, the part at %v", bottom, want)
}

// Code that ends with an empty line, and code of empty lines only: each
// line has its start, the last one at the end of the text.
@(test)
test_the_empty_last_lines_of_code_have_starts :: proc(t: ^testing.T) {
	for source, i in ([]string{"```\na\n\n```\n", "```\n\n\n\n```\n"}) {
		f: Fixture
		setup(&f, source, 500)
		lay_out(&f.page, -1e30, 1e30, 0)
		starts: [dynamic]int
		line_starts(&f.page, 0, 0, &starts)
		src := document.text_at(&f.doc, {block = 0}).bytes
		breaks := 0
		for c in src {
			breaks += c == '\n' ? 1 : 0
		}
		testing.expectf(t, len(starts) == breaks + 1, "%d: %q has %v", i, string(src), starts[:])
		if len(starts) > 0 {
			testing.expect_value(t, starts[len(starts) - 1], len(src) if breaks > 0 else 0)
		}
		delete(starts)
		teardown(&f)
	}
}

// A link at the end of a cell wider than the text comes into the width
// of the text: the whole cell shows from its left edge, which leaves the
// link out.
@(test)
test_a_link_in_a_wide_cell_moves_into_view :: proc(t: ^testing.T) {
	words := strings.repeat("word ", 80, context.temp_allocator)
	src := fmt.tprintf("| A | B |\n|---|---|\n| %s[end](https://example.org) | b |\n", words)
	f: Fixture
	setup(&f, src, 500)
	defer teardown(&f)
	lay_out(&f.page, -1e30, 1e30, 0)
	// The reader makes the first column far wider than the text.
	key := Code_Key{0, f.doc.parts[0].blocks[0].source}
	testing.expect(t, table_set_column(&f.page, key, 0, 4000))
	lay_out(&f.page, -1e30, 1e30, 0)
	cell := 2
	bytes := document.text_at(&f.doc, {block = 0, cell = cell}).bytes
	from := strings.index(string(bytes), "end")
	testing.expect(t, from > 0)
	// The whole cell is too wide: it stays at its left edge.
	testing.expect_value(t, cell_reveal(&f.page, 0, cell), 0)
	testing.expect(t, cell_reveal(&f.page, 0, cell, from, from + 3) > 0)
	testing.expect_value(t, check(&f.page), "")
	rects := make([dynamic]Page_Rect, context.temp_allocator)
	range_rects(&f.page, 0, cell, from, from + 3, &rects)
	testing.expect_value(t, len(rects), 1)
	if len(rects) == 1 {
		r := rects[0]
		testing.expectf(t, r.x >= f64(f.page.column_x) - 0.01 && r.x + r.width <= f64(f.page.column_x + f.page.column) + 0.01,
			"%v is out of the text %v..%v", r, f.page.column_x, f.page.column_x + f.page.column)
	}
}

// A cell of a table wider than the text comes into the width of the
// text, as a caret in it does: the last cell moves the table left, and
// the first one moves it back.
@(test)
test_a_cell_of_a_wide_table_moves_into_view :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	for row in 0 ..< 3 {
		for column in 0 ..< 12 {
			strings.write_string(&b, row == 1 ? "| - " : "| a long cell text ")
		}
		strings.write_string(&b, "|\n")
	}
	f: Fixture
	setup(&f, strings.to_string(b), 500)
	defer teardown(&f)
	lay_out(&f.page, -1e30, 1e30, 0)
	last := 11
	before, _ := block_frame(&f.page, 0, last)
	testing.expect(t, before.x + before.width > f64(f.page.column_x + f.page.column))
	testing.expect(t, cell_reveal(&f.page, 0, last) > 0)
	testing.expect_value(t, check(&f.page), "")
	after, _ := block_frame(&f.page, 0, last)
	testing.expect(t, after.x + after.width <= f64(f.page.column_x + f.page.column) + 0.01)
	// Shown already: no move.
	testing.expect_value(t, cell_reveal(&f.page, 0, last), 0)
	testing.expect(t, cell_reveal(&f.page, 0, 0) < 0)
	first, _ := block_frame(&f.page, 0, 0)
	testing.expect(t, first.x >= f64(f.page.column_x) - 0.01)
}
