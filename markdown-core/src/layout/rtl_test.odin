package layout

import "../base"
import "../document"
import "../text"
import "core:strings"
import "core:testing"

@(private = "file")
Fixture :: struct {
	doc:   document.Document,
	style: base.Style,
	page:  Layout,
}

@(private = "file")
setup :: proc(f: ^Fixture, source: string, width: f32, align := base.Text_Align.Document) {
	f.doc = document.parse(source)
	f.style = base.Style {
		body_font       = text.font_system(.Regular, 15),
		bold_font       = text.font_system(.Bold, 15),
		heading_font    = text.font_system(.Semibold, 15),
		code_font       = text.font_system(.Mono, 15),
		body_size       = 15,
		line_height     = 1.6,
		page_padding    = 40,
		text_align      = align,
		text            = {9, 9, 9, 255},
		code_background = {1, 1, 1, 255},
		rule            = {4, 4, 4, 255},
	}
	begin(&f.page, &f.doc, f.style, width)
	lay_out(&f.page, -1e30, 1e30, 0)
}

@(private = "file")
teardown :: proc(f: ^Fixture) {
	destroy(&f.page)
	document.destroy(&f.doc)
	for font in ([4]base.Font{f.style.body_font, f.style.bold_font, f.style.heading_font, f.style.code_font}) {
		text.font_release(font)
	}
}

@(test)
test_rtl_paragraphs_and_headings_align_right :: proc(t: ^testing.T) {
	source := "# כותרת ראשית\n\nשלום עולם!\n\nHello world!\n\n<p align=\"left\">שלום משמאל</p>\n"
	f: Fixture
	setup(&f, source, 600)
	defer teardown(&f)

	col_left := f.page.column_x
	col_right := f.page.column_x + f.page.column

	h1 := f.page.parts[0].lines[f.page.parts[0].boxes[0].line_first]
	testing.expect(t, f.page.parts[0].paras[h1.para].rtl)
	testing.expect(t, abs((h1.x + h1.line.width) - col_right) < 1.0)
	testing.expect(t, h1.x > col_left + 100)

	he := f.page.parts[0].lines[f.page.parts[0].boxes[1].line_first]
	testing.expect(t, f.page.parts[0].paras[he.para].rtl)
	testing.expect(t, abs((he.x + he.line.width) - col_right) < 1.0)

	en := f.page.parts[0].lines[f.page.parts[0].boxes[2].line_first]
	testing.expect(t, !f.page.parts[0].paras[en.para].rtl)
	testing.expect(t, abs(en.x - col_left) < 1.0)

	forced_left := f.page.parts[0].lines[f.page.parts[0].boxes[3].line_first]
	testing.expect(t, abs(forced_left.x - col_left) < 1.0)
}

@(test)
test_rtl_wrapped_and_justified_align_right_edge :: proc(t: ^testing.T) {
	source := "שלום עולם! זהו מסמך לבדיקה של תצוגה מימין לשמאל והמטרה היא לוודא שכל השורות מתיישרות אל הקצה הימני של העמודה בצורה מדויקת.\n"
	for setting in ([]base.Text_Align{.Document, .Justified}) {
		f: Fixture
		setup(&f, source, 360, setting)
		defer teardown(&f)
		box := f.page.parts[0].boxes[0]
		testing.expect(t, box.line_end - box.line_first >= 3)
		col_right := f.page.column_x + f.page.column
		for i in box.line_first ..< box.line_end {
			line := shaped_line(&f.page, 0, i)^
			start_x := line.x + text.line_x_for_index(line.line, line.line.start)
			testing.expectf(t, abs(start_x - col_right) < 1.5, "align %v line %d start_x=%v col_right=%v", setting, i, start_x, col_right)
		}
	}
}

