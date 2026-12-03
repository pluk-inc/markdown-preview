package layout

import "../base"
import "../document"
import "../text"
import "core:math"
import "core:strings"

// Code blocks that scroll sideways.
//
// A line of code is one line, as wide as its text: a long one goes past
// the right edge of its card, and the reader moves the block sideways to
// read it, or wraps the block. The lines of a block that moved start that
// much left of the card (`Line.x`), so a click, the selection, the caret
// and Find have the place of the text with no other step. The display
// cuts what is out of the card (`clip_x`).

// A code block, by its part and the start of the block in the part
// (`document.Block.source`): what the reader did to it, for when its
// records are made again (a new width, an edit in it). An edit above the
// block in its part gives it another start; its box keeps its state
// (`Box.code_x`, `Box.widest`) until its records are made again, and it
// then shows as a new block: not wrapped, at its left edge.
Code_Key :: struct {
	part, source: int,
}

// What the reader did to a code block. The zero value is the block as a
// layout makes it: not wrapped, at its left edge.
Code_View :: struct {
	wrapped: bool,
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
code_most_x :: proc(box: Box, card_width: f32) -> f32 {
	return max(0, math.ceil(box.widest + 2 * CODE_PAD - card_width))
}

// The header of a code card.
//
// The card of a code block in a fence has a row at its top, with the
// language of the block as the document has it, in small letters ("code"
// for a fence with no language), as the card of the web page. The label
// is a text of no source, as the number of a list item is: no caret and
// no selection is in it, and Copy and Find do not see it. It stays at
// its place when the block moves sideways. Code by its indent has no
// header, and a block that shows as its figure or as the message of one
// has no card of code.

// How far the first line of code is below the top of its card: the
// header of code in a fence, with the zoom of the page, or the padding
// of the card.
@(private)
code_head :: proc(l: ^Layout, b: ^document.Block) -> f32 {
	if !b.fenced {
		return CODE_PAD
	}
	return math.round((CODE_HEAD_ABOVE + CODE_HEAD_ROW + CODE_HEAD_BELOW) * zoom_of(l))
}

// The same for the box of a block of code that has records: the code
// under the message of a figure that failed has no header.
@(private)
code_head_of :: proc(l: ^Layout, part: ^Part, box: Box, b: ^document.Block) -> f32 {
	return is_message(part, box) ? CODE_PAD : code_head(l, b)
}

// The label of a code block: its language in small letters, or "code".
// The language of the block itself when it has no other letters, as
// nearly each one has; if not, in temporary memory.
code_label :: proc(b: ^document.Block) -> string {
	if b.language == "" {
		return "code"
	}
	for c in transmute([]u8)b.language {
		if (c >= 'A' && c <= 'Z') || c >= 0x80 {
			return strings.to_lower(b.language, context.temp_allocator)
		}
	}
	return b.language
}

// A label that is wider than `room` points, as it shows: the longest
// start of it, to the end of a character, that fits with "…" at its
// end. In temporary memory. The start is found in halves: the line of a
// fence has no limit, and a step for each character of a name of 100 KB
// is as many copies of it, each one measured.
@(private)
code_label_cut :: proc(label: string, face: base.Font, room: f32) -> string {
	// The start to `fits` fits (or is empty), and the one to `over` does
	// not (or is all of the label, which is known to be too wide).
	fits, over := 0, len(label)
	for {
		// The end of a character in the middle of the two: the one
		// before the middle, or the one after it.
		end := (fits + over) / 2
		for end > fits && label[end] & 0xC0 == 0x80 {
			end -= 1
		}
		if end == fits {
			end = (fits + over) / 2 + 1
			for end < over && label[end] & 0xC0 == 0x80 {
				end += 1
			}
			if end >= over {
				break
			}
		}
		if text.text_width(strings.concatenate({label[:end], "…"}, context.temp_allocator), face) <= room {
			fits = end
		} else {
			over = end
		}
	}
	return strings.concatenate({label[:fits], "…"}, context.temp_allocator)
}

// The label is typeset one time when it fits in its room
// (`Text_Look.limit`), as nearly each one does: its paragraph says how
// wide it is.
@(private)
shape_label :: proc(l: ^Layout, para: ^Para, b: ^document.Block) {
	label := code_label(b)
	face := font(l, .Regular, para.size)
	runs := [1]text.Run{{start = 0, end = len(label), font = face}}
	para.handle = text.paragraph_create(label, runs[:])
	if text.paragraph_natural_width(para.handle) <= para.limit {
		return
	}
	text.paragraph_destroy(para.handle)
	label = code_label_cut(label, face, para.limit)
	runs[0].end = len(label)
	para.handle = text.paragraph_create(label, runs[:])
}

// The label of the card of code in a fence, in the row of its header:
// one line, in the middle of the height of the row. `x`, `y`, `width`:
// of the card.
@(private)
place_label :: proc(l: ^Layout, b: ^document.Block, x, y, width: f32) {
	zoom := zoom_of(l)
	look := Text_Look {
		size        = CODE_LABEL_SIZE * zoom,
		line_height = math.round(CODE_LABEL_LINE * zoom),
		unsourced   = .Label,
		soft        = true,
		limit       = max(width - CODE_PAD - CODE_HEAD_END, 20),
	}
	paras := &l.work.paras
	// The length only says that it has text (`shape_para`).
	append(paras, Para{block = len(l.work.boxes) - 1, len = 1, look = look})
	shape_para(l, l.open, &paras[len(paras) - 1])
	top := y + math.round((CODE_HEAD_ABOVE + (CODE_HEAD_ROW - CODE_LABEL_LINE) / 2) * zoom)
	place_para(l, len(paras) - 1, x + CODE_PAD, top, UNWRAPPED)
}

// The label of the card of a code block, for a host: the place of its
// line (left and width in the view, top on the page, and height), and
// the room that it has. False for a block with no header.
Code_Label :: struct {
	left:          f32,
	top:           f64,
	width, height: f32,
	room:          f32,
}

code_label_place :: proc(l: ^Layout, key: Code_Key) -> (found: Code_Label, ok: bool) {
	slot := code_slot(l, key) or_return
	part := &l.parts[key.part]
	box := part.boxes[slot]
	for i in box.line_first ..< box.line_end {
		line := part.lines[i]
		para := part.paras[line.para]
		if para.src != nil {
			break
		}
		if para.unsourced == .Label {
			return {left = line.x, top = part.top + f64(line.top), width = line.line.width, height = line.height, room = para.limit}, true
		}
	}
	return
}

// The label of the card that a point of the page is on, with the key of
// its block: a point in the row of the header, at the label or a little
// beside it. For a host that changes the language of the block there.
// False for each other point.
code_label_at :: proc(l: ^Layout, x: f32, y: f64) -> (found: Code_Label, key: Code_Key, ok: bool) {
	// A little room at the two sides of a short label.
	BESIDE :: 8
	block := code_block_at(l, x, y) or_return
	found = code_label_place(l, block.key) or_return
	zoom := zoom_of(l)
	row := block.top + f64(CODE_HEAD_ABOVE * zoom)
	if y < row || y >= row + f64(CODE_HEAD_ROW * zoom) || x < found.left - BESIDE || x > found.left + found.width + BESIDE {
		return
	}
	return found, block.key, true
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
	if lo >= min(len(blocks), len(l.parts[key.part].boxes)) || blocks[lo].source != key.source || blocks[lo].kind != .Code {
		return
	}
	return lo, true
}

// A code block for the host: its key, the place of its card (left and
// width in the view, top on the page, and height), and its view.
Code_Block :: struct {
	key:           Code_Key,
	left:          f32,
	top:           f64,
	width, height: f32,
	using view:    Code_View,
	// How far its lines can go left now: 0 for a block whose lines fit
	// in its card. Of the lines that are laid out.
	most_x:        f32,
}

@(private)
code_block_of :: proc(l: ^Layout, p, slot: int) -> Code_Block {
	part := &l.parts[p]
	box := part.boxes[slot]
	key := Code_Key{p, l.doc.parts[p].blocks[slot].source}
	card, _ := code_card(part, box)
	view := Code_View{wrapped = box.widest < 0, x = box.code_x}
	return {key = key, left = card.x, top = part.top + f64(card.y), width = card.w, height = card.h, view = view, most_x = code_most_x(box, card.w)}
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
// wider than their cards to `out`, down the page: for a host that puts
// a scroll view on each. Returns how many there are, which can be more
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
	slot := code_slot(l, key) or_return
	return code_move(l, key, slot, to)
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
	left, right := card.x + CODE_PAD + room, card.x + card.w - CODE_PAD - room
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
// from `first` on went, and `added` came. The code blocks of those parts
// are new ones, and the ones of the parts after them have other numbers
// of their parts.
@(private)
code_views_renumber :: proc(l: ^Layout, first, removed, added: int) {
	if len(l.code_views) == 0 {
		return
	}
	old := l.code_views
	l.code_views = make(map[Code_Key]Code_View, len(old))
	for key, view in old {
		switch {
		case key.part < first:
			l.code_views[key] = view
		case key.part >= first + removed:
			l.code_views[{key.part - removed + added, key.source}] = view
		}
	}
	delete(old)
}

// Forgets what the reader did to the code blocks: for another document.
// Each block that is wrapped or moved sideways is laid out again as a
// new one. True when one was.
code_views_forget :: proc(l: ^Layout) -> (changed: bool) {
	clear(&l.code_views)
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
	if code_most_x(box, card.w) <= 0 && box.code_x == 0 {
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
