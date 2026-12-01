// Port of src/util/url.ts.
package diagram_shared

import "core:math"
import "core:strings"

@(private = "file")
BLANK :: "about:blank"
// const RE_INVALID_PROTOCOL = /^([^\w]*)(javascript|data|vbscript)/im;
// const RE_HTML_ENTITIES = /&#(\w+)(^\w|;)?/g;
// const RE_HTML_CTRL_ENTITY = /&(newline|tab);/gi;
// const RE_CTRL = /[\u0000-\u001F\u007F-\u009F\u2000-\u200D\uFEFF\uD800-\uDFFF\uFFFE\uFFFF]/gimu;
// const RE_SCHEME = /^.+(:|&colon;)/gim;
// const RE_WS_ESCAPE = /(\\|%5[cC])((%(6[eE]|72|74))|[nrt])/g;
// (RE_CTRL holds U+2000 to U+200D and U+FEFF as written characters.) Each has a matcher below.
// `unwrap` works on UTF-16 units, as the upstream does: an entity code can make one half of a
// pair, which RE_CTRL (with the `u` flag) removes only while it has no other half.

@(private = "file")
Units :: [dynamic]u16

// RE_CTRL: the class, of a code point.
@(private = "file")
is_ctrl :: proc "contextless" (c: u32) -> bool {
	return(
		c <= 0x1f ||
		(c >= 0x7f && c <= 0x9f) ||
		(c >= 0x2000 && c <= 0x200d) ||
		c == 0xfeff ||
		(c >= 0xd800 && c <= 0xdfff) ||
		c == 0xfffe ||
		c == 0xffff \
	)
}

// The width of the code point at `i` (two for a pair), and whether RE_CTRL matches it.
@(private = "file")
ctrl_at :: proc "contextless" (s: []u16, i: int) -> (width: int, ctrl: bool) {
	c := s[i]
	if c >= 0xd800 && c <= 0xdbff && i + 1 < len(s) && s[i + 1] >= 0xdc00 && s[i + 1] <= 0xdfff {
		return 2, false
	}
	return 1, is_ctrl(u32(c))
}

@(private = "file")
remove_ctrl :: proc(s: Units) -> Units {
	out := make(Units, 0, len(s))
	for i := 0; i < len(s); {
		w, ctrl := ctrl_at(s[:], i)
		if !ctrl {
			append(&out, ..s[i:i + w])
		}
		i += w
	}
	return out
}

@(private = "file")
has_ctrl :: proc(s: Units) -> bool {
	for i := 0; i < len(s); {
		w, ctrl := ctrl_at(s[:], i)
		if ctrl {
			return true
		}
		i += w
	}
	return false
}

@(private = "file")
unit_is_word :: proc "contextless" (c: u16) -> bool {
	return c < 128 && is_word(rune(c))
}

// RE_HTML_ENTITIES at `i`: the end of the match and of its digits, or -1.
@(private = "file")
match_html_entity :: proc(s: []u16, i: int) -> (end: int, word_end: int) {
	if i + 2 >= len(s) || s[i] != '&' || s[i + 1] != '#' || !unit_is_word(s[i + 2]) {
		return -1, -1
	}
	j := i + 2
	for j < len(s) && unit_is_word(s[j]) {
		j += 1
	}
	// `(^\w|;)?`: `^` cannot match after the start, so this is an optional ';'.
	return j < len(s) && s[j] == ';' ? j + 1 : j, j
}

// `String.fromCharCode(dec)`: the number of the text, as a UTF-16 unit.
@(private = "file")
char_code :: proc(digits: []u16) -> u16 {
	ascii := make([]u8, len(digits))
	for c, k in digits {
		ascii[k] = u8(c)
	}
	n := js_string_to_number(string(ascii))
	if math.is_nan(n) || math.is_inf(n) {
		return 0
	}
	n = math.trunc(n)
	n = math.mod(n, 65536)
	if n < 0 {
		n += 65536
	}
	return u16(n)
}

@(private = "file")
replace_html_entities :: proc(s: Units) -> Units {
	out := make(Units, 0, len(s))
	for i := 0; i < len(s); {
		end, word_end := match_html_entity(s[:], i)
		if end == -1 {
			append(&out, s[i])
			i += 1
			continue
		}
		append(&out, char_code(s[i + 2:word_end]))
		i = end
	}
	return out
}

