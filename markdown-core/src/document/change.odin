package document

import "core:bytes"
import "core:mem"
import "core:slice"
import "core:strings"

// A change of the source of a document: the bytes from `start` to `end`
// become `text`. A text that is put in has `start == end`; a text that is
// taken out has an empty `text`.
Edit :: struct {
	start, end: int,
	text:       string,
}

// The smallest edit that makes a source the text `now`: what is between
// the bytes that the two have in common at their start and at their end.
// It can start or end in the middle of a character.
edit_between :: proc(source: []u8, now: string) -> (e: Edit) {
	head := slice.prefix_length(source, transmute([]u8)now)
	// Not into the bytes of the start: text that is there two times
	// counts one time.
	rest := min(len(source), len(now)) - head
	tail := 0
	#no_bounds_check for tail < rest && source[len(source) - 1 - tail] == now[len(now) - 1 - tail] {
		tail += 1
	}
	return {head, len(source) - tail, now[head:len(now) - tail]}
}

// True for an edit that changes nothing.
edit_is_empty :: proc(e: Edit) -> bool {
	return e.start == e.end && len(e.text) == 0
}

// A source with an edit, in new memory. The range of the edit is cut to
// the source. For the tests, as the text that an edit must give: an
// edit of a document makes its source with `next_source`.
edited :: proc(source: []u8, e: Edit) -> []u8 {
	start := clamp(e.start, 0, len(source))
	end := clamp(e.end, start, len(source))
	out := make([]u8, start + len(e.text) + len(source) - end)
	copy(out, source[:start])
	copy(out[start:], e.text)
	copy(out[start + len(e.text):], source[end:])
	return out
}

// The source of a document with an edit, for `prepare`: in the memory
// of the source of before the last edit when the document has it and
// it has the room (`Document.spare`), else in new memory with some room
// to grow. The document gives that memory away. The range of the edit
// is in the source. `room` is how many bytes the memory of the result
// has.
@(private)
next_source :: proc(doc: ^Document, e: Edit) -> (out: []u8, room: int) {
	source := doc.source
	size := e.start + len(e.text) + len(source) - e.end
	memory, same := doc.spare, min(doc.spare_same, e.start)
	doc.spare, doc.spare_same = nil, 0
	if len(memory) < size {
		delete(memory)
		memory, _ = mem.alloc_bytes_non_zeroed(size + size / 16 + 1024)
		same = 0
	}
	when ODIN_DEBUG {
		// What writes the source in place writes the spare memory too
		// (`set_task_done`).
		assert(mem.compare(memory[:same], source[:same]) == 0, "the spare memory is not the start of the source")
	}
	out = memory[:size]
	copy(out[same:e.start], source[same:e.start])
	copy(out[e.start:], e.text)
	copy(out[e.start + len(e.text):], source[e.end:])
	return out, len(memory)
}

// A change of a document, as the range of its blocks that became other
// blocks. The blocks before the range and after it are the same for a
// layout as before, and they are at the address they had when their part
// was not made again.
Change :: struct {
	first:         int, // the number of the first block of the range
	removed:       int, // how many blocks of the document before were in it
	removed_picture: bool,
	added:         int, // how many blocks are in it now
	count:         int, // the blocks of the document now
	// The parts of the document that were made again: `parts_removed`
	// parts from `part_first` on went, and `parts_added` came for them.
	// None when the range has as many blocks as before: each of them
	// is then at the place in memory of the block that it is for.
	part_first:    int,
	parts_removed: int,
	parts_added:   int,
	// For a change of one block to one block with a text (no table): how
	// many bytes of its text are the same at the start and at the end,
	// and how much longer the text is. An address in those bytes is an
	// address of the same text after the change (`moved`).
	text_head, text_tail: int,
	text_grew:     int,
	text_was:      int, // the bytes of the text before
	// For a change of one table to one table of the same shape and the
	// same alignments, with no picture in the two (`compare_rows`): how
	// many of its rows are the same for a layout at its start and at its
	// end, how many rows it had, and how many more it has. A layout keeps
	// the records of those rows. None known for 0 rows at the start. The
	// columns are 0 for no such change, and none of these is known then.
	rows_head:     int,
	rows_tail:     int,
	rows_was:      int,
	rows_grew:     int,
	columns:       int,
}

// The address that an address of the document before the change has now.
// One in the range that changed has no text that is its own any more: it
// goes to the start of the range (or to the last block, for a range at
// the end), and `same` is false. Of a table that changed in some rows, one
// in a row that changed goes to the start of that row, or of the first
// row after the new ones.
moved :: proc(change: Change, at: Address) -> (now: Address, same: bool) {
	now = at
	if at.block < change.first {
		return now, true
	}
	if at.block >= change.first + change.removed {
		now.block += change.added - change.removed
		return now, true
	}
	// In a table that changed in some of its rows: the rows that are the
	// same at its start and at its end are the reader's rows still.
	if change.columns > 0 {
		row := at.cell / change.columns
		switch {
		case row < change.rows_head:
			return now, true
		case row >= change.rows_was - change.rows_tail:
			now.cell += change.rows_grew * change.columns
			return now, true
		}
		// The rows that came for the changed ones end where the same rows
		// at the end start: no further, so a selection of changed rows
		// gets no row that it did not have.
		rows_now := change.rows_was + change.rows_grew
		return {block = at.block, cell = min(row, rows_now - change.rows_tail, rows_now - 1) * change.columns}, false
	}
	// In a block that got other text at its place: text before the
	// change and text after it are the reader's text still.
	if change.removed == 1 && change.added == 1 && at.cell == 0 && change.text_head + change.text_tail > 0 {
		// An address right where text came in is of the text after it:
		// the line that was there is lower now, and a caret is after
		// what it typed. So the text at the end counts first.
		if at.byte >= change.text_was - change.text_tail {
			now.byte += change.text_grew
			return now, true
		}
		if at.byte <= change.text_head {
			return now, true
		}
	}
	return {block = max(min(change.first, change.count - 1), 0)}, false
}

