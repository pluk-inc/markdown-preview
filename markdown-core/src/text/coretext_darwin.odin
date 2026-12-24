// The text backend for Apple systems: CoreText shapes the text, breaks the
// lines, and draws the glyphs.
//
// CoreText counts in UTF-16 units and the core in UTF-8 bytes. A paragraph
// that is not plain ASCII keeps two tables to change one into the other.
package text

import "../base"
import "base:runtime"
import "core:bytes"
import "core:math"
import "core:strings"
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

// The first byte from `from` to `end` of a text where a space for word
// spacing starts (`space_at`), or `end`: with the bytes procedures, 16
// bytes in a step, for the text of a long paragraph. It reads a window
// of the text at a time: a search to the end for a space, for each
// space with no break before it, would read a long text again for each
// one.
@(private)
next_space :: proc(s: string, from, end: int) -> int {
	WINDOW :: 256
	for start := from; start < end; start += WINDOW {
		window := transmute([]u8)s[start:min(start + WINDOW, end)]
		at := bytes.index_byte(window, ' ')
		if at < 0 {
			at = len(window)
		}
		// A space with no break (C2 A0) before it.
		for i := 0; i < at; {
			j := bytes.index_byte(window[i:at], 0xC2)
			if j < 0 {
				break
			}
			if c := start + i + j; c + 1 < end && s[c + 1] == 0xA0 {
				return c
			}
			i += j + 1
		}
		if at < len(window) {
			return start + at
		}
	}
	return end
}

// How many bytes the space at a byte of a text has, for word spacing:
// a space or a space with no break (as `word-spacing` of the web page),
// 0 for another character.
@(private)
space_at :: proc(s: string, at: int) -> int {
	if s[at] == ' ' {
		return 1
	}
	if s[at] == 0xC2 && at + 1 < len(s) && s[at + 1] == 0xA0 {
		return 2
	}
	return 0
}

// The byte where the last character of s[start:end] starts.
@(private)
last_char_start :: proc(s: string, start, end: int) -> int {
	_, size := utf8.decode_last_rune_in_string(s[start:end])
	return end - max(size, 1)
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
// What is not such a sum, in three steps:
//
// - A pair that the font shapes to other glyphs (a ligature) has no
//   number.
// - A character that is its own glyph alone and another one between
//   other characters is contextual (the ":" of the font of the system
//   between capital letters and digits, with other kerning: "V:V" was
//   1.8 points wider than its pairs). It has a number for each two
//   characters that it stands between (`widths_between`), shaped one
//   time for the two, so "12:30:07" is a sum.
// - A word with a pair that has no number, with two contextual
//   characters side by side, or that is not ASCII has no sum: it is
//   shaped one time as a whole and kept (`Word`).
//
// So the text system shapes what is new in the characters and the
// words of a text, not each text. Measured: where a text has a width
// here, it is the width of the shaped text below 0.001 points, for
// each of the 857,375 texts of three ASCII characters in three faces
// of the font of the system, for the 28,561 texts of five characters
// with a ":" in the middle, from 13 characters, in four of its faces,
// for 23,375 texts of 2 to 14 random characters in each of 25 fonts of
// the system, and for 300 texts of words of 14 scripts (Latin with
// accents, Cyrillic, Greek, Chinese, Japanese, Korean, Thai, emoji) in
// each of 17 fonts. That is a measure and no proof: a font can shape a
// character by more than the two beside it in a way that this does
// not find (before the check between two characters, one text of a
// font of hand writing was 4.8 points off). A caller that needs the
// exact width shapes some of its texts and looks (`widths_distrust`).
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
	// The characters that the font gives another glyph between other
	// characters (the ":" of the font of the system between capital
	// letters and digits): such a one has a number for each two
	// characters that it stands between (`between`), not a pair with
	// each of the two.
	contextual:      bit_set[0 ..< WIDTHS_COUNT;u128],
	// For a contextual character and the characters before and after
	// it (`widths_between`): the numbers of the character there.
	between:         map[u32]Between,
	// The words that have no sum (`Word`), by their bytes. The keys are
	// memory of their own.
	words:           map[string]Word,
}

// A word that the sum of characters and pairs cannot measure (a
// character that is not ASCII, or one that the font gives another
// glyph in it: "12:30", "Привет", "🙂"), shaped one time as a whole: its
// width alone, and what a space before it and a space after it make
// the two wider than they are alone. The last two are made when a text
// has the word beside a space.
//
// So the text system shapes a text one time for each word that is new,
// not one time for each cell that has it. The sum of such words with
// their spaces is the width of the shaped text as long as a space is
// placed by the two glyphs beside it only.
Word :: struct {
	width, left, right: f64,
}

