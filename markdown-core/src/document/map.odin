package document

import "core:slice"
import "core:strings"
import "core:unicode/utf8"

// Where the text of a block is in the source, and back. A document has
// the text of each block as a reader sees it: with no marks, a run of
// spaces as one space, an entity as its character. An editor puts text
// into the source, at the place of a caret that is in the text of a
// block. Nothing of this is kept in the document: it is made for one
// block when it is asked for, by a parse of the lines around that block
// with a note of where each piece of its text came from.

// The pieces of the text of a block with their places in the source, in
// the order of the text. The caller deletes the result. With `pairs`,
// also the marks of the styles of the text, in the order of their first
// marks.
block_map :: proc(doc: ^Document, block: int, pairs: ^[dynamic]Pair = nil, images: ^[dynamic]Image_Source = nil) -> (places: [dynamic]Place) {
	fresh, _, text, base := block_parse(doc, block, &places, pairs, false, images)
	block_places(doc, block, &places, pairs, text[:], base)
	if images != nil {
		for &image in images {
			move_image(&image, base)
		}
	}
	destroy(&fresh)
	return
}

// The lines of the text of a heading or a paragraph in the source, from
// a parse of the lines around the block, as `block_map` makes. The
// caller deletes the result.
block_lines :: proc(doc: ^Document, block: int) -> (lines: [dynamic]Text_Line) {
	places: [dynamic]Place
	defer delete(places)
	fresh, _, _, base := block_parse(doc, block, &places, nil, false, lines = &lines)
	for &line in lines {
		move_line(&line, base)
	}
	destroy(&fresh)
	return
}

// Makes the text of a block again with the marks of another offset as
// text, or with none (`Document.reveal`): the source is as it was, and
// so is each other block. Gives the map of the new text, as `block_map`
// does, and the change for a layout. The links of the text are the
// ones that it had.
reveal_block :: proc(doc: ^Document, block: int, reveal: Maybe(int), pairs: ^[dynamic]Pair = nil) -> (places: [dynamic]Place, change: Change) {
	changed(doc)
	doc.reveal = reveal
	fresh, index, text, base := block_parse(doc, block, &places, pairs, true)
	old, new := block_at(doc, block), block_at(&fresh, index)
	change = {first = block, removed = 1, added = 1, count = doc.count}
	if old.kind != .Table {
		before, after := old.text.bytes[:], new.text.bytes[:]
		change.text_head = slice.prefix_length(before, after)
		rest := min(len(before), len(after)) - change.text_head
		for change.text_tail < rest && before[len(before) - 1 - change.text_tail] == after[len(after) - 1 - change.text_tail] {
			change.text_tail += 1
		}
		change.text_was, change.text_grew = len(before), len(after) - len(before)
	} else {
		compare_rows(&change, old, new, doc.links[:], fresh.links[:])
	}
	// The links and the images of the new text are ones that the text
	// had: each gets the number that the document has for it, the one
	// of a link or an image of the text before with the same address
	// and the same alternative text that no other one took. Not by
	// their order: the texts of two parses of one source can have
	// another number of spans with a link (a link with no text that
	// shows has none).
	numbers := make([dynamic]int, context.temp_allocator)
	for &t in block_texts(old) {
		for span in t.spans {
			for number in ([2]int{int(span.image), .Note in span.style ? 0 : span.link}) {
				if number > 0 && number <= len(doc.links) && !slice.contains(numbers[:], number) {
					append(&numbers, number)
				}
			}
		}
	}
	taken := make([]bool, len(numbers), context.temp_allocator)
	// For each link of the new text, its number in the document.
	now := make([]int, len(fresh.links) + 1, context.temp_allocator)
	number :: proc(doc, fresh: ^Document, link: int, now: []int, numbers: []int, taken: []bool) -> int {
		if link <= 0 || link > len(fresh.links) {
			return 0
		}
		if now[link] == 0 {
			target := fresh.links[link - 1]
			for had, i in numbers {
				if !taken[i] && doc.links[had - 1] == target {
					taken[i] = true
					now[link] = had
					break
				}
			}
			if now[link] == 0 {
				fresh := target
				fresh.address, fresh.alt = strings.clone(target.address), strings.clone(target.alt)
				append(&doc.links, fresh)
				now[link] = len(doc.links)
			}
		}
		return now[link]
	}
	for &t in block_texts(new) {
		for &span in t.spans {
			span.image = u32(number(doc, &fresh, int(span.image), now, numbers[:], taken))
			if .Note not_in span.style {
				span.link = number(doc, &fresh, span.link, now, numbers[:], taken)
			}
		}
	}
	old.text, new.text = new.text, old.text
	old.mark_shown = new.mark_shown
	old.typed = new.typed
	// A figure shows as its code at the caret, and as the figure away
	// from it.
	old.as_code = new.as_code
	// An image is a picture or its source, with the offset.
	old.pictured = new.pictured
	for &cell, i in old.cells {
		cell, new.cells[i] = new.cells[i], cell
	}
	doc.reveal = fresh.reveal != nil ? reveal : nil
	block_places(doc, block, &places, pairs, text[:], base)
	destroy(&fresh)
	return
}

