// Text: fonts, paragraphs, lines, and glyph bitmaps. The files with no
// platform in their name have what every backend shares. A backend file
// (`coretext_darwin.odin`) defines `Paragraph`, `Line_Handle`, and
// `Rasterizer`, and the procedures that ask the text system; the rest of
// the core sees text only through this package.
//
// All text offsets are byte offsets in the UTF-8 string of the paragraph.
package text

import "../base"
import "core:unicode/utf8"

Direction :: enum u8 {
	Natural,
	LTR,
	RTL,
}

reads_left :: proc(s: string) -> bool {
	for i := 0; i < len(s); {
		ch := s[i]
		if ch < 0x80 {
			if (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') {
				return false
			}
			i += 1
			continue
		}
		r, size := utf8.decode_rune_in_string(s[i:])
		i += size
		switch {
		case r == 0x200F || r == 0x061C:
			return true
		case r == 0x200E:
			return false
		case r >= 0x2066 && r <= 0x2068:
			for depth := 1; depth > 0 && i < len(s); {
				inner, inner_size := utf8.decode_rune_in_string(s[i:])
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
		case 0x0591 ..= 0x05BD, 0x05BF, 0x05C1 ..= 0x05C2, 0x05C4 ..= 0x05C5, 0x05C7,
		     0x0600 ..= 0x0607, 0x0609 ..= 0x060A, 0x060C, 0x060E ..= 0x061A,
		     0x064B ..= 0x066C, 0x0670, 0x06D6 ..= 0x06E4, 0x06E7 ..= 0x06ED, 0x06F0 ..= 0x06F9,
		     0x07A6 ..= 0x07B0, 0xFB1E, 0xFD3E ..= 0xFD3F, 0xFEFF:
			continue
		case 0x0590 ..= 0x08FF, 0xFB1D ..= 0xFDFF, 0xFE70 ..= 0xFEFE, 0x10800 ..= 0x10FFF, 0x1E800 ..= 0x1EFFF:
			return true
		case 0x0080 ..= 0x00A9, 0x00AB ..= 0x00B4, 0x00B6 ..= 0x00B9, 0x00BB ..= 0x00BF,
		     0x00D7, 0x00F7, 0x02B9 ..= 0x02FF, 0x0300 ..= 0x036F,
		     0x2000 ..= 0x2BFF, 0x3000 ..= 0x303F, 0xFE00 ..= 0xFE6F,
		     0xFF00 ..= 0xFF20, 0xFF3B ..= 0xFF40, 0xFF5B ..= 0xFF65,
		     0xFFF9 ..= 0xFFFF, 0x1F000 ..= 0x1FAFF:
			continue
		case:
			return false
		}
	}
	return false
}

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

// The width of a text on one line, in a font, in points: as
// `paragraph_natural_width` gives it for a paragraph of that text.
text_width :: proc(s: string, font: base.Font) -> f32 {
	if len(s) == 0 || font == nil {
		return 0
	}
	runs := [1]Run{{start = 0, end = len(s), font = font}}
	p := paragraph_create(s, runs[:])
	defer paragraph_destroy(p)
	return paragraph_natural_width(p)
}

// The two edges of the character that is the bytes `from` to `to` of a
// line, left and right: of the places of a caret before it and after it,
// the two that are nearest to each other. With one place for each they
// are those two; where the direction changes, a caret has a place at the
// end of the other run too, which is no edge of this character.
line_char_edges :: proc(line: Line, from, to: int) -> (left, right: f32) {
	a0, a1 := line_x_pair_for_index(line, from)
	b0, b1 := line_x_pair_for_index(line, to)
	left, right = a0, b0
	for a in ([2]f32{a0, a1}) {
		for b in ([2]f32{b0, b1}) {
			if abs(a - b) < abs(left - right) && a != b {
				left, right = a, b
			}
		}
	}
	return min(left, right), max(left, right)
}
