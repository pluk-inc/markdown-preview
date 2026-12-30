package layout

import "core:slice"
import "core:unicode/utf8"

import "../base"
import "../document"
import "../text"

// Footnotes on the page: what a point is on, for a click that goes from
// a reference to the text of its footnote and back. The text of a
// footnote is where its definition is in the source, in a page that is
// read and in one that is edited.

// The footnote that a point of the page is on: the number of a reference
// in the text, or (`definition`) the number mark of the text of a
// footnote. False for each other point, and for what is not laid out.
note_at :: proc(l: ^Layout, x: f32, y: f64) -> (number: int, definition: bool, ok: bool) {
	p := first_part_below(l, y)
	if p >= len(l.parts) {
		return
	}
	part := &l.parts[p]
	from_top := f32(y - part.top)
	slot := first_box_below(part, from_top)
	if slot >= len(part.boxes) || from_top < part.boxes[slot].top {
		return
	}
	b := &l.doc.parts[p].blocks[slot]
	// The mark of a definition: the number that is drawn left of its
	// text, which is the first line of the block. Not the room between
	// the number and the text.
	if box := part.boxes[slot]; b.marker == .Note && b.number > 0 && box.line_end > box.line_first {
		mark := part.lines[box.line_first]
		if part.paras[mark.para].src == nil && x >= mark.x - 1 && x <= mark.x + mark.line.width + 1 && from_top >= mark.top && from_top < mark.top + mark.height {
			return b.number, true, true
		}
	}
	// A document with no reference has no number in a text.
	if len(l.doc.notes.references) == 0 {
		return
	}
	// Only a block with a number in its text needs the place of the
	// point in the text: the pointer asks for each of its moves, and that
	// place costs a look at each line of the block (a long code block).
	noted := false
	for &t in document.block_texts(b) {
		for span in t.spans {
			noted ||= .Note in span.style
		}
	}
	if !noted || !text_at(l, x, y) {
		return
	}
	span, _ := span_under(l, x, y, {.Note}) or_return
	return span.link, false, true
}

// The span with one of `styles` that a point of the page is on, between
// the two ends of its text. The place nearest to the point is an end of
// the span when the point is on it: the span there, or the one before
// it.
@(private)
span_under :: proc(l: ^Layout, x: f32, y: f64, styles: document.Inline_Set) -> (found: document.Span, src: ^document.Text, ok: bool) {
	at := hit_test(l, x, y) or_return
	src = document.text_at(l.doc, at)
	if src == nil || len(src.spans) == 0 {
		return
	}
	for byte in ([2]int{at.byte, at.byte - 1}) {
		if byte < 0 || byte >= len(src.bytes) {
			continue
		}
		span := document.span_at(src, byte)
		if span.style & styles == {} {
			continue
		}
		start, end := at, at
		start.byte, end.byte = span.start, span.end
		x0, _, _, _, placed0 := caret_place(l, start)
		x1, _, _, _, placed1 := caret_place(l, end, true)
		if placed0 && placed1 && x >= x0 - 1 && x <= x1 + 1 {
			return span^, src, true
		}
	}
	return
}

// The link of a span: its number in the links of the document, when the
// span is of a link that the document has.
span_link :: proc(l: ^Layout, span: document.Span) -> (link: int, ok: bool) {
	return span.link - 1, .Link in span.style && span.link > 0 && span.link <= len(l.doc.links)
}

// The link that a point of the page is on: its number in the links of
// the document (`Document.links`). False for each other point, and for
// what is not laid out.
link_at :: proc(l: ^Layout, x: f32, y: f64) -> (link: int, ok: bool) {
	// A document with no link has none under the pointer, which asks for
	// each of its moves.
	if len(l.doc.links) == 0 {
		return
	}
	p := first_part_below(l, y)
	if p >= len(l.parts) {
		return
	}
	part := &l.parts[p]
	from_top := f32(y - part.top)
	slot := first_box_below(part, from_top)
	if slot >= len(part.boxes) || from_top < part.boxes[slot].top {
		return
	}
	// Only a block with a link in its text needs a look at its lines (a
	// long code block has none).
	b := &l.doc.parts[p].blocks[slot]
	linked := false
	for &t in document.block_texts(b) {
		for span in t.spans {
			linked ||= .Link in span.style
		}
	}
	if !linked {
		return
	}
	// The line that the point is on: in its height, and between the two
	// ends of its text. So a point below a last line, or right of a short
	// one, is on no link, and a link that goes on in the next line is
	// found on each of its lines.
	box := part.boxes[slot]
	on_line :: proc(l: ^Layout, p, i: int, x, from_top: f32) -> (link: int, ok: bool) {
		part := &l.parts[p]
		line := part.lines[i]
		para := &part.paras[line.para]
		if para.src == nil || from_top < line.top || from_top >= line.top + line.height || x < line.x || x > line.x + line.line.width {
			return
		}
		shaped := shaped_line(l, p, i)
		// The character that the point is on is the one before the
		// nearest place of a caret or the one after it: the one whose
		// two edges the point is between (`text.line_char_edges`: in
		// text that reads from right to left the character after a
		// place is left of it, and where the direction changes a place
		// is at two heights of x).
		bytes := para.src.bytes[:]
		first_byte, end_byte := para.base + shaped.line.start, min(para.base + shaped.line.end, len(bytes))
		under :: proc(l: ^Layout, line: ^Line, para: ^Para, bytes: []u8, first, first_byte, end_byte: int, x: f32) -> (link: int, on_char, ok: bool) {
			first := first
			for first > first_byte && first < end_byte && bytes[first] & 0xC0 == 0x80 {
				first -= 1
			}
			if first < first_byte || first >= end_byte {
				return
			}
			_, size := utf8.decode_rune(bytes[first:end_byte])
			left, right := text.line_char_edges(line.line, first - para.base, min(first + size, end_byte) - para.base)
			if x < line.x + left || x > line.x + right {
				return
			}
			span := document.span_at(para.src, first)
			found, linked := span_link(l, span^)
			return found, true, linked
		}
		nearest := para.base + text.line_index_for_x(shaped.line, x - shaped.x)
		for candidate in ([2]int{nearest, nearest - 1}) {
			if found, on_char, linked := under(l, shaped, para, bytes, candidate, first_byte, end_byte, x); on_char {
				return found, linked
			}
		}
		// Where the direction changes, the nearest place can be the one
		// of the other end of a run: then each character of the line is
		// looked at. A line is short.
		for at := first_byte; at < end_byte; {
			if found, on_char, linked := under(l, shaped, para, bytes, at, first_byte, end_byte, x); on_char {
				return found, linked
			}
			_, size := utf8.decode_rune(bytes[at:end_byte])
			at += max(size, 1)
		}
		return
	}
	if b.kind == .Table {
		// The cells of the row at the point are side by side: each line
		// of the row is a candidate.
		first, end := lines_near(part, box, from_top)
		if document.release_grid(b) {
			if link, ok = pill_link_at(l, p, first, end, x, from_top); ok {
				return
			}
		}
		for i in first ..< end {
			if link, ok = on_line(l, p, i, x, from_top); ok {
				return
			}
		}
		return
	}
	// The lines of a text go down the page: one of them can have the point.
	if i := line_at_or_above(part, box, from_top); i >= text_first(part, box) {
		return on_line(l, p, i, x, from_top)
	}
	return
}

