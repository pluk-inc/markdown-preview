package document


import "../base"
import "core:fmt"
import "core:strings"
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

// As `shown`, with the styles of each span of text in braces after it.
@(private = "file")
styled :: proc(doc: ^Document) -> string {
	out: [dynamic]u8
	out.allocator = context.temp_allocator
	for i in 0 ..< doc.count {
		b := block_at(doc, i)
		for span in b.text.spans {
			append(&out, string(b.text.bytes[span.start:span.end]))
			if span.style != {} {
				append(&out, "{")
				first := true
				for style in span.style {
					append(&out, fmt.tprintf(first ? "%v" : ", %v", style))
					first = false
				}
				append(&out, "}")
			}
		}
		append(&out, "|")
	}
	return string(out[:])
}

@(private = "file")
expect_styled :: proc(t: ^testing.T, source, want: string, loc := #caller_location) {
	doc := parse(source)
	defer destroy(&doc)
	testing.expect_value(t, styled(&doc), want, loc)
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
	// No space at the start and at the end of a text, as in a browser.
	expect_shown(t, "<p> one   </p>\n", "p Left: one|")
	expect_shown(t, "<p>\n  one \n</p>\n", "p Left: one|")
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
	expect_shown(t, "a <blink>b</blink> <span>c</span>\n", "p Left: a b c|")
}

// The tags of a style give their text the style that the marks of
// Markdown give it, in the text of a paragraph and in a block of HTML.
@(test)
test_the_tags_of_a_style :: proc(t: ^testing.T) {
	expect_styled(t, "a <b>b</b> <strong>c</strong> d\n", "a b{Bold} c{Bold} d|")
	expect_styled(t, "<i>a</i><em>b</em><cite>c</cite><var>d</var><dfn>e</dfn>\n", "abcde{Italic}|")
	expect_styled(t, "<s>a</s> <del>b</del> <strike>c</strike>\n", "a{Strike} b{Strike} c{Strike}|")
	expect_styled(t, "<code>a</code> <samp>b</samp> <tt>c</tt>\n", "a{Code} b{Code} c{Code}|")
	// Large letters, and two styles in each other.
	expect_styled(t, "<B>a <I>b</I></B> c\n", "a {Bold}b{Bold, Italic} c|")
	// With the marks of Markdown.
	expect_styled(t, "**a <i>b</i>** <b>*c*</b>\n", "a {Bold}b{Bold, Italic} c{Bold, Italic}|")
	// A tag adds no space: "<b>a</b>b" is one word.
	expect_styled(t, "<b>a</b>b\n", "a{Bold}b|")
	// In a block of HTML: the space before the tag has the style of
	// the text before it.
	expect_styled(t, "<p align=\"center\">a <b>b</b> <code>c</code></p>\n", "a b{Bold} c{Code}|")
	expect_styled(t, "<p>one</p>\n<p><b>two</b></p>\n", "one|two{Bold}|")
	// In a heading and in a cell of a table.
	expect_styled(t, "# a <em>b</em>\n", "a b{Italic}|")
	expect_styled(t, "<h2><b>a</b> b</h2>\n", "a{Bold} b|")
	doc := parse("| <b>a</b> | b |\n| - | - |\n| <i>c | d |\n")
	defer destroy(&doc)
	table := block_at(&doc, 0)
	testing.expect_value(t, table.cells[0].spans[0].style, Inline_Set{.Bold})
	testing.expect_value(t, table.cells[2].spans[0].style, Inline_Set{.Italic})
	// A tag with no end tag ends with its cell.
	testing.expect_value(t, table.cells[3].spans[0].style, Inline_Set{})
}

// The styles that only HTML gives. "<kbd>" is code too: a group of
// inline code with the look of a key.
@(test)
test_the_tags_of_styles_that_only_html_gives :: proc(t: ^testing.T) {
	expect_styled(t, "<u>a</u> <ins>b</ins> <mark>c</mark>\n", "a{Underline} b{Underline} c{Highlight}|")
	expect_styled(t, "H<sub>2</sub>O x<sup>2</sup> <small>s</small>\n", "H2{Sub}O x2{Super} s{Small}|")
	expect_styled(t, "Press <kbd>Cmd</kbd>+<KBD>K</KBD>\n", "Press Cmd{Code, Key}+K{Code, Key}|")
	expect_styled(t, "<p align=\"center\"><kbd><b>A</b></kbd></p>\n", "A{Bold, Code, Key}|")
	// Two keys side by side are two spans, each its own box.
	doc := parse("<kbd>Ctrl</kbd><kbd>C</kbd> and <code>a</code><code>b</code>\n")
	defer destroy(&doc)
	testing.expect_value(t, len(block_at(&doc, 0).text.spans), 5)
	// A tag of code in a key stays in that key.
	expect_styled(t, "<kbd>A<code>B</code>C</kbd>\n", "ABC{Code, Key}|")
	// Two keys side by side in code are two keys.
	doc2 := parse("<code><kbd>A</kbd><kbd>B</kbd></code>\n")
	defer destroy(&doc2)
	testing.expect_value(t, len(block_at(&doc2, 0).text.spans), 2)
	// "<code>" in "<kbd>" stays code when the key ends.
	expect_styled(t, "<code><kbd>a</kbd>b</code>\n", "a{Code, Key}b{Code}|")
}

