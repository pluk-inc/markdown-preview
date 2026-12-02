// Port of src/util/yaml.ts.
package diagram_shared

import "core:math"
import "core:slice"
import "core:strconv"
import "core:strings"

// A small YAML reader covering what Mermaid feeds to js-yaml with the JSON schema:
// block and flow collections, quoted and plain scalars, and block scalars.

// A JavaScript value read from YAML (or JSON). The union's nil is `undefined`, which a reader
// never gives; `Yaml_Null` is `null`. An array and an object are shared, as in JavaScript: an
// object is a pointer, and an array is never changed after it is read.
Yaml_Value :: union {
	Yaml_Null,
	bool,
	f64,
	string,
	Yaml_Array,
	^Yaml_Object,
}

Yaml_Null :: struct {}

Yaml_Array :: distinct []Yaml_Value

Yaml_Entry :: struct {
	key:   string,
	value: Yaml_Value,
}

// A JavaScript object. Its keys come out in the order JavaScript gives them: the keys that
// are array indexes ("0", "1", "42") first, by value, then the others in the order they were
// added. Setting a key that is there keeps its place.
Yaml_Object :: struct {
	entries: [dynamic]Yaml_Entry, // in the order the keys were added
	index:   map[string]int, // the place of each key in `entries`
	indexed: bool, // a key is an array index
}

yaml_object_make :: proc() -> ^Yaml_Object {
	o := new(Yaml_Object)
	o.entries = make([dynamic]Yaml_Entry)
	o.index = make(map[string]int)
	return o
}

// `object[key]`, and whether the object has the key.
yaml_get :: proc(o: ^Yaml_Object, key: string) -> (Yaml_Value, bool) {
	if o == nil {
		return nil, false
	}
	at, ok := o.index[key]
	if !ok {
		return nil, false
	}
	return o.entries[at].value, true
}

// `object[key] = value`.
yaml_set :: proc(o: ^Yaml_Object, key: string, value: Yaml_Value) {
	if at, ok := o.index[key]; ok {
		o.entries[at].value = value
		return
	}
	o.index[key] = len(o.entries)
	append(&o.entries, Yaml_Entry{key, value})
	if is_array_index(key) {
		o.indexed = true
	}
}

// The entries in the order of `Object.keys`.
yaml_entries :: proc(o: ^Yaml_Object) -> []Yaml_Entry {
	if o == nil {
		return nil
	}
	if !o.indexed {
		return o.entries[:]
	}
	out := make([]Yaml_Entry, len(o.entries))
	n := 0
	for e in o.entries {
		if is_array_index(e.key) {
			out[n] = e
			n += 1
		}
	}
	slice.stable_sort_by(out[:n], proc(a, b: Yaml_Entry) -> bool {
		x, _ := strconv.parse_u64(a.key)
		y, _ := strconv.parse_u64(b.key)
		return x < y
	})
	for e in o.entries {
		if !is_array_index(e.key) {
			out[n] = e
			n += 1
		}
	}
	return out
}

// A key JavaScript puts first: the digits of an integer from 0 to 2^32 - 2, with no leading 0.
is_array_index :: proc "contextless" (key: string) -> bool {
	if len(key) == 0 || len(key) > 10 || (len(key) > 1 && key[0] == '0') {
		return false
	}
	n: u64 = 0
	for c in transmute([]u8)key {
		if c < '0' || c > '9' {
			return false
		}
		n = n * 10 + u64(c - '0')
	}
	return n <= 4294967294
}

// `typeof value === 'object' && value !== null && !Array.isArray(value)`.
yaml_record :: proc(value: Yaml_Value) -> (^Yaml_Object, bool) {
	o, ok := value.(^Yaml_Object)
	return o, ok && o != nil
}

// Whether JavaScript reads the value as true in a condition.
yaml_truthy :: proc(value: Yaml_Value) -> bool {
	switch v in value {
	case Yaml_Null:
		return false
	case bool:
		return v
	case f64:
		return v != 0 && !math.is_nan(v)
	case string:
		return v != ""
	case Yaml_Array, ^Yaml_Object:
		return true
	}
	return false // undefined
}

