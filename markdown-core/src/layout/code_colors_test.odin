package layout

import "../base"
import "../document"
import "../extension"
import "../text"
import "core:math"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:testing"

// A color extension for the tests: each run of digits is a number, the
// word "let" a keyword, and the word "nil" a builtin. It knows the
// language of the figures of the tests too (figures_test.odin), one
// language whose calls it counts, which one test only has, and one in
// which a number is a keyword: other runs for the same text. In its
// language of flags, the word "em" is italic with no role, the word
// "both" bold and italic, and a line that starts with "+" or "-" is
// all a line that a diff adds (a variable) or takes out (a string).
test_color_runs :: proc(language, source: string, runs: ^[dynamic]extension.Run) {
	if language == "colors-count" {
		sync.atomic_add(&test_color_calls, 1)
	}
	if language == "colors-flags" {
		for i := 0; i < len(source); {
			end := i
			for end < len(source) && source[end] != '\n' {
				end += 1
			}
			line := source[i:end]
			switch {
			case len(line) > 0 && line[0] == '+':
				append(runs, extension.Run{start = u32(i), end = u32(end), role = .Variable, flags = {.Added}})
			case len(line) > 0 && line[0] == '-':
				append(runs, extension.Run{start = u32(i), end = u32(end), role = .String, flags = {.Deleted}})
			case:
				for word in ([?]string{"em", "both", "let"}) {
					at := strings.index(line, word)
					if at < 0 {
						continue
					}
					flags: extension.Run_Flags = word == "em" ? {.Italic} : word == "both" ? {.Bold, .Italic} : {.Bold}
					append(runs, extension.Run{start = u32(i + at), end = u32(i + at + len(word)), role = word == "let" ? .Keyword : .Plain, flags = flags})
				}
				// In the order of the text.
				slice.sort_by(runs[:], proc(a, b: extension.Run) -> bool {return a.start < b.start})
			}
			i = end + 1
		}
		return
	}
	letter :: proc(c: u8) -> bool {
		return c >= 'a' && c <= 'z'
	}
	for i := 0; i < len(source); {
		start := i
		switch {
		case source[i] >= '0' && source[i] <= '9':
			for i < len(source) && source[i] >= '0' && source[i] <= '9' {
				i += 1
			}
			append(runs, extension.Run{start = u32(start), end = u32(i), role = language == "colors-words" ? .Keyword : .Number})
		case letter(source[i]):
			for i < len(source) && letter(source[i]) {
				i += 1
			}
			switch source[start:i] {
			case "let":
				append(runs, extension.Run{start = u32(start), end = u32(i), role = .Keyword, flags = {.Bold}})
			case "nil":
				append(runs, extension.Run{start = u32(start), end = u32(i), role = .Builtin})
			}
		case:
			i += 1
		}
	}
}

test_color_calls: int

// The color extensions of all tests of the package: each test that sets
// them sets these.
TEST_COLORS := [?]extension.Colors{{name = "test", languages = {"colors-test", "colors-count", "colors-words", "colors-flags", "figure-test"}, runs = test_color_runs}}

TEXT :: base.Color{10, 20, 30, 255}
SOFT :: base.Color{90, 90, 90, 255}
KEYWORD :: base.Color{200, 0, 0, 255}
NUMBER :: base.Color{0, 0, 200, 255}
VARIABLE :: base.Color{0, 150, 0, 255}
STRING :: base.Color{150, 0, 150, 255}

// A document with its layout and the colors of its code, for the tests
// of code blocks (this file and code_header_test.odin).
Code_Fixture :: struct {
	doc:    document.Document,
	style:  base.Style,
	page:   Layout,
	colors: Code_Colors,
}

