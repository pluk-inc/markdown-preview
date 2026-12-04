package layout

import "../base"
import "../document"
import "../text"
import "core:fmt"
import "core:math"
import "core:slice"
import "core:strings"
import "core:testing"
import "core:unicode/utf8"

// The header of the card of a code block in a fence: its label, and the
// place of the code below it.

// The line of the label of the box of a block, and the first line of
// its code.
@(private = "file")
header_of :: proc(part: ^Part, slot: int) -> (label: Line, has_label: bool, first: Line, card: Decor) {
	box := part.boxes[slot]
	card = part.decor[box.decor_first]
	for line in part.lines[box.line_first:box.line_end] {
		para := part.paras[line.para]
		if para.unsourced == .Label {
			label, has_label = line, true
		}
		if para.src != nil {
			first = line
			break
		}
	}
	return
}

@(test)
test_the_card_of_code_in_a_fence_has_its_language_at_the_top :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "```Swift title=\"a.swift\"\nlet a = 1\nlet b = 2\n```\n")
	defer code_teardown(&f)
	part := &f.page.parts[0]
	b := &f.doc.parts[0].blocks[0]
	// As the document has it, in small letters, with no other word of
	// the line of the fence.
	testing.expect_value(t, code_label(b), "swift")
	label, has_label, first, card := header_of(part, 0)
	testing.expect(t, has_label)
	para := part.paras[label.para]
	testing.expect(t, para.src == nil)
	testing.expect_value(t, para.size, 11)
	testing.expect_value(t, para.line_height, 14)
	// The row of the header is 28 points high, 8 points below the top
	// of the card, and the line of the label is in its middle; the code
	// starts 8 points below the row.
	testing.expect_value(t, label.x, card.x + 16)
	testing.expect_value(t, label.top, card.y + 8 + 7)
	testing.expect_value(t, label.height, 14)
	testing.expect_value(t, first.x, card.x + 16)
	testing.expect_value(t, first.top, card.y + 44)
	height := part.paras[first.para].line_height
	testing.expect_value(t, card.h, 44 + 2 * height + CODE_PAD)
	// In the soft color, in the font of the text.
	colors := shown_colors(&f.page, true)
	testing.expect(t, len(colors) > 5)
	for color in colors[:min(5, len(colors))] {
		testing.expect_value(t, color, SOFT)
	}
	without := shown_colors(&f.page)
	testing.expect_value(t, len(colors) - len(without), 5)
	// For a host.
	place, placed := code_label_place(&f.page, {0, b.source})
	testing.expect(t, placed)
	testing.expect_value(t, place.left, label.x)
	testing.expect_value(t, place.top, part.top + f64(label.top))
	testing.expect_value(t, place.height, 14)
	testing.expect_value(t, place.room, card.w - 16 - 68)
}

@(test)
test_code_in_a_fence_with_no_language_has_the_label_code :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "```\nlet a = 1\n```\n\n~~~\n~~~\n")
	defer code_teardown(&f)
	part := &f.page.parts[0]
	for slot in 0 ..< 2 {
		testing.expect_value(t, code_label(&f.doc.parts[0].blocks[slot]), "code")
		label, has_label, _, card := header_of(part, slot)
		testing.expect(t, has_label)
		testing.expect_value(t, label.top, card.y + 15)
		testing.expect_value(t, label.line.width, text.text_width("code", font(&f.page, .Regular, 11)))
	}
	// Code with no line has the room of one line below its header.
	card := part.decor[part.boxes[1].decor_first]
	testing.expect_value(t, card.h, 44 + math.round(f.page.m.code_size * CODE_LINE_HEIGHT) + CODE_PAD)
	x, top, _, _, ok := caret_place(&f.page, {block = 1})
	testing.expect(t, ok)
	testing.expect_value(t, x, card.x + 16)
	testing.expect_value(t, top, card.y + 44)
}

@(test)
test_code_by_its_indent_has_no_header :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "Text\n\n    let a = 1\n")
	defer code_teardown(&f)
	part := &f.page.parts[0]
	_, has_label, first, card := header_of(part, 1)
	testing.expect(t, !has_label)
	testing.expect_value(t, first.top, card.y + CODE_PAD)
	_, placed := code_label_place(&f.page, {0, f.doc.parts[0].blocks[1].source})
	testing.expect(t, !placed)
}

