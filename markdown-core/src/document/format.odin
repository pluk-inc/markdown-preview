package document

import "core:bytes"
import "core:fmt"
import "core:slice"
import "core:strings"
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
@(private)
Piece :: struct {
	at, gone: int,
	text:     string,
}

// One edit from pieces that are in the order of the source and do not
// touch, and an offset of the source before as an offset of the source
// after. `inward`: an offset where text comes is after that text.
@(private)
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

@(private)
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
	first, last, word := word_bytes(bytes, at.byte)
	if !word {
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

// The bytes of the word that a byte of a text is in or at an end of, by
// the rule of a move of the caret by a word (`in_word`); a word is in
// one line. With no word there, the character at the byte, and `word`
// is false. Empty at the end of a line with no word before it.
word_bytes :: proc(text: []u8, at: int) -> (first, last: int, word: bool) {
	// The characters of the line are read one time.
	bounds := line_characters(text, at)
	defer delete(bounds)
	if len(bounds) == 0 {
		return at, at, false
	}
	end_bound := len(bounds) - 1
	a := 0
	for a < end_bound && bounds[a + 1] <= at {
		a += 1
	}
	b := a
	for a > 0 && in_word(text, bounds[a - 1]) {
		a -= 1
	}
	for b < end_bound && in_word(text, bounds[b]) {
		b += 1
	}
	if a < b {
		return bounds[a], bounds[b], true
	}
	return bounds[a], bounds[min(a + 1, end_bound)], false
}

// What a double click selects at a place: the word that it is in or at
// an end of, or the character after it (a space, a sign). What a triple
// click selects, with `lines`: all of the text of a paragraph, a
// heading, or a table cell, and the line of a code block. False after
// the end of the text and in an empty line.
select_unit :: proc(doc: ^Document, at: Address, lines: bool) -> (from, to: Address, ok: bool) {
	text := text_at(doc, at)
	if text == nil || at.empty > 0 || at.spaces > 0 || at.byte > len(text.bytes) {
		return
	}
	first, last: int
	switch {
	case !lines:
		first, last, _ = word_bytes(text.bytes[:], at.byte)
	case block_at(doc, at.block).kind == .Code:
		first, last = paragraph_end(text.bytes[:], at.byte, false), paragraph_end(text.bytes[:], at.byte, true)
	case:
		first, last = 0, len(text.bytes)
	}
	from, to = at, at
	from.byte, to.byte = first, last
	return from, to, first < last
}

// The longest run of backticks in a text. The text can be all of a
// large document (the lines of a selection that becomes code): the
// search for the next backtick is the one of `core:bytes`.
@(private)
backticks_in :: proc(text: []u8) -> (longest: int) {
	for at := 0; at < len(text); {
		next := bytes.index_byte(text[at:], '`')
		if next < 0 {
			break
		}
		at += next
		start := at
		for at < len(text) && text[at] == '`' {
			at += 1
		}
		longest = max(longest, at - start)
	}
	return
}

// The marks of code around a text: more backticks than its longest run
// of them, and a space on each side where Markdown needs one.
@(private = "file")
code_marks :: proc(text: []u8, allocator := context.allocator) -> (open, close: string) {
	longest := backticks_in(text)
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
		// And of each pair of the style in the text ("**a __b__ c**"
		// selected from "a" to "c"), which would keep the style.
		for p in pairs {
			if p.style == style && p.close >= 0 && !in_pair(p, from, to) && from <= p.open && p.close_end <= to {
				append(&pieces, mark_gone(source, p, true), mark_gone(source, p, false))
			}
		}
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

	// The mark of such a pair that stays is the mark of the command
	// then, as the new mark is: a "__" does not close in a word
	// ("__ab c__d"), and the two marks of a pair are of one kind.
	if s, has := starts_in.?; has {
		append(&pieces, mark_gone(source, s, false))
		opens = false
		if string(source[s.open:s.open_end]) != open {
			append(&pieces, Piece{s.open, s.open_end - s.open, open})
		}
	}
	if e, has := ends_in.?; has {
		append(&pieces, mark_gone(source, e, true))
		closes = false
		if string(source[e.close:e.close_end]) != close {
			append(&pieces, Piece{e.close, e.close_end - e.close, close})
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

// True when an edit in the lines of the blocks `first` to `last` changes
// their marks only: those blocks say the same text after it, and the
// block before them and the block after them are what they were. A
// command that gives a line another mark asks, because a new mark can
// make marks of bytes that were text ("abc ###" as a heading has no
// "###"), can cut a style over two lines, and can change the blocks at
// its two sides (a heading that is body text is a line of the quote
// before it, and with a rule after it, it is a heading again). The
// lines are parsed with those two blocks, before and after the edit,
// from a block where a parse can start. `depths`: each block of the
// result is also in as many quotes and lists as the first block was.
// `lists`: a block at a side can be in another list after the edit,
// when the command takes the mark of its item away.
edit_keeps_blocks :: proc(doc: ^Document, first, last: int, edit: Edit, depths := true, lists := false) -> bool {
	p := edit_parse(doc, first, last, edit) or_return
	defer edit_parse_destroy(&p)
	before, after, lead, tail := &p.before, &p.after, p.lead, p.tail
	sides_same(&p, lists) or_return
	x, y := make([dynamic]u8, context.temp_allocator), make([dynamic]u8, context.temp_allocator)
	links := 0
	for i in lead ..< before.count - tail {
		said(block_at(before, i), &x)
		links += links_in(block_at(before, i))
	}
	was := block_at(before, lead)
	for i in lead ..< after.count - tail {
		b := block_at(after, i)
		// A line of the text is no code after the edit ("alpha" as a
		// heading, with "    beta" under it), and no other block.
		if b.kind != .Paragraph && b.kind != .Heading && (depths || i >= before.count - tail || block_at(before, i).kind != b.kind) {
			return false
		}
		if depths && (b.quote_depth != was.quote_depth || b.list_depth != was.list_depth) {
			return false
		}
		said(b, &y)
		links -= links_in(b)
	}
	return links == 0 && string(x[:]) == string(y[:])
}

// The lines of the blocks `first` to `last` with the block before them
// and the block after them, parsed before an edit and after it, from a
// block where a parse can start: `lead` blocks of each parse are before
// the blocks of the edit, and `tail` blocks are after them.
@(private = "file")
Edit_Parse :: struct {
	before, after: Document,
	lead, tail:    int,
}

@(private = "file")
edit_parse :: proc(doc: ^Document, first, last: int, edit: Edit) -> (p: Edit_Parse, ok: bool) {
	from := max(first - 1, 0)
	for from > 0 && !starts_piece(doc, from) {
		from -= 1
	}
	to := min(last + 2, doc.count)
	for to < doc.count && !starts_piece(doc, to) {
		to += 1
	}
	start := from == 0 ? 0 : block_start(doc, from)
	end := to < doc.count ? block_start(doc, to) : len(doc.source)
	if edit.start < start || edit.end > end {
		return
	}
	// Each parse has the definitions of links of the rest of the
	// document that its lines can use (`piece_text`): a link by a
	// definition that the edit cuts is text after it.
	parsed :: proc(doc: ^Document, lines: []u8, start, end: int) -> Document {
		text, _, _, _, _, lead := piece_text(doc, lines, start, end)
		return parse_piece(text[:], 0, len(doc.source), doc.line_breaks, at_start = start == lead)
	}
	p.before = parsed(doc, doc.source[start:end], start, end)
	changed := edited(doc.source[start:end], Edit{edit.start - start, edit.end - start, edit.text})
	defer delete(changed)
	p.after = parsed(doc, changed, start, end)
	p.lead = first - from
	p.tail = p.before.count - p.lead - (last - first + 1)
	if p.tail < 0 || p.after.count < p.lead + p.tail {
		edit_parse_destroy(&p)
		return {}, false
	}
	return p, true
}

@(private = "file")
edit_parse_destroy :: proc(p: ^Edit_Parse) {
	destroy(&p.before)
	destroy(&p.after)
}

// What a block says, with no space and no line break.
@(private = "file")
said :: proc(b: ^Block, out: ^[dynamic]u8) {
	for &t in block_texts(b) {
		for c in t.bytes {
			if c != ' ' && c != '\n' && c != '\t' {
				append(out, c)
			}
		}
	}
}

// True for two blocks of one kind in the same quotes that say the same
// text. `lists`: they can be in other lists.
@(private = "file")
same_block :: proc(a, b: ^Block, lists: bool) -> bool {
	if a.kind != b.kind || a.level != b.level || a.quote_depth != b.quote_depth {
		return false
	}
	if !lists && (a.list_depth != b.list_depth || a.marker != b.marker) {
		return false
	}
	x, y := make([dynamic]u8, context.temp_allocator), make([dynamic]u8, context.temp_allocator)
	said(a, &x)
	said(b, &y)
	return string(x[:]) == string(y[:])
}

// True when the blocks at the two sides of an edit are what they were.
@(private = "file")
sides_same :: proc(p: ^Edit_Parse, lists := false) -> bool {
	for i in 0 ..< p.lead {
		same_block(block_at(&p.before, i), block_at(&p.after, i), lists) or_return
	}
	for i in 1 ..= p.tail {
		same_block(block_at(&p.before, p.before.count - i), block_at(&p.after, p.after.count - i), lists) or_return
	}
	return true
}

// True when an edit in the lines of a block leaves the blocks at its
// two sides as they were, whatever the lines are then.
@(private = "file")
edit_keeps_sides :: proc(doc: ^Document, block: int, edit: Edit) -> bool {
	p := edit_parse(doc, block, block, edit) or_return
	defer edit_parse_destroy(&p)
	return sides_same(&p)
}

// True when an edit in the lines of the blocks `first` to `last` leaves
// the blocks at their two sides as they were, and makes a block of a
// kind that is in no quote and no list; code is in a fence with its
// closing fence. That block is the one block that those lines are
// then, or with `keeps` it is one more block after them, and they are
// what they were.
@(private = "file")
edit_makes :: proc(doc: ^Document, first, last: int, edit: Edit, kind: Block_Kind, keeps := false) -> bool {
	p := edit_parse(doc, first, last, edit) or_return
	defer edit_parse_destroy(&p)
	were := p.before.count - p.lead - p.tail
	if p.after.count - p.lead - p.tail != (keeps ? were + 1 : 1) {
		return false
	}
	b := block_at(&p.after, p.after.count - p.tail - 1)
	if keeps {
		// The blocks of before the new one are at its side.
		p.lead += were
	}
	sides_same(&p) or_return
	return b.kind == kind && b.quote_depth == 0 && b.list_depth == 0 && (kind != .Code || (b.fenced && b.closed))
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
heading_edit :: proc(doc: ^Document, block: int, lines: []Text_Line, level: int, from, to: int, allocator := context.allocator) -> (edit: Edit, from_after, to_after: int, ok: bool) {
	source, b, block_end := doc.source, block_at(doc, block), content_end(doc, block)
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
	case int(b.level) == level:
		return
	case:
		// The "#"s of the heading are right before its text, with the
		// spaces after them.
		hashes_end := first.start
		for hashes_end > first.line && (source[hashes_end - 1] == ' ' || source[hashes_end - 1] == '\t') {
			hashes_end -= 1
		}
		hashes := hashes_end - int(b.level)
		with_hashes := hashes >= first.line
		for i := hashes; with_hashes && i < hashes_end; i += 1 {
			with_hashes = source[i] == '#'
		}
		if with_hashes {
			if level > 0 {
				append(&pieces, Piece{hashes, int(b.level), mark[:level]})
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
	if !edit_keeps_blocks(doc, block, block, edit) {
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
	case .None, .Note, .Alert:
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
	// How far the lines of the later blocks of an item go to a side, by
	// the start of each line.
	shifts := make(map[int]int, allocator = context.temp_allocator)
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
		if has == .None {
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
			append(&pieces, Piece{content, 0, list_mark(style, number)})
			number += 1
			continue
		}
		// The mark of the item of the block is the last list mark
		// before its text. It goes with the spaces after it and the
		// box of a task; a quote in the item ("- > abc") stays.
		start, end, found := 0, 0, false
		at := line
		for {
			next := skip_quote_marks(source, at, content)
			mark_end, _, is_mark := list_mark_at(source, next, content)
			if !is_mark || (mark_end < content && source[mark_end] != ' ' && source[mark_end] != '\t') {
				break
			}
			start, end, found, at = next, mark_end, true, mark_end
		}
		if !found {
			continue
		}
		spaces :: proc(source: []u8, at, limit: int) -> int {
			at := at
			for at < limit && (source[at] == ' ' || source[at] == '\t') {
				at += 1
			}
			return at
		}
		end = spaces(source, end, content)
		// The text of the item starts after its mark; the box of a
		// task is of that text.
		indent := end - start
		if b.task_mark != 0 && end + 2 < content && source[end] == '[' && source[end + 2] == ']' {
			end = spaces(source, end + 3, content)
		}
		mark := list_mark(style, number)
		number += 1
		append(&pieces, Piece{start, end - start, mark})
		// The later blocks of the item stand under its text: their
		// lines go as far to a side as the mark is wider or narrower.
		// In a quote the indent is after the ">" of each line, and
		// there is no such edit: the check after this says no then.
		shift := (style == .Task ? len(list_mark(.Bullet)) : len(mark)) - indent
		// Body text of an item of a list of the page: the indent
		// before its mark was of the list too.
		if style == .None && b.list_depth == 1 && blank(source[line:start]) {
			shift -= start - line
		}
		if shift == 0 || b.quote_depth > 0 {
			continue
		}
		// A tab after the mark goes to its next stop: the text of the
		// item is not as far in as the count of the bytes says.
		tabbed := false
		for c in source[start:start + indent] {
			tabbed ||= c == '\t'
		}
		for later := block + 1; later < doc.count; later += 1 {
			lb := block_at(doc, later)
			if lb.list_depth < b.list_depth || (lb.list_depth == b.list_depth && lb.marker != .None) {
				break
			}
			stop := content_end(doc, later)
			for l := block_start(doc, later); l < stop; {
				text_end, next := line_at(source, l)
				if text_end > l {
					if tabbed {
						return
					}
					shifts[l] += shift
				}
				// A tab in the indent goes to its next stop, not by
				// the count of the spaces: the text after it would
				// stand at another place in its item (a line of code
				// would get or lose a space).
				for at := l; at < text_end && (source[at] == ' ' || source[at] == '\t'); at += 1 {
					if source[at] == '\t' {
						return
					}
				}
				if next <= l {
					break
				}
				l = next
			}
		}
	}
	indent := "                "
	for l, shift in shifts {
		if shift > 0 {
			append(&pieces, Piece{l, 0, indent[:min(shift, len(indent))]})
		} else if shift < 0 {
			gone := 0
			for gone < -shift && l + gone < len(source) && source[l + gone] == ' ' {
				gone += 1
			}
			if gone > 0 {
				append(&pieces, Piece{l, gone, ""})
			}
		}
	}
	slice.stable_sort_by(pieces[:], proc(a, b: Piece) -> bool {
		return a.at < b.at
	})
	if len(pieces) == 0 {
		return
	}
	edit = pieces_edit(source, pieces[:], allocator)
	// The blocks say what they said, and the blocks at their sides are
	// what they were; body text takes the later blocks of an item out
	// of the list with it.
	if !edit_keeps_blocks(doc, first, last, edit, depths = false, lists = style == .None) {
		delete(edit.text, allocator)
		return {}, 0, 0, false
	}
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
	whole_items := first < last && fb.list_depth <= 1 && lb.list_depth <= 1 && (fb.list_depth == 0 || fb.marker != .None)
	in_item := (fb.list_depth > 0 || lb.list_depth > 0) && !whole_items
	// The ">" at `mark` goes, with one space after it, and with what
	// is before it from `lead`.
	unquote :: proc(pieces: ^[dynamic]Piece, source: []u8, lead, mark, limit: int) {
		space := mark + 1 < limit && source[mark + 1] == ' '
		append(pieces, Piece{lead, mark - lead + (space ? 2 : 1), ""})
	}
	if !on || !in_item {
		for line := start; line <= end; {
			stop, next := line_at(source, line)
			stop = min(stop, end)
			if on {
				append(&pieces, Piece{line, 0, stop > line ? "> " : ">"})
			} else {
				// The ">" can be after the marks of list items: a quote
				// in an item ("- > abc").
				mark := line
				for {
					for mark < stop && (source[mark] == ' ' || source[mark] == '\t') {
						mark += 1
					}
					item_end, _, is_mark := list_mark_at(source, mark, stop)
					if !is_mark || item_end >= stop || (source[item_end] != ' ' && source[item_end] != '\t') {
						break
					}
					mark = item_end
				}
				if mark < stop && source[mark] == '>' {
					// The spaces before the ">" of a quote of the page
					// are of the quote: with them left, code in the
					// quote would have more spaces.
					lead := mark
					if fb.list_depth == 0 && lb.list_depth == 0 && mark - line <= 3 && blank(source[line:mark]) {
						lead = line
					}
					unquote(&pieces, source, lead, mark, stop)
				}
			}
			if stop >= end || next <= line {
				break
			}
			line = next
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
					unquote(&pieces, source, mark, mark, text)
					break
				}
			}
		}
	}
	if len(pieces) == 0 {
		return
	}
	edit = pieces_edit(source, pieces[:], allocator)
	if !edit_keeps_blocks(doc, first, last, edit, depths = false) {
		delete(edit.text, allocator)
		return {}, 0, 0, false
	}
	return edit, pieces_moved(pieces[:], from, true), pieces_moved(pieces[:], to, true), true
}

// All of a link in the source, and its text between the marks. An
// address that is a link with no marks of a text ("<https://x.y>",
// and an address alone) has no marks in its pair: all of it is the
// element of the parser, and its text is the address.
link_bounds :: proc(source: []u8, p: Pair) -> (from, to, text_from, text_to: int) {
	if p.open < p.open_end || p.close < p.close_end {
		return p.open, p.close_end, p.open_end, p.close
	}
	from, to = p.from, p.to
	text_from, text_to = from, to
	if to - from >= 2 && source[from] == '<' && source[to - 1] == '>' {
		text_from, text_to = from + 1, to - 1
	}
	return
}

// The link that all of a range of the source is in. A caret is in a
// link only between its two ends: at an end, it is beside the link.
link_around :: proc(source: []u8, pairs: []Pair, from, to: int) -> (link: Pair, ok: bool) {
	for p in pairs {
		if p.style != .Link || p.close < 0 {
			continue
		}
		if a, b, _, _ := link_bounds(source, p); a <= from && to <= b && (from < to || (a < from && to < b)) {
			return p, true
		}
	}
	return
}

// The end of the code in a text whose first run of backticks is at
// `at`: after the next run of as many. With no such run, the end of
// the first run, which is text then; `code` says which.
@(private = "file")
code_end :: proc(text: []u8, at: int) -> (end: int, code: bool) {
	run := at
	for run < len(text) && text[run] == '`' {
		run += 1
	}
	for i := run; i < len(text); {
		if text[i] != '`' {
			i += 1
			continue
		}
		j := i
		for j < len(text) && text[j] == '`' {
			j += 1
		}
		if j - i == run - at {
			return j, true
		}
		i = j
	}
	return run, false
}

// True for a character that a backslash before it makes text of.
@(private = "file")
escapable :: proc(c: u8) -> bool {
	return (c >= '!' && c <= '/') || (c >= ':' && c <= '@') || (c >= '[' && c <= '`') || (c >= '{' && c <= '~')
}

// The text of a link for the popover, from its source. It is Markdown
// still: the marks of a style, code, an image, and each backslash that
// makes text of a mark stay, so `link_source` gives the same source
// again. Only the backslash before a "|" in a table goes, which
// `link_source` puts back.
link_label :: proc(text: []u8, in_table: bool, out: ^[dynamic]u8) {
	for i := 0; i < len(text); i += 1 {
		if text[i] == '`' {
			end, _ := code_end(text, i)
			append(out, ..text[i:end])
			i = end - 1
			continue
		}
		if text[i] == '\\' && i + 1 < len(text) && escapable(text[i + 1]) {
			// The two are one character of the text.
			i += 1
			if !(in_table && text[i] == '|') {
				append(out, '\\')
			}
		}
		append(out, text[i])
	}
}

// The text that the popover of a link shows for a range of a block:
// the source of the range, or with `label` the text of a link as a
// reader types it (`link_label`). A range over more than one line has
// one space for each line break, and no mark of a quote or of a list
// item that a later line starts with: the text is made from the lines
// of the block as the parser gives them.
link_text :: proc(doc: ^Document, block, from, to: int, label: bool, out: ^[dynamic]u8) {
	in_table := block_at(doc, block).kind == .Table
	add :: proc(text: []u8, label, in_table: bool, out: ^[dynamic]u8) {
		if label {
			link_label(text, in_table, out)
		} else {
			append(out, ..text)
		}
	}
	if in_table || !strings.contains_any(string(doc.source[from:to]), "\r\n") {
		add(doc.source[from:to], label, in_table, out)
		return
	}
	// The lines of the range with a line break between them, then one
	// space for each line break. Code can go over a line break, so it
	// is found in all of the text: a backslash at the end of a line
	// is a line break only when it is not in code, and no text then.
	lines := block_lines(doc, block)
	defer delete(lines)
	joined := make([dynamic]u8, context.temp_allocator)
	for l in lines {
		if a, b := max(from, l.start), min(to, l.end); a < b {
			if len(joined) > 0 {
				append(&joined, '\n')
			}
			append(&joined, ..doc.source[a:b])
		}
	}
	text := make([dynamic]u8, context.temp_allocator)
	for i := 0; i < len(joined); i += 1 {
		switch c := joined[i]; c {
		case '`':
			end, _ := code_end(joined[:], i)
			for ch in joined[i:end] {
				append(&text, ch == '\n' ? ' ' : ch)
			}
			i = end - 1
		case '\\':
			if i + 1 < len(joined) && joined[i + 1] != '\n' {
				append(&text, c, joined[i + 1])
				i += 1
			} else if i + 1 == len(joined) {
				append(&text, c)
			}
		case '\n':
			append(&text, ' ')
		case:
			append(&text, c)
		}
	}
	add(text[:], label, in_table, out)
}

// The matching "]" of the "[" at `at` in the text of a link, with no
// look into code and at a character after a backslash.
@(private = "file")
bracket_end :: proc(label: string, at: int, open: u8 = '[', close: u8 = ']') -> (end: int, ok: bool) {
	depth := 0
	for i := at; i < len(label); i += 1 {
		switch label[i] {
		case '\\':
			i += 1
		case '`':
			run, _ := code_end(transmute([]u8)label, i)
			i = run - 1
		case '\n', '\r':
			return
		case open:
			depth += 1
		case close:
			depth -= 1
			if depth == 0 {
				return i, true
			}
		}
	}
	return
}

// True for what is between the "(" and the ")" of a link or an image:
// an address with no space in it, and after it a title in quotes or
// nothing.
@(private = "file")
target_fits :: proc(inside: string) -> bool {
	inside := strings.trim_space(inside)
	space := strings.index_any(inside, " \t")
	if space < 0 {
		return true
	}
	title := strings.trim_space(inside[space:])
	return len(title) >= 2 && (title[0] == '"' || title[0] == '\'') && title[len(title) - 1] == title[0]
}

// The text of a link as its source. Code, an image, and a backslash
// with the character that it makes text of are as the text has them.
// A link in the text is its text only (a link has no link in it). Each
// other "[" and "]" gets a backslash, and so do a backslash at the end
// and a "`" with no end, which would end the text or start code that
// ends after the link. `in_table`: a "|" would end the cell.
@(private = "file")
link_label_source :: proc(label: string, in_table: bool, out: ^[dynamic]u8) {
	for i := 0; i < len(label); i += 1 {
		switch c := label[i]; c {
		case '`':
			end, code := code_end(transmute([]u8)label, i)
			for j in i ..< end {
				if !code || (in_table && label[j] == '|' && label[j - 1] != '\\') {
					append(out, '\\')
				}
				append(out, label[j])
			}
			i = end - 1
		case '\\':
			append(out, c)
			if i + 1 == len(label) {
				append(out, c)
			} else if escapable(label[i + 1]) {
				i += 1
				append(out, label[i])
			}
		case '[':
			// An image or a link: "[", its text, "](", its target, ")".
			// Not with words in the place of the target: that is
			// text ("[b](not an address)").
			if close, has := bracket_end(label, i); has && close + 1 < len(label) && label[close + 1] == '(' {
				if end, whole := bracket_end(label, close + 1, '(', ')'); whole && target_fits(label[close + 2:end]) {
					if i > 0 && label[i - 1] == '!' {
						for j in i ..= end {
							if in_table && label[j] == '|' && label[j - 1] != '\\' {
								append(out, '\\')
							}
							append(out, label[j])
						}
					} else {
						link_label_source(label[i + 1:close], in_table, out)
					}
					i = end
					continue
				}
			}
			append(out, '\\', c)
		case ']':
			append(out, '\\', c)
		case '|':
			if in_table {
				append(out, '\\')
			}
			append(out, c)
		case '\r', '\n':
			// One space for a line break.
			if i == 0 || (label[i - 1] != '\r' && label[i - 1] != '\n') {
				append(out, ' ')
			}
		case:
			append(out, c)
		}
	}
}

// The source of a link with a text and a target, as the link command
// writes it. A text with nothing in it is the target. The text is
// Markdown (`link_label_source`). The bytes that would end the target
// are escaped: a space, "<", ">", "\\", "(", and ")" in the
// target, as the numbers of an address, and the "&" of an entity gets
// a backslash. `in_table`: a "|" would end the cell.
// False for a target with nothing in it or with a line break.
link_source :: proc(label, target: string, in_table: bool, out: ^[dynamic]u8) -> bool {
	target := strings.trim_space(target)
	if target == "" || strings.contains_any(target, "\r\n") {
		return false
	}
	append(out, '[')
	link_label_source(label == "" ? target : label, in_table, out)
	append(out, "](")
	hex := "0123456789ABCDEF"
	for i := 0; i < len(target); i += 1 {
		switch c := target[i]; c {
		case ' ', '\t', '<', '>', '\\', '(', ')':
			append(out, '%', hex[c >> 4], hex[c & 15])
		case '|':
			if in_table {
				append(out, "%7C")
			} else {
				append(out, c)
			}
		case '&':
			// Not the start of an entity ("&amp;"), which the parser
			// would make another character of.
			end := i + 1
			for end < len(target) && (target[end] == '#' || (target[end] >= '0' && target[end] <= '9') || (target[end] | 0x20 >= 'a' && target[end] | 0x20 <= 'z')) {
				end += 1
			}
			if end > i + 1 && end < len(target) && target[end] == ';' {
				append(out, '\\')
			}
			append(out, c)
		case:
			append(out, c)
		}
	}
	append(out, ')')
	return true
}

// The edit that puts a link in the place of a range of a block: the
// range is the text that was selected, a caret, or all of a link that
// gets another text and target. `pairs` are the marks of the block.
// `after` is the end of the link. `ok` is false with no edit: a target
// that `link_source` does not take, a range that has a part of a link
// or is in one (a link has no link in it), a range that cuts another
// element or a mark, and a range in code.
link_edit :: proc(source: []u8, pairs: []Pair, label, target: string, from, to: int, in_table: bool, allocator := context.allocator) -> (edit: Edit, after: int, ok: bool) {
	if from < 0 || to < from || to > len(source) {
		return
	}
	for p in pairs {
		if p.line {
			// The mark of a line is no text of it.
			if from < p.open_end && (to > p.open || from >= p.open) {
				return
			}
			continue
		}
		if p.close < 0 {
			continue
		}
		open, close_end, open_end, close := p.open, p.close_end, p.open_end, p.close
		if p.style == .Link {
			open, close_end, open_end, close = link_bounds(source, p)
		}
		around := from <= open && to >= close_end
		apart := to <= open || from >= close_end
		inside := from >= open_end && to <= close
		if !around && !apart && (p.style == .Link || !inside) {
			return
		}
		if inside && (p.whole || p.style == .Code) {
			return
		}
	}
	text := make([dynamic]u8, allocator)
	// A "!" before the link would make an image of it: it gets a
	// backslash, when it has none.
	start := from
	slashes := 0
	for from - 2 - slashes >= 0 && source[from - 2 - slashes] == '\\' {
		slashes += 1
	}
	if from > 0 && source[from - 1] == '!' && slashes % 2 == 0 {
		start = from - 1
		append(&text, "\\!")
	}
	// A backslash before the link that is text would make text of the
	// "[" of the link: it gets a backslash, and is that text still.
	slashes = 0
	for from - 1 - slashes >= 0 && source[from - 1 - slashes] == '\\' {
		slashes += 1
	}
	if slashes % 2 == 1 {
		append(&text, '\\')
	}
	if !link_source(label, target, in_table, &text) {
		delete(text)
		return
	}
	return {start, to, string(text[:])}, start + len(text), true
}

// A piece for each indent of code by its indent in the lines from
// `start` to `end`: four spaces, or a tab after fewer.
@(private = "file")
indents_gone :: proc(pieces: ^[dynamic]Piece, source: []u8, start, end: int) {
	for line := start; line < end; {
		stop, next := line_at(source, line)
		at := line
		for at < stop && at - line < 4 && source[at] == ' ' {
			at += 1
		}
		if at < stop && at - line < 4 && source[at] == '\t' {
			at += 1
		}
		if at > line && !blank(source[line:stop]) {
			append(pieces, Piece{line, at - line, ""})
		}
		if next <= line {
			break
		}
		line = next
	}
}

// The edit that makes code in a fence of the blocks from `first` to
// `last`, with a language (the empty name for none), and the offsets
// `from` and `to` after it. The lines of the blocks, as the source has
// them with their marks and the empty lines between them, are the
// lines of the code; code by its indent loses the indent. One block
// that is code in a fence gets the language (`language_edit`). `ok` is
// false with no edit: a name that the line of a fence cannot have, the
// language that the code has, a block in a quote or in a list, a block
// that is no paragraph, no heading, and no code, a line between two of
// the blocks that is no block (the definition of a link), and lines
// that are not
// one block of code after it or change a block at their side.
code_edit :: proc(doc: ^Document, first, last: int, language: string, from, to: int, allocator := context.allocator) -> (edit: Edit, from_after, to_after: int, ok: bool) {
	source := doc.source
	if b := block_at(doc, first); first == last && b.kind == .Code && b.fenced {
		e := language_edit(doc, first, language) or_return
		moved :: proc(e: Edit, at: int) -> int {
			return at >= e.end ? at + len(e.text) - (e.end - e.start) : min(at, e.start)
		}
		return {e.start, e.end, strings.clone(e.text, allocator)}, moved(e, from), moved(e, to), true
	}
	language_fits(language, '`') or_return
	start, end := block_start(doc, first), content_end(doc, last)
	pieces := make([dynamic]Piece, context.temp_allocator)
	nl := line_ending(source)
	// Three "`", or one more than the longest run of them in the lines.
	fence := strings.repeat("`", max(3, backticks_in(source[start:end]) + 1), context.temp_allocator)
	append(&pieces, Piece{start, 0, strings.concatenate({fence, language, nl}, context.temp_allocator)})
	for i in first ..= last {
		b := block_at(doc, i)
		if b.quote_depth > 0 || b.list_depth > 0 || b.card || (b.kind != .Paragraph && b.kind != .Heading && b.kind != .Code) {
			return
		}
		// Between two blocks are empty lines only. Another line there
		// is no block (the definition of a link, raw HTML): as code
		// it would not be what the rest of the document reads.
		if i < last {
			gap := block_start(doc, i) + int(b.lines)
			for line := gap; line < block_start(doc, i + 1); {
				stop, next := line_at(source, line)
				if !blank(source[line:stop]) {
					return
				}
				if next <= line {
					break
				}
				line = next
			}
		}
		// Code in a fence keeps its lines as they are, with its fence.
		if b.kind == .Code && !b.fenced {
			indents_gone(&pieces, source, block_start(doc, i), content_end(doc, i))
		}
	}
	// The offsets are in the code: before its closing fence, also for
	// a selection that ends at the start of the next block.
	from, to := clamp(from, start, end), clamp(to, start, end)
	lines := len(pieces)
	append(&pieces, Piece{end, 0, strings.concatenate({nl, fence}, context.temp_allocator)})
	edit = pieces_edit(source, pieces[:], allocator)
	if !edit_makes(doc, first, last, edit, .Code) {
		delete(edit.text, allocator)
		return {}, 0, 0, false
	}
	return edit, pieces_moved(pieces[:lines], from, true), pieces_moved(pieces[:lines], to, true), true
}

// The edit that makes text of the lines of a block of code, and the
// offsets `from` and `to` after it: the two lines of its fence go, or
// the indent of each line of code by its indent. The lines are read as
// Markdown then, so they can be other blocks than paragraphs. `ok` is
// false with no edit: a block that is no code, code in a quote or in a
// list, and lines that change a block at their side as text (a line
// that opens a fence with no end).
uncode_edit :: proc(doc: ^Document, block: int, from, to: int, allocator := context.allocator) -> (edit: Edit, from_after, to_after: int, ok: bool) {
	source := doc.source
	b := block_at(doc, block)
	if b.kind != .Code || b.card || b.quote_depth > 0 || b.list_depth > 0 {
		return
	}
	pieces := make([dynamic]Piece, context.temp_allocator)
	if b.fenced {
		open := fence_start(doc, block)
		_, next := line_at(source, open)
		if line, line_end, closed := code_close(doc, block); !closed {
			append(&pieces, Piece{open, next - open, ""})
		} else if line <= next {
			// No line of code: an empty line stays.
			append(&pieces, Piece{open, line_end - open, ""})
		} else {
			append(&pieces, Piece{open, next - open, ""})
			close := break_before(source, line)
			append(&pieces, Piece{close, line_end - close, ""})
		}
	} else {
		indents_gone(&pieces, source, block_start(doc, block), content_end(doc, block))
	}
	if len(pieces) == 0 {
		return
	}
	edit = pieces_edit(source, pieces[:], allocator)
	if !edit_keeps_sides(doc, block, edit) {
		delete(edit.text, allocator)
		return {}, 0, 0, false
	}
	return edit, pieces_moved(pieces[:], from, false), pieces_moved(pieces[:], to, false), true
}

// Default headers for callers that do not supply localized values.
DEFAULT_TABLE_HEADINGS :: [2]string{"Column 1", "Column 2"}

// The edit that puts a new table after a block, and the range of the
// text of its first cell after it: two columns with a text in the first
// row, and one row with none. `at` is where it comes: the end of the
// last line of the block, or an empty line after it (an empty
// paragraph). The table is a block of its own, with an empty line
// before it and after it. `ok` is false with no edit: a table that
// would be in a quote or in a list, and a place where it changes a
// block at its side (between two items of a list in a list).
table_edit :: proc(doc: ^Document, block, at: int, headings := DEFAULT_TABLE_HEADINGS, allocator := context.allocator) -> (edit: Edit, from_after, to_after: int, ok: bool) {
	source := doc.source
	// A line with text after the place would be a row of the table.
	stop, next := line_at(source, at)
	if stop > at {
		return
	}
	nl := line_ending(source)
	out := strings.builder_make(allocator)
	if line := line_start(source, at); line < at {
		strings.write_string(&out, nl)
		strings.write_string(&out, nl)
	} else if before := break_before(source, line); before < line && !blank(source[line_start(source, before):before]) {
		strings.write_string(&out, nl)
	}
	first := at + strings.builder_len(out) + len("| ")
	strings.write_string(&out, "| ")
	strings.write_string(&out, headings[0])
	strings.write_string(&out, " | ")
	strings.write_string(&out, headings[1])
	strings.write_string(&out, " |")
	strings.write_string(&out, nl)
	strings.write_string(&out, "| --- | --- |")
	strings.write_string(&out, nl)
	strings.write_string(&out, "|  |  |")
	// An empty line stays between the table and a line with text.
	if next < len(source) {
		if after, _ := line_at(source, next); !blank(source[next:after]) {
			strings.write_string(&out, nl)
		}
	}
	edit = {at, at, strings.to_string(out)}
	if doc.count > 0 && !edit_makes(doc, block, block, edit, .Table, keeps = true) {
		strings.builder_destroy(&out)
		return {}, 0, 0, false
	}
	return edit, first, first + len(headings[0]), true
}