@(private)
text_equal :: proc(a, b: ^Text, a_links, b_links: []Target) -> bool {
	if string(a.bytes[:]) != string(b.bytes[:]) || len(a.spans) != len(b.spans) {
		return false
	}
	for span, i in a.spans {
		other := b.spans[i]
		// Not the number of the link: that is its place in the list of
		// links of a document, and says nothing to a layout.
		if span.start != other.start || span.end != other.end || span.style != other.style {
			return false
		}
		// An image has the size of its picture: another address is
		// another picture.
		if (span.image > 0) != (other.image > 0) {
			return false
		}
		if span.image > 0 && a_links != nil && b_links != nil {
			if int(span.image) > len(a_links) || int(other.image) > len(b_links) {
				return false
			}
			// And another size that its tag asks for is another room.
			one, two := a_links[span.image - 1], b_links[other.image - 1]
			if one.address != two.address || one.dark != two.dark || one.width != two.width || one.height != two.height || one.width_part != two.width_part || one.math != two.math {
				return false
			}
		}
	}
	return true
}

// True when a layout gives two blocks the same records: the two have the
// same shape and the same texts. What else a block says (its place in the
// source, its task mark, its state in a checked item) is not read by a
// layout. The links of the document of each block say which pictures
// its images have: the two blocks have the same ones. (With no list for
// one of the two, in a test, the pictures are not looked at.)
@(private)
layout_equal :: proc(a, b: ^Block, a_links, b_links: []Target) -> bool {
	if a.shape != b.shape ||
	   a.release != b.release ||
	   a.aligned != b.aligned ||
	   a.language != b.language ||
	   len(a.cells) != len(b.cells) ||
	   !slice.equal(a.aligns[:], b.aligns[:]) {
		return false
	}
	for &cell, i in a.cells {
		if !text_equal(&cell, &b.cells[i], a_links, b_links) {
			return false
		}
	}
	return text_equal(&a.text, &b.text, a_links, b_links)
}

// Says in a change of the table `a` to the table `b` which rows are the
// same for a layout, at the start and at the end (`Change.rows_head`).
// Nothing for two blocks of another shape or other alignments, and for a
// table with a picture or a formula: such a cell gives its row and the
// widths of the columns other numbers.
@(private)
compare_rows :: proc(change: ^Change, a, b: ^Block, a_links, b_links: []Target) {
	if !is_table(a) || a.shape != b.shape || a.columns == 0 || a.pictured || b.pictured || !slice.equal(a.aligns[:], b.aligns[:]) {
		return
	}
	head, tail := same_rows(a.cells, b.cells, a.columns, a_links, b_links)
	change.rows_head = head
	change.rows_tail = tail
	change.rows_was = table_rows(a)
	change.rows_grew = table_rows(b) - change.rows_was
	change.columns = a.columns
}

// How many rows of two lists of cells of a table are the same for a
// layout at their start, and then at their end.
@(private)
same_rows :: proc(a, b: []Text, columns: int, a_links, b_links: []Target) -> (head, tail: int) {
	row_equal :: proc(x, y: []Text, a_links, b_links: []Target) -> bool {
		for &cell, i in x {
			if !text_equal(&cell, &y[i], a_links, b_links) {
				return false
			}
		}
		return true
	}
	rows_a, rows_b := len(a) / columns, len(b) / columns
	shortest := min(rows_a, rows_b)
	for head < shortest && row_equal(a[head * columns:][:columns], b[head * columns:][:columns], a_links, b_links) {
		head += 1
	}
	for tail < shortest - head && row_equal(a[(rows_a - 1 - tail) * columns:][:columns], b[(rows_b - 1 - tail) * columns:][:columns], a_links, b_links) {
		tail += 1
	}
	return
}

// Gives a block of the document the content of an equal block of the new
// document, at the address it has: the block and each of its cells stay
// where a layout knows them. The new block gets the old content, which
// goes with the new document.
@(private)
adopt :: proc(old, fresh: ^Block) {
	for &cell, i in old.cells {
		cell, fresh.cells[i] = fresh.cells[i], cell
	}
	old^, fresh^ = fresh^, old^
	// The cells stay in the array of the old block.
	old.cells, fresh.cells = fresh.cells, old.cells
}

// A walk over the blocks of a document, from one end.
@(private)
Walk :: struct {
	doc:        ^Document,
	part, slot: int,
	step:       int, // 1 from the first block on, -1 from the last one back
}

@(private)
walk :: proc(doc: ^Document, step: int) -> Walk {
	if step > 0 || len(doc.parts) == 0 {
		return {doc, 0, 0, step}
	}
	last := len(doc.parts) - 1
	return {doc, last, doc.parts[last].count - 1, step}
}

// The block that the walk is at. Nil at the end of it.
@(private)
walk_block :: proc(w: ^Walk) -> ^Block {
	if w.part < 0 || w.part >= len(w.doc.parts) {
		return nil
	}
	return &w.doc.parts[w.part].blocks[w.slot]
}

@(private)
walk_next :: proc(w: ^Walk) {
	w.slot += w.step
	if w.slot >= 0 && w.slot < w.doc.parts[w.part].count {
		return
	}
	w.part += w.step
	if w.part >= 0 && w.part < len(w.doc.parts) {
		w.slot = w.step > 0 ? 0 : w.doc.parts[w.part].count - 1
	}
}

// A walk that starts at the block with a number.
@(private)
walk_from :: proc(doc: ^Document, block, step: int) -> Walk {
	if block < 0 || block >= doc.count {
		return {doc, -1, 0, step}
	}
	part, slot := locate(doc, block)
	return {doc, part, slot, step}
}