// A tag of a style with no end tag styles its block to the end, and no
// block after it; an end tag with no start does nothing.
@(test)
test_a_tag_of_a_style_with_no_end :: proc(t: ^testing.T) {
	expect_styled(t, "a <b>b\n\nc\n", "a b{Bold}|c|")
	expect_styled(t, "a </b>b <b>c</b></b> d\n", "a b c{Bold} d|")
	// An end tag ends its own tag, not another one of the same style.
	expect_styled(t, "a <b>one</strong> two</b> three\n", "a one two{Bold} three|")
	expect_styled(t, "<b><strong>a</strong>b</b>c\n", "ab{Bold}c|")
	expect_styled(t, "<p><b>a</p>\n\nb\n", "a{Bold}|b|")
	expect_styled(t, "<div>\n\n<b>a\n\nb\n\n</div>\n", "a{Bold}|b|")
	// In a list item and in a quote.
	expect_styled(t, "- <b>a\n- b\n\n> <i>c\n>\n> d\n", "a{Bold}|b|c{Italic}|d|")
	// Tags with no text in an item, before a list in it.
	expect_styled(t, "- <b><i>\n  - child\n- plain\n", "child|plain|")
	// In a block of HTML a style goes on in the next paragraph of that
	// block, as in a browser, and not after the block.
	expect_styled(t, "<p><b>a</p>\n<p>b</p>\n\nc\n", "a{Bold}|b{Bold}|c|")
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
		"a <b>b</b> c <i>d\n\n<p><code>e</code> f</p>\n\n<s>g</s>\n",
		// A "<details>" across Markdown blocks, one in a quote, and one
		// with no end tag.
		"a\n\n<details>\n<summary>S</summary>\n\nb\n\n- c\n\n</details>\n\nd\n\ne\n\nf\n",
		"> <details open>\n>\n> x\n\ny\n\nz\n",
		"<details>\n\nb\n\nc\n",
		"<details>\n<summary>S</summary>\nbody</details>after\n\nz\n\ny\n",
		// "<blockquote>" across Markdown blocks, "<hr>", and "<pre>".
		"a\n\n<blockquote>\n\nb\n\n- c\n\n</blockquote>\n\nd\n\ne\n",
		"a\n\n<hr>\n\nb\n\n<pre lang=\"go\">\nx &lt; 1\n\n  y\n</pre>\n\nc\n\nd\n",
		"> <pre>\n> abc\n> def\n> </pre>\n\nz\n",
		"<div>\n<pre>x</pre>\n<p>y</p>\n</div>\n\nz\n",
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
				testing.expectf(t, styled(&doc) == styled(&fresh), "%q at %d of %q:\n %s, not\n %s", change.text, at, source, styled(&doc), styled(&fresh))
				destroy(&fresh)
				destroy(&doc)
			}
		}
	}
}

// An image of raw HTML is known as one (for the preview of a picture in
// Read mode), and no call changes its tag: in Edit Mode its block shows
// as its source at the caret, and the tag is changed there as text.
@(test)
test_an_image_of_html_is_changed_as_text :: proc(t: ^testing.T) {
	doc := parse("text <img src=\"a.png\" width=\"20\"> end\n")
	defer destroy(&doc)
	parts, found := image_parts(&doc, 5)
	testing.expect(t, found && parts.html)
	testing.expect(t, image_has_address(&doc, parts))
	_, ok := image_edit(&doc, 5, "new", nil)
	testing.expect(t, !ok)
}

// In Edit Mode a block of HTML shows as its source while the caret is
// in it, and as what it says when the caret is out of it: the blocks
// are parsed again with the offset of the caret, as for a mark that is
// being typed.
@(private = "file")
show_at :: proc(doc: ^Document, block: int, reveal: Maybe(int)) {
	start, end := block_source(doc, block)
	pending := prepare(doc, {start, end, string(doc.source[start:end])}, reveal)
	defer discard(&pending)
	commit(doc, &pending)
}

