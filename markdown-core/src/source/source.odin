// The source of a document as an editor of plain text shows it: each line
// of the source is a line of the view, with its number beside it, in the
// font of code, and a line that is wider than the view goes on in the
// next row.
//
// This package knows no Markdown and no block. It reads the bytes of the
// source, which its owner keeps, and makes rows of text from its lines.
// Only the lines near the view are shaped; each other line has the count
// of rows that its length says, until the view comes to it.
package source

import "../base"
import "../text"
import "core:bytes"
import "core:math"
import "core:slice"
import "core:unicode/utf8"

// How the view looks.
Style :: struct {
	face:   base.Font, // the font of code, at any size; the owner's
	size:   f32, // of the text, in points
	zoom:   f32, // of the page: the rooms below are this much larger
	text:   base.Color,
	number: base.Color,
	selection: base.Color, // behind selected text
	find, find_active: base.Color, // behind a match of Find, and behind the one that the reader is at
	band:   base.Color, // behind the line of the caret
	colors: [COLORS]base.Color, // of the looks; one with no alpha is the color of the text
}

// The sizes of the view, in points of a page with no zoom: they are the
// ones of the source mode of the web editor.
ROW :: 1.4 // the height of a row, in sizes of the text
NUMBER_SIZE :: 0.917 // the size of a number of a line, in sizes of the text
TOP :: 8 // above the first line
NUMBER_LEFT :: 14 // left of the numbers
NUMBER_RIGHT :: 10 // between a number and its line
TEXT_LEFT :: 4 // left of the text of a line, after that
TEXT_RIGHT :: 16 // right of the text
BAND_EDGE :: 8 // from the band of the line of the caret to the numbers, and to the text at the right
BAND_RADIUS :: 5 // the corners of that band
HANG_LEAST :: 8 // the rows of a line that hang have room for this many characters, or the line has no hang
DIGITS_LEAST :: 3 // the room of the numbers is for this many digits or more

// The lines are counted in groups of this many, so the height of a line
// is a sum of a part of the groups and of a part of one group, not of
// all lines before it.
@(private)
GROUP :: 256

// A line near the view, shaped: its paragraph and its rows.
@(private)
Kept :: struct {
	para:  ^text.Paragraph,
	rows:  []text.Line,
	spans: []Span, // the looks of its parts, in the order of the text
	// How far right of the first row the rows after it start: under the
	// text after the indent, the mark of a list, or the mark of a quote
	// (`hang_prefix`).
	hang:  f32,
	// The text of the line goes from right to left (`reads_left`): its
	// rows end at the right edge of the room of the text, and the rows
	// after the first one hang from that side.
	rtl:   bool,
}

// The quads of the number of a line in a display list.
@(private)
Number :: struct {
	line, first, count: i32,
}

// How a part of a line looks: its font (bold, italic), a line through
// it, and the number of its color in `Style.colors` (0: the color of
// the text).
Look :: distinct u8
LOOK_BOLD :: Look(1)
LOOK_ITALIC :: Look(2)
LOOK_STRIKE :: Look(4)
LOOK_COLOR :: 3 // the bits of the color start here
COLORS :: 32

look_of_color :: proc(color: int) -> Look {
	return Look(color << LOOK_COLOR)
}

// A part of a line with a look: bytes of the line. A part in no span is
// plain text.
Span :: struct {
	start, end: i32,
	look:       Look,
}

// Gives the spans of a line (its bytes in the text are `start` to
// `end`), in the order of the text, with no two that overlap.
Spans_Of :: #type proc(user: rawptr, start, end: int, out: ^[dynamic]Span)

