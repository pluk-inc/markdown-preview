// Port of src/util/chars.ts.
package diagram_shared

// Tests on UTF-16 code units, as the lexers read them with charCodeAt. Past the end of a string
// the code is NaN, which is none of these.
//
// The port passes a `rune`: a UTF-16 unit, or a whole character where the caller reads runes
// (every class here is in the BMP, so the answer is the same). Past the end, pass -1.

// Whitespace as `\s` sees it.
is_space :: proc "contextless" (c: rune) -> bool {
	if c < 128 {
		return c == 32 || (c >= 9 && c <= 13)
	}
	return(
		c == 0xa0 ||
		c == 0x1680 ||
		(c >= 0x2000 && c <= 0x200a) ||
		c == 0x2028 ||
		c == 0x2029 ||
		c == 0x202f ||
		c == 0x205f ||
		c == 0x3000 ||
		c == 0xfeff \
	)
}

is_blank :: proc "contextless" (c: rune) -> bool {
	return c == 32 || c == 9
}

// A line terminator: what `.` does not match.
is_line_end :: proc "contextless" (c: rune) -> bool {
	return c == 10 || c == 13 || c == 0x2028 || c == 0x2029
}

is_digit :: proc "contextless" (c: rune) -> bool {
	return c >= 48 && c <= 57
}

is_letter :: proc "contextless" (c: rune) -> bool {
	return (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
}

is_hex :: proc "contextless" (c: rune) -> bool {
	return (c >= 48 && c <= 57) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102)
}

// A character of `\w`.
is_word :: proc "contextless" (c: rune) -> bool {
	return (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95
}
