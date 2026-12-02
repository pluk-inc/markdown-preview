package diagram_common

import "core:strings"
import "core:testing"
import shared "../../shared"

// A host measurer (not the metrics one) gets no text longer than `HOST_PREFIX_MOST` bytes from
// `break_label` (about 400 MB here without the bound), also on a line of a long run of combining marks, which never ends a line: the
// bytes that it measures grow with the length of the line, not with its square.
@(test)
test_break_label_bounds_the_work_of_a_host_measurer :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	defer free_all(context.temp_allocator)
	Count :: struct {
		bytes, longest: int,
	}
	count: Count
	host := shared.Text_Measurer {
		width = proc(data: rawptr, text: string, size: f64, style: shared.Style) -> f64 {
			c := (^Count)(data)
			c.bytes += len(text)
			c.longest = max(c.longest, len(text))
			return shared.metrics_width(nil, text, size, style)
		},
		data = &count,
	}
	marks := strings.repeat("́", 20_000)
	raw := strings.concatenate({strings.repeat("W", 40), marks})
	label := shared.layout_label(raw, false, host, 14, 1e9)
	count = {}
	broken := break_label(label, host, 120)
	testing.expect(t, len(broken.lines) > 1)
	testing.expectf(t, count.longest <= HOST_PREFIX_MOST + 4, "a text of %d bytes", count.longest)
	testing.expectf(t, count.bytes <= 4 * len(raw) + HOST_PREFIX_MOST * HOST_PREFIX_MOST, "%d bytes measured", count.bytes)
}
