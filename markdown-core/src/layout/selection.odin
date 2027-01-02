package layout

import "../document"
import "../base"
import "../text"
import "core:math"
import "core:strings"

// A place in the document, for a view that must show the same text after
// a new layout (another width, another text size): the line of text at a
// height of the page, by the address of its first byte, and how far down
// that line the height is, in line heights. An offset in points says
// nothing after the lines are broken again; this does.
//
// The address is in the document, so the place is the same text in each
// layout.
Place :: struct {
	using at: document.Address, // of the first byte of the line
	fraction: f32, // below 0 for a height above the line (between two blocks, in blank lines of code)
}

// The place of a reader: the line at the first height of the page that
// their view shows, and that height. A layout keeps none: the owner of a
// layout takes it from a frame (`take_place`) and gives it to the layout
// that comes after (`restore_place`).
Reader_Place :: struct {
	known: bool, // false at the top of the page, and with no text at the height
	place: Place,
	y:     f64, // the height of the page that the place was at
}

// The place of a reader whose view shows the page from the height y down.
// None at the top of the page: there the top stays the top, whatever the
// room above the first line is in another layout.
take_place :: proc(l: ^Layout, y: f64) -> Reader_Place {
	if y <= l.origin + 0.5 {
		return {}
	}
	place, ok := place_at(l, y)
	return {ok, place, y}
}

// After a new layout of the same document: lays out the block of the
// place, and moves the top of the page so that the place is at the height
// it had. The offset of the reader's view then shows the same text, with
// no new offset. With no place, and on paper, the top of the page stays
// where it is.
restore_place :: proc(l: ^Layout, kept: Reader_Place) {
	if !kept.known || on_paper(l) {
		return
	}
	lay_out_block(l, kept.place.block)
	if y, ok := place_y(l, kept.place); ok {
		l.origin += kept.y - y
		sum_tops(l)
	}
}

// The place at a height of the page. False when the page has no text at
// or below it.
place_at :: proc(l: ^Layout, y: f64) -> (place: Place, ok: bool) {
	for p in first_part_below(l, y) ..< len(l.parts) {
		part := &l.parts[p]
		y := f32(y - part.top) // from the top of the part
		for i in first_box_below(part, y) ..< len(part.boxes) {
			box := part.boxes[i]
			b := &l.doc.parts[p].blocks[i]
			// A figure is a place from its top, with the part of its
			// height that is above y.
			if is_figure(part, box) {
				return {{block = l.doc.starts[p] + i}, (y - box.top) / max(box.bottom - box.top, 1)}, true
			}
			// The first line of text that ends below y. In a table that is
			// a cell of the row at y (the first line of that row; a row
			// above it ends above y), and each line of the row is a
			// candidate. In another block it is the line at y, or the
			// first one for a y above them.
			from := box.line_first
			if b.kind != .Table {
				from = max(line_at_or_above(part, box, y), text_first(part, box))
			} else if box.row_end > box.row_first {
				from = int(part.rows[row_at(part.rows, box, y)].line)
			}
			for line in part.lines[from:box.line_end] {
				para := &part.paras[line.para]
				if para.src == nil || line.top + line.height <= y {
					continue
				}
				// Not limited above the line: the room above it can be many
				// lines high (blank lines of a code block have no line of
				// their own), and all of it is a place.
				fraction := (y - line.top) / line.height
				return {{block = l.doc.starts[p] + i, cell = document.cell_of(b, para.src), byte = para.base + line.line.start}, fraction}, true
			}
			// A block with no text (a rule): the next one.
		}
	}
	return
}

// The first line of the text of a block that is not a table. The marker
// of a list item comes before it, and its lines (a long number can wrap)
// start at the height of the text again.
@(private)
text_first :: proc(part: ^Part, box: Box) -> int {
	first := box.line_first
	for first < box.line_end && part.paras[part.lines[first].para].src == nil {
		first += 1
	}
	return first
}

