package document

import "core:fmt"
import "core:math/rand"
import "core:slice"
import "core:strings"
import "core:testing"

// A table of many rows between other blocks, with cells of times,
// addresses, code with a bar, a bar with a backslash, styles, and text
// that is not ASCII; and a line of text right after it, which is a row of
// the table.
@(private = "file")
rows_table :: proc(rows: int) -> string {
	CELLS := []string{"alpha", "*it*", "12:30", "https://example.com/a", "`a | b`", "a \\| b", "**bold** text", "über", "", "x"}
	b := strings.builder_make()
	strings.write_string(&b, "# Title\n\nText.\n\n| A | B | C |\n|:--|:-:|--:|\n")
	for row in 0 ..< rows {
		fmt.sbprintf(&b, "| %d | %s | %s |\n", row, CELLS[rand.int_max(len(CELLS))], CELLS[rand.int_max(len(CELLS))])
	}
	strings.write_string(&b, "text after\n\n- an item\n\n[def]: https://example.com\n")
	return strings.to_string(b)
}

// Random edits in the lines of a table, as keys give them: a character
// typed in a row, or taken out of it, a row more or less, a bar, a line
// break, a bracket, a "<", an edit of the header. After each, the
// document is the one of a parse of all of the new source; and an edit
// of the text of a row parses only its rows.
@(test)
test_random_edits_in_the_rows_of_a_table :: proc(t: ^testing.T) {
	state := rand.create(0x7ab1e6)
	context.random_generator = rand.default_random_generator(&state)
	source := rows_table(200)
	doc := parse(source)
	defer destroy(&doc)
	delete(source)
	TEXTS := []string{"x", "é", "|", "\n", "| new | row | 1 |\n", "[", "<b>", "12:", "`", "*"}
	rows_parsed := 0
	for step in 0 ..< 400 {
		now := string(doc.source)
		table := strings.index(now, "| A |")
		end := strings.index(now, "text after")
		if table < 0 || end < table {
			break
		}
		at := table + rand.int_max(end - table)
		cut := min(at + rand.int_max(3), end)
		if rand.int_max(3) == 0 {
			cut = at
		}
		// Not inside a character of more than one byte.
		for at > 0 && now[at] & 0xC0 == 0x80 {
			at -= 1
		}
		for cut < len(now) && now[cut] & 0xC0 == 0x80 {
			cut += 1
		}
		text := rand.int_max(2) == 0 ? "" : TEXTS[rand.int_max(len(TEXTS))]
		after := strings.concatenate({now[:at], text, now[cut:]})
		defer delete(after)
		// The marks at the caret show, as in an editor, for some keys. As
		// an editor does, the text with the marks of before has them no
		// more first (`prepare`).
		if r, has := doc.reveal.?; has {
			places, _ := reveal_block(&doc, block_at_offset(&doc, r), nil)
			delete(places)
		}
		reveal: Maybe(int)
		if rand.int_max(2) == 0 {
			reveal = at + len(text)
		}
		p := prepare(&doc, {at, cut, text}, reveal)
		rows_parsed += int(p.row_end > 0)
		commit(&doc, &p)
		discard(&p)
		errors := t.error_count
		expect_document(t, &doc, after, reveal)
		if t.error_count > errors {
			testing.expect(t, false, fmt.tprintf("step %d: %q at %d to %d", step, text, at, cut))
			return
		}
	}
	// A "<" that an edit puts in a row sends each edit below it to a
	// parse of a piece.
	testing.expect(t, rows_parsed > 50, fmt.tprintf("%d edits parsed only their rows", rows_parsed))
}

// HTML that a row before the edited ones opens and does not close (a
// link) is in the cells of the later rows too: an edit of such a row is
// the one of a parse of all of the table.
@(test)
test_an_edit_of_a_row_after_open_html_keeps_it :: proc(t: ^testing.T) {
	source := "| A |\n|---|\n| <a href=\"/t\">first |\n| second |\n\nafter\n"
	doc := parse(source)
	defer destroy(&doc)
	at := strings.index(source, "second") + len("second")
	p := prepare(&doc, {at, at, "x"})
	commit(&doc, &p)
	discard(&p)
	after := strings.concatenate({source[:at], "x", source[at:]})
	defer delete(after)
	expect_document(t, &doc, after)
}

