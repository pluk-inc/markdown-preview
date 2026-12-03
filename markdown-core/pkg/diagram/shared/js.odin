// What the port needs to give the same results as JavaScript: how a number
// rounds and becomes text, and how text is counted in UTF-16 units. No
// upstream file: see "How the port is written" in README.md.
package diagram_shared

import "core:math"
import "core:strconv"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"
import layout "../layout"

// `Math.round`: halves go up, also for a negative number (-2.5 is -2). The layout's.
js_round :: layout.js_round

// `String(n)`: the shortest digits that read back as the same number, in
// the form that JavaScript writes (no ".0" on an integer, an exponent from
// 1e21 up and below 1e-6).
js_number :: proc(x: f64, allocator := context.allocator) -> string {
	switch {
	case math.is_nan(x):
		return "NaN"
	case math.is_inf(x, 1):
		return "Infinity"
	case math.is_inf(x, -1):
		return "-Infinity"
	case x == 0:
		return "0"
	}
	buf: [64]u8
	// "+d.ddde+XX": the shortest digits and the exponent of the first one.
	e := strconv.write_float(buf[:], abs(x), 'e', -1, 64)
	at := strings.index_byte(e, 'e')
	digits: [32]u8
	k := 0
	for c in transmute([]u8)e[1:at] {
		if c != '.' {
			digits[k] = c
			k += 1
		}
	}
	exp, _ := strconv.parse_int(e[at + 1:])
	n := exp + 1 // the place of the decimal point after the first digit
	d := string(digits[:k])
	b := strings.builder_make(allocator)
	if x < 0 {
		strings.write_byte(&b, '-')
	}
	switch {
	case k <= n && n <= 21:
		strings.write_string(&b, d)
		for _ in 0 ..< n - k {
			strings.write_byte(&b, '0')
		}
	case 0 < n && n <= 21:
		strings.write_string(&b, d[:n])
		strings.write_byte(&b, '.')
		strings.write_string(&b, d[n:])
	case -6 < n && n <= 0:
		strings.write_string(&b, "0.")
		for _ in 0 ..< -n {
			strings.write_byte(&b, '0')
		}
		strings.write_string(&b, d)
	case:
		strings.write_byte(&b, d[0])
		if k > 1 {
			strings.write_byte(&b, '.')
			strings.write_string(&b, d[1:])
		}
		strings.write_byte(&b, 'e')
		strings.write_byte(&b, n - 1 < 0 ? '-' : '+')
		strings.write_int(&b, abs(n - 1))
	}
	return strings.to_string(b)
}

// The text as JavaScript gets it from a host that decodes UTF-8 (WHATWG's
// decoder, Swift's `String(decoding:as:UTF8.self)`): each maximal subpart
// of an invalid sequence becomes one U+FFFD. A subpart is the longest
// start of a valid sequence: a lead byte and the continuation bytes in
// range after it. A byte that ends a subpart early is read again, as the
// start of what follows. Valid text is returned as it is, not copied.
well_formed :: proc(s: string, allocator := context.allocator) -> string {
	if utf8.valid_string(s) {
		return s
	}
	b := strings.builder_make(0, len(s) + 16, allocator)
	for i := 0; i < len(s); {
		c := s[i]
		if c < 0x80 {
			strings.write_byte(&b, c)
			i += 1
			continue
		}
		// The number of continuation bytes, and the range of the first of them.
		need := 0
		lo, hi: u8 = 0x80, 0xbf
		switch c {
		case 0xc2 ..= 0xdf:
			need = 1
		case 0xe0:
			need, lo = 2, 0xa0
		case 0xe1 ..= 0xec, 0xee ..= 0xef:
			need = 2
		case 0xed:
			need, hi = 2, 0x9f
		case 0xf0:
			need, lo = 3, 0x90
		case 0xf1 ..= 0xf3:
			need = 3
		case 0xf4:
			need, hi = 3, 0x8f
		}
		j := i + 1
		for k := 0; k < need && j < len(s); k += 1 {
			if s[j] < lo || s[j] > hi {
				break
			}
			lo, hi = 0x80, 0xbf
			j += 1
		}
		if need > 0 && j - i == need + 1 {
			strings.write_string(&b, s[i:j])
		} else {
			strings.write_rune(&b, utf8.RUNE_ERROR)
		}
		i = j
	}
	return strings.to_string(b)
}

