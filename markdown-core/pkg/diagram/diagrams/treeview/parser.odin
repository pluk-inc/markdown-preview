// Port of src/diagrams/treeview/parser.ts.
package diagram_treeview

import "core:strings"
import shared "../../shared"
import common "../common"

@(private = "file")
T :: enum int {
	Keyword,
	Acc_Descr,
	Acc_Title,
	Title,
	Class_Annotation,
	Icon_Annotation,
	Desc_Annotation,
	Indentation,
	Quoted_Name,
	Ws,
	Comment,
	Newline,
	Bare_Name,
}

// `isBlank(src.charCodeAt(at))`: false past the end, as for NaN.
@(private = "file")
blank_at :: proc "contextless" (src: string, at: int) -> bool {
	return at < len(src) && (src[at] == ' ' || src[at] == '\t')
}

@(private = "file")
annotation_at :: proc(src: string, at: int) -> bool {
	if strings.has_prefix(src[at:], "##") || strings.has_prefix(src[at:], "icon(") {
		return true
	}
	if !strings.has_prefix(src[at:], ":::") {
		return false
	}
	i := at + 3
	for blank_at(src, i) {
		i += 1
	}
	if i >= len(src) {
		return false
	}
	c := src[i]
	return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95
}

// The pattern looks ahead from every blank for an annotation, which rescans long runs of blanks.
// This looks once per run.
@(private = "file")
match_bare_name :: proc(src: string, at: int, _: int, _: ^common.Token_Type, _: ^common.Scan_State) -> int {
	if at >= len(src) {
		return -1
	}
	first := src[at]
	if first == ' ' || first == '\t' || first == 10 || first == 13 || first == 34 || first == 39 {
		return -1
	}
	if strings.has_prefix(src[at:], ":::") || strings.has_prefix(src[at:], "icon(") || strings.has_prefix(src[at:], "##") {
		return -1
	}
	n := len(src)
	i := at + shared.width_at(src, at)
	for i < n {
		c := src[i]
		if c == 10 || c == 13 {
			break
		}
		if c == ' ' || c == '\t' {
			j := i + 1
			for blank_at(src, j) {
				j += 1
			}
			if annotation_at(src, j) {
				break
			}
			i = j
		} else {
			i += 1
		}
	}
	return i
}

// /(?!:::|icon\(|##)[^ \t\n\r"'](?:(?![ \t]+:::[ \t]*[A-Za-z_]|[ \t]+icon\(|[ \t]+##)[^\n\r])*/y,
// read by `match_bare_name`.
@(private = "file")
BARE_NAME :: common.Token_Type {
	name  = "BARE_NAME",
	match = match_bare_name,
}

// /[ \t]+/y: where the blanks from `at` end.
@(private = "file")
blanks :: proc "contextless" (src: string, at: int) -> int {
	at := at
	for blank_at(src, at) {
		at += 1
	}
	return at
}

// `[\w-]*` from `at`.
@(private = "file")
word_dashes :: proc "contextless" (src: string, at: int) -> int {
	at := at
	for at < len(src) && (shared.is_word(rune(src[at])) || src[at] == '-') {
		at += 1
	}
	return at
}

// String.raw`(?!%%)[^\n\r]`
@(private = "file")
match_title_rest :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	if at >= len(src) || strings.has_prefix(src[at:], "%%") || src[at] == '\n' || src[at] == '\r' {
		return -1
	}
	return at + shared.width_at(src, at)
}

// /[ \t]+:::[ \t]*[A-Za-z_][\w-]*/y
@(private = "file")
match_class_annotation :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	p := blanks(src, at)
	if p == at || !strings.has_prefix(src[p:], ":::") {
		return -1
	}
	p = blanks(src, p + 3)
	if p >= len(src) {
		return -1
	}
	c := src[p]
	if !((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '_') {
		return -1
	}
	return word_dashes(src, p + 1)
}

// /[ \t]+icon\([\w-]*(?::[\w-]+)?\)/y
@(private = "file")
match_icon_annotation :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	p := blanks(src, at)
	if p == at || !strings.has_prefix(src[p:], "icon(") {
		return -1
	}
	p = word_dashes(src, p + 5)
	if p < len(src) && src[p] == ':' {
		q := word_dashes(src, p + 1)
		if q > p + 1 {
			p = q
		}
	}
	if p < len(src) && src[p] == ')' {
		return p + 1
	}
	return -1
}

// /[ \t]+##[^\n\r]*/y
@(private = "file")
match_desc_annotation :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	p := blanks(src, at)
	if p == at || !strings.has_prefix(src[p:], "##") {
		return -1
	}
	p += 2
	for p < len(src) && src[p] != '\n' && src[p] != '\r' {
		p += 1
	}
	return p
}

