// Port of src/diagrams/state/parser.ts.
package diagram_state

import "core:strings"
import shared "../../shared"

// The calls Mermaid's grammar makes on its `yy` object. The upstream's `StateBuilder` is an
// interface that `State_Db` implements: the port calls the database's procedures.

@(private = "file")
DIRECTIONS := [4]string{"TB", "BT", "RL", "LR"}
@(private = "file")
STATEMENT ::
	"'NL', 'ID', 'HIDE_EMPTY', 'scale', 'COMPOSIT_STATE', 'STATE_DESCR', 'FORK', 'JOIN', 'CHOICE', 'CONCURRENT', 'note', " +
	"'acc_title', 'acc_descr', 'acc_descr_multiline_value', 'CLICK', 'classDef', 'style', 'class', 'direction_tb', " +
	"'direction_bt', 'direction_rl', 'direction_lr', 'EDGE_STATE'"

// What the upstream's closures share.
@(private = "file")
Parser :: struct {
	src:          string,
	using tokens: Tokens,
	i:            int,
	db:           ^State_Db,
	doc:          ^[dynamic]Stmt,
	outer:        [dynamic]^[dynamic]Stmt,
}

@(private = "file")
fail :: proc(p: ^Parser, expected: string) -> ^shared.Error {
	t := p.types[p.i]
	at := shared.utf16_index(p.src, p.starts[p.i])
	if t == .ERROR {
		if message, ok := p.error.?; ok {
			loc := shared.locate(p.src, at)
			return shared.new_error(message, .Syntax, {type = "state", line = loc.line, column = loc.column, snippet = loc.snippet})
		}
		return shared.syntax_error("state", p.src, at, "", true)
	}
	return shared.syntax_error("state", p.src, at, strings.concatenate({"Expecting ", expected, ", got '", TOKEN_NAMES[t], "'"}))
}

@(private = "file")
expect :: proc(p: ^Parser, type: T) -> (text: string, err: ^shared.Error) {
	if p.types[p.i] != type {
		return "", fail(p, strings.concatenate({"'", TOKEN_NAMES[type], "'"}))
	}
	p.i += 1
	return p.texts[p.i - 1], nil
}

@(private = "file")
list_of :: proc(items: ..string) -> ^[dynamic]string {
	out := new([dynamic]string)
	append(out, ..items)
	return out
}

@(private = "file")
id_statement :: proc(p: ^Parser) -> (stmt: ^State_Stmt, err: ^shared.Error) {
	t := p.types[p.i]
	if t != .ID && t != .EDGE_STATE {
		return nil, fail(p, "'ID', 'EDGE_STATE'")
	}
	id := shared.js_trim(p.texts[p.i])
	p.i += 1
	s := new(State_Stmt)
	if p.types[p.i] != .STYLE_SEPARATOR {
		s^ = {id = id, type = "default", description = ""}
		return s, nil
	}
	p.i += 1
	class := expect(p, .ID) or_return
	s^ = {id = id, classes = list_of(shared.js_trim(class)), type = "default", description = ""}
	return s, nil
}

// The grammar drops a statement whose value is the string it uses for a blank line.
@(private = "file")
add :: proc(p: ^Parser, value: Stmt) {
	if s, ok := value.(string); ok && s == "nl" {
		return
	}
	append(p.doc, value)
}

@(private = "file")
open :: proc(p: ^Parser, id: string, description: string) {
	p.i += 1
	inner := new([dynamic]Stmt)
	s := new(State_Stmt)
	s^ = {id = id, type = "default", description = description, doc = inner}
	append(p.doc, s)
	append(&p.outer, p.doc)
	p.doc = inner
}

@(private = "file")
state :: proc(id: string, type: Maybe(string) = nil, description: Description = nil) -> ^State_Stmt {
	s := new(State_Stmt)
	s^ = {id = id, type = type, description = description}
	return s
}