View :: struct {
	text:        []u8, // the source; the owner's
	style:       Style,
	width:       f32, // of the view
	past_end:    f32, // empty room below the last line
	// Where each line starts in the source. A line ends before the line
	// break that the next one starts after; the text after the last line
	// break is a line too, also when it is empty.
	starts:      [dynamic]u32,
	// How many rows each line has: of its shaped text for a line that
	// was shaped at this width, a guess from its length for each other.
	rows:        [dynamic]u32,
	groups:      [dynamic]u32, // the rows of each `GROUP` lines
	total:       int, // rows of all lines
	// The height of the page that the top of the view's content is at.
	// It moves when lines above the reader get another count of rows, so
	// the scroll position of the host shows the same text.
	origin:      f64,
	// The lines that have their shaped text: the ones from `kept_first`
	// on, with no line left out. A frame shapes the lines that it needs
	// (`lay_out`) and lets the far ones go (`keep`).
	kept:        [dynamic]Kept,
	kept_first:  int,
	// From the style and the width.
	// The fonts of the text at its size, by the bits `LOOK_BOLD` and
	// `LOOK_ITALIC` of a look (0: plain text); the view's own. Each has the width of `font` for a character.
	fonts:       [4]base.Font,
	// Who gives the looks of a line; nil for plain text. The owner sets
	// them after `begin`, before a line is shaped.
	spans_of:    Spans_Of,
	user:        rawptr,
	number_font: base.Font, // of the numbers of the lines
	row:         f32, // the height of a row
	to_baseline: f32, // from the top of a row to the line that its text stands on
	bar:         f32, // the height of the bar of a caret: of the text, not of the row
	cell:        f32, // the width of a character of the font
	number_cell: f32, // the width of a digit of a number
	digits:      [10]u16, // the glyphs of the digits
	text_x:      f32, // where the text of a line starts
	// The line of the caret, whose number has the color of the text and
	// which has a band behind it; -1 for none. The owner's
	// (`set_active`).
	active:      int,
	// Where the quads of the number of each line are in the display
	// list that `display` made last, in the order of the lines.
	numbers:     [dynamic]Number,
	room:        f32, // the width that a row of text has
}

// A place in the view: a row of text, and how far below its top. The
// row is known by its first byte in the source, so it is the same text
// at each width, where a line has other rows.
Place :: struct {
	offset: int, // of the row; of its line for a line with no shaped text
	below:  f64,
	y:      f64, // the height of the page that the place was at
}

destroy :: proc(v: ^View) {
	forget(v, 0, len(v.kept))
	delete(v.kept)
	delete(v.starts)
	delete(v.rows)
	delete(v.numbers)
	delete(v.groups)
	fonts_release(v)
	text.font_release(v.number_font)
	v^ = {}
}

// Starts the view of a text at a width, from its top. `past_end`: how
// much empty room the page has below the last line.
begin :: proc(v: ^View, source: []u8, style: Style, width, past_end: f32) {
	fonts_release(v)
	text.font_release(v.number_font)
	for &font, look in v.fonts {
		font = text.font_sized(style.face, style.size, italic = Look(look) & LOOK_ITALIC != 0, semibold = Look(look) & LOOK_BOLD != 0)
	}
	v.number_font = text.font_sized(style.face, style.size * NUMBER_SIZE)
	v.style, v.width, v.past_end = style, width, past_end
	v.origin = 0
	v.active = -1
	v.row = math.round(ROW * style.size)
	// The text stands in the middle of the height of its row.
	ascent, descent, _ := text.font_metrics(v.fonts[0])
	v.to_baseline = (v.row - (ascent + descent)) / 2 + ascent
	v.bar = min(ascent + descent, v.row)
	v.cell = max(text.text_width("0", v.fonts[0]), 1)
	v.number_cell = text.text_width("0", v.number_font)
	for &glyph, digit in v.digits {
		glyph = text.font_glyph(v.number_font, rune('0' + digit))
	}
	set_text(v, source)
}

@(private)
fonts_release :: proc(v: ^View) {
	for &font in v.fonts {
		text.font_release(font)
		font = nil
	}
}

// Takes another text, or the same text at another place of the memory.
// Each line gets its count of rows again.
set_text :: proc(v: ^View, source: []u8) {
	v.text = source
	clear(&v.starts)
	append(&v.starts, 0)
	line_starts(source, 0, len(source), &v.starts)
	v.text_x = text_start(v)
	guess_rows(v)
}

// The starts of the lines that start in a range of the text: each one
// after a line break in it.
@(private)
line_starts :: proc(source: []u8, from, to: int, out: ^[dynamic]u32) {
	for at := from; at < to; {
		found := bytes.index_byte(source[at:to], '\n')
		if found < 0 {
			break
		}
		at += found + 1
		append(out, u32(at))
	}
}

