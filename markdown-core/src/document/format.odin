package document

import "core:fmt"
import "core:unicode/utf8"

// The commands of the formatting bar for a style of text: bold, italic,
// struck text, and code. A command is one edit of the source, made from
// the marks that the parser noted for the block (`Pair`), so it reads
// no Markdown itself.

// A style of text that a command sets or takes away.
Format :: enum u8 {
	Bold,
	Italic,
	Strike,
	Code,
}

Formats :: bit_set[Format;u8]

@(private = "file")
style_of :: proc(format: Format) -> Pair_Style {
	switch format {
	case .Bold:
		return .Bold
	case .Italic:
		return .Italic
	case .Strike:
		return .Strike
	case .Code:
		return .Code
	}
	return .None
}

// True for a range that is in the text of a pair: a caret between its
// two marks, or text that is selected there, with or without the marks.
@(private = "file")
in_pair :: proc(p: Pair, from, to: int) -> bool {
	if p.close < 0 {
		return false
	}
	if from == to {
		return p.open_end <= from && to <= p.close
	}
	return p.open <= from && to <= p.close_end && from < p.close && to > p.open_end
}

// The pair of a style that has all of a range in its text: the one
// with the least text, for a style in the same style.
@(private = "file")
pair_around :: proc(pairs: []Pair, style: Pair_Style, from, to: int) -> (found: Pair, ok: bool) {
	for p in pairs {
		// In the order of their first marks: a later one is inside.
		if p.style == style && in_pair(p, from, to) {
			found, ok = p, true
		}
	}
	return
}

// The styles that the text of a range has: the ones that a command
// takes away there.
formats_at :: proc(pairs: []Pair, from, to: int) -> (formats: Formats) {
	for p in pairs {
		for format in Format {
			if p.style == style_of(format) && in_pair(p, from, to) {
				formats += {format}
			}
		}
	}
	return
}

// A part of a format edit: bytes of the source that go at an offset,
// and text that comes there.
@(private = "file")
Piece :: struct {
	at, gone: int,
	text:     string,
}

// One edit from pieces that are in the order of the source and do not
// touch, and an offset of the source before as an offset of the source
// after. `inward`: an offset where text comes is after that text.
@(private = "file")
pieces_edit :: proc(source: []u8, pieces: []Piece, allocator := context.allocator) -> Edit {
	start, end := pieces[0].at, pieces[len(pieces) - 1].at + pieces[len(pieces) - 1].gone
	out := make([dynamic]u8, allocator)
	at := start
	for piece in pieces {
		append(&out, ..source[at:piece.at])
		append(&out, piece.text)
		at = piece.at + piece.gone
	}
	return {start, end, string(out[:])}
}

// Puts pieces in the order of the source; text that comes at the place
// where a mark goes is before it.
@(private = "file")
pieces_sort :: proc(pieces: []Piece) {
	for i in 1 ..< len(pieces) {
		for j := i; j > 0 && (pieces[j].at < pieces[j - 1].at || (pieces[j].at == pieces[j - 1].at && pieces[j].gone < pieces[j - 1].gone)); j -= 1 {
			pieces[j], pieces[j - 1] = pieces[j - 1], pieces[j]
		}
	}
}

@(private = "file")
pieces_moved :: proc(pieces: []Piece, offset: int, inward: bool) -> int {
	moved := offset
	for piece in pieces {
		switch {
		case offset >= piece.at + piece.gone && (offset > piece.at || piece.gone > 0 || inward):
			moved += len(piece.text) - piece.gone
		case offset > piece.at:
			// In bytes that go: at their place.
			moved -= offset - piece.at
			if inward {
				moved += len(piece.text)
			}
		}
	}
	return moved
}

@(private = "file")
is_space :: proc(c: u8) -> bool {
	return c == ' ' || c == '\t' || c == '\n' || c == '\r'
}

