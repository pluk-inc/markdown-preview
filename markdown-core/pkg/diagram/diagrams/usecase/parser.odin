// Port of src/diagrams/usecase/parser.ts.
package diagram_usecase

import "core:strings"
import shared "../../shared"

// Mermaid parses use case diagrams with a Chevrotain parser, which decides each choice by looking
// at most three tokens ahead and reports the first token that fits nowhere. This parser makes the
// same decisions from the same lookahead, so it accepts the same text and names the same token in
// its errors. It builds the model directly, where Mermaid builds a syntax tree and then visits it.
//
// The upstream throws; each procedure here that can fail returns the error last, for its caller
// to return.

@(private = "file")
LINE :: 1
@(private = "file")
RELATION :: 2
@(private = "file")
STYLE_PART :: 4
@(private = "file")
FOLLOWS_NAME :: 8
@(private = "file")
BOUNDARY_LINE :: 16
@(private = "file")
CLOSES_LABEL :: 32
@(private = "file")
METADATA_FIRST :: 64

@(private = "file")
ARROWS :: "DEPENDENCY_ARROW|GENERALIZATION|FORWARD_SOLID|BACKWARD_SOLID|MARKERLESS_SOLID|FORWARD_CIRCLE|BACKWARD_CIRCLE|FORWARD_CROSS|BACKWARD_CROSS"
@(private = "file")
NAMES :: "IDENTIFIER|PLAIN_STRING|MARKDOWN_STRING"
@(private = "file")
LABELS :: "PLAIN_STRING|MARKDOWN_STRING|LABEL_TEXT"
@(private = "file")
STATEMENTS :: "ACC_TITLE_LINE|ACC_DESCR_LINE|ACC_DESCR_BLOCK|DIRECTION|ACTOR|SYSTEM_BOUNDARY|NOTE|JSON_DECLARATION_START|CLASS_DEF|CLASS|STYLE"
@(private = "file")
STYLE_PARTS :: "WORD|PLAIN_STRING|NUMBER|HASH_COLOR|CSS_IDENTIFIER|CSS_ESCAPED_COMMA|DASH|DOT|PERCENT|CSS_PUNCTUATION|COLON|LPAREN|RPAREN|LBRACKET|RBRACKET|LBRACE|RBRACE|AT|MARKERLESS_SOLID"

// The upstream fills this table when its module loads:
//
//   flag(`NEWLINE|COMMENT|${STATEMENTS}|${NAMES}`, LINE);
//   flag(`IDENTIFIER|${ARROWS}`, RELATION);
//   flag(STYLE_PARTS, STYLE_PART);
//   flag(`STEREOTYPE_START|CLASS_SEPARATOR|IDENTIFIER|${ARROWS}|NEWLINE|EOF`, FOLLOWS_NAME);
//   flag(`NEWLINE|COMMENT|ACTOR|${NAMES}`, BOUNDARY_LINE);
//   flag('FORWARD_SOLID|MARKERLESS_SOLID|FORWARD_CIRCLE|FORWARD_CROSS', CLOSES_LABEL);
//   flag('NEWLINE|IDENTIFIER|PLAIN_STRING|RBRACE', METADATA_FIRST);
//
// where WORD is a category: every keyword and IDENTIFIER. The port writes the table out.
@(private = "file", rodata)
FLAGS := #partial [T]u8 {
	.EOF                    = FOLLOWS_NAME,
	.USECASE                = STYLE_PART,
	.ACTOR                  = LINE | STYLE_PART | BOUNDARY_LINE,
	.SYSTEM_BOUNDARY        = LINE | STYLE_PART,
	.END                    = STYLE_PART,
	.DIRECTION              = LINE | STYLE_PART,
	.TD                     = STYLE_PART,
	.TB                     = STYLE_PART,
	.BT                     = STYLE_PART,
	.LR                     = STYLE_PART,
	.RL                     = STYLE_PART,
	.NOTE                   = LINE | STYLE_PART,
	.FOR                    = STYLE_PART,
	.JSON                   = STYLE_PART,
	.CLASS_DEF              = LINE | STYLE_PART,
	.CLASS                  = LINE | STYLE_PART,
	.STYLE                  = LINE | STYLE_PART,
	.INCLUDE                = STYLE_PART,
	.EXTEND                 = STYLE_PART,
	.TRUE                   = STYLE_PART,
	.FALSE                  = STYLE_PART,
	.IDENTIFIER             = LINE | RELATION | STYLE_PART | FOLLOWS_NAME | BOUNDARY_LINE | METADATA_FIRST,
	.NUMBER                 = STYLE_PART,
	.AT                     = STYLE_PART,
	.COLON                  = STYLE_PART,
	.HASH_COLOR             = STYLE_PART,
	.CSS_IDENTIFIER         = STYLE_PART,
	.CSS_ESCAPED_COMMA      = STYLE_PART,
	.DASH                   = STYLE_PART,
	.DOT                    = STYLE_PART,
	.PERCENT                = STYLE_PART,
	.CSS_PUNCTUATION        = STYLE_PART,
	.PLAIN_STRING           = LINE | STYLE_PART | BOUNDARY_LINE | METADATA_FIRST,
	.MARKDOWN_STRING        = LINE | BOUNDARY_LINE,
	.COMMENT                = LINE | BOUNDARY_LINE,
	.NEWLINE                = LINE | FOLLOWS_NAME | BOUNDARY_LINE | METADATA_FIRST,
	.ACC_DESCR_BLOCK        = LINE,
	.ACC_TITLE_LINE         = LINE,
	.ACC_DESCR_LINE         = LINE,
	.JSON_DECLARATION_START = LINE,
	.GENERALIZATION         = RELATION | FOLLOWS_NAME,
	.DEPENDENCY_ARROW       = RELATION | FOLLOWS_NAME,
	.STEREOTYPE_START       = FOLLOWS_NAME,
	.CLASS_SEPARATOR        = FOLLOWS_NAME,
	.FORWARD_SOLID          = RELATION | FOLLOWS_NAME | CLOSES_LABEL,
	.BACKWARD_SOLID         = RELATION | FOLLOWS_NAME,
	.FORWARD_CIRCLE         = RELATION | FOLLOWS_NAME | CLOSES_LABEL,
	.BACKWARD_CIRCLE        = RELATION | FOLLOWS_NAME,
	.FORWARD_CROSS          = RELATION | FOLLOWS_NAME | CLOSES_LABEL,
	.BACKWARD_CROSS         = RELATION | FOLLOWS_NAME,
	.MARKERLESS_SOLID       = RELATION | STYLE_PART | FOLLOWS_NAME | CLOSES_LABEL,
	.LBRACE                 = STYLE_PART,
	.RBRACE                 = STYLE_PART | METADATA_FIRST,
	.LBRACKET               = STYLE_PART,
	.RBRACKET               = STYLE_PART,
	.LPAREN                 = STYLE_PART,
	.RPAREN                 = STYLE_PART,
}


