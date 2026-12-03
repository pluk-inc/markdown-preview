// Port of src/diagrams/architecture/parser.ts.
package diagram_architecture

import "core:strings"
import common "../common"
import shared "../../shared"

Token_Type :: common.Token_Type

@(private = "file")
T :: enum int {
	header,
	junction,
	service,
	column,
	group,
	align,
	row,
	dashes,
	in_,
	colon,
	dash,
	direction,
	arrowGroup,
	into,
	accDescr,
	accTitle,
	title,
	string,
	id,
	newline,
	whitespace,
	yaml,
	directive,
	comment,
	icon,
	label,
}

@(private = "file")
ID :: Token_Type {
	name  = "ID",
	regex = common.match_id,
}

// `word(text)`: `{ name: text, pattern: text, longer: [ID] }`, written out in the table, whose
// compound literals are static.

// /L|R|T|B/y
@(private = "file")
match_direction :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if at < len(src) && (src[at] == 'L' || src[at] == 'R' || src[at] == 'T' || src[at] == 'B') {
		return at + 1
	}
	return -1
}

// /\{group\}/y
@(private = "file")
match_arrow_group :: proc(src: string, at: int, _: ^Token_Type) -> int {
	return strings.has_prefix(src[at:], "{group}") ? at + 7 : -1
}

// /<|>/y
@(private = "file")
match_arrow_into :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if at < len(src) && (src[at] == '<' || src[at] == '>') {
		return at + 1
	}
	return -1
}

// String.raw`[-\w]*\w`
@(private = "file")
match_name_rest :: proc(src: string, at: int, _: ^Token_Type) -> int {
	end := -1
	for p := at; p < len(src) && (shared.is_word(rune(src[p])) || src[p] == '-'); p += 1 {
		if src[p] != '-' {
			end = p + 1
		}
	}
	return end
}

// /\([\w-:]+\)/y: the class is a word character, `-` or `:`.
@(private = "file")
match_icon :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if at >= len(src) || src[at] != '(' {
		return -1
	}
	p := at + 1
	for p < len(src) && (shared.is_word(rune(src[p])) || src[p] == '-' || src[p] == ':') {
		p += 1
	}
	if p == at + 1 || p >= len(src) || src[p] != ')' {
		return -1
	}
	return p + 1
}

// `.`: a character that is not a line terminator. The length of the one at `p`, or 0.
@(private = "file")
any_char :: proc(src: string, p: int) -> int {
	if p >= len(src) || src[p] == '\n' || src[p] == '\r' {
		return 0
	}
	if strings.has_prefix(src[p:], " ") || strings.has_prefix(src[p:], " ") {
		return 0
	}
	return shared.width_at(src, p)
}

// `"([^"\\]|\\.)*"` (or with `'`) at `p`: where it ends, or -1.
@(private = "file")
quoted_at :: proc(src: string, p: int, quote: u8) -> int {
	if p >= len(src) || src[p] != quote {
		return -1
	}
	p := p + 1
	for p < len(src) {
		c := src[p]
		if c == quote {
			return p + 1
		}
		if c == '\\' {
			w := any_char(src, p + 1)
			if w == 0 {
				return -1
			}
			p += 1 + w
			continue
		}
		p += 1
	}
	return -1
}

// /\[(?:"([^"\\]|\\.)*"|'([^'\\]|\\.)*'|[^\[\]\r\n]+)\]/y
@(private = "file")
match_label :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if at >= len(src) || src[at] != '[' {
		return -1
	}
	for quote in ([2]u8{'"', '\''}) {
		end := quoted_at(src, at + 1, quote)
		if end >= 0 && end < len(src) && src[end] == ']' {
			return end + 1
		}
	}
	p := at + 1
	for p < len(src) && src[p] != '[' && src[p] != ']' && src[p] != '\r' && src[p] != '\n' {
		p += 1
	}
	if p == at + 1 || p >= len(src) || src[p] != ']' {
		return -1
	}
	return p + 1
}

