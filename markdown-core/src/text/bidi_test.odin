package text

import "core:testing"

@(test)
test_reads_left_first_strong_character :: proc(t: ^testing.T) {
	testing.expect(t, reads_left("שלום עולם"))
	testing.expect(t, reads_left("مرحبا بالعالم"))
	testing.expect(t, reads_left("ދިވެހި ބަސް"))
	testing.expect(t, reads_left("**שלום** world"))
	testing.expect(t, reads_left("123 (456) — שלום"))
	testing.expect(t, reads_left("🚀 שלום"))
	testing.expect(t, reads_left("\uFFFC הוא ריבוע"))
	testing.expect(t, !reads_left("\uFFFC is a square"))
	testing.expect(t, reads_left("١٢٣ مرحبا"))
	testing.expect(t, !reads_left("١٢٣ hello"))
	testing.expect(t, reads_left("\u06E5abc"))
	testing.expect(t, reads_left("\u06E6abc"))
	testing.expect(t, reads_left("\u200Fabc"))
	testing.expect(t, reads_left("\u061Cabc"))
	testing.expect(t, !reads_left("\u200Eשלום"))
	testing.expect(t, reads_left("\u2066hello\u2069 שלום"))
	testing.expect(t, !reads_left("hello שלום"))
	testing.expect(t, !reads_left("Éclair שלום"))
	testing.expect(t, !reads_left("12345 !@#"))
}

@(test)
test_paragraph_direction_and_flush :: proc(t: ^testing.T) {
	font := font_system(.Regular, 16)
	defer font_release(font)

	code := "// בעברית: greeting"
	code_runs := [1]Run{{start = 0, end = len(code), font = font}}
	ltr_para := paragraph_create(code, code_runs[:], dir = .LTR)
	defer paragraph_destroy(ltr_para)
	ltr_line, ok_ltr := paragraph_next_line(ltr_para, 0, 400)
	testing.expect(t, ok_ltr)
	defer line_destroy(ltr_line)
	testing.expect(t, line_x_for_index(ltr_line, 0) < 1)

	rtl_text := "שלום עולם! זהו מסמך לבדיקה של תצוגה מימין לשמאל והפיסוק שלו."
	rtl_runs := [1]Run{{start = 0, end = len(rtl_text), font = font}}
	rtl_para := paragraph_create(rtl_text, rtl_runs[:], dir = .RTL)
	defer paragraph_destroy(rtl_para)
	room: f32 = 180
	at := 0
	lines := 0
	for {
		line, ok := paragraph_next_line(rtl_para, at, room)
		if !ok {
			break
		}
		lx := line_flush_x(line, 1, room)
		testing.expectf(t, abs((lx + line.width) - room) < 0.01, "line %d %q lx+width=%v room=%v", lines, rtl_text[line.start:line.end], lx + line.width, room)
		start_edge := lx + line_x_for_index(line, line.start)
		end_edge := lx + line_x_for_index(line, line.end)
		testing.expect(t, start_edge > end_edge)
		at = line.end
		lines += 1
		line_destroy(line)
	}
	testing.expect(t, lines >= 2)
}

@(test)
test_line_x_ranges_mixed_bidi :: proc(t: ^testing.T) {
	font := font_system(.Regular, 16)
	defer font_release(font)

	s := "שלום code עולם"
	runs := [1]Run{{start = 0, end = len(s), font = font}}
	p := paragraph_create(s, runs[:], dir = .RTL)
	defer paragraph_destroy(p)
	line, ok := paragraph_next_line(p, 0, 400)
	testing.expect(t, ok)
	defer line_destroy(line)

	code_start := len("שלום ")
	code_end := code_start + len("code")
	d0, d1 := line_x_directed(line, code_start, code_end)
	testing.expect(t, d1 - d0 > 15)

	ranges := make([dynamic][2]f32)
	defer delete(ranges)
	line_x_ranges(line, code_start, code_end, &ranges)
	testing.expect_value(t, len(ranges), 1)
	if len(ranges) == 1 {
		testing.expect(t, ranges[0][1] - ranges[0][0] > 15)
	}

	line_x_ranges(line, 0, code_start + 2, &ranges)
	testing.expect(t, len(ranges) >= 1)
	total_w: f32
	for r in ranges {
		total_w += r[1] - r[0]
	}
	testing.expect(t, total_w > 20 && total_w < line.width)

	georgia := font_named("Georgia", 16)
	if georgia != nil {
		defer font_release(georgia)
		lig := "fi"
		lig_runs := [1]Run{{start = 0, end = len(lig), font = georgia}}
		lp := paragraph_create(lig, lig_runs[:])
		defer paragraph_destroy(lp)
		ll, ok_l := paragraph_next_line(lp, 0, 200)
		testing.expect(t, ok_l)
		defer line_destroy(ll)
		line_x_ranges(ll, 0, 1, &ranges)
		testing.expect_value(t, len(ranges), 1)
		first_w := len(ranges) == 1 ? ranges[0][1] - ranges[0][0] : 0
		line_x_ranges(ll, 1, 2, &ranges)
		testing.expect_value(t, len(ranges), 1)
		second_w := len(ranges) == 1 ? ranges[0][1] - ranges[0][0] : 0
		testing.expect(t, first_w > 0 && second_w > 0 && first_w < ll.width && second_w < ll.width)
	}
}

@(test)
test_latin_text_in_a_right_to_left_paragraph :: proc(t: ^testing.T) {
	font := font_system(.Regular, 16)
	defer font_release(font)

	s := "hello!"
	runs := [1]Run{{start = 0, end = len(s), font = font}}
	p := paragraph_create(s, runs[:], dir = .RTL)
	defer paragraph_destroy(p)
	line, ok := paragraph_next_line(p, 0, 400)
	testing.expect(t, ok)
	defer line_destroy(line)

	ranges := make([dynamic][2]f32)
	defer delete(ranges)
	line_x_ranges(line, len("hello"), len(s), &ranges)
	testing.expect_value(t, len(ranges), 1)
	if len(ranges) == 1 {
		testing.expect(t, ranges[0][0] < 1)
	}
}
