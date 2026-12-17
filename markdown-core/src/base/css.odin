package base

import "core:strings"

// A color as CSS and SVG write it: "#rrggbb", or "rgba(r,g,b,a)" for a
// color with an alpha.
css_color :: proc(b: ^strings.Builder, c: Color) {
	if c.a == 255 {
		HEX := "0123456789abcdef"
		strings.write_byte(b, '#')
		for i in 0 ..< 3 {
			strings.write_byte(b, HEX[c[i] >> 4])
			strings.write_byte(b, HEX[c[i] & 15])
		}
		return
	}
	strings.write_string(b, "rgba(")
	for i in 0 ..< 3 {
		strings.write_int(b, int(c[i]))
		strings.write_byte(b, ',')
	}
	write_number(b, f64(c.a) / 255, 6)
	strings.write_byte(b, ')')
}

// A number with at most `places` digits after the point, and none of
// them when they are 0 ("12", "1.5", "-0.25"): the numbers of a file of
// SVG, with no parse of a format for each one.
write_number :: proc(b: ^strings.Builder, value: f64, places := 2) {
	scale: i64 = 1
	for _ in 0 ..< places {
		scale *= 10
	}
	n := i64(value * f64(scale) + (value < 0 ? -0.5 : 0.5))
	if n < 0 {
		strings.write_byte(b, '-')
		n = -n
	}
	strings.write_i64(b, n / scale)
	part := n % scale
	if part == 0 {
		return
	}
	strings.write_byte(b, '.')
	digits: [20]u8
	count := places
	for i := places - 1; i >= 0; i -= 1 {
		digits[i] = u8('0' + part % 10)
		part /= 10
	}
	for count > 0 && digits[count - 1] == '0' {
		count -= 1
	}
	strings.write_bytes(b, digits[:count])
}
