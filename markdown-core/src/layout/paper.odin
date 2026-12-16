// Paper: a layout for print and export (`base.Style.paper`, the height of
// the printable area of a page). It is a layout of the full document with
// three rules of its own, because paper cannot scroll and cannot be
// opened:
//
// - A table never scrolls sideways (`table_scrolls`): its columns fit in
//   the column of text, as in a quote or a list. Code wraps
//   (`place_code`).
// - Nothing is higher than a page: a picture (`image_size`) and a figure
//   (`figure_most`) take at most its height.
// - Each alert shows open (`begin`), as in an editor.
//
// It is laid out from the top to the end (`lay_out_all`): the one place
// where the full document is laid out, because each page needs its
// final heights. A host does it off the main thread.
package layout

import "../text"
import "core:math"
import "core:slice"

// The layout is of paper.
on_paper :: proc(l: ^Layout) -> bool {
	return l.style.paper > 0
}

// A paragraph that the layout draws: each one is made here, so that on
// paper each takes the fill color of the context (`text.paragraph_create`,
// `text.paper_draw_line`). `pieces`: where its color changes on paper.
// A paragraph that is only measured needs no call of this.
shape_text :: proc(l: ^Layout, s: string, runs: []text.Run, pieces: []int = nil) -> ^text.Paragraph {
	return text.paragraph_create(s, runs, on_paper(l), pieces)
}

// The height that an item which cannot be cut (a picture, a figure) has
// at most on paper: a page, down to a whole point, because the height of
// a line is one. 0 for a view.
paper_height :: proc(l: ^Layout) -> f32 {
	return math.floor(f32(l.style.paper))
}

// Lays out each part of the document that has no records, from the top.
// The top of the page stays where it is (the first part is the anchor).
// True when it made records.
lay_out_all :: proc(l: ^Layout) -> (changed: bool) {
	// Each part from its own top (`advance`, as `lay_out_part` does with
	// no anchor), and the tops of all of the parts one time at the end.
	for p in 0 ..< len(l.parts) {
		if !l.parts[p].complete {
			changed |= advance(l, p, 0, max(int))
		}
	}
	if changed {
		sum_tops(l)
	}
	when ODIN_DEBUG {
		problem := check(l)
		assert(problem == "", problem)
	}
	return
}

// True while a picture of the page waits for its size from the host: its
// place has the size of no picture until then. Not a figure: a layout
// makes one when it meets it, and a record of a figure that is no longer
// in the document is never made again.
pictures_waiting :: proc(p: ^Pictures) -> bool {
	if p == nil {
		return false
	}
	for _, record in p.by_address {
		if !record.figure && record.state == .Unknown {
			return true
		}
	}
	return false
}

// A page of paper: the range of the page of the layout that it shows.
// The pages go down the page with no overlap. The room between the
// bottom of one and the top of the next has nothing drawn in it: the
// empty space at a cut, which no page shows. So has the room after the
// last page.
Paper_Page :: struct {
	top, bottom: f64,
}

// A range of the page: of what a cut cannot go through, or of what is
// drawn.
@(private = "file")
Band :: Paper_Page

