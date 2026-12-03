// Port of src/diagrams/agentflow/parser.ts.
package diagram_agentflow

import "core:strings"
import shared "../../shared"

// The upstream's tables of token types (a `Uint8Array` each) are sets.
@(private = "file")
ID :: bit_set[T]{.NUM, .NODE_STRING, .DOWN, .MINUS, .DEFAULT, .COMMA, .COLON, .AMP, .BRKT, .MULT, .UNICODE_TEXT}

@(private = "file")
ALPHANUM :: bit_set[T]{.NUM, .UNICODE_TEXT, .NODE_STRING, .DIR, .DOWN, .MINUS, .COMMA, .COLON, .AMP, .BRKT, .MULT}

@(private = "file")
NO_TAGS :: bit_set[T] {
	.NUM,
	.NODE_STRING,
	.SPACE,
	.MINUS,
	.AMP,
	.UNICODE_TEXT,
	.COLON,
	.MULT,
	.BRKT,
	.STYLE,
	.LINKSTYLE,
	.CLASSDEF,
	.CLASS,
	.CLICK,
	.GRAPH,
	.DIR,
	.flow,
	.connector,
	.global,
	.end,
	.DOWN,
	.UP,
	.START_LINK,
}

@(private = "file")
STYLE_PART :: bit_set[T]{.NUM, .NODE_STRING, .COLON, .SPACE, .BRKT, .STYLE}

@(private = "file")
SEPARATOR :: bit_set[T]{.NEWLINE, .SEMI, .EOF, .COMMENT}

// The id and the title are pointers, as `addSubGraph` compares the two objects.
@(private = "file")
Frame :: struct {
	global:    bool,
	// Token index of the `flow` keyword.
	at:        int,
	id:        ^Flow_Text,
	title:     ^Flow_Text,
	data:      Maybe(string),
	data_from: int,
	data_to:   int,
	list:      [dynamic]Doc_Item,
	collect:   bool,
}

@(private = "file")
TEXT_TOKENS :: "'UNICODE_TEXT', 'TEXT', 'TAGSTART'"
@(private = "file")
SEPARATORS :: "'COMMENT', 'SEMI', 'NEWLINE', 'EOF'"
@(private = "file")
TRAILING :: bit_set[T]{.COMMENT, .NEWLINE, .SPACE, .EOF}
@(private = "file")
NO_ITEMS: []string

// Mermaid trims spaces and tabs between a closing brace and the end of its line before parsing.
// const RE_BRACE_TRAIL = /}[^\S\n]*\n/g;
// A match is a `}`, the blanks after it that are not \n, and the \n after them. The byte ranges
// of the matches, in order.
@(private = "file")
RE_BRACE_TRAIL :: proc(source: string) -> [][2]int {
	out := make([dynamic][2]int)
	i := 0
	for {
		k := shared.index_from(source, "}", i)
		if k == -1 {
			break
		}
		j := k + 1
		for j < len(source) {
			r, w := shared.decode_at(source, j)
			if !shared.is_space(r) || r == '\n' {
				break
			}
			j += w
		}
		if j >= len(source) || source[j] != '\n' {
			i = k + 1
			continue
		}
		append(&out, [2]int{k, j + 1})
		i = j + 1
	}
	return out[:]
}

// The state of `parseAgentflow`, which the upstream keeps in its closure.
@(private = "file")
Parser :: struct {
	source:       string,
	src:          string,
	brace_trail:  [][2]int,
	types:        []T,
	texts:        []string,
	starts:       []int,
	locs:         []int,
	i:            int,
	pending_data: Maybe(string),
	data_from:    int,
	data_to:      int,
	db:           ^Agentflow_Db,
}

