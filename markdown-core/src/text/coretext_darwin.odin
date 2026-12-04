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

// ---- Widths with no shaping -------------------------------------------------

// The first and the number of the characters that `Widths` knows: the
// ASCII characters that show.
@(private)
WIDTHS_FIRST :: 0x20
@(private)
WIDTHS_COUNT :: 0x7f - WIDTHS_FIRST

// A number of `Widths` that was not asked for yet, and one of text that
// the font does not shape as its own glyph for each character.
@(private)
WIDTH_NEW :: -1e300
@(private)
WIDTH_NONE :: 1e300

// The widths of ASCII text in one font, with no shaping of the text: the
// text system shapes each character and each pair of characters one
// time, and the width of a text is the sum of what its characters and
// its pairs gave. That sum is the width that the shaped text has, as
// long as the font shapes each character to its own glyph and only
// moves it for the one beside it (kerning).
//
// So a character has no number here when the font gives it another
// glyph beside other characters: as a pair (a ligature), or between two
// (the ":" of the font of the system is another glyph between capital
// letters and digits, with other kerning). A text with such a character
// or pair has no width here, and the caller shapes it. Measured: where
// a text has a width here, it is the width of the shaped text below
// 0.001 points, for each of the 857,375 texts of three ASCII characters
// in three faces of the font of the system, and for 23,375 texts of 2
// to 14 random characters in each of 25 fonts of the system. That is a
// measure and no proof: a font can shape a character by more than the
// two beside it in a way that this does not find (before the check
// between two characters, one text of a font of hand writing was 4.8
// points off). A caller that needs the exact width shapes some of its
// texts and looks (`widths_distrust`).
//
// Shaping a table cell costs about 7 microseconds, and this sum about
// 0.1: a table of many rows is measured with this, and only the cells
// that show are shaped.
Widths :: struct {
	font:            base.Font, // retained
	ascent, descent: f32, // of the font, as a line of its text has them
	// A text in the font was not as wide as its sum: no text of the
	// font is measured here.
	distrusted:      bool,
	// The width of each character alone.
	single:          [WIDTHS_COUNT]f64,
	// For each first character, made when a text has it: what each pair
	// with it is wider than its two characters alone (less than 0 for
	// most pairs with kerning).
	pairs:           [WIDTHS_COUNT][]f64,
}

// One character of a text: its width alone, and what the pair of it and
// the character before it is wider than the two alone.
Advance :: struct {
	single, kern: f64,
}

widths_create :: proc(font: base.Font) -> ^Widths {
	w := new(Widths)
	w.font = font_retain(font)
	w.ascent, w.descent, _ = font_metrics(font)
	for &single in w.single {
		single = WIDTH_NEW
	}
	return w
}

widths_destroy :: proc(w: ^Widths) {
	if w == nil {
		return
	}
	for row in w.pairs {
		delete(row)
	}
	font_release(w.font)
	free(w)
}

// A text of the font was shaped and is not as wide as `widths_measure`
// said: the font is not as `Widths` needs it, and no text of it is
// measured from now on.
widths_distrust :: proc(w: ^Widths) {
	w.distrusted = true
}

// The width of `s` on one line in the font, as `paragraph_natural_width`
// gives it for a paragraph of that text. `before`: the character before
// `s` in the same run of the font (text of two spans with one font is
// one run), 0 for none. `each`, when it is given: the numbers of each
// byte of `s`. False for text that this cannot measure: a byte that is
// no ASCII character that shows, a character that the font has no
// glyph for, and a character or a pair that the font shapes to other
// glyphs.
widths_measure :: proc(w: ^Widths, s: string, before: u8 = 0, each: []Advance = nil) -> (width: f64, ok: bool) {
	if w.distrusted {
		return 0, false
	}
	last := int(before) - WIDTHS_FIRST
	#no_bounds_check for i in 0 ..< len(s) {
		c := int(s[i]) - WIDTHS_FIRST
		if c < 0 || c >= WIDTHS_COUNT {
			return 0, false
		}
		single := w.single[c]
		if single == WIDTH_NEW {
			single = widths_shape(w, -1, c)
		}
		pair: f64
		if last >= 0 {
			row := w.pairs[last]
			pair = row == nil ? WIDTH_NEW : row[c]
			if pair == WIDTH_NEW {
				pair = widths_shape(w, last, c)
			}
		}
		// A character or a pair with no number is larger than each sum.
		width += single + pair
		if each != nil {
			each[i] = {single, pair}
		}
		last = c
	}
	return width, width < WIDTH_NONE / 2
}

// The characters that each character is shaped between, to see if it
// is its own glyph there: capital letters, digits, small letters, and
// itself ("?" is the character).
@(private)
WIDTHS_BETWEEN :: "H?H0?0n?n???"

