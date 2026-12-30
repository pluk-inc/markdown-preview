package document

import "../base"
import "../extension"
import "base:runtime"
import "core:fmt"
import "core:bytes"
import "core:c"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:unicode/utf8"

// A short source can ask for rows x columns cells without the text for
// them, because a row with fewer cells than the header gets empty ones. A
// table keeps at most this many cells plus one for each byte of the source.
MIN_TABLE_CELLS :: 50_000

@(private)
List :: struct {
	ordered: bool,
	next:    int,
	done:    bool, // the open item is a checked task
	item:    int, // the number of the open item
}

// An alert ("> [!NOTE] Title") until its title opens: the parser copy
// gives the line of its tag as its first block (a header of level 0),
// and that block is its title, with the tag as the mark of its line.
@(private)
Alert_Open :: struct {
	kind:  Alert_Kind,
	fold:  Fold,
	type:  string, // as written, in the source
	waits: bool,
}

// A container that is open in the parse (`Shape.nest`), and how many
// blocks the document had when it opened: the first block after that
// opens it (`Shape.opens`), and the last one closes it (`Shape.closes`).
// A block of raw HTML whose text does not show is no block of it
// (`add_block`).
@(private)
Nest_Open :: struct {
	kind:    Nest_Kind,
	start:   int,
	ordered: bool, // an item of a numbered list
	fresh:   bool, // a list that has no block yet
}

@(private)
Parser :: struct {
	ctx:          runtime.Context,
	doc:          ^Document,
	max_cells:    int,
	// The block that takes text now. `cur` is nil between blocks.
	block:        Block,
	// The text of that block until the block is done, and where text
	// goes now: there or to the cell of a table.
	text:         Builder,
	cur:          ^Builder,
	in_code:      bool,
	in_html:      bool,
	// Raw HTML (`html_parse.odin`).
	html:         Html_State,
	// Inline state.
	bold:         int,
	italic:       int,
	code:         int,
	// An image is one object of the text (`OBJECT`). While the parser is
	// in its alternative text: how many images are open in it (an image
	// can have one in its text), its number in the links of the
	// document, the text of the block that it is in and the block that
	// had its places noted (nothing of the alternative text is text of
	// the block: it goes to `alt`), and the range of the image in what
	// is parsed.
	object:         int,
	image_link:     int,
	image_cur:      ^Builder,
	object_block:   int,
	object_element: [2]int,
	object_noted:   bool, // its parts are noted in `images`
	alt:            Builder,
	// A formula of math is such an object too, with its LaTeX in `alt`
	// while the parser is in it. With the caret at the formula it is
	// its source as text, in the style of code (`Document.reveal`).
	math:           enum u8 {
		None,
		Object,
		Source,
	},
	strike:       int,
	link:         int, // index + 1 in doc.links
	note:         int, // the number of the footnote whose number is appended now; 0 for none
	// The footnotes that the parser gave so far, and for a piece of a
	// document the ones that the piece had (`Piece_Notes`).
	found:        ^Found_Notes,
	piece:        ^Piece_Notes,
	// For a parse of all of a source: the number of each definition
	// that had a reference (0 for none yet), and the last number that
	// was given.
	numbers:      [dynamic]int,
	last_number:  int,
	// How many blocks the document had when the last definition ended,
	// and in how many lists: a definition right after it is the next
	// item of the same run of definitions.
	note_closed:  int,
	note_closed_depth: int,
	// Containers. The containers of raw HTML that are open are in
	// `nest` only (`HTML_BITS`): they have no marks of the source.
	quote:        int,
	lists:        [dynamic]List,
	// The quotes and the levels of lists that are open, from the outer
	// one in. A level of a list is one container for each item of it.
	nest:         [dynamic]Nest_Open,
	// The alert that opened last, until its first block, its title.
	alert:        Alert_Open,
	item_marker:  Marker, // marker of the list item that has no block yet
	item_number:  int,
	item_mark:    int, // a task: the byte offset of its mark in the source; 0 for no task
	// The start of the source line of the block that comes next: of the
	// first thing that started after the last block, so a block that is
	// the first one of a list item or a quote starts at the line of
	// their mark. `at_known` is false when nothing started yet. A list,
	// an item, or a quote that ends with no block in it takes its start
	// with it (`at_depth`: how many of these were open around the thing
	// that started), so the start of an item stays when an empty quote
	// in it ends.
	at:           int,
	// Where the lines of the leaf block that comes next end: the start
	// of the source line after its last one (`Block.lines`). Not known
	// for a block that the parser has no leaf block for (a list item
	// with no text): its lines are the line of its mark.
	at_end:       int,
	at_end_known: bool,
	at_known:     bool,
	at_depth:     int,
	open:         int, // the lists, items, and quotes that are open
	item_count:   int, // list items so far
	item_blocks:  int, // blocks of the open item so far
	list_start:   bool, // the next item is the first of a top-level list
	// For `block_map`: where the text of one block is in the source. Nil
	// for a parse that makes a document only.
	places:       ^[dynamic]Place,
	places_block: int, // the number of that block in what is parsed
	// The marks and the lines of each block are noted, not only the
	// ones of `places_block` (`piece_marks`). Never with `places`.
	note_all:     bool,
	// And where the marks of its styles are (`Pair`), with the ones that
	// have no end yet, and the mark that the parser is at: its range,
	// and how much of it the spans so far took.
	pairs:        ^[dynamic]Pair,
	// The lines of the text of the block that `block_lines` asks for.
	lines:        ^[dynamic]Text_Line,
	// And where the parts of the source of each of its images are
	// (`Image_Source`). Nil for a parse that does not ask.
	images:       ^[dynamic]Image_Source,
	// And the ranges of its raw HTML: the lines of a block of it, and
	// each tag in a text. Nil for a parse that does not ask.
	html_ranges:  ^[dynamic][2]int,
	html_shown:   bool,
	pairs_open:   [dynamic]int,
	mark:         [2]int,
	mark_at:      int,
	// The element of that mark, and the offset whose marks show as text
	// (`Document.reveal`), in what is parsed.
	element:      [2]int,
	reveal:       Maybe(int),
	marking:      bool, // the text that comes is such a mark
	// The first line of the text of the block that comes has not come
	// yet (`on_line_offset`); and that line, for a paragraph of a list
	// item that is opened when its text comes (`text_open`): the start
	// of the line and of its text.
	first_line:   bool,
	line_waits:   bool,
	line:         [2]int,
	bytes:        []u8, // what is parsed
	notes_open:   int, // how many definitions of footnotes are open, one in the other
	after_nul:    bool, // the text before was the character for a NUL byte
	// Table.
	table:        Block,
	in_table:     bool,
	cell:         Builder,
	// The cells and the alignments of the table so far.
	cells:        [dynamic]Text,
	edges:        [dynamic]Cell_Edge,
	edge:         Cell_Edge, // of the cell that is parsed
	aligns:       [dynamic]base.Align,
	row_cells:    int,
	skip_row:     bool,
}

// Parses a Markdown source. The caller owns the result (`destroy`).
parse :: proc(source: string) -> Document {
	return parse_owned(slice.clone(transmute([]u8)source))
}

// Parses a Markdown source that the document keeps: memory of the
// allocator of the context, which goes with the document.
parse_owned :: proc(bytes: []u8, reveal: Maybe(int) = nil, line_breaks := false, release := false) -> (doc: Document) {
	doc = parse_piece(bytes, 0, len(bytes), line_breaks, reveal = reveal, at_start = true, whole = true)
	doc.release = release
	if release {
		release_shape(&doc)
	}
	return
}

