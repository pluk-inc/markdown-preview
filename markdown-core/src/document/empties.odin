package document


// Empty paragraphs. Markdown has no paragraph with no text: lines with
// nothing in them only end a block. For an editor, the line that Return
// makes after a paragraph is a paragraph all the same: the caret is in
// it, and the first character that is typed there starts its text. So a
// document says for each block how many such lines come after it
// (`Shape.empties`), and each is a place of the text of that block: an
// address at the end of the last text of the block, with the number of
// the line in a field of its own (`Address.empty`; `empty_address`,
// `empty_of`, `empty_offset`).
//
// Which lines: each line with nothing in it right after the lines of a
// block, as an editor of the lines of the source shows them: one line
// of the page for each, also the one before the next block. The line
// break that ends the source is the end of its last line, no line of
// its own. Text typed in such a line goes in that line of the source:
// right under a paragraph it is a line of that paragraph, as in an
// editor of lines.
//
// Not after each block. A rule has no text, so it has no address for
// them. And the empty lines must come right after the lines of the
// block, as the parser says where they end (`Block.lines`): ones after
// raw HTML or after a definition of a link are not counted, and ones in
// code with no end mark are lines of the code.

// The start of the line break that ends at an offset, or the offset.
break_before :: proc(source: []u8, at: int) -> int {
	at := at
	if at > 0 && source[at - 1] == '\n' {
		at -= 1
		if at > 0 && source[at - 1] == '\r' {
			at -= 1
		}
	} else if at > 0 && source[at - 1] == '\r' {
		at -= 1
	}
	return at
}

// The start of the line that an offset is in.
line_start :: proc(source: []u8, at: int) -> int {
	at := at
	for at > 0 && source[at - 1] != '\n' && source[at - 1] != '\r' {
		at -= 1
	}
	return at
}

// The line that starts at an offset: where its text ends, and where the
// next line starts (the same at the end of the source).
line_at :: proc(source: []u8, at: int) -> (end, next: int) {
	end = at
	for end < len(source) && source[end] != '\n' && source[end] != '\r' {
		end += 1
	}
	next = end
	if next < len(source) {
		next += next + 1 < len(source) && source[next] == '\r' && source[next + 1] == '\n' ? 2 : 1
	}
	return
}

// True for a line with nothing but spaces in it.
@(private)
blank :: proc(line: []u8) -> bool {
	for ch in line {
		if ch != ' ' && ch != '\t' {
			return false
		}
	}
	return true
}

// The empty lines right after the lines of a block: where the first
// one starts (where the lines of the block end), and how many there
// are. No lines for a block that has no empty paragraphs; `first` is
// then where its lines end all the same.
@(private)
empty_lines :: proc(source: []u8, b: ^Block, start, next: int) -> (first, count: int) {
	// Not past the end of the text: a piece of a source is parsed with
	// the definitions of footnotes of the rest of the source after it,
	// and those make blocks. The lines of the last block of the piece
	// can then reach the line break that stands between the two.
	first = min(start + int(b.lines), next, len(source))
	if !takes_empties(b) {
		return
	}
	at := first
	for at < len(source) {
		// Only the white space at the start of the line is read: a line
		// with text is not read to its end.
		white_end := at
		for white_end < len(source) && (source[white_end] == ' ' || source[white_end] == '\t') {
			white_end += 1
		}
		if white_end < len(source) && source[white_end] != '\n' && source[white_end] != '\r' {
			break
		}
		_, after := line_at(source, white_end)
		count += 1
		if after == white_end {
			// Spaces at the end of the source, with no line break.
			break
		}
		at = after
	}
	return
}

// True for a block that can have empty paragraphs after it: not a rule,
// which has no text.
@(private)
takes_empties :: proc(b: ^Block) -> bool {
	return b.kind != .Rule
}

// Gives each block of a document that was parsed its number of empty
// paragraphs. The blocks have their offsets from the start of the
// source still. `end`: where the text of the last block ends.
@(private)
count_empties :: proc(doc: ^Document, end: int) {
	before: ^Block
	for part in doc.parts {
		for &b in part_blocks(part) {
			if before != nil {
				lines, count := empty_lines(doc.source[:end], before, before.source, b.source)
				before.empties = u16(min(count, int(max(u16))))
				before.end_spaces = end_spaces_of(doc.source[:end], before, before.source, lines)
			}
			before = &b
		}
	}
	if before != nil {
		lines, count := empty_lines(doc.source[:end], before, before.source, end)
		before.empties = u16(min(count, int(max(u16))))
		before.end_spaces = end_spaces_of(doc.source[:end], before, before.source, lines)
	}
}

