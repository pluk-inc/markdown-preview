// Port of src/diagrams/eventmodeling/parser.ts.
package diagram_eventmodeling

import "core:strings"
import shared "../../shared"
import common "../common"

// /[_a-zA-Z][\w_]*/y
@(private = "file")
match_em_id :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	if at >= len(src) {
		return -1
	}
	c := src[at]
	if !(c == '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) {
		return -1
	}
	p := at + 1
	for p < len(src) && shared.is_word(rune(src[p])) {
		p += 1
	}
	return p
}

@(private = "file")
EM_ID :: common.Token_Type {
	name  = "EM_ID",
	regex = match_em_id,
	first = "_abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ",
}

// Langium gives every keyword that is also an identifier the identifier as a longer alternative.
// The upstream's `word(text)` is `{name = text, pattern = text, longer = {"EM_ID"}}` in the
// table below, and its `sign(text)` is `{name = text, pattern = text}`.

// /\d{1,3}/y
@(private = "file")
match_em_fid :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	p := at
	for p < len(src) && p - at < 3 && src[p] >= '0' && src[p] <= '9' {
		p += 1
	}
	return p > at ? p : -1
}

// The end of the line that starts at byte `at`: the first line terminator (`.` matches none of
// them), or the end of the text.
@(private = "file")
line_end :: proc(src: string, at: int) -> int {
	for i := at; i < len(src); {
		r, w := shared.decode_at(src, i)
		if shared.is_line_end(r) {
			return i
		}
		i += w
	}
	return len(src)
}

// /\{(.*)\}|"(.*)"|'(.*)'/y: the opening character, then the last closing one on its line.
@(private = "file")
match_em_data_inline :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	if at >= len(src) {
		return -1
	}
	close: u8
	switch src[at] {
	case '{':
		close = '}'
	case '"':
		close = '"'
	case '\'':
		close = '\''
	case:
		return -1
	}
	end := line_end(src, at + 1)
	last := strings.last_index_byte(src[at + 1:end], close)
	return last < 0 ? -1 : at + 1 + last + 1
}

// /\{[\t ]*\r?\n(?:[\S\s]*?\r?\n)?\}(?:\r?\n|(?!\S))/y
//
// The optional group is tried first: the match ends at the first line break that is followed
// by `}` and a line break, a blank or the end. Only when there is none does the `}` come right
// after the opening line.
@(private = "file")
match_em_data_block :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	if at >= len(src) || src[at] != '{' {
		return -1
	}
	q := at + 1
	for q < len(src) && (src[q] == ' ' || src[q] == '\t') {
		q += 1
	}
	if q < len(src) && src[q] == '\r' {
		q += 1
	}
	if q >= len(src) || src[q] != '\n' {
		return -1
	}
	q += 1
	for i := q; i < len(src); {
		next := strings.index_byte(src[i:], '\n')
		if next < 0 {
			break
		}
		p := i + next
		if p + 1 < len(src) && src[p + 1] == '}' {
			if end := common.line_break_or_space(src, p + 2); end >= 0 {
				return end
			}
		}
		i = p + 1
	}
	if q < len(src) && src[q] == '}' {
		return common.line_break_or_space(src, q + 1)
	}
	return -1
}

// String.raw`\w`
@(private = "file")
match_word_char :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	return at < len(src) && shared.is_word(rune(src[at])) ? at + 1 : -1
}

// /\s+/y
@(private = "file")
match_em_ws :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	p := at
	for p < len(src) {
		r, w := shared.decode_at(src, p)
		if !shared.is_space(r) {
			break
		}
		p += w
	}
	return p > at ? p : -1
}

// /\/\*[\s\S]*?\*\//y
@(private = "file")
match_em_ml_comment :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	if !strings.has_prefix(src[at:], "/*") {
		return -1
	}
	close := strings.index(src[at + 2:], "*/")
	return close < 0 ? -1 : at + 2 + close + 2
}

// /\/\/[^\n\r]*/y
@(private = "file")
match_em_sl_comment :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	if !strings.has_prefix(src[at:], "//") {
		return -1
	}
	p := at + 2
	for p < len(src) && src[p] != '\n' && src[p] != '\r' {
		p += 1
	}
	return p
}

