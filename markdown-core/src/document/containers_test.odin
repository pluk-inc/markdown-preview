package document

import "core:strings"
import "core:testing"

// The containers of a block (`Shape.nest`), from the outer one in, and
// how many of them start at it (`Shape.opens`) and end at it
// (`Shape.closes`).
@(test)
test_a_block_knows_its_containers_and_which_start_at_it :: proc(t: ^testing.T) {
	Want :: struct {
		kinds:  []Nest_Kind,
		opens:  u8,
		closes: u8,
	}
	cases := []struct {
		source: string,
		blocks: []Want,
	} {
		// One quote with two paragraphs: the second goes on in it.
		{"> a\n>\n> b\n", {{{.Quote}, 1, 0}, {{.Quote}, 0, 1}}},
		// Two quotes: each paragraph starts its own.
		{"> a\n\n> b\n", {{{.Quote}, 1, 1}, {{.Quote}, 1, 1}}},
		// A list in a quote and a quote in a list.
		{"> - a\n", {{{.Quote, .Item}, 2, 2}}},
		{"- > a\n", {{{.Item, .Quote}, 2, 2}}},
		// Each item is a container of its own; a later block of an item
		// goes on in it.
		{"- a\n- b\n", {{{.Item}, 1, 1}, {{.Item}, 1, 1}}},
		{"- a\n\n  b\n", {{{.Item}, 1, 0}, {{.Item}, 0, 1}}},
		// A list in the quote after a paragraph of it: the item starts,
		// the quote goes on.
		{"> a\n>\n> - b\n", {{{.Quote}, 1, 0}, {{.Quote, .Item}, 1, 2}}},
		{"- a\n  - b\n", {{{.Item}, 1, 0}, {{.Item, .Item}, 1, 2}}},
		// No container.
		{"a\n", {{{}, 0, 0}}},
	}
	for c in cases {
		doc := parse(c.source)
		defer destroy(&doc)
		if !testing.expectf(t, doc.count == len(c.blocks), "%q: %d blocks", c.source, doc.count) {
			continue
		}
		for want, i in c.blocks {
			b := block_at(&doc, i)
			testing.expectf(t, nest_depth(b) == len(want.kinds), "%q block %d: depth %d", c.source, i, nest_depth(b))
			for kind, level in want.kinds {
				testing.expectf(t, nest_at(b, level) == kind, "%q block %d level %d: %v", c.source, i, level, nest_at(b, level))
			}
			testing.expectf(t, nest_at(b, len(want.kinds)) == .None, "%q block %d: more levels", c.source, i)
			testing.expectf(t, b.opens == want.opens, "%q block %d: opens %d, not %d", c.source, i, b.opens, want.opens)
			testing.expectf(t, b.closes == want.closes, "%q block %d: closes %d, not %d", c.source, i, b.closes, want.closes)
		}
	}
}

// An edit that parses a piece gives each block the containers that a
// parse of all of the source gives it.
@(test)
test_an_edit_keeps_the_containers_of_a_parse_of_all :: proc(t: ^testing.T) {
	source := "Before\n\n> a\n>\n> - b\n>   - c\n\n- d\n\n  > e\n"
	doc := parse(source)
	defer destroy(&doc)
	p := prepare(&doc, {len("Before\n\n> "), len("Before\n\n> "), "x"})
	commit(&doc, &p)
	discard(&p)
	all := parse(string(doc.source))
	defer destroy(&all)
	testing.expect_value(t, doc.count, all.count)
	for i in 0 ..< min(doc.count, all.count) {
		a, b := block_at(&doc, i), block_at(&all, i)
		testing.expectf(t, a.nest == b.nest && a.opens == b.opens && a.closes == b.closes, "block %d: %x/%d/%d, not %x/%d/%d", i, a.nest, a.opens, a.closes, b.nest, b.opens, b.closes)
	}
}

// An edit before a quote that goes on past the blocks that the edit
// compares after it (`GUARD_BLOCKS`) is a parse of a piece: the parse
// ends in the quote, and the last block that it compares closes it there
// (`Shape.closes`), where the document goes on in it.
@(test)
test_an_edit_before_a_long_quote_parses_a_piece :: proc(t: ^testing.T) {
	source := "a\n\nb\n\nc\n\nxy\n\n> q1\n> - i1\n> - i2\n> - i3\n"
	doc := parse(source)
	defer destroy(&doc)
	at := block_start(&doc, 3) + 1
	p := prepare(&doc, {at, at, "z"})
	testing.expect(t, !p.all)
	testing.expect(t, p.count <= 2)
	commit(&doc, &p)
	discard(&p)
	all := parse(string(doc.source))
	defer destroy(&all)
	testing.expect_value(t, doc.count, all.count)
	for i in 0 ..< min(doc.count, all.count) {
		testing.expectf(t, block_at(&doc, i).shape == block_at(&all, i).shape, "block %d", i)
	}
}

// A block in more containers than a byte counts: all of them start and
// end at it (`nest_opens`, `nest_closes`).
@(test)
test_a_block_in_300_quotes_opens_and_closes_all :: proc(t: ^testing.T) {
	quotes := strings.repeat("> ", 300, context.temp_allocator)
	doc := parse(strings.concatenate({quotes, "a\n"}, context.temp_allocator))
	defer destroy(&doc)
	b := block_at(&doc, 0)
	testing.expect_value(t, nest_depth(b), 300)
	testing.expect_value(t, nest_opens(b), 300)
	testing.expect_value(t, nest_closes(b), 300)
}
