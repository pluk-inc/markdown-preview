package document

import "../extension"
import "core:mem"
import "core:testing"

// An extension for the tests: it draws the code blocks of the language
// "figure-test" and makes no figure (the document does not ask for one).
@(private = "file")
no_figure :: proc(language, source: string, look: ^extension.Look, allocator: mem.Allocator) -> (extension.Figure, extension.Made) {
	return {}, .Code
}

@(private = "file")
EXTENSIONS := [?]extension.Block{{name = "test", languages = {"figure-test"}, figure = no_figure}}

@(private = "file")
code_of :: proc(t: ^Text) -> string {
	return string(t.bytes)
}

// The blocks around a block parsed again with the source that they
// have, with the marks of an offset: as for a caret that comes or goes.
@(private = "file")
figure_at :: proc(doc: ^Document, block: int, reveal: Maybe(int)) {
	start, end := block_source(doc, block)
	pending := prepare(doc, {start, end, string(doc.source[start:end])}, reveal)
	defer discard(&pending)
	commit(doc, &pending)
}

@(test)
test_a_figure_shows_as_code_at_the_caret :: proc(t: ^testing.T) {
	extension.use(EXTENSIONS[:])
	FENCE :: "```figure-test\na --> b\n```"
	source := "before\n\n" + FENCE + "\n\n```go\nx\n```\n\nafter\n"
	doc := parse(source)
	defer destroy(&doc)
	testing.expect_value(t, doc.count, 4)
	b := block_at(&doc, 1)
	testing.expect(t, b.kind == .Code && b.fenced && b.language == "figure-test" && !b.as_code)
	testing.expect_value(t, code_of(&b.text), "a --> b")
	// The block says where a caret makes it show as code: all of its
	// lines, from the fence to the end of the closing fence.
	from, to := len("before\n\n"), len("before\n\n") + len(FENCE)
	pairs: [dynamic]Pair
	defer delete(pairs)
	places := block_map(&doc, 1, &pairs)
	delete(places)
	found := false
	for pair in pairs {
		found ||= pair.line && pair.whole && pair.close == -1 && pair.from == from && pair.to == to
	}
	testing.expectf(t, found, "no pair from %d to %d in %v", from, to, pairs)
	// A code block of another language has none.
	clear(&pairs)
	places = block_map(&doc, 2, &pairs)
	delete(places)
	testing.expect_value(t, len(pairs), 0)
	// The caret in it, by the parse of its lines (the way of the core
	// for a caret that comes): code, with the same text.
	places, _ = reveal_block(&doc, 1, from + 16)
	delete(places)
	b = block_at(&doc, 1)
	testing.expect(t, b.as_code)
	testing.expect_value(t, code_of(&b.text), "a --> b")
	testing.expect_value(t, doc.reveal, from + 16)
	// At the two ends of its lines too.
	places, _ = reveal_block(&doc, 1, to)
	delete(places)
	testing.expect(t, block_at(&doc, 1).as_code)
	// A typed character in it keeps it as code.
	pending := prepare(&doc, {from + 21, from + 21, "c"}, from + 22)
	commit(&doc, &pending)
	discard(&pending)
	b = block_at(&doc, 1)
	testing.expect(t, b.as_code)
	testing.expect_value(t, code_of(&b.text), "a --> cb")
	// The caret out of it: the figure again.
	places, _ = reveal_block(&doc, 1, nil)
	delete(places)
	testing.expect(t, !block_at(&doc, 1).as_code)
	testing.expect_value(t, doc.reveal, nil)
	// A caret in the empty line after it is not in it.
	figure_at(&doc, 1, to + 2)
	testing.expect(t, !block_at(&doc, 1).as_code)
	// The other code block never shows another way.
	figure_at(&doc, 2, len(source) - len("x\n```\n\nafter\n"))
	testing.expect(t, !block_at(&doc, 2).as_code)
}

// A copy of all of a figure is the Markdown that makes it, with its two
// fences, as the source has the first one: no marks of a list or a
// quote that it is in, and no closing fence that the source does not
// have. With the caret in it, it is code, and a copy is of its code.
@(test)
test_a_copy_of_a_figure_has_its_fences :: proc(t: ^testing.T) {
	extension.use(EXTENSIONS[:])
	copied :: proc(doc: ^Document, from, to: Address) -> string {
		out: [dynamic]u8
		text_between(doc, from, to, &out)
		return string(out[:])
	}
	source := "before\n\n```figure-test\na --> b\nb --> c\n```\n\nafter\n"
	doc := parse(source)
	defer destroy(&doc)
	all := copied(&doc, {block = 0}, {block = 2, byte = 5})
	defer delete(all)
	testing.expect_value(t, all, "before\n```figure-test\na --> b\nb --> c\n```\nafter")
	figure := copied(&doc, {block = 1}, {block = 1, byte = len("a --> b\nb --> c")})
	defer delete(figure)
	testing.expect_value(t, figure, "```figure-test\na --> b\nb --> c\n```")
	// The caret in it: the code, as for a code block.
	places, _ := reveal_block(&doc, 1, len("before\n\n```") + 2)
	delete(places)
	code := copied(&doc, {block = 1}, {block = 1, byte = len("a --> b\nb --> c")})
	defer delete(code)
	testing.expect_value(t, code, "a --> b\nb --> c")
	part := copied(&doc, {block = 1, byte = 2}, {block = 1, byte = 5})
	defer delete(part)
	testing.expect_value(t, part, "-->")
	// A code block of another language: its code.
	other := parse("```go\nx\n```\n")
	defer destroy(&other)
	go_code := copied(&other, {block = 0}, {block = 0, byte = 1})
	defer delete(go_code)
	testing.expect_value(t, go_code, "x")
	// In a list item and a quote, with a longer fence of "~" and more
	// words after the language; one with no closing fence gets one: a
	// paste of the copy before more text is the diagram, and not code
	// that takes all of the text after it.
	nested := parse("- ~~~~figure-test title\n  a\n  ~~~~\n\n> ```figure-test\n> b\n> ```\n\n```figure-test\nc\n")
	defer destroy(&nested)
	testing.expect_value(t, nested.count, 3)
	wants := [3]string{"~~~~figure-test title\na\n~~~~", "```figure-test\nb\n```", "```figure-test\nc\n```"}
	for want, block in wants {
		got := copied(&nested, {block = block}, {block = block, byte = len(block_at(&nested, block).text.bytes)})
		testing.expect_value(t, got, want)
		delete(got)
	}
}
