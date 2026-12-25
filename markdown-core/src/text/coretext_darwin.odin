// The text backend for Apple systems: CoreText shapes the text, breaks the
// lines, and draws the glyphs.
//
// CoreText counts in UTF-16 units and the core in UTF-8 bytes. A paragraph
// that is not plain ASCII keeps two tables to change one into the other.
package text

import "../base"
import "base:runtime"
import "core:math"
import "core:strings"
import "core:unicode/utf16"
import "core:unicode/utf8"
import CF "core:sys/darwin/CoreFoundation"
import CG "core:sys/darwin/CoreGraphics"
import CT "core:sys/darwin/CoreText"

@(private)
CUT_KEEPS_KERNING :: true

@(private)
UTF8 :: CF.StringEncoding(CF.StringBuiltInEncodings.UTF8)

// ---- Fonts ------------------------------------------------------------------

@(private)
ct_font :: proc(font: base.Font) -> CT.FontRef {
	return CT.FontRef(rawptr(font))
}

font_retain :: proc(font: base.Font) -> base.Font {
	if font != nil {
		CF.Retain(CF.TypeRef(rawptr(font)))
	}
	return font
}

font_release :: proc(font: base.Font) {
	if font != nil {
		CF.Release(CF.TypeRef(rawptr(font)))
	}
}

font_equal :: proc(a, b: base.Font) -> bool {
	return bool(CF.Equal(CF.TypeRef(rawptr(a)), CF.TypeRef(rawptr(b))))
}

// True for two fonts of the same face, at any size: the same PostScript
// name. (Two sizes of the font of the system can be two faces; such a
// pair is not the same here.)
font_same_face :: proc(a, b: base.Font) -> bool {
	if a == nil || b == nil {
		return a == b
	}
	name_a := CT.FontCopyPostScriptName(ct_font(a))
	defer CF.Release(CF.TypeRef(name_a))
	name_b := CT.FontCopyPostScriptName(ct_font(b))
	defer CF.Release(CF.TypeRef(name_b))
	return bool(CF.Equal(CF.TypeRef(name_a), CF.TypeRef(name_b)))
}

// How high a font goes above the line that its text stands on, how far
// below it, and how high its small letters are, in points.
font_metrics :: proc(font: base.Font) -> (ascent, descent, x_height: f32) {
	ct := ct_font(font)
	return f32(CT.FontGetAscent(ct)), f32(CT.FontGetDescent(ct)), f32(CT.FontGetXHeight(ct))
}

// How high the capital letters of a font are, in points.
font_cap_height :: proc(font: base.Font) -> f32 {
	return f32(CT.FontGetCapHeight(ct_font(font)))
}

font_has_color :: proc(font: base.Font) -> bool {
	return .ColorGlyphs in CT.FontGetSymbolicTraits(ct_font(font))
}

// The font of a name of the system (a PostScript name). The caller owns
// the result.
font_named :: proc(name: cstring, size: f32) -> base.Font {
	cf_name := CF.StringCreateWithCString(nil, name, UTF8)
	defer CF.Release(CF.TypeRef(cf_name))
	return base.Font(rawptr(CT.FontCreateWithName(cf_name, f64(size), nil)))
}

// A system font. The caller owns the result.
font_system :: proc(kind: Font_Kind, size: f32) -> base.Font {
	named :: font_named
	switch kind {
	case .Regular:
		return base.Font(rawptr(CT.FontCreateUIFontForLanguage(.System, f64(size), nil)))
	case .Bold:
		return base.Font(rawptr(CT.FontCreateUIFontForLanguage(.EmphasizedSystem, f64(size), nil)))
	case .Semibold:
		return named(".AppleSystemUIFontDemi", size)
	case .Mono:
		return named(".AppleSystemUIFontMonospaced-Regular", size)
	}
	return nil
}

// The same face at another size, upright or italic, and at its own
// weight or semibold. A face that has no italic stays upright, and one
// that has no heavier face keeps its weight. The caller owns the result.
font_sized :: proc(font: base.Font, size: f32, italic := false, semibold := false) -> base.Font {
	sized := CT.FontCreateCopyWithAttributes(ct_font(font), f64(size), nil, nil)
	if semibold {
		if heavy := font_semibold(sized, size); heavy != nil {
			CF.Release(CF.TypeRef(sized))
			sized = heavy
		}
	}
	if italic {
		if slanted := CT.FontCreateCopyWithSymbolicTraits(sized, f64(size), nil, {.Italic}, {.Italic}); slanted != nil {
			CF.Release(CF.TypeRef(sized))
			sized = slanted
		}
	}
	return base.Font(rawptr(sized))
}

// The weight that the text system names semibold (weight 600 of a style
// sheet).
@(private)
SEMIBOLD :: 0.3

