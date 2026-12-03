// Port of src/diagrams/usecase/json.ts.
package diagram_usecase

import "core:strings"
import shared "../../shared"

Ordered_Json :: struct {
	value:          ^shared.Yaml_Object,
	property_order: ^Json_Order,
}

// The order of the keys of a JSON value: a tree of its objects and of its arrays that are not
// empty. The upstream keeps a `Map` from the JSON Pointer of each object to its keys. A pointer
// is as long as its value is deep, and the port copies a string where JavaScript links two
// halves: with the `Map`, a deep body of some kilobytes took more than a gigabyte. The tree
// holds the same keys, and its memory follows the size of the body.
Json_Order :: struct {
	object:  bool,
	// The place of an object among the objects, in the order of the upstream's `Map`.
	seq:     int,
	// Object: its keys in the order they were written.
	keys:    [dynamic]string,
	// Object: each key that was read, with the tree of its last value, or nil for a value
	// that has none.
	members: map[string]^Json_Order,
	// Array: the items that have a tree, by rising index.
	items:   [dynamic]Json_Order_Item,
}

Json_Order_Item :: struct {
	index: int,
	order: ^Json_Order,
}

// The upstream throws a `WalkError` with the offset of the first character that is not valid
// JSON; the port returns the offset (a byte offset of the text), or -1 for none.

@(private = "file")
Frame :: struct {
	order: ^Json_Order,
	key:   string,
	index: int,
}

// Puts the tree of a new object or array in its place: in the frame that is open, or at the root.
@(private = "file")
attach :: proc(stack: ^[dynamic]Frame, root: ^^Json_Order, order: ^Json_Order) {
	if len(stack) == 0 {
		root^ = order
		return
	}
	frame := &stack[len(stack) - 1]
	if frame.order.object {
		frame.order.members[frame.key] = order
	} else {
		append(&frame.order.items, Json_Order_Item{frame.index, order})
	}
}

@(private = "file")
State :: enum u8 {
	Value,
	Key,
	After,
}

@(private = "file")
Walk :: struct {
	text: string,
	at:   int,
}

@(private = "file")
skip :: proc(w: ^Walk) {
	for w.at < len(w.text) {
		c := w.text[w.at]
		if c != 32 && c != 9 && c != 10 && c != 13 {
			return
		}
		w.at += 1
	}
}

// Reads the string that opens at `w.at`; the key it decodes when `decode` is set. The
// failure is the offset of the first character that is not valid, or -1.
@(private = "file")
read_string :: proc(w: ^Walk, decode: bool) -> (value: string, failure: int) {
	open := w.at
	w.at += 1
	for w.at < len(w.text) {
		start := w.at
		ch := w.text[w.at]
		w.at += 1
		if ch == '"' {
			if decode {
				value = decode_string(w.text[open + 1:w.at - 1])
			}
			return value, -1
		}
		if ch < 0x20 {
			return "", start
		}
		if ch != '\\' {
			continue
		}
		escape_at := w.at
		if w.at >= len(w.text) {
			// `text[at++]` is undefined past the end: no escape matches it.
			return "", escape_at
		}
		escape := w.text[w.at]
		w.at += 1
		switch escape {
		case '"', '\\', '/', 'b', 'f', 'n', 'r', 't':
		case 'u':
			// /^[\dA-Fa-f]{4}$/
			for k in 0 ..< 4 {
				c := w.at + k < len(w.text) ? w.text[w.at + k] : 0
				if !((c >= '0' && c <= '9') || (c >= 'A' && c <= 'F') || (c >= 'a' && c <= 'f')) {
					return "", w.at
				}
			}
			w.at += 4
		case:
			return "", escape_at
		}
	}
	return "", w.at
}

