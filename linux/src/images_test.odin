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
