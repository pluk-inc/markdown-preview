package text

import "../../pkg/cairo"
import "../base"
import "base:runtime"
import "core:strings"
import "core:sync"

@(private)
UNIT :: 1.0 / 65536

@(private)
Face :: struct {
	family:         string,
	weight:         i32,
	italic, color:  bool,
	ascii:          bool,
	path:           string,
	index:          i32,
	variations:     string,
	data:           []u8,
	pattern:        rawptr,
	hb:             rawptr,
	cairo:          ^cairo.Font_Face,
	lock:           sync.Mutex,
	for_char:       map[rune]^Face,
	for_script:     map[u32]Fallbacks,
}

@(private)
Fallbacks :: struct {
	pattern: rawptr,
	set:     ^Fc_Set,
	faces:   []^Face,
}

@(private)
Face_Request :: struct {
	family: string,
	weight: i32,
	italic: bool,
}

@(private)
Font :: struct {
	refs:                           int,
	face:                           ^Face,
	size:                           f32,
	ascent, descent, x_height, cap: f32,
	hb:                             rawptr,
	lock:                           sync.Mutex,
	fallbacks:                      [dynamic]^Font,
}

@(private)
faces: [dynamic]^Face
@(private)
face_requests: map[Face_Request]^Face
@(private)
faces_lock: sync.Mutex

@(private)
font_of :: #force_inline proc(font: base.Font) -> ^Font {
	return cast(^Font)rawptr(font)
}

@(private)
tag :: proc "contextless" ($s: string) -> u32 {
	return u32(s[0]) << 24 | u32(s[1]) << 16 | u32(s[2]) << 8 | u32(s[3])
}

@(private)
face_pattern :: proc(family: string, weight: i32, italic: bool, language: cstring = nil) -> rawptr {
	pattern := FcPatternCreate()
	name := strings.clone_to_cstring(family)
	defer delete(name)
	FcPatternAddString(pattern, "family", name)
	FcPatternAddInteger(pattern, "weight", FcWeightFromOpenType(weight))
	FcPatternAddInteger(pattern, "slant", italic ? 100 : 0)
	if language != nil {
		FcPatternAddString(pattern, "lang", language)
	}
	FcConfigSubstitute(nil, pattern, 0)
	FcDefaultSubstitute(pattern)
	return pattern
}

@(private)
face_request :: proc(family: string, weight: i32, italic: bool) -> ^Face {
	context.allocator = runtime.default_allocator()
	sync.guard(&faces_lock)
	if face, has := face_requests[{family, weight, italic}]; has {
		return face
	}
	pattern := face_pattern(family, weight, italic)
	defer FcPatternDestroy(pattern)
	result: i32
	face := face_from_pattern(FcFontMatch(nil, pattern, &result))
	face_requests[{strings.clone(family), weight, italic}] = face
	return face
}

@(private)
face_from_pattern :: proc(pattern: rawptr) -> ^Face {
	path, family, variations: cstring
	index, weight, slant, color: i32
	weight = 80
	FcPatternGetString(pattern, "file", 0, &path)
	FcPatternGetInteger(pattern, "index", 0, &index)
	FcPatternGetString(pattern, "fontvariations", 0, &variations)
	for face in faces {
		if face.data == nil && face.index == index && face.path == string(path) && face.variations == string(variations) {
			FcPatternDestroy(pattern)
			return face
		}
	}
	FcPatternGetString(pattern, "family", 0, &family)
	FcPatternGetInteger(pattern, "weight", 0, &weight)
	FcPatternGetInteger(pattern, "slant", 0, &slant)
	FcPatternGetBool(pattern, "color", 0, &color)
	FcPatternDel(pattern, "embolden")
	face := new(Face)
	face.pattern = pattern
	face.path = string(path)
	face.index = index
	face.variations = string(variations)
	face.family = string(family)
	face.italic = slant != 0
	face.color = color != 0
	face.weight = FcWeightToOpenType(weight)
	blob := hb_blob_create_from_file(path)
	face_open(face, blob)
	return face
}

@(private)
face_open :: proc(face: ^Face, blob: rawptr) {
	face.hb = hb_face_create(blob, u32(face.index & 0xffff))
	hb_blob_destroy(blob)
	probe := face_scaled(face, 1)
	defer hb_font_destroy(probe)
	face.ascii = true
	for char in u32(0x20) ..< 0x7f {
		glyph: u32
		face.ascii &&= hb_font_get_nominal_glyph(probe, char, &glyph) != 0
	}
	append(&faces, face)
}

FONT_SIZE_MOST :: 16384