// `raw` parses the text as it is, the way Mermaid's generated parser does without its wrapper.
parse_agentflow :: proc(source: string, db: ^Agentflow_Db, raw := false) -> ^shared.Error {
	p := Parser {
		source = source,
		src    = source,
		db     = db,
	}
	if !raw && strings.contains_rune(source, '}') {
		p.brace_trail = RE_BRACE_TRAIL(source)
		if len(p.brace_trail) > 0 {
			b := strings.builder_make()
			at := 0
			for m in p.brace_trail {
				strings.write_string(&b, source[at:m[0]])
				strings.write_string(&b, "}\n")
				at = m[1]
			}
			strings.write_string(&b, source[at:])
			p.src = strings.to_string(b)
		}
	}
	tokens := tokenize(p.src)
	p.types = tokens.types[:]
	p.texts = tokens.texts[:]
	p.starts = tokens.starts[:]
	p.locs = tokens.locs[:]

	for p.types[p.i] == .SPACE || p.types[p.i] == .NEWLINE || p.types[p.i] == .COMMENT {
		p.i += 1
	}
	expect(&p, .GRAPH, "'SPACE', 'NEWLINE', 'COMMENT'") or_return
	if p.types[p.i] == .NODIR {
		p.i += 1
		set_direction(db, "TB")
	} else {
		dir := expect(&p, .DIR, "'NODIR'") or_return
		t := p.types[p.i]
		if t == .SPACE {
			for {
				p.i += 1
				if p.types[p.i] != .SPACE {
					break
				}
			}
			t = p.types[p.i]
			if t != .NEWLINE {
				return fail(&p, "'NEWLINE', 'SPACE'")
			}
		} else if t != .SEMI && t != .NEWLINE && t != .COMMENT {
			return fail(&p, "'COMMENT', 'SEMI', 'NEWLINE', 'SPACE'")
		}
		p.i += 1
		set_direction(db, dir)
	}
	document(&p) or_return
	if p.types[p.i] != .END {
		return fail(&p, STATEMENT_START)
	}
	return nil
}

@(private = "file")
fail :: proc(p: ^Parser, expected: string) -> ^shared.Error {
	t := p.types[p.i]
	at := shared.utf16_index(p.src, p.starts[p.i])
	if t == .EOF || t == .END {
		// Comments are tokens here, so skip trailing ones.
		k := p.i
		for k > 0 && (p.types[k - 1] in TRAILING) {
			k -= 1
		}
		at = shared.utf16_len(shared.js_trim_end(p.src[:p.starts[k]]))
	}
	if p.src != p.source {
		at = shared.input_offset({shared.replacements(p.source, p.brace_trail, 2)}, at)
	}
	if t == .ERROR {
		return shared.syntax_error("agentflow", p.source, at, "", true)
	}
	return shared.syntax_error(
		"agentflow",
		p.source,
		at,
		strings.concatenate({"Expecting ", expected, ", got '", TOKEN_NAMES[t], "'"}),
	)
}

// The span from the start of token `a` to the end of token `b`.
@(private = "file")
span :: proc(p: ^Parser, a, b: int) -> Loc {
	return {
		first_line = p.locs[4 * a],
		first_column = p.locs[4 * a + 1],
		last_line = p.locs[4 * b + 2],
		last_column = p.locs[4 * b + 3],
	}
}

@(private = "file")
expect :: proc(p: ^Parser, type: T, also := "") -> (string, ^shared.Error) {
	if p.types[p.i] != type {
		name := strings.concatenate({"'", TOKEN_NAMES[type], "'"})
		return "", fail(p, also != "" ? strings.concatenate({name, ", ", also}) : name)
	}
	p.i += 1
	return p.texts[p.i - 1], nil
}

@(private = "file")
separator :: proc(p: ^Parser) -> ^shared.Error {
	if p.types[p.i] not_in SEPARATOR {
		return fail(p, SEPARATORS)
	}
	p.i += 1
	return nil
}

// The texts of the tokens from `from` to the current one, joined.
@(private = "file")
joined :: proc(p: ^Parser, from: int) -> string {
	return p.i - from == 1 ? p.texts[from] : strings.concatenate(p.texts[from:p.i])
}

// The tokens from the current one that are in `set`, joined; the first one must be.
@(private = "file")
run :: proc(p: ^Parser, set: bit_set[T], expected: string) -> (string, ^shared.Error) {
	if p.types[p.i] not_in set {
		return "", fail(p, expected)
	}
	from := p.i
	p.i += 1
	for (p.types[p.i] in set) {
		p.i += 1
	}
	return joined(p, from), nil
}

