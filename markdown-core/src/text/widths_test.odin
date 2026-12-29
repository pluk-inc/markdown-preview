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
	names := []cstring{"Noto Serif", "DejaVu Sans", "DejaVu Serif", "Noto Sans Mono", "Liberation Sans", "Liberation Serif", "Ubuntu Sans", "Noto Sans Display", "Cantarell", "Adwaita Sans", "FreeSans", "Noto Sans CJK JP"}
	when ODIN_OS == .Darwin {
		names = {"Helvetica", "TimesNewRomanPSMT", "Georgia", "Menlo-Regular", "AvenirNext-Regular", "Charter-Roman", "Palatino-Roman", "Futura-Medium", "GillSans", "Baskerville", "Didot", "Zapfino"}
	}
	for name in names {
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
	for s in ([]string{"a\tb", "a\nb", "one two\u2028three", "\x7f", "bad \xff byte", "a עברית", "عربي"}) {
		_, ok := widths_measure(w, s)
		testing.expect(t, !ok, s)
	}
	width, ok := widths_measure(w, "")
	testing.expect(t, ok && width == 0)
	// The ":" of this font is another glyph between capital letters and
	// digits: it is contextual, and "V:V" and a time are sums with it,
	// with no word that is kept.
	for s in ([]string{"V:V", "12:30:07", "To: 10:45", ":", "a : b", "x:"}) {
		sum, _, summed := widths_sum(w, s, {last = -1}, -1, nil)
		testing.expect(t, summed, s)
		testing.expect(t, abs(sum - f64(text_width(s, font))) < 0.001, s)
	}
	when ODIN_OS == .Darwin {
		testing.expect(t, int(':' - WIDTHS_FIRST) in w.contextual)
	}
	testing.expect_value(t, len(w.words), 0)
	when ODIN_OS == .Darwin {
		// Two of them side by side have no sum: a word that is shaped one
		// time.
		_, _, ok = widths_sum(w, "a::b", {last = -1}, -1, nil)
		testing.expect(t, !ok)
		shaped: f64
		shaped, ok = widths_measure(w, "x a::b y a::b")
		testing.expect(t, ok && abs(shaped - f64(text_width("x a::b y a::b", font))) < 0.001)
		testing.expect_value(t, len(w.words), 1)
	}
	// The numbers of each byte give the same sum.
	whole, _ := widths_measure(w, "AVA")
	each: [3]Advance
	widths_measure(w, "AVA", each[:])
	sum: f64
	for one in each {
		sum += one.single + one.kern
		testing.expect(t, !one.fixed)
	}
	testing.expect(t, abs(sum - whole) < 1e-9)
	testing.expect_value(t, each[0].kern, 0)
	// Each byte of a word that was shaped as a whole says so.
	marked: [7]Advance
	widths_measure(w, "a é b", marked[:])
	testing.expect(t, !marked[0].fixed && !marked[1].fixed && marked[2].fixed && marked[3].fixed && !marked[4].fixed)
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

// A text with words that have no sum (not ASCII, another font for a
// character, a glyph that changes beside others) has the width of its
// shaped text: each such word is shaped one time, and its spaces are
// placed by the glyphs beside them.
@(test)
test_words_that_are_shaped_one_time_give_the_width_of_the_shaped_text :: proc(t: ^testing.T) {
	WORDS := []string{"a", "To", "Wave", "AV", "12:30", "To:", "V:V", "10:45:07", "über", "señor", "naïve", "Привет", "мир", "ТОЛСТОЙ", "βήτα", "日本語", "中文", "한국어", "🙂", "✅", "👨‍👩‍👧‍👦", "é", "x²", "→", "“quoted”", "“Привет”", "“βήτα”", "(To)", "\"AV\"", "«Apple»", "“12", "(Հայերեն)", "“ქართული”", "…", "—", "office", "fi", "ﬁ", "ไทย", "1,234.50", "a/b"}
	fonts := widths_fonts()
	defer release(fonts)
	state := rand.create(23)
	context.random_generator = rand.default_random_generator(&state)
	texts, words, most := 0, 0, f64(0)
	for font in fonts {
		if hand_writing(font) {
			continue
		}
		splits := font_splits_scripts(font)
		w := widths_create(font)
		defer widths_destroy(w)
		for _ in 0 ..< 300 {
			b := strings.builder_make(context.temp_allocator)
			for word in 0 ..< 1 + rand.int_max(7) {
				if word > 0 {
					strings.write_byte(&b, ' ')
				}
				strings.write_string(&b, WORDS[rand.int_max(len(WORDS))])
			}
			s := strings.to_string(b)
			each := make([]Advance, len(s), context.temp_allocator)
			width, ok := widths_measure(w, s, each)
			if !ok {
				testing.expect(t, splits && len(s) > WORD_BYTES_MOST && script_turns_after_mark(s), s)
				continue
			}
			shaped := f64(text_width(s, font))
			texts += 1
			most = max(most, abs(width - shaped))
			testing.expect(t, abs(width - shaped) < 0.001, fmt.tprintf("%q is %v wide from its words and %v shaped, in font %v", s, width, shaped, font_family(font, context.temp_allocator)))
			sum: f64
			for one in each {
				sum += one.single + one.kern
			}
			testing.expect(t, abs(sum - width) < 1e-6)
		}
		words += len(w.words)
		// Not more words than the list has, for 300 texts.
		testing.expect(t, splits || len(w.words) <= len(WORDS))
	}
	testing.expect(t, texts > 4000 && words > 300, fmt.tprintf("%d texts, %d words, %v points at most", texts, words, most))
}

@(test)
test_which_texts_have_a_mark_before_a_letter_of_another_script :: proc(t: ^testing.T) {
	for s in ([]string{"Привет “quoted”", "quoted “Привет”", "βήτα (To)", "мир 12:30 — “To”", "Привет“quoted”", "日本語 “quoted”", "мир 1C"}) {
		testing.expect(t, script_turns_after_mark(s), s)
	}
	for s in ([]string{"", "“quoted”", "Привет quoted", "Привет “мир”", "über “quoted”", "“Привет” 12:30", "“Привет” quoted"}) {
		testing.expect(t, !script_turns_after_mark(s), s)
	}
}

// A contextual character (the ":" of the font of the system) between
// each two characters, with characters around the three: the sum is
// the width of the shaped text. All texts of five characters with a
// ":" in the middle, from a list of characters of each kind, in four
// faces; and random texts with some ":" in the other fonts.
@(test)
test_a_contextual_character_has_a_number_between_each_two_characters :: proc(t: ^testing.T) {
	AROUND :: "07T VAao.-:(n"
	system := font_system(.Regular, 15)
	defer font_release(system)
	faces := [4]base.Font{font_sized(system, 15), font_sized(system, 15, true), font_system(.Bold, 15), font_sized(system, 22)}
	texts, refused := 0, 0
	for face in faces {
		defer font_release(face)
		w := widths_create(face)
		defer widths_destroy(w)
		around := AROUND
		for a in 0 ..< len(around) {
			for b in 0 ..< len(around) {
				for c in 0 ..< len(around) {
					for d in 0 ..< len(around) {
						s := string([]u8{around[a], around[b], ':', around[c], around[d]})
						sum, _, summed := widths_sum(w, s, {last = -1}, -1, nil)
						if !summed {
							refused += 1
							continue
						}
						texts += 1
						shaped := f64(text_width(s, face))
						testing.expect(t, abs(sum - shaped) < 0.001, fmt.tprintf("%q is %v as a sum and %v shaped", s, sum, shaped))
					}
				}
			}
		}
		// Only a text with two of them side by side has no sum.
		when ODIN_OS == .Darwin {
			testing.expect(t, len(w.between) > 100 && len(w.between) <= 14 * 14 + 400)
		}
	}
	// 13 by 13 texts of a face have a ":" beside the one in the middle
	// at one side or at the two.
	testing.expect(t, texts > 4 * 24000 && refused < 4 * 5000, fmt.tprintf("%d sums, %d with no sum", texts, refused))
	fonts := widths_fonts()
	defer release(fonts)
	state := rand.create(41)
	context.random_generator = rand.default_random_generator(&state)
	for font in fonts {
		if hand_writing(font) {
			continue
		}
		w := widths_create(font)
		defer widths_destroy(w)
		for _ in 0 ..< 300 {
			buffer: [12]u8
			count := 3 + rand.int_max(9)
			for &b in buffer[:count] {
				marks := ":;.,-/"
				b = rand.int_max(4) == 0 ? marks[rand.int_max(len(marks))] : u8(0x20 + rand.int_max(0x7f - 0x20))
			}
			s := string(buffer[:count])
			if sum, _, summed := widths_sum(w, s, {last = -1}, -1, nil); summed {
				shaped := f64(text_width(s, font))
				testing.expect(t, abs(sum - shaped) < 0.001, fmt.tprintf("%q is %v as a sum and %v shaped, in font %v", s, sum, shaped, font_family(font, context.temp_allocator)))
			}
		}
	}
}

// A font keeps a number of words and no more: when it has them, the
// list starts again, and each word has its width all the same.
@(test)
test_the_words_of_a_font_start_again_when_it_has_its_number :: proc(t: ^testing.T) {
	font := font_system(.Regular, 15)
	defer font_release(font)
	w := widths_create(font)
	defer widths_destroy(w)
	for i in 0 ..< WORDS_MOST + 50 {
		_, ok := widths_measure(w, fmt.tprintf("é%d", i))
		testing.expect(t, ok)
	}
	testing.expect_value(t, len(w.words), 50)
	// A word that went has its width again, a long one has none.
	width, ok := widths_measure(w, "x é7 y")
	testing.expect(t, ok && abs(width - f64(text_width("x é7 y", font))) < 0.001)
	long := strings.repeat("é", WORD_BYTES_MOST, context.temp_allocator)
	_, ok = widths_measure(w, long)
	testing.expect(t, !ok)
}

// The lines of a text of words with no shaping are the lines that the
// text system breaks it into: the same ends and the same widths.
@(test)
test_the_lines_with_no_shaping_are_the_lines_of_the_text_system :: proc(t: ^testing.T) {
	LETTERS :: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZTVAWY01234567890123456789012345678901234567890123456789'\"#&*@=_<>~^`"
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
				for letter in 0 ..< 1 + rand.int_max(9) {
					// A mark in the word, between two of its letters.
					next := letters[rand.int_max(len(letters))]
					if letter > 0 && rand.int_max(8) == 0 {
						inner := ".,:--"
						mark := inner[rand.int_max(len(inner))]
						// A "-" only between two letters or two digits.
						before := b.buf[len(b.buf) - 1]
						if mark != '-' || (is_letter(before) && is_letter(next)) || (is_digit(before) && is_digit(next)) {
							strings.write_byte(&b, mark)
						}
					}
					strings.write_byte(&b, next)
				}
				for _ in 0 ..< rand.int_max(5) / 3 {
					strings.write_byte(&b, close[rand.int_max(len(close))])
				}
			}
			s := strings.to_string(b)
			testing.expect(t, widths_breaks_known(s), s)
			each := make([]Advance, len(s), context.temp_allocator)
			if _, ok := widths_measure(w, s, each); !ok {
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
					// A line as wide as its room, or a break in a word that
					// was shaped as a whole.
					shaped_lines += 1
					break
				}
				lines += 1
				where_ := fmt.tprintf("%q from %d in %v points, font %v: end %d and %v wide, the text system %d and %v", s, start, width, font_family(font, context.temp_allocator), end, line_width, line.end, line.width)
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
	for s in ([]string{"word", "two words", "A sentence, with marks. And (brackets) too!", "it's 100 \"quoted\" #tags", "[x] {y}", "at 12:30 and 10:45:07", "1,234.50 of a.b", "file.md", "a well-known file-name.md", "2026-12-05 10:22:43", "1-2"}) {
		testing.expect(t, widths_breaks_known(s), s)
	}
	for s in ([]string{"", " lead", "trail ", "two  spaces", "-5", "a--b", "end-", "a-(b)", "a-1", "1-a", "a/b", "50%", "$5", "a+b", "x . y", "( open", "a..b", "a.)b", "a!b", "(a)(b)", "a|b", "back\\slash", "é", "tab\there"}) {
		testing.expect(t, !widths_breaks_known(s), s)
	}
}
