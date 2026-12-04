package text

import "../base"
import "core:fmt"
import "core:math/rand"
import "core:strings"
import "core:testing"

// Fonts of the system of several kinds: the ones of an app, with and
// without kerning, with ligatures, and one of hand writing.
@(private = "file")
widths_fonts :: proc() -> [dynamic]base.Font {
	fonts: [dynamic]base.Font
	system := font_system(.Regular, 15)
	defer font_release(system)
	append(&fonts, font_sized(system, 15), font_sized(system, 15, true), font_sized(system, 22), font_system(.Bold, 15), font_system(.Semibold, 15), font_system(.Mono, 13.5))
	for name in ([]cstring{"Helvetica", "TimesNewRomanPSMT", "Georgia", "Menlo-Regular", "AvenirNext-Regular", "Charter-Roman", "Palatino-Roman", "Futura-Medium", "GillSans", "Baskerville", "Didot", "Zapfino"}) {
		if font := font_named(name, 15); font != nil {
			append(&fonts, font)
		}
	}
	return fonts
}

@(private = "file")
hand_writing :: proc(font: base.Font) -> bool {
	return font_family(font, context.temp_allocator) == "Zapfino"
}

@(private = "file")
release :: proc(fonts: [dynamic]base.Font) {
	for font in fonts {
		font_release(font)
	}
	delete(fonts)
}

// The width with no shaping is the width of the shaped text, for each
// text that has one: words, signs, and random characters of ASCII.
@(test)
test_a_width_with_no_shaping_is_the_width_of_the_shaped_text :: proc(t: ^testing.T) {
	TEXTS := []string {
		"a",
		" ",
		"Table",
		"AV To We. Ty, P.",
		"The quick brown fox jumps over the lazy dog",
		"office waffle fjord affiliate",
		"12:30 and 10:45, V:V W:Y T:1",
		"1,234.56 (78%) $9 #10 a/b c-d e_f",
		"x -> y != z <= w === v",
		"https://example.com/a?b=c&d=e",
		"it's \"quoted\" [and] {more} <tags> ~ ^ ` | \\",
		"two  spaces and a space at the end ",
	}
	fonts := widths_fonts()
	defer release(fonts)
	state := rand.create(11)
	context.random_generator = rand.default_random_generator(&state)
	measured, refused := 0, 0
	for font in fonts {
		// The font of hand writing shapes a letter by the letters around
		// it, more than the two beside it: its texts are not all as wide
		// as their sum, which is why a caller looks (`widths_distrust`).
		careful := !hand_writing(font)
		w := widths_create(font)
		defer widths_destroy(w)
		check :: proc(t: ^testing.T, w: ^Widths, s: string, careful: bool, measured, refused: ^int) {
			width, ok := widths_measure(w, s)
			if !ok {
				refused^ += 1
				return
			}
			measured^ += 1
			shaped := f64(text_width(s, w.font))
			if careful {
				testing.expect(t, abs(width - shaped) < 0.001, fmt.tprintf("%q is %v wide with no shaping and %v shaped, in font %v", s, width, shaped, font_family(w.font, context.temp_allocator)))
			}
		}
		for s in TEXTS {
			check(t, w, s, careful, &measured, &refused)
		}
		for _ in 0 ..< 400 {
			buffer: [16]u8
			count := 1 + rand.int_max(15)
			for &b in buffer[:count] {
				b = u8(0x20 + rand.int_max(0x7f - 0x20))
			}
			check(t, w, string(buffer[:count]), careful, &measured, &refused)
		}
	}
	// Most texts have a width with no shaping.
	testing.expect(t, measured > 4 * refused, fmt.tprintf("%d measured, %d refused", measured, refused))
}

// Text that is not ASCII that shows has no width with no shaping, and
// the character before a text is in its width.
@(test)
test_what_has_no_width_with_no_shaping :: proc(t: ^testing.T) {
	font := font_system(.Regular, 15)
	defer font_release(font)
	w := widths_create(font)
	defer widths_destroy(w)
	for s in ([]string{"é", "a\tb", "a\nb", "日本", "ok 🙂", "\x7f"}) {
		_, ok := widths_measure(w, s)
		testing.expect(t, !ok, s)
	}
	width, ok := widths_measure(w, "")
	testing.expect(t, ok && width == 0)
	// The ":" of this font is another glyph between capital letters.
	_, ok = widths_measure(w, "V:V")
	testing.expect(t, !ok)
	// A text in two pieces: the pair at the border has its kerning.
	whole, _ := widths_measure(w, "AVA")
	first, _ := widths_measure(w, "A")
	second, _ := widths_measure(w, "VA", 'A')
	alone, _ := widths_measure(w, "VA")
	testing.expect(t, abs(first + second - whole) < 1e-9)
	testing.expect(t, alone != second)
	// The numbers of each byte give the same sum.
	each: [3]Advance
	widths_measure(w, "AVA", 0, each[:])
	sum: f64
	for one in each {
		sum += one.single + one.kern
	}
	testing.expect(t, abs(sum - whole) < 1e-9)
	testing.expect_value(t, each[0].kern, 0)
	// A text of some thousand characters. (A much longer one is shaped
	// in another way by the text system, and is wider than its sum.)
	long := strings.builder_make()
	defer strings.builder_destroy(&long)
	for i in 0 ..< 600 {
		fmt.sbprintf(&long, "AVATAR%d ", i)
	}
	text := strings.to_string(long)[:4096]
	long_width, long_ok := widths_measure(w, text)
	testing.expect(t, long_ok)
	testing.expect(t, abs(long_width - f64(text_width(text, font))) < 0.01, fmt.tprintf("%v with no shaping, %v shaped", long_width, text_width(text, font)))
	// A font with no trust measures nothing.
	widths_distrust(w)
	_, ok = widths_measure(w, "a")
	testing.expect(t, !ok)
}

