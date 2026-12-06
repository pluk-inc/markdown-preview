// The text backend for Apple systems: CoreText shapes the text, breaks the
// lines, and draws the glyphs.
//
// CoreText counts in UTF-16 units and the core in UTF-8 bytes. A paragraph
// that is not plain ASCII keeps two tables to change one into the other.
package text

import "../base"
import "core:math"
import "core:unicode/utf16"
import "core:unicode/utf8"
import CF "core:sys/darwin/CoreFoundation"
import CG "core:sys/darwin/CoreGraphics"
import CT "core:sys/darwin/CoreText"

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

// Makes a paragraph from UTF-8 text and the fonts of its parts. Bytes that
// are not valid UTF-8 show as "?".
paragraph_create :: proc(s: string, runs: []Run) -> ^Paragraph {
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
	for run in runs {
		start, end := to_16(p, run.start), to_16(p, run.end)
		if end > start && run.font != nil {
			CF.AttributedStringSetAttribute(p.astr, CF.Range{start, end - start}, CT.kFontAttributeName, CF.TypeRef(rawptr(run.font)))
		}
		if object, is_object := run.object.?; is_object && end > start {
			p.objects[objects] = object
			delegate := CT.RunDelegateCreate(&object_callbacks, &p.objects[objects])
			objects += 1
			CF.AttributedStringSetAttribute(p.astr, CF.Range{start, end - start}, CT.kRunDelegateAttributeName, CF.TypeRef(rawptr(delegate)))
			CF.Release(CF.TypeRef(rawptr(delegate)))
		}
	}
	return p
}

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

// ---- Lines ------------------------------------------------------------------

Line :: struct {
	handle:     CT.LineRef,
	para:       ^Paragraph,
	start, end: int, // bytes
	width:      f32, // without the white space at the end
	ascent:     f32,
	descent:    f32,
}

// The typesetter of a paragraph, made at its first use.
@(private)
typesetter :: proc(p: ^Paragraph) -> CT.TypesetterRef {
	if p.typesetter == nil {
		p.typesetter = CT.TypesetterCreateWithAttributedString(CF.AttributedStringRef(p.astr))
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
	handle := CT.TypesetterCreateLine(p.typesetter, CF.Range{start16, count})
	ascent, descent: CG.Float
	line_width := CT.LineGetTypographicBounds(handle, &ascent, &descent, nil)
	line_width -= CT.LineGetTrailingWhitespaceWidth(handle)
	return Line {
			handle = handle,
			para = p,
			start = start,
			end = to_byte(p, start16 + count),
			width = f32(line_width),
			ascent = f32(ascent),
			descent = f32(descent),
		},
		true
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

line_destroy :: proc(line: Line) {
	if line.handle != nil {
		CF.Release(CF.TypeRef(line.handle))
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
// fonts as the one that the line was broken from.
line_restore :: proc(line: ^Line, p: ^Paragraph) {
	start16 := to_16(p, line.start)
	line.handle = CT.TypesetterCreateLine(typesetter(p), CF.Range{start16, to_16(p, line.end) - start16})
	line.para = p
}

// True while the line has its shaped glyphs.
line_shaped :: proc(line: Line) -> bool {
	return line.handle != nil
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

// The two places of a caret before the character at byte `index`: they
// are one place in text of one direction, and two where the direction of
// the text changes (the end of the run before it, and the start of the
// run after it).
line_x_pair_for_index :: proc(line: Line, index: int) -> (primary, secondary: f32) {
	second: CG.Float
	first := CT.LineGetOffsetForStringIndex(line.handle, to_16(line.para, index), &second)
	return f32(first), f32(second)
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