@(private = "file")
id_string :: proc(p: ^Parser) -> (string, ^shared.Error) {
	return run(p, ID, "'NODE_STRING'")
}

@(private = "file")
alpha_num :: proc(p: ^Parser) -> (string, ^shared.Error) {
	return run(p, ALPHANUM, "'NODE_STRING'")
}

@(private = "file")
TEXT_PART :: bit_set[T]{.TEXT, .TAGSTART, .TAGEND, .UNICODE_TEXT}

@(private = "file")
text :: proc(p: ^Parser) -> (Flow_Text, ^shared.Error) {
	t := p.types[p.i]
	type: Label_Type
	if t == .STR {
		type = .String
	} else if t == .MD_STR {
		type = .Markdown
	} else if t in TEXT_PART {
		type = .Text
	} else {
		return {}, fail(p, TEXT_TOKENS + ", 'TAGEND', 'STR', 'MD_STR'")
	}
	from := p.i
	p.i += 1
	for (p.types[p.i] in TEXT_PART) {
		p.i += 1
	}
	return {joined(p, from), type}, nil
}

@(private = "file")
closed :: proc(p: ^Parser, type: T) -> ^shared.Error {
	_ = expect(p, type, TEXT_TOKENS) or_return
	return nil
}

@(private = "file")
edge_text :: proc(p: ^Parser) -> (Flow_Text, ^shared.Error) {
	t := p.types[p.i]
	type: Label_Type
	if t == .STR {
		type = .String
	} else if t == .MD_STR {
		type = .Markdown
	} else if t == .EDGE_TEXT || t == .UNICODE_TEXT {
		type = .Text
	} else {
		return {}, fail(p, "'EDGE_TEXT', 'STR', 'MD_STR'")
	}
	from := p.i
	p.i += 1
	for p.types[p.i] == .EDGE_TEXT || p.types[p.i] == .UNICODE_TEXT {
		p.i += 1
	}
	return {joined(p, from), type}, nil
}

@(private = "file")
text_no_tags :: proc(p: ^Parser) -> (Flow_Text, ^shared.Error) {
	t := p.types[p.i]
	type: Label_Type
	if t == .STR {
		type = .Text
	} else if t == .MD_STR {
		type = .Markdown
	} else if t in NO_TAGS {
		type = .Text
	} else {
		return {}, fail(p, "'NODE_STRING', 'STR', 'MD_STR'")
	}
	from := p.i
	p.i += 1
	for (p.types[p.i] in NO_TAGS) {
		p.i += 1
	}
	return {joined(p, from), type}, nil
}

@(private = "file")
shape_data :: proc(p: ^Parser) -> string {
	p.data_from = p.i
	from := p.i
	p.i += 1
	for p.types[p.i] == .SHAPE_DATA {
		p.i += 1
	}
	p.data_to = p.i - 1
	return joined(p, from)
}

@(private = "file")
attach :: proc(p: ^Parser, id: string, data: string, from, to: int) -> ^shared.Error {
	loc := span(p, from, to)
	add_vertex(p.db, id, metadata_text = data, metadata_loc = loc) or_return
	extend_vertex_mapping(p.db, id, loc)
	return nil
}

@(private = "file")
attach_data :: proc(p: ^Parser, id: string, frame: ^Frame) -> ^shared.Error {
	data, has := frame.data.?
	if !has {
		return nil
	}
	return add_vertex(p.db, id, metadata_text = data, metadata_loc = span(p, frame.data_from, frame.data_to))
}

