package document


import "core:fmt"
import "core:testing"

// The blocks of a document as one line for each: its kind (a heading
// with its level), where its lines stand, and its text. An image is
// "{address alt width height part}", the text of a link is in "[...]"
// with its address after it, and a line break is "\n".
@(private = "file")
shown :: proc(doc: ^Document) -> string {
	out: [dynamic]u8
	out.allocator = context.temp_allocator
	for i in 0 ..< doc.count {
		b := block_at(doc, i)
		kind := b.kind == .Heading ? fmt.tprintf("h%d", b.level) : b.kind == .Paragraph ? "p" : fmt.tprintf("%v", b.kind)
		append(&out, fmt.tprintf("%s %v%s: ", kind, b.align, b.inside ? " inside" : ""))
		for span in b.text.spans {
			text := string(b.text.bytes[span.start:span.end])
			if is_object(span) {
				target := doc.links[span.image - 1]
				text = fmt.tprintf("{{%s %q %v %v %v}}", target.address, target.alt, target.width, target.height, target.width_part)
			}
			if span.link > 0 {
				text = fmt.tprintf("[%s](%s)", text, doc.links[span.link - 1].address)
			}
			append(&out, text)
		}
		append(&out, "|")
	}
	return string(out[:])
}

@(private = "file")
expect_shown :: proc(t: ^testing.T, source, want: string, loc := #caller_location) {
	doc := parse(source)
	defer destroy(&doc)
	testing.expect_value(t, shown(&doc), want, loc)
}

// The top of a README: a heading and paragraphs of raw HTML at the
// middle of the page, with a picture that has a width.
@(test)
test_a_block_of_html_is_paragraphs_and_headings :: proc(t: ^testing.T) {
	expect_shown(t, "<h1 align=\"center\">Title &amp; more</h1>\n", "h1 Center: Title & more|")
	expect_shown(
		t,
		"<p align=\"center\">\n  <img src=\"logo.svg\" width=\"128\" alt=\"The &quot;logo&quot;\" />\n</p>\n",
		"p Center: {logo.svg \"The \\\"logo\\\"\" 128 0 0}|",
	)
	// Spaces and line breaks of the source are one space, and none at
	// the start and at the end of a text.
	expect_shown(t, "<p align=right>\n  one   two\n  three\n</p>\n", "p Right: one two three|")
	// Two runs of text of one block of HTML, each on lines of its own.
	expect_shown(t, "<h2>Head</h2>\n<p>Text</p>\n", "h2 Left: Head|p Left inside: Text|")
	// And on one line: one block, since a block has lines of its own.
	expect_shown(t, "<h2>Head</h2><p>Text</p>\n", "h2 Left: Head\nText|")
	expect_shown(t, "<center>mid</center>\n\nafter\n", "p Center: mid|p Left: after|")
	// A space before the end tag on the line of the text is text, so a
	// space that a reader types at the end of the text is a place for
	// the caret.
	expect_shown(t, "<p>one </p>\n", "p Left: one |")
	expect_shown(t, "<p> one   </p>\n", "p Left: one |")
	expect_shown(t, "<p>\n  one \n</p>\n", "p Left: one |")
	expect_shown(t, "<p>\n  one\n</p>\n", "p Left: one|")
	// Text with no tag around it.
	expect_shown(t, "<div>\nplain *text*\n</div>\n", "p Left: plain *text*|")
}

