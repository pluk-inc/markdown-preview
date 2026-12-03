// Port of src/diagrams/git/parser.ts.
package diagram_git

import common "../common"
import shared "../../shared"

T :: enum int {
	cherryPick,
	gitGraphColon,
	highlight,
	gitGraph,
	checkout,
	reverse,
	parent,
	commit,
	normal,
	branch,
	order,
	switch_,
	type,
	merge,
	msg,
	tag,
	id,
	lr,
	tb,
	bt,
	colon,
	accDescr,
	accTitle,
	title,
	int_,
	string_,
	newline,
	reference = 31,
}

@(private = "file")
is_name_char :: proc "contextless" (c: u8) -> bool {
	return shared.is_word(rune(c)) || c == '-' || c == '.' || c == '/'
}

// /\w([-\./\w]*[-\w])?/y
@(private = "file")
match_reference :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	if at >= len(src) || !shared.is_word(rune(src[at])) {
		return -1
	}
	end := at + 1
	for p := at + 1; p < len(src) && is_name_char(src[p]); p += 1 {
		if src[p] != '.' && src[p] != '/' {
			end = p + 1
		}
	}
	return end
}

@(private = "file")
REFERENCE :: common.Token_Type {
	name  = "REFERENCE",
	regex = match_reference,
}
@(private = "file")
NAME := []string{"REFERENCE"}

// A keyword that is the start of a longer name is part of that name: `commits` is a branch.
@(private = "file")
word :: proc "contextless" (name: string) -> common.Token_Type {
	return {name = name, pattern = name, longer = NAME}
}

// /[\t ]*accDescr\s*{/y
@(private = "file")
match_acc_descr_opener :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	p := at
	for p < len(src) && (src[p] == ' ' || src[p] == '\t') {
		p += 1
	}
	if len(src) - p < 8 || src[p:p + 8] != "accDescr" {
		return -1
	}
	p = shared.skip_spaces(src, p + 8)
	return p < len(src) && src[p] == '{' ? p + 1 : -1
}

// `{ ...ACC_DESCR, opener: /[\t ]*accDescr\s*{/y }`.
@(private = "file")
acc_descr_opened :: proc "contextless" () -> common.Token_Type {
	type := common.ACC_DESCR
	type.opener = match_acc_descr_opener
	return type
}

// String.raw`[-./\w]*[-\w]`
@(private = "file")
match_title_rest :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	end := -1
	for p := at; p < len(src) && is_name_char(src[p]); p += 1 {
		if src[p] != '.' && src[p] != '/' {
			end = p + 1
		}
	}
	return end
}

GIT_TOKENS := []common.Token_Type {
	word("cherry-pick"),
	{name = "gitGraph:", pattern = "gitGraph:"},
	word("HIGHLIGHT"),
	common.with(common.keyword("gitGraph"), longer = NAME),
	word("checkout"),
	word("REVERSE"),
	{name = "parent:", pattern = "parent:"},
	word("commit"),
	word("NORMAL"),
	word("branch"),
	{name = "order:", pattern = "order:"},
	word("switch"),
	{name = "type:", pattern = "type:"},
	word("merge"),
	{name = "msg:", pattern = "msg:"},
	{name = "tag:", pattern = "tag:"},
	{name = "id:", pattern = "id:"},
	word("LR"),
	word("TB"),
	word("BT"),
	{name = ":", pattern = ":"},
	// Without a closing brace the block form scans to the end of the text, and a brace is not a
	// token on its own, so the first failure is final.
	acc_descr_opened(),
	common.ACC_TITLE,
	common.title_before(match_title_rest),
	{name = "INT", regex = common.match_int},
	common.STRING,
	common.NEWLINE,
	common.WHITESPACE,
	common.YAML,
	common.DIRECTIVE,
	common.SINGLE_LINE_COMMENT,
	REFERENCE,
}

Commit_Type_Name :: enum {
	NORMAL,
	REVERSE,
	HIGHLIGHT,
}

Commit_Ast :: struct {
	id:      Maybe(string),
	message: Maybe(string),
	tags:    [dynamic]string,
	type:    Maybe(Commit_Type_Name),
}

Branch_Ast :: struct {
	name:  string,
	order: Maybe(f64),
}

Merge_Ast :: struct {
	branch: string,
	id:     Maybe(string),
	tags:   [dynamic]string,
	type:   Maybe(Commit_Type_Name),
}

Checkout_Ast :: struct {
	branch: string,
}

Cherry_Picking_Ast :: struct {
	id:     Maybe(string),
	tags:   [dynamic]string,
	parent: Maybe(string),
}

// The upstream's `$type` is the variant.
Statement_Ast :: union {
	Commit_Ast,
	Branch_Ast,
	Merge_Ast,
	Checkout_Ast,
	Cherry_Picking_Ast,
}

Git_Direction :: enum {
	LR,
	TB,
	BT,
}

// Langium names the root after the `Direction` rule when the header gives a direction.
// (The port keeps no `$type`: `dir` tells the two apart.)
Git_Graph_Ast :: struct {
	dir:        Maybe(Git_Direction),
	title:      Maybe(string),
	acc_title:  Maybe(string),
	acc_descr:  Maybe(string),
	statements: [dynamic]Statement_Ast,
}