// How many words a font keeps, and how long a word can be: 4 MB of
// words at most, with the room of the list. When a font has its number
// of words, all of them go and the list starts again: the words of a
// text that is gone do not hold the room of the ones of the text that
// is there. A table of a million words that all differ costs what it
// cost with no `Widths`. A longer word has no width here (the caller
// shapes its text).
@(private)
WORDS_MOST :: 32768
@(private)
WORD_BYTES_MOST :: 128

// How many numbers of contextual characters a font keeps (`between`).
// One such character has 9,216 at most; a font with more of them than
// this has room for is one that shapes each letter by the ones around
// it, and its words are shaped as a whole.
@(private)
BETWEEN_MOST :: 32768

// The numbers of a contextual character between two characters, from
// the three shaped as one text: what the glyph before it is wider
// than alone, how wide its own glyph is there, and what the glyph
// after it is wider than alone. A width of `WIDTH_NONE`: no numbers.
@(private)
Between :: struct {
	kern, single, after: f64,
}

// One byte of a text: the width of its character alone, and what the
// pair of it and the character before it is wider than the two alone.
// A contextual character has the width of its glyph between the two
// characters beside it, and the character after it has no pair with
// it: that one is as wide as its glyph after the character (`Between`).
// `fixed`: no line ends before or after the byte in its word with no
// shaping. A byte of a word that was shaped as a whole (`Word`), whose
// width is all at its first byte; and a contextual character: a line
// of the text system that starts or ends beside one has another width
// than its bytes have in the text (measured: 0.15 points for "1g"
// after a ":", and not the width of "1g" as a text of its own in each
// case).
Advance :: struct {
	single, kern: f64,
	fixed:        bool,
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
	words_clear(w)
	delete(w.words)
	delete(w.between)
	font_release(w.font)
	free(w)
}

// A text of the font was shaped and is not as wide as `widths_measure`
// said: the font is not as `Widths` needs it, and no text of it is
// measured from now on.
widths_distrust :: proc(w: ^Widths) {
	w.distrusted = true
}

@(private)
words_clear :: proc(w: ^Widths) {
	for word in w.words {
		delete(word)
	}
	clear(&w.words)
}

// The number of the space in the tables of `Widths`.
@(private)
SPACE :: ' ' - WIDTHS_FIRST

// The width of `s` on one line in the font, as `paragraph_natural_width`
// gives it for a paragraph of that text: all of a run of one font
// (text of two spans with one font is one run). `each`, when it is
// given: the numbers of each byte of `s`.
//
// Most texts are a sum of their characters and pairs (`widths_sum`).
// One that is not is measured word by word (what is between its
// spaces): a word that has a sum by it, and each other word by its
// shaped text, which is kept (`Word`). False for text that this cannot
// measure: a word with a byte that is no character (a line break, a
// tab), and a word that has no sum and is too long or of a script
// from right to left.
widths_measure :: proc(w: ^Widths, s: string, each: []Advance = nil) -> (width: f64, ok: bool) {
	if w.distrusted {
		return 0, false
	}
	if sum, _, summed := widths_sum(w, s, {last = -1}, -1, each); summed {
		return sum, true
	}
	at := Sum_Place {
		last = -1,
	}
	// What the space after a word that was shaped as a whole is wider
	// for that word (`Word.right`): it has no pair with it.
	right: f64
	for i := 0; i < len(s); {
		end := i + 1
		if s[i] != ' ' {
			for end < len(s) && s[end] != ' ' {
				end += 1
			}
		}
		piece := each == nil ? nil : each[i:end]
		sum, after, summed := widths_sum(w, s[i:end], at, end < len(s) ? SPACE : -1, piece)
		if summed {
			// A space, or a word with a sum.
			width += sum + right
			if piece != nil {
				piece[0].kern += right
			}
			at, right = after, 0
		} else {
			word := widths_word(w, s[i:end], left = at.last == SPACE, right = end < len(s)) or_return
			left := at.last == SPACE ? word.left : 0
			width += word.width + left
			for &byte in piece {
				byte = {fixed = true}
			}
			if piece != nil {
				piece[0].single, piece[0].kern = word.width, left
			}
			at, right = {last = -1}, word.right
		}
		i = end
	}
	return width, true
}

