// Port of src/diagrams/wardley/parser.ts.
package diagram_wardley

import "core:strings"
import shared "../../shared"
import common "../common"

T :: enum {
	lbracket,
	comma,
	rbracket,
	at,
	slash,
	lparen,
	rparen,
	minus,
	lbrace,
	rbrace,
	number,
	arrow,
	link_port,
	link_arrow,
	link_label,
	strategy,
	wardley,
	size,
	evolution,
	anchor,
	component,
	label,
	inertia,
	evolve,
	pipeline,
	note,
	annotations,
	annotation,
	accelerator,
	deaccelerator,
	name,
	ws,
	acc_descr,
	acc_title,
	title,
	int,
	string,
	id,
	newline,
}

// Answers as WARDLEY_NUMBER's pattern does. The pattern reads a whole run of digits before it
// finds there is no fraction, and would do so again from every digit of a long run.
//
// /[0-9]+\.[0-9]+/y. `from` and `end` are `state.values[0]` and `[1]`.
@(private = "file")
number_scanner :: proc(src: string, p: int, _: int, _: ^common.Token_Type, state: ^common.Scan_State) -> int {
	if p < state.values[0] || p >= state.values[1] {
		state.values[0] = p
		state.values[1] = shared.digits_end(src, p)
	}
	end := state.values[1]
	if end == p || end >= len(src) || src[end] != '.' {
		return -1
	}
	stop := shared.digits_end(src, end + 1)
	return stop > end + 1 ? stop : -1
}

// /->/y
@(private = "file")
match_arrow :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	return strings.has_prefix(src[at:], "->") ? at + 2 : -1
}

// /-->|-\.->|>|\+'[^']*'<>|\+'[^']*'<|\+'[^']*'>/y
@(private = "file")
match_link_arrow :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	rest := src[at:]
	if strings.has_prefix(rest, "-->") {
		return at + 3
	}
	if strings.has_prefix(rest, "-.->") {
		return at + 4
	}
	if strings.has_prefix(rest, ">") {
		return at + 1
	}
	if !strings.has_prefix(rest, "+'") {
		return -1
	}
	close := strings.index_byte(rest[2:], '\'')
	if close < 0 {
		return -1
	}
	end := at + 2 + close + 1
	if strings.has_prefix(src[end:], "<>") {
		return end + 2
	}
	if strings.has_prefix(src[end:], "<") || strings.has_prefix(src[end:], ">") {
		return end + 1
	}
	return -1
}

ARROW :: common.Token_Type {
	name  = "ARROW",
	regex = match_arrow,
	first = "-",
}

LINK_ARROW :: common.Token_Type {
	name  = "LINK_ARROW",
	regex = match_link_arrow,
	first = "->+",
}

// The upstream's `word(name, text)`: the text as a regular expression, which has no character
// that is special there but `-`, a literal outside a class.
@(private = "file")
match_word :: proc(src: string, at: int, type: ^common.Token_Type) -> int {
	return strings.has_prefix(src[at:], type.word) ? at + len(type.word) : -1
}

@(private = "file")
word :: proc "contextless" (name: string, text: string) -> common.Token_Type {
	return {name = name, regex = match_word, word = text, first = text[:1]}
}

// /\+<>|\+>|\+</y
@(private = "file")
match_link_port :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	rest := src[at:]
	if strings.has_prefix(rest, "+<>") {
		return at + 3
	}
	if strings.has_prefix(rest, "+>") || strings.has_prefix(rest, "+<") {
		return at + 2
	}
	return -1
}

// /;[^\n\r]+/y
@(private = "file")
match_link_label :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	if at >= len(src) || src[at] != ';' {
		return -1
	}
	i := at + 1
	for i < len(src) && src[i] != '\n' && src[i] != '\r' {
		i += 1
	}
	return i > at + 1 ? i : -1
}

