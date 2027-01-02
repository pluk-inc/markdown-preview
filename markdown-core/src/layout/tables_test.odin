package layout

import "../base"
import "../document"
import "../text"
import "base:runtime"
import "core:fmt"
import "core:math"
import "core:math/rand"
import "core:mem"
import "core:os"
import "core:strings"
import "core:testing"

@(private = "file")
Fixture :: struct {
	doc:   document.Document,
	style: base.Style,
	page:  Layout,
}

// `cells`: which tables measure their cells (`Layout.cells`). Each one,
// also one of few cells, where a test says nothing; `.Shaped` is a
// table as it was laid out before it measured its cells with no
// shaping; `.Many` is what a view of the app has.
@(private = "file")
setup :: proc(f: ^Fixture, source: string, width: f32, cells: Cell_Shaping = .Measured, body: cstring = nil) {
	f.doc = document.parse(source)
	f.style = base.Style {
		body_font       = body == nil ? text.font_system(.Regular, 15) : text.font_named(body, 15),
		bold_font       = text.font_system(.Bold, 15),
		heading_font    = text.font_system(.Semibold, 15),
		code_font       = text.font_system(.Mono, 15),
		body_size       = 15,
		line_height     = 1.6,
		page_padding    = 40,
		code_background = {1, 1, 1, 255},
		code_border     = {2, 2, 2, 255},
		rule            = {4, 4, 4, 255},
		selection       = {5, 5, 5, 255},
		find            = {6, 6, 6, 255},
		quote_bar       = {7, 7, 7, 255},
	}
	f.page.cells = cells
	begin(&f.page, &f.doc, f.style, width)
}

@(private = "file")
teardown :: proc(f: ^Fixture) {
	destroy(&f.page)
	document.destroy(&f.doc)
	for font in ([4]base.Font{f.style.body_font, f.style.bold_font, f.style.heading_font, f.style.code_font}) {
		text.font_release(font)
	}
}

@(private = "file")
all_of :: proc(l: ^Layout) {
	lay_out(l, -1e30, 1e30, 0)
}

@(private = "file")
expect_ok :: proc(t: ^testing.T, l: ^Layout, loc := #caller_location) {
	problem := check(l)
	testing.expect(t, problem == "", problem, loc = loc)
}

// How many lines of a layout were never shaped.
@(private = "file")
unshaped_lines :: proc(l: ^Layout) -> (count: int) {
	for part in l.parts {
		for line in part.lines {
			count += int(line.line.unshaped)
		}
	}
	return
}

// Shapes each line of a layout, as a view does that shows it.
@(private = "file")
shape_all :: proc(l: ^Layout) {
	for part, p in l.parts {
		for i in 0 ..< len(part.lines) {
			shaped_line(l, p, i)
		}
	}
}

// True when two layouts of the same source have the same records. The
// place and the width of a line can be `near` apart: a line that was
// never shaped has the width of `text.Widths`, which is the width of
// its shaped text but for its last digits. `heights`: the heights of
// the lines above and below the line that their text stands on are
// compared too (they are the ones of the shaped text).
@(private = "file")
expect_same :: proc(t: ^testing.T, got, want: ^Layout, near: f32, heights: bool, what: string, loc := #caller_location) -> bool {
	fail :: proc(t: ^testing.T, what, problem: string, loc: runtime.Source_Code_Location) -> bool {
		testing.expect(t, false, fmt.tprintf("%s: %s", what, problem), loc = loc)
		return false
	}
	if len(got.parts) != len(want.parts) || abs(got.content_height - want.content_height) > 0.001 {
		return fail(t, what, fmt.tprintf("%d parts and %v high, not %d and %v", len(got.parts), got.content_height, len(want.parts), want.content_height), loc)
	}
	for &a, p in got.parts {
		b := &want.parts[p]
		if len(a.boxes) != len(b.boxes) || len(a.lines) != len(b.lines) || len(a.decor) != len(b.decor) || len(a.paras) != len(b.paras) {
			return fail(t, what, fmt.tprintf("part %d has %d boxes, %d lines, %d decorations, %d texts, not %d, %d, %d, %d", p, len(a.boxes), len(a.lines), len(a.decor), len(a.paras), len(b.boxes), len(b.lines), len(b.decor), len(b.paras)), loc)
		}
		if a.height != b.height || a.complete != b.complete {
			return fail(t, what, fmt.tprintf("part %d is %v high, not %v", p, a.height, b.height), loc)
		}
		for box, i in a.boxes {
			if box != b.boxes[i] {
				return fail(t, what, fmt.tprintf("box %d of part %d is %v, not %v", i, p, box, b.boxes[i]), loc)
			}
		}
		if mem.compare(mem.slice_to_bytes(a.decor), mem.slice_to_bytes(b.decor)) != 0 {
			for d, i in a.decor {
				// Records below a change move by what it made higher
				// (`put_below`): a top that a new layout adds up from the
				// line (the box of inline code, from its baseline) can be
				// one step of an f32 apart from the moved one.
				moved := d
				if abs(moved.y - b.decor[i].y) <= max(abs(moved.y), 1) * 1e-6 {
					moved.y = b.decor[i].y
				}
				// And a record of a cell whose column moved sideways
				// (`columns_move`): its place from the left, the same way,
				// and its width, which a new layout takes from its two
				// edges at their new places.
				if step := max(abs(moved.x), 1) * 1e-6; abs(moved.x - b.decor[i].x) <= step && abs(moved.w - b.decor[i].w) <= step {
					moved.x, moved.w = b.decor[i].x, b.decor[i].w
				}
				if mem.compare_ptrs(&moved, &b.decor[i], size_of(Decor)) != 0 {
					return fail(t, what, fmt.tprintf("decoration %d of part %d is %v, not %v", i, p, d, b.decor[i]), loc)
				}
			}
		}
		for para, i in a.paras {
			other := b.paras[i]
			if para.base != other.base || para.len != other.len || para.look != other.look || para.block != other.block || para.align != other.align || (para.src == nil) != (other.src == nil) {
				return fail(t, what, fmt.tprintf("text %d of part %d is not the same", i, p), loc)
			}
		}
		for line, i in a.lines {
			o := b.lines[i]
			same := line.para == o.para && line.height == o.height && line.top == o.top && line.line.start == o.line.start && line.line.end == o.line.end
			same &&= abs(line.x - o.x) <= near && abs(line.line.width - o.line.width) <= near
			if heights {
				same &&= line.line.ascent == o.line.ascent && line.line.descent == o.line.descent
			}
			if !same {
				para := a.paras[line.para]
				content := para.src != nil ? string(para.src.bytes[para.base + line.line.start:para.base + line.line.end]) : ""
				return fail(t, what, fmt.tprintf("line %d of part %d (%q) is at %v, %v, bytes %d to %d, %v wide, %v and %v high; not at %v, %v, bytes %d to %d, %v wide, %v and %v high", i, p, content, line.x, line.top, line.line.start, line.line.end, line.line.width, line.line.ascent, line.line.descent, o.x, o.top, o.line.start, o.line.end, o.line.width, o.line.ascent, o.line.descent), loc)
			}
		}
	}
	return true
}

// Says if a layout, with all of it laid out, has the records of a new
// layout of a source at a width, laid out in one step.
@(private = "file")
expect_fresh :: proc(t: ^testing.T, l: ^Layout, source: string, width: f32, what: string, loc := #caller_location) {
	what := strings.clone(what)
	defer delete(what)
	fresh: Fixture
	setup(&fresh, source, width)
	defer teardown(&fresh)
	all_of(&fresh.page)
	expect_same(t, l, &fresh.page, 0, true, what, loc)
}

// Lays out a source two times, with the cells of its tables measured
// with no shaping and with each cell shaped, and says if the two have
// the same records: before a line of the first is shaped, and with each
// of its lines shaped. Returns how many of its lines were never shaped.
@(private = "file")
compare_with_shaped :: proc(t: ^testing.T, source: string, width: f32, what: string, body: cstring = nil, loc := #caller_location) -> (unshaped: int) {
	// A layout frees the working memory, which a caller made the name in.
	what := strings.clone(what)
	defer delete(what)
	cheap, shaped: Fixture
	setup(&cheap, source, width, .Measured, body)
	defer teardown(&cheap)
	setup(&shaped, source, width, .Shaped, body)
	defer teardown(&shaped)
	all_of(&cheap.page)
	all_of(&shaped.page)
	expect_ok(t, &cheap.page, loc)
	unshaped = unshaped_lines(&cheap.page)
	testing.expect_value(t, unshaped_lines(&shaped.page), 0, loc = loc)
	// The widths of the columns are the same numbers.
	for part, p in cheap.doc.parts[:len(cheap.doc.parts)] {
		for &b, slot in document.part_blocks(part) {
			if b.kind != .Table || document.table_rows(&b) == 0 {
				continue
			}
			x := list_x(&cheap.page, &b) + f32(b.quote_depth) * cheap.page.m.quote_indent
			got, _ := table_widths(&cheap.page, p, &b, cheap.page.column - x)
			defer delete(got)
			want, _ := table_widths(&shaped.page, p, &shaped.doc.parts[p].blocks[slot], shaped.page.column - x)
			defer delete(want)
			for w, col in got {
				testing.expect(t, w == want[col], fmt.tprintf("%s: column %d of the table in block %d of part %d is %v wide, and %v with each cell shaped", what, col, slot, p, w, want[col]), loc = loc)
			}
		}
	}
	if !expect_same(t, &cheap.page, &shaped.page, 0.001, false, what, loc) {
		return
	}
	shape_all(&cheap.page)
	shape_all(&shaped.page)
	testing.expect_value(t, unshaped_lines(&cheap.page), 0, loc = loc)
	expect_same(t, &cheap.page, &shaped.page, 0.001, true, what, loc)
	return
}

@(private = "file")
VARIED := []string {
	"| a | b |\n|---|---|\n| 1 | 2 |\n",
	"| Name | Value | Note |\n|:--|:-:|--:|\n| alpha | 1 | left, center and right |\n| beta | 22 | a |\n| gamma delta | 333 | the widest cell of its column here |\n",
	"| Head **bold** | `code` head |\n|---|---|\n| plain | **bold** text and *italic* text |\n| `inline code` | ~~struck~~ and [a link](https://example.com) |\n| mixed **bo**ld | AV**AV**AV |\n",
	"| é | 日本語 | 🙂 |\n|---|---|---|\n| über | текст | ✅ |\n| plain | plain too | ❌ |\n| señor jesa | βήτα | 🙂 🙂 |\n",
	"| a | b | c |\n|---|---|---|\n|  |  |  |\n| x |  | z |\n|  | y |  |\n",
	"| Time | Ratio |\n|---|---|\n| 12:30 | 4:3 |\n| 10:45 | V:V |\n| 7:17 | 16:9 |\n",
	"| Picture | Text |\n|---|---|\n| ![alt](missing.png) | words |\n| more | ![two](other.png) and text |\n",
	"- item\n\n  | in | a list |\n  |---|---|\n  | 1 | 2 |\n\n> | in | a quote |\n> |---|---|\n> | 3 | 4 |\n",
	"| Long |\n|---|\n| The quick brown fox jumps over the lazy dog, and then it does it again and again, until the line is much longer than each page that this test lays it out for (with brackets), marks; and \"quotes\". |\n| a-hyphenated-word and/or a/path that the text system breaks at other places than spaces, for sure, when it is long enough to need them |\n| Supercalifragilisticexpialidocious_and_more_letters_with_no_space_in_them_at_all_0123456789 |\n",
	"| Math | Text |\n|---|---|\n| $x^2$ | a formula |\n| none | $a+b$ and words |\n",
	"| a  b | c |\n|---|---|\n| trailing&#32; | &nbsp;x |\n| tab&#9;tab | line<br>break |\n",
}

