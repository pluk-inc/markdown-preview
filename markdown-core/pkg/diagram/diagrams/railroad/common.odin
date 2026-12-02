// Port of src/diagrams/railroad/common.ts.
package diagram_railroad

import "core:math"
import "core:strings"
import shared "../../shared"
import common "../common"

Token_Type :: common.Token_Type
Reader :: common.Reader
Scan_State :: common.Scan_State

// What the four railroad grammars share: the title and accessibility tokens (which, unlike
// the ones in Mermaid's common grammar, do not take leading blanks), the hidden tokens, the
// statements before the first rule, string values, and the walk from a syntax tree to the rule model.

// The braced form scans to the next closing brace. Once none is found, none exists further on
// either, so later braced descriptions fail without scanning again.
//
// `unclosed` is `state.values[0]`, Infinity until `state.started`.
@(private = "file")
acc_descr_scanner :: proc(src: string, at: int, _: int, _: ^Token_Type, state: ^Scan_State) -> int {
	if !state.started {
		state.started = true
		state.values[0] = max(int)
	}
	if !strings.has_prefix(src[at:], "accDescr") {
		return -1
	}
	n := len(src)
	i := at + 8
	for i < n && (src[i] == ' ' || src[i] == '\t') {
		i += 1
	}
	if i < n && src[i] == ':' {
		for i += 1; i < n; i += 1 {
			c := src[i]
			if c == '\n' || c == '\r' || (c == '%' && i + 1 < n && src[i + 1] == '%') {
				break
			}
		}
		return i
	}
	for i < n && shared.is_space(shared.rune_at(src, i)) {
		i += shared.width_at(src, i)
	}
	if i >= n || src[i] != '{' || i >= state.values[0] {
		return -1
	}
	close := strings.index_byte(src[i + 1:], '}')
	if close == -1 {
		state.values[0] = i
		return -1
	}
	return i + 1 + close + 1
}

LETTERS :: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"

// new RegExp(String.raw`title(?:[\t ][^\n\r]*?(?=%%)|[\t ][^\n\r]*|(?!${rest}))`, 'y')
@(private = "file")
match_title :: proc(src: string, at: int, type: ^Token_Type) -> int {
	if !strings.has_prefix(src[at:], "title") {
		return -1
	}
	p := at + 5
	if p < len(src) && (src[p] == ' ' || src[p] == '\t') {
		return common.line_or_comment(src, p + 1)
	}
	if type.rest(src, p, type) >= 0 {
		return -1
	}
	return p
}

// `rest` matches a name suffix so `title` does not split longer names. The port takes a matcher
// of one character of the class.
title :: proc "contextless" (rest: common.Matcher) -> Token_Type {
	return {name = "TITLE", regex = match_title, rest = rest, first = "t"}
}

// /accTitle[\t ]*:(?:[^\n\r]*?(?=%%)|[^\n\r]*)/y
@(private = "file")
match_acc_title :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if !strings.has_prefix(src[at:], "accTitle") {
		return -1
	}
	p := at + 8
	for p < len(src) && (src[p] == ' ' || src[p] == '\t') {
		p += 1
	}
	if p >= len(src) || src[p] != ':' {
		return -1
	}
	return common.line_or_comment(src, p + 1)
}

ACC_TITLE :: Token_Type {
	name  = "ACC_TITLE",
	regex = match_acc_title,
	first = "a",
}

// /accDescr(?:[\t ]*:([^\n\r]*?(?=%%)|[^\n\r]*)|\s*{([^}]*)})/y, read by its scanner.
ACC_DESCR :: Token_Type {
	name    = "ACC_DESCR",
	first   = "a",
	scanner = acc_descr_scanner,
}

literal :: proc "contextless" (name: string, longer: []string = nil) -> Token_Type {
	return {name = name, pattern = name, longer = longer}
}

// The diagram's keyword. A name that starts with it and goes on is a name. The port takes the
// list with the name of the name's type, which must outlive the table: a package variable.
opening :: proc "contextless" (word: string, name: []string) -> Token_Type {
	return common.with(common.keyword(word), longer = name)
}

