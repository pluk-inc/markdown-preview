package layout

import "../base"
import "../document"
import "core:math"

// Columns of a table that the reader gave another width.
//
// A table has the widths of its widest cells (`table_widths`) until the
// reader drags the right edge of a cell of its header. From then on each
// of its columns has the width that it had at that time, and the one of
// the drag has the width of the drag: a cell that is wider than its
// column wraps. The widths are of the view, not of the document: the
// file knows nothing of them, and another document forgets them
// (`table_views_forget`).
//
// A table is known by its part and its start in the part, as a code
// block is (`Code_Key`), with the same limit: an edit above the table in
// its part gives it another start, and its widths go when its records
// are made again.

// The widths of the columns of a table of the reader, with no padding,
// as parts of the size of the text of the body (`Metrics.body`): a zoom
// of the page keeps them.
Table_View :: []f32

// The least width of a column with no padding, of each table, and how
// far from the edge of a column the pointer has it, in points.
TABLE_COLUMN_LEAST :: 24
TABLE_EDGE_REACH :: 5

// The right edge of a column of a table for the host: the table, the
// column, where the edge is in the view, the width of the column with
// its padding, and the least and the most width that
// `table_set_column` gives it (`column_width_range`).
Table_Edge :: struct {
	key:        Code_Key,
	column:     int,
	x:          f32,
	width:      f32,
	least, most: f32,
}

// The table that a height of the page is in, between the top and the
// bottom of the rows that are laid out: its part, its box, its block,
// its frame, and the height from the top of the part. False for each
// other height.
@(private)
table_frame_at :: proc(l: ^Layout, y: f64) -> (p, slot: int, b: ^document.Block, frame: []Decor, from_top: f32, ok: bool) {
	p = first_part_below(l, y)
	if p >= len(l.parts) {
		return
	}
	part := &l.parts[p]
	from_top = f32(y - part.top)
	slot = first_box_below(part, from_top)
	if slot >= len(part.boxes) || from_top < part.boxes[slot].top {
		return
	}
	b = &l.doc.parts[p].blocks[slot]
	frame = table_frame_of(part, part.boxes[slot], b) or_return
	around := frame[FRAME_AROUND]
	ok = from_top >= around.y && from_top < around.y + around.h
	return
}

// The edge of a column that a point of the page is at: in a table, in
// each of its rows that are laid out, near the right edge of a column.
// False for each other point, and for what is not laid out.
table_edge_at :: proc(l: ^Layout, x: f32, y: f64) -> (edge: Table_Edge, ok: bool) {
	p, _, b, frame, _ := table_frame_at(l, y) or_return
	left := frame[FRAME_HEAD].x
	for column in 0 ..< b.columns {
		right := column_right(frame, b, column)
		if abs(x - right) <= TABLE_EDGE_REACH {
			least, most := column_width_range(l, b, frame, right - left)
			return {{p, b.source}, column, right, right - left, least, most}, true
		}
		left = right
	}
	return
}

// How wide the line of an edge that the pointer is at or drags is, in
// points.
@(private)
TABLE_EDGE_LINE :: 2

// The quad of the edge of a column of the table of a key that the
// pointer is at or drags: a line on the edge, down all of the table
// that is laid out, in the accent color (`selection_edge`, as the line
// around selected cells). None for a table with no frame.
table_edge_quad :: proc(l: ^Layout, key: Code_Key, column: int, scale: f32, origin_y: f64, out: ^[dynamic]base.Quad) {
	_, b, frame, ok := table_of(l, key, column)
	if !ok {
		return
	}
	around := frame[FRAME_AROUND]
	// On the line between two columns, which is one point wide; in the
	// table at its right edge.
	x := column_right(frame, b, column) + (column < b.columns - 1 ? 0.5 : 0) - TABLE_EDGE_LINE / 2
	x = min(x, around.x + around.w - TABLE_EDGE_LINE)
	append(out, rect_quad(x, around.y, TABLE_EDGE_LINE, around.h, l.style.selection_edge, 0, scale, l.parts[key.part].top, origin_y))
}

// Tables that scroll sideways.
//
// A table of the page itself (in no quote, list, or alert) that is wider
// than the text is not made narrower than the widths of its columns
// (`table_widths_sum`): it starts where the text starts, goes on to the
// right edge of the view, and the reader moves it sideways, as a code
// block (`Box.code_x`, `Code_View.x`, the host's scroll view). All of
// its records are that much left: its lines and its frame. Nothing cuts
// it: it shows over all of the width of the view, in the margins too.