@(private)
face_scaled :: proc(face: ^Face, size: f32) -> rawptr {
	font := hb_font_create(face.hb)
	scale := i32(clamp(f64(size), 0, FONT_SIZE_MOST) * 65536)
	hb_font_set_scale(font, scale, scale)
	if instance := u32(face.index) >> 16; instance > 0 && instance < 0x8000 {
		hb_font_set_var_named_instance(font, instance - 1)
	}
	if face.variations != "" {
		list: [16]Hb_Variation
		count := 0
		rest := face.variations
		for part in strings.split_by_byte_iterator(&rest, ',') {
			if count < len(list) && hb_variation_from_string(raw_data(part), i32(len(part)), &list[count]) != 0 {
				count += 1
			}
		}
		hb_font_set_variations(font, &list[0], u32(count))
	}
	hb_font_make_immutable(font)
	return font
}

@(private)
font_make :: proc(face: ^Face, size: f32) -> ^Font {
	context.allocator = runtime.default_allocator()
	f := new(Font)
	f.refs, f.face, f.size = 1, face, size
	f.hb = face_scaled(face, size)
	extents: Hb_Extents
	x, cap: i32
	hb_font_get_extents_for_direction(f.hb, HB_LTR, &extents)
	hb_ot_metrics_get_position_with_fallback(f.hb, tag("xhgt"), &x)
	hb_ot_metrics_get_position_with_fallback(f.hb, tag("cpht"), &cap)
	f.ascent, f.descent = f32(f64(extents.ascender) * UNIT), f32(-f64(extents.descender) * UNIT)
	f.x_height, f.cap = f32(f64(x) * UNIT), f32(f64(cap) * UNIT)
	return f
}

font_retain :: proc(font: base.Font) -> base.Font {
	if font != nil {
		sync.atomic_add(&font_of(font).refs, 1)
	}
	return font
}

font_release :: proc(font: base.Font) {
	f := font_of(font)
	if f == nil || sync.atomic_sub(&f.refs, 1) != 1 {
		return
	}
	context.allocator = runtime.default_allocator()
	for fallback in f.fallbacks {
		font_release(base.Font(fallback))
	}
	delete(f.fallbacks)
	hb_font_destroy(f.hb)
	free(f)
}

font_equal :: proc(a, b: base.Font) -> bool {
	return a == b || (font_same_face(a, b) && font_of(a).size == font_of(b).size)
}

font_same_face :: proc(a, b: base.Font) -> bool {
	if a == nil || b == nil {
		return a == b
	}
	return font_of(a).face == font_of(b).face
}

font_metrics :: proc(font: base.Font) -> (ascent, descent, x_height: f32) {
	f := font_of(font)
	return f.ascent, f.descent, f.x_height
}

font_cap_height :: proc(font: base.Font) -> f32 {
	return font_of(font).cap
}

font_has_color :: proc(font: base.Font) -> bool {
	return font_of(font).face.color
}

font_named :: proc(name: cstring, size: f32) -> base.Font {
	return font_styled(string(name), size, 400, false)
}

font_styled :: proc(family: string, size: f32, weight: i32, italic: bool) -> base.Font {
	return base.Font(font_make(face_request(family, weight, italic), size))
}

font_underline :: proc(font: base.Font) -> (top, thickness: f32) {
	above, thick: i32
	hb_ot_metrics_get_position_with_fallback(font_of(font).hb, tag("undo"), &above)
	hb_ot_metrics_get_position_with_fallback(font_of(font).hb, tag("unds"), &thick)
	return f32(f64(above) * UNIT), f32(f64(thick) * UNIT)
}

font_system :: proc(kind: Font_Kind, size: f32) -> base.Font {
	face: ^Face
	switch kind {
	case .Regular:
		face = face_request("sans-serif", 400, false)
	case .Bold:
		face = face_request("sans-serif", 700, false)
	case .Semibold:
		face = face_request("sans-serif", 600, false)
	case .Mono:
		face = face_request("monospace", 400, false)
	}
	return base.Font(font_make(face, size))
}

font_sized :: proc(font: base.Font, size: f32, italic := false, semibold := false) -> base.Font {
	face := font_of(font).face
	if face.data == nil && ((italic && !face.italic) || (semibold && face.weight < 600)) {
		changed := face_request(face.family, semibold ? max(face.weight, 600) : face.weight, face.italic || italic)
		if changed.family == face.family {
			face = changed
		}
	}
	return base.Font(font_make(face, size))
}

font_is_italic :: proc(font: base.Font) -> bool {
	return font_of(font).face.italic
}

font_is_heavy :: proc(font: base.Font) -> bool {
	return font_of(font).face.weight > 500
}

font_family :: proc(font: base.Font, allocator := context.allocator) -> string {
	return font == nil ? "" : strings.clone(font_of(font).face.family, allocator)
}

font_from_data :: proc(data: []u8, size: f32) -> base.Font {
	if len(data) == 0 {
		return nil
	}
	context.allocator = runtime.default_allocator()
	sync.guard(&faces_lock)
	for face in faces {
		if raw_data(face.data) == raw_data(data) && len(face.data) == len(data) {
			return base.Font(font_make(face, size))
		}
	}
	blob := hb_blob_create(raw_data(data), u32(len(data)), 1, nil, nil)
	if hb_face_count(blob) == 0 {
		hb_blob_destroy(blob)
		return nil
	}
	face := new(Face)
	face.data = data
	face.weight = 400
	face_open(face, blob)
	return base.Font(font_make(face, size))
}