// The word of the text of a block that an address is in or at an end
// of, as its range of the source: by the rule of a move of the caret by
// a word (`in_word`), in the text as the page shows it, so an entity is
// its character and a letter keeps the marks that go on it. False with
// no word there.
word_source :: proc(doc: ^Document, places: []Place, at: Address) -> (from, to: int, ok: bool) {
	text := text_at(doc, at)
	if text == nil || at.empty > 0 || at.spaces > 0 || at.byte > len(text.bytes) {
		return
	}
	bytes := text.bytes[:]
	// The characters of the line are read one time: a word is in one
	// line.
	bounds := line_characters(bytes, at.byte)
	defer delete(bounds)
	if len(bounds) == 0 {
		return
	}
	end_bound := len(bounds) - 1
	a := 0
	for a < end_bound && bounds[a + 1] <= at.byte {
		a += 1
	}
	b := a
	for a > 0 && in_word(bytes, bounds[a - 1]) {
		a -= 1
	}
	for b < end_bound && in_word(bytes, bounds[b]) {
		b += 1
	}
	first, last := bounds[a], bounds[b]
	if first >= last {
		return
	}
	// The source of its first code point, and of its last one.
	_, size := utf8.decode_rune(bytes[first:last])
	end := at
	end.byte = first + size
	from, _ = char_before(doc, places, end) or_return
	end.byte = last
	_, to = char_before(doc, places, end) or_return
	return from, to, from < to
}

// The marks of code around a text: more backticks than its longest run
// of them, and a space on each side where Markdown needs one.
@(private = "file")
code_marks :: proc(text: []u8, allocator := context.allocator) -> (open, close: string) {
	longest, run := 0, 0
	for c in text {
		run = c == '`' ? run + 1 : 0
		longest = max(longest, run)
	}
	all_spaces := true
	for c in text {
		all_spaces &&= c == ' '
	}
	// A backtick at an end would join the mark, and a space at each of
	// the two ends would go out of the text.
	padded := len(text) > 0 && (text[0] == '`' || text[len(text) - 1] == '`' || (text[0] == ' ' && text[len(text) - 1] == ' ' && !all_spaces))
	mark := make([]u8, longest + 1 + (padded ? 1 : 0), allocator)
	for i in 0 ..< longest + 1 {
		mark[i] = '`'
	}
	if !padded {
		return string(mark), string(mark)
	}
	mark[longest + 1] = ' '
	back := make([]u8, len(mark), allocator)
	back[0] = ' '
	for i in 1 ..< len(back) {
		back[i] = '`'
	}
	return string(mark), string(back)
}

// The bytes of a mark of code that go with it: its backticks, and the
// one space beside them that Markdown takes out of the code.
@(private = "file")
code_mark_range :: proc(source: []u8, p: Pair, opens: bool) -> (from, to: int) {
	if opens {
		from, to = p.open, p.open
		for to < p.open_end && source[to] == '`' {
			to += 1
		}
		if to < p.open_end && source[to] == ' ' {
			to += 1
		}
		return
	}
	from, to = p.close_end, p.close_end
	for from > p.close && source[from - 1] == '`' {
		from -= 1
	}
	if from > p.close && source[from - 1] == ' ' {
		from -= 1
	}
	return
}

// The piece of an edit that takes a mark of a pair out.
@(private = "file")
mark_gone :: proc(source: []u8, p: Pair, opens: bool) -> Piece {
	from, to := p.close, p.close_end
	if p.style == .Code {
		from, to = code_mark_range(source, p, opens)
	} else if opens {
		from, to = p.open, p.open_end
	}
	return {from, to - from, ""}
}

// True for an offset between the bytes of a mark of a pair.
@(private = "file")
in_mark :: proc(p: Pair, at: int) -> bool {
	return (at > p.open && at < p.open_end) || (at > p.close && at < p.close_end)
}

// The mark of a style; code can need more (`code_marks`).
@(private = "file")
MARKS := [Format]string {
	.Bold   = "**",
	.Italic = "*",
	.Strike = "~~",
	.Code   = "`",
}