@(test)
test_the_size_of_an_image_of_html :: proc(t: ^testing.T) {
	expect_shown(t, "<p><img src=a.png width=50% height=\"40px\"></p>\n", "p Left: {a.png \"\" 0 40 0.5}|")
	expect_shown(t, "<p><img src='a.png' width=\"x\" height=\"-3\"></p>\n", "p Left: {a.png \"\" 0 0 0}|")
	// A tag on more than one line, in a quote and with the line breaks
	// of Windows: the image is all of its tag in the source.
	for source in ([?]string{"> <p><img\n> src=\"a.png\"\n> alt=\"x\"></p>\n", "<p><img\r\n  src=\"a.png\"\r\n  alt=\"x\"></p>\r\n"}) {
		doc := parse(source)
		defer destroy(&doc)
		start := 0
		for start + 4 <= len(source) && source[start:start + 4] != "<img" {
			start += 1
		}
		parts, found := image_parts(&doc, start)
		testing.expectf(t, found, "no image in %q", source)
		if found {
			tag := source[parts.start:parts.end]
			testing.expect_value(t, tag[len(tag) - 8:], "alt=\"x\">")
		}
	}
	// A tag on two lines in the text of a paragraph.
	expect_shown(t, "text <img\n  src=\"a.png\" width=\"20\"> end\n", "p Left: text {a.png \"\" 20 0 0} end|")
	expect_shown(t, "text <a\nhref=\"/x\">link</a> end and 1 <2\nmore\n", "p Left: text [link](/x) end and 1 <2 more|")
	// No address: no image.
	expect_shown(t, "<p>a <img alt=\"x\"> b</p>\n", "p Left: a b|")
}

@(test)
test_a_link_and_a_line_break_of_html :: proc(t: ^testing.T) {
	expect_shown(
		t,
		"<p>\n  <a href=\"https://a.com/?x=1&amp;y=2\"><img src=\"b.svg\" alt=\"b\"></a>&nbsp;\n  <a href=\"/c\">see c</a><br>\n  next\n</p>\n",
		"p Left: [{b.svg \"b\" 0 0 0}](https://a.com/?x=1&y=2)\u00a0 [see c](/c)\nnext|",
	)
	// In the text of a paragraph of Markdown.
	expect_shown(
		t,
		"one<br>\ntwo <a href=\"/x\">link</a> and <img src=\"i.png\" width=\"20\"> end\n",
		"p Left: one\ntwo [link](/x) and {i.png \"\" 20 0 0} end|",
	)
	// A line break at the start of a text is an empty line.
	expect_shown(t, "<p><br>text</p>\n", "p Left: \ntext|")
	// What is no entity is text: a number with a letter in it.
	expect_shown(t, "<p>a&#12z;b &#120; &#x78; &bogus; <img src=\"a&#12z;.png\"></p>\n", "p Left: a&#12z;b x x &bogus; {a&#12z;.png \"\" 0 0 0}|")
	// The text of a tag that the page does not know stays.
	expect_shown(t, "a <blink>b</blink> <kbd>c</kbd>\n", "p Left: a b c|")
}

@(test)
test_what_html_does_not_show :: proc(t: ^testing.T) {
	expect_shown(t, "<!-- a comment -->\n\ntext\n", "p Left: text|")
	expect_shown(t, "<script>\nalert(1)\n</script>\n\ntext\n", "p Left: text|")
	expect_shown(t, "<style>p { color: red }</style>\n\ntext\n", "p Left: text|")
	expect_shown(t, "<div>a<!-- b -->c<script>d</script>e</div>\n", "p Left: ace|")
	expect_shown(t, "text <!-- not shown --> more\n", "p Left: text  more|")
	// To the end tag, also after an empty line, where the block of HTML
	// ends for the parser: the Markdown between the two is no block.
	expect_shown(t, "before\n\n<template>\n\nsecret *text*\n\n- item\n\n---\n\n| a |\n| - |\n\n```\ncode\n```\n\n</template>\n\nafter\n", "p Left: before|p Left: after|")
	expect_shown(t, "<div><script>\n\nalert(1)\n\n</script>shown</div>\n", "p Left: shown|")
	// (A paragraph that starts in the tag is `inside`: a parse from its
	// first line would show its hidden text.)
	expect_shown(t, "<div><script>\n\nalert(1)\nmore</script>shown</div>\n", "p Left inside: shown|")
	expect_shown(t, "a <script>b</script> c\n", "p Left: a  c|")
	expect_shown(t, "<title>\n\nhidden</title> shown\n", "p Left inside:  shown|")
	// The text of a script has "<" and ">" that are no tags.
	expect_shown(t, "<div><script>if (a<b) x(\"</p>\")</script>shown</div>\n", "p Left: shown|")
	expect_shown(t, "a <script>if (a<b && c>d) x()</script> shown\n", "p Left: a  shown|")
	expect_shown(t, "a <script>b</scripts>c</script> shown\n", "p Left: a  shown|")
	// A tag with no end tag that the reader finds hides its own block
	// only, and one with its end tag in the lines of code hides to
	// there: the rest of the document shows.
	expect_shown(t, "<template>\n\nafter\n", "p Left: after|")
	expect_shown(t, "<title>\nhidden\n\nafter\n", "p Left: after|")
	expect_shown(t, "a <script> b\n\nafter\n", "p Left: a |p Left: after|")
	expect_shown(t, "<template>\n\n```\n</template>\n```\n\nafter\n", "p Left: after|")
	// A block that is no block does not take the block of a footnote.
	expect_shown(t, "<template>\n\n[^x]: hidden\n\n</template>\n\n7. visible\n", "p Left: visible|")
}

