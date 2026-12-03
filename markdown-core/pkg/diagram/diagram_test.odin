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

// The time of oracle/make.mjs, which renders in UTC (a case with a `timeZone` gives the port
// that zone as `time_zone`).
ORACLE_NOW :: 1704882600000

// A text of more than 64 KB in an expected file is its length in UTF-16 units, a hash of its
// units and its first and last kilobyte (`digest` of oracle/model_harness.mjs). `got` when its
// length and hash are those, else the ends that the file has, which show where `got` differs
// (never a text equal to `got`, so a comparison with the result fails).
big_text :: proc(got: string, length: f64, hash, head, tail: string) -> string {
	a, b: u32 = 0x811c9dc5, 5381
	units := shared.utf16_units(got, context.temp_allocator)
	for c in units {
		a = (a ~ u32(c)) * 0x01000193
		b = b * 33 + u32(c)
	}
	// `n.toString(36)`.
	base36 :: proc(n: u32) -> string {
		digits := "0123456789abcdefghijklmnopqrstuvwxyz"
		buf: [8]u8
		i := len(buf)
		for n := n; ; n /= 36 {
			i -= 1
			buf[i] = digits[n % 36]
			if n < 36 {
				break
			}
		}
		return strings.clone(string(buf[i:]), context.temp_allocator)
	}
	if f64(len(units)) == length && strings.concatenate({base36(a), ".", base36(b)}, context.temp_allocator) == hash {
		return got
	}
	ends := strings.concatenate({head, "…", tail}, context.temp_allocator)
	if ends == got {
		return strings.concatenate({ends, " (another length or hash)"}, context.temp_allocator)
	}
	return ends
}

// The expected text of a case: its `key` (`svg`), or its `big` digest compared with `got`.
expected_text :: proc(c: json.Object, key, got: string) -> (string, bool) {
	if text, ok := c[key].(json.String); ok {
		return text, true
	}
	big, ok := c["big"].(json.Object)
	if !ok {
		return "", false
	}
	length: f64
	#partial switch n in big["length"] {
	case json.Integer:
		length = f64(n)
	case json.Float:
		length = f64(n)
	}
	return big_text(got, length, big["hash"].(json.String), big["head"].(json.String), big["tail"].(json.String)), true
}

// The code as the oracle and the model writer write it: an error with no code is `internal`
// there. The model test uses it too.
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
				result, err := render(source, {now = ORACLE_NOW})
				got = err != nil ? fmt.aprintf("error %s: %s", code_name(err.code), err.message) : result.svg
				if svg, ok := expected_text(c, "svg", got); ok {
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

// The resolvers of oracle/make.mjs, the same on both sides: an icon in the table, or `len:` and
// the length of the name in UTF-16 units; math markup sized by the length of the TeX.
@(private = "file")
test_icon :: proc(data: rawptr, name: string) -> (markup: string, ok: bool) {
	if strings.has_prefix(name, "len:") {
		return fmt.aprintf(`<rect width="%d" height="1"/>`, shared.utf16_len(name)), true
	}
	switch name {
	case "fa:fa-car":
		return `<path d="M2 2h12v12H2z"/>`, true
	case "mdi:home":
		return `<circle cx="8" cy="8" r="6"/>`, true
	case "empty:x":
		return "", true
	}
	return "", false
}

@(private = "file")
test_math :: proc(data: rawptr, tex: string, size: f64) -> (markup: Math_Markup, ok: bool) {
	n := f64(shared.utf16_len(tex))
	if tex == "fail" {
		return {}, false
	}
	if strings.has_prefix(tex, "html:") {
		return {markup = strings.concatenate({"<b>", shared.js_number(n), "</b>"}), html = true, width = n * 6, height = size}, true
	}
	return {
			markup = strings.concatenate({`<svg width="`, shared.js_number(n * 6), `"><rect width="`, shared.js_number(n), `" height="2"/></svg>`}),
			width = n * 6 + 0.5,
			height = size * 1.25,
		},
		true
}

Math_Markup :: shared.Math_Markup

// A JSON value as the value of a config.
@(private)
yaml_of_json :: proc(value: json.Value) -> shared.Yaml_Value {
	#partial switch v in value {
	case json.Object:
		o := shared.yaml_object_make()
		for key, item in v {
			shared.yaml_set(o, key, yaml_of_json(item))
		}
		return o
	case json.Array:
		out := make([dynamic]shared.Yaml_Value)
		for item in v {
			append(&out, yaml_of_json(item))
		}
		return shared.Yaml_Array(out[:])
	case json.String:
		return string(v)
	case json.Float:
		return f64(v)
	case json.Integer:
		return f64(v)
	case json.Boolean:
		return bool(v)
	}
	return shared.Yaml_Null{}
}

