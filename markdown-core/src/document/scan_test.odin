package document

import "core:fmt"
import "core:math/rand"
import "core:testing"

// A text of some of the bytes that the scans look for, and letters.
@(private = "file")
random_text :: proc(size: int) -> []u8 {
	BYTES := []u8{'a', 'b', ' ', ' ', '\t', '\n', '\r', '>', 'c'}
	out := make([]u8, size)
	for &b in out {
		b = BYTES[rand.int_max(len(BYTES))]
	}
	return out
}

@(test)
test_the_count_of_line_ends_is_the_count_of_each_byte :: proc(t: ^testing.T) {
	state := rand.create(0x5eed)
	context.random_generator = rand.default_random_generator(&state)
	// Sizes below one step of 16 bytes, at it, and over some steps.
	for size in 0 ..< 80 {
		source := random_text(size)
		defer delete(source)
		for _ in 0 ..< 40 {
			first := rand.int_max(size + 1)
			last := first + rand.int_max(size - first + 1)
			want := 0
			for at in first ..< last {
				ch := source[at]
				want += int(ch == '\n' || (ch == '\r' && !(at + 1 < len(source) && source[at + 1] == '\n')))
			}
			got := count_line_ends(source, first, last)
			testing.expect(t, got == want, fmt.tprintf("%q from %d to %d: %d line ends, want %d", string(source), first, last, got, want))
		}
	}
	// More line ends than one lane of a vector counts.
	long := make([]u8, 16 * 300 + 5)
	defer delete(long)
	for &b in long {
		b = '\n'
	}
	testing.expect_value(t, count_line_ends(long, 0, len(long)), len(long))
	testing.expect_value(t, count_line_ends(long, 3, len(long) - 1), len(long) - 4)
	// A CR at the end of the range counts by the byte after the range.
	testing.expect_value(t, count_line_ends(transmute([]u8)string("a\r\nb"), 0, 2), 0)
	testing.expect_value(t, count_line_ends(transmute([]u8)string("a\rb"), 0, 2), 1)
	testing.expect_value(t, count_line_ends(transmute([]u8)string("a\r"), 0, 2), 1)
}

@(test)
test_a_run_of_spaces_is_found_at_each_place :: proc(t: ^testing.T) {
	state := rand.create(0xfeed)
	context.random_generator = rand.default_random_generator(&state)
	for size in 0 ..< 80 {
		for _ in 0 ..< 40 {
			text := random_text(size)
			defer delete(text)
			// Few of the bytes that count, so that some texts have none.
			for &b in text {
				if (b == ' ' || b == '\t') && rand.int_max(4) > 0 {
					b = 'x'
				}
			}
			// Each run of the text, from the end of the run before it.
			for from := 0; from <= len(text); {
				want := len(text)
				for at in from ..< len(text) {
					if ch := text[at]; ch == '\t' || (ch == ' ' && at + 1 < len(text) && (text[at + 1] == ' ' || text[at + 1] == '\t')) {
						want = at
						break
					}
				}
				got := space_run_at(text, from)
				testing.expect(t, got == want, fmt.tprintf("%q from %d: a run at %d, want %d", string(text), from, got, want))
				from = want + 1
				for from < len(text) && (text[from] == ' ' || text[from] == '\t') {
					from += 1
				}
			}
		}
	}
}

@(test)
test_text_with_single_spaces_goes_in_as_it_is :: proc(t: ^testing.T) {
	Case :: struct {
		source, text: string,
	}
	cases := []Case {
		{"one two three four five six seven eight nine ten\n", "one two three four five six seven eight nine ten"},
		// A run of spaces and a tab are one space, at each place of a
		// step of 16 bytes.
		{"one  two three four five six\n", "one two three four five six"},
		{"one two three f  our five six\n", "one two three f our five six"},
		{"one two three fo\tur five six\n", "one two three fo ur five six"},
		{"one two three four five six seven  eight\n", "one two three four five six seven eight"},
		{"one two three four five six seven eigh \tt\n", "one two three four five six seven eigh t"},
		{"a *b  c* d  e\n", "a b c d e"},
	}
	for c in cases {
		doc := parse(c.source)
		defer destroy(&doc)
		testing.expect_value(t, doc.count, 1)
		testing.expect_value(t, string(block_at(&doc, 0).text.bytes), c.text)
	}
}

@(test)
test_the_source_after_edits_is_the_source_with_each_edit :: proc(t: ^testing.T) {
	state := rand.create(0xc0ffee)
	context.random_generator = rand.default_random_generator(&state)
	doc := parse("# A title\n\nSome words of a paragraph.\n\n- an item\n- one more\n\n```\ncode\n```\n\nThe last paragraph.\n")
	defer destroy(&doc)
	TEXTS := []string{"", "x", "\n\n", "a longer text that makes the source grow by more than a few bytes\n\n"}
	for step in 0 ..< 400 {
		e: Edit
		e.start = rand.int_max(len(doc.source) + 1)
		e.end = min(e.start + rand.int_max(3) * rand.int_max(30), len(doc.source))
		e.text = TEXTS[rand.int_max(len(TEXTS))]
		// The source is made in the memory of the source of before the
		// last edit: each byte of it must be the one of this source.
		want := edited(doc.source, e)
		defer delete(want)
		p := prepare(&doc, e)
		// Some edits are made ready and not made.
		if step % 7 != 3 {
			commit(&doc, &p)
			testing.expect(t, string(doc.source) == string(want), fmt.tprintf("edit %d: the source is not the source with the edit", step))
		}
		discard(&p)
	}
}

@(test)
test_a_task_that_is_set_between_two_edits_stays_set :: proc(t: ^testing.T) {
	doc := parse("- [ ] a task\n\nSome words at the end.\n")
	defer destroy(&doc)
	end := len(doc.source) - 1
	// After two edits the document has memory with room for the source
	// of the next one, with the mark as it was; the third edit makes
	// its source in it.
	apply(&doc, {end, end, "x"})
	apply(&doc, {end, end, "y"})
	testing.expect(t, len(doc.spare) > len(doc.source))
	testing.expect(t, set_task_done(&doc, 1, true))
	apply(&doc, {end, end, "z"})
	testing.expect_value(t, string(doc.source), "- [x] a task\n\nSome words at the end.zyx\n")
	// And the largest table of a document is counted.
	table := parse("| a | b |\n| - | - |\n| 1 | 2 |\n")
	defer destroy(&table)
	testing.expect_value(t, table.cells_most, 4)
}
