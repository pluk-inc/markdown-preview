package text

import "../base"
import "core:sync"
import "core:strings"
import "core:testing"
import "core:thread"

@(private = "file")
plain :: proc(s: string, font: base.Font) -> ^Paragraph {
	return paragraph_create(s, {{start = 0, end = len(s), font = font}})
}

@(private = "file")
MIXED :: "English שלום 123 مرحبا (with brackets) 中文字符 日本語 ไทย 🙂 and Привет мир, naïve café — in one line"

@(test)
test_a_justified_line_is_as_wide_as_its_room_also_after_its_release :: proc(t: ^testing.T) {
	font := font_system(.Regular, 15)
	defer font_release(font)
	for s in ([]string{"some words in a line that is spread over its room", "日本語の文章を正しい位置で改行できるかを確認します。"}) {
		p := plain(s, font)
		defer paragraph_destroy(p)
		line, ok := paragraph_next_line(p, 0, 200)
		defer line_destroy(line)
		testing.expect(t, ok && line.end < len(s) && line.width < 200)
		line_justify(&line, 200)
		testing.expect(t, line.justified, s)
		testing.expect_value(t, line.width, 200)
		last := line.end
		for last > 0 && s[last - 1] == ' ' {
			last -= 1
		}
		edge := line_x_for_index(line, last)
		testing.expectf(t, abs(edge - 200) < 0.1, "%q ends at %v", s, edge)
		line_release(&line)
		testing.expect(t, !line_shaped(line))
		line_restore(&line, p)
		testing.expect(t, abs(line_x_for_index(line, last) - edge) < 0.001)
	}
}

@(test)
test_a_tab_goes_to_the_next_stop :: proc(t: ^testing.T) {
	font := font_system(.Mono, 13)
	defer font_release(font)
	p := plain("\ta\tb", font)
	defer paragraph_destroy(p)
	line, _ := paragraph_next_line(p, 0, 1000)
	defer line_destroy(line)
	testing.expect_value(t, line.end, 4)
	testing.expect(t, abs(line_x_for_index(line, 1) - 28) < 0.01)
	testing.expect(t, abs(line_x_for_index(line, 3) - 56) < 0.01)
}

@(test)
test_a_restored_line_has_the_glyphs_of_before :: proc(t: ^testing.T) {
	font := font_system(.Regular, 15)
	defer font_release(font)
	p := plain(MIXED, font)
	defer paragraph_destroy(p)
	before, after: Glyph_Buffer
	defer glyph_buffer_destroy(&before)
	defer glyph_buffer_destroy(&after)
	for start := 0; start < len(MIXED); {
		line, ok := paragraph_next_line(p, start, 160)
		testing.expect(t, ok && line.end > start)
		defer line_destroy(line)
		line_glyphs(line, &before)
		line_release(&line)
		line_restore(&line, p)
		line_glyphs(line, &after)
		testing.expect_value(t, len(after.glyphs), len(before.glyphs))
		for i in 0 ..< len(before.glyphs) {
			testing.expect_value(t, after.glyphs[i], before.glyphs[i])
		}
		start = line.end
	}
}

@(test)
test_a_click_in_the_middle_of_a_character_is_beside_it :: proc(t: ^testing.T) {
	font := font_system(.Regular, 15)
	defer font_release(font)
	p := plain(MIXED, font)
	defer paragraph_destroy(p)
	line, _ := paragraph_next_line(p, 0, 5000)
	defer line_destroy(line)
	testing.expect_value(t, line.end, len(MIXED))
	mixed := MIXED
	starts := make([dynamic]int, context.temp_allocator)
	for _, i in MIXED {
		append(&starts, i)
	}
	append(&starts, len(MIXED))
	for i in 0 ..< len(starts) - 1 {
		from, to := starts[i], starts[i + 1]
		left, right := line_char_edges(line, from, to)
		if right - left < 2 {
			continue
		}
		near := line_index_for_x(line, left + (right - left) * 0.25)
		far := line_index_for_x(line, left + (right - left) * 0.75)
		testing.expectf(t, near >= from - 4 && near <= to + 4 && far >= from - 4 && far <= to + 4, "%q at %d: %d and %d", mixed[from:to], from, near, far)
	}
	testing.expect_value(t, line_index_for_x(line, -10), 0)
	testing.expect_value(t, line_index_for_x(line, 5000), len(MIXED))
}

