package layout

import "../document"
import "../text"
import "core:bytes"
import "core:slice"

// Where the blocks of the page are, for a reader who does not see it (an
// accessibility client of a host). Nothing here lays out.

// A rectangle of the page: x in the view, y a height of the page.
Page_Rect :: struct {
	x, y, width, height: f64,
}

// Where a block is. `exact` is false when the block has no records yet:
// the rectangle is then from the estimated heights of its part, a hint
// until a layout of that part.
Block_Frame :: struct {
	using rect: Page_Rect,
	exact:      bool,
}

// The frames of the blocks of part `p` from slot `first` to `end`. A
// block with no records is below the last box of its part, after the
// estimated heights of the blocks between: one walk gives all of them.
// A block that is laid out only to a line or a row has the estimate of
// the rest of it that the part's height has (`in_block_rest`), and the
// blocks below it start after that.
@(private = "file")
part_frames :: proc(l: ^Layout, p, first, end: int, out: []Block_Frame) {
	part := &l.parts[p]
	blocks := document.part_blocks(l.doc.parts[p])
	block := l.doc.starts[p]
	y := part.top + f64(part.y)
	unfinished := -1
	if part.in_block && len(part.boxes) > 0 {
		unfinished = len(part.boxes) - 1
		y += f64(in_block_rest(l, part, &blocks[unfinished], part.boxes[unfinished]))
	}
	for s in len(part.boxes) ..< first {
		y += f64(estimate_block(l, block + s, &blocks[s]))
	}
	for s in first ..< end {
		b := &blocks[s]
		left, right := nest_x(l, b, block + s)
		f := &out[s - first]
		f.x, f.width = f64(l.column_x + left), f64(max(l.column - left - right, 0))
		if s < len(part.boxes) {
			box := part.boxes[s]
			f.y, f.height, f.exact = part.top + f64(box.top), f64(box.bottom - box.top), s != unfinished
			if s == unfinished {
				f.height = max(f.height, y - f.y)
			}
		} else {
			f.y, f.height, f.exact = y, f64(estimate_block(l, block + s, b)), false
			y += f.height
		}
	}
}

// The frames of the blocks from `first` on, as many as `out` has room
// for and the document has. Returns how many it wrote.
block_frames :: proc(l: ^Layout, first: int, out: []Block_Frame) -> int {
	if l.doc == nil || first < 0 || first >= l.doc.count {
		return 0
	}
	end := min(l.doc.count, first + len(out))
	for block := first; block < end; {
		p, slot := document.locate(l.doc, block)
		count := min(l.doc.parts[p].count - slot, end - block)
		part_frames(l, p, slot, slot + count, out[block - first:][:count])
		block += count
	}
	return end - first
}

// Where a block is (`cell` -1), or a cell of a table (from 0, row by
// row). A cell whose row has no records has the frame of its table, not
// exact. A block in a closed alert has no height. False for no such
// block or cell.
block_frame :: proc(l: ^Layout, block, cell: int) -> (frame: Block_Frame, ok: bool) {
	if l.doc == nil || block < 0 || block >= l.doc.count {
		return
	}
	if cell >= 0 && document.text_at(l.doc, {block = block, cell = cell}) == nil {
		return
	}
	p, slot := document.locate(l.doc, block)
	part_frames(l, p, slot, slot + 1, ([^]Block_Frame)(&frame)[:1])
	part := &l.parts[p]
	b := &l.doc.parts[p].blocks[slot]
	if cell >= 0 && b.kind == .Table && slot < len(part.boxes) {
		if rect, laid := cell_frame(part, part.boxes[slot], b, cell); laid {
			frame.rect, frame.exact = rect, true
		} else {
			frame.exact = false
		}
	}
	return frame, true
}

// The rectangle of a cell of a table whose row is laid out.
@(private = "file")
cell_frame :: proc(part: ^Part, box: Box, b: ^document.Block, cell: int) -> (rect: Page_Rect, ok: bool) {
	if box.across > 0 {
		row := cell_row(box, b, cell)
		left, right, bottom := max(f32), min(f32), min(f32)
		for line in part.lines[part.rows[row].line:row_edge(part.rows, part.decor, box, row + 1).line] {
			if part.paras[line.para].src == &b.cells[cell] {
				left, right = min(left, line.x), max(right, line.x + line.line.width)
				bottom = max(bottom, line.top + line.height)
			}
		}
		if right < left {
			return
		}
		top := part.rows[row].top
		return {f64(left), part.top + f64(top), f64(right - left), f64(bottom - top)}, true
	}
	g := table_grid(part, box, b) or_return
	row, column := cell / b.columns, cell % b.columns
	if row >= len(g.rows) {
		return
	}
	top := grid_top(g, row)
	return {f64(g.xs[column]), part.top + f64(top), f64(g.xs[column + 1] - g.xs[column]), f64(grid_top(g, row + 1) - top)}, true
}

