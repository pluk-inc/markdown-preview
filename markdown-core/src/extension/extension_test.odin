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
	testing.expect_value(t, claims_in(TWO[:], "uno"), 1)
	testing.expect_value(t, TWO[claims_in(TWO[:], "uno") - 1].name, "one")
	testing.expect_value(t, TWO[claims_in(TWO[:], "two") - 1].name, "two")
	// The language as the info string has it: no other letters.
	testing.expect_value(t, claims_in(TWO[:], "Two"), 0)
	testing.expect_value(t, claims_in(TWO[:], ""), 0)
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

@(private = "file")
no_runs :: proc(language, source: string, runs: ^[dynamic]Run) {}

@(test)
test_a_language_and_its_colors :: proc(t: ^testing.T) {
	list := [?]Colors{{name = "code", languages = {"swift", "js"}, runs = no_runs}}
	testing.expect(t, colors_in(list[:], "swift") == &list[0])
	// The web page reads the name in small letters.
	testing.expect(t, colors_in(list[:], "Swift") == &list[0] && colors_in(list[:], "JS") == &list[0])
	testing.expect(t, colors_in(list[:], "") == nil && colors_in(list[:], "swiftly") == nil)
	testing.expect(t, colors_in(list[:], "a name that is much longer than a name of a language") == nil)
}

@(test)
test_the_names_of_the_languages_with_colors :: proc(t: ^testing.T) {
	list := [?]Colors {
		{name = "code", languages = {"swift", "javascript", "js"}, main = {"swift", "javascript"}, runs = no_runs},
		{name = "more", languages = {"go", "golang"}, main = {"go"}, runs = no_runs},
	}
	for want, index in ([?]string{"swift", "javascript", "go"}) {
		name, ok := color_language_in(list[:], index)
		testing.expect(t, ok)
		testing.expect_value(t, name, want)
	}
	_, after := color_language_in(list[:], 3)
	testing.expect(t, !after)
	_, before := color_language_in(list[:], -1)
	testing.expect(t, !before)
}

