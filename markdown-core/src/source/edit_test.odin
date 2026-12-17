package source

import "core:fmt"
import "core:math/rand"
import "core:strings"
import "../base"
import "core:testing"

// The lines of a view after edits are the ones that a new view of the
// same text has.
@(private = "file")
expect_same_lines :: proc(t: ^testing.T, v: ^View, text: []u8, loc := #caller_location) -> bool {
	other: Fixture
	setup(&other, string(text), v.width)
	defer teardown(&other)
	o := &other.view
	if !testing.expect_value(t, len(v.starts), len(o.starts), loc) {
		return false
	}
	for start, line in o.starts {
		if !testing.expect_value(t, v.starts[line], start, loc) {
			return false
		}
	}
	// The counts of rows: the sums are the ones of the counts.
	total := 0
	for rows, line in v.rows {
		total += int(rows)
		_ = line
	}
	testing.expect_value(t, v.total, total, loc)
	testing.expect_value(t, len(v.rows), len(v.starts), loc)
	testing.expect_value(t, len(v.groups), (len(v.starts) + GROUP - 1) / GROUP, loc)
	for sum, group in v.groups {
		rows: u32
		for count in v.rows[group * GROUP:min((group + 1) * GROUP, len(v.rows))] {
			rows += count
		}
		if !testing.expect_value(t, sum, rows, loc) {
			return false
		}
	}
	// Each kept line has the text of its line.
	for kept, index in v.kept {
		start, end := line_range(v, v.kept_first + index)
		if !testing.expect_value(t, kept.para.len, end - start, loc) {
			return false
		}
		if !testing.expect_value(t, int(v.rows[v.kept_first + index]), max(len(kept.rows), 1), loc) {
			return false
		}
	}
	return true
}

@(test)
test_an_edit_reads_only_its_lines_again :: proc(t: ^testing.T) {
	f: Fixture
	text := make([dynamic]u8)
	defer delete(text)
	append(&text, "one\ntwo\nthree\n\nfive")
	setup(&f, string(text[:]), 500)
	defer teardown(&f)
	v := &f.view
	lay_out(v, -1e6, 1e6, 0)
	change :: proc(t: ^testing.T, v: ^View, text: ^[dynamic]u8, start, end: int, came: string, loc := #caller_location) {
		remove_range(text, start, end)
		inject_at_elems(text, start, ..transmute([]u8)came)
		edit(v, text[:], start, end, len(came))
		expect_same_lines(t, v, text[:], loc)
	}
	change(t, v, &text, 3, 3, "!") // a character at the end of a line
	testing.expect_value(t, len(v.kept), 5)
	change(t, v, &text, 0, 0, "zero\n") // a line before the first one
	testing.expect_value(t, len(v.starts), 6)
	testing.expect_value(t, len(v.kept), 6)
	change(t, v, &text, 4, 5, "") // two lines are one
	testing.expect_value(t, len(v.starts), 5)
	change(t, v, &text, len(text), len(text), "\n") // a line at the end
	change(t, v, &text, len(text), len(text), "six")
	change(t, v, &text, 2, len(text) - 1, "") // nearly all of the text
	testing.expect_value(t, len(v.starts), 1)
	change(t, v, &text, 0, len(text), "")
	testing.expect_value(t, len(v.starts), 1)
	change(t, v, &text, 0, 0, "a\r\nb\r\n")
	testing.expect_value(t, len(v.starts), 3)
}

@(test)
test_edits_at_random_places_give_the_lines_of_the_text :: proc(t: ^testing.T) {
	f: Fixture
	text := make([dynamic]u8)
	defer delete(text)
	for line in 0 ..< 700 {
		append(&text, fmt.tprintf("line %d %s\n", line, strings.repeat("word ", line % 37, context.temp_allocator)))
	}
	setup(&f, string(text[:]), 400)
	defer teardown(&f)
	v := &f.view
	rand.reset(7)
	pieces := []string{"x", "\n", "some text", "a\nb\nc\n", "", "", strings.repeat("long ", 60, context.temp_allocator), "\n\n"}
	for round in 0 ..< 300 {
		// The view is at another place from time to time, so the edits
		// are before the kept lines, in them, and after them.
		if round % 20 == 0 {
			y := v.origin + f64(rand.int_max(max(v.total, 1))) * f64(v.row)
			lay_out(v, y, y + 600, y)
			keep(v, y - 600, y + 1200)
		}
		start := rand.int_max(len(text) + 1)
		end := min(start + (rand.int_max(4) == 0 ? rand.int_max(300) : rand.int_max(3)), len(text))
		came := pieces[rand.int_max(len(pieces))]
		remove_range(&text, start, end)
		inject_at_elems(&text, start, ..transmute([]u8)came)
		edit(v, text[:], start, end, len(came))
		if !expect_same_lines(t, v, text[:]) {
			testing.expectf(t, false, "round %d: %d to %d, %d bytes came", round, start, end, len(came))
			return
		}
	}
}

