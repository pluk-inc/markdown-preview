// Port of src/diagrams/class/parser.ts.
package diagram_class

import "core:slice"
import "core:strings"
import shared "../../shared"

// The upstream's tables of token types (a `Uint8Array` each) are sets.
@(private = "file")
ALPHANUM :: bit_set[T]{.UNICODE_TEXT, .ALPHA, .MINUS}

@(private = "file")
STYLE_PART :: bit_set[T]{.ALPHA, .COLON, .BRKT, .STYLE, .PCT, .LABEL}

// Mermaid's relationType numbers, plus one so that zero means "not an end marker".
@(private = "file")
END_TYPE := #partial [T]u8 {
	.AGGREGATION = 1,
	.EXTENSION   = 2,
	.COMPOSITION = 3,
	.DEPENDENCY  = 4,
	.LOLLIPOP    = 5,
}

@(private = "file")
NAME_TOKENS :: "'UNICODE_TEXT', 'NUM', 'ALPHA', 'MINUS', 'BQUOTE_STR'"

@(private = "file")
Frame :: struct {
	id:      string,
	classes: [dynamic]string,
	notes:   [dynamic]string,
}

// The state of `parseClassDiagram`, which the upstream keeps in its closure.
@(private = "file")
Parser :: struct {
	src:    string,
	types:  []T,
	texts:  []string,
	starts: []int,
	i:      int,
	db:     ^Class_Db,
}

@(private = "file")
fail :: proc(p: ^Parser, expected: string) -> ^shared.Error {
	t := p.types[p.i]
	at := shared.utf16_index(p.src, p.starts[p.i])
	if t == .ERROR {
		return shared.syntax_error("class", p.src, at, "", true)
	}
	return shared.syntax_error("class", p.src, at, strings.concatenate({"Expecting ", expected, ", got '", TOKEN_NAMES[t], "'"}))
}

@(private = "file")
expect :: proc(p: ^Parser, type: T) -> (string, ^shared.Error) {
	if p.types[p.i] != type {
		return "", fail(p, strings.concatenate({"'", TOKEN_NAMES[type], "'"}))
	}
	p.i += 1
	return p.texts[p.i - 1], nil
}

@(private = "file")
alpha_num :: proc(p: ^Parser) -> (string, ^shared.Error) {
	if p.types[p.i] not_in ALPHANUM {
		return "", fail(p, "'UNICODE_TEXT', 'NUM', 'ALPHA', 'MINUS'")
	}
	p.i += 1
	return p.texts[p.i - 1], nil
}

@(private = "file")
name :: proc(p: ^Parser, generic: bool) -> (string, ^shared.Error) {
	b := strings.builder_make()
	for {
		if p.types[p.i] == .BQUOTE_STR {
			strings.write_string(&b, p.texts[p.i])
			p.i += 1
			break
		}
		if p.types[p.i] not_in ALPHANUM {
			return "", fail(p, NAME_TOKENS)
		}
		strings.write_string(&b, p.texts[p.i])
		p.i += 1
		t := p.types[p.i]
		if t == .DOT {
			strings.write_byte(&b, '.')
			p.i += 1
		} else if t not_in ALPHANUM && t != .BQUOTE_STR {
			break
		}
	}
	if generic && p.types[p.i] == .GENERICTYPE {
		strings.write_byte(&b, '~')
		strings.write_string(&b, p.texts[p.i])
		strings.write_byte(&b, '~')
		p.i += 1
	}
	return strings.to_string(b), nil
}

@(private = "file")
class_label :: proc(p: ^Parser) -> (result: string, err: ^shared.Error) {
	p.i += 1
	label := expect(p, .STR) or_return
	expect(p, .SQE) or_return
	return label, nil
}

@(private = "file")
members :: proc(p: ^Parser) -> (result: []string, err: ^shared.Error) {
	if p.types[p.i] != .MEMBER {
		return nil, fail(p, "'STRUCT_STOP', 'MEMBER'")
	}
	list := make([dynamic]string)
	for p.types[p.i] == .MEMBER {
		append(&list, p.texts[p.i])
		p.i += 1
	}
	expect(p, .STRUCT_STOP) or_return
	// The grammar collects members last to first, and addMembers turns them back.
	slice.reverse(list[:])
	return list[:], nil
}

@(private = "file")
class_statement :: proc(p: ^Parser) -> (result: string, err: ^shared.Error) {
	db := p.db
	p.i += 1
	id := name(p, true) or_return
	add_class(db, id)
	if p.types[p.i] == .SQS {
		set_class_label(db, id, class_label(p) or_return)
	}
	#partial switch p.types[p.i] {
	case .STYLE_SEPARATOR:
		p.i += 1
		css := alpha_num(p) or_return
		set_css_class(db, id, css)
		if p.types[p.i] == .STRUCT_START {
			p.i += 1
			add_members(db, id, members(p) or_return)
		}
	case .STRUCT_START:
		p.i += 1
		if p.types[p.i] == .STRUCT_STOP {
			p.i += 1
		} else {
			add_members(db, id, members(p) or_return)
		}
	case .ANNOTATION_START:
		p.i += 1
		annotation := alpha_num(p) or_return
		expect(p, .ANNOTATION_END) or_return
		add_annotation(db, id, annotation)
		if p.types[p.i] == .STRUCT_START {
			p.i += 1
			if p.types[p.i] == .STRUCT_STOP {
				p.i += 1
			} else {
				add_members(db, id, members(p) or_return)
			}
		}
	}
	return id, nil
}