// `String(n)` of an integer.
js_int :: proc(n: int, allocator := context.allocator) -> string {
	buf: [32]u8
	return strings.clone(strconv.write_int(buf[:], i64(n), 10), allocator)
}

// `\s*` from byte `at`: where the blanks end.
skip_spaces :: proc "contextless" (text: string, at: int) -> int {
	at := at
	for at < len(text) {
		r := rune_at(text, at)
		if !is_space(r) {
			break
		}
		at += width_at(text, at)
	}
	return at
}

// ASCII letters in lower case. A pattern with the `i` flag and no `u` flag matches no other
// character to an ASCII one, so this is what such a pattern compares. Text with no capital
// is returned as it is, not copied.
ascii_lower :: proc(s: string) -> string {
	for i in 0 ..< len(s) {
		if s[i] >= 'A' && s[i] <= 'Z' {
			b := transmute([]u8)strings.clone(s)
			for j in i ..< len(b) {
				if b[j] >= 'A' && b[j] <= 'Z' {
					b[j] += 32
				}
			}
			return string(b)
		}
	}
	return s
}

// A lone surrogate. JavaScript text can hold one half of a pair with no other half, which an
// escape makes in valid source (`"\uD800"` in YAML or JSON). The port keeps it as WTF-8 does:
// the three bytes that UTF-8 would give its code point (ED A0 80 to ED BF BF), which valid
// UTF-8 never has. `decode_at` and the helpers below read it as one code point, as the
// upstream reads the unit; `esc` drops it, as the upstream's does, so none reaches the SVG;
// and what the port gives the host (`usv`) has U+FFFD in its place, as a JavaScript host gets
// when it encodes the text as UTF-8.
//
// Two lone halves can meet: a high one, then a low one, when the text between them is taken
// out (`"\uD83D</b>\uDE00"` loses its tag). In JavaScript they are then one character. The
// port reads them as that character (`decode_at`), and `esc` and `usv` write it as UTF-8.
// The pair stays six bytes where it met: text is cut and joined in many places, and each would
// have to mend it. So a loop that steps over text steps by `width_at`, the width that
// `decode_at` reads, and never by the UTF-8 length of the rune (four for the pair).
is_surrogate_at :: proc "contextless" (s: string, at: int) -> bool {
	return at >= 0 && at + 2 < len(s) && s[at] == 0xed && s[at + 1] >= 0xa0 && s[at + 1] <= 0xbf && s[at + 2] & 0xc0 == 0x80
}

// The code point at byte `at` and its length in bytes: a lone surrogate is one code point, and
// a high one with a low one after it is the character of the pair.
decode_at :: proc "contextless" (s: string, at: int) -> (rune, int) {
	if is_surrogate_at(s, at) {
		r := surrogate_at(s, at)
		if r <= 0xdbff && is_surrogate_at(s, at + 3) {
			low := surrogate_at(s, at + 3)
			if low >= 0xdc00 {
				return 0x10000 + ((r - 0xd800) << 10) + (low - 0xdc00), 6
			}
		}
		return r, 3
	}
	return utf8.decode_rune_in_string(s[at:])
}

@(private = "file")
surrogate_at :: #force_inline proc "contextless" (s: string, at: int) -> rune {
	return 0xd000 | rune(s[at + 1] & 0x3f) << 6 | rune(s[at + 2] & 0x3f)
}

