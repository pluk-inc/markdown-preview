package document

import "core:fmt"
import "core:testing"

// An image is one character of the text of its block, with its address
// and its alternative text in the list of the document.
@(test)
test_an_image_is_one_object_of_the_text :: proc(t: ^testing.T) {
	doc := parse("a ![alt *x* `y`](pic.png \"title\") b\n\n![](e.png)\n\n[![badge](b.svg)](https://l.com)\n\n![one ![two](y.png) end](x.png)\n")
	defer destroy(&doc)
	testing.expect_value(t, doc.count, 4)
	image :: proc(doc: ^Document, block: int) -> (span: Span, target: Target) {
		for s in block_at(doc, block).text.spans {
			if is_object(s) {
				return s, doc.links[s.image - 1]
			}
		}
		return
	}
	testing.expect_value(t, fmt.tprintf("%s", block_at(&doc, 0).text.bytes[:]), "a " + OBJECT + " b")
	span, target := image(&doc, 0)
	testing.expect_value(t, span.end - span.start, len(OBJECT))
	testing.expect_value(t, target, Target{"pic.png", "alt x y"})
	// No text of its own: the image is the text.
	testing.expect_value(t, fmt.tprintf("%s", block_at(&doc, 1).text.bytes[:]), OBJECT)
	_, target = image(&doc, 1)
	testing.expect_value(t, target, Target{"e.png", ""})
	// In a link: the image is the text of the link.
	testing.expect_value(t, fmt.tprintf("%s", block_at(&doc, 2).text.bytes[:]), OBJECT)
	span, target = image(&doc, 2)
	testing.expect_value(t, target, Target{"b.svg", "badge"})
	testing.expect(t, .Link in span.style && span.link > 0)
	testing.expect_value(t, doc.links[span.link - 1].address, "https://l.com")
	// An image in the text of an image is text of that text.
	testing.expect_value(t, fmt.tprintf("%s", block_at(&doc, 3).text.bytes[:]), OBJECT)
	_, target = image(&doc, 3)
	testing.expect_value(t, target, Target{"x.png", "one two end"})
}

// Two images next to each other are two objects, and text after an
// image is no text of it.
@(test)
test_two_images_are_two_objects :: proc(t: ^testing.T) {
	doc := parse("![a](a.png)![b](b.png)c\n")
	defer destroy(&doc)
	spans := block_at(&doc, 0).text.spans
	testing.expect_value(t, len(spans), 3)
	testing.expect(t, is_object(spans[0]) && is_object(spans[1]) && !is_object(spans[2]))
	testing.expect_value(t, doc.links[spans[0].image - 1].address, "a.png")
	testing.expect_value(t, doc.links[spans[1].image - 1].address, "b.png")
}

// The character of an image is all of the source of the image: a caret
// has a place before it and after it, and it goes out as a whole.
@(test)
test_an_image_goes_out_with_all_of_its_source :: proc(t: ^testing.T) {
	source := "a ![alt](pic.png) b\n"
	doc := parse(source)
	defer destroy(&doc)
	before, _ := source_of(&doc, {block = 0, byte = 2})
	after_it, _ := source_of(&doc, {block = 0, byte = 2 + len(OBJECT)})
	testing.expect_value(t, before, 2)
	testing.expect_value(t, after_it, 17)
	edit, _, ok := replace_range(&doc, before, after_it, "", allocator = context.temp_allocator)
	testing.expect(t, ok)
	testing.expect_value(t, fmt.tprintf("%s%s%s", doc.source[:edit.start], edit.text, doc.source[edit.end:]), "a  b\n")
}

// With the caret in an image or at an end of it, the image shows as its
// source, and its "![" has the image.
@(test)
test_an_image_shows_as_its_source_at_the_caret :: proc(t: ^testing.T) {
	source := "a ![alt](pic.png) b\n"
	for at in 0 ..= len(source) {
		doc := parse_owned(transmute([]u8)fmt.aprintf("%s", source), at)
		defer destroy(&doc)
		text := fmt.tprintf("%s", block_at(&doc, 0).text.bytes[:])
		if at >= 2 && at <= 17 {
			testing.expectf(t, text == "a ![alt](pic.png) b", "at %d: %q", at, text)
			first := block_at(&doc, 0).text.spans[1]
			testing.expect(t, first.style == Inline_Set{.Mark} && first.image > 0 && !is_object(first))
			testing.expect_value(t, doc.links[first.image - 1], Target{"pic.png", "alt"})
		} else {
			testing.expectf(t, text == "a " + OBJECT + " b", "at %d: %q", at, text)
		}
	}
}

