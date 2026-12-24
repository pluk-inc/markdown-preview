package source

import "../base"
import "../text"
import "core:strings"
import "core:testing"

// The prefix of a line: its indent and the marks of lists and quotes.
@(test)
test_the_prefix_of_a_line :: proc(t: ^testing.T) {
	cases := []struct {
		line: string,
		want: int,
	} {
		{"text", 0},
		{"  text", 2},
		{"- item", 2},
		{"  * item", 4},
		{"12. item", 4},
		{"3) item", 3},
		{"- [ ] task", 6},
		{"- [x] task", 6},
		{"> quote", 2},
		{">quote", 1},
		{"> - item", 4},
		{"- > quote", 4},
		{"> > 1. text", 7},
		{"-item", 0},
		{"1234567890. text", 0},
		{"- ", 0}, // all of the line
		{"   ", 0},
		{"", 0},
		{"\t- item", 3},
		{"- [y] text", 2},
	}
	for c in cases {
		testing.expectf(t, hang_prefix(transmute([]u8)c.line) == c.want, "%q: %v, want %v", c.line, hang_prefix(transmute([]u8)c.line), c.want)
	}
}

// The direction of a line is the one of its first letter.
@(test)
test_the_direction_of_a_line :: proc(t: ^testing.T) {
	testing.expect(t, !reads_left(transmute([]u8)string("- text")))
	testing.expect(t, reads_left(transmute([]u8)string("- שלום text")))
	testing.expect(t, reads_left(transmute([]u8)string("# مرحبا")))
	// A mark of a direction at the start of a line says it; a mark of an
	// embedding does not, and the text of an isolate does not count.
	testing.expect(t, reads_left(transmute([]u8)string("\u200Fabc")))
	testing.expect(t, !reads_left(transmute([]u8)string("\u200Eשלום")))
	testing.expect(t, !reads_left(transmute([]u8)string("\u202Babc\u202C")))
	testing.expect(t, reads_left(transmute([]u8)string("\u202Aשלום\u202C")))
	testing.expect(t, reads_left(transmute([]u8)string("\u2066abc\u2069 שלום")))
	testing.expect(t, !reads_left(transmute([]u8)string("a שלום")))
	testing.expect(t, !reads_left(transmute([]u8)string("中文")))
	testing.expect(t, !reads_left(transmute([]u8)string("123 -- ")))
}

// The rows of a long item after the first one start under its text,
// and are shorter by that much.
@(test)
test_the_rows_of_an_item_hang_under_its_text :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, strings.concatenate({"- ", strings.repeat("word ", 60, context.temp_allocator), "\n", strings.repeat("word ", 60, context.temp_allocator)}, context.temp_allocator), 400)
	defer teardown(&f)
	v := &f.view
	lay_out(v, 0, 2000, 0)
	item, plain := kept_of(v, 0), kept_of(v, 1)
	testing.expect(t, len(item.rows) > 2)
	testing.expect_value(t, item.hang, 2 * v.cell)
	testing.expect_value(t, plain.hang, 0)
	for row in item.rows[1:] {
		testing.expect(t, row.width <= v.room - item.hang + 0.01)
	}
	// A caret at the start of the second row is under the text.
	x, top := caret_spot(v, item.rows[1].start, false)
	testing.expect_value(t, x, v.text_x + 2 * v.cell)
	testing.expect_value(t, top, line_top(v, 0) + f64(v.row))
	// And a click there gives that offset back.
	offset, _ := offset_at(v, x + 1, top + 1)
	testing.expect_value(t, offset, item.rows[1].start)
	// A click left of the row is its start.
	offset, _ = offset_at(v, v.text_x, top + 1)
	testing.expect_value(t, offset, item.rows[1].start)
}

// A line that goes from right to left ends at the right edge of the
// room of the text.
@(test)
test_a_line_from_right_to_left_is_at_the_right :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "שלום\nabc\nשלום ", 400)
	defer teardown(&f)
	v := &f.view
	lay_out(v, 0, 2000, 0)
	testing.expect(t, kept_of(v, 0).rtl)
	testing.expect(t, !kept_of(v, 1).rtl)
	// The caret before the first letter is at the right edge.
	x, _ := caret_spot(v, 0, false)
	testing.expect(t, abs(x - (v.text_x + v.room)) < 0.5)
	end, _ := caret_spot(v, 8, false)
	testing.expect(t, end < x)
	offset, _ := offset_at(v, x, 1 + line_top(v, 0))
	testing.expect_value(t, offset, 0)
	// Also with white space at its end.
	start, _ := line_range(v, 2)
	spaced, _ := caret_spot(v, start, false)
	testing.expect(t, abs(spaced - (v.text_x + v.room)) < 0.5)
}