@(private = "file")
note_statement :: proc(p: ^Parser) -> (result: string, err: ^shared.Error) {
	p.i += 1
	if p.types[p.i - 1] == .NOTE {
		return add_note(p.db, expect(p, .STR) or_return), nil
	}
	id := name(p, true) or_return
	return add_note(p.db, expect(p, .STR) or_return, id), nil
}

// Namespaces nest, so they are parsed with a stack of open ones.
@(private = "file")
namespace_statement :: proc(p: ^Parser) -> ^shared.Error {
	db := p.db
	open := make([dynamic]^Frame)
	for {
		p.i += 1
		ns := name(p, false) or_return
		id: string
		if p.types[p.i] == .SQS {
			id = add_namespace(db, ns, class_label(p) or_return)
		} else {
			id = add_namespace(db, ns)
		}
		expect(p, .STRUCT_START) or_return
		if p.types[p.i] == .NEWLINE {
			p.i += 1
		}
		frame := new(Frame)
		frame.id = id
		append(&open, frame)
		item := true
		for item {
			frame := open[len(open) - 1]
			t := p.types[p.i]
			if t == .NAMESPACE {
				break
			}
			if t == .CLASS {
				append(&frame.classes, class_statement(p) or_return)
			} else if t == .NOTE || t == .NOTE_FOR {
				append(&frame.notes, note_statement(p) or_return)
			} else {
				return fail(p, "'NAMESPACE', 'CLASS', 'NOTE_FOR', 'NOTE'")
			}
			for {
				if p.types[p.i] == .NEWLINE {
					next := p.types[p.i + 1]
					if next == .NAMESPACE || next == .CLASS || next == .NOTE || next == .NOTE_FOR {
						p.i += 1
						break
					}
					p.i += 1
				}
				expect(p, .STRUCT_STOP) or_return
				done := pop(&open)
				add_classes_to_namespace(db, done.id, done.classes[:], done.notes[:])
				pop_namespace(db)
				if len(open) == 0 {
					item = false
					break
				}
			}
		}
		if len(open) == 0 {
			return nil
		}
	}
}

@(private = "file")
relation_end :: proc(p: ^Parser) -> Relation_End {
	type := END_TYPE[p.types[p.i]]
	if type == 0 {
		return nil
	}
	p.i += 1
	return int(type) - 1
}

@(private = "file")
class_or_relation :: proc(p: ^Parser) -> ^shared.Error {
	db := p.db
	id1 := name(p, true) or_return
	t := p.types[p.i]
	if t == .LABEL {
		add_member(db, id1, cleanup_label(p.texts[p.i]))
		p.i += 1
		return nil
	}
	title1 := "none"
	if t == .STR {
		title1 = p.texts[p.i]
		p.i += 1
		t = p.types[p.i]
	} else if END_TYPE[t] == 0 && t != .LINE && t != .DOTTED_LINE {
		return nil
	}
	type1 := relation_end(p)
	t = p.types[p.i]
	if t != .LINE && t != .DOTTED_LINE {
		return fail(p, "'AGGREGATION', 'EXTENSION', 'COMPOSITION', 'DEPENDENCY', 'LOLLIPOP', 'LINE', 'DOTTED_LINE'")
	}
	p.i += 1
	type2 := relation_end(p)
	title2 := "none"
	if p.types[p.i] == .STR {
		title2 = p.texts[p.i]
		p.i += 1
	}
	id2 := name(p, true) or_return
	relation := new(Class_Relation)
	relation^ = {
		id1             = id1,
		id2             = id2,
		relation        = {type1, type2, t == .LINE ? 0 : 1},
		relation_title1 = title1,
		relation_title2 = title2,
	}
	if p.types[p.i] == .LABEL {
		relation.title = cleanup_label(p.texts[p.i])
		p.i += 1
	}
	add_relation(db, relation)
	return nil
}

@(private = "file")
styles :: proc(p: ^Parser) -> ([]string, ^shared.Error) {
	out := make([dynamic]string)
	for {
		if p.types[p.i] not_in STYLE_PART {
			return nil, fail(p, "'ALPHA', 'NUM', 'COLON', 'UNIT', 'SPACE', 'BRKT', 'STYLE', 'PCT', 'LABEL'")
		}
		b := strings.builder_make()
		strings.write_string(&b, p.texts[p.i])
		p.i += 1
		for (p.types[p.i] in STYLE_PART) {
			strings.write_string(&b, p.texts[p.i])
			p.i += 1
		}
		append(&out, strings.to_string(b))
		if p.types[p.i] != .COMMA {
			return out[:], nil
		}
		p.i += 1
	}
}

