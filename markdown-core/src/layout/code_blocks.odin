package layout

import "../base"
import "../document"
import "core:math"

// Code blocks that scroll sideways. A table that is wider than the text
// scrolls with the same state and through the same procedures
// (`Box.code_x`, `Code_View.x`, `code_blocks_between`, `code_scroll_to`,
// `code_reveal`; table_columns.odin has what is of a table only).
//
// A line of code is one line, as wide as its text: a long one goes past
// the right edge of its card, and the reader moves the block sideways to
// read it, or wraps the block. The lines of a block that moved start that
// much left of the card (`Line.x`), so a click, the selection, the caret
// and Find have the place of the text with no other step. The display
// cuts what is out of the card (`clip_x`).

// A code block or a table, by its part and the start of the block in
// the part (`document.Block.source`): what the reader did to it, for when its
// records are made again (a new width, an edit in it). An edit above the
// block in its part gives it another start; its box keeps its state
// (`Box.code_x`, `Box.widest`) until its records are made again, and it
// then shows as a new block: not wrapped, at its left edge.
Code_Key :: struct {
	part, source: int,
}

// What the reader did to a code block, and how far a table is left of
// its place (`x` only). The zero value is the block as a layout makes
// it: not wrapped, at its left edge.
Code_View :: struct {
	wrapped: bool,
	// The view is of a table: a code block that comes at the place of
	// the table in one change (the same key) does not start moved.
	table:   bool,
	x:       f32, // how far the lines start left of their place, in points
}

// The room of a line of code that is not wrapped: more than a line has.
@(private)
UNWRAPPED :: 1e7

@(private)
code_view_set :: proc(l: ^Layout, key: Code_Key, view: Code_View) {
	if view == {} {
		delete_key(&l.code_views, key)
	} else {
		l.code_views[key] = view
	}
}

// Moves the lines of text of a code block sideways. A list marker has a
// line in the box of its block too, and stays.
@(private)
code_lines_shift :: proc(lines: []Line, paras: []Para, dx: f32) {
	for &line in lines {
		if paras[line.para].src != nil {
			line.x += dx
		}
	}
}

// How far the lines of a code block can go left: its widest line with
// the padding on its two sides, less the width of its card. 0 for a
// wrapped one.
@(private)
code_most_x :: proc(l: ^Layout, box: Box, card_width: f32) -> f32 {
	return max(0, math.ceil(box.widest + 2 * code_pad(l) - card_width))
}

// The card of the box of a code block: the first record of the box
// (`lay_out`).
@(private)
code_card :: proc(part: ^Part, box: Box) -> (card: Decor, ok: bool) {
	if box.decor_end <= box.decor_first {
		return
	}
	return part.decor[box.decor_first], true
}

// The place in its part of the code block of a key, if it has a box.
@(private)
code_slot :: proc(l: ^Layout, key: Code_Key) -> (slot: int, ok: bool) {
	slot = block_slot(l, key) or_return
	return slot, l.doc.parts[key.part].blocks[slot].kind == .Code
}

