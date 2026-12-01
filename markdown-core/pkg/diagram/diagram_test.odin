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
			// A lone surrogate is WTF-8 inside the port: none may reach the SVG.
			testing.expectf(t, utf8.valid_string(got), "%s case %d: the output is not valid UTF-8", name, index)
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
					error_free(err, context.allocator)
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

// Settings nested deeply, in an init directive and in the front matter, through each entry. The
// upstream's `merge` recurses until the stack runs out, and the directive's `catch` ignores the
// throw; the port stops at `MERGE_DEPTH` with no recursion. The front matter nests at most 64
// levels. The results are those of the JavaScript build in Node.
@(test)
deep_settings_do_not_overflow :: proc(t: ^testing.T) {
	register_all()
	Kind :: enum {
		Init_Object,
		Init_Array,
		Yaml_Object,
		Yaml_Array,
		Yaml_Sequence,
	}
	BODY :: "flowchart TD\nA-->B\nA-->C"
	SPACING :: `"flowchart":{"nodeSpacing":200,"rankSpacing":300}`
	make_source :: proc(kind: Kind, depth: int) -> string {
		switch kind {
		case .Init_Object:
			return strings.concatenate({`%%{init: {"a":`, strings.repeat(`{"a":`, depth), "1", strings.repeat("}", depth), ",", SPACING, "}}%%\n", BODY})
		case .Init_Array:
			return strings.concatenate({`%%{init: {"a":`, strings.repeat("[", depth), strings.repeat("]", depth), ",", SPACING, "}}%%\n", BODY})
		case .Yaml_Object:
			return strings.concatenate(
				{"---\nconfig:\n  a: ", strings.repeat("{a: ", depth), "1", strings.repeat("}", depth), "\n  flowchart: {nodeSpacing: 200, rankSpacing: 300}\n---\n", BODY},
			)
		case .Yaml_Array:
			return strings.concatenate({"---\nconfig:\n  a: ", strings.repeat("[", depth), strings.repeat("]", depth), "\n---\n", BODY})
		case .Yaml_Sequence:
			return strings.concatenate({"---\nconfig:\n  a:\n    ", strings.repeat("- ", depth), "1\n---\n", BODY})
		}
		return ""
	}
	LONG :: "limit: Diagram source is longer than the limit of 50000 characters."
	YAML :: "syntax: Front matter is not valid YAML. YAML: nesting is too deep"
	// What each entry gives: "applied" (the SVG with the spacing), "ignored" (the SVG without
	// it), or the code and the message of the error. `render` is given a limit of 1e9.
	Case :: struct {
		kind:                     Kind,
		depth:                    int,
		render, default, detect: string,
	}
	cases := [?]Case {
		{.Init_Object, 10, "applied", "applied", "flowchart"},
		{.Init_Object, 100, "applied", "applied", "flowchart"},
		{.Init_Object, 4999, "applied", "applied", "flowchart"},
		{.Init_Object, 10_000, "ignored", LONG, "flowchart"},
		{.Init_Object, 100_000, "ignored", LONG, "flowchart"},
		{.Init_Object, 1_000_000, "ignored", LONG, "flowchart"},
		{.Init_Array, 10_000, "applied", "applied", "flowchart"},
		{.Init_Array, 100_000, "applied", LONG, "flowchart"},
		{.Init_Array, 1_000_000, "applied", LONG, "flowchart"},
		{.Yaml_Object, 10, "applied", "applied", "flowchart"},
		{.Yaml_Object, 100, YAML, YAML, YAML},
		{.Yaml_Object, 10_000, YAML, LONG, YAML},
		{.Yaml_Object, 100_000, YAML, LONG, YAML},
		{.Yaml_Object, 1_000_000, YAML, LONG, YAML},
		{.Yaml_Array, 10, "ignored", "ignored", "flowchart"},
		{.Yaml_Array, 10_000, YAML, YAML, YAML},
		{.Yaml_Array, 100_000, YAML, LONG, YAML},
		{.Yaml_Array, 1_000_000, YAML, LONG, YAML},
		{.Yaml_Sequence, 10_000, "ignored", "ignored", "flowchart"},
		{.Yaml_Sequence, 100_000, "ignored", LONG, "flowchart"},
		{.Yaml_Sequence, 1_000_000, "ignored", LONG, "flowchart"},
	}
	arena: virtual.Arena
	_ = virtual.arena_init_growing(&arena)
	defer virtual.arena_destroy(&arena)
	context.allocator = virtual.arena_allocator(&arena)
	applied, _ := render(make_source(.Init_Object, 1))
	ignored, _ := render(BODY)
	outcome :: proc(result: Render_Result, err: ^Error, applied, ignored: string) -> string {
		if err != nil {
			return fmt.aprintf("%s: %s", code_name(err.code), err.message)
		}
		return result.svg == applied ? "applied" : result.svg == ignored ? "ignored" : "other"
	}
	for c in cases {
		source := make_source(c.kind, c.depth)
		result, err := render(source, {limit = 1e9})
		testing.expectf(t, outcome(result, err, applied.svg, ignored.svg) == c.render, "%v %d: render gives %s", c.kind, c.depth, outcome(result, err, applied.svg, ignored.svg))
		result, err = render(source)
		testing.expectf(t, outcome(result, err, applied.svg, ignored.svg) == c.default, "%v %d: render with the default limit gives %s", c.kind, c.depth, outcome(result, err, applied.svg, ignored.svg))
		_, parse_err := parse(source, {limit = 1e9})
		parse_got := parse_err == nil ? "flowchart" : fmt.aprintf("%s: %s", code_name(parse_err.code), parse_err.message)
		testing.expectf(t, parse_got == c.detect, "%v %d: parse gives %s", c.kind, c.depth, parse_got)
		type, ok, detect_err := detect_type(source)
		detect_got := detect_err != nil ? fmt.aprintf("%s: %s", code_name(detect_err.code), detect_err.message) : ok ? shared.DIAGRAM_TYPE_NAMES[type] : "none"
		testing.expectf(t, detect_got == c.detect, "%v %d: detect_type gives %s", c.kind, c.depth, detect_got)
		testing.expectf(t, supports(source) == (c.detect == "flowchart"), "%v %d: supports", c.kind, c.depth)
		free_all(context.allocator)
		applied, _ = render(make_source(.Init_Object, 1))
		ignored, _ = render(BODY)
	}
}
