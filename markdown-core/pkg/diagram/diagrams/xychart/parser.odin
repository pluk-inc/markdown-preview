// Port of src/diagrams/xychart/parser.ts.
package diagram_xychart

import "core:strings"
import shared "../../shared"

@(private = "file")
Flags :: bit_set[T]

@(private = "file")
WORD :: Flags{.AMP, .NUM, .ALPHA, .PLUS, .EQUALS, .MULT, .DOT, .BRKT, .MINUS, .UNDERSCORE}
@(private = "file")
EOL :: Flags{.NEWLINE, .SEMI, .EOF}

// The state of `parseXyChart`, which the upstream keeps in its closures.
@(private = "file")
Parser :: struct {
	src:          string,
	using tokens: Tokens,
	i:            int,
}

// `types[i]`: past the end, the upstream reads `undefined`, which is in no set.
@(private = "file")
type_at :: proc(p: ^Parser, i: int) -> Maybe(T) {
	return i >= 0 && i < len(p.types) ? p.types[i] : nil
}

@(private = "file")
in_set :: proc(p: ^Parser, set: Flags) -> bool {
	t, ok := type_at(p, p.i).?
	return ok && t in set
}

@(private = "file")
is_type :: proc(p: ^Parser, type: T) -> bool {
	t, ok := type_at(p, p.i).?
	return ok && t == type
}

@(private = "file")
fail :: proc(p: ^Parser, expected: string) -> ^shared.Error {
	t := p.types[p.i]
	at := shared.utf16_index(p.src, p.starts[p.i])
	if t == .ERROR {
		return shared.syntax_error("xychart", p.src, at, "", true)
	}
	return shared.syntax_error("xychart", p.src, at, strings.concatenate({"Expecting ", expected, ", got '", TOKEN_NAMES[t], "'"}))
}

@(private = "file")
expect :: proc(p: ^Parser, type: T) -> (string, ^shared.Error) {
	if !is_type(p, type) {
		return "", fail(p, strings.concatenate({"'", TOKEN_NAMES[type], "'"}))
	}
	p.i += 1
	return p.texts[p.i - 1], nil
}

@(private = "file")
is_text :: proc(t: Maybe(T)) -> bool {
	type, ok := t.?
	return ok && (type == .STR || type in WORD)
}

@(private = "file")
text :: proc(p: ^Parser) -> (Xy_Text, ^shared.Error) {
	if !is_text(type_at(p, p.i)) {
		return {}, fail(p, "'STR', 'ALPHA', 'NUM'")
	}
	s := p.texts[p.i]
	p.i += 1
	if p.types[p.i - 1] != .STR && in_set(p, WORD) {
		b := strings.builder_make()
		strings.write_string(&b, s)
		for in_set(p, WORD) {
			strings.write_string(&b, p.texts[p.i])
			p.i += 1
		}
		s = strings.to_string(b)
	}
	return {text = s}, nil
}

@(private = "file")
range :: proc(p: ^Parser) -> (min: f64, max: f64, err: ^shared.Error) {
	low := expect(p, .NUMBER_WITH_DECIMAL) or_return
	min = shared.js_string_to_number(low)
	expect(p, .ARROW_DELIMITER) or_return
	high := expect(p, .NUMBER_WITH_DECIMAL) or_return
	return min, shared.js_string_to_number(high), nil
}

@(private = "file")
points :: proc(p: ^Parser) -> (result: []Data_Point, err: ^shared.Error) {
	out := make([dynamic]Data_Point)
	expect(p, .SQUARE_BRACES_START) or_return
	for {
		number := expect(p, .NUMBER_WITH_DECIMAL) or_return
		value := shared.js_string_to_number(number)
		label := ""
		if is_type(p, .STR) {
			label = p.texts[p.i]
			p.i += 1
		}
		append(&out, Data_Point{value = value, label = label})
		if !is_type(p, .COMMA) {
			break
		}
		p.i += 1
	}
	expect(p, .SQUARE_BRACES_END) or_return
	return out[:], nil
}

parse_xy_chart :: proc(src: string, db: ^Xy_Chart_Db) -> ^shared.Error {
	p := Parser {
		src    = src,
		tokens = tokenize(src),
	}

	for {
		if in_set(&p, EOL) {
			p.i += 1
		} else if !is_type(&p, .XYCHART) {
			break
		} else {
			p.i += 1
			if is_type(&p, .CHART_ORIENTATION) {
				set_orientation(db, p.texts[p.i])
				p.i += 1
			}
		}
	}

	for !is_type(&p, .END) {
		t := p.types[p.i]
		p.i += 1
		#partial switch t {
		case .title:
			title := text(&p) or_return
			set_diagram_title(db, shared.js_trim(title.text))
		case .X_AXIS, .Y_AXIS:
			title: Maybe(Xy_Text)
			if is_text(type_at(&p, p.i)) {
				title = text(&p) or_return
			}
			if t == .X_AXIS && is_type(&p, .SQUARE_BRACES_START) {
				categories := make([dynamic]Xy_Text)
				for {
					p.i += 1
					category := text(&p) or_return
					append(&categories, category)
					if !is_type(&p, .COMMA) {
						break
					}
				}
				expect(&p, .SQUARE_BRACES_END) or_return
				set_x_axis_band(db, categories[:])
			} else if is_type(&p, .NUMBER_WITH_DECIMAL) || title == nil {
				min, max := range(&p) or_return
				if t == .X_AXIS {
					set_x_axis_range_data(db, min, max)
				} else {
					set_y_axis_range_data(db, min, max)
				}
			}
			if t == .X_AXIS {
				set_x_axis_title(db, title.? or_else {})
			} else {
				set_y_axis_title(db, title.? or_else {})
			}
		case .LINE, .BAR:
			title: Xy_Text
			if !is_type(&p, .SQUARE_BRACES_START) {
				title = text(&p) or_return
			}
			data := points(&p) or_return
			if t == .LINE {
				set_line_data(db, title, data)
			} else {
				set_bar_data(db, title, data)
			}
		case .acc_title:
			value := expect(&p, .acc_title_value) or_return
			set_acc_title(db, shared.js_trim(value))
		case .acc_descr:
			value := expect(&p, .acc_descr_value) or_return
			set_acc_description(db, shared.js_trim(value))
		case .acc_descr_multiline_value:
			set_acc_description(db, shared.js_trim(p.texts[p.i - 1]))
		case:
			p.i -= 1
			return fail(&p, "'title', 'X_AXIS', 'Y_AXIS', 'LINE', 'BAR', 'acc_title', 'acc_descr', 'acc_descr_multiline_value'")
		}
		for in_set(&p, EOL) {
			p.i += 1
		}
	}
	return nil
}
