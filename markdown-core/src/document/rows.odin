package document

import "core:bytes"

// The rows of a table one at a time.
//
// Each row of a table is one line of the source, and the cells of a row
// are of that line only: the parse of the header, the line of the
// alignments, and some lines of rows is a table with the cells of those
// rows. So an edit in a row (`prepare_rows`) and the map of the caret in
// a cell (`caret_map`) parse that row, not each row of the table: 2.5 MB
// for a table of 20,000 rows, for each key.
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
parse_rows :: proc(head, rows: []u8, items, full_size: int, line_breaks: bool, reveal: Maybe(int), places: ^[dynamic]Place = nil, pairs: ^[dynamic]Pair = nil) -> Document {
	text := make([dynamic]u8, 0, len(head) + len(rows) + 1)
	append(&text, ..head)
	append(&text, ..rows)
	append(&text, '\n')
	return parse_piece(text[:], items, full_size, line_breaks, places, 0, pairs = pairs, reveal = reveal)
}

// What a map of a block has (`caret_map`): the cells from `first_cell` to
// `end_cell`, and the bytes of the source from `start` to `end`. All of
// the block for a map of all of it.
Map_Cover :: struct {
	first_cell, end_cell: int,
	start, end:           int,
}

MAP_ALL :: Map_Cover{0, max(int), 0, max(int)}

// True when a map has the places of a cell.
map_has_cell :: proc(cover: Map_Cover, cell: int) -> bool {
	return cell >= cover.first_cell && cell < cover.end_cell
}

// True when a map gives an offset of the source the address that a map
// of all of the block gives it.
map_has_offset :: proc(cover: Map_Cover, offset: int) -> bool {
	return offset >= cover.start && offset <= cover.end
}

// `block_map` for the place of the caret at an offset of the source: of
// the row of a table that has the offset, when the rows of the table can
// be read one at a time and their map has the offset; of all of the
// block when not.
caret_map :: proc(doc: ^Document, block, offset: int, pairs: ^[dynamic]Pair = nil) -> (places: [dynamic]Place, cover: Map_Cover) {
	if start, body, ok := table_lines(doc, block); ok {
		row, line, end, has := row_of_offset(doc, block, body, offset)
		// In the header: the map of the first row has the header too, and
		// a table of many rows is not all mapped for a caret there.
		if !has && offset >= start && offset < body {
			b := block_at(doc, block)
			row, line, has = 1, body, len(b.cells) / b.columns > 1
			end, _ = line_at(doc.source, body)
		}
		if has {
			had := pairs != nil ? len(pairs) : 0
			if places, cover, ok = row_map(doc, block, start, body, row, line, end, pairs); ok {
				if map_has_offset(cover, offset) {
					return
				}
				// The offset is before the first place of the rows (their
				// cells are empty): its place is in a row above.
				delete(places)
				if pairs != nil {
					resize(pairs, had)
				}
			}
		}
	}
	return block_map(doc, block, pairs), MAP_ALL
}

// `caret_map` for a cell of a block, as an address names it.
cell_map :: proc(doc: ^Document, block, cell: int, pairs: ^[dynamic]Pair = nil) -> (places: [dynamic]Place, cover: Map_Cover) {
	if columns := block_at(doc, block).columns; columns > 0 {
		if line, _, _, has := row_line(doc, block, cell / columns); has {
			return caret_map(doc, block, line, pairs)
		}
	}
	return block_map(doc, block, pairs), MAP_ALL
}

// The places of the cells of one row of a table, whose line is from
// `line` to `end`, and of the row before it (the header for the first
// row): an offset between two cells, as the bar at the start of a line,
// is the end of the cell before it, which can be in the row before. From
// a parse of the header, the line of the alignments, and the lines of
// the two rows. False when a line is not read the same alone
// (`plain_rows`), or the parse does not give the cells that the rows
// have. The cover has the offsets from the first place on.
@(private)
row_map :: proc(doc: ^Document, block, start, body, row, line, end: int, pairs: ^[dynamic]Pair) -> (places: [dynamic]Place, cover: Map_Cover, ok: bool) {
	// The first line that is parsed after the line of the alignments: of
	// the row before, or of the row.
	first := row > 1 ? line_start(doc.source, line - 1) : line
	if !plain_rows(doc.source[first:end]) {
		return
	}
	b := block_at(doc, block)
	columns := b.columns
	// The first row that is parsed after the header.
	first_row := row > 1 ? row - 1 : row
	// An offset of the text of the parse: in the header, or in the rows.
	head := body - start
	reveal: Maybe(int)
	if r, has := doc.reveal.?; has && ((r >= first && r <= end) || (row == 1 && r >= start && r < body)) {
		reveal = r < body ? r - start : r - first + head
	}
	own: [dynamic]Pair
	defer delete(own)
	fresh := parse_rows(doc.source[start:body], doc.source[first:end], 0, len(doc.source), doc.line_breaks, reveal, &places, pairs != nil ? &own : nil)
	defer destroy(&fresh)
	// The cells of the parse are the ones of the table: of the rows, and
	// of the header for the first row.
	ok = fresh.count == 1
	if ok {
		t := block_at(&fresh, 0)
		want := b.cells[(row == 1 ? 0 : first_row) * columns:(row + 1) * columns]
		ok = t.kind == .Table && t.columns == columns && len(t.cells) == len(want) + (row == 1 ? 0 : columns)
		if ok {
			got := t.cells[len(t.cells) - len(want):]
			same, _ := same_rows(got, want, columns, nil, nil)
			ok = same == len(want) / columns
		}
	}
	if !ok {
		delete(places)
		return nil, {}, false
	}
	place_escapes(&places, fresh.source)
	place_made(places[:], fresh.source, 0)
	// The places of the rows, as places of the table and of the source:
	// of the header only for the first row.
	kept := 0
	for place in places {
		if place.cell >= columns || row == 1 {
			moved := place
			moved.cell += place.cell >= columns ? (first_row - 1) * columns : 0
			moved.source += place.source < head ? start : first - head
			places[kept] = moved
			kept += 1
		}
	}
	resize(&places, kept)
	if kept == 0 {
		// Empty cells only: no place says where the rows are.
		delete(places)
		return nil, {}, false
	}
	if pairs != nil {
		// Each pair is in the header or in one row.
		for pair in own {
			if pair.open < head && row > 1 {
				continue
			}
			moved := pair
			move_pair(&moved, pair.open < head ? start : first - head)
			append(pairs, moved)
		}
	}
	// With the header, from the start of the table: the map of all of it
	// has no place before the first text of the header either.
	from := row == 1 ? start : places[0].source
	first_cell := row == 1 ? 0 : first_row * columns
	return places, {first_cell, (row + 1) * columns, from, end}, true
}