@(private = "file")
vertex :: proc(p: ^Parser) -> (id: string, err: ^shared.Error) {
	db := p.db
	from := p.i
	id = id_string(p) or_return
	label: Maybe(Flow_Text)
	type: Maybe(string)
	props: ^shared.Yaml_Object
	#partial switch p.types[p.i] {
	case .SQS:
		p.i += 1
		label = text(p) or_return
		closed(p, .SQE) or_return
		type = "square"
	case .DOUBLECIRCLESTART:
		p.i += 1
		label = text(p) or_return
		closed(p, .DOUBLECIRCLEEND) or_return
		type = "doublecircle"
	case .PS:
		p.i += 1
		if p.types[p.i] == .PS {
			p.i += 1
			label = text(p) or_return
			closed(p, .PE) or_return
			expect(p, .PE) or_return
			type = "circle"
		} else {
			label = text(p) or_return
			closed(p, .PE) or_return
			type = "round"
		}
	case .ELLIPSE_START:
		p.i += 1
		label = text(p) or_return
		closed(p, .ELLIPSE_END) or_return
		type = "ellipse"
	case .STADIUMSTART:
		p.i += 1
		label = text(p) or_return
		closed(p, .STADIUMEND) or_return
		type = "stadium"
	case .SUBROUTINESTART:
		p.i += 1
		label = text(p) or_return
		closed(p, .SUBROUTINEEND) or_return
		type = "subroutine"
	case .VERTEX_WITH_PROPS_START:
		p.i += 1
		field := expect(p, .NODE_STRING) or_return
		expect(p, .COLON) or_return
		value := expect(p, .NODE_STRING) or_return
		expect(p, .PIPE) or_return
		label = text(p) or_return
		closed(p, .SQE) or_return
		type = "rect"
		props = shared.yaml_object_make()
		shared.yaml_set(props, field, value)
	case .CYLINDERSTART:
		p.i += 1
		label = text(p) or_return
		closed(p, .CYLINDEREND) or_return
		type = "cylinder"
	case .DIAMOND_START:
		p.i += 1
		if p.types[p.i] == .DIAMOND_START {
			p.i += 1
			label = text(p) or_return
			closed(p, .DIAMOND_STOP) or_return
			expect(p, .DIAMOND_STOP) or_return
			type = "hexagon"
		} else {
			label = text(p) or_return
			closed(p, .DIAMOND_STOP) or_return
			type = "diamond"
		}
	case .TAGEND:
		p.i += 1
		label = text(p) or_return
		closed(p, .SQE) or_return
		type = "odd"
	case .TRAPSTART:
		p.i += 1
		label = text(p) or_return
		if p.types[p.i] == .INVTRAPEND {
			p.i += 1
			type = "lean_right"
		} else {
			closed(p, .TRAPEND) or_return
			type = "trapezoid"
		}
	case .INVTRAPSTART:
		p.i += 1
		label = text(p) or_return
		if p.types[p.i] == .TRAPEND {
			p.i += 1
			type = "lean_left"
		} else {
			closed(p, .INVTRAPEND) or_return
			type = "inv_trapezoid"
		}
	}
	if props != nil {
		add_vertex(db, id, label, type, props = props) or_return
	} else if type != nil {
		add_vertex(db, id, label, type) or_return
	} else {
		add_vertex(db, id) or_return
	}
	add_vertex_mapping(db, id, type, span(p, from, p.i - 1))
	return id, nil
}

@(private = "file")
styled_vertex :: proc(p: ^Parser) -> (id: string, err: ^shared.Error) {
	id = vertex(p) or_return
	if p.types[p.i] == .STYLE_SEPARATOR {
		p.i += 1
		set_class(p.db, id, id_string(p) or_return)
	}
	return id, nil
}

@(private = "file")
node :: proc(p: ^Parser) -> (ids: [dynamic]string, err: ^shared.Error) {
	ids = make([dynamic]string)
	append(&ids, styled_vertex(p) or_return)
	p.pending_data = nil
	for {
		data: Maybe(string)
		if p.types[p.i] == .SHAPE_DATA {
			data = shape_data(p)
		}
		from := p.data_from
		to := p.data_to
		if p.types[p.i] != .SPACE {
			p.pending_data = data
			return ids, nil
		}
		for {
			p.i += 1
			if p.types[p.i] != .SPACE {
				break
			}
		}
		if p.types[p.i] != .AMP {
			if data != nil {
				return ids, fail(p, "'AMP'")
			}
			return ids, nil
		}
		p.i += 1
		if p.types[p.i] != .SPACE {
			return ids, fail(p, "'SPACE'")
		}
		for {
			p.i += 1
			if p.types[p.i] != .SPACE {
				break
			}
		}
		next := styled_vertex(p) or_return
		if d, has := data.?; has {
			attach(p, ids[len(ids) - 1], d, from, to) or_return
		}
		append(&ids, next)
	}
}