@(test)
test_the_header_of_code_in_a_quote_and_in_a_list :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "> ```json\n> {}\n> ```\n\n1. ```bash\n   ls\n   ```\n\n- text\n\n  ```\n\n  later\n  ```\n")
	defer code_teardown(&f)
	part := &f.page.parts[0]
	testing.expect_value(t, check(&f.page), "")
	wide := part.decor[part.boxes[0].decor_first]
	for slot in ([]int{0, 1, 3}) {
		label, has_label, first, card := header_of(part, slot)
		testing.expect(t, has_label)
		// The card stands in with its block, and the label with it.
		testing.expect(t, card.x > f.page.column_x)
		testing.expect_value(t, label.x, card.x + 16)
		testing.expect_value(t, label.top, card.y + 15)
		testing.expect(t, first.top >= card.y + 44)
		testing.expect(t, card.x + card.w == wide.x + wide.w)
	}
	// The number of the item is beside the first line of the code, not
	// beside the label.
	box := part.boxes[1]
	number := part.lines[box.line_first]
	_, _, first, _ := header_of(part, 1)
	testing.expect(t, part.paras[number.para].unsourced != .Label)
	testing.expect_value(t, number.top, first.top)
	// The code that starts with an empty line: its first line is one
	// line below the header.
	_, _, later, card := header_of(part, 3)
	testing.expect_value(t, later.top, card.y + 44 + part.paras[later.para].line_height)
}

@(test)
test_the_label_is_no_text_of_the_document :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "```swift\nlet a = 1\n```\n")
	defer code_teardown(&f)
	part := &f.page.parts[0]
	label, _, first, card := header_of(part, 0)
	// No text is at the point of the label, and the caret of the start
	// of the code is in the first line of the code.
	x, y := label.x + 4, part.top + f64(label.top + label.height / 2)
	testing.expect(t, !text_at(&f.page, x, y))
	testing.expect(t, text_at(&f.page, first.x + 4, part.top + f64(first.top + 2)))
	_, top, _, _, ok := caret_place(&f.page, {block = 0})
	testing.expect(t, ok)
	testing.expect_value(t, top, first.top)
	// The label is at that point for a host, in the row of the header
	// only, and not far beside its text.
	_, key, on_label := code_label_at(&f.page, x, y)
	testing.expect(t, on_label)
	testing.expect_value(t, key, Code_Key{0, f.doc.parts[0].blocks[0].source})
	_, _, on_label = code_label_at(&f.page, label.x + label.line.width + 20, y)
	testing.expect(t, !on_label)
	_, _, on_label = code_label_at(&f.page, x, part.top + f64(card.y + 4))
	testing.expect(t, !on_label)
	_, _, on_label = code_label_at(&f.page, first.x + 4, part.top + f64(first.top + 2))
	testing.expect(t, !on_label)
	// The card is the card of the block at the label too.
	_, on_card := code_block_at(&f.page, x, y)
	testing.expect(t, on_card)
	// All of the document is selected with no quad on the row of the
	// header.
	rects: [dynamic]base.Quad
	defer delete(rects)
	selection_quads(&f.page, document.select_all(&f.doc), 0, 1e30, 1, 0, &rects)
	testing.expect(t, len(rects) > 0)
	for quad in rects {
		testing.expect(t, quad.pos.y >= card.y + 44)
	}
}

@(test)
test_a_long_label_is_cut_at_the_room_of_the_buttons :: proc(t: ^testing.T) {
	f: Code_Fixture
	name := strings.repeat("language", 12)
	defer delete(name)
	code_setup(&f, fmt.tprintf("```%s\nlet a = 1\n```\n", name), 400)
	defer code_teardown(&f)
	part := &f.page.parts[0]
	b := &f.doc.parts[0].blocks[0]
	label, has_label, _, card := header_of(part, 0)
	testing.expect(t, has_label)
	room := card.w - 16 - 68
	testing.expect_value(t, part.paras[label.para].limit, room)
	testing.expect(t, label.line.width <= room)
	testing.expect(t, label.line.width > room - 20)
	shown := code_label_cut(code_label(b), font(&f.page, .Regular, 11), room)
	testing.expect(t, strings.has_suffix(shown, "…"))
	testing.expect(t, strings.has_prefix(name, shown[:len(shown) - len("…")]))
	// The longest start that fits: one more letter does not.
	face := font(&f.page, .Regular, 11)
	testing.expect(t, text.text_width(shown, face) <= room)
	more := strings.concatenate({name[:len(shown) - len("…") + 1], "…"}, context.temp_allocator)
	testing.expect(t, text.text_width(more, face) > room)
	// A name of 100 KB, also of characters of more than one byte, is
	// cut in a few steps and not in one for each of its characters.
	for unit in ([]string{"language", "языки", "言語"}) {
		long := strings.repeat(unit, 100_000 / len(unit), context.temp_allocator)
		cut := code_label_cut(long, face, room)
		start := cut[:len(cut) - len("…")]
		testing.expect(t, strings.has_suffix(cut, "…") && strings.has_prefix(long, start))
		testing.expect(t, len(start) > 0 && utf8.valid_string(start))
		testing.expect(t, text.text_width(cut, face) <= room)
		next := len(start) + 1
		for next < len(long) && long[next] & 0xC0 == 0x80 {
			next += 1
		}
		testing.expect(t, text.text_width(strings.concatenate({long[:next], "…"}, context.temp_allocator), face) > room)
	}
	// One line, whatever its length.
	box := part.boxes[0]
	labels := 0
	for line in part.lines[box.line_first:box.line_end] {
		labels += part.paras[line.para].unsourced == .Label ? 1 : 0
	}
	testing.expect_value(t, labels, 1)
	// A name that fits is whole.
	width := text.text_width(name, font(&f.page, .Regular, 11))
	wide: Code_Fixture
	code_setup(&wide, fmt.tprintf("```%s\nlet a = 1\n```\n", name), 2000)
	defer code_teardown(&wide)
	whole, _, _, _ := header_of(&wide.page.parts[0], 0)
	testing.expect_value(t, whole.line.width, width)
}

