package source

import "core:testing"

// The looks of a test: a line that starts with "#" is bold, and the
// text between two "_" of a line is italic with color 2. With `code`,
// each line is of color 3 and nothing else, as after a fence opens
// above.
@(private = "file")
Looks :: struct {
	view:  ^View,
	code:  bool,
	asked: int,
}

@(private = "file")
looks_of :: proc(user: rawptr, start, end: int, out: ^[dynamic]Span) {
	looks := cast(^Looks)user
	looks.asked += 1
	line := looks.view.text[start:end]
	if looks.code {
		append(out, Span{0, i32(len(line)), look_of_color(3)})
		return
	}
	if line[0] == '#' {
		append(out, Span{0, i32(len(line)), LOOK_BOLD})
		return
	}
	open := -1
	for c, i in line {
		if c != '_' {
			continue
		}
		if open < 0 {
			open = i
		} else {
			append(out, Span{i32(open + 1), i32(i), LOOK_ITALIC | look_of_color(2)})
			open = -1
		}
	}
}

@(test)
test_a_line_keeps_the_looks_of_its_parts :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "# Title\nplain _one_ and _two_\n\nlast\n", 600)
	defer teardown(&f)
	looks := Looks{view = &f.view}
	f.view.spans_of, f.view.user = looks_of, &looks
	lay_out(&f.view, 0, 400, 0)
	testing.expect_value(t, len(f.view.kept), 5)
	title := f.view.kept[0 - f.view.kept_first].spans
	testing.expect_value(t, len(title), 1)
	testing.expect_value(t, title[0], Span{0, 7, LOOK_BOLD})
	parts := f.view.kept[1 - f.view.kept_first].spans
	testing.expect_value(t, len(parts), 2)
	testing.expect_value(t, parts[0], Span{7, 10, LOOK_ITALIC | look_of_color(2)})
	testing.expect_value(t, parts[1], Span{17, 20, LOOK_ITALIC | look_of_color(2)})
	// A line with no look has no spans, and an empty line asks for none.
	testing.expect_value(t, len(f.view.kept[3 - f.view.kept_first].spans), 0)
	testing.expect_value(t, looks.asked, 3)
	// The look of a byte, in the order of the text and not.
	at := 0
	testing.expect_value(t, look_at(parts, 0, &at), Look(0))
	testing.expect_value(t, look_at(parts, 8, &at), LOOK_ITALIC | look_of_color(2))
	testing.expect_value(t, look_at(parts, 12, &at), Look(0))
	testing.expect_value(t, look_at(parts, 19, &at), LOOK_ITALIC | look_of_color(2))
	testing.expect_value(t, look_at(parts, 7, &at), LOOK_ITALIC | look_of_color(2))
	testing.expect_value(t, look_at(parts, 25, &at), Look(0))
}

// The fonts of the looks have the width of the font of the text for a
// character: a line has the same rows with its looks and with none.
@(test)
test_the_looks_change_no_row :: proc(t: ^testing.T) {
	source := "# A heading that is long, so it goes on in a second row and a third row of the view\nsome _italic words that go on and on and on, over the end of the row, and more_ text\n"
	plain, styled: Fixture
	setup(&plain, source, 300)
	defer teardown(&plain)
	setup(&styled, source, 300)
	defer teardown(&styled)
	looks := Looks{view = &styled.view}
	styled.view.spans_of, styled.view.user = looks_of, &looks
	lay_out(&plain.view, 0, 400, 0)
	lay_out(&styled.view, 0, 400, 0)
	for line in 0 ..< 2 {
		a, b := plain.view.kept[line].rows, styled.view.kept[line].rows
		testing.expect(t, len(a) > 1)
		if !testing.expect_value(t, len(b), len(a)) {
			continue
		}
		for row, i in a {
			testing.expect_value(t, b[i].start, row.start)
			testing.expect_value(t, b[i].end, row.end)
		}
	}
}

// A change at one place gives lines below it other looks (a fence that
// opens): the kept lines in the range that the owner gives get them,
// and the lines out of the range are not asked again.
@(test)
test_an_edit_gives_the_lines_of_its_range_their_looks_again :: proc(t: ^testing.T) {
	f: Fixture
	text := make([dynamic]u8)
	defer delete(text)
	append(&text, "first\n# Title\nplain _one_\nlast\n")
	setup(&f, string(text[:]), 600)
	defer teardown(&f)
	set_text(&f.view, text[:])
	looks := Looks{view = &f.view}
	f.view.spans_of, f.view.user = looks_of, &looks
	lay_out(&f.view, 0, 400, 0)
	asked := looks.asked
	// A character in the first line, and the two lines after it are
	// code now; the last line is out of the range.
	inject_at(&text, 5, 'x')
	looks.code = true
	range_end := len("firstx\n# Title\nplain _one_\n")
	edit(&f.view, text[:], 5, 5, 1, {0, range_end})
	testing.expect_value(t, looks.asked, asked + 3)
	for line in 0 ..< 3 {
		spans := f.view.kept[line - f.view.kept_first].spans
		if testing.expect_value(t, len(spans), 1) {
			testing.expect_value(t, spans[0].look, look_of_color(3))
		}
	}
	testing.expect_value(t, len(f.view.kept[3 - f.view.kept_first].spans), 0)
	// The same looks again: no line is shaped again.
	para := f.view.kept[1 - f.view.kept_first].para
	edit(&f.view, text[:], 5, 5, 0, {0, range_end})
	testing.expect(t, f.view.kept[1 - f.view.kept_first].para == para)
}