// The semibold face of the family of a font: the one of that weight for
// a family that has it (the fonts of the system), or else the bold face
// of the family. nil for a family with no heavier face.
@(private)
font_semibold :: proc(font: CT.FontRef, size: f32) -> CT.FontRef {
	weight: f32 = SEMIBOLD
	number := CF.NumberCreate(nil, .Float32Type, &weight)
	defer CF.Release(CF.TypeRef(number))
	key, value := rawptr(CT.kFontWeightTrait), rawptr(number)
	traits := CF.DictionaryCreate(nil, &key, &value, 1, &CF.kTypeDictionaryKeyCallBacks, &CF.kTypeDictionaryValueCallBacks)
	defer CF.Release(CF.TypeRef(traits))
	key, value = rawptr(CT.kFontTraitsAttribute), rawptr(traits)
	attributes := CF.DictionaryCreate(nil, &key, &value, 1, &CF.kTypeDictionaryKeyCallBacks, &CF.kTypeDictionaryValueCallBacks)
	defer CF.Release(CF.TypeRef(attributes))
	descriptor := CT.FontDescriptorCreateWithAttributes(attributes)
	defer CF.Release(CF.TypeRef(descriptor))
	heavy := CT.FontCreateCopyWithAttributes(font, f64(size), nil, descriptor)
	if heavy != nil && font_weight(heavy) > font_weight(font) {
		return heavy
	}
	if heavy != nil {
		CF.Release(CF.TypeRef(heavy))
	}
	return CT.FontCreateCopyWithSymbolicTraits(font, f64(size), nil, {.Bold}, {.Bold})
}

// The weight of a font as the text system counts it: 0 for regular, 0.3
// for semibold, 0.4 for bold.
@(private)
font_weight :: proc(font: CT.FontRef) -> f32 {
	traits := CT.FontCopyTraits(font)
	if traits == nil {
		return 0
	}
	defer CF.Release(CF.TypeRef(traits))
	weight: f32
	if number := CF.NumberRef(CF.DictionaryGetValue(traits, rawptr(CT.kFontWeightTrait))); number != nil {
		CF.NumberGetValue(number, .Float32Type, &weight)
	}
	return weight
}

// True for an italic face, and for a face that is heavier than regular:
// what `font_sized` gave, for a test.
font_is_italic :: proc(font: base.Font) -> bool {
	return .Italic in CT.FontGetSymbolicTraits(ct_font(font))
}

font_is_heavy :: proc(font: base.Font) -> bool {
	return font_weight(ct_font(font)) > 0.1
}

// The name of the family of a font, as a style sheet names it
// (".AppleSystemUIFont" for the font of the system), with the memory of
// `allocator`.
font_family :: proc(font: base.Font, allocator := context.allocator) -> string {
	if font == nil {
		return ""
	}
	name := CT.FontCopyFamilyName(ct_font(font))
	if name == nil {
		return ""
	}
	defer CF.Release(CF.TypeRef(name))
	return CF.StringCopyToOdinString(name, allocator)
}

// The font of the bytes of a font file, at a size (the fonts of the
// formulas of math are bytes of the program). The bytes must stay as
// long as the font (they are not copied). The caller owns the
// result; nil for bytes that are no font.
font_from_data :: proc(data: []u8, size: f32) -> base.Font {
	provider := CG.DataProviderCreateWithData(nil, raw_data(data), uint(len(data)), nil)
	if provider == nil {
		return nil
	}
	defer CG.DataProviderRelease(provider)
	face := CG.FontCreateWithDataProvider(provider)
	if face == nil {
		return nil
	}
	defer CG.FontRelease(face)
	return base.Font(rawptr(CT.FontCreateWithGraphicsFont(face, f64(size), nil, nil)))
}

// A font that has a character, in the size of `font`: that font, or the
// one that the system puts in its place for the character. With the
// glyph of the character in it (0 when no font has one). The caller
// owns the font.
font_for_char :: proc(font: base.Font, char: rune) -> (found: base.Font, glyph: u16) {
	units: [2]u16
	n := utf16.encode(units[:], []rune{char})
	s := CF.StringCreateWithCharacters(nil, &units[0], CF.Index(n))
	defer CF.Release(CF.TypeRef(s))
	found = base.Font(rawptr(CT.FontCreateForString(ct_font(font), s, {0, CF.Index(n)})))
	return found, font_glyph(found, char)
}

// The glyph of a character in a font; 0 when the font has none.
font_glyph :: proc(font: base.Font, char: rune) -> u16 {
	units: [2]u16
	glyphs: [2]CG.Glyph
	n := utf16.encode(units[:], []rune{char})
	if n == 0 || !CT.FontGetGlyphsForCharacters(ct_font(font), &units[0], &glyphs[0], CF.Index(n)) {
		return 0
	}
	return u16(glyphs[0])
}

// The empty room at the left and at the right of the glyph of a
// character, in its advance, in points; zero for a character that the
// font has no glyph for.
glyph_side_room :: proc(font: base.Font, char: rune) -> (left, right: f32) {
	g := CG.Glyph(font_glyph(font, char))
	if g == 0 {
		return
	}
	rect := CT.FontGetBoundingRectsForGlyphs(ct_font(font), .Default, &g, nil, 1)
	advance: CG.Size
	CT.FontGetAdvancesForGlyphs(ct_font(font), .Default, &g, &advance, 1)
	return f32(rect.origin.x), f32(advance.width - rect.origin.x - rect.size.width)
}

// ---- Paragraphs -------------------------------------------------------------

Paragraph :: struct {
	astr:        CF.MutableAttributedStringRef,
	typesetter:  CT.TypesetterRef, // made for the first line break
	len:         int, // bytes
	len16:       int, // UTF-16 units
	// Empty for ASCII text, where a byte offset is the UTF-16 offset.
	byte_to_16:  []i32, // len + 1 entries
	u16_to_byte: []i32, // len16 + 1 entries
	// The rooms of its runs that are no text (`Run.object`). The text
	// system asks for them by their address.
	objects:     []Object,
}