code_setup :: proc(f: ^Code_Fixture, source: string, width: f32 = 600, reveal: Maybe(int) = nil, zoom: f64 = 1) {
	extension.use_colors(TEST_COLORS[:])
	f.doc = document.parse_owned(slice.clone(transmute([]u8)source), reveal)
	size := f32(15 * zoom)
	f.style = base.Style {
		body_font    = text.font_system(.Regular, size),
		bold_font    = text.font_system(.Bold, size),
		heading_font = text.font_system(.Semibold, size),
		code_font    = text.font_system(.Mono, size),
		body_size    = f64(size),
		line_height  = 1.6,
		page_padding = 40,
		text         = TEXT,
		secondary    = SOFT,
		zoom         = zoom,
	}
	// The builtin has no color: alpha 0.
	f.style.code[int(extension.Role.Keyword) - 1] = KEYWORD
	f.style.code[int(extension.Role.Number) - 1] = NUMBER
	f.style.code[int(extension.Role.Variable) - 1] = VARIABLE
	f.style.code[int(extension.Role.String) - 1] = STRING
	f.page.colors = &f.colors
	begin(&f.page, &f.doc, f.style, width)
	lay_out(&f.page, -1e30, 1e30, 0)
}

code_teardown :: proc(f: ^Code_Fixture) {
	destroy(&f.page)
	code_colors_destroy(&f.colors)
	document.destroy(&f.doc)
	for font in ([4]base.Font{f.style.body_font, f.style.bold_font, f.style.heading_font, f.style.code_font}) {
		text.font_release(font)
	}
}

// Makes the document of a fixture the one of another source, in place,
// as the owner of a document does it.
@(private = "file")
change_to :: proc(f: ^Code_Fixture, source: string) {
	change := document.apply(&f.doc, document.edit_between(f.doc.source, source))
	code_colors_moved(&f.colors, change)
	apply_change(&f.page, change)
	lay_out(&f.page, -1e30, 1e30, 0)
}

// The colors of the glyphs that the page shows, in the order of its
// text. A space has no glyph. Without the glyphs of the labels of the
// code cards, which are no text of the document, unless `labels`.
shown_colors :: proc(l: ^Layout, labels := false) -> [dynamic]base.Color {
	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, 2)
	rects, glyphs: [dynamic]base.Quad
	scratch: text.Glyph_Buffer
	defer delete(rects)
	defer delete(glyphs)
	defer text.glyph_buffer_destroy(&scratch)
	display(l, &cache, 0, 1e30, 0, &rects, &glyphs, &scratch)
	colors := make([dynamic]base.Color, 0, len(glyphs), context.temp_allocator)
	SCALE :: 2
	glyph: for quad in glyphs {
		if !labels {
			x, y := quad.pos.x + quad.size.x / 2, f64(quad.pos.y + quad.size.y / 2)
			for &part in l.parts {
				for line in part.lines {
					if part.paras[line.para].unsourced != .Label {
						continue
					}
					top := (part.top + f64(line.top)) * SCALE
					if y >= top && y < top + f64(line.height) * SCALE && x >= line.x * SCALE - 2 && x <= (line.x + line.line.width) * SCALE + 2 {
						continue glyph
					}
				}
			}
		}
		append(&colors, quad.color)
	}
	return colors
}

// Compares the colors of the page with a pattern: a letter for each
// glyph, `k` a keyword, `n` a number, `.` the color of the text, `s` the
// soft color.
@(private = "file")
expect_colors :: proc(t: ^testing.T, l: ^Layout, pattern: string, loc := #caller_location) {
	colors := shown_colors(l)
	got := strings.builder_make(context.temp_allocator)
	for color in colors {
		switch color {
		case KEYWORD:
			strings.write_byte(&got, 'k')
		case NUMBER:
			strings.write_byte(&got, 'n')
		case TEXT:
			strings.write_byte(&got, '.')
		case SOFT:
			strings.write_byte(&got, 's')
		case:
			strings.write_byte(&got, '?')
		}
	}
	testing.expect_value(t, strings.to_string(got), pattern, loc)
}

