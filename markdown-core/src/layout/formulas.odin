// Formulas of math in the text. A formula is one character of the text
// of its block (`document.Target.math`), as an image is: the text
// system gives it the room of its box, and the display list gets its
// glyphs, lines, and shapes in that room. The layout of the formula
// itself is the work of the package `formula`; this file keeps each
// layout (by the source of the formula) and makes quads of it.
package layout

import "../base"
import "../document"
import "../formula"
import "../text"
import "core:hash"
import "core:math"
import "core:mem"
import "core:strings"

// The size of the text of a formula as a multiple of the size of the
// text around it, as the web renderer has it (the style sheet of
// KaTeX): the letters of the fonts of math are small for their size.
FORMULA_SIZE :: 1.21

// A formula that is wider than its room is drawn smaller, down to this
// part of its size: a page has no scroll to the side.
FORMULA_SMALLEST :: 0.5

// The color of the source of a formula with an error, as the web
// renderer shows it.
FORMULA_ERROR :: base.Color{204, 0, 0, 255}

// The most layouts that are kept. With that many, all are dropped for
// the next one, and those that the page has are made again.
FORMULAS_KEPT :: 4096

// The longest source of a formula with an error that shows, in bytes:
// the room of an object is in one line.
FORMULA_ERROR_SHOWN :: 80

// The most fonts of the files at a size that are kept (a new size of
// the text, or a formula that is drawn smaller, asks for other ones).
// More than that: all are dropped at the next layout.
FORMULA_FONTS_KEPT :: 96

@(private)
Formula_Record :: struct {
	using f: formula.Formula,
	ok:      bool,
	ids:     []u16, // the glyph of each of `glyphs` in its font
	shapes:  []u64, // the number of the outline of each of `paths`
	// Of a formula with an error: its source as a line of the font of
	// code (`formula_error_line`), for the size of the text and the
	// style that it was made for.
	wrong:   struct {
		size:    f32,
		style:   int, // `Formulas.style` then
		room:    text.Object,
		ids:     [dynamic]u16,
		at:      [dynamic][2]f32, // from the pen on the baseline; y goes up
		// The glyphs of a font, by the font of each run (the font of
		// code, or one that the system put in its place for a
		// character of another script). The record owns the fonts.
		runs:    [dynamic]Formula_Run,
	},
}

@(private)
Formula_Run :: struct {
	font:       base.Font,
	first, end: int,
}

@(private)
formula_runs_drop :: proc(runs: ^[dynamic]Formula_Run) {
	for run in runs {
		text.font_release(run.font)
	}
	clear(runs)
}

@(private)
Formula_Font :: struct {
	font: formula.Font,
	size: f32,
	face: base.Font,
}

// A character of a formula that the fonts of the files have not (a
// letter of Chinese in "\text{}"), at a size: a font of the system that
// has it, and its glyph there.
@(private)
Formula_Other :: struct {
	char:  rune,
	size:  f32,
	face:  base.Font,
	glyph: u16,
}

Formulas :: struct {
	records: map[string]^Formula_Record, // by the source with its marks
	// The fonts of the files at the sizes that were asked for, and each
	// at one size for the numbers of its glyphs.
	fonts:   [dynamic]Formula_Font,
	// Of the body font of the style: dropped with each `begin`.
	others:  [dynamic]Formula_Other,
	faces:   [len(formula.FONT_DATA)]base.Font,
	// A number of the style of the layout: another one after each
	// `begin`, which can have another font of code.
	style:   int,
	// Working memory of `formula_show`, and of the line of an error.
	quads:   [dynamic]base.Quad,
	buffer:  text.Glyph_Buffer,
	// The fonts of the errors on the last page of paper: its steps draw
	// them after the error of the same formula at another size dropped
	// the record's (`paper_formula`).
	paper:   [dynamic]Formula_Run,
}