// The edit of a command that sets a style for a range of the source of
// one block, or takes it away, and the range after it (`from_after` ==
// `to_after`: a caret). `pairs` are the marks of the block.
//
// The text has the style (`formats_at`): its two marks go. If not, the
// two marks come around the text: with no space at their inner side,
// around the word of a caret (`word`, from `word_source`; empty for
// none), and with the marks of the same style in the range out, so one
// text has one pair. A caret in no word gets the
// two marks with nothing between them, where `empty` allows that (the
// caller knows that the line has text before the caret: marks at the
// start of a line can be a rule or a fence).
//
// False, with no edit: a range with an end in a mark, one that has a
// part of an element of another style (the start of a link and not its
// end), text in code or in an element that is not text (a formula), a
// range of only spaces, and a caret with no word where `empty` is false.
format_edit :: proc(source: []u8, pairs: []Pair, format: Format, from, to: int, word: [2]int, empty: bool, allocator := context.allocator) -> (edit: Edit, from_after, to_after: int, ok: bool) {
	style := style_of(format)
	from, to := from, to
	pieces := make([dynamic]Piece, context.temp_allocator)

	// The text has the style: the marks of each pair of the style that
	// it is in go ("**a __b__ c**"), so the text has the style no more.
	for p in pairs {
		if p.style == style && in_pair(p, from, to) {
			append(&pieces, mark_gone(source, p, true), mark_gone(source, p, false))
		}
	}
	if len(pieces) > 0 {
		pieces_sort(pieces[:])
		edit = pieces_edit(source, pieces[:], allocator)
		return edit, pieces_moved(pieces[:], from, false), pieces_moved(pieces[:], to, false), true
	}

	caret := from
	selected := from < to
	if selected {
		// Markdown reads no mark with a space at its inner side.
		for from < to && is_space(source[from]) {
			from += 1
		}
		for to > from && is_space(source[to - 1]) {
			to -= 1
		}
		if from == to {
			return
		}
	} else if word[0] < word[1] && word[0] <= caret && caret <= word[1] {
		from, to = word[0], word[1]
	}

	// What the range does with each element of the block. The marks
	// that come are the marks of the style, or the ones of the pair that
	// the range goes on from ("__" for "__ab__ c").
	opens, closes := true, true
	open, close := MARKS[format], MARKS[format]
	// The pair of the style that the range starts in the text of, and
	// the one that it ends in the text of: the outer one of each side.
	starts_in, ends_in: Maybe(Pair)
	for p in pairs {
		if p.line {
			// The mark of a line is no text of it.
			if from < p.open_end && to > p.open {
				from = p.open_end
				if to < from {
					return
				}
			}
			continue
		}
		if p.close < 0 {
			continue
		}
		if in_mark(p, from) || in_mark(p, to) {
			return
		}
		inside := from >= p.open_end && to <= p.close
		around := from <= p.open && to >= p.close_end
		apart := to <= p.open || from >= p.close_end
		if p.style == style {
			switch {
			case apart:
			case around:
				append(&pieces, mark_gone(source, p, true), mark_gone(source, p, false))
			case style == .Code:
				// The marks of code are made for all of its text.
				return
			case from >= p.open_end:
				// The range starts in its text: its text and the range
				// are one text of the style. A pair in such a pair
				// ("**a __b__ c**") has no use then, and goes.
				inner := p
				if outer, has := starts_in.?; !has || p.open < outer.open {
					starts_in = p
					inner = outer
				}
				if inner.close_end > 0 {
					append(&pieces, mark_gone(source, inner, true), mark_gone(source, inner, false))
				}
			case:
				inner := p
				if outer, has := ends_in.?; !has || p.close_end > outer.close_end {
					ends_in = p
					inner = outer
				}
				if inner.close_end > 0 {
					append(&pieces, mark_gone(source, inner, true), mark_gone(source, inner, false))
				}
			}
			continue
		}
		if !inside && !around && !apart {
			return
		}
		// No style in code, and none in the source of an element that
		// is no text.
		if inside && (p.whole || p.style == .Code) {
			return
		}
	}

	if s, has := starts_in.?; has {
		append(&pieces, mark_gone(source, s, false))
		opens = false
		close = string(source[s.open:s.open_end])
	}
	if e, has := ends_in.?; has {
		append(&pieces, mark_gone(source, e, true))
		closes = false
		open = string(source[e.close:e.close_end])
		// From a pair to another pair ("__ab__ c **de**"): the two
		// marks that stay are one pair, with the bytes of the first.
		if s, both := starts_in.?; both && string(source[s.open:s.open_end]) != open {
			append(&pieces, Piece{e.close, e.close_end - e.close, string(source[s.open:s.open_end])})
		}
	}

	if from == to {
		// A caret in no word.
		if selected || !empty {
			return
		}
		for p in pairs {
			if p.close >= 0 && in_mark(p, caret) {
				return
			}
		}
		mark := MARKS[format]
		text := make([]u8, 2 * len(mark), allocator)
		copy(text, mark)
		copy(text[len(mark):], mark)
		return {caret, caret, string(text)}, caret + len(mark), caret + len(mark), true
	}

	if format == .Code {
		// Of the text as it is with the marks of code in it out.
		text := make([dynamic]u8, context.temp_allocator)
		at := from
		for piece in pieces {
			if piece.at >= from && piece.at + piece.gone <= to {
				append(&text, ..source[at:piece.at])
				at = piece.at + piece.gone
			}
		}
		append(&text, ..source[at:to])
		open, close = code_marks(text[:], context.temp_allocator)
	}
	if opens {
		append(&pieces, Piece{from, 0, open})
	}
	if closes {
		append(&pieces, Piece{to, 0, close})
	}
	pieces_sort(pieces[:])
	if len(pieces) == 0 {
		return
	}
	edit = pieces_edit(source, pieces[:], allocator)
	if selected {
		return edit, pieces_moved(pieces[:], from, true), pieces_moved(pieces[:], to, false), true
	}
	// The caret stays at its character of the word.
	at := pieces_moved(pieces[:], caret, caret == from)
	return edit, at, at, true
}

