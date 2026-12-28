package text

foreign import harfbuzz "system:harfbuzz"
foreign import fontconfig "system:fontconfig"
foreign import freetype "system:freetype"
foreign import fribidi "system:fribidi"
foreign import thai "system:thai"
foreign import unibreak "system:unibreak"

Hb_Info :: struct {
	id, mask, cluster, var1, var2: u32,
}
Hb_Position :: struct {
	x_advance, y_advance, x_offset, y_offset: i32,
	var:                                      u32,
}
Hb_Extents :: struct {
	ascender, descender, line_gap: i32,
	reserved:                      [9]i32,
}
Hb_Glyph_Extents :: struct {
	x_bearing, y_bearing, width, height: i32,
}
Hb_Draw_To :: #type proc "c" (funcs, data, state: rawptr, x, y: f32, user: rawptr)
Hb_Draw_Quadratic :: #type proc "c" (funcs, data, state: rawptr, x1, y1, x, y: f32, user: rawptr)
Hb_Draw_Cubic :: #type proc "c" (funcs, data, state: rawptr, x1, y1, x2, y2, x, y: f32, user: rawptr)
Hb_Draw_Close :: #type proc "c" (funcs, data, state: rawptr, user: rawptr)
Hb_Feature :: struct {
	tag, value, start, end: u32,
}
Hb_Variation :: struct {
	tag:   u32,
	value: f32,
}

@(private)
FRIBIDI_DIRECTIONS := [Direction]u32 {
	.Natural = 0x40,
	.LTR     = 0x110,
	.RTL     = 0x111,
}
HB_LTR :: 4
HB_RTL :: 5
HB_LATIN :: u32('L') << 24 | u32('a') << 16 | u32('t') << 8 | u32('n')
HB_SPACING_MARK :: u32(10)
HB_NON_SPACING_MARK :: u32(12)
HB_COMMON :: u32('Z') << 24 | u32('y') << 16 | u32('y') << 8 | u32('y')
HB_INHERITED :: u32('Z') << 24 | u32('i') << 16 | u32('n') << 8 | u32('h')

@(default_calling_convention = "c")
foreign harfbuzz {
	hb_blob_create :: proc(data: [^]u8, len: u32, mode: i32, user: rawptr, destroy: rawptr) -> rawptr ---
	hb_blob_create_from_file :: proc(path: cstring) -> rawptr ---
	hb_blob_destroy :: proc(blob: rawptr) ---
	hb_face_count :: proc(blob: rawptr) -> u32 ---
	hb_face_create :: proc(blob: rawptr, index: u32) -> rawptr ---
	hb_font_create :: proc(face: rawptr) -> rawptr ---
	hb_font_destroy :: proc(font: rawptr) ---
	hb_font_set_scale :: proc(font: rawptr, x, y: i32) ---
	hb_font_set_variations :: proc(font: rawptr, variations: [^]Hb_Variation, count: u32) ---
	hb_variation_from_string :: proc(s: [^]u8, len: i32, out: ^Hb_Variation) -> i32 ---
	hb_font_set_var_named_instance :: proc(font: rawptr, instance: u32) ---
	hb_font_get_glyph_h_advance :: proc(font: rawptr, glyph: u32) -> i32 ---
	hb_font_get_glyph_extents :: proc(font: rawptr, glyph: u32, out: ^Hb_Glyph_Extents) -> i32 ---
	hb_font_draw_glyph :: proc(font: rawptr, glyph: u32, funcs: rawptr, data: rawptr) ---
	hb_draw_funcs_create :: proc() -> rawptr ---
	hb_draw_funcs_make_immutable :: proc(funcs: rawptr) ---
	hb_draw_funcs_set_move_to_func :: proc(funcs: rawptr, func: Hb_Draw_To, user, destroy: rawptr) ---
	hb_draw_funcs_set_line_to_func :: proc(funcs: rawptr, func: Hb_Draw_To, user, destroy: rawptr) ---
	hb_draw_funcs_set_quadratic_to_func :: proc(funcs: rawptr, func: Hb_Draw_Quadratic, user, destroy: rawptr) ---
	hb_draw_funcs_set_cubic_to_func :: proc(funcs: rawptr, func: Hb_Draw_Cubic, user, destroy: rawptr) ---
	hb_draw_funcs_set_close_path_func :: proc(funcs: rawptr, func: Hb_Draw_Close, user, destroy: rawptr) ---
	hb_font_make_immutable :: proc(font: rawptr) ---
	hb_font_get_nominal_glyph :: proc(font: rawptr, char: u32, glyph: ^u32) -> i32 ---
	hb_font_get_extents_for_direction :: proc(font: rawptr, direction: i32, out: ^Hb_Extents) ---
	hb_ot_metrics_get_position_with_fallback :: proc(font: rawptr, tag: u32, out: ^i32) ---
	hb_buffer_create :: proc() -> rawptr ---
	hb_buffer_destroy :: proc(buffer: rawptr) ---
	hb_buffer_clear_contents :: proc(buffer: rawptr) ---
	hb_buffer_add_utf8 :: proc(buffer: rawptr, text: [^]u8, len: i32, offset: u32, count: i32) ---
	hb_buffer_set_direction :: proc(buffer: rawptr, direction: i32) ---
	hb_buffer_set_script :: proc(buffer: rawptr, script: u32) ---
	hb_buffer_set_language :: proc(buffer: rawptr, language: rawptr) ---
	hb_buffer_get_glyph_infos :: proc(buffer: rawptr, count: ^u32) -> [^]Hb_Info ---
	hb_buffer_get_glyph_positions :: proc(buffer: rawptr, count: ^u32) -> [^]Hb_Position ---
	hb_language_get_default :: proc() -> rawptr ---
	hb_shape :: proc(font, buffer: rawptr, features: [^]Hb_Feature, count: u32) ---
	hb_unicode_funcs_get_default :: proc() -> rawptr ---
	hb_unicode_script :: proc(funcs: rawptr, char: u32) -> u32 ---
	hb_unicode_general_category :: proc(funcs: rawptr, char: u32) -> u32 ---
}

