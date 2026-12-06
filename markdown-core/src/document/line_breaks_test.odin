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

// Another rule for a document that is there: its texts take the bytes of
// a parse with the rule, and each block stays where it is.
@(test)
test_a_document_takes_another_line_break_rule :: proc(t: ^testing.T) {
	source := "One\ntwo\n\n| a |\n|---|\n| b |\n\nThree\nfour ![left\nright](p.png)\n"
	doc := parse_owned(slice.clone(transmute([]u8)source), nil, false)
	defer destroy(&doc)
	fresh := parse_owned(slice.clone(transmute([]u8)source), nil, true)
	defer destroy(&fresh)
	count := doc.count
	before := raw_data(block_at(&doc, 0).text.bytes)
	testing.expect_value(t, image_alt(&doc, 2), "left right")
	testing.expect(t, take_line_breaks(&doc, &fresh))
	testing.expect(t, doc.line_breaks)
	testing.expect_value(t, doc.count, count)
	testing.expect_value(t, string(block_at(&doc, 0).text.bytes), "One\ntwo")
	testing.expect_value(t, string(block_at(&doc, 2).text.bytes), "Three\nfour " + OBJECT)
	// A new text, not the old one changed.
	testing.expect(t, raw_data(block_at(&doc, 0).text.bytes) != before)
	// The alternative text of the image has the rule too.
	testing.expect_value(t, image_alt(&doc, 2), "left\nright")
}

@(private = "file")
image_alt :: proc(doc: ^Document, block: int) -> string {
	for span in block_at(doc, block).text.spans {
		if target, ok := image_target(doc, span); ok {
			return target.alt
		}
	}
	return ""
}


// A document of many parts, after an edit that makes its parts other
// sizes than the ones of a parse of all of it: each block takes the
// texts of the block of the same number.
@(test)
test_another_line_break_rule_in_a_document_of_many_parts :: proc(t: ^testing.T) {
	b := strings.builder_make(context.temp_allocator)
	for i in 0 ..< 3000 {
		strings.write_string(&b, i % 2 == 0 ? "One\ntwo\n\n" : "Three\nfour\n\n")
	}
	source := strings.to_string(b)
	doc := parse_owned(slice.clone(transmute([]u8)source), nil, false)
	defer destroy(&doc)
	// Some blocks more in the middle: its parts are not the ones of a
	// parse of all of the source now.
	at := len(source) / 2
	at = strings.index(source[at:], "\n\n") + at + 2
	p := prepare(&doc, {at, at, "Five\nsix\n\nSeven\neight\n\n"})
	commit(&doc, &p)
	discard(&p)
	fresh := parse_owned(slice.clone(doc.source), nil, true)
	defer destroy(&fresh)
	testing.expect(t, len(doc.parts) > 1)
	testing.expect(t, take_line_breaks(&doc, &fresh))
	for i in 0 ..< doc.count {
		got, want := string(block_at(&doc, i).text.bytes), string(block_at(&fresh, i).text.bytes)
		if got != want {
			testing.expectf(t, false, "block %d: %q, not %q", i, got, want)
			break
		}
	}
	testing.expect_value(t, string(block_at(&doc, 0).text.bytes), "One\ntwo")
}