// A match of a line break ("\n" of "\r\n") has a quad, at the end of a
// line with text and in an empty line.
@(test)
test_matches_of_crlf_line_breaks_have_quads :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "ab\r\n\r\ncd", 600)
	defer teardown(&f)
	v := &f.view
	lay_out(v, 0, 2000, 0)
	quads := make([dynamic]base.Quad)
	defer delete(quads)
	matches := [][2]i32{{3, 4}, {5, 6}}
	find_quads(v, matches, 0, 0, 2000, 1, 0, &quads)
	testing.expect_value(t, len(quads), 2)
	// A "\r" at the end of the text, after text and alone.
	for text in ([]string{"ab\r", "\r"}) {
		g: Fixture
		setup(&g, text, 600)
		defer teardown(&g)
		lay_out(&g.view, 0, 2000, 0)
		clear(&quads)
		at := i32(len(text) - 1)
		find_quads(&g.view, [][2]i32{{at, at + 1}}, 0, 0, 2000, 1, 0, &quads)
		testing.expect_value(t, len(quads), 1)
	}
}

// The matches of Find have a quad in each row that has a part of them;
// the one that the reader is at has its color.
@(test)
test_matches_have_quads_in_their_rows :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "one two\nthree two", 600)
	defer teardown(&f)
	v := &f.view
	v.style.find, v.style.find_active = {1, 0, 0, 255}, {2, 0, 0, 255}
	lay_out(v, 0, 2000, 0)
	quads := make([dynamic]base.Quad)
	defer delete(quads)
	matches := [][2]i32{{4, 7}, {14, 17}}
	find_quads(v, matches, 1, 0, 2000, 1, 0, &quads)
	testing.expect_value(t, len(quads), 2)
	testing.expect_value(t, quads[0].color, base.Color{1, 0, 0, 255})
	testing.expect_value(t, quads[1].color, base.Color{2, 0, 0, 255})
	testing.expect(t, abs(quads[0].pos.x - (v.text_x + 4 * v.cell)) <= 0.5)
	testing.expect(t, abs(quads[0].size.x - 3 * v.cell) <= 1)
	testing.expect(t, quads[1].pos.y > quads[0].pos.y)
	// Only the rows between the two heights.
	clear(&quads)
	find_quads(v, matches, 1, 0, f64(v.row) / 2, 1, 0, &quads)
	testing.expect_value(t, len(quads), 1)
	// The band of the line of the caret.
	clear(&quads)
	band_quad(v, 0, 2000, 1, 0, &quads)
	testing.expect_value(t, len(quads), 0)
	set_active(v, 9, nil)
	band_quad(v, 0, 2000, 1, 0, &quads)
	testing.expect_value(t, len(quads), 1)
	testing.expect_value(t, quads[0].size.y, v.row)
}

// A line of many rows gives the quads of the matches in the rows of the
// range only, and a match over the end of a row has a quad in each.
@(test)
test_matches_of_a_long_line_in_the_rows_that_show :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, strings.repeat("word ", 400, context.temp_allocator), 400)
	defer teardown(&f)
	v := &f.view
	lay_out(v, 0, 20000, 0)
	kept := kept_of(v, 0)
	testing.expect(t, len(kept.rows) > 20)
	matches := make([dynamic][2]i32)
	defer delete(matches)
	for i in 0 ..< 400 {
		append(&matches, [2]i32{i32(i * 5), i32(i * 5 + 4)})
	}
	quads := make([dynamic]base.Quad)
	defer delete(quads)
	// The rows 10 and 11.
	y0 := line_top(v, 0) + 10 * f64(v.row) + 1
	find_quads(v, matches[:], -1, y0, y0 + f64(v.row), 1, 0, &quads)
	want := 0
	for m in matches {
		if int(m[0]) < kept.rows[11].end && int(m[1]) > kept.rows[10].start {
			want += 1
		}
	}
	testing.expect_value(t, len(quads), want)
	// One match over the end of the row 10.
	clear(&quads)
	edge := i32(kept.rows[10].end)
	find_quads(v, [][2]i32{{edge - 3, edge + 3}}, 0, y0, y0 + f64(v.row), 1, 0, &quads)
	testing.expect_value(t, len(quads), 2)
}