// What a sum goes on from: the character before the place, for its
// pair (below 0 for none), and what the character at the place is
// wider after a contextual character (`Between.after`).
@(private)
Sum_Place :: struct {
	last:  int,
	extra: f64,
}

// The sum of the characters and the pairs of some ASCII characters,
// from `at` on, with the character `next` after them (below 0 for
// none). Returns what the text after them goes on from. False for a
// text with a character or a pair that has no number.
@(private)
widths_sum :: proc(w: ^Widths, s: string, at: Sum_Place, next: int, each: []Advance) -> (width: f64, after: Sum_Place, ok: bool) {
	at := at
	#no_bounds_check for i in 0 ..< len(s) {
		c := int(s[i]) - WIDTHS_FIRST
		if c < 0 || c >= WIDTHS_COUNT {
			return
		}
		single := widths_single(w, c) + at.extra
		pair: f64
		if c in w.contextual {
			// Its numbers are of it and the two characters beside it: no
			// pair with the one before it, and the one after it has
			// none with it.
			following := next
			if i + 1 < len(s) {
				following = int(s[i + 1]) - WIDTHS_FIRST
				if following < 0 || following >= WIDTHS_COUNT {
					return
				}
			}
			between := widths_between(w, at.last, c, following)
			// Not after another one: that one is no neighbour with
			// numbers.
			single, pair = between.single + at.extra, between.kern
			at = {-1, between.after}
		} else {
			if at.last >= 0 {
				pair = widths_pair(w, at.last, c)
			}
			at = {c, 0}
		}
		// A character or a pair with no number is larger than each sum.
		if single + pair >= WIDTH_NONE / 2 {
			return
		}
		width += single + pair
		if each != nil {
			each[i] = {single = single, kern = pair, fixed = c in w.contextual}
		}
	}
	return width, at, true
}

// The width of a character alone, or `WIDTH_NONE`.
@(private)
widths_single :: #force_inline proc(w: ^Widths, char: int) -> f64 {
	#no_bounds_check {
		single := w.single[char]
		if single == WIDTH_NEW {
			single = widths_shape(w, -1, char)
		}
		return single
	}
}

// What the pair of two characters is wider than the two alone, or
// `WIDTH_NONE`.
@(private)
widths_pair :: #force_inline proc(w: ^Widths, first, second: int) -> f64 {
	#no_bounds_check {
		row := w.pairs[first]
		pair := row == nil ? WIDTH_NEW : row[second]
		if pair == WIDTH_NEW {
			pair = widths_shape(w, first, second)
		}
		return pair
	}
}

// The numbers of a contextual character between the characters `before`
// and `after` (below 0 for none: the edge of its run), shaped one time
// for the two. So "12:30:07" is a sum, with one shaping for each two
// characters that a ":" stands between, not one for each time. No
// numbers when one of the two is contextual too ("::"), has no number,
// or is another glyph beside the character; the word is then shaped as
// a whole (`Word`).
@(private)
widths_between :: proc(w: ^Widths, before, char, after: int) -> Between {
	NONE :: Between {
		single = WIDTH_NONE,
	}
	key := u32(char) << 16 | u32(before + 1) << 8 | u32(after + 1)
	if found, has := w.between[key]; has {
		return found
	}
	text: [3]u8
	count, at := 0, 0
	for n, side in ([2]int{before, after}) {
		if side == 1 {
			at = count
			text[count] = u8(char + WIDTHS_FIRST)
			count += 1
		}
		if n < 0 {
			continue
		}
		if widths_single(w, n) == WIDTH_NONE || n in w.contextual {
			return NONE
		}
		text[count] = u8(n + WIDTHS_FIRST)
		count += 1
	}
	// Where each of the glyphs starts, and where the last one ends.
	starts: [4]f64
	width, own := widths_shaped(w, string(text[:count]), skip = at, starts = &starts)
	starts[count] = width
	number := NONE
	if own {
		number = {
			kern   = before >= 0 ? starts[1] - w.single[before] : 0,
			single = starts[at + 1] - starts[at],
			after  = after >= 0 ? width - starts[at + 1] - w.single[after] : 0,
		}
	}
	if len(w.between) < BETWEEN_MOST {
		w.between[key] = number
	}
	return number
}

// True for a character that ends a line, or is none that shows.
is_line_break :: proc(char: rune) -> bool {
	return char < 0x20 || char == 0x7f || char == 0x85 || char == 0x2028 || char == 0x2029
}

