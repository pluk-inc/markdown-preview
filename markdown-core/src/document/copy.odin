package document

// What a copy of a selection gives in Edit Mode: the Markdown source of
// the selected text, as the web editor gives (its selection is a range
// of the source, and a copy is the bytes of that range). The selection
// of the native page is two addresses of the text that shows, so this
// file says which bytes of the source two such addresses select. Read
// mode copies the text of the page (`text_between`).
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
copy_range :: proc(doc: ^Document, from, to: Address) -> (start, end: int, ok: bool) {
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
	start = copy_start(doc, from_places[:], from, to) or_return
	end = copy_end(doc, to_places[:], to) or_return

	// 3. A block whose text is all selected.
	holds_start := at_text_start(doc, from)
	holds_end := at_text_end(doc, to)
	if holds_start && (to.block > from.block || holds_end) {
		start = min(start, block_start(doc, from.block))
	}
	if holds_end && (from.block < to.block || holds_start) {
		// Not less: the selection can go on into the empty paragraphs
		// after the block.
		end = max(end, content_end(doc, to.block))
	}
	// 4. All of the text is all of the source.
	if first, last, any := text_ends(doc); any && !before(first, from) && !before(to, last) {
		start, end = bom_size(doc.source), len(doc.source)
	}
	// 2. Elements whose text is all selected; an element in another is
	// all selected once that one is.
	for grew := true; grew; {
		grew = false
		for pairs in ([2][]Pair{from_pairs[:], to_pairs[:]}) {
			for pair in pairs {
				if pair.line || pair.close <= pair.open_end || shows_marks(doc, pair) {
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
@(private = "file")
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
@(private = "file")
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
@(private = "file")
content_end :: proc(doc: ^Document, block: int) -> int {
	b := block_at(doc, block)
	return break_before(doc.source, min(block_start(doc, block) + int(b.lines), len(doc.source)))
}

// Appends the source that a copy in Edit Mode gives for a selection.
selection_source :: proc(doc: ^Document, s: Selection, out: ^[dynamic]u8) {
	if from, to, ok := selection_range(s); ok {
		if start, end, has := copy_range(doc, from, to); has {
			append(out, ..doc.source[start:end])
		}
	}
}