// Parses a piece of the source of a document that starts where a block
// starts that is in no list and no quote. The offsets of its blocks count
// from the start of the piece. `items` is the number of list items of
// the document so far, and `full_size` the size of all of its source.
// `line_breaks`: the rule of the document for soft breaks
// (`Document.line_breaks`), which each parse of a piece of it takes.
// `end`: see `count_empties`; with none, the piece is all of a source.
// `at_start`: the piece starts at the start of the source, where the
// bytes of `hidden_start` (front matter) are no Markdown: the parser
// reads them as blank lines. `after_note`:
// the piece starts at the definition of a footnote that is right after
// another one, so it is the next one of that run.
@(private)
parse_piece :: proc(bytes: []u8, items, full_size: int, line_breaks: bool, places: ^[dynamic]Place = nil, places_block := 0, end := -1, pairs: ^[dynamic]Pair = nil, reveal: Maybe(int) = nil, at_start := false, whole := false, piece: ^Piece_Notes = nil, found: ^Found_Notes = nil, after_note := false, images: ^[dynamic]Image_Source = nil, lines: ^[dynamic]Text_Line = nil, note_all := false, html_ranges: ^[dynamic][2]int = nil, html_shown := false) -> Document {
	kept := bytes
	masked: []u8
	hidden: int
	unclosed: bool
	if at_start {
		masked, hidden, unclosed = masked_start(bytes)
	}
	// The footnotes that the parser gives: for a parse of all of the
	// source the document keeps them (`found_keep`); for a piece the
	// caller looks at them (`found`, `piece_same`).
	own: Found_Notes
	found := found
	if found == nil {
		found = &own
	}
	defer found_destroy(&own)
	defer delete(masked)
	bytes := masked != nil ? masked : bytes
	source := string(bytes)
	doc: Document
	doc.line_breaks = line_breaks
	p := Parser {
		ctx          = context,
		doc          = &doc,
		max_cells    = MIN_TABLE_CELLS + full_size,
		item_count   = items,
		places       = places,
		places_block = places_block,
		note_all     = note_all,
		pairs        = pairs,
		lines        = lines,
		images       = images,
		html_ranges  = html_ranges,
		html_shown   = html_shown,
		reveal       = reveal,
		bytes        = bytes,
		found        = found,
		piece        = piece,
		note_closed  = after_note ? 0 : -1,
	}
	defer delete(p.numbers)
	md := Md_Parser {
		flags       = MD_FLAGS,
		enter_block = enter_block,
		leave_block = leave_block,
		enter_span  = enter_span,
		leave_span  = leave_span,
		text        = on_text,
		block_offset = on_block_offset,
		ref_def     = on_ref_def,
		ref_def_use = on_ref_def_use,
		// Also for a parse that notes places: the place of an image is
		// the range of its element.
		mark_offset = pairs != nil || reveal != nil || places != nil ? on_mark_offset : nil,
		line_offset = pairs != nil || reveal != nil || lines != nil ? on_line_offset : nil,
		footnote_known = piece != nil ? on_footnote_known : nil,
	}
	// md4c takes a 32-bit size; a larger source is cut there.
	size := c.uint(min(len(source), int(max(c.int))))
	md_parse(raw_data(source), size, &md, &p)
	// A container of raw HTML with no end tag ends with the document.
	html_containers_end(&p)
	close_text(&p)
	delete(p.lists)
	delete(p.nest)
	delete(p.pairs_open)
	html_state_destroy(&p.html)
	builder_destroy(&p.text)
	builder_destroy(&p.cell)
	builder_destroy(&p.alt)
	delete(p.cells)
	delete(p.edges)
	delete(p.aligns)
	doc.source = kept
	// The document keeps the footnotes of a parse of all of its source.
	if whole {
		found_keep(&doc, found)
	}
	doc.hidden, doc.unclosed = hidden, unclosed
	doc.items = p.item_count
	doc.links_parsed = len(doc.links)
	for &def in doc.defs {
		def_name(&def, bytes[def.start:def.end])
		doc.def_longest = max(doc.def_longest, def.end - def.start)
		// The mark of a quote at the start of a later line.
		for at := def.start; at < def.end; at += 1 {
			if source[at] != '\n' && source[at] != '\r' {
				continue
			}
			for at + 1 < def.end && (source[at + 1] == ' ' || source[at + 1] == '\t') {
				at += 1
			}
			doc.defs_marked ||= at + 1 < def.end && source[at + 1] == '>'
		}
	}
	when ODIN_DEBUG {
		// The blocks are in the order of the source, each with lines of
		// its own.
		last := -1
		for part in doc.parts {
			for &b in part_blocks(part) {
				assert(b.source > last && b.source < max(len(source), 1), "a block starts before the block before it ends")
				last = b.source
			}
		}
	}
	// The text of the piece can end before the end of what is parsed
	// (definitions of links after it), where a block of the document
	// starts.
	if places == nil {
		count_empties(&doc, end < 0 ? len(bytes) : end)
	}
	// The parser gave offsets from the start of the source.
	anchor(&doc, 0, len(doc.parts) - 1)
	return doc
}


@(private)
current_style :: proc(p: ^Parser) -> Inline_Set {
	style: Inline_Set
	if p.bold > 0 {style += {.Bold}}
	if p.italic > 0 {style += {.Italic}}
	if p.code > 0 {style += {.Code}}
	if p.strike > 0 {style += {.Strike}}
	if p.note > 0 {style += {.Note}}
	if p.link > 0 {style += {.Link}}
	return style + p.html.style
}

@(private)
append_text :: proc(p: ^Parser, s: string, source := -1, source_len := 0, line_break := false, whole := false, nul := false, image: u32 = 0) {
	t := p.cur
	if t == nil || len(s) == 0 {
		return
	}
	start := len(t.bytes)
	append(&t.bytes, s)
	if p.places != nil && p.doc.count == p.places_block {
		cell := p.in_table && p.cur == &p.cell ? len(p.cells) : 0
		append(p.places, Place{cell, start, len(s), source, source_len, whole || source < 0 || source_len != len(s), source < 0, line_break, nul})
	}
	// A mark that shows has no style of the text around it.
	style := p.marking ? Inline_Set{.Mark} : current_style(p)
	// Of the number of a footnote, that number.
	link := p.marking ? 0 : p.note > 0 ? p.note : p.link
	// Not for the number of a footnote: two references next to each
	// other are two numbers, also of the same footnote. And not for the
	// first text of an image, which starts the span that has the image.
	split := p.html.split
	p.html.split = false
	if n := len(t.spans); n > 0 && p.note == 0 && image == 0 && !split && t.spans[n - 1].style == style && t.spans[n - 1].link == link && !is_object(t.spans[n - 1]) {
		t.spans[n - 1].end = len(t.bytes)
		return
	}
	append(&t.spans, Span{start = start, end = len(t.bytes), style = style, image = image, link = link})
}

@(private)
append_rune :: proc(p: ^Parser, r: rune, source := -1, source_len := 0, whole := false, nul := false) {
	bytes, n := utf8.encode_rune(r)
	append_text(p, string(bytes[:n]), source, source_len, whole = whole, nul = nul)
}

// Where a piece of the text of a block came from in the source.
Place :: struct {
	cell:               int, // of a table; 0 for other blocks
	text, text_len:     int,
	source, source_len: int,
	// The source has the piece in another form (a character as an
	// entity, a run of spaces for one space, a line break): it is one
	// thing, which goes out as a whole. If not, a byte of the text is
	// the byte of the source at the same distance from the start.
	whole:              bool,
	// The parser made the text (a line break, the space for one, the
	// spaces of an indent): the source has no text for it, and its
	// place is what is between the pieces around it (`place_made`).
	made:               bool,
	line_break:         bool, // of a made piece: it is for a line break
	nul:                bool, // of a made piece: it is for a NUL byte of the source
}

// Starts a paragraph or a heading. It takes the marker of a list item that
// has no block yet.
@(private)
open_text :: proc(p: ^Parser, kind: Block_Kind, level := 0) {
	close_text(p)
	p.block = start_block(p, kind)
	p.block.level = u8(level)
	p.cur = &p.text
	// The first block of an alert is its title (`enter_block`, `.H`). Not
	// the first block of a list item, which has the marker of the item.
	if p.alert.waits {
		p.alert.waits = false
		if p.block.marker == .None {
			p.block.marker = .Alert
			p.block.number = alert_number(p.alert.kind, p.alert.fold, p.alert.type)
		}
	}
}

// The kinds of the containers that are open, for a block that starts in
// them (`Shape.nest`).
@(private)
nest_bits :: proc(p: ^Parser) -> (nest: u64, ordered, lists: u32) {
	for &open, level in p.nest[:min(len(p.nest), NEST_MOST)] {
		nest |= u64(open.kind) << uint(3 * level)
		ordered |= u32(open.ordered) << uint(level)
		lists |= u32(open.fresh) << uint(level)
		open.fresh = false
	}
	return
}

