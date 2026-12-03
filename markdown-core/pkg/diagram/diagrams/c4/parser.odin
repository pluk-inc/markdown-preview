// Port of src/diagrams/c4/parser.ts.
package diagram_c4

import "core:strings"
import shared "../../shared"

// Mermaid's typeC4Shape for each shape keyword, indexed from T.PERSON.
@(private = "file")
KINDS := [?]string {
	"person",
	"external_person",
	"system",
	"system_db",
	"system_queue",
	"external_system",
	"external_system_db",
	"external_system_queue",
	"container",
	"container_db",
	"container_queue",
	"external_container",
	"external_container_db",
	"external_container_queue",
	"component",
	"component_db",
	"component_queue",
	"external_component",
	"external_component_db",
	"external_component_queue",
}
@(private = "file")
REL_TYPES := [?]string{"rel", "birel", "rel_u", "rel_d", "rel_l", "rel_r", "rel_b", "rel"}
@(private = "file")
NODE_TYPES := [?]string{"node", "nodeL", "nodeR"}

@(private = "file")
HEADERS :: "'direction_tb', 'direction_bt', 'direction_rl', 'direction_lr', 'C4_CONTEXT', 'C4_CONTAINER', 'C4_COMPONENT', 'C4_DYNAMIC', 'C4_DEPLOYMENT'"
@(private = "file")
ATTRIBUTES :: "'STR', 'STR_KEY', 'ATTRIBUTE', 'ATTRIBUTE_EMPTY'"

@(private = "file")
P :: enum u8 {
	// A statement is required.
	Item,
	// Only a diagram statement may come next: the first one in a boundary, or one written straight after a title.
	Diagram,
	ItemOrEnd,
	AfterOther,
	AfterDiagram,
}

@(private = "file")
is_other :: proc(t: T) -> bool {
	return t == .title || t == .accDescription || t == .acc_title || t == .acc_descr || t == .acc_descr_multiline_value
}

@(private = "file")
is_diagram :: proc(t: T) -> bool {
	return t >= .PERSON && t <= .UPDATE_LAYOUT_CONFIG
}

// The upstream's closures over the tokens.
@(private = "file")
Parser :: struct {
	src:    string,
	using tokens: Tokens,
	i:      int,
	db:     ^C4_Db,
}

@(private = "file")
text :: proc(p: ^Parser, at: int) -> string {
	return p.src[p.starts[at]:p.ends[at]]
}

@(private = "file")
fail :: proc(p: ^Parser, expected: string) -> ^shared.Error {
	t := p.types[p.i]
	at := shared.utf16_index(p.src, p.starts[p.i])
	if t == .ERROR {
		return shared.syntax_error("c4", p.src, at, "", true)
	}
	return shared.syntax_error("c4", p.src, at, strings.concatenate({"Expecting ", expected, ", got '", TOKEN_NAMES[t], "'"}))
}

@(private = "file")
expect :: proc(p: ^Parser, type: T) -> ^shared.Error {
	if p.types[p.i] != type {
		return fail(p, strings.concatenate({"'", TOKEN_NAMES[type], "'"}))
	}
	p.i += 1
	return nil
}

@(private = "file")
attributes :: proc(p: ^Parser) -> (attrs: [dynamic]C4_Attr, err: ^shared.Error) {
	attrs = make([dynamic]C4_Attr)
	for {
		t := p.types[p.i]
		if t == .STR {
			append(&attrs, shared.js_trim(text(p, p.i)))
			p.i += 1
		} else if t == .ATTRIBUTE_EMPTY {
			append(&attrs, "")
			p.i += 1
		} else if t == .STR_KEY {
			p.i += 1
			if p.types[p.i] != .STR_VALUE {
				return attrs, fail(p, "'STR_VALUE'")
			}
			append(&attrs, C4_Named{key = shared.js_trim(text(p, p.i - 1)), value = shared.js_trim(text(p, p.i))})
			p.i += 1
		} else {
			break
		}
	}
	if len(attrs) == 0 {
		return attrs, fail(p, ATTRIBUTES)
	}
	return attrs, nil
}

@(private = "file")
other :: proc(p: ^Parser, t: T) -> ^shared.Error {
	db := p.db
	if t == .title {
		// `substring(6)`: the keyword and the space after it, one UTF-16 unit.
		s := text(p, p.i)
		set_title(db, s[5 + shared.width_at(s, 5):])
		p.i += 1
	} else if t == .accDescription {
		s := text(p, p.i)
		set_acc_description(db, s[14 + shared.width_at(s, 14):])
		p.i += 1
	} else if t == .acc_descr_multiline_value {
		set_acc_description(db, shared.js_trim(text(p, p.i)))
		p.i += 1
	} else {
		p.i += 1
		if t == .acc_title {
			if p.types[p.i] != .acc_title_value {
				return fail(p, "'acc_title_value'")
			}
			// The grammar hands `accTitle:` to setTitle, so it becomes the visible title.
			set_title(db, shared.js_trim(text(p, p.i)))
			p.i += 1
		} else {
			if p.types[p.i] != .acc_descr_value {
				return fail(p, "'acc_descr_value'")
			}
			set_acc_description(db, shared.js_trim(text(p, p.i)))
			p.i += 1
		}
	}
	return nil
}