@(private = "file")
link :: proc(p: ^Parser) -> (info: Link_Info, err: ^shared.Error) {
	id: Maybe(string)
	if p.types[p.i] == .LINK_ID {
		id = p.texts[p.i]
		p.i += 1
	}
	if p.types[p.i] == .LINK {
		info = destruct_link(p.db, p.texts[p.i])
		p.i += 1
		if id != nil {
			info.id = id
		}
		if p.types[p.i] == .PIPE {
			p.i += 1
			info.text = text(p) or_return
			closed(p, .PIPE) or_return
			if p.types[p.i] == .SPACE {
				p.i += 1
			}
		}
		return info, nil
	}
	if p.types[p.i] == .START_LINK {
		start := p.texts[p.i]
		p.i += 1
		label := edge_text(p) or_return
		end := expect(p, .LINK, "'EDGE_TEXT'") or_return
		info = destruct_link(p.db, end, start)
		info.text = label
		if id != nil {
			info.id = id
		}
		return info, nil
	}
	return {}, fail(p, "'LINK', 'START_LINK'")
}

@(private = "file")
vertex_statement :: proc(p: ^Parser) -> (nodes: []string, err: ^shared.Error) {
	from := p.i
	stmt := node(p) or_return
	if data, has := p.pending_data.?; has {
		attach(p, stmt[len(stmt) - 1], data, p.data_from, p.data_to) or_return
	}
	// `nodes = next.concat(nodes)` at each link: the groups are kept, and joined once at the
	// end, the last one first, so that a long chain is not copied at each link.
	first := stmt[:]
	groups: [dynamic][]string
	append(&groups, stmt[:])
	for {
		t := p.types[p.i]
		if t != .LINK && t != .START_LINK && t != .LINK_ID {
			break
		}
		info := link(p) or_return
		next := node(p) or_return
		if data, has := p.pending_data.?; has {
			attach(p, next[len(next) - 1], data, p.data_from, p.data_to) or_return
		}
		add_link(p.db, stmt[:], next[:], info) or_return
		add_edge_mapping(p.db, next[:], span(p, from, p.i - 1))
		append(&groups, next[:])
		stmt = next
	}
	if len(groups) <= 1 {
		return first, nil
	}
	total := 0
	for g in groups {
		total += len(g)
	}
	out := make([dynamic]string, 0, total)
	#reverse for g in groups {
		append(&out, ..g)
	}
	return out[:], nil
}

@(private = "file")
style :: proc(p: ^Parser) -> (string, ^shared.Error) {
	return run(p, STYLE_PART, "'NODE_STRING', 'NUM', 'COLON', 'BRKT'")
}

@(private = "file")
styles_opt :: proc(p: ^Parser) -> (out: ^[dynamic]string, err: ^shared.Error) {
	out = new([dynamic]string)
	out^ = make([dynamic]string)
	append(out, style(p) or_return)
	for p.types[p.i] == .COMMA {
		p.i += 1
		append(out, style(p) or_return)
	}
	return out, nil
}

@(private = "file")
link_style_statement :: proc(p: ^Parser) -> ^shared.Error {
	p.i += 1
	expect(p, .SPACE) or_return
	positions := make([dynamic]string)
	if p.types[p.i] == .DEFAULT {
		append(&positions, p.texts[p.i])
		p.i += 1
	} else {
		append(&positions, expect(p, .NUM, "'DEFAULT'") or_return)
		for p.types[p.i] == .COMMA {
			p.i += 1
			append(&positions, expect(p, .NUM) or_return)
		}
	}
	expect(p, .SPACE) or_return
	if p.types[p.i] != .INTERPOLATE {
		update_link(p.db, positions[:], styles_opt(p) or_return) or_return
		return nil
	}
	p.i += 1
	expect(p, .SPACE) or_return
	interpolate := alpha_num(p) or_return
	if p.types[p.i] == .SPACE {
		p.i += 1
		styles := styles_opt(p) or_return
		update_link_interpolate(p.db, positions[:], interpolate) or_return
		update_link(p.db, positions[:], styles) or_return
	} else {
		update_link_interpolate(p.db, positions[:], interpolate) or_return
	}
	return nil
}