@(private)
// `fresh`: an item that starts a list, not one more item of a run.
nest_push :: proc(p: ^Parser, kind: Nest_Kind, ordered := false, fresh := true) {
	append(&p.nest, Nest_Open{kind, p.doc.count, ordered, fresh && kind == .Item})
}

// The inner container ends (an item of a list ends, and its level stays
// for the next item): the last block of the document, when it is one of
// it, closes one more (`Shape.closes`).
@(private)
nest_close :: proc(p: ^Parser) {
	if p.doc.count > p.nest[len(p.nest) - 1].start {
		last := block_at(p.doc, p.doc.count - 1)
		last.closes = u8(min(int(last.closes) + 1, 255))
	}
}

// A new block in the containers that are open now. It takes the marker of
// a list item that has no block yet.
@(private)
start_block :: proc(p: ^Parser, kind: Block_Kind) -> Block {
	b := Block {
		shape = {kind = kind, list_depth = len(p.lists), quote_depth = p.quote, },
		source = p.at,
		done = len(p.lists) > 0 && p.lists[len(p.lists) - 1].done,
		item = len(p.lists) > 0 ? p.lists[len(p.lists) - 1].item : 0,
	}
	b.nest, b.ordered, b.lists = nest_bits(p)
	end := p.at_end
	if !p.at_end_known {
		_, end = line_at(p.bytes, p.at)
	}
	b.lines = u32(max(end - p.at, 0))
	html_hidden_to(p, p.at)
	b.align, b.inside = html_align(p)
	b.aligned = b.inside
	// A block that starts in a tag whose text does not show and goes on
	// after the end of the tag has text that a parse from its first
	// line would show.
	p.html.drops = p.html.hidden != .Unknown
	b.inside ||= p.html.drops
	p.at_known, p.at_end_known = false, false
	take_item_position(p, &b)
	return b
}

// Ends the block with text that is in progress: it goes into the document.
@(private)
push_block :: proc(p: ^Parser) {
	html_styles_end(&p.html)
	p.block.text = text_make(&p.text)
	add_block(p, p.block)
	p.block = {}
	p.cur = nil
	html_containers_ended(p)
}

// A block that is done goes into the document. Not one that started
// and ended in a tag of raw HTML whose text does not show
// (`Html_State.hidden`): it is no block, and its lines go with the
// block before it, as the lines of raw HTML do. (A paragraph with the
// end tag in it has the text after that tag.)
@(private)
add_block :: proc(p: ^Parser, b: Block) {
	if p.html.drops && p.html.hidden != .Unknown {
		b := b
		block_destroy(&b)
		// The definition of a footnote that had it as its first block
		// has no block.
		if n := len(p.found.definitions); n > 0 && p.found.definitions[n - 1].block == p.doc.count {
			p.found.definitions[n - 1].block = -1
		}
		return
	}
	// The containers with no block before it start at it: the inner
	// ones, as an outer one with no block has none in an inner one.
	b := b
	for open in p.nest[:] {
		if open.start == p.doc.count {
			b.opens = u8(min(int(b.opens) + 1, 255))
		}
	}
	append_block(p.doc, b)
}

// Gives a block its marker and its place in the open list item.
@(private)
take_item_position :: proc(p: ^Parser, b: ^Block) {
	if len(p.lists) == 0 {
		return
	}
	if p.item_blocks == 0 {
		b.marker = p.item_marker
		b.number = p.item_number
		// The first block of the definition of a footnote: the
		// definition knows it, for its number.
		if b.marker == .Note && len(p.found.definitions) > 0 {
			p.found.definitions[len(p.found.definitions) - 1].block = p.doc.count
		}
		b.task_mark = p.item_mark
		b.spacing = p.list_start ? .List_Start : .Item
		p.list_start = false
	} else {
		b.spacing = .Continuation
	}
	b.noted = p.notes_open > 0
	p.item_blocks += 1
}

@(private)
close_text :: proc(p: ^Parser) {
	if p.cur == nil || p.in_table || p.in_code {
		return
	}
	push_block(p)
}

@(private)
attribute :: proc(a: Md_Attribute) -> string {
	return a.text == nil ? "" : string(a.text[:a.size])
}

// The text of an attribute with its entities as the characters that
// they are ("a&amp;b" is "a&b"): the target of a link as a reader of the
// page has it. The parser gives the pieces; memory of `allocator`.
@(private)
attribute_text :: proc(a: Md_Attribute, allocator := context.allocator) -> string {
	if a.text == nil || a.size == 0 {
		return ""
	}
	size := int(a.size)
	out := make([dynamic]u8, 0, size, allocator)
	if a.substr_offsets == nil || a.substr_types == nil {
		append(&out, string(a.text[:size]))
		return string(out[:])
	}
	for i := 0; int(a.substr_offsets[i]) < size; i += 1 {
		piece := string(a.text[a.substr_offsets[i]:min(int(a.substr_offsets[i + 1]), size)])
		#partial switch a.substr_types[i] {
		case .Entity:
			if text, n, known := entity_text(piece); known {
				append(&out, ..text[:n])
				continue
			}
		case .Nullchar:
			append(&out, "\uFFFD")
			continue
		}
		append(&out, piece)
	}
	return string(out[:])
}

@(private)
enter_block :: proc "c" (type: Md_Block, detail: rawptr, userdata: rawptr) -> c.int {
	p := cast(^Parser)userdata
	context = p.ctx
	// Text that stands directly in a list item (a tight list) ends where
	// the next block starts, and so do the tags of a style in it, also
	// with no text open ("- <b>" before a list in the item).
	#partial switch type {
	case .Quote, .Admonition, .Ul, .Ol, .Li, .Hr, .H, .Code, .Html, .P, .Table, .Footnote_Def:
		close_text(p)
		html_styles_end(&p.html)
		// A "<source>" is of an "<img>" in its own block only.
		html_picture_clear(&p.html)
	}
	#partial switch type {
	case .Quote, .Admonition, .Ul, .Ol, .Li, .Footnote_Def:
		p.open += 1
	}
	#partial switch type {
	case .Footnote_Def:
		// The definition of a footnote, where it is in the source: for
		// the document it is an item of a list with one item, so it has
		// the blocks of its text as an item has. Right after another
		// definition it is the next item of the same run.
		p.list_start = !(p.note_closed == p.doc.count && p.note_closed_depth == len(p.lists))
		append(&p.lists, List{})
		nest_push(p, .Item, fresh = p.list_start)
		p.item_blocks = 0
		p.item_mark = 0
		p.item_marker = .Note
		p.item_number = 0
		p.item_count += 1
		p.lists[len(p.lists) - 1].item = p.item_count
		// Each block in it is of the definition, also when a list
		// starts in its first line and takes the place of its mark, and
		// after a definition in it ends.
		p.notes_open += 1
		note := cast(^Md_Footnote_Def_Detail)detail
		label := note.label
		mark := int(note.offset) - 2
		if mark >= 0 && mark < len(p.bytes) {
			start := mark
			for start > 0 && p.bytes[start - 1] != '\n' && p.bytes[start - 1] != '\r' {
				start -= 1
			}
			// In a piece, the number of the definition that was at
			// its place (`piece_same` looks if it is the same one).
			if piece := p.piece; piece != nil && piece.d0 + len(p.found.definitions) < piece.d1 {
				p.item_number = piece.doc.notes.notes[piece.d0 + len(p.found.definitions)].number
			}
			append(&p.found.definitions, Found_Definition{start, mark + 2, int(label.size), -1})
		}
	case .Quote:
		p.quote += 1
		nest_push(p, .Quote)
	case .Admonition:
		// A quote for the marks of the source, a card on the page.
		p.quote += 1
		nest_push(p, .Alert)
		alert := cast(^Md_Admonition_Detail)detail
		p.alert = {
			kind    = alert_kind(attribute(alert.type)),
			type    = attribute(alert.type),
			fold    = alert.fold == '-' ? .Closed : alert.fold == '+' ? .Open : .None,
			waits   = true,
		}
	case .Ul:
		p.list_start = len(p.lists) == 0
		append(&p.lists, List{})
		nest_push(p, .Item)
	case .Ol:
		p.list_start = len(p.lists) == 0
		append(&p.lists, List{ordered = true, next = int((cast(^Md_Ol_Detail)detail).start)})
		nest_push(p, .Item, ordered = true)
	case .Li:
		// Each item is a container of its own at the level of its list.
		p.nest[len(p.nest) - 1].start = p.doc.count
		list := p.lists[len(p.lists) - 1]
		li := cast(^Md_Li_Detail)detail
		p.item_blocks = 0
		p.item_number = list.next
		p.item_mark = 0
		is_done := false
		if li.is_task != 0 {
			is_done = li.task_mark != ' '
			p.item_marker = is_done ? .Task_Done : .Task_Open
			p.item_mark = int(li.task_mark_offset)
		} else {
			p.item_marker = list.ordered ? .Number : .Bullet
		}
		p.lists[len(p.lists) - 1].done = is_done
		p.item_count += 1
		p.lists[len(p.lists) - 1].item = p.item_count
	case .Hr:
		add_block(p, start_block(p, .Rule))
	case .H:
		// The parser copy gives the line of the tag of an alert as a
		// header of level 0: the title of the alert, a paragraph whose
		// mark is the tag (`open_text`).
		if level := int((cast(^Md_H_Detail)detail).level); level == 0 {
			open_text(p, .Paragraph)
		} else {
			open_text(p, .Heading, clamp(level, 1, 6))
		}
	case .P:
		open_text(p, .Paragraph)
	case .Code:
		p.block = start_block(p, .Code)
		p.block.language = strings.clone(attribute((cast(^Md_Code_Detail)detail).lang))
		p.block.fenced = (cast(^Md_Code_Detail)detail).fence_char != 0
		p.cur = &p.text
		p.in_code = true
	case .Html:
		p.in_html = true
		html_block_start(p)
	case .Table:
		p.table = start_block(p, .Table)
		p.table.columns = int((cast(^Md_Table_Detail)detail).col_count)
		p.in_table = true
	case .Tr:
		p.row_cells = 0
		p.skip_row = len(p.cells) + p.table.columns > p.max_cells
		p.doc.cells_cut ||= p.skip_row
	case .Th, .Td:
		p.cur = &p.cell
		// From the start of the table, as the parser splits its line.
		cell := cast(^Md_Td_Detail)detail
		from, to := u32(max(int(cell.beg) - p.table.source, 0)), u32(max(int(cell.end) - p.table.source, 0))
		p.edge = cell.missing == 0 ? {from, to} : {MISSING | to, to}
		if type == .Th {
			align: base.Align
			#partial switch (cast(^Md_Td_Detail)detail).align {
			case .Left:
				align = .Force_Left
			case .Center:
				align = .Center
			case .Right:
				align = .Right
			}
			append(&p.aligns, align)
		}
	}
	return 0
}