@(test)
test_the_estimate_of_code_in_a_fence_has_its_header :: proc(t: ^testing.T) {
	f: Code_Fixture
	source := "```swift\nlet a = 1\nlet b = 2\n```\n\n    by indent\n"
	f.doc = document.parse_owned(slice.clone(transmute([]u8)source), nil)
	size: f32 = 15
	f.style = base.Style {
		body_font    = text.font_system(.Regular, size),
		bold_font    = text.font_system(.Bold, size),
		heading_font = text.font_system(.Semibold, size),
		code_font    = text.font_system(.Mono, size),
		body_size    = f64(size),
		line_height  = 1.6,
		page_padding = 40,
	}
	defer code_teardown(&f)
	begin(&f.page, &f.doc, f.style, 600)
	// With no layout: the height of the page is the one that the layout
	// gives it then.
	estimated := f.page.content_height
	fenced := estimate_block(&f.page, &f.doc.parts[0].blocks[0], true)
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, f.page.content_height, estimated)
	box := f.page.parts[0].boxes[0]
	testing.expect_value(t, fenced, box.bottom - box.top)
}

@(test)
test_an_edit_in_code_keeps_its_header :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "Text\n\n```swift\nlet a = 1\n```\n\nAfter\n")
	defer code_teardown(&f)
	part := &f.page.parts[0]
	before, _, first, _ := header_of(part, 1)
	// A character in the code, then a line: the label is where it was,
	// and the paragraph below went down by one line.
	at := strings.index(string(f.doc.source), "1")
	apply_change(&f.page, document.apply(&f.doc, {at, at, "0"}))
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	part = &f.page.parts[0]
	label, has_label, again, _ := header_of(part, 1)
	testing.expect(t, has_label)
	testing.expect_value(t, [2]f32{label.x, label.top}, [2]f32{before.x, before.top})
	testing.expect_value(t, again.top, first.top)
	below := part.boxes[2].top
	apply_change(&f.page, document.apply(&f.doc, {at, at, "\n"}))
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	part = &f.page.parts[0]
	label, has_label, _, _ = header_of(part, 1)
	testing.expect(t, has_label)
	testing.expect_value(t, [2]f32{label.x, label.top}, [2]f32{before.x, before.top})
	testing.expect_value(t, part.boxes[2].top, below + part.paras[first.para].line_height)
	// Another language in the line of the fence: another label.
	source := string(f.doc.source)
	at = strings.index(source, "swift")
	apply_change(&f.page, document.apply(&f.doc, {at, at + len("swift"), "Go"}))
	lay_out(&f.page, -1e30, 1e30, 0)
	testing.expect_value(t, check(&f.page), "")
	part = &f.page.parts[0]
	label, has_label, _, _ = header_of(part, 1)
	testing.expect(t, has_label)
	testing.expect_value(t, label.line.width, text.text_width("go", font(&f.page, .Regular, 11)))
}

@(test)
test_the_header_of_code_has_the_zoom_of_the_page :: proc(t: ^testing.T) {
	f: Code_Fixture
	code_setup(&f, "```swift\nlet a = 1\n```\n", 900, zoom = 1.5)
	defer code_teardown(&f)
	part := &f.page.parts[0]
	label, has_label, first, card := header_of(part, 0)
	testing.expect(t, has_label)
	testing.expect_value(t, part.paras[label.para].size, 16.5)
	testing.expect_value(t, label.height, 21)
	// 8 + 7 points and 44 points, by the zoom, in whole points.
	testing.expect_value(t, label.top, card.y + 23)
	testing.expect_value(t, first.top, card.y + 66)
	testing.expect_value(t, label.x, card.x + CODE_PAD)
}

// The label has its glyphs again after its shaped text was released, the
// cut one too.
@(test)
test_a_released_label_has_the_same_text_again :: proc(t: ^testing.T) {
	f: Code_Fixture
	name := strings.repeat("language", 12)
	defer delete(name)
	code_setup(&f, fmt.tprintf("```%s\nlet a = 1\n```\n", name), 400)
	defer code_teardown(&f)
	before := shown_colors(&f.page, true)
	width := f.page.parts[0].lines[f.page.parts[0].boxes[0].line_first].line.width
	keep(&f.page, -20, -10)
	testing.expect(t, f.page.parts[0].paras[0].handle == nil)
	after := shown_colors(&f.page, true)
	testing.expect_value(t, len(after), len(before))
	testing.expect_value(t, f.page.parts[0].lines[f.page.parts[0].boxes[0].line_first].line.width, width)
}
