package document

import "core:fmt"
import "core:strings"
import "core:testing"

@(private = "file")
NOTES :: `<div class="mdp-release-notes"></div>

# 2026
## December
December 23, 2026
### One
` + "`v2`" + `

Intro.

- **Big**

  Text of big.

  <span class="mdp-rn-highlight"></span>

- **A**

  Text of a.

  <span class="mdp-rn-shipped"><img src="a.png" alt="">Shipped by <b class="mdp-rn-name">Ann</b></span>

  <span class="mdp-rn-links">[#1](u/pull/1) [#2](u/issues/2)</span>

- **B**

  Text of b.

Thanks to [@c](c).

November 1, 2026
### Two
` + "`v1`" + `

- Only text.

[Previous releases](history.md)
`

@(private = "file")
roles :: proc(doc: ^Document) -> string {
	out: [dynamic]u8
	out.allocator = context.temp_allocator
	for i in 0 ..< doc.count {
		b := block_at(doc, i)
		append(&out, fmt.tprintf("%v:", b.release))
		for t, n in block_texts(b) {
			shown, _ := strings.replace_all(string(t.bytes), "\n", "/", context.temp_allocator)
			append(&out, fmt.tprintf("%s%s", n > 0 ? "+" : "", shown))
		}
		append(&out, "|")
	}
	return string(out[:])
}

@(test)
test_release_notes_get_their_roles_and_one_grid :: proc(t: ^testing.T) {
	doc := parse("")
	defer destroy(&doc)
	doc.release = true
	apply(&doc, edit_between(doc.source, NOTES))
	want := "Group:2026|Group:December|Date:December 23, 2026|Title:One|Version:v2|Intro:Intro.|" +
		"Highlight:Big/Text of big.|" +
		"Items:A/Text of a./\uFFFCShipped by Ann/#1 #2+B/Text of b.|" +
		"Thanks:Thanks to @c.|Date:November 1, 2026|Title:Two|Version:v1|Items:Only text.|Thanks:Previous releases|"
	testing.expect_value(t, roles(&doc), want)
	for i in 0 ..< doc.count {
		start, end := block_source(&doc, i)
		testing.expect(t, start < end)
		testing.expect_value(t, block_at(&doc, i).empties, 0)
	}
	start, _ := block_source(&doc, 7)
	testing.expect(t, strings.has_prefix(string(doc.source[start:]), "- **A**"))

	edited, _ := strings.replace_all(NOTES, "Ann", "Bea", context.temp_allocator)
	change := apply(&doc, edit_between(doc.source, edited))
	testing.expect_value(t, change.first, 7)
	testing.expect_value(t, change.removed, 1)
	testing.expect_value(t, change.added, 1)
	testing.expect_value(t, change.columns, 0)
}

@(test)
test_a_selection_in_release_notes_is_text :: proc(t: ^testing.T) {
	doc := parse("")
	defer destroy(&doc)
	doc.release = true
	apply(&doc, edit_between(doc.source, NOTES))
	s := Selection{anchor = {block = 7, cell = 0, byte = 2}, focus = {block = 7, cell = 1, byte = 1}, active = true}
	_, _, ok := selected_cells(&doc, s)
	testing.expect(t, !ok)
	out: [dynamic]u8
	defer delete(out)
	selection_text(&doc, s, &out)
	testing.expect_value(t, string(out[:]), "Text of a.\nShipped by Ann\n#1 #2\nB")
}

@(test)
test_a_copy_of_all_items_of_release_notes_ends_with_the_last_one :: proc(t: ^testing.T) {
	doc := parse("")
	defer destroy(&doc)
	doc.release = true
	apply(&doc, edit_between(doc.source, NOTES))
	out: [dynamic]u8
	defer delete(out)
	reader_copy(&doc, {block = 7}, {block = 7, cell = 1, byte = len("B\nText of b.")}, &out)
	copied := strings.trim_space(string(out[:]))
	testing.expect(t, strings.has_prefix(copied, "- **A**"))
	testing.expectf(t, strings.has_suffix(copied, "- **B**\n\n  Text of b."), "the copy is %q", copied)
}

@(test)
test_find_leaves_out_the_years_and_months_of_release_notes :: proc(t: ^testing.T) {
	doc := parse("")
	defer destroy(&doc)
	doc.release = true
	apply(&doc, edit_between(doc.source, NOTES))
	needle := find_needle(transmute([]u8)string("December"))
	defer delete(needle)
	matches: [dynamic]Match
	defer delete(matches)
	find_all(&doc, needle, false, &matches)
	testing.expect_value(t, len(matches), 1)
	testing.expect_value(t, matches[0].block, 2)
}

@(test)
test_the_marker_alone_changes_no_document :: proc(t: ^testing.T) {
	doc := parse(NOTES)
	defer destroy(&doc)
	for i in 0 ..< doc.count {
		testing.expect_value(t, block_at(&doc, i).release, Release_Role.None)
	}
}