@(test)
test_a_block_of_html_shows_as_its_source_at_the_caret :: proc(t: ^testing.T) {
	source := "before\n\n<p align=\"center\">\n  <img src=\"a.png\" width=\"20\"> one\n</p>\n\nafter\n"
	doc := parse(source)
	defer destroy(&doc)
	testing.expect_value(t, shown(&doc), "p Left: before|p Center: {a.png \"\" 20 0 0} one|p Left: after|")
	testing.expect(t, block_at(&doc, 1).two_shapes && !block_at(&doc, 1).html_source)
	// The block says where the caret makes it show as its source: all
	// of its lines, not the empty line after them.
	pairs: [dynamic]Pair
	defer delete(pairs)
	places := block_map(&doc, 1, &pairs)
	delete(places)
	from, to := 8, 8 + len("<p align=\"center\">\n  <img src=\"a.png\" width=\"20\"> one\n</p>")
	found := false
	for pair in pairs {
		found ||= pair.line && pair.from == from && pair.to == to
	}
	testing.expectf(t, found, "no pair from %d to %d in %v", from, to, pairs)
	// With the caret in it: one block, each line of the source as it
	// is, at the left.
	show_at(&doc, 1, from + 30)
	testing.expect_value(t, doc.count, 3)
	b := block_at(&doc, 1)
	testing.expect(t, b.two_shapes && b.html_source)
	testing.expect_value(t, b.align, base_left())
	testing.expect_value(t, text_of(&b.text), "<p align=\"center\">\n  <img src=\"a.png\" width=\"20\"> one\n</p>")
	// A paragraph for the keys, in the card of a code block for the eye.
	testing.expect(t, b.kind == .Paragraph && b.card)
	for span in b.text.spans {
		testing.expect(t, span.style == {} && !is_object(span))
	}
	testing.expect_value(t, text_of(&block_at(&doc, 2).text), "after")
	// Return in it is one line break of the source, so it stays one
	// block of HTML.
	places = block_map(&doc, 1)
	at := Address{block = 1, byte = len("<p align=\"center\">")}
	start, end, text, _, ok := line_break(&doc, places[:], at)
	delete(places)
	testing.expect(t, ok)
	testing.expect_value(t, text, "\n")
	testing.expect_value(t, start, from + len("<p align=\"center\">"))
	testing.expect_value(t, end, start)
	delete(text)
	// With the caret out of it: what it says again.
	show_at(&doc, 1, nil)
	testing.expect_value(t, shown(&doc), "p Left: before|p Center: {a.png \"\" 20 0 0} one|p Left: after|")
}

// The source of a block with a tag that hides the text after it still
// shows, and the tag still hides.
@(test)
test_the_source_of_a_block_that_hides_text_shows :: proc(t: ^testing.T) {
	doc := parse("<div>visible<script>\n\nhidden\n\n</script>\n\nend\n")
	defer destroy(&doc)
	testing.expect_value(t, shown(&doc), "p Left: visible|p Left: end|")
	show_at(&doc, 0, 6)
	testing.expect_value(t, doc.count, 2)
	testing.expect_value(t, text_of(&block_at(&doc, 0).text), "<div>visible<script>")
	testing.expect_value(t, text_of(&block_at(&doc, 1).text), "end")
	show_at(&doc, 0, nil)
	testing.expect_value(t, shown(&doc), "p Left: visible|p Left: end|")
}

// A tag that goes on after its block of HTML says the same of the
// Markdown blocks after it while its own block shows as its source.
@(test)
test_the_source_of_a_tag_still_says_where_the_blocks_stand :: proc(t: ^testing.T) {
	doc := parse("<div align=\"center\">\n\n# Title\n\n</div>\n\n<h2>a</h2>\n<p>b</p>\n\nend\n")
	defer destroy(&doc)
	testing.expect_value(t, shown(&doc), "h1 Center inside: Title|h2 Left: a|p Left inside: b|p Left: end|")
	// The caret in the first line: the tag as its source, and the
	// heading stays in the middle.
	show_at(&doc, 0, 3)
	testing.expect_value(t, text_of(&block_at(&doc, 0).text), "<div align=\"center\">")
	testing.expect_value(t, block_at(&doc, 1).align, base_center())
	testing.expect_value(t, text_of(&block_at(&doc, 1).text), "Title")
	show_at(&doc, 0, nil)
	testing.expect_value(t, shown(&doc), "h1 Center inside: Title|h2 Left: a|p Left inside: b|p Left: end|")
	// Two runs of one block of HTML are one block of source.
	second := block_start(&doc, 1)
	_ = second
	at := 0
	for at + 4 <= len(doc.source) && string(doc.source[at:at + 4]) != "<h2>" {
		at += 1
	}
	show_at(&doc, 1, at + 1)
	testing.expect_value(t, doc.count, 3)
	testing.expect_value(t, text_of(&block_at(&doc, 1).text), "<h2>a</h2>\n<p>b</p>")
	show_at(&doc, 1, nil)
	testing.expect_value(t, shown(&doc), "h1 Center inside: Title|h2 Left: a|p Left inside: b|p Left: end|")
}

@(private = "file")
base_left :: proc() -> base.Align {
	return .Left
}

@(private = "file")
base_center :: proc() -> base.Align {
	return .Center
}

@(private = "file")
text_of :: proc(t: ^Text) -> string {
	return string(t.bytes[:])
}

// Each block of a source with its marker, its depth of quotes, and the
// kind and the fold of the alert of a title: "title Details Closed 1: S".
@(private = "file")
details_shown :: proc(source: string) -> string {
	doc := parse(source)
	defer destroy(&doc)
	out: [dynamic]u8
	out.allocator = context.temp_allocator
	for i in 0 ..< doc.count {
		b := block_at(&doc, i)
		if b.marker == .Alert {
			kind, fold := alert_of(b)
			append(&out, fmt.tprintf("title %v %v ", kind, fold))
		}
		append(&out, fmt.tprintf("%d %d: %s|", b.quote_depth, details_depth(b), string(b.text.bytes[:])))
	}
	return string(out[:])
}

