package document

// What a copy of a selection gives in Edit Mode: the Markdown source of
// the selected text, as the web editor gives (its selection is a range
// of the source, and a copy is the bytes of that range). The selection
// of the native page is two addresses of the text that shows, so this
// file says which bytes of the source two such addresses select. Read
// mode copies as the web reader does (`reader_copy`, at the end).
//
// The rules (markdown-core/AGENTS.md, Decisions, "A copy in Edit Mode"):
//
// 1. Each end is at the source of the character beside it: the start at
//    the first byte of the first selected character, the end after the
//    last byte of the last one. A mark that is not between two selected
//    characters is not in the copy ("bo" of "**bold**" is "bo"), and
//    each mark, list mark, or quote mark between them is ("a **b" for
//    "a b" of "a **bold**").
// 2. An element of the text whose text is all selected comes with its
//    marks: "**bold**", "[text](address)", "`code`", a reference to a
//    footnote ("[^1]"), a formula ("$x$"). Not while its marks show as
//    text at the caret: then the reader sees which marks are selected.
// 3. A block whose text is all selected, at the start or at the end of
//    the selection, comes with all of its lines: the mark of its line
//    ("# ", "- [ ] ", "> ", "[^1]: "), the fences of code, the line under
//    a heading, all the rows of a table. An end at the start of the
//    text of a block selects nothing of it: the copy ends with the line
//    break before the block.
// 4. A selection of all of the text of the document (Select All) copies
//    all of the source, as in the web editor: front matter, a rule or
//    HTML before the first text, definitions of links after the last
//    one. Not one end alone: a selection of the first heading has no
//    front matter.

// The range of the source that a copy in Edit Mode gives for the text
// between two addresses, `from` before `to`. False when it is empty.
// With no `blocks`, rules 3 and 4 are out: the text of one cell of a
// table is that cell, also when it is all of the text of its table.
copy_range :: proc(doc: ^Document, from, to: Address, blocks := true) -> (start, end: int, ok: bool) {
	if doc.count == 0 || !before(from, to) || from.block < 0 || to.block >= doc.count {
		return
	}
	from_pairs, to_pairs: [dynamic]Pair
	defer delete(from_pairs)
	defer delete(to_pairs)
	// A map for each of the two blocks: `block_places` moves each pair
	// of its array by the start of its parse.
	from_places := block_map(doc, from.block, &from_pairs)
	defer delete(from_places)
	to_places := from_places
	if to.block != from.block {
		to_places = block_map(doc, to.block, &to_pairs)
	}
	defer if to.block != from.block {
		delete(to_places)
	}
	return copy_range_in(doc, from_places[:], to_places[:], from_pairs[:], to_pairs[:], from, to, blocks)
}

// `copy_range` with the maps of the two blocks and their pairs, made by
// the caller (`block_map`): for many copies in one block, the cells of a
// table, with one map.
copy_range_in :: proc(doc: ^Document, from_places, to_places: []Place, from_pairs, to_pairs: []Pair, from, to: Address, blocks := true) -> (start, end: int, ok: bool) {
	if doc.count == 0 || !before(from, to) || from.block < 0 || to.block >= doc.count {
		return
	}
	start = copy_start(doc, from_places, from, to) or_return
	end = copy_end(doc, to_places, to) or_return

	// 3. A block whose text is all selected.
	holds_start := blocks && at_text_start(doc, from)
	holds_end := blocks && at_text_end(doc, to)
	if holds_start && (to.block > from.block || holds_end) {
		start = min(start, block_start(doc, from.block))
	}
	if holds_end && (from.block < to.block || holds_start) {
		// Not less: the selection can go on into the empty paragraphs
		// after the block.
		end = max(end, content_end(doc, to.block))
	}
	// 4. All of the text is all of the source.
	if first, last, any := text_ends(doc); blocks && any && !before(first, from) && !before(to, last) {
		start, end = bom_size(doc.source), len(doc.source)
	}
	// 2. Elements whose text is all selected; an element in another is
	// all selected once that one is.
	for grew := true; grew; {
		grew = false
		for pairs in ([2][]Pair{from_pairs, to_pairs}) {
			for pair in pairs {
				if pair.line || pair.close <= pair.open_end {
					continue
				}
				pair := pair
				// The "<" and ">" of an address are marks of no width in
				// the pairs, for the edits (`note_mark`), and never show;
				// a copy of all of the address has them.
				address := pair.open == pair.open_end && doc.source[pair.open] == '<' && pair.close < len(doc.source) && doc.source[pair.close] == '>'
				if address {
					pair.open_end, pair.close_end = pair.open + 1, pair.close + 1
				} else if shows_marks(doc, pair) {
					continue
				}
				if start > pair.open_end || end < pair.close {
					continue
				}
				if start > pair.open {
					start, grew = pair.open, true
				}
				if end < pair.close_end {
					end, grew = pair.close_end, true
				}
			}
		}
	}
	return start, end, start < end
}