// The widths of the columns, the lines, and the decorations of a table
// whose cells are measured with no shaping are the ones of a table with
// each cell shaped: for cells with styles, text that is not ASCII, empty
// cells, pictures, formulas, alignments, and text that wraps.
@(test)
test_a_table_with_no_shaping_has_the_records_of_one_with_each_cell_shaped :: proc(t: ^testing.T) {
	unshaped := 0
	for source, i in VARIED {
		for width in ([]f32{900, 480, 260}) {
			unshaped += compare_with_shaped(t, source, width, fmt.tprintf("table %d at %v", i, width))
		}
	}
	// Most of these cells are plain text.
	testing.expect(t, unshaped > 100, fmt.tprintf("%d lines with no shaping", unshaped))
}

// A table of random cells: words, with styles, signs, text that is not
// ASCII, and empty cells. The caller owns the result (not working
// memory: a layout frees that).
@(private = "file")
random_table :: proc(rows, columns: int) -> string {
	WORDS := []string{"a", "to", "Table", "AVATAR", "Wave", "Type", "office", "fjord", "width", "12", "3.5", "1,000", "10:45", "(yes)", "no.", "what?", "well-known", "a/b", "50%", "x_y", "über", "текст", "🙂", "✅", "日本"}
	b := strings.builder_make()
	for row in 0 ..< rows + 1 {
		if row == 1 {
			for col in 0 ..< columns {
				marks := [4]string{"|---", "|:--", "|:-:", "|--:"}
				strings.write_string(&b, marks[(col + rows) % 4])
			}
			strings.write_string(&b, "|\n")
		}
		for _ in 0 ..< columns {
			strings.write_string(&b, "| ")
			for word in 0 ..< rand.int_max(5) {
				if word > 0 {
					strings.write_byte(&b, ' ')
				}
				text := WORDS[rand.int_max(len(WORDS))]
				switch rand.int_max(14) {
				case 0:
					fmt.sbprintf(&b, "**%s**", text)
				case 1:
					fmt.sbprintf(&b, "*%s*", text)
				case 2:
					fmt.sbprintf(&b, "`%s`", text)
				case 3:
					fmt.sbprintf(&b, "[%s](https://example.com)", text)
				case 4:
					fmt.sbprintf(&b, "~~%s~~", text)
				case:
					strings.write_string(&b, text)
				}
			}
			strings.write_byte(&b, ' ')
		}
		strings.write_string(&b, "|\n")
	}
	return strings.to_string(b)
}

@(test)
test_random_tables_with_no_shaping_have_the_records_of_shaped_ones :: proc(t: ^testing.T) {
	state := rand.create(0x7ab1e)
	context.random_generator = rand.default_random_generator(&state)
	unshaped := 0
	for round in 0 ..< 24 {
		source := random_table(4 + rand.int_max(40), 1 + rand.int_max(7))
		defer delete(source)
		width := f32(240 + rand.int_max(900))
		unshaped += compare_with_shaped(t, source, width, fmt.tprintf("random table %d at %v", round, width))
	}
	testing.expect(t, unshaped > 500, fmt.tprintf("%d lines with no shaping", unshaped))
}

