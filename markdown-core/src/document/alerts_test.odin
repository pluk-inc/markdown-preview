package document

import "core:strings"
import "core:testing"

// An alert is a container of its own kind, and its first block of text
// is its title, to the end of the line of the tag, with no text for the
// tag: the kind, the fold, and the title as the web renderer reads them
// (`EscapingHTMLFormatter.renderAlertIfPresent`).
@(test)
test_an_alert_has_a_title_block_and_a_body :: proc(t: ^testing.T) {
	cases := []struct {
		source: string,
		title:  string,
		kind:   Alert_Kind,
		fold:   Fold,
		type:   string,
		body:   string,
	} {
		{"> [!NOTE]\n> Body text.\n", "", .Note, .None, "NOTE", "Body text."},
		{"> [!faq]- Why?\n> Because.\n", "Why?", .Question, .Closed, "faq", "Because."},
		{"> [!tip]+ Open one\n", "Open one", .Tip, .Open, "tip", ""},
		{"> [!custom-type] Mine\n> x\n", "Mine", .Note, .None, "custom-type", "x"},
		{"> [!WARNING]\n> - an item\n", "", .Warning, .None, "WARNING", ""},
		{"> [!tip]Close\n> b\n", "Close", .Tip, .None, "tip", "b"},
	}
	for c in cases {
		doc := parse(c.source)
		defer destroy(&doc)
		if !testing.expectf(t, doc.count >= 1, "%q: no block", c.source) {
			continue
		}
		title := block_at(&doc, 0)
		kind, fold := alert_of(title)
		testing.expectf(t, title.marker == .Alert, "%q: marker %v", c.source, title.marker)
		testing.expectf(t, string(title.text.bytes) == c.title, "%q: title %q", c.source, string(title.text.bytes))
		testing.expectf(t, kind == c.kind && fold == c.fold, "%q: %v %v", c.source, kind, fold)
		testing.expectf(t, alert_type(&doc, 0) == c.type, "%q: type %q", c.source, alert_type(&doc, 0))
		testing.expectf(t, nest_at(title, 0) == .Alert && title.quote_depth == 1, "%q: nest", c.source)
		// The title block has the line of the tag; the body starts at the
		// next line.
		testing.expectf(t, block_start(&doc, 0) == 0 && int(title.lines) == strings.index_byte(c.source, '\n') + 1, "%q: lines %d", c.source, title.lines)
		if c.body != "" {
			body := block_at(&doc, 1)
			testing.expectf(t, string(body.text.bytes) == c.body, "%q: body %q", c.source, string(body.text.bytes))
			testing.expectf(t, body.marker == .None && block_start(&doc, 1) == int(title.lines), "%q: body place", c.source)
			testing.expectf(t, body.opens == 0 && title.opens == 1, "%q: one alert", c.source)
		}
	}
}

// A bold title keeps its style, and a quote with no tag is no alert.
@(test)
test_an_alert_title_has_its_styles_and_a_quote_is_no_alert :: proc(t: ^testing.T) {
	doc := parse("> [!NOTE] **Bold** title\n\n> Not an alert\n")
	defer destroy(&doc)
	title := block_at(&doc, 0)
	testing.expect_value(t, string(title.text.bytes), "Bold title")
	testing.expect(t, .Bold in title.text.spans[0].style)
	quote := block_at(&doc, 1)
	testing.expect(t, quote.marker == .None && nest_at(quote, 0) == .Quote)
}

// An edit in an alert parses a piece and gives each block what a parse
// of all of the source gives it.
@(test)
test_an_edit_in_an_alert_is_as_a_parse_of_all :: proc(t: ^testing.T) {
	source := "Before\n\n> [!faq]- Title\n> Body one\n>\n> - item\n\nAfter\n"
	for edit in ([]Edit{{len("Before\n\n> [!faq]- Ti"), len("Before\n\n> [!faq]- Ti"), "x"}, {len("Before\n\n> [!faq]- Title\n> Bo"), len("Before\n\n> [!faq]- Title\n> Bo"), "y"}}) {
		doc := parse(source)
		defer destroy(&doc)
		p := prepare(&doc, edit)
		commit(&doc, &p)
		discard(&p)
		all := parse(string(doc.source))
		defer destroy(&all)
		if !testing.expect_value(t, doc.count, all.count) {
			continue
		}
		for i in 0 ..< doc.count {
			a, b := block_at(&doc, i), block_at(&all, i)
			testing.expectf(t, a.shape == b.shape && string(a.text.bytes) == string(b.text.bytes), "block %d: %q, not %q", i, string(a.text.bytes), string(b.text.bytes))
		}
	}
}

// Two types of one kind are other blocks for a layout: the title with no
// text of its own is the type ("Help", "Faq").
@(test)
test_another_type_of_the_same_kind_is_another_block :: proc(t: ^testing.T) {
	help := parse("> [!help]\n> x\n")
	defer destroy(&help)
	faq := parse("> [!faq]\n> x\n")
	defer destroy(&faq)
	a, b := block_at(&help, 0), block_at(&faq, 0)
	ka, _ := alert_of(a)
	kb, _ := alert_of(b)
	testing.expect(t, ka == kb && ka == .Question)
	testing.expect(t, !layout_equal(a, b, help.links[:], faq.links[:]))
}

// The tag of an alert in a quote, with a line of the quote before it: the
// title block starts at the quote, and its type is still the tag's.
@(test)
test_the_type_of_an_alert_after_a_line_of_its_quote :: proc(t: ^testing.T) {
	doc := parse(">\n> > [!TIP]\n> > body\n")
	defer destroy(&doc)
	titles := 0
	for i in 0 ..< doc.count {
		if block_at(&doc, i).marker == .Alert {
			testing.expect_value(t, block_start(&doc, i), 0)
			testing.expect_value(t, alert_type(&doc, i), "TIP")
			titles += 1
		}
	}
	testing.expect_value(t, titles, 1)
}

// The tag of an alert is the mark of its title line: with the caret in
// that line it shows as text before the title, as the "#" of a heading
// does, and with the caret in another block it does not.
@(test)
test_the_tag_of_an_alert_shows_at_the_caret :: proc(t: ^testing.T) {
	cases := []struct {
		source: string,
		at:     int,
		title:  string,
		shown:  bool,
	} {
		{"> [!NOTE]\n> Body.\n", 3, "> [!NOTE]", true},
		{"> [!NOTE]\n> Body.\n", 12, "", false},
		{"> [!faq]- Why **b**?\n> Because.\n", 12, "> [!faq]- Why b?", true},
		{"> [!TIP]Close\n", 9, "> [!TIP]Close", true},
		{"- a\n  > [!NOTE] T\n  > b\n", 12, "> [!NOTE] T", true},
	}
	for c in cases {
		doc := parse_owned(transmute([]u8)strings.clone(c.source), c.at)
		defer destroy(&doc)
		for i in 0 ..< doc.count {
			b := block_at(&doc, i)
			if b.marker != .Alert {
				continue
			}
			testing.expectf(t, string(b.text.bytes) == c.title && b.mark_shown == c.shown, "%q at %d: %q", c.source, c.at, string(b.text.bytes))
			// The kind and the fold are the ones of the tag either way.
			if c.shown && len(b.text.spans) > 0 {
				testing.expectf(t, .Mark in b.text.spans[0].style, "%q: no mark", c.source)
			}
		}
	}
}