// How many spaces and tabs the line where the text of a paragraph or a
// heading ends has at its end (`Block.end_spaces`), with `lines` where
// the lines of the block end (`Block.lines`) and `first` where they
// start. That is the last line of the block that has text after its
// marks: not a line of a quote with only its ">" in it, and not the
// line under a heading that the line makes ("---"). None for a text
// with nothing in it (an item of a list with no text yet).
@(private)
end_spaces_of :: proc(source: []u8, b: ^Block, first, lines: int) -> u16 {
	count, _ := end_spaces_line(source, b, first, lines)
	return count
}

// `end_spaces_of`, with the end of the line that it counts: that line
// can be after the line where the text ends, when the marks that close
// the text are on a later line ("[ab](\n/u\n) ").
@(private)
end_spaces_line :: proc(source: []u8, b: ^Block, first, lines: int) -> (spaces: u16, line_end: int) {
	if (b.kind != .Paragraph && b.kind != .Heading) || len(b.text.bytes) == 0 {
		return
	}
	end := break_before(source, lines)
	for {
		// From the end of the line back, and no further than its text:
		// the white space at the end, for a heading the marks of a line
		// under it, then the marks of quotes with their white space.
		// What stops that is text of the line, or its start; a line is
		// not read back to its start for the answer.
		count := 0
		for end - count > 0 && (source[end - count - 1] == ' ' || source[end - count - 1] == '\t') {
			count += 1
		}
		at := end - count
		under := false
		if b.kind == .Heading {
			for at > 0 && (source[at - 1] == '=' || source[at - 1] == '-') {
				at -= 1
				under = true
			}
		}
		for at > 0 && (source[at - 1] == ' ' || source[at - 1] == '\t' || source[at - 1] == '>') {
			at -= 1
		}
		spaces = u16(min(count, int(max(u16))))
		if at > 0 && source[at - 1] != '\n' && source[at - 1] != '\r' {
			return spaces, end
		}
		// The line has marks only, and `at` is its start: the text of
		// the block ends on a line before it.
		if at > first {
			end = break_before(source, at)
			continue
		}
		return under ? spaces : 0, end
	}
}

// Where the lines of a block of a document end, which is where its first
// empty line starts (`empty_lines`, with no read of those lines).
@(private)
block_lines_end :: proc(doc: ^Document, block: int) -> int {
	_, next := block_source(doc, block)
	return min(block_start(doc, block) + int(block_at(doc, block).lines), next, len(doc.source))
}

// The offset of the source where an empty paragraph of a block starts:
// `n` from 1. The block has that many.
empty_offset :: proc(doc: ^Document, block, n: int) -> int {
	at := block_lines_end(doc, block)
	for _ in 1 ..< n {
		_, at = line_at(doc.source, at)
	}
	return at
}

// The line of the source that an empty paragraph of a block is, with
// its line break. With it out, the source has one empty paragraph less
// after the block.
empty_range :: proc(doc: ^Document, block, n: int) -> (start, end: int) {
	start = empty_offset(doc, block, n)
	_, end = line_at(doc.source, start)
	return
}

// The empty paragraph of a block that an offset of the source is in or
// after: its number from 1, or 0 for an offset before the first one.
empty_at :: proc(doc: ^Document, block, offset: int) -> int {
	empties := int(block_at(doc, block).empties)
	if empties == 0 {
		return 0
	}
	first := block_lines_end(doc, block)
	if offset < first {
		return 0
	}
	return min(count_lines(doc.source, first, offset) + 1, empties)
}

// How many line breaks at `after`, the end of the lines of a block,
// make an empty line after it: one, and two where the source ends there
// with no line break (the line break at the end of a source is no line
// of its own).
@(private)
empty_line_breaks :: proc(source: []u8, after: int) -> int {
	if after < len(source) || break_before(source, len(source)) < len(source) {
		return 1
	}
	return 2
}

// The address of an empty paragraph of a block (`Address.empty`); with
// 0, the end of its last text. False for a block with no text (a rule).
empty_address :: proc(doc: ^Document, block, n: int) -> (at: Address, ok: bool) {
	texts := block_texts(block_at(doc, block))
	if len(texts) == 0 {
		return
	}
	return {block = block, cell = len(texts) - 1, byte = len(texts[len(texts) - 1].bytes), empty = n}, true
}

// Which empty paragraph of its block an address is: its number from 1,
// or 0 for an address in the text. Not more than the block has.
empty_of :: proc(doc: ^Document, at: Address) -> int {
	return clamp(at.empty, 0, int(block_at(doc, at.block).empties))
}

// How many of the spaces at the end of the text of its block are
// before an address (`Address.spaces`). Not more than the block has.
spaces_of :: proc(doc: ^Document, at: Address) -> int {
	b := block_at(doc, at.block)
	texts := block_texts(b)
	if at.empty > 0 || at.spaces <= 0 || at.cell != len(texts) - 1 || at.byte != len(texts[at.cell].bytes) {
		return 0
	}
	return min(at.spaces, int(b.end_spaces))
}