// The documents of the benchmark: the short one, which is in the
// repository, and the ones that `bench/corpus.py` makes, when they are
// made. Read when the test runs: the build of the core has no folder
// `bench` beside its copy of the source.
@(test)
test_the_tables_of_the_benchmark_documents_have_the_records_of_shaped_ones :: proc(t: ^testing.T) {
	short, short_err := os.read_entire_file_from_path(fmt.tprintf("%s/../../bench/short.md", #directory), context.allocator)
	defer delete(short)
	testing.expect(t, short_err == nil, "bench/short.md is not there")
	compare_with_shaped(t, string(short), 900, "short")
	compare_with_shaped(t, string(short), 420, "short, narrow")
	for name in ([]string{"table", "real", "notes", "table-mixed"}) {
		// The number is `VERSION` of `corpus.py`.
		path := fmt.aprintf("%s/../../build/bench/corpus/%s-v3.md", #directory, name)
		defer delete(path)
		data, err := os.read_entire_file_from_path(path, context.allocator)
		if err != nil {
			continue
		}
		defer delete(data)
		for width in ([]f32{900, 520}) {
			compare_with_shaped(t, string(data), width, fmt.tprintf("%s at %v", name, width))
		}
	}
}

// A font that shapes a letter by the letters around it is not as wide
// as the sum of its letters: its cells are found (`text.widths_distrust`)
// and shaped.
@(test)
test_a_font_of_hand_writing_gives_the_table_of_shaped_cells :: proc(t: ^testing.T) {
	state := rand.create(3)
	context.random_generator = rand.default_random_generator(&state)
	for round in 0 ..< 4 {
		source := random_table(30, 3)
		defer delete(source)
		compare_with_shaped(t, source, 900, fmt.tprintf("hand writing %d", round), "Zapfino")
	}
}

// A table of many rows with plain cells: "row 17", a number, and some
// words in the last column, more in each `long` row. The caller owns
// the result.
@(private = "file")
rows_source :: proc(rows: int, long := 0) -> string {
	b := strings.builder_make()
	strings.write_string(&b, "# Title\n\n| Name | Count | Words |\n|---|--:|:-:|\n")
	for row in 0 ..< rows {
		fmt.sbprintf(&b, "| row %d | %d | some words", row, row * 37 % 1000)
		if long > 0 && row % long == 0 {
			strings.write_string(&b, " and then many more of them so that this cell is wider than each other one and has two lines or more on a narrow page")
		}
		strings.write_string(&b, " |\n")
	}
	strings.write_string(&b, "\nAfter the table.\n")
	return strings.to_string(b)
}

// The address of the first byte of a cell of the table of `rows_source`.
@(private = "file")
cell_at :: proc(row, col: int) -> document.Address {
	return {block = 1, cell = (row + 1) * 3 + col}
}

// A table that is laid out in steps, down to the view only, has the
// records of the same table laid out in one step.
@(test)
test_a_table_laid_out_in_steps_is_the_table_of_one_step :: proc(t: ^testing.T) {
	for width in ([]f32{900, 420}) {
		source := rows_source(700, 7)
		defer delete(source)
		whole, parts: Fixture
		setup(&whole, source, width)
		defer teardown(&whole)
		setup(&parts, source, width)
		defer teardown(&parts)
		all_of(&whole.page)
		steps := 0
		for until: f64 = 300; !done(&parts.page); until += 700 {
			lay_out(&parts.page, -1e30, until, 0)
			expect_ok(t, &parts.page)
			steps += 1
			part := &parts.page.parts[0]
			if part.complete {
				continue
			}
			// The table is in progress: it has the rows down to the step,
			// its lines around them are that high, and the rest of its
			// height is estimated.
			testing.expect(t, part.in_block && part.table.columns != nil)
			box := part.boxes[len(part.boxes) - 1]
			testing.expect(t, f64(box.bottom) >= until - 100 && f64(box.bottom) < until + 400)
			right := part.decor[box.decor_first + table_frame_count(&parts.doc.parts[0].blocks[len(part.boxes) - 1]) - 1]
			testing.expect_value(t, right.y, box.top)
			testing.expect_value(t, right.h, box.bottom - box.top)
			testing.expect(t, abs(parts.page.content_height - whole.page.content_height) < 0.25 * whole.page.content_height, fmt.tprintf("%v high with an estimate, %v at the end", parts.page.content_height, whole.page.content_height))
		}
		testing.expect(t, steps > 20)
		testing.expect(t, parts.page.parts[0].table.columns == nil)
		// The same numbers, also of the lines that were never shaped.
		expect_same(t, &parts.page, &whole.page, 0, true, fmt.tprintf("steps at %v", width))
		// A table with no cell of two lines has its real height from the
		// first step on.
		if width == 900 {
			plain := rows_source(700)
			defer delete(plain)
			fresh: Fixture
			setup(&fresh, plain, width)
			defer teardown(&fresh)
			before := fresh.page.content_height
			lay_out(&fresh.page, 0, 600, 0)
			first := fresh.page.content_height
			all_of(&fresh.page)
			testing.expect(t, abs(first - fresh.page.content_height) < 0.01, fmt.tprintf("%v after the first step, %v at the end", first, fresh.page.content_height))
			testing.expect(t, abs(before - fresh.page.content_height) < 40)
		}
	}
}

// The first view of a table of many rows shapes the cells for the widths
// of its columns only, and has the records of the rows that show.
@(test)
test_a_table_of_many_rows_is_laid_out_down_to_the_view_only :: proc(t: ^testing.T) {
	f: Fixture
	source := rows_source(30000)
	defer delete(source)
	setup(&f, source, 900)
	defer teardown(&f)
	lay_out(&f.page, 0, 800, 0)
	expect_ok(t, &f.page)
	part := &f.page.parts[0]
	testing.expect(t, !part.complete && part.in_block)
	testing.expect(t, len(part.lines) > 30 && len(part.lines) < 200, fmt.tprintf("%d lines", len(part.lines)))
	// Shaped are only cells that were shaped for the widths of the
	// columns, when they are in the first rows: four of a column at most.
	before := 0
	for para in part.paras[1:] {
		before += int(para.handle != nil)
	}
	testing.expect(t, before <= 3 * TABLE_CHECKED, fmt.tprintf("%d shaped texts", before))
	testing.expect(t, unshaped_lines(&f.page) > 30)
	// A view shapes the lines that it shows, and no other.
	cache: text.Glyph_Cache
	defer text.cache_destroy(&cache)
	text.cache_set_scale(&cache, 2)
	rects, glyphs: [dynamic]base.Quad
	defer delete(rects)
	defer delete(glyphs)
	buffer: text.Glyph_Buffer
	defer text.glyph_buffer_destroy(&buffer)
	display(&f.page, &cache, 200, 400, 0, &rects, &glyphs, &buffer)
	shaped := 0
	for para in part.paras {
		shaped += int(para.handle != nil)
	}
	testing.expect(t, shaped > 5 && shaped < 40 + before, fmt.tprintf("%d shaped texts", shaped))
	testing.expect(t, len(glyphs) > 50)
	expect_ok(t, &f.page)
}

// A table of few cells is laid out as each table was before: each cell
// is shaped, and the layout makes the widths of no font. A table of
// many cells measures its cells.
@(test)
test_only_a_table_of_many_cells_measures_its_cells :: proc(t: ^testing.T) {
	small := rows_source(TABLE_FEW / 3 - 2)
	defer delete(small)
	large := rows_source(TABLE_FEW / 3)
	defer delete(large)
	f: Fixture
	// As a view of the app has it.
	setup(&f, small, 900, .Many)
	defer teardown(&f)
	all_of(&f.page)
	testing.expect_value(t, unshaped_lines(&f.page), 0)
	testing.expect_value(t, len(f.page.widths), 0)
	g: Fixture
	setup(&g, large, 900, .Many)
	defer teardown(&g)
	all_of(&g.page)
	testing.expect(t, unshaped_lines(&g.page) > TABLE_FEW - 20)
	testing.expect_value(t, len(g.page.widths), 2)
}

// A cell that has no width with no shaping (text from right to left)
// is shaped for the width of its column. When it is one line, its row
// needs no second shaping, also in a step after the one that made the
// widths: the part keeps the widths of such cells
// (`Table_Progress.shaped`). The table is the one of one step.
@(test)
test_a_later_step_shapes_no_cell_that_was_shaped_for_its_width :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "| Name | Word | מספר |\n|---|:-:|--:|\n")
	for row in 0 ..< 700 {
		fmt.sbprintf(&b, "| row %d | עברית %d | عربي %d |\n", row, row, row * 37 % 1000)
	}
	source := strings.to_string(b)
	f: Fixture
	setup(&f, source, 900)
	defer teardown(&f)
	lay_out(&f.page, 0, 600, 0)
	part := &f.page.parts[0]
	testing.expect(t, part.in_block)
	// Two cells of each row and one of the header, in the order of the
	// table, and the widest cells of the first rows that were shaped.
	testing.expect(t, len(part.table.shaped) >= 1401 && len(part.table.shaped) <= 1401 + 3 * TABLE_CHECKED)
	for cell, i in part.table.shaped[1:] {
		testing.expect(t, cell.cell > part.table.shaped[i].cell)
	}
	first := len(part.paras)
	testing.expect(t, first < 100)
	// Some views down: the rows there are new, and no text of them is
	// shaped.
	lay_out(&f.page, 0, 9000, 0)
	expect_ok(t, &f.page)
	part = &f.page.parts[0]
	testing.expect(t, part.in_block && len(part.paras) > 600)
	for para in part.paras[first:] {
		testing.expect(t, para.handle == nil)
	}
	for line in part.lines[first:] {
		testing.expect(t, line.line.unshaped)
	}
	all_of(&f.page)
	testing.expect(t, f.page.parts[0].table.shaped == nil)
	expect_fresh(t, &f.page, source, 900, "steps of a table from right to left")
	// And shaped, the lines are the ones of a table with each cell shaped.
	compare_with_shaped(t, source, 900, "a table from right to left")
}

// A table as a real document has it: words with a ":" ("12:30", "To:"),
// which the font of the system gives another glyph beside digits and
// capital letters, marks, a "-" in a word, bold rows, rows with code,
// rows that start with Cyrillic words, and empty cells. The caller owns
// the result. `bench/corpus.py` has such a table too (`table_mixed`),
// for the benchmark and for
// `test_the_tables_of_the_benchmark_documents_have_the_records_of_shaped_ones`;
// this one is for the tests that need a source of their own size.
@(private = "file")
mixed_source :: proc(rows: int) -> string {
	WORDS := []string{"alpha", "beta", "gamma", "delta", "value", "total", "Query", "Wide", "AVA", "WAVE", "office", "fi", "12:30", "To:", "(note)", "file-name.md", "cost,", "done."}
	b := strings.builder_make()
	strings.write_string(&b, "| Id | Name | Left | Center | Right | Notes |\n| --- | --- | :--- | :---: | ---: | --- |\n")
	words :: proc(b: ^strings.Builder, list: []string, count: int) {
		for word in 0 ..< count {
			if word > 0 {
				strings.write_byte(b, ' ')
			}
			strings.write_string(b, list[rand.int_max(len(list))])
		}
	}
	for row in 0 ..< rows {
		fmt.sbprintf(&b, "| %d |", row)
		for _ in 0 ..< 4 {
			strings.write_byte(&b, ' ')
			words(&b, WORDS, 1 + rand.int_max(3))
			strings.write_string(&b, " |")
		}
		strings.write_byte(&b, ' ')
		switch {
		case row % 17 == 0:
		case row % 7 == 0:
			strings.write_string(&b, "**")
			words(&b, WORDS, 2 + rand.int_max(2))
			strings.write_string(&b, "**")
		case row % 11 == 0:
			strings.write_byte(&b, '`')
			words(&b, WORDS, 3 + rand.int_max(6))
			strings.write_byte(&b, '`')
		case row % 13 == 0:
			strings.write_string(&b, "Привет мир ")
			words(&b, WORDS, 2 + rand.int_max(5))
		case:
			words(&b, WORDS, 2 + rand.int_max(14))
		}
		strings.write_string(&b, " |\n")
	}
	return strings.to_string(b)
}

@(private = "file")
joins_fi :: proc(font: base.Font) -> bool {
	para := text.paragraph_create("fi", {{start = 0, end = 2, font = font}})
	defer text.paragraph_destroy(para)
	line, _ := text.paragraph_next_line(para, 0, 1000)
	defer text.line_destroy(line)
	glyphs: text.Glyph_Buffer
	defer text.glyph_buffer_destroy(&glyphs)
	text.line_glyphs(line, &glyphs)
	return len(glyphs.glyphs) == 1
}

// The first view of such a table shapes a number of texts that does not
// grow with its rows: each word with no sum one time, the widest cells
// of each column, and the cells with a decoration that show. And with
// all of it laid out, only the cells that must be shaped are: the ones
// with code, and the ones of two lines whose line breaks are not known.
@(test)
test_a_table_of_real_cells_shapes_its_words_one_time :: proc(t: ^testing.T) {
	state := rand.create(0x7ea1)
	context.random_generator = rand.default_random_generator(&state)
	source := mixed_source(3000)
	defer delete(source)
	f: Fixture
	setup(&f, source, 900, .Many)
	defer teardown(&f)
	lay_out(&f.page, 0, 800, 0)
	expect_ok(t, &f.page)
	part := &f.page.parts[0]
	testing.expect(t, part.in_block)
	// No cell was shaped for the width of its column but the widest
	// ones of the first rows: each other cell has a width from its
	// words.
	testing.expect(t, len(part.table.shaped) <= 6 * TABLE_CHECKED, fmt.tprintf("%d cells shaped for their widths", len(part.table.shaped)))
	shaped := 0
	for para in part.paras {
		shaped += int(para.handle != nil)
	}
	testing.expect(t, shaped < 60, fmt.tprintf("%d shaped texts after the first view", shaped))
	// The words with no sum: the two Cyrillic words. "12:30" and "To:"
	// are sums. In a font that joins "fi" in one glyph, "fi", "office",
	// and "file-name.md" are none, in the regular and the bold font.
	regular_joins, bold_joins := joins_fi(f.style.body_font), joins_fi(f.style.bold_font)
	joined := regular_joins || bold_joins
	kept := 0
	for widths in f.page.widths {
		kept += len(widths.words)
	}
	testing.expect_value(t, kept, 2 + (regular_joins ? 3 : 0) + (bold_joins ? 3 : 0))
	all_of(&f.page)
	expect_ok(t, &f.page)
	decorated := 0
	shaped = 0
	for para in f.page.parts[0].paras {
		shaped += int(para.handle != nil)
		if para.src != nil {
			for span in para.src.spans {
				if span_decorated(span) {
					decorated += 1
					break
				}
			}
		}
	}
	// The rows with code (one in eleven, less the ones that are bold or
	// empty), and the cells of two lines with Cyrillic words.
	testing.expect(t, decorated > 150 && shaped < decorated + (joined ? 600 : 400), fmt.tprintf("%d shaped texts with all rows laid out, %d with a decoration", shaped, decorated))
	// The same words are there after a new width: no word is shaped
	// again.
	begin(&f.page, &f.doc, f.style, 700)
	lay_out(&f.page, 0, 800, 0)
	again := 0
	for widths in f.page.widths {
		again += len(widths.words)
	}
	testing.expect_value(t, again, kept)
}

// The property, with a count of the texts that the text system shapes
// (`text.shaped_texts`): a table of two times the rows, with the same
// cells, shapes the same number of texts for its first view.
@(test)
test_the_first_view_of_a_table_shapes_as_many_texts_for_two_times_the_rows :: proc(t: ^testing.T) {
	state := rand.create(0x7ea3)
	context.random_generator = rand.default_random_generator(&state)
	once := mixed_source(1500)
	defer delete(once)
	// The same rows two times, after the two lines of the header.
	header := strings.index(once, "\n") + 1
	header += strings.index(once[header:], "\n") + 1
	twice := strings.concatenate({once, once[header:]})
	defer delete(twice)
	counts: [2]int
	for source, n in ([2]string{once, twice}) {
		f: Fixture
		setup(&f, source, 900, .Many)
		defer teardown(&f)
		before := text.shaped_texts
		lay_out(&f.page, 0, 800, 0)
		counts[n] = text.shaped_texts - before
		testing.expect(t, f.page.parts[0].in_block)
	}
	testing.expect_value(t, counts[1], counts[0])
	// The pairs of the characters of the cells, some hundred, and not
	// the 9,000 or 18,000 cells.
	testing.expect(t, counts[0] > 50 && counts[0] < 1500, fmt.tprintf("%d shaped texts", counts[0]))
}

// A column with another time in each row, as a table of a log has it:
// the ":" is a number between each two digits, so the times are sums,
// and no time is a word that the font keeps.
@(test)
test_a_column_of_times_that_all_differ_is_not_shaped :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "| Time | Level | Message |\n|---|---|---|\n")
	for row in 0 ..< 6000 {
		fmt.sbprintf(&b, "| 2026-12-05 %02d:%02d:%02d | INFO | request %d done |\n", row / 3600 % 24, row / 60 % 60, row % 60, row)
	}
	source := strings.to_string(b)
	f: Fixture
	setup(&f, source, 900, .Many)
	defer teardown(&f)
	before := text.shaped_texts
	lay_out(&f.page, 0, 800, 0)
	first := text.shaped_texts - before
	// The pairs and the places of the ":" between two digits, one time.
	testing.expect(t, first < 700, fmt.tprintf("%d shaped texts for the first view", first))
	for widths in f.page.widths {
		testing.expect_value(t, len(widths.words), 0)
	}
	testing.expect(t, len(f.page.parts[0].table.shaped) <= 3 * TABLE_CHECKED)
	// To its end: no cell is shaped (the table is not too wide here).
	before = text.shaped_texts
	all_of(&f.page)
	testing.expect(t, text.shaped_texts - before < 20, fmt.tprintf("%d shaped texts to the end", text.shaped_texts - before))
	// A new width: nothing is new.
	begin(&f.page, &f.doc, f.style, 800)
	before = text.shaped_texts
	lay_out(&f.page, 0, 800, 0)
	testing.expect(t, text.shaped_texts - before < 3 * TABLE_CHECKED + 20, fmt.tprintf("%d shaped texts at a new width", text.shaped_texts - before))
	compare_with_shaped(t, source[:20000], 900, "times")
}

// More words with no sum than a font keeps: the list of the font starts
// again, and the table has the records of the one with each cell
// shaped.
@(test)
test_a_table_with_more_words_than_a_font_keeps :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "| Name | Wort |\n|---|---|\n")
	for row in 0 ..< 33300 {
		fmt.sbprintf(&b, "| n%d | é%d über |\n", row, row)
	}
	compare_with_shaped(t, strings.to_string(b), 900, "more words than a font keeps")
}

// The lines of the first cells of two lines or more are compared with
// the lines of their shaped text when a table is laid out, and they are
// the same. A layout that found other lines shapes each such cell.
@(test)
test_the_lines_with_no_shaping_are_checked_when_a_table_is_laid_out :: proc(t: ^testing.T) {
	state := rand.create(0x7ea4)
	context.random_generator = rand.default_random_generator(&state)
	source := mixed_source(600)
	defer delete(source)
	// How many texts with no shaped text have two lines or more.
	wrapped :: proc(l: ^Layout) -> (count: int) {
		part := &l.parts[0]
		for line, i in part.lines {
			count += int(i > 0 && part.lines[i - 1].para == line.para && part.paras[line.para].handle == nil && line.line.unshaped)
		}
		return
	}
	f: Fixture
	setup(&f, source, 600)
	defer teardown(&f)
	// Only the cells of the columns that are wider than
	// `TABLE_COLUMN_MOST` wrap: the table scrolls sideways.
	lay_out(&f.page, 0, 3000, 0)
	testing.expect_value(t, f.page.parts[0].table.wraps, TABLE_WRAPS_CHECKED)
	all_of(&f.page)
	testing.expect(t, !f.page.breaks_shaped)
	testing.expect(t, wrapped(&f.page) > (joins_fi(f.style.body_font) ? 75 : 150), fmt.tprintf("%d lines", wrapped(&f.page)))
	// As after a difference: no cell of two lines has lines with no
	// shaping, and the table is the one with each cell shaped.
	f.page.breaks_shaped = true
	begin(&f.page, &f.doc, f.style, 600)
	all_of(&f.page)
	expect_ok(t, &f.page)
	testing.expect_value(t, wrapped(&f.page), 0)
	reference: Fixture
	setup(&reference, source, 600, .Shaped)
	defer teardown(&reference)
	all_of(&reference.page)
	shape_all(&f.page)
	shape_all(&reference.page)
	expect_same(t, &f.page, &reference.page, 0.001, true, "lines that are shaped")
}

