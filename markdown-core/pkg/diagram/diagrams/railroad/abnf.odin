// Port of src/diagrams/railroad/abnf.ts.
package diagram_railroad

import "core:math"
import "core:strings"
import shared "../../shared"
import common "../common"

// `railroad-abnf-beta`: ABNF as in RFC 5234, with each rule closed by a semicolon.

@(private = "file")
T :: enum int {
	keyword,
	equals,
	semicolon,
	slash,
	group,
	groupEnd,
	option,
	optionEnd,
	title,
	accTitle,
	accDescr,
	name,
	string,
	number,
	repeat,
	exact,
}

@(private = "file")
DIGITS :: "0123456789"

@(private = "file")
is_hex_digit :: proc "contextless" (c: u8) -> bool {
	return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'F') || (c >= 'a' && c <= 'f')
}

// /[A-Za-z][A-Za-z0-9-]*/y
@(private = "file")
match_name :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if at >= len(src) || !shared.is_letter(rune(src[at])) {
		return -1
	}
	p := at + 1
	for p < len(src) && (shared.is_letter(rune(src[p])) || shared.digit_at(src, p) || src[p] == '-') {
		p += 1
	}
	return p
}

// String.raw`[A-Za-z0-9-]`, one character of it.
@(private = "file")
name_rest :: proc(src: string, at: int, _: ^Token_Type) -> int {
	return at < len(src) && (shared.is_letter(rune(src[at])) || shared.digit_at(src, at) || src[at] == '-') ? at + 1 : -1
}

// /;[^\n\r]*/y
@(private = "file")
match_comment :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if at >= len(src) || src[at] != ';' {
		return -1
	}
	p := at + 1
	for p < len(src) && src[p] != '\n' && src[p] != '\r' {
		p += 1
	}
	return p
}

// /"[^"]*"/y
@(private = "file")
match_string :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if at >= len(src) || src[at] != '"' {
		return -1
	}
	close := strings.index_byte(src[at + 1:], '"')
	return close < 0 ? -1 : at + 1 + close + 1
}

// /%[xXdDbB][0-9A-Fa-f]+(?:-[0-9A-Fa-f]+|\.[0-9A-Fa-f]+)*/y
@(private = "file")
match_numval :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if at + 1 >= len(src) || src[at] != '%' || strings.index_byte("xXdDbB", src[at + 1]) < 0 {
		return -1
	}
	hex :: proc(src: string, at: int) -> int {
		p := at
		for p < len(src) && is_hex_digit(src[p]) {
			p += 1
		}
		return p
	}
	p := hex(src, at + 2)
	if p == at + 2 {
		return -1
	}
	for p < len(src) && (src[p] == '-' || src[p] == '.') {
		q := hex(src, p + 1)
		if q == p + 1 {
			break
		}
		p = q
	}
	return p
}

// /[0-9]*\*[0-9]*/y
@(private = "file")
match_repeat :: proc(src: string, at: int, _: ^Token_Type) -> int {
	p := shared.digits_end(src, at)
	if p >= len(src) || src[p] != '*' {
		return -1
	}
	return shared.digits_end(src, p + 1)
}

// /[0-9]+/y
@(private = "file")
match_exact :: proc(src: string, at: int, _: ^Token_Type) -> int {
	p := shared.digits_end(src, at)
	return p > at ? p : -1
}

@(private = "file")
NAME_LONGER := []string{"ABNF_RULENAME"}
@(private = "file")
COMMENT_LONGER := []string{"ABNF_COMMENT"}

ABNF_TOKENS := []Token_Type {
	opening("railroad-abnf-beta", NAME_LONGER),
	literal("="),
	// A semicolon closes a rule only at the end of its line; with anything after it, it starts a comment.
	literal(";", COMMENT_LONGER),
	literal("/"),
	literal("("),
	literal(")"),
	literal("["),
	literal("]"),
	title(name_rest),
	ACC_TITLE,
	ACC_DESCR,
	{name = "ABNF_RULENAME", regex = match_name, first = LETTERS},
	{name = "ABNF_STRING", regex = match_string, first = `"`},
	{name = "ABNF_NUMVAL", regex = match_numval, first = "%"},
	{name = "ABNF_REPEAT", regex = match_repeat, first = DIGITS + "*"},
	{name = "ABNF_EXACT_REPEAT", regex = match_exact, first = DIGITS},
	hidden_whitespace("ABNF_WHITESPACE"),
	hidden_yaml("ABNF_YAML"),
	hidden_directive("ABNF_DIRECTIVE"),
	hidden_comment("ABNF_SINGLE_LINE_COMMENT"),
	{name = "ABNF_COMMENT", regex = match_comment, hidden = true, first = ";"},
}