EVENTMODELING_TOKENS := []common.Token_Type {
	common.with(common.keyword("eventmodeling"), longer = {"EM_ID"}),
	{name = "resetframe", pattern = "resetframe", longer = {"EM_ID"}},
	{name = "readmodel", pattern = "readmodel", longer = {"EM_ID"}},
	{name = "processor", pattern = "processor", longer = {"EM_ID"}},
	{name = "timeframe", pattern = "timeframe", longer = {"EM_ID"}},
	{name = "command", pattern = "command", longer = {"EM_ID"}},
	{name = "entity", pattern = "entity", longer = {"EM_ID"}},
	{name = "event", pattern = "event", longer = {"EM_ID"}},
	{name = "jsobj", pattern = "jsobj", longer = {"EM_ID"}},
	{name = "figma", pattern = "figma", longer = {"EM_ID"}},
	{name = "given", pattern = "given", longer = {"EM_ID"}},
	{name = "json", pattern = "json", longer = {"EM_ID"}},
	{name = "salt", pattern = "salt", longer = {"EM_ID"}},
	{name = "html", pattern = "html", longer = {"EM_ID"}},
	{name = "text", pattern = "text", longer = {"EM_ID"}},
	{name = "data", pattern = "data", longer = {"EM_ID"}},
	{name = "note", pattern = "note", longer = {"EM_ID"}},
	{name = "when", pattern = "when", longer = {"EM_ID"}},
	{name = "then", pattern = "then", longer = {"EM_ID"}},
	{name = "rmo", pattern = "rmo", longer = {"EM_ID"}},
	{name = "cmd", pattern = "cmd", longer = {"EM_ID"}},
	{name = "evt", pattern = "evt", longer = {"EM_ID"}},
	{name = "pcr", pattern = "pcr", longer = {"EM_ID"}},
	{name = "uri", pattern = "uri", longer = {"EM_ID"}},
	{name = "->>", pattern = "->>"},
	{name = "gwt", pattern = "gwt", longer = {"EM_ID"}},
	{name = "ui", pattern = "ui", longer = {"EM_ID"}},
	{name = "md", pattern = "md", longer = {"EM_ID"}},
	{name = "tf", pattern = "tf", longer = {"EM_ID"}},
	{name = "[[", pattern = "[["},
	{name = "]]", pattern = "]]"},
	{name = "rf", pattern = "rf", longer = {"EM_ID"}},
	{name = "`", pattern = "`"},
	{name = ".", pattern = "."},
	EM_ID,
	{name = "EM_FID", regex = match_em_fid, first = "0123456789"},
	{name = "EM_DATA_INLINE", regex = match_em_data_inline, first = `{"'`},
	{name = "EM_DATA_BLOCK", regex = match_em_data_block, first = "{"},
	common.acc_descr("EM_ACC_DESCR"),
	common.with(common.ACC_TITLE, name = "EM_ACC_TITLE"),
	common.with(common.title_before(match_word_char), name = "EM_TITLE"),
	{name = "EM_WS", regex = match_em_ws, hidden = true, first = "\t\n\v\f\r "},
	common.with(common.YAML, name = "EM_YAML"),
	common.with(common.DIRECTIVE, name = "EM_DIRECTIVE"),
	common.with(common.SINGLE_LINE_COMMENT, name = "EM_SINGLE_LINE_COMMENT"),
	{name = "EM_ML_COMMENT", regex = match_em_ml_comment, hidden = true, first = "/"},
	{name = "EM_SL_COMMENT", regex = match_em_sl_comment, hidden = true, first = "/"},
}

// The index of the first token type with the name.
@(private = "file")
index :: proc "contextless" (name: string) -> int {
	for type, i in EVENTMODELING_TOKENS {
		if type.name == name {
			return i
		}
	}
	return -1
}

@(private = "file")
Kinds :: struct {
	keyword, arrow, open, close, tick, dot, id, frame_id, inline, block, acc_descr, acc_title, title, entity, data, note, gwt, given, when_, then: int,
}

// The port's `Set<number>` of token types: the tables have fewer than 64.
@(private = "file")
Kind_Set :: bit_set[0 ..< 64]

@(private = "file")
kinds :: proc "contextless" (names: []string) -> Kind_Set {
	out: Kind_Set
	for name in names {
		out += {index(name)}
	}
	return out
}