// What the text system asks of a run that is no text.
@(private)
object_callbacks := CT.RunDelegateCallbacks {
	version = CT.kRunDelegateCurrentVersion,
	getAscent = proc "c" (object: rawptr) -> CG.Float {
		return CG.Float((cast(^Object)object).ascent)
	},
	getDescent = proc "c" (object: rawptr) -> CG.Float {
		return CG.Float((cast(^Object)object).descent)
	},
	getWidth = proc "c" (object: rawptr) -> CG.Float {
		return CG.Float((cast(^Object)object).width)
	},
}

@(private)
to_16 :: proc(p: ^Paragraph, byte_index: int) -> CF.Index {
	i := clamp(byte_index, 0, p.len)
	return CF.Index(len(p.byte_to_16) == 0 ? i : int(p.byte_to_16[i]))
}

@(private)
to_byte :: proc(p: ^Paragraph, index16: CF.Index) -> int {
	i := clamp(int(index16), 0, p.len16)
	return len(p.u16_to_byte) == 0 ? i : int(p.u16_to_byte[i])
}

// The number objects of the kerning of one paragraph, one for each
// value (`set_kern`): a paragraph has few values.
@(private = "file")
Kerns :: struct {
	rooms:   [8]f32,
	numbers: [8]rawptr,
	count:   int,
}

// The kerning of the characters of a range of a paragraph's text: the
// room after each of them, in points.
@(private = "file")
set_kern :: proc(p: ^Paragraph, from, to: CF.Index, room: f32, kerns: ^Kerns) {
	number: rawptr
	for i in 0 ..< kerns.count {
		if kerns.rooms[i] == room {
			number = kerns.numbers[i]
		}
	}
	if number == nil {
		room := room
		number = rawptr(CF.NumberCreate(nil, .Float32Type, &room))
		if kerns.count == len(kerns.rooms) {
			// More values than kept: this one goes at once.
			CF.AttributedStringSetAttribute(p.astr, CF.Range{from, to - from}, CT.kKernAttributeName, CF.TypeRef(number))
			CF.Release(CF.TypeRef(number))
			return
		}
		kerns.rooms[kerns.count], kerns.numbers[kerns.count] = room, number
		kerns.count += 1
	}
	CF.AttributedStringSetAttribute(p.astr, CF.Range{from, to - from}, CT.kKernAttributeName, CF.TypeRef(number))
}

@(private = "file")
kerns_release :: proc(kerns: ^Kerns) {
	for number in kerns.numbers[:kerns.count] {
		CF.Release(CF.TypeRef(number))
	}
}