// The word of some bytes that has no sum, shaped when it is new. `left`
// and `right`: a space is before it, and after it. False for a word
// that has no width here: one that is too long, one with a byte or a
// character that is a line break or no character, and one from right
// to left.
@(private)
widths_word :: proc(w: ^Widths, s: string, left, right: bool) -> (word: Word, ok: bool) {
	if len(s) > WORD_BYTES_MOST {
		return
	}
	space := widths_single(w, SPACE)
	if space == WIDTH_NONE {
		return
	}
	found := &w.words[s]
	if found == nil {
		for i := 0; i < len(s); {
			char, size := utf8.decode_rune_in_string(s[i:])
			if is_line_break(char) || (char == utf8.RUNE_ERROR && size <= 1) {
				return
			}
			// Text from right to left (Hebrew, Arabic, and the marks
			// that turn a text): the space beside such a word stands at
			// its other side, beside another glyph, so the word has no
			// `left` and `right` that are true in each text (measured:
			// 0.2 to 1.9 points off).
			if (char >= 0x590 && char <= 0x8ff) || (char >= 0xfb1d && char <= 0xfdff) || (char >= 0xfe70 && char <= 0xfeff) || (char >= 0x10800 && char <= 0x10fff) || (char >= 0x1e800 && char <= 0x1efff) || char == 0x200e || char == 0x200f || (char >= 0x202a && char <= 0x202e) || (char >= 0x2066 && char <= 0x2069) {
				return
			}
			i += size
		}
		// No room: the words of before go.
		if len(w.words) >= WORDS_MOST {
			words_clear(w)
		}
		key := strings.clone(s)
		w.words[key] = {f64(text_width(s, w.font)), WIDTH_NEW, WIDTH_NEW}
		found = &w.words[key]
	}
	// A shaping for each side. One shaping of the word between two
	// spaces, with the places of the word and of the second space
	// (`CTLineGetOffsetForStringIndex`), gives other numbers for some
	// words ("…" was 0.28 points off in the font of the system): the
	// place of a caret is not always where the next glyph starts.
	buffer: [WORD_BYTES_MOST + 1]u8
	if left && found.left == WIDTH_NEW {
		buffer[0] = ' '
		copy(buffer[1:], s)
		found.left = f64(text_width(string(buffer[:len(s) + 1]), w.font)) - space - found.width
	}
	if right && found.right == WIDTH_NEW {
		copy(buffer[:], s)
		buffer[len(s)] = ' '
		found.right = f64(text_width(string(buffer[:len(s) + 1]), w.font)) - space - found.width
	}
	return found^, true
}

// The characters that each character is shaped between, to see if it
// is its own glyph there: capital letters, digits, small letters, and
// itself ("?" is the character).
@(private)
WIDTHS_BETWEEN :: "H?H0?0n?n???"

// Shapes a text of some ASCII characters in the font of `w`: its width,
// and true when the font shaped it to the glyph of each of its
// characters, in that font (no other font took its place, no glyph
// stands for two characters or is another form). `only`: the test is
// for that character alone; `skip`: not for the character at that
// place. `starts`, when it is given: where the glyph of each character
// starts, for a text that has one glyph for each character, in their
// order (false if not).
@(private)
widths_shaped :: proc(w: ^Widths, s: string, only: u8 = 0, skip := -1, starts: ^[4]f64 = nil) -> (width: f64, own: bool) {
	runs := [1]Run{{start = 0, end = len(s), font = w.font}}
	p := paragraph_create(s, runs[:])
	defer paragraph_destroy(p)
	line := CT.TypesetterCreateLine(typesetter(p), CF.Range{0, CF.Index(len(s))})
	defer CF.Release(CF.TypeRef(line))
	width = f64(CT.LineGetTypographicBounds(line, nil, nil, nil))
	glyphs: [len(WIDTHS_BETWEEN)]CG.Glyph
	indices: [len(WIDTHS_BETWEEN)]CF.Index
	found := 0
	glyph_runs := CT.LineGetGlyphRuns(line)
	for r in 0 ..< CF.ArrayGetCount(glyph_runs) {
		run := CT.RunRef(CF.ArrayGetValueAtIndex(glyph_runs, r))
		font := base.Font(CF.DictionaryGetValue(CT.RunGetAttributes(run), rawptr(CT.kFontAttributeName)))
		count := int(CT.RunGetGlyphCount(run))
		if font == nil || !font_equal(font, w.font) || found + count > len(s) {
			return width, false
		}
		CT.RunGetGlyphs(run, CF.Range{0, 0}, &glyphs[found])
		CT.RunGetStringIndices(run, CF.Range{0, 0}, &indices[found])
		if starts != nil {
			places: [len(WIDTHS_BETWEEN)]CG.Point
			CT.RunGetPositions(run, CF.Range{0, 0}, &places[0])
			for k in 0 ..< count {
				if found + k >= len(s) || int(indices[found + k]) != found + k {
					return width, false
				}
				starts[found + k] = f64(places[k].x)
			}
		}
		found += count
	}
	if starts != nil && found != len(s) {
		return width, false
	}
	for i in 0 ..< len(s) {
		if (only != 0 && s[i] != only) || i == skip {
			continue
		}
		glyph := font_glyph(w.font, rune(s[i]))
		has := false
		for k in 0 ..< found {
			has ||= int(indices[k]) == i && u16(glyphs[k]) == glyph
		}
		if glyph == 0 || !has {
			return width, false
		}
	}
	return width, (only != 0 || skip >= 0) || found == len(s)
}

