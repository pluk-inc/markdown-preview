package source

import "../base"
import "../text"
import "core:strings"
import "core:testing"

@(private)
Fixture :: struct {
	view:  View,
	style: Style,
	bytes: []u8,
}

@(private)
setup :: proc(f: ^Fixture, source: string, width: f32) {
	f.style = Style {
		face   = text.font_system(.Mono, 15),
		size   = 14,
		zoom   = 1,
		text   = {0, 0, 0, 255},
		number = {9, 9, 9, 255},
	}
	f.bytes = transmute([]u8)strings.clone(source)
	begin(&f.view, f.bytes, f.style, width, 100)
}

@(private)
teardown :: proc(f: ^Fixture) {
	destroy(&f.view)
	delete(f.bytes)
	text.font_release(f.style.face)
}

@(private = "file")
line_text :: proc(v: ^View, line: int) -> string {
	start, end := line_range(v, line)
	return string(v.text[start:end])
}

@(test)
test_lines_of_a_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "one\r\ntwo\n\nlast", 600)
	defer teardown(&f)
	testing.expect_value(t, line_count(&f.view), 4)
	testing.expect_value(t, line_text(&f.view, 0), "one")
	testing.expect_value(t, line_text(&f.view, 1), "two")
	testing.expect_value(t, line_text(&f.view, 2), "")
	testing.expect_value(t, line_text(&f.view, 3), "last")
	testing.expect_value(t, line_of(&f.view, 0), 0)
	testing.expect_value(t, line_of(&f.view, 4), 0)
	testing.expect_value(t, line_of(&f.view, 5), 1)
	testing.expect_value(t, line_of(&f.view, len(f.bytes)), 3)
}

// The text after the last line break is a line, also with no text: a
// caret can stand there.
@(test)
test_empty_line_at_the_end :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "one\n", 600)
	defer teardown(&f)
	testing.expect_value(t, line_count(&f.view), 2)
	testing.expect_value(t, line_text(&f.view, 1), "")
	empty: Fixture
	setup(&empty, "", 600)
	defer teardown(&empty)
	testing.expect_value(t, line_count(&empty.view), 1)
	testing.expect_value(t, content_height(&empty.view), f64(TOP + empty.view.row + 100))
}

@(test)
test_heights_of_lines :: proc(t: ^testing.T) {
	f: Fixture
	// More lines than one group, each of one row.
	setup(&f, strings.repeat("line\n", 1000, context.temp_allocator), 600)
	defer teardown(&f)
	v := &f.view
	row := f64(v.row)
	testing.expect_value(t, line_top(v, 0), f64(TOP))
	testing.expect_value(t, line_top(v, 700), f64(TOP) + 700 * row)
	line, top := line_at(v, f64(TOP) + 700 * row + 1)
	testing.expect_value(t, line, 700)
	testing.expect_value(t, top, f64(TOP) + 700 * row)
	// Above the first line and below the last one.
	line, _ = line_at(v, -50)
	testing.expect_value(t, line, 0)
	line, _ = line_at(v, 1e9)
	testing.expect_value(t, line, 1000)
	testing.expect_value(t, content_height(v), f64(TOP) + 1001 * row + 100)
}

// A line that is wider than the view has more rows, from its length
// before it is shaped and from its shaped text after.
@(test)
test_long_line_has_rows :: proc(t: ^testing.T) {
	f: Fixture
	long := strings.repeat("word ", 100, context.temp_allocator)
	setup(&f, strings.concatenate({"short\n", long, "\nend"}, context.temp_allocator), 400)
	defer teardown(&f)
	v := &f.view
	guessed := int(v.rows[1])
	testing.expect(t, guessed > 1)
	testing.expect(t, !laid_out(v, 0, 1e6))
	testing.expect(t, lay_out(v, 0, 1e6, 0))
	testing.expect(t, laid_out(v, 0, 1e6))
	testing.expect(t, !lay_out(v, 0, 1e6, 0))
	shaped := int(v.rows[1])
	testing.expect(t, shaped > 1)
	// The rows of the shaped line have all of its text.
	kept := kept_of(v, 1)
	testing.expect(t, kept != nil)
	testing.expect_value(t, len(kept.rows), shaped)
	testing.expect_value(t, kept.rows[shaped - 1].end, len(long))
	testing.expect_value(t, v.total, 2 + shaped)
	testing.expect_value(t, line_top(v, 2), v.origin + f64(TOP) + f64(1 + shaped) * f64(v.row))
}

