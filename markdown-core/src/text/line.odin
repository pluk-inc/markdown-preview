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
