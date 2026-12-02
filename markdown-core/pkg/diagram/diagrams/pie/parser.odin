// Port of src/diagrams/pie/parser.ts.
package diagram_pie

import shared "../../shared"
import common "../common"

// The upstream's `const enum T`: the index of each type in `PIE_TOKENS`.
@(private = "file")
T_SHOW_DATA :: 0
@(private = "file")
T_PIE :: 1
@(private = "file")
T_COLON :: 2
@(private = "file")
T_NUMBER :: 3
@(private = "file")
T_ACC_DESCR :: 4
@(private = "file")
T_ACC_TITLE :: 5
@(private = "file")
T_TITLE :: 6
@(private = "file")
T_STRING :: 7
@(private = "file")
T_NEWLINE :: 8

@(private = "file")
byte_is :: proc "contextless" (src: string, i: int, c: u8) -> bool {
	return i >= 0 && i < len(src) && src[i] == c
}

// Answers as NUMBER_PIE's pattern does. The pattern reads a whole run of digits before it finds
// there is no fraction, and would do so again from every digit of a long run of zeros.
//
// The closure's variables `from`, `end` and `fraction` are `state.values[0]`, `[1]` and `[2]`.
@(private = "file")
number_scanner :: proc(src: string, p: int, _previous: int, _type: ^common.Token_Type, state: ^common.Scan_State) -> int {
	from := &state.values[0]
	end := &state.values[1]
	fraction := &state.values[2]
	at := byte_is(src, p, '-') ? p + 1 : p
	if at < from^ || at >= end^ {
		from^ = at
		end^ = shared.digits_end(src, at)
		fraction^ = -1
		if end^ > at && byte_is(src, end^, '.') {
			stop := shared.digits_end(src, end^ + 1)
			length := stop - end^ - 1
			if length > 0 && !byte_is(src, stop, '.') {
				fraction^ = stop
			} else if length > 1 {
				fraction^ = stop - 1
			}
		}
	}
	if end^ == at {
		return -1
	}
	if fraction^ >= 0 {
		return fraction^
	}
	if byte_is(src, at, '0') {
		return byte_is(src, at + 1, '.') ? -1 : at + 1
	}
	if !byte_is(src, end^, '.') {
		return end^
	}
	return end^ - 1 > at ? end^ - 1 : -1
}

PIE_TOKENS := [?]common.Token_Type {
	common.keyword("showData"),
	common.keyword("pie"),
	{name = ":", pattern = ":"},
	// /(?:-?[0-9]+\.[0-9]+(?!\.))|(?:-?(0|[1-9][0-9]*)(?!\.))/y
	{name = "NUMBER_PIE", scanner = number_scanner, first = "-0123456789"},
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

Pie_Section :: struct {
	label: string,
	value: f64,
}

Pie_Ast :: struct {
	show_data: bool,
	title:     Maybe(string),
	acc_title: Maybe(string),
	acc_descr: Maybe(string),
	sections:  [dynamic]Pie_Section,
}

parse_pie :: proc(src: string) -> (ast: Pie_Ast, err: ^shared.Error) {
	r := common.reader_make(common.tokenize(src, PIE_TOKENS[:], "pie") or_return, PIE_TOKENS[:], "pie")

	for common.reader_kind(&r) == T_NEWLINE {
		r.i += 1
	}
	common.reader_expect(&r, T_PIE) or_return
	ast.show_data = common.reader_accept(&r, T_SHOW_DATA)
	for common.reader_kind(&r) != -1 {
		switch common.reader_kind(&r) {
		case T_NEWLINE:
			r.i += 1
		case T_ACC_DESCR:
			ast.acc_descr = common.acc_descr_value(common.reader_take(&r))
			common.end_of_line(&r, T_NEWLINE) or_return
		case T_ACC_TITLE:
			ast.acc_title = common.acc_title_value(common.reader_take(&r))
			common.end_of_line(&r, T_NEWLINE) or_return
		case T_TITLE:
			ast.title = common.title_value(common.reader_take(&r))
			common.end_of_line(&r, T_NEWLINE) or_return
		case T_STRING:
			label := common.string_value(common.reader_take(&r))
			common.reader_expect(&r, T_COLON) or_return
			value := shared.js_string_to_number(common.reader_expect(&r, T_NUMBER) or_return)
			append(&ast.sections, Pie_Section{label, value})
			common.end_of_line(&r, T_NEWLINE) or_return
		case:
			return {}, common.reader_fail(&r, "a section, a title, or a line break")
		}
	}
	return ast, nil
}