// The widest that a column is by its cells in a table that is too wide
// for its room, with no padding, in sizes of the text of the body.
@(private)
TABLE_COLUMN_MOST :: 24

// How far out of the view at a side a line is before a frame leaves it
// out (`display`), in points.
@(private)
LINE_SIDE_ROOM :: 24

// The room below a table that scrolls for the scroll bar of the host's
// scroll view, in points: the bar is clear of the last row, in the space
// that the page has below the table. No block is lower for it.
@(private)
TABLE_SCROLLER_ROOM :: 20

// The width that a table has room for: the text, less what the lists
// and the quotes that it is in take.
@(private)
table_room :: proc(l: ^Layout, b: ^document.Block) -> f32 {
	left, right := nest_x(l, b)
	return l.column - left - right
}

// True for a table that scrolls sideways when it is wider than its
// room: one of the page itself. A move is of each record of its box
// with no cut (`table_move`), so a table in a quote, a list, or an alert
// would take the bars and the mark with it, and show over its card.
// Not a table with a picture: a picture is as wide as its cell, and has
// no width that its column must have, so such a table is as wide as its
// room, also with widths of the reader. Not on paper that cannot
// scroll (`fits_paper`).
@(private)
table_scrolls :: proc(l: ^Layout, b: ^document.Block) -> bool {
	if fits_paper(l) {
		return false
	}
	left, right := nest_x(l, b)
	return left == 0 && right == 0 && b.quote_depth == 0 && !b.pictured
}

// How far a table of the width `total` goes left in a room of `width`.
@(private)
table_most_x :: proc(l: ^Layout, b: ^document.Block, total, width: f32) -> f32 {
	return table_scrolls(l, b) ? max(0, math.ceil(total - width)) : 0
}

// The table of a box that has a frame, and how far it goes left now.
@(private)
table_wide :: proc(l: ^Layout, p, slot: int) -> (b: ^document.Block, frame: []Decor, most: f32, ok: bool) {
	b = &l.doc.parts[p].blocks[slot]
	frame = table_frame_of(&l.parts[p], l.parts[p].boxes[slot], b) or_return
	return b, frame, table_most_x(l, b, frame[FRAME_HEAD].w, l.column), true
}

// Moves all of a table to `to`: how far it is left of its place. True
// when it moved.
@(private)
table_move :: proc(l: ^Layout, key: Code_Key, slot: int, to: f32) -> bool {
	_, _, most := table_wide(l, key.part, slot) or_return
	part := &l.parts[key.part]
	box := &part.boxes[slot]
	if to == box.code_x || (box.code_x == 0 && most <= 0) {
		return false
	}
	dx := box.code_x - to
	for &line in part.lines[box.line_first:box.line_end] {
		line.x += dx
	}
	for &d in part.decor[box.decor_first:box.decor_end] {
		d.x += dx
	}
	box.code_x = to
	table_view_x_set(l, key, to)
	return true
}

// Keeps how far the table of a key is left of its place, for a new
// layout of it.
@(private)
table_view_x_set :: proc(l: ^Layout, key: Code_Key, x: f32) {
	code_view_set(l, key, x == 0 ? Code_View{} : Code_View{x = x, table = true})
}

// A table that is wider than the text, as a code block that scrolls is
// for the host (`code_blocks_between`): its place is all of the width of
// the view, from the top of the table to the room for a scroll bar
// below it.
@(private)
table_scroller :: proc(l: ^Layout, p, slot: int) -> (found: Code_Block, ok: bool) {
	b, frame, most := table_wide(l, p, slot) or_return
	if most <= 0 {
		return
	}
	around := frame[FRAME_AROUND]
	return {
		key = {p, b.source},
		left = 0,
		top = l.parts[p].top + f64(around.y),
		width = l.width,
		height = around.h + TABLE_SCROLLER_ROOM,
		view = {x = l.parts[p].boxes[slot].code_x, table = true},
		most_x = most,
	}, true
}

// Moves the table of a caret sideways, as little as it takes for the
// caret to show in the width of the text. Returns how far the table
// moved (`code_reveal`).
@(private)
table_reveal :: proc(l: ^Layout, p, slot: int, at: document.Address, upstream: bool) -> (moved: f32) {
	b, _, most, framed := table_wide(l, p, slot)
	now := l.parts[p].boxes[slot].code_x
	if !framed || (most <= 0 && now == 0) {
		return
	}
	x, _, _, _, placed := caret_place(l, at, upstream)
	if !placed {
		return
	}
	return table_reveal_span(l, p, slot, b, now, most, x, x)
}