@(private = "file")
FORBIDDEN := [?]string{"allowmixing", "newpage", "package", "rectangle", "skinparam"}

@(private = "file")
Item :: struct {
	id:              string,
	label:           Draft_Label,
	span:            Span,
	generated:       bool,
	shape:           Maybe(Use_Case_Shape),
	metadata:        Maybe([]Draft_Property),
	stereotype:      Maybe(string),
	stereotype_span: Maybe(Span),
	classes:         [dynamic]string,
	class_spans:     [dynamic]Span,
	// Whether this mention says something about the element, and so declares it.
	explicit:        bool,
	node_span:       Span,
}

@(private = "file")
Tail :: struct {
	explicit_id:      Maybe(string),
	explicit_id_span: Maybe(Span),
	type:             Relationship_Type,
	arrow_type:       Arrow,
	label:            Maybe(Draft_Label),
	minlen:           f64,
	target:           Item,
	span:             Span,
}

// The upstream's module state, one for each thread.
@(private = "file", thread_local)
src: string
@(private = "file", thread_local)
types: []T
@(private = "file", thread_local)
starts: []int
@(private = "file", thread_local)
ends: []int
@(private = "file", thread_local)
p: int
// Where the last token before the most recent line end stops, which is where its statement stops.
@(private = "file", thread_local)
last_end: int
@(private = "file", thread_local)
drafts: Drafts
@(private = "file", thread_local)
parent: ^Draft_Boundary
@(private = "file", thread_local)
pending_json: [dynamic]Pending_Json
@(private = "file", thread_local)
edge_count: int
@(private = "file", thread_local)
note_count: int

@(private = "file")
Pending_Json :: struct {
	json:    ^Draft_Json,
	literal: int,
}

@(private = "file")
image :: proc(k: int) -> string {
	return src[starts[k]:ends[k]]
}

@(private = "file")
span :: proc(k: int) -> Span {
	return {starts[k], ends[k]}
}

@(private = "file")
fail :: proc(detail: string) -> ^shared.Error {
	line, column := line_column(src, starts[p])
	return shared.new_error(
		strings.concatenate({"Error parsing usecase diagram: ", detail, " at ", location_text(src, starts[p], ends[p])}),
		.Syntax,
		{type = "usecase", line = line, column = column},
	)
}

@(private = "file")
mismatch :: proc(name: string) -> ^shared.Error {
	return fail(strings.concatenate({"Expecting token of type --> ", name, " <-- but found --> '", image(p), "' <--"}))
}

@(private = "file")
expect :: proc(type: T) -> (k: int, err: ^shared.Error) {
	if types[p] != type {
		return p, mismatch(TOKEN_NAMES[type])
	}
	p += 1
	return p - 1, nil
}

