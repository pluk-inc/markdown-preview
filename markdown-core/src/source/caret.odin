package source

import "../base"
import "../text"

// A caret is at an offset of the text. The end of a row that goes on in
// the next row is the same offset as the start of that one: `upstream`
// says that the caret shows at the end of the first of the two.

// The rows of a line: the kept ones, or ones that are shaped for the
// call, which the caller lets go (`rows_end`) when `own` has them.
@(private)
rows_of :: proc(v: ^View, line: int) -> (rows: Kept, own: bool) {
	if kept := kept_of(v, line); kept != nil {
		return kept^, false
	}
	return shape_rows(v, line), true
}

@(private)
rows_end :: proc(rows: Kept, own: bool) {
	if own {
		kept_destroy(rows)
	}
}

// The row of a line that a caret at a byte of the line is in.
@(private)
row_with :: proc(rows: []text.Line, byte: int, upstream: bool) -> (index: int) {
	for row, i in rows {
		if row.start > byte {
			break
		}
		index = i
	}
	if upstream && index > 0 && rows[index].start == byte {
		index -= 1
	}
	return
}

// The line and the byte in it of an offset: one in the line break of a
// line is at the end of the line.
@(private)
in_line :: proc(v: ^View, offset: int) -> (line, start, byte: int) {
	line = line_of(v, clamp(offset, 0, len(v.text)))
	end: int
	start, end = line_range(v, line)
	return line, start, clamp(offset - start, 0, end - start)
}

// Gives a line the count of rows of its shaped text, when it has none
// that is kept: a caret that comes to a line far from the view has its
// row there. The text at the height `anchor` stays at that height.
// True when the line got another count.
measure :: proc(v: ^View, offset: int, anchor: f64) -> bool {
	line, _, _ := in_line(v, offset)
	if kept_of(v, line) != nil {
		return false
	}
	place := take_place(v, anchor)
	own := shape_rows(v, line)
	before := v.rows[line]
	set_rows(v, line, len(own.rows))
	kept_destroy(own)
	restore_place(v, place)
	return v.rows[line] != before
}

// The offset of the first byte of the row at a height of the page. A
// line that the view does not keep is shaped for it (`take_place` gives
// the start of such a line: a scroll does not shape), and the kept
// lines stay as they are.
row_start_at :: proc(v: ^View, y: f64) -> int {
	line, top := line_at(v, y)
	start, _ := line_range(v, line)
	kept, own := rows_of(v, line)
	defer rows_end(kept, own)
	if len(kept.rows) == 0 {
		return start
	}
	return start + kept.rows[clamp(int((y - top) / f64(v.row)), 0, len(kept.rows) - 1)].start
}

// Where the caret at an offset shows: its x in the view, and the top of
// its row on the page.
caret_spot :: proc(v: ^View, offset: int, upstream: bool) -> (x: f32, top: f64) {
	line, _, byte := in_line(v, offset)
	kept, own := rows_of(v, line)
	defer rows_end(kept, own)
	rows := kept.rows
	x, top = v.text_x, line_top(v, line)
	if len(rows) > 0 {
		index := row_with(rows, byte, upstream)
		x += row_x(v, &kept, index) + text.line_x_for_index(rows[index], byte)
		top += f64(index) * f64(v.row)
	}
	return
}

// The bar of the caret at an offset: as high as the text, in the middle
// of the height of its row.
caret_bar :: proc(v: ^View, offset: int, upstream: bool) -> (x: f32, top: f64, height: f32) {
	x, top = caret_spot(v, offset, upstream)
	return x, top + f64(v.row - v.bar) / 2, v.bar
}

// The offset of the caret that is nearest to a point (x in the view, y
// on the page).
offset_at :: proc(v: ^View, x: f32, y: f64) -> (offset: int, upstream: bool) {
	offset, upstream, _ = offset_hit(v, x, y)
	return
}

// `offset_at`, and whether the point is on the text of its row: not
// left or right of it, and not in an empty line.
offset_hit :: proc(v: ^View, x: f32, y: f64) -> (offset: int, upstream, inside: bool) {
	line, top := line_at(v, y)
	return offset_in(v, line, int((y - top) / f64(v.row)), x)
}

// The offset of the caret nearest to an x, in a row of a line (the last
// row for a number past it), and whether the x is on the text of the row.
@(private)
offset_in :: proc(v: ^View, line, row: int, x: f32) -> (offset: int, upstream, inside: bool) {
	start, _ := line_range(v, line)
	kept, own := rows_of(v, line)
	defer rows_end(kept, own)
	rows := kept.rows
	if len(rows) == 0 {
		return start, false, false
	}
	index := clamp(row, 0, len(rows) - 1)
	local := x - v.text_x - row_x(v, &kept, index)
	byte := text.line_index_for_x(rows[index], local)
	left, right := text.line_x_span(rows[index], rows[index].start, rows[index].end)
	return start + byte, index < len(rows) - 1 && byte == rows[index].end && byte > rows[index].start, local >= min(left, right) && local <= max(left, right)
}