// /[A-Z_a-z][\w-]*/y
@(private = "file")
match_identifier :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if at >= len(src) || !(shared.is_letter(rune(src[at])) || src[at] == '_') {
		return -1
	}
	p := at + 1
	for p < len(src) && (shared.is_word(rune(src[p])) || src[p] == '-') {
		p += 1
	}
	return p
}

identifier :: proc "contextless" (name: string) -> Token_Type {
	return {name = name, regex = match_identifier, first = LETTERS + "_"}
}

// /"([^"\\]|\\.)*"|'([^'\\]|\\.)*'/y: the STRING of the common grammar, by another name.
quoted :: proc "contextless" (name: string) -> Token_Type {
	return common.with(common.STRING, name)
}

// /[\t \r\n]+/y
@(private = "file")
match_whitespace :: proc(src: string, at: int, _: ^Token_Type) -> int {
	p := at
	for p < len(src) && (src[p] == '\t' || src[p] == ' ' || src[p] == '\r' || src[p] == '\n') {
		p += 1
	}
	return p > at ? p : -1
}

// Whitespace, front matter, directive, and `%%` comment, in the order every railroad grammar
// lists them. The port's table cannot spread a list, so each grammar lists the four, by these.
hidden_whitespace :: proc "contextless" (name: string) -> Token_Type {
	return {name = name, regex = match_whitespace, hidden = true, first = "\t \r\n"}
}

hidden_yaml :: proc "contextless" (name: string) -> Token_Type {
	type := common.with(common.YAML, name)
	type.first = "-"
	return type
}

hidden_directive :: proc "contextless" (name: string) -> Token_Type {
	type := common.with(common.DIRECTIVE, name)
	type.first = "\t %"
	return type
}

hidden_comment :: proc "contextless" (name: string) -> Token_Type {
	type := common.with(common.SINGLE_LINE_COMMENT, name)
	type.first = "\t %"
	return type
}

// /\/\*/y
@(private = "file")
match_block_opener :: proc(src: string, at: int, _: ^Token_Type) -> int {
	return strings.has_prefix(src[at:], "/*") ? at + 2 : -1
}

// /\/\*[\s\S]*?\*\//y
@(private = "file")
match_block_comment :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if !strings.has_prefix(src[at:], "/*") {
		return -1
	}
	close := strings.index(src[at + 2:], "*/")
	return close < 0 ? -1 : at + 2 + close + 2
}

// { name, pattern: /\/\*[\s\S]*?\*\//y, hidden: true, first: '/', opener: /\/\*/y }, the block
// comment of the railroad and EBNF grammars.
block_comment :: proc "contextless" (name: string) -> Token_Type {
	return {name = name, regex = match_block_comment, hidden = true, first = "/", opener = match_block_opener}
}

// Mermaid's railroad value converters know three escapes; any other escaped character stands for itself.
unescape :: proc(text: string) -> string {
	if strings.index_byte(text, '\\') < 0 {
		return slice_inner(text)
	}
	end := len(text) - 1
	b := strings.builder_make(0, len(text))
	for i := 1; i < end; {
		c := text[i]
		if c == '\\' && i + 1 < end {
			i += 1
			c = text[i]
			switch c {
			case 'n':
				strings.write_byte(&b, '\n')
			case 'r':
				strings.write_byte(&b, '\r')
			case 't':
				strings.write_byte(&b, '\t')
			case:
				w := shared.width_at(text, i)
				strings.write_string(&b, text[i:i + w])
				i += w
				continue
			}
			i += 1
		} else {
			w := shared.width_at(text, i)
			strings.write_string(&b, text[i:i + w])
			i += w
		}
	}
	return strings.to_string(b)
}

// `text.slice(1, -1)`.
slice_inner :: proc(text: string) -> string {
	return len(text) >= 2 ? text[1:len(text) - 1] : ""
}