@(private)
formulas_drop :: proc(f: ^Formulas) {
	for key, record in f.records {
		formula.destroy(&record.f)
		delete(record.ids)
		delete(record.shapes)
		delete(record.wrong.ids)
		delete(record.wrong.at)
		formula_runs_drop(&record.wrong.runs)
		delete(record.wrong.runs)
		free(record)
		delete(key)
	}
	clear(&f.records)
}

@(private)
formula_fonts_drop :: proc(f: ^Formulas) {
	for font in f.fonts {
		text.font_release(font.face)
	}
	clear(&f.fonts)
}

@(private)
formula_others_drop :: proc(f: ^Formulas) {
	for other in f.others {
		text.font_release(other.face)
	}
	clear(&f.others)
}

// A new layout (`begin`): the fonts and the layouts stay, which are of
// the formulas and not of the style, up to their limits.
@(private)
formulas_begin :: proc(f: ^Formulas) {
	f.style += 1
	if len(f.fonts) > FORMULA_FONTS_KEPT {
		formula_fonts_drop(f)
	}
	formula_others_drop(f)
}

@(private)
formulas_destroy :: proc(f: ^Formulas) {
	formula_fonts_drop(f)
	formula_others_drop(f)
	formulas_drop(f)
	for face in f.faces {
		if face != nil {
			text.font_release(face)
		}
	}
	delete(f.records)
	delete(f.fonts)
	delete(f.others)
	delete(f.quads)
	formula_runs_drop(&f.paper)
	delete(f.paper)
	text.glyph_buffer_destroy(&f.buffer)
	f^ = {}
}

// The layout of the formula of a target, made the first time.
@(private)
formula_record :: proc(l: ^Layout, target: document.Target) -> ^Formula_Record {
	f := &l.formulas
	if record, found := f.records[target.alt]; found {
		return record
	}
	// The limit, here where one is added: no caller keeps a record over
	// a call for another one. Paper has no limit: the steps of a page
	// (`paper_page_ops`) hold the memory of each formula on it, and it
	// lays out all of the document anyway.
	if len(f.records) >= FORMULAS_KEPT && !on_paper(l) {
		formulas_drop(f)
	}
	record := new(Formula_Record)
	record.f, record.ok = formula.layout(target.address, target.math == .Display)
	record.ids = make([]u16, len(record.glyphs))
	for g, i in record.glyphs {
		if face := formula_face(f, g.font); face != nil {
			record.ids[i] = text.font_glyph(face, g.char)
		}
	}
	record.shapes = make([]u64, len(record.paths))
	for path, i in record.paths {
		record.shapes[i] = hash.fnv64a(mem.slice_to_bytes(path.commands))
	}
	f.records[strings.clone(target.alt)] = record
	return record
}

// The font of a file, read one time: the numbers of its glyphs are the
// same at each size. Nil for a character of no font of the files.
@(private)
formula_face :: proc(f: ^Formulas, which: formula.Font) -> base.Font {
	if which == .Other {
		return nil
	}
	face := &f.faces[which]
	if face^ == nil {
		face^ = text.font_from_data(formula.FONT_DATA[which], 16)
	}
	return face^
}

// The font and the glyph for a character that the fonts of the files
// have not: the body font, or the font that the system has for the
// character when the body font has it not (a reader with a font of
// Latin letters only still sees the Chinese of a formula).
@(private)
formula_other :: proc(l: ^Layout, char: rune, size: f32) -> (face: base.Font, glyph: u16) {
	for other in l.formulas.others {
		if other.char == char && other.size == size {
			return other.face, other.glyph
		}
	}
	face, glyph = text.font_for_char(font(l, .Regular, size), char)
	append(&l.formulas.others, Formula_Other{char, size, face, glyph})
	return
}

// A font of a file at a size, made once.
@(private)
formula_font :: proc(l: ^Layout, which: formula.Font, size: f32) -> base.Font {
	for f in l.formulas.fonts {
		if f.font == which && f.size == size {
			return f.face
		}
	}
	sized := text.font_sized(formula_face(&l.formulas, which), size)
	append(&l.formulas.fonts, Formula_Font{which, size, sized})
	return sized
}

