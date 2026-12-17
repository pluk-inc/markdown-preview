package document

// The rules of the keys for an editor that shows the source as it is
// (the view of the source): Return goes on with a list, a quote, or the
// indent of code, and a bracket that is typed gets the one that closes
// it. The page has other rules (`line_break`): there the marks do not
// show, and Return makes paragraphs.

import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

// What Return puts into the source at an offset, where, and where the
// caret is after it:
//
// - At the end of the line of a fence with no closing fence, and an
//   empty line or no line after it: an empty line and the closing
//   fence, with the caret in the line.
// - In code, a line break with what the line of the caret starts with
//   (its indent, the marks of a quote).
// - In the first line of a list item, after its mark: a line break and
//   the mark of the next item (a number one higher, a task that is not
//   done). The text after the caret is the text of the new item.
// - In a list item with no text, and in a line of a quote with no text:
//   the mark goes (the marks of the quotes that a list is in stay).
//   Return two times ends a list.
// - In each other line of text: a line break, and the indent and the
//   marks of quotes that the line starts with.
//
// `text` is memory of `allocator`, the caller's to delete, also when it
// is empty.
source_break :: proc(doc: ^Document, offset: int, allocator := context.allocator) -> (start, end: int, text: string, caret: int) {
	source := doc.source
	nl := line_ending(source)
	out := strings.builder_make(allocator)
	// A line break at the offset, and what the new line starts with.
	carry :: proc(out: ^strings.Builder, nl: string, lead: []u8, offset: int) -> (int, int, string, int) {
		strings.write_string(out, nl)
		strings.write_bytes(out, lead)
		return offset, offset, strings.to_string(out^), offset + strings.builder_len(out^)
	}
	// A line with only the marks of a quote.
	// With the caret after its last ">": else Return is a line break.
	bare_quote :: proc(source: []u8, line, line_end, caret: int) -> bool {
		if skip_quote_marks(source, line, line_end) != line_end || blank(source[line:line_end]) {
			return false
		}
		return caret >= after_quote_marks(source, line, line_end)
	}
	// The line after a fence is empty (with the marks of the quotes of
	// the fence at most), or there is none: the fence was
	// typed in a line of its own, and the text after it is not its
	// code. (The parser reads all of that text as code, to the end of
	// what the fence is in.)
	fence_alone :: proc(source: []u8, next, quotes: int) -> bool {
		end, _ := line_at(source, next)
		return next >= len(source) || line_lead(source, next, end, quotes) == end
	}
	line := line_start(source, offset)
	line_end, next := line_at(source, line)
	if doc.count == 0 || offset < doc.hidden {
		return carry(&out, nl, nil, offset)
	}
	block, inside := block_of_offset(doc, offset)
	if !inside {
		// In a line of no block: an empty line of a quote, which ends
		// here.
		if line >= doc.hidden && bare_quote(source, line, line_end, offset) {
			return line, line_end, "", line
		}
		return carry(&out, nl, nil, offset)
	}
	b := block_at(doc, block)
	line = max(line, block_start(doc, block))
	if b.kind == .Code {
		if from, to, is_fence := fence_run(source, line, line_end); b.fenced && is_fence && line == fence_start(doc, block) && blank(source[offset:line_end]) {
			// After the fence: the first line of the code, under the
			// fence, also in a list item and in a quote, as the page
			// does it (`typed_fence`). A fence that is open and alone
			// gets its closing fence.
			strings.write_string(&out, nl)
			write_code_lead(&out, doc, block)
			caret = offset + strings.builder_len(out)
			if !b.closed && fence_alone(source, next, b.quote_depth) {
				strings.write_string(&out, nl)
				write_code_lead(&out, doc, block)
				strings.write_bytes(&out, source[from:to])
			}
			return offset, offset, strings.to_string(out), caret
		}
		return carry(&out, nl, source[line:line_lead(source, line, offset, b.quote_depth)], offset)
	}
	if b.kind != .Paragraph && b.kind != .Heading {
		// A rule or a table in a quote: the next line stays in the
		// quote, with the marks of its line.
		lead: []u8
		if b.quote_depth > 0 {
			lead = source[line:min(line_lead(source, line, line_end, b.quote_depth), offset)]
		}
		return carry(&out, nl, lead, offset)
	}
	// What the line starts with: its indent and the marks of its
	// quotes.
	lead := line_lead(source, line, line_end, b.quote_depth)
	if mark_end, _, found := list_mark_at(source, lead, line_end); found && b.marker != .None && line == block_start(doc, block) {
		// An item in a quote in an item ("- > - one", at any depth): the
		// innermost item goes on, in its quotes, under the outer items,
		// whose marks are spaces in the new line ("  > - ").
		for b.list_depth > 1 && b.quote_depth > 0 {
			inner := mark_end + leading_space(source[mark_end:line_end])
			if inner >= line_end || source[inner] != '>' {
				break
			}
			inner = line_lead(source, inner, line_end, b.quote_depth)
			// A mark has a space after it, or ends the line: "+text" is
			// text.
			inner_end, _, inner_found := list_mark_at(source, inner, line_end)
			if !inner_found || (inner_end < line_end && source[inner_end] != ' ' && source[inner_end] != '\t') {
				break
			}
			lead, mark_end = inner, inner_end
		}
		// The first line of a list item. Before its mark: a line
		// before the item. In the marks after it (a task box, the
		// marks of a quote in the item), and right after the mark: a
		// line break there, not a new item with the marks on both
		// sides.
		after := mark_end + leading_space(source[mark_end:line_end])
		prefix_end := after
		if b.marker == .Task_Open || b.marker == .Task_Done {
			if prefix_end + 3 <= line_end && source[prefix_end] == '[' && source[prefix_end + 2] == ']' {
				prefix_end += 3 + leading_space(source[prefix_end + 3:line_end])
			}
		}
		if b.quote_depth > 0 && prefix_end < line_end && source[prefix_end] == '>' {
			prefix_end = line_lead(source, prefix_end, line_end, b.quote_depth)
		}
		if offset < mark_end || (offset >= mark_end && offset < prefix_end && len(b.text.bytes) > 0) {
			return carry(&out, nl, nil, offset)
		}
		if len(b.text.bytes) == 0 {
			// The mark goes; the marks of the quotes of the item stay.
			strings.write_bytes(&out, source[line:after_quote_marks(source, line, lead) > line ? lead : line])
			return line, line_end, strings.to_string(out), line + strings.builder_len(out)
		}
		strings.write_string(&out, nl)
		// The line up to the mark, as `write_code_lead` writes it: the
		// marks of outer items are spaces, each ">" and tab stays.
		for ch in source[line:lead] {
			strings.write_byte(&out, ch == '>' || ch == '\t' ? ch : ' ')
		}
		if !item_mark_at(source, lead, b.marker == .Task_Open || b.marker == .Task_Done, &out) {
			strings.builder_reset(&out)
			return carry(&out, nl, nil, offset)
		}
		// A quote that starts in the item goes on in the new one.
		// (After the spaces of the mark, which can be more than one.)
		if b.quote_depth > 0 && after < line_end && source[after] == '>' {
			strings.write_bytes(&out, source[after:line_lead(source, after, line_end, b.quote_depth)])
		}
		return offset, offset, strings.to_string(out), offset + strings.builder_len(out)
	}
	if b.quote_depth > 0 && bare_quote(source, line, line_end, offset) {
		return line, line_end, "", line
	}
	// Under the text of the line: after its indent and its marks of
	// quotes.
	return carry(&out, nl, source[line:min(lead, offset)], offset)
}