@(private)
leave_block :: proc "c" (type: Md_Block, detail: rawptr, userdata: rawptr) -> c.int {
	p := cast(^Parser)userdata
	context = p.ctx
	// What started in a list, an item, or a quote and made no block (a
	// quote with only raw HTML in it) is no start of the block after it.
	defer #partial switch type {
	case .Quote, .Admonition, .Ul, .Ol, .Li, .Footnote_Def:
		p.open -= 1
		if p.at_depth >= p.open {
			p.at_known = false
		}
	}
	// A "<details>" that opened in the container ends with it.
	#partial switch type {
	case .Quote, .Admonition, .Ul, .Ol, .Li, .Footnote_Def:
		html_containers_end(p)
	}
	#partial switch type {
	case .Footnote_Def:
		close_text(p)
		if p.item_blocks == 0 {
			// A definition with no text still shows its number.
			open_text(p, .Paragraph)
			close_text(p)
		}
		p.notes_open -= 1
		pop(&p.lists)
		nest_close(p)
		pop(&p.nest)
		// A later block of the item that the definition is in is a
		// continuation of that item.
		p.item_blocks = 1
		p.note_closed, p.note_closed_depth = p.doc.count, len(p.lists)
	case .Quote, .Admonition:
		close_text(p)
		p.quote -= 1
		nest_close(p)
		pop(&p.nest)
		p.alert = {}
	case .Ul, .Ol:
		close_text(p)
		pop(&p.lists)
		pop(&p.nest)
	case .Li:
		close_text(p)
		if p.item_blocks == 0 {
			// An item with nothing in it still shows its marker. Its
			// block starts where the item does. At the caret a mark with
			// nothing after it is text that is being typed (`typed_mark`).
			open_text(p, .Paragraph)
			if line := p.block.source; line < len(p.bytes) {
				end, _ := line_at(p.bytes, line)
				if !typed_mark(p, line, end) {
					line_mark(p, line, end)
				}
			}
			close_text(p)
		}
		nest_close(p)
		p.lists[len(p.lists) - 1].next += 1
		// A later block of the parent item is a continuation of it.
		p.item_blocks = 1
	case .H, .P:
		close_text(p)
	case .Code:
		// The lines of the block in the source are the fence, each line
		// of the code, and the closing fence when the code has one. Only
		// the parser knows a closing fence (its indent, the marks of the
		// quotes that it is in): the text that it gave tells.
		if p.block.fenced {
			// From the line of the fence: the first block of a quote or
			// of a list item starts at the line of their mark, which can
			// be a line before it (">" alone).
			from := clamp(p.block.source, 0, len(p.bytes))
			end := min(from + int(p.block.lines), len(p.bytes))
			at, lines, opened := from, 0, false
			for at < end && !opened {
				line_end, next := line_at(p.bytes, at)
				_, _, opened = fence_run(p.bytes, at, line_end)
				at = next
			}
			if opened {
				// The line of the fence and each line after it: the ones
				// that end in the block, and a last one that the end of
				// the source ends.
				lines = 1 + count_line_ends(p.bytes, at, end)
				if end > at && p.bytes[end - 1] != '\n' && p.bytes[end - 1] != '\r' {
					lines += 1
				}
			}
			code := p.text.bytes[:]
			code_lines := count_line_ends(code, 0, len(code))
			if n := len(code); n > 0 && code[n - 1] != '\n' {
				code_lines += 1
			}
			p.block.closed = lines - 1 - code_lines >= 1
			figure_code(p)
		}
		// The last line break is the end of the block, not a line of it.
		if n := len(p.text.bytes); n > 0 && p.text.bytes[n - 1] == '\n' {
			pop(&p.text.bytes)
			if spans := &p.text.spans; len(spans) > 0 {
				spans[len(spans) - 1].end = n - 1
			}
		}
		p.in_code = false
		if p.block.fenced && p.block.language == "math" && !p.in_table {
			math_block(p)
		}
		push_block(p)
	case .Html:
		p.in_html = false
		html_block_end(p)
	case .Th, .Td:
		p.cur = nil
		html_styles_end(&p.html)
		if p.skip_row || p.row_cells >= p.table.columns {
			// The cell of a row that is left out is no text of the table.
			clear(&p.cell.bytes)
			clear(&p.cell.spans)
		} else {
			append(&p.cells, text_make(&p.cell))
			append(&p.edges, p.edge)
			p.row_cells += 1
		}
	case .Tr:
		// Every row has one cell for each column.
		for !p.skip_row && p.row_cells < p.table.columns {
			at := len(p.edges) > 0 ? p.edges[len(p.edges) - 1][1] : 0
			append(&p.cells, Text{})
			append(&p.edges, Cell_Edge{MISSING | at, at})
			p.row_cells += 1
		}
	case .Table:
		for len(p.aligns) < p.table.columns {
			append(&p.aligns, base.Align.Left)
		}
		p.table.cells, p.table.aligns = slice.clone(p.cells[:]), slice.clone(p.aligns[:])
		p.table.edges = slice.clone(p.edges[:])
		clear(&p.cells)
		clear(&p.edges)
		clear(&p.aligns)
		p.in_table = false
		p.doc.cells_most = max(p.doc.cells_most, len(p.table.cells))
		add_block(p, p.table)
		p.table = {}
	}
	return 0
}

// A fenced code block that an extension draws as a figure (a diagram):
// the parser asks the extensions one time, and the block keeps the
// answer (`Shape.figure`); no code after the parse asks them again. A
// caret in its lines makes it show as code (`Shape.as_code`), as a block
// of HTML shows as its source there (`note_source_range`). Its text is
// the same in the two forms; only the layout of the block is another
// one.
@(private)
figure_code :: proc(p: ^Parser) {
	p.block.figure = extension.claims(p.block.language)
	if p.block.figure == 0 {
		return
	}
	from := clamp(p.block.source, 0, len(p.bytes))
	to := note_source_range(p, from, min(from + int(p.block.lines), len(p.bytes)))
	p.block.as_code = caret_in_source(p, from, to)
}