// How many links the texts of a block have.
@(private)
links_in :: proc(b: ^Block) -> (count: int) {
	seen := -1
	for &text in block_texts(b) {
		for span in text.spans {
			if .Note in span.style {
				continue
			}
			// The spans of one link are next to each other, with marks
			// that show between them.
			if span.link > 0 && span.link != seen {
				count += 1
			}
			if span.link > 0 || .Mark not_in span.style {
				seen = span.link
			}
		}
	}
	return
}

// The parts of the source of the image that starts at an offset of the
// source (its "!"), from a parse of the lines around its block. The
// caller deletes the title. False for an offset where no image starts.
image_parts :: proc(doc: ^Document, start: int) -> (parts: Image_Source, ok: bool) {
	if doc.count == 0 || start < 0 || start >= len(doc.source) {
		return
	}
	images: [dynamic]Image_Source
	defer image_sources_delete(&images)
	places := block_map(doc, block_at_offset(doc, start), nil, &images)
	delete(places)
	for &image in images {
		if image.start == start && (image.html || (image.end > image.label_end && image.label_end >= image.label_start)) {
			parts = image
			image.title = ""
			return parts, true
		}
	}
	return
}

// Where all of the image at an address of the document is in the
// source, from its "!" to after its last byte: the place of the
// character that stands for it. Not from the places of a caret before
// it and after it: a mark that does not show between the image and the
// text beside it (the "**" of bold text, the "<" of an address) is no
// part of the image. False for an address of no image.
image_source :: proc(doc: ^Document, at: Address) -> (start, end: int, ok: bool) {
	places := block_map(doc, at.block)
	defer delete(places)
	for place in places {
		if place.cell == at.cell && place.text == at.byte && place.whole && place.text_len == len(OBJECT) && place.source >= 0 {
			return place.source, place.source + place.source_len, true
		}
	}
	return
}

// True for an image whose source has its address in it ("](address)"),
// not the name of a definition.
image_has_address :: proc(doc: ^Document, parts: Image_Source) -> bool {
	// A tag of raw HTML has its address as an attribute.
	return parts.html || (parts.label_end + 1 < parts.end && doc.source[parts.label_end + 1] == '(')
}