// True when an edit in the lines from `start` to `end` of the source
// changes their marks only: the lines show the same text after it, and
// each block of them is in as many quotes and lists as before. A
// command that gives a line another mark asks, because a new mark can
// make marks of bytes that were text ("abc ###" as a heading has no
// "###"), can cut a style over two lines, and can take a later line
// out of its quote. The lines are parsed alone, before and after,
// with the indent of the first line out of each line (in a list item
// they are no code block then).
edit_keeps_text :: proc(source: []u8, start, end: int, edit: Edit) -> bool {
	indent := start
	for indent < end && (source[indent] == ' ' || source[indent] == '\t') {
		indent += 1
	}
	indent -= start
	before := source[start:end]
	after := edited(before, Edit{edit.start - start, edit.end - start, edit.text})
	defer delete(after)
	shown :: proc(lines: []u8, indent: int) -> (text: [dynamic]u8, quotes, lists: int, ok: bool) {
		plain := make([dynamic]u8, 0, len(lines), context.temp_allocator)
		for at := 0; at < len(lines); {
			skip := at
			for skip < len(lines) && skip - at < indent && (lines[skip] == ' ' || lines[skip] == '\t') {
				skip += 1
			}
			stop := skip
			for stop < len(lines) && lines[stop] != '\n' {
				stop += 1
			}
			stop = min(stop + 1, len(lines))
			append(&plain, ..lines[skip:stop])
			at = stop
		}
		doc := parse(string(plain[:]))
		defer destroy(&doc)
		text = make([dynamic]u8, context.temp_allocator)
		ok = doc.count > 0
		for i in 0 ..< doc.count {
			b := block_at(&doc, i)
			if i == 0 {
				quotes, lists = b.quote_depth, b.list_depth
			}
			ok &&= b.quote_depth == quotes && b.list_depth == lists
			for &t in block_texts(b) {
				for c in t.bytes {
					if c != ' ' && c != '\n' && c != '\t' {
						append(&text, c)
					}
				}
			}
		}
		return
	}
	a, a_quotes, a_lists, a_ok := shown(before, indent)
	b, b_quotes, b_lists, b_ok := shown(after, indent)
	return a_ok && b_ok && a_quotes == b_quotes && a_lists == b_lists && string(a[:]) == string(b[:])
}

// The "#"s of a heading of a level with the space after them; empty for
// level 0.
heading_mark :: proc(level: int) -> string {
	marks := "###### "
	return level > 0 ? marks[6 - level:] : ""
}

