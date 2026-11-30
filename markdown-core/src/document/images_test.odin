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
	testing.expect_value(t, target, Target{address = "pic.png", alt = "alt x y"})
	// No text of its own: the image is the text.
	testing.expect_value(t, fmt.tprintf("%s", block_at(&doc, 1).text.bytes[:]), OBJECT)
	_, target = image(&doc, 1)
	testing.expect_value(t, target, Target{address = "e.png", alt = ""})
	// In a link: the image is the text of the link.
	testing.expect_value(t, fmt.tprintf("%s", block_at(&doc, 2).text.bytes[:]), OBJECT)
	span, target = image(&doc, 2)
	testing.expect_value(t, target, Target{address = "b.svg", alt = "badge"})
	testing.expect(t, .Link in span.style && span.link > 0)
	testing.expect_value(t, doc.links[span.link - 1].address, "https://l.com")
	// An image in the text of an image is text of that text.
	testing.expect_value(t, fmt.tprintf("%s", block_at(&doc, 3).text.bytes[:]), OBJECT)
	_, target = image(&doc, 3)
	testing.expect_value(t, target, Target{address = "x.png", alt = "one two end"})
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

// An image stays one object with the caret in it or at an end of it:
// it has no source that shows, as the marks of a style have.
@(test)
test_an_image_stays_a_picture_at_the_caret :: proc(t: ^testing.T) {
	source := "a ![alt *x*](pic.png) b\n"
	for at in 0 ..= len(source) {
		doc := parse_owned(transmute([]u8)fmt.aprintf("%s", source), at)
		defer destroy(&doc)
		text := fmt.tprintf("%s", block_at(&doc, 0).text.bytes[:])
		testing.expectf(t, text == "a " + OBJECT + " b", "at %d: %q", at, text)
		testing.expect(t, block_at(&doc, 0).pictured && doc.reveal == nil)
		testing.expect_value(t, doc.links[0], Target{address = "pic.png", alt = "alt x"})
		pairs: [dynamic]Pair
		places := block_map(&doc, 0, &pairs)
		testing.expect_value(t, len(pairs), 0)
		delete(places)
		delete(pairs)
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

// A link with an image in it shows its marks at the caret, and the
// image stays its picture; each link and image keeps its address.
@(test)
test_the_marks_of_a_link_around_an_image :: proc(t: ^testing.T) {
	source := "[![](a.png)](b.png) ![B](b.png) [c](c.md)\n"
	doc := parse(source)
	defer destroy(&doc)
	links := len(doc.links)
	for at in 0 ..= len(source) - 1 {
		places, _ := reveal_block(&doc, 0, at)
		delete(places)
		all := parse_owned(transmute([]u8)fmt.aprintf("%s", source), at)
		spans, want := block_at(&doc, 0).text.spans, block_at(&all, 0).text.spans
		testing.expect_value(t, len(spans), len(want))
		for span, i in spans[:min(len(spans), len(want))] {
			testing.expectf(t, (span.image == 0) == (want[i].image == 0) && (span.image == 0 || doc.links[span.image - 1] == all.links[want[i].image - 1]), "at %d: span %d has another image", at, i)
			testing.expectf(t, (span.link == 0) == (want[i].link == 0) && (span.link == 0 || doc.links[span.link - 1].address == all.links[want[i].link - 1].address), "at %d: span %d has another link", at, i)
		}
		destroy(&all)
		places, _ = reveal_block(&doc, 0, nil)
		delete(places)
	}
	testing.expect_value(t, len(doc.links), links)
	out: [dynamic]u8
	defer delete(out)
	selection_text(&doc, select_all(&doc), &out)
	testing.expect_value(t, string(out[:]), " B c")
}

// The range of the source of an image is the image only, also beside a
// mark that does not show.
@(test)
test_the_source_of_an_image_is_the_image_only :: proc(t: ^testing.T) {
	Case :: struct {
		source: string,
		block:  int,
		cell:   int,
	}
	cases := []Case {
		{"a ![alt](pic.png) b\n", 0, 0},
		{"<http://x.io>![a](b.png)\n", 0, 0},
		{"x**![a](b.png)**y\n", 0, 0},
		{"see [![a *b*](b.png \"t\")](https://u.io) end\n", 0, 0},
		{"- item\n\n  > `c`![a](b.png)\n", 1, 0},
		{"| h | i |\n|---|---|\n| x | **![a](b.png)** |\n", 0, 3},
	}
	for c in cases {
		doc := parse(c.source)
		defer destroy(&doc)
		text := block_texts(block_at(&doc, c.block))[c.cell]
		found := false
		for span in text.spans {
			if !is_object(span) {
				continue
			}
			found = true
			start, end, ok := image_source(&doc, {block = c.block, cell = c.cell, byte = span.start})
			testing.expectf(t, ok, "%q: no source for its image", c.source)
			if ok {
				image := c.source[start:end]
				testing.expectf(t, image[:2] == "![" && image[len(image) - 1] == ')' && len(image) < len(c.source) - 1, "%q: the source of its image is %q", c.source, image)
			}
		}
		testing.expectf(t, found, "%q: no image", c.source)
		// No image at the address of a letter.
		_, _, at_letter := image_source(&doc, {block = c.block, cell = c.cell, byte = len(text.bytes)})
		testing.expect(t, !at_letter)
	}
}


// Another text or another address for an image: the edit is the image
// with that part changed, as a parse of the new source reads it.
@(test)
test_an_image_gets_another_text_and_another_address :: proc(t: ^testing.T) {
	Case :: struct {
		source:  string,
		alt:     Maybe(string),
		address: Maybe(string),
		image:   string, // the source of the image after the edit; "" for no edit
		target:  Target, // what a parse of the new source gives
	}
	cases := []Case {
		{"a ![old [x] text](a/b.png \"title\") b\n", "new", nil, "![new](a/b.png \"title\")", {address = "a/b.png", alt = "new"}},
		{"![](a.png)\n", "cat", nil, "![cat](a.png)", {address = "a.png", alt = "cat"}},
		// The text goes in as text.
		{"![a](a.png)\n", "x] [y \\ z\nw", nil, "![x\\] \\[y \\\\ z w](a.png)", {address = "a.png", alt = "x] [y \\ z w"}},
		{"![a](a.png)\n", "a|b `c` 2 * 3 _d_ <e> &amp; ~f~", nil, "![a\\|b \\`c\\` 2 \\* 3 \\_d\\_ \\<e> \\&amp; \\~f\\~](a.png)", {address = "a.png", alt = "a|b `c` 2 * 3 _d_ <e> &amp; ~f~"}},
		// The text that it had can have code, HTML, and a title with marks.
		{"![a `x]` b](p.png)\n", "new", nil, "![new](p.png)", {address = "p.png", alt = "new"}},
		{"![<cat](p.png \"x>]\")\n", "new", nil, "![new](p.png \"x>]\")", {address = "p.png", alt = "new"}},
		{"![<span title=\"`\">cat</span>](p.png \"`\")\n", "new", nil, "![new](p.png \"`\")", {address = "p.png", alt = "new"}},
		// An address in "<" and ">" with a bracket in it, and a tag over
		// two lines with the line ending of Windows.
		{"![<https://example.com/a]b>](p.png)\n", "new", nil, "![new](p.png)", {address = "p.png", alt = "new"}},
		{"![<span\r\ntitle=\"]\">cat</span>](p.png)\r\n", "new", nil, "![new](p.png)", {address = "p.png", alt = "new"}},
		{"![<https://example.com/a]b>](p.png)\n", nil, "q.png", "![<https://example.com/a]b>](q.png)", {address = "q.png", alt = "https://example.com/a]b"}},
		// Another address: the text and the title stay.
		{"![a \\] b](old/1.png \"t\")\n", nil, "notes-pictures/2.jpg", "![a \\] b](notes-pictures/2.jpg \"t\")", {address = "notes-pictures/2.jpg", alt = "a ] b"}},
		{"![a `x]` b](<my pic.png> 'its')\n", nil, "p/3.png", "![a `x]` b](p/3.png \"its\")", {address = "p/3.png", alt = "a x] b"}},
		{"![a](p.png '\"q\" \\\\')\n", nil, "my pic (1).png", "![a](<my pic (1).png> \"\\\"q\\\" \\\\\")", {address = "my pic (1).png", alt = "a"}},
		{"![a](p.png)\n", "b", "q.png", "![b](q.png)", {address = "q.png", alt = "b"}},
		// A title with entities: the same text after the edit, on one line.
		{"| h |\n|---|\n| ![x](p.png \"a&#10;b &amp;amp; c\") |\n", nil, "q.png", "![x](q.png \"a&#10;b &amp;amp; c\")", {address = "q.png", alt = "x"}},
		// With the name of a definition: the text changes, the name stays.
		{"![cat][]\n\n[cat]: c.png\n", "dog", nil, "![dog][cat]", {address = "c.png", alt = "dog"}},
		{"![cat]\n\n[cat]: c.png\n", "dog", nil, "![dog][cat]", {address = "c.png", alt = "dog"}},
		{"![cat][ref]\n\n[ref]: c.png\n", "dog", nil, "![dog][ref]", {address = "c.png", alt = "dog"}},
		// No address of its own to change.
		{"![cat][ref]\n\n[ref]: c.png\n", nil, "q.png", "", {}},
	}
	for c in cases {
		doc := parse(c.source)
		defer destroy(&doc)
		start := 0
		for start < len(c.source) && c.source[start] != '!' {
			start += 1
		}
		edit, ok := image_edit(&doc, start, c.alt, c.address, context.temp_allocator)
		testing.expectf(t, ok == (c.image != ""), "%q: an edit is %v", c.source, ok)
		if !ok || c.image == "" {
			continue
		}
		testing.expectf(t, edit.text == c.image, "%q: the image is %q, not %q", c.source, edit.text, c.image)
		now := parse(fmt.tprintf("%s%s%s", doc.source[:edit.start], edit.text, doc.source[edit.end:]))
		defer destroy(&now)
		found := false
		for &text in block_texts(block_at(&now, 0)) {
			for span in text.spans {
				if target, has := image_target(&now, span); has {
					found = true
					testing.expectf(t, target == c.target, "%q: the image is %v after the edit, not %v", c.source, target, c.target)
				}
			}
		}
		testing.expectf(t, found, "%q: no image after the edit: %q", c.source, edit.text)
		// The title is the text that it was.
		before, had := image_parts(&doc, start)
		after_it, has := image_parts(&now, edit.start)
		testing.expectf(t, had && has && before.title == after_it.title, "%q: the title is %q after the edit, not %q", c.source, after_it.title, before.title)
		delete(before.title)
		delete(after_it.title)
	}
	// No image at the offset of a letter, and none for an image in code.
	doc := parse("a ![x](p.png) `![y](q.png)`\n")
	defer destroy(&doc)
	_, at_letter := image_edit(&doc, 0, "n", nil, context.temp_allocator)
	_, in_code := image_edit(&doc, 15, "n", nil, context.temp_allocator)
	testing.expect(t, !at_letter && !in_code)
}

// The parts of each image of a block, also in a list, a quote, and a
// table, and with a second image in the same text.
@(test)
test_the_parts_of_an_image_are_from_the_parser :: proc(t: ^testing.T) {
	source := "x\n\n- > a ![one](1.png) **![two *2*](<2 b.png> \"t\")**\n\n| h |\n|---|\n| ![three][r] |\n\n[r]: 3.png\n"
	doc := parse(source)
	defer destroy(&doc)
	count := 0
	for start in 0 ..< len(source) {
		parts, ok := image_parts(&doc, start)
		if !ok {
			continue
		}
		defer delete(parts.title)
		count += 1
		image := source[parts.start:parts.end]
		testing.expectf(t, image[:2] == "![" && source[parts.label_end] == ']', "the image at %d is %q", start, image)
		testing.expect_value(t, parts.label_start, parts.start + 2)
		switch count {
		case 1:
			testing.expect_value(t, image, "![one](1.png)")
			testing.expect(t, image_has_address(&doc, parts))
		case 2:
			testing.expect_value(t, image, "![two *2*](<2 b.png> \"t\")")
			testing.expect_value(t, parts.title, "t")
		case 3:
			testing.expect_value(t, image, "![three][r]")
			testing.expect(t, !image_has_address(&doc, parts))
		}
	}
	testing.expect_value(t, count, 3)
}
