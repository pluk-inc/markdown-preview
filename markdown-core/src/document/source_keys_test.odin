package document

import "core:strings"
import "core:testing"

// Return at "|" of a source gives the source of `want`, with the caret
// at its "|".
@(private = "file")
expect_break :: proc(t: ^testing.T, given, want: string, loc := #caller_location) {
	offset := strings.index_byte(given, '|')
	source, _ := strings.remove(given, "|", 1)
	defer delete(source)
	doc := parse(source)
	defer destroy(&doc)
	start, end, text, caret := source_break(&doc, offset)
	defer delete(text)
	after := strings.concatenate({source[:start], text, source[end:]})
	defer delete(after)
	shown := strings.concatenate({after[:caret], "|", after[caret:]})
	defer delete(shown)
	testing.expect_value(t, shown, want, loc)
}

@(test)
test_return_in_the_source_goes_on_with_a_list :: proc(t: ^testing.T) {
	expect_break(t, "- one|\n", "- one\n- |\n")
	expect_break(t, "- one| two\n", "- one\n- | two\n")
	expect_break(t, "3. three|\n", "3. three\n4. |\n")
	expect_break(t, "- [x] done|\n", "- [x] done\n- [ ] |\n")
	expect_break(t, "- a\n  - nested|\n", "- a\n  - nested\n  - |\n")
	// An item with no text: its mark goes. Not with the caret before
	// the mark.
	expect_break(t, "- one\n- |\n", "- one\n|\n")
	expect_break(t, "- one\n|- \n", "- one\n\n|- \n")
	// A list in a quote, and a quote in an item.
	expect_break(t, "> - one|\n", "> - one\n> - |\n")
	expect_break(t, "> - one\n> - |\n", "> - one\n> |\n")
	expect_break(t, "- > one|\n", "- > one\n- > |\n")
	// (The mark of the item with more than one space after it.)
	expect_break(t, "-  > one|\n", "-  > one\n- > |\n")
	// An item in a quote in an item: the inner item goes on, under the
	// outer one; with no text, its mark goes.
	expect_break(t, "- > - one|\n", "- > - one\n  > - |\n")
	expect_break(t, "- > - [x] done|\n", "- > - [x] done\n  > - [ ] |\n")
	expect_break(t, "- > - one\n  > - |\n", "- > - one\n  > |\n")
	expect_break(t, "- > - > - one|\n", "- > - > - one\n  >   > - |\n")
	// With no space after a ">": the quote takes one, the item keeps
	// its two.
	expect_break(t, "- >- > - one|\n", "- >- > - one\n  >   > - |\n")
	// An item right in an item.
	expect_break(t, "- > - - inner|\n", "- > - - inner\n  >   - |\n")
	expect_break(t, "- - inner|\n", "- - inner\n  - |\n")
	// Text that starts as a mark does in the quote is text.
	expect_break(t, "- outer\n  - > +literal|\n", "- outer\n  - > +literal\n  - > |\n")
	// A rule in a quote: the next line stays in it.
	expect_break(t, "> ---|\n", "> ---\n> |\n")
	expect_break(t, "---|\n", "---\n|\n")
	// In the marks after the mark of the item: a line break.
	expect_break(t, "- |> one\n", "- \n|> one\n")
	expect_break(t, "- |[x] done\n", "- \n|[x] done\n")
	// Right after the mark, before its space: a line break too.
	expect_break(t, "-| [x] done\n", "-\n| [x] done\n")
	expect_break(t, "-| one\n", "-\n| one\n")
	// Before the marks of an empty line of a quote: a line break.
	expect_break(t, "> text\n|> \n", "> text\n\n|> \n")
	// Before the mark, and in text that is no item: a line break.
	expect_break(t, "|- one\n", "\n|- one\n")
	expect_break(t, "a par|agraph\n", "a par\n|agraph\n")
	expect_break(t, "text\n|\nmore\n", "text\n\n|\nmore\n")
	// A line break as the source has them.
	expect_break(t, "- one|\r\n", "- one\r\n- |\r\n")
}

