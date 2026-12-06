package document

import "core:slice"
import "core:strings"
import "core:testing"

// A line break of the source in a paragraph is a line break of its text
// when the document says so (`Document.line_breaks`), and a space when
// not: one byte either way. Each edit keeps the rule of the document,
// for a parse of a piece and for one of all of the source.
@(test)
test_a_soft_break_is_a_line_break_or_a_space :: proc(t: ^testing.T) {
	source := "# Title\n\nOne\ntwo\n\nThree\nfour\n"
	for breaks in ([]bool{false, true}) {
		doc := parse_owned(slice.clone(transmute([]u8)source), nil, breaks)
		defer destroy(&doc)
		want := breaks ? "One\ntwo" : "One two"
		testing.expect_value(t, string(block_at(&doc, 1).text.bytes), want)
		// A key in the last paragraph: a parse of a piece.
		at := strings.index(source, "four")
		p := prepare(&doc, {at, at, "x"})
		commit(&doc, &p)
		discard(&p)
		testing.expect_value(t, doc.line_breaks, breaks)
		testing.expect_value(t, string(block_at(&doc, 2).text.bytes), breaks ? "Three\nxfour" : "Three xfour")
		// All of the source again.
		all := prepare(&doc, {0, len(doc.source), "A\nb\n"})
		commit(&doc, &all)
		discard(&all)
		testing.expect_value(t, string(block_at(&doc, 0).text.bytes), breaks ? "A\nb" : "A b")
	}
}