// The size of one em of a formula in a text, in points: smaller for a
// formula that is wider than its room, and on paper for one that is
// higher than a page (`paper_height`), which a line cannot go past.
@(private)
formula_em :: proc(l: ^Layout, look: Text_Look, record: ^Formula_Record) -> f32 {
	em := look.size * FORMULA_SIZE
	limit := look.limit > 0 ? look.limit : l.column
	if wide := record.width * em; wide > limit && limit > 0 {
		// In steps of a quarter of a point: each size is fonts and
		// pixels of its own, and a window that gets another width asks
		// for a size for each step of it.
		em = max(math.floor(em * limit / wide * 4) / 4, em * FORMULA_SMALLEST)
	}
	if page := paper_height(l); page > 0 {
		if high := (record.height + record.depth) * em; high > page {
			em = max(math.floor(em * page / high * 4) / 4, 0.25)
		}
	}
	return em
}

// What shows of the source of a formula with an error.
@(private)
formula_error_text :: proc(target: document.Target) -> string {
	shown := target.alt
	if len(shown) > FORMULA_ERROR_SHOWN {
		end := FORMULA_ERROR_SHOWN
		for end > 0 && shown[end] & 0xc0 == 0x80 {
			end -= 1
		}
		shown = shown[:end]
	}
	return shown
}

// The source of a formula with an error as a line of text in the font
// of code: its room and its glyphs, made one time for a size of the
// text and a style.
@(private)
formula_error_line :: proc(l: ^Layout, look: Text_Look, target: document.Target, record: ^Formula_Record) {
	wrong := &record.wrong
	if wrong.size == look.size && wrong.style == l.formulas.style {
		return
	}
	wrong.size, wrong.style, wrong.room = look.size, l.formulas.style, {}
	clear(&wrong.ids)
	clear(&wrong.at)
	formula_runs_drop(&wrong.runs)
	shown := formula_error_text(target)
	runs := [1]text.Run{{start = 0, end = len(shown), font = formula_error_font(l, look)}}
	para := text.paragraph_create(shown, runs[:])
	defer text.paragraph_destroy(para)
	line, ok := text.paragraph_next_line(para, 0, 1e6)
	if !ok {
		return
	}
	defer text.line_destroy(line)
	wrong.room = {line.width, line.ascent, line.descent}
	buffer := &l.formulas.buffer
	text.line_glyphs(line, buffer)
	for run in buffer.runs {
		first := len(wrong.ids)
		for k in run.first ..< run.end {
			append(&wrong.ids, buffer.glyphs.id[k])
			at := buffer.glyphs.at[k]
			append(&wrong.at, [2]f32{f32(at.x), f32(at.y)})
		}
		append(&wrong.runs, Formula_Run{text.font_retain(run.font), first, len(wrong.ids)})
	}
}

@(private)
formula_error_font :: proc(l: ^Layout, look: Text_Look) -> base.Font {
	return font(l, .Mono, look.size * 0.9)
}

// The room of a formula in its line: its box, on the line that the
// text stands on. A formula with an error has the room of its source.
@(private)
formula_room :: proc(l: ^Layout, look: Text_Look, target: document.Target) -> text.Object {
	record := formula_record(l, target)
	if !record.ok {
		formula_error_line(l, look, target, record)
		return record.wrong.room
	}
	em := formula_em(l, look, record)
	return {record.width * em, record.height * em, record.depth * em}
}

// What a formula adds to the estimate of the height of its block: a
// number of its kind only, with no layout of it. The estimate is for
// blocks that nobody looked at (a layout of each formula of a document
// at its start would be the work of all of it), and the estimate of a
// block is taken back from its part later, so it must be the same then
// (`Part.rest`): it cannot be what a layout that came between says.
@(private)
formula_estimate :: proc(look: Text_Look, target: document.Target) -> f32 {
	// A formula that stands alone is most often a fraction or a sum.
	return target.math == .Display ? look.line_height : 0
}