@(test)
test_the_glyphs_of_code_have_the_colors_of_their_roles :: proc(t: ^testing.T) {
	f: Code_Fixture
	// An empty line has no record: the line after it starts at its own
	// byte of the text.
	code_setup(&f, "```colors-test\nlet x1=22\n\nab7 let\n```\n")
	defer code_teardown(&f)
	expect_colors(t, &f.page, "kkk.n.nn" + "..nkkk")
	testing.expect_value(t, len(f.colors.blocks), 1)
	// A part of the page that starts in the block: the runs are found
	// from the line that shows first.
	part := &f.page.parts[0]
	last := part.lines[len(part.lines) - 1]
	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, 2)
	rects, glyphs: [dynamic]base.Quad
	scratch: text.Glyph_Buffer
	defer delete(rects)
	defer delete(glyphs)
	defer text.glyph_buffer_destroy(&scratch)
	display(&f.page, &cache, part.top + f64(last.top) + 1, 1e30, 0, &rects, &glyphs, &scratch)
	testing.expect_value(t, len(glyphs), 6)
	if len(glyphs) == 6 {
		testing.expect_value(t, glyphs[1].color, TEXT)
		testing.expect_value(t, glyphs[2].color, NUMBER)
		testing.expect_value(t, glyphs[3].color, KEYWORD)
	}
}

@(test)
test_the_name_of_a_language_is_in_any_case_of_letters :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "```Colors-Test\nlet 1\n```\n")
	defer code_teardown(&f)
	expect_colors(t, &f.page, "kkkn")
}

@(test)
test_code_of_no_language_or_one_that_nothing_knows_is_plain :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "```\nlet 1\n```\n\n```other\nlet 2\n```\n\n    let 3\n")
	defer code_teardown(&f)
	expect_colors(t, &f.page, "...." + "...." + "....")
	testing.expect_value(t, len(f.colors.blocks), 0)
}

@(test)
test_a_page_with_no_list_of_colors_shows_code_plain :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "```colors-test\nlet 1\n```\n")
	defer code_teardown(&f)
	f.page.colors = nil
	begin(&f.page, &f.doc, f.style, 600)
	lay_out(&f.page, -1e30, 1e30, 0)
	expect_colors(t, &f.page, "....")
}

@(test)
test_a_color_with_no_alpha_is_the_color_of_the_text :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "```colors-test\nnil 1 nil\n```\n")
	defer code_teardown(&f)
	// The builtin has a run, and no color in the style.
	testing.expect_value(t, len(f.colors.blocks[0].runs), 3)
	expect_colors(t, &f.page, "...n...")
}

@(test)
test_an_edit_in_a_code_block_gives_its_new_colors :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "```colors-test\nlet ab\n```\n")
	defer code_teardown(&f)
	expect_colors(t, &f.page, "kkk..")
	// A digit is typed.
	change_to(&f, "```colors-test\nlet a1b\n```\n")
	expect_colors(t, &f.page, "kkk.n.")
	testing.expect_value(t, len(f.colors.blocks), 1)
	// The keyword is no keyword any more.
	change_to(&f, "```colors-test\nlett a1b\n```\n")
	expect_colors(t, &f.page, "....." + "n.")
	// Another language, which nothing knows: no runs are kept.
	change_to(&f, "```other\nlett a1b\n```\n")
	expect_colors(t, &f.page, "....." + "..")
	testing.expect_value(t, len(f.colors.blocks), 0)
}

