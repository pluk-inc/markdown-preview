// A formula of math: the LaTeX of one "$…$" or "$$…$$" as a list of what
// to draw. The layout itself is a library (pkg/ratex: the layout of
// KaTeX in Rust, with the sizes of the fonts of KaTeX); this package is
// the only one that calls it. The rest of the core sees a `Formula`:
// glyphs of the fonts of KaTeX, rectangles, and paths, with no system
// call and no text system.
//
// All lengths are in em of the text around the formula. x goes right
// from the left edge of the formula; y goes down from its top edge, and
// the line that the text stands on is at `height`.
package formula

import "../base"
import "core:mem"
import "core:strings"

foreign import lib "system:mdcore_math"

@(default_calling_convention = "c")
foreign lib {
	mdcore_math_layout :: proc(latex: [^]u8, len: uint, display: i32, out: ^[^]u8, out_len: ^uint) -> i32 ---
	mdcore_math_free :: proc(bytes: [^]u8, len: uint) ---
}

// The fonts of KaTeX, in the order of `FONTS` in pkg/ratex/src/lib.rs.
// `Other` is a character that those fonts have not (a letter of
// Chinese in "\text{}"): a font of the system draws it.
Font :: enum u8 {
	AMS_Regular,
	Caligraphic_Regular,
	Fraktur_Regular,
	Fraktur_Bold,
	Main_Bold,
	Main_Bold_Italic,
	Main_Italic,
	Main_Regular,
	Math_Bold_Italic,
	Math_Italic,
	Sans_Serif_Bold,
	Sans_Serif_Italic,
	Sans_Serif_Regular,
	Script_Regular,
	Size1_Regular,
	Size2_Regular,
	Size3_Regular,
	Size4_Regular,
	Typewriter_Regular,
	Caligraphic_Bold, // after the ones of the library: the order is its order

	Other = 255,
}

// The bytes of the font files, in the order of `Font`, in the program:
// the fonts are a part of the layout (its sizes are the sizes of these
// glyphs), not a choice of the host.
FONT_DATA := [?][]u8 {
	#load("../../pkg/ratex/fonts/KaTeX_AMS-Regular.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Caligraphic-Regular.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Fraktur-Regular.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Fraktur-Bold.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Main-Bold.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Main-BoldItalic.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Main-Italic.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Main-Regular.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Math-BoldItalic.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Math-Italic.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_SansSerif-Bold.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_SansSerif-Italic.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_SansSerif-Regular.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Script-Regular.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Size1-Regular.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Size2-Regular.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Size3-Regular.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Size4-Regular.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Typewriter-Regular.ttf"),
	#load("../../pkg/ratex/fonts/KaTeX_Caligraphic-Bold.ttf"),
}

// A color with alpha 0 is the color of the text around the formula
// (`themed`): the formula gave none.
themed :: proc(c: base.Color) -> bool {
	return c.a == 0
}

// One character. `x`, `y` is its pen on the line that it stands on;
// its font has the size `scale` em.
Glyph :: struct {
	font:  Font,
	char:  rune,
	x, y:  f32,
	scale: f32,
	color: base.Color,
}

// A filled rectangle from its top left corner: the line of a fraction,
// a line over a root, the back of "\colorbox". `rule` is a line that is
// one pixel thick at the least, with its bottom edge where it is.
Rect :: struct {
	x, y, w, h: f32,
	color:      base.Color,
	rule:       bool,
}

// One step of a path, as the library writes it.
Command :: base.Step

// A shape that no font has: a tall root, a long brace, an arrow that
// grows. The points of its commands are from (`x`, `y`).
Path :: struct {
	x, y:     f32,
	fill:     bool, // false: a line along the path
	color:    base.Color,
	commands: []Command,
}

Formula :: struct {
	// The box of the formula: `height` above the line that the text
	// stands on, `depth` below.
	width, height, depth: f32,
	glyphs:               []Glyph,
	rects:                []Rect,
	paths:                []Path,
	commands:             []Command, // of all paths
	// Why the formula has no layout ("Undefined control sequence:
	// \foo"), for the reader. Empty for a formula with a layout.
	error:                string,
}

destroy :: proc(f: ^Formula, allocator := context.allocator) {
	delete(f.glyphs, allocator)
	delete(f.rects, allocator)
	delete(f.paths, allocator)
	delete(f.commands, allocator)
	delete(f.error, allocator)
	f^ = {}
}

// The longest LaTeX of one formula that gets a layout: a longer one is
// an error, so a file with one "$" at the start and one at the end
// costs no time.
MAX_SOURCE :: 16 << 10