Fc_Set :: struct {
	count, room: i32,
	fonts:       [^]rawptr,
}

@(default_calling_convention = "c")
foreign fontconfig {
	FcWeightFromOpenType :: proc(weight: i32) -> i32 ---
	FcWeightToOpenType :: proc(weight: i32) -> i32 ---
	FcPatternCreate :: proc() -> rawptr ---
	FcPatternDestroy :: proc(pattern: rawptr) ---
	FcPatternAddString :: proc(pattern: rawptr, object, value: cstring) -> i32 ---
	FcPatternAddInteger :: proc(pattern: rawptr, object: cstring, value: i32) -> i32 ---
	FcPatternGetString :: proc(pattern: rawptr, object: cstring, n: i32, out: ^cstring) -> i32 ---
	FcPatternGetInteger :: proc(pattern: rawptr, object: cstring, n: i32, out: ^i32) -> i32 ---
	FcPatternGetBool :: proc(pattern: rawptr, object: cstring, n: i32, out: ^i32) -> i32 ---
	FcPatternGetCharSet :: proc(pattern: rawptr, object: cstring, n: i32, out: ^rawptr) -> i32 ---
	FcCharSetHasChar :: proc(set: rawptr, char: u32) -> i32 ---
	FcConfigSubstitute :: proc(config, pattern: rawptr, kind: i32) -> i32 ---
	FcDefaultSubstitute :: proc(pattern: rawptr) ---
	FcFontMatch :: proc(config, pattern: rawptr, result: ^i32) -> rawptr ---
	FcFontSort :: proc(config, pattern: rawptr, trim: i32, set: ^rawptr, result: ^i32) -> ^Fc_Set ---
	FcFontRenderPrepare :: proc(config, pattern, font: rawptr) -> rawptr ---
	FcPatternDel :: proc(pattern: rawptr, object: cstring) -> i32 ---
}

@(default_calling_convention = "c")
foreign freetype {
	FT_Init_FreeType :: proc(library: ^rawptr) -> i32 ---
	FT_New_Memory_Face :: proc(library: rawptr, data: [^]u8, len: int, index: int, face: ^rawptr) -> i32 ---
}

@(default_calling_convention = "c")
foreign fribidi {
	fribidi_get_bidi_types :: proc(text: [^]rune, len: i32, types: [^]u32) ---
	fribidi_get_bracket_types :: proc(text: [^]rune, len: i32, types: [^]u32, brackets: [^]u32) ---
	fribidi_get_par_embedding_levels_ex :: proc(types, brackets: [^]u32, len: i32, base: ^u32, levels: [^]i8) -> i8 ---
}

@(default_calling_convention = "c")
foreign thai {
	th_brk_new :: proc(path: cstring) -> rawptr ---
	th_brk_find_breaks :: proc(brk: rawptr, text: [^]u8, places: [^]i32, room: uint) -> i32 ---
}

@(default_calling_convention = "c")
foreign unibreak {
	init_linebreak :: proc() ---
	init_graphemebreak :: proc() ---
	set_linebreaks_utf8 :: proc(text: [^]u8, len: uint, language: cstring, out: [^]u8) ---
	set_graphemebreaks_utf8 :: proc(text: [^]u8, len: uint, language: cstring, out: [^]u8) ---
}