// The offset after the last ">" of a quote mark in source[from:to], or
// `from` when there is none.
@(private = "file")
after_quote_marks :: proc(source: []u8, from, to: int) -> int {
	at := to
	for at > from && source[at - 1] != '>' {
		at -= 1
	}
	return at
}

// What a typed character does when it is a bracket or a quote mark.
Pair_Key :: enum {
	None, // it is typed as each other character
	Pair, // it goes in with the one that closes it, the caret between
	Wrap, // the two go around the text that is selected
	Skip, // the caret steps over the same character, which is there
}

// The character that closes a bracket or a quote mark; 0 for each other
// character.
pair_close :: proc(open: u8) -> u8 {
	switch open {
	case '(':
		return ')'
	case '[':
		return ']'
	case '{':
		return '}'
	case '"', '\'', '`':
		return open
	}
	return 0
}

// The rule for a character that is typed at a range of the source.
// `closers`: how many characters that close are right after the caret
// because a `Pair` put them there, and the caret was not set to a place
// since.
//
// A bracket gets its pair before a space, a bracket that closes, some
// punctuation, and the end of a line. A quote mark also needs a
// character before it that is no letter and no digit (an apostrophe in
// a word is one mark), and no such mark before it (a fence is typed as
// three marks).
pair_typed :: proc(source: []u8, from, to: int, char: u8, closers: int) -> (key: Pair_Key, close: u8) {
	close = pair_close(char)
	if from < to {
		return close != 0 ? .Wrap : .None, close
	}
	if closers > 0 && from < len(source) && source[from] == char && (close == char || char == ')' || char == ']' || char == '}') {
		return .Skip, close
	}
	if close == 0 {
		return .None, 0
	}
	if from < len(source) {
		switch source[from] {
		case ' ', '\t', '\n', '\r', ')', ']', '}', ':', ';', '>', ',', '.':
		case:
			return .None, close
		}
	}
	if close == char && from > 0 {
		// (A letter or a digit of each script; not a dash or other
		// punctuation.)
		// (The base of a letter with a separate accent mark.)
		at := from
		before, size := utf8.decode_last_rune(source[:at])
		for size > 0 && at - size > 0 && unicode.is_grapheme_extend(before) {
			at -= size
			before, size = utf8.decode_last_rune(source[:at])
		}
		if before == rune(char) || before == '_' || unicode.is_letter(before) || unicode.is_digit(before) {
			return .None, close
		}
	}
	return .Pair, close
}

// True for a caret between a bracket and the one that closes it: with
// `closers` there (`pair_typed`), a delete of the first takes the two.
pair_at_caret :: proc(source: []u8, at: int) -> bool {
	return at > 0 && at < len(source) && pair_close(source[at - 1]) == source[at]
}
