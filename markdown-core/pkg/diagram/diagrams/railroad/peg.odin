// Port of src/diagrams/railroad/peg.ts.
package diagram_railroad

import "core:strings"
import shared "../../shared"
import common "../common"

// `railroad-peg-beta`: parsing expression grammars.

@(private = "file")
T :: enum int {
	keyword,
	arrow,
	semicolon,
	slash,
	and,
	not,
	question,
	star,
	plus,
	group,
	groupEnd,
	dot,
	title,
	accTitle,
	accDescr,
	id,
	string,
}

// String.raw`[\w-]`, one character of it.
@(private = "file")
name_rest :: proc(src: string, at: int, _: ^Token_Type) -> int {
	return at < len(src) && (shared.is_word(rune(src[at])) || src[at] == '-') ? at + 1 : -1
}

// /#[^\n\r]*/y
@(private = "file")
match_line_comment :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if at >= len(src) || src[at] != '#' {
		return -1
	}
	p := at + 1
	for p < len(src) && src[p] != '\n' && src[p] != '\r' {
		p += 1
	}
	return p
}

@(private = "file")
ID := []string{"PEG_ID"}

PEG_TOKENS := []Token_Type {
	opening("railroad-peg-beta", ID),
	literal("<-"),
	literal(";"),
	literal("/"),
	literal("&"),
	literal("!"),
	literal("?"),
	literal("*"),
	literal("+"),
	literal("("),
	literal(")"),
	literal("."),
	title(name_rest),
	ACC_TITLE,
	ACC_DESCR,
	identifier("PEG_ID"),
	quoted("PEG_STRING"),
	hidden_whitespace("PEG_WHITESPACE"),
	hidden_yaml("PEG_YAML"),
	hidden_directive("PEG_DIRECTIVE"),
	hidden_comment("PEG_SINGLE_LINE_COMMENT"),
	{name = "PEG_LINE_COMMENT", regex = match_line_comment, hidden = true, first = "#"},
}

// One open group, or the rule itself at the bottom of the stack.
@(private = "file")
Frame :: struct {
	choice:   ^Syntax,
	sequence: ^Syntax,
	// The group's node and the predicate written before it.
	node:     ^Syntax,
	operator: Maybe(string),
}

@(private = "file")
frame :: proc(node: ^Syntax, choice: ^Syntax, operator: Maybe(string)) -> Frame {
	sequence := syntax(.Peg_Sequence)
	append(&choice.alternatives, sequence)
	return {choice, sequence, node, operator}
}

@(private = "file")
kind :: proc "contextless" (r: ^Reader) -> T {
	return T(common.reader_kind(r))
}

@(private = "file")
definition :: proc(r: ^Reader) -> (result: ^Syntax, err: ^shared.Error) {
	stack := make([dynamic]Frame)
	top := frame(nil, syntax(.Peg_Ordered_Choice), nil)
	for {
		operator: Maybe(string)
		if kind(r) == .and || kind(r) == .not {
			operator = common.reader_take(r)
		}
		primary: ^Syntax
		#partial switch kind(r) {
		case .string:
			primary = syntax(.Peg_Literal)
			primary.value = unescape(common.reader_take(r))
		case .id:
			primary = syntax(.Peg_Identifier)
			primary.name = common.reader_take(r)
		case .dot:
			primary = syntax(.Peg_Any)
			primary.dot = common.reader_take(r)
		case .group:
			r.i += 1
			element := syntax(.Peg_Ordered_Choice)
			append(&stack, top)
			group := syntax(.Peg_Group)
			group.element = element
			top = frame(group, element, operator)
			continue
		case:
			return nil, common.reader_fail(r, "a literal, a name, a dot, or an opening parenthesis")
		}
		for {
			suffix := syntax(.Peg_Suffix)
			suffix.primary = primary
			if kind(r) == .question || kind(r) == .star || kind(r) == .plus {
				suffix.operator = common.reader_take(r)
			}
			prefix := syntax(.Peg_Prefix)
			prefix.operator = operator
			prefix.suffix = suffix
			append(&top.sequence.elements, prefix)
			k := kind(r)
			if k == .groupEnd && len(stack) > 0 {
				r.i += 1
				primary = top.node
				operator = top.operator
				top = pop(&stack)
				continue
			}
			if k == .slash {
				r.i += 1
				top.sequence = syntax(.Peg_Sequence)
				append(&top.choice.alternatives, top.sequence)
			} else if k != .and && k != .not && k != .string && k != .id && k != .dot && k != .group {
				if len(stack) == 0 {
					return top.choice, nil
				}
				return nil, common.reader_fail(r, "token of type ')'")
			}
			break
		}
	}
}

@(private = "file")
peg_rule :: proc(r: ^Reader) -> (rule: Syntax_Rule, err: ^shared.Error) {
	rule.name = common.reader_expect(r, int(T.id)) or_return
	common.reader_expect(r, int(T.arrow)) or_return
	rule.definition = definition(r) or_return
	common.reader_expect(r, int(T.semicolon)) or_return
	return
}

parse_peg :: proc(src: string) -> (Grammar, ^shared.Error) {
	return parse_grammar(src, PEG_TOKENS, int(T.title), unescape, peg_rule)
}

// What a predicate shows of the expression it looks ahead for.
@(private = "file")
label :: proc(node: ^Railroad_Node) -> string {
	#partial switch node.type {
	case .Terminal:
		return strings.concatenate({`"`, node.value, `"`})
	case .Nonterminal:
		return node.name
	case .Special:
		return node.text
	}
	return "(...)"
}

@(private = "file")
node :: proc(part: ^Syntax, kids: []^Railroad_Node, _: rawptr) -> ^Railroad_Node {
	kid := len(kids) > 0 ? kids[0] : nil
	#partial switch part.type {
	case .Peg_Ordered_Choice:
		return choice(kids)
	case .Peg_Sequence:
		return sequence(kids)
	case .Peg_Prefix:
		operator, has := part.operator.?
		return has && operator != "" ? special(strings.concatenate({operator, label(kid)})) : kid
	case .Peg_Suffix:
		operator, has := part.operator.?
		if !has || operator == "" {
			return kid
		}
		return operator == "?" ? optional(kid) : repetition(kid, operator == "+" ? 1 : 0)
	case .Peg_Literal:
		return terminal(part.value)
	case .Peg_Identifier:
		return nonterminal(part.name)
	case .Peg_Any:
		return special(part.dot)
	case .Peg_Group:
		return kid
	}
	return nil
}

peg_rules :: proc(ast: Grammar) -> [dynamic]Railroad_Rule {
	return to_rules(ast, node)
}