// The edit that gives the image that starts at an offset another
// alternative text, another address, or the two. The alternative text
// goes in as text: each character that Markdown reads as a mark has a
// backslash before it, and a line break is a space. An image that takes
// its address from the definition with the name of its text keeps that
// name for the definition ("![new][name]"). With a new address the
// title is written again from the text that the parser read, in double
// quotes. The address goes in as it
// is given (a path with its characters encoded, as an address has
// them), in "<" and ">" when it has a space or a bracket. False for an
// offset of no image, and for a new address of an image that has none
// of its own. The text of the edit is memory of `allocator`.
image_edit :: proc(doc: ^Document, start: int, alt: Maybe(string), address: Maybe(string), allocator := context.allocator) -> (edit: Edit, ok: bool) {
	parts := image_parts(doc, start) or_return
	defer delete(parts.title)
	source := doc.source
	// A tag of raw HTML is changed as text, in its source.
	if parts.html {
		return
	}
	label := string(source[parts.label_start:parts.label_end])
	tail := string(source[parts.label_end:parts.end])
	out := strings.builder_make(allocator)
	strings.write_string(&out, "![")
	if text, changes := alt.?; changes {
		for i := 0; i < len(text); i += 1 {
			switch text[i] {
			case '[', ']', '\\', '`', '*', '_', '<', '&', '|', '~':
				strings.write_byte(&out, '\\')
				strings.write_byte(&out, text[i])
			case '\n', '\r':
				strings.write_byte(&out, ' ')
			case:
				strings.write_byte(&out, text[i])
			}
		}
		if tail == "]" || tail == "][]" {
			tail = strings.concatenate({"][", label, "]"}, context.temp_allocator)
		}
	} else {
		strings.write_string(&out, label)
	}
	if target, changes := address.?; changes {
		if !image_has_address(doc, parts) {
			strings.builder_destroy(&out)
			return
		}
		strings.write_string(&out, "](")
		if target == "" || strings.contains_any(target, " \t()<>") {
			strings.write_byte(&out, '<')
			for i := 0; i < len(target); i += 1 {
				if target[i] == '<' || target[i] == '>' || target[i] == '\\' {
					strings.write_byte(&out, '\\')
				}
				strings.write_byte(&out, target[i] == '\n' || target[i] == '\r' ? ' ' : target[i])
			}
			strings.write_byte(&out, '>')
		} else {
			strings.write_string(&out, target)
		}
		if parts.title != "" {
			strings.write_string(&out, " \"")
			// The title as the parser read it, written so that a parse
			// reads the same text again: a "&" of it starts no entity,
			// and a line break of it (from an entity) breaks no line.
			for i := 0; i < len(parts.title); i += 1 {
				switch parts.title[i] {
				case '"', '\\':
					strings.write_byte(&out, '\\')
					strings.write_byte(&out, parts.title[i])
				case '&':
					strings.write_string(&out, "&amp;")
				case '\n':
					strings.write_string(&out, "&#10;")
				case '\r':
					strings.write_string(&out, "&#13;")
				case:
					strings.write_byte(&out, parts.title[i])
				}
			}
			strings.write_byte(&out, '"')
		}
		strings.write_byte(&out, ')')
	} else {
		strings.write_string(&out, tail)
	}
	return {parts.start, parts.end, strings.to_string(out)}, true
}

// How many images the texts of a block have (`Span.image`).
@(private)
images_in :: proc(b: ^Block) -> (count: int) {
	for &text in block_texts(b) {
		for span in text.spans {
			count += int(span.image > 0)
		}
	}
	return
}

// The parse of the lines around a block that gives its text with the
// places of its pieces, for `block_map`. `index`: the number of the
// block in what was parsed; `text`: what was parsed, which starts at
// `base` of the source. With `retext`, the block of the document can
// have another text than the parse gives (`reveal_block`).
@(private)
block_parse :: proc(doc: ^Document, block: int, places: ^[dynamic]Place, pairs: ^[dynamic]Pair, retext: bool, images: ^[dynamic]Image_Source = nil, lines: ^[dynamic]Text_Line = nil) -> (fresh: Document, index: int, text: [dynamic]u8, base: int) {
	first, last, start, end := piece_range(doc, block, block + 1)
	lead: int
	text, _, _, _, _, lead = piece_text(doc, doc.source[start:end], start, end)
	base = start - lead
	// The references of the piece have the numbers that the document
	// has for them (`Piece_Notes`): the source is the one of the document.
	had := piece_notes(doc, start, end)
	fresh = parse_piece(text[:], 0, len(doc.source), doc.line_breaks, places, block - first, pairs = pairs, reveal = reveal_in(doc.reveal, base, len(text)), at_start = base == 0, piece = &had, after_note = after_note(block_at(doc, first)), images = images, lines = lines)
	// The piece must give the block as the document has it. It does not
	// when the limit of the parser for the uses of definitions cuts a
	// use in the piece that a parse of all keeps: then the places are
	// of another text. A parse of all of the source is right each time.
	// A parse that notes places does not count the empty paragraphs of
	// its blocks: the places are of the text.
	if block - first < fresh.count {
		block_at(&fresh, block - first).empties = block_at(doc, block).empties
	}
	index = block - first
	same := index < fresh.count
	if same {
		a, b := block_at(doc, block), block_at(&fresh, index)
		// With another text, the block is the same when it has the
		// shape and as many links and images as it had: the limit of the parser for
		// the uses of definitions can cut a link in the piece that a
		// parse of all keeps, and marks that show change no link.
		if retext {
			// But for the mark of its line, which shows or not.
			shape := b.shape
			shape.mark_shown = a.mark_shown
			shape.typed = a.typed
			same = a.shape == shape && len(a.cells) == len(b.cells) && links_in(a) == links_in(b) && images_in(a) == images_in(b)
		} else {
			same = layout_equal(a, b, doc.links[:], fresh.links[:])
		}
	}
	if !same {
		destroy(&fresh)
		clear(places)
		if pairs != nil {
			clear(pairs)
		}
		if images != nil {
			for image in images {
				delete(image.title)
			}
			clear(images)
		}
		if lines != nil {
			clear(lines)
		}
		text = make([dynamic]u8, len(doc.source))
		copy(text[:], doc.source)
		fresh = parse_piece(text[:], 0, len(doc.source), doc.line_breaks, places, block, pairs = pairs, reveal = doc.reveal, at_start = true, whole = true, images = images, lines = lines)
		base, index = 0, block
	}
	return
}

