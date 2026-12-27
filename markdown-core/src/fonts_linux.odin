package mdcore

import "base:runtime"

import "base"
import "text"

@(export)
mdcore_font_create :: proc "c" (family: cstring, size: f64, weight: i32, italic: bool) -> rawptr {
	context = runtime.default_context()
	start_runtime()
	return rawptr(text.font_styled(string(family), f32(size), weight, italic))
}

@(export)
mdcore_font_release :: proc "c" (font: rawptr) {
	context = runtime.default_context()
	if font != nil {
		text.font_release(base.Font(font))
	}
}