@(test)
test_the_room_of_the_numbers_grows_with_the_lines :: proc(t: ^testing.T) {
	f: Fixture
	text := make([dynamic]u8)
	defer delete(text)
	append(&text, strings.repeat("a\n", 998, context.temp_allocator))
	setup(&f, string(text[:]), 500)
	defer teardown(&f)
	v := &f.view
	before := v.text_x
	append(&text, "b\nc\n")
	edit(v, text[:], len(text) - 4, len(text) - 4, 4)
	testing.expect(t, v.text_x > before)
	testing.expect_value(t, len(v.starts), 1001)
}

@(test)
test_a_caret_has_its_row :: proc(t: ^testing.T) {
	f: Fixture
	long := strings.repeat("some words of a line ", 30, context.temp_allocator)
	setup(&f, strings.concatenate({"short\n", long, "\nlast"}, context.temp_allocator), 500)
	defer teardown(&f)
	v := &f.view
	lay_out(v, -1e6, 1e6, 0)
	rows := kept_of(v, 1).rows
	testing.expect(t, len(rows) > 2)
	start, _ := line_range(v, 1)
	// The end of the first row is the start of the second one: two
	// places of the caret.
	wrap := start + rows[0].end
	x_up, top_up := caret_spot(v, wrap, true)
	x_down, top_down := caret_spot(v, wrap, false)
	testing.expect_value(t, top_up, line_top(v, 1))
	testing.expect_value(t, top_down, line_top(v, 1) + f64(v.row))
	testing.expect(t, x_up > x_down)
	testing.expect_value(t, x_down, v.text_x)
	// A point gives the offset of its row, and back.
	offset, upstream := offset_at(v, x_down + 3 * v.cell + 1, top_down + 2)
	testing.expect_value(t, offset, wrap + 3)
	testing.expect(t, !upstream)
	offset, upstream = offset_at(v, 1e6, top_up + 2)
	testing.expect_value(t, offset, wrap)
	testing.expect(t, upstream)
	// The ends of the row of a caret.
	first, last, wraps := row_range(v, wrap + 3, false)
	testing.expect_value(t, first, wrap)
	testing.expect_value(t, last, start + rows[1].end)
	testing.expect(t, wraps)
}

@(test)
test_a_caret_goes_up_and_down_by_rows :: proc(t: ^testing.T) {
	f: Fixture
	long := strings.repeat("some words of a line ", 30, context.temp_allocator)
	setup(&f, strings.concatenate({"short\n", long, "\nlast"}, context.temp_allocator), 500)
	defer teardown(&f)
	v := &f.view
	lay_out(v, -1e6, 1e6, 0)
	goal := v.text_x + 3 * v.cell + 1
	start, end := line_range(v, 1)
	rows := kept_of(v, 1).rows
	// Down from the first line, through the rows of the second one, to
	// the last line.
	at, upstream, ok := row_step(v, 3, false, true, goal)
	testing.expect(t, ok)
	testing.expect_value(t, at, start + 3)
	at, upstream, ok = row_step(v, at, upstream, true, goal)
	testing.expect_value(t, at, start + rows[1].start + 3)
	for _ in 2 ..< len(rows) {
		at, upstream, ok = row_step(v, at, upstream, true, goal)
	}
	testing.expect(t, at > start + rows[len(rows) - 1].start && at <= end)
	at, upstream, ok = row_step(v, at, upstream, true, goal)
	testing.expect_value(t, at, end + 1 + 3)
	_, _, ok = row_step(v, at, upstream, true, goal)
	testing.expect(t, !ok)
	// And up again, to the last row of the line above.
	at, upstream, ok = row_step(v, at, upstream, false, goal)
	testing.expect_value(t, at, start + rows[len(rows) - 1].start + 3)
	_, _, ok = row_step(v, 2, false, false, goal)
	testing.expect(t, !ok)
}

@(test)
test_selected_text_has_quads_in_its_rows :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "one\n\nthree", 500)
	defer teardown(&f)
	v := &f.view
	lay_out(v, -1e6, 1e6, 0)
	quads := make([dynamic]base.Quad)
	defer delete(quads)
	// From the middle of the first line to the middle of the last one:
	// a part of each, and the empty line between them.
	selection_quads(v, 1, 7, -1e6, 1e6, 2, 0, &quads)
	testing.expect_value(t, len(quads), 3)
	if len(quads) == 3 {
		testing.expect(t, quads[0].pos.x > v.text_x * 2)
		testing.expect_value(t, quads[1].pos.x, f32(pixel(f64(v.text_x), 2)))
		testing.expect(t, quads[1].pos.y > quads[0].pos.y && quads[2].pos.y > quads[1].pos.y)
	}
	clear(&quads)
	selection_quads(v, 2, 2, -1e6, 1e6, 2, 0, &quads)
	testing.expect_value(t, len(quads), 0)
	caret_quad(v, 2, false, -1e6, 1e6, 2, 0, &quads)
	testing.expect_value(t, len(quads), 1)
}