// The marks of an element show as text: the caret is in it, and a
// selection that Shift made from there keeps them (`Document.reveal`).
@(private = "file")
shows_marks :: proc(doc: ^Document, pair: Pair) -> bool {
	reveal, shows := doc.reveal.?
	return shows && reveal >= pair.from && reveal <= pair.to
}

// The start of a copy: the first byte of the character after `at`.
@(private = "file")
copy_start :: proc(doc: ^Document, places: []Place, at, to: Address) -> (offset: int, ok: bool) {
	if at.empty > 0 || at.spaces > 0 {
		return place_of(doc, places, at)
	}
	texts := block_texts(block_at(doc, at.block))
	if at.cell >= len(texts) {
		return
	}
	if at.byte >= len(texts[at.cell].bytes) {
		// The start of the next text of the block that has a character.
		for cell in at.cell + 1 ..< len(texts) {
			if len(texts[cell].bytes) > 0 {
				return copy_start(doc, places, {block = at.block, cell = cell}, to)
			}
		}
		// The end of the text of the block: the selection goes on after
		// all of the block, or into the spaces and the empty paragraphs
		// after its text.
		if to.block > at.block {
			return content_end(doc, at.block), true
		}
		return place_of(doc, places, at)
	}
	for place in places {
		if place.cell == at.cell && at.byte >= place.text && at.byte < place.text + place.text_len {
			return place.source + (place.whole ? 0 : at.byte - place.text), true
		}
	}
	return place_of(doc, places, at)
}

// The end of a copy: after the last byte of the character before `at`.
@(private = "file")
copy_end :: proc(doc: ^Document, places: []Place, at: Address) -> (offset: int, ok: bool) {
	if at.empty > 0 || at.spaces > 0 || at.byte > 0 {
		return place_of(doc, places, at)
	}
	// At the start of a text: the end of the text of the block before
	// it that has a character, or the start of the block.
	texts := block_texts(block_at(doc, at.block))
	for cell := min(at.cell, len(texts)) - 1; cell >= 0; cell -= 1 {
		if n := len(texts[cell].bytes); n > 0 {
			return place_of(doc, places, {block = at.block, cell = cell, byte = n})
		}
	}
	return block_start(doc, at.block), true
}

// True when no character of the block of an address is before it.
@(private)
at_text_start :: proc(doc: ^Document, at: Address) -> bool {
	if at.byte > 0 || at.empty > 0 || at.spaces > 0 {
		return false
	}
	texts := block_texts(block_at(doc, at.block))
	for cell in 0 ..< min(at.cell, len(texts)) {
		if len(texts[cell].bytes) > 0 {
			return false
		}
	}
	return true
}

// True when no character of the block of an address is after it.
@(private)
at_text_end :: proc(doc: ^Document, at: Address) -> bool {
	texts := block_texts(block_at(doc, at.block))
	if at.cell >= len(texts) || at.byte < len(texts[at.cell].bytes) {
		return false
	}
	for cell in at.cell + 1 ..< len(texts) {
		if len(texts[cell].bytes) > 0 {
			return false
		}
	}
	return true
}