// What `String(value)` and `Number(value)` throw for an object with a `toString` of its own: a
// YAML value is never a function, so JavaScript cannot call it, and `valueOf` gives back the
// object, which is not a primitive.
TO_PRIMITIVE_ERROR :: "Cannot convert object to primitive value"

// Whether `String(value)` and `Number(value)` return rather than throw: an object has no
// `toString` of its own, and each item of an array, which `join` makes a string, is the same.
yaml_coercible :: proc(value: Yaml_Value) -> bool {
	#partial switch v in value {
	case Yaml_Array:
		for item in v {
			if !yaml_coercible(item) {
				return false
			}
		}
	case ^Yaml_Object:
		_, has := yaml_get(v, "toString")
		return !has
	}
	return true
}

// `String(value)`, and its error where it throws (`yaml_coercible`).
yaml_to_string :: proc(value: Yaml_Value) -> (string, ^Error) {
	if !yaml_coercible(value) {
		return "", new_error(TO_PRIMITIVE_ERROR, .Plain)
	}
	return yaml_string(value), nil
}

// `String(value)` of a value that `yaml_coercible` accepts.
yaml_string :: proc(value: Yaml_Value) -> string {
	switch v in value {
	case Yaml_Null:
		return "null"
	case bool:
		return v ? "true" : "false"
	case f64:
		return js_number(v)
	case string:
		return v
	case Yaml_Array:
		// `join(',')`: null and undefined are empty.
		b := strings.builder_make()
		for item, i in v {
			if i > 0 {
				strings.write_byte(&b, ',')
			}
			if _, is_null := item.(Yaml_Null); !is_null && item != nil {
				strings.write_string(&b, yaml_string(item))
			}
		}
		return strings.to_string(b)
	case ^Yaml_Object:
		return "[object Object]"
	}
	return "undefined"
}

// An error of the reader: a message, and whether it is the upstream's `Incomplete` (a quoted
// scalar or flow collection that runs past the text read so far).
@(private = "file")
Failure :: struct {
	message:    string,
	incomplete: bool,
}

@(private = "file")
fail :: proc(message: string, incomplete := false) -> ^Failure {
	f := new(Failure)
	f^ = {message, incomplete}
	return f
}

@(private = "file")
MAX_DEPTH :: 64

@(private = "file")
assign :: proc(target: ^Yaml_Object, key: string, value: Yaml_Value) {
	// The upstream defines `__proto__` as an own property; the port has no prototypes, so
	// every key is one.
	yaml_set(target, key, value)
}

@(private = "file")
Reader :: struct {
	lines: []string,
	i:     int,
}

@(private = "file")
reader_make :: proc(src: string) -> Reader {
	text := strings.contains_rune(src, '\r') ? normalize_line_breaks(src) : src
	return {lines = strings.split(text, "\n"), i = 0}
}

@(private = "file")
skip_blank_lines :: proc(r: ^Reader) {
	for r.i < len(r.lines) {
		t := js_trim(r.lines[r.i])
		if t != "" && t[0] != '#' && t != "---" {
			break
		}
		r.i += 1
	}
}

@(private = "file")
reader_indent :: proc(r: ^Reader) -> (int, ^Failure) {
	line := r.lines[r.i]
	k := 0
	for k < len(line) && line[k] == ' ' {
		k += 1
	}
	if k < len(line) && line[k] == '\t' {
		return 0, fail("YAML: tabs are not allowed for indentation")
	}
	return k, nil
}

// `line.length - line.trimStart().length`: the UTF-16 units of the blanks at the start.
@(private = "file")
lead_units :: proc(line: string) -> int {
	return utf16_len(line[:len(line) - len(js_trim_start(line))])
}