// A "<details>" is a container that folds: its "<summary>" is the title,
// closed with no `open`, with Markdown blocks or HTML in it, to its end
// tag, the end of the Markdown container it is in, or the end of the
// document. It has no ">" of the source: it is in `details_depth`, not in `quote_depth`.
@(test)
test_details_is_a_container_that_folds :: proc(t: ^testing.T) {
	cases := [][2]string {
		{"<details>\n<summary>Title</summary>\n\nBody text\n\n</details>\n\nAfter\n", "title Details Closed 0 1: Title|0 1: Body text|0 0: After|"},
		{"<details open>\n<summary>T</summary>\n<p>a</p>\n</details>\n", "title Details Open 0 1: T|0 1: a|"},
		// No "<summary>": a title with no text, which shows a word.
		{"<details>\n\nBody\n\n</details>\n", "title Details Closed 0 1: |0 1: Body|"},
		// In a quote: it ends with the quote.
		{"> <details>\n> <summary>S</summary>\n>\n> in\n\nout\n", "title Details Closed 1 1: S|1 1: in|0 0: out|"},
		// No end tag, and an end tag with no start.
		{"<details>\n<summary>S</summary>\n\nx\n", "title Details Closed 0 1: S|0 1: x|"},
		{"a\n\n</details>\n\nb\n", "0 0: a|0 0: b|"},
		// Two, one in the other.
		{"<details>\n<summary>A</summary>\n<details>\n<summary>B</summary>\n\nc\n\n</details>\n</details>\n\nd\n", "title Details Closed 0 1: A|title Details Closed 0 2: B|0 2: c|0 0: d|"},
		// An empty "<summary>" is the title, and a comment before one
		// does not hide it.
		{"<details>\n<summary></summary>\n<p>Body</p>\n</details>\n", "title Details Closed 0 1: |0 1: Body|"},
		{"<details>\n<!-- c -->\n<summary>Title</summary>\n\nBody\n\n</details>\n", "title Details Closed 0 1: Title|0 1: Body|"},
		// An end tag after text: the text after it on its line goes on
		// in that block, which ends the container.
		{"<details>\n<summary>S</summary>\nbody</details>after\n\nz\n", "title Details Closed 0 1: S|0 1: body\nafter|0 0: z|"},
		// After text on its line, a block cannot start: a plain tag. Also
		// after text that a later line of the block has.
		{"<div>\na\nb<details>\n\nbody\n\n</details>\n</div>\n", "0 0: a b|0 0: body|"},
		// After text on the line before, a container.
		{"<div>\nText\n<details>\n<summary>S</summary>\n\nBody\n\n</details>\n</div>\n", "0 0: Text|title Details Closed 0 1: S|0 1: Body|"},
		{"<div>\n<img\nsrc=\"i.png\"><details>\n\nbody\n\n</details>\n</div>\n", "0 0: \uFFFC|0 0: body|"},
		{"<p>x<img src=\"i.png\"><details>\n<summary>S</summary>\n</details></p>\n\nz\n", "0 0: x\uFFFC|0 0: S|0 0: z|"},
		{"<div>before<details><summary>T</summary>body</details>after</div>\n", "0 0: before\nT\nbody\nafter|"},
		// The end tag of a "<details>" in one with no container ends
		// that one, and the end tag of the outer one ends none.
		{"before<details>\n<details>\n<summary>N</summary>\n\nin\n\n</details>\n\nafter\n\n</details>\n\nlast\n", "0 0: before|title Details Closed 0 1: N|0 1: in|0 0: after|0 0: last|"},
		// A callout of Markdown with the name is a note.
		{"> [!details]\n> x\n", "title Note None 1 0: |1 0: x|"},
	}
	for c in cases {
		testing.expectf(t, details_shown(c[0]) == c[1], "%q: %q, not %q", c[0], details_shown(c[0]), c[1])
	}
}

// Past the containers that a block knows the kinds of, a "<details>" is a
// plain tag: the block after the inner ones is in the ones that are open.
@(test)
test_details_past_nest_most_are_plain_tags :: proc(t: ^testing.T) {
	b := strings.builder_make(context.temp_allocator)
	for _ in 0 ..< NEST_MOST {
		strings.write_string(&b, "<details open>\n<summary>o</summary>\n\n")
	}
	strings.write_string(&b, "<details>\n<summary>deep</summary>\n\nin\n\n</details>\n\ntail\n")
	doc := parse(strings.to_string(b))
	defer destroy(&doc)
	last := block_at(&doc, doc.count - 1)
	testing.expect_value(t, string(last.text.bytes[:]), "tail")
	testing.expect_value(t, details_depth(last), NEST_MOST)
	testing.expect_value(t, nest_depth(last), NEST_MOST)
}

