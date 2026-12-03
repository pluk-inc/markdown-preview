// Port of src/diagrams/info/parser.ts.
package diagram_info

import shared "../../shared"
import common "../common"

T :: enum {
	show_info,
	info,
	acc_descr,
	acc_title,
	title,
	newline,
}

INFO_TOKENS := []common.Token_Type {
	common.keyword("showInfo"),
	common.keyword("info"),
	common.ACC_DESCR,
	common.ACC_TITLE,
	common.TITLE,
	common.NEWLINE,
	common.WHITESPACE,
	common.YAML,
	common.DIRECTIVE,
	common.SINGLE_LINE_COMMENT,
}

Info_Ast :: struct {
	title:     Maybe(string),
	acc_title: Maybe(string),
	acc_descr: Maybe(string),
}

@(private = "file")
skip_newlines :: proc "contextless" (r: ^common.Reader) {
	for common.reader_kind(r) == int(T.newline) {
		r.i += 1
	}
}

parse_info :: proc(src: string) -> (ast: ^Info_Ast, err: ^shared.Error) {
	tokens := common.tokenize(src, INFO_TOKENS, "info") or_return
	reader := common.reader_make(tokens, INFO_TOKENS, "info")
	r := &reader
	ast = new(Info_Ast)

	skip_newlines(r)
	common.reader_expect(r, int(T.info)) or_return
	skip_newlines(r)
	if common.reader_accept(r, int(T.show_info)) {
		skip_newlines(r)
	}
	for common.reader_kind(r) != -1 {
		kind := common.reader_kind(r)
		if kind == int(T.acc_descr) {
			ast.acc_descr = common.acc_descr_value(common.reader_take(r))
		} else if kind == int(T.acc_title) {
			ast.acc_title = common.acc_title_value(common.reader_take(r))
		} else if kind == int(T.title) {
			ast.title = common.title_value(common.reader_take(r))
		} else {
			return nil, common.reader_fail(r, "a title or the end of input")
		}
		if common.reader_kind(r) == -1 {
			break
		}
		if common.reader_kind(r) != int(T.newline) {
			return nil, common.reader_fail(r, "a line break or the end of input")
		}
		skip_newlines(r)
	}
	return ast, nil
}
