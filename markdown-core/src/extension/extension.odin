// The contract between the core and its extensions: what an extension
// gives and what the core gives it. An extension is a package of its own
// in `markdown-core/extensions/<name>/`, which imports this package (and
// `base`) and its libraries, and no other package of the core. The core
// (`document`, `layout`, `renderer`, the C API) knows only this package,
// never an extension by its name. One file of the main package
// (`src/extensions.odin`) lists the extensions that are built in, and
// gives the list to `use` when the runtime starts.
//
// A block extension draws a fenced code block of its languages as a
// figure (a diagram for "mermaid"): the core asks for the figure while
// it lays the block out, so the size of the figure must be known at
// once; the figure is SVG markup, which the core draws into pixels with
// its own SVG package at the size that the page shows it, off the main
// thread (`mdcore_draw_figures`). A figure that fails, and one whose
// markup that SVG package does not read, leaves the block as it is: a
// code block.
//
// What this contract is for, and what it is not for:
//
// - Block figures, now: a fenced code block whose text an extension
//   draws as a whole, as one picture in the place of the block. The
//   parser asks `claims` one time for each fenced code block, and the
//   block keeps the answer (`document.Shape.figure`).
// - Syntax colors, later: an extension of another kind, in a list of its
//   own (not `blocks`, and never through `claims`, which says that a
//   block is a figure). It gives the text of a code block as runs of
//   color roles (keyword, string, comment, ...), with no figure. The look
//   gets the colors of the roles (the style has none yet), and the
//   records of the layout keep a role in place of a color (the open item
//   "Layout records hold resolved colors" in AGENTS.md), so a change of
//   the theme needs no new layout.
// - Not math. A formula is in the core (the package `formula`, and
//   `math_block` and the math spans of the parser), and stays there: it
//   is an object of the text (`document.OBJECT`), one character in its
//   line, with its source as marks at the caret, in the caret, the
//   selection, and the copy of the text, which a picture of a whole block
//   has none of; and its layout is a library of its own (RaTeX), which
//   the core calls as it calls the text system.
package extension

import "../base"
import "core:mem"

// The styles that text of a figure can have, for its width.
Text_Style :: enum u8 {
	Bold,
	Italic,
	Mono, // in the font of code
}

Text_Styles :: bit_set[Text_Style;u8]

// Measures the width of one line of text, in points, with the fonts of
// the page: a procedure and its data, which the core gives. A library may
// call it with a `context.allocator` of its own (an arena that it
// empties): the core keeps nothing in that allocator.
Measurer :: struct {
	width: proc(data: rawptr, text: string, size: f32, style: Text_Styles) -> f32,
	data:  rawptr,
}

// What the core gives an extension for a figure: the fonts and colors of
// the page, and the size of its text. All sizes are of a page with no
// zoom: the core makes the figure larger by the zoom itself, as a web
// page does with all that it draws.
Look :: struct {
	measure:     Measurer,
	font_size:   f32, // of the body text, points
	// The names of the families of the fonts of the body text and of
	// code, as a style sheet names them.
	font_family: string,
	mono_family: string,
	// The colors of the theme. `background` is the background of a code
	// block, which a figure stands on in the web page too.
	text:        base.Color,
	background:  base.Color,
	link:        base.Color,
}

// A figure: what an extension made of the text of a block. Its size in
// points of a page with no zoom, and the SVG markup that the core draws,
// with the colors of the look in it. The markup is memory of the
// allocator that `Block.figure` got.
Figure :: struct {
	width, height: f32,
	svg:           string,
}

// An extension that draws code blocks of some languages as figures.
Block :: struct {
	name:      string,
	// The languages that it draws: the first word of the info string of
	// a fenced code block ("```mermaid"), as the web page reads it (small
	// and capital letters are not the same).
	languages: []string,
	// Makes the figure of the text of a block, with the memory of
	// `allocator`. False for a text that it cannot draw (an error, a type
	// that it does not have): the block shows as code then. It is called
	// while a layout is made, on the thread of that layout, and can be
	// called by two threads at a time (two views).
	figure:    proc(language, source: string, look: ^Look, allocator: mem.Allocator) -> (Figure, bool),
}

// The block extensions of the core. Set one time when the runtime starts
// (`use`), and read only after that.
@(private)
blocks: []Block

// Sets the block extensions. The main package calls it when the runtime
// starts; a test calls it with the extensions that it needs.
use :: proc "contextless" (list: []Block) {
	blocks = list
}

// The number of the block extension that draws a language, from 1; 0
// for none. Only the parser asks, one time for a block, and the block
// keeps the number (`document.Shape.figure`).
claims :: proc(language: string) -> u8 {
	if len(language) == 0 {
		return 0
	}
	for b, i in blocks {
		for claimed in b.languages {
			if claimed == language {
				return u8(i + 1)
			}
		}
	}
	return 0
}

// The block extension with a number that `claims` gave.
block_numbered :: proc(number: u8) -> ^Block {
	return &blocks[number - 1]
}
