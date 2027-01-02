package layout

import "../document"
import "core:math"
import "core:sync"

// Alerts that fold.
//
// An alert with a fold mark after its tag ("[!faq]-", "[!faq]+") opens
// and closes with a click on its title, as the web page has it (a
// `<details>` whose `<summary>` is the title): closed, only its title
// shows, and its card ends below it. The mark says how it starts, and a
// click changes it for the view only: the source keeps its mark.
//
// A block of the body of a closed alert is hidden: it has a box of no
// height with no records, at the bottom of the title, so each block
// still has its box. The title of a closed alert ends what its last
// block ends: its card, and each quote and alert around it that ends
// there (`shown_closes`).
//
// What the reader did is kept by the number of the title block
// (`Layout.folds`); a change of the document moves the numbers
// (`folds_moved`), and a title that changed starts as its mark says
// again. An editor shows each alert open (`Layout.unfolded`): its body
// is text to change.

// How many levels of containers have a title that is remembered
// (`Layout.fold_memo`): each level that a block can have.
@(private)
FOLD_MEMO :: document.NEST_MOST

// The first block of a container that a block was found in, for that
// block again and for the next one: the blocks of a layout come in
// order, and each block of a long alert would walk back to its title.
@(private)
Fold_Memo :: struct {
	block:  int, // the block that asked, -1 for none
	first:  int, // the first block of its container at the level
	closed: bool, // that block is the title of a closed alert
	rtl:    bool,
}

@(private)
fold_memo_clear :: proc(l: ^Layout) {
	for &m in l.fold_memo {
		m = {block = -1}
	}
}

// The fold mark of the alert of a title block; none for another block.
@(private)
fold_of :: proc(b: ^document.Block) -> document.Fold {
	if b.marker != .Alert {
		return .None
	}
	_, fold := document.alert_of(b)
	return fold
}

// True for the title of an alert that opens and closes.
folds :: proc(b: ^document.Block) -> bool {
	return fold_of(b) != .None
}

// True for the title block of an alert that is closed now.
alert_closed :: proc(l: ^Layout, block: int, b: ^document.Block) -> bool {
	fold := fold_of(b)
	if all_open(l) || fold == .None {
		return false
	}
	if open, set := l.folds[block]; set {
		return !open
	}
	return fold == .Closed
}

// True when the container of a block at a level starts at the block.
@(private)
opens_level :: proc(b: ^document.Block, level: int) -> bool {
	return level >= document.nest_depth(b) - document.nest_opens(b)
}

// The first block of the container that a block is in at a level (for an
// alert, its title), and whether that block is the title of a closed
// alert.
@(private)
container_first :: proc(l: ^Layout, block: int, b: ^document.Block, level: int) -> (first: int, closed: bool) {
	first, closed, _ = container_info(l, block, b, level)
	return
}

@(private)
container_rtl :: proc(l: ^Layout, block: int, b: ^document.Block, level: int) -> bool {
	if l.doc == nil || block < 0 || block >= l.doc.count {
		return block_rtl(b)
	}
	_, _, rtl := container_info(l, block, b, level)
	return rtl
}

@(private)
container_info :: proc(l: ^Layout, block: int, b: ^document.Block, level: int) -> (first: int, closed, rtl: bool) {
	remembers := level < FOLD_MEMO
	if remembers && l.fold_memo[level].block == block {
		m := l.fold_memo[level]
		return m.first, m.closed, m.rtl
	}
	found := false
	at, head := block, b
	for at > 0 && !opens_level(head, level) {
		// The block before is in the same container: one that does not
		// start at a block goes on from the block before it.
		if remembers && l.fold_memo[level].block == at - 1 {
			m := l.fold_memo[level]
			first, closed, rtl, found = m.first, m.closed, m.rtl, true
			break
		}
		at -= 1
		head = document.block_at(l.doc, at)
	}
	if !found {
		first, closed, rtl = at, alert_closed(l, at, head), block_rtl(head)
	}
	if remembers {
		l.fold_memo[level] = {block, first, closed, rtl}
	}
	return
}

// The last block of the container that starts at a block at a level.
@(private)
container_last :: proc(l: ^Layout, first, level: int) -> int {
	last := first
	for !ends_level(l, last, level) {
		last += 1
	}
	return last
}

@(private)
ends_level :: proc(l: ^Layout, block, level: int) -> bool {
	if block + 1 >= l.doc.count {
		return true
	}
	next := document.block_at(l.doc, block + 1)
	return document.nest_depth(next) <= level || opens_level(next, level)
}

