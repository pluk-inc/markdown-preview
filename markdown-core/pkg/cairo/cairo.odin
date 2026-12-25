#+build linux
package cairo

foreign import lib "system:cairo"

Surface :: struct {}
Context :: struct {}
Font_Face :: struct {}
Font_Options :: struct {}

Glyph :: struct {
	index: uint,
	x, y:  f64,
}

Text_Extents :: struct {
	x_bearing, y_bearing, width, height, x_advance, y_advance: f64,
}

Format :: enum i32 {
	Argb32 = 0,
	A8     = 2,
}

Operator :: enum i32 {
	Clear = 0,
	Over  = 2,
}

Antialias :: enum i32 {
	Gray = 2,
}

Hint_Style :: enum i32 {
	None = 1,
}

Hint_Metrics :: enum i32 {
	Off = 1,
}

@(default_calling_convention = "c", link_prefix = "cairo_")
foreign lib {
	image_surface_create :: proc(format: Format, w, h: i32) -> ^Surface ---
	image_surface_get_data :: proc(surface: ^Surface) -> [^]u8 ---
	image_surface_get_stride :: proc(surface: ^Surface) -> i32 ---
	surface_flush :: proc(surface: ^Surface) ---
	surface_destroy :: proc(surface: ^Surface) ---
	create :: proc(surface: ^Surface) -> ^Context ---
	destroy :: proc(cr: ^Context) ---
	status :: proc(cr: ^Context) -> i32 ---
	set_operator :: proc(cr: ^Context, operator: Operator) ---
	set_source_rgba :: proc(cr: ^Context, r, g, b, a: f64) ---
	set_line_width :: proc(cr: ^Context, width: f64) ---
	translate :: proc(cr: ^Context, x, y: f64) ---
	scale :: proc(cr: ^Context, x, y: f64) ---
	paint :: proc(cr: ^Context) ---
	new_path :: proc(cr: ^Context) ---
	move_to :: proc(cr: ^Context, x, y: f64) ---
	line_to :: proc(cr: ^Context, x, y: f64) ---
	curve_to :: proc(cr: ^Context, x1, y1, x2, y2, x, y: f64) ---
	close_path :: proc(cr: ^Context) ---
	get_current_point :: proc(cr: ^Context, x, y: ^f64) ---
	fill :: proc(cr: ^Context) ---
	stroke :: proc(cr: ^Context) ---
	set_font_face :: proc(cr: ^Context, face: ^Font_Face) ---
	set_font_size :: proc(cr: ^Context, size: f64) ---
	set_font_options :: proc(cr: ^Context, options: ^Font_Options) ---
	glyph_extents :: proc(cr: ^Context, glyphs: [^]Glyph, count: i32, out: ^Text_Extents) ---
	show_glyphs :: proc(cr: ^Context, glyphs: [^]Glyph, count: i32) ---
	font_options_create :: proc() -> ^Font_Options ---
	font_options_destroy :: proc(options: ^Font_Options) ---
	font_options_set_antialias :: proc(options: ^Font_Options, value: Antialias) ---
	font_options_set_hint_style :: proc(options: ^Font_Options, value: Hint_Style) ---
	font_options_set_hint_metrics :: proc(options: ^Font_Options, value: Hint_Metrics) ---
	ft_font_face_create_for_pattern :: proc(pattern: rawptr) -> ^Font_Face ---
	ft_font_face_create_for_ft_face :: proc(face: rawptr, flags: i32) -> ^Font_Face ---
}