@(private)
on_block_offset :: proc "c" (type: Md_Block, beg, end: c.uint, userdata: rawptr) {
	p := cast(^Parser)userdata
	// Raw HTML is no block of the document: its lines go with the block
	// before it, but the ones of its text that shows (`html_block_end`).
	if type == .Html {
		p.html.range = {int(beg), int(end)}
		if p.html_ranges != nil {
			context = p.ctx
			append(p.html_ranges, [2]int{int(beg), int(end)})
		}
		return
	}
	if !p.at_known {
		p.at = int(beg)
		p.at_known = true
		p.at_depth = p.open
	}
	#partial switch type {
	case .Quote, .Admonition, .Ul, .Ol, .Li:
	case:
		p.at_end, p.at_end_known = int(end), true
		p.first_line, p.line_waits = true, false
	}
}

@(private)
on_ref_def :: proc "c" (start, end: c.uint, userdata: rawptr) {
	p := cast(^Parser)userdata
	context = p.ctx
	append(&p.doc.defs, Def{start = int(start), end = int(end)})
}

@(private)
on_ref_def_use :: proc "c" (size: c.uint, accepted: c.int, userdata: rawptr) {
	doc := (cast(^Parser)userdata).doc
	if accepted != 0 {
		doc.defs_used += int(size)
	} else {
		doc.defs_cut = true
	}
}

// The two marks of a style of the text of a block in the source: the
// ones that start and end bold text, code, a link ("[" and "](target)").
// An edit that takes one of them out and not the other makes text of
// the other one (`range_edit`).
Pair :: struct {
	open, open_end:   int,
	close, close_end: int,
	// Markdown reads the marks as marks only with no space on their
	// inner side: bold, italic, and struck text.
	tight:            bool,
	// The offsets of the source whose marks show these two marks as
	// text (`Document.reveal`): the range of the element, as the parser
	// gives it with each of the two marks. For "***b***" the marks of
	// the two styles are one mark of the parser with one such range.
	from, to:         int,
	// The mark of a line (the "#" of a heading): `open` is the mark,
	// `close_end` the end of the line, and there is no second mark
	// (`close` is -1). It shows for a caret in the line. An edit does
	// not keep it and does not take it for the text of the line:
	// `range_edit` looks only at pairs that have a second mark.
	line:             bool,
	// All of the element is text only while its marks show (a reference
	// to a footnote, which is a number with them hidden): a selection
	// in it keeps the marks, as a selection of the bytes of a mark does.
	whole:            bool,
	// The style that the two marks give their text, for a command that
	// sets a style or takes it away (`format_edit`). `.None` for the
	// mark of a line and for a reference to a footnote.
	style:            Pair_Style,
}

// A line of the text of a heading or a paragraph, as the parser gives
// it: the start of the line in the source, and the range of its text.
// Between the two starts are the marks of the line (of a quote, of a
// list item, the "#"s of a heading).
Text_Line :: struct {
	line, start, end: int,
}

// See `Pair.style`.
Pair_Style :: enum u8 {
	None,
	Bold,
	Italic,
	Strike,
	Code,
	// An image, a formula, and each other element with two marks that
	// is none of the styles before and no link.
	Other,
	// A link: the text between its marks is the text that shows.
	Link,
}

@(private)
pair_style :: proc(type: Md_Span) -> Pair_Style {
	#partial switch type {
	case .Strong:
		return .Bold
	case .Em:
		return .Italic
	case .Del:
		return .Strike
	case .Code:
		return .Code
	case .A:
		return .Link
	}
	return .Other
}

@(private)
on_mark_offset :: proc "c" (start, end, element_start, element_end: c.uint, userdata: rawptr) {
	p := cast(^Parser)userdata
	p.mark = {int(start), int(end)}
	p.mark_at = int(start)
	p.element = {int(element_start), int(element_end)}
}

// The part of the mark that the parser is at that a span takes: one
// mark is the start of two spans for "***".
@(private)
mark_part :: proc(p: ^Parser, type: Md_Span) -> (start, end: int) {
	start = clamp(p.mark_at, p.mark[0], p.mark[1])
	end = p.mark[1]
	#partial switch type {
	case .Em:
		end = min(start + 1, end)
	case .Strong:
		end = min(start + 2, end)
	}
	p.mark_at = end
	return
}

// A line of the text of a heading or of a paragraph, from the parser,
// before its text. What its first line has before the text, from the
// first byte that is no space, is the mark of the block: the "#"s of a
// heading and the ">" of a quote (a later line of the block has the
// marks of a quote again; those do not show yet). The first block of a
// list item shows its bullet, number, or check box at the caret too, and
// no text for its mark. The mark is
// noted as a mark with no second mark (`Pair.line`), and it is text
// when the offset whose marks show is in the block.
@(private)
on_line_offset :: proc "c" (line, start, end: c.uint, userdata: rawptr) {
	p := cast(^Parser)userdata
	context = p.ctx
	if p.lines != nil && noted(p) && int(end) <= len(p.bytes) {
		append(p.lines, Text_Line{int(line), int(start), int(end)})
	}
	// The first line of the block only: each line comes before the text.
	if !p.first_line || int(start) > len(p.bytes) {
		return
	}
	p.first_line = false
	if p.cur == nil {
		// A paragraph of a list item with no block of its own yet: it
		// is opened when its text comes, and not for text that does
		// not show (raw HTML), so the mark waits for that.
		p.line, p.line_waits = {int(line), int(start)}, true
		return
	}
	line_mark(p, int(line), int(start))
}

// The mark of the block that is open, from the first line of its text:
// see `on_line_offset`.
@(private)
line_mark :: proc(p: ^Parser, line, text: int) {
	mark := line
	for mark < text && (p.bytes[mark] == ' ' || p.bytes[mark] == '\t') {
		mark += 1
	}
	if mark >= text {
		return
	}
	// To the end of the last line of the block, before its line break.
	block_end := break_before(p.bytes, clamp(p.block.source + int(p.block.lines), text, len(p.bytes)))
	// A list item shows its bullet, number, or check box also at the
	// caret: once a list, the mark of the item is no raw text again (an
	// editor makes a list of it at the space after the mark,
	// `typed_mark`). What comes after it shows (the "#" of a heading).
	shown := p.block.marker != .None ? after_item_mark(p, mark, text) : mark
	// The mark is all that the source has before the text, with the
	// check box of a task: an edit and a selection keep to it. A caret in
	// the block shows its part that shows, and only a mark that shows (or
	// a line that is only a list mark, which is being typed with the
	// caret in it) asks for that: a list item with none has an empty
	// range, so a move of the caret in it makes no new text.
	if p.pairs != nil && noted(p) {
		from, to := mark, block_end
		if shown >= text && !bare_mark_line(p.bytes, line, text) {
			from, to = block_end + 1, block_end
		}
		append(p.pairs, Pair{mark, text, -1, block_end, false, from, to, true, false, .None})
	}
	if shown >= text {
		return
	}
	mark = shown
	if reveal, shows := p.reveal.?; shows && reveal >= mark && reveal <= block_end {
		append_mark(p, mark, text, reveal)
		p.block.mark_shown = true
	}
}

// Where the marks of list items end in the first line of a block: after
// the marks of quotes before them, each bullet or number of the lists
// that start on the line ("- - text"), the "[^label]:" of the definition
// of a footnote, the check box of a task, and the spaces after them.
@(private)
after_item_mark :: proc(p: ^Parser, mark, text: int) -> int {
	at := mark
	for {
		// The marks of quotes between lists ("- > - text") too, but not
		// the ones before the text: those show.
		next := skip_quote_marks(p.bytes, at, text)
		end, _, found := list_mark_at(p.bytes, next, text)
		// The "[^label]:" of the definition of a footnote is the mark
		// of its item.
		if !found && p.block.marker == .Note && next + 1 < text && p.bytes[next] == '[' && p.bytes[next + 1] == '^' {
			if close := bytes.index(p.bytes[next:text], {']', ':'}); close >= 0 {
				end, found = next + close + 2, true
			}
		}
		if !found || end > text || (end < text && p.bytes[end] != ' ' && p.bytes[end] != '\t') {
			break
		}
		at = end
		for at < text && (p.bytes[at] == ' ' || p.bytes[at] == '\t') {
			at += 1
		}
	}
	// The "[ ]" of a task: its mark is in it, the "]" after that.
	if p.block.task_mark > 0 {
		at = max(at, min(p.block.task_mark + 2, text))
	}
	for at < text && (p.bytes[at] == ' ' || p.bytes[at] == '\t') {
		at += 1
	}
	return at
}

