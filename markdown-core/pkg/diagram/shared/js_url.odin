// `new URL(text).toString()` of JavaScript (the WHATWG URL standard), for the URLs of a
// special scheme with no base: what `sanitizeUrl` of src/util/url.ts needs. No upstream file:
// see "How the port is written" in README.md.
//
// Not done here: the full UTS #46 mapping of a host that is not ASCII (the port lowercases,
// maps full-width forms and the ideographic full stops, and drops the characters UTS #46
// ignores, and the Latin ligatures, and refuses spaces, controls, private use and
// noncharacters), the check of an `xn--` label, and the Bidi and joiner rules. A host that needs
// them can serialize otherwise than in JavaScript.
package diagram_shared

import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

@(private = "file")
Encode_Set :: enum u8 {
	Fragment,
	Query,
	Special_Query,
	Path,
	Userinfo,
}

@(private = "file")
in_encode_set :: proc "contextless" (c: rune, set: Encode_Set) -> bool {
	// The C0 control percent-encode set.
	if c < 0x20 || c > 0x7e {
		return true
	}
	switch set {
	case .Fragment:
		return c == ' ' || c == '"' || c == '<' || c == '>' || c == '`'
	case .Query, .Special_Query, .Path, .Userinfo:
		if c == ' ' || c == '"' || c == '#' || c == '<' || c == '>' {
			return true
		}
	}
	switch set {
	case .Fragment, .Query:
		return false
	case .Special_Query:
		return c == '\''
	case .Path, .Userinfo:
		if c == '?' || c == '^' || c == '`' || c == '{' || c == '}' {
			return true
		}
	}
	return(
		set == .Userinfo &&
		(c == '/' || c == ':' || c == ';' || c == '=' || c == '@' || (c >= '[' && c <= '^') || c == '|') \
	)
}

@(private = "file")
HEX_UPPER :: "0123456789ABCDEF"

@(private = "file")
write_encoded :: proc(b: ^strings.Builder, c: rune, set: Encode_Set) {
	if !in_encode_set(c, set) {
		strings.write_rune(b, c)
		return
	}
	bytes, n := utf8.encode_rune(c)
	hex := HEX_UPPER
	for k in 0 ..< n {
		strings.write_byte(b, '%')
		strings.write_byte(b, hex[bytes[k] >> 4])
		strings.write_byte(b, hex[bytes[k] & 15])
	}
}

@(private = "file")
hex_value :: proc "contextless" (c: u8) -> int {
	switch c {
	case '0' ..= '9':
		return int(c - '0')
	case 'a' ..= 'f':
		return int(c - 'a') + 10
	case 'A' ..= 'F':
		return int(c - 'A') + 10
	}
	return -1
}

// "UTF-8 decode without BOM" of the bytes of a percent-decode.
@(private = "file")
percent_decode :: proc(s: string) -> string {
	if strings.index_byte(s, '%') == -1 {
		return s
	}
	bytes := make([dynamic]u8, 0, len(s))
	for i := 0; i < len(s); i += 1 {
		if s[i] == '%' && i + 2 < len(s) && hex_value(s[i + 1]) >= 0 && hex_value(s[i + 2]) >= 0 {
			append(&bytes, u8(hex_value(s[i + 1]) * 16 + hex_value(s[i + 2])))
			i += 2
		} else {
			append(&bytes, s[i])
		}
	}
	// Bad UTF-8 becomes U+FFFD, a character at a time.
	b := strings.builder_make(0, len(bytes))
	for r in string(bytes[:]) {
		strings.write_rune(&b, r)
	}
	return strings.to_string(b)
}

@(private = "file")
is_forbidden_domain :: proc "contextless" (c: rune) -> bool {
	switch c {
	case 0, '\t', '\n', '\r', ' ', '#', '/', ':', '<', '>', '?', '@', '[', '\\', ']', '^', '|', '%', 0x7f:
		return true
	}
	return c <= 0x1f
}