@(test)
test_rtl_inline_math_and_object_start :: proc(t: ^testing.T) {
	source := "הפונקציה $f(x) = x^2$ היא פרבולה.\n\n$x^2$ היא נוסחה.\n\n$x^2$ is a formula.\n\n$$a^2 + b^2 = c^2$$\n"
	f: Fixture
	setup(&f, source, 600)
	defer teardown(&f)

	col_left := f.page.column_x
	col_right := f.page.column_x + f.page.column

	b0 := f.page.parts[0].boxes[0]
	l0 := shaped_line(&f.page, 0, b0.line_first)^
	testing.expect(t, f.page.parts[0].paras[l0.para].rtl)
	testing.expect(t, abs((l0.x + l0.line.width) - col_right) < 1.5)
	buf: text.Glyph_Buffer
	defer text.glyph_buffer_destroy(&buf)
	text.line_glyphs(l0.line, &buf)
	b0_doc := document.block_at(&f.doc, 0)
	obj_x: f32 = -1
	for k in 0 ..< len(buf.glyphs) {
		span := document.span_at(&b0_doc.text, buf.glyphs.index[k])
		if document.is_object(span^) {
			obj_x = l0.x + f32(buf.glyphs.at[k].x)
			break
		}
	}
	testing.expect(t, obj_x > l0.x && obj_x < col_right)

	l1 := f.page.parts[0].lines[f.page.parts[0].boxes[1].line_first]
	testing.expect(t, f.page.parts[0].paras[l1.para].rtl)
	testing.expect(t, abs((l1.x + l1.line.width) - col_right) < 1.5)

	l2 := f.page.parts[0].lines[f.page.parts[0].boxes[2].line_first]
	testing.expect(t, !f.page.parts[0].paras[l2.para].rtl)
	testing.expect(t, abs(l2.x - col_left) < 1.5)

	l3 := f.page.parts[0].lines[f.page.parts[0].boxes[3].line_first]
	mid_line := l3.x + l3.line.width / 2
	mid_col := col_left + f.page.column / 2
	testing.expect(t, abs(mid_line - mid_col) < 1.5)
}

@(test)
test_rtl_blockquotes_mirror_bar_to_right :: proc(t: ^testing.T) {
	source := "> זהו ציטוט בעברית.\n>\n> English second paragraph inside RTL quote.\n\n> Plain English quote.\n"
	f: Fixture
	setup(&f, source, 600)
	defer teardown(&f)

	col_left := f.page.column_x
	col_right := f.page.column_x + f.page.column

	bars := make([dynamic]Decor)
	defer delete(bars)
	for d in f.page.parts[0].decor {
		if d.kind == .Bar {
			append(&bars, d)
		}
	}
	testing.expect_value(t, len(bars), 3)
	if len(bars) == 3 {
		testing.expect(t, abs(bars[0].x - (col_right - 3)) < 1.0)
		testing.expect(t, abs(bars[1].x - (col_right - 3)) < 1.0)
		testing.expect(t, abs(bars[2].x - col_left) < 1.0)
	}
}

@(test)
test_rtl_lists_and_tasks_mirror_markers :: proc(t: ^testing.T) {
	source := "- פריט ראשון\n- פריט שני\n\n1. العنصر الأول\n2. العنصر الثاني\n\n- [ ] משימה פתוחה\n\n- English item\n"
	f: Fixture
	setup(&f, source, 600)
	defer teardown(&f)

	part := &f.page.parts[0]
	b0 := part.boxes[0]
	l0 := part.lines[b0.line_first]
	bullet := part.decor[b0.decor_first]
	testing.expect(t, bullet.kind == .Mark)
	testing.expect(t, bullet.x > l0.x + l0.line.width)

	b2 := part.boxes[2]
	num_line := part.lines[b2.line_first]
	item_line := part.lines[b2.line_first + 1]
	testing.expect(t, num_line.x > item_line.x + item_line.line.width)

	testing.expect_value(t, len(part.tasks), 1)
	b4 := part.boxes[4]
	task_line := part.lines[b4.line_first]
	testing.expect(t, part.tasks[0].x > task_line.x + task_line.line.width)

	b5 := part.boxes[5]
	en_line := part.lines[b5.line_first]
	en_bullet := part.decor[b5.decor_first]
	testing.expect(t, en_bullet.x < en_line.x)
}