// Where the text of a line starts: after the room of the numbers, which
// is of the count of the lines.
@(private)
text_start :: proc(v: ^View) -> f32 {
	digits := DIGITS_LEAST
	for n := len(v.starts); n >= 1000; n /= 10 {
		digits += 1
	}
	return (NUMBER_LEFT + NUMBER_RIGHT + TEXT_LEFT) * v.style.zoom + f32(digits) * v.number_cell
}

// Another width or another room below the end, with the same text.
resize :: proc(v: ^View, width, past_end: f32) {
	v.past_end = past_end
	if width != v.width {
		v.width = width
		guess_rows(v)
	}
}

// Each line gets the count of rows that its length says, in the room
// that the width leaves for text: its bytes as characters of one width.
// A line with text of more bytes for a character gets too many, until
// it is shaped. No line keeps its shaped text.
@(private)
guess_rows :: proc(v: ^View) {
	forget(v, 0, len(v.kept))
	v.room = max(v.width - v.text_x - TEXT_RIGHT * v.style.zoom, v.cell)
	count := len(v.starts)
	non_zero_resize(&v.rows, count)
	resize_dynamic_array(&v.groups, (count + GROUP - 1) / GROUP)
	slice.zero(v.groups[:])
	in_row := max(int(v.room / v.cell), 1)
	v.total = 0
	for i in 0 ..< count {
		rows := guess(v, i, in_row)
		v.rows[i] = rows
		v.groups[i / GROUP] += rows
		v.total += int(rows)
	}
}

// The count of rows that the length of a line says, with `in_row`
// characters in a row.
@(private)
guess :: proc(v: ^View, line, in_row: int) -> u32 {
	start, end := line_range(v, line)
	return u32(max((end - start + in_row - 1) / in_row, 1))
}

line_count :: proc(v: ^View) -> int {
	return len(v.starts)
}

// The bytes of a line, with no line break.
line_range :: proc(v: ^View, line: int) -> (start, end: int) {
	start = int(v.starts[line])
	end = line + 1 < len(v.starts) ? int(v.starts[line + 1]) - 1 : len(v.text)
	if end > start && v.text[end - 1] == '\r' {
		end -= 1
	}
	return
}

// The line that has an offset of the source.
line_of :: proc(v: ^View, offset: int) -> int {
	lo, hi := 0, len(v.starts)
	for hi - lo > 1 {
		mid := (lo + hi) / 2
		if int(v.starts[mid]) <= offset {
			lo = mid
		} else {
			hi = mid
		}
	}
	return lo
}

// The lines from a line on, each with the height of the page that its
// top is at: for a loop down the page.
@(private)
Walk :: struct {
	v:    ^View,
	line: int,
	top:  f64,
}

@(private)
walk_from :: proc(v: ^View, y: f64) -> Walk {
	line, top := line_at(v, y)
	return {v, line, top}
}

// The next line of a walk whose top is above the height `until`. The
// count of rows of the line is read at the step after it, so the body
// of the loop can shape the line.
@(private)
walk_next :: proc(w: ^Walk, until: f64) -> (line: int, top: f64, ok: bool) {
	if w.line >= len(w.v.rows) || w.top >= until {
		return
	}
	line, top = w.line, w.top
	w.line += 1
	return line, top, true
}

@(private)
walk_step :: proc(w: ^Walk) {
	w.top += f64(w.v.rows[w.line - 1]) * f64(w.v.row)
}

@(private)
rows_before :: proc(v: ^View, line: int) -> (rows: int) {
	group := line / GROUP
	for count in v.groups[:group] {
		rows += int(count)
	}
	for count in v.rows[group * GROUP:line] {
		rows += int(count)
	}
	return
}

// The height of the page that the top of a line is at.
line_top :: proc(v: ^View, line: int) -> f64 {
	return v.origin + f64(TOP * v.style.zoom) + f64(rows_before(v, line)) * f64(v.row)
}

