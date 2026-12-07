package layout

import "../base"
import "../document"
import "../text"
import "core:fmt"
import "core:testing"

// The reader's alignment of text (`Style.text_align`): the lines of a
// paragraph stand at the left, in the middle, or at the right of the
// column, or each but the last one is as wide as the column; a block
// that HTML aligns, and code, keep their own place.
@(test)
test_the_reader_aligns_paragraphs_but_not_html_or_code :: proc(t: ^testing.T) {
	source := "A paragraph with words enough to go over some lines of a column that is narrow, and some more words after them, so that it has three lines or more in all.\n\nShort.\n\n<p align=\"right\">To the right</p>\n\n```\ncode\n```\n"
	for setting in 0 ..= 4 {
		doc := document.parse(source)
		style := base.Style {
			body_font    = text.font_system(.Regular, 15),
			bold_font    = text.font_system(.Bold, 15),
			heading_font = text.font_system(.Semibold, 15),
			code_font    = text.font_system(.Mono, 15),
			body_size    = 15,
			line_height  = 1.6,
			page_padding = 40,
			text_align   = base.Text_Align(setting),
		}
		l: Layout
		begin(&l, &doc, style, 360)
		lay_out(&l, -1e30, 1e9, 0)
		part := &l.parts[0]
		left, room := l.column_x, l.column
		what := fmt.tprintf("setting %d", setting)
		// The lines of a text of the part, in the order of the texts:
		// 0 the paragraph, 1 the short one, 2 the HTML, 3 the code.
		lines_of :: proc(part: ^Part, para: int) -> (lines: [dynamic]Line) {
			lines.allocator = context.temp_allocator
			for line in part.lines {
				if int(line.para) == para {
					append(&lines, line)
				}
			}
			return
		}
		near :: proc(a, b: f32) -> bool {return abs(a - b) < 0.01}
		paragraph := lines_of(part, 0)
		testing.expect(t, len(paragraph) >= 3, what)
		for line, i in paragraph {
			last := i == len(paragraph) - 1
			switch setting {
			case 0, 1:
				testing.expect(t, near(line.x, left) && !line.line.justified, what)
			case 2:
				testing.expect(t, near(line.x, left + (room - line.line.width) / 2), what)
			case 3:
				testing.expect(t, near(line.x + line.line.width, left + room), what)
			case 4:
				testing.expect(t, near(line.x, left), what)
				testing.expect_value(t, line.line.justified, !last)
				if !last {
					testing.expect(t, near(line.line.width, room), what)
				}
			}
		}
		// HTML that says where its lines stand, and code, keep it.
		for line in lines_of(part, 2) {
			testing.expect(t, near(line.x + line.line.width, left + room), what)
		}
		for line in lines_of(part, 3) {
			testing.expect(t, !line.line.justified && near(line.x, left + CODE_PAD), what)
		}
		// A justified line that is released, as far from the view, is
		// as wide and justified again when it is shaped again.
		if setting == 4 {
			// The first line of the paragraph, in the layout's records.
			line := &part.lines[0].line
			width := line.width
			text.line_release(line)
			text.line_restore(line, part.paras[part.lines[0].para].handle)
			testing.expect(t, line.justified && near(line.width, width) && near(line.width, room), what)
		}
		destroy(&l)
		document.destroy(&doc)
		for font in ([4]base.Font{style.body_font, style.bold_font, style.heading_font, style.code_font}) {
			text.font_release(font)
		}
	}
}

// HTML that says "left" keeps it too: a reader's alignment of the right
// does not move it.
@(test)
test_html_that_says_left_stays_left :: proc(t: ^testing.T) {
	doc := document.parse("<p align=\"left\">Left by its tag</p>\n")
	defer document.destroy(&doc)
	style := base.Style {
		body_font    = text.font_system(.Regular, 15),
		bold_font    = text.font_system(.Bold, 15),
		heading_font = text.font_system(.Semibold, 15),
		code_font    = text.font_system(.Mono, 15),
		body_size    = 15,
		line_height  = 1.6,
		page_padding = 40,
		text_align   = .Right,
	}
	defer for font in ([4]base.Font{style.body_font, style.bold_font, style.heading_font, style.code_font}) {
		text.font_release(font)
	}
	l: Layout
	begin(&l, &doc, style, 360)
	defer destroy(&l)
	lay_out(&l, -1e30, 1e9, 0)
	for line in l.parts[0].lines {
		testing.expect(t, abs(line.x - l.column_x) < 0.01)
	}
}

// The caret in an empty paragraph stands where text typed there starts:
// at the left inside a tag that says "left", at the right of a reader's
// alignment of the right outside of it, and after a block whose own tag
// says "left" too: that tag ends before the empty paragraph.
@(test)
test_the_caret_of_an_empty_paragraph_has_the_alignment_of_typed_text :: proc(t: ^testing.T) {
	doc := document.parse("<div align=\"left\">\n\nFirst\n\n\nSecond\n\n</div>\n\nOut\n\n\n<p align=\"left\">Tag</p>\n\n\nLast\n")
	defer document.destroy(&doc)
	style := base.Style {
		body_font    = text.font_system(.Regular, 15),
		bold_font    = text.font_system(.Bold, 15),
		heading_font = text.font_system(.Semibold, 15),
		code_font    = text.font_system(.Mono, 15),
		body_size    = 15,
		line_height  = 1.6,
		page_padding = 40,
		text_align   = .Right,
	}
	defer for font in ([4]base.Font{style.body_font, style.bold_font, style.heading_font, style.code_font}) {
		text.font_release(font)
	}
	l: Layout
	begin(&l, &doc, style, 360)
	defer destroy(&l)
	lay_out(&l, -1e30, 1e9, 0)
	testing.expect_value(t, check(&l), "")
	first, out, tag := -1, -1, -1
	for i in 0 ..< doc.count {
		switch string(document.block_at(&doc, i).text.bytes) {
		case "First":
			first = i
		case "Out":
			out = i
		case "Tag":
			tag = i
		}
	}
	testing.expect(t, first >= 0 && out >= 0 && tag >= 0)
	inside, _, _, _, ok_inside := caret_place(&l, {block = first, byte = 5, empty = 1})
	outside, _, _, _, ok_outside := caret_place(&l, {block = out, byte = 3, empty = 1})
	testing.expect(t, ok_inside && ok_outside)
	testing.expect(t, abs(inside - l.column_x) < 0.01)
	testing.expect(t, abs(outside - (l.column_x + l.column)) < 0.01)
	after, _, _, _, ok_after := caret_place(&l, {block = tag, byte = 3, empty = 1})
	testing.expect(t, ok_after)
	testing.expect(t, abs(after - (l.column_x + l.column)) < 0.01)
}