// A "<details>" that its Markdown container ends is no longer open in the
// HTML: its `align` does not go on to the blocks after the container.
@(test)
test_details_that_a_quote_ends_give_no_align_after_it :: proc(t: ^testing.T) {
	doc := parse("> <details align=\"center\">\n> <summary>S</summary>\n>\n> in\n\nout\n\n<div>\n\nlast\n\n</div>\n")
	defer destroy(&doc)
	testing.expect_value(t, doc.count, 4)
	testing.expect_value(t, block_at(&doc, 1).align, base.Align.Center)
	for i in 2 ..< doc.count {
		testing.expect_value(t, block_at(&doc, i).align, base.Align{})
	}
}

// The block before a "<details>" has its lines to the tag, not the lines
// of the "<details>": a copy of it has none of them.
@(test)
test_the_block_before_details_ends_at_its_tag :: proc(t: ^testing.T) {
	source := "<div>\nText\n<details>\n<summary>S</summary>\n\nBody\n\n</details>\n</div>\n"
	doc := parse(source)
	defer destroy(&doc)
	b := block_at(&doc, 0)
	testing.expect_value(t, string(b.text.bytes[:]), "Text")
	testing.expect_value(t, b.source + int(b.lines), len("<div>\nText\n"))
}

// Each block of a source: its kind, its quotes of the source and of raw
// HTML, the language of code, and its text.
@(private = "file")
blocks_shown :: proc(source: string) -> string {
	doc := parse(source)
	defer destroy(&doc)
	out: [dynamic]u8
	out.allocator = context.temp_allocator
	for i in 0 ..< doc.count {
		b := block_at(&doc, i)
		append(&out, fmt.tprintf("%v %d %d", b.kind, b.quote_depth, html_quote_depth(b)))
		if b.language != "" {
			append(&out, fmt.tprintf(" %s", b.language))
		}
		append(&out, fmt.tprintf(": %s|", string(b.text.bytes[:])))
	}
	return string(out[:])
}

// "<blockquote>" is a quote with no marks of the source, to its end tag
// or to the end of the Markdown container that it is in; "<hr>" alone on
// its line is a rule; "<pre>" on lines of its own is code, as it is.
@(test)
test_blockquote_hr_and_pre :: proc(t: ^testing.T) {
	cases := [][2]string {
		{"<blockquote>\n\nquoted\n\n</blockquote>\n\nafter\n", "Paragraph 0 1: quoted|Paragraph 0 0: after|"},
		{"<blockquote>\n<p>a</p>\n</blockquote>\nb\n\nc\n", "Paragraph 0 1: a|Paragraph 0 0: b|Paragraph 0 0: c|"},
		{"> <blockquote>\n>\n> x\n\ny\n", "Paragraph 1 1: x|Paragraph 0 0: y|"},
		{"<details>\n<summary>S</summary>\n<blockquote>\n\nq\n\n</blockquote>\n</details>\n\nz\n", "Paragraph 0 0: S|Paragraph 0 1: q|Paragraph 0 0: z|"},
		{"<div>a<blockquote>b</blockquote></div>\n", "Paragraph 0 0: a\nb|"},
		{"a\n\n<hr>\n\nb\n", "Paragraph 0 0: a|Rule 0 0: |Paragraph 0 0: b|"},
		{"<div>\nx\n<hr/>\ny\n</div>\n", "Paragraph 0 0: x|Rule 0 0: |Paragraph 0 0: y|"},
		{"<div>a <hr> b</div>\n", "Paragraph 0 0: a\nb|"},
		{"<pre>\n  a &lt; b\n\n  c\n</pre>\n\nd\n", "Code 0 0:   a < b\n\n  c|Paragraph 0 0: d|"},
		{"<pre lang=\"go\">x := 1</pre>\n", "Code 0 0 go: x := 1|"},
		{"<pre><code class=\"hl language-rust\">fn <b>main</b>()</code></pre>\n", "Code 0 0 rust: fn main()|"},
		{"<pre>a<br>b</pre>\n", "Code 0 0: a\nb|"},
		// The words after a rule on their line are one paragraph.
		{"<div>\na\n<hr>\nb c\n</div>\n", "Paragraph 0 0: a|Rule 0 0: |Paragraph 0 0: b c|"},
		// An end tag of an outer container ends the ones in it too.
		{"<blockquote>\n<details open>\n<summary>S</summary>\n\nq\n\n</blockquote>\n\nafter\n", "Paragraph 0 1: S|Paragraph 0 1: q|Paragraph 0 0: after|"},
		// Text that does not show stays hidden in a "<pre>".
		{"<div>\n<pre>\n<script>hidden</script>\nkept\n</pre>\n</div>\n", "Code 0 0: \nkept|"},
		// "</div>" ends a container open in it; "</details>" then ends its own.
		{"<details open>\n<summary>S</summary>\n<div>\n<blockquote>\n\nx\n\n</div>\n\ny\n\n</details>\n\nz\n", "Paragraph 0 0: S|Paragraph 0 1: x|Paragraph 0 0: y|Paragraph 0 0: z|"},
		// A plain "<pre>" (text after its end tag), then many more.
		{"<div>\n<pre>\n<pre>\nx</pre> y\n</div>\n", "Paragraph 0 0: x\ny|"},
		{"<pre lang=\"c&#43;&#43;\">x</pre>\n", "Code 0 0 c++: x|"},
		{"<pre><code class=\"a\tlanguage-go\">x</code></pre>\n", "Code 0 0 go: x|"},
		// Next to text: a plain tag.
		{"<div>a<pre>x</pre></div>\n", "Paragraph 0 0: a\nx|"},
		{"<pre>x</pre> after\n", "Paragraph 0 0: x\nafter|"},
	}
	for c in cases {
		testing.expectf(t, blocks_shown(c[0]) == c[1], "%q: %q, not %q", c[0], blocks_shown(c[0]), c[1])
	}
}