// The offset one row above a caret or below it, at the x `goal`. False
// in the first row of the text for up, and in the last one for down.
row_step :: proc(v: ^View, offset: int, upstream, down: bool, goal: f32) -> (to: int, to_upstream: bool, ok: bool) {
	line, _, byte := in_line(v, offset)
	index, count: int
	{
		kept, own := rows_of(v, line)
		defer rows_end(kept, own)
		index, count = row_with(kept.rows, byte, upstream), len(kept.rows)
	}
	switch {
	case down && index + 1 < count:
		index += 1
	case down:
		if line + 1 >= len(v.starts) {
			return offset, upstream, false
		}
		line, index = line + 1, 0
	case index > 0:
		index -= 1
	case:
		if line == 0 {
			return offset, upstream, false
		}
		line, index = line - 1, max(int)
	}
	to, to_upstream, _ = offset_in(v, line, index, goal)
	return to, to_upstream, true
}

// The two ends of the row that a caret is in, as offsets of the text.
// `wraps`: the row goes on in the next one, so a caret at its end is
// upstream.
row_range :: proc(v: ^View, offset: int, upstream: bool) -> (first, last: int, wraps: bool) {
	line, start, byte := in_line(v, offset)
	kept, own := rows_of(v, line)
	defer rows_end(kept, own)
	rows := kept.rows
	if len(rows) == 0 {
		return start, start, false
	}
	index := row_with(rows, byte, upstream)
	return start + rows[index].start, start + rows[index].end, index < len(rows) - 1
}

// Where the text of the lines starts, in the view: the numbers of the
// lines are left of it.
text_left :: proc(v: ^View) -> f32 {
	return v.text_x - TEXT_LEFT * v.style.zoom
}

// The quad of a rectangle of the page; `radius` (points): of its
// corners.
@(private)
rect :: proc(x, width: f32, top: f64, height: f32, color: base.Color, scale: f32, origin_y: f64, radius: f32 = 0) -> base.Quad {
	x0, x1 := f32(pixel(f64(x), scale)), f32(pixel(f64(x + width), scale))
	y0, y1 := pixel(top, scale), pixel(top + f64(height), scale)
	return {pos = {x0, f32(y0 - origin_y)}, size = {max(x1 - x0, 1), f32(max(y1 - y0, 1))}, uv = {radius * scale, 0}, color = color, kind = .Rect}
}

// The quad of the caret at an offset, when its line has its shaped
// text (as each line that shows has) and its row is between the heights
// y0 and y1 of the page: one point wide at least, and two device
// pixels.
caret_quad :: proc(v: ^View, offset: int, upstream: bool, y0, y1: f64, scale: f32, origin_y: f64, out: ^[dynamic]base.Quad) {
	if line, _, _ := in_line(v, offset); kept_of(v, line) == nil {
		return
	}
	x, top, height := caret_bar(v, offset, upstream)
	if top + f64(height) < y0 || top > y1 {
		return
	}
	append(out, rect(x - 0.5, max(1, 2 / scale), top, height, v.style.text, scale, origin_y))
}

// The first and the last of the `count` rows (one at least) of a line at
// the height `top` that are between the heights y0 and y1 of the page.
rows_in :: proc(v: ^View, count: int, top, y0, y1: f64) -> (k0, k1: int) {
	k0 = clamp(int((y0 - top) / f64(v.row)), 0, count - 1)
	k1 = clamp(int((y1 - top) / f64(v.row)), 0, count - 1)
	return
}

// The quads behind the text from the offset `from` to the offset `to`,
// for the rows between the heights y0 and y1 of the page that have
// their shaped text. A line break that is selected shows as the width
// of one character after the end of its line.
selection_quads :: proc(v: ^View, from, to: int, y0, y1: f64, scale: f32, origin_y: f64, out: ^[dynamic]base.Quad) {
	if from >= to {
		return
	}
	walk := walk_from(v, y0)
	for line, top in walk_next(&walk, y1) {
		walk_step(&walk)
		start, end := line_range(v, line)
		kept := kept_of(v, line)
		if kept == nil || to < start || from > end {
			continue
		}
		if len(kept.rows) == 0 {
			// An empty line: only its line break can be selected.
			if from <= start && to > end {
				append(out, rect(v.text_x, v.cell, top, v.row, v.style.selection, scale, origin_y))
			}
			continue
		}
		// The rows of the line in the range only: a long line has many.
		k0, k1 := rows_in(v, len(kept.rows), top, y0, y1)
		for k in k0 ..= k1 {
			row := kept.rows[k]
			a, b := max(from - start, row.start), min(to - start, row.end)
			row_top := top + f64(k) * f64(v.row)
			if a > b || row_top + f64(v.row) < y0 || row_top > y1 {
				continue
			}
			x0, x1 := text.line_x_span(row, a, b)
			if a == row.start && !kept.rtl {
				x0 = min(x0, 0)
			}
			if k == len(kept.rows) - 1 && to > end {
				// The line break, after the end of the text.
				if kept.rtl {
					x0 -= v.cell
				} else {
					x1 += v.cell
				}
			}
			if x1 > x0 {
				append(out, rect(v.text_x + row_x(v, kept, k) + x0, x1 - x0, row_top, v.row, v.style.selection, scale, origin_y))
			}
		}
	}
}