// The direction letters come before identifiers and have no longer alternative, so Mermaid
// reads an id that starts with L, R, T or B as a direction followed by the rest.
ARCHITECTURE_TOKENS := []Token_Type {
	{name = "architecture-beta", pattern = "architecture-beta", longer = {"ID"}}, // word('architecture-beta')
	{name = "junction", pattern = "junction", longer = {"ID"}}, // word('junction')
	{name = "service", pattern = "service", longer = {"ID"}}, // word('service')
	{name = "column", pattern = "column", longer = {"ID"}}, // word('column')
	{name = "group", pattern = "group", longer = {"ID"}}, // word('group')
	{name = "align", pattern = "align", longer = {"ID"}}, // word('align')
	{name = "row", pattern = "row", longer = {"ID"}}, // word('row')
	{name = "--", pattern = "--", longer = {"YAML"}},
	{name = "in", pattern = "in", longer = {"ID"}}, // word('in')
	{name = ":", pattern = ":"},
	{name = "-", pattern = "-", longer = {"YAML"}},
	{name = "ARROW_DIRECTION", regex = match_direction, first = "LRTB"},
	{name = "ARROW_GROUP", regex = match_arrow_group, first = "{"},
	{name = "ARROW_INTO", regex = match_arrow_into, first = "<>"},
	common.ACC_DESCR,
	common.ACC_TITLE,
	common.title_before(match_name_rest),
	common.STRING,
	ID,
	common.NEWLINE,
	common.WHITESPACE,
	common.YAML,
	common.DIRECTIVE,
	common.SINGLE_LINE_COMMENT,
	{name = "ARCH_ICON", regex = match_icon, first = "("},
	{name = "ARCH_TITLE", regex = match_label, first = "["},
}

Side :: enum u8 {
	L,
	R,
	T,
	B,
}

SIDE_NAMES := [Side]string {
	.L = "L",
	.R = "R",
	.T = "T",
	.B = "B",
}

Group_Ast :: struct {
	id:    string,
	icon:  Maybe(string),
	title: Maybe(string),
	in_:    Maybe(string),
}

Service_Ast :: struct {
	id:        string,
	icon:      Maybe(string),
	icon_text: Maybe(string),
	title:     Maybe(string),
	in_:        Maybe(string),
}

Junction_Ast :: struct {
	id: string,
	in_: Maybe(string),
}

Edge_Ast :: struct {
	lhs_id:    string,
	lhs_group: bool,
	lhs_dir:   Side,
	lhs_into:  bool,
	title:     Maybe(string),
	rhs_into:  bool,
	rhs_dir:   Side,
	rhs_id:    string,
	rhs_group: bool,
}

Alignment_Ast :: struct {
	direction: string, // 'row' | 'column'
	members:   [dynamic]string,
}

Architecture_Ast :: struct {
	title:      Maybe(string),
	acc_title:  Maybe(string),
	acc_descr:  Maybe(string),
	groups:     [dynamic]Group_Ast,
	services:   [dynamic]Service_Ast,
	junctions:  [dynamic]Junction_Ast,
	edges:      [dynamic]Edge_Ast,
	alignments: [dynamic]Alignment_Ast,
}

// `text.slice(1, -1)`.
@(private = "file")
inner :: proc(text: string) -> string {
	return len(text) >= 2 ? text[1:len(text) - 1] : ""
}

// Mermaid's ArchitectureValueConverter for ARCH_TITLE.
@(private = "file")
label_value :: proc(text: string) -> string {
	result := shared.js_trim(inner(text))
	if (strings.has_prefix(result, `"`) && strings.has_suffix(result, `"`)) || (strings.has_prefix(result, "'") && strings.has_suffix(result, "'")) {
		result, _ = strings.replace_all(inner(result), `\"`, `"`)
		result, _ = strings.replace_all(result, `\'`, "'")
	}
	return shared.js_trim(result)
}

@(private = "file")
side_of :: proc(text: string) -> Side {
	switch text {
	case "L":
		return .L
	case "R":
		return .R
	case "T":
		return .T
	}
	return .B
}

