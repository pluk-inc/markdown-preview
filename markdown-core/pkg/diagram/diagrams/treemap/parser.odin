// Port of src/diagrams/treemap/parser.ts.
package diagram_treemap

import "core:strings"
import shared "../../shared"
import common "../common"

@(private = "file")
T :: enum {
	accDescr,
	accTitle,
	title,
	keyword,
	classDef,
	styleSeparator,
	separator,
	comma,
	indentation,
	whitespace,
	comment,
	newline,
	id,
	number,
	string,
}

// String.raw`\w`
@(private = "file")
match_word_char :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	return at < len(src) && shared.is_word(rune(src[at])) ? at + 1 : -1
}

// /treemap-beta|treemap/y
@(private = "file")
match_keyword :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	if strings.has_prefix(src[at:], "treemap-beta") {
		return at + 12
	}
	return strings.has_prefix(src[at:], "treemap") ? at + 7 : -1
}

// `\s+` from byte `at`: where the run of blanks ends (`at` for none).
@(private = "file")
spaces :: proc(src: string, at: int) -> int {
	p := at
	for p < len(src) {
		r, w := shared.decode_at(src, p)
		if !shared.is_space(r) {
			break
		}
		p += w
	}
	return p
}

// classDef\s+([a-zA-Z_][a-zA-Z0-9_]+)(?:\s+([^;\r\n]*))?(?:;)? from byte `at`: the end of the
// match (or -1), the name, and the style text with whether its group took part. The token's
// pattern and RE_CLASS_DEF are the same pattern (`\w` is [a-zA-Z0-9_]).
@(private = "file")
class_def :: proc(src: string, at: int) -> (end: int, name: string, style: string, has_style: bool) {
	if !strings.has_prefix(src[at:], "classDef") {
		return -1, "", "", false
	}
	p := spaces(src, at + 8)
	if p == at + 8 || p >= len(src) {
		return -1, "", "", false
	}
	c := src[p]
	if !(c == '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) {
		return -1, "", "", false
	}
	q := p + 1
	for q < len(src) && shared.is_word(rune(src[q])) {
		q += 1
	}
	if q - p < 2 {
		return -1, "", "", false
	}
	name = src[p:q]
	end = q
	if s := spaces(src, q); s > q {
		e := s
		for e < len(src) && src[e] != ';' && src[e] != '\r' && src[e] != '\n' {
			e += 1
		}
		style = src[s:e]
		has_style = true
		end = e
	}
	if end < len(src) && src[end] == ';' {
		end += 1
	}
	return
}

@(private = "file")
match_class_def :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	end, _, _, _ := class_def(src, at)
	return end
}

// /:::/y
@(private = "file")
match_style_separator :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	return strings.has_prefix(src[at:], ":::") ? at + 3 : -1
}

// /:/y
@(private = "file")
match_separator :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	return at < len(src) && src[at] == ':' ? at + 1 : -1
}

// /,/y
@(private = "file")
match_comma :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	return at < len(src) && src[at] == ',' ? at + 1 : -1
}

// /[ \t]{1,}/y, and /[ \t]+/y
@(private = "file")
match_blanks :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	p := at
	for p < len(src) && (src[p] == ' ' || src[p] == '\t') {
		p += 1
	}
	return p > at ? p : -1
}

// /\%\%[^\n]*/y
@(private = "file")
match_comment :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	if !strings.has_prefix(src[at:], "%%") {
		return -1
	}
	p := at + 2
	for p < len(src) && src[p] != '\n' {
		p += 1
	}
	return p
}

// /[a-zA-Z_][a-zA-Z0-9_]*/y
@(private = "file")
match_id :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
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

// /[0-9_\.\,]+/y
@(private = "file")
match_number :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	p := at
	for p < len(src) && ((src[p] >= '0' && src[p] <= '9') || src[p] == '_' || src[p] == '.' || src[p] == ',') {
		p += 1
	}
	return p > at ? p : -1
}

// /"[^"]*"|'[^']*'/y
@(private = "file")
match_string :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	if at >= len(src) || (src[at] != '"' && src[at] != '\'') {
		return -1
	}
	close := strings.index_byte(src[at + 1:], src[at])
	return close < 0 ? -1 : at + 1 + close + 1
}