// A rule or code of a block of HTML has its lines to the end of its tag,
// not to the end of the block of HTML: a copy of it has no more.
@(test)
test_html_rule_and_code_end_at_their_tags :: proc(t: ^testing.T) {
	cases := [][3]string {
		{"<div>\n<pre>x</pre>\n<p>y</p>\n</div>\n", "Code", "<div>\n<pre>x</pre>\n"},
		{"<div>\nx\n<hr>\n<p>y</p>\n</div>\n", "Rule", "<hr>\n"},
	}
	for c in cases {
		doc := parse(c[0])
		defer destroy(&doc)
		found := false
		for i in 0 ..< doc.count {
			b := block_at(&doc, i)
			if fmt.tprint(b.kind) != c[1] {
				continue
			}
			found = true
			lines := c[0][b.source:][:int(b.lines)]
			testing.expectf(t, lines == c[2], "%q: %q, not %q", c[0], lines, c[2])
		}
		testing.expectf(t, found, "%q: no %s", c[0], c[1])
	}
}

// A line break of a "<pre>" maps from the end of its line to the text of
// the next line, in a quote and with CRLF: an offset of the source at
// the start of a line is the start of that line in the text.
@(test)
test_pre_line_breaks_map_to_their_bytes :: proc(t: ^testing.T) {
	sources := []string{"<pre>abc\ndef</pre>\n", "> <pre>abc\n> def</pre>\n", "<pre>abc\r\ndef</pre>\r\n"}
	for source in sources {
		doc := parse(source)
		defer destroy(&doc)
		block := -1
		for i in 0 ..< doc.count {
			if block_at(&doc, i).kind == .Code {
				block = i
			}
		}
		if !testing.expectf(t, block >= 0, "%q: no code", source) {
			continue
		}
		places := block_map(&doc, block)
		defer delete(places)
		d := strings.index(source, "def")
		testing.expectf(t, address_in(places[:], block, d).byte == 4, "%q: %v", source, address_in(places[:], block, d))
		// The start of the second line in the text is where its text
		// starts in the source.
		offset, ok := text_place(&doc, places[:], {block = block, byte = 4})
		testing.expectf(t, ok && offset == d, "%q: %d, not %d", source, offset, d)
	}
}

// An end tag that drops the start tag of a container ends it: the
// "<details>" around it then ends with its own end tag, and the block
// after it is in no container of raw HTML.
@(test)
test_an_end_tag_ends_the_containers_in_it :: proc(t: ^testing.T) {
	doc := parse("<details open>\n<summary>S</summary>\n<div>\n<blockquote>\n\nx\n\n</div>\n\ny\n\n</details>\n\nz\n")
	defer destroy(&doc)
	last := block_at(&doc, doc.count - 1)
	testing.expect_value(t, string(last.text.bytes[:]), "z")
	testing.expect_value(t, html_depth(last), 0)
	testing.expect_value(t, details_depth(block_at(&doc, doc.count - 2)), 1)
}

// A self-closed tag whose text does not show hides nothing in a "<pre>";
// one whose end tag is in a later block of HTML hides to that end tag.
// An end tag that a Markdown container stops keeps its start tag: a
// later end tag ends the container.
@(test)
test_pre_hidden_text_and_kept_containers :: proc(t: ^testing.T) {
	shown := blocks_shown("<div>\n<pre>\n<script />kept\n</pre>\n</div>\n")
	testing.expectf(t, strings.contains(shown, "kept"), "%q", shown)
	shown = blocks_shown("<div>\n<pre>\n<script>\n\nhidden\n\n</script>\nkept\n</pre>\n</div>\n")
	testing.expectf(t, !strings.contains(shown, "hidden") && strings.contains(shown, "kept"), "%q", shown)
	doc := parse("<blockquote>\n\n> </blockquote>\n> x\n\nafter\n\n</blockquote>\n\nlast\n")
	defer destroy(&doc)
	last := block_at(&doc, doc.count - 1)
	testing.expect_value(t, string(last.text.bytes[:]), "last")
	testing.expect_value(t, html_depth(last), 0)
}