// The end of the last line of a block, before its line break: after the
// closing fence of code and the line under a heading.
content_end :: proc(doc: ^Document, block: int) -> int {
	b := block_at(doc, block)
	return break_before(doc.source, min(block_start(doc, block) + int(b.lines), len(doc.source)))
}

// Appends the source that a copy in Edit Mode gives for a selection.
selection_source :: proc(doc: ^Document, s: Selection, out: ^[dynamic]u8) {
	if block, cells, ok := copied_cells(doc, s); ok {
		cells_source(doc, block, cells, out)
		return
	}
	if from, to, ok := selection_range(s); ok {
		if start, end, has := copy_range(doc, from, to); has {
			append(out, ..doc.source[start:end])
		}
	}
}

// Appends what a copy in Read mode gives for the text between two
// addresses, `from` before `to`: the copy of the web reader, which
// works with blocks and lines, not with marks (markdown-core/AGENTS.md,
// Decisions, "A copy in Read mode"):
//
// 1. A selection in one block is the text that the page shows, or all
//    of the lines of the block when all of its text is selected.
// 2. A selection over two blocks or more is the source from its first
//    block to its last one. The first and the last block each give all
//    of their lines when all of their text is selected, and the text
//    that the page shows of them when not. The source between them is
//    all there: list marks, fences, empty lines, definitions.
// 3. An end that selects no character of its block is in the block next
//    to it: a selection from the end of a paragraph to the start of
//    another one is the lines between them.
// 4. An end with no text of the page past it goes on to that end of the
//    source: a rule or HTML before the first text, definitions of links
//    and the last line break after the last one. Front matter only when
//    all of the text is selected: the page has it in a panel that no
//    address is in, and a selection from the first heading has none
//    (the core puts the rows of the panel that a drag selected before
//    this copy).
reader_copy :: proc(doc: ^Document, from, to: Address, out: ^[dynamic]u8) {
	if doc.count == 0 || !before(from, to) || from.block < 0 || to.block >= doc.count {
		return
	}
	// 3. The first and the last block that the selection has text of.
	first, last := from.block, to.block
	first_whole, last_whole := at_text_start(doc, from), at_text_end(doc, to)
	if first < last && at_text_end(doc, from) {
		first, first_whole = first + 1, true
	}
	if first < last && at_text_start(doc, to) {
		last, last_whole = last - 1, true
	}
	// 1. Part of the text of one block, or only line breaks.
	if first > last || (first == last && !(first_whole && last_whole)) {
		text_between(doc, from, to, out)
		return
	}
	// 4. The ends of the source.
	start, end := block_start(doc, first), content_end(doc, last)
	text_first, text_last, _ := text_ends(doc)
	all_start := first_whole && text_first.block >= first
	all_end := last_whole && text_last.block <= last
	if all_end {
		end = len(doc.source)
	}
	if all_start && (doc.hidden <= bom_size(doc.source) || all_end) {
		start = bom_size(doc.source)
	}
	// 2. The first block, the source between, the last block (for one
	// block, all of its lines: the source between is empty).
	first_end := content_end(doc, first)
	last_start := max(block_start(doc, last), first_end)
	if first_whole {
		append(out, ..doc.source[start:first_end])
	} else {
		text_between(doc, from, text_end_of(doc, first), out)
	}
	append(out, ..doc.source[first_end:last_start])
	if last_whole {
		append(out, ..doc.source[last_start:end])
	} else {
		text_between(doc, {block = last}, to, out)
	}
}

// The address after the last character of a block.
@(private = "file")
text_end_of :: proc(doc: ^Document, block: int) -> Address {
	texts := block_texts(block_at(doc, block))
	if len(texts) == 0 {
		return {block = block}
	}
	return {block = block, cell = len(texts) - 1, byte = len(texts[len(texts) - 1].bytes)}
}

// Appends what a copy in Read mode gives for a selection (`reader_copy`).
selection_reader_copy :: proc(doc: ^Document, s: Selection, out: ^[dynamic]u8) {
	if block, cells, ok := copied_cells(doc, s); ok {
		cells_source(doc, block, cells, out)
		return
	}
	if from, to, ok := selection_range(s); ok {
		reader_copy(doc, from, to, out)
	}
}
