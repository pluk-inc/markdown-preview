// Port of src/diagrams/requirement/parser.ts.
package diagram_requirement

import "core:strings"
import shared "../../shared"

// What the keyword tokens stand for, from REQUIREMENT to TRACES in token order.
@(private = "file")
VALUES := [?]string {
	REQUIREMENT_TYPE.REQUIREMENT,
	REQUIREMENT_TYPE.FUNCTIONAL_REQUIREMENT,
	REQUIREMENT_TYPE.INTERFACE_REQUIREMENT,
	REQUIREMENT_TYPE.PERFORMANCE_REQUIREMENT,
	REQUIREMENT_TYPE.PHYSICAL_REQUIREMENT,
	REQUIREMENT_TYPE.DESIGN_CONSTRAINT,
	RISK_LEVEL.LOW_RISK,
	RISK_LEVEL.MED_RISK,
	RISK_LEVEL.HIGH_RISK,
	VERIFY_TYPE.VERIFY_ANALYSIS,
	VERIFY_TYPE.VERIFY_DEMONSTRATION,
	VERIFY_TYPE.VERIFY_INSPECTION,
	VERIFY_TYPE.VERIFY_TEST,
	"",
	RELATIONSHIPS.CONTAINS,
	RELATIONSHIPS.COPIES,
	RELATIONSHIPS.DERIVES,
	RELATIONSHIPS.SATISFIES,
	RELATIONSHIPS.VERIFIES,
	RELATIONSHIPS.REFINES,
	RELATIONSHIPS.TRACES,
}

@(private = "file")
is_style_part :: proc(t: T) -> bool {
	return t == .ALPHA || t == .COLON || t == .BRKT || t == .MINUS || t == .SEMICOLON
}

// The state of `parseRequirement`, which the upstream keeps in its closure.
@(private = "file")
Parser :: struct {
	src:    string,
	types:  []T,
	texts:  []string,
	starts: []int,
	i:      int,
	db:     ^Requirement_Db,
	fields: [dynamic]T,
	values: [dynamic]string,
}

// Fails with Jison's wording, naming the token types `from` to `to` and any others as expected.
@(private = "file")
fail :: proc(p: ^Parser, from: T, to: Maybe(T) = nil, others: ..T) -> ^shared.Error {
	t := p.types[p.i]
	at := shared.utf16_index(p.src, p.starts[p.i])
	if t == .ERROR {
		return shared.syntax_error("requirement", p.src, at, "", true)
	}
	b := strings.builder_make()
	strings.write_string(&b, "Expecting ")
	first := true
	write :: proc(b: ^strings.Builder, type: T, first: ^bool) {
		if !first^ {
			strings.write_string(b, ", ")
		}
		first^ = false
		strings.write_byte(b, '\'')
		strings.write_string(b, TOKEN_NAMES[type])
		strings.write_byte(b, '\'')
	}
	for k := int(from); k <= int(to.? or_else from); k += 1 {
		write(&b, T(k), &first)
	}
	for type in others {
		write(&b, type, &first)
	}
	strings.write_string(&b, ", got '")
	strings.write_string(&b, TOKEN_NAMES[t])
	strings.write_byte(&b, '\'')
	return shared.syntax_error("requirement", p.src, at, strings.to_string(b))
}

@(private = "file")
expect :: proc(p: ^Parser, type: T) -> (string, ^shared.Error) {
	if p.types[p.i] != type {
		return "", fail(p, type)
	}
	p.i += 1
	return p.texts[p.i - 1], nil
}

// The value of the next token if it is a keyword in the given range of token types.
@(private = "file")
keyword_value :: proc(p: ^Parser, from: T, to: T) -> (string, ^shared.Error) {
	t := p.types[p.i]
	if t < from || t > to {
		return "", fail(p, from, to)
	}
	p.i += 1
	return VALUES[int(t) - int(T.REQUIREMENT)], nil
}

@(private = "file")
string_value :: proc(p: ^Parser) -> (string, ^shared.Error) {
	t := p.types[p.i]
	if t != .unqString && t != .qString {
		return "", fail(p, .qString, .unqString)
	}
	p.i += 1
	return p.texts[p.i - 1], nil
}