// The value of the body of a valid JSON string: escapes can make the two halves of a pair, or
// one half alone, so it is built from UTF-16 units.
@(private = "file")
decode_string :: proc(body: string) -> string {
	if strings.index_byte(body, '\\') < 0 {
		return body
	}
	units := make([dynamic]u16, 0, len(body))
	for i := 0; i < len(body); {
		c := body[i]
		if c != '\\' {
			r, w := shared.decode_at(body, i)
			if r > 0xffff {
				v := u32(r) - 0x10000
				append(&units, u16(0xd800 + (v >> 10)), u16(0xdc00 + (v & 0x3ff)))
			} else {
				append(&units, u16(r))
			}
			i += w
			continue
		}
		e := body[i + 1]
		i += 2
		switch e {
		case 'b':
			append(&units, 0x08)
		case 'f':
			append(&units, 0x0c)
		case 'n':
			append(&units, '\n')
		case 'r':
			append(&units, '\r')
		case 't':
			append(&units, '\t')
		case 'u':
			v: u16
			for k in 0 ..< 4 {
				h := body[i + k]
				v = v * 16 + u16(h <= '9' ? h - '0' : (h | 0x20) - 'a' + 10)
			}
			append(&units, v)
			i += 4
		case:
			append(&units, u16(e))
		}
	}
	return shared.utf16_text(units[:])
}

@(private = "file")
literal :: proc(w: ^Walk, word: string) -> int {
	for k in 0 ..< len(word) {
		if w.at + k >= len(w.text) || w.text[w.at + k] != word[k] {
			return w.at + k
		}
	}
	w.at += len(word)
	return -1
}

@(private = "file")
number :: proc(w: ^Walk) -> int {
	if w.at < len(w.text) && w.text[w.at] == '-' {
		w.at += 1
	}
	if w.at < len(w.text) && w.text[w.at] == '0' {
		w.at += 1
	} else if shared.digit_at(w.text, w.at) {
		for shared.digit_at(w.text, w.at) {
			w.at += 1
		}
	} else {
		return w.at
	}
	if w.at < len(w.text) && w.text[w.at] == '.' {
		w.at += 1
		if !shared.digit_at(w.text, w.at) {
			return w.at
		}
		for shared.digit_at(w.text, w.at) {
			w.at += 1
		}
	}
	if w.at < len(w.text) && (w.text[w.at] | 32) == 'e' {
		w.at += 1
		if w.at < len(w.text) && (w.text[w.at] == '+' || w.text[w.at] == '-') {
			w.at += 1
		}
		if !shared.digit_at(w.text, w.at) {
			return w.at
		}
		for shared.digit_at(w.text, w.at) {
			w.at += 1
		}
	}
	return -1
}

// `key.replaceAll('~', '~0').replaceAll('/', '~1')`.
escape_pointer :: proc(key: string) -> string {
	if strings.index_any(key, "~/") < 0 {
		return key
	}
	b := strings.builder_make(0, len(key) + 4)
	for i in 0 ..< len(key) {
		switch key[i] {
		case '~':
			strings.write_string(&b, "~0")
		case '/':
			strings.write_string(&b, "~1")
		case:
			strings.write_byte(&b, key[i])
		}
	}
	return strings.to_string(b)
}