// Shapes one character (`first` below 0), or a pair, and keeps what it
// gave: its width, or `WIDTH_NONE`.
@(private)
widths_shape :: proc(w: ^Widths, first, second: int) -> f64 {
	// True when the font shaped a text to the glyph of each of its
	// characters (of the ones that are `only`, if that is not 0), in
	// that font.
	own_glyphs :: proc(w: ^Widths, s: string, line: CT.LineRef, only: u8 = 0) -> bool {
		glyphs: [len(WIDTHS_BETWEEN)]CG.Glyph
		indices: [len(WIDTHS_BETWEEN)]CF.Index
		found := 0
		runs := CT.LineGetGlyphRuns(line)
		for r in 0 ..< CF.ArrayGetCount(runs) {
			run := CT.RunRef(CF.ArrayGetValueAtIndex(runs, r))
			font := base.Font(CF.DictionaryGetValue(CT.RunGetAttributes(run), rawptr(CT.kFontAttributeName)))
			count := int(CT.RunGetGlyphCount(run))
			if font == nil || !font_equal(font, w.font) || found + count > len(s) {
				return false
			}
			CT.RunGetGlyphs(run, CF.Range{0, 0}, &glyphs[found])
			CT.RunGetStringIndices(run, CF.Range{0, 0}, &indices[found])
			found += count
		}
		for i in 0 ..< len(s) {
			if only != 0 && s[i] != only {
				continue
			}
			own := font_glyph(w.font, rune(s[i]))
			has := false
			for k in 0 ..< found {
				has ||= int(indices[k]) == i && u16(glyphs[k]) == own
			}
			if own == 0 || !has {
				return false
			}
		}
		return only != 0 || found == len(s)
	}
	shaped :: proc(w: ^Widths, s: string, only: u8 = 0) -> (width: f64, own: bool) {
		runs := [1]Run{{start = 0, end = len(s), font = w.font}}
		p := paragraph_create(s, runs[:])
		defer paragraph_destroy(p)
		line := CT.TypesetterCreateLine(typesetter(p), CF.Range{0, CF.Index(len(s))})
		defer CF.Release(CF.TypeRef(line))
		return f64(CT.LineGetTypographicBounds(line, nil, nil, nil)), own_glyphs(w, s, line, only)
	}
	if first < 0 {
		char := u8(second + WIDTHS_FIRST)
		one := [1]u8{char}
		width, own := shaped(w, string(one[:]))
		if own {
			pattern := WIDTHS_BETWEEN
			between: [len(WIDTHS_BETWEEN)]u8
			for &b, i in between {
				b = pattern[i] == '?' ? char : pattern[i]
			}
			_, own = shaped(w, string(between[:]), char)
		}
		w.single[second] = own ? width : WIDTH_NONE
		return w.single[second]
	}
	if w.pairs[first] == nil {
		w.pairs[first] = make([]f64, WIDTHS_COUNT)
		for &pair in w.pairs[first] {
			pair = WIDTH_NEW
		}
	}
	// The two characters are there: `widths_measure` asked for them
	// before the pair.
	a, b := w.single[first], w.single[second]
	two := [2]u8{u8(first + WIDTHS_FIRST), u8(second + WIDTHS_FIRST)}
	width, own := shaped(w, string(two[:]))
	w.pairs[first][second] = own && a != WIDTH_NONE && b != WIDTH_NONE ? width - a - b : WIDTH_NONE
	return w.pairs[first][second]
}

// How a character of ASCII is in a line break, for `widths_break`.
@(private)
Break_Class :: enum u8 {
	Other, // the text system can break a line at it in a way that is not known here
	Space,
	Word, // no line breaks at it
	Open, // at the start of a word: no line breaks after it
	Close, // at the end of a word: no line breaks before it
}

@(private, rodata)
BREAK_CLASSES := [WIDTHS_COUNT]Break_Class {
	' ' - WIDTHS_FIRST = .Space,
	'0' - WIDTHS_FIRST ..= '9' - WIDTHS_FIRST = .Word,
	'A' - WIDTHS_FIRST ..= 'Z' - WIDTHS_FIRST = .Word,
	'a' - WIDTHS_FIRST ..= 'z' - WIDTHS_FIRST = .Word,
	'\'' - WIDTHS_FIRST = .Word,
	'"' - WIDTHS_FIRST = .Word,
	'#' - WIDTHS_FIRST = .Word,
	'&' - WIDTHS_FIRST = .Word,
	'*' - WIDTHS_FIRST = .Word,
	'@' - WIDTHS_FIRST = .Word,
	'=' - WIDTHS_FIRST = .Word,
	'_' - WIDTHS_FIRST = .Word,
	'<' - WIDTHS_FIRST = .Word,
	'>' - WIDTHS_FIRST = .Word,
	'~' - WIDTHS_FIRST = .Word,
	'^' - WIDTHS_FIRST = .Word,
	'`' - WIDTHS_FIRST = .Word,
	'(' - WIDTHS_FIRST = .Open,
	'[' - WIDTHS_FIRST = .Open,
	'{' - WIDTHS_FIRST = .Open,
	'.' - WIDTHS_FIRST = .Close,
	',' - WIDTHS_FIRST = .Close,
	';' - WIDTHS_FIRST = .Close,
	':' - WIDTHS_FIRST = .Close,
	'!' - WIDTHS_FIRST = .Close,
	'?' - WIDTHS_FIRST = .Close,
	')' - WIDTHS_FIRST = .Close,
	']' - WIDTHS_FIRST = .Close,
	'}' - WIDTHS_FIRST = .Close,
}