// And it has the records of the table with each cell shaped.
@(test)
test_a_table_of_real_cells_has_the_records_of_a_shaped_one :: proc(t: ^testing.T) {
	state := rand.create(0x7ea2)
	context.random_generator = rand.default_random_generator(&state)
	source := mixed_source(400)
	defer delete(source)
	unshaped := 0
	for width in ([]f32{1400, 900, 520}) {
		unshaped += compare_with_shaped(t, source, width, "real cells")
	}
	testing.expect(t, unshaped > 6000, fmt.tprintf("%d lines with no shaping", unshaped))
}

// One cell of very much text: the table is laid out, and the cell is
// shaped (its lines are not made with no shaping).
@(test)
test_a_cell_of_very_much_text :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "| a | b |\n|---|---|\n| x | ")
	for i in 0 ..< 4000 {
		fmt.sbprintf(&b, "word%d ", i)
	}
	strings.write_string(&b, "|\n| y | z |\n")
	f: Fixture
	setup(&f, strings.to_string(b), 600)
	defer teardown(&f)
	all_of(&f.page)
	expect_ok(t, &f.page)
	part := &f.page.parts[0]
	testing.expect(t, part.complete)
	testing.expect(t, len(part.lines) > 100)
	// Its lines are of shaped text: all but the five of the short cells.
	testing.expect_value(t, unshaped_lines(&f.page), 5)
	// Cells near the size from which a cell is shaped (`TABLE_CELL_MOST`),
	// on the two sides of it.
	for words in ([]int{300, 520, 560, 900}) {
		long := strings.builder_make()
		defer strings.builder_destroy(&long)
		strings.write_string(&long, "| a | b |\n|---|---|\n| x | ")
		for i in 0 ..< words {
			fmt.sbprintf(&long, "AVATAR%d ", i)
		}
		strings.write_string(&long, "|\n| y | z |\n")
		compare_with_shaped(t, strings.to_string(long), 700, fmt.tprintf("a cell of %d words", words))
	}
}

// A caret in a row that has no records yet has no place; the layout of
// its block gives it the place that it has in a table laid out in one
// step. A click, the selection, and Find in rows that got their records
// later are as in that table.
@(test)
test_a_caret_a_click_the_selection_and_find_in_rows_laid_out_later :: proc(t: ^testing.T) {
	source := rows_source(900, 9)
	defer delete(source)
	whole, f: Fixture
	setup(&whole, source, 480)
	defer teardown(&whole)
	setup(&f, source, 480)
	defer teardown(&f)
	all_of(&whole.page)
	lay_out(&f.page, 0, 600, 0)
	testing.expect(t, !f.page.parts[0].complete)

	// A caret in a row that shows has its place, and one far below has
	// none until its block is laid out.
	near, far := cell_at(3, 2), cell_at(800, 2)
	far.byte = 4
	x, y, height, placed := caret_y(&f.page, near, false)
	want_x, want_y, want_height, _ := caret_y(&whole.page, near, false)
	testing.expect(t, placed)
	testing.expect(t, abs(x - want_x) < 0.001 && y == want_y && height == want_height)
	_, _, _, placed = caret_y(&f.page, far, false)
	testing.expect(t, !placed)
	_, has_place := place_y(&f.page, {at = far})
	testing.expect(t, !has_place)

	// The matches of Find are of the document: they need no layout. The
	// selection too, and the text that a copy takes.
	matches: [dynamic]document.Match
	defer delete(matches)
	document.find_all(&f.doc, document.find_needle(transmute([]u8)string("row 6"), context.temp_allocator), false, &matches)
	testing.expect_value(t, len(matches), 111)
	// From a cell to a cell of one table: the cells of the column.
	selection := document.Selection{active = true, anchor = cell_at(700, 0), focus = cell_at(702, 0)}
	copied: [dynamic]u8
	defer delete(copied)
	document.selection_text(&f.doc, selection, &copied)
	testing.expect_value(t, string(copied[:]), "row 700\nrow 701\nrow 702\n")

	// A view far down the table: the rows above it get their records
	// too, and the rows there are where the table of one step has them.
	y0 := f64(whole.page.parts[0].boxes[1].top) + 0.7 * f64(whole.page.parts[0].boxes[1].bottom - whole.page.parts[0].boxes[1].top)
	testing.expect(t, !laid_out(&f.page, y0, y0 + 600))
	lay_out(&f.page, y0, y0 + 600, y0)
	expect_ok(t, &f.page)
	testing.expect(t, laid_out(&f.page, y0, y0 + 600))
	testing.expect(t, !f.page.parts[0].complete)
	quads, want_quads: [dynamic]base.Quad
	defer delete(quads)
	defer delete(want_quads)
	same_quads :: proc(t: ^testing.T, got, want: []base.Quad, loc := #caller_location) {
		testing.expect(t, len(got) > 0, "no quads", loc = loc)
		testing.expect_value(t, len(got), len(want), loc = loc)
		for quad, i in got[:min(len(got), len(want))] {
			testing.expect(t, quad.pos == want[i].pos && quad.size == want[i].size && quad.color == want[i].color, fmt.tprintf("quad %d is %v, not %v", i, quad, want[i]), loc = loc)
		}
	}
	selection_quads(&f.page, document.select_all(&f.doc), y0, y0 + 600, 2, 0, &quads)
	selection_quads(&whole.page, document.select_all(&whole.doc), y0, y0 + 600, 2, 0, &want_quads)
	// All of the table is its cells: one box, which goes down to the
	// last row that is laid out.
	testing.expect_value(t, len(quads), 2)
	testing.expect_value(t, len(want_quads), 2)
	for quad, i in quads[:min(len(quads), len(want_quads))] {
		testing.expect(t, quad.pos == want_quads[i].pos && quad.size.x == want_quads[i].size.x && quad.size.y > 600)
	}
	clear(&quads)
	clear(&want_quads)
	find_quads(&f.page, matches[:], 3, y0, y0 + 600, 2, 0, &quads)
	find_quads(&whole.page, matches[:], 3, y0, y0 + 600, 2, 0, &want_quads)
	same_quads(t, quads[:], want_quads[:])
	// A click in those rows.
	for dy in ([]f64{10, 133, 300, 590}) {
		for click_x in ([]f32{60, 200, 330, 470}) {
			at, upstream, hit := caret_hit(&f.page, click_x, y0 + dy)
			want, want_upstream, want_hit := caret_hit(&whole.page, click_x, y0 + dy)
			testing.expect(t, hit && want_hit)
			testing.expect(t, at == want && upstream == want_upstream, fmt.tprintf("a click at %v, %v is at %v, not %v", click_x, y0 + dy, at, want))
			testing.expect_value(t, text_at(&f.page, click_x, y0 + dy), text_at(&whole.page, click_x, y0 + dy))
		}
	}

	// The caret far below: its block is laid out to its end for it.
	testing.expect(t, lay_out_block(&f.page, far.block))
	expect_ok(t, &f.page)
	x, y, height, placed = caret_y(&f.page, far, false)
	want_x, want_y, want_height, _ = caret_y(&whole.page, far, false)
	testing.expect(t, placed)
	testing.expect(t, abs(x - want_x) < 0.001 && y == want_y && height == want_height, fmt.tprintf("the caret is at %v, %v, not %v, %v", x, y, want_x, want_y))
	// The caret goes up and down the rows.
	next, _, moved := caret_line_step(&f.page, far, false, x, true)
	want_next, _, _ := caret_line_step(&whole.page, far, false, want_x, true)
	testing.expect(t, moved && next == want_next)
	all_of(&f.page)
	shape_all(&f.page)
	shape_all(&whole.page)
	expect_same(t, &f.page, &whole.page, 0.001, true, "after the caret")
}

// A new width for a table in progress: the place of the reader is kept,
// the table is the one of a new layout at that width, and the widths of
// its fonts with no shaping are the ones of before.
@(test)
test_a_new_width_for_a_table_of_many_rows :: proc(t: ^testing.T) {
	source := rows_source(600, 5)
	defer delete(source)
	f: Fixture
	setup(&f, source, 900)
	defer teardown(&f)
	lay_out(&f.page, 0, 800, 0)
	// The reader is some views down the table.
	lay_out(&f.page, 2000, 2800, 2000)
	testing.expect(t, !f.page.parts[0].complete)
	kept := take_place(&f.page, 2000)
	testing.expect(t, kept.known && kept.place.block == 1)
	fonts := len(f.page.widths)
	testing.expect(t, fonts >= 2)
	regular := f.page.widths[0]
	for width in ([]f32{420, 700, 300, 900}) {
		begin(&f.page, &f.doc, f.style, width)
		expect_ok(t, &f.page)
		restore_place(&f.page, kept)
		lay_out(&f.page, 2000, 2800, 2000)
		expect_ok(t, &f.page)
		// The same text is at the height that the reader was at.
		now := take_place(&f.page, 2000)
		testing.expect(t, now.known && now.place.at == kept.place.at, fmt.tprintf("at %v: the place is %v, not %v", width, now.place.at, kept.place.at))
		testing.expect_value(t, len(f.page.widths), fonts)
		testing.expect(t, f.page.widths[0] == regular)
		all_of(&f.page)
		// The top of the page moved for the place: the records count
		// from the tops of their parts.
		f.page.origin = 0
		sum_tops(&f.page)
		expect_fresh(t, &f.page, source, width, "a new width")
	}
}

// An edit in a cell near the end of a table, with the table in progress
// and with all of it laid out: the table after it is the one of a new
// layout of the new source.
@(test)
test_an_edit_in_a_cell_near_the_end_of_a_table :: proc(t: ^testing.T) {
	EDITS := []struct {
		find, text: string,
	} {
		// A character more, as a key gives it.
		{"| row 590 |", "| row 590x |"},
		// A cell that is the widest of its column now.
		{"| row 591 |", "| row 591 with some words more than each other row |"},
		// And narrow again, with a style.
		{"| row 591 with some words more than each other row |", "| **row** 591 |"},
		// Text that is not ASCII, and a cell with nothing.
		{"| row 592 |", "| über 592 |"},
		{"| row 593 |", "|  |"},
		// A row more, and a row less.
		{"| row 594 |", "| new | 1 | row |\n| row 594 |"},
		{"| new | 1 | row |\n", ""},
	}
	for complete in ([]bool{false, true}) {
		source := rows_source(600, 11)
		defer delete(source)
		f: Fixture
		setup(&f, source, 520)
		defer teardown(&f)
		lay_out(&f.page, 0, 700, 0)
		if complete {
			all_of(&f.page)
		}
		for edit, i in EDITS {
			now, replaced := strings.replace(string(f.doc.source), edit.find, edit.text, 1)
			defer delete(now)
			testing.expect(t, replaced, edit.find)
			change := document.apply(&f.doc, document.edit_between(f.doc.source, now))
			apply_change(&f.page, change)
			expect_ok(t, &f.page)
			// A view at the rows of the edit, as the caret there needs it.
			if !complete {
				lay_out(&f.page, 0, 700, 0)
				expect_ok(t, &f.page)
				testing.expect(t, lay_out_block(&f.page, 1) || f.page.parts[0].complete)
				_, _, _, placed := caret_y(&f.page, cell_at(590, 0), false)
				testing.expect(t, placed)
			}
			all_of(&f.page)
			expect_ok(t, &f.page)
			expect_fresh(t, &f.page, string(f.doc.source), 520, EDITS[i].text)
		}
	}
}