@(test)
test_the_runs_of_a_block_are_made_one_time :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "One.\n\n```colors-count\nlet 1\n```\n\nTwo.\n")
	defer code_teardown(&f)
	testing.expect_value(t, sync.atomic_load(&test_color_calls), 1)
	// Two display lists.
	expect_colors(t, &f.page, "...." + "kkkn" + "....")
	expect_colors(t, &f.page, "...." + "kkkn" + "....")
	// A new layout of the same document, at another width.
	begin(&f.page, &f.doc, f.style, 400)
	lay_out(&f.page, -1e30, 1e30, 0)
	expect_colors(t, &f.page, "...." + "kkkn" + "....")
	// An edit of the text above the block.
	change_to(&f, "One!\n\n```colors-count\nlet 1\n```\n\nTwo.\n")
	expect_colors(t, &f.page, "...." + "kkkn" + "....")
	// A block more above it: the block has another number.
	change_to(&f, "Zero.\n\nOne!\n\n```colors-count\nlet 1\n```\n\nTwo.\n")
	expect_colors(t, &f.page, "....." + "...." + "kkkn" + "....")
	testing.expect_value(t, f.colors.blocks[0].block, 2)
	// And a block fewer.
	change_to(&f, "One!\n\n```colors-count\nlet 1\n```\n\nTwo.\n")
	expect_colors(t, &f.page, "...." + "kkkn" + "....")
	testing.expect_value(t, f.colors.blocks[0].block, 1)
	// An edit below it.
	change_to(&f, "One!\n\n```colors-count\nlet 1\n```\n\nTwo?\n")
	expect_colors(t, &f.page, "...." + "kkkn" + "....")
	testing.expect_value(t, sync.atomic_load(&test_color_calls), 1)
	// An edit in it makes its runs again.
	change_to(&f, "One!\n\n```colors-count\nlet 12\n```\n\nTwo?\n")
	expect_colors(t, &f.page, "...." + "kkknn" + "....")
	testing.expect_value(t, sync.atomic_load(&test_color_calls), 2)
	// A text with no run is read one time too, not for each layout.
	change_to(&f, "One!\n\n```colors-count\n--\n```\n\nTwo?\n")
	begin(&f.page, &f.doc, f.style, 500)
	lay_out(&f.page, -1e30, 1e30, 0)
	expect_colors(t, &f.page, "...." + ".." + "....")
	testing.expect_value(t, sync.atomic_load(&test_color_calls), 3)
	testing.expect_value(t, len(f.colors.blocks), 1)
	testing.expect_value(t, len(f.colors.blocks[0].runs), 0)
}

@(test)
test_a_block_that_goes_takes_its_runs :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "```colors-test\n1\n```\n\nText.\n\n```colors-test\nlet\n```\n\n```colors-test\n22\n```\n")
	defer code_teardown(&f)
	testing.expect_value(t, len(f.colors.blocks), 3)
	// The block in the middle goes.
	change_to(&f, "```colors-test\n1\n```\n\nText.\n\n```colors-test\n22\n```\n")
	testing.expect_value(t, len(f.colors.blocks), 2)
	testing.expect_value(t, f.colors.blocks[1].block, 2)
	expect_colors(t, &f.page, "n" + "....." + "nn")
	// All of the document is another one.
	change_to(&f, "Other.\n")
	testing.expect_value(t, len(f.colors.blocks), 0)
	expect_colors(t, &f.page, "......")
}

@(test)
test_runs_of_a_text_of_another_length_are_not_shown :: proc(t: ^testing.T) {
	// A change that the list of colors was not told of: the runs of the
	// block are of a shorter text, and the layout makes them again.
	f: Code_Fixture
	code_setup(&f, "```colors-test\nlet ab\n```\n")
	defer code_teardown(&f)
	change := document.apply(&f.doc, document.edit_between(f.doc.source, "```colors-test\na1b let 2\n```\n"))
	apply_change(&f.page, change)
	lay_out(&f.page, -1e30, 1e30, 0)
	expect_colors(t, &f.page, ".n.kkkn")
	testing.expect_value(t, len(f.colors.blocks), 1)
}

@(test)
test_code_in_a_quote_has_its_colors :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "> ```colors-test\n> let x 1\n> ```\n")
	defer code_teardown(&f)
	// Its plain text is the soft text of a quote.
	expect_colors(t, &f.page, "kkksn")
}

@(test)
test_code_of_a_checked_task_is_soft :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "- [x] a\n\n  ```colors-test\n  let 1\n  ```\n")
	defer code_teardown(&f)
	testing.expect(t, document.block_at(&f.doc, 1).done)
	colors := shown_colors(&f.page)
	soft := done_color(&f.page)
	testing.expect_value(t, len(colors), 5)
	for color in colors {
		testing.expect_value(t, color, soft)
	}
	// Not checked: its colors.
	change_to(&f, "- [ ] a\n\n  ```colors-test\n  let 1\n  ```\n")
	expect_colors(t, &f.page, "." + "kkkn")
}