// The number of the line of the caret has the color of the text: a
// caret in another line changes the quads of the two numbers in the
// display list.
@(test)
test_the_number_of_the_line_of_the_caret :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "one\ntwo\nthree", 600)
	defer teardown(&f)
	v := &f.view
	lay_out(v, 0, 2000, 0)
	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, 2)
	glyphs := make([dynamic]base.Quad)
	defer delete(glyphs)
	buffer: text.Glyph_Buffer
	defer text.glyph_buffer_destroy(&buffer)
	testing.expect(t, !set_active(v, 0, nil))
	display(v, &cache, 0, 2000, 0, &glyphs, &buffer)
	testing.expect_value(t, len(v.numbers), 3)
	color_of :: proc(v: ^View, glyphs: []base.Quad, line: int) -> base.Color {
		return glyphs[v.numbers[line].first].color
	}
	testing.expect_value(t, color_of(v, glyphs[:], 0), v.style.text)
	testing.expect_value(t, color_of(v, glyphs[:], 1), v.style.number)
	testing.expect(t, set_active(v, 5, glyphs[:]))
	testing.expect_value(t, color_of(v, glyphs[:], 0), v.style.number)
	testing.expect_value(t, color_of(v, glyphs[:], 1), v.style.text)
	testing.expect(t, !set_active(v, 6, glyphs[:]))
	testing.expect(t, set_active(v, -1, glyphs[:]))
	testing.expect_value(t, color_of(v, glyphs[:], 1), v.style.number)
}

// A word of Latin letters in a line from right to left has the width of
// its letters.
@(test)
test_a_match_in_a_line_from_right_to_left_has_its_width :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "שלום apple שלום", 600)
	defer teardown(&f)
	v := &f.view
	lay_out(v, 0, 2000, 0)
	quads := make([dynamic]base.Quad)
	defer delete(quads)
	find_quads(v, [][2]i32{{9, 14}}, 0, 0, 2000, 1, 0, &quads)
	testing.expect_value(t, len(quads), 1)
	testing.expect(t, abs(quads[0].size.x - 5 * v.cell) <= 1)
}

// The row at a height is known also for a line that the view does not
// keep: a search starts at the row at the top of the view.
@(test)
test_the_row_at_a_height_of_a_line_that_is_not_kept :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, strings.repeat("word ", 400, context.temp_allocator), 400)
	defer teardown(&f)
	v := &f.view
	lay_out(v, 0, 20000, 0)
	want := kept_of(v, 0).rows[10].start
	y := line_top(v, 0) + 10 * f64(v.row) + 1
	testing.expect_value(t, row_start_at(v, y), want)
	forget(v, 0, len(v.kept))
	testing.expect(t, kept_of(v, 0) == nil)
	testing.expect_value(t, take_place(v, y).offset, 0)
	testing.expect_value(t, row_start_at(v, y), want)
}

// A match of a line break alone has a highlight: at the end of the row
// of its line, and at the start of an empty line.
@(test)
test_matches_of_line_breaks_have_quads :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "a\n\nb", 600)
	defer teardown(&f)
	v := &f.view
	lay_out(v, 0, 2000, 0)
	quads := make([dynamic]base.Quad)
	defer delete(quads)
	find_quads(v, [][2]i32{{1, 2}, {2, 3}}, 0, 0, 2000, 1, 0, &quads)
	testing.expect_value(t, len(quads), 2)
	if len(quads) == 2 {
		testing.expect(t, quads[1].pos.y > quads[0].pos.y)
	}
	// Not for the end of the last line, which has no line break.
	clear(&quads)
	find_quads(v, [][2]i32{{5, 5}}, 0, 0, 2000, 1, 0, &quads)
	testing.expect_value(t, len(quads), 0)
}