// An edit above a table in progress, in its part: the table keeps its
// rows and the widths of its columns, and goes on.
@(test)
test_a_table_in_progress_goes_on_after_an_edit_above_it :: proc(t: ^testing.T) {
	source := rows_source(500)
	defer delete(source)
	f: Fixture
	setup(&f, source, 700)
	defer teardown(&f)
	lay_out(&f.page, 0, 900, 0)
	part := &f.page.parts[0]
	testing.expect(t, part.in_block && part.table.columns != nil)
	rows, columns := part.next, raw_data(part.table.columns)
	now, _ := strings.replace(source, "# Title", "# Title with more words", 1)
	defer delete(now)
	apply_change(&f.page, document.apply(&f.doc, document.edit_between(f.doc.source, now)))
	expect_ok(t, &f.page)
	part = &f.page.parts[0]
	testing.expect(t, part.in_block)
	testing.expect_value(t, part.next, rows)
	testing.expect(t, raw_data(part.table.columns) == columns)
	all_of(&f.page)
	expect_ok(t, &f.page)
	expect_fresh(t, &f.page, now, 700, "an edit above")
}

// A line of a cell that is not at the left of its column starts where
// its shaped text ends at the right place, also when it was made with no
// shaping; and the lines of a table in a quote have the bars of the quote
// beside the rows that are laid out.
@(test)
test_the_lines_and_the_bars_of_a_table_in_progress :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "> | Left | Center | Right |\n> |:--|:-:|--:|\n")
	for row in 0 ..< 300 {
		fmt.sbprintf(&b, "> | AV %d | To We %d | WAVE Type %d |\n", row, row, row)
	}
	f: Fixture
	setup(&f, strings.to_string(b), 800)
	defer teardown(&f)
	lay_out(&f.page, 0, 500, 0)
	part := &f.page.parts[0]
	testing.expect(t, part.in_block)
	box := part.boxes[0]
	// The last record of its frame is the bar of the quote, as high as
	// the rows.
	bar := part.decor[box.decor_first + table_frame_count(&f.doc.parts[0].blocks[0]) - 1]
	testing.expect_value(t, bar.color, f.style.quote_bar)
	testing.expect_value(t, bar.h, box.bottom - box.top)
	lay_out(&f.page, 0, 1500, 0)
	part = &f.page.parts[0]
	bars := 0
	for d in part.decor {
		bars += int(d.w == 3 && d.radius == 1.5)
	}
	testing.expect_value(t, bars, 1)
	all_of(&f.page)
	// A line under each row but the last, the background of the header
	// in two parts, the frame, the two lines between the columns, and
	// the bar of the quote.
	testing.expect_value(t, len(part.decor), 300 + 2 + 1 + 2 + 1)
	// The cells of a row end at the same distance from the right edge
	// of their column: here all of the right column, whose cells are
	// one or two digits apart in width.
	widths, _ := table_widths(&f.page, 0, &f.doc.parts[0].blocks[0], f.page.column - f.page.m.quote_indent)
	defer delete(widths)
	pad_x, _ := cell_pad(&f.page)
	right := f.page.column_x + f.page.m.quote_indent + widths[3] - pad_x
	center := f.page.column_x + f.page.m.quote_indent + widths[0] + 2 * pad_x + pad_x + widths[1] / 2
	for i in 0 ..< len(part.lines) {
		before := part.lines[i]
		line := shaped_line(&f.page, 0, i)
		testing.expect(t, before.line.unshaped && !line.line.unshaped)
		testing.expect(t, abs(before.line.width - line.line.width) < 0.001)
		switch i % 3 {
		case 1:
			testing.expect(t, abs(line.x + line.line.width / 2 - center) < 0.001, fmt.tprintf("line %d has its middle at %v, not %v", i, line.x + line.line.width / 2, center))
		case 2:
			testing.expect(t, abs(line.x + line.line.width - right) < 0.001, fmt.tprintf("line %d ends at %v, not %v", i, line.x + line.line.width, right))
		}
	}
}

// A random edit in the body of the table of a source, as a reader makes
// one: a character typed in a cell or taken out of it, a row more or a
// row less, a cell that gets many words (the widest of its column, two
// lines at a narrow page), or a style. The caller deletes the result.
@(private = "file")
random_table_edit :: proc(source: string) -> string {
	// The lines of the body of the table: after the line of its
	// alignments, each line that starts with a bar.
	Row :: struct {
		start, end: int,
	}
	rows := make([dynamic]Row, context.temp_allocator)
	body := false
	for start := 0; start < len(source); {
		end := strings.index_byte(source[start:], '\n')
		end = end < 0 ? len(source) : start + end
		line := source[start:end]
		if strings.has_prefix(line, "|") {
			if body {
				append(&rows, Row{start, end})
			}
			body ||= strings.has_prefix(line, "| ---") || strings.has_prefix(line, "|---")
		}
		start = end + 1
	}
	row := rows[rand.int_max(len(rows))]
	line := source[row.start:row.end]
	// The bars of the row; a cell is between two of them.
	bars := make([dynamic]int, context.temp_allocator)
	for i in 0 ..< len(line) {
		if line[i] == '|' {
			append(&bars, row.start + i)
		}
	}
	cell := rand.int_max(len(bars) - 1)
	// The text of the cell, with no space at its sides.
	from, to := bars[cell] + 2, bars[cell + 1] - 1
	switch rand.int_max(10) {
	case 0:
		return strings.concatenate({source[:row.end + 1], "| new | 1 | row | a | b | c |\n", source[row.end + 1:]})
	case 1:
		if len(rows) > 2 {
			return strings.concatenate({source[:row.start], source[row.end + 1:]})
		}
	case 2:
		return strings.concatenate({source[:to], " and many more words than each other cell of the table has", source[to:]})
	case 3:
		return strings.concatenate({source[:from], "**bold** ", source[from:]})
	case 4, 5:
		if to - from > 1 {
			at := from + rand.int_max(to - from)
			// Not inside a character of more than one byte.
			for at > from && source[at] & 0xC0 == 0x80 {
				at -= 1
			}
			size := 1
			for at + size < to && source[at + size] & 0xC0 == 0x80 {
				size += 1
			}
			if source[at] != '*' && source[at] != '`' {
				return strings.concatenate({source[:at], source[at + size:]})
			}
		}
	}
	at := from + rand.int_max(max(to - from, 1))
	for at > from && source[at] & 0xC0 == 0x80 {
		at -= 1
	}
	return strings.concatenate({source[:at], "x", source[at:]})
}

// Random edits in the rows of a table, with the table in progress at
// different rows and with all of it laid out, at a wide page and at one
// where cells have two lines: after each, the table and the blocks below
// it have the records of a new layout of the new source.
@(test)
test_random_edits_in_a_table_give_the_records_of_a_new_layout :: proc(t: ^testing.T) {
	state := rand.create(0x7ab1e5)
	context.random_generator = rand.default_random_generator(&state)
	table := mixed_source(300)
	source := strings.concatenate({"# Title\n\n", table, "\nAfter the table.\n\n- an item\n"})
	delete(table)
	defer delete(source)
	for width in ([]f32{900, 520}) {
		for complete in ([]bool{false, true}) {
			for step in 0 ..< 40 {
				f: Fixture
				setup(&f, source, width)
				lay_out(&f.page, 0, 700 + f64(rand.int_max(4)) * 2000, 0)
				if complete {
					all_of(&f.page)
				}
				now := random_table_edit(source)
				change := document.apply(&f.doc, document.edit_between(f.doc.source, now))
				apply_change(&f.page, change)
				expect_ok(t, &f.page)
				lay_out(&f.page, 0, 700, 0)
				expect_ok(t, &f.page)
				all_of(&f.page)
				expect_ok(t, &f.page)
				expect_fresh(t, &f.page, now, width, fmt.tprintf("edit %d at %v, %s", step, width, complete ? "complete" : "in progress"))
				teardown(&f)
				delete(source)
				source = now
			}
		}
	}
}

// Edits that follow each other in one layout, as the keys of a reader
// do: from the second one on, the widths of the columns come from the
// kept widths of the cells (`Kept_Cells`), and only the cells of the
// changed rows are measured. After each edit the table has the records
// of a new layout, and the kept widths are the ones that a table with
// none kept makes. An edit outside of the table between them ends the
// kept widths, and the next edit in the table keeps them again.
@(test)
test_edits_that_follow_each_other_in_a_table_keep_the_widths_of_its_cells :: proc(t: ^testing.T) {
	state := rand.create(0x5eed5)
	context.random_generator = rand.default_random_generator(&state)
	table := mixed_source(300)
	source := strings.concatenate({"# Title\n\n", table, "\nAfter the table.\n\n- an item\n"})
	delete(table)
	defer delete(source)
	for width in ([]f32{900, 520}) {
		f: Fixture
		setup(&f, source, width)
		defer teardown(&f)
		all_of(&f.page)
		read, outside := 0, 0
		for step in 0 ..< 60 {
			now: string
			in_table := step % 9 != 8
			if in_table {
				now = random_table_edit(string(f.doc.source))
			} else {
				now, _ = strings.replace(string(f.doc.source), "After", "xAfter", 1)
			}
			// What the widths of the columns of this edit are read from.
			was_ready := f.page.kept.state == .Ready
			change := document.apply(&f.doc, document.edit_between(f.doc.source, now))
			apply_change(&f.page, change)
			expect_ok(t, &f.page)
			all_of(&f.page)
			what := fmt.tprintf("edit %d at %v", step, width)
			expect_fresh(t, &f.page, now, width, what)
			if !in_table {
				outside += 1
				testing.expectf(t, f.page.kept.state != .Ready, "%s: kept widths after an edit outside of the table", what)
			} else if f.page.kept.state == .Ready {
				read += was_ready && change.rows_head > 0 ? 1 : 0
				// The numbers of a layout that keeps them for the first
				// time: one more edit that changes no cell (a space at the
				// end of the source) in a new layout of the same text.
				fresh: Fixture
				setup(&fresh, now, width)
				all_of(&fresh.page)
				b := &fresh.doc.parts[f.page.kept.part].blocks[f.page.kept.slot]
				fresh.page.kept.state, fresh.page.kept.part, fresh.page.kept.slot = .Wanted, f.page.kept.part, f.page.kept.slot
				fresh.page.kept.columns, fresh.page.kept.width = b.columns, table_room(&fresh.page, b)
				widths, _ := table_widths(&fresh.page, f.page.kept.part, b, table_room(&fresh.page, b))
				delete(widths)
				free_all(context.temp_allocator)
				same := len(fresh.page.kept.cells) == len(f.page.kept.cells)
				for value, i in fresh.page.kept.cells {
					same &&= transmute(u32)value == transmute(u32)f.page.kept.cells[i]
				}
				testing.expectf(t, same, "edit %d at %v: other kept widths than a new layout has", step, width)
				teardown(&fresh)
			}
			delete(now)
		}
		// Most edits of rows read the kept widths.
		testing.expectf(t, read >= 25, "%d edits read the kept widths at %v", read, width)
		testing.expect(t, outside > 0)
	}
}