@(private = "file")
has :: proc "contextless" (set: Kind_Set, kind: int) -> bool {
	return kind >= 0 && kind < 64 && kind in set
}

@(private = "file")
T: Kinds
@(private = "file")
TIME_FRAME: Kind_Set
@(private = "file")
RESET_FRAME: Kind_Set
@(private = "file")
ENTITY_TYPE: Kind_Set
@(private = "file")
DATA_TYPE: Kind_Set

@(private = "file", init)
init_kinds :: proc "contextless" () {
	T = {
		keyword   = 0,
		arrow     = index("->>"),
		open      = index("[["),
		close     = index("]]"),
		tick      = index("`"),
		dot       = index("."),
		id        = index("EM_ID"),
		frame_id  = index("EM_FID"),
		inline    = index("EM_DATA_INLINE"),
		block     = index("EM_DATA_BLOCK"),
		acc_descr = index("EM_ACC_DESCR"),
		acc_title = index("EM_ACC_TITLE"),
		title     = index("EM_TITLE"),
		entity    = index("entity"),
		data      = index("data"),
		note      = index("note"),
		gwt       = index("gwt"),
		given     = index("given"),
		when_     = index("when"),
		then      = index("then"),
	}
	TIME_FRAME = kinds({"tf", "timeframe"})
	RESET_FRAME = kinds({"rf", "resetframe"})
	ENTITY_TYPE = kinds({"rmo", "readmodel", "ui", "cmd", "command", "evt", "event", "pcr", "processor"})
	DATA_TYPE = kinds({"json", "jsobj", "figma", "salt", "uri", "md", "html", "text"})
}

// A cross-reference as Mermaid reads it: by its text, never linked. The port keeps the text.
Ref :: string

Em_Frame_Type :: enum u8 {
	EmTimeFrame,
	EmResetFrame,
}

Em_Frame :: struct {
	type:              Em_Frame_Type,
	name:              string,
	model_entity_type: string,
	entity_identifier: string,
	source_frames:     [dynamic]Ref,
	data_reference:    Maybe(Ref),
	data_type:         Maybe(string),
	data_inline_value: Maybe(string),
	// Offset of the frame in the source, for error messages. A byte offset in the port.
	offset:            int,
}

Em_Data_Entity :: struct {
	name:             string,
	data_type:        Maybe(string),
	data_block_value: string,
}

Em_Note_Entity :: struct {
	source_frame:     Ref,
	data_type:        Maybe(string),
	data_block_value: string,
}

Em_Gwt_Statement :: struct {
	entity_identifier: Ref,
}

Em_Gwt :: struct {
	source_frame:     Ref,
	given_statements: [dynamic]Em_Gwt_Statement,
	when_statements:  [dynamic]Em_Gwt_Statement,
	then_statements:  [dynamic]Em_Gwt_Statement,
}

Event_Model_Ast :: struct {
	// The whole token, keyword included: the grammar's own terminals get no value conversion.
	title:          Maybe(string),
	acc_title:      Maybe(string),
	acc_descr:      Maybe(string),
	model_entities: [dynamic]string,
	frames:         [dynamic]Em_Frame,
	data_entities:  [dynamic]Em_Data_Entity,
	note_entities:  [dynamic]Em_Note_Entity,
	gwt_entities:   [dynamic]Em_Gwt,
	source:         string,
}

@(private = "file")
at :: proc(r: ^common.Reader, kind: int) -> bool {
	return r.kinds[r.i] == kind
}

@(private = "file")
one :: proc(r: ^common.Reader, set: Kind_Set, expected: string) -> (string, ^shared.Error) {
	if has(set, r.kinds[r.i]) {
		return common.reader_take(r), nil
	}
	return "", common.reader_fail(r, expected)
}

@(private = "file")
qualified_name :: proc(r: ^common.Reader) -> (name: string, err: ^shared.Error) {
	name = common.reader_expect(r, T.id) or_return
	if r.kinds[r.i] != T.dot {
		return name, nil
	}
	// One builder for all the parts: a copy of the name for each part grows with the square of
	// their number.
	b := strings.builder_make()
	strings.write_string(&b, name)
	for common.reader_accept(r, T.dot) {
		next := common.reader_expect(r, T.id) or_return
		strings.write_byte(&b, '.')
		strings.write_string(&b, next)
	}
	return strings.to_string(b), nil
}