// Punycode (RFC 3492) of a label.
@(private = "file")
punycode :: proc(label: string) -> string {
	BASE :: 36
	T_MIN :: 1
	T_MAX :: 26
	SKEW :: 38
	DAMP :: 700
	adapt :: proc "contextless" (change, points: int, first: bool) -> int {
		delta := first ? change / DAMP : change / 2
		delta += delta / points
		k := 0
		for delta > ((BASE - T_MIN) * T_MAX) / 2 {
			delta /= BASE - T_MIN
			k += BASE
		}
		return k + (BASE - T_MIN + 1) * delta / (delta + SKEW)
	}
	digit :: proc "contextless" (d: int) -> u8 {
		return d < 26 ? u8('a' + d) : u8('0' + d - 26)
	}
	runes := utf8.string_to_runes(label)
	b := strings.builder_make()
	basic := 0
	for r in runes {
		if r < 0x80 {
			strings.write_byte(&b, u8(r))
			basic += 1
		}
	}
	h := basic
	if basic > 0 {
		strings.write_byte(&b, '-')
	}
	n := 0x80
	delta := 0
	bias := 72
	for h < len(runes) {
		m := max(int)
		for r in runes {
			if int(r) >= n && int(r) < m {
				m = int(r)
			}
		}
		delta += (m - n) * (h + 1)
		n = m
		for r in runes {
			if int(r) < n {
				delta += 1
			}
			if int(r) == n {
				q := delta
				for k := BASE;; k += BASE {
					t := k <= bias ? T_MIN : k >= bias + T_MAX ? T_MAX : k - bias
					if q < t {
						break
					}
					strings.write_byte(&b, digit(t + (q - t) % (BASE - t)))
					q = (q - t) / (BASE - t)
				}
				strings.write_byte(&b, digit(q))
				bias = adapt(delta, h + 1, h == basic)
				delta = 0
				h += 1
			}
		}
		delta += 1
		n += 1
	}
	return strings.to_string(b)
}

// Domain to ASCII, as far as this file goes (see the top).
@(private = "file")
domain_to_ascii :: proc(domain: string) -> (string, bool) {
	mapped := strings.builder_make(0, len(domain))
	ascii := true
	for r in domain {
		c := r
		switch {
		case c >= 'A' && c <= 'Z':
			c += 32
		case c == 0x3002 || c == 0xff0e || c == 0xff61:
			c = '.'
		case c >= 0xff01 && c <= 0xff5e:
			c -= 0xfee0
			if c >= 'A' && c <= 'Z' {
				c += 32
			}
		case c == 0xad || c == 0x200b || c == 0x2060 || c == 0xfeff || (c >= 0xfe00 && c <= 0xfe0f):
			continue
		case c >= 0xfb00 && c <= 0xfb06:
			// The Latin ligatures: ff, fi, fl, ffi, ffl, and st twice.
			LIGATURES := [7]string{"ff", "fi", "fl", "ffi", "ffl", "st", "st"}
			strings.write_string(&mapped, LIGATURES[c - 0xfb00])
			continue
		case is_space(c) || (c >= 0x80 && c <= 0x9f) || (c >= 0xe000 && c <= 0xf8ff) || c >= 0xfff0 && c <= 0xffff || c & 0xfffe == 0xfffe:
			// UTS #46 disallows these, or maps them to a space, which a host cannot have.
			return "", false
		case c >= 0x80:
			c = unicode.to_lower(c)
		}
		if c >= 0x80 {
			ascii = false
		}
		strings.write_rune(&mapped, c)
	}
	text := strings.to_string(mapped)
	if ascii {
		return text, text != ""
	}
	b := strings.builder_make(0, len(text) + 8)
	labels := strings.split(text, ".")
	for label, i in labels {
		if i > 0 {
			strings.write_byte(&b, '.')
		}
		plain := true
		for c in transmute([]u8)label {
			if c >= 0x80 {
				plain = false
				break
			}
		}
		if plain {
			strings.write_string(&b, label)
		} else {
			strings.write_string(&b, "xn--")
			strings.write_string(&b, punycode(label))
		}
	}
	return strings.to_string(b), true
}