// The places of the pieces of a block that `block_parse` noted, as
// offsets of the source.
@(private)
block_places :: proc(doc: ^Document, block: int, places: ^[dynamic]Place, pairs: ^[dynamic]Pair, text: []u8, base: int) {
	// The line break at the end of a code block is no text of it.
	texts := block_texts(block_at(doc, block))
	for len(places^) > 0 {
		place := places[len(places) - 1]
		if place.cell < len(texts) && place.text < len(texts[place.cell].bytes) {
			break
		}
		pop(places)
	}
	place_escapes(places, text)
	// Where the text of the block can start, for a block with no text
	// from the source at all: code in a fence with only empty lines
	// starts after its first line, the fence; each other block (a paragraph
	// of a NUL byte) at its own start.
	content := block_start(doc, block) - base
	if block_at(doc, block).fenced {
		_, content = line_at(text, fence_start(doc, block) - base)
	}
	place_made(places[:], text, content)
	for &place in places^ {
		place.source += base
	}
	if pairs != nil {
		for &pair in pairs {
			move_pair(&pair, base)
		}
	}
}

// The piece of the source that blocks are in: from the last block at
// `from` or before it where a parse can start (`starts_piece`) to the
// first such block at `to` or after it, which is not in it.
@(private)
piece_range :: proc(doc: ^Document, from, to: int) -> (first, last, start, end: int) {
	first, last = from, to
	for first > 0 && !starts_piece(doc, first) {
		first -= 1
	}
	for last < doc.count && !starts_piece(doc, last) {
		last += 1
	}
	start = first == 0 ? 0 : block_start(doc, first)
	end = last < doc.count ? block_start(doc, last) : len(doc.source)
	return
}

@(private)
move_image :: proc(image: ^Image_Source, by: int) {
	image.start += by
	image.end += by
	image.label_start += by
	image.label_end += by
}

@(private)
move_line :: proc(line: ^Text_Line, by: int) {
	line.line += by
	line.start += by
	line.end += by
}

// A pair of marks, that many bytes later in the source.
@(private)
move_pair :: proc(pair: ^Pair, by: int) {
	pair.open += by
	pair.open_end += by
	// Not the -1 of a mark with no second mark.
	pair.close += pair.close >= 0 ? by : 0
	pair.close_end += by
	pair.from += by
	pair.to += by
}


// The offset whose marks show (`Document.reveal`) in a piece of the
// source that starts at `base` and has `size` bytes, or none.
@(private)
reveal_in :: proc(reveal: Maybe(int), base, size: int) -> Maybe(int) {
	at, shows := reveal.?
	if !shows || at < base || at > base + size {
		return nil
	}
	return at - base
}

// A character with a backslash before it in the source ("\\*") is the
// two bytes: the parser gives the character only, and the backslash is
// at no other piece. The piece that starts with such a character gets a
// piece of its own for it.
@(private)
place_escapes :: proc(places: ^[dynamic]Place, source: []u8) {
	for i := 0; i < len(places); i += 1 {
		place := places[i]
		if place.made || place.whole || place.source < 1 || source[place.source - 1] != '\\' {
			continue
		}
		// Not a backslash that is text of the piece before.
		if i > 0 && !places[i - 1].made && places[i - 1].source + places[i - 1].source_len >= place.source {
			continue
		}
		rest := place
		rest.text += 1
		rest.text_len -= 1
		rest.source += 1
		rest.source_len -= 1
		places[i] = {place.cell, place.text, 1, place.source - 1, 2, true, false, false, false}
		if rest.text_len > 0 {
			inject_at(places, i + 1, rest)
			i += 1
		}
	}
}