@(private = "file")
link_tail :: proc(p: ^Parser, id: string, url: string) -> ^shared.Error {
	if p.types[p.i] != .SPACE {
		set_link(p.db, id, url)
		return nil
	}
	p.i += 1
	if p.types[p.i] == .LINK_TARGET {
		set_link(p.db, id, url, p.texts[p.i])
		p.i += 1
		return nil
	}
	tooltip := expect(p, .STR, "'LINK_TARGET'") or_return
	if p.types[p.i] == .SPACE {
		p.i += 1
		set_link(p.db, id, url, expect(p, .LINK_TARGET) or_return)
	} else {
		set_link(p.db, id, url)
	}
	set_tooltip(p.db, id, tooltip)
	return nil
}

@(private = "file")
click_statement :: proc(p: ^Parser) -> ^shared.Error {
	id := p.texts[p.i]
	p.i += 1
	#partial switch p.types[p.i] {
	case .CALLBACKNAME:
		name := p.texts[p.i]
		p.i += 1
		has_args := p.types[p.i] == .CALLBACKARGS
		args: Maybe(string)
		if has_args {
			args = p.texts[p.i]
			p.i += 1
		}
		tooltip: Maybe(string)
		if p.types[p.i] == .SPACE {
			p.i += 1
			tooltip = expect(p, .STR) or_return
		}
		if has_args {
			set_click_event(p.db, id, name, args)
		} else {
			set_click_event(p.db, id, name)
		}
		if tooltip != nil {
			set_tooltip(p.db, id, tooltip)
		}
		return nil
	case .HREF:
		p.i += 1
		return link_tail(p, id, expect(p, .STR) or_return)
	case .STR:
		p.i += 1
		return link_tail(p, id, p.texts[p.i - 1])
	case:
		name := alpha_num(p) or_return
		if p.types[p.i] == .SPACE {
			p.i += 1
			tooltip := expect(p, .STR) or_return
			set_click_event(p.db, id, name)
			set_tooltip(p.db, id, tooltip)
		} else {
			set_click_event(p.db, id, name)
		}
	}
	return nil
}

// Reads `flow` or `connector` up to the separator: an id, an optional bracketed title, optional metadata.
@(private = "file")
header :: proc(p: ^Parser, at: int) -> (frame: Frame, err: ^shared.Error) {
	expect(p, .SPACE, SEPARATORS) or_return
	id := new_clone(text_no_tags(p) or_return)
	title := new_clone(Flow_Text{text = "", type = .Text})
	if p.types[p.i] == .SQS {
		p.i += 1
		title^ = text(p) or_return
		closed(p, .SQE) or_return
	}
	data: Maybe(string)
	if p.types[p.i] == .SHAPE_DATA {
		data = shape_data(p)
	}
	if p.types[p.i] not_in SEPARATOR {
		return {}, fail(p, SEPARATORS + ", 'SHAPE_DATA'")
	}
	return {
			global = false,
			at = at,
			id = id,
			title = title,
			data = data,
			data_from = p.data_from,
			data_to = p.data_to,
			list = make([dynamic]Doc_Item),
			collect = false,
		},
		nil
}