// The code points of a text, a lone surrogate as one: `for r, i in next_rune(&it)` with
// `it := Runes{s = text}`, where `for r, i in text` would read the three bytes of a lone
// surrogate as three U+FFFD.
Runes :: struct {
	s:  string,
	at: int,
}

next_rune :: proc "contextless" (it: ^Runes) -> (r: rune, at: int, ok: bool) {
	if it.at >= len(it.s) {
		return
	}
	w: int
	r, w = decode_at(it.s, it.at)
	at = it.at
	it.at += w
	return r, at, true
}

// Whether the text holds a lone surrogate.
has_surrogate :: proc "contextless" (s: string) -> bool {
	for i := 0; i + 2 < len(s); i += 1 {
		if is_surrogate_at(s, i) {
			return true
		}
	}
	return false
}

// The text as valid UTF-8, the text that the host gets: U+FFFD for each lone surrogate, and
// the character of two halves that meet. Text with none is returned as it is, not copied.
usv :: proc(s: string, allocator := context.allocator) -> string {
	if !has_surrogate(s) {
		return s
	}
	b := strings.builder_make(0, len(s), allocator)
	it := Runes{s = s}
	for r in next_rune(&it) {
		strings.write_rune(&b, r >= 0xd800 && r <= 0xdfff ? utf8.RUNE_ERROR : r)
	}
	return strings.to_string(b)
}

// The `length` of a JavaScript string: its UTF-16 units. A character above
// U+FFFF is two, and a lone surrogate is one. The text is valid UTF-8 or
// WTF-8, so each byte that is not a continuation byte starts a code point,
// and one of four bytes is a pair.
utf16_len :: proc "contextless" (s: string) -> int {
	n := 0
	for i in 0 ..< len(s) {
		c := s[i]
		if c & 0xc0 != 0x80 {
			n += c >= 0xf0 ? 2 : 1
		}
	}
	return n
}

// The UTF-16 units of a text, as `charCodeAt` reads them one by one. The
// text is valid UTF-8 (the library's entry makes it so, with `well_formed`),
// or WTF-8 where an escape made a lone surrogate.
utf16_units :: proc(s: string, allocator := context.allocator) -> []u16 {
	out := make([dynamic]u16, 0, len(s), allocator)
	it := Runes{s = s}
	for r in next_rune(&it) {
		if r > 0xffff {
			v := u32(r) - 0x10000
			append(&out, u16(0xd800 + (v >> 10)), u16(0xdc00 + (v & 0x3ff)))
		} else {
			append(&out, u16(r))
		}
	}
	return out[:]
}

// The text of UTF-16 units, as `String.fromCharCode` and a join make it. A
// surrogate with no pair is kept, in the form of WTF-8 (see `is_surrogate_at`).
utf16_text :: proc(units: []u16, allocator := context.allocator) -> string {
	b := strings.builder_make(allocator)
	for i := 0; i < len(units); i += 1 {
		u := rune(units[i])
		if u >= 0xd800 && u <= 0xdbff && i + 1 < len(units) && units[i + 1] >= 0xdc00 && units[i + 1] <= 0xdfff {
			u = 0x10000 + ((u - 0xd800) << 10) + (rune(units[i + 1]) - 0xdc00)
			i += 1
		} else if u >= 0xd800 && u <= 0xdfff {
			strings.write_byte(&b, 0xed)
			strings.write_byte(&b, u8(0x80 | (u >> 6) & 0x3f))
			strings.write_byte(&b, u8(0x80 | u & 0x3f))
			continue
		}
		strings.write_rune(&b, u)
	}
	return strings.to_string(b)
}

// The byte offset of the UTF-16 index `index` in `s`, for a `slice` by an
// index that the upstream counted in units. An index in the middle of a
// pair gives the start of the pair.
utf16_offset :: proc "contextless" (s: string, index: int) -> int {
	if index <= 0 {
		return 0
	}
	n := 0
	it := Runes{s = s}
	for r, i in next_rune(&it) {
		w := r > 0xffff ? 2 : 1
		if n + w > index {
			return i
		}
		n += w
	}
	return len(s)
}