// Keys that make a column wider, and then narrower again: the rows that
// stay are not laid out again; they go to the places of the new widths
// (`columns_move`), and the table has the records of a new layout. Of a
// column of each alignment, with all of the table laid out and with a
// part of it; the cells of the columns after it have inline code and a
// line through their text.
@(test)
test_a_key_that_changes_the_width_of_a_column_moves_the_rows :: proc(t: ^testing.T) {
	rows := strings.builder_make()
	defer strings.builder_destroy(&rows)
	// Cells with a record of their own after the columns that change:
	// the box of inline code, and a line through text.
	strings.write_string(&rows, "# Title\n\n| Left | Middle | Right | Code | Last |\n|:---|:---:|---:|---:|---|\n")
	for row in 0 ..< 400 {
		if row % 9 == 4 {
			// Empty cells, and a cell of two lines.
			fmt.sbprintf(&rows, "| | m%d<br>n | | `c%d` | |\n", row, row)
			continue
		}
		fmt.sbprintf(&rows, "| l%d | m%d | r%d | a `c%d` b | ~~z%d~~ |\n", row, row, row, row, row)
	}
	strings.write_string(&rows, "\nAfter the table.\n")
	for complete in ([]bool{true, false}) {
		for column in ([]string{"l", "m", "r"}) {
			f: Fixture
			setup(&f, strings.to_string(rows), 900)
			defer teardown(&f)
			lay_out(&f.page, 0, 700, 0)
			if complete {
				all_of(&f.page)
			}
			// Wider with each key, and then narrower.
			for step in 0 ..< 16 {
				cell :: proc(column: string, keys: int) -> string {
					return fmt.tprintf("| %s7%s |", column, strings.repeat("W", keys, context.temp_allocator))
				}
				now, replaced := strings.replace(string(f.doc.source), cell(column, step < 9 ? step : 16 - step), cell(column, step < 8 ? step + 1 : 15 - step), 1)
				testing.expect(t, replaced)
				apply_change(&f.page, document.apply(&f.doc, document.edit_between(f.doc.source, now)))
				expect_ok(t, &f.page)
				if complete {
					all_of(&f.page)
					expect_fresh(t, &f.page, now, 900, fmt.tprintf("key %d in column %s", step, column))
				}
				delete(now)
			}
			// The first key keeps the widths of the cells, and so does a
			// later one while the cell is not wider than the name of its
			// column; each other one moves the rows that are laid out.
			testing.expectf(t, f.page.kept.moves >= (ODIN_OS == .Darwin ? 14 : 12), "%d keys moved the rows of column %s", f.page.kept.moves, column)
			if !complete {
				all_of(&f.page)
				expect_fresh(t, &f.page, string(f.doc.source), 900, fmt.tprintf("keys in column %s of a table in progress", column))
			}
		}
	}
}

// A table that is wider than its room, moved to its right end: a key
// that makes a column narrower moves its rows, and the table is no
// further left than it is wider than its room.
@(test)
test_a_narrower_column_moves_a_table_at_its_right_end :: proc(t: ^testing.T) {
	rows := strings.builder_make()
	defer strings.builder_destroy(&rows)
	strings.write_string(&rows, "| A | B | C | D | E | F | G | H |\n|---|---|:---:|---|---|---|---:|---|\n")
	for row in 0 ..< 120 {
		fmt.sbprintf(&rows, "| a column %d | of some `code` | and text %d | that is wide | in each row | of the table | number %d | last%s |\n", row, row, row, row == 5 ? "WWWWWWWW" : "")
	}
	f: Fixture
	setup(&f, strings.to_string(rows), 900)
	defer teardown(&f)
	all_of(&f.page)
	slot := 0
	key := Code_Key{0, f.doc.parts[0].blocks[slot].source}
	_, _, most, wide := table_wide(&f.page, 0, slot)
	testing.expect(t, wide && most > 0, "the table is wider than its room")
	table_move(&f.page, key, slot, most)
	for step in 0 ..< 7 {
		now, _ := strings.replace(string(f.doc.source), "W |", " |", 1)
		apply_change(&f.page, document.apply(&f.doc, document.edit_between(f.doc.source, now)))
		expect_ok(t, &f.page)
		all_of(&f.page)
		// A new layout, as far left as this one.
		fresh: Fixture
		setup(&fresh, now, 900)
		all_of(&fresh.page)
		_, _, most_now, _ := table_wide(&fresh.page, 0, slot)
		at := f.page.parts[0].boxes[slot].code_x
		testing.expectf(t, at == most_now && at < most, "key %d: the table is %v left, of %v", step, at, most_now)
		table_move(&fresh.page, key, slot, at)
		expect_same(t, &f.page, &fresh.page, 0.001, true, fmt.tprintf("key %d at the right end", step))
		teardown(&fresh)
		delete(now)
	}
	testing.expectf(t, f.page.kept.moves >= 5, "%d keys moved the rows", f.page.kept.moves)
}

// A column that is narrower than its widest cell, with a word that is
// wider than the column, and keys in the column before it: the table
// has the records of a new layout after each key.
@(test)
test_keys_beside_a_column_whose_cells_wrap_give_a_new_layout :: proc(t: ^testing.T) {
	rows := strings.builder_make()
	defer strings.builder_destroy(&rows)
	strings.write_string(&rows, "| Name | Notes | End |\n|---|---:|---|\n")
	for row in 0 ..< 80 {
		fmt.sbprintf(&rows, "| n%d | a long text of row %d that goes on and on with `code` and ~~more~~ words until it is wider than a column can be %s | e%d |\n", row, row, row % 7 == 3 ? "`averyveryverylongwordthatcannotbreakandiswiderthanthecolumnofthetablethatitisinwhenitiscapped`" : "", row)
	}
	for width in ([]f32{900, 420}) {
		f: Fixture
		setup(&f, strings.to_string(rows), width)
		defer teardown(&f)
		all_of(&f.page)
		for step in 0 ..< 10 {
			keys := step < 5 ? step : 10 - step
			next := step < 5 ? step + 1 : 9 - step
			now, replaced := strings.replace(string(f.doc.source), fmt.tprintf("| n9%s |", strings.repeat("W", keys, context.temp_allocator)), fmt.tprintf("| n9%s |", strings.repeat("W", next, context.temp_allocator)), 1)
			testing.expect(t, replaced)
			apply_change(&f.page, document.apply(&f.doc, document.edit_between(f.doc.source, now)))
			expect_ok(t, &f.page)
			all_of(&f.page)
			expect_fresh(t, &f.page, now, width, fmt.tprintf("key %d at the width %v", step, width))
			delete(now)
		}
	}
}

// The header goes, and the first row of the body is the header: its
// cells have the look of a header (a heavier font, so a wider text), and
// not the kept widths that they had as cells of the body.
@(test)
test_a_row_of_the_body_that_becomes_the_header_has_no_kept_width :: proc(t: ^testing.T) {
	rows := strings.builder_make()
	defer strings.builder_destroy(&rows)
	strings.write_string(&rows, "| z | b | c |\n|---|---|---|\n| WWWWWWWWWWWWWWWW | x | y |\n")
	for row in 0 ..< 120 {
		fmt.sbprintf(&rows, "| r%d | x | y |\n", row)
	}
	f: Fixture
	setup(&f, strings.to_string(rows), 900)
	defer teardown(&f)
	all_of(&f.page)
	// An edit in the body: the widths of the cells are kept.
	first, _ := strings.replace(string(f.doc.source), "| r50 |", "| r50x |", 1)
	apply_change(&f.page, document.apply(&f.doc, document.edit_between(f.doc.source, first)))
	delete(first)
	testing.expect_value(t, f.page.kept.state, Kept_State.Ready)
	now, _ := strings.replace(string(f.doc.source), "| z | b | c |\n|---|---|---|\n| WWWWWWWWWWWWWWWW | x | y |\n", "| WWWWWWWWWWWWWWWW | x | y |\n|---|---|---|\n", 1)
	defer delete(now)
	apply_change(&f.page, document.apply(&f.doc, document.edit_between(f.doc.source, now)))
	expect_ok(t, &f.page)
	all_of(&f.page)
	expect_fresh(t, &f.page, now, 900, "a row of the body as the header")
}

// An edit in a row of a table that keeps the widths of its columns lays
// out the rows of the edit only: the other rows keep their records, also
// the shaped text of the ones that showed. A table in progress keeps the
// rows above the edit and goes on from it.
@(test)
test_an_edit_in_a_table_lays_out_only_its_rows :: proc(t: ^testing.T) {
	EDITS := []struct {
		find, text: string,
		lines:      int, // of the rows that the edit made
	} {
		{"| row 10 |", "| row 10x |", 3},
		{"| row 11 |", "| new | 1 | row |\n| row 11 |", 3},
		{"| new | 1 | row |\n", "", 0},
		{"| row 1990 |", "| row 199 |", 3},
	}
	for complete in ([]bool{false, true}) {
		source := rows_source(2000)
		f: Fixture
		setup(&f, source, 900)
		delete(source)
		defer teardown(&f)
		lay_out(&f.page, 0, 700, 0)
		if complete {
			all_of(&f.page)
		}
		for edit in EDITS {
			shape_all(&f.page)
			part := &f.page.parts[0]
			rows := part.next
			now, replaced := strings.replace(string(f.doc.source), edit.find, edit.text, 1)
			if !testing.expect(t, replaced, edit.find) {
				return
			}
			change := document.apply(&f.doc, document.edit_between(f.doc.source, now))
			testing.expect(t, change.rows_head > 0, edit.find)
			apply_change(&f.page, change)
			expect_ok(t, &f.page)
			part = &f.page.parts[0]
			if complete {
				testing.expect_value(t, unshaped_lines(&f.page), edit.lines)
			} else {
				testing.expect_value(t, part.next, min(change.rows_head, rows))
				testing.expect_value(t, unshaped_lines(&f.page), 0)
			}
			delete(now)
		}
		all_of(&f.page)
		expect_fresh(t, &f.page, string(f.doc.source), 900, complete ? "complete" : "in progress")
	}
}

// The reader drags the edge of a column: the column has the width of
// the drag, the other columns keep theirs, and a cell that is wider
// than its column wraps. Each kind of table: one that shapes its cells
// and one that measures them.
// A table with a picture is as wide as its room at most, also when the
// reader drags a column far out: it does not scroll sideways.
@(test)
test_table_with_a_picture_stays_in_its_room :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "| Picture | Text |\n|---|---|\n| ![alt](missing.png) | words |\n", 400)
	defer teardown(&f)
	all_of(&f.page)
	part := &f.page.parts[0]
	head := part.decor[part.boxes[0].decor_first]
	// The table has room to grow: the drag changes it.
	before := head.w
	testing.expectf(t, before < f.page.column - 40, "%v leaves no room in %v", before, f.page.column)
	edge, on := table_edge_at(&f.page, head.x + head.w - 2, part.top + f64(head.y + head.h / 2))
	testing.expect(t, on)
	testing.expect(t, table_set_column(&f.page, edge.key, edge.column, 3000))
	part = &f.page.parts[0]
	head = part.decor[part.boxes[0].decor_first]
	testing.expectf(t, head.w > before + 40, "%v is not wider than %v", head.w, before)
	testing.expectf(t, head.w <= f.page.column + 0.5, "%v is wider than the room %v", head.w, f.page.column)
	testing.expect_value(t, part.boxes[0].code_x, 0)
	found: [2]Code_Block
	testing.expect_value(t, code_blocks_between(&f.page, 0, 10000, found[:]), 0)
}