// /[ \t]{1,}/y and /[ \t]+/y
@(private = "file")
match_blanks :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	p := blanks(src, at)
	return p == at ? -1 : p
}

// /"[^"]*"|'[^']*'/y
@(private = "file")
match_quoted_name :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	if at >= len(src) || (src[at] != '"' && src[at] != '\'') {
		return -1
	}
	close := strings.index_byte(src[at + 1:], src[at])
	return close == -1 ? -1 : at + 1 + close + 1
}

// /\%\%[^\n]*/y
@(private = "file")
match_comment :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	if !strings.has_prefix(src[at:], "%%") {
		return -1
	}
	end := strings.index_byte(src[at:], '\n')
	return end == -1 ? len(src) : at + end
}

TREEVIEW_TOKENS := []common.Token_Type {
	common.with(common.keyword("treeView-beta"), longer = {"BARE_NAME"}),
	common.acc_descr(),
	common.ACC_TITLE,
	common.title_before(match_title_rest),
	{name = "CLASS_ANNOTATION", regex = match_class_annotation},
	{name = "ICON_ANNOTATION", regex = match_icon_annotation},
	{name = "DESC_ANNOTATION", regex = match_desc_annotation},
	{name = "INDENTATION", regex = match_blanks},
	{name = "QUOTED_NAME", regex = match_quoted_name},
	{name = "WS", regex = match_blanks, hidden = true},
	{name = "ML_COMMENT", regex = match_comment, hidden = true},
	{name = "NL", regex = common.match_newline, hidden = true},
	BARE_NAME,
}

Tree_Node_Ast :: struct {
	indent:           Maybe(int),
	name:             string,
	class_annotation: Maybe(string),
	icon_annotation:  Maybe(string),
	desc_annotation:  Maybe(string),
}

Tree_View_Ast :: struct {
	title:     Maybe(string),
	acc_title: Maybe(string),
	acc_descr: Maybe(string),
	nodes:     [dynamic]Tree_Node_Ast,
}

// Mermaid's TreeViewValueConverter, by terminal name. INDENTATION gives a number, which is
// `indentation_value`.
convert_value :: proc(rule: string, input: string) -> Maybe(string) {
	switch rule {
	case "QUOTED_NAME":
		return input[1:len(input) - 1]
	case "BARE_NAME":
		return strings.trim_right(input, " \t")
	case "CLASS_ANNOTATION":
		return shared.js_trim(shared.js_trim(input)[3:])
	case "ICON_ANNOTATION":
		trimmed := shared.js_trim(input)
		return trimmed[5:len(trimmed) - 1]
	case "DESC_ANNOTATION":
		return shared.js_trim(shared.js_trim(input)[2:])
	}
	return nil
}

// `convertValue('INDENTATION', input)`: `input?.length || 0`.
indentation_value :: proc(input: string) -> int {
	return shared.utf16_len(input)
}

parse_tree_view :: proc(src: string) -> (ast: ^Tree_View_Ast, err: ^shared.Error) {
	tokens := common.tokenize(src, TREEVIEW_TOKENS, "treeView") or_return
	reader := common.reader_make(tokens, TREEVIEW_TOKENS, "treeView")
	r := &reader
	ast = new(Tree_View_Ast)
	common.reader_expect(r, int(T.Keyword)) or_return
	for {
		kind := T(common.reader_kind(r))
		if kind == .Acc_Descr {
			ast.acc_descr = common.acc_descr_value(common.reader_take(r))
		} else if kind == .Acc_Title {
			ast.acc_title = common.acc_title_value(common.reader_take(r))
		} else if kind == .Title {
			ast.title = common.title_value(common.reader_take(r))
		} else {
			break
		}
	}
	for common.reader_kind(r) != -1 {
		node: Tree_Node_Ast
		if common.reader_kind(r) == int(T.Indentation) {
			node.indent = shared.utf16_len(common.reader_take(r))
		}
		if common.reader_kind(r) == int(T.Quoted_Name) {
			text := common.reader_take(r)
			node.name = text[1:len(text) - 1]
		} else if common.reader_kind(r) == int(T.Bare_Name) {
			node.name = strings.trim_right(common.reader_take(r), " \t")
		} else {
			return nil, common.reader_fail(r, "a name")
		}
		for {
			kind := T(common.reader_kind(r))
			if kind == .Class_Annotation {
				node.class_annotation = convert_value("CLASS_ANNOTATION", common.reader_take(r))
			} else if kind == .Icon_Annotation {
				node.icon_annotation = convert_value("ICON_ANNOTATION", common.reader_take(r))
			} else if kind == .Desc_Annotation {
				node.desc_annotation = convert_value("DESC_ANNOTATION", common.reader_take(r))
			} else {
				break
			}
		}
		append(&ast.nodes, node)
	}
	return ast, nil
}