// Chevrotain lists every token sequence that would have been accepted.
@(private = "file")
no_alternative :: proc(expected: string) -> ^shared.Error {
	b := strings.builder_make()
	strings.write_string(&b, "Expecting: one of these possible Token sequences:")
	expected := expected
	i := 0
	for sequence in strings.split_iterator(&expected, "|") {
		i += 1
		strings.write_string(&b, "\n  ")
		strings.write_int(&b, i)
		strings.write_string(&b, ". [")
		strings.write_string(&b, sequence)
		strings.write_byte(&b, ']')
	}
	strings.write_string(&b, "\nbut found: '")
	strings.write_string(&b, image(p))
	strings.write_byte(&b, '\'')
	return fail(strings.to_string(b))
}

@(private = "file")
statement_sequences :: proc() -> string {
	NEXT :: [4]string{"NEWLINE", "IDENTIFIER", "PLAIN_STRING", "RBRACE"}
	FOLLOWS :: "STEREOTYPE_START|CLASS_SEPARATOR|IDENTIFIER|" + ARROWS + "|NEWLINE|EOF"
	names := [3]string{"IDENTIFIER", "PLAIN_STRING", "MARKDOWN_STRING"}
	b := strings.builder_make()
	strings.write_string(&b, STATEMENTS)
	metadata :: proc(b: ^strings.Builder, names: [3]string) {
		for name in names {
			for next in NEXT {
				strings.write_byte(b, '|')
				strings.write_string(b, name)
				strings.write_string(b, ", METADATA_START, ")
				strings.write_string(b, next)
			}
		}
	}
	metadata(&b, names)
	for name, i in names {
		follows := FOLLOWS
		if i == 0 {
			follows = "LPAREN|LBRACKET|" + FOLLOWS
		}
		for next in strings.split_iterator(&follows, "|") {
			strings.write_byte(&b, '|')
			strings.write_string(&b, name)
			strings.write_string(&b, ", ")
			strings.write_string(&b, next)
		}
	}
	metadata(&b, names)
	return strings.to_string(b)
}

@(private = "file")
is_word :: proc "contextless" (type: T) -> bool {
	return type >= .USECASE && type <= .IDENTIFIER
}

@(private = "file")
is_label_text :: proc "contextless" (type: T) -> bool {
	return type >= .USECASE && type <= .LABEL_SYMBOL
}

@(private = "file")
line_end :: proc() -> ^shared.Error {
	last_end = ends[p - 1]
	if types[p] == .NEWLINE {
		p += 1
	} else if types[p] != .EOF {
		return no_alternative("NEWLINE|EOF")
	}
	return nil
}

// The text of a name or string token, without its quotes.
@(private = "file")
content :: proc(k: int) -> Span {
	trim := types[k] == .MARKDOWN_STRING ? 2 : types[k] == .PLAIN_STRING ? 1 : 0
	return {starts[k] + trim, ends[k] - trim}
}

@(private = "file")
token_label :: proc(k: int) -> Draft_Label {
	at := content(k)
	return {text = src[at[0]:at[1]], type = types[k] == .MARKDOWN_STRING ? .Markdown : .Text, span = at}
}

// `label.replace(/\W/g, '_')`: one `_` for each UTF-16 unit that is not a word character.
generated_id :: proc(label: string) -> string {
	b := strings.builder_make(0, len(label))
	for i := 0; i < len(label); {
		c := label[i]
		if (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '_' {
			strings.write_byte(&b, c)
			i += 1
			continue
		}
		w := shared.width_at(label, i)
		strings.write_string(&b, w == 4 ? "__" : "_")
		i += w
	}
	return strings.to_string(b)
}

// An unquoted label runs to the next delimiter and is taken from the source as written.
@(private = "file")
label :: proc() -> (out: Draft_Label, err: ^shared.Error) {
	type := types[p]
	if type == .PLAIN_STRING || type == .MARKDOWN_STRING {
		p += 1
		return token_label(p - 1), nil
	}
	if !is_label_text(type) {
		return {}, no_alternative(LABELS)
	}
	first := p
	for is_label_text(types[p]) {
		p += 1
	}
	at := Span{starts[first], ends[p - 1]}
	return {text = src[at[0]:at[1]], type = .Text, span = at}, nil
}

@(private = "file")
is_key :: proc "contextless" (type: T) -> bool {
	return type == .IDENTIFIER || type == .PLAIN_STRING
}

@(private = "file")
property :: proc() -> (out: Draft_Property, err: ^shared.Error) {
	key := p
	if !is_key(types[p]) {
		return {}, no_alternative("IDENTIFIER|PLAIN_STRING")
	}
	p += 1
	expect(.COLON) or_return
	value := p
	type := types[p]
	if !is_key(type) && type != .TRUE && type != .FALSE {
		return {}, no_alternative("IDENTIFIER|PLAIN_STRING|TRUE|FALSE")
	}
	p += 1
	key_span := content(key)
	value_span := content(value)
	v: Property_Value
	#partial switch type {
	case .TRUE:
		v = true
	case .FALSE:
		v = false
	case:
		v = src[value_span[0]:value_span[1]]
	}
	return {
			key = src[key_span[0]:key_span[1]],
			value = v,
			span = {starts[key], ends[value]},
			key_span = key_span,
			value_span = value_span,
		},
		nil
}