// The edit of a command that makes a heading of a level of a block, or
// body text with level 0, and the range after it. `lines` are the lines
// of the text of the block (`block_lines`), `block_end` is the end of
// its last line before the line break.
//
// A heading with "#"s gets another number of them, or loses them with
// the "#"s at the end of its line. A heading with a line under it loses
// that line, and gets "#"s for a level. A paragraph gets the "#"s at
// the start of the text of each line that the range has a part of: the
// other lines stay a paragraph.
//
// False, with no edit: a block that is no heading and no paragraph, a
// block that has the level, and a later line of a paragraph that would
// leave its quote or its list item as a heading.
heading_edit :: proc(source: []u8, b: ^Block, block_end: int, lines: []Text_Line, level: int, from, to: int, allocator := context.allocator) -> (edit: Edit, from_after, to_after: int, ok: bool) {
	if len(lines) == 0 || level < 0 || level > 6 || (b.kind != .Heading && b.kind != .Paragraph) {
		return
	}
	mark := heading_mark(level)
	pieces := make([dynamic]Piece, context.temp_allocator)
	first := lines[0]
	switch {
	case b.kind == .Paragraph:
		if level == 0 {
			return
		}
		for line, i in lines {
			next := i + 1 < len(lines) ? lines[i + 1].line : block_end + 1
			// A selection that ends at the start of a line has no part
			// of that line.
			if from >= next || (from < to ? to <= line.line : to < line.line) {
				continue
			}
			if i > 0 {
				// A heading is in a quote or a list item only with their
				// marks on its line, and a later line of a paragraph can
				// have none of them. With a line that has not as many
				// ">" as the block has quotes, and in a list item (its
				// mark is the room before the line), there is no edit.
				quotes := 0
				for c in source[line.line:line.start] {
					quotes += c == '>' ? 1 : 0
				}
				if b.list_depth > 0 || quotes != b.quote_depth {
					return
				}
			}
			append(&pieces, Piece{line.start, 0, mark})
		}
	case b.level == level:
		return
	case:
		// The "#"s of the heading are right before its text, with the
		// spaces after them.
		hashes_end := first.start
		for hashes_end > first.line && (source[hashes_end - 1] == ' ' || source[hashes_end - 1] == '\t') {
			hashes_end -= 1
		}
		hashes := hashes_end - b.level
		with_hashes := hashes >= first.line
		for i := hashes; with_hashes && i < hashes_end; i += 1 {
			with_hashes = source[i] == '#'
		}
		if with_hashes {
			if level > 0 {
				append(&pieces, Piece{hashes, b.level, mark[:level]})
			} else {
				append(&pieces, Piece{hashes, first.start - hashes, ""})
				// The "#"s that close the line would be text.
				closes := false
				for c in source[first.end:block_end] {
					closes ||= c == '#'
				}
				if closes {
					append(&pieces, Piece{first.end, block_end - first.end, ""})
				}
			}
		} else {
			// The line under the text makes the heading.
			under := lines[len(lines) - 1].end
			for under < block_end && source[under] != '\n' && source[under] != '\r' {
				under += 1
			}
			if under >= block_end {
				return
			}
			if level > 0 {
				append(&pieces, Piece{first.start, 0, mark})
			}
			append(&pieces, Piece{under, block_end - under, ""})
		}
	}
	if len(pieces) == 0 {
		return
	}
	edit = pieces_edit(source, pieces[:], allocator)
	if !edit_keeps_text(source, first.line, block_end, edit) {
		delete(edit.text, allocator)
		return {}, 0, 0, false
	}
	return edit, pieces_moved(pieces[:], from, true), pieces_moved(pieces[:], to, true), true
}

// The lists that a command of the formatting bar makes of blocks.
List_Style :: enum {
	None,
	Bullet,
	Ordered,
	Task,
}

// The list of the item that a block is the first block of.
list_style :: proc(b: ^Block) -> List_Style {
	switch b.marker {
	case .Bullet:
		return .Bullet
	case .Number:
		return .Ordered
	case .Task_Open, .Task_Done:
		return .Task
	case .None, .Note:
	}
	return .None
}

// The mark of a list item that a command makes, with the space after
// it. `number`: of an item of a numbered list.
list_mark :: proc(style: List_Style, number := 1) -> string {
	switch style {
	case .Bullet:
		return "- "
	case .Task:
		return "- [ ] "
	case .Ordered:
		return fmt.tprintf("%d. ", number)
	case .None:
	}
	return ""
}