// Gives each piece that the parser made its place in the source, from
// what is between the pieces of the same text around it. A line break
// is its bytes with the spaces (or the backslash) before it, and the
// marks of a quote and the indent of the next line after it: a soft
// line break in a quote goes out with the mark of the next line. Marks
// of bold text and the like that are beside it are no part of it. The
// spaces of an indent at the end of a run of made pieces are the bytes
// right before the text after them.
@(private)
place_made :: proc(places: []Place, source: []u8, content: int) {
	// The start of the line break that ends before `at`, or `at`.
	line_break_before :: proc(source: []u8, at: int) -> int {
		for i := at - 1; i >= 0; i -= 1 {
			if source[i] == '\n' {
				return i > 0 && source[i - 1] == '\r' ? i - 1 : i
			}
			if source[i] == '\r' {
				return i
			}
		}
		return at
	}
	// The range of the first line break at `at` or after it and before
	// `limit`, with what goes with it. `at`, `at` when there is none.
	line_break :: proc(source: []u8, at, limit: int) -> (start, end: int) {
		for i in at ..< limit {
			if source[i] != '\n' && source[i] != '\r' {
				continue
			}
			start = i
			for start > at && (source[start - 1] == ' ' || source[start - 1] == '\t') {
				start -= 1
			}
			if start > at && source[start - 1] == '\\' {
				start -= 1
			}
			end = i + 1
			if source[i] == '\r' && end < limit && source[end] == '\n' {
				end += 1
			}
			for end < limit && (source[end] == ' ' || source[end] == '\t' || source[end] == '>') {
				end += 1
			}
			return
		}
		return at, at
	}
	// The start of the spaces and tabs that end at `end` and give an
	// indent of some columns, not before `low`. A tab gives all of the
	// columns that are left: the parser makes spaces of the part of a
	// tab that is no indent of the block.
	indent_before :: proc(source: []u8, end, low, columns: int) -> int {
		at, left := end, columns
		for at > low && left > 0 {
			switch source[at - 1] {
			case ' ':
				left -= 1
			case '\t':
				left = 0
			case:
				return at
			}
			at -= 1
		}
		return at
	}
	for i := 0; i < len(places); {
		if !places[i].made {
			i += 1
			continue
		}
		cell := places[i].cell
		j := i
		for j < len(places) && places[j].made && places[j].cell == cell {
			j += 1
		}
		// What is around the run: the end of the text before it and the
		// start of the text after it, or -1.
		a, b := -1, -1
		if i > 0 && places[i - 1].cell == cell {
			a = places[i - 1].source + places[i - 1].source_len
		}
		if j < len(places) && places[j].cell == cell {
			b = places[j].source
		}
		if a < 0 && b < 0 {
			// No text from the source at all: from where the text of
			// the block can start.
			a = content
		} else if a < 0 {
			// At the start of the text: back from the text after it,
			// over as many line breaks, to each NUL byte, and over the
			// spaces of an indent.
			a = b
			#reverse for place in places[i:j] {
				switch {
				case place.line_break:
					a = line_break_before(source, a)
				case place.nul:
					for k := a - 1; k >= content; k -= 1 {
						if source[k] == 0 {
							a = k
							break
						}
					}
				case:
					a = indent_before(source, a, content, place.text_len)
				}
			}
		}
		if b < 0 {
			b = len(source)
		}
		// The spaces of an indent, from the end.
		m := j
		for m > i && !places[m - 1].line_break && !places[m - 1].nul {
			place := &places[m - 1]
			place.source = indent_before(source, b, a, place.text_len)
			place.source_len = b - place.source
			place.whole = place.source_len != place.text_len
			b = place.source
			m -= 1
		}
		at := a
		for &place in places[i:m] {
			switch {
			case place.line_break:
				place.source, at = line_break(source, at, b)
				place.source_len = at - place.source
			case place.nul:
				// The byte itself.
				for at < b && source[at] != 0 {
					at += 1
				}
				place.source, place.source_len = at, at < b ? 1 : 0
				at += place.source_len
			case:
				place.source, place.source_len = at, 0
			}
		}
		i = j
	}
}

// The offset in the source where text goes that is put in at an address
// of the text of a block: the end of the text before the address, so it
// is in the marks that the character before it is in (bold text that
// ends at the address gets the new text too). A table cell with no text
// has its place between its two pipes (`cell_source`). False when the
// address has no place: a table cell that the line of its row does not
// have, a block other than a heading with no text and no space after
// its mark, code in a fence with no line break after the fence.
place_of :: proc(doc: ^Document, places: []Place, at: Address) -> (offset: int, ok: bool) {
	// An empty paragraph after the text: its line of the source.
	if n := empty_of(doc, at); n > 0 {
		return empty_offset(doc, at.block, n), true
	}
	// After spaces at the end of the text: where those spaces start in
	// its last line, and as many on.
	if n := spaces_of(doc, at); n > 0 {
		// Not past the end of the line: the count of the block
		// (`Block.end_spaces`) is wrong while a mark of its line shows
		// as text (the "# " of a heading with no text has the space in
		// the text). The count must come from the end of the text of
		// the line that the parser gives; see Open work.
		first, line_end := end_spaces_at(doc, places, at) or_return
		return min(first + n, max(line_end, first)), true
	}
	return text_place(doc, places, at)
}