// True for a text that `widths_break` knows the line breaks of: words
// with one space between them, each some letters, digits, and signs
// that no line breaks at, with brackets that open before them and
// brackets that close and marks of a sentence after them. The text
// system breaks such a text only after its spaces (measured: the same
// lines as `paragraph_next_line` for 3,700 lines of random words in
// eight fonts, for each sign here, and not for each other sign of
// ASCII, which is why they are not here).
widths_breaks_known :: proc(s: string) -> bool {
	// What of a word was there: nothing, its start, its letters, its end.
	Part :: enum {
		None,
		Open,
		Word,
		Close,
	}
	part := Part.None
	for i in 0 ..< len(s) {
		c := int(s[i]) - WIDTHS_FIRST
		if c < 0 || c >= WIDTHS_COUNT {
			return false
		}
		switch BREAK_CLASSES[c] {
		case .Other:
			return false
		case .Space:
			// After a word, and not two.
			if part != .Word && part != .Close {
				return false
			}
			part = .None
		case .Open:
			if part != .None && part != .Open {
				return false
			}
			part = .Open
		case .Word:
			if part == .Close {
				return false
			}
			part = .Word
		case .Close:
			if part != .Word && part != .Close {
				return false
			}
			part = .Close
		}
	}
	return part == .Word || part == .Close
}

// How near to the width of its room a line can be in `widths_break`, in
// points: nearer, the text system can break it at another word.
@(private)
BREAK_NEAR :: 0.001

// The line of a text that starts at byte `start` and fits in `width`,
// as `paragraph_next_line` gives it, with no shaping: its end, and its
// width without the space at its end. `s` is a text that
// `widths_breaks_known` is true for, and `each` has the numbers of its
// bytes (`widths_measure`). False for a line that must be shaped: its
// first word is wider than the room (the text system breaks in the
// word), or a word ends as near to the end of the room as
// `BREAK_NEAR`.
widths_break :: proc(s: string, each: []Advance, start: int, width: f64) -> (end: int, line_width: f64, ok: bool) {
	// The kerning of a pair is in the room of its first character: the
	// width of a line has the kerning of its last letter and the space
	// after it, and not the one of its first letter and the space
	// before it.
	x: f64
	end = start
	#no_bounds_check for i := start; i < len(s); {
		word := x
		j := i
		for ; j < len(s) && s[j] != ' '; j += 1 {
			word += each[j].single + (j > start ? each[j].kern : 0)
		}
		with := word + (j < len(s) ? each[j].kern : 0)
		if abs(with - width) < BREAK_NEAR {
			return 0, 0, false
		}
		if with > width {
			break
		}
		line_width = with
		end = j < len(s) ? j + 1 : j
		x = j < len(s) ? with + each[j].single : word
		i = end
	}
	return end, line_width, end > start
}

// ---- Lines ------------------------------------------------------------------

Line :: struct {
	handle:     CT.LineRef,
	para:       ^Paragraph,
	start, end: int, // bytes
	width:      f32, // without the white space at the end
	ascent:     f32,
	descent:    f32,
	// The line was made with no shaping (`line_unshaped`): its width is
	// the one of `Widths`. `line_restore` gives it the numbers of its
	// shaped text.
	unshaped:   bool,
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
	line = Line {
		handle = CT.TypesetterCreateLine(p.typesetter, CF.Range{start16, count}),
		para   = p,
		start  = start,
		end    = to_byte(p, start16 + count),
	}
	line.width, line.ascent, line.descent = line_numbers(line.handle)
	return line, true
}

// The numbers of a shaped line: its width without the white space at
// its end, and how far it goes above and below the line that its text
// stands on.
@(private = "file")
line_numbers :: proc(handle: CT.LineRef) -> (width, ascent, descent: f32) {
	up, down: CG.Float
	all := CT.LineGetTypographicBounds(handle, &up, &down, nil)
	return f32(all - CT.LineGetTrailingWhitespaceWidth(handle)), f32(up), f32(down)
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
// fonts as the one that the line was broken from. A line that was never
// shaped (`line_unshaped`) gets the numbers of its shaped text.
line_restore :: proc(line: ^Line, p: ^Paragraph) {
	start16 := to_16(p, line.start)
	line.handle = CT.TypesetterCreateLine(typesetter(p), CF.Range{start16, to_16(p, line.end) - start16})
	line.para = p
	if line.unshaped {
		line.width, line.ascent, line.descent = line_numbers(line.handle)
		line.unshaped = false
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