// The render options of a case of `<type>-options.json`, written as the JavaScript options.
@(private = "file")
options_of_json :: proc(o: json.Object) -> (options: Render_Options) {
	number :: proc(o: json.Object, key: string) -> Maybe(f64) {
		#partial switch v in o[key] {
		case json.Float:
			return f64(v)
		case json.Integer:
			return f64(v)
		}
		return nil
	}
	boolean :: proc(o: json.Object, key: string) -> Maybe(bool) {
		v, ok := o[key].(json.Boolean)
		return ok ? bool(v) : nil
	}
	text :: proc(o: json.Object, key: string) -> Maybe(string) {
		v, ok := o[key].(json.String)
		return ok ? string(v) : nil
	}
	texts :: proc(o: json.Object, key: string) -> Maybe([]string) {
		list, ok := o[key].(json.Array)
		if !ok {
			return nil
		}
		out := make([]string, len(list))
		for item, i in list {
			out[i] = item.(json.String)
		}
		return out
	}
	options.now = number(o, "now").? or_else ORACLE_NOW
	if zone, ok := o["timeZone"].(json.String); ok {
		options.time_zone = zone
	}
	options.max_width = number(o, "maxWidth")
	options.limit = number(o, "limit")
	options.max_edges = number(o, "maxEdges")
	options.output_limit = number(o, "outputLimit")
	options.font_size = number(o, "fontSize")
	options.padding = number(o, "padding")
	options.direction_breakpoint = number(o, "directionBreakpoint")
	options.responsive = boolean(o, "responsive")
	options.auto_direction = boolean(o, "autoDirection")
	options.links = boolean(o, "links")
	options.images = boolean(o, "images")
	options.id_prefix = text(o, "idPrefix")
	options.font_family = text(o, "fontFamily")
	options.font_family_mono = text(o, "fontFamilyMono")
	options.link_rel = text(o, "linkRel")
	options.link_schemes = texts(o, "linkSchemes")
	options.image_schemes = texts(o, "imageSchemes")
	if parts, ok := texts(o, "monospace").?; ok {
		set: shared.Monospace_Parts
		for part in parts {
			for name, p in shared.MONOSPACE_PART_NAMES {
				if name == part {
					set += {p}
				}
			}
		}
		options.monospace = set
	}
	if config, ok := o["config"].(json.Object); ok {
		options.config = yaml_of_json(config).(^shared.Yaml_Object)
	}
	if icons, ok := boolean(o, "icons").?; ok && icons {
		options.icons = shared.Icon_Resolver{resolve = test_icon}
	}
	if math, ok := boolean(o, "math").?; ok && math {
		options.math = shared.Math_Resolver{typeset = test_math}
	}
	return
}

// The links of a result as the oracle writes them: id, href and internal, one link a line.
@(private = "file")
links_text :: proc(links: []shared.Link_Info) -> string {
	b := strings.builder_make()
	for link in links {
		fmt.sbprintf(&b, "%s|%s|%v\n", link.id, link.href, link.internal)
	}
	return strings.to_string(b)
}

