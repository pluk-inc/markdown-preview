package diagram_shared

import "core:testing"

@(test)
test_js_round :: proc(t: ^testing.T) {
	testing.expect_value(t, js_round(2.5), 3)
	testing.expect_value(t, js_round(-2.5), -2)
	testing.expect_value(t, js_round(-2.6), -3)
	testing.expect_value(t, js_round(0.49999999999999994), 0)
	testing.expect_value(t, js_round(1234.5), 1235)
}

@(test)
test_js_number :: proc(t: ^testing.T) {
	cases := [?]struct {
		value: f64,
		text:  string,
	} {
		{0, "0"},
		{-0.0, "0"},
		{1, "1"},
		{-12, "-12"},
		{0.1, "0.1"},
		{123.456, "123.456"},
		{100, "100"},
		{1e21, "1e+21"},
		{123456789012345680000, "123456789012345680000"},
		{0.000001, "0.000001"},
		{1.5e-7, "1.5e-7"},
		{-2.5e-7, "-2.5e-7"},
		{5e-324, "5e-324"},
		{1.7976931348623157e308, "1.7976931348623157e+308"},
	}
	for c in cases {
		testing.expect_value(t, js_number(c.value, context.temp_allocator), c.text)
	}
	// A sum at run time: the compiler adds constants with no rounding.
	a, b := 0.1, 0.2
	testing.expect_value(t, js_number(a + b, context.temp_allocator), "0.30000000000000004")
}

@(test)
test_utf16 :: proc(t: ^testing.T) {
	s := "aé中\U0001F600z"
	testing.expect_value(t, utf16_len(s), 6)
	units := utf16_units(s, context.temp_allocator)
	testing.expect_value(t, len(units), 6)
	testing.expect_value(t, units[3], 0xd83d)
	testing.expect_value(t, units[4], 0xde00)
	testing.expect_value(t, utf16_text(units, context.temp_allocator), s)
	testing.expect_value(t, utf16_text(units[:4], context.temp_allocator), "aé中�")
	testing.expect_value(t, utf16_offset(s, 3), 6)
	testing.expect_value(t, utf16_offset(s, 4), 6)
	testing.expect_value(t, utf16_offset(s, 5), 10)
	testing.expect_value(t, utf16_offset(s, 99), len(s))
}

// Each maximal subpart of an invalid sequence is one U+FFFD: the results of a WHATWG
// `TextDecoder`, which Swift's `String(decoding:as:UTF8.self)` gives too.
@(test)
test_well_formed :: proc(t: ^testing.T) {
	R :: "�"
	cases := [?]struct {
		bytes, text: string,
	} {
		{"a\xc3b", "a" + R + "b"}, // a two-byte sequence cut short
		{"a\xe2\x82b", "a" + R + "b"}, // three bytes
		{"a\xf0\x9f\x98b", "a" + R + "b"}, // four bytes
		{"\xe2", R},
		{"\xf0\x9f\x98", R},
		{"a\x80\xbfb", "a" + R + R + "b"}, // lone continuation bytes
		{"\xc0\xaf", R + R}, // overlong
		{"\xe0\x80\xaf", R + R + R},
		{"\xf0\x80\x80\xaf", R + R + R + R},
		{"\xed\xa0\x80", R + R + R}, // a surrogate
		{"\xed\xbf\xbf", R + R + R},
		{"\xff", R},
		{"\xf5", R},
		{"\xf4\x90\x80\x80", R + R + R + R}, // above U+10FFFF
		{"\xe2\x82\xe2\x82\xac", R + "€"}, // the byte that ends a subpart starts the next
		{"é\xff\x80€", "é" + R + R + "€"},
	}
	for c in cases {
		testing.expect_value(t, well_formed(c.bytes, context.temp_allocator), c.text)
	}
	valid := "aé中\U0001F600"
	testing.expect(t, raw_data(well_formed(valid)) == raw_data(valid), "valid text is not copied")
}