// Whether the units at `i` are `text`, ASCII letters in either case.
@(private = "file")
units_fold_at :: proc(s: []u16, i: int, text: string) -> bool {
	if i + len(text) > len(s) {
		return false
	}
	for k in 0 ..< len(text) {
		c := s[i + k]
		if c >= 128 {
			return false
		}
		a, b := u8(c), text[k]
		if a >= 'A' && a <= 'Z' {
			a += 32
		}
		if b >= 'A' && b <= 'Z' {
			b += 32
		}
		if a != b {
			return false
		}
	}
	return true
}

// RE_HTML_CTRL_ENTITY at `i`: the end, or -1.
@(private = "file")
match_html_ctrl_entity :: proc(s: []u16, i: int) -> int {
	if units_fold_at(s, i, "&newline;") {
		return i + 9
	}
	if units_fold_at(s, i, "&tab;") {
		return i + 5
	}
	return -1
}

// RE_WS_ESCAPE at `i`: the end, or -1.
@(private = "file")
match_ws_escape :: proc(s: []u16, i: int) -> int {
	j := -1
	if s[i] == '\\' {
		j = i + 1
	} else if units_fold_at(s, i, "%5c") {
		j = i + 3
	}
	if j == -1 || j >= len(s) {
		return -1
	}
	if units_fold_at(s, j, "%6e") || units_fold_at(s, j, "%72") || units_fold_at(s, j, "%74") {
		// %72 and %74 are digits, so folding the case changes nothing.
		return j + 3
	}
	if s[j] == 'n' || s[j] == 'r' || s[j] == 't' {
		return j + 1
	}
	return -1
}

@(private = "file")
remove_matches :: proc(s: Units, match: proc(s: []u16, i: int) -> int) -> Units {
	out := make(Units, 0, len(s))
	for i := 0; i < len(s); {
		end := match(s[:], i)
		if end == -1 {
			append(&out, s[i])
			i += 1
		} else {
			i = end
		}
	}
	return out
}

@(private = "file")
has_match :: proc(s: Units, match: proc(s: []u16, i: int) -> int) -> bool {
	for i in 0 ..< len(s) {
		if match(s[:], i) != -1 {
			return true
		}
	}
	return false
}

@(private = "file")
has_html_entity :: proc(s: Units) -> bool {
	for i in 0 ..< len(s) {
		if end, _ := match_html_entity(s[:], i); end != -1 {
			return true
		}
	}
	return false
}

@(private = "file")
trim_units :: proc(s: Units) -> Units {
	start, end := 0, len(s)
	for start < end && is_space(rune(s[start])) {
		start += 1
	}
	for end > start && is_space(rune(s[end - 1])) {
		end -= 1
	}
	out := make(Units, 0, end - start)
	append(&out, ..s[start:end])
	return out
}

// `decodeURIComponent`, or the text as it is where that throws.
@(private = "file")
decode :: proc(uri: Units) -> Units {
	out := make(Units, 0, len(uri))
	// %XX at `i`: its byte, or -1 (where decodeURIComponent throws).
	hex :: proc(s: Units, i: int) -> int {
		if s[i] != '%' || i + 2 >= len(s) {
			return -1
		}
		a, b := s[i + 1], s[i + 2]
		if a >= 128 || b >= 128 || !is_hex(rune(a)) || !is_hex(rune(b)) {
			return -1
		}
		v :: proc(c: u16) -> int {return c <= '9' ? int(c - '0') : int((c | 0x20) - 'a' + 10)}
		return v(a) * 16 + v(b)
	}
	for i := 0; i < len(uri); {
		if uri[i] != '%' {
			append(&out, uri[i])
			i += 1
			continue
		}
		b := hex(uri, i)
		if b == -1 {
			return uri
		}
		i += 3
		if b < 0x80 {
			append(&out, u16(b))
			continue
		}
		n := 0
		switch {
		case b & 0xe0 == 0xc0:
			n = 2
		case b & 0xf0 == 0xe0:
			n = 3
		case b & 0xf8 == 0xf0:
			n = 4
		case:
			return uri
		}
		cp := u32(b) & (0xff >> uint(n + 1))
		for _ in 1 ..< n {
			if i >= len(uri) {
				return uri
			}
			c := hex(uri, i)
			if c == -1 || c & 0xc0 != 0x80 {
				return uri
			}
			cp = cp << 6 | u32(c & 0x3f)
			i += 3
		}
		// Overlong forms, surrogates and what is past U+10FFFF are not UTF-8.
		least := [5]u32{0, 0, 0x80, 0x800, 0x10000}
		if cp < least[n] || (cp >= 0xd800 && cp <= 0xdfff) || cp > 0x10ffff {
			return uri
		}
		if cp > 0xffff {
			cp -= 0x10000
			append(&out, u16(0xd800 + (cp >> 10)), u16(0xdc00 + (cp & 0x3ff)))
		} else {
			append(&out, u16(cp))
		}
	}
	return out
}

