package document

import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:strings"
import "core:testing"

// The cases that the app's parser of front matter is tested with too
// (frontmatter_cases.json, beside this file): the panel of the native
// page has the keys, the values, and the items that the web page shows.
@(test)
test_front_matter_has_the_entries_of_the_shared_cases :: proc(t: ^testing.T) {
	Want :: struct {
		key, value: string,
		items:      []string,
	}
	Case :: struct {
		source:  string,
		entries: []Want,
	}
	cases: []Case
	if err := json.unmarshal(#load("frontmatter_cases.json"), &cases, allocator = context.temp_allocator); err != nil {
		testing.fail_now(t, fmt.tprint("the cases do not parse:", err))
	}
	show :: proc(out: ^strings.Builder, key, value: string, items: []string) {
		fmt.sbprintf(out, "%s=%s", key, value)
		for item in items {
			fmt.sbprintf(out, "[%s]", item)
		}
		strings.write_byte(out, '|')
	}
	for c in cases {
		want := strings.builder_make(context.temp_allocator)
		for e in c.entries {
			show(&want, e.key, e.value, e.items)
		}
		source := transmute([]u8)c.source
		hidden, unclosed := hidden_start(source)
		got := strings.builder_make(context.temp_allocator)
		if !unclosed {
			for e in front_matter(source, hidden, context.temp_allocator) {
				show(&got, e.key, e.value, e.items)
			}
		}
		testing.expectf(t, strings.to_string(got) == strings.to_string(want), "%q: %q, not %q", c.source, strings.to_string(got), strings.to_string(want))
	}
}

// A value of many lines is its lines with a space between them, and the
// value of the entry after it starts new. The memory for it is about its
// size, not its size times its lines.
@(test)
test_a_front_matter_value_of_many_lines :: proc(t: ^testing.T) {
	LINES :: 2000
	source := strings.builder_make(context.temp_allocator)
	want := strings.builder_make(context.temp_allocator)
	strings.write_string(&source, "---\ntext: |\n")
	for i in 0 ..< LINES {
		fmt.sbprintf(&source, "  line %d\n", i)
		fmt.sbprintf(&want, "%sline %d", i > 0 ? " " : "", i)
	}
	strings.write_string(&source, "first: one\n  two\nlast: end\n---\n\nBody.\n")
	bytes := transmute([]u8)strings.to_string(source)
	hidden, _ := hidden_start(bytes)
	// Memory of a fixed size: a parse that needs more gets none.
	arena: mem.Arena
	buffer := make([]u8, 16 * len(bytes))
	defer delete(buffer)
	mem.arena_init(&arena, buffer)
	entries := front_matter(bytes, hidden, mem.arena_allocator(&arena))
	if !testing.expect_value(t, len(entries), 3) {
		return
	}
	testing.expect_value(t, entries[0].value, strings.to_string(want))
	testing.expect_value(t, entries[1].value, "one two")
	testing.expect_value(t, entries[2].value, "end")
}