// Makes a paragraph from UTF-8 text and the fonts of its parts. Bytes that
// are not valid UTF-8 show as "?".
// `paper`: the text is for paper (`paper_draw_line`), which draws it in
// the fill color of the context. `pieces`: byte offsets, in order, where
// its text gets another color. Each piece between two of them is a run of
// its own in the shaped lines (an attribute that differs from the one of
// the piece before), so a drawer that draws whole runs can give each its
// color: a part of a run drawn by itself has wrong text in a PDF.
paragraph_create :: proc(s: string, runs: []Run, paper := false, pieces: []int = nil, dir := Direction.Natural) -> ^Paragraph {
	p := new(Paragraph)
	p.len = len(s)
	ascii := true
	for i in 0 ..< len(s) {
		if s[i] >= 0x80 {
			ascii = false
			break
		}
	}
	bytes := transmute([]u8)s
	cleaned: []u8
	defer delete(cleaned)
	if !ascii {
		p.byte_to_16 = make([]i32, len(s) + 1)
		units: i32
		for i := 0; i < len(s); {
			r, width := utf8.decode_rune_in_string(s[i:])
			if r == utf8.RUNE_ERROR && width <= 1 {
				if cleaned == nil {
					cleaned = make([]u8, len(s))
					copy(cleaned, s)
					bytes = cleaned
				}
				cleaned[i] = '?'
				width = 1
			}
			for k in 0 ..< width {
				p.byte_to_16[i + k] = units
			}
			units += r >= 0x10000 ? 2 : 1
			i += width
		}
		p.byte_to_16[len(s)] = units
		// CoreFoundation takes a byte order mark at the start of the
		// bytes away, and the string is then one unit shorter than the
		// map above says (a range of a run is then out of the string).
		// A word joiner in its place has the same bytes and units, and
		// no width.
		if strings.has_prefix(s, "\xef\xbb\xbf") {
			if cleaned == nil {
				cleaned = make([]u8, len(s))
				copy(cleaned, s)
				bytes = cleaned
			}
			copy(cleaned, "\xe2\x81\xa0")
		}
	}
	str := CF.StringCreateWithBytes(nil, raw_data(bytes), CF.Index(len(bytes)), UTF8, false)
	if str == nil {
		// CoreFoundation refused text that the pass above took: show the
		// ASCII part.
		if cleaned == nil {
			cleaned = make([]u8, len(s))
			copy(cleaned, s)
		}
		for &b in cleaned {
			if b >= 0x80 {
				b = '?'
			}
		}
		delete(p.byte_to_16)
		p.byte_to_16 = nil
		str = CF.StringCreateWithBytes(nil, raw_data(cleaned), CF.Index(len(cleaned)), UTF8, false)
	}
	defer CF.Release(CF.TypeRef(str))
	p.len16 = int(CF.StringGetLength(str))
	if len(p.byte_to_16) > 0 {
		p.u16_to_byte = make([]i32, p.len16 + 1)
		// Each unit gets the byte where its character starts.
		for i := len(s); i >= 0; i -= 1 {
			if unit := int(p.byte_to_16[i]); unit <= p.len16 {
				p.u16_to_byte[unit] = i32(i)
			}
		}
		// The second unit of a pair points at the same character.
		for unit in 1 ..< p.len16 {
			if p.u16_to_byte[unit] == 0 {
				p.u16_to_byte[unit] = p.u16_to_byte[unit - 1]
			}
		}
	}
	p.astr = CF.AttributedStringCreateMutable(nil, 0)
	CF.AttributedStringReplaceString(p.astr, CF.Range{0, 0}, str)
	objects := 0
	for run in runs {
		objects += int(run.object != nil)
	}
	if objects > 0 {
		p.objects = make([]Object, objects)
		objects = 0
	}
	kerns: Kerns
	defer kerns_release(&kerns)
	for run in runs {
		start, end := to_16(p, run.start), to_16(p, run.end)
		if end > start && run.font != nil {
			CF.AttributedStringSetAttribute(p.astr, CF.Range{start, end - start}, CT.kFontAttributeName, CF.TypeRef(rawptr(run.font)))
		}
		// The reader's spacing: room after each character, and more
		// after each space, a group of spaces at a time.
		if (run.letter != 0 || run.word != 0) && end > start && run.object == nil {
			// No kerning of 0 for word spacing alone: an explicit 0 takes
			// the kerning of the font away from the pairs of letters.
			if run.letter != 0 {
				set_kern(p, start, end, run.letter, &kerns)
			}
			for i := run.start; run.word != 0; {
				from := next_space(s, i, run.end)
				if from >= run.end {
					break
				}
				i = from
				for i < run.end && space_at(s, i) > 0 {
					i += space_at(s, i)
				}
				set_kern(p, to_16(p, from), to_16(p, i), run.letter + run.word, &kerns)
			}
		}
		if run.after != 0 && end > start {
			// The room after the last character of the run (both units of
			// a pair), with its own spacing.
			// An object (an image) has none of the reader's spacing, as
			// above.
			last_byte := last_char_start(s, run.start, run.end)
			spacing := run.object == nil ? run.letter + (space_at(s, last_byte) > 0 ? run.word : 0) : 0
			set_kern(p, to_16(p, last_byte), end, run.after + spacing, &kerns)
		}
		if object, is_object := run.object.?; is_object && end > start {
			p.objects[objects] = object
			delegate := CT.RunDelegateCreate(&object_callbacks, &p.objects[objects])
			objects += 1
			CF.AttributedStringSetAttribute(p.astr, CF.Range{start, end - start}, CT.kRunDelegateAttributeName, CF.TypeRef(rawptr(delegate)))
			CF.Release(CF.TypeRef(rawptr(delegate)))
		}
	}
	if dir != .Natural && p.len16 > 0 {
		writing_dir := dir == .RTL ? CT.WritingDirection.RightToLeft : CT.WritingDirection.LeftToRight
		setting := CT.ParagraphStyleSetting {
			spec      = .BaseWritingDirection,
			valueSize = size_of(writing_dir),
			value     = &writing_dir,
		}
		para_style := CT.ParagraphStyleCreate(&setting, 1)
		CF.AttributedStringSetAttribute(p.astr, CF.Range{0, CF.Index(p.len16)}, CT.kParagraphStyleAttributeName, CF.TypeRef(rawptr(para_style)))
		CF.Release(CF.TypeRef(rawptr(para_style)))
	}
	if paper {
		set_paper(p, pieces)
	}
	return p
}

// A paragraph of paper (`paragraph_create`): its text takes the fill
// color of the context when it is drawn (a run with no color of its own
// is drawn black), and its pieces have an attribute that is 0 and 1 by
// turns (false and true), so two pieces next to each other differ.
@(private = "file")
set_paper :: proc(p: ^Paragraph, pieces: []int) {
	CF.AttributedStringSetAttribute(p.astr, CF.Range{0, CF.Index(p.len16)}, CT.kForegroundColorFromContextAttributeName, CF.TypeRef(CF.kBooleanTrue))
	if len(pieces) == 0 {
		return
	}
	key := PIECE_KEY
	name := CF.StringCreateWithBytes(nil, raw_data(key), CF.Index(len(key)), UTF8, false)
	defer CF.Release(CF.TypeRef(name))
	values := [2]CF.BooleanRef{CF.kBooleanFalse, CF.kBooleanTrue}
	start: CF.Index
	turn := 0
	for at in pieces {
		end := to_16(p, at)
		if end <= start {
			continue
		}
		CF.AttributedStringSetAttribute(p.astr, CF.Range{start, end - start}, CF.StringRef(name), CF.TypeRef(values[turn]))
		start, turn = end, 1 - turn
	}
	if end := CF.Index(p.len16); end > start {
		CF.AttributedStringSetAttribute(p.astr, CF.Range{start, end - start}, CF.StringRef(name), CF.TypeRef(values[turn]))
	}
}

@(private = "file")
PIECE_KEY :: "MDCorePiece"