// An item with nothing in it at the caret, whose line is its mark with
// nothing after it, not a space either: the mark is text that is being
// typed, as in an editor that makes a list of it at the space after the
// mark. "-" or "1." shows as plain text, no list item yet
// (`Shape.typed`); "- [ ]" is a bullet with the text "[ ]", no check box
// yet. The line is noted as a mark of the line for an edit. True when
// that is so. The core parses the blocks around such a line again when
// the caret comes to it or goes (`document.bare_mark_line`).
@(private)
typed_mark :: proc(p: ^Parser, line, end: int) -> bool {
	reveal, shows := p.reveal.?
	if !shows || reveal < line || reveal > end || !bare_mark_line(p.bytes, line, end) {
		return false
	}
	mark := skip_quote_marks(p.bytes, line, end)
	mark_end, char, _ := list_mark_at(p.bytes, mark, end)
	if p.pairs != nil && noted(p) {
		append(p.pairs, Pair{mark, end, -1, end, false, mark, end, true, false, .None})
	}
	p.doc.reveal = reveal
	if p.block.marker == .Task_Open || p.block.marker == .Task_Done {
		// A bullet or number with its "[ ]" as text: the space after it
		// makes the check box, and the mark does not go away before that.
		p.block.marker = char == '.' || char == ')' ? .Number : .Bullet
		p.block.task_mark = 0
		p.block.done = false
		box := mark_end
		for box < end && (p.bytes[box] == ' ' || p.bytes[box] == '\t') {
			box += 1
		}
		append_text(p, string(p.bytes[box:end]), box, end - box)
		return true
	}
	append_text(p, string(p.bytes[mark:end]), mark, end - mark)
	p.block.typed = true
	return true
}

// The bytes [from, to) of the source, a mark that shows as text
// (`.Mark`) for the caret at `reveal` (`Document.reveal`).
@(private)
append_mark :: proc(p: ^Parser, from, to, reveal: int) {
	p.marking = true
	append_text(p, string(p.bytes[from:to]), from, to - from)
	p.marking = false
	p.doc.reveal = reveal
}

// A mark that goes on in a next line (the target of a link, a tag of
// HTML): its bytes of each line, with no line break and no marks of the
// quotes that are open at the start of the next line, which are no text
// of the block. A ">" after them is a byte of the mark (the end of a tag
// "<b\n>").
@(private)
append_mark_lines :: proc(p: ^Parser, from, to, reveal: int) {
	from := from
	for from < to {
		line := from
		for line < to && p.bytes[line] != '\n' && p.bytes[line] != '\r' {
			line += 1
		}
		if line > from {
			append_mark(p, from, line, reveal)
		}
		from = line
		for from < to && (p.bytes[from] == '\n' || p.bytes[from] == '\r') {
			from += 1
		}
		for quote := 0; from < to; from += 1 {
			c := p.bytes[from]
			if c == '>' && quote < p.quote {
				quote += 1
			} else if c != ' ' && c != '\t' {
				break
			}
		}
	}
}

// A mark of a span: it is noted for the block that `block_map` asks
// for, and it is text when its element has the offset whose marks show
// (`Document.reveal`).
@(private)
note_mark :: proc(p: ^Parser, type: Md_Span, opens: bool, autolink := false) {
	reveal, shows := p.reveal.?
	noted := p.pairs != nil && noted(p)
	if !noted && !shows {
		return
	}
	start, end := mark_part(p, type)
	// The "<" and ">" around an address are no marks of a style: with a
	// part of the address out, Markdown reads them in another way, and
	// they are not kept for the part that stays. They do not show.
	if autolink {
		end = start
	}
	if shows && end > start && reveal >= p.element[0] && reveal <= p.element[1] && !p.in_html && p.html.hidden == .Unknown && text_open(p) {
		// Of the mark of code only the backticks: the parser gives the
		// space beside them with the mark, and a line break with the
		// mark of a quote after it when the code goes on in a next line.
		from, to := start, end
		if type == .Code {
			if opens {
				to = from
				for to < end && p.bytes[to] == '`' {
					to += 1
				}
			} else {
				from = to
				for from > start && p.bytes[from - 1] == '`' {
					from -= 1
				}
			}
		}
		append_mark_lines(p, from, to, reveal)
	}
	if !noted {
		return
	}
	if opens {
		append(&p.pairs_open, len(p.pairs))
		append(p.pairs, Pair{start, end, -1, -1, type == .Em || type == .Strong || type == .Del, p.element[0], p.element[1], false, false, pair_style(type)})
	} else if len(p.pairs_open) > 0 {
		pair := &p.pairs[pop(&p.pairs_open)]
		pair.close, pair.close_end = start, end
		pair.from, pair.to = min(pair.from, p.element[0]), max(pair.to, p.element[1])
	}
}

@(private)
span_counter :: proc(p: ^Parser, type: Md_Span) -> ^int {
	#partial switch type {
	case .Em:
		return &p.italic
	case .Strong:
		return &p.bold
	case .Code:
		return &p.code
	case .Del:
		return &p.strike
	}
	return nil
}

@(private)
enter_span :: proc "c" (type: Md_Span, detail: rawptr, userdata: rawptr) -> c.int {
	p := cast(^Parser)userdata
	context = p.ctx
	if type == .Footnote_Ref {
		if p.html.hidden == .Unknown {
			append_reference(p, cast(^Md_Footnote_Ref_Detail)detail)
		}
		return 0
	}
	// In the alternative text of an image that is one object, nothing
	// is text of the block: no mark, no style, no link.
	if p.object > 0 {
		p.object += int(type == .Img)
		return 0
	}
	if type == .Img && object_open(p, cast(^Md_Img_Detail)detail) {
		return 0
	}
	if type == .Latexmath || type == .Latexmath_Display {
		math_open(p, type)
		return 0
	}
	note_mark(p, type, true, type == .A && (cast(^Md_A_Detail)detail).is_autolink != 0)
	if type == .A {
		append(&p.doc.links, Target{address = attribute_text((cast(^Md_A_Detail)detail).href)})
		p.link = len(p.doc.links)
	} else if counter := span_counter(p, type); counter != nil {
		counter^ += 1
	}
	return 0
}

// Starts a formula of math, "$…$" or "$$…$$": one object of the text of
// its block, as an image is, for all of its source. Its two marks are
// noted as the marks of a style are, so a caret at the formula shows
// its source: the marks as marks and the LaTeX as code, which a writer
// changes as text.
@(private)
math_open :: proc(p: ^Parser, type: Md_Span) {
	element := p.element
	pairs := p.pairs != nil ? len(p.pairs) : 0
	note_mark(p, type, true)
	if p.pairs != nil && len(p.pairs) > pairs {
		// A selection in the formula keeps it as source.
		p.pairs[len(p.pairs) - 1].whole = true
	}
	reveal, shows := p.reveal.?
	if (shows && reveal >= element[0] && reveal <= element[1]) || p.in_html || p.html.hidden != .Unknown || !text_open(p) {
		p.math = .Source
		p.code += 1
		return
	}
	p.math = .Object
	p.object_element = element
	alt_begin(p)
}

// A range of the source that shows as another block with the caret in
// it (`Block.two_shapes`), for the block that is open: a caret at an
// offset of it asks for that (the core looks for a pair of marks with
// the offset, `Pair.from` and `Pair.to`). Its first byte is the mark,
// and it has no second mark. Not the line breaks after its last line:
// a caret there is in the empty line after it. Returns its end.
@(private)
note_source_range :: proc(p: ^Parser, from, to: int) -> int {
	to := to
	for to > from && (p.bytes[to - 1] == '\n' || p.bytes[to - 1] == '\r') {
		to -= 1
	}
	if p.pairs != nil && noted(p) {
		// (`whole`: a selection in the source keeps it shown; its bytes
		// are text only as the source.)
		append(p.pairs, Pair{open = from, open_end = min(from + 1, to), close = -1, close_end = to, from = from, to = to, line = true, whole = true})
	}
	return to
}