// The edit that makes list items of a style of the paragraphs and the
// headings from the block `first` to the block `last`, or body text of
// them (`.None`), and the offsets `from` and `to` after it. The first
// block of a list item gets the other mark (a task loses its box), and
// a block with no mark gets one before its text: all of the lines of a
// paragraph are the item then. The numbers of a numbered list count
// from 1, or from the number of an item of the range that is numbered
// already. A block that has the style, and a block of another kind,
// stay as they are; `ok` is false when no block changes.
list_edit :: proc(doc: ^Document, first, last: int, style: List_Style, from, to: int, allocator := context.allocator) -> (edit: Edit, from_after, to_after: int, ok: bool) {
	source := doc.source
	pieces := make([dynamic]Piece, context.temp_allocator)
	number := 1
	for block in first ..= last {
		b := block_at(doc, block)
		if (b.kind != .Paragraph && b.kind != .Heading) || b.card || b.marker == .Note {
			continue
		}
		has := list_style(b)
		if has == style {
			if style == .Ordered {
				number = b.number + 1
			}
			continue
		}
		lines := block_lines(doc, block)
		defer delete(lines)
		if len(lines) == 0 {
			continue
		}
		line, content := lines[0].line, lines[0].start
		if b.kind == .Heading {
			// The "#"s of a heading are after the mark of its item.
			hashes := content
			for hashes > line && (source[hashes - 1] == ' ' || source[hashes - 1] == '\t') {
				hashes -= 1
			}
			if hashes > line && source[hashes - 1] == '#' {
				for hashes > line && source[hashes - 1] == '#' {
					hashes -= 1
				}
				content = hashes
			}
		}
		start := content
		if has != .None {
			// The mark of the item of the block is the last list mark
			// before its text; the box of a task is after it.
			found := false
			at := line
			for {
				next := skip_quote_marks(source, at, content)
				end, _, is_mark := list_mark_at(source, next, content)
				if !is_mark || (end < content && source[end] != ' ' && source[end] != '\t') {
					break
				}
				start, found, at = next, true, end
			}
			if !found {
				continue
			}
		}
		append(&pieces, Piece{start, content - start, list_mark(style, number)})
		number += 1
	}
	if len(pieces) == 0 {
		return
	}
	edit = pieces_edit(source, pieces[:], allocator)
	return edit, pieces_moved(pieces[:], from, true), pieces_moved(pieces[:], to, true), true
}

// The edit that puts the blocks from `first` to `last` in a quote
// (`on`), or takes them out of one, and the offsets `from` and `to`
// after it. Into a quote: each line from the first line of the first
// block to the last line of the last one gets ">" at its start, the
// empty lines between the blocks too, so the blocks are one quote. A
// paragraph of one line in a list item gets the ">" before its text,
// in its item; some blocks from the start of an item of a list of the
// page go into the quote with their list. Out of a quote: each of those
// lines loses its first ">". `ok` is false with no edit: one block in a
// list item that is no such paragraph (or its item has a check box),
// blocks that start or end in a list in a list, blocks that start in an
// item after its first block, and lines with no ">".
quote_edit :: proc(doc: ^Document, first, last: int, on: bool, from, to: int, allocator := context.allocator) -> (edit: Edit, from_after, to_after: int, ok: bool) {
	source := doc.source
	pieces := make([dynamic]Piece, context.temp_allocator)
	start, end := block_start(doc, first), content_end(doc, last)
	fb, lb := block_at(doc, first), block_at(doc, last)
	// The lines of some blocks are whole items of a list of the page
	// when the first of them starts such an item: the list goes into
	// the quote. Other blocks of a list have their marks before the
	// place of the ">".
	in_item := fb.list_depth > 0 || lb.list_depth > 0
	if first < last && fb.list_depth <= 1 && lb.list_depth <= 1 && (fb.list_depth == 0 || fb.marker != .None) {
		in_item = false
	}
	if !on || !in_item {
		for line := start; line <= end; {
			stop := line
			for stop < end && source[stop] != '\n' && source[stop] != '\r' {
				stop += 1
			}
			if on {
				append(&pieces, Piece{line, 0, stop > line ? "> " : ">"})
			} else {
				mark := line
				for mark < stop && (source[mark] == ' ' || source[mark] == '\t') {
					mark += 1
				}
				if mark < stop && source[mark] == '>' {
					space := mark + 1 < stop && source[mark + 1] == ' '
					append(&pieces, Piece{mark, space ? 2 : 1, ""})
				}
			}
			if stop >= end {
				break
			}
			line = stop + 1
			if source[stop] == '\r' && line < end && source[line] == '\n' {
				line += 1
			}
		}
	}
	if len(pieces) == 0 && first == last && fb.kind == .Paragraph {
		// The quote is in a list item: its mark is in what the line has
		// before the text.
		lines := block_lines(doc, first)
		defer delete(lines)
		if len(lines) != 1 {
			return
		}
		line, text := lines[0].line, lines[0].start
		if on {
			if fb.task_mark != 0 {
				return
			}
			append(&pieces, Piece{text, 0, "> "})
		} else {
			for mark := text - 1; mark >= line; mark -= 1 {
				if source[mark] == '>' {
					space := mark + 1 < text && source[mark + 1] == ' '
					append(&pieces, Piece{mark, space ? 2 : 1, ""})
					break
				}
			}
		}
	}
	if len(pieces) == 0 {
		return
	}
	edit = pieces_edit(source, pieces[:], allocator)
	return edit, pieces_moved(pieces[:], from, true), pieces_moved(pieces[:], to, true), true
}
