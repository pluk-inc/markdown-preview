package layout

import "../base"
import "../document"
import "../text"
import "core:math"
import "core:strings"
import "core:testing"

// A layout of a source, with its records checked.
@(private = "file")
alert_layout :: proc(t: ^testing.T, source: string, f: proc(t: ^testing.T, l: ^Layout), zoom: f64 = 1, heading: cstring = "") {
	doc := document.parse(source)
	defer document.destroy(&doc)
	size := f32(15 * zoom)
	style := base.Style {
		body_font       = text.font_system(.Regular, size),
		bold_font       = text.font_system(.Bold, size),
		heading_font    = heading == "" ? text.font_system(.Semibold, size) : text.font_named(heading, size),
		code_font       = text.font_system(.Mono, size),
		body_size       = f64(size),
		line_height     = 1.6,
		page_padding    = 40,
		code_background = {7, 7, 7, 255},
		code_block      = {3, 3, 3, 255},
		zoom            = zoom,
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
		testing.expect(t, len(icons) == 1 && icons[0].icon == Icon(document.Alert_Kind.Warning) && icons[0].x == l.column_x + ALERT_PAD_X)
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

@(test)
test_an_alert_uses_its_localized_default_title :: proc(t: ^testing.T) {
	alert_layout(t, "> [!WARNING]-\n> Content.\n\n> [!custom]\n> Other.\n", proc(t: ^testing.T, l: ^Layout) {
		l.alert_titles["warning"] = "Avertissement"
		defer delete(l.alert_titles)
		testing.expect_value(t, marker_text(l, 0, 0), "Avertissement")
		testing.expect_value(t, marker_text(l, 0, 2), "Custom")
	})
}

// A title of its own is text of the block, after the icon; code in an
// alert has its own card first in its box, and a slice of the alert's.
@(test)
test_an_alert_with_a_title_and_code :: proc(t: ^testing.T) {
	alert_layout(t, "> [!faq]+ Why?\n> ```\n> code\n> ```\n", proc(t: ^testing.T, l: ^Layout) {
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

// The icon and the chevron of a title have their middle at the middle of
// its capital letters as the line is shaped, in the system font and in
// Palatino, whose letters stand higher in a line.
@(test)
test_the_icon_is_at_the_middle_of_the_capitals_of_the_title :: proc(t: ^testing.T) {
	check :: proc(t: ^testing.T, l: ^Layout) {
		part := &l.parts[0]
		line := part.lines[part.boxes[0].line_first]
		cap_height := text.font_cap_height(font(l, .Semibold, alert_title_size(l)))
		middle := line_baseline(line.top, line.height, line.line.ascent, line.line.descent) - cap_height / 2
		icons := records_of(l, 0, .Icon)
		if !testing.expect_value(t, len(icons), 2) {
			return
		}
		for icon in icons {
			testing.expect(t, abs(icon.y + icon.h / 2 - middle) < 0.01)
		}
	}
	for heading in ([2]cstring{"", "Palatino-Bold"}) {
		alert_layout(t, "> [!NOTE]+ Look\n> body\n", check, heading = heading)
	}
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

// A closed alert shows its title only: its card is one slice, round at
// its four corners, with its padding below the title; the blocks of its
// body have boxes of no height with no records, and the block after it
// is where it is after a card. The chevron after the title points right.
@(test)
test_a_closed_alert_shows_its_title_only :: proc(t: ^testing.T) {
	alert_layout(t, "> [!faq]- Why?\n> Because.\n>\n> More.\n\nAfter\n", proc(t: ^testing.T, l: ^Layout) {
		part := &l.parts[0]
		if !testing.expect_value(t, len(part.boxes), 4) {
			return
		}
		cards := records_of(l, 0, .Card)
		if !testing.expect_value(t, len(cards), 1) {
			return
		}
		testing.expect_value(t, cards[0].corners, bit_set[Corner;u8]{.Top_Left, .Top_Right, .Bottom_Left, .Bottom_Right})
		title := part.lines[part.boxes[0].line_end - 1]
		testing.expect(t, abs(cards[0].y + cards[0].h - (title.top + title.height) - ALERT_PAD_Y) < 0.01)
		for slot in 1 ..< 2 {
			box := part.boxes[slot]
			testing.expect(t, box.top == box.bottom && box.top == part.boxes[0].bottom)
			testing.expect(t, box.line_first == box.line_end && box.decor_first == box.decor_end && box.para_first == box.para_end)
		}
		// The empty line after the hidden last block is a line after the
		// alert: it shows below the card, and is the space above the
		// block after it.
		testing.expect_value(t, part.boxes[2].bottom - part.boxes[2].top, empty_height(l))
		testing.expect_value(t, part.boxes[3].top, part.boxes[2].bottom)
		icons := records_of(l, 0, .Icon)
		if testing.expect_value(t, len(icons), 2) {
			testing.expect_value(t, icons[1].icon, ICON_CLOSED)
			testing.expect(t, icons[1].x >= title.x + title.line.width && icons[1].x + icons[1].w <= l.column_x + l.column - ALERT_PAD_X + 0.01)
		}
		testing.expect(t, block_hidden(l, 1, document.block_at(l.doc, 1)) && !block_hidden(l, 0, document.block_at(l.doc, 0)) && !block_hidden(l, 3, document.block_at(l.doc, 3)))
	})
}

// A click opens a closed alert and closes an open one: the page is then
// as the page of the same alert with the other mark, and the state stays
// with the title block through a change of the document above it.
@(test)
test_an_alert_opens_and_closes :: proc(t: ^testing.T) {
	heights :: proc(l: ^Layout) -> [4]f32 {
		boxes := l.parts[0].boxes
		// Of the text of each block: the empty line after the last block
		// of the alert shows when it is closed too.
		return {text_height(l, 0, boxes[0]), text_height(l, 1, boxes[1]), text_height(l, 2, boxes[2]), boxes[3].top}
	}
	@(static) open, closed: [4]f32
	alert_layout(t, "> [!faq]+ Why?\n> Because.\n>\n> More.\n\nAfter\n", proc(t: ^testing.T, l: ^Layout) {
		open = heights(l)
		icons := records_of(l, 0, .Icon)
		testing.expect(t, len(icons) == 2 && icons[1].icon == ICON_OPEN)
		testing.expect(t, open[1] > 0 && open[2] > 0)
		// The title of an alert with a mark, at a point of its line.
		title, on := fold_at(l, l.column_x + ALERT_PAD_X + 2, l.parts[0].top + f64(l.parts[0].boxes[0].top) + 2)
		testing.expect(t, on && title == 0)
		_, on = fold_at(l, l.column_x + ALERT_PAD_X + 2, l.parts[0].top + f64(l.parts[0].boxes[1].top) + 2)
		testing.expect(t, !on)
		// Each change of a fold is counted: an accessibility client then
		// makes its tree again, with other blocks hidden.
		changes := l.shape_changes
		testing.expect(t, fold_toggle(l, 0))
		testing.expect_value(t, l.shape_changes, changes + 1)
		testing.expect_value(t, check(l), "")
		closed = heights(l)
		testing.expect(t, closed[1] == 0 && closed[2] == 0 && closed[3] < open[3])
		testing.expect(t, fold_toggle(l, 0))
		testing.expect_value(t, check(l), "")
		testing.expect_value(t, heights(l), open)
		testing.expect_value(t, len(l.folds), 0)
	})
	alert_layout(t, "> [!faq]- Why?\n> Because.\n>\n> More.\n\nAfter\n", proc(t: ^testing.T, l: ^Layout) {
		testing.expect_value(t, heights(l), closed)
		// An editor shows it open, and a reader as it was.
		changes := l.shape_changes
		testing.expect(t, folds_show_all(l, true))
		testing.expect(t, l.shape_changes > changes)
		testing.expect_value(t, check(l), "")
		testing.expect_value(t, heights(l), open)
		_, on := fold_at(l, l.column_x + ALERT_PAD_X + 2, l.parts[0].top + f64(l.parts[0].boxes[0].top) + 2)
		testing.expect(t, !on && !fold_toggle(l, 0))
		testing.expect(t, folds_show_all(l, false))
		testing.expect_value(t, heights(l), closed)
		testing.expect(t, fold_toggle(l, 0))
		testing.expect_value(t, heights(l), open)
		// A block more above it: the state is at the new number.
		folds_moved(l, {first = 0, removed = 0, added = 2})
		open_now, has := l.folds[2]
		testing.expect(t, has && open_now && len(l.folds) == 1)
	})
}

// A closed alert that is the last thing of a quote: its title ends the
// bar of the quote too, as its last block does when it shows. And an
// alert with no mark does not fold.
@(test)
test_a_closed_alert_ends_the_containers_around_it :: proc(t: ^testing.T) {
	alert_layout(t, "> Quote.\n>\n> > [!note]- Title\n> > Body.\n\nAfter\n", proc(t: ^testing.T, l: ^Layout) {
		bars := records_of(l, 1, .Bar)
		cards := records_of(l, 1, .Card)
		if !testing.expect(t, len(bars) == 1 && len(cards) == 1) {
			return
		}
		testing.expect(t, .Bottom_Left in bars[0].corners && .Top_Left not_in bars[0].corners)
		testing.expect(t, abs(bars[0].y + bars[0].h - (cards[0].y + cards[0].h)) < 0.01)
		testing.expect_value(t, len(records_of(l, 2, .Bar)), 0)
	})
	alert_layout(t, "> [!NOTE] Title\n> Body.\n", proc(t: ^testing.T, l: ^Layout) {
		testing.expect_value(t, len(records_of(l, 0, .Icon)), 1)
		_, on := fold_at(l, l.column_x + ALERT_PAD_X + 2, l.parts[0].top + f64(l.parts[0].boxes[0].top) + 2)
		testing.expect(t, !on && !fold_toggle(l, 0))
	})
}

// A match of Find in the body of a closed alert opens it, and each
// closed alert around it.
@(test)
test_a_block_in_a_closed_alert_shows_for_find :: proc(t: ^testing.T) {
	alert_layout(t, "> [!faq]- Outer\n> One.\n>\n> > [!note]- Inner\n> > Two.\n\nAfter\n", proc(t: ^testing.T, l: ^Layout) {
		boxes := l.parts[0].boxes
		testing.expect(t, text_height(l, 1, boxes[1]) == 0 && text_height(l, 3, boxes[3]) == 0)
		testing.expect(t, !fold_reveal(l, 4) && !fold_reveal(l, 0))
		testing.expect(t, fold_reveal(l, 3))
		testing.expect_value(t, check(l), "")
		boxes = l.parts[0].boxes
		testing.expect(t, text_height(l, 1, boxes[1]) > 0 && text_height(l, 2, boxes[2]) > 0 && text_height(l, 3, boxes[3]) > 0)
		testing.expect(t, !fold_reveal(l, 3))
	})
}

// A change of the document that reaches only the title of an alert, or
// only its last block: the blocks of the alert that the change did not
// reach show as the title says now, and a closed title ends what the new
// last block ends.
@(test)
test_a_change_in_an_alert_reaches_its_other_blocks :: proc(t: ^testing.T) {
	alert_layout(t, "Before\n\n> [!faq]- Why?\n> Because.\n>\n> More.\n\nAfter\n", proc(t: ^testing.T, l: ^Layout) {
		edit :: proc(l: ^Layout, at: int, text: string) {
			change := document.apply(l.doc, {at, at + 1, text})
			folds_moved(l, change)
			apply_change(l, change)
			lay_out(l, -1e30, 1e9, 0)
		}
		boxes := l.parts[0].boxes
		testing.expect(t, text_height(l, 2, boxes[2]) == 0 && text_height(l, 3, boxes[3]) == 0)
		// The mark of the title is a plus now: only that block changed.
		edit(l, strings.index(string(l.doc.source), "]-") + 1, "+")
		testing.expect_value(t, check(l), "")
		boxes = l.parts[0].boxes
		testing.expect(t, text_height(l, 2, boxes[2]) > 0 && text_height(l, 3, boxes[3]) > 0)
		// And a minus again.
		edit(l, strings.index(string(l.doc.source), "]+") + 1, "-")
		testing.expect_value(t, check(l), "")
		boxes = l.parts[0].boxes
		testing.expect(t, text_height(l, 2, boxes[2]) == 0 && text_height(l, 3, boxes[3]) == 0)
		// The reader opened it; a change of its last block keeps that.
		testing.expect(t, fold_toggle(l, 1))
		edit(l, strings.index(string(l.doc.source), "More"), "m")
		testing.expect_value(t, check(l), "")
		boxes = l.parts[0].boxes
		testing.expect(t, text_height(l, 2, boxes[2]) > 0 && text_height(l, 3, boxes[3]) > 0)
	})
}

// The body of an alert that slides: the page below its range, moved up by
// the height of the range, is where the layout of the closed alert has
// it, so the last frame of a slide and the frame after it are the same.
@(test)
test_the_body_of_an_alert_is_what_a_closed_one_leaves_out :: proc(t: ^testing.T) {
	sources := []string {
		"Before\n\n> [!faq]+ Why?\n> Because.\n>\n> - item\n>\n> ```\n> code\n> ```\n>\n> More.\n\nAfter\n",
		"> Quote.\n>\n> > [!note]+ Title\n> > Body.\n> >\n> > > Deeper.\n\nAfter\n",
		"> [!tip]+ T\n> Body.\n\n# After\n",
		"<details open>\n<summary>S</summary>\n\n### H\n\nBody.\n\n<details>\n<summary>In</summary>\n\nDeep.\n\n</details>\n\n</details>\n\n## After\n",
		"<details open>\n<summary>S</summary>\n\nBody.\n</details>\n\nAfter\n",
	}
	for source in sources {
		alert_layout(t, source, proc(t: ^testing.T, l: ^Layout) {
			title := 0
			for !folds(document.block_at(l.doc, title)) {
				title += 1
			}
			after := l.doc.count - 1
			fold_body_lay(l, title)
			top, bottom, ok := fold_body(l, title)
			testing.expect(t, ok && bottom > top)
			open := l.parts[0].top + f64(l.parts[0].boxes[after].top)
			testing.expect(t, fold_toggle(l, title))
			closed := l.parts[0].top + f64(l.parts[0].boxes[after].top)
			testing.expectf(t, abs(open - (bottom - top) - closed) < 0.01, "open %v less %v is not %v", open, bottom - top, closed)
		})
	}
}

@(test)
test_a_title_that_changes_in_its_place_keeps_what_the_reader_did :: proc(t: ^testing.T) {
	alert_layout(t, "> [!faq]- Why?\n> Because.\n\nAfter\n", proc(t: ^testing.T, l: ^Layout) {
		testing.expect(t, fold_toggle(l, 0))
		testing.expect(t, !alert_closed(l, 0, document.block_at(l.doc, 0)))
		// The marks of the title at the caret: the same block, made again.
		folds_moved(l, {first = 0, removed = 1, added = 1, count = l.doc.count})
		testing.expect(t, !alert_closed(l, 0, document.block_at(l.doc, 0)))
	})
}

@(test)
test_an_editor_opens_each_closed_alert :: proc(t: ^testing.T) {
	alert_layout(t, "> [!faq]- One\n> Body one.\n\nBetween\n\n> [!tip]- Two\n> Body two.\n\n> [!note]- Three\n> Body three.\n", proc(t: ^testing.T, l: ^Layout) {
		closed := l.parts[0].top + f64(l.parts[0].boxes[l.doc.count - 1].bottom)
		testing.expect(t, folds_show_all(l, true))
		for block in 0 ..< l.doc.count {
			box := l.parts[0].boxes[block]
			testing.expectf(t, box.bottom > box.top, "block %v has no height in an editor", block)
		}
		testing.expect(t, l.parts[0].top + f64(l.parts[0].boxes[l.doc.count - 1].bottom) > closed)
	})
}

// The padding of the card of an alert and of a code block is larger with
// the zoom of the page, as the text is.
@(test)
test_the_padding_of_an_alert_and_of_a_code_block_has_the_zoom :: proc(t: ^testing.T) {
	alert_layout(t, "> [!NOTE]\n> One.\n", proc(t: ^testing.T, l: ^Layout) {
		part := &l.parts[0]
		cards := records_of(l, 0, .Card)
		if !testing.expect_value(t, len(cards), 1) {
			return
		}
		testing.expect(t, abs(part.boxes[0].top - cards[0].y - 2 * ALERT_PAD_Y) < 0.01)
		testing.expect_value(t, part.lines[part.boxes[1].line_first].x, l.column_x + 2 * ALERT_PAD_X)
		testing.expect(t, abs(part.boxes[1].top - part.boxes[0].bottom - 2 * ALERT_TITLE_GAP) < 0.01)
	}, 2)
	alert_layout(t, "```\ncode\n```\n", proc(t: ^testing.T, l: ^Layout) {
		part := &l.parts[0]
		box := part.boxes[0]
		line := part.lines[box.line_first]
		testing.expect_value(t, line.x, part.decor[box.decor_first].x + 2 * CODE_PAD)
		testing.expect(t, abs(line.top - box.top - 2 * CODE_PAD) < 1)
	}, 2)
}

// A selection over a closed alert: the title, the empty line after the
// alert, which shows below its card (not over the title), and the text
// after it.
@(test)
test_a_selection_over_a_closed_alert_marks_the_empty_line_below_it :: proc(t: ^testing.T) {
	alert_layout(t, "> [!faq]- Why?\n> Because.\n>\n> More.\n\nAfter\n", proc(t: ^testing.T, l: ^Layout) {
		testing.expect(t, document.block_at(l.doc, 2).empties > 0)
		testing.expect(t, block_hidden(l, 2, document.block_at(l.doc, 2)))
		quads: [dynamic]base.Quad
		defer delete(quads)
		selection_quads(l, document.select_all(l.doc), -1e30, 1e30, 1, 0, &quads)
		testing.expect_value(t, len(quads), 3)
		if len(quads) == 3 {
			title := l.parts[0].boxes[0]
			testing.expect(t, quads[1].pos.y >= math.round(title.bottom))
		}
	})
}

// A "<details>" as a browser shows it: a chevron at the left of its
// summary, in the look of the text of the page, no card and no bar, its
// body at the left of the column. Closed, it shows its summary only; a
// click opens it. With no summary, the title is the word of the host.
@(test)
test_details_fold_as_a_browser_shows_them :: proc(t: ^testing.T) {
	alert_layout(t, "<details>\n<summary>Why?</summary>\n\nBecause.\n\n</details>\n\nAfter\n", proc(t: ^testing.T, l: ^Layout) {
		part := &l.parts[0]
		if !testing.expect_value(t, len(part.boxes), 3) {
			return
		}
		for slot in 0 ..< 3 {
			testing.expect_value(t, len(records_of(l, slot, .Card)), 0)
			testing.expect_value(t, len(records_of(l, slot, .Bar)), 0)
		}
		icons := records_of(l, 0, .Icon)
		title := part.lines[part.boxes[0].line_first]
		if testing.expect_value(t, len(icons), 1) {
			testing.expect_value(t, icons[0].icon, ICON_CLOSED)
			testing.expect(t, abs(icons[0].x - l.column_x) < 0.01 && icons[0].x + icons[0].w <= title.x)
		}
		testing.expect(t, block_hidden(l, 1, document.block_at(l.doc, 1)))
		title_at, on := fold_at(l, l.column_x + 2, part.top + f64(part.boxes[0].top) + 2)
		testing.expect(t, on && title_at == 0)
		testing.expect(t, fold_toggle(l, 0))
		testing.expect_value(t, check(l), "")
		testing.expect(t, !block_hidden(l, 1, document.block_at(l.doc, 1)))
		body := part.lines[part.boxes[1].line_first]
		testing.expect(t, abs(body.x - l.column_x) < 0.01)
		testing.expect_value(t, records_of(l, 0, .Icon)[0].icon, ICON_OPEN)
		// The title has the lines of the text of the page.
		title_block := document.block_at(l.doc, 0)
		testing.expect(t, !alert_small_title(title_block))
		testing.expect_value(t, text_line_height(l, title_block), text_line_height(l, nil))
		testing.expect_value(t, title.height, text_line_height(l, nil))
	})
	alert_layout(t, "<details open>\n\nBody\n\n</details>\n", proc(t: ^testing.T, l: ^Layout) {
		part := &l.parts[0]
		testing.expect(t, !block_hidden(l, 1, document.block_at(l.doc, 1)))
		testing.expect_value(t, records_of(l, 0, .Icon)[0].icon, ICON_OPEN)
		testing.expect(t, part.boxes[0].line_end > part.boxes[0].line_first)
	})
}

@(test)
test_closed_details_leave_only_the_empty_lines_after_them :: proc(t: ^testing.T) {
	source := "<details>\n<summary>S</summary>\n\n### H\n\nBody.\n\n<details open>\n<summary>In</summary>\n\nDeep.\n\n</details>\n\n</details>\n\n## After\n"
	alert_layout(t, source, proc(t: ^testing.T, l: ^Layout) {
		boxes := l.parts[0].boxes
		if !testing.expect_value(t, len(boxes), 6) {
			return
		}
		gap := proc(l: ^Layout, title: int) -> f32 {
			line := l.parts[0].lines[l.parts[0].boxes[title].line_first]
			return l.parts[0].boxes[5].top - line.top - line.height
		}
		below := empty_height(l) + 0.5 * l.m.body * HEADING_SCALE[2]
		testing.expect(t, abs(gap(l, 0) - below) < 0.01)
		quads: [dynamic]base.Quad
		defer delete(quads)
		selection_quads(l, document.select_all(l.doc), -1e30, 1e30, 1, 0, &quads)
		testing.expect_value(t, len(quads), 3)
		testing.expect(t, fold_toggle(l, 0))
		testing.expect(t, fold_toggle(l, 3))
		testing.expect_value(t, check(l), "")
		testing.expect(t, abs(gap(l, 3) - below) < 0.01)
	})
}

@(test)
test_a_heading_after_an_empty_line_has_half_its_size_above_it :: proc(t: ^testing.T) {
	alert_layout(t, "# One\n\ntext\n\n## Two\n\ntext\n\n### Three\n\n- item\n\n  # In\n", proc(t: ^testing.T, l: ^Layout) {
		boxes := l.parts[0].boxes
		for box, block in boxes {
			b := document.block_at(l.doc, block)
			above := block == 0 ? 0 : box.top - boxes[block - 1].bottom
			expected := block > 0 && b.kind == .Heading && b.spacing == .Block ? 0.5 * l.m.body * HEADING_SCALE[b.level] : 0
			testing.expectf(t, abs(above - expected) < 0.01, "block %v has %v above it, not %v", block, above, expected)
		}
	})
}

// A "<blockquote>" has the bar, the room, and the color of a quote, also
// for code in it (its records: `document.quote_bars`), with no ">" in the
// source.
@(test)
test_an_html_quote_looks_as_a_quote :: proc(t: ^testing.T) {
	alert_layout(t, "<blockquote>\n\nquoted\n\n<pre>\ncode\n</pre>\n\n</blockquote>\n\nafter\n", proc(t: ^testing.T, l: ^Layout) {
		part := &l.parts[0]
		if !testing.expect_value(t, len(part.boxes), 3) {
			return
		}
		b := document.block_at(l.doc, 0)
		testing.expect_value(t, b.quote_depth, 0)
		testing.expect_value(t, document.quote_bars(b), 1)
		testing.expect(t, quoted(b))
		testing.expect_value(t, len(records_of(l, 0, .Bar)), 1)
		testing.expect_value(t, len(records_of(l, 1, .Bar)), 1)
		testing.expect_value(t, document.block_at(l.doc, 1).kind, document.Block_Kind.Code)
		left, _ := nest_x(l, b)
		testing.expect_value(t, left, l.m.quote_indent)
		testing.expect_value(t, len(records_of(l, 2, .Bar)), 0)
	})
}