// Removes the control characters, entity codes and escapes that could hide a scheme, and with
// `percent`, percent escapes too. Undefined (false) for a URL wrapped too many times to be a real one.
@(private = "file")
unwrap :: proc(url: string, percent: bool) -> (string, bool) {
	out := make(Units)
	append(&out, ..utf16_units(js_trim(url)))
	if percent {
		out = decode(out)
	}
	rounds := 0
	for {
		rounds += 1
		if rounds > 32 {
			return "", false
		}
		out = remove_ctrl(out)
		out = replace_html_entities(out)
		out = remove_matches(out, match_html_ctrl_entity)
		out = remove_ctrl(out)
		out = remove_matches(out, match_ws_escape)
		out = trim_units(out)
		if percent {
			out = decode(out)
		}
		more := has_ctrl(out) || has_html_entity(out) || has_match(out, match_html_ctrl_entity) || has_match(out, match_ws_escape)
		if !more {
			break
		}
	}
	return utf16_text(out[:]), true
}

// RE_SCHEME on `text`: with the `m` flag, the first line that has a ':' or a `&colon;` after
// one character or more, up to the last of them on that line (`.+` is greedy).
@(private = "file")
match_scheme :: proc(text: string) -> (string, bool) {
	start := 0
	for start <= len(text) {
		end := start
		for end < len(text) {
			r := rune_at(text, end)
			if is_line_end(r) {
				break
			}
			end += width_at(text, end)
		}
		line := text[start:end]
		best := -1
		for k := len(line) - 1; k >= 1; k -= 1 {
			if line[k] == ':' {
				best = k + 1
				break
			}
			if line[k] == '&' && k + 7 <= len(line) && ascii_equal_fold(line[k:k + 7], "&colon;") {
				best = k + 7
				break
			}
		}
		if best != -1 {
			return line[:best], true
		}
		if end >= len(text) {
			break
		}
		start = end + width_at(text, end)
	}
	return "", false
}

// RE_INVALID_PROTOCOL on one line of text.
@(private = "file")
invalid_protocol :: proc(protocol: string) -> bool {
	i := 0
	for i < len(protocol) {
		r := rune_at(protocol, i)
		if is_word(r) {
			break
		}
		i += width_at(protocol, i)
	}
	rest := protocol[i:]
	for keyword in ([]string{"javascript", "data", "vbscript"}) {
		if len(rest) >= len(keyword) && ascii_equal_fold(rest[:len(keyword)], keyword) {
			return true
		}
	}
	return false
}

// Refuses what @braintree/sanitize-url refuses, the check Mermaid applies to click targets.
// Unlike it, keeps percent escapes, so `file=A%26B` still names the note `A&B`.
sanitize_url :: proc(url: string) -> string {
	if url == "" {
		return BLANK
	}
	decoded, decoded_ok := unwrap(url, true)
	kept, kept_ok := unwrap(url, false)
	if !decoded_ok || !kept_ok || decoded == "" || kept == "" {
		return BLANK
	}
	if decoded[0] == '.' || decoded[0] == '/' {
		return kept
	}

	scheme, has_scheme := match_scheme(js_trim_start(decoded))
	if !has_scheme {
		return kept
	}

	protocol := js_trim(js_lower(scheme))
	if invalid_protocol(protocol) {
		return BLANK
	}

	normalized, _ := strings.replace_all(js_trim_start(kept), "\\", "/")
	if protocol == "mailto:" || strings.contains(protocol, "://") {
		return normalized
	}

	if protocol == "http:" || protocol == "https:" {
		// `new URL(normalized)`, its protocol and hostname lowercased: the parser has
		// lowercased them already.
		parsed, ok := js_url_href(normalized)
		if !ok {
			return BLANK
		}
		return parsed
	}
	return normalized
}