// A value that a reader changes in the panel is written in the form
// that it had, and the panel then shows what the reader typed.
@(test)
test_a_changed_front_matter_value_keeps_its_form :: proc(t: ^testing.T) {
	Case :: struct {
		source: string,
		key:    string,
		text:   string,
		after:  string,
	}
	cases := []Case {
		// A value on the line of its key, with and with no quotes.
		{"---\ntitle: Draft\n---\n", "title", "Final", "---\ntitle: Final\n---\n"},
		{"---\ntitle: \"Draft\"\n---\n", "title", "Final", "---\ntitle: \"Final\"\n---\n"},
		{"---\ntitle: 'Draft'\n---\n", "title", "It's", "---\ntitle: \"It's\"\n---\n"},
		// The comment after a value stays, and a value gets quotes when
		// YAML would read it as something else.
		{"---\nstatus: shipped # since 0.0.38\n---\n", "status", "open", "---\nstatus: open # since 0.0.38\n---\n"},
		{"---\ntitle: Draft\n---\n", "title", "A: B", "---\ntitle: \"A: B\"\n---\n"},
		{"---\ntitle: Draft\n---\n", "title", "# one", "---\ntitle: \"# one\"\n---\n"},
		{"---\ntitle: Draft\n---\n", "title", "a\nb", "---\ntitle: a b\n---\n"},
		// No value, before and after.
		{"---\ntitle:\nb: 1\n---\n", "title", "New", "---\ntitle: New\nb: 1\n---\n"},
		{"---\ntitle: Draft\n---\n", "title", "", "---\ntitle: \n---\n"},
		// A sequence in brackets and one in lines.
		{"---\ntags: [a, \"b c\"]\n---\n", "tags", "a, d, e f", "---\ntags: [a, d, e f]\n---\n"},
		{"---\ntags:\n  - a\n  - b\nlast: 1\n---\n", "tags", "x, y z", "---\ntags:\n  - x\n  - y z\nlast: 1\n---\n"},
		{"---\ntags:\n- a\n---\n", "tags", "", "---\ntags: []\n---\n"},
		{"---\ntags: []\n---\n", "tags", "a: b", "---\ntags: [\"a: b\"]\n---\n"},
		// A folded text stays one, in lines with the indent that it had.
		{"---\ntext: >-\n  Line one\n  line two.\nlast: 1\n---\n", "text", "Line one, and more.", "---\ntext: >-\n  Line one, and more.\nlast: 1\n---\n"},
		{"---\ntext: >\n    a\n---\n", "text", "word5 word5 word5 word5 word5 word5 word5 word5 word5 word5 word5 word5 word5 word5 word5", "---\ntext: >\n    word5 word5 word5 word5 word5 word5 word5 word5 word5 word5 word5 word5\n    word5 word5 word5\n---\n"},
		{"---\ntext: >-\n  a\n---\n", "text", "", "---\ntext: >-\n---\n"},
		{"---\ntext: >-\nlast: 1\n---\n", "text", "new - # text", "---\ntext: >-\n  new - # text\nlast: 1\n---\n"},
		// TOML: quotes around each text, none around a number.
		{"+++\ntitle = \"Draft\"\n+++\n", "title", "Final", "+++\ntitle = \"Final\"\n+++\n"},
		{"+++\ndraft = false\n+++\n", "draft", "true", "+++\ndraft = true\n+++\n"},
		{"+++\ndraft = false\n+++\n", "draft", "maybe", "+++\ndraft = \"maybe\"\n+++\n"},
		{"+++\ntags = [\"a\"]\n+++\n", "tags", "a, b", "+++\ntags = [\"a\", \"b\"]\n+++\n"},
		// The escapes of a text in quotes are written as the panel
		// showed them, not escaped again.
		{"+++\npath = \"C:\\\\Users\"\n+++\n", "path", "C:\\\\Users\\\\me", "+++\npath = \"C:\\\\Users\\\\me\"\n+++\n"},
		{"---\ntitle: 'It''s'\n---\n", "title", "It''s here", "---\ntitle: 'It''s here'\n---\n"},
		// A literal text of TOML has no escape for its quote.
		{"+++\ntitle = 'Draft'\n+++\n", "title", "It's \"ready\"", "+++\ntitle = \"It's \\\"ready\\\"\"\n+++\n"},
		// Only a number or a date of TOML stays with no quotes.
		{"+++\ncount = 1\n+++\n", "count", "2.5e3", "+++\ncount = 2.5e3\n+++\n"},
		{"+++\ncount = 1\n+++\n", "count", "1 2", "+++\ncount = \"1 2\"\n+++\n"},
		{"+++\ncount = 1\n+++\n", "count", "01", "+++\ncount = \"01\"\n+++\n"},
		{"+++\ncount = 1\n+++\n", "count", "1e", "+++\ncount = \"1e\"\n+++\n"},
		{"+++\nday = 2026-01-02\n+++\n", "day", "2026-12-08", "+++\nday = 2026-12-08\n+++\n"},
		// The comment after a value stays, also after a text in quotes
		// and in TOML. A quote with an escape before it ends no item.
		{"+++\nport = 8080 # default\n+++\n", "port", "9090", "+++\nport = 9090 # default\n+++\n"},
		{"---\ntitle: \"Draft\" # note\n---\n", "title", "Final", "---\ntitle: \"Final\" # note\n---\n"},
		{"+++\ntags = [\"say \\\"hi\\\"\"]\n+++\n", "tags", "b", "+++\ntags = [\"b\"]\n+++\n"},
		// A tab is a blank for YAML: the value gets quotes.
		{"---\ntitle: Draft\n---\n", "title", "a:\tb", "---\ntitle: \"a:\tb\"\n---\n"},
		{"---\ntitle: Draft\n---\n", "title", "a:b", "---\ntitle: a:b\n---\n"},
		// A backslash in a text that gets quotes: single quotes, and the
		// same source when the same text is written again.
		{"---\ntitle: Draft\n---\n", "title", "a\\q\tb", "---\ntitle: 'a\\q\tb'\n---\n"},
		{"---\ntitle: 'a\\q\tb'\n---\n", "title", "a\\q\tb", "---\ntitle: 'a\\q\tb'\n---\n"},
		// The spaces between two words of a folded text stay.
		{"---\ntext: >-\n  a\n---\n", "text", "a  b", "---\ntext: >-\n  a  b\n---\n"},
		// A folded text whose first word the reader takes for a comment
		// or an item goes on the line of its key, in quotes.
		{"---\ntext: >-\n  a\nlast: 1\n---\n", "text", "# heading", "---\ntext: \"# heading\"\nlast: 1\n---\n"},
		{"---\ntext: >\n  a\n---\n", "text", "- item", "---\ntext: \"- item\"\n---\n"},
	}
	for c in cases {
		source := transmute([]u8)c.source
		hidden, _ := hidden_start(source)
		found := false
		for e in front_matter(source, hidden, context.temp_allocator) {
			if e.key != c.key {
				continue
			}
			found = true
			start, end, with, ok := front_value_edit(source, e, c.text, context.temp_allocator)
			testing.expectf(t, ok, "%q: no edit", c.source)
			after := strings.concatenate({c.source[:start], with, c.source[end:]}, context.temp_allocator)
			testing.expectf(t, after == c.after, "%q with %q: %q, not %q", c.source, c.text, after, c.after)
		}
		testing.expectf(t, found, "%q: no key %q", c.source, c.key)
	}
	// A field that got its text from a value with no quotes writes the
	// same source each time, also after its first change gave the value
	// quotes: its text has no escapes.
	for c in ([][3]string{{"---\na: Draft\n---\n", "at: C:\\O''Brien", "---\na: 'at: C:\\O''''Brien'\n---\n"}, {"---\na: Draft\n---\n", "a: \\n \"b\" 'c'", "---\na: 'a: \\n \"b\" ''c'''\n---\n"}, {"+++\na = 1\n+++\n", "C:\\O'B", "+++\na = \"C:\\\\O'B\"\n+++\n"}}) {
		source := c[0]
		for _ in 0 ..< 2 {
			bytes := transmute([]u8)source
			hidden, _ := hidden_start(bytes)
			entries := front_matter(bytes, hidden, context.temp_allocator)
			start, end, with, ok := front_value_edit(bytes, entries[0], c[1], context.temp_allocator, typed = true)
			testing.expectf(t, ok, "%q: no edit", source)
			source = strings.concatenate({source[:start], with, source[end:]}, context.temp_allocator)
			testing.expectf(t, source == c[2], "%q typed in %q: %q, not %q", c[1], c[0], source, c[2])
		}
	}
	// A value of more than one line is not changed in the panel, and no
	// sequence with a comma in an item or a comment between its items.
	for source in ([]string{"---\ntext: |\n  a\n  b\n---\n", "---\ntext: one\n  two\n---\n", "---\ntext: >\n  a\n\n  b\n---\n", "---\nnames: [\"Doe, Jane\", Roe]\n---\n", "---\ntags:\n  - a\n  # a note\n  - b\n---\n", "+++\ntitle = \"\"\"\nx\n\"\"\"\n+++\n", "+++\ntags = [\n  \"a\",\n]\n+++\n", "+++\nnumbers = [1, 2]\n+++\n", "---\n\"a:b\": old\n---\n", "+++\n\"a=b\" = \"old\"\n+++\n", "---\ntext: >-\n  a\n  # keep\n---\n", "---\npeople:\n  - name: Jane\n  - b\n---\n", "---\ntags:\n  - - a\n  - c\n---\n", "+++\ntags = [\"a\\\", b\\\" c\", \"d\"]\n+++\n", "---\ntags:\n  - \"\"\n  - b\n---\n", "---\ntags: [\"\", b]\n---\n"}) {
		bytes := transmute([]u8)source
		hidden, _ := hidden_start(bytes)
		entries := front_matter(bytes, hidden, context.temp_allocator)
		_, _, _, ok := front_value_edit(bytes, entries[0], "x", context.temp_allocator)
		testing.expectf(t, !ok, "%q: an edit", source)
	}
}