// The quad of the band behind the line of the caret (`set_active`; all
// of its rows), from the left of its number to the right of its text,
// when a part of it is between the heights y0 and y1 of the page.
band_quad :: proc(v: ^View, y0, y1: f64, scale: f32, origin_y: f64, out: ^[dynamic]base.Quad) {
	if v.active < 0 {
		return
	}
	top, height := line_top(v, v.active), f32(v.rows[v.active]) * v.row
	if top + f64(height) < y0 || top > y1 {
		return
	}
	left := (NUMBER_LEFT - BAND_EDGE) * v.style.zoom
	append(out, rect(left, v.width - (TEXT_RIGHT - BAND_EDGE) * v.style.zoom - left, top, height, v.style.band, scale, origin_y, BAND_RADIUS * v.style.zoom))
}

FIND_RADIUS :: 3 // points: the corners of the highlight of a match

// The first of the ranges (in their order, none over another) that
// ends after an offset; their count for none.
@(private)
range_after :: proc(ranges: [][2]i32, offset: int) -> int {
	lo, hi := 0, len(ranges)
	for lo < hi {
		mid := (lo + hi) / 2
		if int(ranges[mid][1]) <= offset {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

// The quads behind the matches of Find (ranges of bytes of the text, in
// its order) in the rows between the heights y0 and y1 of the page that
// have their shaped text. `active` is the match that the reader is at;
// it has a color of its own. A match over two rows has a quad in each.
// The work is of the rows and the matches that show: a line of many
// rows gives only the ones in the range, and each match is read one
// time (and one more for each row after its first).
find_quads :: proc(v: ^View, matches: [][2]i32, active: int, y0, y1: f64, scale: f32, origin_y: f64, out: ^[dynamic]base.Quad) {
	if len(matches) == 0 {
		return
	}
	walk := walk_from(v, y0)
	at := -1 // the next match, from the first line with shaped text on
	for line, top in walk_next(&walk, y1) {
		walk_step(&walk)
		kept := kept_of(v, line)
		if kept == nil {
			continue
		}
		start, _ := line_range(v, line)
		// The start of the next line: after all of the line break
		// ("\r\n" too). The end of the text after the last line (a
		// "\r" there is not in its shaped text either).
		next := line + 1 < len(v.starts) ? int(v.starts[line + 1]) : len(v.text)
		if len(kept.rows) == 0 {
			// An empty line: a match of its line break has the width
			// of a caret at its start.
			if n := range_after(matches, start); n < len(matches) && int(matches[n][0]) < next {
				color := n == active ? v.style.find_active : v.style.find
				append(out, rect(v.text_x, 2, top + f64(v.row - v.bar) / 2, v.bar, color, scale, origin_y, FIND_RADIUS))
			}
			at = -1
			continue
		}
		// The rows of the line in the range.
		k0, k1 := rows_in(v, len(kept.rows), top, y0, y1)
		if at < 0 || k0 > 0 {
			at = range_after(matches, start + kept.rows[k0].start)
		}
		for k in k0 ..= k1 {
			row := kept.rows[k]
			row_top := top + f64(k) * f64(v.row)
			for at < len(matches) && int(matches[at][1]) <= start + row.start {
				at += 1
			}
			// The last row has the line break of the line too: a match of
			// it alone shows at the end of the row.
			stop := k == len(kept.rows) - 1 ? next : start + row.end
			for n := at; n < len(matches) && int(matches[n][0]) < stop; n += 1 {
				a, b := max(int(matches[n][0]) - start, row.start), min(int(matches[n][1]) - start, row.end)
				x0, x1 := text.line_x_span(row, a, b)
				// As high as the text, as the caret is.
				color := n == active ? v.style.find_active : v.style.find
				append(out, rect(v.text_x + row_x(v, kept, k) + x0, max(x1 - x0, 2), row_top + f64(v.row - v.bar) / 2, v.bar, color, scale, origin_y, FIND_RADIUS))
			}
		}
	}
}

// The line of an offset with its line break, as offsets of the text.
line_span :: proc(v: ^View, offset: int) -> (first, last: int) {
	line := line_of(v, clamp(offset, 0, len(v.text)))
	first = int(v.starts[line])
	last = line + 1 < len(v.starts) ? int(v.starts[line + 1]) : len(v.text)
	return
}
