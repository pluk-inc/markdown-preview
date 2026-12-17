package document

import "../extension"
import "core:mem"
import "core:testing"

@(private = "file")
no_figure :: proc(language, source: string, look: ^extension.Look, allocator: mem.Allocator) -> (extension.Figure, extension.Made) {
	return {}, .Code
}

@(private = "file")
EXTENSIONS := [?]extension.Block{{name = "test", languages = {"figure-test"}, figure = no_figure}}

@(test)
test_each_block_has_the_kind_a_reader_hears :: proc(t: ^testing.T) {
	extension.use(EXTENSIONS[:])
	source := "# Title\n\nText with $x$ in it.\n\n$$\nE = mc^2\n$$\n\n```math\na + b\n```\n\n```go\nx := 1\n```\n\n```figure-test\na --> b\n```\n\n---\n\n| a | b |\n| - | - |\n| 1 | 2 |\n"
	doc := parse(source)
	defer destroy(&doc)
	want := [?]Described_Kind{.Heading, .Paragraph, .Formula, .Formula, .Code, .Figure, .Rule, .Table}
	testing.expect_value(t, doc.count, len(want))
	for kind, block in want {
		testing.expect_value(t, described_kind(&doc, block_at(&doc, block)), kind)
	}
}

@(test)
test_the_items_of_a_text_are_its_links_images_formulas_and_notes :: proc(t: ^testing.T) {
	source := "See [the **bold** site](https://example.com), ![a cat](cat.png), $x^2$, and a note[^n].\n\n[^n]: The note.\n"
	doc := parse(source)
	defer destroy(&doc)
	b := block_at(&doc, 0)
	items: [dynamic]Inline_Item
	defer delete(items)
	inline_items(&doc, &b.text, &items)
	testing.expect(t, has_items(&b.text))
	testing.expect_value(t, len(items), 4)
	if len(items) < 4 {
		return
	}
	text := string(b.text.bytes)
	// One link over the spans of its styles.
	testing.expect_value(t, items[0].kind, Inline_Kind.Link)
	testing.expect_value(t, text[items[0].from:items[0].to], "the bold site")
	testing.expect_value(t, items[0].target, "https://example.com")
	testing.expect_value(t, items[1].kind, Inline_Kind.Image)
	testing.expect_value(t, text[items[1].from:items[1].to], OBJECT)
	testing.expect_value(t, items[1].target, "cat.png")
	testing.expect_value(t, items[1].label, "a cat")
	testing.expect_value(t, items[2].kind, Inline_Kind.Formula)
	testing.expect_value(t, items[2].target, "x^2")
	testing.expect_value(t, items[2].label, "$x^2$")
	testing.expect_value(t, items[3].kind, Inline_Kind.Note)
	testing.expect_value(t, items[3].number, 1)
	testing.expect_value(t, text[items[3].from:items[3].to], "1")
}

@(test)
test_a_text_of_plain_words_has_no_items :: proc(t: ^testing.T) {
	doc := parse("Only **words** here.\n\n| a | [b](x) |\n| - | - |\n| 1 | 2 |\n\n---\n")
	defer destroy(&doc)
	items: [dynamic]Inline_Item
	defer delete(items)
	inline_items(&doc, &block_at(&doc, 0).text, &items)
	testing.expect_value(t, len(items), 0)
	testing.expect(t, !has_items(&block_at(&doc, 0).text))
	// The cells of a table, the header first.
	table := block_at(&doc, 1)
	testing.expect(t, has_items(&table.cells[1]))
	testing.expect(t, !has_items(&table.cells[3]))
}

// Two references to one note side by side are two items: a link of
// spans of other styles is one.
@(test)
test_each_reference_to_a_note_is_an_item :: proc(t: ^testing.T) {
	source := "Twice[^n][^n].\n\n[^n]: The note.\n"
	doc := parse(source)
	defer destroy(&doc)
	b := block_at(&doc, 0)
	items: [dynamic]Inline_Item
	defer delete(items)
	inline_items(&doc, &b.text, &items)
	testing.expect_value(t, len(items), 2)
	if len(items) < 2 {
		return
	}
	testing.expect_value(t, items[0].kind, Inline_Kind.Note)
	testing.expect_value(t, items[1].kind, Inline_Kind.Note)
	testing.expect_value(t, items[0].to, items[1].from)
}

// An alert with no title of its own has the title that the page shows:
// its type with a capital first letter.
@(test)
test_an_alert_with_no_title_is_named_by_its_type :: proc(t: ^testing.T) {
	doc := parse("> [!faq]\n> Body.\n\n> [!NOTE] Own title\n> Body.\n")
	defer destroy(&doc)
	title := alert_title(&doc, 0)
	testing.expect_value(t, title, "Faq")
	testing.expect_value(t, len(block_at(&doc, 0).text.bytes), 0)
	testing.expect_value(t, string(block_at(&doc, 2).text.bytes), "Own title")
}

// A task in a numbered list is in that list, and so is a paragraph after
// the first in an item: a reader hears one list. Each level has its own
// kind.
@(test)
test_a_block_knows_which_of_its_lists_are_numbered :: proc(t: ^testing.T) {
	doc := parse("1. First\n2. [ ] Second\n\n   More\n3. Third\n\n- [x] Bullet task\n\n1. - nested\n")
	defer destroy(&doc)
	want := [?]u32{1, 1, 1, 1, 0, 1}
	testing.expect_value(t, doc.count, len(want))
	for ordered, block in want {
		testing.expect_value(t, block_at(&doc, block).ordered, ordered)
	}
	testing.expect_value(t, block_at(&doc, 1).marker, Marker.Task_Open)
}

// Two lists that follow each other (another delimiter) are two lists: the
// first block of each says so at its level.
@(test)
test_a_block_knows_where_a_list_starts :: proc(t: ^testing.T) {
	doc := parse("1. - nested\n2) next\n3) more\n")
	defer destroy(&doc)
	testing.expect_value(t, doc.count, 3)
	testing.expect_value(t, block_at(&doc, 0).lists, 0b11)
	testing.expect_value(t, block_at(&doc, 1).lists, 0b1)
	testing.expect_value(t, block_at(&doc, 2).lists, 0)
	// The definitions of footnotes in a run are one list.
	notes := parse("A[^a] and b[^b].\n\n[^a]: First.\n[^b]: Second.\n")
	defer destroy(&notes)
	testing.expect_value(t, notes.count, 3)
	testing.expect_value(t, block_at(&notes, 1).lists, 1)
	testing.expect_value(t, block_at(&notes, 2).lists, 0)
}
