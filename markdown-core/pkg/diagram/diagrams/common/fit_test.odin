// Tests of fit.ts and fit-text.ts against the cases of fit_cases_test.odin.
package diagram_common

import "core:mem/virtual"
import "core:strings"
import "core:testing"
import shared "../../shared"

@(private = "file")
dump_label :: proc(l: shared.Label) -> string {
	b := strings.builder_make()
	for line, i in l.lines {
		if i > 0 {
			strings.write_string(&b, "\x03")
		}
		for s, k in line {
			if k > 0 {
				strings.write_string(&b, "\x02")
			}
			strings.write_string(&b, s.text)
			strings.write_string(&b, "\x01")
			strings.write_int(&b, int(transmute(u8)s.style))
			strings.write_string(&b, "\x01")
			strings.write_string(&b, shared.js_number(s.width))
		}
	}
	strings.write_byte(&b, '|')
	for w, i in l.widths {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_string(&b, shared.js_number(w))
	}
	strings.write_byte(&b, '|')
	strings.write_string(&b, strings.join({shared.js_number(l.width), shared.js_number(l.height), shared.js_number(l.size), shared.js_number(l.line_height)}, ","))
	return strings.to_string(b)
}

@(test)
test_plain_and_fit_label_match_upstream :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)

	for c in LABEL_CASES {
		base := transmute(shared.Style)c.base
		label :=
			c.fn == "plain" \
			? plain_label(c.text, shared.METRICS_MEASURER, c.size, c.max, base) \
			: fit_label(c.text, shared.METRICS_MEASURER, c.size, c.max, base)
		got := dump_label(label)
		testing.expectf(t, got == c.expected, "%s_label(%q, %v, %v, %v):\ngot  %q\nwant %q", c.fn, c.text, c.size, c.max, c.base, got, c.expected)
	}
}

@(test)
test_fit_text_matches_upstream :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)

	for c in FIT_TEXT_CASES {
		fitted, ok := fit_text(c.text, c.max, c.size, c.min, shared.METRICS_MEASURER, transmute(shared.Style)c.style)
		got := ok ? strings.join({fitted.text, shared.js_number(fitted.size), shared.js_number(fitted.width)}, "|") : "undefined"
		testing.expectf(t, got == c.expected, "fit_text(%q, %v, %v, %v, %v):\ngot  %q\nwant %q", c.text, c.max, c.size, c.min, c.style, got, c.expected)
	}
}