// Whether another property follows. A comma or line breaks before the closing brace do not count,
// but Chevrotain looks only three tokens ahead, so a comma and two line breaks, or three line
// breaks, are taken for a separator and the brace after them is then an error.
@(private = "file")
separator_ahead :: proc() -> bool {
	a := types[p]
	b := types[p + 1]
	c := types[p + 2]
	if a == .COMMA {
		return is_key(b) || (b == .NEWLINE && (c == .NEWLINE || is_key(c)))
	}
	if a != .NEWLINE {
		return false
	}
	return b == .COMMA || is_key(b) || (b == .NEWLINE && (c == .NEWLINE || c == .COMMA || is_key(c)))
}

@(private = "file")
metadata :: proc() -> (out: []Draft_Property, err: ^shared.Error) {
	expect(.METADATA_START) or_return
	properties := make([dynamic]Draft_Property)
	for types[p] == .NEWLINE {
		p += 1
	}
	if is_key(types[p]) {
		append(&properties, property() or_return)
		for separator_ahead() {
			if types[p] == .COMMA {
				p += 1
			} else {
				for types[p] == .NEWLINE {
					p += 1
				}
				if types[p] == .COMMA {
					p += 1
				}
			}
			for types[p] == .NEWLINE {
				p += 1
			}
			append(&properties, property() or_return)
		}
		if types[p] == .COMMA {
			p += 1
		}
		for types[p] == .NEWLINE {
			p += 1
		}
	}
	expect(.RBRACE) or_return
	return properties[:], nil
}

@(private = "file")
occurrences :: proc(properties: []Draft_Property) -> []Metadata_Occurrence {
	out := make([]Metadata_Occurrence, len(properties))
	for property, i in properties {
		out[i] = {
			key        = property.key,
			span       = property.span,
			key_span   = property.key_span,
			value_span = property.value_span,
		}
	}
	return out
}

@(private = "file")
class_suffix :: proc(classes: ^[dynamic]string, spans: ^[dynamic]Span) -> ^shared.Error {
	for {
		p += 1
		id := expect(.IDENTIFIER) or_return
		append(classes, image(id))
		append(spans, span(id))
		if types[p] != .COMMA {
			break
		}
	}
	return nil
}

// An id with an optional label in parentheses or brackets, or a string that stands for both.
@(private = "file")
name :: proc(brackets: bool) -> (item: Item, err: ^shared.Error) {
	k := p
	type := types[p]
	item = Item {
		id          = "",
		span        = content(k),
		generated   = type != .IDENTIFIER,
		classes     = make([dynamic]string),
		class_spans = make([dynamic]Span),
		explicit    = false,
		node_span   = {0, 0},
	}
	if type == .IDENTIFIER {
		p += 1
		item.id = image(k)
		open := types[p]
		if open == .LPAREN || (brackets && open == .LBRACKET) {
			p += 1
			item.label = label() or_return
			expect(open == .LPAREN ? .RPAREN : .RBRACKET) or_return
			item.shape = open == .LPAREN ? .Ellipse : .Rect
		} else {
			item.label = token_label(k)
		}
	} else if type == .PLAIN_STRING || type == .MARKDOWN_STRING {
		p += 1
		item.label = token_label(k)
		item.id = generated_id(item.label.text)
	} else {
		return item, no_alternative(NAMES)
	}
	return item, nil
}

@(private = "file")
element :: proc(actor: bool) -> (item: Item, err: ^shared.Error) {
	first := p
	item = name(!actor) or_return
	if actor {
		item.shape = nil
	}
	if types[p] == .METADATA_START {
		item.metadata = metadata() or_return
	}
	if types[p] == .STEREOTYPE_START {
		p += 1
		text := expect(.STEREOTYPE_TEXT) or_return
		expect(.STEREOTYPE_END) or_return
		item.stereotype = shared.js_trim(image(text))
		item.stereotype_span = span(text)
	}
	if types[p] == .CLASS_SEPARATOR {
		class_suffix(&item.classes, &item.class_spans) or_return
	}
	item.explicit = item.shape != nil || item.metadata != nil || (item.stereotype.? or_else "") != ""
	item.node_span = {starts[first], ends[p - 1]}
	return item, nil
}

@(private = "file")
draft :: proc(item: ^Item, kind: Symbol_Kind) -> ^Draft_Element {
	d := new(Draft_Element)
	d^ = {
		id         = item.id,
		kind       = kind,
		label      = item.label,
		span       = item.span,
		generated  = item.generated,
		parent     = parent,
		shape      = item.shape,
		metadata   = item.metadata,
		stereotype = item.stereotype,
		classes    = item.classes[:],
	}
	return d
}

