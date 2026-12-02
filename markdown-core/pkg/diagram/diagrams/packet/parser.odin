// Port of src/diagrams/packet/parser.ts.
package diagram_packet

import common "../common"
import shared "../../shared"

@(private = "file")
T :: enum int {
	packetBeta,
	packet,
	dash,
	plus,
	colon,
	accDescr,
	accTitle,
	title,
	int,
	string,
	newline,
}

PACKET_TOKENS := [?]common.Token_Type {
	{name = "packet-beta", pattern = "packet-beta"},
	common.keyword("packet"),
	// A front matter block also starts with dashes, so Langium lets it win over a dash.
	{name = "-", pattern = "-", longer = {"YAML"}},
	{name = "+", pattern = "+"},
	{name = ":", pattern = ":"},
	common.ACC_DESCR,
	common.ACC_TITLE,
	common.TITLE,
	{name = "INT", regex = common.match_int, first = "0123456789"},
	common.STRING,
	common.NEWLINE,
	common.WHITESPACE,
	common.YAML,
	common.DIRECTIVE,
	common.SINGLE_LINE_COMMENT,
}

Packet_Block_Ast :: struct {
	start: Maybe(f64),
	end:   Maybe(f64),
	bits:  Maybe(f64),
	label: string,
}

Packet_Ast :: struct {
	title:     Maybe(string),
	acc_title: Maybe(string),
	acc_descr: Maybe(string),
	blocks:    [dynamic]Packet_Block_Ast,
}

parse_packet :: proc(src: string) -> (ast: Packet_Ast, err: ^shared.Error) {
	tokens := common.tokenize(src, PACKET_TOKENS[:], "packet") or_return
	r := common.reader_make(tokens, PACKET_TOKENS[:], "packet")
	ast.blocks = make([dynamic]Packet_Block_Ast)

	for common.reader_kind(&r) == int(T.newline) {
		r.i += 1
	}
	if !common.reader_accept(&r, int(T.packetBeta)) {
		common.reader_expect(&r, int(T.packet)) or_return
	}
	for common.reader_kind(&r) != -1 {
		switch T(common.reader_kind(&r)) {
		case .newline:
			r.i += 1
		case .accDescr:
			ast.acc_descr = common.acc_descr_value(common.reader_take(&r))
			common.end_of_line(&r, int(T.newline)) or_return
		case .accTitle:
			ast.acc_title = common.acc_title_value(common.reader_take(&r))
			common.end_of_line(&r, int(T.newline)) or_return
		case .title:
			ast.title = common.title_value(common.reader_take(&r))
			common.end_of_line(&r, int(T.newline)) or_return
		case .int, .plus:
			block := Packet_Block_Ast{label = ""}
			if common.reader_accept(&r, int(T.plus)) {
				block.bits = shared.js_string_to_number(common.reader_expect(&r, int(T.int)) or_return)
			} else {
				block.start = shared.js_string_to_number(common.reader_take(&r))
				if common.reader_accept(&r, int(T.dash)) {
					block.end = shared.js_string_to_number(common.reader_expect(&r, int(T.int)) or_return)
				}
			}
			common.reader_expect(&r, int(T.colon)) or_return
			block.label = common.string_value(common.reader_expect(&r, int(T.string)) or_return)
			append(&ast.blocks, block)
			common.end_of_line(&r, int(T.newline)) or_return
		case .packetBeta, .packet, .dash, .colon, .string:
			return ast, common.reader_fail(&r, "a field, a title, or a line break")
		}
	}
	return ast, nil
}