// Walks JSON text that JSON.parse has accepted, to recover the order its keys were written in,
// which JSON.parse loses for integer-like keys. On text JSON.parse rejected it finds where.
// Nesting is kept on a stack of its own, so depth is limited by memory and not by the call stack.
//
// The upstream gives each object a pointer, and deletes the pointers of the first value of a key
// that comes again. Here the tree of the first value leaves the tree of its object.
@(private = "file")
property_order :: proc(text: string) -> (order: ^Json_Order, failure: int) {
	stack := make([dynamic]Frame)
	w := Walk{text, 0}
	n := len(text)
	seq := 0
	state := State.Value

	skip(&w)
	for {
		if state == .Value {
			skip(&w)
			c := w.at < n ? int(text[w.at]) : -1
			state = .After
			if c == 123 {
				w.at += 1
				object := new(Json_Order)
				object.object = true
				object.seq = seq
				seq += 1
				attach(&stack, &order, object)
				skip(&w)
				if w.at < n && text[w.at] == 125 {
					w.at += 1
				} else {
					append(&stack, Frame{order = object})
					state = .Key
				}
			} else if c == 91 {
				w.at += 1
				skip(&w)
				if w.at < n && text[w.at] == 93 {
					w.at += 1
				} else {
					array := new(Json_Order)
					attach(&stack, &order, array)
					append(&stack, Frame{order = array})
					state = .Value
				}
			} else if c == 34 {
				if _, failed := read_string(&w, false); failed >= 0 {
					return nil, failed
				}
			} else if c == 116 {
				if failed := literal(&w, "true"); failed >= 0 {
					return nil, failed
				}
			} else if c == 102 {
				if failed := literal(&w, "false"); failed >= 0 {
					return nil, failed
				}
			} else if c == 110 {
				if failed := literal(&w, "null"); failed >= 0 {
					return nil, failed
				}
			} else if c == 45 || (c >= 48 && c <= 57) {
				if failed := number(&w); failed >= 0 {
					return nil, failed
				}
			} else {
				return nil, w.at
			}
		} else if state == .Key {
			frame := &stack[len(stack) - 1]
			if w.at >= n || text[w.at] != 34 {
				return nil, w.at
			}
			key, failed := read_string(&w, true)
			if failed >= 0 {
				return nil, failed
			}
			// A repeated key keeps its first place in the order and takes the nested order of its last value.
			if _, seen := frame.order.members[key]; !seen {
				append(&frame.order.keys, key)
			}
			frame.order.members[key] = nil
			frame.key = key
			skip(&w)
			if w.at >= n || text[w.at] != 58 {
				return nil, w.at
			}
			w.at += 1
			state = .Value
		} else {
			if len(stack) == 0 {
				break
			}
			frame := &stack[len(stack) - 1]
			if !frame.order.object {
				frame.index += 1
			}
			skip(&w)
			c := w.at < n ? int(text[w.at]) : -1
			if c == (frame.order.object ? 125 : 93) {
				w.at += 1
				pop(&stack)
			} else if c != 44 {
				return nil, w.at
			} else {
				w.at += 1
				skip(&w)
				state = frame.order.object ? .Key : .Value
			}
		}
	}
	skip(&w)
	if w.at != n {
		return nil, w.at
	}
	return order, -1
}

// `offset` and the line and column are in UTF-16 units, as the upstream counts them.
@(private = "file")
location_at :: proc(text: string, offset: f64, line: f64, column: f64) -> (f64, f64) {
	line, column := line, column
	units := shared.utf16_len(text)
	end := int(min(max(offset, 0), f64(units)))
	at := shared.utf16_offset(text, end)
	for i := 0; i < at; {
		c := text[i]
		if c == 13 {
			line += 1
			column = 1
		} else if c == 10 {
			if i == 0 || text[i - 1] != 13 {
				line += 1
				column = 1
			}
		} else {
			column += 1
		}
		// A character above U+FFFF is two units: the second one counts as a column too.
		w := shared.width_at(text, i)
		if w == 4 {
			column += 1
		}
		i += w
	}
	return line, column
}

// /\bword (\d+)\b/ at a match of `word` from `from`: the digits, or "" for no match there.
@(private = "file")
digits_after :: proc(message: string, at: int) -> (digits: string, end: int) {
	end = shared.digits_end(message, at)
	return message[at:end], end
}

@(private = "file")
parse_digits :: proc(digits: string) -> f64 {
	n: f64 = 0
	for c in transmute([]u8)digits {
		n = n * 10 + f64(c - '0')
	}
	return n
}

// Engines word JSON.parse errors differently: some give an offset, some a line and column.
@(private = "file")
location_from_message :: proc(message: string, text: string, line: f64, column: f64) -> (location: [2]f64, ok: bool) {
	// /\bposition (\d+)\b/
	for from := 0; true; {
		at := shared.index_from(message, "position ", from)
		if at < 0 {
			break
		}
		from = at + 1
		if at > 0 && shared.is_word(rune(message[at - 1])) {
			continue
		}
		digits, end := digits_after(message, at + len("position "))
		if digits == "" || (end < len(message) && shared.is_word(rune(message[end]))) {
			continue
		}
		l, c := location_at(text, parse_digits(digits), line, column)
		return {l, c}, true
	}
	// /\bline (\d+) column (\d+)\b/
	for from := 0; true; {
		at := shared.index_from(message, "line ", from)
		if at < 0 {
			break
		}
		from = at + 1
		if at > 0 && shared.is_word(rune(message[at - 1])) {
			continue
		}
		local_line, end := digits_after(message, at + len("line "))
		if local_line == "" || !strings.has_prefix(message[end:], " column ") {
			continue
		}
		local_column, after := digits_after(message, end + len(" column "))
		if local_column == "" || (after < len(message) && shared.is_word(rune(message[after]))) {
			continue
		}
		l := parse_digits(local_line)
		c := parse_digits(local_column)
		return {line + l - 1, l == 1 ? column + c - 1 : c}, true
	}
	// /unexpected end|end of json input/i
	lower := shared.ascii_lower(message)
	if strings.contains(lower, "unexpected end") || strings.contains(lower, "end of json input") {
		l, c := location_at(text, f64(shared.utf16_len(text)), line, column)
		return {l, c}, true
	}
	return {}, false
}

