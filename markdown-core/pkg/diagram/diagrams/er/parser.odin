// Port of src/diagrams/er/parser.ts.
package diagram_er

import "core:strings"
import shared "../../shared"

// const CARDINALITY = new Map<number, Cardinality>([...]); nil for a type that is not one.
@(private = "file")
cardinality :: proc(t: T) -> Maybe(Cardinality) {
	#partial switch t {
	case .ZERO_OR_ONE:
		return "ZERO_OR_ONE"
	case .ZERO_OR_MORE:
		return "ZERO_OR_MORE"
	case .ONE_OR_MORE:
		return "ONE_OR_MORE"
	case .ONLY_ONE:
		return "ONLY_ONE"
	case .MD_PARENT:
		return "MD_PARENT"
	}
	return nil
}

@(private = "file")
DIRECTIONS := [4]string{"TB", "BT", "RL", "LR"}

@(private = "file")
NAME :: "'UNICODE_TEXT', 'NUM', 'ENTITY_NAME', 'DECIMAL_NUM', 'ENTITY_ONE'"
@(private = "file")
CARDS :: "'ZERO_OR_ONE', 'ZERO_OR_MORE', 'ONE_OR_MORE', 'ONLY_ONE', 'MD_PARENT'"
@(private = "file")
LINE ::
	"'EOF', 'NEWLINE', 'title', 'acc_title', 'acc_descr', 'acc_descr_multiline_value', 'SUBGRAPH', 'direction_tb', " +
	"'direction_bt', 'direction_rl', 'direction_lr', 'CLASSDEF', 'CLASS', 'STYLE', " +
	NAME

@(private = "file")
Frame :: struct {
	id:    string,
	title: string,
	// What Mermaid's grammar hands to addSubGraph: the value of every statement inside. Besides entity
	// names that includes accessibility text and the keywords `style`, `class` and `classDef`.
	list:  [dynamic]Doc_Item,
}

// What the upstream's closures share.
@(private = "file")
Parser :: struct {
	src:    string,
	db:     ^Er_Db,
	types:  []T,
	texts:  []string,
	starts: []int,
	i:      int,
}

parse_er :: proc(src: string, db: ^Er_Db) -> ^shared.Error {
	tokens := tokenize(src)
	p := Parser {
		src    = src,
		db     = db,
		types  = tokens.types[:],
		texts  = tokens.texts[:],
		starts = tokens.starts[:],
	}

	expect(&p, .ER_DIAGRAM) or_return
	// Subgraphs nest on this stack rather than on the call stack; the first frame is the diagram itself.
	frames := make([dynamic]^Frame)
	append(&frames, new_clone(Frame{list = make([dynamic]Doc_Item)}))
	frame := frames[0]
	nested := false

	for {
		t := p.types[p.i]
		#partial switch t {
		case .NEWLINE:
			p.i += 1
		case .EOF:
			p.i += 1
			if nested {
				return fail(&p, strings.concatenate({"'END', ", LINE}))
			}
			return nil
		case .END_KW:
			if !nested {
				return fail(&p, LINE)
			}
			p.i += 1
			id := add_sub_graph(db, frame.id, frame.list[:], frame.title)
			pop(&frames)
			frame = frames[len(frames) - 1]
			nested = len(frames) > 1
			if nested {
				append(&frame.list, id)
			}
		case .SUBGRAPH:
			p.i += 1
			id := entity_name(&p) or_return
			title := id
			if p.types[p.i] == .SQS {
				p.i += 1
				words := make([dynamic]string)
				append(&words, entity_name(&p) or_return)
				for is_name(p.types[p.i]) {
					append(&words, entity_name(&p) or_return)
				}
				title = strings.join(words[:], " ")
				expect(&p, .SQE) or_return
			}
			separator(&p) or_return
			frame = new_clone(Frame{id = id, title = title, list = make([dynamic]Doc_Item)})
			append(&frames, frame)
			nested = true
		case .acc_title:
			p.i += 1
			value := expect(&p, .acc_title_value) or_return
			value = shared.js_trim(value)
			set_acc_title(db, value)
			if nested {
				append(&frame.list, value)
			}
		case .acc_descr:
			p.i += 1
			value := expect(&p, .acc_descr_value) or_return
			value = shared.js_trim(value)
			set_acc_description(db, value)
			if nested {
				append(&frame.list, value)
			}
		case .acc_descr_multiline_value:
			value := shared.js_trim(p.texts[p.i])
			p.i += 1
			set_acc_description(db, value)
			if nested {
				append(&frame.list, value)
			}
		case .direction_tb, .direction_bt, .direction_rl, .direction_lr:
			p.i += 1
			value := DIRECTIONS[int(t) - int(T.direction_tb)]
			if nested {
				append(&frame.list, Dir_Stmt{value})
			} else {
				set_direction(db, value)
			}
		case .CLASSDEF:
			keyword := p.texts[p.i]
			p.i += 1
			ids := id_list(&p) or_return
			styles := styles_opt(&p) or_return
			separator(&p) or_return
			add_class(db, ids, styles) or_return
			if nested {
				append(&frame.list, keyword)
			}
		case .CLASS:
			keyword := p.texts[p.i]
			p.i += 1
			ids := id_list(&p) or_return
			names := id_list(&p) or_return
			set_class(db, ids, names)
			if nested {
				append(&frame.list, keyword)
			}
		case .STYLE:
			keyword := p.texts[p.i]
			p.i += 1
			ids := id_list(&p) or_return
			styles := styles_opt(&p) or_return
			separator(&p) or_return
			add_css_styles(db, ids, styles)
			if nested {
				append(&frame.list, keyword)
			}
		case:
			if !is_name(t) {
				return fail(&p, nested ? strings.concatenate({"'END', ", LINE}) : LINE)
			}
			names := entity_statement(&p) or_return
			if nested {
				for name in names {
					append(&frame.list, name)
				}
			}
		}
	}
}

