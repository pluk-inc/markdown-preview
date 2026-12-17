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