// The number of UTF-16 units in `s[:offset]`: the JavaScript index of the byte offset `offset`.
utf16_index :: proc "contextless" (s: string, offset: int) -> int {
	return utf16_len(s[:clamp(offset, 0, len(s))])
}

// `trim`, `trimStart` and `trimEnd`: they remove what `\s` matches.
js_trim :: proc "contextless" (s: string) -> string {
	return js_trim_end(js_trim_start(s))
}

js_trim_start :: proc "contextless" (s: string) -> string {
	for r, i in s {
		if !is_space(r) {
			return s[i:]
		}
	}
	return s[len(s):]
}

js_trim_end :: proc "contextless" (s: string) -> string {
	end := len(s)
	for end > 0 {
		r, w := utf8.decode_last_rune_in_string(s[:end])
		if !is_space(r) {
			break
		}
		end -= w
	}
	return s[:end]
}

// The character that ends at byte `end` and its length in bytes, as `decode_at` reads them:
// (-1, 0) at the start.
decode_before :: proc "contextless" (s: string, end: int) -> (rune, int) {
	if end <= 0 {
		return -1, 0
	}
	if end >= 3 && is_surrogate_at(s[:end], end - 3) {
		if end >= 6 && is_surrogate_at(s[:end], end - 6) {
			if r, w := decode_at(s[:end], end - 6); w == 6 {
				return r, 6
			}
		}
		return decode_at(s[:end], end - 3)
	}
	return utf8.decode_last_rune_in_string(s[:end])
}

// The character that ends at byte `end`, as a rune; -1 at the start. Where JavaScript reads
// the unit before an index, this reads the character before it: the two agree for every test
// on a class of BMP characters, because the low half of a pair is in none of them.
rune_before :: proc "contextless" (s: string, end: int) -> rune {
	r, _ := decode_before(s, end)
	return r
}

// The character that starts at byte `at`, as a rune; -1 past the end.
rune_at :: proc "contextless" (s: string, at: int) -> rune {
	if at >= len(s) || at < 0 {
		return -1
	}
	r, _ := decode_at(s, at)
	return r
}

// The length in bytes of the character at byte `at`, as `decode_at` reads it: 0 past the end.
// A loop that steps over text steps by this, never by the UTF-8 length of the rune it read:
// a lone surrogate is 3 bytes, and the two halves of a pair that met are 6, not 4.
width_at :: proc "contextless" (s: string, at: int) -> int {
	if at >= len(s) || at < 0 {
		return 0
	}
	_, w := decode_at(s, at)
	return w
}

// The length in bytes of the character that ends at byte `end`, as `decode_before` reads it.
width_before :: proc "contextless" (s: string, end: int) -> int {
	_, w := decode_before(s, end)
	return w
}

// `toLowerCase`. ASCII and the simple mappings of Unicode, and the one full mapping that
// makes ASCII out of more than ASCII: U+0130 becomes "i" and U+0307.
js_lower :: proc(s: string, allocator := context.allocator) -> string {
	ascii := true
	for i in 0 ..< len(s) {
		c := s[i]
		if c >= 0x80 || (c >= 'A' && c <= 'Z') {
			ascii = false
			break
		}
	}
	if ascii {
		return s
	}
	b := strings.builder_make(0, len(s), allocator)
	for r in s {
		switch {
		case r >= 'A' && r <= 'Z':
			strings.write_byte(&b, u8(r) + 32)
		case r < 0x80:
			strings.write_byte(&b, u8(r))
		case r == 0x130:
			strings.write_string(&b, "i̇")
		case:
			strings.write_rune(&b, unicode.to_lower(r))
		}
	}
	return strings.to_string(b)
}