// True when the caret of the parse (`Parser.reveal`) is in a range of
// the source that `note_source_range` gave: the block shows as its
// source, and the document says where the caret is.
@(private)
caret_in_source :: proc(p: ^Parser, from, to: int) -> bool {
	reveal, shows := p.reveal.?
	if !shows || reveal < from || reveal > to {
		return false
	}
	p.doc.reveal = reveal
	return true
}

// A fenced code block of the language "math", at its end (only then is
// its last line known): its code is one formula that stands alone, a
// paragraph with that object for all of the lines of the block. With
// the caret in the block it stays the code block that it is, which a
// writer changes as code. (What a code block says of itself is taken
// back here: a new field of one needs a line here.)
@(private)
math_block :: proc(p: ^Parser) {
	from := clamp(p.block.source, 0, len(p.bytes))
	to := note_source_range(p, from, min(from + int(p.block.lines), len(p.bytes)))
	p.block.two_shapes = true
	if caret_in_source(p, from, to) {
		return
	}
	latex := strings.clone(strings.trim_space(string(p.text.bytes[:])))
	clear(&p.text.bytes)
	clear(&p.text.spans)
	// The places of the lines of the code are no places of the object.
	if p.places != nil && p.doc.count == p.places_block {
		clear(p.places)
	}
	delete(p.block.language)
	p.block.language = ""
	p.block.kind, p.block.fenced, p.block.closed = .Paragraph, false, false
	append(&p.doc.links, Target{address = latex, alt = strings.concatenate({"$$", latex, "$$"}), math = .Display})
	append_object(p, from, to - from, len(p.doc.links))
}

// Ends a formula: its character goes to the text of the block, with
// its LaTeX in the links of the document.
@(private)
math_close :: proc(p: ^Parser, type: Md_Span) {
	state := p.math
	p.math = .None
	if state == .Source {
		p.code -= 1
		note_mark(p, type, false)
		return
	}
	from, to := p.object_element[0], p.object_element[1]
	latex := strings.trim_space(alt_end(p))
	mark := type == .Latexmath_Display ? "$$" : "$"
	append(
		&p.doc.links,
		Target {
			address = strings.clone(latex),
			alt = strings.concatenate({mark, latex, mark}),
			math = type == .Latexmath_Display ? .Display : .Inline,
		},
	)
	append_object(p, from, to - from, len(p.doc.links))
	note_mark(p, type, false)
}

// Where the parts of the source of an image are: all of it from `start`
// to `end`, and its alternative text from `label_start` to `label_end`
// (between its "![" and the "]" that closes it), as the parser read
// them. `title`: its title with no marks, memory of its own. What is
// from `label_end` to `end` is its address, in one of the three forms:
// "](address "title")", "][name]", or "]" and "][]" for an image that
// takes its address from the definition with the name of its text.
Image_Source :: struct {
	start, end:             int,
	label_start, label_end: int,
	title:                  string,
	// The image is a tag of raw HTML ("<img src="a.png">"), from `start`
	// to `end`: it has no parts but its attributes.
	html:                   bool,
}

image_sources_delete :: proc(images: ^[dynamic]Image_Source) {
	for image in images {
		delete(image.title)
	}
	delete(images^)
	images^ = nil
}

// Starts an image: one object of the text of its block, the character
// `OBJECT`, for all of the source of the image. Its alternative text
// goes to the image (`Target.alt`), not to the text. An image has no
// mark that shows at a caret: it stays a picture, and an editor changes
// its text and its address by the range of its source. False where no
// text goes (raw HTML, no block).
@(private)
object_open :: proc(p: ^Parser, detail: ^Md_Img_Detail) -> bool {
	if p.in_html || p.html.hidden != .Unknown || !text_open(p) {
		return false
	}
	append(&p.doc.links, Target{address = attribute_text(detail.src)})
	p.image_link = len(p.doc.links)
	p.object = 1
	p.object_element = p.element
	// The parser is at the "![" of the image: its text starts after it.
	p.object_noted = p.images != nil && noted(p)
	if p.object_noted {
		append(p.images, Image_Source{start = p.element[0], label_start = p.mark[1], title = attribute_text(detail.title)})
	}
	alt_begin(p)
	return true
}

// From here the text that the parser gives is text of an object (the
// alternative text of an image, the LaTeX of a formula) and no text of
// the block: it goes to `alt`, and no place of it is noted.
@(private)
alt_begin :: proc(p: ^Parser) {
	p.image_cur, p.cur = p.cur, &p.alt
	p.object_block, p.places_block = p.places_block, -1
}

// True while the parser is in a block whose marks and lines are noted:
// not in the text of an object (`alt_begin`), which is no text of a
// block.
@(private)
noted :: proc(p: ^Parser) -> bool {
	return p.note_all && p.cur != &p.alt || p.doc.count == p.places_block
}

// The text of the object, which is valid until the next text goes to
// `alt`; text is text of the block again.
@(private)
alt_end :: proc(p: ^Parser) -> string {
	p.cur, p.places_block = p.image_cur, p.object_block
	text := string(p.alt.bytes[:])
	clear(&p.alt.bytes)
	clear(&p.alt.spans)
	return text
}

// Ends such an image: its character goes to the text of the block.
@(private)
object_close :: proc(p: ^Parser) {
	p.doc.links[p.image_link - 1].alt = strings.clone(alt_end(p))
	// The parser is at the mark that closes the image: its "]" and what
	// comes after it.
	if p.object_noted {
		image := &p.images[len(p.images) - 1]
		image.label_end, image.end = p.mark[0], p.mark[1]
	}
	append_object(p, p.object_element[0], p.object_element[1] - p.object_element[0], p.image_link)
}

// The character of an image in the text that is open, for the bytes of
// the source from `at`: the image is the link with a number.
@(private)
append_object :: proc(p: ^Parser, at, length, link: int) {
	append_text(p, OBJECT, p.places != nil ? at : -1, length, whole = true, image = u32(link))
	if p.in_table {
		p.table.pictured = true
	} else {
		p.block.pictured = true
	}
}

// Where a piece of what the parser gives is in what is parsed; -1 for
// text that the parser made.
@(private)
source_offset :: proc(p: ^Parser, text: [^]u8) -> int {
	if uintptr(text) < uintptr(raw_data(p.bytes)) {
		return -1
	}
	from := int(uintptr(text) - uintptr(raw_data(p.bytes)))
	return from < len(p.bytes) ? from : -1
}

@(private)
leave_span :: proc "c" (type: Md_Span, detail: rawptr, userdata: rawptr) -> c.int {
	p := cast(^Parser)userdata
	context = p.ctx
	if type == .Footnote_Ref {
		return 0
	}
	if p.object > 0 {
		if type == .Img {
			p.object -= 1
			if p.object == 0 {
				object_close(p)
			}
		}
		return 0
	}
	if type == .Latexmath || type == .Latexmath_Display {
		math_close(p, type)
		return 0
	}
	note_mark(p, type, false, type == .A && (cast(^Md_A_Detail)detail).is_autolink != 0)
	if type == .A {
		p.link = 0
	} else if counter := span_counter(p, type); counter != nil {
		counter^ -= 1
	}
	return 0
}

// True when text can go to a text of a block. Text directly in a list
// item, without a paragraph around it, starts one.
@(private)
text_open :: proc(p: ^Parser) -> bool {
	if p.cur == nil {
		if len(p.lists) == 0 || p.in_table {
			return false
		}
		open_text(p, .Paragraph)
		// The mark of its first line, which came before it was open.
		if p.line_waits {
			p.line_waits = false
			line_mark(p, p.line[0], p.line[1])
		}
	}
	return true
}

// True for bytes that are only spaces, tabs, and line breaks.
@(private)
only_space :: proc(bytes: []u8) -> bool {
	for ch in bytes {
		if ch != ' ' && ch != '\t' && ch != '\n' && ch != '\r' {
			return false
		}
	}
	return true
}

