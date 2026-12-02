package diagram_sequence

import "core:strings"
import "core:testing"

// The scan of `line_run` (16 bytes in a step) stops where the scan by characters of the upstream stops, from
// each byte of texts with characters of two, three, and four bytes, lone surrogates and a pair
// of them as the port writes them, bytes that are no UTF-8, and each delimiter: also from a
// byte in the middle of a character, and at the end.
@(test)
test_line_run_is_the_scan_by_characters :: proc(t: ^testing.T) {
	long := strings.repeat("a é 字 😀 ", 400, context.temp_allocator)
	inputs := []string {
		"",
		"#",
		"\n",
		";",
		"abc",
		"label with spaces # comment",
		"a;b\nc#d",
		"é字😀;after",
		"x\xed\xa0\xbdy#",             // a lone high surrogate
		"\xed\xa0\xbd\xed\xb8\x80;z",  // a pair of surrogates
		"\xed\xa0;",                   // a surrogate cut short by a delimiter
		"\xe0;\xf0\x9f#\xc3\n",        // leading bytes with a delimiter after them
		"\x80\xbf;\xff\xfe#",          // bytes that start no character
		"tail with no end é",
		strings.concatenate({long, ";end"}, context.temp_allocator),
		strings.concatenate({long, "#end"}, context.temp_allocator),
		strings.concatenate({long, "\nend"}, context.temp_allocator),
		long,
		// Each delimiter at each place of a step of 16 bytes, and after one.
		"0123456789abcdefghijklmnopqrstuvwxyz;0123456789abcdefghijklmnopqrstuvwxyz#0123456789abcdefghijklmnopqrstuvwxyz\n0123",
	}
	for src in inputs {
		for q in 0 ..= len(src) + 1 {
			testing.expectf(t, line_run_of(src, q) == line_run_by_characters(src, q), "%q from %d: %d, by characters %d", src, q, line_run_of(src, q), line_run_by_characters(src, q))
		}
	}
}