// The lines of a text of words with no shaping are the lines that the
// text system breaks it into: the same ends and the same widths.
@(test)
test_the_lines_with_no_shaping_are_the_lines_of_the_text_system :: proc(t: ^testing.T) {
	LETTERS :: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZTVAWY0123456789'\"#&*@=_<>~^`"
	OPEN :: "([{"
	CLOSE :: ".,;:!?)]}"
	fonts := widths_fonts()
	defer release(fonts)
	state := rand.create(5)
	context.random_generator = rand.default_random_generator(&state)
	lines, shaped_lines := 0, 0
	for font in fonts {
		if hand_writing(font) {
			continue
		}
		w := widths_create(font)
		defer widths_destroy(w)
		for _ in 0 ..< 250 {
			b := strings.builder_make(context.temp_allocator)
			for word in 0 ..< 1 + rand.int_max(9) {
				if word > 0 {
					strings.write_byte(&b, ' ')
				}
				letters, open, close := LETTERS, OPEN, CLOSE
				for _ in 0 ..< rand.int_max(4) / 3 {
					strings.write_byte(&b, open[rand.int_max(len(open))])
				}
				for _ in 0 ..< 1 + rand.int_max(9) {
					strings.write_byte(&b, letters[rand.int_max(len(letters))])
				}
				for _ in 0 ..< rand.int_max(5) / 3 {
					strings.write_byte(&b, close[rand.int_max(len(close))])
				}
			}
			s := strings.to_string(b)
			testing.expect(t, widths_breaks_known(s), s)
			each := make([]Advance, len(s), context.temp_allocator)
			if _, ok := widths_measure(w, s, 0, each); !ok {
				continue
			}
			width := f32(20 + rand.int_max(220))
			runs := [1]Run{{start = 0, end = len(s), font = font}}
			p := paragraph_create(s, runs[:])
			defer paragraph_destroy(p)
			for start := 0; start < len(s); {
				line, has := paragraph_next_line(p, start, width)
				testing.expect(t, has)
				defer line_destroy(line)
				end, line_width, known := widths_break(s, each, start, f64(width))
				if !known {
					// A word wider than the room, or a line as wide as it.
					shaped_lines += 1
					break
				}
				lines += 1
				where_ := fmt.tprintf("%q from %d in %v points, font %v", s, start, width, font_family(font, context.temp_allocator))
				testing.expect(t, end == line.end, where_)
				testing.expect(t, abs(f32(line_width) - line.width) < 0.001, where_)
				// A line with no shaping has the numbers of the shaped line
				// when it is shaped.
				unshaped := line_unshaped(start, end, f32(line_width), w.ascent, w.descent)
				testing.expect(t, !line_shaped(unshaped))
				line_restore(&unshaped, p)
				defer line_destroy(unshaped)
				testing.expect(t, line_shaped(unshaped) && !unshaped.unshaped)
				testing.expect_value(t, unshaped.width, line.width)
				testing.expect_value(t, unshaped.ascent, line.ascent)
				testing.expect_value(t, unshaped.descent, line.descent)
				if end != line.end {
					break
				}
				start = end
			}
		}
	}
	testing.expect(t, lines > 5000 && lines > 4 * shaped_lines, fmt.tprintf("%d lines, %d that must be shaped", lines, shaped_lines))
}

// The text system breaks a line at more places than after a space when
// the text has other signs: such a text has no lines with no shaping.
@(test)
test_which_texts_have_lines_with_no_shaping :: proc(t: ^testing.T) {
	for s in ([]string{"word", "two words", "A sentence, with marks. And (brackets) too!", "it's 100 \"quoted\" #tags", "[x] {y}"}) {
		testing.expect(t, widths_breaks_known(s), s)
	}
	for s in ([]string{"", " lead", "trail ", "two  spaces", "well-known", "a/b", "50%", "$5", "a+b", "x . y", "( open", "a.b", "(a)(b)", "a|b", "back\\slash", "é", "tab\there"}) {
		testing.expect(t, !widths_breaks_known(s), s)
	}
}