// True for a block where a parse of a piece of the source can start: it
// is in no list and no quote, or it is the first block of one that is
// in none, or the first block of the definition of a footnote that is
// in none, and it is not in the paragraph of a definition of a link.
// The lines before it do not change what it and the text after it are
// (a definition of a footnote is no item of the one before it: a key
// in one of many is a parse of that one).
@(private)
starts_piece :: proc(doc: ^Document, block: int) -> bool {
	if block > 0 && under_def(doc, block_start(doc, block)) {
		return false
	}
	b := block_at(doc, block)
	// What raw HTML before the block said of it is not in its lines.
	// (The first block has the lines of that HTML in its range.)
	if b.inside && block > 0 {
		return false
	}
	if nest_depth(b) == 0 {
		return true
	}
	if block == 0 || starts_note(b) {
		return true
	}
	return nest_depth(block_at(doc, block - 1)) == 0
}

// True for the first block of the definition of a footnote that is in
// no list and no quote.
@(private)
starts_note :: proc(b: ^Block) -> bool {
	return b.marker == .Note && b.spacing != .Continuation && b.list_depth == 1 && b.quote_depth == 0
}

// True for such a block right after another definition: a parse that
// starts at it gives it the space of the next one of a run
// (`parse_piece`, `after_note`).
@(private)
after_note :: proc(b: ^Block) -> bool {
	return starts_note(b) && b.spacing == .Item
}

// True when the line before an offset is the last line of a definition
// of a link. A block that starts there is the rest of the paragraph
// that the definition was in: with the definition, a line with a deep
// indent is text of the paragraph or a rule; with no definition before
// it, the same line is code.
@(private)
under_def :: proc(doc: ^Document, offset: int) -> bool {
	// The last definition that starts before the offset.
	low, high := 0, len(doc.defs)
	for low < high {
		mid := (low + high) / 2
		if doc.defs[mid].start < offset {
			low = mid + 1
		} else {
			high = mid
		}
	}
	if low == 0 {
		return false
	}
	end := doc.defs[low - 1].end
	return end <= offset && count_lines(doc.source, end, offset) <= 1
}

// How many blocks after an edit are parsed again to see that they are
// the blocks of before: then the text after them is as it was too.
GUARD_BLOCKS :: 2

// An edit that is ready to be made: all that reads the document and
// takes time is done, with no change to the document. See `prepare`.
Pending :: struct {
	edit:         Edit, // cut to the source; its text is not kept
	bytes:        int, // how much longer the source gets
	source:       []u8, // the new source; none after `commit`
	source_room:  int, // of its memory (`Document.source_room`)
	// The first `added` blocks of `fresh` take the place of `count`
	// blocks from `first` on. The blocks of `fresh` after them were
	// parsed only to be compared; the document keeps its own.
	fresh:        Document,
	added:        int,
	first, count: int,
	// Where the text that `fresh` was parsed from starts in the new
	// source. Before the source, when definitions of links from before
	// the piece come first in that text.
	base:         int,
	// For a piece, `fresh` has the definitions of links of the piece,
	// where the new source has them: as many as the document has from
	// `defs_first` on, with the same text.
	defs_first:   int,
	all:          bool, // all of the source was parsed
	// For a piece with footnotes: the ones of the piece, with offsets
	// that count from `base` (`piece_same`), and where the piece
	// started in the source before.
	notes:        Footnotes,
	old_start:    int,
	reveal:       Maybe(int), // `Document.reveal` after the edit
	// An edit in the rows of one table (`prepare_rows`), for a `row_end`
	// that is not 0: `fresh` has one table, of the header and the new
	// rows, whose rows take the place of the rows [row_first, row_end) of
	// the block `first`.
	row_first:    int,
	row_end:      int,
	// How much later in the block the new rows start than in the parse
	// of `fresh`, for the edges of their cells (`Block.edges`).
	row_shift:    int,
}

// Makes ready an edit of the source of a document, and changes nothing
// that a reader of the document reads (it takes the spare memory of the
// document for the new source, `next_source`): a caller can do this
// beside readers of the document, and then make the change with
// `commit` in a short time. The caller ends it with `discard`.
//
// Only the blocks around the edit are parsed when that gives the same
// document as a parse of all of the new source. The piece starts at a
// block that is in no list and no quote, before the edit, and ends some
// blocks after the edit. Those last blocks must come out as they were,
// at their place: then nothing that the edit opened (a code fence, a
// list) reaches into the text after the piece. If they do not, or the
// edit changes the definition of a link, all of the source is parsed.
//
// `reveal`: the offset of the new source whose marks show as text
// (`Document.reveal`), for the document after the edit. Only the blocks
// that the edit parses get it: a block with marks that the edit is not
// in must have its text with no marks before (`reveal_block`), which
// is the caller's to do.
prepare :: proc(doc: ^Document, edit: Edit, reveal: Maybe(int) = nil) -> (p: Pending) {
	p.reveal = reveal
	p.edit.start = clamp(edit.start, 0, len(doc.source))
	p.edit.end = clamp(edit.end, p.edit.start, len(doc.source))
	p.bytes = len(edit.text) - (p.edit.end - p.edit.start)
	p.source, p.source_room = next_source(doc, {p.edit.start, p.edit.end, edit.text})
	// The list of links gets the links of each edit and loses none; a
	// parse of all makes it small again.
	// A table that has all of its rows keeps them in a source of the new
	// size.
	tables := !doc.cells_cut && doc.cells_most <= MIN_TABLE_CELLS + len(p.source)
	// An edit that can change where the front matter ends can move that
	// end past the piece (a closing line that goes): a parse of all.
	if doc.count > 0 && tables && !doc.release && !doc.hides && !doc.defs_marked && !doc.defs_cut && len(doc.links) <= 2 * doc.links_parsed + LINKS_SLACK && !hidden_changes(doc, p.edit.start, p.edit.end, p.source, len(edit.text)) {
		if prepare_rows(doc, &p) || prepare_piece(doc, &p) {
			return
		}
	}
	p.fresh = parse_owned(p.source, reveal, doc.line_breaks, doc.release)
	// The document takes the source from `p`.
	p.fresh.source = nil
	p.first, p.count, p.added, p.base, p.all = 0, doc.count, p.fresh.count, 0, true
	return
}