// The map of the row of the caret in a table has, for each offset of the
// row, the address that the map of all of the table has, and each such
// address has the same offset in the two; and it has the marks of the
// row. Also with the marks of a cell shown.
@(test)
test_the_map_of_a_row_is_the_map_of_the_table_there :: proc(t: ^testing.T) {
	state := rand.create(0x7ab1e7)
	context.random_generator = rand.default_random_generator(&state)
	source := rows_table(60)
	doc := parse(source)
	defer destroy(&doc)
	delete(source)
	block := block_at_offset(&doc, strings.index(string(doc.source), "| A |"))
	_, body, ok := table_lines(&doc, block)
	testing.expect(t, ok)
	rows_mapped := 0
	for row in 1 ..< 61 {
		line, has := row_line(&doc, block, body, row)
		testing.expect(t, has)
		end, _ := line_at(doc.source, line)
		for shown in ([]bool{false, true}) {
			if shown {
				// The marks of the middle of the row show, as for a caret
				// there.
				places, _ := reveal_block(&doc, block, (line + end) / 2)
				delete(places)
			}
			full_pairs, row_pairs: [dynamic]Pair
			full := block_map(&doc, block, &full_pairs)
			places, cover := caret_map(&doc, block, line, &row_pairs)
			cells, _ := cell_map(&doc, block, row * 3)
			rows_mapped += int(cover != MAP_ALL)
			testing.expect_value(t, len(cells), len(places))
			for o in line ..= end {
				a := address_for(&doc, full[:], block, o)
				b := address_for(&doc, places[:], block, o)
				testing.expect(t, a == b, fmt.tprintf("row %d, offset %d: %v, not %v", row, o - line, b, a))
				testing.expect(t, map_has_cell(cover, a.cell) && map_has_offset(cover, o))
				one, one_ok := place_of(&doc, full[:], a)
				two, two_ok := place_of(&doc, places[:], a)
				testing.expect(t, one == two && one_ok == two_ok, fmt.tprintf("row %d, %v: %d, not %d", row, a, two, one))
			}
			for pair in row_pairs {
				testing.expect(t, slice.contains(full_pairs[:], pair), fmt.tprintf("row %d: a pair of marks that the table does not have", row))
			}
			for pair in full_pairs {
				if pair.open >= line && pair.open <= end {
					testing.expect(t, slice.contains(row_pairs[:], pair), fmt.tprintf("row %d: a pair of marks of the row is not in its map", row))
				}
			}
			delete(full)
			delete(full_pairs)
			delete(places)
			delete(row_pairs)
			delete(cells)
			if shown {
				places, _ := reveal_block(&doc, block, nil)
				delete(places)
			}
			if t.error_count > 0 {
				return
			}
		}
	}
	testing.expect(t, rows_mapped > 60, fmt.tprintf("%d maps of a row", rows_mapped))
}

// A caret in a row whose cells are empty, after a row with empty cells
// too: the map of the rows has no place there, and the address is the
// one of the map of all of the table (the end of the last cell before).
@(test)
test_the_map_of_empty_rows_is_the_map_of_the_table_there :: proc(t: ^testing.T) {
	for source in ([]string{"| H |\n|---|\n| a |\n|  |\n|  |\n\nafter\n", "| H | I |\n|---|---|\n| a | b |\n|  |  |\n|  |  |\n"}) {
		doc := parse(source)
		defer destroy(&doc)
		block := 0
		_, body, ok := table_lines(&doc, block)
		testing.expect(t, ok)
		full := block_map(&doc, block)
		defer delete(full)
		for o in body ..< len(source) {
			if block_at_offset(&doc, o) != block {
				break
			}
			places, _ := caret_map(&doc, block, o)
			defer delete(places)
			a := address_for(&doc, full[:], block, o)
			b := address_for(&doc, places[:], block, o)
			testing.expect(t, a == b, fmt.tprintf("%q, offset %d: %v, not %v", source, o, b, a))
		}
	}
}

// A table in HTML that a tag before it opened (a link, an alignment):
// an edit of a row is the one of a parse of all of it.
@(test)
test_an_edit_of_a_row_in_open_html_keeps_it :: proc(t: ^testing.T) {
	SOURCES :: []string {
		"<a href=\"/t\">\n\n| A |\n|---|\n| first |\n| second |\n\nafter\n",
		"<div align=\"center\">\n\n| A |\n|---|\n| first |\n| second |\n\n</div>\n",
	}
	for source in SOURCES {
		doc := parse(source)
		defer destroy(&doc)
		at := strings.index(source, "second") + len("second")
		p := prepare(&doc, {at, at, "x"})
		commit(&doc, &p)
		discard(&p)
		after := strings.concatenate({source[:at], "x", source[at:]})
		defer delete(after)
		expect_document(t, &doc, after)
	}
}