@(private = "file")
kind :: proc "contextless" (r: ^common.Reader) -> T {
	return T(common.reader_kind(r))
}

@(private = "file")
name :: proc(r: ^common.Reader) -> (string, ^shared.Error) {
	if kind(r) == .reference {
		return common.reader_take(r), nil
	}
	if kind(r) == .string_ {
		return common.string_value(common.reader_take(r)), nil
	}
	return "", common.reader_fail(r, "a branch name")
}

@(private = "file")
string_ :: proc(r: ^common.Reader) -> (text: string, err: ^shared.Error) {
	return common.string_value(common.reader_expect(r, int(T.string_)) or_return), nil
}

@(private = "file")
commit_type :: proc(r: ^common.Reader) -> (Commit_Type_Name, ^shared.Error) {
	if kind(r) != .normal && kind(r) != .reverse && kind(r) != .highlight {
		return {}, common.reader_fail(r, "NORMAL, REVERSE, or HIGHLIGHT")
	}
	k := kind(r)
	r.i += 1
	return k == .normal ? .NORMAL : k == .reverse ? .REVERSE : .HIGHLIGHT, nil
}

parse_git :: proc(src: string) -> (ast: ^Git_Graph_Ast, err: ^shared.Error) {
	tokens := common.tokenize(src, GIT_TOKENS, "gitGraph") or_return
	reader := common.reader_make(tokens, GIT_TOKENS, "gitGraph")
	r := &reader
	ast = new(Git_Graph_Ast)

	for kind(r) == .newline {
		r.i += 1
	}
	if !common.reader_accept(r, int(T.gitGraphColon)) {
		common.reader_expect(r, int(T.gitGraph)) or_return
		next := r.i + 1 < len(r.kinds) ? r.kinds[r.i + 1] : -2
		k := kind(r)
		if (k == .lr || k == .tb || k == .bt) && next == int(T.colon) {
			ast.dir = k == .lr ? .LR : k == .tb ? .TB : .BT
			r.i += 1
			r.i += 1
		} else {
			common.reader_accept(r, int(T.colon))
		}
	}

	for common.reader_kind(r) != -1 {
		#partial switch kind(r) {
		case .newline:
			r.i += 1
		case .accDescr:
			ast.acc_descr = common.acc_descr_value(common.reader_take(r))
			common.end_of_line(r, int(T.newline)) or_return
		case .accTitle:
			ast.acc_title = common.acc_title_value(common.reader_take(r))
			common.end_of_line(r, int(T.newline)) or_return
		case .title:
			ast.title = common.title_value(common.reader_take(r))
			common.end_of_line(r, int(T.newline)) or_return
		case .commit:
			r.i += 1
			node: Commit_Ast
			for {
				if common.reader_accept(r, int(T.id)) {
					node.id = string_(r) or_return
				} else if common.reader_accept(r, int(T.tag)) {
					append(&node.tags, string_(r) or_return)
				} else if common.reader_accept(r, int(T.type)) {
					node.type = commit_type(r) or_return
				} else if common.reader_accept(r, int(T.msg)) || r.kinds[r.i] == int(T.string_) {
					node.message = string_(r) or_return
				} else {
					break
				}
			}
			common.end_of_line(r, int(T.newline)) or_return
			append(&ast.statements, node)
		case .branch:
			r.i += 1
			node := Branch_Ast {
				name = name(r) or_return,
			}
			if common.reader_accept(r, int(T.order)) {
				node.order = shared.js_parse_float(common.reader_expect(r, int(T.int_)) or_return)
			}
			common.end_of_line(r, int(T.newline)) or_return
			append(&ast.statements, node)
		case .merge:
			r.i += 1
			node := Merge_Ast {
				branch = name(r) or_return,
			}
			for {
				if common.reader_accept(r, int(T.id)) {
					node.id = string_(r) or_return
				} else if common.reader_accept(r, int(T.tag)) {
					append(&node.tags, string_(r) or_return)
				} else if common.reader_accept(r, int(T.type)) {
					node.type = commit_type(r) or_return
				} else {
					break
				}
			}
			common.end_of_line(r, int(T.newline)) or_return
			append(&ast.statements, node)
		case .checkout, .switch_:
			r.i += 1
			node := Checkout_Ast {
				branch = name(r) or_return,
			}
			common.end_of_line(r, int(T.newline)) or_return
			append(&ast.statements, node)
		case .cherryPick:
			r.i += 1
			node: Cherry_Picking_Ast
			for {
				if common.reader_accept(r, int(T.id)) {
					node.id = string_(r) or_return
				} else if common.reader_accept(r, int(T.tag)) {
					append(&node.tags, string_(r) or_return)
				} else if common.reader_accept(r, int(T.parent)) {
					node.parent = string_(r) or_return
				} else {
					break
				}
			}
			common.end_of_line(r, int(T.newline)) or_return
			append(&ast.statements, node)
		case:
			return nil, common.reader_fail(r, "a statement, a title, or a line break")
		}
	}
	return ast, nil
}