// `attrs.splice(at, 0, value)`: an index past the end inserts at the end.
@(private = "file")
insert_at :: proc(attrs: ^[dynamic]C4_Attr, at: int, value: C4_Attr) {
	inject_at(attrs, min(at, len(attrs)), value)
}

// Returns true when the statement opens a boundary.
@(private = "file")
diagram :: proc(p: ^Parser, t: T) -> (opens: bool, err: ^shared.Error) {
	db := p.db
	p.i += 1
	attrs := attributes(p) or_return
	if t <= .SYSTEM_EXT_QUEUE {
		add_person_or_system(db, KINDS[int(t) - int(T.PERSON)], attrs[:])
	} else if t <= .CONTAINER_EXT_QUEUE {
		add_container(db, KINDS[int(t) - int(T.PERSON)], attrs[:])
	} else if t <= .COMPONENT_EXT_QUEUE {
		add_component(db, KINDS[int(t) - int(T.PERSON)], attrs[:])
	} else if t <= .NODE_R {
		if t == .ENTERPRISE_BOUNDARY {
			insert_at(&attrs, 2, "ENTERPRISE")
		} else if t == .SYSTEM_BOUNDARY {
			insert_at(&attrs, 2, "SYSTEM")
		} else if t == .CONTAINER_BOUNDARY {
			insert_at(&attrs, 2, "CONTAINER")
		}
		if t >= .NODE {
			add_deployment_node(db, NODE_TYPES[int(t) - int(T.NODE)], attrs[:])
		} else if t == .CONTAINER_BOUNDARY {
			add_container_boundary(db, attrs[:])
		} else {
			add_person_or_system_boundary(db, attrs[:])
		}
		if p.types[p.i] == .LBRACE {
			p.i += 1
			expect(p, .NEWLINE) or_return
		} else if p.types[p.i] == .NEWLINE {
			p.i += 1
			expect(p, .LBRACE) or_return
			if p.types[p.i] == .NEWLINE {
				p.i += 1
			}
		} else {
			return false, fail(p, "'NEWLINE', 'LBRACE'")
		}
		return true, nil
	} else if t <= .REL_INDEX {
		// RelIndex takes a sequence number first, which Mermaid ignores.
		if t == .REL_INDEX {
			ordered_remove(&attrs, 0)
		}
		add_rel(db, REL_TYPES[int(t) - int(T.REL)], attrs[:])
	} else if t == .UPDATE_EL_STYLE {
		update_el_style(db, "update_el_style", attrs[:])
	} else if t == .UPDATE_REL_STYLE {
		update_rel_style(db, "update_rel_style", attrs[:])
	} else {
		update_layout_config(db, "update_layout_config", attrs[:])
	}
	return false, nil
}

// Accepts what the parser Jison generates from c4Diagram.jison accepts, and calls the model
// builder in the order its semantic actions do. Boundaries nest through a counter, not recursion.
parse_c4 :: proc(src: string, db: ^C4_Db) -> ^shared.Error {
	p := Parser {
		src    = src,
		tokens = tokenize(src),
		db     = db,
	}

	header := p.types[p.i]
	if header < .C4_CONTEXT || header > .C4_DEPLOYMENT {
		return fail(&p, HEADERS)
	}
	p.i += 1
	expect(&p, .NEWLINE) or_return

	depth := 0
	state := P.Item
	for {
		t := p.types[p.i]
		if state == .AfterOther || state == .AfterDiagram {
			if t == .NEWLINE {
				p.i += 1
				state = .ItemOrEnd
				continue
			}
			if state == .AfterOther && is_diagram(t) {
				state = .Diagram
				continue
			}
		} else if is_diagram(t) {
			if diagram(&p, t) or_return {
				depth += 1
				state = .Diagram
			} else {
				state = .AfterDiagram
			}
			continue
		} else if is_other(t) && state != .Diagram {
			other(&p, t) or_return
			state = .AfterOther
			continue
		} else if state != .ItemOrEnd {
			return fail(&p, "'title', 'accDescription', 'acc_title', 'acc_descr', 'acc_descr_multiline_value', 'PERSON', 'REL'")
		}

		if depth > 0 {
			if t != .RBRACE {
				return fail(&p, "'NEWLINE', 'RBRACE'")
			}
			p.i += 1
			pop_boundary_parse_stack(db)
			depth -= 1
			state = .AfterDiagram
		} else {
			if t != .EOF {
				return fail(&p, "'NEWLINE', 'EOF'")
			}
			p.i += 1
			expect(&p, .END) or_return
			set_c4_type(db, text(&p, 0))
			return nil
		}
	}
}