// The line at a height of the page, and the height of its top: the
// first line for a height above it, the last one for a height below it.
line_at :: proc(v: ^View, y: f64) -> (line: int, top: f64) {
	first := v.origin + f64(TOP * v.style.zoom)
	row := clamp(int(math.floor((y - first) / f64(v.row))), 0, max(v.total - 1, 0))
	before := 0
	group := 0
	for group < len(v.groups) - 1 && before + int(v.groups[group]) <= row {
		before += int(v.groups[group])
		group += 1
	}
	line = group * GROUP
	for line < len(v.rows) - 1 && before + int(v.rows[line]) <= row {
		before += int(v.rows[line])
		line += 1
	}
	return line, first + f64(before) * f64(v.row)
}

// The height of the content: the page is from `origin` to this much
// below it.
content_height :: proc "contextless" (v: ^View) -> f64 {
	return f64(TOP * v.style.zoom) + f64(v.total) * f64(v.row) + f64(v.past_end)
}

// The place of a reader whose view shows the page from the height y down.
take_place :: proc(v: ^View, y: f64) -> Place {
	line, top := line_at(v, y)
	start, _ := line_range(v, line)
	below := y - top
	if kept := kept_of(v, line); kept != nil && len(kept.rows) > 0 {
		row := clamp(int(below / f64(v.row)), 0, len(kept.rows) - 1)
		return {start + kept.rows[row].start, below - f64(row) * f64(v.row), y}
	}
	return {start, below, y}
}

// Moves the top of the page so that a place is at the height it had.
// A place in a row after the first one of its line shapes that line to
// find the row, and gives the line the count of its rows. The kept
// lines stay as they are: the place can be far from them (the lines at
// the end of the text are laid out with the reader's place as the
// anchor).
restore_place :: proc(v: ^View, place: Place) {
	line := line_of(v, clamp(place.offset, 0, len(v.text)))
	start, _ := line_range(v, line)
	below := place.below
	if byte := place.offset - start; byte > 0 {
		kept, own := rows_of(v, line)
		defer rows_end(kept, own)
		if own {
			set_rows(v, line, len(kept.rows))
		}
		below += f64(row_with(kept.rows, byte, false)) * f64(v.row)
	}
	// Not below the end of its line, which can have fewer rows now.
	below = min(below, f64(int(v.rows[line])) * f64(v.row))
	v.origin += place.y - (line_top(v, line) + below)
}

// The shaped text of a line; nil for a line that has none now.
@(private)
kept_of :: proc(v: ^View, line: int) -> ^Kept {
	index := line - v.kept_first
	return index >= 0 && index < len(v.kept) ? &v.kept[index] : nil
}

// Frees the shaped text of the kept lines with the numbers `first` to
// before `end` of `kept`: the first ones or the last ones, so the lines
// that stay have no line left out.
@(private)
forget :: proc(v: ^View, first, end: int) {
	for kept in v.kept[first:end] {
		kept_destroy(kept)
	}
	remove_range(&v.kept, first, end)
	if first == 0 {
		v.kept_first += end
	}
}

// Shapes a line that has no shaped text, and gives it the count of its
// rows. The line before the kept ones or the line after them goes with
// them; for each other line the kept ones go first.
@(private)
shape :: proc(v: ^View, line: int) {
	kept := shape_rows(v, line)
	switch {
	case line == v.kept_first + len(v.kept):
		append(&v.kept, kept)
	case line == v.kept_first - 1:
		inject_at(&v.kept, 0, kept)
		v.kept_first = line
	case:
		forget(v, 0, len(v.kept))
		append(&v.kept, kept)
		v.kept_first = line
	}
	set_rows(v, line, len(kept.rows))
}

// The shaped text of a line, which the caller owns.
@(private)
shape_rows :: proc(v: ^View, line: int) -> Kept {
	start, end := line_range(v, line)
	return shape_with(v, start, end, line_spans(v, start, end))
}