// Moves a table that is wider than the text sideways, as little as it
// takes for a span of the page (`from` to `to`, x as the page has it now)
// to show in the width of the text: its left edge when it is wider.
// Returns how far the table moved.
@(private)
table_reveal_span :: proc(l: ^Layout, p, slot: int, b: ^document.Block, now, most, from, to: f32) -> (moved: f32) {
	pad_x, _ := cell_pad(l)
	left, right := l.column_x + pad_x, l.column_x + l.column - pad_x
	x := now
	if to > right {
		x = now + to - right
	}
	if from - (x - now) < left {
		x = now + from - left
	}
	x = clamp(x, 0, most)
	return table_move(l, {p, b.source}, slot, x) ? x - now : 0
}

// Moves the table of a cell sideways, as little as it takes for the cell
// to show, or a range of its text (bytes `from` to `to`) when `from` is 0
// or more: for a reader who goes to the cell or to a link in it with no
// caret (an accessibility client). Its row must be laid out. Returns how
// far the table moved.
cell_reveal :: proc(l: ^Layout, block, cell: int, from := -1, to := -1) -> (moved: f32) {
	if l.doc == nil || block < 0 || block >= l.doc.count {
		return
	}
	p, slot := document.locate(l.doc, block)
	if slot >= len(l.parts[p].boxes) {
		return
	}
	b, _, most, framed := table_wide(l, p, slot)
	now := l.parts[p].boxes[slot].code_x
	if !framed || (most <= 0 && now == 0) {
		return
	}
	if from >= 0 {
		// A range on more than one line shows from its left edge.
		rects := make([dynamic]Page_Rect, context.temp_allocator)
		range_rects(l, block, cell, from, to, &rects)
		if len(rects) == 0 {
			return
		}
		left, right := rects[0].x, rects[0].x + rects[0].width
		for r in rects[1:] {
			left, right = min(left, r.x), max(right, r.x + r.width)
		}
		return table_reveal_span(l, p, slot, b, now, most, f32(left), f32(right))
	}
	frame, laid := block_frame(l, block, cell)
	if !laid {
		return
	}
	return table_reveal_span(l, p, slot, b, now, most, f32(frame.x), f32(frame.x + frame.width))
}

// The cell of a table that a point of the page is in: the table, and
// the row and the column of the cell. With their places on the page:
// the left and the width of the column, the top and the height of the
// row, and the frame of the rows of the table that are laid out. `row`
// is -1, with no place, for a point that is more than `row_band` points
// from the left edge of the table: a caller that looks at each move of
// the pointer has the edits of a row only near that edge. False for each
// other point, and for a row that is not laid out.
Table_Cell :: struct {
	key:          Code_Key,
	table:        ^document.Block,
	row, column:  int,
	x, width:     f32,
	y:            f64,
	height:       f32,
	frame_x:      f32,
	frame_y:      f64,
	frame_width:  f32,
	frame_height: f32,
	header:       f32,
}

table_cell_at :: proc(l: ^Layout, x: f32, y: f64, row_band := max(f32)) -> (cell: Table_Cell, ok: bool) {
	p, slot, b, frame, from_top := table_frame_at(l, y) or_return
	part := &l.parts[p]
	around := frame[FRAME_AROUND]
	if x < around.x || x >= around.x + around.w {
		return
	}
	column := 0
	for column < b.columns - 1 && x >= column_right(frame, b, column) {
		column += 1
	}
	left := column_left(frame, b, column)
	cell = {
		key = {p, b.source},
		table = b,
		row = -1,
		column = column,
		x = left,
		width = column_right(frame, b, column) - left,
		frame_x = around.x,
		frame_y = part.top + f64(around.y),
		frame_width = around.w,
		frame_height = around.h,
	}
	box := part.boxes[slot]
	cell.header = pinned_height(l, part, box)
	if x - around.x <= row_band {
		if box.row_end <= box.row_first {
			return
		}
		row := row_at(part.rows, box, from_top)
		top := part.rows[row].top
		cell.row = row - int(box.row_first)
		cell.y = part.top + f64(top)
		cell.height = row_edge(part.rows, part.decor, box, row + 1).top - top
	}
	return cell, true
}