// `Number(text)` of a string: blanks around it are ignored, "" is 0, a decimal literal, an
// `Infinity` with a sign, or an unsigned 0x, 0o or 0b literal. Anything else is NaN.
js_string_to_number :: proc(text: string) -> f64 {
	s := js_trim(text)
	if s == "" {
		return 0
	}
	if len(s) > 2 && s[0] == '0' {
		bits := 0
		switch s[1] {
		case 'x', 'X':
			bits = 4
		case 'o', 'O':
			bits = 3
		case 'b', 'B':
			bits = 1
		}
		if bits != 0 {
			return js_radix_number(s[2:], bits)
		}
	}
	body := s
	if body[0] == '+' || body[0] == '-' {
		body = body[1:]
	}
	if body == "Infinity" {
		return s[0] == '-' ? math.inf_f64(-1) : math.inf_f64(1)
	}
	// StrUnsignedDecimalLiteral: digits, an optional point and digits (one side at least),
	// and an optional exponent.
	i := 0
	int_digits := 0
	for i < len(body) && body[i] >= '0' && body[i] <= '9' {
		i += 1
		int_digits += 1
	}
	frac_digits := 0
	if i < len(body) && body[i] == '.' {
		i += 1
		for i < len(body) && body[i] >= '0' && body[i] <= '9' {
			i += 1
			frac_digits += 1
		}
	}
	if int_digits + frac_digits == 0 {
		return math.nan_f64()
	}
	if i < len(body) && (body[i] == 'e' || body[i] == 'E') {
		i += 1
		if i < len(body) && (body[i] == '+' || body[i] == '-') {
			i += 1
		}
		exp_digits := 0
		for i < len(body) && body[i] >= '0' && body[i] <= '9' {
			i += 1
			exp_digits += 1
		}
		if exp_digits == 0 {
			return math.nan_f64()
		}
	}
	if i != len(body) {
		return math.nan_f64()
	}
	v, _ := strconv.parse_f64(s)
	return v
}

// The value of digits in base 2, 8 or 16 (`bits` bits a digit), rounded to the nearest double
// with ties to even, as JavaScript reads a long literal. NaN for no digits or a bad one.
js_radix_number :: proc "contextless" (digits: string, bits: int) -> f64 {
	if digits == "" {
		return math.nan_f64()
	}
	mantissa: u64 // the first 64 significant bits
	taken := 0 // significant bits seen
	sticky := false // a 1 among the bits after the first 64
	for c in transmute([]u8)digits {
		d: u64
		switch c {
		case '0' ..= '9':
			d = u64(c - '0')
		case 'a' ..= 'f':
			d = u64(c - 'a') + 10
		case 'A' ..= 'F':
			d = u64(c - 'A') + 10
		case:
			return math.nan_f64()
		}
		if d >= 1 << uint(bits) {
			return math.nan_f64()
		}
		for k := bits - 1; k >= 0; k -= 1 {
			bit := (d >> uint(k)) & 1
			if taken == 0 && bit == 0 {
				continue
			}
			if taken < 64 {
				mantissa = mantissa << 1 | bit
			} else if bit == 1 {
				sticky = true
			}
			taken += 1
		}
	}
	if taken == 0 {
		return 0
	}
	if taken <= 53 {
		return f64(mantissa)
	}
	// Keep 53 bits of the 64 (or fewer) gathered, and round on the rest.
	kept_bits := min(taken, 64)
	drop := uint(kept_bits - 53)
	top := mantissa >> drop
	rest := mantissa & (u64(1) << drop - 1)
	half := u64(1) << (drop - 1)
	if rest > half || (rest == half && (sticky || top & 1 == 1)) {
		top += 1
	}
	return math.ldexp(f64(top), taken - 53)
}

