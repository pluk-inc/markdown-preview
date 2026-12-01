// The oracle test: each input of oracle/expected/<type>.json of a registered type, rendered with
// the default options and the metrics measurer, compared with the upstream's SVG, or with the
// code and the message of its error. oracle/make.mjs writes the files. No upstream file.
package diagram

import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:testing"
import "core:thread"
import "core:unicode/utf8"
import shared "shared"

@(private = "file")
SHOWN :: 5

// The code as the oracle writes it: an error with no code is `internal` there.
@(private = "file")
code_name :: proc(code: Error_Code) -> string {
	return code == .Plain ? "internal" : shared.ERROR_CODE_NAMES[code]
}

// The first byte at which two texts differ (at the start of a character), or -1.
@(private = "file")
first_difference :: proc(a, b: string) -> int {
	return a == b ? -1 : strings.prefix_length(a, b)
}

@(private = "file")
around :: proc(s: string, at: int) -> string {
	return s[max(0, at - 80):min(len(s), at + 80)]
}

@(test)
oracle_matches_upstream :: proc(t: ^testing.T) {
	register_all()
	total_equal, total := 0, 0
	for type in Diagram_Type {
		if !registered(type) {
			continue
		}
		name := shared.DIAGRAM_TYPE_NAMES[type]
		file, _ := filepath.join({#directory, "oracle", "expected", strings.concatenate({name, ".json"}, context.temp_allocator)}, context.temp_allocator)
		data, read_err := os.read_entire_file(file, context.temp_allocator)
		if read_err != nil {
			testing.expectf(t, false, "%s: no file %s", name, file)
			continue
		}
		cases_arena: virtual.Arena
		_ = virtual.arena_init_growing(&cases_arena)
		defer virtual.arena_destroy(&cases_arena)
		doc, parse_err := json.parse(data, allocator = virtual.arena_allocator(&cases_arena))
		if parse_err != nil {
			testing.expectf(t, false, "%s: the file does not parse", name)
			continue
		}
		cases := doc.(json.Object)["cases"].(json.Array)
		equal, shown := 0, 0
		for item, index in cases {
			c := item.(json.Object)
			source := c["source"].(json.String)
			arena: virtual.Arena
			_ = virtual.arena_init_growing(&arena)
			got, want: string
			{
				context.allocator = virtual.arena_allocator(&arena)
				result, err := render(source)
				got = err != nil ? fmt.aprintf("error %s: %s", code_name(err.code), err.message) : result.svg
				if svg, ok := c["svg"].(json.String); ok {
					want = svg
				} else {
					e := c["error"].(json.Object)
					want = fmt.aprintf("error %s: %s", e["code"].(json.String), e["message"].(json.String))
				}
			}
			at := first_difference(got, want)
			if at == -1 {
				equal += 1
			} else if shown < SHOWN {
				shown += 1
				fmt.printfln(
					"%s case %d differs at byte %d\n  source %q\n  got  …%s…\n  want …%s…",
					name,
					index,
					at,
					source,
					around(got, at),
					around(want, at),
				)
			}
			virtual.arena_destroy(&arena)
		}
		fmt.printfln("%s: %d of %d equal", name, equal, len(cases))
		total_equal += equal
		total += len(cases)
		testing.expectf(t, equal == len(cases), "%s: %d of %d cases differ", name, len(cases) - equal, len(cases))
	}
	testing.expect(t, total > 0, "no type is registered")
}

// Text that is not valid UTF-8 renders as the text a host decodes from it (a U+FFFD for each
// maximal invalid subpart), and the SVG is valid UTF-8.
@(test)
invalid_utf8_renders_as_decoded :: proc(t: ^testing.T) {
	register_all()
	cases := [?]struct {
		bytes, text: string,
	} {
		{"flowchart TD\nA[\"x\xff\"] --> B", "flowchart TD\nA[\"x\uFFFD\"] --> B"},
		{"flowchart TD\nA[\"abc\xe2\x82\"]", "flowchart TD\nA[\"abc\uFFFD\"]"},
		{"flowchart TD\nA[\"\xed\xa0\x80\xc0\xaf\"]-->|\"\xf0\x9f\x98\"|B", "flowchart TD\nA[\"\uFFFD\uFFFD\uFFFD\uFFFD\uFFFD\"]-->|\"\uFFFD\"|B"},
	}
	for c in cases {
		arena: virtual.Arena
		_ = virtual.arena_init_growing(&arena)
		defer virtual.arena_destroy(&arena)
		context.allocator = virtual.arena_allocator(&arena)
		got, got_err := render(c.bytes)
		want, want_err := render(c.text)
		testing.expect(t, got_err == nil && want_err == nil)
		testing.expect_value(t, got.svg, want.svg)
		testing.expect(t, utf8.valid_string(got.svg))
		type, ok, _ := detect_type(c.bytes)
		testing.expect(t, ok && type == .Flowchart)
	}
}

// Renders on several threads at once give the output of one thread: each thread has its own
// arena and render state, and `render_into` holds no lock.
@(test)
render_into_on_threads :: proc(t: ^testing.T) {
	register_all()
	file, _ := filepath.join({#directory, "oracle", "expected", "flowchart.json"}, context.temp_allocator)
	data, read_err := os.read_entire_file(file, context.temp_allocator)
	testing.expect(t, read_err == nil)
	doc, _ := json.parse(data, allocator = context.temp_allocator)
	Work :: struct {
		cases:   json.Array,
		differs: int,
	}
	THREADS :: 4
	work: [THREADS]Work
	threads: [THREADS]^thread.Thread
	for i in 0 ..< THREADS {
		work[i].cases = doc.(json.Object)["cases"].(json.Array)
		threads[i] = thread.create_and_start_with_data(&work[i], proc(data: rawptr) {
			w := (^Work)(data)
			defer render_free()
			for _ in 0 ..< 3 {
				for item in w.cases {
					c := item.(json.Object)
					svg, err := render_into(c["source"].(json.String), {}, context.allocator)
					want, has_svg := c["svg"].(json.String)
					if has_svg ? (err != nil || svg != want) : err == nil {
						w.differs += 1
					}
					delete(svg)
					if err != nil {
						delete(err.message)
						delete(err.snippet)
						if type, ok := err.type.?; ok {
							delete(type)
						}
						if type, ok := err.mermaid_type.?; ok {
							delete(type)
						}
						free(err)
					}
				}
			}
		})
	}
	thread.join_multiple(..threads[:])
	for i in 0 ..< THREADS {
		thread.destroy(threads[i])
		testing.expectf(t, work[i].differs == 0, "thread %d: %d renders differ", i, work[i].differs)
	}
}