// /build|buy|outsource|market/y
@(private = "file")
match_strategy :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	for s in ([]string{"build", "buy", "outsource", "market"}) {
		if strings.has_prefix(src[at:], s) {
			return at + len(s)
		}
	}
	return -1
}

// `(?:[A-Za-z0-9_()&]|-(?!>))*` from byte `at`: where the run ends.
@(private = "file")
name_part :: proc "contextless" (src: string, at: int) -> int {
	i := at
	for i < len(src) {
		c := src[i]
		if shared.is_word(rune(c)) || c == '(' || c == ')' || c == '&' {
			i += 1
		} else if c == '-' && !(i + 1 < len(src) && src[i + 1] == '>') {
			i += 1
		} else {
			break
		}
	}
	return i
}

// /(?!title\s|accTitle|accDescr)[A-Za-z](?:[A-Za-z0-9_()&]|-(?!>))*(?:[ \t]+[A-Za-z(](?:[A-Za-z0-9_()&]|-(?!>))*)*/y
@(private = "file")
match_name_with_spaces :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	rest := src[at:]
	if strings.has_prefix(rest, "title") && 5 < len(rest) && shared.is_space(shared.rune_at(rest, 5)) {
		return -1
	}
	if strings.has_prefix(rest, "accTitle") || strings.has_prefix(rest, "accDescr") {
		return -1
	}
	if at >= len(src) || !shared.is_letter(rune(src[at])) {
		return -1
	}
	end := name_part(src, at + 1)
	for {
		p := end
		for p < len(src) && (src[p] == ' ' || src[p] == '\t') {
			p += 1
		}
		if p == end || p >= len(src) || !(shared.is_letter(rune(src[p])) || src[p] == '(') {
			return end
		}
		end = name_part(src, p + 1)
	}
}

@(private = "file")
LETTERS :: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"

WARDLEY_TOKENS := []common.Token_Type {
	{name = "[", pattern = "["},
	{name = ",", pattern = ","},
	{name = "]", pattern = "]"},
	{name = "@", pattern = "@"},
	{name = "/", pattern = "/"},
	{name = "(", pattern = "("},
	{name = ")", pattern = ")"},
	{name = "-", pattern = "-", longer = {"ARROW", "LINK_ARROW", "YAML"}},
	{name = "{", pattern = "{"},
	{name = "}", pattern = "}"},
	{name = "WARDLEY_NUMBER", first = "0123456789", scanner = number_scanner},
	ARROW,
	{name = "LINK_PORT", regex = match_link_port, first = "+"},
	LINK_ARROW,
	{name = "LINK_LABEL", regex = match_link_label, first = ";"},
	{name = "STRATEGY", regex = match_strategy, first = "bom"},
	word("KW_WARDLEY", "wardley-beta"),
	word("KW_SIZE", "size"),
	word("KW_EVOLUTION", "evolution"),
	word("KW_ANCHOR", "anchor"),
	word("KW_COMPONENT", "component"),
	word("KW_LABEL", "label"),
	word("KW_INERTIA", "inertia"),
	word("KW_EVOLVE", "evolve"),
	word("KW_PIPELINE", "pipeline"),
	word("KW_NOTE", "note"),
	word("KW_ANNOTATIONS", "annotations"),
	word("KW_ANNOTATION", "annotation"),
	word("KW_ACCELERATOR", "accelerator"),
	word("KW_DEACCELERATOR", "deaccelerator"),
	{name = "NAME_WITH_SPACES", regex = match_name_with_spaces, first = LETTERS},
	{name = "WS", regex = match_ws, hidden = true, first = "\t "},
	common.acc_descr(),
	common.ACC_TITLE,
	common.TITLE,
	{name = "INT", regex = common.match_int, first = "0123456789"},
	common.STRING,
	{name = "ID", regex = common.match_id, first = "_0123456789" + LETTERS},
	common.NEWLINE,
	common.WHITESPACE,
	common.YAML,
	common.DIRECTIVE,
	common.SINGLE_LINE_COMMENT,
}