// True for a paragraph whose text is one formula that stands alone
// ("$$…$$" with no text beside it): it is in the middle of its lines.
@(private)
formula_alone :: proc(l: ^Layout, para: ^Para) -> bool {
	if para.src == nil || para.mono || len(para.src.spans) != 1 || para.len != len(para.src.bytes) {
		return false
	}
	target, has := document.formula_target(l.doc, para.src.spans[0])
	return has && target.math == .Display
}

// The quads of a formula whose room starts at `x` on a line with its
// baseline at `baseline`, in points from the top of its part: its
// lines and the backs of its boxes in `rects`, its glyphs and shapes
// in `Formulas.quads`, which the caller puts after the glyphs of the
// line. `color` is the color of the text around it.
@(private)
formula_show :: proc(l: ^Layout, cache: ^text.Glyph_Cache, look: Text_Look, target: document.Target, x, baseline: f32, color: base.Color, scale: f32, top, origin_y: f64, rects: ^[dynamic]base.Quad) {
	record := formula_record(l, target)
	quads := &l.formulas.quads
	if !record.ok {
		formula_error_line(l, look, target, record)
		row := f32(page_pixel(top, baseline, scale) - origin_y)
		for run in record.wrong.runs {
			fid := text.font_id(cache, run.font)
			for k in run.first ..< run.end {
				at := record.wrong.at[k]
				// Most glyphs stand on the line; a mark above or below a
				// letter has its own place.
				py := at.y == 0 ? row : f32(page_pixel(top, baseline - at.y, scale) - origin_y)
				if quad, ok := glyph_quad(cache, fid, record.wrong.ids[k], (x + at.x) * scale, py, FORMULA_ERROR); ok {
					append(quads, quad)
				}
			}
		}
		return
	}
	em := formula_em(l, look, record)
	// The top of the box of the formula: the y of its items is from it.
	box := baseline - record.height * em
	for r in record.rects {
		y, h := r.y * em, r.h * em
		if r.rule {
			// One pixel at the least, with its bottom edge where it is.
			thick := max(h, 1 / scale)
			y, h = y + h - thick, thick
		}
		append(rects, rect_quad(x + r.x * em, box + y, r.w * em, h, formula_tint(r.color, color), 0, scale, top, origin_y))
	}
	fid, last, last_size := u16(0), formula.Font.Other, f32(-1)
	for g, i in record.glyphs {
		size := g.scale * em
		id := record.ids[i]
		if g.font == .Other {
			face: base.Font
			face, id = formula_other(l, g.char, size)
			if id == 0 {
				continue
			}
			fid, last_size = text.font_id(cache, face), -1
		} else if id == 0 {
			continue
		} else if g.font != last || size != last_size {
			// The glyphs of one font come in runs.
			fid, last, last_size = text.font_id(cache, formula_font(l, g.font, size)), g.font, size
		}
		py := f32(page_pixel(top, box + g.y * em, scale) - origin_y)
		if quad, ok := glyph_quad(cache, fid, id, (x + g.x * em) * scale, py, formula_tint(g.color, color)); ok {
			append(quads, quad)
		}
	}
	for path, i in record.paths {
		px := math.floor((x + path.x * em) * scale)
		py := f32(page_pixel(top, box + path.y * em, scale) - origin_y)
		// A shape that is wider than the atlas is in pieces of it.
		first := len(quads)
		for piece := 0;; piece += 1 {
			e, state := text.cache_shape(cache, record.shapes[i], path.commands, em * scale, path.fill, piece)
			if state == .No_Room {
				// Not a part of a shape: none of it, until the atlas
				// is emptied.
				resize(quads, first)
				break
			}
			if e.w > 0 {
				append(quads, entry_quad(e, px, py, formula_tint(path.color, color)))
			}
			if state == .Last {
				break
			}
		}
	}
}

// The color of an item of a formula: one of the theme takes the color of
// the text around it.
@(private)
formula_tint :: proc(c, text: base.Color) -> base.Color {
	return formula.themed(c) ? text : c
}