// How many links more than two times the links of the last parse of all
// the list of links can have before an edit is a parse of all.
LINKS_SLACK :: 256

// The first word of each name in brackets in a text, as numbers
// (`word_number`). `any`: a name can be one that these do not cover, so
// each definition counts.
@(private)
Names :: struct {
	words: [dynamic]u64,
	any:   bool,
}

@(private)
names_in :: proc(text: []u8) -> (names: Names) {
	for rest := text; len(rest) > 0; {
		open := bytes.index_byte(rest, '[')
		if open < 0 {
			break
		}
		at := open + 1
		for at < len(rest) && (rest[at] == ' ' || rest[at] == '\t') {
			at += 1
		}
		first := at
		for at < len(rest) && !ends_word(rest[at]) {
			at += 1
		}
		// A name that goes on in the next line can have the marks of a
		// quote or a list before its first word.
		names.any ||= first == at && at < len(rest) && (rest[at] == '\n' || rest[at] == '\r')
		names.any ||= !plain_word(rest[first:at])
		append(&names.words, word_number(rest[first:at]))
		rest = rest[open + 1:]
	}
	// For some names only; a text with many is rare.
	names.any ||= len(names.words) > 64
	return
}

// The text that is parsed for a piece of the source: the piece, with the
// definitions of links of the rest of the document that it can use,
// before it and after it as they are in the source (the order says which
// of two with one name counts), and an empty line between. `piece` is
// the piece as it is now; `start` and `old_end` are where it is in the
// source of the document. A link that a definition gives its target has
// the name of the definition in brackets, so a definition counts when the
// first word of its name is the first word in a pair of brackets of the
// piece.
//
// Of the definitions of the document, `before` are before the piece and
// `inside` in it; `led` and `trailed` are in the text before the piece
// and after it; the piece starts at `lead` in the text.
@(private)
piece_text :: proc(doc: ^Document, piece: []u8, start, old_end: int) -> (text: [dynamic]u8, before, inside, led, trailed, lead: int) {
	// A definition is in the lines of one block or between two, so none
	// is over an end of the piece.
	for before < len(doc.defs) && doc.defs[before].end <= start {
		before += 1
	}
	for before + inside < len(doc.defs) && doc.defs[before + inside].start < old_end {
		inside += 1
	}
	text = make([dynamic]u8, 0, len(piece) + 64)
	if len(doc.defs) == inside {
		append(&text, ..piece)
		return
	}
	names := names_in(piece)
	defer delete(names.words)
	used :: proc(names: Names, def: Def) -> bool {
		return len(names.words) > 0 && (names.any || def.always || slice.contains(names.words[:], def.word))
	}
	for def in doc.defs[:before] {
		if used(names, def) {
			append(&text, ..doc.source[def.start:def.end])
			append(&text, '\n')
			led += 1
		}
	}
	if led > 0 {
		append(&text, '\n')
	}
	lead = len(text)
	append(&text, ..piece)
	for def in doc.defs[before + inside:] {
		if used(names, def) {
			if trailed == 0 {
				append(&text, "\n\n")
			}
			append(&text, ..doc.source[def.start:def.end])
			append(&text, '\n')
			trailed += 1
		}
	}
	return
}