paragraph_destroy :: proc(p: ^Paragraph) {
	if p == nil {
		return
	}
	if p.typesetter != nil {
		CF.Release(CF.TypeRef(p.typesetter))
	}
	CF.Release(CF.TypeRef(p.astr))
	delete(p.objects)
	delete(p.byte_to_16)
	delete(p.u16_to_byte)
	free(p)
}

// Width of the paragraph on one line, without wrapping.
paragraph_natural_width :: proc(p: ^Paragraph) -> f32 {
	if p.len == 0 {
		return 0
	}
	// From the typesetter of the paragraph, which its lines come from
	// too: the text is shaped one time for the two.
	line := CT.TypesetterCreateLine(typesetter(p), CF.Range{0, CF.Index(p.len16)})
	defer CF.Release(CF.TypeRef(line))
	return f32(CT.LineGetTypographicBounds(line, nil, nil, nil))
}

// The least width that the paragraph's lines can have with no word cut:
// the width of its widest piece between two places where a line can
// break (the rules of the system, which knows the breaks of each
// script), with no space at its end. A table on paper that cannot give
// a column this width is made smaller as a whole (`layout.paper_table`).
paragraph_least_width :: proc(p: ^Paragraph) -> f32 {
	if p.len == 0 {
		return 0
	}
	all := CF.Range{0, CF.Index(p.len16)}
	pieces := CF.StringTokenizerCreate(nil, CF.AttributedStringGetString(CF.AttributedStringRef(p.astr)), all, CF.kStringTokenizerUnitLineBreak, nil)
	if pieces == nil {
		return paragraph_natural_width(p)
	}
	defer CF.Release(CF.TypeRef(pieces))
	least: f64
	for CF.StringTokenizerAdvanceToNextToken(pieces) != CF.StringTokenizerTokenType_None {
		piece := CF.StringTokenizerGetCurrentTokenRange(pieces)
		line := CT.TypesetterCreateLine(typesetter(p), piece)
		least = max(least, CT.LineGetTypographicBounds(line, nil, nil, nil) - CT.LineGetTrailingWhitespaceWidth(line))
		CF.Release(CF.TypeRef(line))
	}
	return f32(least)
}

@(private)
shape_ascii :: proc(s: string, font: base.Font) -> (shaped: Ascii_Shape, own_font: bool) {
	runs := [1]Run{{start = 0, end = len(s), font = font}}
	p := paragraph_create(s, runs[:])
	defer paragraph_destroy(p)
	line := CT.TypesetterCreateLine(typesetter(p), CF.Range{0, CF.Index(len(s))})
	defer CF.Release(CF.TypeRef(line))
	shaped.width = f64(CT.LineGetTypographicBounds(line, nil, nil, nil))
	glyph_runs := CT.LineGetGlyphRuns(line)
	for r in 0 ..< CF.ArrayGetCount(glyph_runs) {
		run := CT.RunRef(CF.ArrayGetValueAtIndex(glyph_runs, r))
		run_font := base.Font(CF.DictionaryGetValue(CT.RunGetAttributes(run), rawptr(CT.kFontAttributeName)))
		count := int(CT.RunGetGlyphCount(run))
		if run_font == nil || !font_equal(run_font, font) || shaped.count + count > len(s) {
			return shaped, false
		}
		places: [len(WIDTHS_BETWEEN)]CG.Point
		CT.RunGetGlyphs(run, CF.Range{0, 0}, cast([^]CG.Glyph)&shaped.glyphs[shaped.count])
		CT.RunGetStringIndices(run, CF.Range{0, 0}, cast([^]CF.Index)&shaped.indices[shaped.count])
		CT.RunGetPositions(run, CF.Range{0, 0}, &places[0])
		for k in 0 ..< count {
			shaped.starts[shaped.count + k] = f64(places[k].x)
		}
		shaped.count += count
	}
	return shaped, true
}

// ---- Lines ------------------------------------------------------------------

@(private)
Line_Handle :: CT.LineRef

// The typesetter of a paragraph, made at its first use.
@(private)
typesetter :: proc(p: ^Paragraph) -> CT.TypesetterRef {
	if p.typesetter == nil {
		p.typesetter = CT.TypesetterCreateWithAttributedString(CF.AttributedStringRef(p.astr))
		shaped_texts += 1
	}
	return p.typesetter
}

// The line that starts at byte `start` and fits in `width`. False at the
// end of the paragraph. The caller owns the line (`line_destroy`).
paragraph_next_line :: proc(p: ^Paragraph, start: int, width: f32) -> (line: Line, ok: bool) {
	if start >= p.len {
		return
	}
	start16 := to_16(p, start)
	count := CT.TypesetterSuggestLineBreak(typesetter(p), start16, f64(width))
	if count <= 0 {
		return
	}
	line = Line {
		handle = CT.TypesetterCreateLine(p.typesetter, CF.Range{start16, count}),
		para   = p,
		start  = start,
		end    = to_byte(p, start16 + count),
	}
	line.width, line.ascent, line.descent = handle_numbers(line.handle)
	return line, true
}

@(private)
handle_make :: proc(p: ^Paragraph, start, end: int) -> Line_Handle {
	start16 := to_16(p, start)
	return CT.TypesetterCreateLine(typesetter(p), CF.Range{start16, to_16(p, end) - start16})
}

@(private)
handle_free :: proc(handle: Line_Handle) {
	CF.Release(CF.TypeRef(handle))
}

