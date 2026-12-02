// Port of src/diagrams/block/layout.ts.
package diagram_block

import "core:math"
import "core:strings"
import layout_ "../../layout"
import shared "../../shared"

// Counts and grid places are `f64`, as JavaScript numbers: a column count can be any integer the
// source writes. A list index is an `int`.
//
// A gap list of the upstream can have holes, which read as 0 (`?? 0`): here a hole is a 0. The
// upstream's shared empty list `NO_GAPS` (and `NO_HEIGHTS`) is a nil list.
Cell :: struct {
	children: [dynamic]^Cell,
	// Grid width of this container: a positive count, or -1 to put every child on one row.
	columns:  f64,
	span:     f64,
	space:    bool,
	// Height reserved above a container's grid for its title.
	head:     f64,
	// Size the content needs. Set by the caller for leaves, computed here for containers.
	nw:       f64,
	nh:       f64,
	// Placement: grid position, then center and size in pixels.
	col:      f64,
	row:      f64,
	cols:     f64,
	heights:  [dynamic]f64,
	// Extra space after each row or column.
	row_gaps: [dynamic]f64,
	col_gaps: [dynamic]f64,
	x:        f64,
	y:        f64,
	w:        f64,
	h:        f64,
}

@(private = "file")
MAX_SPAN :: 1000

cell :: proc(nw: f64, nh: f64, span: f64 = 1) -> Cell {
	return {columns = -1, span = span, nw = nw, nh = nh}
}

// `Number.isInteger`
@(private = "file")
is_integer :: proc(n: f64) -> bool {
	return layout_.is_finite(n) && math.floor(n) == n
}

calculate_block_position :: proc(columns: f64, position: f64) -> (px: f64, py: f64, err: ^shared.Error) {
	if columns == 0 || !is_integer(columns) {
		return 0, 0, shared.new_error("Columns must be an integer !== 0.", .Semantic, {type = "block"})
	}
	if position < 0 || !is_integer(position) {
		return 0, 0, shared.new_error(
			strings.concatenate({"Position must be a non-negative integer.", shared.js_number(position)}),
			.Semantic,
			{type = "block"},
		)
	}
	if columns < 0 {
		return position, 0, nil
	}
	return math.mod(position, columns), math.floor(position / columns), nil
}

// `list[i] ?? 0`
gap_at :: proc(list: [dynamic]f64, i: int) -> f64 {
	return i >= 0 && i < len(list) ? list[i] : 0
}

// Puts each child in its grid cell and sizes the container. Every column is as wide as the widest
// block needs. Every row that holds a plain block is as tall as the tallest block in the container,
// as in Mermaid; a row of nothing but containers is only as tall as they need.
@(private = "file")
measure :: proc(box: ^Cell, gap: f64, inset: f64) -> ^shared.Error {
	columns := box.columns
	heights := make([dynamic]f64)
	position: f64 = 0
	cols: f64 = 0
	cw: f64 = 0
	tallest: f64 = 0
	for child in box.children {
		px, py := calculate_block_position(columns, position) or_return
		// Mermaid lets a block wider than the rest of its row stick out of the grid. Here it stops at the last column.
		span: f64 = child.span >= 1 ? layout_.js_min(child.span, MAX_SPAN) : 1
		if columns > 0 && span > columns - px {
			span = columns - px
		}
		child.span = span
		child.col = px
		child.row = py
		position += span
		if px + span > cols {
			cols = px + span
		}
		row := int(py)
		if row == len(heights) {
			append(&heights, 0)
		}
		if len(child.children) == 0 {
			heights[row] = -1
		} else if heights[row] >= 0 && child.nh > heights[row] {
			heights[row] = child.nh
		}
		if child.space {
			continue
		}
		width := (child.nw - gap * (span - 1)) / span
		if width > cw {
			cw = width
		}
		if child.nh > tallest {
			tallest = child.nh
		}
	}
	height := f64(len(heights) - 1) * gap + total(box.row_gaps)
	for row in 0 ..< len(heights) {
		if heights[row] < 0 {
			heights[row] = tallest
		}
		height += heights[row]
	}
	box.cols = cols
	box.heights = heights
	box.nw = layout_.js_max(box.nw, cols * cw + (cols - 1) * gap + total(box.col_gaps) + 2 * inset)
	box.nh = height + 2 * inset + box.head
	return nil
}

// Gives each child its cell, sharing out any room the container has beyond what it needs.
@(private = "file")
arrange :: proc(box: ^Cell, gap: f64, inset: f64) {
	cols := box.cols
	heights := box.heights
	row_gaps := box.row_gaps
	col_gaps := box.col_gaps
	rows := len(heights)
	cw := (box.w - 2 * inset - (cols - 1) * gap - total(col_gaps)) / cols
	room := box.h - 2 * inset - box.head - f64(rows - 1) * gap - total(row_gaps)
	offsets := make([dynamic]f64)
	if len(col_gaps) > 0 {
		sum: f64 = 0
		for col := 0; f64(col) < cols; col += 1 {
			append(&offsets, sum)
			sum += gap_at(col_gaps, col)
		}
	}
	needed: f64 = 0
	for height in heights {
		needed += height
	}
	scale := needed > 0 ? room / needed : 0
	share := needed > 0 ? 0 : room / f64(rows)
	left := box.x - box.w / 2 + inset
	top := box.y - box.h / 2 + inset + box.head
	row := 0
	for child in box.children {
		for ; f64(row) < child.row; row += 1 {
			top += heights[row] * scale + share + gap + gap_at(row_gaps, row)
		}
		col := int(child.col)
		span := int(child.span)
		before := gap_at(offsets, col)
		child.w = cw * child.span + gap * (child.span - 1) + gap_at(offsets, col + span - 1) - before
		child.h = heights[row] * scale + share
		child.x = left + child.col * (cw + gap) + before + child.w / 2
		child.y = top + child.h / 2
	}
}

@(private = "file")
total :: proc(gaps: [dynamic]f64) -> f64 {
	sum: f64 = 0
	for gap in gaps {
		sum += gap
	}
	return sum
}

// Lays out a tree of cells in place. The root has no border, so its grid starts at the origin.
layout :: proc(root: ^Cell, gap: f64) -> (width: f64, height: f64, err: ^shared.Error) {
	order := make([dynamic]^Cell)
	append(&order, root)
	for i := 0; i < len(order); i += 1 {
		for child in order[i].children {
			append(&order, child)
		}
	}
	for i := len(order) - 1; i >= 0; i -= 1 {
		box := order[i]
		if len(box.children) > 0 {
			measure(box, gap, i == 0 ? 0 : gap) or_return
		}
	}
	root.w = root.nw
	root.h = root.nh
	root.x = root.w / 2
	root.y = root.h / 2
	for i := 0; i < len(order); i += 1 {
		box := order[i]
		if len(box.children) > 0 {
			arrange(box, gap, i == 0 ? 0 : gap)
		}
	}
	return root.w, root.h, nil
}