@(test)
test_html_that_shows_as_its_source_is_plain :: proc(t: ^testing.T) {
	f: Code_Fixture
	// With the caret in it.
	code_setup(&f, "<p align=\"center\">let 1</p>\n", reveal = 3)
	defer code_teardown(&f)
	testing.expect(t, document.block_at(&f.doc, 0).card)
	colors := shown_colors(&f.page)
	testing.expect(t, len(colors) > 4)
	for color in colors {
		testing.expect(t, color == TEXT || color == SOFT)
	}
}

@(test)
test_a_code_block_with_too_much_text_has_no_colors :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "```colors-test\n")
	for strings.builder_len(b) <= CODE_COLORS_MOST + 16 {
		strings.write_string(&b, "let 1234\n")
	}
	strings.write_string(&b, "```\n")
	f: Code_Fixture
	extension.use_colors(TEST_COLORS[:])
	f.doc = document.parse(strings.to_string(b))
	defer document.destroy(&f.doc)
	defer code_colors_destroy(&f.colors)
	block := document.block_at(&f.doc, 0)
	testing.expect(t, len(block.text.bytes) > CODE_COLORS_MOST)
	code_colors_want(&f.colors, 0, block)
	testing.expect_value(t, len(f.colors.blocks), 0)
	runs, _ := code_colors_of(&f.colors, 0, block)
	testing.expect_value(t, len(runs), 0)
}

@(test)
test_the_run_after_a_byte :: proc(t: ^testing.T) {
	runs := []extension.Run{{start = 2, end = 4, role = .Number}, {start = 4, end = 5, role = .Keyword}, {start = 9, end = 12, role = .Number}}
	for index in 0 ..< 14 {
		// The loop over each run.
		want := len(runs)
		for run, i in runs {
			if int(run.end) > index {
				want = i
				break
			}
		}
		testing.expect_value(t, code_run_after(runs, index), want)
	}
	testing.expect_value(t, code_run_after(nil, 3), 0)
}

// Another language in the line of the fence, with the same code: the
// block is another one for the layout, and its runs are made again from
// the new language. A language that nothing knows, and no language, give
// no runs.
@(test)
test_another_language_of_the_same_code_gives_new_runs :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "Text\n\n```other\nlet 1\n```\n\nAfter\n")
	defer code_teardown(&f)
	expect_colors(t, &f.page, "...." + "...." + ".....")
	testing.expect_value(t, len(f.colors.blocks), 0)
	// As the owner of a document does it for the label of the card.
	rename :: proc(t: ^testing.T, f: ^Code_Fixture, name: string) {
		edit, ok := document.language_edit(&f.doc, 1, name)
		testing.expect(t, ok)
		change := document.apply(&f.doc, edit)
		code_colors_moved(&f.colors, change)
		apply_change(&f.page, change)
		lay_out(&f.page, -1e30, 1e30, 0)
		testing.expect_value(t, check(&f.page), "")
		testing.expect_value(t, string(f.doc.parts[0].blocks[1].text.bytes[:]), "let 1")
	}
	rename(t, &f, "colors-test")
	expect_colors(t, &f.page, "...." + "kkkn" + ".....")
	testing.expect_value(t, len(f.colors.blocks), 1)
	// A language that the extension knows too: the runs are the ones
	// of that language, not the ones of the language before.
	rename(t, &f, "colors-words")
	expect_colors(t, &f.page, "...." + "kkkk" + ".....")
	testing.expect_value(t, len(f.colors.blocks), 1)
	rename(t, &f, "other")
	expect_colors(t, &f.page, "...." + "...." + ".....")
	testing.expect_value(t, len(f.colors.blocks), 0)
	rename(t, &f, "colors-test")
	expect_colors(t, &f.page, "...." + "kkkn" + ".....")
	rename(t, &f, "")
	expect_colors(t, &f.page, "...." + "...." + ".....")
	testing.expect_value(t, len(f.colors.blocks), 0)
	testing.expect_value(t, string(f.doc.source), "Text\n\n```\nlet 1\n```\n\nAfter\n")
}