// The table of a key that has a frame, with its place in its part, for
// a column that it has.
@(private)
table_of :: proc(l: ^Layout, key: Code_Key, column: int) -> (slot: int, b: ^document.Block, frame: []Decor, ok: bool) {
	slot = block_slot(l, key) or_return
	b = &l.doc.parts[key.part].blocks[slot]
	frame = table_frame_of(&l.parts[key.part], l.parts[key.part].boxes[slot], b) or_return
	return slot, b, frame, column >= 0 && column < b.columns
}

// Gives a column of the table of a key the width `width` (with its
// padding): not less than `TABLE_COLUMN_LEAST` and its padding, and, in
// a table that does not scroll sideways, not more than what the room of
// the table leaves beside the other columns, which keep the widths that
// they have. The table gets another height: the caller puts
// the reader's place back, as after a change of the document. True when
// the table changed.
// The least and the most width, with its padding, that
// `table_set_column` gives a column of a table that is `now` wide. A
// column that the room of its table squeezed can be narrower than the
// least: a drag of it does not get that width again.
@(private)
column_width_range :: proc(l: ^Layout, b: ^document.Block, frame: []Decor, now: f32) -> (least, most: f32) {
	pad_x, _ := cell_pad(l)
	least = TABLE_COLUMN_LEAST + 2 * pad_x
	// A table that scrolls sideways has no widest.
	most = table_scrolls(l, b) ? max(f32) : max(table_room(l, b) - (frame[FRAME_HEAD].w - now), least)
	return
}

table_set_column :: proc(l: ^Layout, key: Code_Key, column: int, width: f32) -> bool {
	slot, b, frame := table_of(l, key, column) or_return
	pad_x, _ := cell_pad(l)
	now := column_right(frame, b, column) - column_left(frame, b, column)
	least, most := column_width_range(l, b, frame, now)
	to := clamp(width, least, most)
	// No change of the width is no widths of the reader: a press on an
	// edge with no move leaves the table with the widths of its cells.
	if abs(to - now) < 0.01 {
		return false
	}
	view := make(Table_View, b.columns)
	left := frame[FRAME_HEAD].x
	for &w, col in view {
		right := column_right(frame, b, col)
		w = max((col == column ? to : right - left) - 2 * pad_x, 1) / l.m.body
		left = right
	}
	if old, had := l.table_views[key]; had {
		delete(old)
	}
	l.table_views[key] = view
	remake_blocks(l, key.part, slot, 1)
	sum_tops(l)
	return true
}

// Gives a column of the table of a key the width of the text of its
// header on one line (`table_set_column`), so that the column is as wide
// as its name: the cells below wrap in it. True when the table changed.
table_fit_column :: proc(l: ^Layout, key: Code_Key, column: int) -> bool {
	_, b, _ := table_of(l, key, column) or_return
	head, _ := table_looks(l, b, table_room(l, b))
	pad_x, _ := cell_pad(l)
	natural: f32
	if cell := &b.cells[column]; len(cell.bytes) > 0 {
		natural, _ = cell_width(l, cell, head)
	}
	return table_set_column(l, key, column, natural + 1 + 2 * pad_x)
}

// The widths of the columns of a table that the reader gave it, in
// points, for a table of `columns` columns. False for a table with none.
@(private)
table_view_widths :: proc(l: ^Layout, key: Code_Key, columns: int, widths: []f32) -> bool {
	view, has := l.table_views[key]
	if !has || len(view) != columns {
		return false
	}
	for w, col in view {
		widths[col] = w * l.m.body
	}
	return true
}

// Forgets the widths that the reader gave the columns of tables: for
// another document. Each such table that has records is laid out again
// with the widths of its cells. True when one was; the caller sums the
// tops (`code_views_forget`).
@(private)
table_views_forget :: proc(l: ^Layout) -> (changed: bool) {
	// The map is empty before a table is laid out again: a layout reads it.
	// Not in the memory of one step: a layout of a block frees that.
	keys := make([dynamic]Code_Key, 0, len(l.table_views))
	defer delete(keys)
	for key in l.table_views {
		append(&keys, key)
	}
	table_views_clear(l)
	for key in keys {
		if slot, ok := block_slot(l, key); ok {
			remake_blocks(l, key.part, slot, 1)
			changed = true
		}
	}
	return
}

// Forgets the widths of the reader, for a layout with no records.
table_views_clear :: proc(l: ^Layout) {
	for _, view in l.table_views {
		delete(view)
	}
	clear(&l.table_views)
}

@(private)
table_views_delete :: proc(l: ^Layout) {
	table_views_clear(l)
	delete(l.table_views)
}
