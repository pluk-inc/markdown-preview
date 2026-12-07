package text

import "core:math/rand"
import "core:strings"
import "core:testing"

// The search for the spaces of word spacing (`next_space`) finds each of
// them, as a loop over each byte does.
@(test)
test_the_spaces_of_word_spacing_are_found_as_byte_by_byte :: proc(t: ^testing.T) {
	state := rand.create(0x5ace)
	context.random_generator = rand.default_random_generator(&state)
	PIECES := []string{"a", " ", " ", "é", "Â", "xyz", "  ", "  ", "Ā"}
	for _ in 0 ..< 200 {
		b := strings.builder_make(context.temp_allocator)
		// Up to some windows of the search (`next_space`), and a space
		// with no break across the edge of two.
		for _ in 0 ..< rand.int_max(400) {
			strings.write_string(&b, PIECES[rand.int_max(len(PIECES))])
		}
		s := strings.to_string(b)
		from, end := 0, len(s)
		if end > 4 {
			from, end = rand.int_max(3), end - rand.int_max(3)
			// A run starts and ends at a character.
			for from < end && s[from] & 0xC0 == 0x80 {
				from += 1
			}
			for end > from && end < len(s) && s[end] & 0xC0 == 0x80 {
				end -= 1
			}
		}
		for at := from; at <= end; {
			want := at
			for want < end && space_at(s, want) == 0 {
				want += 1
			}
			got := next_space(s, at, end)
			testing.expectf(t, got == want, "%q from %d: %d, not %d", s, at, got, want)
			if got >= end {
				break
			}
			at = got + 1
		}
	}
}