// A "<summary>" after an empty line is still the title of its
// "<details>"; with no "<summary>" the title is the word of the host.
@(test)
test_details_summary_after_an_empty_line :: proc(t: ^testing.T) {
	doc := parse("<details>\n\n<summary>Title</summary>\n\nBody\n\n</details>\n")
	defer destroy(&doc)
	first := block_at(&doc, 0)
	testing.expect_value(t, first.marker, Marker.Alert)
	testing.expect_value(t, string(first.text.bytes[:]), "Title")
	doc2 := parse("<details>\n\nBody\n\n</details>\n")
	defer destroy(&doc2)
	testing.expect_value(t, block_at(&doc2, 0).marker, Marker.Alert)
	testing.expect_value(t, len(block_at(&doc2, 0).text.bytes), 0)
	testing.expect_value(t, string(block_at(&doc2, 1).text.bytes[:]), "Body")
}

// A "<picture>" with a "<source>" for a dark page: its image has the
// address of the "<img>" and the dark one beside it. A source for a
// light page is the address; one for another media query is none.
@(test)
test_picture_sources_for_a_dark_page :: proc(t: ^testing.T) {
	image :: proc(doc: ^Document, block: int) -> Target {
		for span in block_at(doc, block).text.spans {
			if target, ok := image_target(doc, span); ok {
				return target
			}
		}
		return {}
	}
	doc := parse(`<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="dark.png 1x, dark@2x.png 2x">
    <source media="(min-width: 600px)" srcset="wide.png">
    <img src="light.png" alt="Logo">
  </picture>
</p>

<picture><source media="(prefers-color-scheme:light)" srcset="day.png"><img src="night.png"></picture> after

<img src="plain.png">
`)
	defer destroy(&doc)
	first := image(&doc, 0)
	testing.expect_value(t, first.address, "light.png")
	testing.expect_value(t, first.dark, "dark.png")
	testing.expect_value(t, first.alt, "Logo")
	second := image(&doc, 1)
	testing.expect_value(t, second.address, "day.png")
	testing.expect_value(t, second.dark, "night.png")
	plain := image(&doc, 2)
	testing.expect_value(t, plain.address, "plain.png")
	testing.expect_value(t, plain.dark, "")
	// A source out of a "<picture>", with more conditions, or in another
	// block than its image is of no image; a comma of a "data:" address
	// stays in it.
	other := parse(`<source media="(prefers-color-scheme: dark)" srcset="wrong.png"><img src="alone.png">

<picture><source media="print and (prefers-color-scheme: dark)" srcset="print.png"><source media=" ( Prefers-Color-Scheme :
 DARK ) " srcset="data:image/png;base64,AAAA, b.png 2x"><img src="light.png"></picture>

<picture>
<source media="(prefers-color-scheme: dark)" srcset="far.png">

<img src="near.png">
</picture>
`)
	defer destroy(&other)
	// Entities are characters before the values are read.
	coded := parse(`<picture><source media="(prefers-color-scheme&#58; dark)" srcset="dark.png&#32;1x"><img src="light.png"></picture>`)
	defer destroy(&coded)
	testing.expect_value(t, image(&coded, 0).dark, "dark.png")
	testing.expect_value(t, image(&other, 0).dark, "")
	testing.expect_value(t, image(&other, 1).dark, "data:image/png;base64,AAAA")
	last := other.count - 1
	for last > 0 && image(&other, last).address == "" {
		last -= 1
	}
	testing.expect_value(t, image(&other, last).address, "near.png")
	testing.expect_value(t, image(&other, last).dark, "")
}