@(private = "file")
directive :: proc(p: ^Parser) -> (found: bool, err: ^shared.Error) {
	t := p.types[p.i]
	if t == .acc_title {
		p.i += 1
		value := expect(p, .acc_title_value) or_return
		set_acc_title(p.db, shared.js_trim(value))
	} else if t == .acc_descr {
		p.i += 1
		value := expect(p, .acc_descr_value) or_return
		set_acc_description(p.db, shared.js_trim(value))
	} else if t == .acc_descr_multiline_value {
		set_acc_description(p.db, shared.js_trim(p.texts[p.i]))
		p.i += 1
	} else {
		return false, nil
	}
	return true, nil
}

@(private = "file")
id_list :: proc(p: ^Parser) -> ([]string, ^shared.Error) {
	list := make([dynamic]string)
	for {
		t := p.types[p.i]
		if t != .ALPHA && t != .unqString && t != .qString {
			return nil, fail(p, .qString, .unqString, .ALPHA)
		}
		append(&list, p.texts[p.i])
		p.i += 1
		if p.types[p.i] != .COMMA {
			return list[:], nil
		}
		p.i += 1
	}
}

@(private = "file")
styles_opt :: proc(p: ^Parser) -> ([]string, ^shared.Error) {
	styles := make([dynamic]string)
	for {
		if !is_style_part(p.types[p.i]) {
			return nil, fail(p, .ALPHA, .SEMICOLON, .MINUS, .BRKT)
		}
		start := p.i
		p.i += 1
		for is_style_part(p.types[p.i]) {
			p.i += 1
		}
		if p.i - start == 1 {
			append(&styles, p.texts[start])
		} else {
			b := strings.builder_make()
			for k in start ..< p.i {
				strings.write_string(&b, p.texts[k])
			}
			append(&styles, strings.to_string(b))
		}
		if p.types[p.i] != .COMMA {
			return styles[:], nil
		}
		p.i += 1
	}
}

// The classes after `:::`, or nil.
@(private = "file")
class_list :: proc(p: ^Parser) -> (classes: []string, err: ^shared.Error) {
	if p.types[p.i] == .STYLE_SEPARATOR {
		p.i += 1
		classes = id_list(p) or_return
		expect(p, .STRUCT_START) or_return
	} else if p.types[p.i] == .STRUCT_START {
		p.i += 1
	} else {
		return nil, fail(p, .STRUCT_START, .STRUCT_START, .STYLE_SEPARATOR)
	}
	expect(p, .NEWLINE) or_return
	return classes, nil
}

// Reads a body up to its closing brace. The grammar is right recursive, so Mermaid applies
// the fields last to first and the first of two repeated fields wins.
@(private = "file")
body :: proc(p: ^Parser, requirement: bool) -> ^shared.Error {
	clear(&p.fields)
	clear(&p.values)
	for {
		t := p.types[p.i]
		if t == .STRUCT_STOP {
			p.i += 1
			break
		}
		if t == .NEWLINE {
			p.i += 1
			continue
		}
		if requirement ? t < .ID || t > .VERIFYMTHD : t != .TYPE && t != .DOCREF {
			if requirement {
				return fail(p, .ID, .VERIFYMTHD, .NEWLINE, .STRUCT_STOP)
			}
			return fail(p, .TYPE, .DOCREF, .NEWLINE, .STRUCT_STOP)
		}
		p.i += 1
		expect(p, .COLONSEP) or_return
		value: string
		if t == .RISK {
			value = keyword_value(p, .LOW_RISK, .HIGH_RISK) or_return
		} else if t == .VERIFYMTHD {
			value = keyword_value(p, .VERIFY_ANALYSIS, .VERIFY_TEST) or_return
		} else {
			value = string_value(p) or_return
		}
		append(&p.values, value)
		append(&p.fields, t)
		expect(p, .NEWLINE) or_return
	}
	for k := len(p.fields) - 1; k >= 0; k -= 1 {
		value := p.values[k]
		#partial switch p.fields[k] {
		case .ID:
			set_new_req_id(p.db, value)
		case .TEXT:
			set_new_req_text(p.db, value)
		case .RISK:
			set_new_req_risk(p.db, value)
		case .VERIFYMTHD:
			set_new_req_verify_method(p.db, value)
		case .TYPE:
			set_new_element_type(p.db, value)
		case:
			set_new_element_doc_ref(p.db, value)
		}
	}
	return nil
}

