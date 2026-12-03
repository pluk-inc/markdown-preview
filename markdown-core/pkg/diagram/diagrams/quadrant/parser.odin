// Port of src/diagrams/quadrant/parser.ts.
package diagram_quadrant

import "core:strings"
import shared "../../shared"

@(private = "file")
Flags :: bit_set[T]

@(private = "file")
WORD :: Flags{.PUNCTUATION, .AMP, .NUM, .ALPHA, .COMMA, .PLUS, .EQUALS, .MULT, .DOT, .BRKT, .UNDERSCORE, .UNICODE_TEXT}
@(private = "file")
ID :: Flags{.ALPHA, .NUM, .MINUS, .COMMA, .COLON, .AMP, .BRKT, .MULT, .UNICODE_TEXT}
@(private = "file")
STYLE :: Flags{.ALPHA, .NUM, .COLON, .SPACE, .BRKT, .MINUS}
@(private = "file")
EOL :: Flags{.NEWLINE, .SEMI, .EOF}

// The upstream names the setters of the four quadrants (`QUADRANT_SETTERS`); the port passes
// the index of the quadrant to one setter.

@(private = "file")
TEXT_TOKENS :: "'STR', 'MD_STR', 'ALPHA', 'NUM', 'UNICODE_TEXT', 'PUNCTUATION'"

// The state of `parseQuadrant`, which the upstream keeps in its closures.
@(private = "file")
Parser :: struct {
	src:          string,
	using tokens: Tokens,
	i:            int,
}

// `types[i]`: past the end, the upstream reads `undefined`, which is in no set.
@(private = "file")
type_at :: proc(p: ^Parser, i: int) -> Maybe(T) {
	return i < len(p.types) ? p.types[i] : nil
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
		return shared.syntax_error("quadrantChart", p.src, at, "", true)
	}
	return shared.syntax_error("quadrantChart", p.src, at, strings.concatenate({"Expecting ", expected, ", got '", TOKEN_NAMES[t], "'"}))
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
is_text :: proc(t: T) -> bool {
	return t == .STR || t == .MD_STR || t in WORD
}

@(private = "file")
text :: proc(p: ^Parser) -> (Quadrant_Text, ^shared.Error) {
	first := p.types[p.i]
	if !is_text(first) {
		return {}, fail(p, TEXT_TOKENS)
	}
	b := strings.builder_make()
	strings.write_string(&b, p.texts[p.i])
	p.i += 1
	for in_set(p, WORD) || is_type(p, .SPACE) || is_type(p, .MINUS) {
		strings.write_string(&b, p.texts[p.i])
		p.i += 1
	}
	return {text = strings.to_string(b), markdown = first == .MD_STR}, nil
}

@(private = "file")
styles :: proc(p: ^Parser) -> ([]string, ^shared.Error) {
	out := make([dynamic]string)
	for {
		if !in_set(p, STYLE) {
			return nil, fail(p, "'ALPHA', 'NUM', 'COLON', 'SPACE', 'BRKT', 'MINUS'")
		}
		b := strings.builder_make()
		strings.write_string(&b, p.texts[p.i])
		p.i += 1
		for in_set(p, STYLE) {
			strings.write_string(&b, p.texts[p.i])
			p.i += 1
		}
		append(&out, shared.js_trim(strings.to_string(b)))
		if !is_type(p, .COMMA) {
			return out[:], nil
		}
		p.i += 1
	}
}

parse_quadrant :: proc(src: string, db: ^Quadrant_Db) -> ^shared.Error {
	p := Parser {
		src    = src,
		tokens = tokenize(src),
	}

	for in_set(&p, EOL) || is_type(&p, .SPACE) {
		p.i += 1
	}
	expect(&p, .QUADRANT) or_return

	for !is_type(&p, .END) {
		for is_type(&p, .SPACE) {
			p.i += 1
		}
		t := p.types[p.i]
		#partial switch t {
		case .CLASSDEF:
			p.i += 1
			expect(&p, .SPACE) or_return
			if !in_set(&p, ID) {
				return fail(&p, "'ALPHA', 'NUM', 'UNICODE_TEXT'")
			}
			b := strings.builder_make()
			strings.write_string(&b, p.texts[p.i])
			p.i += 1
			for in_set(&p, ID) {
				strings.write_string(&b, p.texts[p.i])
				p.i += 1
			}
			id := strings.to_string(b)
			expect(&p, .SPACE) or_return
			list := styles(&p) or_return
			add_class(db, id, list) or_return
		case .X_AXIS, .Y_AXIS:
			p.i += 1
			from := text(&p) or_return
			to: Maybe(Quadrant_Text)
			if is_type(&p, .DELIMITER) {
				p.i += 1
				if next, ok := type_at(&p, p.i).?; ok && is_text(next) {
					to = text(&p) or_return
				} else {
					from.text = strings.concatenate({from.text, " ⟶ "})
				}
			}
			if t == .X_AXIS {
				set_x_axis_left_text(db, from)
				if label, ok := to.?; ok {
					set_x_axis_right_text(db, label)
				}
			} else {
				set_y_axis_bottom_text(db, from)
				if label, ok := to.?; ok {
					set_y_axis_top_text(db, label)
				}
			}
		case .QUADRANT_1, .QUADRANT_2, .QUADRANT_3, .QUADRANT_4:
			p.i += 1
			label := text(&p) or_return
			set_quadrant_text(db, int(t) - int(T.QUADRANT_1), label)
		case .title:
			p.i += 1
			value := expect(&p, .title_value) or_return
			set_diagram_title(db, shared.js_trim(value))
		case .acc_title:
			p.i += 1
			value := expect(&p, .acc_title_value) or_return
			set_acc_title(db, shared.js_trim(value))
		case .acc_descr:
			p.i += 1
			value := expect(&p, .acc_descr_value) or_return
			set_acc_description(db, shared.js_trim(value))
		case .acc_descr_multiline_value:
			set_acc_description(db, shared.js_trim(p.texts[p.i]))
			p.i += 1
		case:
			if is_text(t) {
				label := text(&p) or_return
				class_name := ""
				if is_type(&p, .class_name) {
					class_name = p.texts[p.i]
					p.i += 1
				}
				expect(&p, .point_start) or_return
				x := expect(&p, .point_x) or_return
				y := expect(&p, .point_y) or_return
				list: []string
				if in_set(&p, STYLE) {
					list = styles(&p) or_return
				}
				add_point(db, label, class_name, x, y, list) or_return
			}
		}
		if !in_set(&p, EOL) {
			return fail(&p, "'NEWLINE', 'SEMI', 'EOF'")
		}
		p.i += 1
	}
	return nil
}