// Lines above the reader get another count of rows when they are shaped
// (text of three bytes for each character is guessed three times too
// long): the line that the reader is at stays at its height.
@(test)
test_layout_keeps_the_anchor :: proc(t: ^testing.T) {
	f: Fixture
	wide := strings.repeat("語", 120, context.temp_allocator)
	source := strings.concatenate({strings.repeat(strings.concatenate({wide, "\n"}, context.temp_allocator), 20, context.temp_allocator), "here\n", "after\n"}, context.temp_allocator)
	setup(&f, source, 500)
	defer teardown(&f)
	v := &f.view
	before := line_top(v, 20)
	total := v.total
	testing.expect(t, lay_out(v, -1e6, 1e6, before + 1))
	testing.expect(t, v.total != total)
	testing.expect_value(t, line_top(v, 20), before)
	testing.expect(t, v.origin != 0)
	line, _ := line_at(v, before + 1)
	testing.expect_value(t, line, 20)
}

@(test)
test_layout_reaches_the_anchor_below_lines_that_grow :: proc(t: ^testing.T) {
	f: Fixture
	wide := strings.repeat("語", 120, context.temp_allocator)
	source := strings.concatenate({strings.repeat(strings.concatenate({wide, "\n"}, context.temp_allocator), 20, context.temp_allocator), "here\n", "after\n"}, context.temp_allocator)
	setup(&f, source, 500)
	defer teardown(&f)
	v := &f.view
	// A range that starts some lines above the anchor: those lines get
	// more rows than their guess, and the line of the anchor must have
	// its shaped text all the same.
	anchor := line_top(v, 20)
	y0, y1 := line_top(v, 15), anchor + 10
	testing.expect(t, lay_out(v, y0, y1, anchor))
	testing.expect_value(t, line_top(v, 20), anchor)
	testing.expect(t, kept_of(v, 20) != nil)
	testing.expect(t, laid_out(v, y0, y1))
}

@(test)
test_place_in_a_row_stays_through_a_new_width :: proc(t: ^testing.T) {
	f: Fixture
	long := strings.repeat("some words of a line ", 60, context.temp_allocator)
	setup(&f, strings.repeat(strings.concatenate({long, "\n"}, context.temp_allocator), 5, context.temp_allocator), 700)
	defer teardown(&f)
	v := &f.view
	lay_out(v, -1e6, 1e6, 0)
	// The fourth row of the third line, and a part of a row below its top.
	y := line_top(v, 2) + 3 * f64(v.row) + 4
	place := take_place(v, y)
	start, _ := line_range(v, 2)
	byte := kept_of(v, 2).rows[3].start
	testing.expect_value(t, place.offset, start + byte)
	testing.expect_value(t, place.below, 4)
	resize(v, 350, 100)
	restore_place(v, place)
	// The lines that were kept stay as they were (none, after the new
	// width): the frame of the view shapes its lines.
	testing.expect_value(t, len(v.kept), 0)
	lay_out(v, y - 100, y + 100, y)
	// The row that has that byte now is at the height.
	kept := kept_of(v, 2)
	testing.expect(t, kept != nil)
	if kept != nil {
		at := -1
		for row, index in kept.rows {
			if row.start <= byte && byte < row.end {
				at = index
			}
		}
		testing.expect(t, at > 3)
		testing.expect_value(t, line_top(v, 2) + f64(at) * f64(v.row) + 4, y)
	}
}

@(test)
test_layout_far_from_an_anchor_in_a_row_ends :: proc(t: ^testing.T) {
	f: Fixture
	long := strings.repeat("some words of a line ", 60, context.temp_allocator)
	setup(&f, strings.repeat(strings.concatenate({long, "\n"}, context.temp_allocator), 400, context.temp_allocator), 700)
	defer teardown(&f)
	v := &f.view
	// The reader is in the fourth row of the third line.
	lay_out(v, line_top(v, 0), line_top(v, 5), line_top(v, 0))
	anchor := line_top(v, 2) + 3 * f64(v.row)
	// The lines at the end of the text, far from the anchor: the layout
	// ends, and those lines have their shaped text after it.
	bottom := v.origin + content_height(v)
	testing.expect(t, lay_out(v, bottom - 600, bottom, anchor))
	bottom = v.origin + content_height(v)
	testing.expect(t, laid_out(v, bottom - 600, bottom))
	testing.expect_value(t, line_top(v, 2) + 3 * f64(v.row), anchor)
}

@(test)
test_place_stays_through_a_new_width :: proc(t: ^testing.T) {
	f: Fixture
	long := strings.repeat("some words of a line ", 30, context.temp_allocator)
	setup(&f, strings.repeat(strings.concatenate({long, "\n"}, context.temp_allocator), 50, context.temp_allocator), 700)
	defer teardown(&f)
	v := &f.view
	lay_out(v, -1e6, 1e6, 0)
	y := line_top(v, 30)
	place := take_place(v, y)
	testing.expect_value(t, line_of(v, place.offset), 30)
	resize(v, 350, 100)
	restore_place(v, place)
	testing.expect_value(t, line_top(v, 30), y)
	// The shaped text of before is gone with its width.
	testing.expect_value(t, len(v.kept), 0)
	testing.expect(t, !laid_out(v, y, y + 10))
}

