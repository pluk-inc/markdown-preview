// Text: fonts, paragraphs, lines, and glyph bitmaps. This file has the
// types that every backend shares. A backend file (`coretext_darwin.odin`)
// defines `Paragraph`, `Line`, and `Rasterizer` and the procedures on them;
// the rest of the core sees text only through this package.
//
// All text offsets are byte offsets in the UTF-8 string of the paragraph.
package text

import "../base"

// A part of a paragraph that has one font.
Run :: struct {
	start, end: int,
	font:       base.Font,
	// The run is one thing that is no text (a picture), of this size:
	// the line gives it that room and has no glyph to draw for it. Its
	// text is one character.
	object:     Maybe(Object),
	// Room after the last character of the run, in points: the line
	// keeps it free (for the background of inline code).
	after:      f32,
	// Room after each character of the run, and more after each space,
	// in points (the reader's character and word spacing).
	letter:     f32,
	word:       f32,
}

// The color of the text of a line of paper from a byte of its paragraph
// on (`paper_draw_line`), up to the next piece, and how far above the line
// it stands (the number of a footnote).
Color_Piece :: struct {
	start: int,
	color: base.Color,
	raise: f32,
}

// The room of a thing in a line that is no text, in points: how wide it
// is, how far it goes up from the line that the text stands on, and how
// far down.
Object :: struct {
	width, ascent, descent: f32,
}

// One glyph of a laid-out line. The fields have the types that the text
// system of Apple writes (a glyph number of 16 bits, a point of two
// 64-bit numbers, an index of the size of a pointer), so it fills each
// column of `Glyph_Buffer` with one call; the backend checks that they
// are the same. A backend of another system converts into them.
Glyph :: struct {
	id:    u16,
	at:    [2]f64, // points from the line's origin on the baseline; y goes up
	index: int, // byte offset of its character
}

// The glyphs of one laid-out line: a column for each field of a glyph
// (`#soa`), which the text system fills a run at a time with no step
// for each glyph, and the runs of glyphs of one font. A reader goes
// through the runs and reads the columns that it needs. The caller
// keeps one buffer and uses it for every line (`line_glyphs`).
Glyph_Buffer :: struct {
	runs:   [dynamic]Glyph_Run,
	glyphs: #soa[dynamic]Glyph,
}

// The glyphs [first, end) of a buffer: they have one font.
Glyph_Run :: struct {
	font:       base.Font, // owned by the line
	first, end: int,
}

glyph_buffer_destroy :: proc(b: ^Glyph_Buffer) {
	delete(b.runs)
	delete(b.glyphs)
	b^ = {}
}

Font_Kind :: enum {
	Regular,
	Bold,
	Semibold,
	Mono,
}

SUBPIXEL_BINS :: 4

// A glyph drawn by the rasterizer. The pixels are valid until the next
// call. Rows go from the top down.
Bitmap :: struct {
	pixels: [^]u8,
	stride: int, // bytes from one row to the next
	w, h:   int, // px
	left:   int, // px from the pen position to the left edge
	top:    int, // px from the baseline up to the top edge
}
