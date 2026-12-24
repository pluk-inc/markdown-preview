#+build linux
package gles

import "core:strings"

foreign import egl "system:EGL"
foreign import lib "system:GLESv2"

EGL_PLATFORM_SURFACELESS_MESA :: 0x31DD
EGL_OPENGL_ES_API :: 0x30A0
EGL_CONTEXT_MAJOR_VERSION :: 0x3098
EGL_NONE :: 0x3038
EGL_DRAW :: 0x3059
EGL_READ :: 0x305A
EGL_EXTENSIONS :: 0x3055
EGL_GL_TEXTURE_2D :: 0x30B1

Export_Query :: #type proc "c" (display, image: rawptr, fourcc, planes: ^i32, modifiers: [^]u64) -> u32
Export :: #type proc "c" (display, image: rawptr, fds, strides, offsets: [^]i32) -> u32

egl_has :: proc(display: rawptr, extension: string) -> bool {
	names := string(eglQueryString(display, EGL_EXTENSIONS))
	for name in strings.split_iterator(&names, " ") {
		if name == extension {
			return true
		}
	}
	return false
}

@(default_calling_convention = "c")
foreign egl {
	eglGetPlatformDisplay :: proc(platform: u32, native: rawptr, attributes: [^]int) -> rawptr ---
	eglInitialize :: proc(display: rawptr, major, minor: ^i32) -> u32 ---
	eglBindAPI :: proc(api: u32) -> u32 ---
	eglQueryAPI :: proc() -> u32 ---
	eglCreateContext :: proc(display, config, share: rawptr, attributes: [^]i32) -> rawptr ---
	eglMakeCurrent :: proc(display, draw, read, ctx: rawptr) -> u32 ---
	eglGetCurrentDisplay :: proc() -> rawptr ---
	eglGetCurrentContext :: proc() -> rawptr ---
	eglGetCurrentSurface :: proc(which: i32) -> rawptr ---
	eglQueryString :: proc(display: rawptr, name: i32) -> cstring ---
	eglGetProcAddress :: proc(name: cstring) -> rawptr ---
	eglCreateImage :: proc(display, ctx: rawptr, target: u32, buffer: uintptr, attributes: [^]int) -> rawptr ---
	eglDestroyImage :: proc(display, image: rawptr) -> u32 ---
}

ARRAY_BUFFER :: 0x8892
STATIC_DRAW :: 0x88E4
TEXTURE_2D :: 0x0DE1
TEXTURE0 :: 0x84C0
TEXTURE_MIN_FILTER :: 0x2801
TEXTURE_MAG_FILTER :: 0x2800
TEXTURE_WRAP_S :: 0x2802
TEXTURE_WRAP_T :: 0x2803
TEXTURE_SWIZZLE_R :: 0x8E42
TEXTURE_SWIZZLE_B :: 0x8E44
NEAREST :: 0x2600
LINEAR :: 0x2601
CLAMP_TO_EDGE :: 0x812F
RED :: 0x1903
BLUE :: 0x1905
RGBA :: 0x1908
R8 :: 0x8229
RGBA8 :: 0x8058
UNSIGNED_BYTE :: 0x1401
UNSIGNED_INT :: 0x1405
FLOAT :: 0x1406
UNPACK_ALIGNMENT :: 0x0CF5
PACK_ROW_LENGTH :: 0x0D02
VERTEX_SHADER :: 0x8B31
FRAGMENT_SHADER :: 0x8B30
COMPILE_STATUS :: 0x8B81
LINK_STATUS :: 0x8B82
FRAMEBUFFER :: 0x8D40
RENDERBUFFER :: 0x8D41
COLOR_ATTACHMENT0 :: 0x8CE0
FRAMEBUFFER_COMPLETE :: 0x8CD5
COLOR_BUFFER_BIT :: 0x4000
BLEND :: 0x0BE2
SCISSOR_TEST :: 0x0C11
ONE :: 1
ONE_MINUS_SRC_ALPHA :: 0x0303
TRIANGLE_STRIP :: 5

