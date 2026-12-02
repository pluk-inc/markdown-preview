// Port of src/diagrams/cynefin/parser.ts.
package diagram_cynefin

import "core:strings"
import shared "../../shared"
import common "../common"

@(private = "file")
T :: enum int {
	Keyword_Colon,
	Keyword,
	Arrow,
	Colon,
	Domain,
	Acc_Descr,
	Acc_Title,
	Title,
	String,
	Newline,
}

// /complex|complicated|clear|chaotic|confusion/y
@(private = "file")
match_domain_name :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	for name in DOMAIN_NAMES {
		if strings.has_prefix(src[at:], name) {
			return at + len(name)
		}
	}
	return -1
}

CYNEFIN_TOKENS := []common.Token_Type {
	{name = "cynefin-beta:", pattern = "cynefin-beta:"},
	common.keyword("cynefin-beta"),
	{name = "-->", pattern = "-->"},
	{name = ":", pattern = ":"},
	{name = "DOMAIN_NAME", regex = match_domain_name},
	common.ACC_DESCR,
	common.ACC_TITLE,
	common.TITLE,
	common.STRING,
	common.NEWLINE,
	common.WHITESPACE,
	common.YAML,
	common.DIRECTIVE,
	common.SINGLE_LINE_COMMENT,
}

Domain_Name :: enum u8 {
	Complex,
	Complicated,
	Clear,
	Chaotic,
	Confusion,
}

// The names in the order in which the pattern above tries them.
DOMAIN_NAMES := [Domain_Name]string {
	.Complex     = "complex",
	.Complicated = "complicated",
	.Clear       = "clear",
	.Chaotic     = "chaotic",
	.Confusion   = "confusion",
}

@(private = "file")
domain_name :: proc(text: string) -> Domain_Name {
	for name, d in DOMAIN_NAMES {
		if name == text {
			return d
		}
	}
	return .Complex
}

Domain_Item_Ast :: struct {
	label: string,
}

Domain_Block_Ast :: struct {
	domain: Domain_Name,
	items:  [dynamic]Domain_Item_Ast,
}

Transition_Ast :: struct {
	from:  Domain_Name,
	to:    Domain_Name,
	label: Maybe(string),
}

Cynefin_Ast :: struct {
	title:       Maybe(string),
	acc_title:   Maybe(string),
	acc_descr:   Maybe(string),
	domains:     [dynamic]Domain_Block_Ast,
	transitions: [dynamic]Transition_Ast,
}

@(private = "file")
skip_lines :: proc(r: ^common.Reader) {
	for r.kinds[r.i] == int(T.Newline) {
		r.i += 1
	}
}

parse_cynefin :: proc(src: string) -> (ast: ^Cynefin_Ast, err: ^shared.Error) {
	tokens := common.tokenize(src, CYNEFIN_TOKENS, "cynefin") or_return
	reader := common.reader_make(tokens, CYNEFIN_TOKENS, "cynefin")
	r := &reader
	ast = new(Cynefin_Ast)

	skip_lines(r)
	if common.reader_kind(r) != int(T.Keyword) && common.reader_kind(r) != int(T.Keyword_Colon) {
		return nil, common.reader_fail(r, "'cynefin-beta'")
	}
	r.i += 1
	for common.reader_kind(r) != -1 {
		#partial switch T(common.reader_kind(r)) {
		case .Newline:
			r.i += 1
		case .Acc_Descr:
			ast.acc_descr = common.acc_descr_value(common.reader_take(r))
			common.end_of_line(r, int(T.Newline)) or_return
		case .Acc_Title:
			ast.acc_title = common.acc_title_value(common.reader_take(r))
			common.end_of_line(r, int(T.Newline)) or_return
		case .Title:
			ast.title = common.title_value(common.reader_take(r))
			common.end_of_line(r, int(T.Newline)) or_return
		case .Domain:
			name := domain_name(common.reader_take(r))
			if common.reader_accept(r, int(T.Arrow)) {
				to := common.reader_expect(r, int(T.Domain)) or_return
				transition := Transition_Ast{from = name, to = domain_name(to)}
				if common.reader_accept(r, int(T.Colon)) {
					text := common.reader_expect(r, int(T.String)) or_return
					transition.label = common.string_value(text)
				}
				common.end_of_line(r, int(T.Newline)) or_return
				append(&ast.transitions, transition)
			} else {
				block := Domain_Block_Ast{domain = name}
				skip_lines(r)
				for r.kinds[r.i] == int(T.String) {
					append(&block.items, Domain_Item_Ast{label = common.string_value(common.reader_take(r))})
					skip_lines(r)
				}
				append(&ast.domains, block)
			}
		case:
			return nil, common.reader_fail(r, "a domain, a transition, a title, or a line break")
		}
	}
	return ast, nil
}