@(private = "file")
fail :: proc(p: ^Parser, expected: string) -> ^shared.Error {
	t := p.types[p.i]
	at := shared.utf16_index(p.src, p.starts[p.i])
	if t == .ERROR {
		return shared.syntax_error("er", p.src, at, "", true)
	}
	return shared.syntax_error(
		"er",
		p.src,
		at,
		strings.concatenate({"Expecting ", expected, ", got '", t == .CHAR ? p.texts[p.i] : TOKEN_NAMES[t], "'"}),
	)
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
separator :: proc(p: ^Parser) -> ^shared.Error {
	t := p.types[p.i]
	if t != .NEWLINE && t != .SEMI && t != .EOF {
		return fail(p, "'EOF', 'NEWLINE', 'SEMI'")
	}
	p.i += 1
	return nil
}

@(private = "file")
is_name :: proc(t: T) -> bool {
	return t == .UNICODE_TEXT || t == .ENTITY_NAME || t == .NUM || t == .DECIMAL_NUM || t == .ENTITY_ONE
}

@(private = "file")
entity_name :: proc(p: ^Parser) -> (string, ^shared.Error) {
	t := p.types[p.i]
	if !is_name(t) {
		return "", fail(p, NAME)
	}
	text := p.texts[p.i]
	p.i += 1
	return t == .ENTITY_NAME ? text[1:len(text) - 1] : text, nil
}

@(private = "file")
id_list :: proc(p: ^Parser) -> ([]string, ^shared.Error) {
	ids := make([dynamic]string)
	for {
		t := p.types[p.i]
		if t != .UNICODE_TEXT && t != .STYLE_TEXT {
			return nil, fail(p, "'UNICODE_TEXT', 'STYLE_TEXT'")
		}
		append(&ids, p.texts[p.i])
		p.i += 1
		if p.types[p.i] != .COMMA {
			return ids[:], nil
		}
		p.i += 1
	}
}

@(private = "file")
is_style_component :: proc(t: T) -> bool {
	return t == .STYLE_TEXT || t == .NUM || t == .COLON || t == .BRKT
}

@(private = "file")
styles_opt :: proc(p: ^Parser) -> ([]string, ^shared.Error) {
	styles := make([dynamic]string)
	for {
		if !is_style_component(p.types[p.i]) {
			return nil, fail(p, "'STYLE_TEXT', 'COLON', 'NUM', 'BRKT'")
		}
		b := strings.builder_make()
		strings.write_string(&b, p.texts[p.i])
		p.i += 1
		for is_style_component(p.types[p.i]) {
			strings.write_string(&b, p.texts[p.i])
			p.i += 1
		}
		append(&styles, strings.to_string(b))
		if p.types[p.i] != .COMMA {
			return styles[:], nil
		}
		p.i += 1
	}
}

@(private = "file")
rel_spec :: proc(p: ^Parser) -> (Rel_Spec, ^shared.Error) {
	card_b := cardinality(p.types[p.i]).?
	p.i += 1
	r := p.types[p.i]
	if r != .IDENTIFYING && r != .NON_IDENTIFYING {
		return {}, fail(p, "'NON_IDENTIFYING', 'IDENTIFYING'")
	}
	rel_type: Identification = r == .IDENTIFYING ? "IDENTIFYING" : "NON_IDENTIFYING"
	p.i += 1
	card_a, ok := cardinality(p.types[p.i]).?
	if !ok {
		return {}, fail(p, CARDS)
	}
	p.i += 1
	return {card_a, rel_type, card_b}, nil
}

@(private = "file")
role :: proc(p: ^Parser) -> (string, ^shared.Error) {
	t := p.types[p.i]
	if t != .WORD && t != .ENTITY_NAME && t != .UNICODE_TEXT {
		return "", fail(p, "'UNICODE_TEXT', 'ENTITY_NAME', 'WORD'")
	}
	text := p.texts[p.i]
	p.i += 1
	return t == .UNICODE_TEXT ? text : text[1:len(text) - 1], nil
}

@(private = "file")
is_char :: proc(p: ^Parser, ch: string) -> bool {
	return p.types[p.i] == .CHAR && p.texts[p.i] == ch
}

// Returns the attributes last to first, as Mermaid's right-recursive rule builds them.
@(private = "file")
attributes :: proc(p: ^Parser) -> (out: []Parsed_Attribute, err: ^shared.Error) {
	list := make([dynamic]Parsed_Attribute)
	for {
		type := expect(p, .ATTRIBUTE_WORD) or_return
		if is_char(p, "?") {
			type = strings.concatenate({type, p.texts[p.i]})
			p.i += 1
		}
		if p.types[p.i] != .ATTRIBUTE_WORD {
			return nil, fail(p, strings.has_suffix(type, "?") ? "'ATTRIBUTE_WORD'" : "'ATTRIBUTE_WORD', '?'")
		}
		attribute := Parsed_Attribute {
			type = type,
			name = p.texts[p.i],
		}
		p.i += 1
		if p.types[p.i] == .ATTRIBUTE_KEY {
			keys := make([dynamic]string)
			append(&keys, p.texts[p.i])
			p.i += 1
			for is_char(p, ",") {
				p.i += 1
				key := expect(p, .ATTRIBUTE_KEY) or_return
				append(&keys, key)
			}
			attribute.keys = keys[:]
		}
		if p.types[p.i] == .COMMENT {
			text := p.texts[p.i]
			attribute.comment = text[1:len(text) - 1]
			p.i += 1
		}
		append(&list, attribute)
		if p.types[p.i] == .BLOCK_STOP {
			break
		}
	}
	// list.reverse()
	for a, b := 0, len(list) - 1; a < b; a, b = a + 1, b - 1 {
		list[a], list[b] = list[b], list[a]
	}
	return list[:], nil
}

// Parses an optional `{ ... }` block; nil when there is none or it is empty.
@(private = "file")
block :: proc(p: ^Parser) -> (out: Maybe([]Parsed_Attribute), err: ^shared.Error) {
	if p.types[p.i] != .BLOCK_START {
		return nil, nil
	}
	p.i += 1
	if p.types[p.i] == .BLOCK_STOP {
		p.i += 1
		return nil, nil
	}
	list := attributes(p) or_return
	p.i += 1
	return list, nil
}

@(private = "file")
entity_statement :: proc(p: ^Parser) -> (out: []string, err: ^shared.Error) {
	db := p.db
	a := entity_name(p) or_return
	t := p.types[p.i]
	if t == .SQS {
		p.i += 1
		alias := entity_name(p) or_return
		expect(p, .SQE) or_return
		classes: Maybe([]string)
		if p.types[p.i] == .STYLE_SEPARATOR {
			p.i += 1
			classes = id_list(p) or_return
		}
		attrs := block(p) or_return
		add_entity(db, a, alias)
		if list, ok := attrs.?; ok {
			add_attributes(db, a, list)
		}
		if class_list, ok := classes.?; ok {
			set_class(db, []string{a}, class_list)
		}
		return slice_of(a), nil
	}
	classes: Maybe([]string)
	if t == .STYLE_SEPARATOR {
		p.i += 1
		classes = id_list(p) or_return
		t = p.types[p.i]
	}
	if cardinality(t) != nil {
		spec := rel_spec(p) or_return
		b := entity_name(p) or_return
		classes_b: Maybe([]string)
		if p.types[p.i] == .STYLE_SEPARATOR {
			p.i += 1
			classes_b = id_list(p) or_return
		}
		expect(p, .COLON) or_return
		label := role(p) or_return
		add_entity(db, a)
		add_entity(db, b)
		add_relationship(db, a, label, b, spec)
		if class_list, ok := classes.?; ok {
			set_class(db, []string{a}, class_list)
		}
		if class_list, ok := classes_b.?; ok {
			set_class(db, []string{b}, class_list)
		}
		pair := make([]string, 2)
		pair[0] = a
		pair[1] = b
		return pair, nil
	}
	attrs := block(p) or_return
	add_entity(db, a)
	if list, ok := attrs.?; ok {
		add_attributes(db, a, list)
	}
	if class_list, ok := classes.?; ok {
		set_class(db, []string{a}, class_list)
	}
	return slice_of(a), nil
}

@(private = "file")
slice_of :: proc(a: string) -> []string {
	one := make([]string, 1)
	one[0] = a
	return one
}