@(private = "file")
tooltip :: proc(p: ^Parser, id: string) {
	if p.types[p.i] == .STR {
		set_tooltip(p.db, id, p.texts[p.i])
		p.i += 1
	}
}

@(private = "file")
link_statement :: proc(p: ^Parser, id: string) -> ^shared.Error {
	href := expect(p, .STR) or_return
	tip: Maybe(string)
	if p.types[p.i] == .STR {
		tip = p.texts[p.i]
		p.i += 1
	}
	if p.types[p.i] == .LINK_TARGET {
		set_link(p.db, id, href, p.texts[p.i])
		p.i += 1
	} else {
		set_link(p.db, id, href)
	}
	if tip != nil {
		set_tooltip(p.db, id, tip)
	}
	return nil
}

@(private = "file")
statement :: proc(p: ^Parser) -> ^shared.Error {
	db := p.db
	t := p.types[p.i]
	#partial switch t {
	case .UNICODE_TEXT, .ALPHA, .MINUS, .BQUOTE_STR:
		return class_or_relation(p)
	case .NAMESPACE:
		return namespace_statement(p)
	case .CLASS:
		_ = class_statement(p) or_return
		return nil
	case .MEMBER:
		p.i += 1
		return nil
	case .ANNOTATION_START:
		p.i += 1
		annotation := alpha_num(p) or_return
		expect(p, .ANNOTATION_END) or_return
		add_annotation(db, name(p, true) or_return, annotation)
		return nil
	case .CALLBACK:
		p.i += 1
		id := name(p, true) or_return
		set_click_event(db, id, expect(p, .STR) or_return)
		tooltip(p, id)
		return nil
	case .LINK:
		p.i += 1
		return link_statement(p, name(p, true) or_return)
	case .CLICK:
		p.i += 1
		id := name(p, true) or_return
		if p.types[p.i] == .HREF {
			p.i += 1
			return link_statement(p, id)
		}
		fn := expect(p, .CALLBACK_NAME) or_return
		if p.types[p.i] == .CALLBACK_ARGS {
			set_click_event(db, id, fn, p.texts[p.i])
			p.i += 1
		} else {
			set_click_event(db, id, fn)
		}
		tooltip(p, id)
		return nil
	case .STYLE:
		p.i += 1
		id := expect(p, .ALPHA) or_return
		set_css_style(db, id, styles(p) or_return)
		return nil
	case .CSSCLASS:
		p.i += 1
		ids := expect(p, .STR) or_return
		set_css_class(db, ids, expect(p, .ALPHA) or_return)
		return nil
	case .NOTE, .NOTE_FOR:
		_ = note_statement(p) or_return
		return nil
	case .CLASSDEF:
		p.i += 1
		ids := make([dynamic]string)
		append(&ids, expect(p, .ALPHA) or_return)
		for p.types[p.i] == .COMMA {
			p.i += 1
			append(&ids, expect(p, .ALPHA) or_return)
		}
		define_class(db, ids[:], styles(p) or_return)
		return nil
	case .direction_tb, .direction_bt, .direction_rl, .direction_lr:
		p.i += 1
		set_direction(db, t == .direction_tb ? "TB" : t == .direction_bt ? "BT" : t == .direction_rl ? "RL" : "LR")
		return nil
	case .acc_title:
		p.i += 1
		set_acc_title(db, shared.js_trim(expect(p, .acc_title_value) or_return))
		return nil
	case .acc_descr:
		p.i += 1
		set_acc_description(db, shared.js_trim(expect(p, .acc_descr_value) or_return))
		return nil
	case .acc_descr_multiline_value:
		set_acc_description(db, shared.js_trim(p.texts[p.i]))
		p.i += 1
		return nil
	}
	return fail(
		p,
		"'acc_title', 'acc_descr', 'acc_descr_multiline_value', 'NAMESPACE', 'ANNOTATION_START', 'CLASS', 'MEMBER', 'NOTE_FOR', 'NOTE', 'CLASSDEF', 'direction_tb', 'CALLBACK', 'LINK', 'CLICK', 'STYLE', 'CSSCLASS', 'ALPHA', 'MINUS', 'BQUOTE_STR'",
	)
}

parse_class_diagram :: proc(src: string, db: ^Class_Db) -> ^shared.Error {
	tokens := tokenize(src)
	p := Parser {
		src    = src,
		types  = tokens.types[:],
		texts  = tokens.texts[:],
		starts = tokens.starts[:],
		db     = db,
	}

	// Mermaid's grammar also accepts statements with no `classDiagram` line before them.
	header := p.types[p.i] == .CLASS_DIAGRAM
	if header {
		p.i += 1
		expect(&p, .NEWLINE) or_return
	}
	for {
		statement(&p) or_return
		if p.types[p.i] != .NEWLINE {
			break
		}
		p.i += 1
		if p.types[p.i] == .EOF || p.types[p.i] == .END {
			break
		}
	}
	if header {
		expect(&p, .EOF) or_return
	}
	expect(&p, .END) or_return
	return nil
}
