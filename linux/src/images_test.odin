package main

import "core:testing"

import pixbuf "gtk:gdk-pixbuf"
import "gtk:glib"
import gobj "gtk:glib/gobject"

@(test)
test_pixels_of :: proc(t: ^testing.T) {
	source := pixbuf.pixbuf_new(.RGB, true, 8, 2, 1)
	defer gobj.object_unref(source)
	rows := cast([^]u8)pixbuf.pixbuf_get_pixels(source)
	copy(rows[:8], []u8{255, 100, 0, 255, 255, 100, 0, 51})
	pixels := pixels_of(source, {2, 1})
	defer delete(pixels)
	for want, i in ([]u8{0, 100, 255, 255, 0, 20, 51, 51}) {
		testing.expect_value(t, pixels[i], want)
	}
	larger := pixels_of(source, {6, 4})
	defer delete(larger)
	testing.expect_value(t, len(larger), 6 * 4 * 4)
}

@(test)
test_image_bytes :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	text :: proc(address: string) -> string {
		bytes := image_bytes(address, "/")
		if bytes == nil {
			return "none"
		}
		length: glib.size
		return string((cast([^]u8)glib.bytes_get_data(bytes, &length))[:length])
	}
	testing.expect_value(t, text("data:text/plain;base64,aGVsbG8="), "hello")
	testing.expect_value(t, text("DATA:,a%20b"), "a b")
	testing.expect_value(t, text("data:nothing"), "none")
	testing.expect_value(t, text("/dev/zero"), "none")
	testing.expect_value(t, text("/dev"), "none")
	testing.expect_value(t, text("https://example.com/a.png"), "none")
	testing.expect_value(t, text("file:///etc/hostname"), "none")
}

@(test)
test_web_address :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	at :: proc(address: string) -> string {return web_address(address) or_else "none"}
	testing.expect_value(t, at("http://a.b/c.png?d#e"), "https://a.b/c.png?d#e")
	testing.expect_value(t, at(" HTTPS://a.b/c.png "), "HTTPS://a.b/c.png")
	testing.expect_value(t, at("http://127.0.0.1:8000/c.png"), "https://127.0.0.1:8000/c.png")
	testing.expect_value(t, at("ftp://a.b/c.png"), "none")
	testing.expect_value(t, at("//a.b/c.png"), "none")
	testing.expect_value(t, at("pic.png"), "none")
}

@(test)
test_picture_area :: proc(t: ^testing.T) {
	area :: proc(bytes: []u8) -> int {
		found, known := picture_area(bytes)
		return known ? int(min(found, 1e15)) : -1
	}
	testing.expect_value(t, area(#load("../tests/pictures/red.png")), 6000)
	testing.expect_value(t, area(#load("../tests/pictures/once.gif")), 4000)
	testing.expect_value(t, area(#load("../tests/pictures/turned.jpg")), 12000)
	text :: proc(text: string) -> int {return area(transmute([]u8)text)}
	testing.expect_value(t, text("RIFF....WEBPVP8X........\x63\x00\x00\x31\x00\x00"), 5000)
	testing.expect_value(t, text("\x00\x00\x00\x18ftypavif....ispe\x00\x00\x00\x00\x00\x00\x00\x64\x00\x00\x00\x32"), 5000)
	testing.expect_value(t, text("\x89PNG\r\n\x1a\n"), 1e15)
	testing.expect_value(t, text("II*\x00"), -1)
}

@(test)
test_svg_size :: proc(t: ^testing.T) {
	size :: proc(text: string) -> [2]f64 {return svg_size(text) or_else {}}
	testing.expect_value(t, size("<svg width='100' height=\"50px\" viewBox='0 0 9 9'>"), [2]f64{100, 50})
	testing.expect_value(t, size("<?xml version='1.0'?>\n<!-- <svg width='1' height='1'> -->\n<svg stroke-width='9' viewBox='0,0 300 200'>"), [2]f64{300, 200})
	testing.expect_value(t, size("<svg width='200' viewBox='0 0 100 50'>"), [2]f64{200, 100})
	testing.expect_value(t, size("<svg width='&w;' height='5'>"), [2]f64{})
	testing.expect_value(t, size("<svg width='9' style='max-width: 5px; width: 600px;height:300px'>"), [2]f64{600, 300})
	testing.expect_value(t, size("<svg aria-label=\" a > b width='1' height='1'\" width=\"600\" height = '300'><rect width='5'/>"), [2]f64{600, 300})
	testing.expect_value(t, size("<svg width='10vw' height='2em' viewBox='0 0 20 10'>"), [2]f64{64, 32})
	testing.expect_value(t, size("<svg>"), [2]f64{})
	testing.expect_value(t, size("<!-- <svg width='1'"), [2]f64{})
}