// A tag with blocks in it stays open after its block of HTML: the
// Markdown blocks to its end tag are in it.
@(test)
test_markdown_in_a_tag_of_html :: proc(t: ^testing.T) {
	expect_shown(
		t,
		"<div align=\"center\">\n\n# Title\n\ntext **bold**\n\n</div>\n\nafter\n",
		"h1 Center inside: Title|p Center inside: text bold|p Left: after|",
	)
	// The inner tag says where the lines stand; after its end, the
	// outer one.
	expect_shown(
		t,
		"<div align=\"center\">\n<div align=\"right\">\n\none\n\n</div>\n\ntwo\n\n</div>\n",
		"p Right inside: one|p Center inside: two|",
	)
	// A tag that says nothing of the blocks in it: a parse can start at
	// each of them.
	expect_shown(t, "<div>\n\none\n\n<p>two</p>\n\n</div>\n", "p Left: one|p Left: two|")
	// A paragraph of HTML does not go on after its block.
	expect_shown(t, "<p align=\"center\">\n\ntext\n", "p Left: text|")
	// An end tag with no start changes nothing.
	expect_shown(t, "</div>\n\ntext\n", "p Left: text|")
}

// A parse of a part of the source after an edit gives what a parse of
// all of it gives: a block in a tag of HTML does not start such a part.
@(test)
test_an_edit_in_a_tag_of_html :: proc(t: ^testing.T) {
	sources := [?]string {
		"before\n\n<div align=\"center\">\n\n# Title\n\ntext\n\n</div>\n\nafter\n\nlast\n",
		"<h1 align=\"center\">T</h1>\n<p align=\"center\">one\ntwo</p>\n\nafter\n",
		"a\n\n<p align=\"center\">\n  <img src=\"x.png\" width=\"10\">\n  text\n</p>\n\nb\n",
		"<div>\n\none\n\n<div align=\"right\">\n\ntwo\n\n</div>\n\nthree\n\n</div>\n\nfour\n\nfive\n",
		"a<br>\nb <a href=\"/x\">c</a> <img src=\"i.png\">\n\n<center>mid</center>\n<p>next</p>\n\nend\n",
		"a\n\n<template>\n\nhid\n\nden\n\n</template>\n\nb\n\nc\n\nd\n",
		"a\n\n<title>\n\nhidden\n</title> shown\n\nb\n\nc\n\nd\n",
		"a\n\n<template>\n\nx\n\n```\n</template>\n```\n\nb\n\nc\n\nd\n",
		"a <script> b\n\nc\n\n<title>\n\nd\n\ne\n\nf\n",
		// An end tag that an edit far from the start tag completes.
		"a <script>\n\nb\n\nc\n\nd\n\ne\n\n</scrip>\n\nz\n\ny\n",
		"a\n\nb\n\nc\n\nd\n\ne\n\n</script>\n\nz\n",
	}
	for source in sources {
		// A typed character, a typed "<", and a byte that goes out.
		edits := [?]Edit{{0, 0, "x"}, {0, 0, "<"}, {0, 0, "t"}, {0, 0, "<script>"}, {0, 1, ""}}
		for at in 0 ..= len(source) {
			for edit in edits {
				change := Edit{at + edit.start, min(at + edit.end, len(source)), edit.text}
				if change.start == change.end && change.text == "" {
					continue
				}
				doc := parse(source)
				apply(&doc, change)
				fresh := parse(string(doc.source))
				testing.expectf(t, shown(&doc) == shown(&fresh), "%q at %d of %q:\n %s, not\n %s", change.text, at, source, shown(&doc), shown(&fresh))
				destroy(&fresh)
				destroy(&doc)
			}
		}
	}
}

