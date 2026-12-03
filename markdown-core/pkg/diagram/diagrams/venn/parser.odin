// Port of src/diagrams/venn/parser.ts.
package diagram_venn

import "core:strings"
import shared "../../shared"

@(private = "file")
STATEMENT :: "'EOF', 'NEWLINE', 'TITLE', 'SET', 'UNION', 'TEXT', 'INDENT_TEXT', 'STYLE'"
@(private = "file")
VALUE :: "'NUMERIC', 'IDENTIFIER', 'STRING', 'HEXCOLOR', 'RGBCOLOR', 'RGBACOLOR'"

// What the upstream's closures share: the lexer and the token it has read and not taken (-1 for
// none, the upstream's `type`).
@(private = "file")
Parser :: struct {
	src:   string,
	db:    ^Venn_Db,
	lexer: Venn_Lexer,
	type:  int,
}

@(private = "file")
peek :: proc(p: ^Parser) -> T {
	if p.type == -1 {
		p.type = int(lexer_next(&p.lexer))
	}
	return T(p.type)
}

@(private = "file")
fail :: proc(p: ^Parser, expected: string) -> ^shared.Error {
	kind := peek(p)
	at := shared.utf16_index(p.src, p.lexer.start)
	if kind == .ERROR {
		return shared.syntax_error("venn", p.src, at, "", true)
	}
	return shared.syntax_error("venn", p.src, at, strings.concatenate({"Expecting ", expected, ", got '", TOKEN_NAMES[T(p.type)], "'"}))
}

@(private = "file")
take :: proc(p: ^Parser) -> string {
	p.type = -1
	return p.lexer.text
}

@(private = "file")
expect :: proc(p: ^Parser, wanted: T) -> (string, ^shared.Error) {
	if peek(p) != wanted {
		return "", fail(p, strings.concatenate({"'", TOKEN_NAMES[wanted], "'"}))
	}
	return take(p), nil
}

@(private = "file")
identifier :: proc(p: ^Parser) -> (string, ^shared.Error) {
	if peek(p) != .IDENTIFIER && T(p.type) != .STRING {
		return "", fail(p, "'IDENTIFIER', 'STRING'")
	}
	return take(p), nil
}

@(private = "file")
identifiers :: proc(p: ^Parser) -> (ids: []string, err: ^shared.Error) {
	list := make([dynamic]string)
	append(&list, identifier(p) or_return)
	for peek(p) == .COMMA {
		take(p)
		append(&list, identifier(p) or_return)
	}
	return list[:], nil
}

@(private = "file")
subset :: proc(p: ^Parser, ids: []string, union_: bool) -> ^shared.Error {
	label: Maybe(string)
	if peek(p) == .BRACKET_LABEL {
		label = take(p)
	}
	size: Maybe(f64)
	if peek(p) == .COLON {
		take(p)
		size = shared.js_parse_float(expect(p, .NUMERIC) or_return)
	}
	if union_ {
		if len(ids) < 2 {
			return shared.new_error("union requires multiple identifiers", .Semantic, {type = "venn"})
		}
		validate_union_identifiers(p.db, ids) or_return
	}
	add_subset_data(p.db, ids, label, size)
	set_indent_mode(p.db, true)
	return nil
}

// The id of a text, and the label in brackets that an id which is not a number may carry.
// `sets` is nil for the sets of the set or union before it (the upstream's second callback).
@(private = "file")
text :: proc(p: ^Parser, sets: Maybe([]string)) -> ^shared.Error {
	kind := peek(p)
	if kind != .IDENTIFIER && kind != .STRING && kind != .NUMERIC {
		return fail(p, "'NUMERIC', 'IDENTIFIER', 'STRING'")
	}
	id := take(p)
	label: Maybe(string)
	if kind != .NUMERIC && peek(p) == .BRACKET_LABEL {
		label = take(p)
	}
	list, given := sets.?
	if !given {
		current, ok := get_current_sets(p.db).?
		if !ok {
			return shared.new_error("text requires set", .Semantic, {type = "venn"})
		}
		list = current
	}
	add_text_data(p.db, list, id, label)
	return nil
}

@(private = "file")
style :: proc(p: ^Parser) -> ^shared.Error {
	ids := identifiers(p) or_return
	styles := make([dynamic][2]string)
	for {
		key := expect(p, .IDENTIFIER) or_return
		expect(p, .COLON) or_return
		value: string
		if peek(p) == .STRING {
			value = take(p)
		} else {
			parts := make([dynamic]string)
			for peek(p) == .IDENTIFIER || (T(p.type) >= .NUMERIC && T(p.type) <= .RGBACOLOR) {
				append(&parts, take(p))
			}
			if len(parts) == 0 {
				return fail(p, VALUE)
			}
			value = strings.join(parts[:], " ")
		}
		append(&styles, [2]string{key, value})
		if peek(p) != .COMMA {
			break
		}
		take(p)
	}
	add_style_data(p.db, ids, styles[:])
	return nil
}

// Ports Mermaid's venn grammar. A token is read only when the grammar has to look at one to
// decide, because the lexer asks the model whether an indented `text` continues a set, and the
// statements are what tell the model so.
parse_venn :: proc(src: string, db: ^Venn_Db) -> ^shared.Error {
	p := Parser {
		src = src,
		db = db,
		lexer = {src = src, host = db},
		type = -1,
	}
	for peek(&p) == .NEWLINE {
		take(&p)
	}
	expect(&p, .VENN) or_return
	for {
		statement := peek(&p)
		if statement == .EOF {
			return nil
		}
		if statement < .NEWLINE || statement > .STYLE || statement == .VENN {
			return fail(&p, STATEMENT)
		}
		take(&p)
		#partial switch statement {
		case .TITLE:
			t := p.lexer.text
			// `slice(6)`: the word and the blank after it.
			set_diagram_title(db, t[5 + shared.width_at(t, 5):])
		case .SET:
			subset(&p, {identifier(&p) or_return}, false) or_return
		case .UNION:
			subset(&p, identifiers(&p) or_return, true) or_return
		case .TEXT:
			ids := identifiers(&p) or_return
			text(&p, ids) or_return
		case .INDENT_TEXT:
			text(&p, nil) or_return
		case .STYLE:
			style(&p) or_return
		}
	}
}