parse_state :: proc(src: string, db: ^State_Db) -> (doc: ^[dynamic]Stmt, err: ^shared.Error) {
	p := Parser{src = src, tokens = tokenize(src), db = db}

	for p.types[p.i] == .NL {
		p.i += 1
	}
	if p.types[p.i] != .SD {
		return nil, fail(&p, "'NL', 'SD'")
	}
	p.i += 1

	p.doc = new([dynamic]Stmt)

	for {
		t := p.types[p.i]
		#partial switch t {
		case .NL:
			p.i += 1
		case .ID, .EDGE_STATE:
			first := id_statement(&p) or_return
			if p.types[p.i] == .DESCR {
				first.description = trim_colon(db, p.texts[p.i])
				p.i += 1
				add(&p, first)
			} else if p.types[p.i] == .ARROW {
				p.i += 1
				second := id_statement(&p) or_return
				r := new(Relation_Stmt)
				if p.types[p.i] == .DESCR {
					r^ = {state1 = first, state2 = second, description = trim_colon(db, p.texts[p.i])}
					p.i += 1
				} else {
					r^ = {state1 = first, state2 = second}
				}
				add(&p, r)
			} else {
				add(&p, first)
			}
		case .HIDE_EMPTY:
			add(&p, p.texts[p.i])
			p.i += 1
		case .scale:
			p.i += 1
			expect(&p, .WIDTH) or_return
			add(&p, p.texts[p.i - 2])
		case .COMPOSIT_STATE:
			if p.types[p.i + 1] == .STRUCT_START {
				p.i += 1
				open(&p, p.texts[p.i - 1], "")
			} else {
				add(&p, p.texts[p.i])
				p.i += 1
			}
		case .STATE_DESCR:
			description := p.texts[p.i]
			p.i += 1
			expect(&p, .AS) or_return
			id := expect(&p, .ID) or_return
			if p.types[p.i] == .STRUCT_START {
				open(&p, id, description)
			} else if strings.contains(id, ":") {
				parts := strings.split(id, ":")
				pair := make([]string, 2)
				pair[0] = shared.js_trim(description)
				pair[1] = parts[1]
				add(&p, state(parts[0], "default", pair))
			} else {
				add(&p, state(id, "default", shared.js_trim(description)))
			}
		case .FORK:
			add(&p, state(p.texts[p.i], "fork"))
			p.i += 1
		case .JOIN:
			add(&p, state(p.texts[p.i], "join"))
			p.i += 1
		case .CHOICE:
			add(&p, state(p.texts[p.i], "choice"))
			p.i += 1
		case .CONCURRENT:
			p.i += 1
			add(&p, state(get_divider_id(db), "divider"))
		case .note:
			keyword := p.texts[p.i]
			p.i += 1
			if p.types[p.i] == .left_of || p.types[p.i] == .right_of {
				position := shared.js_trim(p.texts[p.i])
				p.i += 1
				id := shared.js_trim(expect(&p, .ID) or_return)
				text := shared.js_trim(expect(&p, .NOTE_TEXT) or_return)
				s := state(id)
				s.note = new_clone(State_Note{position = position, text = text})
				add(&p, s)
			} else {
				if p.types[p.i] != .NOTE_TEXT {
					return nil, fail(&p, "'NOTE_TEXT', 'left_of', 'right_of'")
				}
				p.i += 1
				expect(&p, .AS) or_return
				expect(&p, .ID) or_return
				add(&p, keyword)
			}
		case .direction_tb, .direction_bt, .direction_rl, .direction_lr:
			value := DIRECTIONS[int(t) - int(T.direction_tb)]
			p.i += 1
			set_direction(db, value)
			add(&p, new_clone(Direction_Stmt{value = value}))
		case .acc_title:
			p.i += 1
			value := shared.js_trim(expect(&p, .acc_title_value) or_return)
			set_acc_title(db, value)
			add(&p, value)
		case .acc_descr:
			p.i += 1
			value := shared.js_trim(expect(&p, .acc_descr_value) or_return)
			set_acc_description(db, value)
			add(&p, value)
		case .acc_descr_multiline_value:
			value := shared.js_trim(p.texts[p.i])
			p.i += 1
			set_acc_description(db, value)
			add(&p, value)
		case .CLICK:
			p.i += 1
			id := id_statement(&p) or_return
			url: string
			tooltip := ""
			if p.types[p.i] == .HREF {
				p.i += 1
				url = expect(&p, .STRING) or_return
			} else {
				if p.types[p.i] != .STRING {
					return nil, fail(&p, "'STRING', 'HREF'")
				}
				url = p.texts[p.i]
				p.i += 1
				tooltip = expect(&p, .STRING) or_return
			}
			expect(&p, .NL) or_return
			add(&p, new_clone(Click_Stmt{id = id, url = url, tooltip = tooltip}))
		case .classDef:
			p.i += 1
			id := shared.js_trim(expect(&p, .CLASSDEF_ID) or_return)
			classes := shared.js_trim(expect(&p, .CLASSDEF_STYLEOPTS) or_return)
			add(&p, new_clone(Class_Def_Stmt{id = id, classes = classes}))
		case .style:
			p.i += 1
			id := shared.js_trim(expect(&p, .STYLE_IDS) or_return)
			style := shared.js_trim(expect(&p, .STYLEDEF_STYLEOPTS) or_return)
			add(&p, new_clone(Style_Stmt{id = id, style_class = style}))
		case .class:
			p.i += 1
			id := shared.js_trim(expect(&p, .CLASSENTITY_IDS) or_return)
			style := shared.js_trim(expect(&p, .STYLECLASS) or_return)
			add(&p, new_clone(Apply_Class_Stmt{id = id, style_class = style}))
		case .STRUCT_STOP:
			if len(p.outer) == 0 {
				return nil, fail(&p, strings.concatenate({"'$end', ", STATEMENT}))
			}
			p.i += 1
			p.doc = pop(&p.outer)
		case .END:
			if len(p.outer) > 0 {
				return nil, fail(&p, strings.concatenate({"'STRUCT_STOP', ", STATEMENT}))
			}
			set_root_doc(db, p.doc) or_return
			return p.doc, nil
		case:
			return nil, fail(&p, len(p.outer) > 0 ? strings.concatenate({"'STRUCT_STOP', ", STATEMENT}) : strings.concatenate({"'$end', ", STATEMENT}))
		}
	}
}