// A "<table>" of raw HTML is a table: a row for each "<tr>", the first
// row the header, the text, styles, links, and pictures of its cells,
// the alignment of `align`, and empty cells for `colspan` and
// `rowspan`. It has no table edits.
@(test)
test_html_table :: proc(t: ^testing.T) {
	cell :: proc(doc: ^Document, block, i: int) -> string {
		return string(block_at(doc, block).cells[i].bytes[:])
	}
	doc := parse(`Before.

<table>
  <tr>
    <th>Name</th>
    <th align="right">Count</th>
  </tr>
  <tr>
    <td><b>Apples</b>
      and pears</td>
    <td>12</td>
  </tr>
  <tr><td colspan="2">Both<br>lines</td></tr>
  <tr><td rowspan="2">Tall</td><td>a</td></tr>
  <tr><td>b</td></tr>
</table>

After.
`)
	defer destroy(&doc)
	testing.expect_value(t, doc.count, 3)
	b := block_at(&doc, 1)
	testing.expect_value(t, b.kind, Block_Kind.Table)
	testing.expect_value(t, b.columns, 2)
	testing.expect_value(t, len(b.cells), 10)
	testing.expect_value(t, b.aligns[1], base.Align.Right)
	testing.expect_value(t, cell(&doc, 1, 0), "Name")
	testing.expect_value(t, cell(&doc, 1, 2), "Apples and pears")
	testing.expect(t, .Bold in b.cells[2].spans[0].style)
	testing.expect_value(t, cell(&doc, 1, 3), "12")
	testing.expect_value(t, cell(&doc, 1, 4), "Both\nlines")
	testing.expect_value(t, cell(&doc, 1, 5), "")
	testing.expect_value(t, cell(&doc, 1, 6), "Tall")
	testing.expect_value(t, cell(&doc, 1, 7), "a")
	testing.expect_value(t, cell(&doc, 1, 8), "")
	testing.expect_value(t, cell(&doc, 1, 9), "b")
	testing.expect(t, b.two_shapes)
	testing.expect(t, !b.pictured)
	testing.expect(t, !table_op_allowed(b, .Row_Below, 1, 0))
	testing.expect_value(t, string(block_at(&doc, 2).text.bytes[:]), "After.")
	// A table with an empty line in it is two blocks of HTML: its tags
	// stay plain.
	split := parse("<table>\n<tr><td>a</td>\n\n<td>b</td></tr>\n</table>\n")
	defer destroy(&split)
	for i in 0 ..< split.count {
		testing.expect(t, block_at(&split, i).kind != .Table)
	}
	// A row with only the cell of a "rowspan" above is a row (the cells
	// after it stay in their columns); an empty row is none. A tag of a
	// block in a cell starts a line, also its end tag.
	rows := parse(`<table>
<tr><td rowspan="2">A</td><td>B</td></tr>
<tr></tr>
<tr><td>C</td><td>D</td></tr>
<tr></tr>
<tr><td><p>one</p>two</td><td><div>x</div></td></tr>
</table>
`)
	defer destroy(&rows)
	r := block_at(&rows, 0)
	testing.expect_value(t, r.kind, Block_Kind.Table)
	testing.expect_value(t, r.columns, 2)
	testing.expect_value(t, len(r.cells), 8)
	testing.expect_value(t, cell(&rows, 0, 2), "")
	testing.expect_value(t, cell(&rows, 0, 4), "C")
	testing.expect_value(t, cell(&rows, 0, 5), "D")
	testing.expect_value(t, cell(&rows, 0, 6), "one\ntwo")
	testing.expect_value(t, cell(&rows, 0, 7), "x")
	// The space before a style in a cell is not in the style.
	space := parse("<table>\n<tr><td>a <code>b</code> c</td></tr>\n</table>\n")
	defer destroy(&space)
	sc := block_at(&space, 0).cells[0]
	testing.expect_value(t, string(sc.bytes[:]), "a b c")
	for span in sc.spans {
		if .Code in span.style {
			testing.expect_value(t, string(sc.bytes[span.start:span.end]), "b")
		}
	}
	// The end of the table is read as a tag: not in a comment or a value.
	tags := parse(`<table>
<tr><td title="</table>"><!-- <table> -->A</td></tr>
<!-- </table>
-->
<tr><td>B</td></tr>
</table>
`)
	defer destroy(&tags)
	testing.expect_value(t, tags.count, 1)
	g := block_at(&tags, 0)
	testing.expect_value(t, g.kind, Block_Kind.Table)
	testing.expect_value(t, len(g.cells), 2)
	testing.expect_value(t, cell(&tags, 0, 0), "A")
	testing.expect_value(t, cell(&tags, 0, 1), "B")
	// A "<script>" in a cell that ends after the table: no table, and the
	// text after the table stays hidden.
	script := parse("<table>\n<tr><td><script>hidden</td></tr>\n</table>\n\nAFTER\n\n</script>\n")
	defer destroy(&script)
	for i in 0 ..< script.count {
		testing.expect(t, block_at(&script, i).kind != .Table)
		testing.expect(t, !strings.contains(string(block_at(&script, i).text.bytes[:]), "AFTER"))
	}
}

// A table with more cells than a table can have keeps its first rows,
// with no memory for the cells after them, also for large spans.
@(test)
test_html_table_cell_limit :: proc(t: ^testing.T) {
	wide := strings.builder_make()
	defer strings.builder_destroy(&wide)
	strings.write_string(&wide, "<table>\n<tr>")
	for _ in 0 ..< 2000 {
		strings.write_string(&wide, `<td colspan="100">A</td>`)
	}
	strings.write_string(&wide, "</tr>\n<tr><td>B</td></tr>\n")
	for _ in 0 ..< 200 {
		strings.write_string(&wide, `<tr><td colspan="100" rowspan="100">C</td></tr>` + "\n")
	}
	strings.write_string(&wide, "</table>\n")
	doc := parse(strings.to_string(wide))
	defer destroy(&doc)
	b := block_at(&doc, 0)
	testing.expect_value(t, b.kind, Block_Kind.Table)
	testing.expect(t, doc.cells_cut)
	testing.expect(t, len(b.cells) > 0)
	testing.expect(t, len(b.cells) <= MIN_TABLE_CELLS + len(doc.source))
	testing.expect_value(t, string(b.cells[0].bytes[:]), "A")
}

// A picture in a cell of a table of HTML marks the table as one with
// pictures, so its rows get the height of the picture when it loads.
@(test)
test_html_table_with_a_picture :: proc(t: ^testing.T) {
	doc := parse("<table>\n<tr><td><img src=\"a.png\" width=\"64\"><br>Name</td></tr>\n</table>\n")
	defer destroy(&doc)
	b := block_at(&doc, 0)
	testing.expect_value(t, b.kind, Block_Kind.Table)
	testing.expect(t, b.pictured)
}