// The last block of the alert of a title block.
@(private)
alert_last :: proc(l: ^Layout, title: int, b: ^document.Block) -> int {
	return container_last(l, title, document.nest_depth(b) - 1)
}

// The title of a closed alert that a block is in the body of, from a
// level of its containers on, the outer one first.
@(private)
hiding_title :: proc(l: ^Layout, block: int, b: ^document.Block, from: int) -> (title, level: int, ok: bool) {
	if !in_fold(b) || all_open(l) {
		return
	}
	for at in from ..< min(document.nest_depth(b), document.NEST_MOST) {
		if kind := document.nest_at(b, at); kind != .Alert && kind != .Details {
			continue
		}
		if first, closed := container_first(l, block, b, at); closed && first != block {
			return first, at, true
		}
	}
	return
}

// True for a block in a container that can fold: a quote, an alert, or
// a "<details>".
@(private)
in_fold :: proc(b: ^document.Block) -> bool {
	return b.quote_depth > 0 || document.details_depth(b) > 0
}

// True for a block that does not show: it is in the body of an alert
// that is closed, or it is a year or a month of release notes, which only
// the outline shows.
block_hidden :: proc(l: ^Layout, block: int, b: ^document.Block) -> bool {
	_, _, hidden := hiding_title(l, block, b, 0)
	return hidden || b.release == .Group
}

@(private)
shows_empties :: proc(l: ^Layout, block: int, b: ^document.Block) -> bool {
	if b.empties == 0 {
		return false
	}
	if _, level, hidden := hiding_title(l, block, b, 0); hidden {
		return ends_level(l, block, level)
	}
	return !alert_closed(l, block, b) || ends_level(l, block, document.nest_depth(b) - 1)
}

@(private)
empties_height :: proc(l: ^Layout, block: int, b: ^document.Block) -> f32 {
	return shows_empties(l, block, b) ? f32(b.empties) * empty_height(l) : 0
}

// How many containers end at a block as it shows (`Shape.closes`): for
// the title of a closed alert, the ones that end at the last block of
// the alert and that the title is in, as that block does not show.
@(private)
shown_closes :: proc(l: ^Layout, block: int, b: ^document.Block) -> int {
	if !in_fold(b) || !alert_closed(l, block, b) {
		return document.nest_closes(b)
	}
	return closed_closes(l, block, b)
}

// How many containers end at the title block of an alert while it is
// closed.
@(private)
closed_closes :: proc(l: ^Layout, block: int, b: ^document.Block) -> int {
	return closes_to(l, b, alert_last(l, block, b))
}

// The same, for a caller that has the last block of the alert.
@(private)
closes_to :: proc(l: ^Layout, b: ^document.Block, alert_last: int) -> int {
	depth := document.nest_depth(b)
	last := document.block_at(l.doc, alert_last)
	// The levels that end at the last block, from the outer one of them.
	from := max(document.nest_depth(last) - document.nest_closes(last), 0)
	return clamp(depth - from, 1, depth)
}

// After a change of the document: what the reader did to an alert whose
// title the change did not reach is at the new number of that block; the
// others go. A title that changed in its place (a key in it, its marks
// at the caret) keeps it while it folds and its mark says another thing.
folds_moved :: proc(l: ^Layout, change: document.Change) {
	fold_memo_clear(l)
	if len(l.folds) == 0 {
		return
	}
	end := change.first + change.removed
	if change.added == change.removed {
		// No block has another number (a key in a paragraph).
		for block in change.first ..< end {
			open := l.folds[block] or_continue
			if b := document.block_at(l.doc, block); !folds(b) || open == (fold_of(b) == .Open) {
				delete_key(&l.folds, block)
			}
		}
		return
	}
	old := l.folds
	l.folds = make(map[int]bool, len(old))
	for block, open in old {
		if block < change.first {
			l.folds[block] = open
		} else if block >= end {
			l.folds[block + change.added - change.removed] = open
		}
	}
	delete(old)
}