@(private = "file")
statement :: proc(p: ^Parser) -> (item: Doc_Item, err: ^shared.Error) {
	db := p.db
	t := p.types[p.i]
	#partial switch t {
	case .STYLE:
		p.i += 1
		expect(p, .SPACE) or_return
		id := id_string(p) or_return
		expect(p, .SPACE) or_return
		styles := styles_opt(p) or_return
		add_vertex(db, id, style = styles[:]) or_return
		separator(p) or_return
		return NO_ITEMS, nil
	case .LINKSTYLE:
		link_style_statement(p) or_return
		separator(p) or_return
		return NO_ITEMS, nil
	case .CLASSDEF:
		p.i += 1
		expect(p, .SPACE) or_return
		id := id_string(p) or_return
		expect(p, .SPACE) or_return
		styles := styles_opt(p) or_return
		add_class(db, id, styles[:])
		separator(p) or_return
		return NO_ITEMS, nil
	case .CLASS:
		p.i += 1
		expect(p, .SPACE) or_return
		ids := id_string(p) or_return
		expect(p, .SPACE) or_return
		set_class(db, ids, id_string(p) or_return)
		separator(p) or_return
		return NO_ITEMS, nil
	case .CLICK:
		click_statement(p) or_return
		separator(p) or_return
		return NO_ITEMS, nil
	case .connector:
		p.i += 1
		frame := header(p, p.i - 1) or_return
		sep := p.i
		p.i += 1
		id := add_connector(db, frame.id, frame.title)
		attach_data(p, id, &frame) or_return
		add_connector_mapping(db, frame.id, span(p, frame.at, frame.at), span(p, sep, sep))
		return id, nil
	case .direction_tb, .direction_bt, .direction_rl, .direction_lr, .direction_td:
		p.i += 1
		return Doc_Dir{value = DIRECTIONS[int(t) - int(T.direction_tb)]}, nil
	case .acc_title:
		p.i += 1
		value := shared.js_trim(expect(p, .acc_title_value) or_return)
		set_acc_title(db, value)
		return value, nil
	case .acc_descr:
		p.i += 1
		value := shared.js_trim(expect(p, .acc_descr_value) or_return)
		set_acc_description(db, value)
		return value, nil
	case .acc_descr_multiline_value:
		value := shared.js_trim(p.texts[p.i])
		p.i += 1
		set_acc_description(db, value)
		return value, nil
	case:
		if t not_in ID {
			return nil, fail(p, STATEMENT_START)
		}
		nodes := vertex_statement(p) or_return
		separator(p) or_return
		return nodes, nil
	}
}

// Blocks nest without recursion: each open one keeps the list and collect flag of its parent.
@(private = "file")
document :: proc(p: ^Parser) -> ^shared.Error {
	open := make([dynamic]Frame)
	list := make([dynamic]Doc_Item)
	collect := false
	for {
		t := p.types[p.i]
		if t == .END {
			break
		}
		if t == .end {
			frame, has := pop_safe(&open)
			if !has {
				break
			}
			at := p.i
			p.i += 1
			if frame.global {
				add_global(p.db, list[:])
				list = frame.list
				collect = frame.collect
				continue
			}
			id := add_sub_graph(p.db, frame.id, list[:], frame.title)
			attach_data(p, id, &frame) or_return
			add_subgraph_mapping(p.db, frame.id, span(p, frame.at, frame.at), span(p, at, at))
			list = frame.list
			collect = frame.collect
			if collect {
				append(&list, id)
			}
		} else if t == .SEMI || t == .NEWLINE || t == .SPACE || t == .EOF {
			if collect {
				append(&list, p.texts[p.i])
			}
			p.i += 1
		} else if t == .COMMENT {
			p.i += 1
		} else if t == .flow || t == .global {
			at := p.i
			p.i += 1
			frame: Frame
			if t == .global || p.types[p.i] in SEPARATOR {
				frame = {
					global  = t == .global,
					at      = at,
					list    = list,
					collect = collect,
				}
				separator(p) or_return
			} else {
				frame = header(p, at) or_return
				frame.list = list
				frame.collect = collect
				p.i += 1
			}
			append(&open, frame)
			list = make([dynamic]Doc_Item)
			collect = true
		} else {
			item := statement(p) or_return
			if collect {
				items, is_list := item.([]string)
				if !is_list || len(items) > 0 {
					append(&list, item)
				}
			}
		}
	}
	if len(open) > 0 {
		return fail(p, "'end'")
	}
	return nil
}

@(private = "file")
DIRECTIONS := [5]string{"TB", "BT", "RL", "LR", "TD"}
@(private = "file")
STATEMENT_START :: "'COMMENT', 'SEMI', 'NEWLINE', 'SPACE', 'EOF', 'flow', 'global', 'connector', 'acc_title', 'acc_descr', 'acc_descr_multiline_value', 'STYLE', 'LINKSTYLE', 'CLASSDEF', 'CLASS', 'CLICK', 'NODE_STRING'"