@(private = "file")
json_error :: proc(message: string, line: f64, column: f64) -> ^shared.Error {
	return shared.new_error(
		strings.concatenate({message, " (line ", shared.js_number(line), ", column ", shared.js_number(column), ")"}),
		.Syntax,
		{type = "usecase", line = int(line), column = int(column)},
	)
}

// Parses the body of a `json` node. `origin` gives the line and column the text starts at in the
// diagram: the port passes the diagram and the byte offset there, where the upstream passes a
// callback that reads the two.
parse_ordered_json :: proc(text: string, source: string, origin: int) -> (Ordered_Json, ^shared.Error) {
	message, valid := v8_json_parse_error(text)
	if !valid {
		// Reparse restored entity codes so error messages and positions match the source.
		shown := shared.written_codes(text)
		if shown != text {
			if again, ok := v8_json_parse_error(shown); !ok {
				message = again
			}
		}
		origin_line, origin_column := line_column(source, origin)
		line, column := f64(origin_line), f64(origin_column)
		location, found := location_from_message(message, shown, line, column)
		if !found {
			offset := 0
			if _, failure := property_order(shown); failure >= 0 {
				offset = shared.utf16_index(shown, failure)
			}
			l, c := location_at(shown, f64(offset), line, column)
			location = {l, c}
		}
		return {}, json_error(strings.concatenate({"Invalid JSON: ", message}), location[0], location[1])
	}
	parsed, _ := shared.json_parse(text)
	object, is_object := parsed.(^shared.Yaml_Object)
	if !is_object || object == nil {
		origin_line, origin_column := line_column(source, origin)
		return {}, json_error("JSON value must have an object root", f64(origin_line), f64(origin_column))
	}
	order, _ := property_order(text)
	return {value = object, property_order = order}, nil
}

// `JSON.parse`, as the engine that the oracle runs (V8) reports its failure: the message, or
// true for text that parses. The positions in it are UTF-16 units, and so are the line and the
// column of its suffix, which count "\r\n", "\r" and "\n" as one line break each.

@(private = "file")
V8_Token :: enum u8 {
	EOS,
	String,
	Number,
	Lbrace,
	Lbrack,
	True_Literal,
	False_Literal,
	Null_Literal,
	Whitespace,
	Colon,
	Comma,
	Rbrace,
	Rbrack,
	Illegal,
}

@(private = "file")
V8 :: struct {
	text:   string,
	cursor: int,
}

@(private = "file")
v8_token_at :: proc(p: ^V8, at: int) -> V8_Token {
	if at >= len(p.text) {
		return .EOS
	}
	switch p.text[at] {
	case '"':
		return .String
	case '-', '0' ..= '9':
		return .Number
	case '{':
		return .Lbrace
	case '[':
		return .Lbrack
	case 't':
		return .True_Literal
	case 'f':
		return .False_Literal
	case 'n':
		return .Null_Literal
	case ' ', '\t', '\r', '\n':
		return .Whitespace
	case ':':
		return .Colon
	case ',':
		return .Comma
	case '}':
		return .Rbrace
	case ']':
		return .Rbrack
	}
	return .Illegal
}

@(private = "file")
v8_skip :: proc(p: ^V8) -> V8_Token {
	for p.cursor < len(p.text) {
		c := p.text[p.cursor]
		if c != ' ' && c != '\t' && c != '\r' && c != '\n' {
			break
		}
		p.cursor += 1
	}
	return v8_token_at(p, p.cursor)
}