// The place in its part of the block of a key (its part and its start
// in the part), if it has a box.
@(private)
block_slot :: proc(l: ^Layout, key: Code_Key) -> (slot: int, ok: bool) {
	if key.part < 0 || key.part >= len(l.parts) {
		return
	}
	// The blocks of a part are in the order of their sources.
	blocks := document.part_blocks(l.doc.parts[key.part])
	lo, hi := 0, min(len(blocks), len(l.parts[key.part].boxes))
	for lo < hi {
		mid := (lo + hi) / 2
		if blocks[mid].source < key.source {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	if lo >= min(len(blocks), len(l.parts[key.part].boxes)) || blocks[lo].source != key.source {
		return
	}
	return lo, true
}

// A code block for the host: its key, the place of its card (left and
// width in the view, top on the page, and height), and its view. Also a
// table that scrolls sideways (`table_scroller`).
Code_Block :: struct {
	key:           Code_Key,
	left:          f32,
	top:           f64,
	width, height: f32,
	using view:    Code_View,
	// How far its lines can go left now: 0 for a block whose lines fit
	// in its card. Of the lines that are laid out.
	most_x:        f32,
	// Code in a fence, and the first word of the line of its fence
	// (memory of the document).
	fenced:        bool,
	language:      string,
}

@(private)
code_block_of :: proc(l: ^Layout, p, slot: int) -> Code_Block {
	part := &l.parts[p]
	box := part.boxes[slot]
	key := Code_Key{p, l.doc.parts[p].blocks[slot].source}
	card, _ := code_card(part, box)
	view := Code_View{wrapped = box.widest < 0, x = box.code_x}
	b := &l.doc.parts[p].blocks[slot]
	return {
		key = key,
		left = card.x,
		top = part.top + f64(card.y),
		width = card.w,
		height = card.h,
		view = view,
		most_x = code_most_x(l, box, card.w),
		fenced = b.fenced,
		language = b.language,
	}
}

// The code block whose card a point of the page is on. False for each
// other point, for a block that shows as its figure or its message, and
// for what is not laid out. A code block that the layout
// has not laid out to its end has the card of what is laid out.
code_block_at :: proc(l: ^Layout, x: f32, y: f64) -> (found: Code_Block, ok: bool) {
	p := first_part_below(l, y)
	if p >= len(l.parts) {
		return
	}
	part := &l.parts[p]
	from_top := f32(y - part.top)
	slot := first_box_below(part, from_top)
	if slot >= len(part.boxes) || from_top < part.boxes[slot].top || l.doc.parts[p].blocks[slot].kind != .Code {
		return
	}
	// A code block that shows as its figure (a diagram), or as the message
	// of one that failed, has no buttons of code: its records are a frame,
	// not a card.
	if is_figure(part, part.boxes[slot]) || is_message(part, part.boxes[slot]) {
		return
	}
	card := code_card(part, part.boxes[slot]) or_return
	if x < card.x || x >= card.x + card.w || from_top < card.y || from_top >= card.y + card.h {
		return
	}
	return code_block_of(l, p, slot), true
}

// The text of the code block of a key: its lines, with no fence lines.
code_text :: proc(l: ^Layout, key: Code_Key) -> (code: []u8, ok: bool) {
	slot := code_slot(l, key) or_return
	return l.doc.parts[key.part].blocks[slot].text.bytes[:], true
}

// Writes the code blocks between two heights of the page whose lines are
// wider than their cards, and the tables that are wider than the text,
// to `out`, down the page: for a host that puts a scroll view on each. Returns how many there are, which can be more
// than `out` has room for.
code_blocks_between :: proc(l: ^Layout, top, bottom: f64, out: []Code_Block) -> (count: int) {
	for p in first_part_below(l, top) ..< len(l.parts) {
		part := &l.parts[p]
		if part.top >= bottom {
			break
		}
		for slot in first_box_below(part, f32(top - part.top)) ..< len(part.boxes) {
			if part.top + f64(part.boxes[slot].top) >= bottom {
				break
			}
			// A table that is wider than the text scrolls too.
			if l.doc.parts[p].blocks[slot].kind == .Table {
				if found, scrolls := table_scroller(l, p, slot); scrolls {
					if count < len(out) {
						out[count] = found
					}
					count += 1
				}
				continue
			}
			// Only an unwrapped code block has a widest line.
			if part.boxes[slot].widest <= 0 {
				continue
			}
			found := code_block_of(l, p, slot)
			if found.most_x <= 0 {
				continue
			}
			if count < len(out) {
				out[count] = found
			}
			count += 1
		}
	}
	return
}

// Moves the lines of a code block to `to`: how far they start left of
// their place. True when they moved.
@(private)
code_move :: proc(l: ^Layout, key: Code_Key, slot: int, to: f32) -> bool {
	part := &l.parts[key.part]
	box := &part.boxes[slot]
	if box.widest < 0 || to == box.code_x {
		return false
	}
	code_lines_shift(part.lines[box.line_first:box.line_end], part.paras, box.code_x - to)
	box.code_x = to
	code_view_set(l, key, {x = to})
	return true
}

// Moves the code block of a key sideways to `to`. Also past its two
// edges: the host's scroll view goes past them in its bounce, and the
// text goes with it. True when the block moved.
code_scroll_to :: proc(l: ^Layout, key: Code_Key, to: f32) -> bool {
	slot := block_slot(l, key) or_return
	#partial switch l.doc.parts[key.part].blocks[slot].kind {
	case .Table:
		return table_move(l, key, slot, to)
	case .Code:
		return code_move(l, key, slot, to)
	}
	return false
}

// Wraps the code block of a key, or makes its lines one line again. The
// block gets another height: the caller puts the reader's place back, as
// after a change of the document. True when the block changed.
code_set_wrapped :: proc(l: ^Layout, key: Code_Key, wrapped: bool) -> bool {
	slot := code_slot(l, key) or_return
	if (l.parts[key.part].boxes[slot].widest < 0) == wrapped {
		return false
	}
	// A wrapped block has all its text in its card, at its left edge.
	code_view_set(l, key, {wrapped = wrapped})
	remake_blocks(l, key.part, slot, 1)
	sum_tops(l)
	return true
}

// Moves the code block of a caret sideways, as little as it takes for
// the caret to show in its card, with the width of a character of room
// beside it. A caret after spaces at the end of the widest line can be
// right of it: the block then goes further than its widest line. Returns
// how far the block moved (its text goes left for a value above 0).
code_reveal :: proc(l: ^Layout, at: document.Address, upstream: bool) -> (moved: f32) {
	if l.doc == nil || at.block < 0 || at.block >= l.doc.count {
		return
	}
	p, slot := document.locate(l.doc, at.block)
	if slot < len(l.parts[p].boxes) && l.doc.parts[p].blocks[slot].kind == .Table {
		return table_reveal(l, p, slot, at, upstream)
	}
	if slot >= len(l.parts[p].boxes) || l.parts[p].boxes[slot].widest <= 0 {
		return
	}
	x, _, _, _, placed := caret_place(l, at, upstream)
	if !placed {
		return
	}
	box := l.parts[p].boxes[slot]
	card, has_card := code_card(&l.parts[p], box)
	if !has_card {
		return
	}
	key := Code_Key{p, l.doc.parts[p].blocks[slot].source}
	now := box.code_x
	room := l.m.code_size * 0.6
	pad := code_pad(l) + room
	left, right := card.x + pad, card.x + card.w - pad
	to := now
	switch {
	case x < left:
		to = max(0, now + x - left)
	case x > right:
		to = now + x - right
	}
	return code_move(l, key, slot, to) ? to - now : 0
}

// The caret at an address is in a code block that moved sideways, and out
// of its card: the text there does not show, and the caret does not.
code_hides :: proc(l: ^Layout, at: document.Address, upstream: bool) -> bool {
	if l.doc == nil || at.block < 0 || at.block >= l.doc.count {
		return false
	}
	p, slot := document.locate(l.doc, at.block)
	if slot >= len(l.parts[p].boxes) || l.parts[p].boxes[slot].widest <= 0 {
		return false
	}
	x, _, _, _, placed := caret_place(l, at, upstream)
	card, has_card := code_card(&l.parts[p], l.parts[p].boxes[slot])
	return placed && has_card && (x < card.x || x > card.x + card.w)
}

// Parts of the document were made again (`apply_change`): `removed` parts
// from `first` on went, and `added` came. The blocks of those parts are
// new ones, and the ones of the parts after them have other numbers of
// their parts. For each map of what the reader did to blocks; `drop`
// frees the view of a block that went.
@(private)
views_renumber :: proc(views: ^map[Code_Key]$V, first, removed, added: int, drop: proc(view: V) = nil) {
	if len(views) == 0 {
		return
	}
	old := views^
	views^ = make(map[Code_Key]V, len(old))
	for key, view in old {
		switch {
		case key.part < first:
			views[key] = view
		case key.part >= first + removed:
			views[{key.part - removed + added, key.source}] = view
		case drop != nil:
			drop(view)
		}
	}
	delete(old)
}

// Forgets what the reader did to the code blocks: for another document.
// Each block that is wrapped or moved sideways is laid out again as a
// new one. True when one was.
code_views_forget :: proc(l: ^Layout) -> (changed: bool) {
	clear(&l.code_views)
	// The tables whose columns the reader gave a width, first: one that
	// also moved sideways is at its place after it.
	changed = table_views_forget(l)
	for p in 0 ..< len(l.parts) {
		for slot := 0; slot < len(l.parts[p].boxes); slot += 1 {
			box := l.parts[p].boxes[slot]
			if box.widest < 0 || box.code_x != 0 {
				remake_blocks(l, p, slot, 1)
				changed = true
			}
		}
	}
	if changed {
		sum_tops(l)
	}
	return
}

// The left and right edges of the card of a code block whose lines are
// wider than it or moved, in device pixels, for the quads of its text:
// they show only in its card. False for a box of another block, and for
// code that fits in its card at its place.
@(private)
code_clip :: proc(l: ^Layout, part: ^Part, slot: int, scale: f32) -> (x0, x1: f32, ok: bool) {
	box := part.boxes[slot]
	if box.widest <= 0 {
		return
	}
	card := code_card(part, box) or_return
	// A caret after many spaces moves a block whose text fits too.
	if code_most_x(l, box, card.w) <= 0 && box.code_x == 0 {
		return
	}
	return math.round(card.x * scale), math.round((card.x + card.w) * scale), true
}

// The quads from `first` on are of the box of a block: the ones of a
// code block that is wider than its card show only in its card.
@(private)
clip_box :: proc(l: ^Layout, part: ^Part, slot: int, scale: f32, quads: ^[dynamic]base.Quad, first: int) {
	if x0, x1, clipped := code_clip(l, part, slot, scale); clipped {
		clip_x(quads, first, x0, x1)
	}
}

// Cuts the quads from `first` on at two edges of x (device pixels): a
// quad out of the range goes, and one over an edge loses what is past
// it, with the part of the atlas of a glyph that it shows.
@(private)
clip_x :: proc(quads: ^[dynamic]base.Quad, first: int, x0, x1: f32) {
	kept := first
	for i in first ..< len(quads) {
		q := quads[i]
		left, right := q.pos.x, q.pos.x + q.size.x
		if right <= x0 || left >= x1 {
			continue
		}
		if left < x0 {
			cut := x0 - left
			q.pos.x += cut
			q.size.x -= cut
			if q.kind == .Gray_Glyph || q.kind == .Color_Glyph {
				q.uv.x += cut
				q.uvsize.x -= cut
			}
		}
		if right > x1 {
			cut := right - x1
			q.size.x -= cut
			if q.kind == .Gray_Glyph || q.kind == .Color_Glyph {
				q.uvsize.x -= cut
			}
		}
		quads[kept] = q
		kept += 1
	}
	resize(quads, kept)
}