// After a change of the document, with its blocks laid out again
// (`apply_change`): a block outside the change can show in another way
// too. The body of an alert shows or not as its title says, and the
// title of a closed alert ends what the last block of the alert ends.
// So the blocks of the quote or alert around the change, before it and
// after it, are laid out again. Not in an editor, where each alert is
// open. True when a block was laid out again.
@(private)
folds_spread :: proc(l: ^Layout, change: document.Change) -> (changed: bool) {
	if all_open(l) {
		return
	}
	// The outer quote or alert of a block.
	quote_level :: proc(b: ^document.Block) -> (level: int, ok: bool) {
		if !in_fold(b) {
			return
		}
		for at in 0 ..< min(document.nest_depth(b), document.NEST_MOST) {
			if document.nest_at(b, at) != .Item {
				return at, true
			}
		}
		return
	}
	end := change.first + change.added
	if end < l.doc.count {
		b := document.block_at(l.doc, end)
		if level, quoted := quote_level(b); quoted && !opens_level(b, level) {
			remake_range(l, end, container_last(l, end, level) + 1 - end)
			changed = true
		}
	}
	if before := change.first - 1; before >= 0 {
		b := document.block_at(l.doc, before)
		if level, quoted := quote_level(b); quoted {
			first, _ := container_first(l, before, b, level)
			remake_range(l, first, change.first - first)
			changed = true
		}
	}
	return
}

@(private)
container_spread :: proc(l: ^Layout, change: document.Change) -> bool {
	end := change.first + change.added
	if end >= l.doc.count {
		return false
	}
	b := document.block_at(l.doc, end)
	depth := min(document.nest_depth(b), document.NEST_MOST)
	for level in 0 ..< depth {
		if opens_level(b, level) {
			continue
		}
		kind := document.nest_at(b, level)
		if kind != .Quote && kind != .Html_Quote && kind != .Item {
			continue
		}
		first, _ := container_first(l, end, b, level)
		if first >= change.first && first < end {
			remake_range(l, end, container_last(l, end, level) + 1 - end)
			return true
		}
	}
	return false
}

// The blocks of the alert of a title block are laid out again: it is
// open or closed now. The caller sums the tops again and puts the
// reader's place back, as after a change of the document.
@(private)
fold_remake :: proc(l: ^Layout, title: int) {
	fold_memo_clear(l)
	remake_range(l, title, alert_last(l, title, document.block_at(l.doc, title)) + 1 - title)
}

// Keeps that the alert of a title block is open or closed now, and lays
// its blocks out again. What its mark says is no state to keep.
@(private)
fold_keep :: proc(l: ^Layout, title: int, open: bool) {
	if open == (fold_of(document.block_at(l.doc, title)) == .Open) {
		delete_key(&l.folds, title)
	} else {
		l.folds[title] = open
	}
	sync.atomic_add(&l.shape_changes, 1)
	fold_remake(l, title)
}

// Opens the alert of a title block that is closed, and closes one that
// is open. True when it changed: not in an editor, and not for an alert
// with no fold mark.
fold_toggle :: proc(l: ^Layout, title: int) -> bool {
	b := document.block_at(l.doc, title)
	if all_open(l) || !folds(b) {
		return false
	}
	fold_keep(l, title, alert_closed(l, title, b))
	sum_tops(l)
	return true
}

// The chevron of a title block shows turned in the display lists from
// now on: `open` from 0, as of a closed alert, to 1, as of an open one.
// For the frames after a click, in which the body of the alert slides.
// True when it shows at another step than before: the display list is
// another one then.
fold_turn :: proc(l: ^Layout, title: int, open: f64) -> bool {
	icon := ICON_CLOSED + Icon(math.round(clamp(open, 0, 1) * CHEVRON_TURNS))
	if l.turns && l.turn_title == title && l.turn_icon == icon {
		return false
	}
	l.turns, l.turn_title, l.turn_icon = true, title, icon
	return true
}

// The chevron of each title block shows as its alert is again.
fold_turn_end :: proc(l: ^Layout) {
	l.turns = false
}

// The most blocks of an alert whose body slides (`fold_body`), and the
// most bytes of their source: all of them are laid out for it at the
// click.
FOLD_SLIDE_MOST :: 256
FOLD_SLIDE_BYTES :: 64 << 10

// The last block of the alert of a title block whose body can slide:
// false for an alert with no body, and for one with too many blocks or
// too much text.
@(private)
fold_body_last :: proc(l: ^Layout, title: int) -> (b: ^document.Block, last: int, ok: bool) {
	if l.doc == nil || title < 0 || title >= l.doc.count {
		return
	}
	b = document.block_at(l.doc, title)
	last = alert_last(l, title, b)
	if last == title || last - title >= FOLD_SLIDE_MOST {
		return
	}
	start, _ := document.block_source(l.doc, title)
	_, end := document.block_source(l.doc, last)
	return b, last, end - start <= FOLD_SLIDE_BYTES
}

// Lays out the blocks of an open alert down to its last one, for
// `fold_body`. True when a block got its records: the caller puts the
// reader's place back.
fold_body_lay :: proc(l: ^Layout, title: int) -> bool {
	_, last := fold_body_last(l, title) or_return
	return lay_out_block(l, last)
}