// /[ \t]+/y
@(private = "file")
match_ws :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	i := at
	for i < len(src) && (src[i] == ' ' || src[i] == '\t') {
		i += 1
	}
	return i > at ? i : -1
}

Label_Ast :: struct {
	neg_x:    bool,
	offset_x: f64,
	neg_y:    bool,
	offset_y: f64,
}

Stage_Ast :: struct {
	name:        string,
	boundary:    Maybe(f64),
	second_name: Maybe(string),
}

Component_Ast :: struct {
	name:       string,
	visibility: f64,
	evolution:  f64,
	label:      Maybe(Label_Ast),
	// The decorator's strategy.
	decorator:  Maybe(string),
	inertia:    bool,
}

Pipeline_Component_Ast :: struct {
	name:      string,
	evolution: f64,
	label:     Maybe(Label_Ast),
}

Link_Ast :: struct {
	from:       string,
	from_port:  Maybe(string),
	arrow:      Maybe(string),
	to:         string,
	to_port:    Maybe(string),
	link_label: Maybe(string),
}

Placed_Ast :: struct {
	name: string,
	x:    f64,
	y:    f64,
}

Anchor_Ast :: struct {
	name:       string,
	visibility: f64,
	evolution:  f64,
}

Evolve_Ast :: struct {
	component: string,
	target:    f64,
}

Pipeline_Ast :: struct {
	parent:     string,
	components: []Pipeline_Component_Ast,
}

Note_Ast :: struct {
	text:       string,
	visibility: f64,
	evolution:  f64,
}

Annotations_Ast :: struct {
	x: f64,
	y: f64,
}

Annotation_Ast :: struct {
	number: f64,
	x:      f64,
	y:      f64,
	text:   string,
}

Wardley_Ast :: struct {
	title:          Maybe(string),
	acc_title:      Maybe(string),
	acc_descr:      Maybe(string),
	size:           Maybe(Wardley_Size),
	evolution:      Maybe([]Stage_Ast),
	anchors:        [dynamic]Anchor_Ast,
	components:     [dynamic]Component_Ast,
	links:          [dynamic]Link_Ast,
	evolves:        [dynamic]Evolve_Ast,
	pipelines:      [dynamic]Pipeline_Ast,
	notes:          [dynamic]Note_Ast,
	annotations:    [dynamic]Annotations_Ast,
	annotation:     [dynamic]Annotation_Ast,
	accelerators:   [dynamic]Placed_Ast,
	deaccelerators: [dynamic]Placed_Ast,
}

// The closures of `parseWardley`, as procedures of its reader.
@(private = "file")
at :: proc "contextless" (r: ^common.Reader, kind: T) -> bool {
	return r.kinds[r.i] == int(kind)
}

@(private = "file")
at_end :: proc "contextless" (r: ^common.Reader) -> bool {
	return r.kinds[r.i] == -1
}

@(private = "file")
is_name :: proc "contextless" (r: ^common.Reader) -> bool {
	return at(r, .string) || at(r, .id) || at(r, .name)
}

@(private = "file")
name :: proc(r: ^common.Reader) -> (string, ^shared.Error) {
	if at(r, .string) {
		return common.string_value(common.reader_take(r)), nil
	}
	if at(r, .id) || at(r, .name) {
		return common.reader_take(r), nil
	}
	return "", common.reader_fail(r, "a name")
}

@(private = "file")
number :: proc(r: ^common.Reader) -> (value: f64, err: ^shared.Error) {
	text := common.reader_expect(r, int(T.number)) or_return
	return shared.js_string_to_number(text), nil
}

// `parseInt` of an INT token, which has decimal digits only.
@(private = "file")
int_value :: proc(r: ^common.Reader) -> (value: f64, err: ^shared.Error) {
	text := common.reader_expect(r, int(T.int)) or_return
	return shared.js_string_to_number(text), nil
}

