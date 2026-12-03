// Tests of outline.ts against the cases of outline_cases_test.odin.
package diagram_common

import "core:fmt"
import "core:mem/virtual"
import "core:strings"
import "core:testing"
import shared "../../shared"

// A database that writes down the calls it gets, as the generator's does.
@(private = "file", thread_local)
calls: [dynamic]string

@(private = "file")
recording_db :: proc() -> Outline_Db {
	return {
		get_type = proc(start, end: string) -> int {
			append(&calls, strings.join({"get", start, end}, "|"))
			return get_type(start, end)
		},
		add_node = proc(_: rawptr, level: int, id, descr: string, type: int, shape_data: Maybe(string)) -> ^shared.Error {
			if id == "boom" {
				return shared.new_error("boom")
			}
			// "-" for no shape data, else "=" and its text, as the generator writes it.
			data := "-"
			if text, ok := shape_data.?; ok {
				data = strings.concatenate({"=", text})
			}
			append(&calls, strings.join({"add", shared.js_int(level), id, descr, shared.js_int(type), data}, "|"))
			return nil
		},
		decorate_node = proc(_: rawptr, d: Decoration) {
			if icon, ok := d.icon.?; ok {
				append(&calls, strings.concatenate({"icon|", icon}))
			} else {
				append(&calls, strings.concatenate({"class|", d.class.? or_else ""}))
			}
		},
	}
}

@(test)
test_outline_matches_upstream :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)

	for c in OUTLINE_CASES {
		tokens := tokenize_outline(c.src, c.kanban)
		same := len(tokens.types) == len(c.types)
		for i := 0; same && i < len(c.types); i += 1 {
			same =
				int(tokens.types[i]) == c.types[i] &&
				tokens.texts[i] == c.texts[i] &&
				shared.utf16_index(c.src, tokens.starts[i]) == c.starts[i]
		}
		testing.expectf(t, same, "tokens of %q (kanban %v):\ngot  %v %q %v\nwant %v %q %v", c.src, c.kanban, tokens.types, tokens.texts, tokens.starts, c.types, c.texts, c.starts)

		calls = make([dynamic]string)
		err := parse_outline(c.src, recording_db(), c.kanban)
		got_error := err == nil ? "" : fmt.aprintf("%s|%d|%d", err.message, err.line, err.column)
		testing.expectf(t, got_error == c.error, "error of %q (kanban %v):\ngot  %q\nwant %q", c.src, c.kanban, got_error, c.error)
		same = len(calls) == len(c.calls)
		for i := 0; same && i < len(c.calls); i += 1 {
			same = calls[i] == c.calls[i]
		}
		testing.expectf(t, same, "calls of %q (kanban %v):\ngot  %q\nwant %q", c.src, c.kanban, calls[:], c.calls)
	}
}