@(private = "file")
endpoint :: proc(item: ^Item, declares: bool) -> Draft_Endpoint {
	return {
		id = item.id,
		label = item.label,
		span = item.span,
		generated = item.generated,
		declares = declares,
		classed = len(item.classes) > 0,
	}
}

@(private = "file")
occurrence :: proc(item: ^Item, defines: bool) -> Node_Occurrence {
	out := Node_Occurrence {
		id         = item.id,
		span       = item.node_span,
		id_span    = item.span,
		label_span = item.label.span,
	}
	if defines {
		out.defines = true
	}
	if s, ok := item.stereotype_span.?; ok {
		out.stereotype_span = s
	}
	if m, ok := item.metadata.?; ok {
		out.metadata = occurrences(m)
	}
	if len(item.class_spans) > 0 {
		out.class_spans = item.class_spans[:]
	}
	return out
}

// Whether a label and then one of the operators that can close it come next.
@(private = "file")
labeled_right :: proc(closers: u8) -> bool {
	if types[p] < .USECASE || types[p] > .MARKDOWN_STRING {
		return false
	}
	for k := p + 1;; k += 1 {
		type := types[k]
		if type == .MARKERLESS_SOLID || (FLAGS[type] & closers) != 0 {
			return true
		}
		if type < .USECASE || type > .MARKDOWN_STRING {
			return false
		}
	}
}

// Each dash beyond the second asks for one more rank between the two ends.
@(private = "file")
minimum_length :: proc(k: int) -> f64 {
	dashes := ends[k] - starts[k] - (types[k] == .MARKERLESS_SOLID ? 0 : 1)
	return f64(max(1, dashes - 1))
}

@(private = "file")
relation_tail :: proc() -> (tail: Tail, err: ^shared.Error) {
	first := p
	tail = Tail {
		type       = .Association,
		arrow_type = .SOLID_ARROW,
		minlen     = 1,
	}
	if types[p] == .IDENTIFIER && types[p + 1] == .AT {
		tail.explicit_id = image(p)
		tail.explicit_id_span = span(p)
		p += 2
	}
	k := p
	type := types[p]
	p += 1
	#partial switch type {
	case .DEPENDENCY_ARROW:
		expect(.COLON) or_return
		if types[p] != .INCLUDE && types[p] != .EXTEND {
			return tail, no_alternative("INCLUDE|EXTEND")
		}
		tail.type = types[p] == .INCLUDE ? .Include : .Extend
		tail.label = Draft_Label {
			text = RELATIONSHIP_TYPE_NAMES[tail.type],
			type = .Text,
			span = span(p),
		}
		p += 1
	case .GENERALIZATION:
		tail.type = .Generalization
	case .FORWARD_SOLID:
		tail.minlen = minimum_length(k)
	case .BACKWARD_SOLID:
		tail.arrow_type = .BACK_ARROW
		// Only the shortest operator can open a label: `A <-- label -- B`.
		if ends[k] - starts[k] == 3 && labeled_right(0) {
			tail.label = label() or_return
			tail.minlen = minimum_length(expect(.MARKERLESS_SOLID) or_return)
		} else {
			tail.minlen = minimum_length(k)
		}
	case .MARKERLESS_SOLID:
		tail.arrow_type = .LINE_SOLID
		if ends[k] - starts[k] == 2 && labeled_right(CLOSES_LABEL) {
			tail.label = label() or_return
			close := types[p]
			if close == .FORWARD_SOLID {
				tail.arrow_type = .SOLID_ARROW
			} else if close == .FORWARD_CIRCLE {
				tail.arrow_type = .CIRCLE_ARROW
			} else if close == .FORWARD_CROSS {
				tail.arrow_type = .CROSS_ARROW
			} else if close != .MARKERLESS_SOLID {
				return tail, no_alternative("FORWARD_SOLID|MARKERLESS_SOLID|FORWARD_CIRCLE|FORWARD_CROSS")
			}
			if tail.arrow_type == .SOLID_ARROW || tail.arrow_type == .LINE_SOLID {
				tail.minlen = minimum_length(p)
			}
			p += 1
		} else {
			tail.minlen = minimum_length(k)
		}
	case .FORWARD_CIRCLE:
		tail.arrow_type = .CIRCLE_ARROW
	case .FORWARD_CROSS:
		tail.arrow_type = .CROSS_ARROW
	case .BACKWARD_CIRCLE, .BACKWARD_CROSS:
		tail.arrow_type = type == .BACKWARD_CIRCLE ? .CIRCLE_ARROW_REVERSED : .CROSS_ARROW_REVERSED
		if labeled_right(0) {
			tail.label = label() or_return
			expect(.MARKERLESS_SOLID) or_return
		}
	case:
		p -= 1
		return tail, no_alternative(ARROWS)
	}
	tail.target = element(false) or_return
	tail.span = {starts[first], ends[p - 1]}
	return tail, nil
}

