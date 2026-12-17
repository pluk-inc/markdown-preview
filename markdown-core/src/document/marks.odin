package document

// The marks of the source of a piece of a document: for a view that
// shows the source with the looks of its Markdown. Nothing of this is
// kept in the document: it is one parse of the piece that a block is in
// (a block of no list and no quote, or all of a list or a quote), with a
// note of each mark.
Piece_Marks :: struct {
	first, last: int, // the blocks of the piece: `first` up to `last`, not with it
	start, end:  int, // the piece in the source
	// The marks of the styles of the texts, and the marks of lines (the
	// "#" of a heading), as offsets of the source.
	pairs:       [dynamic]Pair,
	// The lines of the texts of the headings and the paragraphs: between
	// `line` and `start` are the marks of the line (of a quote, of a
	// list item).
	lines:       [dynamic]Text_Line,
	images:      [dynamic]Image_Source,
	// The ranges of raw HTML (`Parser.html_ranges`), in their order.
	html:        [dynamic][2]int,
}

piece_marks_destroy :: proc(marks: ^Piece_Marks) {
	delete(marks.pairs)
	delete(marks.lines)
	delete(marks.html)
	image_sources_delete(&marks.images)
	marks^ = {}
}

// The ranges of raw HTML of a document with no block, as offsets of
// the source: the page hides that HTML (comments, "<script>"), and the
// source shows it. One parse of all of the source.
html_of_blockless :: proc(doc: ^Document, html: ^[dynamic][2]int) {
	// (The document of the parse owns its text: a copy.)
	text := make([]u8, len(doc.source))
	copy(text, doc.source)
	fresh := parse_piece(text, 0, len(text), doc.line_breaks, at_start = true, note_all = true, html_ranges = html)
	destroy(&fresh)
}

// The marks of the piece that a block is in. When the parse of the piece
// does not give the blocks that the document has (the limit of the
// parser for the uses of definitions, see `block_parse`), there are no
// marks: the blocks of the document are right, and a parse of all of the
// source for the looks of one piece is too much work.
piece_marks :: proc(doc: ^Document, block: int) -> (marks: Piece_Marks) {
	first, last, start, end := piece_range(doc, block, block + 1)
	marks.first, marks.last, marks.start, marks.end = first, last, start, end
	// (The document of the parse owns the text.)
	text, _, _, _, _, lead := piece_text(doc, doc.source[start:end], start, end)
	base := start - lead
	had := piece_notes(doc, start, end)
	fresh := parse_piece(text[:], 0, len(doc.source), doc.line_breaks, pairs = &marks.pairs, at_start = base == 0, piece = &had, after_note = after_note(block_at(doc, first)), images = &marks.images, lines = &marks.lines, note_all = true, html_ranges = &marks.html)
	defer destroy(&fresh)
	// (A parse that the limit cut only for some uses of definitions,
	// `defs_cut`, is kept: its other marks are right, and a piece with
	// some links that have no look is better than one with no looks.)
	if fresh.count < last - first {
		clear(&marks.pairs)
		clear(&marks.lines)
		clear(&marks.html)
		image_sources_delete(&marks.images)
		return
	}
	for &pair in marks.pairs {
		move_pair(&pair, base)
	}
	for &image in marks.images {
		move_image(&image, base)
	}
	for &line in marks.lines {
		move_line(&line, base)
	}
	for &range in marks.html {
		range += base
	}
	return
}