// The pages of a paper layout (`lay_out_all` first), each at most a page
// high (`Style.paper`). A cut goes through no record that cannot be cut:
// a line, a row of a table, the drawing of a figure, a row of the panel
// of front matter. And where it can, it goes through none of these
// either:
//
// - a block shorter than a third of a page, all of it, and the first line
//   of each other block from the top of the block (the top of a card
//   goes with its first line);
// - a heading or a rule down to the end of the first of these of the
//   block after it: neither is the last block of a page.
//
// One of these that starts at the top of the page is cut as the records
// let it. A row of a table or of the panel higher than a page is cut
// between its lines, or, when the lines of its cells overlap all down
// the row, above each line that crosses the end of the page: a line that
// crosses that cut is drawn whole on the page where it starts;
// a line or a picture higher than a page (none of a paper layout's is:
// `paper_height`) at the bottom of the page. A record that crosses a cut
// (the card of a code block, the bar of a quote, the frame of a table)
// is on both pages, each with its part, and so is the edge out of a box.
paper_pages :: proc(l: ^Layout, allocator := context.allocator) -> []Paper_Page {
	page := l.style.paper
	top, end := l.origin, l.origin + l.content_height
	if page <= 0 || end <= top {
		return make([]Paper_Page, 1, allocator)
	}
	// A point at least: on a page of almost no height, `top + page` is
	// `top`, and the cut never goes down.
	page = max(page, 1)
	// What cannot be cut: a line, a picture, a check box of a task
	// (`least`), a row of a table or of the panel too (`atoms`); what is
	// better not cut; what is drawn.
	least := make([dynamic]Band, context.temp_allocator)
	atoms := make([dynamic]Band, context.temp_allocator)
	keep := make([dynamic]Band, context.temp_allocator)
	drawn := make([dynamic]Band, context.temp_allocator)
	for row in l.panel.rows {
		append(&atoms, Band{l.origin + f64(row.y), l.origin + f64(row.y + row.h)})
	}
	for d in l.panel.decor {
		append(&drawn, Band{l.origin + f64(d.y), l.origin + f64(d.y + d.h)})
	}
	for line in l.panel.lines {
		y := l.origin + f64(line.top)
		band := Band{y, y + f64(panel_line_height(l, line))}
		append(&least, band)
		append(&drawn, band)
	}
	// The heading or the rule before the block that comes, which waits
	// for the end of that block's first band.
	leading: Maybe(f64)
	task := f64(task_box_size(l.m))
	for &part, p in l.parts {
		// A check box stands on a whole point of the page
		// (`tasks_between`).
		for t in part.tasks {
			y := math.round(part.top + f64(t.y))
			append(&least, Band{y, y + task})
			append(&drawn, Band{y, y + task})
		}
		for box, slot in part.boxes {
			// From its first record to its last: the box has the space
			// above the block too.
			first, last := f32(max(f32)), f32(min(f32))
			first_line := first
			for line in part.lines[box.line_first:box.line_end] {
				first, last = min(first, line.top), max(last, line.top + line.height)
				if line.top < first_line {
					first_line = line.top
				}
				band := Band{part.top + f64(line.top), part.top + f64(line.top + line.height)}
				append(&least, band)
				append(&drawn, band)
			}
			for d in part.decor[box.decor_first:box.decor_end] {
				// With the edge that is drawn out of it.
				out: f32 = has_edge(d) || d.kind == .Card ? EDGE * zoom_of(l) : 0
				first, last = min(first, d.y - out), max(last, d.y + d.h + out)
				band := Band{part.top + f64(d.y - out), part.top + f64(d.y + d.h + out)}
				if d.kind == .Picture {
					append(&least, band)
				}
				append(&drawn, band)
			}
			for row in box.row_first ..< box.row_end {
				bottom := row_edge(part.rows, part.decor, box, int(row) + 1).top
				append(&atoms, Band{part.top + f64(part.rows[row].top), part.top + f64(bottom)})
			}
			if last <= first {
				continue
			}
			block := Band{part.top + f64(first), part.top + f64(last)}
			// Its first band: all of a short block, else down to the end
			// of its first line.
			head := block
			if block.bottom - block.top >= page / 3 && first_line < last {
				for line in part.lines[box.line_first:box.line_end] {
					if line.top == first_line {
						head.bottom = part.top + f64(line.top + line.height)
						break
					}
				}
			}
			append(&keep, head)
			if from, ok := leading.?; ok {
				append(&keep, Band{from, head.bottom})
				leading = nil
			}
			b := &l.doc.parts[p].blocks[slot]
			if b.kind == .Heading || b.kind == .Rule {
				leading = block.top
			}
		}
	}
	append(&atoms, ..least[:])
	append(&keep, ..atoms[:])
	lines := merge_bands(least[:], false)
	blocked := merge_bands(atoms[:], false)
	kept := merge_bands(keep[:], false)
	covered := merge_bands(drawn[:], true)
	pages := make([dynamic]Paper_Page, allocator)
	for top < end {
		limit := top + page
		if limit >= end {
			append(&pages, Paper_Page{top, end})
			break
		}
		cut := limit
		if inside, has := band_at(kept, cut); has && inside.top > top {
			cut = inside.top
		} else if inside, has := band_at(blocked, cut); has && inside.top > top {
			cut = inside.top
		} else if inside, has := band_at(lines, cut); has {
			if inside.top > top {
				// A row higher than a page: between its lines.
				cut = inside.top
			} else {
				// Cells side by side whose lines overlap all down the
				// row: no place between lines. The cut goes above each
				// line that crosses the end of the page, so a line that
				// crosses the cut ends above that end, and its page draws
				// it whole (`paper_draw`).
				cut = crossing_top(least[:], top, limit)
			}
		}
		append(&pages, Paper_Page{top, cut})
		// The next page starts at what is drawn first after the cut: the
		// empty space at a cut is on no page.
		top = cut
		if _, has := band_at(covered, cut); !has {
			top = end
			for band in covered[band_after(covered, cut):] {
				if band.top >= cut {
					top = band.top
					break
				}
			}
		}
	}
	return pages[:]
}

// The height of a line of the panel, as paper draws it (`on_page` of
// `paper_panel_ops`): its line box, or its glyphs if they are higher.
panel_line_height :: proc(l: ^Layout, line: Panel_Line) -> f32 {
	return max(l.panel.texts[line.of].line_height, line.line.ascent + line.line.descent)
}

// The highest top of the bands that start below `top` and cross `limit`,
// or `limit` when there is none. `bands` are in their order down the
// page.
@(private = "file")
crossing_top :: proc(bands: []Band, top, limit: f64) -> f64 {
	cut := limit
	for band in bands {
		if band.top >= limit {
			break
		}
		if band.top > top && band.bottom > limit {
			cut = min(cut, band.top)
		}
	}
	return cut
}

// The bands in their order down the page, with the ones that overlap as
// one. `touching`: also the ones that only meet.
@(private = "file")
merge_bands :: proc(bands: []Band, touching: bool) -> []Band {
	slice.sort_by(bands, proc(a, b: Band) -> bool {return a.top < b.top})
	merged := make([dynamic]Band, 0, len(bands), context.temp_allocator)
	for band in bands {
		if band.bottom <= band.top {
			continue
		}
		if n := len(merged); n > 0 && (band.top < merged[n - 1].bottom || (touching && band.top == merged[n - 1].bottom)) {
			merged[n - 1].bottom = max(merged[n - 1].bottom, band.bottom)
		} else {
			append(&merged, band)
		}
	}
	return merged[:]
}

// The first band that ends after a height.
@(private = "file")
band_after :: proc(bands: []Band, y: f64) -> int {
	index, _ := slice.binary_search_by(bands, y, proc(band: Band, y: f64) -> slice.Ordering {
		return band.bottom <= y ? .Less : .Greater
	})
	return index
}

// The band that a height is in, not at its edge.
@(private = "file")
band_at :: proc(bands: []Band, y: f64) -> (band: Band, ok: bool) {
	i := band_after(bands, y)
	if i < len(bands) && bands[i].top < y {
		return bands[i], true
	}
	return
}