// `parseFloat(text)`: blanks before it are skipped, and the longest start that reads as a decimal
// literal (a sign, `Infinity`, digits with a point, an exponent) gives the number. NaN for none.
js_parse_float :: proc(text: string) -> f64 {
	s := js_trim_start(text)
	i := 0
	if i < len(s) && (s[i] == '+' || s[i] == '-') {
		i += 1
	}
	if strings.has_prefix(s[i:], "Infinity") {
		return i > 0 && s[0] == '-' ? math.inf_f64(-1) : math.inf_f64(1)
	}
	digits := 0
	for i < len(s) && s[i] >= '0' && s[i] <= '9' {
		i += 1
		digits += 1
	}
	if i < len(s) && s[i] == '.' {
		j := i + 1
		frac := 0
		for j < len(s) && s[j] >= '0' && s[j] <= '9' {
			j += 1
			frac += 1
		}
		if digits + frac > 0 {
			i = j
			digits += frac
		}
	}
	if digits == 0 {
		return math.nan_f64()
	}
	if i < len(s) && (s[i] == 'e' || s[i] == 'E') {
		j := i + 1
		if j < len(s) && (s[j] == '+' || s[j] == '-') {
			j += 1
		}
		start := j
		for j < len(s) && s[j] >= '0' && s[j] <= '9' {
			j += 1
		}
		if j > start {
			i = j
		}
	}
	v, _ := strconv.parse_f64(s[:i])
	return v
}

// `a < b` as JavaScript compares text, and as `sort()` with no function orders it: by UTF-16
// units. No allocation.
utf16_less :: proc(a, b: string) -> bool {
	unit :: #force_inline proc "contextless" (it: ^Runes, low: ^u16) -> (u: u16, ok: bool) {
		if low^ != 0 {
			u, low^ = low^, 0
			return u, true
		}
		r: rune
		r, _, ok = next_rune(it)
		if !ok {
			return
		}
		if r > 0xffff {
			v := u32(r) - 0x10000
			low^ = u16(0xdc00 + (v & 0x3ff))
			return u16(0xd800 + (v >> 10)), true
		}
		return u16(r), true
	}
	x, y := Runes{s = a}, Runes{s = b}
	xl, yl: u16
	for {
		u, has_u := unit(&x, &xl)
		v, has_v := unit(&y, &yl)
		if !has_u || !has_v {
			return !has_u && has_v
		}
		if u != v {
			return u < v
		}
	}
}

// `parseInt(value)`: blanks first, a sign, `0x` for hexadecimal, then digits as far as they go.
// NaN for no digits.
js_parse_int :: proc(value: string) -> f64 {
	s := js_trim_start(value)
	negative := false
	if len(s) > 0 && (s[0] == '-' || s[0] == '+') {
		negative = s[0] == '-'
		s = s[1:]
	}
	result: f64
	if len(s) >= 2 && s[0] == '0' && (s[1] == 'x' || s[1] == 'X') {
		s = s[2:]
		end := 0
		for end < len(s) && is_hex(rune(s[end])) {
			end += 1
		}
		result = js_radix_number(s[:end], 4)
	} else {
		end := 0
		for end < len(s) && is_digit(rune(s[end])) {
			end += 1
		}
		if end == 0 {
			return js_radix_number("", 4)
		}
		result, _ = strconv.parse_f64(s[:end])
	}
	return negative ? -result : result
}

// The byte at `at`, as `charCodeAt` compares it with ASCII; -1 past the end, where the upstream
// gets NaN.
code_at :: #force_inline proc "contextless" (src: string, at: int) -> int {
	return at >= 0 && at < len(src) ? int(src[at]) : -1
}

// Whether the byte at `at` is an ASCII digit (`[0-9]`, which `\d` is too).
digit_at :: #force_inline proc "contextless" (src: string, at: int) -> bool {
	return at >= 0 && at < len(src) && src[at] >= '0' && src[at] <= '9'
}

// `[0-9]*` from byte `at`: where the digits end.
digits_end :: proc "contextless" (src: string, at: int) -> int {
	end := max(at, 0)
	for digit_at(src, end) {
		end += 1
	}
	return end
}