// The height of the page where a heading starts, counted from 0 in the
// order of the document (the order of `document.outline`), with its
// part of the page laid out down to it.
heading_top :: proc(l: ^Layout, index: int) -> (y: f64, changed: bool, ok: bool) {
	if l.doc == nil {
		return
	}
	block := document.heading_block(l.doc, index) or_return
	return block_top(l, block)
}

// The height of the page where the place that raw HTML names starts
// (`document.named_place`).
anchor_top :: proc(l: ^Layout, name: string) -> (y: f64, changed: bool, ok: bool) {
	if l.doc == nil || l.doc.count == 0 {
		return
	}
	_, shows := document.named_place(l.doc, name) or_return
	return address_top(l, document.address_of(l.doc, shows))
}

// The height of the page where an address is: the top of its block for the
// first line of a text, else the top of its line.
address_top :: proc(l: ^Layout, at: document.Address) -> (y: f64, changed: bool, ok: bool) {
	y, changed, ok = block_top(l, at.block)
	start := document.Address{block = at.block}
	if !ok || at == start {
		return
	}
	_, first, _, has_first := caret_y(l, start, false)
	_, line, _, has_line := caret_y(l, at, false)
	if has_line && (!has_first || line != first) {
		y = line
	}
	return
}

// The tops of all of the headings, in the order of `heading_top`, in one
// walk: up to `len(out)` of them. Returns how many headings there are.
heading_tops :: proc(l: ^Layout, out: []f64) -> (count: int, changed: bool) {
	if l.doc == nil {
		return
	}
	for part, p in l.doc.parts {
		for &b, slot in document.part_blocks(part) {
			if b.kind != .Heading {
				continue
			}
			if count < len(out) {
				top, moved, _ := block_top(l, l.doc.starts[p] + slot)
				out[count] = top
				changed ||= moved
			}
			count += 1
		}
	}
	return
}

// The last heading that starts at a height of the page or above it, with
// the number that `heading_top` has for it; -1 for none. It reads the
// records that are there and lays out nothing: a heading in a part with
// no records counts when all of the part is above the height.
heading_at :: proc(l: ^Layout, y: f64) -> int {
	if l.doc == nil {
		return -1
	}
	last, seen := -1, 0
	for part, p in l.doc.parts {
		if p >= len(l.parts) || l.parts[p].top > y {
			break
		}
		placed := &l.parts[p]
		above := placed.top + f64(placed.height) <= y
		for &b, slot in document.part_blocks(part) {
			if b.kind != .Heading {
				continue
			}
			if above || (slot < len(placed.boxes) && placed.top + f64(placed.boxes[slot].top) <= y) {
				last = seen
			}
			seen += 1
		}
	}
	return last
}

// The height of the page where a block starts, with the part of the
// block laid out down to it. `changed`: the layout made records, and
// the page can be another height.
block_top :: proc(l: ^Layout, block: int) -> (y: f64, changed: bool, ok: bool) {
	if l.doc == nil || block < 0 || block >= l.doc.count {
		return
	}
	// A block in the body of a closed alert: the alert opens for it.
	changed = fold_reveal(l, block)
	changed |= lay_out_block(l, block)
	p, slot := document.locate(l.doc, block)
	part := &l.parts[p]
	if slot >= len(part.boxes) {
		return 0, changed, false
	}
	return part.top + f64(part.boxes[slot].top), changed, true
}

// The height of the page where the text of a footnote starts: where its
// definition is in the document.
note_top :: proc(l: ^Layout, number: int) -> (y: f64, changed: bool, ok: bool) {
	block := document.note_block(l.doc, number, 0) or_return
	return block_top(l, block)
}