@(private = "file")
coordinate :: proc(r: ^common.Reader) -> (f64, ^shared.Error) {
	if at(r, .number) {
		return shared.js_string_to_number(common.reader_take(r)), nil
	}
	return int_value(r)
}

@(private = "file")
pair :: proc(r: ^common.Reader, read: proc(r: ^common.Reader) -> (f64, ^shared.Error)) -> (first: f64, second: f64, err: ^shared.Error) {
	common.reader_expect(r, int(T.lbracket)) or_return
	first = read(r) or_return
	common.reader_expect(r, int(T.comma)) or_return
	second = read(r) or_return
	common.reader_expect(r, int(T.rbracket)) or_return
	return
}

@(private = "file")
label :: proc(r: ^common.Reader) -> (out: Label_Ast, err: ^shared.Error) {
	common.reader_expect(r, int(T.label)) or_return
	common.reader_expect(r, int(T.lbracket)) or_return
	out.neg_x = common.reader_accept(r, int(T.minus))
	out.offset_x = int_value(r) or_return
	common.reader_expect(r, int(T.comma)) or_return
	out.neg_y = common.reader_accept(r, int(T.minus))
	out.offset_y = int_value(r) or_return
	common.reader_expect(r, int(T.rbracket)) or_return
	return
}

@(private = "file")
stage :: proc(r: ^common.Reader) -> (out: Stage_Ast, err: ^shared.Error) {
	out.name = name(r) or_return
	if common.reader_accept(r, int(T.at)) {
		out.boundary = number(r) or_return
	}
	if common.reader_accept(r, int(T.slash)) {
		out.second_name = name(r) or_return
	}
	return
}

