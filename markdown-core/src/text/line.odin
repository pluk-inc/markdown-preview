package text

Line :: struct {
	handle:     Line_Handle,
	para:       ^Paragraph,
	start, end: int, // bytes
	width:      f32, // without the white space at the end
	ascent:     f32,
	descent:    f32,
	// The line was made with no shaping (`line_unshaped`): its width is
	// the one of `Widths`. `line_restore` gives it the numbers of its
	// shaped text.
	unshaped:   bool,
	// The line is justified (`line_justify`): its glyphs are spread over
	// its width.
	justified:  bool,
}

// How many texts the text system shaped on this thread: a test says
// with it that some work shapes a number of texts that does not grow
// with its rows. A number for each thread: a layout shapes on the
// thread that calls it.
@(thread_local)
shaped_texts: int

line_destroy :: proc(line: Line) {
	if line.handle != nil {
		handle_free(line.handle)
	}
}

// Frees the shaped glyphs of a line and keeps its numbers: the range, the
// width, the ascent, and the descent. `line_restore` makes the glyphs
// again; until then the line must not go to a procedure that reads glyphs.
line_release :: proc(line: ^Line) {
	line_destroy(line^)
	line.handle = nil
	line.para = nil
}

// Shapes a released line again. `p` is a paragraph with the same text and
// fonts as the one that the line was broken from. A line that was never
// shaped (`line_unshaped`) gets the numbers of its shaped text.
line_restore :: proc(line: ^Line, p: ^Paragraph) {
	line.handle = handle_make(p, line.start, line.end)
	line.para = p
	if line.unshaped {
		line.width, line.ascent, line.descent = handle_numbers(line.handle)
		line.unshaped = false
	}
	if line.justified {
		// The same glyphs over the same width as before its release.
		line_justify(line, line.width, again = true)
	}
}

// The empty line after `last`, the last line of a paragraph whose text
// ends with a line break: where a caret after that break is, and where
// text that is typed there goes. It has the heights of `last`. False
// when `last` does not end the paragraph.
paragraph_end_line :: proc(p: ^Paragraph, last: Line) -> (line: Line, ok: bool) {
	if p == nil || p.len == 0 || last.end < p.len {
		return
	}
	// A range of no length from the end: a line with no glyph.
	handle := handle_make(p, p.len, p.len)
	if handle == nil {
		return
	}
	return Line{handle = handle, para = p, start = p.len, end = p.len, ascent = last.ascent, descent = last.descent}, true
}

// The left and the right edge of the text from the byte `from` to the
// byte `to` of a line, for text of one direction: from the side of
// `from` that its character starts at, to the side of `to` that the
// character before it ends at. (Where the direction changes, the two
// are one place for `line_x_for_index`: a word of Latin letters in a
// line of Hebrew, with a space on each side, would have no width.)
line_x_span :: proc(line: Line, from, to: int) -> (left, right: f32) {
	first, second := line_x_directed(line, from, to)
	return min(first, second), max(first, second)
}

line_x_directed :: proc(line: Line, from, to: int) -> (start, end: f32) {
	start, _ = line_x_pair_for_index(line, from)
	_, end = line_x_pair_for_index(line, to)
	return
}

@(private)
span_append :: proc(out: ^[dynamic][2]f32, lo, hi: f32) {
	if hi <= lo {
		return
	}
	if len(out) > 0 {
		last := &out[len(out) - 1]
		if lo <= last[1] + 0.5 && hi >= last[0] - 0.5 {
			last[0] = min(last[0], lo)
			last[1] = max(last[1], hi)
			return
		}
	}
	append(out, [2]f32{lo, hi})
}

// The line of the bytes `start` to `end` of a text, with no shaping: a
// released line (`line_release`) with the width of `Widths` and the
// heights of its fonts. `line_restore` shapes it.
line_unshaped :: proc(start, end: int, width, ascent, descent: f32) -> Line {
	return {start = start, end = end, width = width, ascent = ascent, descent = descent, unshaped = true}
}

// True while the line has its shaped glyphs.
line_shaped :: proc(line: Line) -> bool {
	return line.handle != nil
}