// The numbers of a shaped line: its width without the white space at
// its end, and how far it goes above and below the line that its text
// stands on.
@(private)
handle_numbers :: proc(handle: CT.LineRef) -> (width, ascent, descent: f32) {
	up, down: CG.Float
	all := CT.LineGetTypographicBounds(handle, &up, &down, nil)
	return f32(all - CT.LineGetTrailingWhitespaceWidth(handle)), f32(up), f32(down)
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
	handle := CT.TypesetterCreateLine(typesetter(p), CF.Range{to_16(p, p.len), 0})
	if handle == nil {
		return
	}
	return Line{handle = handle, para = p, start = p.len, end = p.len, ascent = last.ascent, descent = last.descent}, true
}

// Spreads the glyphs of a shaped line over `width`, as text that is
// justified: the room goes between its words. A line that the text
// system cannot justify stays as it is.
line_justify :: proc(line: ^Line, width: f32, again := false) {
	if line.handle == nil || (width <= line.width && !again) {
		return
	}
	justified := CT.LineCreateJustifiedLine(line.handle, 1.0, f64(width))
	if justified == nil {
		return
	}
	CF.Release(CF.TypeRef(line.handle))
	line.handle = justified
	line.width = width
	line.justified = true
}

// The columns of a buffer are the arrays that the text system fills.
#assert(size_of(CG.Glyph) == size_of(u16) && size_of(CG.Point) == size_of([2]f64) && size_of(CF.Index) == size_of(int))

// Puts the glyphs of the line in `out`. The text system writes each
// column of a run in one call; nothing here is done for each glyph, but
// the offsets of text that is not ASCII, which the text system counts
// in other units.
line_glyphs :: proc(line: Line, out: ^Glyph_Buffer) {
	clear(&out.runs)
	clear(&out.glyphs)
	glyphs := &out.glyphs
	runs := CT.LineGetGlyphRuns(line.handle)
	for r in 0 ..< CF.ArrayGetCount(runs) {
		run := CT.RunRef(CF.ArrayGetValueAtIndex(runs, r))
		n := int(CT.RunGetGlyphCount(run))
		if n == 0 {
			continue
		}
		font := base.Font(CF.DictionaryGetValue(CT.RunGetAttributes(run), rawptr(CT.kFontAttributeName)))
		first := len(glyphs)
		non_zero_resize(glyphs, first + n)
		CT.RunGetGlyphs(run, CF.Range{0, 0}, cast([^]CG.Glyph)&glyphs.id[first])
		CT.RunGetPositions(run, CF.Range{0, 0}, cast([^]CG.Point)&glyphs.at[first])
		CT.RunGetStringIndices(run, CF.Range{0, 0}, cast([^]CF.Index)&glyphs.index[first])
		append(&out.runs, Glyph_Run{font, first, first + n})
	}
	// The text system gives an index in its units of 16 bits; text with
	// only ASCII has the same index in bytes.
	if table := line.para.u16_to_byte; len(table) > 0 {
		last := len(table) - 1
		#no_bounds_check for k in 0 ..< len(glyphs) {
			glyphs.index[k] = int(table[clamp(glyphs.index[k], 0, last)])
		}
	}
}

// The x of the caret before the character at byte `index`.
line_x_for_index :: proc(line: Line, index: int) -> f32 {
	return f32(CT.LineGetOffsetForStringIndex(line.handle, to_16(line.para, index), nil))
}

line_flush_x :: proc(line: Line, flush, room: f32) -> f32 {
	if line.handle == nil {
		return (room - line.width) * flush
	}
	return f32(CT.LineGetPenOffsetForFlush(line.handle, CG.Float(flush), f64(room)))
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
	second: CG.Float
	first := CT.LineGetOffsetForStringIndex(line.handle, to_16(line.para, from), nil)
	CT.LineGetOffsetForStringIndex(line.handle, to_16(line.para, to), &second)
	return f32(first), f32(second)
}

