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
// thread (`mdcore_draw_figures`). A figure that fails shows a message
// above the text of the block, in a frame (`Made.Failed`), or leaves the
// block a code block (`Made.Code`, and markup that the SVG package does
// not read).
//
// What this contract is for, and what it is not for:
//
// - Block figures, now: a fenced code block whose text an extension
//   draws as a whole, as one picture in the place of the block. The
//   parser asks `claims` one time for each fenced code block, and the
//   block keeps the answer (`document.Shape.figure`).
// - Syntax colors: an extension of another kind, in a list of its own
//   (`Colors`, set with `use_colors`; not `blocks`, and never through
//   `claims`, which says that a block is a figure). It gives the text of
//   a code block as runs of color roles (keyword, string, comment, ...),
//   with no figure. The layout asks `colors_of` for the language of a
//   block when it shows the block, keeps the runs with the text, and
//   takes the color of a role from the style when it makes the display
//   list, so no record of the layout holds a color of code. The
//   first extension is `extensions/syntax`.
// - Not math. A formula is in the core (the package `formula`, and
//   `math_block` and the math spans of the parser), and stays there: it
//   is an object of the text (`document.OBJECT`), one character in its
//   line, with its source as marks at the caret, in the caret, the
//   selection, and the copy of the text, which a picture of a whole block
//   has none of; and its layout is a library of its own (RaTeX), which
//   the core calls as it calls the text system.
package extension

import "../base"
import "core:fmt"
import "core:mem"
import "core:strings"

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
	// The colors of the series of a chart and of a critical part; alpha 0
	// for the extension's own color.
	chart:       [8]base.Color,
	critical:    base.Color,
}

// A figure: what an extension made of the text of a block. Its size in
// points of a page with no zoom, and the SVG markup that the core draws,
// with the colors of the look in it. The markup is memory of the
// allocator that `Block.figure` got.
Figure :: struct {
	width, height: f32,
	svg:           string,
	// Of a figure that failed (`Made.Failed`): why, for the message that
	// the core shows in its place.
	failure:       Failure,
}

// What `Block.figure` made of a text.
Made :: enum u8 {
	Drawn, // a figure, with its size and its markup
	// No figure and no message: the block shows as code. For a text of a
	// kind that the extension knows but does not draw yet (a type of
	// diagram that is not ported).
	Code,
	// No figure, and a message in its place, above the text (`Failure`):
	// the text has an error, or no text.
	Failed,
}

// Why a figure failed. The core makes the message from the words that
// the host gives in its language (`Messages`), as the web page makes
// it from the words of the app: no extension has words of its own.
Failure :: struct {
	kind:   Failure_Kind,
	// Where the error is in the text, from 1; 0 for no place.
	line:   int,
	column: int,
}

Failure_Kind :: enum u8 {
	Other, // an error with no kind of the ones below
	Unsupported, // the text names no kind that the extension knows
	Syntax,
	Semantic, // the text reads, but what it says is not valid
	Limit, // the text is too large to draw
	Empty, // no text: the message alone, in the color of secondary text
}

// The words of the messages of figures that failed, in the language of
// the reader: one for each kind of failure, and the place of an error,
// with "%d" (or "%1$d") for the line and "%d" (or "%2$d") for the
// column. The host gives them (`mdcore_set_figure_messages`); with none,
// they are the English ones (`MESSAGES`).
Messages :: struct {
	kinds:    [Failure_Kind]string,
	position: string,
	// The title of a "<details>" of raw HTML with no "<summary>".
	details:  string,
}

MESSAGES :: Messages {
	kinds = {
		.Other = "The diagram could not be drawn.",
		.Unsupported = "This diagram type is not supported.",
		.Syntax = "The diagram has a syntax error.",
		.Semantic = "The diagram is not valid.",
		.Limit = "The diagram is too large to draw.",
		.Empty = "This diagram is empty.",
	},
	position = "Line %d, column %d",
	details = "Details",
}

// An extension that draws code blocks of some languages as figures.
Block :: struct {
	name:      string,
	// The languages that it draws: the first word of the info string of
	// a fenced code block ("```mermaid"), as the web page reads it (small
	// and capital letters are not the same).
	languages: []string,
	// Makes the figure of the text of a block, with the memory of
	// `allocator`. A text that it cannot draw is `Code` (the block shows
	// as code) or `Failed` (a message shows in the place of the figure,
	// above the text). It is called while a layout is made, on the thread
	// of that layout, and can be called by two threads at a time (two
	// views).
	figure:    proc(language, source: string, look: ^Look, allocator: mem.Allocator) -> (Figure, Made),
}

// The block extensions of the core. Set one time when the runtime starts
// (`use`), and read only after that.
@(private)
blocks: []Block

// Sets the block extensions. The main package calls it when the runtime
// starts. The tests of a package run at the same time: a test of
// another package sets one fixed list and never another one, and a
// test of this one asks its own list (`claims_in`).
use :: proc "contextless" (list: []Block) {
	blocks = list
}

// The number of the block extension that draws a language, from 1; 0
// for none. Only the parser asks, one time for a block, and the block
// keeps the number (`document.Shape.figure`).
claims :: proc(language: string) -> u8 {
	return claims_in(blocks, language)
}