// The layout of one formula. `display` is the style of "$$…$$" (large
// operators, limits above and below); else the style of "$…$".
// `ok` is false for a formula with an error: `error` has the words.
layout :: proc(latex: string, display: bool, allocator := context.allocator) -> (f: Formula, ok: bool) {
	if len(latex) > MAX_SOURCE {
		f.error = strings.clone("The formula is too long", allocator)
		return
	}
	bytes: [^]u8
	size: uint
	code := mdcore_math_layout(raw_data(latex), uint(len(latex)), i32(display), &bytes, &size)
	defer mdcore_math_free(bytes, size)
	data := bytes[:size]
	if code != 0 {
		f.error = strings.clone(string(data), allocator)
		return
	}
	if !read(&f, data, allocator) {
		destroy(&f, allocator)
		f.error = strings.clone("The layout of the formula has a form that is not known", allocator)
		return
	}
	return f, true
}

// A reader of the bytes of the library: numbers of 4 bytes.
@(private)
Reader :: struct {
	data: []u8,
	at:   int,
	bad:  bool,
}

@(private)
word :: proc(r: ^Reader) -> u32 {
	if r.at + 4 > len(r.data) {
		r.bad = true
		return 0
	}
	v := u32(r.data[r.at]) | u32(r.data[r.at + 1]) << 8 | u32(r.data[r.at + 2]) << 16 | u32(r.data[r.at + 3]) << 24
	r.at += 4
	return v
}

@(private)
number :: proc(r: ^Reader) -> f32 {
	return transmute(f32)word(r)
}

@(private)
color :: proc(r: ^Reader) -> base.Color {
	v := word(r)
	return {u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24)}
}

// Reads the list (its form: pkg/ratex/src/lib.rs). The counts at its
// start give each array its size; a list with more of a kind than it
// said is refused.
@(private)
read :: proc(f: ^Formula, data: []u8, allocator: mem.Allocator) -> bool {
	r := Reader{data = data}
	f.width, f.height, f.depth = number(&r), number(&r), number(&r)
	counts := [4]int{int(word(&r)), int(word(&r)), int(word(&r)), int(word(&r))}
	count := int(word(&r))
	// Counts that the bytes cannot hold are a fault of the form, not a
	// reason to ask for that much memory: an item is 6 numbers at the
	// least, a command 7.
	rest := (len(data) - r.at) / 4
	if r.bad || counts[0] + counts[1] + counts[2] != count || count > rest / 6 || counts[3] > rest / 7 {
		return false
	}
	f.glyphs = make([]Glyph, counts[0], allocator)
	f.rects = make([]Rect, counts[1], allocator)
	f.paths = make([]Path, counts[2], allocator)
	f.commands = make([]Command, counts[3], allocator)
	glyphs, rects, paths, commands: int
	for _ in 0 ..< count {
		switch word(&r) {
		case 0:
			if glyphs == len(f.glyphs) {
				return false
			}
			font, char := word(&r), word(&r)
			f.glyphs[glyphs] = {
				font  = font < len(FONT_DATA) ? Font(font) : .Other,
				char  = rune(char),
				x     = number(&r),
				y     = number(&r),
				scale = number(&r),
				color = color(&r),
			}
			glyphs += 1
		case 1:
			if rects == len(f.rects) {
				return false
			}
			x, y, w, thickness := number(&r), number(&r), number(&r), number(&r)
			// The library gives the middle of the line.
			f.rects[rects] = {x = x, y = y - thickness / 2, w = w, h = thickness, color = color(&r), rule = true}
			rects += 1
		case 2:
			if rects == len(f.rects) {
				return false
			}
			f.rects[rects] = {x = number(&r), y = number(&r), w = number(&r), h = number(&r), color = color(&r)}
			rects += 1
		case 3:
			x, y := number(&r), number(&r)
			fill := word(&r) != 0
			c := color(&r)
			n := int(word(&r))
			if paths == len(f.paths) || n > len(f.commands) - commands {
				return false
			}
			steps := f.commands[commands:][:n]
			for &step in steps {
				step = {
					op = base.Step_Op(min(word(&r), u32(base.Step_Op.Close))),
					x1 = number(&r),
					y1 = number(&r),
					x2 = number(&r),
					y2 = number(&r),
					x  = number(&r),
					y  = number(&r),
				}
			}
			f.paths[paths] = {x = x, y = y, fill = fill, color = c, commands = steps}
			paths += 1
			commands += n
		case:
			return false
		}
		if r.bad {
			return false
		}
	}
	return true
}
