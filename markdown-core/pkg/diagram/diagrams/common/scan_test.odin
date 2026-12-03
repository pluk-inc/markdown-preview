// Tests of scan.ts, caseless.ts, generics.ts and icon.ts against the cases of scan_cases_test.odin,
// and the tests of generics in the upstream's tests/class/members.test.ts and tests/render/er.test.ts.
package diagram_common

import "core:math"
import "core:mem/virtual"
import "core:strings"
import "core:testing"
import shared "../../shared"

@(test)
test_scan_matches_upstream :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)

	for c in SCAN_CASES {
		u :: shared.utf16_index
		k := 0
		for at := 0; ; at += shared.width_at(c.src, at) {
			pos := u(c.src, at)
			got := u(c.src, skip_trivia(c.src, at))
			testing.expectf(t, got == c.trivia[k], "skip_trivia(%q, %d) = %d, want %d", c.src, pos, got, c.trivia[k])
			out := Scan_Tokens{}
			end := accessibility(c.src, at, &out, 10)
			parts := make([dynamic]string)
			append(&parts, shared.js_int(u(c.src, end)))
			for type, i in out.types {
				append(&parts, strings.join({shared.js_int(type), shared.js_int(u(c.src, out.starts[i])), out.texts[i]}, ","))
			}
			access := strings.join(parts[:], "\x01")
			testing.expectf(t, access == c.access[k], "accessibility(%q, %d):\ngot  %q\nwant %q", c.src, pos, access, c.access[k])
			keys := (keyword_at(c.src, at, "accdescr") ? 1 : 0) | (keyword_at(c.src, at, "acctitle") ? 2 : 0)
			testing.expectf(t, keys == c.keywords[k], "keyword_at(%q, %d) = %d, want %d", c.src, pos, keys, c.keywords[k])
			words := (word_at(c.src, at, "title") ? 1 : 0) | (word_at(c.src, at, "x-axis") ? 2 : 0) | (word_at(c.src, at, "acctitle") ? 4 : 0)
			testing.expectf(t, words == c.words[k], "word_at(%q, %d) = %d, want %d", c.src, pos, words, c.words[k])
			le := u(c.src, line_end(c.src, at))
			testing.expectf(t, le == c.line_end[k], "line_end(%q, %d) = %d, want %d", c.src, pos, le, c.line_end[k])
			k += 1
			if at >= len(c.src) {
				break
			}
		}
	}
}

@(test)
test_parse_generic_types_matches_upstream :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)

	for c in GENERICS_CASES {
		got := parse_generic_types(c.input)
		testing.expectf(t, got == c.expected, "parse_generic_types(%q) = %q, want %q", c.input, got, c.expected)
	}
}

// tests/support/corpus.ts
@(private = "file")
Random :: struct {
	state: u32,
}

@(private = "file")
rnd :: proc(r: ^Random) -> f64 {
	r.state = r.state * 1664525 + 1013904223
	return f64(r.state) / 4294967296
}

@(private = "file")
random_text :: proc(r: ^Random, pieces: []string, max: int) -> string {
	b := strings.builder_make()
	n := 1 + int(math.floor(rnd(r) * f64(max)))
	for _ in 0 ..< n {
		strings.write_string(&b, pieces[int(math.floor(rnd(r) * f64(len(pieces))))])
	}
	return strings.to_string(b)
}

// Mermaid's own parseGenericTypes, a rescanning loop, kept to compare results with
// (tests/class/members.test.ts).
@(private = "file")
mermaid_generics :: proc(input: string) -> string {
	count :: proc(text: string) -> int {
		return strings.count(text, "~")
	}
	process_set :: proc(set: string) -> string {
		set := set
		tildes := count(set)
		leading := false
		if tildes <= 1 {
			return set
		}
		if tildes % 2 != 0 && strings.has_prefix(set, "~") {
			set = set[1:]
			leading = true
		}
		chars := transmute([]u8)strings.clone(set)
		first := strings.index_byte(string(chars), '~')
		last := strings.last_index_byte(string(chars), '~')
		for first != -1 && last != -1 && first != last {
			chars[first] = '<'
			chars[last] = '>'
			first = strings.index_byte(string(chars), '~')
			last = strings.last_index_byte(string(chars), '~')
		}
		out := string(chars)
		return leading ? strings.concatenate({"~", out}) : out
	}
	sets := make([dynamic]string)
	from := 0
	for i in 0 ..< len(input) {
		if input[i] == ',' {
			append(&sets, input[from:i], ",")
			from = i + 1
		}
	}
	append(&sets, input[from:])
	output := make([dynamic]string)
	for i := 0; i < len(sets); i += 1 {
		set := sets[i]
		if set == "," && i > 0 && i + 1 < len(sets) && count(sets[i - 1]) == 1 && count(sets[i + 1]) == 1 {
			set = strings.concatenate({sets[i - 1], ",", sets[i + 1]})
			i += 1
			pop(&output)
		}
		append(&output, process_set(set))
	}
	return strings.concatenate(output[:])
}

@(test)
test_converts_generics_as_mermaid_does :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)

	r := Random{5}
	pieces := []string{"~", "~", ",", ", ", "a", "List", "K", " ", "<", ">", "~T~", "(", ")"}
	for _ in 0 ..< 40000 {
		input := random_text(&r, pieces, 12)
		got := parse_generic_types(input)
		want := mermaid_generics(input)
		if !testing.expectf(t, got == want, "%q: got %q, want %q", input, got, want) {
			return
		}
	}
}

@(test)
test_reads_tildes_as_generic_brackets :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)

	testing.expect_value(t, parse_generic_types("List~int~"), "List<int>")
	testing.expect_value(t, parse_generic_types("Map~K,V~"), "Map<K,V>")
	testing.expect_value(t, parse_generic_types("Array~Array~string~~"), "Array<Array<string>>")
	testing.expect_value(t, parse_generic_types("a~b"), "a~b")
	testing.expect_value(t, parse_generic_types("plain"), "plain")
	// tests/er/stress.test.ts: a generic type of nested tildes, in linear time.
	n := 50000
	input := strings.concatenate({strings.repeat("a~", n / 2), strings.repeat(",", 1000), strings.repeat("~b", n / 2)})
	out := parse_generic_types(input)
	testing.expect_value(t, len(out), len(input))
}

@(test)
test_icon_svg_matches_upstream :: proc(t: ^testing.T) {
	arena: virtual.Arena
	context.allocator = virtual.arena_allocator(&arena)
	defer virtual.arena_destroy(&arena)

	resolver := shared.Icon_Resolver {
		resolve = proc(_: rawptr, name: string) -> (string, bool) {
			if strings.has_prefix(name, "a") {
				return strings.concatenate({`<path d="`, name, `"/>`}), true
			}
			return "", false
		},
	}
	for c in ICON_CASES {
		got := icon_svg(c.name, c.x, c.y, c.side, c.icons ? resolver : nil)
		testing.expectf(t, got == c.expected, "icon_svg(%q, %v, %v, %v, %v):\ngot  %q\nwant %q", c.name, c.x, c.y, c.side, c.icons, got, c.expected)
	}
}