// The shaped text of a line with its looks, which it takes.
@(private)
shape_with :: proc(v: ^View, start, end: int, spans: []Span) -> Kept {
	// The fonts of the parts: one run for all of a line with one font.
	runs := make([dynamic]text.Run, 0, 1)
	defer delete(runs)
	at := 0
	for span in spans {
		font := v.fonts[span.look & (LOOK_BOLD | LOOK_ITALIC)]
		if font == v.fonts[0] {
			continue
		}
		if int(span.start) > at {
			append(&runs, text.Run{start = at, end = int(span.start), font = v.fonts[0]})
		}
		if last := len(runs) - 1; last >= 0 && runs[last].font == font && runs[last].end == int(span.start) {
			runs[last].end = int(span.end)
		} else {
			append(&runs, text.Run{start = int(span.start), end = int(span.end), font = font})
		}
		at = int(span.end)
	}
	if at < end - start || len(runs) == 0 {
		append(&runs, text.Run{start = at, end = end - start, font = v.fonts[0]})
	}
	line := v.text[start:end]
	para := text.paragraph_create(string(line), runs[:])
	rows := make([dynamic]text.Line, 0, 1)
	kept := Kept{para = para, spans = spans, rtl = reads_left(line)}
	room := v.room
	for at := 0; at < len(line); {
		row := text.paragraph_next_line(para, at, room) or_break
		append(&rows, row)
		at = row.end
		if len(rows) > 1 || at >= len(line) {
			continue
		}
		// The line goes on in more rows: they start under the text
		// after its prefix, where that is in the first row. A prefix
		// is spaces and marks, each as wide as a character of the
		// font: the shaped text is asked only for one with a tab,
		// which counts as it shows (the question costs as much as the
		// shaping of a short line).
		prefix := hang_prefix(line)
		if prefix == 0 || prefix >= row.end {
			continue
		}
		hang := f32(prefix) * v.cell
		if slice.contains(line[:prefix], '\t') {
			hang = text.line_x_for_index(row, prefix)
			if kept.rtl {
				hang = row.width - hang
			}
		}
		if hang > 0 && v.room - hang >= HANG_LEAST * v.cell {
			kept.hang = hang
			room = v.room - hang
		}
	}
	kept.rows = rows[:]
	return kept
}

// How many bytes at the start of a line are its prefix: the indent, the
// marks of lists (with the box of a task) and the marks of quotes, in
// any order. The rows of a long line start under the text after it.
// None for a line that is all prefix. It reads the bytes of the line
// and not the document: the view shows text, and code that looks like
// an item hangs as an item does. (The rule of the source mode of the web
// editor.)
@(private)
hang_prefix :: proc(line: []u8) -> int {
	blank :: proc(ch: u8) -> bool {
		return ch == ' ' || ch == '\t'
	}
	at := 0
	for at < len(line) && blank(line[at]) {
		at += 1
	}
	for at < len(line) {
		next := at
		switch ch := line[at]; {
		case ch == '>':
			next += 1
			if next < len(line) && blank(line[next]) {
				next += 1
			}
		case ch == '-' || ch == '*' || ch == '+':
			next += 1
		case ch >= '0' && ch <= '9':
			for next < len(line) && next - at < 9 && line[next] >= '0' && line[next] <= '9' {
				next += 1
			}
			if next >= len(line) || (line[next] != '.' && line[next] != ')') {
				return at
			}
			next += 1
		case:
			return at
		}
		if line[at] != '>' {
			// White space after the mark of an item, and then the box
			// of a task with white space after it.
			spaces := next
			for spaces < len(line) && blank(line[spaces]) {
				spaces += 1
			}
			if spaces == next {
				return at
			}
			next = spaces
			if next + 3 < len(line) && line[next] == '[' && (line[next + 1] == ' ' || line[next + 1] == 'x' || line[next + 1] == 'X') && line[next + 2] == ']' && blank(line[next + 3]) {
				next += 4
				for next < len(line) && blank(line[next]) {
					next += 1
				}
			}
		}
		at = next
	}
	return 0
}