@(test)
test_table_column_of_the_reader :: proc(t: ^testing.T) {
	SOURCE :: "| Name | A long header of words |\n| --- | --- |\n| one | two words here and more |\n| three | four |\n\nAfter.\n"
	for cells in ([2]Cell_Shaping{.Shaped, .Measured}) {
		f: Fixture
		setup(&f, SOURCE, 800, cells)
		defer teardown(&f)
		all_of(&f.page)
		pad_x, _ := cell_pad(&f.page)
		part := &f.page.parts[0]
		head := part.decor[part.boxes[0].decor_first]
		head_height := head.h
		middle := part.top + f64(head.y + head.h / 2)
		// No edge in the middle of a cell and below the table; the edge
		// is in each row, also below the header.
		_, in_cell := table_edge_at(&f.page, head.x + 12, middle)
		testing.expect(t, !in_cell)
		line := part.decor[part.boxes[0].decor_first + 3].x
		in_row, below_head := table_edge_at(&f.page, line, part.top + f64(head.y + head.h + 4))
		testing.expect(t, below_head)
		testing.expect_value(t, in_row.column, 0)
		around := part.decor[part.boxes[0].decor_first + 2]
		_, below := table_edge_at(&f.page, line, part.top + f64(around.y + around.h + 4))
		testing.expect(t, !below)
		// The edge between the two columns, and the one at the right of
		// the table.
		first, on_first := table_edge_at(&f.page, line + 3, middle)
		testing.expect(t, on_first)
		testing.expect_value(t, first.column, 0)
		testing.expect_value(t, first.x, line)
		testing.expectf(t, abs(first.width - (line - head.x)) < 0.01, "%v is not %v", first.width, line - head.x)
		// The range of a drag of it: the least width of a column, and no
		// widest for a table of the page, which scrolls sideways.
		testing.expect_value(t, first.least, TABLE_COLUMN_LEAST + 2 * pad_x)
		testing.expect(t, first.least <= first.width && first.width <= first.most)
		last, on_last := table_edge_at(&f.page, head.x + head.w - 2, middle)
		testing.expect(t, on_last)
		testing.expect_value(t, last.column, 1)
		lines := part.boxes[0].line_end - part.boxes[0].line_first
		after := part.boxes[1].top
		// The last column narrower: its cells wrap, and the table is
		// higher. The first column keeps its width.
		testing.expect(t, table_set_column(&f.page, last.key, 1, 90))
		expect_ok(t, &f.page)
		part = &f.page.parts[0]
		head = part.decor[part.boxes[0].decor_first]
		testing.expectf(t, abs(part.decor[part.boxes[0].decor_first + 3].x - (line)) < 0.01, "%v is not %v", part.decor[part.boxes[0].decor_first + 3].x, line)
		testing.expectf(t, abs(head.w - (line - head.x + 90)) < 0.01, "%v is not %v", head.w, line - head.x + 90)
		testing.expect(t, part.boxes[0].line_end - part.boxes[0].line_first > lines)
		testing.expect(t, part.boxes[1].top > after)
		testing.expect(t, !table_set_column(&f.page, last.key, 1, 90))
		// Not less than the least width, and not wider than the room.
		testing.expect(t, table_set_column(&f.page, last.key, 0, 1))
		part = &f.page.parts[0]
		head = part.decor[part.boxes[0].decor_first]
		testing.expectf(t, abs(part.decor[part.boxes[0].decor_first + 3].x - (head.x + TABLE_COLUMN_LEAST + 2 * pad_x)) < 0.01, "%v is not %v", part.decor[part.boxes[0].decor_first + 3].x, head.x + TABLE_COLUMN_LEAST + 2 * pad_x)
		// Wider than the text: the table scrolls sideways, as far as it
		// is wider, and all of it moves.
		testing.expect(t, table_set_column(&f.page, last.key, 1, 1000))
		part = &f.page.parts[0]
		head = part.decor[part.boxes[0].decor_first]
		least := TABLE_COLUMN_LEAST + 2 * pad_x
		testing.expectf(t, abs(head.w - (least + 1000)) < 0.01, "%v is not %v", head.w, least + 1000)
		expect_ok(t, &f.page)
		listed: [2]Code_Block
		testing.expect_value(t, code_blocks_between(&f.page, 0, 1e30, listed[:]), 1)
		testing.expect_value(t, listed[0].key, last.key)
		testing.expect_value(t, listed[0].width, f32(800))
		most := math.ceil(least + 1000 - f.page.column)
		testing.expect_value(t, listed[0].most_x, most)
		first_line := part.lines[part.boxes[0].line_first].x
		testing.expect(t, code_scroll_to(&f.page, last.key, 50))
		testing.expect_value(t, part.decor[part.boxes[0].decor_first].x, head.x - 50)
		testing.expect_value(t, part.lines[part.boxes[0].line_first].x, first_line - 50)
		expect_ok(t, &f.page)
		// A new layout keeps the place, and not past the end.
		testing.expect(t, code_scroll_to(&f.page, last.key, most + 40))
		remake_blocks(&f.page, 0, 0, 1)
		part = &f.page.parts[0]
		testing.expect_value(t, part.boxes[0].code_x, most)
		testing.expect_value(t, part.decor[part.boxes[0].decor_first].x, head.x - most)
		expect_ok(t, &f.page)
		// The edge of a column is where the table is now.
		moved, on_moved := table_edge_at(&f.page, head.x - most + least + 2, middle)
		testing.expect(t, on_moved)
		testing.expect_value(t, moved.column, 0)
		// A new layout of the document (another width of the view) keeps
		// the widths.
		begin(&f.page, &f.doc, f.style, 900)
		all_of(&f.page)
		part = &f.page.parts[0]
		head = part.decor[part.boxes[0].decor_first]
		testing.expectf(t, abs(part.decor[part.boxes[0].decor_first + 3].x - (head.x + TABLE_COLUMN_LEAST + 2 * pad_x)) < 0.01, "%v is not %v", part.decor[part.boxes[0].decor_first + 3].x, head.x + TABLE_COLUMN_LEAST + 2 * pad_x)
		// The width of the name of the column, for both: the first one
		// is at its least width, where its name wraps.
		testing.expect(t, table_fit_column(&f.page, last.key, 0))
		testing.expect(t, table_fit_column(&f.page, last.key, 1))
		part = &f.page.parts[0]
		box := part.boxes[0]
		head = part.decor[box.decor_first]
		// The header is one line again: as high as the header of the
		// first layout was.
		testing.expectf(t, abs(head.h - head_height) < 0.01, "the header is %v high, not %v", head.h, head_height)
		testing.expect(t, head.w < f.page.column)
		expect_ok(t, &f.page)
		// Another document forgets the widths.
		testing.expect(t, code_views_forget(&f.page))
		testing.expect_value(t, len(f.page.table_views), 0)
		part = &f.page.parts[0]
		testing.expectf(t, abs(part.decor[part.boxes[0].decor_first + 3].x - (line)) < 0.01, "%v is not %v", part.decor[part.boxes[0].decor_first + 3].x, line)
		expect_ok(t, &f.page)
	}
}

@(test)
test_the_cell_of_a_table_at_a_point_has_its_places :: proc(t: ^testing.T) {
	SOURCE :: "| Name | A long header of words |\n| --- | --- |\n| one | two words here and more |\n| three | four |\n\nAfter.\n"
	f: Fixture
	setup(&f, SOURCE, 800, .Shaped)
	defer teardown(&f)
	all_of(&f.page)
	part := &f.page.parts[0]
	head := part.decor[part.boxes[0].decor_first]
	around := part.decor[part.boxes[0].decor_first + 2]
	line := part.decor[part.boxes[0].decor_first + 3].x
	// The second column, in the row below the header.
	cell, found := table_cell_at(&f.page, line + 10, part.top + f64(head.y + head.h + 6))
	testing.expect(t, found)
	testing.expect_value(t, [2]int{cell.row, cell.column}, [2]int{1, 1})
	testing.expect_value(t, cell.x, line)
	testing.expectf(t, abs(cell.x + cell.width - (around.x + around.w)) < 0.01, "the column ends at %v, the table at %v", cell.x + cell.width, around.x + around.w)
	testing.expectf(t, abs(cell.y - (part.top + f64(head.y + head.h))) < 1.01, "the row starts at %v, the header ends at %v", cell.y, part.top + f64(head.y + head.h))
	testing.expect_value(t, cell.frame_x, around.x)
	testing.expect_value(t, cell.frame_y, part.top + f64(around.y))
	testing.expect_value(t, cell.frame_width, around.w)
	testing.expect_value(t, cell.frame_height, around.h)
	// The header, and no cell below the table or beside it.
	first, in_head := table_cell_at(&f.page, head.x + 4, part.top + f64(head.y + 4))
	testing.expect(t, in_head)
	testing.expect_value(t, [2]int{first.row, first.column}, [2]int{0, 0})
	testing.expect_value(t, first.height, head.h)
	_, below := table_cell_at(&f.page, line, part.top + f64(around.y + around.h + 4))
	testing.expect(t, !below)
	_, beside := table_cell_at(&f.page, around.x - 4, part.top + f64(head.y + 4))
	testing.expect(t, !beside)
	// With a band for the row: the row only near the left edge, and the
	// places of the column and the table for each point.
	near, at_left := table_cell_at(&f.page, around.x + 6, part.top + f64(head.y + head.h + 6), 10)
	testing.expect(t, at_left)
	testing.expect_value(t, [2]int{near.row, near.column}, [2]int{1, 0})
	far, in_table := table_cell_at(&f.page, line + 10, part.top + f64(head.y + head.h + 6), 10)
	testing.expect(t, in_table)
	testing.expect_value(t, [2]int{far.row, far.column}, [2]int{-1, 1})
	testing.expect_value(t, far.x, cell.x)
	testing.expect_value(t, far.width, cell.width)
	testing.expect_value(t, far.frame_height, cell.frame_height)
}

// A point in a table of many rows, laid out in part and then all of it,
// is in the row whose top is the last one above it: each row is found
// from the records of the rows with a binary search, and the box of the
// table holds one record for each row that is laid out.
@(test)
test_a_point_in_a_table_of_many_rows_finds_its_row :: proc(t: ^testing.T) {
	source := rows_source(2000)
	f: Fixture
	setup(&f, source, 900)
	delete(source)
	defer teardown(&f)
	for complete in ([]bool{false, true}) {
		if complete {
			all_of(&f.page)
		} else {
			lay_out(&f.page, 0, 700, 0)
		}
		expect_ok(t, &f.page)
		part := &f.page.parts[0]
		// After the heading.
		box := part.boxes[1]
		b := &f.doc.parts[0].blocks[1]
		g, ok := table_grid(part, box, b)
		if !testing.expect(t, ok) {
			return
		}
		testing.expect_value(t, len(g.rows), complete ? document.table_rows(b) : part.next)
		testing.expect(t, len(g.rows) > 1)
		x := (g.xs[0] + g.xs[1]) / 2
		for row in 0 ..< len(g.rows) {
			top, bottom := grid_top(g, row), grid_top(g, row + 1)
			testing.expect(t, bottom > top)
			for y in ([]f32{top, (top + bottom) / 2, bottom - 0.5}) {
				at, _, hit := table_cell_hit(part, box, b, x, y)
				testing.expect(t, hit)
				testing.expect_value(t, at, row)
			}
		}
		// Out of the rows that are laid out.
		_, _, below := table_cell_hit(part, box, b, x, g.bottom)
		testing.expect(t, !below)
	}
}

// The records of a table that the view draws (`box_spans`) are all of
// the ones that reach into the view: each line and each record of the
// table in a range of heights is in a span, also in a table of a list
// item, whose mark comes before the rows.
@(test)
test_the_records_of_a_table_in_a_view_are_in_its_spans :: proc(t: ^testing.T) {
	plain := rows_source(2000)
	defer delete(plain)
	listed := strings.concatenate({"- Item\n\n  | A | B |\n  |---|---|\n  | a | b |\n  | c | d |\n  | e | f |\n"})
	defer delete(listed)
	for source in ([]string{plain, listed}) {
		for complete in ([]bool{false, true}) {
			f: Fixture
			setup(&f, source, 900)
			defer teardown(&f)
			if complete {
				all_of(&f.page)
			} else {
				lay_out(&f.page, 0, 700, 0)
			}
			expect_ok(t, &f.page)
			part := &f.page.parts[0]
			for box, slot in part.boxes {
				if f.doc.parts[0].blocks[slot].kind != .Table {
					continue
				}
				testing.expect(t, box.row_end > box.row_first)
				height := box.bottom - box.top
				for i in 0 ..< 60 {
					from := box.top - 20 + (height + 40) * f32(i) / 60
					to := from + 37 * f32(i % 7 + 1)
					s := box_spans(part, box, from, to)
					in_span :: proc(spans: []Span, at: int) -> bool {
						count := 0
						for span in spans {
							count += int(at >= span.first && at < span.end)
						}
						return count == 1
					}
					testing.expect(t, in_span(s.lines[:], int(part.rows[box.row_first].line)), "the header of a table in the view is not in a span")
					for line, at in part.lines[box.line_first:box.line_end] {
						if line.top + line.height >= from && line.top <= to {
							testing.expect(t, in_span(s.lines[:], box.line_first + at), "a line in the view is not in a span")
						}
					}
					for d, at in part.decor[box.decor_first:box.decor_end] {
						if d.y + d.h >= from && d.y <= to {
							testing.expect(t, in_span(s.decor[:], box.decor_first + at), "a record in the view is not in a span")
						}
					}
				}
			}
		}
	}
}

