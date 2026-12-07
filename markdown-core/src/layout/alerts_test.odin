package layout

import "../base"
import "../document"
import "../text"
import "core:testing"

// A layout of a source, with its records checked.
@(private = "file")
alert_layout :: proc(t: ^testing.T, source: string, f: proc(t: ^testing.T, l: ^Layout)) {
	doc := document.parse(source)
	defer document.destroy(&doc)
	style := base.Style {
		body_font       = text.font_system(.Regular, 15),
		bold_font       = text.font_system(.Bold, 15),
		heading_font    = text.font_system(.Semibold, 15),
		code_font       = text.font_system(.Mono, 15),
		body_size       = 15,
		line_height     = 1.6,
		page_padding    = 40,
		code_background = {7, 7, 7, 255},
		code_block      = {3, 3, 3, 255},
	}
	defer for font in ([4]base.Font{style.body_font, style.bold_font, style.heading_font, style.code_font}) {
		text.font_release(font)
	}
	l: Layout
	begin(&l, &doc, style, 600)
	defer destroy(&l)
	lay_out(&l, -1e30, 1e9, 0)
	testing.expect_value(t, check(&l), "")
	f(t, &l)
}

// The records of a kind in the box of a block.
@(private = "file")
records_of :: proc(l: ^Layout, slot: int, kind: Decor_Kind) -> [dynamic]Decor {
	box := l.parts[0].boxes[slot]
	out := make([dynamic]Decor, context.temp_allocator)
	for d in l.parts[0].decor[box.decor_first:box.decor_end] {
		if d.kind == kind {
			append(&out, d)
		}
	}
	return out
}

// An alert of three blocks (its title and two paragraphs) is one card: a
// slice for each block, the slices meeting, round at the top of the first
// and the bottom of the last only. Its text is inside the padding of the
// card, in the color of text; its title has the icon and the color of
// its kind.
@(test)
test_an_alert_is_one_card_with_an_icon_and_a_title :: proc(t: ^testing.T) {
	alert_layout(t, "> [!WARNING]\n> One.\n>\n> Two.\n", proc(t: ^testing.T, l: ^Layout) {
		part := &l.parts[0]
		testing.expect_value(t, len(part.boxes), 3)
		slices: [3]Decor
		for slot in 0 ..< 3 {
			cards := records_of(l, slot, .Card)
			if !testing.expect_value(t, len(cards), 1) {
				return
			}
			slices[slot] = cards[0]
			testing.expect_value(t, cards[0].x, l.column_x)
			testing.expect_value(t, cards[0].w, l.column)
		}
		testing.expect_value(t, slices[0].corners, bit_set[Corner;u8]{.Top_Left, .Top_Right})
		testing.expect_value(t, slices[1].corners, bit_set[Corner;u8]{})
		testing.expect_value(t, slices[2].corners, bit_set[Corner;u8]{.Bottom_Left, .Bottom_Right})
		for slot in 0 ..< 2 {
			testing.expect(t, abs(slices[slot].y + slices[slot].h - slices[slot + 1].y) < 0.01)
		}
		// The padding above the title and below the last text.
		testing.expect(t, abs(part.boxes[0].top - slices[0].y - ALERT_PAD_Y) < 0.01)
		last := part.lines[part.boxes[2].line_end - 1]
		testing.expect(t, abs(slices[2].y + slices[2].h - (last.top + last.height) - ALERT_PAD_Y) < 0.01)
		// The icon, and the title of its type in the color of its kind.
		icons := records_of(l, 0, .Icon)
		testing.expect(t, len(icons) == 1 && icons[0].icon == .Warning && icons[0].x == l.column_x + ALERT_PAD_X)
		title := part.paras[part.lines[part.boxes[0].line_first].para]
		testing.expect_value(t, title.tint, u8(document.Alert_Kind.Warning) + 1)
		testing.expect(t, title.src == nil && title.heading)
		// The body: inside the padding, not soft as a quote is.
		body := part.lines[part.boxes[1].line_first]
		testing.expect_value(t, body.x, l.column_x + ALERT_PAD_X)
		testing.expect(t, !part.paras[body.para].quote && part.paras[body.para].tint == 0)
		testing.expect(t, abs(part.boxes[1].top - part.boxes[0].bottom - ALERT_TITLE_GAP) < 0.01)
	})
}

// A title of its own is text of the block, after the icon; code in an
// alert has its own card first in its box, and a slice of the alert's.
@(test)
test_an_alert_with_a_title_and_code :: proc(t: ^testing.T) {
	alert_layout(t, "> [!faq]- Why?\n> ```\n> code\n> ```\n", proc(t: ^testing.T, l: ^Layout) {
		part := &l.parts[0]
		title := part.paras[part.lines[part.boxes[0].line_first].para]
		testing.expect(t, title.src != nil && title.tint == u8(document.Alert_Kind.Question) + 1)
		testing.expect_value(t, part.lines[part.boxes[0].line_first].x, l.column_x + ALERT_PAD_X + alert_icon_room(l))
		code := part.boxes[1]
		testing.expect_value(t, part.decor[code.decor_first].kind, Decor_Kind.Fill)
		testing.expect_value(t, len(records_of(l, 1, .Card)), 1)
		// The card of the code is inside the padding of the alert.
		testing.expect_value(t, part.decor[code.decor_first].x, l.column_x + ALERT_PAD_X)
	})
}

// A title of the type that is longer than the room of the card wraps, and
// the body starts below its last line, in the card.
@(test)
test_a_long_type_title_wraps_above_the_body :: proc(t: ^testing.T) {
	alert_layout(t, "> [!averyveryverylongtypenamethatcannotfit-in-one-line-of-the-card-of-this-alert-at-all-ok]\n> Body.\n", proc(t: ^testing.T, l: ^Layout) {
		part := &l.parts[0]
		title := part.boxes[0]
		testing.expect(t, title.line_end - title.line_first > 1)
		last := part.lines[title.line_end - 1]
		for line in part.lines[title.line_first:title.line_end] {
			testing.expect(t, line.x + line.line.width <= l.column_x + l.column - ALERT_PAD_X + 0.01)
		}
		testing.expect(t, part.lines[part.boxes[1].line_first].top >= last.top + last.height)
	})
}

// A list right after the title is near it, as any first block of the body.
@(test)
test_a_list_after_the_title_is_near_it :: proc(t: ^testing.T) {
	alert_layout(t, "> [!NOTE]\n> - an item\n", proc(t: ^testing.T, l: ^Layout) {
		boxes := l.parts[0].boxes
		testing.expect(t, abs(boxes[1].top - boxes[0].bottom - ALERT_TITLE_GAP) < 0.01)
	})
}
