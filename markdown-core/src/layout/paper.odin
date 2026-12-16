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

import "core:math"
import "core:slice"

// The layout is of paper.
on_paper :: proc(l: ^Layout) -> bool {
	return l.style.paper > 0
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

// A range of the page: of a record that a cut cannot go through, or of
// what is drawn.
@(private = "file")
Band :: struct {
	top, bottom: f64,
}

// A block on the page, for the rules that move a cut to its top.
@(private = "file")
Paper_Block :: struct {
	top, bottom: f64,
	text:        f64, // the top of its first line, or its bottom with none
	// A heading, or a block with no text (a rule): it goes with what
	// follows it.
	leads:       bool,
}

// The pages of a paper layout (`lay_out_all` first), each at most a page
// high (`Style.paper`). A cut goes only between the records that cannot
// be cut: a line, a row of a table, the drawing of a figure, a row of the
// panel of front matter. And:
//
// - A heading is not the last block of a page: the cut goes above it. Nor
//   is a rule, which is no end of a page either.
// - A block that is shorter than a third of a page goes to the next page
//   whole, and is not cut; so does one whose first line would be on the
//   next page.
// - Something that cannot be cut and is higher than a page (no paper
//   layout has one: `paper_height`) is cut at the bottom of the page.
//
// A record that crosses a cut (the card of a code block, the bar of a
// quote, the frame of a table) is on both pages, each with its part.
paper_pages :: proc(l: ^Layout, allocator := context.allocator) -> []Paper_Page {
	page := l.style.paper
	top, end := l.origin, l.origin + l.content_height
	if page <= 0 || end <= top {
		return make([]Paper_Page, 1, allocator)
	}
	atoms := make([dynamic]Band, context.temp_allocator)
	drawn := make([dynamic]Band, context.temp_allocator)
	blocks := make([dynamic]Paper_Block, context.temp_allocator)
	for row in l.panel.rows {
		append(&atoms, Band{l.origin + f64(row.y), l.origin + f64(row.y + row.h)})
	}
	for d in l.panel.decor {
		append(&drawn, Band{l.origin + f64(d.y), l.origin + f64(d.y + d.h)})
	}
	for line in l.panel.lines {
		y := l.origin + f64(line.top)
		append(&drawn, Band{y, y + f64(line.line.ascent + line.line.descent)})
	}
	for &part, p in l.parts {
		for box, slot in part.boxes {
			b := &l.doc.parts[p].blocks[slot]
			// From its first record to its last: the box has the space
			// above the block too.
			first, last := f32(max(f32)), f32(min(f32))
			text := first
			for line in part.lines[box.line_first:box.line_end] {
				first, last = min(first, line.top), max(last, line.top + line.height)
				text = min(text, line.top)
			}
			for d in part.decor[box.decor_first:box.decor_end] {
				first, last = min(first, d.y), max(last, d.y + d.h)
			}
			if last > first {
				append(&blocks, Paper_Block{part.top + f64(first), part.top + f64(last), part.top + f64(min(text, last)), b.kind == .Heading || box.line_end == box.line_first})
			}
			rows := part.rows[box.row_first:box.row_end]
			for row, i in rows {
				bottom := i + 1 < len(rows) ? rows[i + 1].top : box.bottom
				append(&atoms, Band{part.top + f64(row.top), part.top + f64(bottom)})
			}
		}
		for line in part.lines {
			band := Band{part.top + f64(line.top), part.top + f64(line.top + line.height)}
			append(&atoms, band)
			append(&drawn, band)
		}
		for d in part.decor {
			band := Band{part.top + f64(d.y), part.top + f64(d.y + d.h)}
			if d.kind == .Picture {
				append(&atoms, band)
			}
			append(&drawn, band)
		}
	}
	blocked := merge_bands(atoms[:], false)
	covered := merge_bands(drawn[:], true)
	pages := make([dynamic]Paper_Page, allocator)
	for top < end {
		limit := top + page
		if limit >= end {
			append(&pages, Paper_Page{top, end})
			break
		}
		cut := limit
		// Not through a record that cannot be cut, unless it is higher
		// than the page.
		if inside, has := band_at(blocked, cut); has && inside.top > top {
			cut = inside.top
		}
		// A block goes to the next page whole when it is short, or when
		// none of its lines would be on this page (only the top of its
		// card).
		if b, has := block_before(blocks[:], cut); has && b.bottom > cut && (b.bottom - b.top < page / 3 || cut <= b.text) && b.top > top {
			if _, through := band_at(blocked, b.top); !through {
				cut = b.top
			}
		}
		// A heading goes with what follows it: also a heading after a
		// heading, and one with a rule after it.
		for {
			b, has := block_before(blocks[:], cut)
			if !has || !b.leads || b.bottom > cut || b.top <= top {
				break
			}
			if _, through := band_at(blocked, b.top); through {
				break
			}
			cut = b.top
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

// The last block that starts above a height.
@(private = "file")
block_before :: proc(blocks: []Paper_Block, y: f64) -> (block: Paper_Block, ok: bool) {
	index, _ := slice.binary_search_by(blocks, y, proc(b: Paper_Block, y: f64) -> slice.Ordering {
		return b.top < y ? .Less : .Greater
	})
	if index == 0 {
		return
	}
	return blocks[index - 1], true
}