// The part of `prepare` that parses a piece. False when the piece does
// not give the document of the new source.
@(private)
prepare_piece :: proc(doc: ^Document, p: ^Pending) -> bool {
	// The piece starts at the last block before the edit where a parse
	// can start. An edit in the first line of that block can make the
	// line a part of the block before it (a line under a paragraph makes
	// it a heading), so the piece then starts one such block earlier.
	first := block_at_offset(doc, p.edit.start)
	for !starts_piece(doc, first) {
		first -= 1
	}
	if first > 0 {
		line := block_start(doc, first)
		line_end := strings.index_any(string(doc.source[line:]), "\r\n")
		if line_end < 0 || p.edit.start <= line + line_end {
			first -= 1
			for !starts_piece(doc, first) {
				first -= 1
			}
		}
	}
	// It ends after the blocks that the edit is in, where the next such
	// block starts, and then has the blocks that are compared.
	last := block_at_offset(doc, p.edit.end) + 1
	for last < doc.count && !starts_piece(doc, last) {
		last += 1
	}
	guard := min(GUARD_BLOCKS, doc.count - last)
	// The blocks that are compared show that they are as they were, not
	// that the lists around them are. A list that the edit makes can go
	// on in a list after it, and then the numbers of later items are
	// others. Only the first block of a list says that its list starts
	// there, so no other block in a list is compared.
	if guard > 0 {
		after := block_at(doc, last)
		if after.list_depth > 0 && after.spacing != .List_Start && !starts_note(after) {
			return false
		}
	}
	end := last + guard
	p.first, p.count = first, last - first
	start := first == 0 ? 0 : block_start(doc, first)
	old_end := end < doc.count ? block_start(doc, end) : len(doc.source)
	piece := p.source[start:old_end + p.bytes]

	text, before, inside, led, trailed, lead := piece_text(doc, piece, start, old_end)
	p.base = start - lead
	p.old_start = start
	// The piece is parsed alone only when it has the footnotes that it
	// had: then the numbers of the footnotes of the document are as they
	// were, and the parse gives each reference the number that the one at
	// its place had (`Piece_Notes`).
	had := piece_notes(doc, start, old_end)
	found: Found_Notes
	defer found_destroy(&found)
	p.fresh = parse_piece(text[:], doc.items, len(p.source), doc.line_breaks, end = lead + len(piece), reveal = reveal_in(p.reveal, p.base, len(text)), at_start = p.base == 0, piece = &had, found = &found, after_note = after_note(block_at(doc, first)))
	fresh := &p.fresh
	// A tag whose text does not show came with the edit: its end tag
	// can be after the piece.
	if fresh.hides {
		destroy(fresh)
		return false
	}
	same: bool
	if p.notes, same = piece_same(had, &found, text[:]); !same {
		destroy(fresh)
		return false
	}
	p.added = fresh.count - guard
	// The definitions came out as definitions, and the ones of the piece
	// are the ones it had, with the same text: an edit that changes one
	// changes text at other places. Each block is in the piece.
	ok := len(fresh.defs) == led + inside + trailed && fresh.count >= guard
	for i := 0; ok && i < inside; i += 1 {
		old, new := doc.defs[before + i], fresh.defs[led + i]
		ok = new.start >= lead && new.end <= lead + len(piece) && string(doc.source[old.start:old.end]) == string(text[new.start:new.end])
	}
	if ok && fresh.count > 0 {
		ok = block_start(fresh, 0) >= lead && block_start(fresh, fresh.count - 1) < lead + len(piece)
	}
	// The limit of the parser for the uses of definitions is of the
	// text that it parses. Each use of the piece had room in the limit
	// of the piece, and a parse of all of the source has room for each
	// use of the document: for the ones so far, the ones of the piece,
	// and one more, whichever definition it is of.
	ok &&= !fresh.defs_cut && doc.defs_used + fresh.defs_used + doc.def_longest < defs_limit(len(p.source))
	// The blocks after the edit, as they were, at their place. The parse
	// ends at the end of the last one, and so do the containers that it
	// is in there (`Shape.closes`); in the document they can go on after
	// it. The document keeps its own of these blocks.
	for i := 0; ok && i < guard; i += 1 {
		old, new := block_at(doc, last + i), block_at(fresh, fresh.count - guard + i)
		if i == guard - 1 {
			new.closes = old.closes
		}
		ok = layout_equal(old, new, doc.links[:], fresh.links[:]) && block_start(doc, last + i) + p.bytes == p.base + block_start(fresh, fresh.count - guard + i)
	}
	if !ok {
		destroy(fresh)
		notes_destroy(&p.notes)
		return false
	}
	// Of the definitions, the ones of the piece stay, where the new
	// source has them.
	p.defs_first = before
	remove_range(&fresh.defs, led + inside, len(fresh.defs))
	remove_range(&fresh.defs, 0, led)
	for &def in fresh.defs {
		def.start += p.base
		def.end += p.base
	}
	return true
}

// Frees what is left of an edit: before `commit`, the new source and the
// new blocks; after it, the old blocks.
discard :: proc(p: ^Pending) {
	destroy(&p.fresh)
	notes_destroy(&p.notes)
	delete(p.source)
	p^ = {}
}

// Makes an edit of the source of a document that `prepare` made ready,
// with no change to the document between the two, and says which range
// of its blocks changed. The blocks at the start and at the end of what
// was parsed that are the same for a layout keep their place in memory,
// when the range is not in their part; each block that was not parsed
// stays as it is.
commit :: proc(doc: ^Document, p: ^Pending) -> (change: Change) {
	changed(doc)
	if p.row_end > 0 {
		return commit_rows(doc, p)
	}
	fresh := &p.fresh
	// The offset is there only while marks are in a text.
	doc.reveal = fresh.reveal != nil ? p.reveal : nil
	end := p.first + p.count
	lines := edit_lines(doc, p)

	// The parts that can get other blocks: for the time of the change,
	// the offsets of their blocks count from the start of the new source.
	// Each block after the edit is that much later; for the parts after
	// these, that is one number.
	low, high := 0, -1
	if doc.count > 0 {
		low, _ = locate(doc, max(p.first - 1, 0))
		high, _ = locate(doc, min(end, doc.count - 1))
	}
	for part, i in doc.parts[low:high + 1] {
		for &b, slot in part_blocks(part) {
			move_block(&b, part.source + (doc.starts[low + i] + slot >= end ? p.bytes : 0))
		}
	}
	for part in doc.parts[high + 1:] {
		part.source += p.bytes
		part.line += lines
	}
	for part in fresh.parts {
		for &b in part_blocks(part) {
			move_block(&b, p.base + part.source)
		}
	}

	// The links of the new blocks go to the end of the list.
	if p.all {
		doc.hidden, doc.unclosed = fresh.hidden, fresh.unclosed
		doc.links, fresh.links = fresh.links, doc.links
		doc.links_parsed = len(doc.links)
		doc.notes, fresh.notes = fresh.notes, doc.notes
		doc.note_labels, fresh.note_labels = fresh.note_labels, doc.note_labels
		doc.defs, fresh.defs = fresh.defs, doc.defs
		doc.defs_marked, doc.defs_cut = fresh.defs_marked, fresh.defs_cut
		doc.hides = fresh.hides
		doc.defs_used, doc.def_longest = fresh.defs_used, fresh.def_longest
		doc.cells_most, doc.cells_cut = fresh.cells_most, fresh.cells_cut
	} else {
		// The footnotes are the ones that the document had, at the
		// offsets of the new source.
		notes_commit(doc, p.notes, p.base, p.old_start, p.edit.end, p.bytes)
		doc.cells_most = max(doc.cells_most, fresh.cells_most)
		doc.cells_cut ||= fresh.cells_cut
		adopt_links(doc, fresh)
		// The definitions of the piece are where the new source has
		// them; the ones after it are as much later as the source is
		// longer.
		copy(doc.defs[p.defs_first:], fresh.defs[:])
		for &def in doc.defs[p.defs_first + len(fresh.defs):] {
			def.start += p.bytes
			def.end += p.bytes
		}
		doc.defs_used += fresh.defs_used
	}
	doc.items = fresh.items
	take_source(doc, p)

	// The same blocks at the start, and at the end of what is left. Each
	// is taken over as it is found. The images of the blocks that the
	// document had are in the list that it had: after a parse of all,
	// that list is with the new document.
	links_before := p.all ? fresh.links[:] : doc.links[:]
	shortest := min(p.count, p.added)
	head, tail := 0, 0
	for old, new := walk_from(doc, p.first, 1), walk(fresh, 1); head < shortest; head += 1 {
		a, b := walk_block(&old), walk_block(&new)
		if !layout_equal(a, b, links_before, doc.links[:]) {
			break
		}
		adopt(a, b)
		walk_next(&old)
		walk_next(&new)
	}
	for old, new := walk_from(doc, end - 1, -1), walk_from(fresh, p.added - 1, -1); tail < shortest - head; tail += 1 {
		a, b := walk_block(&old), walk_block(&new)
		if !layout_equal(a, b, links_before, doc.links[:]) {
			break
		}
		adopt(a, b)
		walk_next(&old)
		walk_next(&new)
	}
	change = {
		first   = p.first + head,
		removed = p.count - head - tail,
		added   = p.added - head - tail,
		count   = doc.count - p.count + p.added,
	}
	if change.removed == change.added {
		// As many blocks as before: each takes the place of the block
		// that was there, and no other block of a part moves. A layout
		// keeps its records of the other blocks of the part.
		old, new := walk_from(doc, change.first, 1), walk_from(fresh, head, 1)
		for _ in 0 ..< change.added {
			a, b := walk_block(&old), walk_block(&new)
			if change.added == 1 && a.kind != .Table && b.kind != .Table {
				before, after := a.text.bytes[:], b.text.bytes[:]
				change.text_head = slice.prefix_length(before, after)
				rest := min(len(before), len(after)) - change.text_head
				for change.text_tail < rest && before[len(before) - 1 - change.text_tail] == after[len(after) - 1 - change.text_tail] {
					change.text_tail += 1
				}
				change.text_was, change.text_grew = len(before), len(after) - len(before)
			} else if change.added == 1 {
				compare_rows(&change, a, b, links_before, doc.links[:])
			}
			change.removed_picture = change.removed_picture || a.pictured
			block_destroy(a)
			a^, b^ = b^, {}
			walk_next(&old)
			walk_next(&new)
		}
	} else {
		rebuild(doc, fresh, head, &change)
	}
	// The offsets count from the parts again.
	anchor(doc, low, high + change.parts_added - change.parts_removed)
	return
}

