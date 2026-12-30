package document

import "core:strings"
import "core:testing"

@(test)
test_the_place_that_raw_html_names :: proc(t: ^testing.T) {
	Case :: struct {
		source, name, shows: string,
	}
	cases := []Case {
		{"[x](#ITEM-1)\n\n<a id=\"ITEM-1\"></a>\n### Title\n", "ITEM-1", "### Title"},
		{"text\n\n<a id='x'></a>\n\n## Title\n", "x", "## Title"},
		{"text\n<a id=x></a>\n## Title\n", "x", "## Title"},
		{"<a name=\"x\"></a>\n\nText\n", "x", "Text"},
		{"<a name=\"x\"></a>\n\nOne\n\n<p id=\"x\">Two</p>\n", "x", "Two"},
		{"<p name=\"x\">One</p>\n", "x", ""},
		{"## <a id=\"x\"></a>Title\n", "x", "Title"},
		{"One <a id=\"x\"></a> two\n\nThree\n", "x", "two"},
		{"One <a id=\"x\"></a>\n\nTwo\n", "x", "<a id"},
		{"| a |\n|---|\n| <a id=\"x\"></a>b |\n", "x", "b |"},
		{"> <a id=\"x\"></a>\n> ## Title\n", "x", "## Title"},
		{"<div id=\"x\">\n<!-- no -->\n<img src=\"a.png\">\n</div>\n", "x", "<img"},
		{"<A ID=\"a&amp;b\"></A>\n\nText\n", "a&b", "Text"},
		{"<a id=\"a\"></a><a id=\"b\"></a>\n\nText\n", "b", "Text"},
		{"---\nk: v\n---\n\n<a id=\"x\"></a>\n\nText\n", "x", "Text"},
		{"<a id=\"X\"></a>\n\nText\n", "x", ""},
		{"`<a id=\"x\"></a>`\n\nText\n", "x", ""},
		{"```\n<a id=\"x\"></a>\n```\n\nText\n", "x", ""},
		{"<!-- <a id=\"x\"></a> -->\n\nText\n", "x", ""},
		{"<script>\n'<a id=\"x\">'\n</script>\n\nText\n", "x", ""},
		{"In <script>'<a id=\"x\"></a>'</script> end.\n\nText\n", "x", ""},
		{"In <script> one\n\n<a id=\"x\"></a>Text\n", "x", "Text"},
		{"In <script>'<a id=\"x\"></a>'\n\n## x\n", "x", ""},
		{"> In <script> one\n>\n> <a id=\"x\"></a>Text\n", "x", "Text"},
		{"- In <script> one\n- <a id=\"x\"></a>Text\n", "x", "Text"},
		{"<a id=\"a&amp;b\"></a>One\n\n<a id=\"a&amp;amp;b\"></a>Two\n", "a&amp;b", "Two"},
		{"<a data-id=\"x\"></a>\n\nText\n", "x", ""},
		{"<a id=\"\"></a>\n\nText\n", "", ""},
	}
	for c in cases {
		doc := parse(c.source)
		defer destroy(&doc)
		tag, offset, ok := named_place(&doc, c.name)
		testing.expectf(t, ok == (c.shows != ""), "%q: %v", c.source, ok)
		if ok {
			testing.expect_value(t, c.source[tag], '<')
			testing.expectf(t, strings.has_prefix(c.source[offset:], c.shows), "%q: at %q", c.source, c.source[offset:])
		}
	}
	last := parse("Text\n\n<a id=\"end\"></a>\n")
	defer destroy(&last)
	tag, offset, ok := named_place(&last, "end")
	testing.expect(t, ok)
	testing.expect_value(t, tag, 6)
	testing.expect_value(t, offset, len(last.source))
}