@(test)
test_a_paragraph_with_a_line_break_has_an_empty_line_at_its_end :: proc(t: ^testing.T) {
	font := font_system(.Regular, 15)
	defer font_release(font)
	p := plain("one\ntwo\n", font)
	defer paragraph_destroy(p)
	first, _ := paragraph_next_line(p, 0, 1000)
	defer line_destroy(first)
	testing.expect_value(t, first.end, 4)
	second, _ := paragraph_next_line(p, first.end, 1000)
	defer line_destroy(second)
	testing.expect_value(t, second.end, 8)
	_, more := paragraph_next_line(p, second.end, 1000)
	testing.expect(t, !more)
	last, ok := paragraph_end_line(p, second)
	defer line_destroy(last)
	testing.expect(t, ok && last.start == 8 && last.ascent == second.ascent)
	testing.expect_value(t, line_x_for_index(last, 8), 0)
}

@(test)
test_the_space_at_the_end_of_a_line_from_right_to_left_is_left_of_its_text :: proc(t: ^testing.T) {
	for name in ([]cstring{"DejaVu Sans", "Arial", "sans-serif"}) {
		font := font_named(name, 15)
		defer font_release(font)
		for s, k in ([]string{"שלום  ", "a\nשלום  "}) {
			p := plain(s, font)
			defer paragraph_destroy(p)
			start := 2 * k
			line, _ := paragraph_next_line(p, start, 1000)
			defer line_destroy(line)
			testing.expect(t, abs(line_x_for_index(line, start) - line.width) < 0.01)
			testing.expect(t, abs(line_x_for_index(line, start + 8)) < 0.01)
			testing.expect(t, line_x_for_index(line, len(s)) < -1)
		}
	}
}

@(test)
test_the_carets_of_a_long_line_go_from_its_start_to_its_end :: proc(t: ^testing.T) {
	font := font_system(.Mono, 13)
	defer font_release(font)
	s := strings.repeat("abcd", 100, context.temp_allocator)
	p := plain(s, font)
	defer paragraph_destroy(p)
	line, _ := paragraph_next_line(p, 0, 100000)
	defer line_destroy(line)
	each := line.width / f32(len(s))
	for i in 0 ..= len(s) {
		testing.expect(t, abs(line_x_for_index(line, i) - f32(i) * each) < 0.05)
	}
}

@(test)
test_the_room_after_each_character_and_each_space :: proc(t: ^testing.T) {
	font := font_system(.Regular, 15)
	defer font_release(font)
	s := "a b\u00a0c"
	width := text_width(s, font)
	p := paragraph_create(s, {{start = 0, end = len(s), font = font, letter = 2, word = 10, after = 7}})
	defer paragraph_destroy(p)
	testing.expect(t, abs(paragraph_natural_width(p) - width - 5 * 2 - 2 * 10 - 7) < 0.5)
}

@(test)
test_the_room_after_a_run_in_a_ligature :: proc(t: ^testing.T) {
	font := font_named("DejaVu Sans", 15)
	defer font_release(font)
	of :: proc(font: base.Font, after: f32) -> f32 {
		p := paragraph_create("fi", {{start = 0, end = 1, font = font}, {start = 1, end = 2, font = font, after = after}})
		defer paragraph_destroy(p)
		return paragraph_natural_width(p)
	}
	testing.expect(t, of(font, 7) - of(font, 0) > 6)
}

@(test)
test_threads_that_share_a_font_shape_the_same_text :: proc(t: ^testing.T) {
	Work :: struct {
		font:   base.Font,
		wide:   f32,
		faults: int,
	}
	font := font_system(.Regular, 15)
	defer font_release(font)
	first := font_system(.Regular, 15)
	work := Work{font = font, wide = text_width(MIXED, first)}
	font_release(first)
	threads: [4]^thread.Thread
	for &one in threads {
		one = thread.create_and_start_with_poly_data(&work, proc(work: ^Work) {
			for _ in 0 ..< 200 {
				sized := font_sized(work.font, 15)
				if text_width(MIXED, sized) != work.wide {
					sync.atomic_add(&work.faults, 1)
				}
				font_release(sized)
				if text_width(MIXED, work.font) != work.wide {
					sync.atomic_add(&work.faults, 1)
				}
			}
			free_all(context.temp_allocator)
		})
	}
	for one in threads {
		thread.join(one)
		thread.destroy(one)
	}
	testing.expect_value(t, work.faults, 0)
}

@(test)
test_the_caret_in_white_space_that_goes_the_other_way :: proc(t: ^testing.T) {
	font := font_system(.Regular, 15)
	defer font_release(font)
	s := "שלום code   \nab"
	end := strings.index_byte(s, '\n')
	text_end := end - 3
	p := paragraph_create(s, {{start = 0, end = len(s), font = font}})
	defer paragraph_destroy(p)
	line, _ := paragraph_next_line(p, 0, 5000)
	defer line_destroy(line)
	at_text := line_x_for_index(line, text_end)
	testing.expectf(t, abs(at_text) < 0.5, "after the text: %v", at_text)
	before := at_text
	for at in text_end + 1 ..< end {
		x := line_x_for_index(line, at)
		testing.expectf(t, x < before, "%d: %v is not left of %v", at, x, before)
		testing.expect_value(t, line_index_for_x(line, x), at)
		before = x
	}
}

