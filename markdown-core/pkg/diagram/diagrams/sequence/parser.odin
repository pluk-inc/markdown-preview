// Port of src/diagrams/sequence/parser.ts.
package diagram_sequence

import "core:strings"
import shared "../../shared"

// The calls Mermaid's grammar makes on its `yy` object: the procedures of `Seq_Db`
// (`apply`, `parse_message`, `parse_box_data`, `set_diagram_title`, `set_acc_title`,
// `set_acc_description`). The port has one builder, so the parser calls them directly.

// The upstream's table of signal types (an `Int8Array`, -1 for none).
@(private = "file")
SIGNAL := #partial [T]Maybe(LINETYPE) {
	.SOLID_OPEN_ARROW                 = .SOLID_OPEN,
	.DOTTED_OPEN_ARROW                = .DOTTED_OPEN,
	.SOLID_ARROW                      = .SOLID,
	.DOTTED_ARROW                     = .DOTTED,
	.BIDIRECTIONAL_SOLID_ARROW        = .BIDIRECTIONAL_SOLID,
	.BIDIRECTIONAL_DOTTED_ARROW       = .BIDIRECTIONAL_DOTTED,
	.SOLID_CROSS                      = .SOLID_CROSS,
	.DOTTED_CROSS                     = .DOTTED_CROSS,
	.SOLID_POINT                      = .SOLID_POINT,
	.DOTTED_POINT                     = .DOTTED_POINT,
	.SOLID_ARROW_TOP                  = .SOLID_TOP,
	.SOLID_ARROW_BOTTOM               = .SOLID_BOTTOM,
	.STICK_ARROW_TOP                  = .STICK_TOP,
	.STICK_ARROW_BOTTOM               = .STICK_BOTTOM,
	.SOLID_ARROW_TOP_DOTTED           = .SOLID_TOP_DOTTED,
	.SOLID_ARROW_BOTTOM_DOTTED        = .SOLID_BOTTOM_DOTTED,
	.STICK_ARROW_TOP_DOTTED           = .STICK_TOP_DOTTED,
	.STICK_ARROW_BOTTOM_DOTTED        = .STICK_BOTTOM_DOTTED,
	.SOLID_ARROW_TOP_REVERSE          = .SOLID_ARROW_TOP_REVERSE,
	.SOLID_ARROW_BOTTOM_REVERSE       = .SOLID_ARROW_BOTTOM_REVERSE,
	.STICK_ARROW_TOP_REVERSE          = .STICK_ARROW_TOP_REVERSE,
	.STICK_ARROW_BOTTOM_REVERSE       = .STICK_ARROW_BOTTOM_REVERSE,
	.SOLID_ARROW_TOP_REVERSE_DOTTED   = .SOLID_ARROW_TOP_REVERSE_DOTTED,
	.SOLID_ARROW_BOTTOM_REVERSE_DOTTED = .SOLID_ARROW_BOTTOM_REVERSE_DOTTED,
	.STICK_ARROW_TOP_REVERSE_DOTTED   = .STICK_ARROW_TOP_REVERSE_DOTTED,
	.STICK_ARROW_BOTTOM_REVERSE_DOTTED = .STICK_ARROW_BOTTOM_REVERSE_DOTTED,
}

@(private = "file")
K :: enum u8 {
	Top,
	Box,
	Loop,
	Rect,
	Opt,
	Break,
	Alt,
	Par,
	Critical,
}

// A finished section, or the divider text that ended it.
@(private = "file")
Section :: union {
	[dynamic]Seq_Item,
	string,
}

@(private = "file")
Frame :: struct {
	kind:       K,
	text:       string,
	start_type: LINETYPE,
	// The current section's statements. Slot 0 of a block's first section is kept for its start entry.
	list:       [dynamic]Seq_Item,
	// Finished sections, each followed by the divider text that ended it.
	sections:   [dynamic]Section,
}

@(private = "file")
BLOCK := #partial [T]K {
	.loop     = .Loop,
	.rect     = .Rect,
	.opt      = .Opt,
	.break_   = .Break,
	.alt      = .Alt,
	.par      = .Par,
	.par_over = .Par,
	.critical = .Critical,
	.box      = .Box,
}

