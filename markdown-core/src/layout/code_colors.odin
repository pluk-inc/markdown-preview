package layout

import "../base"
import "../document"
import "../extension"
import "../text"
import "core:math"

// The colors of code.
//
// A color extension (`extension.Colors`) gives the text of a code block
// as runs of roles (keyword, string, comment, ...). The layout asks for
// the runs of a block one time, when it starts the records of the block
// (`code_colors_want`), and the owner keeps them beside the text, by the
// number of the block (`Code_Colors`). No record of the layout holds a
// color of code: the display takes the role of each glyph from the runs
// and its color from the style (`display_part`), so the runs are the
// same ones for each width, each style, and each theme.
//
// Only the text in the card of a code block has colors: not the code
// under the message of a figure that failed, not a block of HTML that
// shows as its source, and not the text of a checked task, which is all
// in its soft color.
//
// The flags of a run (`extension.Run_Flags`) are the two things of a run
// that are no color. A bold or italic run has the font of code of that
// kind: the layout gives it to the text system when it shapes the line
// (`shape_para`, `code_font_runs`), since a bold or italic face can
// have other glyphs and other widths, which the breaks of a wrapped
// line and the place of a caret come from. So the display, which
// already takes the font of each run of glyphs from the shaped line,
// has no step for it. A run that a diff adds or takes out has a tint of
// its color behind its text: the display makes it for the lines that
// show (`code_tints`), from the runs and the style, as it makes the
// colors. A block keeps the flags that its runs have (`Code_Runs.flags`),
// so a block with no flag, which nearly each block is, costs one test
// when a line of it is shaped and one when its box is shown, and
// nothing for a glyph.

// The colors of the style are the roles after `Plain`, in their order.
#assert(len(base.Style{}.code) == len(extension.Role) - 1)

// A code block with more text than this has no colors: its runs are
// read from all of its text in one step of a layout, and again after
// each key in the block (about 10 to 40 ns for a byte, so 3 to 10 ms
// for a block of this size).
CODE_COLORS_MOST :: 256 << 10

// The runs of one block, by the number of the block: a block that keeps
// its number through a change keeps its text for a layout
// (`document.Change`), and its runs. Not by the memory of the text: a
// block beside a change can get its text again in other memory, the
// same text, with no new records. `size` is the bytes of the text that
// the runs are of, which a run does not go past.
@(private)
Code_Runs :: struct {
	block: int, // the number of the block in the document
	size:  int,
	flags: extension.Run_Flags, // each flag that a run of the block has
	runs:  []extension.Run, // in the order of the text; memory of its own, of the exact size
}

// The runs of the code blocks of a document that a layout showed, in the
// order of their blocks. The owner of a document has one, gives it to
// the layout (`Layout.colors`), and tells it of each change of the
// document before the layout hears of the change (`code_colors_moved`):
// the layout asks for the runs of the blocks that it makes again.
// So the runs stay through a new layout (another width, another style)
// and through a change of other blocks, and the runs of a block that
// changed go with that change.
Code_Colors :: struct {
	blocks: [dynamic]Code_Runs,
}

code_colors_destroy :: proc(c: ^Code_Colors) {
	for entry in c.blocks {
		delete(entry.runs)
	}
	delete(c.blocks)
	c^ = {}
}

