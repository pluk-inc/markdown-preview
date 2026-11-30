package document

import "core:fmt"
import "core:testing"

// The pieces of a raw HTML text, as one line for each: its kind, its
// name, its attributes, and its text.
@(private = "file")
pieces :: proc(s: string) -> string {
	out: [dynamic]u8
	out.allocator = context.temp_allocator
	at := 0
	for {
		token := html_next(s, &at) or_break
		line: string
		switch token.kind {
		case .Text:
			line = fmt.tprintf("text %q\n", s[token.start:token.end])
		case .Open:
			line = fmt.tprintf("open %s [%s]%s\n", token.name, token.attributes, token.closed ? " closed" : "")
		case .Close:
			line = fmt.tprintf("close %s\n", token.name)
		case .Comment:
			line = fmt.tprintf("comment %q\n", s[token.start:token.end])
		}
		append(&out, line)
	}
	return string(out[:])
}

@(test)
test_raw_html_is_tags_and_text :: proc(t: ^testing.T) {
	testing.expect_value(
		t,
		pieces("<p align=\"center\">\n  <img src=\"a.png\" width=128 />\n</p>"),
		"open p [ align=\"center\"]\n" + "text \"\\n  \"\n" + "open img [ src=\"a.png\" width=128 ] closed\n" + "text \"\\n\"\n" + "close p\n",
	)
	testing.expect_value(t, pieces("a <B>b</B> c"), "text \"a \"\n" + "open B []\n" + "text \"b\"\n" + "close B\n" + "text \" c\"\n")
	testing.expect_value(t, pieces("<br><br/>"), "open br []\n" + "open br [] closed\n")
	// A "/" at the end of a value with no quotes is of the value.
	testing.expect_value(t, pieces("<a href=/docs/>"), "open a [ href=/docs/]\n")
	testing.expect_value(t, pieces("<img src=\"a.png\"/><img src='a.png' />"), "open img [ src=\"a.png\"] closed\n" + "open img [ src='a.png' ] closed\n")
	testing.expect_value(t, html_hidden_end("if (a<b) x(\"</p>\") </SCRIPT> y", 0, .Script), 19)
	testing.expect_value(t, html_hidden_end("no end", 0, .Script), 6)
	testing.expect_value(t, html_hidden_end("a</scripts>b</script >c", 0, .Script), 12)
}

@(test)
test_what_a_page_does_not_show_is_a_comment :: proc(t: ^testing.T) {
	testing.expect_value(t, pieces("a<!-- b > c -->d"), "text \"a\"\n" + "comment \"<!-- b > c -->\"\n" + "text \"d\"\n")
	testing.expect_value(t, pieces("<!DOCTYPE html><?x y?><![CDATA[ <b> ]]>"), "comment \"<!DOCTYPE html>\"\n" + "comment \"<?x y?>\"\n" + "comment \"<![CDATA[ <b> ]]>\"\n")
	// A comment with no end goes to the end of the text.
	testing.expect_value(t, pieces("a<!-- b"), "text \"a\"\n" + "comment \"<!-- b\"\n")
}

@(test)
test_a_less_than_that_starts_no_tag_is_text :: proc(t: ^testing.T) {
	testing.expect_value(t, pieces("1 < 2 <b>"), "text \"1 \"\n" + "text \"< 2 \"\n" + "open b []\n")
	testing.expect_value(t, pieces("a <b"), "text \"a \"\n" + "text \"<b\"\n")
	testing.expect_value(t, pieces("</>x"), "text \"</>x\"\n")
	// A ">" in a quoted value is no end of the tag.
	testing.expect_value(t, pieces("<a title=\"a > b\" href='x>y'>t</a>"), "open a [ title=\"a > b\" href='x>y']\n" + "text \"t\"\n" + "close a\n")
}

@(test)
test_the_attributes_of_a_tag :: proc(t: ^testing.T) {
	attributes := " SRC=\"a b.png\" width = 128 alt='it''s' open data-x=1/"
	check :: proc(t: ^testing.T, attributes, name, value: string, has: bool, loc := #caller_location) {
		got, found := html_attribute(attributes, name)
		testing.expect_value(t, found, has, loc)
		testing.expect_value(t, got, value, loc)
	}
	check(t, attributes, "src", "a b.png", true)
	check(t, attributes, "width", "128", true)
	check(t, attributes, "alt", "it", true)
	check(t, attributes, "open", "", true)
	check(t, attributes, "data-x", "1/", true)
	check(t, attributes, "height", "", false)
	// The first one with a name.
	check(t, " a=1 a=2", "a", "1", true)
	check(t, "", "a", "", false)
	check(t, " = x a", "a", "", true)
}

@(test)
test_the_names_of_the_tags :: proc(t: ^testing.T) {
	testing.expect_value(t, html_tag("img"), Html_Tag.Img)
	testing.expect_value(t, html_tag("IMG"), Html_Tag.Img)
	testing.expect_value(t, html_tag("H3"), Html_Tag.H3)
	testing.expect_value(t, html_level(.H3), 3)
	testing.expect_value(t, html_level(.P), 0)
	testing.expect_value(t, html_tag("blink"), Html_Tag.Unknown)
	testing.expect_value(t, html_tag(""), Html_Tag.Unknown)
	testing.expect(t, html_text_is_hidden(.Script))
	testing.expect(t, !html_text_is_hidden(.P))
	testing.expect(t, html_is_block(.Center))
	testing.expect(t, !html_is_block(.A))
}

@(test)
test_a_tag_with_another_attribute :: proc(t: ^testing.T) {
	check :: proc(t: ^testing.T, tag, name, value, want: string, loc := #caller_location) {
		testing.expect_value(t, html_tag_with(tag, name, value, context.temp_allocator), want, loc)
	}
	check(t, "<img src=\"a.png\" width=\"20\">", "src", "b c.png", "<img src=\"b c.png\" width=\"20\">")
	check(t, "<img src=a.png width=20>", "src", "b.png", "<img src=\"b.png\" width=20>")
	check(t, "<IMG SRC='a.png'/>", "src", "b.png", "<IMG src=\"b.png\"/>")
	// A new attribute goes after the last one.
	check(t, "<img src=\"a.png\">", "alt", "a \"cat\" & <dog>", "<img src=\"a.png\" alt=\"a &quot;cat&quot; &amp; &lt;dog&gt;\">")
	check(t, "<img src=\"a.png\" />", "alt", "x", "<img src=\"a.png\" alt=\"x\" />")
	check(t, "<img>", "alt", "x", "<img alt=\"x\">")
	check(t, "<img alt src=a.png>", "alt", "x", "<img alt=\"x\" src=a.png>")
	// What is no start tag stays.
	check(t, "</img>", "alt", "x", "</img>")
	check(t, "text", "alt", "x", "text")
}