font_glyph :: proc(font: base.Font, char: rune) -> u16 {
	glyph: u32
	hb_font_get_nominal_glyph(font_of(font).hb, u32(char), &glyph)
	return u16(glyph)
}

font_for_char :: proc(font: base.Font, char: rune) -> (found: base.Font, glyph: u16) {
	found = font
	if glyph = font_glyph(font, char); glyph == 0 {
		script := is_emoji(char) ? EMOJI : hb_unicode_script(hb_unicode_funcs_get_default(), u32(char))
		found = base.Font(font_fallback(font_of(font), char, script))
		glyph = font_glyph(found, char)
	}
	return font_retain(found), glyph
}

glyph_side_room :: proc(font: base.Font, char: rune) -> (left, right: f32) {
	f := font_of(font)
	glyph := u32(font_glyph(font, char))
	box: Hb_Glyph_Extents
	if glyph == 0 || hb_font_get_glyph_extents(f.hb, glyph, &box) == 0 {
		return
	}
	advance := hb_font_get_glyph_h_advance(f.hb, glyph)
	return f32(f64(box.x_bearing) * UNIT), f32(f64(advance - box.x_bearing - box.width) * UNIT)
}

@(private)
EMOJI :: u32(1)

@(private)
script_language :: proc(script: u32) -> cstring {
	switch script {
	case tag("Arab"):
		return "ar"
	case tag("Hebr"):
		return "he"
	case tag("Thai"):
		return "th"
	case tag("Hira"), tag("Kana"):
		return "ja"
	case tag("Hang"):
		return "ko"
	case tag("Hani"):
		return "zh-cn"
	case tag("Thaa"):
		return "dv"
	case tag("Cyrl"):
		return "ru"
	case tag("Grek"):
		return "el"
	case tag("Deva"):
		return "hi"
	}
	return nil
}

@(private)
face_fallback :: proc(face: ^Face, char: rune, script: u32) -> ^Face {
	context.allocator = runtime.default_allocator()
	key := script == EMOJI ? -char : char
	sync.guard(&face.lock)
	if found, has := face.for_char[key]; has {
		return found
	}
	language := script == EMOJI ? nil : script_language(script)
	kind := script == EMOJI || language != nil ? script : 0
	fallbacks, has := face.for_script[kind]
	if !has {
		if script == EMOJI {
			fallbacks.pattern = face_pattern("emoji", 400, false)
		} else {
			fallbacks.pattern = face_pattern(face.data == nil ? face.family : "sans-serif", face.weight, face.italic, language)
		}
		result: i32
		fallbacks.set = FcFontSort(nil, fallbacks.pattern, 1, nil, &result)
		if fallbacks.set != nil {
			fallbacks.faces = make([]^Face, fallbacks.set.count)
		}
		face.for_script[kind] = fallbacks
	}
	found := face
	if fallbacks.set != nil {
		for font, i in fallbacks.set.fonts[:fallbacks.set.count] {
			chars: rawptr
			if FcPatternGetCharSet(font, "charset", 0, &chars) == 0 && FcCharSetHasChar(chars, u32(char)) != 0 {
				if fallbacks.faces[i] == nil {
					sync.guard(&faces_lock)
					fallbacks.faces[i] = face_from_pattern(FcFontRenderPrepare(nil, fallbacks.pattern, font))
				}
				found = fallbacks.faces[i]
				break
			}
		}
	}
	face.for_char[key] = found
	return found
}

@(private)
font_fallback :: proc(f: ^Font, char: rune, script: u32) -> ^Font {
	face := face_fallback(f.face, char, script)
	if face == f.face {
		return f
	}
	context.allocator = runtime.default_allocator()
	sync.guard(&f.lock)
	for fallback in f.fallbacks {
		if fallback.face == face {
			return fallback
		}
	}
	made := font_make(face, f.size)
	append(&f.fallbacks, made)
	return made
}

@(private)
freetype_library: rawptr

@(private)
face_cairo :: proc(face: ^Face) -> ^cairo.Font_Face {
	sync.guard(&face.lock)
	if face.cairo == nil {
		if face.data == nil {
			face.cairo = cairo.ft_font_face_create_for_pattern(face.pattern)
		} else {
			sync.guard(&faces_lock)
			if freetype_library == nil {
				FT_Init_FreeType(&freetype_library)
			}
			opened: rawptr
			FT_New_Memory_Face(freetype_library, raw_data(face.data), len(face.data), 0, &opened)
			face.cairo = cairo.ft_font_face_create_for_ft_face(opened, 0)
		}
	}
	return face.cairo
}