// Shapes one character (`first` below 0), or a pair, and keeps what it
// gave: its width, or `WIDTH_NONE`. A character that is its own glyph
// alone and another one between other characters is contextual.
@(private)
widths_shape :: proc(w: ^Widths, first, second: int) -> f64 {
	if first < 0 {
		char := u8(second + WIDTHS_FIRST)
		one := [1]u8{char}
		width, own := widths_shaped(w, string(one[:]))
		if own {
			pattern := WIDTHS_BETWEEN
			between: [len(WIDTHS_BETWEEN)]u8
			for &b, i in between {
				b = pattern[i] == '?' ? char : pattern[i]
			}
			if _, same := widths_shaped(w, string(between[:]), only = char); !same {
				w.contextual += {second}
			}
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
	// The two characters are there: `widths_sum` asked for them before
	// the pair.
	a, b := w.single[first], w.single[second]
	two := [2]u8{u8(first + WIDTHS_FIRST), u8(second + WIDTHS_FIRST)}
	width, own := widths_shaped(w, string(two[:]))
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
	Hyphen, // in a word: a line can break after it, before a letter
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
	'-' - WIDTHS_FIRST = .Hyphen,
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
// brackets that close and marks of a sentence after them. A word can
// have one "." or "," or ":" between two of its letters or digits
// ("12:30", "name.md"), and a "-" between two letters ("well-known") or two
// digits ("2026-12-05").
// The text system breaks such a text after its spaces and after such a
// "-", and in a word that is wider than the room (measured: the same
// lines as `paragraph_next_line` for the lines of random words in 17
// fonts, for each sign here, and not for each other sign of ASCII,
// which is why they are not here).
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
			// One "." or "," or ":" in a word, with a letter or a digit
			// at its two sides ("12:30", "1,234.50", "name.md"), is no
			// place for a line break.
			if part == .Close && !(i >= 2 && (s[i - 1] == '.' || s[i - 1] == ',' || s[i - 1] == ':') && BREAK_CLASSES[int(s[i - 2]) - WIDTHS_FIRST] == .Word) {
				return false
			}
			part = .Word
		case .Close:
			if part != .Word && part != .Close {
				return false
			}
			part = .Close
		case .Hyphen:
			// Between two letters of a word ("well-known"), where a
			// line can end after it, or between two digits
			// ("2026-12-05"), where none can. Beside a sign, or between
			// a letter and a digit, the text system breaks at other
			// places.
			if part != .Word || i + 1 >= len(s) || !((is_letter(s[i - 1]) && is_letter(s[i + 1])) || (is_digit(s[i - 1]) && is_digit(s[i + 1]))) {
				return false
			}
		}
	}
	return part == .Word || part == .Close
}

// True for a letter of ASCII, and for a digit.
@(private)
is_letter :: proc(c: u8) -> bool {
	return (c | 0x20) >= 'a' && (c | 0x20) <= 'z'
}

@(private)
is_digit :: proc(c: u8) -> bool {
	return c >= '0' && c <= '9'
}

// How near to the width of its room a line can be in `widths_break`, in
// points: nearer, the text system can break it at another word.
@(private)
BREAK_NEAR :: 0.001

// The longest word, in bytes, that `widths_break` cuts at its
// characters when it is wider than its room. Each line of such a word
// reads the rest of the word, which is the square of its length for a
// narrow room: a longer word is shaped.
@(private)
BREAK_WORD_MOST :: 256