// A URL as written in a diagram: entity codes are read first, so they cannot hide a scheme.
safe_url :: proc(url: string) -> string {
	return sanitize_url(decode_entities(url))
}

@(private = "file")
LINK_SCHEMES := []string{"http", "https", "mailto", "tel"}
@(private = "file")
IMAGE_SCHEMES := []string{"http", "https"}
// const RE_SCHEME_NAME = /^([a-z][a-z0-9+.-]*):/i;
// const RE_NETWORK_PATH = /^[\\/]{2}/;

// Stricter than Mermaid, which lets any scheme but three through: a diagram in a shared note
// could otherwise open a local file, a network share, or another application.
@(private = "file")
allowed :: proc(url: string, schemes: []string) -> bool {
	if len(url) >= 2 && (url[0] == '\\' || url[0] == '/') && (url[1] == '\\' || url[1] == '/') {
		return false
	}
	if len(url) == 0 || !is_letter(rune(url[0])) {
		return true
	}
	i := 1
	for i < len(url) && (is_letter(rune(url[i])) || is_digit(rune(url[i])) || url[i] == '+' || url[i] == '.' || url[i] == '-') {
		i += 1
	}
	if i >= len(url) || url[i] != ':' {
		return true
	}
	name := ascii_lower(url[:i])
	for scheme in schemes {
		if scheme == name {
			return true
		}
	}
	return false
}

// The decoded URL is checked too, for an app that decodes the href before opening it.
@(private = "file")
allow :: proc(url: string, schemes: []string) -> (string, bool) {
	decoded, ok := unwrap(url, true)
	if ok && allowed(url, schemes) && allowed(decoded, schemes) {
		return url, true
	}
	return "", false
}

// Both take a URL that sanitizeUrl has passed, and keep it only when it is relative or its
// scheme is one the host allows. One that is refused is left out of the drawing: written as
// `about:blank`, a link would still take the page it is in somewhere when clicked.
link_url :: proc(url: string, options: Render_Options) -> (string, bool) {
	if links, ok := options.links.?; ok && !links {
		return "", false
	}
	return allow(url, options.link_schemes.? or_else LINK_SCHEMES)
}

image_url :: proc(url: string, options: Render_Options) -> (string, bool) {
	if images, ok := options.images.?; ok && !images {
		return "", false
	}
	return allow(url, options.image_schemes.? or_else IMAGE_SCHEMES)
}

// const RE_DROPPED = new RegExp(RE_INVALID_XML.source, 'gu');

// The href keeps the original name, so sanitizing alone is not enough.
internal_link :: proc(name: string, options: Render_Options) -> bool {
	url := sanitize_url(name)
	if url == BLANK {
		return false
	}
	if _, ok := link_url(url, options); !ok {
		return false
	}
	// Match character removal by esc() and the browser.
	b := strings.builder_make(0, len(name))
	it := Runes{s = name}
	for r in next_rune(&it) {
		if is_invalid_xml(r) || r == '\t' || r == '\n' || r == '\r' {
			continue
		}
		strings.write_rune(&b, r)
	}
	seen := strings.to_string(b)
	// .replace(/^[\x00-\x20]+/, '')
	start := 0
	for start < len(seen) && seen[start] <= 0x20 {
		start += 1
	}
	_, ok := link_url(seen[start:], options)
	return ok
}

linked :: proc(
	body: string,
	url: string,
	id: string,
	links: ^[dynamic]Link_Info,
	options: Render_Options,
	attrs := "",
) -> string {
	href, ok := link_url(url, options)
	if !ok {
		return body
	}
	append(links, Link_Info{id = id, href = href, internal = false})
	return strings.concatenate({`<a href="`, esc(href), `"`, attrs, rel_attr(options), ">", body, "</a>"})
}

rel_attr :: proc(options: Render_Options) -> string {
	rel := options.link_rel.? or_else "noopener"
	return rel != "" ? strings.concatenate({` rel="`, esc(rel), `"`}) : ""
}