// The options oracle: each case of oracle/expected/<type>-options.json, rendered through
// `render` with the options that the JavaScript build was given (`maxWidth`, the limits,
// `responsive`, a config, the fonts, links and images, and the resolvers above), compared with
// its SVG and links, or with the code and the message of its error.
@(test)
options_match_upstream :: proc(t: ^testing.T) {
	register_all()
	total := 0
	for type in Diagram_Type {
		if !registered(type) {
			continue
		}
		name := shared.DIAGRAM_TYPE_NAMES[type]
		file, _ := filepath.join({#directory, "oracle", "expected", strings.concatenate({name, "-options.json"}, context.temp_allocator)}, context.temp_allocator)
		data, read_err := os.read_entire_file(file, context.temp_allocator)
		if read_err != nil {
			continue
		}
		arena: virtual.Arena
		_ = virtual.arena_init_growing(&arena)
		defer virtual.arena_destroy(&arena)
		context.allocator = virtual.arena_allocator(&arena)
		doc, parse_err := json.parse(data)
		testing.expectf(t, parse_err == nil, "%s: the options file does not parse", name)
		cases := doc.(json.Object)["cases"].(json.Array)
		equal := 0
		for item, index in cases {
			c := item.(json.Object)
			source := c["source"].(json.String)
			options := options_of_json(c["options"].(json.Object))
			result, err := render(source, options)
			got, want: string
			if err != nil {
				got = fmt.aprintf("error %s: %s", code_name(err.code), err.message)
			} else {
				got = strings.concatenate({result.svg, "\n", links_text(result.links)})
			}
			if svg, ok := expected_text(c, "svg", err == nil ? result.svg : ""); ok {
				list := c["links"].(json.Array)
				links := make([]shared.Link_Info, len(list))
				for l, i in list {
					o := l.(json.Object)
					links[i] = {id = o["id"].(json.String), href = o["href"].(json.String), internal = bool(o["internal"].(json.Boolean))}
				}
				want = strings.concatenate({svg, "\n", links_text(links)})
			} else {
				e := c["error"].(json.Object)
				want = fmt.aprintf("error %s: %s", e["code"].(json.String), e["message"].(json.String))
			}
			at := first_difference(got, want)
			if at == -1 {
				equal += 1
			} else {
				fmt.printfln("%s options case %d differs at byte %d\n  options %v\n  got  …%s…\n  want …%s…", name, index, at, c["options"], around(got, at), around(want, at))
			}
		}
		// The output limit at the length of the port's SVG, and one under it. (The upstream's SVG
		// has its own name where the port's has "diagram", so the oracle cannot test this edge.)
		// A short source of each type: the limit is checked after the type has drawn.
		LIMIT_SOURCES := [Diagram_Type]string {
			.Flowchart      = "flowchart LR\nA[Start here] --> B[Do the long thing]",
			.Sequence       = "sequenceDiagram\nA->>B: Start here\nB-->>A: Do the long thing",
			.Class          = "classDiagram\nclass A\nA <|-- B : is",
			.State          = "stateDiagram-v2\n[*] --> A\nA --> B : go\nB --> [*]",
			.Er             = "erDiagram\nA ||--o{ B : has",
			.Pie            = "pie\n\"Dogs\" : 3\n\"Cats\" : 2",
			.Gantt          = "gantt\ndateFormat YYYY-MM-DD\nA :a, 2024-01-01, 2d\nB :b, after a, 1d",
			.Git_Graph      = "gitGraph\ncommit\nbranch b\ncommit\ncheckout main\nmerge b",
			.Mindmap        = "mindmap\nroot\n  A\n  B",
			.Timeline       = "timeline\n2002 : LinkedIn\n2004 : Facebook",
			.Journey        = "journey\nsection Work\nMake tea: 5: Me",
			.Xychart        = "xychart\nx-axis [a, b]\nbar [1, 2]",
			.Quadrant_Chart = "quadrantChart\nA: [0.3, 0.6]\nB: [0.7, 0.2]",
			.Requirement    = "requirementDiagram\nrequirement a {\n  id: 1\n}\nelement b {\n  type: simulation\n}\nb - satisfies -> a",
			.C4             = "C4Context\nPerson(a, \"A\")\nSystem(b, \"B\")\nRel(a, b, \"Uses\")",
			.Sankey         = "sankey\na,b,1\nb,c,2",
			.Block          = "block-beta\na b\na --> b",
			.Packet         = "packet\n0-15: \"Source\"\n16-31: \"Destination\"",
			.Kanban         = "kanban\ntodo[To do]\n  t1[Write the docs]",
			.Architecture   = "architecture-beta\nservice a(server)[A]\nservice b(disk)[B]\na:R -- L:b",
			.Radar          = "radar-beta\naxis A, B, C\ncurve x{1, 2, 3}",
			.Treemap        = "treemap-beta\n\"A\"\n  \"B\": 10\n  \"C\": 20",
			.Info           = "info",
			.Agentflow      = "agentflow-beta TB\na[\"A\"]@{ shape: task }\nb[\"B\"]@{ shape: tool }\na --> b",
			.Usecase        = "usecase-beta\nactor A\nA --> B",
			.Railroad       = "railroad-peg-beta\nr <- a b ;",
			.Tree_View      = "treeView-beta\nroot/\n  a.txt\n  b/\n    c.txt",
			.Venn           = "venn-beta\nset A\nset B\nunion A,B",
			.Cynefin        = "cynefin-beta\ncomplex\n  \"A\"\nclear\n  \"B\"\ncomplex --> clear",
			.Wardley        = "wardley-beta\ncomponent A [0.5, 0.5]\ncomponent B [0.3, 0.3]\nA -> B",
			.Swimlane       = "swimlane-beta LR\nsubgraph A\n  a[x]\nend\nsubgraph B\n  b[y]\nend\na --> b",
			.Ishikawa       = "ishikawa-beta\nEffect\n  A\n    a1\n  B",
			.Eventmodeling  = "eventmodeling\ntf 01 ui A\ntf 02 cmd B\ntf 03 evt C",
		}
		source := LIMIT_SOURCES[type]
		full, full_err := render(source, {now = ORACLE_NOW})
		testing.expectf(t, full_err == nil, "%s: the source of the limit check draws", name)
		n := f64(shared.utf16_len(full.svg)) // the limit counts UTF-16 units, as JavaScript does
		at, at_err := render(source, {now = ORACLE_NOW, output_limit = n})
		testing.expectf(t, at_err == nil && at.svg == full.svg, "%s: an output at the limit is kept", name)
		_, over_err := render(source, {now = ORACLE_NOW, output_limit = n - 1})
		testing.expectf(t, over_err != nil && over_err.code == .Limit, "%s: an output over the limit is an error", name)
		fmt.printfln("%s: %d of %d equal with options", name, equal, len(cases))
		testing.expectf(t, equal == len(cases), "%s: %d of %d cases with options differ", name, len(cases) - equal, len(cases))
		total += len(cases)
	}
	testing.expect(t, total > 0, "no options file")
}

// An icon resolver that renders a diagram with `render_into` on the same thread, while the
// outer `render_into` runs: the inner render has an arena of its own, so the outer output is
// that of a resolver that returns the same markup without rendering.
@(private = "file")
nested_icon :: proc(data: rawptr, name: string) -> (markup: string, ok: bool) {
	svg, err := render_into("flowchart LR\nX[inner] --> Y[render]", {}, context.allocator)
	if err != nil {
		return "", false
	}
	return fmt.aprintf(`<rect width="%d" height="1"/>`, len(svg)), true
}

@(private = "file")
fixed_icon :: proc(data: rawptr, name: string) -> (markup: string, ok: bool) {
	return fmt.aprintf(`<rect width="%d" height="1"/>`, (^int)(data)^), true
}

@(test)
render_into_from_a_callback :: proc(t: ^testing.T) {
	register_all()
	defer render_free()
	inner, inner_err := render_into("flowchart LR\nX[inner] --> Y[render]", {}, context.allocator)
	testing.expect(t, inner_err == nil)
	n := len(inner)
	delete(inner)
	source := "flowchart TD\nA@{ icon: \"fa:fa-car\", label: \"Car\" }\nB@{ icon: \"mdi:home\", label: \"Home\" }\nA --> B --> C[A longer label]"
	want, want_err := render_into(source, {icons = shared.Icon_Resolver{resolve = fixed_icon, data = rawptr(&n)}}, context.allocator)
	defer delete(want)
	testing.expect(t, want_err == nil)
	for _ in 0 ..< 3 {
		got, got_err := render_into(source, {icons = shared.Icon_Resolver{resolve = nested_icon}}, context.allocator)
		testing.expect(t, got_err == nil)
		testing.expect_value(t, got, want)
		delete(got)
	}
}

// A label that is broken or joined one piece at a time takes memory in proportion to its
// length. A copy of the whole text for each piece took about 800 MB for a message of 20,000
// combining marks at a width of 200 (the oracle has that case, with the title too), and it
// grew with the square of the pieces between icons that the host does not have.
@(test)
long_labels_take_linear_memory :: proc(t: ^testing.T) {
	register_all()
	marks := strings.concatenate({strings.repeat("\u0301", 20000, context.temp_allocator), strings.repeat("W", 50, context.temp_allocator)}, context.temp_allocator)
	cases := [?]struct {
		source:  string,
		options: Render_Options,
	} {
		{strings.concatenate({"sequenceDiagram\nA->>B: ", marks, "\n"}, context.temp_allocator), {max_width = 200}},
		{strings.concatenate({"---\ntitle: ", marks, "\n---\nsequenceDiagram\nA->>B: x\n"}, context.temp_allocator), {max_width = 200}},
		{strings.concatenate({"flowchart TD\nA[\"", strings.repeat("afa:fa-b ", 5000, context.temp_allocator), "\"]"}, context.temp_allocator), {}},
	}
	for c, i in cases {
		arena: virtual.Arena
		_ = virtual.arena_init_growing(&arena)
		defer virtual.arena_destroy(&arena)
		context.allocator = virtual.arena_allocator(&arena)
		_, err := render(c.source, c.options)
		testing.expectf(t, err == nil, "case %d: %v", i, err)
		testing.expectf(t, arena.total_used < 8 * 1024 * 1024, "case %d: the render used %d bytes", i, arena.total_used)
	}
}
