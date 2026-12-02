package extension

import "core:mem"
import "core:testing"

@(private = "file")
nothing :: proc(language, source: string, look: ^Look, allocator: mem.Allocator) -> (Figure, bool) {
	return {}, false
}

@(private = "file")
TWO := [?]Block{{name = "one", languages = {"one", "uno"}, figure = nothing}, {name = "two", languages = {"two"}, figure = nothing}}

@(test)
test_a_language_and_its_extension :: proc(t: ^testing.T) {
	use(TWO[:])
	defer use(nil)
	testing.expect_value(t, claims("uno"), 1)
	testing.expect_value(t, block_numbered(claims("uno")).name, "one")
	testing.expect_value(t, block_numbered(claims("two")).name, "two")
	// The language as the info string has it: no other letters.
	testing.expect_value(t, claims("Two"), 0)
	testing.expect_value(t, claims(""), 0)
}