// RE_INT = /^[-+]?(?:0|[1-9][0-9]*)$/ is a case of RE_FLOAT, so one matcher does both:
// RE_FLOAT = /^[-+]?(?:[0-9][0-9]*(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][-+]?[0-9]+)?$/
@(private = "file")
is_float :: proc(s: string) -> bool {
	i := 0
	if i < len(s) && (s[i] == '-' || s[i] == '+') {
		i += 1
	}
	digits := 0
	for i < len(s) && is_digit(rune(s[i])) {
		i += 1
		digits += 1
	}
	if digits > 0 {
		if i < len(s) && s[i] == '.' {
			i += 1
			for i < len(s) && is_digit(rune(s[i])) {
				i += 1
			}
		}
	} else {
		if i >= len(s) || s[i] != '.' {
			return false
		}
		i += 1
		fraction := 0
		for i < len(s) && is_digit(rune(s[i])) {
			i += 1
			fraction += 1
		}
		if fraction == 0 {
			return false
		}
	}
	if i < len(s) && (s[i] == 'e' || s[i] == 'E') {
		i += 1
		if i < len(s) && (s[i] == '-' || s[i] == '+') {
			i += 1
		}
		exponent := 0
		for i < len(s) && is_digit(rune(s[i])) {
			i += 1
			exponent += 1
		}
		if exponent == 0 {
			return false
		}
	}
	return i == len(s)
}

// RE_HEX = /^[-+]?0x[0-9a-fA-F]+$/, RE_OCT = /^[-+]?0o[0-7]+$/, RE_BIN = /^[-+]?0b[01]+$/
@(private = "file")
is_radix :: proc(s: string) -> bool {
	i := 0
	if i < len(s) && (s[i] == '-' || s[i] == '+') {
		i += 1
	}
	if len(s) - i < 3 || s[i] != '0' {
		return false
	}
	kind := s[i + 1]
	if kind != 'x' && kind != 'o' && kind != 'b' {
		return false
	}
	for c in transmute([]u8)s[i + 2:] {
		ok: bool
		switch kind {
		case 'x':
			ok = is_hex(rune(c))
		case 'o':
			ok = c >= '0' && c <= '7'
		case:
			ok = c == '0' || c == '1'
		}
		if !ok {
			return false
		}
	}
	return true
}

@(private = "file")
scalar :: proc(raw: string) -> Yaml_Value {
	s := js_trim(raw)
	switch s {
	case "", "~", "null", "Null", "NULL":
		return Yaml_Null{}
	case "true", "True", "TRUE":
		return true
	case "false", "False", "FALSE":
		return false
	}
	c := s[0]
	if c != '-' && c != '+' && c != '.' && (c < '0' || c > '9') {
		return s
	}
	if is_float(s) {
		return js_string_to_number(s)
	}
	if is_radix(s) {
		neg := s[0] == '-'
		v := js_string_to_number(neg || s[0] == '+' ? s[1:] : s)
		return neg ? -v : v
	}
	// /^[-+]?\.(?:inf|Inf|INF)$/
	body := s[0] == '-' || s[0] == '+' ? s[1:] : s
	if body == ".inf" || body == ".Inf" || body == ".INF" {
		return s[0] == '-' ? math.inf_f64(-1) : math.inf_f64(1)
	}
	// /^\.(?:nan|NaN|NAN)$/
	if s == ".nan" || s == ".NaN" || s == ".NAN" {
		return math.nan_f64()
	}
	return s
}

// ESCAPES: the character of `\e`, or false for an unknown escape.
@(private = "file")
escape :: proc "contextless" (e: u16) -> (u16, bool) {
	switch e {
	case '0':
		return 0, true
	case 'a':
		return 0x07, true
	case 'b':
		return 0x08, true
	case 't':
		return '\t', true
	case 'n':
		return '\n', true
	case 'v':
		return 0x0b, true
	case 'f':
		return 0x0c, true
	case 'r':
		return '\r', true
	case 'e':
		return 0x1b, true
	case ' ':
		return ' ', true
	case '"':
		return '"', true
	case '/':
		return '/', true
	case '\\':
		return '\\', true
	case 'N':
		return 0x85, true
	case '_':
		return 0xa0, true
	case 'L':
		return 0x2028, true
	case 'P':
		return 0x2029, true
	}
	return 0, false
}