@(test)
test_rtl_tables_per_cell_and_explicit_align :: proc(t: ^testing.T) {
	source := "| שם | Role | Explicit Left | Right |\n|---|---|:---|---:|\n| דוד | Engineer | עברית | Alex |\n| Alex | Designer | שלום | רחל |\n"
	f: Fixture
	setup(&f, source, 700)
	defer teardown(&f)

	part := &f.page.parts[0]
	box := part.boxes[0]
	b := &f.doc.parts[0].blocks[0]
	frame, ok := table_frame_of(part, box, b)
	testing.expect(t, ok)
	pad_x, _ := cell_pad(&f.page)

	cell_line :: proc(part: ^Part, box: Box, b: ^document.Block, cell: int) -> Line {
		target := &b.cells[cell]
		for line in part.lines[box.line_first:box.line_end] {
			if part.paras[line.para].src == target {
				return line
			}
		}
		return {}
	}

	david := cell_line(part, box, b, 4)
	testing.expect(t, abs((david.x + david.line.width) - (column_right(frame, b, 0) - pad_x)) < 1.5)

	alex_col0 := cell_line(part, box, b, 8)
	testing.expect(t, abs(alex_col0.x - (column_left(frame, b, 0) + pad_x)) < 1.5)

	eng := cell_line(part, box, b, 5)
	testing.expect(t, abs(eng.x - (column_left(frame, b, 1) + pad_x)) < 1.5)

	explicit_left := cell_line(part, box, b, 6)
	testing.expect(t, abs(explicit_left.x - (column_left(frame, b, 2) + pad_x)) < 1.5)

	right_en := cell_line(part, box, b, 7)
	testing.expect(t, abs((right_en.x + right_en.line.width) - (column_right(frame, b, 3) - pad_x)) < 1.5)
}

@(test)
test_code_block_stays_ltr_with_rtl_comment :: proc(t: ^testing.T) {
	source := "```swift\n// בעברית: greeting בעברית\n```\n"
	f: Fixture
	setup(&f, source, 600)
	defer teardown(&f)

	part := &f.page.parts[0]
	line := shaped_line(&f.page, 0, part.boxes[0].line_first)^
	testing.expect(t, !part.paras[line.para].rtl)
	testing.expect(t, text.line_x_for_index(line.line, 0) < 1.0)
	testing.expect(t, abs(line.x - (f.page.column_x + code_pad(&f.page))) < 1.0)
}

@(test)
test_rtl_inline_code_selection_and_text_at :: proc(t: ^testing.T) {
	source := "זוהי פסקה בעברית עם `code snippet` באמצע.\n"
	f: Fixture
	setup(&f, source, 600)
	defer teardown(&f)

	part := &f.page.parts[0]
	box := part.boxes[0]
	testing.expect(t, box.decor_end > box.decor_first)
	code_box := part.decor[box.decor_first]
	testing.expect(t, code_box.w > 40)

	line := part.lines[box.line_first]
	y := part.top + f64(line.top + line.height / 2)
	testing.expect(t, text_at(&f.page, f.page.column_x + 5, y))
	testing.expect(t, !text_at(&f.page, f.page.column_x - 5, y))

	b := document.block_at(&f.doc, 0)
	idx := strings.index(string(b.text.bytes), "code snippet")
	testing.expect(t, idx > 0)
	sel := document.Selection {
		active = true,
		anchor = {block = 0, byte = idx},
		focus  = {block = 0, byte = idx + len("code snippet")},
	}
	quads := make([dynamic]base.Quad)
	defer delete(quads)
	selection_quads(&f.page, sel, 0, 1000, 1, 0, &quads)
	testing.expect_value(t, len(quads), 1)
	if len(quads) == 1 {
		testing.expect(t, quads[0].size.x > 40)
	}
}

