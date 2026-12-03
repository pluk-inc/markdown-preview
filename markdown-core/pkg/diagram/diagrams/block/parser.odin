// Port of src/diagrams/block/parser.ts.
package diagram_block

import "core:strings"
import shared "../../shared"

// The upstream's `BlockBuilder` picks the methods of `BlockDb` that the parser calls: the port
// has one builder, so the parser calls the procedures of db.odin directly.

@(private = "file")
Node_Info :: struct {
	id:         string,
	label:      Maybe(string),
	type_str:   Maybe(string),
	directions: []string,
}

@(private = "file")
Frame :: struct {
	list:   [dynamic]Statement,
	header: Maybe(Statement),
}

@(private = "file")
STATEMENT_START :: "'NODE_ID', 'COLUMNS', 'SPACE_BLOCK', 'BLOCK_DIAGRAM_KEY', 'id-block', 'classDef', 'class', 'style'"

// The grammar inlines a document's last statement when it is a list.
@(private = "file")
close_document :: proc(list: [dynamic]Statement) -> [dynamic]Statement {
	list := list
	if len(list) == 0 {
		return list
	}
	last, is_list := list[len(list) - 1].([dynamic]^Block)
	if !is_list {
		return list
	}
	pop(&list)
	for block in last {
		append(&list, block)
	}
	return list
}

// The state of `parseBlock`, which the upstream keeps in its closure.
@(private = "file")
Parser :: struct {
	src:          string,
	using tokens: Tokens,
	i:            int,
	db:           ^Block_Db,
}

@(private = "file")
fail :: proc(p: ^Parser, expected: string) -> ^shared.Error {
	t := p.types[p.i]
	at := shared.utf16_index(p.src, p.starts[p.i])
	if t == .ERROR {
		return shared.syntax_error("block", p.src, at, "", true)
	}
	return shared.syntax_error("block", p.src, at, strings.concatenate({"Expecting ", expected, ", got '", TOKEN_NAMES[t], "'"}))
}

@(private = "file")
expect :: proc(p: ^Parser, type: T) -> (result: string, err: ^shared.Error) {
	if p.types[p.i] != type {
		return "", fail(p, strings.concatenate({"'", TOKEN_NAMES[type], "'"}))
	}
	p.i += 1
	return p.texts[p.i - 1], nil
}

@(private = "file")
node :: proc(p: ^Parser) -> (info: Node_Info, err: ^shared.Error) {
	id := expect(p, .NODE_ID) or_return
	if p.types[p.i] == .NODE_DSTART {
		open := p.texts[p.i]
		p.i += 1
		label := expect(p, .STR) or_return
		end := expect(p, .NODE_DEND) or_return
		return {id = id, label = label, type_str = strings.concatenate({open, end})}, nil
	}
	if p.types[p.i] == .BLOCK_ARROW_START {
		open := p.texts[p.i]
		p.i += 1
		label := expect(p, .STR) or_return
		directions := make([dynamic]string)
		append(&directions, expect(p, .DIR) or_return)
		for p.types[p.i] == .DIR {
			append(&directions, p.texts[p.i])
			p.i += 1
		}
		end := expect(p, .BLOCK_ARROW_END) or_return
		return {id = id, label = label, type_str = strings.concatenate({open, end}), directions = directions[:]}, nil
	}
	return {id = id}, nil
}

@(private = "file")
new_block :: proc(b: Block) -> ^Block {
	out := new(Block)
	out^ = b
	return out
}