// One open bracket, or the rule itself at the bottom of the stack.
@(private = "file")
Frame :: struct {
	alternation:   ^Syntax,
	concatenation: ^Syntax,
	// The bracket's node, its closing token, and the repeat written before it.
	node:          ^Syntax,
	close:         int,
	repeat:        Maybe(string),
}

@(private = "file")
frame :: proc(node: ^Syntax, alternation: ^Syntax, close: int, repeat: Maybe(string)) -> Frame {
	concatenation := syntax(.Abnf_Concatenation)
	append(&alternation.alternatives, concatenation)
	return {alternation, concatenation, node, close, repeat}
}

@(private = "file")
kind :: proc "contextless" (r: ^Reader) -> T {
	return T(common.reader_kind(r))
}

@(private = "file")
alternation :: proc(r: ^Reader) -> (result: ^Syntax, err: ^shared.Error) {
	stack := make([dynamic]Frame)
	top := frame(nil, syntax(.Abnf_Alternation), -2, nil)
	for {
		repeat: Maybe(string)
		if kind(r) == .repeat || kind(r) == .exact {
			repeat = common.reader_take(r)
		}
		primary: ^Syntax
		k := kind(r)
		#partial switch k {
		case .string:
			primary = syntax(.Abnf_String_Literal)
			primary.value = slice_inner(common.reader_take(r))
		case .number:
			primary = syntax(.Abnf_Num_Val)
			primary.value = common.reader_take(r)
		case .name:
			primary = syntax(.Abnf_Rule_Name)
			primary.name = common.reader_take(r)
		case .group, .option:
			r.i += 1
			element := syntax(.Abnf_Alternation)
			append(&stack, top)
			group := syntax(k == .group ? .Abnf_Group : .Abnf_Optional_Group)
			group.element = element
			top = frame(group, element, int(k) + 1, repeat)
			continue
		case:
			return nil, common.reader_fail(r, "a string, a number, a name, or an opening bracket")
		}
		for {
			element := syntax(.Abnf_Element)
			element.repeat = repeat
			element.primary = primary
			append(&top.concatenation.elements, element)
			k := common.reader_kind(r)
			if k == top.close {
				r.i += 1
				primary = top.node
				repeat = top.repeat
				top = pop(&stack)
				continue
			}
			if k == int(T.slash) {
				r.i += 1
				top.concatenation = syntax(.Abnf_Concatenation)
				append(&top.alternation.alternatives, top.concatenation)
			} else if t := T(k); t != .string && t != .number && t != .name && t != .group && t != .option && t != .repeat && t != .exact {
				if len(stack) == 0 {
					return top.alternation, nil
				}
				return nil, common.reader_fail(r, strings.concatenate({"token of type '", ABNF_TOKENS[top.close].name, "'"}))
			}
			break
		}
	}
}

@(private = "file")
abnf_rule :: proc(r: ^Reader) -> (rule: Syntax_Rule, err: ^shared.Error) {
	rule.name = common.reader_expect(r, int(T.name)) or_return
	common.reader_expect(r, int(T.equals)) or_return
	rule.definition = alternation(r) or_return
	common.reader_expect(r, int(T.semicolon)) or_return
	return
}

parse_abnf :: proc(src: string) -> (Grammar, ^shared.Error) {
	return parse_grammar(src, ABNF_TOKENS, int(T.title), slice_inner, abnf_rule)
}

// The digits at the start of `text`, as `parseInt(text, 10)` reads them (at least one).
@(private = "file")
parse_int :: proc(text: string) -> f64 {
	return shared.js_string_to_number(text[:shared.digits_end(text, 0)])
}

@(private = "file")
node :: proc(part: ^Syntax, kids: []^Railroad_Node, _: rawptr) -> ^Railroad_Node {
	#partial switch part.type {
	case .Abnf_Alternation:
		return choice(kids)
	case .Abnf_Concatenation:
		return sequence(kids)
	case .Abnf_Element:
		repeat, has := part.repeat.?
		if !has || repeat == "" {
			return kids[0]
		}
		star := strings.index_byte(repeat, '*')
		exact := star == -1
		min := star > 0 || exact ? parse_int(repeat) : 0
		max := exact ? min : star < len(repeat) - 1 ? parse_int(repeat[star + 1:]) : math.INF_F64
		return min == 0 && max == 1 ? optional(kids[0]) : repetition(kids[0], min, max)
	case .Abnf_String_Literal, .Abnf_Num_Val:
		return terminal(part.value)
	case .Abnf_Rule_Name:
		return nonterminal(part.name)
	case .Abnf_Group:
		return kids[0]
	case .Abnf_Optional_Group:
		return optional(kids[0])
	}
	return nil
}

abnf_rules :: proc(ast: Grammar) -> [dynamic]Railroad_Rule {
	return to_rules(ast, node)
}