// Folds the line breaks of a scalar: blanks around a break go, one break becomes a space, and
// each further break stays. The lines are trimmed by hand, because a pattern for blanks before
// a line break rescans a long run of blanks from every one of them.
@(private = "file")
fold :: proc(text: string) -> string {
	if strings.index_byte(text, '\n') == -1 {
		return text
	}
	lines := strings.split(text, "\n")
	last := len(lines) - 1
	for &line, i in lines {
		from := 0
		to := len(line)
		if i > 0 {
			for from < to && (line[from] == ' ' || line[from] == '\t') {
				from += 1
			}
		}
		if i < last {
			for to > from && (line[to - 1] == ' ' || line[to - 1] == '\t') {
				to -= 1
			}
		}
		line = line[from:to]
	}
	// .replace(/\n+/g, (m) => (m.length === 1 ? ' ' : '\n'.repeat(m.length - 1)))
	b := strings.builder_make(0, len(text))
	breaks := 0
	for line, i in lines {
		if i > 0 {
			breaks += 1
		}
		if line == "" && i < last {
			continue
		}
		if breaks == 1 {
			strings.write_byte(&b, ' ')
		} else {
			for _ in 1 ..< breaks {
				strings.write_byte(&b, '\n')
			}
		}
		breaks = 0
		strings.write_string(&b, line)
	}
	if breaks == 1 {
		strings.write_byte(&b, ' ')
	} else {
		for _ in 1 ..< breaks {
			strings.write_byte(&b, '\n')
		}
	}
	return strings.to_string(b)
}

// `parseInt(units, 16)`: blanks first, a sign, a 0x, then hex digits as far as they go. NaN
// for none.
@(private = "file")
parse_hex_units :: proc(units: []u16) -> f64 {
	i := 0
	for i < len(units) && is_space(rune(units[i])) {
		i += 1
	}
	sign: f64 = 1
	if i < len(units) && (units[i] == '-' || units[i] == '+') {
		if units[i] == '-' {
			sign = -1
		}
		i += 1
	}
	if i + 1 < len(units) && units[i] == '0' && (units[i + 1] == 'x' || units[i + 1] == 'X') {
		i += 2
	}
	start := i
	v: f64 = 0
	for i < len(units) && units[i] < 128 && is_hex(rune(units[i])) {
		c := u8(units[i])
		d := c <= '9' ? c - '0' : (c | 0x20) - 'a' + 10
		v = v * 16 + f64(d)
		i += 1
	}
	if i == start {
		return math.nan_f64()
	}
	return sign * v
}

@(private = "file")
unquote_double :: proc(body: string) -> (string, ^Failure) {
	if strings.index_byte(body, '\\') == -1 {
		return fold(body), nil
	}
	// .replace(/\\\n[ \t]*/g, '')
	joined := strings.builder_make(0, len(body))
	for i := 0; i < len(body); i += 1 {
		if body[i] == '\\' && i + 1 < len(body) && body[i + 1] == '\n' {
			i += 2
			for i < len(body) && (body[i] == ' ' || body[i] == '\t') {
				i += 1
			}
			i -= 1
			continue
		}
		strings.write_byte(&joined, body[i])
	}
	// The upstream reads JavaScript text unit by unit, and `😀` makes one
	// character of two escapes: the port works on the UTF-16 units too.
	s := utf16_units(fold(strings.to_string(joined)))
	out := make([dynamic]u16, 0, len(s))
	for i := 0; i < len(s); i += 1 {
		ch := s[i]
		if ch != '\\' {
			append(&out, ch)
			continue
		}
		i += 1
		if i >= len(s) {
			return "", fail("YAML: unknown escape sequence")
		}
		e := s[i]
		if e == 'x' || e == 'u' || e == 'U' {
			n := e == 'x' ? 2 : e == 'u' ? 4 : 8
			hex := s[min(i + 1, len(s)):min(i + 1 + n, len(s))]
			v := parse_hex_units(hex)
			// String.fromCodePoint throws a RangeError for what is not a code point.
			if math.is_nan(v) || v < 0 || v > 0x10ffff {
				return "", fail(strings.concatenate({"Invalid code point ", js_number(v)}))
			}
			c := u32(v)
			if c > 0xffff {
				c -= 0x10000
				append(&out, u16(0xd800 + (c >> 10)), u16(0xdc00 + (c & 0x3ff)))
			} else {
				append(&out, u16(c))
			}
			i += n
		} else if c, ok := escape(e); ok {
			append(&out, c)
		} else {
			return "", fail("YAML: unknown escape sequence")
		}
	}
	return utf16_text(out[:]), nil
}