// The IPv4 number parser: the value, or false.
@(private = "file")
ipv4_number :: proc(text: string) -> (u64, bool) {
	s := text
	if s == "" {
		return 0, false
	}
	radix: u64 = 10
	if len(s) >= 2 && s[0] == '0' && (s[1] == 'x' || s[1] == 'X') {
		radix = 16
		s = s[2:]
	} else if len(s) >= 2 && s[0] == '0' {
		radix = 8
		s = s[1:]
	}
	if s == "" {
		return 0, true
	}
	v: u64 = 0
	for c in transmute([]u8)s {
		d := hex_value(c)
		if d < 0 || u64(d) >= radix {
			return 0, false
		}
		// Past 2^40 the number fails anyway; keep it there.
		v = min(v * radix + u64(d), 1 << 40)
	}
	return v, true
}

@(private = "file")
ends_in_number :: proc(text: string) -> bool {
	parts := strings.split(text, ".")
	if parts[len(parts) - 1] == "" {
		if len(parts) == 1 {
			return false
		}
		parts = parts[:len(parts) - 1]
	}
	last := parts[len(parts) - 1]
	if last != "" {
		digits := true
		for c in transmute([]u8)last {
			if c < '0' || c > '9' {
				digits = false
				break
			}
		}
		if digits {
			return true
		}
	}
	_, ok := ipv4_number(last)
	return ok
}

@(private = "file")
ipv4 :: proc(text: string) -> (address_text: string, ok: bool) {
	parts := strings.split(text, ".")
	if parts[len(parts) - 1] == "" && len(parts) > 1 {
		parts = parts[:len(parts) - 1]
	}
	if len(parts) > 4 {
		return "", false
	}
	numbers := make([]u64, len(parts))
	for part, i in parts {
		numbers[i] = ipv4_number(part) or_return
	}
	for n in numbers[:len(numbers) - 1] {
		if n > 255 {
			return "", false
		}
	}
	last := numbers[len(numbers) - 1]
	if last >= u64(1) << (8 * uint(5 - len(numbers))) {
		return "", false
	}
	address := last
	for n, i in numbers[:len(numbers) - 1] {
		address += n << (8 * uint(3 - i))
	}
	b := strings.builder_make()
	for k := 3; k >= 0; k -= 1 {
		strings.write_int(&b, int((address >> (8 * uint(k))) & 255))
		if k > 0 {
			strings.write_byte(&b, '.')
		}
	}
	return strings.to_string(b), true
}

@(private = "file")
ipv6 :: proc(text: string) -> (string, bool) {
	address: [8]u16
	piece := 0
	compress := -1
	p := 0
	at :: proc(s: string, p: int) -> u8 {return p < len(s) ? s[p] : 0}
	if at(text, p) == ':' {
		if at(text, p + 1) != ':' {
			return "", false
		}
		p += 2
		piece += 1
		compress = piece
	}
	for p < len(text) {
		if piece == 8 {
			return "", false
		}
		if text[p] == ':' {
			if compress != -1 {
				return "", false
			}
			p += 1
			piece += 1
			compress = piece
			continue
		}
		value, length := 0, 0
		for length < 4 && p < len(text) && hex_value(text[p]) >= 0 {
			value = value * 16 + hex_value(text[p])
			p += 1
			length += 1
		}
		if p < len(text) && text[p] == '.' {
			if length == 0 {
				return "", false
			}
			p -= length
			if piece > 6 {
				return "", false
			}
			seen := 0
			for p < len(text) {
				part := -1
				if seen > 0 {
					if text[p] == '.' && seen < 4 {
						p += 1
					} else {
						return "", false
					}
				}
				if p >= len(text) || text[p] < '0' || text[p] > '9' {
					return "", false
				}
				for p < len(text) && text[p] >= '0' && text[p] <= '9' {
					n := int(text[p] - '0')
					if part == -1 {
						part = n
					} else if part == 0 {
						return "", false
					} else {
						part = part * 10 + n
					}
					if part > 255 {
						return "", false
					}
					p += 1
				}
				address[piece] = address[piece] * 0x100 + u16(part)
				seen += 1
				if seen == 2 || seen == 4 {
					piece += 1
				}
			}
			if seen != 4 {
				return "", false
			}
			break
		} else if p < len(text) && text[p] == ':' {
			p += 1
			if p >= len(text) {
				return "", false
			}
		} else if p < len(text) {
			return "", false
		}
		address[piece] = u16(value)
		piece += 1
	}
	if compress != -1 {
		swaps := piece - compress
		piece = 7
		for piece != 0 && swaps > 0 {
			address[piece], address[compress + swaps - 1] = address[compress + swaps - 1], address[piece]
			piece -= 1
			swaps -= 1
		}
	} else if piece != 8 {
		return "", false
	}
	// The first longest run of two zero pieces or more is written as "::".
	best, best_len := -1, 1
	for i := 0; i < 8; {
		if address[i] != 0 {
			i += 1
			continue
		}
		j := i
		for j < 8 && address[j] == 0 {
			j += 1
		}
		if j - i > best_len {
			best, best_len = i, j - i
		}
		i = j
	}
	b := strings.builder_make()
	strings.write_byte(&b, '[')
	ignore := false
	for i in 0 ..< 8 {
		if ignore && address[i] == 0 {
			continue
		}
		ignore = false
		if best == i {
			strings.write_string(&b, i == 0 ? "::" : ":")
			ignore = true
			continue
		}
		strings.write_int(&b, int(address[i]), 16)
		if i != 7 {
			strings.write_byte(&b, ':')
		}
	}
	strings.write_byte(&b, ']')
	return strings.to_string(b), true
}