// Where the spaces at the end of the text of a block are in the source
// (`Block.end_spaces`): where they start, and the end of the line that
// they end. They are after the end of the text (`place_of`), and after
// the marks that close it ("**" after bold text, also on a later line).
@(private)
end_spaces_at :: proc(doc: ^Document, places: []Place, at: Address) -> (first, line_end: int, ok: bool) {
	at := at
	at.spaces = 0
	text_end := text_place(doc, places, at) or_return
	// The line that the count is of (`Block.end_spaces`).
	b := block_at(doc, at.block)
	start := block_start(doc, at.block)
	_, line_end = end_spaces_line(doc.source, b, start, start + int(b.lines))
	first = max(line_end - int(b.end_spaces), text_end)
	return first, line_end, line_end >= text_end
}

// `place_of` for an address in the text.
@(private)
text_place :: proc(doc: ^Document, places: []Place, at: Address) -> (offset: int, ok: bool) {
	// The last piece of the text of the cell that starts at the address
	// or before it.
	found := -1
	for place, i in places {
		if place.cell == at.cell && place.text <= at.byte {
			found = i
		}
	}
	if found < 0 {
		for place in places {
			if place.cell == at.cell {
				return place.source, true
			}
		}
		b := block_at(doc, at.block)
		start := block_start(doc, at.block)
		// Code in a fence with no line of code: its first line
		// (`code_place`).
		if b.fenced {
			offset, _, ok = code_place(doc, at.block)
			return
		}
		// A cell of a table with no text: between its two pipes.
		if b.kind == .Table {
			start, end := cell_source(doc, at.block, at.cell) or_return
			return start + (end > start && doc.source[start] == ' ' ? 1 : 0), true
		}
		// Each other block with no text: after the space that ends its
		// first line ("- ", "# ").
		if b.kind == .Rule || b.kind == .Code {
			return
		}
		// A heading with no text: at the end of the line of its "#"s,
		// as the place of "# ", and of a heading that is only its "#"s.
		// With no place, the caret could not get back to the line once
		// it left it (Backspace after "# " makes such a heading). In a
		// quote the block can start at a line of only ">" before that
		// line, so the line is the first one with a "#" after the marks
		// of its quotes and list items ("> - 1. #").
		if b.kind == .Heading {
			for at := start; at < min(start + int(b.lines), len(doc.source)); {
				end, next := line_at(doc.source, at)
				mark := at
				for mark < end && strings.index_byte(">-*+.)0123456789 \t", doc.source[mark]) >= 0 {
					mark += 1
				}
				if mark < end && doc.source[mark] == '#' {
					return end, true
				}
				if next == at {
					break
				}
				at = next
			}
			return
		}
		line := strings.index_any(string(doc.source[start:]), "\r\n")
		end := line < 0 ? len(doc.source) : start + line
		if end > start && (doc.source[end - 1] == ' ' || doc.source[end - 1] == '\t') {
			return end, true
		}
		// A list item that is only its mark ("-", "1.", "- [ ]"): after
		// the mark, where text that is typed makes it a mark that is
		// being typed (`typed_mark`).
		if bare_mark_line(doc.source, start, end) {
			return end, true
		}
		return
	}
	place := places[found]
	within := at.byte - place.text
	if within == 0 && found > 0 && places[found - 1].cell == at.cell {
		// At the start of a piece: the end of the piece before it.
		before := places[found - 1]
		return before.source + before.source_len, true
	}
	if within >= place.text_len {
		return place.source + place.source_len, true
	}
	return place.source + (place.whole ? 0 : within), true
}

// The range of the source of the character before an address of the
// text of a block: its bytes, or all that the source has for it (an
// entity, a run of spaces, a line break with the marks of the next
// line). False at the start of the text.
char_before :: proc(doc: ^Document, places: []Place, at: Address) -> (start, end: int, ok: bool) {
	texts := block_texts(block_at(doc, at.block))
	if at.cell >= len(texts) || at.byte <= 0 {
		return
	}
	bytes := texts[at.cell].bytes[:min(at.byte, len(texts[at.cell].bytes))]
	_, size := utf8.decode_last_rune(bytes)
	first := len(bytes) - size
	for place in places {
		if place.cell != at.cell || first < place.text || first >= place.text + place.text_len {
			continue
		}
		if place.whole {
			return place.source, place.source + place.source_len, place.source_len > 0
		}
		start = place.source + first - place.text
		return start, start + size, true
	}
	return
}