@(private = "file")
node_statement :: proc(p: ^Parser) -> (statement: Statement, err: ^shared.Error) {
	first := node(p) or_return
	size: f64 = 1
	if p.types[p.i] == .SIZE {
		size = shared.js_string_to_number(p.texts[p.i])
		p.i += 1
	}
	from := new_block(
		{
			id = first.id,
			label = first.label,
			type = type_str_2_type(first.type_str),
			directions = first.directions,
			width_in_columns = size,
		},
	)
	chain: [dynamic]^Block
	for p.types[p.i] == .LINK || p.types[p.i] == .START_LINK {
		label := ""
		started := p.types[p.i] == .START_LINK
		p.i += 1
		if started {
			expect(p, .LINK_LABEL) or_return
			label = expect(p, .STR) or_return
			expect(p, .LINK) or_return
		}
		link := p.texts[p.i - 1]
		to := node(p) or_return
		arrow_type_end := edge_str_to_edge_data(link)
		arrow_type_start := edge_str_to_edge_start_data(link)
		thickness := edge_str_to_thickness(link)
		pattern := edge_str_to_pattern(link)
		// Mermaid keeps only the last link of `A --> B --> C` and loses its start. Here every link counts.
		if chain == nil {
			chain = make([dynamic]^Block)
			append(&chain, new_block({id = from.id, label = from.label, type = from.type, directions = from.directions}))
		}
		from = new_block({id = to.id, label = to.label, type = type_str_2_type(to.type_str), directions = to.directions})
		last := chain[len(chain) - 1].id.? or_else ""
		append(
			&chain,
			new_block(
				{
					id = strings.concatenate({last, "-", to.id}),
					start = last,
					end = to.id,
					label = label,
					type = "edge",
					thickness = thickness,
					pattern = pattern,
					directions = to.directions,
					arrow_type_end = arrow_type_end,
					arrow_type_start = arrow_type_start,
				},
			),
			from,
		)
	}
	if chain != nil {
		return chain, nil
	}
	return from, nil
}

parse_block :: proc(src: string, db: ^Block_Db) -> ^shared.Error {
	parser := Parser {
		src    = src,
		tokens = tokenize(src),
		db     = db,
	}
	p := &parser

	expect(p, .KEY) or_return
	// Composites nest without recursion: each open one keeps the statement list of its parent.
	open := make([dynamic]Frame)
	list := make([dynamic]Statement)
	for {
		#partial switch p.types[p.i] {
		case .NODE_ID:
			append(&list, node_statement(p) or_return)
		case .COLUMNS:
			append(&list, new_block({type = "column-setting", columns = shared.js_string_to_number(p.texts[p.i])}))
			p.i += 1
		case .SPACE_BLOCK:
			width := shared.js_string_to_number(p.texts[p.i])
			p.i += 1
			append(&list, new_block({id = generate_id(db), type = "space", label = "", width = width}))
		case .KEY:
			p.i += 1
			append(&open, Frame{list = list})
			list = make([dynamic]Statement)
		case .ID_BLOCK:
			p.i += 1
			if p.types[p.i] != .NODE_ID {
				return fail(p, "'NODE_ID'")
			}
			header := node_statement(p) or_return
			append(&open, Frame{list = list, header = header})
			list = make([dynamic]Statement)
		case .end:
			if len(open) == 0 || len(list) == 0 {
				return fail(p, STATEMENT_START)
			}
			frame := pop(&open)
			p.i += 1
			id := generate_id(db)
			children := close_document(list)
			list = frame.list
			composite: ^Block
			if header, ok := frame.header.?; ok {
				// `{ ...frame.header, type: 'composite', children }`: a header that was a link
				// statement is a list, whose spread gives none of the fields of a block.
				composite = new(Block)
				if b, is_block := header.(^Block); is_block {
					composite^ = b^
				}
				composite.type = "composite"
				composite.inner = children
			} else {
				composite = new_block({id = id, type = "composite", label = "", inner = children})
			}
			append(&list, composite)
		case .CLASSDEF:
			p.i += 1
			id := shared.js_trim(expect(p, .CLASSDEF_ID) or_return)
			css := shared.js_trim(expect(p, .CLASSDEF_STYLEOPTS) or_return)
			append(&list, new_block({type = "classDef", id = id, css = css}))
		case .CLASS:
			p.i += 1
			id := shared.js_trim(expect(p, .CLASSENTITY_IDS) or_return)
			style_class := shared.js_trim(expect(p, .STYLECLASS) or_return)
			append(&list, new_block({type = "applyClass", id = id, style_class = style_class}))
		case .STYLE:
			p.i += 1
			id := shared.js_trim(expect(p, .STYLE_ENTITY_IDS) or_return)
			styles_str := shared.js_trim(expect(p, .STYLE_DEFINITION_DATA) or_return)
			append(&list, new_block({type = "applyStyles", id = id, styles_str = styles_str}))
		case .EOF:
			if len(open) > 0 {
				return fail(p, STATEMENT_START + ", 'end'")
			}
			if len(list) == 0 {
				return fail(p, STATEMENT_START)
			}
			return set_hierarchy(db, close_document(list))
		case:
			if len(list) == 0 {
				return fail(p, STATEMENT_START)
			}
			return fail(p, len(open) > 0 ? STATEMENT_START + ", 'end'" : STATEMENT_START + ", 'EOF'")
		}
	}
}