// True for a line whose text goes from right to left: its first
// character with a direction is a Hebrew or an Arabic one (or one of
// the other scripts of that direction). The shaped text has the same
// rule for the order of its glyphs.
@(private)
reads_left :: proc(line: []u8) -> bool {
	for i := 0; i < len(line); {
		ch := line[i]
		if ch < 0x80 {
			if (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') {
				return false
			}
			i += 1
			continue
		}
		r, size := utf8.decode_rune(line[i:])
		i += size
		// As the text system finds the direction of a paragraph (the
		// first character with a direction of its own): LRM has one,
		// and RLM (ALM is in the range below); the text of an isolate
		// (LRI, RLI, FSI to its PDI) does not count; a mark of an
		// embedding or an override (LRE … RLO, PDF) has none, as the
		// other signs of its range.
		switch {
		case r == 0x200F:
			return true
		case r == 0x200E:
			return false
		case r >= 0x2066 && r <= 0x2068:
			for depth := 1; depth > 0 && i < len(line); {
				inner, inner_size := utf8.decode_rune(line[i:])
				i += inner_size
				if inner >= 0x2066 && inner <= 0x2068 {
					depth += 1
				} else if inner == 0x2069 {
					depth -= 1
				}
			}
			continue
		}
		switch r {
		case 0x0590 ..= 0x08FF, 0xFB1D ..= 0xFDFF, 0xFE70 ..= 0xFEFF, 0x10800 ..= 0x10FFF, 0x1E800 ..= 0x1EFFF:
			return true
		case 0x00A0 ..= 0x00BF, 0x2000 ..= 0x2BFF, 0x3000 ..= 0x303F, 0xFE00 ..= 0xFE6F, 0xFF00 ..= 0xFF20, 0x1F000 ..= 0x1FAFF:
		// Signs, spaces, arrows, pictures: no direction of their own.
		case:
			return false
		}
	}
	return false
}

// How far right of the start of the text (`View.text_x`) a row of a
// line starts.
@(private)
row_x :: proc(v: ^View, kept: ^Kept, k: int) -> f32 {
	hang := k > 0 ? kept.hang : 0
	if kept.rtl {
		// (The white space at the end of a row is right of its text,
		// past the edge.)
		return v.room - hang - kept.rows[k].width
	}
	return hang
}

// The caret is at an offset of the text (-1: no caret). `glyphs` is the
// display list that `display` made last, or nil for none: the quads of
// the number of the line that the caret was in and of the one that it
// is in now get their colors there. True when the list is another one
// then.
set_active :: proc(v: ^View, offset: int, glyphs: []base.Quad) -> (changed: bool) {
	line := offset >= 0 ? line_of(v, min(offset, len(v.text))) : -1
	if v.active == line {
		return false
	}
	for number in v.numbers {
		color := v.style.number
		switch int(number.line) {
		case line:
			color = v.style.text
		case v.active:
		case:
			continue
		}
		if int(number.first + number.count) > len(glyphs) {
			break
		}
		for &quad in glyphs[number.first:][:number.count] {
			quad.color = color
		}
		changed = true
	}
	v.active = line
	return
}

// The spans of a line from its owner, which the caller owns: in the
// line, in the order of the text, none empty.
@(private)
line_spans :: proc(v: ^View, start, end: int) -> []Span {
	if v.spans_of == nil || end <= start {
		return nil
	}
	spans := make([dynamic]Span, 0, 8)
	v.spans_of(v.user, start, end, &spans)
	if len(spans) == 0 {
		delete(spans)
		return nil
	}
	return spans[:]
}