@(private)
on_text :: proc "c" (type: Md_Text, text: [^]u8, size: c.uint, userdata: rawptr) -> c.int {
	p := cast(^Parser)userdata
	context = p.ctx
	s := string(text[:size])
	// Raw HTML: the lines of a block of it are read when the block ends,
	// and a tag in the text of a paragraph is read here.
	if p.in_html {
		html_block_piece(p, text, s, type)
		return 0
	}
	// A line break of the source right after "<br>" is no space.
	broke := p.html.broke
	p.html.broke = false
	if type == .Html {
		if p.html_ranges != nil && noted(p) {
			at := source_offset(p, text)
			hidden := p.html_shown && p.html.hidden != .Unknown && at < p.html.hidden_end
			if at >= 0 && !hidden {
				// The lines of one tag come one by one: with only white
				// space between, they are one range for the grammar.
				if n := len(p.html_ranges); n > 0 && p.html_ranges[n - 1][1] <= at && only_space(p.bytes[p.html_ranges[n - 1][1]:at]) {
					p.html_ranges[n - 1][1] = at + len(s)
				} else {
					append(p.html_ranges, [2]int{at, at + len(s)})
				}
			}
		}
		html_inline(p, text, s)
		return 0
	}
	// Text after the start of a tag that did not end is no tag.
	clear(&p.html.pending)
	// In a tag whose text does not show.
	if p.html.hidden != .Unknown {
		return 0
	}
	if !text_open(p) {
		return 0
	}
	// Where the text is in what is parsed, for a parse that notes
	// places; -1 for text that the parser made.
	at := p.places != nil ? source_offset(p, text) : -1
	after_nul := p.after_nul
	p.after_nul = type == .Nullchar
	#partial switch type {
	case .Nullchar:
		append_rune(p, utf8.RUNE_ERROR, nul = true)
	case .Br:
		append_text(p, "\n", line_break = true)
	case .Softbr:
		if !broke {
			append_text(p, p.doc.line_breaks ? "\n" : " ", line_break = true)
		}
	case .Entity:
		append_entity(p, s, at)
	case .Normal:
		append_collapsed(p, s, at)
	case:
		// In a code block the parser gives a NUL byte two times: as
		// the character that stands for it, and then as the byte, at
		// the start of the text after it. The byte is no text; it is
		// where the character is in the source.
		if after_nul && len(s) > 0 && s[0] == 0 {
			if p.places != nil && p.doc.count == p.places_block && at >= 0 && len(p.places) > 0 && p.places[len(p.places) - 1].nul {
				place := &p.places[len(p.places) - 1]
				place.source, place.source_len, place.made = at, 1, false
			}
			s = s[1:]
			at += at >= 0 ? 1 : 0
		}
		// In a formula the parser gives a space of its own for a line
		// break, as in inline code. A line break of LaTeX ends a
		// comment ("a % note"): it stays one in the formula.
		if p.math == .Object && s == " " && source_offset(p, text) < 0 {
			s = "\n"
		}
		// A line of code is in the source; the line break after it and
		// the spaces of its indent are made. In inline code, a made
		// space is for a line break.
		append_text(p, s, at, len(s), at < 0 && (s == "\n" || (s == " " && !p.in_code)))
	}
	return 0
}

// A reference to a footnote, "[^label]" or "^[text]", which the parser
// gives with no text: it shows as the number of its footnote, one thing
// of the text for all of its bytes. In the text of a definition it is
// what it is in the source: such a text has no footnote.
@(private)
append_reference :: proc(p: ^Parser, detail: ^Md_Footnote_Ref_Detail) {
	start, end := int(detail.beg), int(detail.end)
	if start < 0 || end > len(p.bytes) || end - start < 3 || !text_open(p) {
		return
	}
	at := p.places != nil ? start : -1
	raw := string(p.bytes[start:end])
	if p.notes_open > 0 {
		append_collapsed(p, raw, at)
		return
	}
	// Its number: in a piece, the one of the reference that was at its
	// place (`piece_same` looks if it is the same one); in all of a
	// source, the one of its label, or the next one for a label with no
	// reference before and for an inline footnote.
	inline, definition := detail.is_inline != 0, int(detail.definition)
	number := 0
	if piece := p.piece; piece != nil {
		if at := piece.r0 + len(p.found.references); at < piece.r1 {
			number = piece.doc.notes.references[at].number
		}
	} else if !inline && definition >= 0 && definition < len(p.numbers) && p.numbers[definition] > 0 {
		number = p.numbers[definition]
	} else {
		p.last_number += 1
		number = p.last_number
		if !inline && definition >= 0 {
			for len(p.numbers) <= definition {
				append(&p.numbers, 0)
			}
			p.numbers[definition] = number
		}
	}
	append(&p.found.references, Found_Reference{start, end, inline, int(detail.offset), int(detail.size), definition, number})
	// With the caret in it, the reference shows as it is in the source,
	// as the marks of a style do: a reader changes its label there. Its
	// two marks are the "[^" (or "^[") and the "]", around its label or
	// its text, and a selection in it keeps them (`Pair.whole`).
	if p.pairs != nil && noted(p) {
		append(p.pairs, Pair{start, start + 2, end - 1, end, false, start, end, false, true, .None})
	}
	if reveal, shows := p.reveal.?; shows && reveal >= start && reveal <= end {
		p.marking = true
		append_text(p, raw, at, len(raw))
		p.marking = false
		p.doc.reveal = reveal
		return
	}
	digits: [20]u8
	p.note = number
	append_text(p, strconv.write_int(digits[:], i64(number), 10), at, len(raw), whole = true)
	p.note = 0
}

// For a piece of a document: true for a label that a definition of the
// document has, which can be outside the piece.
@(private)
on_footnote_known :: proc "c" (label: [^]u8, size: c.uint, userdata: rawptr) -> c.int {
	p := cast(^Parser)userdata
	context = p.ctx
	return c.int(label_known(p.piece.doc, label[:size]))
}

// Appends normal text. A run of spaces and tabs becomes one space, as it
// does in HTML.
@(private)
append_collapsed :: proc(p: ^Parser, s: string, at: int) {
	is_space :: proc(ch: u8) -> bool {
		return ch == ' ' || ch == '\t'
	}
	// Text goes in as the source has it up to white space that becomes
	// one space: most text has only single spaces, and is one piece.
	bytes := transmute([]u8)s
	for i := 0; i < len(s); {
		run := space_run_at(bytes, i)
		append_text(p, s[i:run], at < 0 ? -1 : at + i, run - i)
		i = run
		for i < len(s) && is_space(s[i]) {
			i += 1
		}
		if i > run {
			append_text(p, " ", at < 0 ? -1 : at + run, i - run)
		}
	}
}

// Appends the character of "&name;", "&#123;" or "&#x7b;", or the source
// text when it names no character.
@(private)
append_entity :: proc(p: ^Parser, s: string, at: int) {
	if text, n, known := entity_text(s); known {
		// One piece of text, also for an entity of two characters.
		append_text(p, string(text[:n]), at, len(s), whole = true)
		return
	}
	append_text(p, s, at, len(s))
}

// The characters that an entity is ("&amp;", "&#38;", "&#x26;"), as
// UTF-8. False for a name that is no entity: it is text as it is.
@(private)
entity_text :: proc(s: string) -> (text: [8]u8, n: int, known: bool) {
	if len(s) > 3 && s[1] == '#' {
		digits := s[2:len(s) - 1]
		radix := 10
		if digits[0] == 'x' || digits[0] == 'X' {
			digits = digits[1:]
			radix = 16
		}
		value := 0
		for ch in digits {
			digit: int
			switch ch {
			case '0' ..= '9':
				digit = int(ch - '0')
			case 'a' ..= 'f':
				digit = int(ch - 'a') + 10
			case 'A' ..= 'F':
				digit = int(ch - 'A') + 10
			}
			value = min(value * radix + digit, 0x110000)
		}
		valid := value > 0 && value < 0x110000 && !(value >= 0xd800 && value < 0xe000)
		bytes, size := utf8.encode_rune(valid ? rune(value) : utf8.RUNE_ERROR)
		copy(text[:], bytes[:size])
		return text, size, true
	}
	if entity := entity_lookup(raw_data(s), c.size_t(len(s))); entity != nil {
		first, size := utf8.encode_rune(rune(entity.codepoints[0]))
		copy(text[:], first[:size])
		if entity.codepoints[1] != 0 {
			second, m := utf8.encode_rune(rune(entity.codepoints[1]))
			copy(text[size:], second[:m])
			size += m
		}
		return text, size, true
	}
	return
}