@(private = "file")
skip :: proc(s: string, pos: int, commas: bool) -> int {
	pos := pos
	for pos < len(s) {
		c := s[pos]
		if c == ' ' || c == '\n' || c == '\t' || c == '\r' || (commas && c == ',') {
			pos += 1
		} else if c == '#' && (pos == 0 || is_space(rune_before(s, pos))) {
			nl := index_from(s, "\n", pos)
			pos = nl == -1 ? len(s) : nl
		} else {
			break
		}
	}
	return pos
}

// Entries of a flow collection are separated by exactly one comma, as js-yaml requires.
@(private = "file")
entry_start :: proc(ch: u8, separated: bool) -> ^Failure {
	if !separated {
		return fail("YAML: missed comma between flow collection entries")
	}
	if ch == ',' {
		return fail("YAML: expected the node content, but found ','")
	}
	return nil
}

@(private = "file")
char_at :: #force_inline proc "contextless" (s: string, i: int) -> u8 {
	return i < len(s) ? s[i] : 0
}

// Parses a flow value starting at s[pos]; returns the value and the index after it.
@(private = "file")
flow :: proc(s: string, start: int, stops: string, depth := 0) -> (value: Yaml_Value, end: int, err: ^Failure) {
	if depth > MAX_DEPTH {
		return nil, 0, fail("YAML: nesting is too deep")
	}
	pos := skip(s, start, false)
	ch := char_at(s, pos)
	if pos < len(s) && ch == '{' {
		out := yaml_object_make()
		pos += 1
		separated := true
		for {
			pos = skip(s, pos, false)
			if pos >= len(s) {
				return nil, 0, fail("YAML: unexpected end of the stream within a flow collection", true)
			}
			if s[pos] == '}' {
				return out, pos + 1, nil
			}
			entry_start(s[pos], separated) or_return
			key: Yaml_Value
			key, pos = flow(s, pos, ":,}", depth + 1) or_return
			pos = skip(s, pos, false)
			item: Yaml_Value = Yaml_Null{}
			if char_at(s, pos) == ':' && pos < len(s) {
				item, pos = flow(s, pos + 1, ",}", depth + 1) or_return
			}
			if !yaml_coercible(key) {
				return nil, 0, fail(TO_PRIMITIVE_ERROR)
			}
			assign(out, yaml_string(key), item)
			pos = skip(s, pos, false)
			separated = pos < len(s) && s[pos] == ','
			if separated {
				pos += 1
			}
		}
	}
	if pos < len(s) && ch == '[' {
		out := make([dynamic]Yaml_Value)
		pos += 1
		separated := true
		for {
			pos = skip(s, pos, false)
			if pos >= len(s) {
				return nil, 0, fail("YAML: unexpected end of the stream within a flow collection", true)
			}
			if s[pos] == ']' {
				return Yaml_Array(out[:]), pos + 1, nil
			}
			entry_start(s[pos], separated) or_return
			item: Yaml_Value
			item, pos = flow(s, pos, ",]", depth + 1) or_return
			append(&out, item)
			pos = skip(s, pos, false)
			separated = pos < len(s) && s[pos] == ','
			if separated {
				pos += 1
			}
		}
	}
	if pos < len(s) && ch == '"' {
		end = pos + 1
		for end < len(s) && s[end] != '"' {
			end += s[end] == '\\' ? 2 : 1
		}
		if end >= len(s) {
			return nil, 0, fail("YAML: unexpected end of the stream within a double quoted scalar", true)
		}
		text := unquote_double(s[pos + 1:end]) or_return
		return text, end + 1, nil
	}
	if pos < len(s) && ch == '\'' {
		end = pos + 1
		for end < len(s) {
			if s[end] == '\'' {
				if char_at(s, end + 1) != '\'' || end + 1 >= len(s) {
					break
				}
				end += 1
			}
			end += 1
		}
		if end >= len(s) {
			return nil, 0, fail("YAML: unexpected end of the stream within a single quoted scalar", true)
		}
		text, _ := strings.replace_all(fold(s[pos + 1:end]), "''", "'")
		return text, end + 1, nil
	}
	end = pos
	for end < len(s) {
		c := s[end]
		// /[\s,[\]{}]/.test(s[end + 1])
		if strings.index_byte(stops, c) != -1 {
			if c != ':' || end + 1 >= len(s) {
				break
			}
			next := rune_at(s, end + 1)
			if is_space(next) || next == ',' || next == '[' || next == ']' || next == '{' || next == '}' {
				break
			}
		}
		if c == '#' && end > pos && is_space(rune_before(s, end)) {
			nl := index_from(s, "\n", end)
			return scalar(fold(js_trim(s[pos:end]))), nl == -1 ? len(s) : nl, nil
		}
		end += 1
	}
	return scalar(fold(js_trim(s[pos:end]))), end, nil
}