// The range of the source of a character that is the bytes `from` to
// `to` of the text of an address: from the start of its first code
// point to the end of its last one (a letter with a mark of its own, an
// emoji of some parts). False when the source has more between the two
// than the text has (a mark, an entity).
char_source :: proc(doc: ^Document, places: []Place, at: Address, from, to: int) -> (start, end: int, ok: bool) {
	texts := block_texts(block_at(doc, at.block))
	if at.cell >= len(texts) || from < 0 || to > len(texts[at.cell].bytes) || from >= to {
		return
	}
	_, size := utf8.decode_rune(texts[at.cell].bytes[from:to])
	at := at
	at.byte = from + size
	start, _ = char_before(doc, places, at) or_return
	at.byte = to
	_, end = char_before(doc, places, at) or_return
	return start, end, end - start == to - from
}

// The address in the text of a block that an offset of the source is at:
// in the text that is in the source there, or at the end of the text
// before it when the offset is in marks or between blocks.
address_in :: proc(places: []Place, block, offset: int) -> (at: Address) {
	at.block = block
	for place in places {
		if place.source > offset {
			break
		}
		within := offset - place.source
		at.cell = place.cell
		if place.whole {
			// Past its start is after it: a space that is typed into a
			// run of spaces is before the caret.
			at.byte = within > 0 ? place.text + place.text_len : place.text
		} else {
			at.byte = place.text + min(within, place.text_len)
		}
	}
	return
}

// `address_in` for a block of a document: an offset in an empty
// paragraph after the block, or after one, is the address of that
// paragraph (`empties.odin`), and one in the spaces at the end of its
// text is after some of them (`Address.spaces`).
address_for :: proc(doc: ^Document, places: []Place, block, offset: int) -> Address {
	if n := empty_at(doc, block, offset); n > 0 {
		if at, ok := empty_address(doc, block, n); ok {
			return at
		}
	}
	// An offset between the two pipes of a cell of a table with no
	// text: that cell, which has no piece of text in the map.
	if cell, ok := empty_cell_at(doc, block, offset); ok {
		return {block = block, cell = cell}
	}
	at := address_in(places, block, offset)
	// An offset in the spaces at the end of the text, or after them:
	// after as many of them as are before the offset.
	if b := block_at(doc, block); b.end_spaces > 0 && with_end_spaces(doc, at).spaces > 0 {
		if first, line_end, ok := end_spaces_at(doc, places, at); ok && offset > first && offset <= line_end {
			at.spaces = offset - first
		}
	}
	return at
}

// A source line of a table: its start, its end (before the line break)
// and the start of the next line. Each row of a table is one line: line
// 0 is the header row, line 1 the line of the alignments, and line r + 1
// row r (`row_line`). The line of a row is the one of its first edge
// (`Block.edges`), which the parser gives; the first line of the block
// can be before the header (a line of a quote with only its mark).
@(private)
table_line :: proc(doc: ^Document, block, line: int) -> (start, end, next: int, ok: bool) {
	b := block_at(doc, block)
	row := line == 0 ? 0 : max(line - 1, 0)
	if b.kind != .Table || b.columns <= 0 || line < 0 || row * b.columns >= len(b.edges) {
		return
	}
	source := doc.source
	start = line_start(source, min(block_start(doc, block) + int(edge_start(b.edges[row * b.columns])), len(source)))
	if line == 1 {
		// The line after the header.
		_, after := line_at(source, start)
		if after == start || after >= len(source) {
			return
		}
		start = after
	}
	end, next = line_at(source, start)
	return start, end, next, true
}

// The source line of a row of a table (`table_line`).
@(private)
row_line :: proc(doc: ^Document, block, row: int) -> (start, end, next: int, ok: bool) {
	return table_line(doc, block, row == 0 ? 0 : row + 1)
}