// A block with another picture is another block for a layout.
@(test)
test_another_address_is_another_block :: proc(t: ^testing.T) {
	a, b, c := parse("![x](a.png)\n"), parse("![y](b.png)\n"), parse("![z](a.png)\n")
	defer destroy(&a)
	defer destroy(&b)
	defer destroy(&c)
	testing.expect(t, !layout_equal(block_at(&a, 0), block_at(&b, 0), a.links[:], b.links[:]))
	testing.expect(t, layout_equal(block_at(&a, 0), block_at(&c, 0), a.links[:], c.links[:]))
	// An edit of the address makes the block again.
	doc := parse("t\n\n![x](a.png)\n\nu\n")
	defer destroy(&doc)
	pending := prepare(&doc, {8, 9, "b"})
	change := commit(&doc, &pending)
	discard(&pending)
	testing.expect_value(t, change.first, 1)
	testing.expect_value(t, change.added, 1)
	span := block_at(&doc, 1).text.spans[0]
	testing.expect_value(t, doc.links[span.image - 1].address, "b.png")
}

// A copy of text with an image has the alternative text of the image.
@(test)
test_a_copy_has_the_alternative_text :: proc(t: ^testing.T) {
	doc := parse("a ![the alt](pic.png) b ![](e.png) c\n")
	defer destroy(&doc)
	out: [dynamic]u8
	defer delete(out)
	selection_text(&doc, select_all(&doc), &out)
	testing.expect_value(t, string(out[:]), "a the alt b  c")
}

// A block whose image showed as its source knows that it has a picture
// again when the source goes back to the picture, and the other way.
@(test)
test_a_block_knows_its_picture_after_its_source_showed :: proc(t: ^testing.T) {
	source := "a ![alt](pic.png) b\n"
	doc := parse_owned(transmute([]u8)fmt.aprintf("%s", source), 4)
	defer destroy(&doc)
	testing.expect(t, !block_at(&doc, 0).pictured)
	places, _ := reveal_block(&doc, 0, nil)
	delete(places)
	testing.expect(t, block_at(&doc, 0).pictured)
	testing.expect_value(t, fmt.tprintf("%s", block_at(&doc, 0).text.bytes[:]), "a " + OBJECT + " b")
	places, _ = reveal_block(&doc, 0, 4)
	delete(places)
	testing.expect(t, !block_at(&doc, 0).pictured)
}

// An image with no text that shows as its source in a link: the link has
// no text then, and each link and image after it keeps its own address.
@(test)
test_the_source_of_an_image_in_a_link_keeps_the_addresses :: proc(t: ^testing.T) {
	source := "[![](a.png)](outer.md) ![B](b.png) [c](c.md)\n"
	doc := parse(source)
	defer destroy(&doc)
	for at in ([]int{3, 0, 3}) {
		places, _ := reveal_block(&doc, 0, at)
		delete(places)
		all := parse_owned(transmute([]u8)fmt.aprintf("%s", source), at)
		defer destroy(&all)
		spans, want := block_at(&doc, 0).text.spans, block_at(&all, 0).text.spans
		testing.expect_value(t, len(spans), len(want))
		for span, i in spans[:min(len(spans), len(want))] {
			testing.expectf(t, (span.image == 0) == (want[i].image == 0) && (span.image == 0 || doc.links[span.image - 1].address == all.links[want[i].image - 1].address), "at %d: span %d has another image", at, i)
			testing.expectf(t, (span.link == 0) == (want[i].link == 0) && (span.link == 0 || doc.links[span.link - 1].address == all.links[want[i].link - 1].address), "at %d: span %d has another link", at, i)
		}
		places, _ = reveal_block(&doc, 0, nil)
		delete(places)
	}
}

// An image keeps its alternative text when a link with its address has
// no text in the text that shows the marks.
@(test)
test_the_source_of_an_image_keeps_the_text_of_another :: proc(t: ^testing.T) {
	source := "[![](a.png)](b.png) ![B](b.png)\n"
	doc := parse(source)
	defer destroy(&doc)
	places, _ := reveal_block(&doc, 0, 3)
	delete(places)
	places, _ = reveal_block(&doc, 0, nil)
	delete(places)
	out: [dynamic]u8
	defer delete(out)
	selection_text(&doc, select_all(&doc), &out)
	testing.expect_value(t, string(out[:]), " B")
}

// The alternative text of an image is the same text as a picture and as
// its source, also with the marks of a style in it at the caret: the
// caret that comes and goes adds nothing to the links of the document.
@(test)
test_the_alternative_text_is_the_same_in_the_two_forms :: proc(t: ^testing.T) {
	source := "![a *caption* `c`](p.png)\n"
	doc := parse(source)
	defer destroy(&doc)
	links := len(doc.links)
	for at in 0 ..= len(source) - 1 {
		all := parse_owned(transmute([]u8)fmt.aprintf("%s", source), at)
		testing.expect_value(t, all.links[0], Target{"p.png", "a caption c"})
		destroy(&all)
		places, _ := reveal_block(&doc, 0, at)
		delete(places)
		places, _ = reveal_block(&doc, 0, nil)
		delete(places)
	}
	testing.expect_value(t, len(doc.links), links)
}