@(private = "file")
statement :: proc(kind: Statement_Kind) -> ^Graph_Statement {
	s := new(Graph_Statement)
	s.kind = kind
	return s
}

@(private = "file")
relationship :: proc(source: ^Item, declaration: bool, tail: ^Tail, nodes: ^[dynamic]Node_Occurrence) -> ^Graph_Statement {
	target := &tail.target
	if target.explicit {
		append(&drafts.elements, draft(target, .Usecase))
	}
	append(
		&drafts.relationships,
		Draft_Relationship {
			source = endpoint(source, declaration),
			target = endpoint(target, target.explicit),
			span = tail.span,
			id = tail.explicit_id,
			id_span = tail.explicit_id_span,
			type = tail.type,
			arrow_type = tail.arrow_type,
			label = tail.label,
			minlen = tail.minlen,
		},
	)
	append(nodes, occurrence(target, target.explicit))
	out := statement(.Edge)
	out.nodes = nodes[:]
	edges := make([]Edge_Occurrence, 1)
	id, explicit := tail.explicit_id.?
	if !explicit {
		id = strings.concatenate({"edge-", shared.js_int(edge_count)})
		edge_count += 1
	}
	edges[0] = {
		id   = id,
		span = out.span,
	}
	if s, ok := tail.explicit_id_span.?; ok {
		edges[0].id_span = s
	}
	if l, ok := tail.label.?; ok {
		edges[0].label_span = l.span
	}
	out.edges = edges
	return out
}

@(private = "file")
declaration :: proc(nodes: []Node_Occurrence) -> ^Graph_Statement {
	out := statement(.Node)
	out.nodes = nodes
	return out
}

// `actor A, B` declares several actors; at the top level `actor A --> B` declares one and relates it.
@(private = "file")
actors :: proc(top: bool) -> (out: ^Graph_Statement, err: ^shared.Error) {
	p += 1
	items := make([dynamic]Item)
	append(&items, element(true) or_return)
	tail: Maybe(Tail)
	if types[p] == .COMMA {
		for {
			p += 1
			append(&items, element(true) or_return)
			if types[p] != .COMMA {
				break
			}
		}
	} else if top && (FLAGS[types[p]] & RELATION) != 0 {
		tail = relation_tail() or_return
	}
	line_end() or_return
	for &item in items {
		append(&drafts.elements, draft(&item, .Actor))
	}
	nodes := make([dynamic]Node_Occurrence, 0, len(items) + 1)
	for &item in items {
		append(&nodes, occurrence(&item, true))
	}
	if t, ok := &tail.?; ok {
		return relationship(&items[0], true, t, &nodes), nil
	}
	return declaration(nodes[:]), nil
}

@(private = "file")
entity :: proc(top: bool) -> (out: ^Graph_Statement, err: ^shared.Error) {
	source := element(false) or_return
	tail: Maybe(Tail)
	if top && (FLAGS[types[p]] & RELATION) != 0 {
		tail = relation_tail() or_return
	}
	line_end() or_return
	if tail == nil {
		source.explicit = true
		if source.shape == nil {
			source.shape = .Ellipse
		}
	}
	if source.explicit {
		append(&drafts.elements, draft(&source, .Usecase))
	}
	nodes := make([dynamic]Node_Occurrence, 0, 2)
	append(&nodes, occurrence(&source, source.explicit))
	if t, ok := &tail.?; ok {
		return relationship(&source, source.explicit, t, &nodes), nil
	}
	return declaration(nodes[:]), nil
}

@(private = "file")
boundary :: proc() -> (result: ^Graph_Statement, err: ^shared.Error) {
	p += 1
	named := name(true) or_return
	inline: Maybe([]Draft_Property)
	if types[p] == .METADATA_START {
		inline = metadata() or_return
	}
	if types[p] == .CLASS_SEPARATOR {
		class_suffix(&named.classes, &named.class_spans) or_return
	}
	// The upstream makes the group before the suffix, with the same array of classes, which the
	// suffix then fills: the port makes it after.
	group := new(Draft_Boundary)
	group^ = {
		id        = named.id,
		label     = named.label,
		span      = named.span,
		generated = named.generated,
		classes   = named.classes[:],
	}
	line_end() or_return
	append(&drafts.boundaries, group)
	parent = group
	children := make([dynamic]^Graph_Statement)
	for (FLAGS[types[p]] & BOUNDARY_LINE) != 0 {
		append(&children, line(false) or_return)
	}
	parent = nil
	end := expect(.END) or_return
	line_end() or_return
	out := statement(.Group)
	out.group = group.id
	out.id_span = group.span
	out.title_span = group.label.span
	out.end_span = span(end)
	out.class_spans = named.class_spans[:]
	if len(children) > 0 {
		out.children = children[:]
	}
	if properties, ok := inline.?; ok {
		out.metadata = occurrences(properties)
		append(&drafts.metadata, Draft_Metadata{target = group.id, span = group.span, properties = properties, statement = out})
	}
	return out, nil
}