@(test)
test_return_in_the_source_keeps_quotes_and_indents :: proc(t: ^testing.T) {
	expect_break(t, "> quote|\n", "> quote\n> |\n")
	expect_break(t, "> quote\n> |\n", "> quote\n|\n")
	expect_break(t, "```\n    code|\n```\n", "```\n    code\n    |\n```\n")
	expect_break(t, "> ```\n> code|\n> ```\n", "> ```\n> code\n> |\n> ```\n")
	// A fence with no closing fence and no code gets one.
	expect_break(t, "text\n\n```js|", "text\n\n```js\n|\n```")
	expect_break(t, "~~~~|\n", "~~~~\n|\n~~~~\n")
	// In a list item and in a quote: under the fence.
	expect_break(t, "- ```|", "- ```\n  |\n  ```")
	expect_break(t, "> ```|", "> ```\n> |\n> ```")
	expect_break(t, "> ```|\n> \n> text\n", "> ```\n> |\n> ```\n> \n> text\n")
	// A ">" after a fence that is in no quote is code.
	expect_break(t, "```|\n>\ncode\n", "```\n|\n>\ncode\n")
	// A fence that is closed: the new line is under the fence too.
	expect_break(t, "- ```|\n  code\n  ```\n", "- ```\n  |\n  code\n  ```\n")
	// Before text that the parser reads as its code, after an empty
	// line.
	expect_break(t, "- a\n  - ```|\n\n> quote\n", "- a\n  - ```\n    |\n    ```\n\n> quote\n")
	expect_break(t, "```|\n\ntext\n", "```\n|\n```\n\ntext\n")
	// Not a fence that has code after it.
	expect_break(t, "```js|\ncode\n", "```js\n|\ncode\n")
	// Front matter, and a document with no block.
	expect_break(t, "---\na: 1|\n---\n\ntext\n", "---\na: 1\n|\n---\n\ntext\n")
	expect_break(t, "|", "\n|")
}

@(test)
test_typed_brackets_get_the_one_that_closes_them :: proc(t: ^testing.T) {
	key :: proc(text: string, char: u8, closers := 0, selected := 0) -> Pair_Key {
		at := strings.index_byte(text, '|')
		source, _ := strings.remove(text, "|", 1)
		defer delete(source)
		k, _ := pair_typed(transmute([]u8)source, at, at + selected, char, closers)
		return k
	}
	testing.expect_value(t, key("a |", '('), Pair_Key.Pair)
	testing.expect_value(t, key("a | b", '['), Pair_Key.Pair)
	testing.expect_value(t, key("(|)", '['), Pair_Key.Pair)
	// Not before text.
	testing.expect_value(t, key("a |b", '('), Pair_Key.None)
	// A quote mark: not in a word, and not after the same mark.
	testing.expect_value(t, key("say |", '"'), Pair_Key.Pair)
	testing.expect_value(t, key("don|", '\''), Pair_Key.None)
	testing.expect_value(t, key("``|", '`'), Pair_Key.None)
	// After a dash of another script a pair; in a word of one, none.
	testing.expect_value(t, key("Hello—|", '"'), Pair_Key.Pair)
	testing.expect_value(t, key("café|", '\''), Pair_Key.None)
	testing.expect_value(t, key("café|", '\''), Pair_Key.None)
	// Over a bracket that a pair put there, and only then.
	testing.expect_value(t, key("(|)", ')', 1), Pair_Key.Skip)
	testing.expect_value(t, key("(|)", ')', 0), Pair_Key.None)
	testing.expect_value(t, key("`|`", '`', 1), Pair_Key.Skip)
	// Around the text that is selected.
	testing.expect_value(t, key("a |word", '(', 0, 4), Pair_Key.Wrap)
	testing.expect_value(t, key("a |word", 'x', 0, 4), Pair_Key.None)
	testing.expect(t, pair_at_caret(transmute([]u8)string("()"), 1))
	testing.expect(t, !pair_at_caret(transmute([]u8)string("(]"), 1))
}