// The last line of the text of a block that starts at or above y (from
// the top of the part), or the line before the text when none does. Not
// for a table. The lines of the text go down the page, so this does not
// look at each one: a code block can have many.
@(private)
line_at_or_above :: proc(part: ^Part, box: Box, y: f32) -> int {
	first := text_first(part, box)
	lo, hi := first, box.line_end
	for lo < hi {
		mid := (lo + hi) / 2
		if part.lines[mid].top <= y {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo - 1
}

// The height of a place in this layout. False while its block is not
// laid out to its end (`lay_out_block`).
place_y :: proc(l: ^Layout, place: Place) -> (y: f64, ok: bool) {
	if place.block < 0 || place.block >= l.doc.count {
		return
	}
	p, slot := document.locate(l.doc, place.block)
	part := &l.parts[p]
	if slot >= blocks_done(part) {
		return
	}
	box := part.boxes[slot]
	if is_figure(part, box) {
		return part.top + f64(box.top + place.fraction * (box.bottom - box.top)), true
	}
	b := &l.doc.parts[p].blocks[slot]
	src := document.text_at(l.doc, place.at)
	found := line_of_byte(part, box, b, src, place.byte)
	if found < 0 {
		// An empty cell has no line: the top of its row.
		if row := cell_row(box, b, place.cell); b.columns > 0 && row < int(box.row_end) {
			return part.top + f64(part.rows[row].top), true
		}
		// The text of the block is another one now: its top.
		return part.top + f64(box.top), true
	}
	line := part.lines[found]
	return part.top + f64(line.top + place.fraction * line.height), true
}

// True when a point of the page is on a line of text: in its height, not
// left of where it starts, and not right of the column (the space after a
// short line is the line's; a table wider than the column is all text).
// The margins, the space between blocks, and
// the place of a list marker or a check box are not text. For the pointer:
// a host shows the text cursor only there.
text_at :: proc(l: ^Layout, x: f32, y: f64) -> bool {
	p := first_part_below(l, y)
	if p >= len(l.parts) {
		return false
	}
	part := &l.parts[p]
	y := f32(y - part.top)
	i := first_box_below(part, y)
	if i >= len(part.boxes) {
		return false
	}
	box := part.boxes[i]
	b := &l.doc.parts[p].blocks[i]
	block := l.doc.starts[p] + i
	on_line :: proc(l: ^Layout, part: ^Part, line: Line, x, y, min_x, max_x: f32) -> bool {
		para := &part.paras[line.para]
		if para.src == nil || y < line.top || y >= line.top + line.height {
			return false
		}
		lo := para.rtl ? min(min_x, line.x) : line.x
		hi := max(max_x, line.x + line.line.width)
		return x >= lo && x <= hi
	}
	if b.kind == .Table {
		// The cells of the row at y are side by side: each line of the
		// row is a candidate.
		frame, framed := table_frame_of(part, box, b)
		pad_x, _ := cell_pad(l)
		first, end := lines_near(part, box, y)
		for line in part.lines[first:end] {
			min_x := line.x
			if framed {
				para := &part.paras[line.para]
				if para.src != nil && para.rtl {
					col := document.cell_of(b, para.src) % max(b.columns, 1)
					min_x = column_left(frame, b, col) + pad_x
				}
			}
			if on_line(l, part, line, x, y, min_x, l.column_x + l.column) {
				return true
			}
		}
		return false
	}
	at := line_at_or_above(part, box, y)
	if at < text_first(part, box) {
		return false
	}
	left, right := nest_x(l, b, block)
	return on_line(l, part, part.lines[at], x, y, l.column_x + left, l.column_x + l.column - right)
}

// The box before or after one, in the parts that have boxes. False at
// the two ends.
@(private)
next_box :: proc(l: ^Layout, part, slot, step: int) -> (p, s: int, ok: bool) {
	p, s = part, slot + step
	for s < 0 || s >= len(l.parts[p].boxes) {
		p += step
		if p < 0 || p >= len(l.parts) {
			return
		}
		s = step > 0 ? 0 : len(l.parts[p].boxes) - 1
	}
	return p, s, true
}

// How far a line of text is from a point of the page, for `hit_test`:
// the height away counts much more than the width away. False for a
// line of no text (the mark of a list item).
@(private)
line_score :: proc(part: ^Part, line: Line, x: f32, y: f64) -> (score: f64, ok: bool) {
	if part.paras[line.para].src == nil {
		return
	}
	top := part.top + f64(line.top)
	bottom := top + f64(line.height)
	right := line.x + line.line.width
	dy := y < top ? top - y : (y >= bottom ? y - bottom : 0)
	dx := x < line.x ? line.x - x : (x > right ? x - right : 0)
	return dy * 1000 + f64(dx), true
}

// The caret position nearest to a point of the page, in what is laid out.
hit_test :: proc(l: ^Layout, x: f32, y: f64) -> (pos: document.Address, ok: bool) {
	// A figure is one thing: its start or its end.
	if at, on := figure_hit(l, y); on {
		return at, true
	}
	// The block at y, and the ones around it for a point between blocks or
	// in a block that has no text.
	p := part_at(l, y)
	if p < 0 {
		return
	}
	slot := min(first_box_below(&l.parts[p], f32(y - l.parts[p].top)), len(l.parts[p].boxes) - 1)
	if slot < 0 {
		// A part with no records: the nearest box after it, or before it.
		p, slot = next_box(l, p, -1, 1) or_else (next_box(l, p, 0, -1) or_return)
	}
	Best :: struct {
		part, slot, line: int,
		score:            f64,
		// The line is of the cell of a table that the point is in: no
		// text of another block is nearer to the point.
		in_cell:          bool,
	}
	best := Best{-1, -1, -1, 1e30, false}
	look :: proc(l: ^Layout, p, slot: int, x: f32, y: f64, best: ^Best) {
		part := &l.parts[p]
		box := part.boxes[slot]
		// Of a table, the row at y first, then the rows above and below
		// it while a line of theirs can be nearer than the best one: a
		// line of a row is as far from y as the row at least. A tie goes
		// to the line that comes first, as in a look at each line.
		if box.row_end > box.row_first {
			// The height in the part, unrounded for the bounds below.
			at := y - part.top
			local := Best{-1, -1, -1, 1e30, false}
			// `of`: only the lines of this text; nil for each line.
			scan := proc(l: ^Layout, part: ^Part, box: Box, p, slot, row: int, x: f32, y: f64, local: ^Best, of: ^document.Text = nil) {
				first := int(part.rows[row].line)
				end := int(row_edge(part.rows, part.decor, box, row + 1).line)
				for i in first ..< end {
					if of != nil && part.paras[part.lines[i].para].src != of {
						continue
					}
					if score, ok := line_score(part, part.lines[i], x, y); ok && (score < local.score || (score == local.score && i < local.line)) {
						local^ = {p, slot, i, score, false}
					}
				}
			}
			row := release_row_at(l, part, box, row_at(part.rows, box, f32(at)), f32(at))
			// A point at the height of a row is at the text of the cell of
			// its column: the nearest line of that cell, and not a line of
			// another cell of the row that is nearer in height (a cell of
			// one line beside one of two). A point left or right of the
			// table is at the first or the last column.
			b := &l.doc.parts[p].blocks[slot]
			frame, framed := table_frame_of(part, box, b)
			if (framed || box.across > 0) && f32(at) >= part.rows[box.row_first].top && f32(at) < frame_bottom(part.decor, box) {
				column, columns := release_column_at(l, box, x), int(box.across)
				if framed {
					columns = b.columns
					for column < columns - 1 && x >= column_right(frame, b, column) {
						column += 1
					}
				}
				if cell := (row - int(box.row_first)) * columns + column; cell < len(b.cells) {
					scan(l, part, box, p, slot, row, x, y, &local, &b.cells[cell])
				}
			}
			if local.line >= 0 {
				local.in_cell = true
				best^ = local
				return
			}
			scan(l, part, box, p, slot, row, x, y, &local)
			up, down := row - 1, row + 1
			for up >= int(box.row_first) || down < int(box.row_end) {
				if up >= int(box.row_first) {
					// The bottom of the row above is the top of the next one.
					if away := max(at - f64(part.rows[up + 1].top), 0); local.line < 0 || away * 1000 <= local.score {
						scan(l, part, box, p, slot, up, x, y, &local)
						up -= 1
					} else {
						up = int(box.row_first) - 1
					}
				}
				if down < int(box.row_end) {
					if away := max(f64(part.rows[down].top) - at, 0); local.line < 0 || away * 1000 < local.score {
						scan(l, part, box, p, slot, down, x, y, &local)
						down += 1
					} else {
						down = int(box.row_end)
					}
				}
			}
			if local.line >= 0 && local.score < best.score {
				best^ = local
			}
			return
		}
		for i in box.line_first ..< box.line_end {
			if score, ok := line_score(part, part.lines[i], x, y); ok && score < best.score {
				best^ = {p, slot, i, score, false}
			}
		}
	}
	look(l, p, slot, x, y, &best)
	// More boxes on each side, in the order down the page, until one has
	// text.
	up_p, up_s, down_p, down_s := p, slot, p, slot
	up, down := true, true
	for reach := 1; (up || down) && !best.in_cell && (best.line < 0 || reach == 1); reach *= 4 {
		for _ in 0 ..< reach {
			if up {
				up_p, up_s, up = next_box(l, up_p, up_s, -1)
				if up {
					look(l, up_p, up_s, x, y, &best)
				}
			}
			if down {
				down_p, down_s, down = next_box(l, down_p, down_s, 1)
				if down {
					look(l, down_p, down_s, x, y, &best)
				}
			}
		}
	}
	if best.line < 0 {
		return
	}
	line := shaped_line(l, best.part, best.line)
	part := &l.parts[best.part]
	para := &part.paras[line.para]
	b := &l.doc.parts[best.part].blocks[best.slot]
	return {block = l.doc.starts[best.part] + best.slot, cell = document.cell_of(b, para.src), byte = para.base + text.line_index_for_x(line.line, (x - line.x) / line_scale(part, part.boxes[best.slot], best.line))}, true
}

// The part of a line that is in the selection, as byte offsets in the
// source text of its paragraph. `b`, `block`: the block of the line and
// its number.
@(private)
selected_part :: proc(para: ^Para, b: ^document.Block, block: int, line: Line, from, to: document.Address) -> (start, end: int, ok: bool) {
	if para.src == nil {
		return
	}
	// The addresses of the two ends of the line.
	cell := document.cell_of(b, para.src)
	first := document.Address{block = block, cell = cell, byte = para.base + line.line.start}
	last := document.Address{block = block, cell = cell, byte = para.base + line.line.end}
	if !document.before(first, to) || !document.before(from, last) {
		return
	}
	start = document.before(first, from) ? from.byte : first.byte
	end = document.before(to, last) ? to.byte : last.byte
	return start, end, start < end
}

// Makes the highlight quads of the selection between y0 and y1 (points).
selection_quads :: proc(l: ^Layout, s: document.Selection, y0, y1: f64, scale: f32, origin_y: f64, out: ^[dynamic]base.Quad) {
	from, to, ok := document.selection_range(s)
	if !ok {
		return
	}
	ranges: [dynamic][2]f32
	defer delete(ranges)
	for p in first_part_below(l, y0) ..< len(l.parts) {
		part := &l.parts[p]
		if part.top >= y1 {
			break
		}
		// The range from the top of the part.
		top, bottom := f32(y0 - part.top), f32(y1 - part.top)
		first := first_box_below(part, top)
		for box, n in part.boxes[first:] {
			if box.top >= bottom {
				break
			}
			block := l.doc.starts[p] + first + n
			b := &l.doc.parts[p].blocks[first + n]
			empties_selected(l, block, b, from, to, y0, y1, scale, origin_y, out)
			if is_figure(part, box) {
				figure_selected(l, part, box, b, block, from, to, scale, origin_y, out)
				continue
			}
			// Cells of a table: one box over them, and no text
			// highlight in them.
			if b.kind == .Table {
				if cells, has := document.table_selection(l.doc, s, block); has && cells_quads(l, part, box, b, cells, scale, origin_y, out) {
					continue
				}
			}
			// In the card of a code block only, as its text.
			quad_first := len(out)
			defer clip_box(l, part, first + n, scale, out, quad_first)
			// Of a table, the lines of the rows in the range only.
			spans := box_spans(part, box, top, bottom)
			live := [2]int{part.live_first, part.live_end}
			for span in spans.lines do for i in span.first ..< span.end {
				defer if span.pinned && i == span.end - 1 {
					header_trim(l, part, span, live)
				}
				line := part.lines[i]
				para := &part.paras[line.para]
				if !span.pinned && (line.top + line.height < top || line.top > bottom) {
					continue // a long block: only its lines in the range
				}
				start, end := selected_part(para, b, block, line, from, to) or_continue
				line = shaped_line(l, p, i)^
				text.line_x_ranges(line.line, start - para.base, end - para.base, &ranges)
				fit := line_scale(part, box, i)
				for r in ranges {
					append(out, rect_quad(line.x + r[0] * fit, line.top, max((r[1] - r[0]) * fit, 2), line.height, l.style.selection, 0, scale, part.top, origin_y))
				}
			}
		}
	}
}

// The empty lines of a block that the selection goes over: each has a
// narrow mark at its start, where its caret is, as high as its line, so
// the reader sees that the line break is selected. A line is selected
// from its caret place on: a selection that ends in an empty line, where
// its caret is, does not mark that line. Only the lines between y0 and
// y1 (points).
@(private)
empties_selected :: proc(l: ^Layout, block: int, b: ^document.Block, from, to: document.Address, y0, y1: f64, scale: f32, origin_y: f64, out: ^[dynamic]base.Quad) {
	for n in 1 ..= int(b.empties) {
		at := document.empty_address(l.doc, block, n) or_break
		if document.before(at, from) {
			continue
		}
		if !document.before(at, to) {
			break
		}
		x, top, height, _, _, p := caret_spot(l, at, false) or_break
		y := l.parts[p].top + f64(top)
		if y + f64(height) < y0 {
			continue
		}
		if y > y1 {
			break
		}
		append(out, rect_quad(x, top, EMPTY_MARK * l.m.body, height, l.style.selection, 0, scale, l.parts[p].top, origin_y))
	}
}

// The width of the mark of a selected empty line, in body sizes: about
// the width of a space.
EMPTY_MARK :: 0.25

// How round the corners of the box of selected cells are, in points. A
// corner of the box at a corner of the table goes round the frame of the
// table, on the same center (`TABLE_RADIUS`); each other corner has this
// one.
CELLS_RADIUS :: 4
// How far the box of selected cells is out of the lines of the grid
// around the cells, in pixels. Its line is that much wider than a line of
// the grid, so it is over all of each line along it.
CELLS_OUTSET :: 1
// How much of `selection_edge` the fill of the box has: a tint that the
// lines of the grid show through.
CELLS_TINT :: 0.1

// The edges of the cells of a table, in points from the top of the
// part: `xs` has the left edge of each column and the right edge of the
// table, from its frame (`table_frame`); `rows` the records of the rows
// that are laid out (`place_table`), which a table of many rows has some
// of; and `bottom` the bottom of the last of them.
@(private)
Table_Grid :: struct {
	xs:     []f32,
	rows:   []Row,
	bottom: f32,
}

// The grid of a table that has records, with `xs` in temporary memory.
// False when it has no rows laid out.
@(private)
table_grid :: proc(part: ^Part, box: Box, b: ^document.Block) -> (g: Table_Grid, ok: bool) {
	frame := table_frame_of(part, box, b) or_return
	if box.row_end <= box.row_first {
		return
	}
	g.xs = make([]f32, b.columns + 1, context.temp_allocator)
	for col in 0 ..< b.columns {
		g.xs[col] = column_left(frame, b, col)
	}
	g.xs[b.columns] = column_right(frame, b, b.columns - 1)
	g.rows = part.rows[box.row_first:box.row_end]
	g.bottom = frame_bottom(part.decor, box)
	return g, true
}

// The top of a row of a grid that is laid out, or for the row after the
// last of them, its bottom.
@(private)
grid_top :: proc(g: Table_Grid, row: int) -> f32 {
	return row < len(g.rows) ? g.rows[row].top : g.bottom
}

// The quads of the box over selected cells of a table: a light tint of
// `selection_edge`, which the lines of the grid show through, and a line
// of that color in it, with round corners. The box is a little out of
// the lines of the grid around the cells, and its line is over all of
// them. A line of the grid that goes on past a corner of the box (the
// frame of the table) goes into the curve of the corner: no corner of
// the grid shows out of the curve. False when the table has no grid to
// place it on.
@(private)
cells_quads :: proc(l: ^Layout, part: ^Part, box: Box, b: ^document.Block, cells: document.Cells, scale: f32, origin_y: f64, out: ^[dynamic]base.Quad) -> bool {
	g := table_grid(part, box, b) or_return
	// Of a table of many rows, the rows that are laid out: the box goes
	// down to the last of them, on the frame.
	laid := len(g.rows)
	if cells.rows[0] >= laid {
		return true
	}
	cells := cells
	cells.rows[1] = min(cells.rows[1], laid - 1)
	top, bottom := cells.rows[0] == 0, cells.rows[1] == laid - 1
	left, right := cells.columns[0] == 0, cells.columns[1] == b.columns - 1
	// The lines of the grid around the cells: the frame is in the table,
	// the line above a row is in the row before, and the line left of a
	// column is in that column.
	x0, x1 := g.xs[cells.columns[0]], g.xs[cells.columns[1] + 1]
	y0, y1 := grid_top(g, cells.rows[0]), grid_top(g, cells.rows[1] + 1)
	if !top {
		y0 -= 1
	}
	if !right {
		x1 += 1
	}
	outset := f32(CELLS_OUTSET) / max(scale, 1)
	x0, y0, x1, y1 = x0 - outset, y0 - outset, x1 + outset, y1 + outset
	// The corners at the corners of the table (the bits of `uvsize.y`
	// for a rectangle in the shader) go round its frame.
	corners: bit_set[Corner;u8]
	if top && left {corners += {.Top_Left}}
	if top && right {corners += {.Top_Right}}
	if bottom && left {corners += {.Bottom_Left}}
	if bottom && right {corners += {.Bottom_Right}}
	tint := l.style.selection_edge
	tint.a = u8(f32(tint.a) * CELLS_TINT)
	fill := rect_quad(x0, y0, x1 - x0, y1 - y0, tint, CELLS_RADIUS, scale, part.top, origin_y)
	round_corners(&fill, (TABLE_RADIUS + outset) * scale, corners)
	append(out, fill)
	edge := fill
	edge.uv.y = (1 + outset) * scale
	edge.color = l.style.selection_edge
	append(out, edge)
	return true
}

// Makes the highlight quads of the matches of Find between y0 and y1
// (points): the ones in the lines that show, each found among the
// matches, which are in the order of the document. `active` is the
// match that the reader is at; it has a color of its own.
find_quads :: proc(l: ^Layout, matches: []document.Match, active: int, y0, y1: f64, scale: f32, origin_y: f64, out: ^[dynamic]base.Quad) {
	if len(matches) == 0 {
		return
	}
	for p in first_part_below(l, y0) ..< len(l.parts) {
		part := &l.parts[p]
		if part.top >= y1 {
			break
		}
		top, bottom := f32(y0 - part.top), f32(y1 - part.top)
		first := first_box_below(part, top)
		for box, n in part.boxes[first:] {
			if box.top >= bottom {
				break
			}
			block := l.doc.starts[p] + first + n
			b := &l.doc.parts[p].blocks[first + n]
			// The matches of the block, if it has one.
			in_block := document.match_from(matches, {block = block})
			if in_block >= len(matches) || int(matches[in_block].block) != block {
				continue
			}
			quad_first := len(out)
			defer clip_box(l, part, first + n, scale, out, quad_first)
			// Of a table, the lines of the rows in the range only.
			spans := box_spans(part, box, top, bottom)
			live := [2]int{part.live_first, part.live_end}
			for span in spans.lines do for i in span.first ..< span.end {
				defer if span.pinned && i == span.end - 1 {
					header_trim(l, part, span, live)
				}
				line := part.lines[i]
				para := &part.paras[line.para]
				if (!span.pinned && (line.top + line.height < top || line.top > bottom)) || para.src == nil {
					continue
				}
				cell := document.cell_of(b, para.src)
				line_start, line_end := para.base + line.line.start, para.base + line.line.end
				from := document.match_from(matches[in_block:], {block = block, cell = cell, byte = line_start}) + in_block
				shaped: ^Line
				for m, k in matches[from:] {
					if int(m.block) != block || int(m.cell) != cell || int(m.start) >= line_end {
						break
					}
					start, end := max(int(m.start), line_start), min(int(m.end), line_end)
					if start >= end {
						continue
					}
					if shaped == nil {
						shaped = shaped_line(l, p, i)
					}
					x1, x2 := text.line_x_span(shaped.line, start - para.base, end - para.base)
					color := from + k == active ? l.style.find_active : l.style.find
					fit := line_scale(part, box, i)
					append(out, rect_quad(shaped.x + x1 * fit, shaped.top, max((x2 - x1) * fit, 2), shaped.height, color, FIND_RADIUS, scale, part.top, origin_y))
				}
			}
		}
	}
}

FIND_RADIUS :: 3 // points: the corners of the highlight of a match

// The check box of a task on the page, for a host that puts its own
// control on it.
Task_Place :: struct {
	x:     f32, // points; the side is `task_box_size`
	y:     f64,
	block: ^document.Block, // has the state of the task
	part:  ^document.Part, // of the block: the line of the task counts from it
}

// Writes the tasks whose boxes are between two heights of the page to
// `out`, down the page. Returns how many there are, which can be more
// than `out` has room for.
tasks_between :: proc(l: ^Layout, top, bottom: f64, out: []Task_Place) -> (count: int) {
	size := f64(task_box_size(l.m))
	// A box can reach out of its part at the two ends (`OVERHANG`), so
	// the parts next to the range are looked at too.
	for p in first_part_below(l, top - OVERHANG) ..< len(l.parts) {
		part := &l.parts[p]
		if part.top - OVERHANG >= bottom {
			break
		}
		// A part has one task for each block at most, so this looks at
		// each one.
		for task in part.tasks {
			// A box stands on a whole point of the page.
			y := math.round(part.top + f64(task.y))
			if y >= bottom {
				break
			}
			if y + size <= top {
				continue
			}
			if count < len(out) {
				out[count] = {task.x, y, &l.doc.parts[p].blocks[task.block], l.doc.parts[p]}
			}
			count += 1
		}
	}
	return
}

// The line of a text of a block that has a byte of it: the last line of
// the text that starts at the byte or before it. -1 for a text with no
// line. `src` is the text; nil gives -1.
@(private)
line_of_byte :: proc(part: ^Part, box: Box, b: ^document.Block, src: ^document.Text, byte: int) -> (found: int) {
	found = -1
	if src != nil && b.kind != .Table {
		// The lines of the text are in the order of its bytes.
		lo, hi := text_first(part, box), box.line_end
		for lo < hi {
			mid := (lo + hi) / 2
			line := part.lines[mid]
			if part.paras[line.para].base + line.line.start <= byte {
				lo = mid + 1
			} else {
				hi = mid
			}
		}
		if lo > text_first(part, box) {
			found = lo - 1
		}
	} else if src != nil {
		// In a table, the lines of the row of the cell only.
		first, end := box.line_first, box.line_end
		if box.row_end > box.row_first {
			row := cell_row(box, b, document.cell_of(b, src))
			if row < int(box.row_first) || row >= int(box.row_end) {
				return
			}
			first, end = int(part.rows[row].line), int(row_edge(part.rows, part.decor, box, row + 1).line)
		}
		for i in first ..< end {
			line := part.lines[i]
			para := &part.paras[line.para]
			if para.src == src && para.base + line.line.start <= byte {
				found = i
			}
		}
	}
	return
}

// The address for a caret at a point of the page. As `hit_test`, and
// also at text that has no line: an empty line of a code block, and a
// block with no text (an item of a list with nothing in it, code in a
// fence with no line of code).
caret_hit :: proc(l: ^Layout, x: f32, y: f64) -> (at: document.Address, upstream: bool, ok: bool) {
	if figure, on := figure_hit(l, y); on {
		return figure, false, true
	}
	p := part_at(l, y)
	if p < 0 {
		return
	}
	part := &l.parts[p]
	from_top := f32(y - part.top)
	// A block with no text has no line that `hit_test` can find: it is
	// the place when its box is the one with the point, or the nearest
	// one to a point between two boxes.
	near, gap := -1, max(f32)
	for box, slot in part.boxes {
		away := from_top < box.top ? box.top - from_top : max(from_top - box.bottom, 0)
		if away < gap {
			near, gap = slot, away
		}
	}
	if near >= 0 {
		b := &l.doc.parts[p].blocks[near]
		// The empty paragraphs of a block are at the bottom of its box.
		if b.empties > 0 && near < blocks_done(part) {
			each := empty_height(l)
			if into := from_top - (part.boxes[near].bottom - f32(b.empties) * each); into >= 0 && shows_empties(l, l.doc.starts[p] + near, b) {
				n := clamp(int(into / each) + 1, 1, int(b.empties))
				if at, has := document.empty_address(l.doc, l.doc.starts[p] + near, n); has {
					return at, false, true
				}
			}
		}
		// Code in a fence with no line of code is such a block too.
		if (b.kind == .Paragraph || b.kind == .Heading || b.kind == .Code) && len(b.text.bytes) == 0 {
			return {block = l.doc.starts[p] + near}, false, true
		}
		// And a cell of a table with no text, which has no line: the
		// cell that the point is in.
		if b.kind == .Table && gap == 0 {
			if cell, empty := empty_cell_hit(part, part.boxes[near], b, x, from_top); empty {
				return {block = l.doc.starts[p] + near, cell = cell}, false, true
			}
		}
	}
	for box, slot in part.boxes {
		if from_top < box.top || from_top >= box.bottom {
			continue
		}
		b := &l.doc.parts[p].blocks[slot]
		block := l.doc.starts[p] + slot
		if b.kind != .Code {
			break
		}
		// The line of the point, counted from the last line with a
		// record above it: each empty line after that one is one line
		// break more in the text.
		height := math.round(l.m.code_size * CODE_LINE_HEIGHT)
		bytes := b.text.bytes[:]
		top, byte := box.top + code_pad(l), 0
		for i in box.line_first ..< box.line_end {
			line := part.lines[i]
			para := &part.paras[line.para]
			if para.src != &b.text || line.top > from_top {
				continue
			}
			top, byte = line.top, para.base + line.line.end
		}
		down := int((from_top - top) / height)
		if byte > 0 {
			// Below a line with text: the point is in an empty line when
			// the bytes to it are line breaks, and the line itself ends
			// with one or with the text.
			if down < 1 {
				break
			}
			at := byte + down
			if at > len(bytes) || strings.count(string(bytes[byte:at]), "\n") != down || (at < len(bytes) && bytes[at] != '\n') {
				break
			}
			return {block = block, byte = at}, false, true
		}
		if down >= 0 && down < len(bytes) && strings.count(string(bytes[:down + 1]), "\n") == down + 1 {
			return {block = block, byte = down}, false, true
		}
		break
	}
	at = hit_test(l, x, y) or_return
	// The end of a line that goes on in the next line is the start of
	// that one too. For a point in the first of the two or above it,
	// the caret is at the end of that first line.
	if _, top, _, ok_down := caret_y(l, at, false); ok_down && top > y {
		_, top_up, _, _ := caret_y(l, at, true)
		upstream = top_up < top
	}
	return at, upstream, true
}

// Where a caret at an address of the document is: its x, the top of its
// line from the top of the part of its block, the height of the line,
// and that part. A byte where a line of a paragraph ends and the next
// one starts has two places: the start of the second line, and with
// `upstream` the end of the first one. False when the block has no
// records (`lay_out_block` makes them), and for a rule but in its empty
// paragraphs: it has no text.
caret_place :: proc(l: ^Layout, at: document.Address, upstream := false) -> (x, top, height: f32, part_index: int, ok: bool) {
	x, top, height, _, _, part_index, ok = caret_spot(l, at, upstream)
	return
}

// `caret_place` with the bar of the caret in that line too (`caret_bar`):
// its top from the top of the part, and its height.
@(private)
caret_spot :: proc(l: ^Layout, at: document.Address, upstream: bool) -> (x, top, height, bar_top, bar_height: f32, part_index: int, ok: bool) {
	if l.doc == nil || at.block < 0 || at.block >= l.doc.count {
		return
	}
	p, slot := document.locate(l.doc, at.block)
	part := &l.parts[p]
	b := &l.doc.parts[p].blocks[slot]
	// No text: only an empty paragraph of a rule has a place.
	src := document.text_at(l.doc, at)
	if slot >= len(part.boxes) || (src == nil && document.empty_of(l.doc, at) == 0) {
		return
	}
	// A long code block can have its first lines only, and a table of
	// many rows its first rows: the caret has a place when its line is
	// one of them.
	if slot >= blocks_done(part) && (b.kind == .Table ? at.cell >= part.next * b.columns : at.byte >= part.next) {
		return
	}
	box := part.boxes[slot]
	if is_figure(part, box) && document.empty_of(l.doc, at) == 0 {
		x, top, height = figure_caret(l, part, box, b, at) or_return
		bar_top, bar_height = top, height
		return x, top, height, bar_top, bar_height, p, true
	}
	if n := document.empty_of(l.doc, at); n > 0 {
		if !shows_empties(l, at.block, b) {
			return
		}
		// An empty paragraph: its line at the bottom of the box, where
		// a paragraph of the page starts.
		// It is a line of body text, whatever its block is (a heading).
		height = text_line_height(l, nil)
		top = box.bottom - height - f32(int(b.empties) - n) * empty_height(l)
		bar_top, bar_height = caret_bar(l, nil, top, height)
		// Where text typed there starts: a paragraph of the reader's
		// alignment, or of the alignment of an HTML tag that is open
		// before the block (`inside`), which is around the typed text
		// too. Not of the block's own tag ("<p align="left">"): it ends
		// before the typed text.
		align := b.aligned && b.inside ? b.align : reader_align(l, .Left)
		return l.column_x + aligned(align, l.column), top, height, bar_top, bar_height, p, true
	}
	found := caret_line(part, box, b, src, at.byte, upstream)
	if found < 0 && b.kind == .Table {
		// A cell with no text, which has no line (its paragraph has no
		// shaped text to make one of): in that cell, where its text
		// starts.
		x, top = empty_cell_caret(l, part, box, b, at.cell) or_return
		height = text_line_height(l, nil)
		bar_top, bar_height = caret_bar(l, nil, top, height)
		return x, top, height, bar_top, bar_height, p, true
	}
	if found < 0 {
		// Text with no line: an empty paragraph, or the empty lines at
		// the start of a code block. At the start of the block.
		left, _ := nest_x(l, b, at.block)
		x = l.column_x + left + (b.marker == .Alert ? alert_title_x(l, b) : 0)
		top = box.top
		// A heading with no text keeps the line of its level
		// (`place_para`), so the caret does not move when the first
		// character comes.
		height = text_line_height(l, b)
		if b.kind == .Code {
			height = math.round(l.m.code_size * CODE_LINE_HEIGHT)
			pad := code_pad(l)
			x += pad
			top += pad + height * f32(strings.count(string(src.bytes[:min(at.byte, len(src.bytes))]), "\n"))
		}
		bar_top, bar_height = caret_bar(l, b, top, height)
		return x, top, height, bar_top, bar_height, p, true
	}
	line := shaped_line(l, p, found)^
	para := &part.paras[line.para]
	height = line.height
	end := para.base + line.line.end
	if at.byte > end && para.mono {
		// An empty line of a code block has no line record: it is below
		// the last line that has one, one line for each line break.
		breaks := strings.count(string(src.bytes[end:min(at.byte, len(src.bytes))]), "\n")
		top = line.top + height * f32(breaks)
		bar_top, bar_height = caret_bar(l, b, top, height)
		return line.x, top, height, bar_top, bar_height, p, true
	}
	x = line.x + text.line_x_for_index(line.line, min(at.byte, end) - para.base) * line_scale(part, box, found)
	// On the line that the text of this line stands on, which a larger
	// font in it (a fallback font) can move.
	baseline := line_baseline(line.top, height, line.line.ascent, line.line.descent)
	bar_top, bar_height = caret_bar(l, b, line.top, height, baseline)
	if box_top, box_height, in_code := caret_code_box(l, para, at.byte, baseline); in_code {
		bar_top, bar_height = box_top, box_height
	}
	return x + caret_spaces(l, at, x, para.rtl), line.top, height, bar_top, bar_height, p, true
}

// The line that a caret at a byte of a text is in (`line_of_byte`), or
// with `upstream` the line before it, when that one ends at the byte
// and is of the same paragraph.
@(private)
caret_line :: proc(part: ^Part, box: Box, b: ^document.Block, src: ^document.Text, byte: int, upstream: bool) -> int {
	found := line_of_byte(part, box, b, src, byte)
	if upstream && found > box.line_first {
		line, before := part.lines[found], part.lines[found - 1]
		base := part.paras[line.para].base
		if before.para == line.para && base + line.line.start == byte && base + before.line.end == byte {
			return found - 1
		}
	}
	return found
}

// How far right of `x` a caret is that is after spaces at the end of
// the text of its block (`Address.spaces`), in the font of that text.
// Not out of the column: the spaces at the end of a full line do not
// go to a next line, and the caret stays in the page.
@(private)
caret_spaces :: proc(l: ^Layout, at: document.Address, x: f32, rtl := false) -> f32 {
	count := document.spaces_of(l.doc, at)
	if count <= 0 {
		return 0
	}
	runs := [1]text.Run{{start = 0, end = 1, font = block_font(l, document.block_at(l.doc, at.block))}}
	space := text.paragraph_create(" ", runs[:])
	defer text.paragraph_destroy(space)
	width := f32(count) * text.paragraph_natural_width(space)
	if rtl {
		return -clamp(width, 0, max(x - l.column_x, 0))
	}
	return clamp(width, 0, max(l.column_x + l.column - x, 0))
}

// Where the text of a cell of a table with no text would start: the
// left of a line with no width, as the alignment of its column puts it,
// and its top, in points of the part. False when its row is not laid
// out.
@(private)
empty_cell_caret :: proc(l: ^Layout, part: ^Part, box: Box, b: ^document.Block, cell: int) -> (x, top: f32, ok: bool) {
	if cell < 0 || cell >= len(b.cells) {
		return
	}
	g := table_grid(part, box, b) or_return
	row, column := cell / b.columns, cell % b.columns
	if row >= len(g.rows) {
		return
	}
	pad_x, pad_y := cell_pad(l)
	return g.xs[column] + pad_x + aligned(b.aligns[column], g.xs[column + 1] - g.xs[column] - 2 * pad_x), g.rows[row].top + pad_y, true
}

// The cell of a table with no text that a point is in (in points of the
// part). False for a point in a cell with text, and out of the rows that
// are laid out.
@(private)
empty_cell_hit :: proc(part: ^Part, box: Box, b: ^document.Block, x, y: f32) -> (cell: int, ok: bool) {
	row, column := table_cell_hit(part, box, b, x, y) or_return
	cell = row * b.columns + column
	return cell, cell < len(b.cells) && len(b.cells[cell].bytes) == 0
}

// The row and the column of the cell of a table that a point is in (in
// points of the part). False for a point out of the rows that are laid
// out.
@(private)
table_cell_hit :: proc(part: ^Part, box: Box, b: ^document.Block, x, y: f32) -> (row, column: int, ok: bool) {
	g := table_grid(part, box, b) or_return
	if x < g.xs[0] || x >= g.xs[b.columns] || y < g.rows[0].top || y >= g.bottom {
		return
	}
	for column + 1 < b.columns && x >= g.xs[column + 1] {
		column += 1
	}
	return row_at(part.rows, box, y) - int(box.row_first), column, true
}

// `caret_place` with the top of the line as a height of the page.
caret_y :: proc(l: ^Layout, at: document.Address, upstream: bool) -> (x: f32, y: f64, height: f32, ok: bool) {
	top: f32
	p: int
	x, top, height, p = caret_place(l, at, upstream) or_return
	return x, l.parts[p].top + f64(top), height, true
}

// The place for a caret one line above or below a caret, as near to the
// x `goal` as that line has a place. False when the caret has no place,
// and when what is laid out has no line of text there: the caret is in
// the first or the last line.
caret_line_step :: proc(l: ^Layout, at: document.Address, upstream: bool, goal: f32, down: bool) -> (next: document.Address, next_upstream: bool, ok: bool) {
	_, here, height := caret_y(l, at, upstream) or_return
	// A point above the line or below it; then farther, over what is
	// between two blocks, until the nearest text is of another line.
	// The steps are less than a line, so no line is left out: a block
	// with no text is found only by a point in it. Less than a line of
	// text also from a line that a picture made higher.
	reach := f64(max(min(height, text_line_height(l, nil)) / 2, 4))
	start := down ? here + f64(height) + 1 : here - 1
	// From the last line of a cell of a table (the first one, for a step
	// up), the next line is out of its row: no look at the height of the
	// row that a higher cell beside it gives it.
	if edge, last := cell_row_edge(l, at, here, down); last {
		start = down ? max(start, edge + 1) : min(start, edge - 1)
	}
	for probe := start; probe >= l.origin && probe <= l.origin + l.content_height; probe += down ? reach : -reach {
		next, next_upstream = caret_hit(l, goal, probe) or_return
		_, y, _ := caret_y(l, next, next_upstream) or_return
		if down ? y > here : y < here {
			return next, next_upstream, true
		}
	}
	return {}, false, false
}

// For a caret in a cell of a table, in the line at the height `here` of
// the page: the bottom of its row when the cell has no line below that
// one (`down`), or the top of its row when it has no line above it.
// False for each other caret, and where the cell has a line that way.
@(private)
cell_row_edge :: proc(l: ^Layout, at: document.Address, here: f64, down: bool) -> (edge: f64, ok: bool) {
	p, slot := document.locate(l.doc, at.block)
	b := &l.doc.parts[p].blocks[slot]
	part := &l.parts[p]
	if b.kind != .Table || slot >= len(part.boxes) || at.cell < 0 || at.cell >= len(b.cells) {
		return
	}
	box := part.boxes[slot]
	row := int(box.row_first) + at.cell / b.columns
	if row >= int(box.row_end) {
		return
	}
	src := &b.cells[at.cell]
	top := f32(here - part.top)
	below := row_edge(part.rows, part.decor, box, row + 1)
	for line in part.lines[part.rows[row].line:below.line] {
		if part.paras[line.para].src == src && (down ? line.top > top + 0.5 : line.top < top - 0.5) {
			return
		}
	}
	return part.top + f64(down ? below.top : part.rows[row].top), true
}

// The place at the start or at the end of the line that a caret is in.
// The end of a line that goes on in the next line is the byte where
// that one starts, with `upstream`. False when the caret has no place.
caret_line_end :: proc(l: ^Layout, at: document.Address, upstream: bool, end: bool) -> (next: document.Address, next_upstream: bool, ok: bool) {
	_, _, _, p := caret_place(l, at, upstream) or_return
	// An empty paragraph is a line with one place.
	if document.empty_of(l.doc, at) > 0 {
		return at, false, true
	}
	_, slot := document.locate(l.doc, at.block)
	part := &l.parts[p]
	src := document.text_at(l.doc, at)
	bytes := src.bytes[:]
	next = at
	next.spaces = 0
	found := caret_line(part, part.boxes[slot], &l.doc.parts[p].blocks[slot], src, at.byte, upstream)
	line_start, line_end := 0, -1
	if found >= 0 {
		line := part.lines[found]
		base := part.paras[line.para].base
		line_start, line_end = base + line.line.start, base + line.line.end
	}
	if at.byte > line_end {
		// An empty line of a code block, or a text with no line: from
		// the line break before the byte to the one after it.
		next.byte = document.paragraph_end(bytes, at.byte, end)
		return next, false, true
	}
	if !end {
		next.byte = line_start
		return next, false, true
	}
	next.byte = line_end
	if line_end > line_start && bytes[line_end - 1] == '\n' {
		// The line break is the end of a line of code.
		next.byte = line_end - 1
	} else if line_end < len(bytes) && bytes[line_end] != '\n' {
		next_upstream = true
	}
	// The end of the last line of a text is after the spaces that the
	// source has there.
	return document.with_end_spaces(l.doc, next), next_upstream, true
}

// Where a caret is in a document with no block: where the first line of
// its first paragraph starts when text comes. `top` is from the top of
// the page (`Layout.origin`).
caret_place_empty :: proc(l: ^Layout) -> (x, top, height: f32) {
	return l.column_x, l.panel.height + part_start(l, 0), text_line_height(l, nil)
}

// The bar of a caret in a line of the page: as high as the font of the
// text of the line (from the top of its tall letters to the bottom of the
// ones that go below the line), where that text stands in the line. Not
// the height of the line: with a wide line spacing that is much more
// than the text, and the text views of the system draw the caret as high
// as the text, larger in a heading. `b` is the block of the line; nil
// for a line of body text with no block. `baseline` is the line that the
// text stands on, for a line that has shaped text; with none, the text
// is in the middle of the line (`line_baseline`).
@(private)
caret_bar :: proc(l: ^Layout, b: ^document.Block, top, line_height: f32, baseline: Maybe(f32) = nil) -> (bar_top, bar_height: f32) {
	text_font := block_font(l, b)
	if text_font == nil {
		return top, line_height
	}
	ascent, descent, _ := text.font_metrics(text_font)
	bar_height = min(ascent + descent, line_height)
	base_y := baseline.? or_else line_baseline(top, line_height, ascent, descent)
	return clamp(base_y - ascent, top, top + line_height - bar_height), bar_height
}

// The font of the plain text of a block: the code font in a code block,
// the font of its level in a heading, the body font in each other one and
// for no block.
@(private)
block_font :: proc(l: ^Layout, b: ^document.Block) -> base.Font {
	if b != nil && b.kind == .Code {
		return font(l, .Mono, l.m.code_size)
	}
	if alert_small_title(b) {
		return span_font(l, {}, alert_title_size(l), true)
	}
	heading := b != nil && b.kind == .Heading
	return span_font(l, {}, l.m.body * HEADING_SCALE[heading ? b.level : 0], heading)
}

// The height of a line of the text of a paragraph or of a heading; of
// body text for no block.
@(private)
text_line_height :: proc(l: ^Layout, b: ^document.Block) -> f32 {
	if alert_small_title(b) {
		return alert_title_line(l)
	}
	if b != nil && b.kind == .Heading {
		return l.m.body * HEADING_SCALE[b.level] * HEADING_LINE_HEIGHT
	}
	return math.round(l.m.body * l.m.line_height)
}

// `caret_y` for the bar of the caret (`caret_bar`): what a host shows.
caret_bar_y :: proc(l: ^Layout, at: document.Address, upstream: bool) -> (x: f32, y: f64, height: f32, ok: bool) {
	lx, _, _, bar_top, bar_height, p := caret_spot(l, at, upstream) or_return
	return lx, l.parts[p].top + f64(bar_top), bar_height, true
}

// `caret_place_empty` for the bar of the caret.
caret_bar_empty :: proc(l: ^Layout) -> (x, top, height: f32) {
	line_height: f32
	x, top, line_height = caret_place_empty(l)
	top, height = caret_bar(l, nil, top, line_height)
	return
}

// The quad of the caret of a document with no block, as `caret_quad`.
caret_quad_empty :: proc(l: ^Layout, scale: f32, origin_y: f64, out: ^[dynamic]base.Quad) {
	x, top, height := caret_bar_empty(l)
	append(out, rect_quad(x - 0.5, top, max(1, 2 / scale), height, l.style.text, 0, scale, l.origin, origin_y))
}

// The quad of a caret at an address, in the display space of
// `selection_quads`. Nothing when the caret has no place.
caret_quad :: proc(l: ^Layout, at: document.Address, upstream: bool, y0, y1: f64, scale: f32, origin_y: f64, out: ^[dynamic]base.Quad) {
	// Not for a caret whose block is out of the range that is shown:
	// its place needs the shaped text of its line.
	if l.doc == nil || at.block < 0 || at.block >= l.doc.count {
		return
	}
	part_index, slot := document.locate(l.doc, at.block)
	part := &l.parts[part_index]
	if slot >= len(part.boxes) || part.top + f64(part.boxes[slot].bottom) < y0 || part.top + f64(part.boxes[slot].top) > y1 {
		return
	}
	x, _, _, top, height, p, ok := caret_spot(l, at, upstream)
	if !ok {
		return
	}
	// One point wide at least, and two device pixels.
	quad_first := len(out)
	append(out, rect_quad(x - 0.5, top, max(1, 2 / scale), height, l.style.text, 0, scale, l.parts[p].top, origin_y))
	// Not out of the card of a code block that moved sideways.
	clip_box(l, part, slot, scale, out, quad_first)
}