// Makes an edit of the source of a document in one step. For a caller
// with no readers beside it.
apply :: proc(doc: ^Document, edit: Edit) -> Change {
	p := prepare(doc, edit)
	defer discard(&p)
	return commit(doc, &p)
}

// Puts the blocks `change.added` of `fresh`, from the block `from` of it
// on, in the place of the blocks `change.removed` of `doc`. The parts that have a block of the range, or
// the block before it or after it, are made again; each other part stays.
@(private)
rebuild :: proc(doc, fresh: ^Document, from: int, change: ^Change) {
	end := change.first + change.removed
	// The parts from the one of the first block of the range to the one
	// of the first block after it go. For a range at the end, that is the
	// last part two times. Of the first one the blocks before the range
	// stay, of the last one the blocks from the end of the range on.
	first, last, keep_before, keep_from := 0, -1, 0, 0
	if doc.count > 0 {
		first, _ = locate(doc, min(change.first, doc.count - 1))
		last, _ = locate(doc, min(end, doc.count - 1))
		keep_before = change.first - doc.starts[first]
		keep_from = end - doc.starts[last]
	}
	removed := last - first + 1

	// The blocks of the new parts, in order. They move out of the parts
	// that go and out of the new document.
	blocks := make([dynamic]Block, 0, keep_before + change.added + PART_BLOCKS, context.temp_allocator)
	if removed > 0 {
		append(&blocks, ..doc.parts[first].blocks[:keep_before])
	}
	for i in 0 ..< change.added {
		b := block_at(fresh, from + i)
		append(&blocks, b^)
		b^ = {}
	}
	if removed > 0 {
		append(&blocks, ..doc.parts[last].blocks[keep_from:doc.parts[last].count])
	}
	// The blocks of the range go with their parts.
	for p in first ..= last {
		part := doc.parts[p]
		from := p == first ? keep_before : 0
		to := p == last ? keep_from : part.count
		for &b in part.blocks[from:to] {
			change.removed_picture = change.removed_picture || b.pictured
			block_destroy(&b)
		}
		free(part)
	}

	added := (len(blocks) + PART_BLOCKS - 1) / PART_BLOCKS
	parts := make([dynamic]^Part, 0, len(doc.parts) - removed + added)
	append(&parts, ..doc.parts[:first])
	for rest := blocks[:]; len(rest) > 0; {
		part := new(Part)
		part.count = min(len(rest), PART_BLOCKS)
		copy(part.blocks[:], rest[:part.count])
		rest = rest[part.count:]
		append(&parts, part)
	}
	append(&parts, ..doc.parts[first + removed:])
	delete(doc.parts)
	doc.parts = parts

	clear(&doc.starts)
	doc.count = 0
	for part in doc.parts {
		append(&doc.starts, doc.count)
		doc.count += part.count
	}
	change.part_first, change.parts_removed, change.parts_added = first, removed, added
}

// The document takes the new source of an edit. The memory of the source
// of before is the room for the source of the next edit: the two are the
// same up to the start of this edit.
@(private)
take_source :: proc(doc: ^Document, p: ^Pending) {
	delete(doc.spare)
	doc.spare = raw_data(doc.source)[:max(doc.source_room, len(doc.source))]
	doc.spare_same = p.edit.start
	doc.source, doc.source_room = p.source, p.source_room
	p.source = nil
}