// The place of the runs of a block in the list, or where they go in.
@(private)
code_colors_place :: proc(c: ^Code_Colors, block: int) -> (at: int, has: bool) {
	lo, hi := 0, len(c.blocks)
	for lo < hi {
		mid := (lo + hi) / 2
		if c.blocks[mid].block < block {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo, lo < len(c.blocks) && c.blocks[lo].block == block
}

// After a change of the document: the runs of a block that the change
// did not reach are at the new number of that block; the others go.
code_colors_moved :: proc(c: ^Code_Colors, change: document.Change) {
	if c == nil || len(c.blocks) == 0 {
		return
	}
	first, _ := code_colors_place(c, change.first)
	end, _ := code_colors_place(c, change.first + change.removed)
	for entry in c.blocks[first:end] {
		delete(entry.runs)
	}
	remove_range(&c.blocks, first, end)
	for &entry in c.blocks[first:] {
		entry.block += change.added - change.removed
	}
}

// Makes the runs of a code block when the list has none of its text: the
// layout calls it for a block that shows as code, at the start of its
// records. A block with no language, with one that no color extension
// knows, or with too much text (`CODE_COLORS_MOST`) has no runs. One
// whose extension gave none has an entry with no runs, so its text is
// not read again for each layout.
@(private)
code_colors_want :: proc(c: ^Code_Colors, block: int, b: ^document.Block) {
	if c == nil {
		return
	}
	at, has := code_colors_place(c, block)
	size := len(b.text.bytes)
	if has {
		if c.blocks[at].size == size {
			return
		}
		// Of a text of another length, which went with no word of the
		// owner.
		delete(c.blocks[at].runs)
		ordered_remove(&c.blocks, at)
	}
	if size == 0 || size > CODE_COLORS_MOST {
		return
	}
	colors := extension.colors_of(b.language)
	if colors == nil {
		return
	}
	// About one run for each eight bytes at first. Not in the working
	// memory of the call, which is the extension's.
	found := make([dynamic]extension.Run, 0, size / 8 + 16)
	colors.runs(b.language, string(b.text.bytes), &found)
	if len(found) == 0 {
		delete(found)
		found = {}
	} else {
		shrink(&found)
	}
	flags: extension.Run_Flags
	for run in found {
		flags += run.flags
	}
	inject_at(&c.blocks, at, Code_Runs{block = block, size = size, flags = flags, runs = found[:]})
}

// The runs of the text of a block, and each flag that one of them has;
// none for a block with no colors, and for runs that are of a text of
// another length.
@(private)
code_colors_of :: proc(c: ^Code_Colors, block: int, b: ^document.Block) -> (runs: []extension.Run, flags: extension.Run_Flags) {
	if c == nil || len(c.blocks) == 0 {
		return
	}
	at, has := code_colors_place(c, block)
	if !has || c.blocks[at].size != len(b.text.bytes) {
		return
	}
	return c.blocks[at].runs, c.blocks[at].flags
}

// Appends the fonts of the bold and italic runs of a line of code to
// the runs of its paragraph, over the font of all of the line (a later
// run of a paragraph wins).
@(private)
code_font_runs :: proc(l: ^Layout, para: ^Para, code_runs: []extension.Run, runs: ^[dynamic]text.Run) {
	from, to := para.base, para.base + para.len
	for run in code_runs[code_run_after(code_runs, from):] {
		if int(run.start) >= to {
			break
		}
		kind: Font_Kind
		switch run.flags & {.Bold, .Italic} {
		case {.Bold}:
			kind = .Mono_Semibold
		case {.Italic}:
			kind = .Mono_Italic
		case {.Bold, .Italic}:
			kind = .Mono_Semibold_Italic
		case:
			continue
		}
		append(runs, text.Run{start = max(int(run.start), from) - from, end = min(int(run.end), to) - from, font = font(l, kind, para.size)})
	}
}

// How strong the tint behind a line that a diff adds or takes out is:
// that much of the color of its text, as in the web page.
CODE_TINT :: 0.12

// The color of a role of code: the one of the style, or `plain`, the
// color of the text there, for a role of no color.
@(private)
code_role_color :: proc(l: ^Layout, role: extension.Role, plain: base.Color) -> base.Color {
	if at := int(role) - 1; at >= 0 && at < len(l.style.code) && l.style.code[at].a != 0 {
		return l.style.code[at]
	}
	return plain
}

// How far the tint of a line of code goes above and below the line that
// the text stands on: as high as the font of code, each in whole points
// of the page as a web page counts them, not as high as the line.
@(private)
code_tint_height :: proc(l: ^Layout, size: f32) -> (ascent, descent: f32) {
	ascent, descent, _ = text.font_metrics(font(l, .Mono, size))
	return math.round(ascent), math.round(descent)
}

// The tints of the runs of a line of code that a diff adds or takes
// out: a rectangle behind the text of the run in the line, from
// `ascent` above the line that the text stands on to `descent` below it
// (`code_tint_height`). `plain` is the color of text with a role of no
// color.
@(private)
code_tints :: proc(l: ^Layout, code_runs: []extension.Run, para: ^Para, line: ^Line, baseline, ascent, descent: f32, plain: base.Color, scale: f32, top, origin_y: f64, rects: ^[dynamic]base.Quad) {
	from, to := para.base + line.line.start, para.base + line.line.end
	// The end of the text of the line that shows: the width of a line
	// is the one with no white space at its end.
	bytes := para.src.bytes[:]
	shown := to
	for shown > from && (bytes[shown - 1] == '\n' || bytes[shown - 1] == '\r') {
		shown -= 1
	}
	trails := shown > from && (bytes[shown - 1] == ' ' || bytes[shown - 1] == '\t')
	for run in code_runs[code_run_after(code_runs, from):] {
		if int(run.start) >= to {
			break
		}
		if run.flags & {.Added, .Deleted} == {} {
			continue
		}
		// A run of all of the line, which each line of a diff has: the
		// width of the line, with no question to the text system.
		x1, x2: f32 = 0, line.line.width
		if int(run.start) > from || int(run.end) < to || trails {
			x1 = text.line_x_for_index(line.line, max(int(run.start), from) - para.base)
			x2 = text.line_x_for_index(line.line, min(int(run.end), to) - para.base)
			if x2 < x1 {
				x1, x2 = x2, x1
			}
		}
		if x2 <= x1 {
			continue
		}
		color := code_role_color(l, run.role, plain)
		color.a = u8(math.round(f32(color.a) * CODE_TINT))
		append(rects, rect_quad(line.x + x1, baseline - ascent, x2 - x1, ascent + descent, color, 0, scale, top, origin_y))
	}
}

// The first run that ends after a byte of the text, or len(runs).
@(private)
code_run_after :: proc(runs: []extension.Run, index: int) -> int {
	lo, hi := 0, len(runs)
	for lo < hi {
		mid := (lo + hi) / 2
		if int(runs[mid].end) <= index {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}