@(private = "file")
SIGNAL_TOKENS :: "'SOLID_OPEN_ARROW', 'DOTTED_OPEN_ARROW', 'SOLID_ARROW', 'DOTTED_ARROW', 'SOLID_CROSS', 'DOTTED_CROSS', 'SOLID_POINT', 'DOTTED_POINT'"

// The state of `parseSequence`, which the upstream keeps in its closure.
@(private = "file")
Parser :: struct {
	src:    string,
	types:  []T,
	texts:  []string,
	starts: []int,
	i:      int,
	db:     ^Seq_Db,
}

@(private = "file")
fail :: proc(p: ^Parser, expected: string) -> ^shared.Error {
	t := p.types[p.i]
	at := shared.utf16_index(p.src, p.starts[p.i])
	if t == .ERROR {
		return shared.syntax_error("sequence", p.src, at, "", true)
	}
	return shared.syntax_error(
		"sequence",
		p.src,
		at,
		strings.concatenate({"Expecting ", expected, ", got '", TOKEN_NAMES[t], "'"}),
	)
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
actor :: proc(p: ^Parser) -> (result: ^Seq_Statement, err: ^shared.Error) {
	t := p.types[p.i]
	if t != .ACTOR && t != .link {
		return nil, fail(p, "'ACTOR'")
	}
	node := new(Seq_Statement)
	node^ = {type = .addParticipant, actor = p.texts[p.i]}
	p.i += 1
	return node, nil
}

// `.trim().substring(1)`: the text starts with its `:`.
@(private = "file")
text2 :: proc(p: ^Parser) -> (result: Seq_Text, err: ^shared.Error) {
	txt := expect(p, .TXT) or_return
	return parse_message(p.db, shared.js_trim(txt)[1:]), nil
}

@(private = "file")
participant :: proc(p: ^Parser) -> (result: ^Seq_Statement, err: ^shared.Error) {
	t := p.types[p.i]
	p.i += 1
	if t == .destroy {
		node := actor(p) or_return
		expect(p, .NEWLINE) or_return
		node.type = .destroyParticipant
		return node, nil
	}
	node := actor(p) or_return
	if p.types[p.i] == .CONFIG_START && p.types[p.i - 1] == .ACTOR {
		p.i += 1
		content := expect(p, .CONFIG_CONTENT) or_return
		expect(p, .CONFIG_END) or_return
		node.config = shared.js_trim(content)
	}
	node.draw = t == .participant ? "participant" : "actor"
	if p.types[p.i] == .AS {
		p.i += 1
		alias := expect(p, .restOfLine) or_return
		expect(p, .NEWLINE) or_return
		node.description = parse_message(p.db, alias)
	} else if p.types[p.i] == .NEWLINE {
		p.i += 1
	} else {
		return nil, fail(p, "'AS', 'NEWLINE'")
	}
	return node, nil
}

@(private = "file")
statement :: proc(s: Seq_Statement) -> ^Seq_Statement {
	node := new(Seq_Statement)
	node^ = s
	return node
}

@(private = "file")
signal :: proc(p: ^Parser, from: ^Seq_Statement) -> (result: Seq_Item, err: ^shared.Error) {
	central_from := false
	if p.types[p.i] == .CENTRAL {
		central_from = true
		p.i += 1
	}
	signal_type, is_signal := SIGNAL[p.types[p.i]].?
	if !is_signal {
		return nil, fail(p, SIGNAL_TOKENS)
	}
	p.i += 1
	mark := p.types[p.i]
	if mark == .CENTRAL || (!central_from && (mark == .PLUS || mark == .MINUS)) {
		p.i += 1
	}
	to := actor(p) or_return
	msg := text2(p) or_return
	message := statement({type = .addMessage, from = from.actor.(string), to = to.actor.(string), signal_type = signal_type, msg = msg})
	out := make([dynamic]Seq_Item, 0, 5)
	append(&out, from, to, message)
	if central_from {
		dual := mark == .CENTRAL
		message.activate = dual
		message.central_connection = int(dual ? LINETYPE.CENTRAL_CONNECTION_DUAL : LINETYPE.CENTRAL_CONNECTION_REVERSE)
		if dual {
			append(&out, statement({type = .centralConnection, signal_type = .CENTRAL_CONNECTION, actor = to.actor}))
		}
		append(&out, statement({type = .centralConnectionReverse, signal_type = .CENTRAL_CONNECTION_REVERSE, actor = from.actor}))
	} else if mark == .PLUS {
		message.activate = true
		append(&out, statement({type = .activeStart, signal_type = .ACTIVE_START, actor = to.actor}))
	} else if mark == .MINUS {
		append(&out, statement({type = .activeEnd, signal_type = .ACTIVE_END, actor = from.actor}))
	} else if mark == .CENTRAL {
		message.activate = true
		message.central_connection = int(LINETYPE.CENTRAL_CONNECTION)
		append(&out, statement({type = .centralConnection, signal_type = .CENTRAL_CONNECTION, actor = to.actor}))
	}
	return out, nil
}

@(private = "file")
menu :: proc(p: ^Parser, type: Seq_Statement_Type) -> (result: Seq_Item, err: ^shared.Error) {
	p.i += 1
	who := actor(p) or_return
	text := text2(p) or_return
	out := make([dynamic]Seq_Item, 0, 2)
	append(&out, who, statement({type = type, actor = who.actor, text = text}))
	return out, nil
}

@(private = "file")
note :: proc(p: ^Parser) -> (result: Seq_Item, err: ^shared.Error) {
	p.i += 1
	t := p.types[p.i]
	if t == .over {
		p.i += 1
		first := actor(p) or_return
		who: Seq_Item = first
		ids := [2]string{first.actor.(string), first.actor.(string)}
		if p.types[p.i] == .COMMA {
			p.i += 1
			second := actor(p) or_return
			pair := make([dynamic]Seq_Item, 0, 2)
			append(&pair, first, second)
			who = pair
			ids = {first.actor.(string), second.actor.(string)}
		}
		text := text2(p) or_return
		out := make([dynamic]Seq_Item, 0, 2)
		append(&out, who, statement({type = .addNote, placement = .OVER, actor = ids, text = text}))
		return out, nil
	}
	if t != .left_of && t != .right_of {
		return nil, fail(p, "'over', 'left_of', 'right_of'")
	}
	p.i += 1
	who := actor(p) or_return
	placement := t == .left_of ? PLACEMENT.LEFTOF : PLACEMENT.RIGHTOF
	text := text2(p) or_return
	out := make([dynamic]Seq_Item, 0, 2)
	append(&out, who, statement({type = .addNote, placement = placement, actor = who.actor, text = text}))
	return out, nil
}

@(private = "file")
autonumber :: proc(p: ^Parser) -> (result: ^Seq_Statement, err: ^shared.Error) {
	p.i += 1
	node := statement({type = .sequenceIndex, sequence_visible = true, signal_type = .AUTONUMBER})
	if p.types[p.i] == .NUM {
		node.sequence_index = shared.js_string_to_number(p.texts[p.i])
		p.i += 1
		if p.types[p.i] == .NUM {
			node.sequence_index_step = shared.js_string_to_number(p.texts[p.i])
			p.i += 1
		} else {
			node.sequence_index_step = 1
		}
	} else if p.types[p.i] == .off {
		p.i += 1
		node.sequence_visible = false
	}
	if p.types[p.i] != .NEWLINE {
		return nil, fail(p, "'NEWLINE', 'NUM', 'off'")
	}
	p.i += 1
	return node, nil
}

// Folds the sections of an alt, par, or critical block from the last one back, as the grammar's
// right recursion does, so the texts reach the model builder in the same order.
//
// The upstream's `key` names the field that takes the divider's text: the port has one field
// for the text of a block (`block_text`).
@(private = "file")
fold :: proc(p: ^Parser, frame: ^Frame, divider: Seq_Statement_Type, signal_type: LINETYPE) -> [dynamic]Seq_Item {
	list := frame.list
	sections := frame.sections
	for k := len(sections) - 2; k >= 0; k -= 2 {
		head := statement({type = divider, signal_type = signal_type})
		head.block_text = parse_message(p.db, sections[k + 1].(string))
		section := sections[k].([dynamic]Seq_Item)
		next := make([dynamic]Seq_Item, 0, len(section) + 2)
		append(&next, ..section[:])
		append(&next, head, list)
		list = next
	}
	return list
}

@(private = "file")
close :: proc(p: ^Parser, frame: ^Frame) -> [dynamic]Seq_Item {
	text := frame.text
	list := frame.list
	db := p.db
	switch frame.kind {
	case .Box:
		list[0] = statement({type = .boxStart, box_data = parse_box_data(db, text)})
		append(&list, statement({type = .boxEnd, box_text = text}))
	case .Loop:
		list[0] = statement({type = .loopStart, block_text = parse_message(db, text), signal_type = .LOOP_START})
		append(&list, statement({type = .loopEnd, signal_type = .LOOP_END}))
	case .Rect:
		list[0] = statement({type = .rectStart, block_text = parse_message(db, text), signal_type = .RECT_START})
		append(&list, statement({type = .rectEnd, signal_type = .RECT_END}))
	case .Opt:
		list[0] = statement({type = .optStart, block_text = parse_message(db, text), signal_type = .OPT_START})
		append(&list, statement({type = .optEnd, signal_type = .OPT_END}))
	case .Break:
		list[0] = statement({type = .breakStart, block_text = parse_message(db, text), signal_type = .BREAK_START})
		append(&list, statement({type = .breakEnd, signal_type = .BREAK_END}))
	case .Alt:
		list = fold(p, frame, .else_, .ALT_ELSE)
		list[0] = statement({type = .altStart, block_text = parse_message(db, text), signal_type = .ALT_START})
		append(&list, statement({type = .altEnd, signal_type = .ALT_END}))
	case .Par:
		list = fold(p, frame, .and, .PAR_AND)
		list[0] = statement({type = .parStart, block_text = parse_message(db, text), signal_type = frame.start_type})
		append(&list, statement({type = .parEnd, signal_type = .PAR_END}))
	case .Critical, .Top:
		list = fold(p, frame, .option, .CRITICAL_OPTION)
		list[0] = statement({type = .criticalStart, block_text = parse_message(db, text), signal_type = .CRITICAL_START})
		append(&list, statement({type = .criticalEnd, signal_type = .CRITICAL_END}))
	}
	return list
}

parse_sequence :: proc(src: string, db: ^Seq_Db) -> ^shared.Error {
	tokens := tokenize(src)
	p := Parser {
		src    = src,
		types  = tokens.types[:],
		texts  = tokens.texts[:],
		starts = tokens.starts[:],
		db     = db,
	}

	for p.types[p.i] == .NEWLINE {
		p.i += 1
	}
	expect(&p, .SD) or_return

	stack := make([dynamic]Frame)
	frame := Frame {
		kind = .Top,
	}

	// Each new block's list: its slot 0 is kept for its start entry.
	block_list :: proc() -> [dynamic]Seq_Item {
		list := make([dynamic]Seq_Item, 1, 4)
		list[0] = make([dynamic]Seq_Item)
		return list
	}

	for {
		t := p.types[p.i]
		if frame.kind == .Box {
			if t == .participant || t == .participant_actor || t == .destroy {
				node := participant(&p) or_return
				append(&frame.list, node)
			} else if t == .NEWLINE {
				append(&frame.list, make([dynamic]Seq_Item))
				p.i += 1
			} else if t == .end {
				p.i += 1
				done := close(&p, &frame)
				frame = pop(&stack)
				append(&frame.list, done)
			} else {
				return fail(&p, "'end', 'NEWLINE', 'participant', 'participant_actor', 'destroy'")
			}
			continue
		}
		#partial switch t {
		case .NEWLINE, .INVALID:
			append(&frame.list, make([dynamic]Seq_Item))
			p.i += 1
		case .participant, .participant_actor, .destroy:
			node := participant(&p) or_return
			append(&frame.list, node)
		case .create:
			p.i += 1
			next := p.types[p.i]
			if next != .participant && next != .participant_actor && next != .destroy {
				return fail(&p, "'participant', 'participant_actor', 'destroy'")
			}
			node := participant(&p) or_return
			node.type = .createParticipant
			append(&frame.list, node)
		case .ACTOR:
			from := actor(&p) or_return
			item := signal(&p, from) or_return
			append(&frame.list, item)
			expect(&p, .NEWLINE) or_return
		case .link:
			next := p.types[p.i + 1]
			item: Seq_Item
			if next == .ACTOR || next == .link {
				item = menu(&p, .addALink) or_return
			} else {
				from := actor(&p) or_return
				item = signal(&p, from) or_return
			}
			append(&frame.list, item)
			expect(&p, .NEWLINE) or_return
		case .links:
			item := menu(&p, .addLinks) or_return
			append(&frame.list, item)
			expect(&p, .NEWLINE) or_return
		case .properties:
			item := menu(&p, .addProperties) or_return
			append(&frame.list, item)
			expect(&p, .NEWLINE) or_return
		case .details:
			item := menu(&p, .addDetails) or_return
			append(&frame.list, item)
			expect(&p, .NEWLINE) or_return
		case .note:
			item := note(&p) or_return
			append(&frame.list, item)
			expect(&p, .NEWLINE) or_return
		case .autonumber:
			node := autonumber(&p) or_return
			append(&frame.list, node)
		case .activate, .deactivate:
			p.i += 1
			who := actor(&p) or_return
			expect(&p, .NEWLINE) or_return
			if t == .activate {
				append(&frame.list, statement({type = .activeStart, signal_type = .ACTIVE_START, actor = who.actor}))
			} else {
				append(&frame.list, statement({type = .activeEnd, signal_type = .ACTIVE_END, actor = who.actor}))
			}
		case .title, .legacy_title:
			// `substring(6)` or `substring(7)`: the keyword, and the one space after it, which can
			// be more than a byte.
			text := p.texts[p.i]
			p.i += 1
			skip := t == .title ? 5 : 6
			title := text[skip + shared.width_at(text, skip):]
			set_diagram_title(p.db, title)
			append(&frame.list, title)
		case .acc_title:
			p.i += 1
			value := shared.js_trim(expect(&p, .acc_title_value) or_return)
			set_acc_title(p.db, value)
			append(&frame.list, value)
		case .acc_descr:
			p.i += 1
			value := shared.js_trim(expect(&p, .acc_descr_value) or_return)
			set_acc_description(p.db, value)
			append(&frame.list, value)
		case .acc_descr_multiline_value:
			value := shared.js_trim(p.texts[p.i])
			p.i += 1
			set_acc_description(p.db, value)
			append(&frame.list, value)
		case .loop, .rect, .opt, .break_, .alt, .par, .par_over, .critical, .box:
			p.i += 1
			text := expect(&p, .restOfLine) or_return
			append(&stack, frame)
			frame = {
				kind       = BLOCK[t],
				text       = text,
				start_type = t == .par_over ? .PAR_OVER_START : .PAR_START,
				list       = block_list(),
			}
		case .else_, .and, .option:
			kind := frame.kind
			if kind != (t == .else_ ? K.Alt : t == .and ? K.Par : K.Critical) {
				return fail(&p, "'end'")
			}
			p.i += 1
			text := expect(&p, .restOfLine) or_return
			if frame.sections == nil {
				frame.sections = make([dynamic]Section)
			}
			append(&frame.sections, frame.list, text)
			frame.list = make([dynamic]Seq_Item)
		case .end:
			if frame.kind == .Top {
				return fail(&p, "'NEWLINE', 'EOF'")
			}
			p.i += 1
			done := close(&p, &frame)
			frame = pop(&stack)
			append(&frame.list, done)
		case .END:
			if frame.kind != .Top {
				return fail(&p, "'end'")
			}
			return apply(db, frame.list)
		case:
			return fail(&p, "'NEWLINE', 'ACTOR', 'participant', 'note', 'end'")
		}
	}
}