// The kinds of the fonts of the glyphs of the lines of code of a page,
// a letter for each glyph (a space has one here): `.` the font of code,
// `b` its semibold, `i` its italic, `x` the two.
@(private = "file")
shown_fonts :: proc(l: ^Layout) -> string {
	got := strings.builder_make(context.temp_allocator)
	buffer: text.Glyph_Buffer
	defer text.glyph_buffer_destroy(&buffer)
	for &part, p in l.parts {
		for i in 0 ..< len(part.lines) {
			if !part.paras[part.lines[i].para].mono {
				continue
			}
			text.line_glyphs(shaped_line(l, p, i).line, &buffer)
			for run in buffer.runs {
				heavy, italic := text.font_is_heavy(run.font), text.font_is_italic(run.font)
				for _ in run.first ..< run.end {
					strings.write_byte(&got, heavy && italic ? 'x' : heavy ? 'b' : italic ? 'i' : '.')
				}
			}
		}
	}
	return strings.to_string(got)
}

// The tints that the page shows: the rectangles of a color with the
// alpha of a tint, down the page.
@(private = "file")
shown_tints :: proc(l: ^Layout, color: base.Color, scale: f32 = 2) -> [dynamic]base.Quad {
	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, scale)
	rects, glyphs: [dynamic]base.Quad
	scratch: text.Glyph_Buffer
	defer delete(rects)
	defer delete(glyphs)
	defer text.glyph_buffer_destroy(&scratch)
	display(l, &cache, 0, 1e30, 0, &rects, &glyphs, &scratch)
	tint := color
	tint.a = 31 // 12 % of 255
	found := make([dynamic]base.Quad, context.temp_allocator)
	for quad in rects {
		if quad.color == tint {
			append(&found, quad)
		}
	}
	return found
}

@(test)
test_a_bold_or_italic_run_of_code_has_that_font :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "```colors-flags\nlet a em\nboth b\nplain\n```\n")
	defer code_teardown(&f)
	testing.expect_value(t, shown_fonts(&f.page), "bbb...ii" + "xxxx.." + ".....")
	// The color of a run with a flag is the one of its role, as before.
	expect_colors(t, &f.page, "kkk..." + "....." + ".....")
	// The same fonts for lines that were released and are shaped again.
	keep(&f.page, 1e9, 1e9 + 1)
	testing.expect(t, f.page.parts[0].paras[0].handle == nil || !f.page.parts[0].paras[0].mono)
	testing.expect_value(t, shown_fonts(&f.page), "bbb...ii" + "xxxx.." + ".....")
}

@(test)
test_code_with_no_flag_has_one_font :: proc(t: ^testing.T) {
	f: Code_Fixture
	// Runs with colors and no flag: each line is one run of glyphs.
	code_setup(&f, "```colors-test\nab 12 nil\n```\n")
	defer code_teardown(&f)
	testing.expect_value(t, f.colors.blocks[0].flags, extension.Run_Flags{})
	testing.expect_value(t, shown_fonts(&f.page), ".........")
}

@(test)
test_typing_in_a_bold_run_keeps_its_font :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "```colors-flags\na em b\n```\n")
	defer code_teardown(&f)
	testing.expect_value(t, shown_fonts(&f.page), "..ii..")
	change_to(&f, "```colors-flags\nab em b\n```\n")
	testing.expect_value(t, shown_fonts(&f.page), "...ii..")
	// A letter typed at the end of the run is plain.
	change_to(&f, "```colors-flags\nab emx b\n```\n")
	testing.expect_value(t, shown_fonts(&f.page), "...ii...")
	change_to(&f, "```colors-flags\nab e b\n```\n")
	testing.expect_value(t, shown_fonts(&f.page), "......")
}

@(test)
test_bold_code_outside_a_card_of_colors_is_plain :: proc(t: ^testing.T) {
	f: Code_Fixture
	// The code of a language that no extension knows.
	code_setup(&f, "```other\nlet em\n```\n")
	defer code_teardown(&f)
	testing.expect_value(t, shown_fonts(&f.page), "......")
}

