package document

import "core:testing"

// The marks of a piece are the ones of each of its blocks, as offsets of
// the source: of a block of no list by itself, and of all blocks of a
// list together.
@(test)
test_piece_marks_are_of_all_blocks_of_the_piece :: proc(t: ^testing.T) {
	source := "# Title\n\nplain **bold** text\n\n- one *a*\n- two ~~b~~ ![alt](p.png)\n\nmiddle\n\n> quote [link](u)\n"
	doc := parse(source)
	defer destroy(&doc)
	pair_at :: proc(marks: ^Piece_Marks, source: string, open: string, style: Pair_Style) -> (pair: Pair, found: bool) {
		for p in marks.pairs {
			if p.style == style && !p.line && source[p.open:p.open_end] == open {
				return p, true
			}
		}
		return
	}
	// The paragraph: one piece of one block.
	marks := piece_marks(&doc, 1)
	testing.expect_value(t, marks.first, 1)
	testing.expect_value(t, marks.last, 2)
	bold, found := pair_at(&marks, source, "**", .Bold)
	testing.expect(t, found)
	testing.expect_value(t, source[bold.open_end:bold.close], "bold")
	testing.expect_value(t, len(marks.pairs), 1)
	piece_marks_destroy(&marks)
	// The heading: the mark of its line.
	marks = piece_marks(&doc, 0)
	testing.expect_value(t, len(marks.pairs), 1)
	testing.expect(t, marks.pairs[0].line)
	testing.expect_value(t, source[marks.pairs[0].open:marks.pairs[0].open_end], "# ")
	piece_marks_destroy(&marks)
	// The list, asked for from its second item: the marks of the two.
	marks = piece_marks(&doc, 3)
	testing.expect_value(t, marks.first, 2)
	testing.expect_value(t, marks.last, 4)
	testing.expect_value(t, marks.start, len("# Title\n\nplain **bold** text\n\n"))
	italic, has_italic := pair_at(&marks, source, "*", .Italic)
	testing.expect(t, has_italic)
	testing.expect_value(t, source[italic.open_end:italic.close], "a")
	strike, has_strike := pair_at(&marks, source, "~~", .Strike)
	testing.expect(t, has_strike)
	testing.expect_value(t, source[strike.open_end:strike.close], "b")
	// The marks of the items are before the texts of their lines.
	testing.expect_value(t, len(marks.lines), 2)
	for line in marks.lines {
		testing.expect_value(t, source[line.line:line.start], "- ")
	}
	if testing.expect_value(t, len(marks.images), 1) {
		image := marks.images[0]
		testing.expect_value(t, source[image.start:image.end], "![alt](p.png)")
		testing.expect_value(t, source[image.label_start:image.label_end], "alt")
	}
	piece_marks_destroy(&marks)
	// The quote: its link, with the address in the second mark.
	marks = piece_marks(&doc, 5)
	link, has_link := pair_at(&marks, source, "[", .Link)
	testing.expect(t, has_link)
	testing.expect_value(t, source[link.open_end:link.close], "link")
	testing.expect_value(t, source[link.close:link.close_end], "](u)")
	if testing.expect_value(t, len(marks.lines), 1) {
		testing.expect_value(t, source[marks.lines[0].line:marks.lines[0].start], "> ")
	}
	piece_marks_destroy(&marks)
}

// The ranges of raw HTML of a piece: the lines of a block of it (which go
// with the block before them), and each tag in a text.
@(test)
test_piece_marks_have_the_ranges_of_raw_html :: proc(t: ^testing.T) {
	source := "text\n\n<p align=\"center\">\n  <img src=\"a.png\">\n</p>\n\nmore <kbd>K</kbd> end\n"
	doc := parse(source)
	defer destroy(&doc)
	texts := make([dynamic]string)
	defer delete(texts)
	for block in 0 ..< doc.count {
		marks := piece_marks(&doc, block)
		for range in marks.html {
			append(&texts, source[range[0]:range[1]])
		}
		piece_marks_destroy(&marks)
	}
	testing.expect_value(t, len(texts), 3)
	if len(texts) == 3 {
		testing.expect_value(t, texts[0], "<p align=\"center\">\n  <img src=\"a.png\">\n</p>\n")
		testing.expect_value(t, texts[1], "<kbd>")
		testing.expect_value(t, texts[2], "</kbd>")
	}
}

// A tag over two lines is one range of raw HTML: the grammar reads it
// as one tag.
@(test)
test_piece_marks_join_the_lines_of_a_tag :: proc(t: ^testing.T) {
	source := "text <span\n title=\"hello\">x</span>\n"
	doc := parse(source)
	defer destroy(&doc)
	marks := piece_marks(&doc, 0)
	defer piece_marks_destroy(&marks)
	testing.expect_value(t, len(marks.html), 2)
	if len(marks.html) == 2 {
		testing.expect_value(t, source[marks.html[0][0]:marks.html[0][1]], "<span\n title=\"hello\">")
	}
}

// A document with only HTML that the page hides has no block, and the
// ranges of that HTML for the source.
@(test)
test_html_of_a_document_with_no_block :: proc(t: ^testing.T) {
	doc := parse("<!-- note -->\n")
	defer destroy(&doc)
	testing.expect_value(t, doc.count, 0)
	html: [dynamic][2]int
	defer delete(html)
	html_of_blockless(&doc, &html)
	testing.expect_value(t, len(html), 1)
	if len(html) == 1 {
		testing.expect_value(t, string(doc.source[html[0][0]:html[0][1]]), "<!-- note -->\n")
	}
}