@(private = "file")
style :: proc() -> (value: string, err: ^shared.Error) {
	first := p
	type := types[p]
	if is_word(type) || type == .CSS_IDENTIFIER {
		p += 1
	} else if type == .MARKERLESS_SOLID {
		p += 1
		if !is_word(types[p]) {
			return "", mismatch("WORD")
		}
		p += 1
	} else {
		return "", no_alternative("WORD|CSS_IDENTIFIER|MARKERLESS_SOLID")
	}
	expect(.COLON) or_return
	if (FLAGS[types[p]] & STYLE_PART) == 0 {
		parts, _ := strings.replace_all(STYLE_PARTS, "|", "] ,[")
		return "", fail(
			strings.concatenate(
				{
					"Expecting: expecting at least one iteration which starts with one of these possible Token sequences::\n  <[",
					parts,
					"]>\nbut found: '",
					image(p),
					"'",
				},
			),
		)
	}
	for (FLAGS[types[p]] & STYLE_PART) != 0 {
		p += 1
	}
	// The value is taken from the source, so the spaces inside `1px solid red` survive.
	value, _ = strings.replace_all(src[starts[first]:ends[p - 1]], "\\,", ",")
	return value, nil
}

@(private = "file")
styles :: proc() -> (result: []string, err: ^shared.Error) {
	out := make([dynamic]string)
	append(&out, style() or_return)
	for types[p] == .COMMA {
		p += 1
		append(&out, style() or_return)
	}
	return out[:], nil
}

@(private = "file")
identifiers :: proc() -> (result: []int, err: ^shared.Error) {
	out := make([dynamic]int)
	append(&out, expect(.IDENTIFIER) or_return)
	for types[p] == .COMMA {
		p += 1
		append(&out, expect(.IDENTIFIER) or_return)
	}
	return out[:], nil
}

@(private = "file")
reference :: proc(k: int) -> Node_Occurrence {
	at := content(k)
	return {id = image(k), span = at, id_span = at}
}

@(private = "file")
one_node :: proc(node: Node_Occurrence) -> []Node_Occurrence {
	out := make([]Node_Occurrence, 1)
	out[0] = node
	return out
}