// A list with `items` in the place of its items from `first` to `end`, in
// new memory; the old memory is freed.
@(private)
splice :: proc(list: []$T, first, end: int, items: []T) -> []T {
	spliced := make([]T, len(list) + len(items) - (end - first))
	copy(spliced, list[:first])
	copy(spliced[first:], items)
	copy(spliced[first + len(items):], list[end:])
	delete(list)
	return spliced
}

// The edges of a cell of a table (`Cell_Edge`), that many bytes later.
@(private)
move_edge :: proc(edge: Cell_Edge, by: int) -> Cell_Edge {
	return {u32(int(edge_start(edge)) + by) | (edge[0] & MISSING), u32(int(edge[1]) + by)}
}

// The lines that the source gets in an edit. A line ends at a byte or not
// by that byte and the next one, so the byte before the edit counts.
@(private)
edit_lines :: proc(doc: ^Document, p: ^Pending) -> int {
	return count_lines(p.source, p.edit.start - 1, p.edit.end + p.bytes) - count_lines(doc.source, p.edit.start - 1, p.edit.end)
}

// The links and images of a parse of a piece go to the end of the list
// of the document, and its texts get their numbers there.
@(private)
adopt_links :: proc(doc, fresh: ^Document) {
	for part in fresh.parts {
		for &b in part_blocks(part) {
			for &t in block_texts(&b) {
				for &span in t.spans {
					span.link += span.link > 0 && .Note not_in span.style ? len(doc.links) : 0
					span.image += span.image > 0 ? u32(len(doc.links)) : 0
				}
			}
		}
	}
	append(&doc.links, ..fresh.links[:])
	clear(&fresh.links)
}

// An edit in the rows of the body of one table: only the lines of those
// rows are parsed, after the header and the line of the alignments, as a
// table of their own. Each row of a table is one line, and its cells are
// of that line only. A parse of all of the table costs the parse of each
// of its rows, for each key in a cell (2.5 MB for 20,000 rows).
//
// False, for a parse of a piece, where the lines of the edit could be
// read in another way in the document: a line of the edit, before or
// after it, that does not start with a bar (it could end the table, or
// be a part of another block); a table in a list or a quote (marks before
// each line); a bracket, which can be a link of a definition or a
// footnote of the rest of the document; a "<", which can open raw HTML
// that reaches past the line; a picture or a formula (`compare_rows`);
// a document with footnotes, or marks that show at a place outside the
// edited lines; a line end with no line feed.
@(private)
prepare_rows :: proc(doc: ^Document, p: ^Pending) -> bool {
	block := block_at_offset(doc, p.edit.start)
	if len(doc.notes.notes) > 0 || len(doc.notes.references) > 0 {
		return false
	}
	start, body := table_lines(doc, block) or_return
	row_first, first_line, old_end := row_of_offset(doc, block, body, p.edit.start) or_return
	row_end := row_first + 1
	if p.edit.end > old_end {
		row_last: int
		row_last, _, old_end = row_of_offset(doc, block, body, p.edit.end) or_return
		row_end = row_last + 1
	}
	source := doc.source
	b := block_at(doc, block)
	// Each cell has its edges (a table that the parser cut has not).
	if len(b.edges) != len(b.cells) {
		return false
	}
	// The reveal of the marks, before the edit and after it, is in its
	// lines or nowhere.
	new_end := old_end + p.bytes
	if r, has := doc.reveal.?; has && (r < first_line || r > old_end) {
		return false
	}
	if r, has := p.reveal.?; has && (r < first_line || r > new_end) {
		return false
	}
	// Each line of the edit, before and after it, is a row that is read
	// the same alone; and no HTML of the rows above, which can stay open
	// into them (a link).
	if !plain_rows(source[first_line:old_end]) || !plain_rows(p.source[first_line:new_end]) || bytes.index_byte(source[start:first_line], '<') >= 0 {
		return false
	}
	reveal: Maybe(int)
	if r, has := reveal_in(p.reveal, first_line, new_end - first_line).?; has {
		reveal = r + body - start
	}
	p.fresh = parse_rows(source[start:body], p.source[first_line:new_end], doc.items, len(p.source), doc.line_breaks, reveal)
	fresh := &p.fresh
	added := 1 + bytes.count(p.source[first_line:new_end], {'\n'}) + 1
	ok := fresh.count == 1 && !fresh.hides && !fresh.cells_cut && len(fresh.defs) == 0
	if ok {
		t := block_at(fresh, 0)
		ok = t.kind == .Table && t.columns == b.columns && !t.pictured && slice.equal(t.aligns[:], b.aligns[:]) && len(t.cells) == added * b.columns
		// The table with the new rows has no more cells than a parse of
		// all of the source keeps (`Parser.max_cells`).
		ok &&= len(b.cells) + len(t.cells) - b.columns - (row_end - row_first) * b.columns <= MIN_TABLE_CELLS + len(p.source)
	}
	if !ok {
		destroy(fresh)
		p.fresh = {}
		return false
	}
	p.row_first, p.row_end, p.row_shift = row_first, row_end, first_line - body
	p.first, p.count, p.added = block, 1, 1
	return true
}