// Where the row of a line of a table starts: after the marks of quotes
// and the indent, and in the first line of the table (`first`) after the
// mark of the list item that it starts too.
@(private)
row_text_start :: proc(source: []u8, line, line_end: int, first: bool) -> int {
	at := line
	for at < line_end {
		switch {
		case source[at] == ' ' || source[at] == '\t' || source[at] == '>':
			at += 1
			continue
		case first && (source[at] == '-' || source[at] == '+' || source[at] == '*') && at + 1 < line_end && (source[at + 1] == ' ' || source[at + 1] == '\t'):
			at += 2
			continue
		case first && source[at] >= '0' && source[at] <= '9':
			digits := at
			for digits < line_end && source[digits] >= '0' && source[digits] <= '9' {
				digits += 1
			}
			if digits + 1 < line_end && (source[digits] == '.' || source[digits] == ')') && (source[digits + 1] == ' ' || source[digits + 1] == '\t') {
				at = digits + 2
				continue
			}
		}
		break
	}
	return at
}

// Where the header row of a table starts in its line (`row_text_start`),
// and after the mark of the task that the table starts ("[x]") with the
// spaces after it: the mark is no text of a cell.
@(private)
header_text_start :: proc(doc: ^Document, block, line, line_end: int) -> int {
	source := doc.source
	at := row_text_start(source, line, line_end, true)
	part, slot := locate(doc, block)
	if mark := doc.parts[part].blocks[slot].task_mark; mark != 0 {
		at = max(at, min(doc.parts[part].source + mark + 2, line_end))
		for at < line_end && (source[at] == ' ' || source[at] == '\t') {
			at += 1
		}
	}
	return at
}

// The range of the source of a cell of a table: what is between the
// pipes around it in the line of its row, as the parser splits the line
// (`Block.edges`). False for a cell that the line does not have (a row
// with fewer cells than the table has columns), but the cell after the
// last pipe of a line that has spaces after that pipe: the parser has no
// cell there, and the spaces are the place of a caret in it.
cell_source :: proc(doc: ^Document, block, cell: int) -> (start, end: int, ok: bool) {
	b := block_at(doc, block)
	if b.kind != .Table || b.columns <= 0 || cell < 0 || cell >= len(b.edges) {
		return
	}
	base := block_start(doc, block)
	if !edge_missing(b.edges[cell]) {
		return base + int(b.edges[cell][0]), base + int(b.edges[cell][1]), true
	}
	if cell % b.columns == 0 || edge_missing(b.edges[cell - 1]) {
		return
	}
	pipe := base + int(b.edges[cell - 1][1])
	if pipe >= len(doc.source) || doc.source[pipe] != '|' {
		return
	}
	end = pipe + 1
	for end < len(doc.source) && (doc.source[end] == ' ' || doc.source[end] == '\t') {
		end += 1
	}
	at_line_end := end >= len(doc.source) || doc.source[end] == '\n' || doc.source[end] == '\r'
	return pipe + 1, end, at_line_end && end > pipe + 1
}

// The cell of a table with no text whose source (`cell_source`) has an
// offset, as the parser splits the lines (`Block.edges`): the last row
// whose first cell starts at the offset or before it (a row whose line
// has no cell, as "|", is at the end of its line), then the cell of that
// row around the offset. Its source can have raw HTML with no text.
@(private = "file")
empty_cell_at :: proc(doc: ^Document, block, offset: int) -> (cell: int, ok: bool) {
	b := block_at(doc, block)
	if b.kind != .Table || b.columns <= 0 || len(b.edges) < b.columns {
		return
	}
	base := block_start(doc, block)
	low, high := 0, len(b.edges) / b.columns
	for low < high {
		middle := (low + high) / 2
		if base + int(edge_start(b.edges[middle * b.columns])) <= offset {
			low = middle + 1
		} else {
			high = middle
		}
	}
	if low == 0 {
		return
	}
	row := low - 1
	for column in 0 ..< b.columns {
		cell = row * b.columns + column
		if start, end, found := cell_source(doc, block, cell); found && start <= offset && offset <= end {
			return cell, len(b.cells[cell].bytes) == 0
		}
	}
	return
}

// `place_of` with a map that is made for the call.
source_of :: proc(doc: ^Document, at: Address) -> (offset: int, ok: bool) {
	// The rows around the cell in a table of many rows (`cell_map`).
	places, _ := cell_map(doc, at.block, at.cell)
	defer delete(places)
	return place_of(doc, places[:], at)
}

// `address_in` for the block that has the offset. The document has a
// block.
address_of :: proc(doc: ^Document, offset: int) -> Address {
	block := block_at_offset(doc, offset)
	// The rows around the offset in a table of many rows, which the map
	// of all of the block is the same as there.
	places, _ := caret_map(doc, block, offset)
	defer delete(places)
	return address_for(doc, places[:], block, offset)
}