@(test)
test_the_caret_is_in_the_middle_of_the_room_after_a_run :: proc(t: ^testing.T) {
	font := font_system(.Regular, 15)
	defer font_release(font)
	s := "code text"
	plain := paragraph_create(s, {{start = 0, end = len(s), font = font}})
	defer paragraph_destroy(plain)
	p := paragraph_create(s, {{start = 0, end = 4, font = font, after = 8}, {start = 4, end = len(s), font = font, after = 6}})
	defer paragraph_destroy(p)
	of :: proc(p: ^Paragraph, at: int) -> f32 {
		line, _ := paragraph_next_line(p, 0, 5000)
		defer line_destroy(line)
		return line_x_for_index(line, at)
	}
	testing.expectf(t, abs(of(p, 4) - of(plain, 4) - 4) < 0.1, "in the middle: %v", of(p, 4) - of(plain, 4))
	testing.expectf(t, abs(of(p, 5) - of(plain, 5) - 8) < 0.1, "after it: %v", of(p, 5) - of(plain, 5))
	testing.expectf(t, abs(of(p, 9) - of(plain, 9) - 8) < 0.1, "at the end: %v", of(p, 9) - of(plain, 9))
}

when ODIN_OS != .Darwin {
	@(test)
	test_a_selection_ends_at_the_caret_in_the_room_after_a_run :: proc(t: ^testing.T) {
		font := font_system(.Regular, 15)
		defer font_release(font)
		other := font_system(.Mono, 15)
		defer font_release(other)
		for second in ([]base.Font{font, other}) do for s in ([]string{"code text", "קוד טקסט"}) {
			end := strings.index_byte(s, ' ')
			p := paragraph_create(s, {{start = 0, end = end, font = font, after = 8}, {start = end, end = len(s), font = second}})
			defer paragraph_destroy(p)
			line, _ := paragraph_next_line(p, 0, 5000)
			defer line_destroy(line)
			out: [dynamic][2]f32
			defer delete(out)
			at := line_x_for_index(line, end)
			rtl := s[0] >= 0x80
			line_x_ranges(line, 0, end, &out)
			testing.expectf(t, len(out) == 1 && abs(out[0][rtl ? 0 : 1] - at) < 0.1, "%s before: %v and %v", s, out[:], at)
			line_x_ranges(line, end, len(s), &out)
			testing.expectf(t, len(out) == 1 && abs(out[0][rtl ? 1 : 0] - at) < 0.1, "%s after: %v and %v", s, out[:], at)
		}
	}
}

@(test)
test_the_room_after_a_run_is_not_in_the_text_beside_it :: proc(t: ^testing.T) {
	font := font_system(.Regular, 15)
	defer font_release(font)
	line_of :: proc(s: string, font: base.Font, end: int, after: f32) -> (^Paragraph, Line) {
		p := paragraph_create(s, {{start = 0, end = end, font = font, after = after}, {start = end, end = len(s), font = font}})
		line, _ := paragraph_next_line(p, 0, 5000)
		return p, line
	}
	plain, a := line_of("aאב", font, 1, 0)
	defer paragraph_destroy(plain)
	defer line_destroy(a)
	spaced, b := line_of("aאב", font, 1, 8)
	defer paragraph_destroy(spaced)
	defer line_destroy(b)
	left, right := line_x_span(a, 1, 3)
	wide_left, wide_right := line_x_span(b, 1, 3)
	when ODIN_OS != .Darwin {
		testing.expectf(t, abs((wide_right - wide_left) - (right - left)) < 0.1, "%v and %v", wide_right - wide_left, right - left)
	}

	alone := paragraph_create("a", {{start = 0, end = 1, font = font, after = 20}})
	defer paragraph_destroy(alone)
	one, _ := paragraph_next_line(alone, 0, 5000)
	defer line_destroy(one)
	testing.expect_value(t, line_index_for_x(one, line_x_for_index(one, 1)), 1)

	broken := paragraph_create("\n", {{start = 0, end = 1, font = font, after = 8}})
	defer paragraph_destroy(broken)
	empty, _ := paragraph_next_line(broken, 0, 5000)
	defer line_destroy(empty)
	when ODIN_OS != .Darwin {
		testing.expect_value(t, line_x_for_index(empty, 1), 0)
	}
}