@(private = "file")
strip_comment :: proc(s: string) -> string {
	quote: u8 = 0
	for i := 0; i < len(s); i += 1 {
		c := s[i]
		if quote != 0 {
			if c == '\\' && quote == '"' {
				i += 1
			} else if c == quote {
				quote = 0
			}
		} else if c == '"' || c == '\'' {
			quote = c
		} else if c == '#' && (i == 0 || s[i - 1] == ' ' || s[i - 1] == '\t') {
			return s[:i]
		}
	}
	return s
}

// Splits `key: rest` at the start of a line. Returns the raw key and the offset where the value starts.
@(private = "file")
split_key :: proc(line: string) -> (key: string, length: int, ok: bool) {
	blank :: proc(s: string, i: int) -> bool {
		if i < 0 || i >= len(s) {
			return false
		}
		c := s[i]
		return c == ' ' || c == '\t' || c == '\n' || c == '\r'
	}
	if len(line) == 0 {
		return "", 0, false
	}
	first := line[0]
	end, colon: int
	if first == '"' || first == '\'' {
		i := 1
		for {
			if i >= len(line) {
				return "", 0, false
			}
			c := line[i]
			if first == '"' && c == '\\' {
				i += 2
			} else if c == first {
				if first == '"' || char_at(line, i + 1) != '\'' || i + 1 >= len(line) {
					break
				}
				i += 2
			} else {
				i += 1
			}
		}
		end = i + 1
		colon = end
		for blank(line, colon) {
			colon += 1
		}
		if char_at(line, colon) != ':' || colon >= len(line) {
			return "", 0, false
		}
	} else {
		// RE_KEY_START = /[\s#:,[\]{}&*!|>'"%@`]/
		if is_space(rune_at(line, 0)) || strings.index_byte("#:,[]{}&*!|>'\"%@`", first) != -1 {
			return "", 0, false
		}
		if first == '-' && (len(line) < 2 || blank(line, 1) || line[1] == ':' || line[1] == '#') {
			return "", 0, false
		}
		colon = 1
		for colon < len(line) && line[colon] != ':' && line[colon] != '#' {
			colon += 1
		}
		if colon >= len(line) || line[colon] != ':' {
			return "", 0, false
		}
		end = colon
		for blank(line, end - 1) {
			end -= 1
		}
	}
	length = colon + 1
	if length < len(line) && !blank(line, length) {
		return "", 0, false
	}
	for blank(line, length) {
		length += 1
	}
	return line[:end], length, true
}