// `kJsonParse…` messages that name a position, with the line and the column of the cursor.
@(private = "file")
v8_at :: proc(p: ^V8, message: string) -> string {
	pos := shared.utf16_index(p.text, p.cursor)
	line := 1
	line_start := 0
	for i := 0; i < p.cursor; i += 1 {
		c := p.text[i]
		if c == '\r' && i < p.cursor - 1 && p.text[i + 1] == '\n' {
			i += 1
		}
		if c == '\r' || c == '\n' {
			line += 1
			line_start = i + 1
		}
	}
	column := 1 + pos - shared.utf16_index(p.text, line_start)
	return strings.concatenate(
		{message, " in JSON at position ", shared.js_int(pos), " (line ", shared.js_int(line), " column ", shared.js_int(column), ")"},
	)
}

// `ReportUnexpectedToken(token)` with no message of its own.
@(private = "file")
v8_unexpected :: proc(p: ^V8, token: V8_Token) -> string {
	#partial switch token {
	case .EOS:
		return "Unexpected end of JSON input"
	case .Number:
		return v8_at(p, "Unexpected number")
	case .String:
		return v8_at(p, "Unexpected string")
	}
	// The character is one UTF-16 unit: the first half of a character above U+FFFF.
	units := shared.utf16_units(p.text)
	pos := shared.utf16_index(p.text, p.cursor)
	length := len(units)
	MAX_CONTEXT :: 10
	token_text := shared.utf16_text(units[pos:pos + 1])
	if length < MAX_CONTEXT * 2 + 1 {
		return strings.concatenate({"Unexpected token '", token_text, "', \"", p.text, "\" is not valid JSON"})
	}
	if pos < MAX_CONTEXT {
		return strings.concatenate(
			{"Unexpected token '", token_text, "', \"", shared.utf16_text(units[:pos + MAX_CONTEXT]), "\"... is not valid JSON"},
		)
	}
	if pos < length - MAX_CONTEXT {
		return strings.concatenate(
			{
				"Unexpected token '",
				token_text,
				"', ...\"",
				shared.utf16_text(units[pos - MAX_CONTEXT:pos + MAX_CONTEXT]),
				"\"... is not valid JSON",
			},
		)
	}
	return strings.concatenate(
		{"Unexpected token '", token_text, "', ...\"", shared.utf16_text(units[pos - MAX_CONTEXT:]), "\" is not valid JSON"},
	)
}

// `ScanJsonString`, with the cursor on the opening quote: the message of its failure, or "".
@(private = "file")
v8_string :: proc(p: ^V8) -> string {
	p.cursor += 1
	for {
		if p.cursor >= len(p.text) {
			return v8_at(p, "Unterminated string")
		}
		c := p.text[p.cursor]
		if c == '"' {
			p.cursor += 1
			return ""
		}
		if c == '\\' {
			p.cursor += 1
			e := p.cursor < len(p.text) ? p.text[p.cursor] : 0
			switch e {
			case '"', '\\', '/', 'b', 'f', 'n', 'r', 't':
			case 'u':
				for _ in 0 ..< 4 {
					p.cursor += 1
					h := p.cursor < len(p.text) ? p.text[p.cursor] : 0
					if !((h >= '0' && h <= '9') || (h >= 'A' && h <= 'F') || (h >= 'a' && h <= 'f')) {
						return v8_at(p, "Bad Unicode escape")
					}
				}
			case:
				return v8_at(p, "Bad escaped character")
			}
			p.cursor += 1
			continue
		}
		if c < 0x20 {
			return v8_at(p, "Bad control character in string literal")
		}
		p.cursor += 1
	}
}

@(private = "file")
v8_digit :: proc(p: ^V8) -> bool {
	return p.cursor < len(p.text) && p.text[p.cursor] >= '0' && p.text[p.cursor] <= '9'
}