parse_wardley :: proc(src: string) -> (ast: ^Wardley_Ast, err: ^shared.Error) {
	tokens := common.tokenize(src, WARDLEY_TOKENS, "wardley") or_return
	reader := common.reader_make(tokens, WARDLEY_TOKENS, "wardley")
	r := &reader
	ast = new(Wardley_Ast)

	for at(r, .newline) {
		r.i += 1
	}
	common.reader_expect(r, int(T.wardley)) or_return
	for !at_end(r) {
		#partial switch T(common.reader_kind(r)) {
		case .newline:
			r.i += 1
		case .acc_descr:
			ast.acc_descr = common.acc_descr_value(common.reader_take(r))
			common.end_of_line(r, int(T.newline)) or_return
		case .acc_title:
			ast.acc_title = common.acc_title_value(common.reader_take(r))
			common.end_of_line(r, int(T.newline)) or_return
		case .title:
			ast.title = common.title_value(common.reader_take(r))
			common.end_of_line(r, int(T.newline)) or_return
		case .size:
			r.i += 1
			width, height := pair(r, int_value) or_return
			common.end_of_line(r, int(T.newline)) or_return
			ast.size = Wardley_Size{width, height}
		case .evolution:
			r.i += 1
			stages := make([dynamic]Stage_Ast)
			append(&stages, stage(r) or_return)
			common.reader_expect(r, int(T.arrow)) or_return
			append(&stages, stage(r) or_return)
			for common.reader_accept(r, int(T.arrow)) {
				append(&stages, stage(r) or_return)
			}
			common.end_of_line(r, int(T.newline)) or_return
			ast.evolution = stages[:]
		case .anchor:
			r.i += 1
			anchor := name(r) or_return
			visibility, evolution := pair(r, number) or_return
			common.end_of_line(r, int(T.newline)) or_return
			append(&ast.anchors, Anchor_Ast{anchor, visibility, evolution})
		case .component:
			r.i += 1
			component := Component_Ast {
				name = name(r) or_return,
			}
			component.visibility, component.evolution = pair(r, number) or_return
			if at(r, .label) {
				component.label = label(r) or_return
			}
			if at(r, .lparen) && r.kinds[r.i + 1] == int(T.strategy) {
				r.i += 1
				component.decorator = common.reader_take(r)
				common.reader_expect(r, int(T.rparen)) or_return
			}
			if common.reader_accept(r, int(T.inertia)) {
				component.inertia = true
			} else if common.reader_accept(r, int(T.lparen)) {
				common.reader_expect(r, int(T.inertia)) or_return
				common.reader_expect(r, int(T.rparen)) or_return
				component.inertia = true
			}
			common.end_of_line(r, int(T.newline)) or_return
			append(&ast.components, component)
		case .evolve:
			r.i += 1
			component := name(r) or_return
			target := number(r) or_return
			common.end_of_line(r, int(T.newline)) or_return
			append(&ast.evolves, Evolve_Ast{component, target})
		case .pipeline:
			r.i += 1
			parent := name(r) or_return
			common.reader_expect(r, int(T.lbrace)) or_return
			common.reader_expect(r, int(T.newline)) or_return
			for at(r, .newline) {
				r.i += 1
			}
			components := make([dynamic]Pipeline_Component_Ast)
			for {
				common.reader_expect(r, int(T.component)) or_return
				component := Pipeline_Component_Ast {
					name = name(r) or_return,
				}
				common.reader_expect(r, int(T.lbracket)) or_return
				component.evolution = number(r) or_return
				common.reader_expect(r, int(T.rbracket)) or_return
				if at(r, .label) {
					component.label = label(r) or_return
				}
				common.end_of_line(r, int(T.newline)) or_return
				append(&components, component)
				if !at(r, .component) {
					break
				}
			}
			common.reader_expect(r, int(T.rbrace)) or_return
			common.end_of_line(r, int(T.newline)) or_return
			append(&ast.pipelines, Pipeline_Ast{parent, components[:]})
		case .note:
			r.i += 1
			text := common.string_value(common.reader_expect(r, int(T.string)) or_return)
			visibility, evolution := pair(r, number) or_return
			common.end_of_line(r, int(T.newline)) or_return
			append(&ast.notes, Note_Ast{text, visibility, evolution})
		case .annotations:
			r.i += 1
			x, y := pair(r, coordinate) or_return
			common.end_of_line(r, int(T.newline)) or_return
			append(&ast.annotations, Annotations_Ast{x, y})
		case .annotation:
			r.i += 1
			n := int_value(r) or_return
			common.reader_expect(r, int(T.comma)) or_return
			x, y := pair(r, coordinate) or_return
			text := common.string_value(common.reader_expect(r, int(T.string)) or_return)
			common.end_of_line(r, int(T.newline)) or_return
			append(&ast.annotation, Annotation_Ast{n, x, y, text})
		case .accelerator, .deaccelerator:
			slow := common.reader_kind(r) == int(T.deaccelerator)
			r.i += 1
			force := name(r) or_return
			x, y := pair(r, number) or_return
			common.end_of_line(r, int(T.newline)) or_return
			if slow {
				append(&ast.deaccelerators, Placed_Ast{force, x, y})
			} else {
				append(&ast.accelerators, Placed_Ast{force, x, y})
			}
		case:
			if !is_name(r) {
				return nil, common.reader_fail(r, "a statement")
			}
			link: Link_Ast
			link.from = name(r) or_return
			if at(r, .link_port) {
				link.from_port = common.reader_take(r)
			}
			if at(r, .link_arrow) || at(r, .arrow) {
				link.arrow = common.reader_take(r)
			}
			link.to = name(r) or_return
			if at(r, .link_port) {
				link.to_port = common.reader_take(r)
			}
			if at(r, .link_label) {
				link.link_label = shared.js_trim(common.reader_take(r)[1:])
			}
			common.end_of_line(r, int(T.newline)) or_return
			append(&ast.links, link)
		}
	}
	return ast, nil
}