// `claims` in a list of block extensions.
@(private)
claims_in :: proc(list: []Block, language: string) -> u8 {
	if len(language) == 0 {
		return 0
	}
	for b, i in list {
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

// The role of a run of code: which of the colors of code it has, in the
// order of `base.Style.code` after `Plain`. `Plain` is the color of the
// text of the block.
Role :: enum u8 {
	Plain,
	Keyword,
	String,
	Comment,
	Doc_Keyword,
	Number,
	Type,
	Builtin,
	Declaration,
	Function,
	Variable,
	Preprocessor,
	Attribute,
	Url,
}

// How a run of code differs from plain text other than in its color.
Run_Flag :: enum u8 {
	Italic,
	Bold,
	Added, // a line that a diff adds: a tint of its color behind it
	Deleted, // and one that a diff takes out
}

Run_Flags :: bit_set[Run_Flag;u8]

// A run of the text of a code block with a role: bytes `start` to `end`
// of the text. Text in no run is `Plain` with no flag.
Run :: struct {
	start, end: u32,
	role:       Role,
	flags:      Run_Flags,
}

// An extension that gives the colors of code of some languages.
Colors :: struct {
	name:      string,
	// The names that it knows: the first word of the info string of a
	// fenced code block in small letters ("swift", "js"), each name of a
	// language and its other names.
	languages: []string,
	// The first name of each language, without its other names, in the
	// order of the extension: for a host that lists the languages.
	main:      []string,
	// Appends the runs of `source` to `runs`, in the order of the text,
	// with no two that overlap and none that is empty. It is called while
	// a layout shows a block, on the thread of that layout, and can be
	// called by two threads at a time (two views): it keeps no state
	// between two calls. Its working memory is `context.temp_allocator`.
	runs:      proc(language, source: string, runs: ^[dynamic]Run),
}

// The color extensions of the core. Set one time when the runtime
// starts (`use_colors`), and read only after that.
@(private)
color_extensions: []Colors

// Sets the color extensions. The main package calls it when the runtime
// starts. A test sets them as for `use`: a test of this package asks its
// own list (`colors_in`, `color_language_in`).
use_colors :: proc "contextless" (list: []Colors) {
	color_extensions = list
}

// The name of a language that has colors, by its number from 0 on over
// all the color extensions (`Colors.main`); false after the last one.
color_language :: proc "contextless" (index: int) -> (name: string, ok: bool) {
	return color_language_in(color_extensions, index)
}

// `color_language` in a list of color extensions.
@(private)
color_language_in :: proc "contextless" (list: []Colors, index: int) -> (name: string, ok: bool) {
	index := index
	if index < 0 {
		return
	}
	for e in list {
		if index < len(e.main) {
			return e.main[index], true
		}
		index -= len(e.main)
	}
	return
}

// The extension that gives the colors of a language (the first word of
// the info string, in any case of letters); nil for none.
colors_of :: proc(language: string) -> ^Colors {
	return colors_in(color_extensions, language)
}

// `colors_of` in a list of color extensions.
@(private)
colors_in :: proc(list: []Colors, language: string) -> ^Colors {
	if len(language) == 0 || len(language) > 32 {
		return nil
	}
	lower: [32]u8
	for i in 0 ..< len(language) {
		c := language[i]
		lower[i] = c >= 'A' && c <= 'Z' ? c + 32 : c
	}
	name := string(lower[:len(language)])
	for &e in list {
		for known in e.languages {
			if known == name {
				return &e
			}
		}
	}
	return nil
}

// The message of a figure that failed, as the web page writes it: the
// words of its kind, and after a space the place of the error, when it
// has one. The first "%d" or "%1$d" of the place is the line, and the
// next "%d" or "%2$d" the column, so a language can put the two in
// another order.
message :: proc(words: ^Messages, failure: Failure, allocator := context.temp_allocator) -> string {
	summary := words.kinds[failure.kind]
	if failure.line <= 0 || failure.kind == .Empty {
		return strings.clone(summary, allocator)
	}
	b := strings.builder_make(allocator)
	strings.write_string(&b, summary)
	strings.write_byte(&b, ' ')
	place := words.position
	// The two numbers go in at their marks, one time each.
	marks := [2]string{"1$", "2$"}
	numbers := [2]int{failure.line, failure.column}
	for i in 0 ..< 2 {
		at, length := number_mark(place, marks[i])
		if at < 0 {
			continue
		}
		before := strings.clone(place[:at], context.temp_allocator)
		after := place[at + length:]
		place = strings.concatenate({before, fmt.tprint(numbers[i]), after}, context.temp_allocator)
	}
	strings.write_string(&b, place)
	return strings.to_string(b)
}

// The first mark of a number in a text: "%d", or "%" with `positional`
// ("1$") and "d". Its place and its length; -1 for none.
@(private)
number_mark :: proc(s, positional: string) -> (at, length: int) {
	for i := 0; i < len(s); i += 1 {
		if s[i] != '%' {
			continue
		}
		rest := s[i + 1:]
		if strings.has_prefix(rest, "d") {
			return i, 2
		}
		if strings.has_prefix(rest, positional) && strings.has_prefix(rest[len(positional):], "d") {
			return i, 2 + len(positional)
		}
	}
	return -1, 0
}