@(private = "file")
top_statement :: proc() -> (out: ^Graph_Statement, err: ^shared.Error) {
	k := p
	type := types[p]
	#partial switch type {
	case .ACC_TITLE_LINE, .ACC_DESCR_LINE, .ACC_DESCR_BLOCK:
		p += 1
		text := image(k)
		if type == .ACC_DESCR_BLOCK {
			drafts.acc_description = shared.js_trim(text[strings.index_byte(text, '{') + 1:strings.last_index_byte(text, '}')])
		} else if type == .ACC_DESCR_LINE {
			drafts.acc_description = shared.js_trim(text[strings.index_byte(text, ':') + 1:])
		} else {
			drafts.acc_title = shared.js_trim(text[strings.index_byte(text, ':') + 1:])
		}
		out = statement(type == .ACC_TITLE_LINE ? .Acc_Title : .Acc_Descr)
	case .DIRECTION:
		p += 1
		value := types[p]
		if value < .TD || value > .RL {
			return nil, no_alternative("TD|TB|BT|LR|RL")
		}
		drafts.direction = value == .TD ? "TB" : image(p)
		p += 1
		out = statement(.Direction)
	case .ACTOR:
		return actors(true)
	case .SYSTEM_BOUNDARY:
		return boundary()
	case .NOTE:
		p += 1
		expect(.FOR) or_return
		target := expect(.IDENTIFIER) or_return
		text := label() or_return
		append(&drafts.notes, Draft_Note{target = image(target), span = span(target), label = text})
		out = statement(.Note)
		out.ref = strings.concatenate({"note-", shared.js_int(note_count)})
		note_count += 1
		out.ref_span = text.span
		out.nodes = one_node(reference(target))
	case .JSON_DECLARATION_START:
		p += 1
		literal := expect(.JSON_OBJECT_LITERAL) or_return
		classes := make([dynamic]string)
		class_spans := make([dynamic]Span)
		if types[p] == .CLASS_SEPARATOR {
			class_suffix(&classes, &class_spans) or_return
		}
		from := starts[k] + 4
		for shared.code_at(src, from) == 32 || shared.code_at(src, from) == 9 {
			from += 1
		}
		to := from
		for to < len(src) {
			c := src[to]
			if !((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '_') {
				break
			}
			to += 1
		}
		json := new(Draft_Json)
		json^ = {
			id             = src[from:to],
			value          = nil,
			property_order = shared.ordered_make(string, [dynamic]string),
			span           = {from, to},
			classes        = classes[:],
		}
		append(&drafts.jsons, json)
		append(&pending_json, Pending_Json{json, literal})
		out = statement(.Json)
		out.nodes = one_node({id = json.id, span = json.span, id_span = json.span, defines = true, class_spans = class_spans[:]})
		out.class_spans = class_spans[:]
	case .CLASS_DEF:
		p += 1
		ids := identifiers() or_return
		names := make([]string, len(ids))
		for id, i in ids {
			names[i] = image(id)
		}
		append(&drafts.class_defs, Draft_Class_Def{ids = names, styles = styles() or_return})
		out = statement(.Class_Def)
		out.ref = image(ids[0])
		out.ref_span = span(ids[0])
	case .CLASS:
		p += 1
		targets := identifiers() or_return
		classes := identifiers() or_return
		named := make([]Draft_Target, len(targets))
		for id, i in targets {
			named[i] = {id = image(id), span = span(id)}
		}
		class_names := make([]string, len(classes))
		for id, i in classes {
			class_names[i] = image(id)
		}
		append(&drafts.classes, Draft_Classes{targets = named, classes = class_names})
		out = statement(.Class_Assign)
		out.ref = image(classes[0])
		out.ref_span = span(classes[0])
		nodes := make([]Node_Occurrence, len(targets))
		for id, i in targets {
			nodes[i] = reference(id)
		}
		out.nodes = nodes
	case .STYLE:
		p += 1
		target := expect(.IDENTIFIER) or_return
		append(&drafts.styles, Draft_Style{target = image(target), span = span(target), styles = styles() or_return})
		out = statement(.Style)
		out.nodes = one_node(reference(target))
	case:
		next := types[p + 1]
		if next == .METADATA_START {
			if (FLAGS[types[p + 2]] & METADATA_FIRST) == 0 {
				return nil, no_alternative(statement_sequences())
			}
			p += 1
			target := reference(k)
			if type != .IDENTIFIER {
				target.id = generated_id(src[target.span[0]:target.span[1]])
			}
			assigned := metadata() or_return
			out = statement(.Metadata)
			out.nodes = one_node(target)
			out.metadata = occurrences(assigned)
			append(&drafts.metadata, Draft_Metadata{target = target.id, span = target.span, properties = assigned, statement = out})
		} else {
			follows := (FLAGS[next] & FOLLOWS_NAME) != 0 || (type == .IDENTIFIER && (next == .LPAREN || next == .LBRACKET))
			// Mermaid turns away the PlantUML statements people are most likely to try.
			forbidden := false
			if type == .IDENTIFIER {
				lower := shared.js_lower(image(k))
				for word in FORBIDDEN {
					if lower == word {
						forbidden = true
					}
				}
			}
			if !follows || forbidden {
				return nil, no_alternative(statement_sequences())
			}
			return entity(true)
		}
	}
	line_end() or_return
	return out, nil
}

@(private = "file")
line :: proc(top: bool) -> (out: ^Graph_Statement, err: ^shared.Error) {
	k := p
	type := types[p]
	if type == .NEWLINE {
		p += 1
		out = statement(.Blank)
		out.span = span(k)
		return out, nil
	}
	if type == .COMMENT {
		p += 1
		line_end() or_return
		out = statement(.Comment)
		out.span = span(k)
		return out, nil
	}
	if top {
		out = top_statement() or_return
	} else if type == .ACTOR {
		out = actors(false) or_return
	} else {
		out = entity(false) or_return
	}
	out.span = {starts[k], last_end}
	if edges, ok := out.edges.?; ok {
		for &edge in edges {
			edge.span = out.span
		}
	}
	return out, nil
}

parse_usecase :: proc(source: string, title: Maybe(string)) -> (model: ^Usecase_Model, err: ^shared.Error) {
	src = source
	tokens := tokenize(source) or_return
	types = tokens.types[:]
	starts = tokens.starts[:]
	ends = tokens.ends[:]
	p = 0
	drafts = empty_drafts()
	parent = nil
	pending_json = make([dynamic]Pending_Json)
	edge_count = 0
	note_count = 0
	header := expect(.USECASE) or_return
	line_end() or_return
	statements := make([dynamic]^Graph_Statement)
	for (FLAGS[types[p]] & LINE) != 0 {
		append(&statements, line(true) or_return)
	}
	if types[p] != .EOF {
		return nil, fail(strings.concatenate({"Redundant input, expecting EOF but found: ", image(p)}))
	}
	// The whole text has to be well formed before the JSON in it is looked at, as in Mermaid.
	for pending in pending_json {
		parsed := parse_ordered_json(image(pending.literal), source, starts[pending.literal]) or_return
		pending.json.value = parsed.value
		pending.json.property_order = parsed.property_order
	}
	return resolve_usecase(source, &drafts, span(header), statements[:], title)
}
