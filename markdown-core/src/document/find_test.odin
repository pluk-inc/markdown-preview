package document

import "core:fmt"
import "core:strings"
import "core:testing"

@(private = "file")
found :: proc(source, query: string, word_start := false) -> string {
	doc := parse(source)
	defer destroy(&doc)
	needle := find_needle(transmute([]u8)query, context.temp_allocator)
	matches: [dynamic]Match
	defer delete(matches)
	find_all(&doc, needle, word_start, &matches)
	b := strings.builder_make(context.temp_allocator)
	for m in matches {
		text := block_texts(block_at(&doc, int(m.block)))[m.cell]
		fmt.sbprintf(&b, "%d.%d:%s|", m.block, m.cell, string(text.bytes[m.start:m.end]))
	}
	return strings.to_string(b)
}

// Find is in the text that the page shows: small and large ASCII letters
// are the same, the marks of Markdown and the target of a link are not
// found, and a match is in one text.
@(test)
test_find_is_in_the_text_that_shows :: proc(t: ^testing.T) {
	testing.expect_value(t, found("One two ONE.\n\nAnother one.\n", "one"), "0.0:One|0.0:ONE|1.0:one|")
	// With no overlap.
	testing.expect_value(t, found("aaaa aa\n", "aa"), "0.0:aa|0.0:aa|0.0:aa|")
	// The marks of a style are not in the text: the two parts are one word.
	testing.expect_value(t, found("A **bo**ld word.\n", "bold"), "0.0:bold|")
	testing.expect_value(t, found("A **bold** word.\n", "**"), "")
	// The text of a link, not its target.
	testing.expect_value(t, found("See [the guide](https://example.com/docs).\n", "guide"), "0.0:guide|")
	testing.expect_value(t, found("See [the guide](https://example.com/docs).\n", "example"), "")
	// Code, without its fence, and the cells of a table.
	testing.expect_value(t, found("```swift\nlet swift = 1\n```\n", "swift"), "0.0:swift|")
	testing.expect_value(t, found("| a | key |\n|---|---|\n| key | b |\n", "key"), "0.1:key|0.2:key|")
	// The number of a footnote is text of the page; its label is not.
	testing.expect_value(t, found("Text[^note].\n\n[^note]: The text.\n", "note"), "")
	testing.expect_value(t, found("Text[^note].\n\n[^note]: The text.\n", "t1"), "0.0:t1|")
	// Not from one block to the next.
	testing.expect_value(t, found("end\n\nstart\n", "endstart"), "")
	// Letters that are not ASCII match as they are.
	testing.expect_value(t, found("Une idée, une IDÉE.\n", "idée"), "0.0:idée|")
	testing.expect_value(t, found("日本語のテキスト\n", "テキ"), "0.0:テキ|")
	testing.expect_value(t, found("Text.\n", ""), "")
}

// Only at the start of a word.
@(test)
test_find_at_the_start_of_a_word :: proc(t: ^testing.T) {
	testing.expect_value(t, found("cat concat Cat_cat the-cat\n", "cat", true), "0.0:cat|0.0:Cat|0.0:cat|")
	testing.expect_value(t, found("cat concat\n", "cat"), "0.0:cat|0.0:cat|")
}

// The match that an address is in, or the next one.
@(test)
test_the_match_from_an_address :: proc(t: ^testing.T) {
	matches := []Match{{0, 0, 2, 5}, {0, 0, 8, 11}, {2, 1, 0, 3}, {4, 0, 1, 4}}
	testing.expect_value(t, size_of(Match), 16)
	testing.expect_value(t, match_from(matches, {}), 0)
	testing.expect_value(t, match_from(matches, {byte = 2}), 0)
	testing.expect_value(t, match_from(matches, {byte = 4}), 0)
	testing.expect_value(t, match_from(matches, {byte = 5}), 1)
	testing.expect_value(t, match_from(matches, {block = 1}), 2)
	testing.expect_value(t, match_from(matches, {block = 2, cell = 1, byte = 3}), 3)
	testing.expect_value(t, match_from(matches, {block = 4, byte = 4}), 4)
	testing.expect_value(t, match_from(nil, {block = 4}), 0)
}

// A needle that is its own start again: each match is found, with no
// overlap, and a place that is no start of a word does not hide the
// match that starts in it.
@(test)
test_find_with_a_needle_that_repeats :: proc(t: ^testing.T) {
	testing.expect_value(t, found("abababab\n", "abab"), "0.0:abab|0.0:abab|")
	testing.expect_value(t, found("aab aaab\n", "aab"), "0.0:aab|0.0:aab|")
	testing.expect_value(t, found("xaa aaa\n", "aa", true), "0.0:aa|")
	// One pass over the text: a long needle in a text of its first letter.
	text := strings.repeat("a", 200_000, context.temp_allocator)
	needle := strings.concatenate({strings.repeat("a", 1000, context.temp_allocator), "b"}, context.temp_allocator)
	testing.expect_value(t, found(text, needle), "")
}
