package extension

import "core:mem"
import "core:testing"

@(private = "file")
nothing :: proc(language, source: string, look: ^Look, allocator: mem.Allocator) -> (Figure, Made) {
	return {}, .Code
}

@(private = "file")
TWO := [?]Block{{name = "one", languages = {"one", "uno"}, figure = nothing}, {name = "two", languages = {"two"}, figure = nothing}}

@(test)
test_a_language_and_its_extension :: proc(t: ^testing.T) {
	use(TWO[:])
	defer use(nil)
	b, ok := claims("uno")
	testing.expect(t, ok && b.name == "one")
	b, ok = claims("two")
	testing.expect(t, ok && b.name == "two")
	// The language as the info string has it: no other letters.
	_, ok = claims("Two")
	testing.expect(t, !ok)
	_, ok = claims("")
	testing.expect(t, !ok)
}

@(test)
test_the_message_of_a_failure :: proc(t: ^testing.T) {
	words := MESSAGES
	testing.expect_value(t, message(&words, {kind = .Syntax, line = 2, column = 8}), "The diagram has a syntax error. Line 2, column 8")
	// No place, and no place for an empty text.
	testing.expect_value(t, message(&words, {kind = .Limit}), "The diagram is too large to draw.")
	testing.expect_value(t, message(&words, {kind = .Empty, line = 1, column = 1}), "This diagram is empty.")
	// A language that names the column first.
	words.position = "Spalte %2$d, Zeile %1$d"
	testing.expect_value(t, message(&words, {kind = .Other, line = 3, column = 5}), "The diagram could not be drawn. Spalte 5, Zeile 3")
}