// The range of the page that the body of an open alert has, from below
// its title to the padding at the end of its card: what comes into view
// and goes out of it in the frames after a click on the title. The page
// below that range is at its place of the closed alert when it is moved
// up by the height of the range. No layout: a frame asks. False for an
// alert with no body, for one with too many blocks, and for one whose
// blocks have no records (`fold_body_lay`).
fold_body :: proc(l: ^Layout, title: int) -> (top, bottom: f64, ok: bool) {
	b, last := fold_body_last(l, title) or_return
	if alert_closed(l, title, b) {
		return
	}
	p, slot := document.locate(l.doc, title)
	q, end := document.locate(l.doc, last)
	if slot >= len(l.parts[p].boxes) || end >= len(l.parts[q].boxes) {
		return
	}
	// Not the empty lines of the last block, at the bottom of its box:
	// they are after the alert, and show when it is closed too.
	_, pad := alert_room(l, b, 0, closes_to(l, b, last))
	empties := f32(document.block_at(l.doc, last).empties) * empty_height(l)
	top = l.parts[p].top + f64(l.parts[p].boxes[slot].bottom - f32(b.empties) * empty_height(l))
	bottom = l.parts[q].top + f64(l.parts[q].boxes[end].bottom - empties - pad)
	return top, bottom, bottom > top
}

// Opens each closed alert that hides a block, so the block shows: for a
// match of Find in it, and for a heading or a footnote that the reader
// goes to. True when one opened; the caller puts the reader's place
// back.
fold_reveal :: proc(l: ^Layout, block: int) -> (changed: bool) {
	if l.doc == nil || block < 0 || block >= l.doc.count {
		return
	}
	b := document.block_at(l.doc, block)
	from := 0
	for {
		title, level := hiding_title(l, block, b, from) or_break
		fold_keep(l, title, true)
		changed, from = true, level + 1
	}
	if changed {
		sum_tops(l)
	}
	return
}

// True when each alert shows open: in an editor (`Layout.unfolded`), and
// on paper, which has no way to open one. Not a state of its own for
// paper: the same layout back on a view shows the alerts as before.
// Paper that scrolls is on a screen, where a click opens one.
@(private)
all_open :: proc(l: ^Layout) -> bool {
	return l.unfolded || fits_paper(l)
}

// Shows each alert open, or as its mark and the reader say: for an
// editor, whose text is all there to change. True when a block changed.
folds_show_all :: proc(l: ^Layout, all: bool) -> (changed: bool) {
	if l.unfolded == all {
		return false
	}
	// The alerts that are closed when not all show: the ones that the
	// other rule lays out in another way.
	l.unfolded = false
	// Memory of its own: the layout of a block frees the working memory.
	closed := make([dynamic]int)
	defer delete(closed)
	if l.doc != nil {
		// Past the blocks of a closed alert: an alert in it shows with
		// neither rule, or with its own state in the blocks of this one.
		past := 0
		for &part, p in l.doc.parts {
			for &b, slot in part.blocks[:part.count] {
				block := l.doc.starts[p] + slot
				if block >= past && b.marker == .Alert && alert_closed(l, block, &b) {
					append(&closed, block)
					past = alert_last(l, block, &b) + 1
				}
			}
		}
	}
	l.unfolded = all
	fold_memo_clear(l)
	for title in closed {
		fold_remake(l, title)
	}
	if len(closed) > 0 {
		sync.atomic_add(&l.shape_changes, 1)
		sum_tops(l)
	}
	return len(closed) > 0
}

// The title block of an alert that folds at a point of the page (x in
// the view, y in the space of the page): a click there opens or closes
// it. The title is its line in the card, from edge to edge of its text
// room. No layout: the pointer asks for each move.
fold_at :: proc(l: ^Layout, x: f32, y: f64) -> (title: int, ok: bool) {
	if l.doc == nil || all_open(l) {
		return
	}
	p := first_part_below(l, y)
	if p >= len(l.parts) {
		return
	}
	part := &l.parts[p]
	from_top := f32(y - part.top)
	slot := first_box_below(part, from_top)
	if slot >= len(part.boxes) || slot >= l.doc.parts[p].count {
		return
	}
	box := part.boxes[slot]
	b := &l.doc.parts[p].blocks[slot]
	if !folds(b) || from_top < box.top || from_top >= box.bottom {
		return
	}
	left, right := nest_x(l, b, l.doc.starts[p] + slot)
	if x < l.column_x + left || x >= l.column_x + l.column - right {
		return
	}
	return l.doc.starts[p] + slot, true
}