// A reader adds an entry with a key in the panel: a line of its own
// after all of the lines of the entry above it, which the parser reads
// back as an entry with no value that the panel changes.
@(test)
test_front_entry_add_writes_a_line_after_the_entry :: proc(t: ^testing.T) {
	Case :: struct {
		source:    string,
		after:     int,
		key, want: string, // "" for no change
	}
	cases := []Case {
		{"---\ntitle: A\nauthor: B\n---\n", 0, "date", "---\ntitle: A\ndate:\nauthor: B\n---\n"},
		{"---\ntags:\n  - a\n  - b\nx: 1\n---\n", 0, "new", "---\ntags:\n  - a\n  - b\nnew:\nx: 1\n---\n"},
		{"---\r\ntitle: A\r\n---\r\n", 0, "k", "---\r\ntitle: A\r\nk:\r\n---\r\n"},
		{"+++\ntitle = \"A\"\n+++\n", 0, "draft", "+++\ntitle = \"A\"\ndraft = \"\"\n+++\n"},
		{"---\ntitle: A\n---\n", 0, "title", ""},
		{"---\n\"title\": A\nx: 1\n---\n", 1, "title", ""},
		{"+++\n\"title\" = \"A\"\nx = 1\n+++\n", 1, "title", ""},
		{"---\ntitle: A\n---\n", 0, "a: b", ""},
		{"---\ntitle: A\n---\n", 0, "- a", ""},
		{"---\ntitle: A\n---\n", 0, "@name", ""},
		{"---\ntitle: A\n---\n", 0, "&anchor", ""},
		{"---\ntitle: A\n---\n", 0, "!tag", ""},
		{"---\ntitle: A\n---\n", 0, "a #b", ""},
		{"---\ntitle: A\n---\n", 0, "  ", ""},
		{"+++\ntitle = \"A\"\n+++\n", 0, "a b", ""},
	}
	for c in cases {
		source := transmute([]u8)c.source
		hidden, _ := hidden_start(source)
		entries := front_matter(source, hidden, context.temp_allocator)
		at, with, ok := front_entry_add(source, entries, c.after, c.key, context.temp_allocator)
		got := ok ? strings.concatenate({c.source[:at], with, c.source[at:]}, context.temp_allocator) : ""
		testing.expectf(t, got == c.want, "%q + %q: %q, not %q", c.source, c.key, got, c.want)
		if !ok {
			continue
		}
		again := transmute([]u8)got
		hidden, _ = hidden_start(again)
		read := front_matter(again, hidden, context.temp_allocator)
		testing.expectf(t, len(read) == len(entries) + 1 && read[c.after + 1].key == strings.trim_space(c.key) && read[c.after + 1].form == .Plain, "%q: the new entry does not read back", got)
	}
}