@(private = "file")
block_scalar :: proc(r: ^Reader, header: string, parent_indent: int) -> string {
	folded := header[0] == '>'
	chomp: u8 = strings.index_byte(header, '-') != -1 ? '-' : strings.index_byte(header, '+') != -1 ? '+' : 0
	// /[1-9]/.exec(header)
	indent := -1
	for c in transmute([]u8)header {
		if c >= '1' && c <= '9' {
			indent = parent_indent + int(c - '0')
			break
		}
	}
	out := make([dynamic]string)
	for r.i < len(r.lines) {
		line := r.lines[r.i]
		if js_trim(line) == "" {
			append(&out, "")
			r.i += 1
			continue
		}
		k := lead_units(line)
		if indent == -1 {
			if k <= parent_indent {
				break
			}
			indent = k
		}
		if k < indent {
			break
		}
		append(&out, line[utf16_offset(line, indent):])
		r.i += 1
	}
	trailing := 0
	for len(out) > 0 && out[len(out) - 1] == "" {
		pop(&out)
		trailing += 1
	}
	b := strings.builder_make()
	if folded {
		for cur, i in out {
			if i > 0 {
				prev := out[i - 1]
				if cur == "" {
					strings.write_byte(&b, '\n')
				} else if prev != "" {
					// /^[ \t]/
					indented := prev[0] == ' ' || prev[0] == '\t' || cur[0] == ' ' || cur[0] == '\t'
					strings.write_byte(&b, indented ? '\n' : ' ')
				}
			}
			strings.write_string(&b, cur)
		}
	} else {
		for cur, i in out {
			if i > 0 {
				strings.write_byte(&b, '\n')
			}
			strings.write_string(&b, cur)
		}
	}
	if len(out) == 0 {
		return chomp == '+' ? strings.repeat("\n", trailing) : ""
	}
	if chomp == '-' {
		return strings.to_string(b)
	}
	if chomp == '+' {
		for _ in 0 ..< trailing + 1 {
			strings.write_byte(&b, '\n')
		}
		return strings.to_string(b)
	}
	strings.write_byte(&b, '\n')
	return strings.to_string(b)
}

// /^[|>][-+0-9]*\s*(?:#.*)?$/
@(private = "file")
is_block_header :: proc(rest: string) -> bool {
	i := 1
	for i < len(rest) && (rest[i] == '-' || rest[i] == '+' || is_digit(rune(rest[i]))) {
		i += 1
	}
	for i < len(rest) {
		r := rune_at(rest, i)
		if !is_space(r) {
			break
		}
		i += width_at(rest, i)
	}
	if i == len(rest) {
		return true
	}
	if rest[i] != '#' {
		return false
	}
	for r in rest[i:] {
		if is_line_end(r) {
			return false
		}
	}
	return true
}

@(private = "file")
inline_value :: proc(r: ^Reader, rest: string, indent: int) -> (Yaml_Value, ^Failure) {
	first := char_at(rest, 0)
	if len(rest) > 0 && (first == '|' || first == '>') {
		if is_block_header(rest) {
			return block_scalar(r, rest, indent), nil
		}
	}
	if len(rest) > 0 && (first == '{' || first == '[' || first == '"' || first == '\'') {
		// The value may continue on later lines. Read them in growing batches until it closes.
		start := r.i
		text := rest
		taken := 0
		batch := 1
		for {
			value, end, err := flow(text, 0, "")
			if err == nil {
				used := 0
				for k := strings.index_byte(text, '\n'); k != -1 && k < end; k = index_from(text, "\n", k + 1) {
					used += 1
				}
				line_end := index_from(text, "\n", end)
				if js_trim(strip_comment(text[end:line_end == -1 ? len(text) : line_end])) != "" {
					return nil, fail("YAML: unexpected content after a value")
				}
				r.i = start + used
				return value, nil
			}
			if !err.incomplete {
				return nil, err
			}
			if start + taken >= len(r.lines) {
				return nil, fail(err.message)
			}
			more := r.lines[start + taken:min(start + taken + batch, len(r.lines))]
			text = strings.concatenate({text, "\n", strings.join(more, "\n")})
			taken += len(more)
			batch *= 2
		}
	}
	b := strings.builder_make()
	strings.write_string(&b, js_trim(strip_comment(rest)))
	for r.i < len(r.lines) {
		line := r.lines[r.i]
		if js_trim(line) == "" {
			j := r.i
			for j < len(r.lines) && js_trim(r.lines[j]) == "" {
				j += 1
			}
			if j >= len(r.lines) || lead_units(r.lines[j]) <= indent {
				break
			}
			for _ in r.i ..< j {
				strings.write_byte(&b, '\n')
			}
			r.i = j
			continue
		}
		if lead_units(line) <= indent {
			break
		}
		more := js_trim(strip_comment(line))
		text := strings.to_string(b)
		if !strings.has_suffix(text, "\n") {
			strings.write_byte(&b, ' ')
		}
		strings.write_string(&b, more)
		r.i += 1
	}
	return scalar(strings.to_string(b)), nil
}