parse_requirement :: proc(src: string, db: ^Requirement_Db) -> ^shared.Error {
	tokens := tokenize(src)
	p := Parser {
		src    = src,
		types  = tokens.types[:],
		texts  = tokens.texts[:],
		starts = tokens.starts[:],
		db     = db,
		fields = make([dynamic]T),
		values = make([dynamic]string),
	}

	for {
		ok := directive(&p) or_return
		if !ok {
			break
		}
		if p.types[p.i] == .NEWLINE {
			p.i += 1
		}
	}
	if p.types[p.i] != .RD {
		return fail(&p, .RD, .RD, .acc_title, .acc_descr, .acc_descr_multiline_value)
	}
	p.i += 1
	expect(&p, .NEWLINE) or_return

	for {
		t := p.types[p.i]
		if t == .EOF {
			return nil
		}
		if t == .NEWLINE {
			p.i += 1
		} else if ok := directive(&p) or_return; ok {
			continue
		} else if t >= .direction_tb && t <= .direction_lr {
			p.i += 1
			set_direction(db, t == .direction_tb ? "TB" : t == .direction_bt ? "BT" : t == .direction_rl ? "RL" : "LR")
		} else if t >= .REQUIREMENT && t <= .DESIGN_CONSTRAINT {
			type := keyword_value(&p, .REQUIREMENT, .DESIGN_CONSTRAINT) or_return
			name := string_value(&p) or_return
			classes := class_list(&p) or_return
			body(&p, true) or_return
			add_requirement(db, name, type)
			if classes != nil {
				set_class(db, {name}, classes) or_return
			}
		} else if t == .ELEMENT {
			p.i += 1
			name := string_value(&p) or_return
			classes := class_list(&p) or_return
			body(&p, false) or_return
			add_element(db, name)
			if classes != nil {
				set_class(db, {name}, classes) or_return
			}
		} else if t == .STYLE {
			p.i += 1
			ids := id_list(&p) or_return
			styles := styles_opt(&p) or_return
			set_css_style(db, ids, styles) or_return
		} else if t == .CLASSDEF {
			p.i += 1
			ids := id_list(&p) or_return
			styles := styles_opt(&p) or_return
			define_class(db, ids, styles) or_return
		} else if t == .CLASS {
			p.i += 1
			ids := id_list(&p) or_return
			names := id_list(&p) or_return
			set_class(db, ids, names) or_return
		} else if t == .unqString || t == .qString {
			id := p.texts[p.i]
			p.i += 1
			next := p.types[p.i]
			if next == .STYLE_SEPARATOR {
				p.i += 1
				names := id_list(&p) or_return
				set_class(db, {id}, names) or_return
			} else if next == .END_ARROW_L || next == .LINE {
				p.i += 1
				relationship := keyword_value(&p, .CONTAINS, .TRACES) or_return
				expect(&p, next == .LINE ? .END_ARROW_R : .LINE) or_return
				other := string_value(&p) or_return
				if next == .LINE {
					add_relationship(db, relationship, id, other)
				} else {
					add_relationship(db, relationship, other, id)
				}
			} else {
				return fail(&p, .STYLE_SEPARATOR, .STYLE_SEPARATOR, .END_ARROW_L, .LINE)
			}
		} else {
			return fail(
				&p,
				.NEWLINE,
				.EOF,
				.acc_title,
				.acc_descr,
				.acc_descr_multiline_value,
				.direction_tb,
				.direction_bt,
				.direction_rl,
				.direction_lr,
				.REQUIREMENT,
				.FUNCTIONAL_REQUIREMENT,
				.INTERFACE_REQUIREMENT,
				.PERFORMANCE_REQUIREMENT,
				.PHYSICAL_REQUIREMENT,
				.DESIGN_CONSTRAINT,
				.ELEMENT,
				.CLASSDEF,
				.CLASS,
				.STYLE,
				.unqString,
				.qString,
			)
		}
	}
}