@(test)
test_the_header_of_a_table_that_goes_past_the_top_of_the_view_is_pinned :: proc(t: ^testing.T) {
	source := strings.concatenate({"Before\n\n| A | B |\n|---|---|\n| a | b |\n| c | d |\n| e | f |\n\nAfter\n\n| Only | header |\n|---|---|\n"})
	defer delete(source)
	f: Fixture
	setup(&f, source, 900)
	defer teardown(&f)
	f.page.view_height = 600
	all_of(&f.page)
	part := &f.page.parts[0]
	box := part.boxes[1]
	head := part.top + f64(part.rows[box.row_first].top) - TABLE_PINNED_ROOM
	height := f64(part.rows[box.row_first + 1].top) + part.top - head
	bottom := part.top + f64(frame_bottom(part.decor[:], box))

	_, pinned := table_pinned(&f.page, head - 1)
	testing.expect(t, !pinned, "a header below the top of the view is pinned")
	_, pinned = table_pinned(&f.page, head)
	testing.expect(t, !pinned, "a header at the top of the view is pinned")
	pin: Pinned_Header
	pin, pinned = table_pinned(&f.page, head + 5)
	testing.expect(t, pinned && pin.top == head && pin.y == head + 5 && f64(pin.height) == height, "a header above the view is not pinned at its top")
	pin, pinned = table_pinned(&f.page, bottom - height / 2)
	testing.expect(t, pinned && abs(pin.y + height - bottom) < 0.01, "the end of a table does not take its header with it")
	_, pinned = table_pinned(&f.page, bottom + 1)
	testing.expect(t, !pinned, "a header is pinned below its table")
	f.page.view_height = f32(height)
	_, pinned = table_pinned(&f.page, head + 5)
	testing.expect(t, !pinned, "a header takes most of the view")
	f.page.view_height, f.page.view_covered = 600, 600 - f32(height)
	_, pinned = table_pinned(&f.page, head + 5)
	testing.expect(t, !pinned, "a header takes most of the view above a keyboard")
	f.page.view_covered = 0
	alone := part.boxes[3]
	_, pinned = table_pinned(&f.page, part.top + f64(alone.top + alone.bottom) / 2)
	testing.expect(t, !pinned, "a table with no rows pins its header")
}

// A click in a table finds the nearest line of the cell that the point
// is in, and for a cell with no text the line that a look at all of the
// lines of the table finds (`hit_test` looks at the rows around the
// point only):
// in cells of two lines, in empty cells, in a row with no text, in the
// padding of the cells. (Out of the frame, the blocks above and below
// are nearer.)
@(test)
test_a_click_in_a_table_finds_the_line_of_a_look_at_all_lines :: proc(t: ^testing.T) {
	SOURCES :: []string {
		"Above.\n\n| A | B | C |\n|---|---|---|\n| a1 | | c1 |\n|  |  |  |\n| a long cell that has more words than its column has room for in one line | b3 | |\n| a4 | b4 | c4 |\n\nBelow.\n",
		// Two rows with no text between two with text: a point in them is
		// as high above the one as below the other.
		"Above.\n\n| H |\n|---|\n| long text |\n| |\n| |\n| b |\n\nBelow.\n",
		// A last row with a cell of many lines beside a cell of one: a
		// point low in the short cell is nearer in height to the text
		// below the table than to the line of its cell.
		"Above.\n\n| A | B |\n|---|---|\n| a | b |\n| one<br>two<br>three<br>four<br>five<br>six<br>seven | short |\n\nBelow.\n",
	}
	for source in SOURCES {
		f: Fixture
		setup(&f, source, 360)
		defer teardown(&f)
		all_of(&f.page)
		expect_ok(t, &f.page)
		part := &f.page.parts[0]
		slot := 1
		box := part.boxes[slot]
		b := &f.doc.parts[0].blocks[slot]
		testing.expect_value(t, int(box.row_end - box.row_first), document.table_rows(b))
		frame := part.decor[box.decor_first + FRAME_AROUND]
		for y := frame.y; y < frame.y + frame.h; y += 1 {
			for x := frame.x - 4; x <= frame.x + frame.w + 4; x += 3 {
				// The lines of the cell that the point is in, where that
				// cell has text; if not, all of the lines of the table.
				best, score := -1, f64(1e30)
				// A point left or right of the table is at its first or
				// last column.
				own: ^document.Text
				inside := clamp(x, frame.x, frame.x + frame.w - 1)
				if row, column, in_cell := table_cell_hit(part, box, b, inside, y); in_cell {
					own = &b.cells[row * b.columns + column]
				}
				for of_cell in ([]bool{true, false}) {
					for line, i in part.lines[box.line_first:box.line_end] {
						if of_cell && part.paras[line.para].src != own {
							continue
						}
						if s, ok := line_score(part, line, x, part.top + f64(y)); ok && s < score {
							best, score = box.line_first + i, s
						}
					}
					if best >= 0 {
						break
					}
				}
				at, ok := hit_test(&f.page, x, part.top + f64(y))
				if !testing.expect(t, ok && best >= 0) {
					return
				}
				line := shaped_line(&f.page, 0, best)
				para := &part.paras[line.para]
				want := document.Address{block = f.doc.starts[0] + slot, cell = document.cell_of(b, para.src), byte = para.base + text.line_index_for_x(line.line, x - line.x)}
				testing.expect(t, at == want, fmt.tprintf("a click at %v, %v is at %v, not %v", x, y, at, want))
			}
		}
	}
}

// A key in a row of a long table, below or above the reader's place: the
// view shows the same row at the same height after it. (The place moved
// to the top of the table before, and the view with it.)
@(test)
test_an_edit_in_a_long_table_keeps_the_row_of_the_reader :: proc(t: ^testing.T) {
	EDITS :: []struct {
		find, text: string,
		down:       int, // the rows that came in above the place
	} {
		{"| row 1500 |", "| row 1500x |", 0},
		{"| row 10 |", "| new | 1 | row |\n| row 10 |", 1},
	}
	source := rows_source(2000)
	f: Fixture
	setup(&f, source, 900)
	delete(source)
	defer teardown(&f)
	all_of(&f.page)
	part := &f.page.parts[0]
	box := part.boxes[1]
	columns := f.doc.parts[0].blocks[1].columns
	y := part.top + f64(part.rows[box.row_first + 1000].top) + 3
	kept := take_place(&f.page, y)
	testing.expect_value(t, kept.place.cell / columns, 1000)
	for edit in EDITS {
		now, replaced := strings.replace(string(f.doc.source), edit.find, edit.text, 1)
		if !testing.expect(t, replaced, edit.find) {
			return
		}
		change := document.apply(&f.doc, document.edit_between(f.doc.source, now))
		delete(now)
		row := kept.place.cell / columns
		same: bool
		kept.place.at, same = document.moved(change, kept.place.at)
		testing.expect(t, same, edit.find)
		testing.expect_value(t, kept.place.cell / columns, row + edit.down)
		apply_change(&f.page, change)
		restore_place(&f.page, kept)
		all_of(&f.page)
		expect_ok(t, &f.page)
		again := take_place(&f.page, y)
		testing.expect_value(t, again.place.at, kept.place.at)
		kept = again
	}
}

// The same with an empty first cell in each row: the place in the row
// that changes goes to the start of the row, a cell with no line, and
// the row keeps its height in the view.
@(test)
test_an_edit_in_a_row_with_an_empty_first_cell_keeps_the_row_of_the_reader :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "| A | B |\n|---|---|\n")
	for row in 0 ..< 2000 {
		fmt.sbprintf(&b, "| | note %d |\n", row)
	}
	f: Fixture
	setup(&f, strings.to_string(b), 900)
	defer teardown(&f)
	all_of(&f.page)
	part := &f.page.parts[0]
	box := part.boxes[0]
	columns := f.doc.parts[0].blocks[0].columns
	y := part.top + f64(part.rows[box.row_first + 1000].top) + 3
	kept := take_place(&f.page, y)
	testing.expect_value(t, kept.place.cell / columns, 1000)
	now, _ := strings.replace(string(f.doc.source), "| note 999 |", "| note 999x |", 1)
	change := document.apply(&f.doc, document.edit_between(f.doc.source, now))
	delete(now)
	kept.place.at, _ = document.moved(change, kept.place.at)
	testing.expect_value(t, kept.place.at, document.Address{block = 0, cell = 1000 * columns})
	apply_change(&f.page, change)
	restore_place(&f.page, kept)
	all_of(&f.page)
	expect_ok(t, &f.page)
	testing.expect_value(t, take_place(&f.page, y).place.cell / columns, 1000)
}

// A row whose first cell has two lines and whose other cells have one:
// a point below the text of a cell of one line is at that cell, and the
// caret goes up and down its column, from each row to the next one.
@(test)
test_the_caret_keeps_its_column_beside_a_cell_of_two_lines :: proc(t: ^testing.T) {
	rows := strings.builder_make()
	defer strings.builder_destroy(&rows)
	strings.write_string(&rows, "| Notes | Name | End |\n|---|---|---|\n")
	for row in 0 ..< 8 {
		fmt.sbprintf(&rows, "| one<br>two | name %d | end %d |\n", row, row)
	}
	f: Fixture
	setup(&f, strings.to_string(rows), 600)
	defer teardown(&f)
	all_of(&f.page)
	block := f.doc.starts[0]
	for column in 1 ..= 2 {
		// A click below the one line of the cell, beside the second
		// line of the first cell.
		at := document.Address{block = block, cell = 3 + column}
		x, y, height, placed := caret_y(&f.page, at, false)
		testing.expect(t, placed)
		hit, _, hit_ok := caret_hit(&f.page, x + 2, y + f64(height) * 1.5)
		testing.expect(t, hit_ok && hit.cell == at.cell, fmt.tprintf("a click below the text of cell %d is in cell %d", at.cell, hit.cell))
		// Down each row, and up again.
		for row in 1 ..< 8 {
			next, _, moved := caret_line_step(&f.page, at, false, x, true)
			testing.expect(t, moved && next.cell == at.cell + 3, fmt.tprintf("down from cell %d is cell %d", at.cell, next.cell))
			at = next
		}
		for row in 1 ..< 8 {
			next, _, moved := caret_line_step(&f.page, at, false, x, false)
			testing.expect(t, moved && next.cell == at.cell - 3, fmt.tprintf("up from cell %d is cell %d", at.cell, next.cell))
			at = next
		}
	}
	// A goal left of the table and one right of it (the caret came from a
	// text above that is wider): the first column and the last one.
	for goal, i in ([]f32{-50, 5000}) {
		at := document.Address{block = block, cell = 3 + i * 2}
		for row in 1 ..< 8 {
			next, _, moved := caret_line_step(&f.page, at, false, goal, true)
			if i == 0 && next.cell == at.cell && next.byte > at.byte {
				// The second line of the cell of two lines.
				at = next
				next, _, moved = caret_line_step(&f.page, at, false, goal, true)
			}
			testing.expect(t, moved && next.cell == at.cell + 3, fmt.tprintf("down from cell %d with the goal %v is cell %d", at.cell, goal, next.cell))
			at = next
		}
	}
	// Up from the second line of a cell of two lines is its first line.
	low := document.Address{block = block, cell = 6, byte = 8}
	low_x, _, _, _ := caret_y(&f.page, low, false)
	high, _, went := caret_line_step(&f.page, low, false, low_x, false)
	testing.expect(t, went && high.cell == 6 && high.byte < 4, fmt.tprintf("up in a cell of two lines is %v", high))
	// In the cell of two lines, the caret goes to its second line first.
	first := document.Address{block = block, cell = 3}
	x, _, _, _ := caret_y(&f.page, first, false)
	second, _, moved := caret_line_step(&f.page, first, false, x, true)
	testing.expect(t, moved && second.cell == 3 && second.byte > 0, fmt.tprintf("down in a cell of two lines is %v", second))
}