// The lines far from the view let their shaped text go, and get it
// again when the view comes back: a line with a count of rows and no
// shaped text is not laid out.
@(test)
test_keep_lets_far_lines_go :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, strings.repeat("line\n", 500, context.temp_allocator), 600)
	defer teardown(&f)
	v := &f.view
	lay_out(v, -1e6, 1e6, 0)
	testing.expect_value(t, len(v.kept), 501)
	keep(v, line_top(v, 100), line_top(v, 200))
	testing.expect_value(t, v.kept_first, 100)
	testing.expect_value(t, len(v.kept), 101)
	testing.expect(t, laid_out(v, line_top(v, 100), line_top(v, 200)))
	testing.expect(t, !laid_out(v, 0, line_top(v, 50)))
	// A few lines above the kept ones: they go with them.
	testing.expect(t, lay_out(v, line_top(v, 90), line_top(v, 120), 0))
	testing.expect_value(t, v.kept_first, 90)
	testing.expect_value(t, len(v.kept), 111)
	// Lines far from the kept ones: the kept ones go.
	testing.expect(t, lay_out(v, line_top(v, 400), line_top(v, 410), 0))
	testing.expect_value(t, v.kept_first, 400)
	testing.expect_value(t, len(v.kept), 10)
	testing.expect(t, !laid_out(v, line_top(v, 100), line_top(v, 200)))
	// No line is kept out of the range.
	keep(v, 0, line_top(v, 50))
	testing.expect_value(t, len(v.kept), 0)
}

// The quads of a view: the glyphs of the text of each row, and the
// digits of the number of each line in the room at the left.
@(test)
test_display :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "ab\n\ncd", 600)
	defer teardown(&f)
	v := &f.view
	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, 2)
	glyphs: [dynamic]base.Quad
	defer delete(glyphs)
	buffer: text.Glyph_Buffer
	defer text.glyph_buffer_destroy(&buffer)
	// A line that is not shaped has no quads.
	display(v, &cache, 0, 1000, 0, &glyphs, &buffer)
	testing.expect_value(t, len(glyphs), 0)
	lay_out(v, 0, 1000, 0)
	display(v, &cache, 0, 1000, 0, &glyphs, &buffer)
	// Three numbers of one digit, and four letters.
	testing.expect_value(t, len(glyphs), 7)
	numbers, letters := 0, 0
	for quad in glyphs {
		if quad.color == f.style.number {
			numbers += 1
			testing.expect(t, quad.pos.x < v.text_x * 2)
		} else {
			letters += 1
			testing.expect(t, quad.pos.x >= v.text_x * 2 - 2)
		}
	}
	testing.expect_value(t, numbers, 3)
	testing.expect_value(t, letters, 4)
	// Only the lines of the range.
	clear(&glyphs)
	top := line_top(v, 2)
	display(v, &cache, top + 1, top + 5, 0, &glyphs, &buffer)
	testing.expect_value(t, len(glyphs), 3)
}

// A point on the text of a row is on it; a point right of its end, or
// in an empty line, has the nearest offset but is not.
@(test)
test_a_point_past_the_text_of_a_row_is_not_on_it :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "hello\n\nend", 600)
	defer teardown(&f)
	v := &f.view
	lay_out(v, 0, 1000, 0)
	middle := line_top(v, 0) + f64(v.row) / 2
	x, _ := caret_spot(v, 2, false)
	offset, _, inside := offset_hit(v, x, middle)
	testing.expect_value(t, offset, 2)
	testing.expect(t, inside)
	end, _ := caret_spot(v, 5, false)
	offset, _, inside = offset_hit(v, end + 50, middle)
	testing.expect_value(t, offset, 5)
	testing.expect(t, !inside)
	offset, _, inside = offset_hit(v, x, line_top(v, 1) + f64(v.row) / 2)
	testing.expect_value(t, offset, 6)
	testing.expect(t, !inside)
}

// A selection of all of a long line has a quad for each row between the
// two heights only, also when the first of them shows in part.
@(test)
test_a_selection_has_quads_for_the_rows_that_show :: proc(t: ^testing.T) {
	f: Fixture
	long := strings.repeat("word ", 100, context.temp_allocator)
	setup(&f, strings.concatenate({long, "\nend"}, context.temp_allocator), 400)
	defer teardown(&f)
	v := &f.view
	lay_out(v, 0, 1e6, 0)
	kept := kept_of(v, 0)
	testing.expect(t, kept != nil && len(kept.rows) > 5)
	quads: [dynamic]base.Quad
	defer delete(quads)
	top := line_top(v, 0)
	// From the middle of the second row to the end of the fourth one.
	selection_quads(v, 0, len(long), top + 1.5 * f64(v.row), top + 4 * f64(v.row) - 1, 1, 0, &quads)
	testing.expect_value(t, len(quads), 3)
}