// The first span that ends after a byte, or the count of the spans.
span_after :: proc(spans: []Span, index: int) -> int {
	lo, hi := 0, len(spans)
	for lo < hi {
		mid := (lo + hi) / 2
		if int(spans[mid].end) <= index {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

// The look of a byte of a line. `at` is where the reader of the spans
// is: the glyphs of a row come in the order of the text for the most
// part.
@(private)
look_at :: #force_inline proc(spans: []Span, index: int, at: ^int) -> Look {
	if at^ >= len(spans) || int(spans[at^].start) > index {
		// Before the span of the last glyph, or between two spans.
		at^ = span_after(spans, index)
	} else {
		for at^ < len(spans) && int(spans[at^].end) <= index {
			at^ += 1
		}
	}
	if at^ < len(spans) && int(spans[at^].start) <= index {
		return spans[at^].look
	}
	return 0
}

// The color of a look.
@(private)
look_color :: #force_inline proc(v: ^View, look: Look) -> base.Color {
	if color := v.style.colors[look >> LOOK_COLOR]; color.a != 0 {
		return color
	}
	return v.style.text
}

// Gives the kept lines in a range of the text their looks again: a
// change of the text at one place can give other lines other looks (a
// fence that opens). A line whose looks are the same keeps its shaped
// text. Not the lines `skip_first` to `skip_last`, which were shaped
// after the change.
@(private)
restyle :: proc(v: ^View, from, to: int, skip_first, skip_last: int) {
	if to <= from || len(v.kept) == 0 {
		return
	}
	first := max(line_of(v, clamp(from, 0, len(v.text))), v.kept_first)
	last := min(line_of(v, clamp(to - 1, 0, len(v.text))), v.kept_first + len(v.kept) - 1)
	for line in first ..= last {
		if line >= skip_first && line <= skip_last {
			continue
		}
		slot := &v.kept[line - v.kept_first]
		start, end := line_range(v, line)
		spans := line_spans(v, start, end)
		if slice.equal(spans, slot.spans) {
			delete(spans)
			continue
		}
		if same_fonts(spans, slot.spans) {
			// Other colors only: the glyphs and the rows are the same.
			delete(slot.spans)
			slot.spans = spans
			continue
		}
		kept_destroy(slot^)
		slot^ = shape_with(v, start, end, spans)
		set_rows(v, line, len(slot.rows))
	}
}

// True when two lists of spans give the same parts of a line the same
// fonts. (Parts that are cut at other places are not the same here: the
// line is then shaped again, which is right too.)
@(private)
same_fonts :: proc(a, b: []Span) -> bool {
	FONT :: LOOK_BOLD | LOOK_ITALIC
	i, j := 0, 0
	for {
		for i < len(a) && a[i].look & FONT == 0 {
			i += 1
		}
		for j < len(b) && b[j].look & FONT == 0 {
			j += 1
		}
		if i == len(a) || j == len(b) {
			return i == len(a) && j == len(b)
		}
		if a[i].start != b[j].start || a[i].end != b[j].end || a[i].look & FONT != b[j].look & FONT {
			return false
		}
		i += 1
		j += 1
	}
}

@(private)
kept_destroy :: proc(kept: Kept) {
	for row in kept.rows {
		text.line_destroy(row)
	}
	delete(kept.rows)
	delete(kept.spans)
	text.paragraph_destroy(kept.para)
}

// Gives a line the count of rows that its shaped text has.
@(private)
set_rows :: proc(v: ^View, line, shaped: int) {
	count := max(shaped, 1) // an empty line is one row with no text
	grew := count - int(v.rows[line])
	v.rows[line] = u32(count)
	v.groups[line / GROUP] = u32(int(v.groups[line / GROUP]) + grew)
	v.total += grew
}

// True when each line between two heights of the page has its shaped
// text.
laid_out :: proc(v: ^View, y0, y1: f64) -> bool {
	walk := walk_from(v, y0)
	for line in walk_next(&walk, y1) {
		if kept_of(v, line) == nil {
			return false
		}
		walk_step(&walk)
	}
	return true
}

// Shapes the lines between two heights of the page that have no shaped
// text. The text at the height `anchor` stays at that height: the top of
// the page moves by what the lines above it grew. True when a line was
// shaped.
lay_out :: proc(v: ^View, y0, y1, anchor: f64) -> (changed: bool) {
	place := take_place(v, anchor)
	// A line that has more rows than its guess moves the lines below it
	// down, and the walk can end before the lines that the range had:
	// with the anchor back at its height, the range is walked again,
	// until it has no line to shape.
	for {
		shaped := false
		first, _ := line_at(v, y0)
		// The lines above the kept ones first, from the kept ones up,
		// when the range reaches the kept ones: so they stay kept.
		if len(v.kept) > 0 && first < v.kept_first && line_top(v, v.kept_first) < y1 {
			for line := v.kept_first - 1; line >= first; line -= 1 {
				shape(v, line)
			}
			shaped = true
		}
		walk := walk_from(v, y0)
		for line in walk_next(&walk, y1) {
			if kept_of(v, line) == nil {
				shape(v, line)
				shaped = true
			}
			walk_step(&walk)
		}
		if !shaped {
			return
		}
		changed = true
		restore_place(v, place)
	}
}

// Keeps the shaped text of the lines between two heights of the page
// only.
keep :: proc(v: ^View, y0, y1: f64) {
	if len(v.kept) == 0 {
		return
	}
	first, _ := line_at(v, y0)
	last, _ := line_at(v, y1)
	if last + 1 < v.kept_first + len(v.kept) {
		forget(v, max(last + 1 - v.kept_first, 0), len(v.kept))
	}
	if first > v.kept_first {
		forget(v, 0, min(first - v.kept_first, len(v.kept)))
	}
}

// The whole pixel of the page for a height of it.
@(private)
pixel :: proc(y: f64, scale: f32) -> f64 {
	return math.round(y * f64(scale))
}

// Makes the quads of the lines between the heights y0 and y1 of the page
// that have their shaped text (`lay_out`). `origin_y` (device pixels) is
// taken from every y. `buffer` is working memory that the caller keeps.
display :: proc(v: ^View, cache: ^text.Glyph_Cache, y0, y1: f64, origin_y: f64, glyphs: ^[dynamic]base.Quad, buffer: ^text.Glyph_Buffer) {
	scale := cache.scale
	fonts: [4]u16
	for &id, look in fonts {
		id = text.font_id(cache, v.fonts[look])
	}
	// A line through text: in the middle of the small letters.
	strike_up := v.style.size * 0.28
	strike := max(math.round(v.style.size / 14 * scale), 1) / scale
	number_font := text.font_id(cache, v.number_font)
	number_right := v.text_x - (NUMBER_RIGHT + TEXT_LEFT) * v.style.zoom
	clear(&v.numbers)
	walk := walk_from(v, y0)
	for line, top in walk_next(&walk, y1) {
		walk_step(&walk)
		kept := kept_of(v, line)
		if kept == nil {
			continue
		}
		baseline := f32(pixel(top + f64(v.to_baseline), scale) - origin_y)
		// The number of the line, beside its first row, with its last
		// digit at the right edge of the room of the numbers.
		x := number_right
		number := line == v.active ? v.style.text : v.style.number
		number_first := len(glyphs)
		for n := line + 1; n > 0; n /= 10 {
			x -= v.number_cell
			if quad, ok := text.glyph_quad(cache, number_font, v.digits[n % 10], x * scale, baseline, number); ok {
				append(glyphs, quad)
			}
		}
		append(&v.numbers, Number{i32(line), i32(number_first), i32(len(glyphs) - number_first)})
		if len(kept.rows) == 0 {
			continue
		}
		// The rows of the line in the range only: a long line has many.
		k0, k1 := rows_in(v, len(kept.rows), top, y0, y1)
		for k in k0 ..= k1 {
			row := kept.rows[k]
			row_top := top + f64(k) * f64(v.row)
			if row_top + f64(v.row) < y0 || row_top > y1 {
				continue
			}
			baseline = f32(pixel(row_top + f64(v.to_baseline), scale) - origin_y)
			row_left := v.text_x + row_x(v, kept, k)
			text.line_glyphs(row, buffer)
			// The spans from the first one of the row on.
			spans := kept.spans[span_after(kept.spans, row.start):]
			span := 0
			for run in buffer.runs {
				// A character that the font of code has no glyph for
				// has the font that the system put in its place.
				fid: u16
				known := false
				for own, look in v.fonts {
					if own == run.font {
						fid, known = fonts[look], true
						break
					}
				}
				if !known {
					fid = text.font_id(cache, run.font)
				}
				#no_bounds_check for g in run.first ..< run.end {
					at := buffer.glyphs.at[g]
					py := at.y == 0 ? baseline : baseline - f32(math.round(at.y * f64(scale)))
					color := v.style.text
					if len(spans) > 0 {
						color = look_color(v, look_at(spans, buffer.glyphs.index[g], &span))
					}
					if quad, ok := text.glyph_quad(cache, fid, buffer.glyphs.id[g], (row_left + f32(at.x)) * scale, py, color); ok {
						append(glyphs, quad)
					}
				}
			}
			for s in spans {
				if int(s.start) >= row.end {
					break
				}
				if s.look & LOOK_STRIKE == 0 {
					continue
				}
				// (The end is left of the start in text that goes from
				// right to left.)
				x0, x1 := text.line_x_span(row, max(int(s.start), row.start), min(int(s.end), row.end))
				if x1 > x0 {
					append(glyphs, rect(row_left + x0, x1 - x0, row_top + f64(v.to_baseline - strike_up), strike, look_color(v, s.look), scale, origin_y))
				}
			}
		}
	}
}
