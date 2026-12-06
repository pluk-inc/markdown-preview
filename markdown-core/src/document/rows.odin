package document

import "core:bytes"

// The rows of a table one at a time.
//
// Each row of a table is one line of the source, and the cells of a row
// are of that line only: the parse of the header, the line of the
// alignments, and some lines of rows is a table with the cells of those
// rows. So an edit in a row (`prepare_rows`) parses that row, not each
// row of the table: 2.5 MB for a table of 20,000 rows, for each key.
//
// Only where a line of a row is read the same alone: the table is in no
// list and no quote (each line would start with their marks) and in no
// HTML that a tag before it opened (`Block.inside`), and the
// lines start with a bar (a line with none can end the table, or be a
// part of another block) and have no bracket (a link of a definition, or
// a footnote, of the rest of the document) and no "<" (raw HTML can
// reach past its line). Each other table is parsed as one block.

// Where a table starts in the source, and where the line of the first row
// of its body starts, for a table whose rows can be read one at a time.
@(private)
table_lines :: proc(doc: ^Document, block: int) -> (start, body: int, ok: bool) {
	b := block_at(doc, block)
	// Not in a list or a quote, and not after HTML that says what its
	// lines are (`Block.inside`): a parse of its lines does not know it.
	if b.kind != .Table || b.columns == 0 || b.quote_depth > 0 || b.list_depth > 0 || b.pictured || b.inside {
		return
	}
	start = block_start(doc, block)
	if start >= len(doc.source) || doc.source[start] != '|' {
		return
	}
	header_end, aligns := line_at(doc.source, start)
	aligns_end, rows := line_at(doc.source, aligns)
	return start, rows, aligns > header_end && rows > aligns_end
}

// The row of a table whose line has an offset of the source (1 for the
// first row of its body), and where that line starts and ends. False for
// an offset before the body or after its last row. `body` is of
// `table_lines`.
@(private)
row_of_offset :: proc(doc: ^Document, block, body, offset: int) -> (row, line, end: int, ok: bool) {
	if offset < body || offset > len(doc.source) {
		return
	}
	line = line_start(doc.source, offset)
	end, _ = line_at(doc.source, line)
	row = 1 + count_lines(doc.source, body, line)
	b := block_at(doc, block)
	return row, line, end, row < len(b.cells) / b.columns
}

// True for lines of rows that are read the same alone: each starts with
// a bar, and none has a bracket, a "<", or a carriage return.
@(private)
plain_rows :: proc(lines: []u8) -> bool {
	if len(lines) == 0 || bytes.index_byte(lines, '[') >= 0 || bytes.index_byte(lines, '<') >= 0 || bytes.index_byte(lines, '\r') >= 0 {
		return false
	}
	rest := lines
	for line in bytes.split_iterator(&rest, {'\n'}) {
		if len(line) == 0 || line[0] != '|' {
			return false
		}
	}
	return true
}

// The parse of the header and the line of the alignments of a table
// (`head`) and of lines of its rows (`rows`) alone: a table with the
// cells of those rows. `reveal` is an offset in the two, one after the
// other. The parsed document owns its text, which is its source.
@(private)
parse_rows :: proc(head, rows: []u8, items, full_size: int, reveal: Maybe(int), places: ^[dynamic]Place = nil, pairs: ^[dynamic]Pair = nil) -> Document {
	text := make([dynamic]u8, 0, len(head) + len(rows) + 1)
	append(&text, ..head)
	append(&text, ..rows)
	append(&text, '\n')
	return parse_piece(text[:], items, full_size, places, 0, pairs = pairs, reveal = reveal)
}