// The syntax trees of the four grammars. The upstream gives each grammar types of its own; the
// port has one record, whose `type` is the upstream's `$type`, and a node uses the fields that
// its type has.
Syntax_Type :: enum u8 {
	Railroad_Sequence_Expr,
	Railroad_Choice_Expr,
	Railroad_Optional_Expr,
	Railroad_One_Or_More_Expr,
	Railroad_Zero_Or_More_Expr,
	Railroad_Terminal_Expr,
	Railroad_Non_Terminal_Expr,
	Railroad_Special_Expr,
	Abnf_String_Literal,
	Abnf_Num_Val,
	Abnf_Rule_Name,
	Abnf_Group,
	Abnf_Optional_Group,
	Abnf_Element,
	Abnf_Concatenation,
	Abnf_Alternation,
	Ebnf_Terminal,
	Ebnf_Non_Terminal,
	Ebnf_Special,
	Ebnf_Group,
	Ebnf_Optional,
	Ebnf_Repetition,
	Ebnf_Optional_Postfix,
	Ebnf_Zero_Or_More_Postfix,
	Ebnf_One_Or_More_Postfix,
	Ebnf_Exception_Postfix,
	Ebnf_Term,
	Ebnf_Sequence,
	Ebnf_Choice,
	Peg_Literal,
	Peg_Identifier,
	Peg_Any,
	Peg_Group,
	Peg_Suffix,
	Peg_Prefix,
	Peg_Sequence,
	Peg_Ordered_Choice,
}

Syntax :: struct {
	type:         Syntax_Type,
	value:        string,
	name:         string,
	text:         string,
	dot:          string,
	// An ABNF element's repeat, and the operator of a PEG prefix or suffix or of an EBNF postfix.
	repeat:       Maybe(string),
	operator:     Maybe(string),
	// The fields that hold a node's parts.
	alternatives: [dynamic]^Syntax,
	elements:     [dynamic]^Syntax,
	element:      ^Syntax,
	primary:      ^Syntax,
	suffix:       ^Syntax,
	base:         ^Syntax,
	postfixes:    [dynamic]^Syntax,
	except:       ^Syntax,
}

syntax :: proc(type: Syntax_Type) -> ^Syntax {
	node := new(Syntax)
	node.type = type
	return node
}

Syntax_Rule :: struct {
	name:       string,
	definition: ^Syntax,
}

// The upstream's `Grammar<Type, Rule>`. The `$type` of the root is left out: nothing reads it.
// "" is an absent title, as the upstream tests them for truth.
Grammar :: struct {
	title:     string,
	acc_title: string,
	acc_descr: string,
	rules:     [dynamic]Syntax_Rule,
}

// Parses the keyword, then any titles and accessibility statements, then rules to the end of the text.
// Every table starts with its keyword and has TITLE, ACC_TITLE, and ACC_DESCR in a row from `meta`.
parse_grammar :: proc(
	src: string,
	types: []Token_Type,
	meta: int,
	unquote: proc(text: string) -> string,
	rule: proc(r: ^Reader) -> (Syntax_Rule, ^shared.Error),
) -> (
	ast: Grammar,
	err: ^shared.Error,
) {
	tokens := common.tokenize(src, types, "railroad") or_return
	reader := common.reader_make(tokens, types, "railroad")
	r := &reader
	ast.rules = make([dynamic]Syntax_Rule)
	common.reader_expect(r, 0) or_return
	for {
		kind := common.reader_kind(r)
		if kind == meta {
			title := common.title_value(common.reader_take(r))
			quote := len(title) > 0 ? title[0] : 0
			ast.title = (quote == '"' || quote == '\'') && title[len(title) - 1] == quote ? unquote(title) : title
		} else if kind == meta + 1 {
			ast.acc_title = common.acc_title_value(common.reader_take(r))
		} else if kind == meta + 2 {
			ast.acc_descr = common.acc_descr_value(common.reader_take(r))
		} else {
			break
		}
	}
	for common.reader_kind(r) != -1 {
		append(&ast.rules, rule(r) or_return)
	}
	return
}