@(test)
test_a_line_of_a_diff_has_a_tint_behind_its_text :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "```colors-flags\n context\n+added line\n-gone\n```\n")
	defer code_teardown(&f)
	// The text has the colors of the roles.
	colors := shown_colors(&f.page)
	testing.expect_value(t, colors[7], VARIABLE)
	testing.expect_value(t, colors[len(colors) - 1], STRING)
	added, deleted := shown_tints(&f.page, VARIABLE), shown_tints(&f.page, STRING)
	testing.expect_value(t, len(added), 1)
	testing.expect_value(t, len(deleted), 1)
	if len(added) != 1 || len(deleted) != 1 {
		return
	}
	// As wide as the text of the line, from its start, not as the card;
	// as high as the font, not as the line.
	part := &f.page.parts[0]
	box := part.boxes[0]
	lines := part.lines[box.line_first:box.line_end]
	line := lines[len(lines) - 2]
	testing.expect_value(t, added[0].pos.x, math.round(line.x * 2))
	testing.expect_value(t, added[0].size.x, math.round((line.x + line.line.width) * 2) - math.round(line.x * 2))
	ascent, descent, _ := text.font_metrics(font(&f.page, .Mono, f.page.m.code_size))
	high := (math.round(ascent) + math.round(descent)) * 2
	testing.expect(t, abs(added[0].size.y - high) <= 1)
	testing.expect(t, added[0].size.y < line.height * 2)
	testing.expect(t, f64(added[0].pos.y) >= (part.top + f64(line.top)) * 2)
	testing.expect(t, f64(added[0].pos.y + added[0].size.y) <= (part.top + f64(line.top + line.height)) * 2)
	testing.expect(t, deleted[0].pos.y > added[0].pos.y + added[0].size.y)
	testing.expect(t, deleted[0].size.x < added[0].size.x)
}

@(test)
test_a_wrapped_line_of_a_diff_has_a_tint_on_each_of_its_lines :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "```colors-flags\n+one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen\n```\n", 300)
	defer code_teardown(&f)
	// Not wrapped: one tint, which shows only in the card.
	part := &f.page.parts[0]
	card, _ := code_card(part, part.boxes[0])
	tints := shown_tints(&f.page, VARIABLE)
	testing.expect_value(t, len(tints), 1)
	if len(tints) == 1 {
		testing.expect(t, tints[0].pos.x + tints[0].size.x <= math.round((card.x + card.w) * 2))
	}
	found, ok := code_block_at(&f.page, card.x + 5, part.top + f64(card.y) + 5)
	testing.expect(t, ok)
	// Moved to its end: cut at the left edge of the card.
	testing.expect(t, code_scroll_to(&f.page, found.key, found.most_x))
	tints = shown_tints(&f.page, VARIABLE)
	testing.expect_value(t, len(tints), 1)
	if len(tints) == 1 {
		testing.expect_value(t, tints[0].pos.x, math.round(card.x * 2))
	}
	testing.expect(t, code_set_wrapped(&f.page, found.key, true))
	lay_out(&f.page, -1e30, 1e30, 0)
	part = &f.page.parts[0]
	count := 0
	for line in part.lines {
		count += int(part.paras[line.para].mono)
	}
	testing.expect(t, count > 1)
	testing.expect_value(t, len(shown_tints(&f.page, VARIABLE)), count)
}

@(test)
test_a_diff_in_a_quote_and_in_a_checked_task :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "> ```colors-flags\n> +a\n> ```\n")
	testing.expect_value(t, len(shown_tints(&f.page, VARIABLE)), 1)
	code_teardown(&f)
	// The code of a checked task has no colors, and no tint.
	f = {}
	code_setup(&f, "- [x] a\n\n  ```colors-flags\n  +a\n  ```\n")
	defer code_teardown(&f)
	testing.expect_value(t, len(shown_tints(&f.page, VARIABLE)), 0)
	change_to(&f, "- [ ] a\n\n  ```colors-flags\n  +a\n  ```\n")
	testing.expect_value(t, len(shown_tints(&f.page, VARIABLE)), 1)
}
