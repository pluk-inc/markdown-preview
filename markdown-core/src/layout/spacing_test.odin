package layout

import "../base"
import "../document"
import "../text"
import "core:fmt"
import "core:testing"

// The reader's character and word spacing (`Style.letter_spacing`,
// `word_spacing`): a line of text is wider by the room after each
// character and the more room after each space; code is as wide as with
// none.
@(test)
test_spacing_widens_text_but_not_code :: proc(t: ^testing.T) {
	source := "abc def\n\n```\nabc def\n```\n\n# abc def\n"
	widths: [2][3]f32 // [spacing][text, code, heading]
	for spaced in 0 ..< 2 {
		doc := document.parse(source)
		style := base.Style {
			body_font    = text.font_system(.Regular, 15),
			bold_font    = text.font_system(.Bold, 15),
			heading_font = text.font_system(.Semibold, 15),
			code_font    = text.font_system(.Mono, 15),
			body_size    = 15,
			line_height  = 1.6,
			page_padding = 40,
		}
		if spaced == 1 {
			style.letter_spacing, style.word_spacing = 0.1, 0.2
		}
		l: Layout
		begin(&l, &doc, style, 600)
		lay_out(&l, -1e30, 1e9, 0)
		testing.expect_value(t, check(&l), "")
		part := &l.parts[0]
		// The text of the paragraph is the first, the code the second, the
		// heading the third.
		for line in part.lines {
			if line.para <= 2 {
				widths[spaced][line.para] = line.line.width
			}
		}
		destroy(&l)
		document.destroy(&doc)
		for font in ([4]base.Font{style.body_font, style.bold_font, style.heading_font, style.code_font}) {
			text.font_release(font)
		}
	}
	// 1.5 points after each of the seven characters (the last one too or
	// not) and 3 more after the space.
	more := widths[1][0] - widths[0][0]
	testing.expect(t, more >= 6 * 1.5 + 3 - 0.01 && more <= 7 * 1.5 + 3 + 0.01, fmt.tprintf("text %v wider", more))
	testing.expect_value(t, widths[1][1], widths[0][1])
	// A heading has the room of the size of body text, as the web page
	// gives it: as much more as the paragraph.
	heading := widths[1][2] - widths[0][2]
	testing.expect(t, abs(heading - more) < 0.01, fmt.tprintf("heading %v wider, text %v", heading, more))
}

// An image has none of the reader's spacing, also in the room after it
// before inline code: a line of an image and code is as wide as with
// none.
@(test)
test_spacing_adds_nothing_after_an_image :: proc(t: ^testing.T) {
	widths: [2]f32
	for spaced in 0 ..< 2 {
		doc := document.parse("![a](p.png)`code`\n")
		style := base.Style {
			body_font    = text.font_system(.Regular, 15),
			bold_font    = text.font_system(.Bold, 15),
			heading_font = text.font_system(.Semibold, 15),
			code_font    = text.font_system(.Mono, 15),
			body_size    = 15,
			line_height  = 1.6,
			page_padding = 40,
		}
		if spaced == 1 {
			style.letter_spacing = 0.1
		}
		l: Layout
		begin(&l, &doc, style, 600)
		lay_out(&l, -1e30, 1e9, 0)
		testing.expect_value(t, check(&l), "")
		widths[spaced] = l.parts[0].lines[0].line.width
		destroy(&l)
		document.destroy(&doc)
		for font in ([4]base.Font{style.body_font, style.bold_font, style.heading_font, style.code_font}) {
			text.font_release(font)
		}
	}
	testing.expect_value(t, widths[1], widths[0])
}