// Mermaid's treemap grammar has its own terminals. Every run of spaces or tabs is an INDENTATION
// token, since that comes before WS, and line breaks are hidden, so rows are told apart by their
// tokens alone and the indentation of a row is whatever whitespace precedes it.
TREEMAP_TOKENS := []common.Token_Type {
	common.ACC_DESCR,
	common.ACC_TITLE,
	common.title_before(match_word_char),
	{name = "TREEMAP_KEYWORD", regex = match_keyword, first = "t"},
	{name = "CLASS_DEF", regex = match_class_def, first = "c"},
	{name = "STYLE_SEPARATOR", regex = match_style_separator, first = ":"},
	{name = "SEPARATOR", regex = match_separator, first = ":"},
	{name = "COMMA", regex = match_comma, first = ","},
	{name = "INDENTATION", regex = match_blanks, first = " \t"},
	{name = "WS", regex = match_blanks, hidden = true, first = " \t"},
	{name = "ML_COMMENT", regex = match_comment, hidden = true, first = "%"},
	{name = "NL", regex = common.match_newline, hidden = true, first = "\r\n"},
	{name = "ID2", regex = match_id, first = "_abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"},
	{name = "NUMBER2", regex = match_number, first = "0123456789_.,"},
	{name = "STRING2", regex = match_string, first = `"'`},
}

// const RE_CLASS_DEF = /classDef\s+([A-Z_a-z]\w+)(?:\s+([^\n\r;]*))?;?/;
// The text is a CLASS_DEF token, which starts with the match.
@(private = "file")
RE_CLASS_DEF :: proc(text: string) -> (name: string, style: string, has_style: bool) {
	_, name, style, has_style = class_def(text, 0)
	return
}

Section_Ast :: struct {
	name:           string,
	class_selector: Maybe(string),
}

Leaf_Ast :: struct {
	name:           string,
	value:          f64,
	class_selector: Maybe(string),
}

Treemap_Row_Ast :: struct {
	indent: Maybe(int),
	item:   union {
		Section_Ast,
		Leaf_Ast,
	},
}

Class_Def_Ast :: struct {
	indent:     Maybe(int),
	class_name: string,
	style_text: Maybe(string),
}

Treemap_Ast :: struct {
	title:        Maybe(string),
	acc_title:    Maybe(string),
	acc_descr:    Maybe(string),
	treemap_rows: [dynamic]union {
		Treemap_Row_Ast,
		Class_Def_Ast,
	},
}

@(private = "file")
class_selector :: proc(r: ^common.Reader) -> (selector: Maybe(string), err: ^shared.Error) {
	if common.reader_accept(r, int(T.styleSeparator)) {
		return common.reader_expect(r, int(T.id))
	}
	return nil, nil
}

parse_treemap :: proc(src: string) -> (ast: ^Treemap_Ast, err: ^shared.Error) {
	tokens := common.tokenize(src, TREEMAP_TOKENS, "treemap") or_return
	reader := common.reader_make(tokens, TREEMAP_TOKENS, "treemap")
	r := &reader
	kinds := r.kinds
	ast = new(Treemap_Ast)

	common.reader_expect(r, int(T.keyword)) or_return
	for common.reader_kind(r) != -1 {
		kind := common.reader_kind(r)
		if kind == int(T.accDescr) {
			ast.acc_descr = common.acc_descr_value(common.reader_take(r))
			continue
		}
		if kind == int(T.accTitle) {
			ast.acc_title = common.acc_title_value(common.reader_take(r))
			continue
		}
		if kind == int(T.title) {
			ast.title = common.title_value(common.reader_take(r))
			continue
		}
		if kind != int(T.indentation) && kind != int(T.string) && kind != int(T.classDef) {
			return nil, common.reader_fail(r, "a node, a class definition, or a title")
		}

		indent: Maybe(int)
		if kind == int(T.indentation) {
			indent = len(common.reader_take(r))
		}
		if common.reader_kind(r) == int(T.classDef) {
			name, style, has_style := RE_CLASS_DEF(common.reader_take(r))
			row := Class_Def_Ast {
				class_name = name,
			}
			if has_style && style != "" {
				row.style_text = style
			}
			row.indent = indent
			append(&ast.treemap_rows, row)
			continue
		}

		quoted := common.reader_expect(r, int(T.string)) or_return
		name := quoted[1:len(quoted) - 1]
		// A leaf is a name followed by a colon or comma, with or without whitespace before it.
		after := kinds[r.i] == int(T.indentation) ? r.i + 1 : r.i
		row: Treemap_Row_Ast
		if kinds[after] == int(T.separator) || kinds[after] == int(T.comma) {
			r.i = after + 1
			common.reader_accept(r, int(T.indentation))
			number := common.reader_expect(r, int(T.number)) or_return
			digits, _ := strings.remove_all(number, ",")
			leaf := Leaf_Ast {
				name  = name,
				value = shared.js_parse_float(digits),
			}
			leaf.class_selector = class_selector(r) or_return
			row.item = leaf
		} else {
			section := Section_Ast {
				name = name,
			}
			section.class_selector = class_selector(r) or_return
			row.item = section
		}
		row.indent = indent
		append(&ast.treemap_rows, row)
	}
	return ast, nil
}