@(private = "file")
parse_host :: proc(input: string) -> (host: string, ok: bool) {
	if strings.has_prefix(input, "[") {
		if !strings.has_suffix(input, "]") || len(input) < 2 {
			return "", false
		}
		return ipv6(input[1:len(input) - 1])
	}
	ascii := domain_to_ascii(percent_decode(input)) or_return
	for r in ascii {
		if is_forbidden_domain(r) {
			return "", false
		}
	}
	if ends_in_number(ascii) {
		return ipv4(ascii)
	}
	return ascii, true
}

@(private = "file")
is_single_dot :: proc(s: string) -> bool {
	return s == "." || ascii_equal_fold(s, "%2e")
}

@(private = "file")
is_double_dot :: proc(s: string) -> bool {
	switch len(s) {
	case 2:
		return s == ".."
	case 4:
		return ascii_equal_fold(s, ".%2e") || ascii_equal_fold(s, "%2e.")
	case 6:
		return ascii_equal_fold(s, "%2e%2e")
	}
	return false
}

// The text of `new URL(input)` with no base, or false where it throws. Only the special
// schemes other than "file" are read; another scheme gives false.
js_url_href :: proc(input: string) -> (href: string, ok: bool) {
	// Leading and trailing C0 controls and spaces go, and every tab and line break.
	start, end := 0, len(input)
	for start < end && input[start] <= 0x20 {
		start += 1
	}
	for end > start && input[end - 1] <= 0x20 {
		end -= 1
	}
	s := input[start:end]
	if strings.contains_any(s, "\t\n\r") {
		b := strings.builder_make(0, len(s))
		for i in 0 ..< len(s) {
			if s[i] != '\t' && s[i] != '\n' && s[i] != '\r' {
				strings.write_byte(&b, s[i])
			}
		}
		s = strings.to_string(b)
	}

	// The scheme.
	if s == "" || !is_letter(rune(s[0])) {
		return "", false
	}
	i := 1
	for i < len(s) && (is_letter(rune(s[i])) || is_digit(rune(s[i])) || s[i] == '+' || s[i] == '-' || s[i] == '.') {
		i += 1
	}
	if i >= len(s) || s[i] != ':' {
		return "", false
	}
	scheme := strings.to_lower(s[:i])
	default_port := -1
	switch scheme {
	case "http", "ws":
		default_port = 80
	case "https", "wss":
		default_port = 443
	case "ftp":
		default_port = 21
	case:
		return "", false
	}
	rest := s[i + 1:]

	// Any slashes before the authority, and the authority up to a slash, '?' or '#'.
	p := 0
	for p < len(rest) && (rest[p] == '/' || rest[p] == '\\') {
		p += 1
	}
	authority_end := p
	for authority_end < len(rest) && strings.index_byte("/\\?#", rest[authority_end]) == -1 {
		authority_end += 1
	}
	authority := rest[p:authority_end]
	username := strings.builder_make()
	password := strings.builder_make()
	has_password := false
	host_text := authority
	if at := strings.last_index_byte(authority, '@'); at != -1 {
		// Every '@' but the last is part of the credentials, as "%40".
		credentials, _ := strings.replace_all(authority[:at], "@", "%40")
		for r in credentials {
			if r == ':' && !has_password {
				has_password = true
				continue
			}
			write_encoded(has_password ? &password : &username, r, .Userinfo)
		}
		host_text = authority[at + 1:]
		if host_text == "" {
			return "", false
		}
	}
	// The port follows a ':' that is not in brackets.
	port_text := ""
	has_port := false
	inside := false
	for k in 0 ..< len(host_text) {
		c := host_text[k]
		if c == '[' {
			inside = true
		} else if c == ']' {
			inside = false
		} else if c == ':' && !inside {
			port_text = host_text[k + 1:]
			host_text = host_text[:k]
			has_port = true
			break
		}
	}
	if host_text == "" {
		return "", false
	}
	host_name := parse_host(host_text) or_return
	port := -1
	if has_port && port_text != "" {
		v := 0
		for c in transmute([]u8)port_text {
			if c < '0' || c > '9' {
				return "", false
			}
			v = min(v * 10 + int(c - '0'), 1 << 20)
		}
		if v > 65535 {
			return "", false
		}
		if v != default_port {
			port = v
		}
	}

	// The path, the query and the fragment.
	path := make([dynamic]string)
	q := authority_end
	if q < len(rest) && (rest[q] == '/' || rest[q] == '\\') {
		q += 1
	}
	buffer := strings.builder_make()
	query: Maybe(string)
	fragment: Maybe(string)
	next: u8 = 0 // what ends the path: 0, '?' or '#'
	for {
		c: u8 = q < len(rest) ? rest[q] : 0
		if q >= len(rest) || c == '/' || c == '\\' || c == '?' || c == '#' {
			segment := strings.to_string(buffer)
			slash := q < len(rest) && (c == '/' || c == '\\')
			if is_double_dot(segment) {
				if len(path) > 0 {
					pop(&path)
				}
				if !slash {
					append(&path, "")
				}
			} else if is_single_dot(segment) {
				if !slash {
					append(&path, "")
				}
			} else {
				append(&path, strings.clone(segment))
			}
			strings.builder_reset(&buffer)
			if q >= len(rest) {
				break
			}
			q += 1
			if c == '?' || c == '#' {
				next = c
				break
			}
			continue
		}
		r, w := utf8.decode_rune_in_string(rest[q:])
		write_encoded(&buffer, r, .Path)
		q += w
	}
	if next == '?' {
		b := strings.builder_make()
		for q < len(rest) && rest[q] != '#' {
			r, w := utf8.decode_rune_in_string(rest[q:])
			write_encoded(&b, r, .Special_Query)
			q += w
		}
		query = strings.to_string(b)
		if q < len(rest) {
			next = '#'
			q += 1
		}
	}
	if next == '#' {
		b := strings.builder_make()
		for r in rest[q:] {
			write_encoded(&b, r, .Fragment)
		}
		fragment = strings.to_string(b)
	}

	out := strings.builder_make()
	strings.write_string(&out, scheme)
	strings.write_string(&out, "://")
	if strings.builder_len(username) > 0 || strings.builder_len(password) > 0 {
		strings.write_string(&out, strings.to_string(username))
		if strings.builder_len(password) > 0 {
			strings.write_byte(&out, ':')
			strings.write_string(&out, strings.to_string(password))
		}
		strings.write_byte(&out, '@')
	}
	strings.write_string(&out, host_name)
	if port != -1 {
		strings.write_byte(&out, ':')
		strings.write_int(&out, port)
	}
	for segment in path {
		strings.write_byte(&out, '/')
		strings.write_string(&out, segment)
	}
	if text, has := query.?; has {
		strings.write_byte(&out, '?')
		strings.write_string(&out, text)
	}
	if text, has := fragment.?; has {
		strings.write_byte(&out, '#')
		strings.write_string(&out, text)
	}
	return strings.to_string(out), true
}
