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