// The line of a text that starts at byte `start` and fits in `width`,
// as `paragraph_next_line` gives it, with no shaping: its end, and its
// width without the space at its end. `s` is a text that
// `widths_breaks_known` is true for, and `each` has the numbers of its
// bytes (`widths_measure`). False for a line that must be shaped: a
// word ends as near to the end of the room as `BREAK_NEAR`, or the
// line would break in a word that was shaped as a whole (`Word`).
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
		// The piece ends at a space, or after a "-" that a letter comes
		// after: a line can end there too, with no space.
		hyphen := false
		for ; j < len(s) && s[j] != ' '; j += 1 {
			word += each[j].single + (j > start ? each[j].kern : 0)
			// A "-" is between two letters or two digits
			// (`widths_breaks_known`); a line ends after it only
			// before a letter.
			if s[j] == '-' && is_letter(s[j + 1]) {
				// Not in a word that was shaped as a whole.
				if each[j].fixed || each[j + 1].fixed {
					return 0, 0, false
				}
				hyphen = true
				j += 1
				break
			}
		}
		with := word + (j < len(s) ? each[j].kern : 0)
		if abs(with - width) < BREAK_NEAR {
			return 0, 0, false
		}
		if with > width {
			// A very long word that is cut at its characters is read
			// to its end for each of its lines: it is shaped.
			if end == start && j - start > BREAK_WORD_MOST {
				return 0, 0, false
			}
			break
		}
		line_width = with
		end = j < len(s) && !hyphen ? j + 1 : j
		x = j < len(s) && !hyphen ? with + each[j].single : word
		i = end
	}
	if end > start {
		return end, line_width, true
	}
	// The first word is wider than the room: the line is as many of its
	// characters as fit, one at least.
	x = 0
	#no_bounds_check for end < len(s) && s[end] != ' ' {
		to := x + each[end].single + (end > start ? each[end].kern : 0)
		with := to + (end + 1 < len(s) ? each[end + 1].kern : 0)
		if abs(with - width) < BREAK_NEAR {
			return 0, 0, false
		}
		if with > width && end > start {
			break
		}
		x, line_width = to, with
		end += 1
	}
	// Not with an end in the word beside a byte that no line ends
	// beside (`Advance.fixed`), and not after such an end.
	#no_bounds_check {
		in_word :: proc(s: string, each: []Advance, at: int) -> bool {
			return at > 0 && at < len(s) && s[at] != ' ' && s[at - 1] != ' ' && (each[at].fixed || each[at - 1].fixed)
		}
		if each[start].fixed || in_word(s, each, start) || in_word(s, each, end) {
			return 0, 0, false
		}
	}
	return end, line_width, true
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
	// The line is justified (`line_justify`): its glyphs are spread over
	// its width.
	justified:  bool,
}

// How many texts the text system shaped on this thread: a test says
// with it that some work shapes a number of texts that does not grow
// with its rows. A number for each thread: a layout shapes on the
// thread that calls it.
@(thread_local)
shaped_texts: int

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
	if line.justified {
		// The same glyphs over the same width as before its release.
		line_justify(line, line.width, again = true)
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
		if rr.location + rr.length <= from16 || rr.location >= to16 {
			continue
		}
		n := int(CT.RunGetGlyphCount(run))
		if n == 0 {
			continue
		}
		if rr.location >= from16 && rr.location + rr.length <= to16 {
			pos: CG.Point
			CT.RunGetPositions(run, CF.Range{0, 1}, &pos)
			w := CT.RunGetTypographicBounds(run, CF.Range{0, 0}, nil, nil, nil)
			append_span(out, f32(pos.x), f32(pos.x) + f32(w))
			continue
		}
		stack_indices: [256]CF.Index
		heap_indices: []CF.Index
		indices := stack_indices[:min(n, len(stack_indices))]
		if n > len(stack_indices) {
			heap_indices = make([]CF.Index, n)
			indices = heap_indices
		}
		defer delete(heap_indices)
		CT.RunGetStringIndices(run, CF.Range{0, 0}, raw_data(indices))
		g := 0
		for g < n {
			if indices[g] < from16 || indices[g] >= to16 {
				g += 1
				continue
			}
			g0 := g
			for g < n && indices[g] >= from16 && indices[g] < to16 {
				g += 1
			}
			pos: CG.Point
			CT.RunGetPositions(run, CF.Range{CF.Index(g0), 1}, &pos)
			w := CT.RunGetTypographicBounds(run, CF.Range{CF.Index(g0), CF.Index(g - g0)}, nil, nil, nil)
			append_span(out, f32(pos.x), f32(pos.x) + f32(w))
		}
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