@(private = "file")
data_type :: proc(r: ^common.Reader) -> (type: Maybe(string), err: ^shared.Error) {
	if !common.reader_accept(r, T.tick) {
		return nil, nil
	}
	type = one(r, DATA_TYPE, "a data type") or_return
	common.reader_expect(r, T.tick) or_return
	return
}

@(private = "file")
statements :: proc(r: ^common.Reader) -> (out: [dynamic]Em_Gwt_Statement, err: ^shared.Error) {
	out = make([dynamic]Em_Gwt_Statement)
	for {
		one(r, ENTITY_TYPE, "an entity type") or_return
		id := common.reader_expect(r, T.id) or_return
		append(&out, Em_Gwt_Statement{entity_identifier = id})
		if !has(ENTITY_TYPE, r.kinds[r.i]) {
			break
		}
	}
	return out, nil
}

parse_event_model :: proc(src: string) -> (ast: ^Event_Model_Ast, err: ^shared.Error) {
	tokens := common.tokenize(src, EVENTMODELING_TOKENS, "eventmodeling") or_return
	reader := common.reader_make(tokens, EVENTMODELING_TOKENS, "eventmodeling")
	r := &reader
	ast = new(Event_Model_Ast)
	ast.source = src

	common.reader_expect(r, T.keyword) or_return
	for !at(r, -1) {
		kind := r.kinds[r.i]
		if kind == T.acc_descr {
			ast.acc_descr = common.reader_take(r)
		} else if kind == T.acc_title {
			ast.acc_title = common.reader_take(r)
		} else if kind == T.title {
			ast.title = common.reader_take(r)
		} else if kind == T.entity {
			r.i += 1
			append(&ast.model_entities, qualified_name(r) or_return)
		} else if has(TIME_FRAME, kind) || has(RESET_FRAME, kind) {
			frame := Em_Frame {
				type   = has(TIME_FRAME, kind) ? .EmTimeFrame : .EmResetFrame,
				offset = r.tokens.starts[r.i],
			}
			r.i += 1
			frame.name = common.reader_expect(r, T.frame_id) or_return
			frame.model_entity_type = one(r, ENTITY_TYPE, "an entity type") or_return
			frame.entity_identifier = qualified_name(r) or_return
			for common.reader_accept(r, T.arrow) {
				append(&frame.source_frames, common.reader_expect(r, T.frame_id) or_return)
			}
			if common.reader_accept(r, T.open) {
				frame.data_reference = common.reader_expect(r, T.id) or_return
				common.reader_expect(r, T.close) or_return
			}
			if at(r, T.tick) || at(r, T.inline) {
				type := data_type(r) or_return
				if t, ok := type.?; ok {
					frame.data_type = t
				}
				frame.data_inline_value = common.reader_expect(r, T.inline) or_return
			}
			append(&ast.frames, frame)
		} else if kind == T.data {
			r.i += 1
			entity := Em_Data_Entity {
				name = common.reader_expect(r, T.id) or_return,
			}
			entity.data_type = data_type(r) or_return
			entity.data_block_value = common.reader_expect(r, T.block) or_return
			append(&ast.data_entities, entity)
		} else if kind == T.note {
			r.i += 1
			note := Em_Note_Entity {
				source_frame = common.reader_expect(r, T.frame_id) or_return,
			}
			note.data_type = data_type(r) or_return
			note.data_block_value = common.reader_expect(r, T.block) or_return
			append(&ast.note_entities, note)
		} else if kind == T.gwt {
			r.i += 1
			gwt := Em_Gwt {
				source_frame = common.reader_expect(r, T.frame_id) or_return,
			}
			common.reader_expect(r, T.given) or_return
			gwt.given_statements = statements(r) or_return
			if common.reader_accept(r, T.when_) {
				gwt.when_statements = statements(r) or_return
			}
			common.reader_expect(r, T.then) or_return
			gwt.then_statements = statements(r) or_return
			append(&ast.gwt_entities, gwt)
		} else {
			return nil, common.reader_fail(r, "a frame, an entity, a data block, a note, or a specification")
		}
	}
	return ast, nil
}