@(default_calling_convention = "c")
foreign lib {
	glGetError :: proc() -> u32 ---
	glFinish :: proc() ---
	glCreateShader :: proc(kind: u32) -> u32 ---
	glShaderSource :: proc(shader: u32, count: i32, sources: ^cstring, lengths: ^i32) ---
	glCompileShader :: proc(shader: u32) ---
	glGetShaderiv :: proc(shader, name: u32, out: ^i32) ---
	glGetShaderInfoLog :: proc(shader: u32, size: i32, length: ^i32, out: [^]u8) ---
	glDeleteShader :: proc(shader: u32) ---
	glCreateProgram :: proc() -> u32 ---
	glAttachShader :: proc(program, shader: u32) ---
	glLinkProgram :: proc(program: u32) ---
	glGetProgramiv :: proc(program, name: u32, out: ^i32) ---
	glUseProgram :: proc(program: u32) ---
	glGetUniformLocation :: proc(program: u32, name: cstring) -> i32 ---
	glUniform1i :: proc(place, value: i32) ---
	glUniform1f :: proc(place: i32, value: f32) ---
	glUniform2f :: proc(place: i32, x, y: f32) ---
	glGenVertexArrays :: proc(count: i32, out: ^u32) ---
	glBindVertexArray :: proc(array: u32) ---
	glEnableVertexAttribArray :: proc(index: u32) ---
	glVertexAttribDivisor :: proc(index, divisor: u32) ---
	glVertexAttribPointer :: proc(index: u32, size: i32, kind: u32, normalized: bool, stride: i32, offset: uintptr) ---
	glVertexAttribIPointer :: proc(index: u32, size: i32, kind: u32, stride: i32, offset: uintptr) ---
	glGenBuffers :: proc(count: i32, out: ^u32) ---
	glDeleteBuffers :: proc(count: i32, names: ^u32) ---
	glBindBuffer :: proc(target, buffer: u32) ---
	glBufferData :: proc(target: u32, size: int, data: rawptr, usage: u32) ---
	glGenTextures :: proc(count: i32, out: ^u32) ---
	glDeleteTextures :: proc(count: i32, names: ^u32) ---
	glActiveTexture :: proc(unit: u32) ---
	glBindTexture :: proc(target, texture: u32) ---
	glTexParameteri :: proc(target, name: u32, value: i32) ---
	glTexStorage2D :: proc(target: u32, levels: i32, format: u32, w, h: i32) ---
	glTexSubImage2D :: proc(target: u32, level, x, y, w, h: i32, format, kind: u32, pixels: rawptr) ---
	glPixelStorei :: proc(name: u32, value: i32) ---
	glGenRenderbuffers :: proc(count: i32, out: ^u32) ---
	glBindRenderbuffer :: proc(target, buffer: u32) ---
	glRenderbufferStorage :: proc(target, format: u32, w, h: i32) ---
	glGenFramebuffers :: proc(count: i32, out: ^u32) ---
	glBindFramebuffer :: proc(target, buffer: u32) ---
	glDeleteFramebuffers :: proc(count: i32, names: ^u32) ---
	glFramebufferTexture2D :: proc(target, attachment, kind, texture: u32, level: i32) ---
	glFramebufferRenderbuffer :: proc(target, attachment, kind, buffer: u32) ---
	glCheckFramebufferStatus :: proc(target: u32) -> u32 ---
	glViewport :: proc(x, y, w, h: i32) ---
	glScissor :: proc(x, y, w, h: i32) ---
	glClearColor :: proc(r, g, b, a: f32) ---
	glClear :: proc(mask: u32) ---
	glEnable :: proc(what: u32) ---
	glBlendFunc :: proc(from, to: u32) ---
	glDrawArraysInstanced :: proc(mode: u32, first, count, instances: i32) ---
	glReadPixels :: proc(x, y, w, h: i32, format, kind: u32, out: rawptr) ---
}