@(test)
test_rtl_alert_and_details_mirror_icons :: proc(t: ^testing.T) {
	source := "> [!NOTE]- הערה חשובה\n> תוכן ההערה.\n\n<details>\n<summary>פרטים נוספים</summary>\n\nתוכן מוסתר.\n</details>\n"
	f: Fixture
	setup(&f, source, 600)
	defer teardown(&f)

	part := &f.page.parts[0]
	b0 := part.boxes[0]
	title_line := part.lines[b0.line_first]
	icons := make([dynamic]Decor)
	defer delete(icons)
	for d in part.decor[b0.decor_first:b0.decor_end] {
		if d.kind == .Icon {
			append(&icons, d)
		}
	}
	testing.expect_value(t, len(icons), 2)
	if len(icons) == 2 {
		testing.expect(t, icons[0].x > title_line.x + title_line.line.width)
		testing.expect(t, icons[1].x < title_line.x)
	}

	b2 := part.boxes[2]
	summary_line := part.lines[b2.line_first]
	chevron_found := false
	for d in part.decor[b2.decor_first:b2.decor_end] {
		if d.kind == .Icon {
			testing.expect(t, d.x > summary_line.x + summary_line.line.width)
			chevron_found = true
		}
	}
	testing.expect(t, chevron_found)
}

@(test)
test_rtl_quote_edit_refreshes_later_blocks :: proc(t: ^testing.T) {
	source := "> hello\n>\n> world\n"
	f: Fixture
	setup(&f, source, 600)
	defer teardown(&f)
	f.page.unfolded = true

	col_left := f.page.column_x
	col_right := f.page.column_x + f.page.column
	for slot in 0 ..< 2 {
		bar := f.page.parts[0].decor[f.page.parts[0].boxes[slot].decor_first]
		testing.expect(t, abs(bar.x - col_left) < 1.0)
	}

	second_handle := f.page.parts[0].paras[f.page.parts[0].boxes[1].para_first].handle
	same_dir := document.prepare(&f.doc, {7, 7, "!"})
	same_change := document.commit(&f.doc, &same_dir)
	document.discard(&same_dir)
	apply_change(&f.page, same_change)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, f.page.parts[0].paras[f.page.parts[0].boxes[1].para_first].handle, second_handle)

	prep := document.prepare(&f.doc, {2, 8, "שלום"})
	change := document.commit(&f.doc, &prep)
	document.discard(&prep)
	apply_change(&f.page, change)
	lay_out(&f.page, -1e30, 1e30, 0)

	for slot in 0 ..< 2 {
		bar := f.page.parts[0].decor[f.page.parts[0].boxes[slot].decor_first]
		testing.expectf(t, abs(bar.x - (col_right - 3)) < 1.0, "slot %d bar.x=%v want %v", slot, bar.x, col_right - 3)
	}
}

@(test)
test_rtl_list_item_keeps_nested_quote_bar_aligned :: proc(t: ^testing.T) {
	source := "- > שלום\n  >\n  > English\n"
	f: Fixture
	setup(&f, source, 600)
	defer teardown(&f)

	bars := make([dynamic]Decor)
	defer delete(bars)
	for d in f.page.parts[0].decor {
		if d.kind == .Bar {
			append(&bars, d)
		}
	}
	testing.expect_value(t, len(bars), 2)
	if len(bars) == 2 {
		testing.expect(t, abs(bars[0].x - bars[1].x) < 0.01)
		testing.expect(t, bars[0].x > f.page.column_x + f.page.column / 2)
	}
}

@(test)
test_rtl_table_cell_text_at_left_blank_area :: proc(t: ^testing.T) {
	source := "| כותרת ארוכה מאוד בעברית |\n|---|\n| א |\n"
	f: Fixture
	setup(&f, source, 600)
	defer teardown(&f)

	part := &f.page.parts[0]
	box := part.boxes[0]
	b := &f.doc.parts[0].blocks[0]
	frame, ok := table_frame_of(part, box, b)
	testing.expect(t, ok)
	pad_x, _ := cell_pad(&f.page)
	cell := &b.cells[1]
	found: Line
	for line in part.lines[box.line_first:box.line_end] {
		if part.paras[line.para].src == cell {
			found = line
			break
		}
	}
	y := part.top + f64(found.top + found.height / 2)
	left_blank := column_left(frame, b, 0) + pad_x + 2
	testing.expect(t, left_blank < found.x)
	testing.expect(t, text_at(&f.page, left_blank, y))
}