// The popover of a picture changes an image of raw HTML as one of
// Markdown: its text and its address are attributes of its tag, and the
// rest of the tag stays.
@(test)
test_an_image_of_html_gets_another_text_and_another_address :: proc(t: ^testing.T) {
	Case :: struct {
		source:  string,
		alt:     Maybe(string),
		address: Maybe(string),
		want:    string,
	}
	cases := [?]Case {
		{"<p align=\"center\">\n  <img src=\"a.png\" width=\"128\" alt=\"old\" />\n</p>\n", "new", nil, "<p align=\"center\">\n  <img src=\"a.png\" width=\"128\" alt=\"new\" />\n</p>\n"},
		{"text <img src=\"a.png\" width=\"20\"> end\n", "a & b", "notes-pictures/1.png", "text <img src=\"notes-pictures/1.png\" width=\"20\" alt=\"a &amp; b\"> end\n"},
		{"<p><img src=a.png></p>\n", nil, "b.png", "<p><img src=\"b.png\"></p>\n"},
	}
	for c in cases {
		doc := parse(c.source)
		defer destroy(&doc)
		start := -1
		for i in 0 ..< len(c.source) - 3 {
			if c.source[i:i + 4] == "<img" {
				start = i
				break
			}
		}
		parts, found := image_parts(&doc, start)
		testing.expectf(t, found && parts.html, "no image at %d of %q", start, c.source)
		testing.expect(t, image_has_address(&doc, parts))
		edit, ok := image_edit(&doc, start, c.alt, c.address)
		testing.expectf(t, ok, "no edit for %q", c.source)
		if ok {
			apply(&doc, edit)
			testing.expect_value(t, string(doc.source), c.want)
			delete(edit.text)
		}
	}
}

// A tag whose text does not show that comes with one edit, and its end
// tag far below it with the next edit: each edit gives what a parse of
// all the source gives, also the edits after the tag is gone again.
@(test)
test_edits_one_after_the_other_with_a_hidden_tag :: proc(t: ^testing.T) {
	doc := parse("a\n\nb\n\nc\n\nd\n\ne\n\nz\n\ny\n")
	defer destroy(&doc)
	step :: proc(t: ^testing.T, doc: ^Document, find, text: string, want: string, loc := #caller_location) {
		at := 0
		for at + len(find) <= len(doc.source) && string(doc.source[at:at + len(find)]) != find {
			at += 1
		}
		apply(doc, Edit{at, at + len(find), text})
		fresh := parse(string(doc.source))
		defer destroy(&fresh)
		testing.expect_value(t, shown(doc), shown(&fresh), loc)
		testing.expect_value(t, shown(doc), want, loc)
	}
	// With no end tag: only the text of its own paragraph.
	step(t, &doc, "a", "a <script>", "p Left: a |p Left: b|p Left: c|p Left: d|p Left: e|p Left: z|p Left: y|")
	// The end tag, far below.
	step(t, &doc, "e\n\nz", "e\n\n</script>\n\nz", "p Left: a |p Left: z|p Left: y|")
	step(t, &doc, "y", "yes", "p Left: a |p Left: z|p Left: yes|")
	// The start tag goes: all shows again, and the next edit too.
	step(t, &doc, " <script>", "", "p Left: a|p Left: b|p Left: c|p Left: d|p Left: e|p Left: z|p Left: yes|")
	step(t, &doc, "c", "cc", "p Left: a|p Left: b|p Left: cc|p Left: d|p Left: e|p Left: z|p Left: yes|")
}