line_x_ranges :: proc(line: Line, from, to: int, out: ^[dynamic][2]f32) {
	clear(out)
	if line.handle == nil || from >= to {
		return
	}
	from16, to16 := to_16(line.para, from), to_16(line.para, to)
	if from16 >= to16 {
		return
	}
	append_span :: proc(out: ^[dynamic][2]f32, lo, hi: f32) {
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
	runs := CT.LineGetGlyphRuns(line.handle)
	for r in 0 ..< CF.ArrayGetCount(runs) {
		run := CT.RunRef(CF.ArrayGetValueAtIndex(runs, r))
		rr := CT.RunGetStringRange(run)
		run_end := rr.location + rr.length
		if run_end <= from16 || rr.location >= to16 || CT.RunGetGlyphCount(run) == 0 {
			continue
		}
		pos: CG.Point
		CT.RunGetPositions(run, CF.Range{0, 1}, &pos)
		run_lo := f32(pos.x)
		run_hi := run_lo + f32(CT.RunGetTypographicBounds(run, CF.Range{0, 0}, nil, nil, nil))
		lo16, hi16 := max(rr.location, from16), min(run_end, to16)
		if lo16 == rr.location && hi16 == run_end {
			append_span(out, run_lo, run_hi)
			continue
		}
		run_rtl := .RightToLeft in CT.RunGetStatus(run)
		x0 := lo16 == rr.location ? (run_rtl ? run_hi : run_lo) : f32(CT.LineGetOffsetForStringIndex(line.handle, lo16, nil))
		x1 := hi16 == run_end ? (run_rtl ? run_lo : run_hi) : f32(CT.LineGetOffsetForStringIndex(line.handle, hi16, nil))
		append_span(out, min(x0, x1), max(x0, x1))
	}
	if len(out) == 0 {
		lo, hi := line_x_span(line, from, to)
		append(out, [2]f32{lo, hi})
	}
}

// The two places of a caret before the character at byte `index`: they
// are one place in text of one direction, and two where the direction of
// the text changes (the end of the run before it, and the start of the
// run after it).
line_x_pair_for_index :: proc(line: Line, index: int) -> (primary, secondary: f32) {
	second: CG.Float
	first := CT.LineGetOffsetForStringIndex(line.handle, to_16(line.para, index), &second)
	return f32(first), f32(second)
}

// The byte offset of the caret position nearest to `x`.
line_index_for_x :: proc(line: Line, x: f32) -> int {
	index := CT.LineGetStringIndexForPosition(line.handle, CG.Point{f64(x), 0})
	if index < 0 {
		return line.start
	}
	return clamp(to_byte(line.para, index), line.start, line.end)
}

// ---- Glyph bitmaps ----------------------------------------------------------

@(private)
SCRATCH :: 256 // px; a larger glyph is cut

Rasterizer :: struct {
	gray:  CG.ContextRef,
	color: CG.ContextRef,
	scale: f32,
}

rasterizer_destroy :: proc(r: ^Rasterizer) {
	if r.gray != nil {
		CG.ContextRelease(r.gray)
		CG.ContextRelease(r.color)
	}
	r^ = {}
}

rasterizer_set_scale :: proc(r: ^Rasterizer, scale: f32) {
	rasterizer_destroy(r)
	r.scale = scale
	gray_space := CG.ColorSpaceCreateDeviceGray()
	// sRGB, the color space of the layer: an emoji, which is a picture of
	// its own color space, is matched to it as it is drawn.
	rgb_space := CG.ColorSpaceCreateWithName(CG.ColorSpaceSRGB)
	r.gray = CG.BitmapContextCreate(nil, SCRATCH, SCRATCH, 8, SCRATCH, gray_space, CG.BitmapInfo(u32(CG.ImageAlphaInfo.None)))
	// BGRA, premultiplied: kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little
	r.color = CG.BitmapContextCreate(nil, SCRATCH, SCRATCH, 8, SCRATCH * 4, rgb_space, CG.BitmapInfo(u32(CG.ImageAlphaInfo.PremultipliedFirst) | 2 << 12))
	CG.ColorSpaceRelease(gray_space)
	CG.ColorSpaceRelease(rgb_space)
	for cg in ([2]CG.ContextRef{r.gray, r.color}) {
		CG.ContextScaleCTM(cg, f64(scale), f64(scale))
		CG.ContextSetShouldSmoothFonts(cg, false)
		CG.ContextSetAllowsFontSubpixelPositioning(cg, true)
		CG.ContextSetShouldSubpixelPositionFonts(cg, true)
		CG.ContextSetAllowsFontSubpixelQuantization(cg, false)
		CG.ContextSetShouldSubpixelQuantizeFonts(cg, false)
	}
	CG.ContextSetGrayFillColor(r.gray, 1, 1)
}

// Draws one glyph. False when the glyph has no pixels (a space).
rasterize :: proc(r: ^Rasterizer, font: base.Font, glyph: u16, bin: u8, is_color: bool) -> (bitmap: Bitmap, ok: bool) {
	g := CG.Glyph(glyph)
	rect := CT.FontGetBoundingRectsForGlyphs(ct_font(font), .Default, &g, nil, 1)
	if rect.size.width <= 0 || rect.size.height <= 0 {
		return
	}
	s := f64(r.scale)
	sub := f64(bin) / SUBPIXEL_BINS
	x0 := math.floor(rect.origin.x * s + sub) - 1
	y0 := math.floor(rect.origin.y * s) - 1
	x1 := math.ceil((rect.origin.x + rect.size.width) * s + sub) + 1
	y1 := math.ceil((rect.origin.y + rect.size.height) * s) + 1
	w := min(int(x1 - x0), SCRATCH)
	h := min(int(y1 - y0), SCRATCH)

	cg := is_color ? r.color : r.gray
	bpp := is_color ? 4 : 1
	CG.ContextClearRect(cg, CG.Rect{{0, 0}, {f64(w) / s + 1, f64(h) / s + 1}})
	pos := CG.Point{(sub - x0) / s, -y0 / s}
	CT.FontDrawGlyphs(ct_font(font), &g, &pos, 1, cg)
	// The bitmap's first row is the top; the glyph box sits in the
	// bottom-left corner.
	data := cast([^]u8)CG.BitmapContextGetData(cg)
	return Bitmap {
			pixels = data[(SCRATCH - h) * SCRATCH * bpp:],
			stride = SCRATCH * bpp,
			w = w,
			h = h,
			left = int(x0),
			top = int(y1),
		},
		true
}

// ---- Paper ------------------------------------------------------------------

// Draws a line into a context of CoreGraphics whose y goes down (a page
// of paper, `renderer.paper_draw`), its left at `x` and the line it
// stands on at `baseline`. Each run in the color of its piece (the piece
// of the byte where the run starts), and up by its `raise`. A run is drawn
// whole: a part of a run drawn by itself gives wrong text in a PDF, so
// the paragraphs of paper have a run for each piece (`paragraph_create`).
paper_draw_line :: proc(line: Line, ctx: rawptr, x, baseline: f32, pieces: []Color_Piece) {
	if line.handle == nil || len(pieces) == 0 {
		return
	}
	cg := CG.ContextRef(ctx)
	// The glyphs stand up in a context whose y goes down.
	CG.ContextSetTextMatrix(cg, CG.AffineTransform{1, 0, 0, -1, 0, 0})
	runs := CT.LineGetGlyphRuns(line.handle)
	piece := 0
	// The color of the context is set for the first run that is drawn:
	// the line can start with an object, whose run is not drawn.
	last: Maybe(base.Color)
	for r in 0 ..< CF.ArrayGetCount(runs) {
		run := CT.RunRef(CF.ArrayGetValueAtIndex(runs, r))
		// An object (a formula, a picture) has no glyph of its own: its
		// drawing is a step of its own. Its run would put the character
		// of an object in the text of a PDF.
		if CF.DictionaryGetValue(CT.RunGetAttributes(run), rawptr(CT.kRunDelegateAttributeName)) != nil {
			continue
		}
		at := to_byte(line.para, CT.RunGetStringRange(run).location)
		// The pieces are in the order of the text, and so are the runs
		// but for text of the other direction.
		if at < pieces[piece].start {
			piece = 0
		}
		for piece + 1 < len(pieces) && pieces[piece + 1].start <= at {
			piece += 1
		}
		p := pieces[piece]
		if p.color != last {
			paper_set_color(cg, p.color)
			last = p.color
		}
		CG.ContextSetTextPosition(cg, f64(x), f64(baseline - p.raise))
		CT.RunDraw(run, cg, CF.Range{0, 0})
	}
}

// Draws one glyph of `font` into a context of CoreGraphics whose y goes
// down, on the line at (`x`, `baseline`): the glyphs of a formula. It
// stands up by a flip of the CTM, not by the text matrix: PDFKit finds
// no text in a glyph drawn so. The text matrix and the text position are
// no part of the state that is saved: the ones of a line before
// (`paper_draw_line`) would flip the glyph and move its text in a PDF.
paper_draw_glyph :: proc(font: base.Font, glyph: u16, ctx: rawptr, x, baseline: f32, color: base.Color) {
	cg := CG.ContextRef(ctx)
	paper_set_color(cg, color)
	CG.ContextSaveGState(cg)
	defer CG.ContextRestoreGState(cg)
	CG.ContextSetTextMatrix(cg, CG.AffineTransform{1, 0, 0, 1, 0, 0})
	CG.ContextSetTextPosition(cg, 0, 0)
	CG.ContextTranslateCTM(cg, f64(x), f64(baseline))
	CG.ContextScaleCTM(cg, 1, -1)
	id := CG.Glyph(glyph)
	at := CG.Point{}
	CT.FontDrawGlyphs(CT.FontRef(rawptr(font)), &id, &at, 1, cg)
}

// The fill and the line color of a context of paper (sRGB, as the colors
// of the style).
paper_set_color :: proc(cg: CG.ContextRef, c: base.Color) {
	color := CG.ColorCreateSRGB(f64(c.r) / 255, f64(c.g) / 255, f64(c.b) / 255, f64(c.a) / 255)
	CG.ContextSetFillColorWithColor(cg, color)
	CG.ContextSetStrokeColorWithColor(cg, color)
	CG.ColorRelease(color)
}

// The outline of a glyph as the steps of an SVG path ("M1 2L3 4Z"), its
// pen at (x, y) with y going down (the outline of a font goes up). For
// a picture of a formula in a file: no font is in the file, so a reader
// shows the glyph as the core does. Nothing for a glyph with no outline
// (a space).
glyph_svg_path :: proc(font: base.Font, glyph: u16, x, y: f32, out: ^strings.Builder) {
	path := CT.FontCreatePathForGlyph(CT.FontRef(rawptr(font)), CG.Glyph(glyph), nil)
	if path == nil {
		return
	}
	defer CG.PathRelease(path)
	Walk :: struct {
		out:  ^strings.Builder,
		x, y: f64,
	}
	walk := Walk{out, f64(x), f64(y)}
	CG.PathApply(path, &walk, proc "c" (info: rawptr, element: ^CG.PathElement) {
		context = runtime.default_context()
		w := (^Walk)(info)
		points := ([^]CG.Point)(element.points)
		count := 0
		switch element.type {
		case .MoveToPoint:
			count = 1
			strings.write_byte(w.out, 'M')
		case .AddLineToPoint:
			count = 1
			strings.write_byte(w.out, 'L')
		case .AddQuadCurveToPoint:
			count = 2
			strings.write_byte(w.out, 'Q')
		case .AddCurveToPoint:
			count = 3
			strings.write_byte(w.out, 'C')
		case .CloseSubpath:
			strings.write_byte(w.out, 'Z')
		}
		for p in points[:count] {
			base.write_number(w.out, w.x + f64(p.x))
			strings.write_byte(w.out, ' ')
			base.write_number(w.out, w.y - f64(p.y))
			strings.write_byte(w.out, ' ')
		}
	})
}
