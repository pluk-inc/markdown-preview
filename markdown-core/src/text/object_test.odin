package text

import "../base"
import "core:testing"

// A run that is no text has the room that it asks for in its line, and
// the line is as high as it.
@(test)
test_an_object_has_its_room_in_the_line :: proc(t: ^testing.T) {
	font := font_system(.Regular, 15)
	defer font_release(font)
	plain := paragraph_create("ab", {{start = 0, end = 2, font = font}})
	defer paragraph_destroy(plain)
	letters := paragraph_natural_width(plain)
	// "a", the character of an object, "b".
	s := "a￼b"
	p := paragraph_create(s, {{start = 0, end = 1, font = font}, {start = 1, end = 4, font = font, object = Object{100, 40, 10}}, {start = 4, end = 5, font = font}})
	defer paragraph_destroy(p)
	testing.expect(t, abs(paragraph_natural_width(p) - letters - 100) < 0.5)
	line, ok := paragraph_next_line(p, 0, 1000)
	defer line_destroy(line)
	testing.expect(t, ok)
	testing.expect_value(t, line.end, len(s))
	testing.expect_value(t, line.ascent, 40)
	testing.expect_value(t, line.descent, 10)
	// The caret after the object is 100 points after the caret before it.
	testing.expect(t, abs(line_x_for_index(line, 4) - line_x_for_index(line, 1) - 100) < 0.5)
	// A line that is too narrow for the object and the letters breaks
	// at the object.
	first, _ := paragraph_next_line(p, 0, 60)
	defer line_destroy(first)
	testing.expect_value(t, first.end, 1)
}

// A byte order mark at the start of a text is a character of it, with
// no width: the ranges of the runs are of all of the bytes.
@(test)
test_a_byte_order_mark_at_the_start_is_a_character :: proc(t: ^testing.T) {
	font := font_system(.Regular, 15)
	defer font_release(font)
	plain := paragraph_create("abc", {{start = 0, end = 3, font = font}})
	defer paragraph_destroy(plain)
	s := "\xef\xbb\xbfabc"
	p := paragraph_create(s, {{start = 0, end = len(s), font = font}})
	defer paragraph_destroy(p)
	testing.expect(t, abs(paragraph_natural_width(p) - paragraph_natural_width(plain)) < 0.5)
	line, ok := paragraph_next_line(p, 0, 1000)
	defer line_destroy(line)
	testing.expect(t, ok)
	testing.expect_value(t, line.end, len(s))
}

// The least width of a paragraph is its widest word: Latin text breaks
// at its spaces, and Japanese text between its characters.
@(test)
test_the_least_width_is_the_widest_word :: proc(t: ^testing.T) {
	font := font_system(.Regular, 15)
	defer font_release(font)
	width :: proc(s: string, font: base.Font) -> (natural, least: f32) {
		p := paragraph_create(s, {{start = 0, end = len(s), font = font}})
		defer paragraph_destroy(p)
		return paragraph_natural_width(p), paragraph_least_width(p)
	}
	word, _ := width("internationalization", font)
	natural, least := width("a internationalization of words", font)
	testing.expect(t, abs(least - word) < 0.01, "the widest word")
	testing.expect(t, least < natural)
	one, _ := width("日", font)
	_, japanese := width("日本語の文章です", font)
	testing.expect(t, japanese < one * 1.5, "Japanese breaks between characters")
	_, empty := width("", font)
	testing.expect_value(t, empty, 0)
}