@(private = "file")
is_sequence_line :: proc(line: string) -> bool {
	return line == "-" || strings.has_prefix(line, "- ")
}

@(private = "file")
block :: proc(r: ^Reader, min_indent: int, depth := 0) -> (result: Yaml_Value, err: ^Failure) {
	if depth > MAX_DEPTH {
		return nil, fail("YAML: nesting is too deep")
	}
	skip_blank_lines(r)
	if r.i >= len(r.lines) {
		return Yaml_Null{}, nil
	}
	indent := reader_indent(r) or_return
	if indent < min_indent {
		return Yaml_Null{}, nil
	}
	line := r.lines[r.i][indent:]

	if is_sequence_line(line) {
		out := make([dynamic]Yaml_Value)
		for r.i < len(r.lines) {
			skip_blank_lines(r)
			if r.i >= len(r.lines) {
				break
			}
			if (reader_indent(r) or_return) != indent {
				break
			}
			cur := r.lines[r.i][indent:]
			if !is_sequence_line(cur) {
				break
			}
			rest := cur[1:]
			pad := lead_units(rest) + 1
			body := js_trim(strip_comment(rest))
			if body == "" {
				r.i += 1
				append(&out, block(r, indent + 1, depth + 1) or_return)
			} else if _, _, is_key := split_key(body); is_key {
				r.lines[r.i] = strings.concatenate({strings.repeat(" ", indent + pad), js_trim_start(rest)})
				append(&out, block(r, indent + pad, depth + 1) or_return)
			} else {
				r.i += 1
				append(&out, inline_value(r, js_trim(rest), indent) or_return)
			}
		}
		return Yaml_Array(out[:]), nil
	}

	if _, _, is_key := split_key(line); !is_key {
		r.i += 1
		return inline_value(r, js_trim(line), indent - 1)
	}

	out := yaml_object_make()
	for r.i < len(r.lines) {
		skip_blank_lines(r)
		if r.i >= len(r.lines) {
			break
		}
		k := reader_indent(r) or_return
		if k < indent {
			break
		}
		if k > indent {
			return nil, fail("YAML: bad indentation of a mapping entry")
		}
		cur := r.lines[r.i][indent:]
		raw_key, length, is_key := split_key(cur)
		if !is_key {
			return nil, fail("YAML: can not read a block mapping entry")
		}
		key_value, _ := flow(raw_key, 0, "") or_return
		if !yaml_coercible(key_value) {
			return nil, fail(TO_PRIMITIVE_ERROR)
		}
		key := yaml_string(key_value)
		rest := cur[length:]
		r.i += 1
		if js_trim(strip_comment(rest)) == "" {
			skip_blank_lines(r)
			if r.i < len(r.lines) {
				next := reader_indent(r) or_return
				next_line := r.lines[r.i][next:]
				seq := is_sequence_line(next_line)
				if next > indent || (seq && next == indent) {
					assign(out, key, block(r, seq ? indent : indent + 1, depth + 1) or_return)
				} else {
					assign(out, key, Yaml_Null{})
				}
			} else {
				assign(out, key, Yaml_Null{})
			}
		} else {
			assign(out, key, inline_value(r, js_trim(rest), indent) or_return)
		}
	}
	return out, nil
}

// A thrown `Error` is a `Plain` error with its message.
parse_yaml :: proc(src: string) -> (Yaml_Value, ^Error) {
	value, failure := parse_yaml_value(src)
	if failure != nil {
		return nil, new_error(failure.message, .Plain)
	}
	return value, nil
}

@(private = "file")
parse_yaml_value :: proc(src: string) -> (result: Yaml_Value, err: ^Failure) {
	trimmed := js_trim(src)
	if len(trimmed) > 0 && (trimmed[0] == '{' || trimmed[0] == '[') {
		value, end := flow(trimmed, 0, "") or_return
		if skip(trimmed, end, false) == len(trimmed) {
			return value, nil
		}
	}
	r := reader_make(src)
	value := block(&r, 0) or_return
	skip_blank_lines(&r)
	if r.i < len(r.lines) && js_trim(r.lines[r.i]) != "..." {
		return nil, fail("YAML: end of the stream or a document separator is expected")
	}
	return value, nil
}