// The fields that hold a node's parts, in any of the four syntax trees.
syntax_parts :: proc(node: ^Syntax) -> []^Syntax {
	if node.base != nil {
		list := make([dynamic]^Syntax, 0, 1 + len(node.postfixes))
		append(&list, node.base)
		for postfix in node.postfixes {
			if postfix.except != nil {
				append(&list, postfix.except)
			}
		}
		return list[:]
	}
	if len(node.alternatives) > 0 {
		return node.alternatives[:]
	}
	if len(node.elements) > 0 {
		return node.elements[:]
	}
	one := node.element != nil ? node.element : node.primary != nil ? node.primary : node.suffix
	if one == nil {
		return nil
	}
	list := make([]^Syntax, 1)
	list[0] = one
	return list
}

// The fields that hold a node's parts in the rule model.
node_parts :: proc(node: ^Railroad_Node) -> []^Railroad_Node {
	#partial switch node.type {
	case .Sequence:
		return node.elements
	case .Choice:
		return node.alternatives
	case .Optional, .Repetition:
		list := make([]^Railroad_Node, 1)
		list[0] = node.element
		return list
	}
	return nil
}

parts :: proc {
	syntax_parts,
	node_parts,
}

@(private = "file")
node_of :: proc(type: Node_Type) -> ^Railroad_Node {
	node := new(Railroad_Node)
	node.type = type
	return node
}

terminal :: proc(value: string) -> ^Railroad_Node {
	node := node_of(.Terminal)
	node.value = value
	return node
}

nonterminal :: proc(name: string) -> ^Railroad_Node {
	node := node_of(.Nonterminal)
	node.name = name
	return node
}

special :: proc(text: string) -> ^Railroad_Node {
	node := node_of(.Special)
	node.text = text
	return node
}

optional :: proc(element: ^Railroad_Node) -> ^Railroad_Node {
	node := node_of(.Optional)
	node.element = element
	return node
}

repetition :: proc(element: ^Railroad_Node, min: f64, max := math.INF_F64) -> ^Railroad_Node {
	node := node_of(.Repetition)
	node.element = element
	node.min = min
	node.max = max
	return node
}

// `{ type: 'sequence', elements }`, which the EBNF exception builds with no folding.
sequence_of :: proc(elements: []^Railroad_Node) -> ^Railroad_Node {
	node := node_of(.Sequence)
	node.elements = elements
	return node
}

// A sequence or a choice of one is that one, in every notation.
sequence :: proc(elements: []^Railroad_Node) -> ^Railroad_Node {
	return len(elements) == 1 ? elements[0] : sequence_of(elements)
}

choice :: proc(alternatives: []^Railroad_Node) -> ^Railroad_Node {
	if len(alternatives) == 1 {
		return alternatives[0]
	}
	node := node_of(.Choice)
	node.alternatives = alternatives
	return node
}

// Turns each rule's syntax tree into the common model, given how one node is built from its parts.
to_rules :: proc(ast: Grammar, build: proc(part: ^Syntax, kids: []^Railroad_Node, data: rawptr) -> ^Railroad_Node) -> [dynamic]Railroad_Rule {
	rules := make([dynamic]Railroad_Rule, 0, len(ast.rules))
	for rule in ast.rules {
		append(&rules, Railroad_Rule{name = rule.name, definition = fold(rule.definition, syntax_parts, build, nil)})
	}
	return rules
}

// Rebuilds a tree bottom-up without recursion, so that nesting depth is bounded by memory, not by the stack.
// The upstream's `build` is a closure: the port passes its data.
fold :: proc(root: $T, children: proc(node: T) -> []T, build: proc(node: T, results: []$R, data: rawptr) -> R, data: rawptr) -> R {
	nodes := make([dynamic]T)
	lists := make([dynamic][]T)
	done := make([dynamic][dynamic]R)
	append(&nodes, root)
	append(&lists, children(root))
	append(&done, make([dynamic]R))
	for {
		top := len(nodes) - 1
		results := &done[top]
		if len(results) < len(lists[top]) {
			child := lists[top][len(results)]
			append(&nodes, child)
			append(&lists, children(child))
			append(&done, make([dynamic]R))
		} else {
			value := build(nodes[top], results[:], data)
			if top == 0 {
				return value
			}
			pop(&nodes)
			pop(&lists)
			pop(&done)
			append(&done[top - 1], value)
		}
	}
}