// The commit of an edit in the rows of a table (`prepare_rows`): the
// table gets the new rows in the place of the old ones, and keeps the
// cells of the others; each block after the edit moves.
@(private)
commit_rows :: proc(doc: ^Document, p: ^Pending) -> (change: Change) {
	fresh := &p.fresh
	doc.reveal = fresh.reveal != nil ? p.reveal : nil
	lines := edit_lines(doc, p)
	part_index, slot := locate(doc, p.first)
	part := doc.parts[part_index]
	for &later in part_blocks(part)[slot + 1:] {
		move_block(&later, p.bytes)
	}
	for later in doc.parts[part_index + 1:] {
		later.source += p.bytes
		later.line += lines
	}
	adopt_links(doc, fresh)
	doc.items = fresh.items
	for &def in doc.defs {
		if def.start >= p.edit.end {
			def.start += p.bytes
			def.end += p.bytes
		}
	}
	take_source(doc, p)

	b := &part.blocks[slot]
	b.lines = u32(int(b.lines) + p.bytes)
	t := block_at(fresh, 0)
	columns := b.columns
	rows := table_rows(b)
	new_rows := t.cells[columns:]
	// The range of lines of an edit can have rows that are the same at its
	// ends (an edit from the space after the first bar of a row).
	old_rows := b.cells[p.row_first * columns:p.row_end * columns]
	head, tail := same_rows(old_rows, new_rows, columns, doc.links[:], doc.links[:])
	for &cell in old_rows {
		text_destroy(&cell)
	}
	// The edges of the cells count from the start of the block: the ones
	// of the new rows from where their lines are, and the ones of the
	// rows after them as much later as the source is longer.
	new_edges := t.edges[columns:]
	for &edge in new_edges {
		edge = move_edge(edge, p.row_shift)
	}
	for &edge in b.edges[p.row_end * columns:] {
		edge = move_edge(edge, p.bytes)
	}
	if len(new_rows) == len(old_rows) {
		// As many rows as before, as for a key in a cell: in their place.
		copy(old_rows, new_rows)
		copy(b.edges[p.row_first * columns:], new_edges)
	} else {
		b.cells = splice(b.cells, p.row_first * columns, p.row_end * columns, new_rows)
		b.edges = splice(b.edges, p.row_first * columns, p.row_end * columns, new_edges)
	}
	// The cells of the new rows are the table's now.
	for &cell in new_rows {
		cell = {}
	}
	doc.cells_most = max(doc.cells_most, len(b.cells))
	return {
		first = p.first,
		removed = 1,
		added = 1,
		count = doc.count,
		rows_head = p.row_first + head,
		rows_tail = rows - p.row_end + tail,
		rows_was = rows,
		rows_grew = table_rows(b) - rows,
		columns = columns,
	}
}

// The texts of `fresh`, a parse of the source of the document with
// another rule for soft breaks (`Document.line_breaks`), in the blocks of
// the document: a soft break is one byte either way, a space or a line
// break, so each text keeps its size, its spans, and its places, and
// each address of the document stays. The alternative text of an image
// has soft breaks too, and goes with it. False, with no change, where
// the two have other blocks or texts of other sizes.
take_line_breaks :: proc(doc, fresh: ^Document) -> bool {
	if doc.count != fresh.count || !blocks_pair(doc, fresh, false) {
		return false
	}
	blocks_pair(doc, fresh, true)
	doc.line_breaks = fresh.line_breaks
	changed(doc)
	return true
}

// Each block of `doc` with the block of the same number of `fresh`, part
// by part (the parts of the two can have other sizes). With `take`, the
// block of `doc` takes the texts of the other one (`text_take`); with
// none, false where a pair does not match (`texts_match`). The two have
// the same count of blocks.
@(private)
blocks_pair :: proc(doc, fresh: ^Document, take: bool) -> bool {
	fp, fs := 0, 0
	for part in doc.parts {
		for &a in part_blocks(part) {
			for fs >= fresh.parts[fp].count {
				fp, fs = fp + 1, 0
			}
			b := &fresh.parts[fp].blocks[fs]
			fs += 1
			if take {
				text_take(doc, fresh, &a.text, &b.text)
				for &cell, c in a.cells {
					text_take(doc, fresh, &cell, &b.cells[c])
				}
				continue
			}
			if a.kind != b.kind || !texts_match(doc, fresh, &a.text, &b.text) || len(a.cells) != len(b.cells) {
				return false
			}
			for &cell, c in a.cells {
				if !texts_match(doc, fresh, &cell, &b.cells[c]) {
					return false
				}
			}
		}
	}
	return true
}

// Two texts of one source with other rules for soft breaks: the same
// size, and the same spans, with an image at the same ones.
@(private)
texts_match :: proc(doc, fresh: ^Document, a, b: ^Text) -> bool {
	if len(a.bytes) != len(b.bytes) || len(a.spans) != len(b.spans) {
		return false
	}
	for s, k in a.spans {
		image := b.spans[k].image
		if (s.image == 0) != (image == 0) || int(s.image) > len(doc.links) || int(image) > len(fresh.links) {
			return false
		}
	}
	return true
}

// `a` takes the bytes of `b`, a text of the same size (`texts_match`), as
// a new text: a text does not change after the parser made it. It keeps
// its own spans, which name the links of its own document, and each
// image of it takes the alternative text of the image of `b`.
@(private)
text_take :: proc(doc, fresh: ^Document, a, b: ^Text) {
	if len(a.spans) == 0 {
		return
	}
	for s, k in a.spans {
		if s.image == 0 {
			continue
		}
		to, from := &doc.links[s.image - 1], fresh.links[b.spans[k].image - 1]
		// A formula has its LaTeX in `address`, with the soft breaks.
		if to.alt != from.alt {
			delete(to.alt)
			to.alt = strings.clone(from.alt)
		}
		if to.address != from.address {
			delete(to.address)
			to.address = strings.clone(from.address)
		}
		if to.dark != from.dark {
			delete(to.dark)
			to.dark = strings.clone(from.dark)
		}
	}
	spans_size := len(a.spans) * size_of(Span)
	memory, _ := mem.alloc_bytes_non_zeroed(spans_size + len(b.bytes), align_of(Span))
	spans := mem.slice_data_cast([]Span, memory[:spans_size])
	copy(spans, a.spans)
	copy(memory[spans_size:], b.bytes)
	text_destroy(a)
	a^ = {bytes = memory[spans_size:], spans = spans}
}