// `ParseJsonNumber`: the message of its failure, or "".
@(private = "file")
v8_number :: proc(p: ^V8) -> string {
	if p.text[p.cursor] == '-' {
		p.cursor += 1
	}
	if p.cursor < len(p.text) && p.text[p.cursor] == '0' {
		// Prefix zero is only allowed if it's the only digit before a decimal point or exponent.
		p.cursor += 1
		if v8_digit(p) {
			return v8_unexpected(p, .Number)
		}
	} else {
		if !v8_digit(p) {
			return v8_at(p, "No number after minus sign")
		}
		for v8_digit(p) {
			p.cursor += 1
		}
	}
	if p.cursor < len(p.text) && p.text[p.cursor] == '.' {
		p.cursor += 1
		if !v8_digit(p) {
			return v8_at(p, "Unterminated fractional number")
		}
		for v8_digit(p) {
			p.cursor += 1
		}
	}
	if p.cursor < len(p.text) && p.text[p.cursor] | 32 == 'e' {
		p.cursor += 1
		if p.cursor < len(p.text) && (p.text[p.cursor] == '-' || p.text[p.cursor] == '+') {
			p.cursor += 1
		}
		if !v8_digit(p) {
			return v8_at(p, "Exponent part is missing a number")
		}
		for v8_digit(p) {
			p.cursor += 1
		}
	}
	return ""
}

// `ScanLiteral`: the first character was compared before.
@(private = "file")
v8_literal :: proc(p: ^V8, word: string) -> string {
	p.cursor += 1
	for k in 1 ..< len(word) {
		if p.cursor >= len(p.text) {
			return v8_unexpected(p, .EOS)
		}
		if p.text[p.cursor] != word[k] {
			return v8_unexpected(p, v8_token_at(p, p.cursor))
		}
		p.cursor += 1
	}
	return ""
}

v8_json_parse_error :: proc(text: string) -> (message: string, valid: bool) {
	p := V8{text, 0}
	// The open containers: true for an object.
	stack := make([dynamic]bool, context.temp_allocator)
	for {
		failed := ""
		value: switch v8_skip(&p) {
		case .String:
			failed = v8_string(&p)
		case .Number:
			failed = v8_number(&p)
		case .Lbrace:
			p.cursor += 1
			if v8_skip(&p) == .Rbrace {
				p.cursor += 1
				break value
			}
			append(&stack, true)
			if v8_skip(&p) != .String {
				return v8_at(&p, "Expected property name or '}'"), false
			}
			if failed = v8_string(&p); failed != "" {
				return failed, false
			}
			if v8_skip(&p) != .Colon {
				return v8_at(&p, "Expected ':' after property name"), false
			}
			p.cursor += 1
			continue
		case .Lbrack:
			p.cursor += 1
			if v8_skip(&p) == .Rbrack {
				p.cursor += 1
				break value
			}
			append(&stack, false)
			continue
		case .True_Literal:
			failed = v8_literal(&p, "true")
		case .False_Literal:
			failed = v8_literal(&p, "false")
		case .Null_Literal:
			failed = v8_literal(&p, "null")
		case .EOS, .Colon, .Comma, .Rbrace, .Rbrack, .Illegal, .Whitespace:
			return v8_unexpected(&p, v8_token_at(&p, p.cursor)), false
		}
		if failed != "" {
			return failed, false
		}
		// Done producing a value, consume continuations.
		for {
			if len(stack) == 0 {
				if v8_skip(&p) != .EOS {
					return v8_at(&p, "Unexpected non-whitespace character after JSON"), false
				}
				return "", true
			}
			object := stack[len(stack) - 1]
			if v8_skip(&p) == .Comma {
				p.cursor += 1
				if object {
					if v8_skip(&p) != .String {
						return v8_at(&p, "Expected double-quoted property name"), false
					}
					if failed = v8_string(&p); failed != "" {
						return failed, false
					}
					if v8_skip(&p) != .Colon {
						return v8_at(&p, "Expected ':' after property name"), false
					}
					p.cursor += 1
				}
				break
			}
			if v8_skip(&p) != (object ? V8_Token.Rbrace : V8_Token.Rbrack) {
				return v8_at(&p, object ? "Expected ',' or '}' after property value" : "Expected ',' or ']' after array element"), false
			}
			p.cursor += 1
			pop(&stack)
		}
	}
}