// Appends the rectangles of a range of the text of a block or of a cell
// (bytes of `Text.bytes`, `from` before `to`; `cell` as in an address),
// one for each line that it is on, in their order (an empty line of code
// with no width). Only lines that are laid out: none for a block with no
// records. An empty range gives the place of a caret
// there, as wide as nothing.
range_rects :: proc(l: ^Layout, block, cell, from, to: int, out: ^[dynamic]Page_Rect) {
	at := document.Address{block = block, cell = cell, byte = from}
	if l.doc == nil || from > to || document.text_at(l.doc, at) == nil {
		return
	}
	if from == to {
		if x, top, height, p, ok := caret_place(l, at); ok {
			append(out, Page_Rect{f64(x), l.parts[p].top + f64(top), 0, f64(height)})
		}
		return
	}
	p, slot := document.locate(l.doc, block)
	part := &l.parts[p]
	if slot >= len(part.boxes) {
		return
	}
	box := part.boxes[slot]
	b := &l.doc.parts[p].blocks[slot]
	src := document.text_at(l.doc, at)
	// The lines from the one of `from` on. Of a table, the lines of the
	// row of the cell, where those of its other cells are too.
	first, end := line_of_byte(part, box, b, src, from), box.line_end
	if b.kind == .Table && box.row_end > box.row_first {
		row := cell_row(box, b, cell)
		if row >= int(box.row_end) {
			return
		}
		end = int(row_edge(part.rows, part.decor, box, row + 1).line)
	}
	if first < 0 {
		first = box.line_first
	}
	until := document.Address{block = block, cell = cell, byte = to}
	start_count := len(out)
	for i in first ..< end {
		line := part.lines[i]
		para := &part.paras[line.para]
		if para.src != src {
			continue
		}
		if b.kind != .Table && para.base + line.line.start >= to {
			break
		}
		start, stop := selected_part(para, b, block, line, at, until) or_continue
		shaped := shaped_line(l, p, i)
		fit := line_scale(part, box, i)
		x1 := text.line_x_for_index(shaped.line, start - para.base) * fit
		x2 := text.line_x_for_index(shaped.line, stop - para.base) * fit
		if x2 < x1 {
			x1, x2 = x2, x1
		}
		append(out, Page_Rect{f64(shaped.x + x1), part.top + f64(shaped.top), f64(x2 - x1), f64(shaped.height)})
	}
	// A figure that shows as a drawing has no lines of code.
	if b.kind != .Code || is_figure(part, box) {
		return
	}
	// An empty line of code has no line record, only its height: the
	// place of a caret on it, as wide as nothing, among the others. A run
	// of empty lines has the place of its first line, and a line more
	// for each next one. Only lines that are laid out.
	code := src.bytes
	limit := min(to, len(code))
	if slot >= blocks_done(part) {
		limit = min(limit, part.next)
	}
	for k := from; k < limit; {
		next := bytes.index_byte(code[k:limit], '\n')
		if next < 0 {
			break
		}
		k += next
		if k > 0 && code[k - 1] != '\n' {
			k += 1
			continue
		}
		x, top, height, cp, ok := caret_place(l, {block = block, cell = cell, byte = k})
		if !ok {
			break
		}
		// Each from the first, as the caret counts them: no sum that
		// rounds a little more on each line.
		for n := 0; k < limit && code[k] == '\n'; n, k = n + 1, k + 1 {
			append(out, Page_Rect{f64(x), l.parts[cp].top + f64(top) + f64(n) * f64(height), 0, f64(height)})
		}
	}
	slice.sort_by(out[start_count:], proc(a, b: Page_Rect) -> bool { return a.y < b.y })
}

// The first byte of each line that the layout breaks the text of a block
// or a cell into, in their order. None for a block with no layout.
line_starts :: proc(l: ^Layout, block, cell: int, out: ^[dynamic]int) {
	at := document.Address{block = block, cell = cell}
	src := l.doc == nil ? nil : document.text_at(l.doc, at)
	if src == nil {
		return
	}
	p, slot := document.locate(l.doc, block)
	part := &l.parts[p]
	if slot >= len(part.boxes) {
		return
	}
	first := len(out)
	// The lines of a table are of all of its cells, row by row.
	for line in part.lines[part.boxes[slot].line_first:part.boxes[slot].line_end] {
		para := &part.paras[line.para]
		if para.src == src {
			append(out, para.base + line.line.start)
		}
	}
	// An empty line of code has no line of the layout: it starts after
	// its line break (16 bytes in a step, `bytes.index_byte`), or at the
	// start of the text. A break at the end of the text starts an empty
	// last line (code that ends with an empty line).
	append(out, 0)
	next := 0
	for {
		found := bytes.index_byte(src.bytes[next:], '\n')
		if found < 0 {
			break
		}
		next += found + 1
		append(out, next)
	}
	slice.sort(out[first:])
	unique := slice.unique(out[first:])
	resize(out, first + len(unique))
}

// False for a figure whose drawing the layout made and that failed: the
// page shows its code (with a message for an error in its text), not a
// drawing. A figure that was not made yet counts as one that shows; this
// makes none.
figure_shows :: proc(l: ^Layout, b: ^document.Block) -> bool {
	if l.pictures == nil || b.figure == 0 || b.as_code {
		return false
	}
	record, made := l.pictures.by_address[figure_key(b)]
	return !made || !record.figure || (record.state != .Message && record.state != .Failed)
}