parse_architecture :: proc(src: string) -> (ast: Architecture_Ast, err: ^shared.Error) {
	tokens := common.tokenize(src, ARCHITECTURE_TOKENS, "architecture") or_return
	reader := common.reader_make(tokens, ARCHITECTURE_TOKENS, "architecture")
	r := &reader
	ast = {
		groups     = make([dynamic]Group_Ast),
		services   = make([dynamic]Service_Ast),
		junctions  = make([dynamic]Junction_Ast),
		edges      = make([dynamic]Edge_Ast),
		alignments = make([dynamic]Alignment_Ast),
	}

	kind :: proc "contextless" (r: ^common.Reader) -> int {
		return common.reader_kind(r)
	}
	is :: proc "contextless" (r: ^common.Reader, k: T) -> bool {
		return r.kinds[r.i] == int(k)
	}
	accept :: proc "contextless" (r: ^common.Reader, k: T) -> bool {
		return common.reader_accept(r, int(k))
	}
	expect :: proc(r: ^common.Reader, k: T) -> (string, ^shared.Error) {
		return common.reader_expect(r, int(k))
	}

	for kind(r) == int(T.newline) {
		r.i += 1
	}
	expect(r, .header) or_return
	for kind(r) != -1 {
		#partial switch T(kind(r)) {
		case .newline:
			r.i += 1
			continue
		case .accDescr:
			ast.acc_descr = common.acc_descr_value(common.reader_take(r))
		case .accTitle:
			ast.acc_title = common.acc_title_value(common.reader_take(r))
		case .title:
			ast.title = common.title_value(common.reader_take(r))
		case .group:
			r.i += 1
			group := Group_Ast {
				id = expect(r, .id) or_return,
			}
			if is(r, .icon) {
				group.icon = inner(common.reader_take(r))
			}
			if is(r, .label) {
				group.title = label_value(common.reader_take(r))
			}
			if accept(r, .in_) {
				group.in_ = expect(r, .id) or_return
			}
			append(&ast.groups, group)
		case .service:
			r.i += 1
			service := Service_Ast {
				id = expect(r, .id) or_return,
			}
			if is(r, .string) {
				service.icon_text = common.string_value(common.reader_take(r))
			} else if is(r, .icon) {
				service.icon = inner(common.reader_take(r))
			}
			if is(r, .label) {
				service.title = label_value(common.reader_take(r))
			}
			if accept(r, .in_) {
				service.in_ = expect(r, .id) or_return
			}
			append(&ast.services, service)
		case .junction:
			r.i += 1
			junction := Junction_Ast {
				id = expect(r, .id) or_return,
			}
			if accept(r, .in_) {
				junction.in_ = expect(r, .id) or_return
			}
			append(&ast.junctions, junction)
		case .id:
			lhs_id := common.reader_take(r)
			lhs_group := accept(r, .arrowGroup)
			expect(r, .colon) or_return
			lhs_dir := side_of(expect(r, .direction) or_return)
			lhs_into := accept(r, .into)
			title: Maybe(string)
			if !accept(r, .dashes) {
				if !is(r, .dash) {
					return ast, common.reader_fail(r, "'--' or '-'")
				}
				r.i += 1
				title = label_value(expect(r, .label) or_return)
				expect(r, .dash) or_return
			}
			rhs_into := accept(r, .into)
			rhs_dir := side_of(expect(r, .direction) or_return)
			expect(r, .colon) or_return
			rhs_id := expect(r, .id) or_return
			rhs_group := accept(r, .arrowGroup)
			append(&ast.edges, Edge_Ast{lhs_id, lhs_group, lhs_dir, lhs_into, title, rhs_into, rhs_dir, rhs_id, rhs_group})
		case .align:
			r.i += 1
			if !is(r, .row) && !is(r, .column) {
				return ast, common.reader_fail(r, "'row' or 'column'")
			}
			direction := common.reader_take(r)
			members := make([dynamic]string)
			append(&members, expect(r, .id) or_return)
			append(&members, expect(r, .id) or_return)
			for is(r, .id) {
				append(&members, common.reader_take(r))
			}
			append(&ast.alignments, Alignment_Ast{direction, members})
		case:
			return ast, common.reader_fail(r, "a group, a service, a junction, an edge, an alignment, a title, or a line break")
		}
		common.end_of_line(r, int(T.newline)) or_return
	}
	return ast, nil
}
