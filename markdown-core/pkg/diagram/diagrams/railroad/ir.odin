// Port of src/diagrams/railroad/ir.ts.
package diagram_railroad

import shared "../../shared"
import common "../common"

// `railroad-beta`: Mermaid's own notation, one constructor call per node.

@(private = "file")
T :: enum int {
	keyword,
	nonterminal,
	zeroOrMore,
	oneOrMore,
	sequence,
	optional,
	terminal,
	special,
	choice,
	equals,
	semicolon,
	open,
	comma,
	close,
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

// `[ID]`, as the names of the longer alternatives.
@(private = "file")
ID := []string{"RR_ID"}

@(private = "file")
word :: proc "contextless" (name: string) -> Token_Type {
	return literal(name, ID)
}

IR_TOKENS := []Token_Type {
	opening("railroad-beta", ID),
	word("nonterminal"),
	word("zeroOrMore"),
	word("oneOrMore"),
	word("sequence"),
	word("optional"),
	word("terminal"),
	word("special"),
	word("choice"),
	literal("="),
	literal(";"),
	literal("("),
	literal(","),
	literal(")"),
	title(name_rest),
	ACC_TITLE,
	ACC_DESCR,
	identifier("RR_ID"),
	quoted("RR_STRING"),
	hidden_whitespace("RR_WHITESPACE"),
	hidden_yaml("RR_YAML"),
	hidden_directive("RR_DIRECTIVE"),
	hidden_comment("RR_SINGLE_LINE_COMMENT"),
	block_comment("RR_BLOCK_COMMENT"),
}

@(private = "file")
kind :: proc "contextless" (r: ^Reader) -> T {
	return T(common.reader_kind(r))
}

@(private = "file")
argument :: proc(r: ^Reader) -> (value: string, err: ^shared.Error) {
	r.i += 1
	common.reader_expect(r, int(T.open)) or_return
	value = unescape(common.reader_expect(r, int(T.string)) or_return)
	common.reader_expect(r, int(T.close)) or_return
	return value, nil
}

// A node whose parts are in brackets after it: a sequence, a choice, or a wrapper.
@(private = "file")
is_open :: proc "contextless" (e: ^Syntax) -> bool {
	#partial switch e.type {
	case .Railroad_Sequence_Expr, .Railroad_Choice_Expr, .Railroad_Optional_Expr, .Railroad_One_Or_More_Expr, .Railroad_Zero_Or_More_Expr:
		return true
	}
	return false
}

@(private = "file")
is_wrapper :: proc "contextless" (e: ^Syntax) -> bool {
	#partial switch e.type {
	case .Railroad_Optional_Expr, .Railroad_One_Or_More_Expr, .Railroad_Zero_Or_More_Expr:
		return true
	}
	return false
}

@(private = "file")
expression :: proc(r: ^Reader) -> (result: ^Syntax, err: ^shared.Error) {
	open := make([dynamic]^Syntax)
	for {
		value: ^Syntax
		#partial switch kind(r) {
		case .terminal:
			value = syntax(.Railroad_Terminal_Expr)
			value.value = argument(r) or_return
		case .nonterminal:
			value = syntax(.Railroad_Non_Terminal_Expr)
			value.name = argument(r) or_return
		case .special:
			value = syntax(.Railroad_Special_Expr)
			value.text = argument(r) or_return
		case .sequence:
			value = syntax(.Railroad_Sequence_Expr)
		case .choice:
			value = syntax(.Railroad_Choice_Expr)
		case .optional:
			value = syntax(.Railroad_Optional_Expr)
		case .oneOrMore:
			value = syntax(.Railroad_One_Or_More_Expr)
		case .zeroOrMore:
			value = syntax(.Railroad_Zero_Or_More_Expr)
		case:
			return nil, common.reader_fail(r, "an expression")
		}
		if is_open(value) {
			r.i += 1
			common.reader_expect(r, int(T.open)) or_return
			append(&open, value)
			continue
		}
		for {
			if len(open) == 0 {
				return value, nil
			}
			parent := open[len(open) - 1]
			if is_wrapper(parent) {
				parent.element = value
			} else {
				append(parent.type == .Railroad_Sequence_Expr ? &parent.elements : &parent.alternatives, value)
				if common.reader_accept(r, int(T.comma)) {
					break
				}
			}
			common.reader_expect(r, int(T.close)) or_return
			pop(&open)
			value = parent
		}
	}
}

@(private = "file")
ir_rule :: proc(r: ^Reader) -> (rule: Syntax_Rule, err: ^shared.Error) {
	rule.name = common.reader_expect(r, int(T.id)) or_return
	common.reader_expect(r, int(T.equals)) or_return
	rule.definition = expression(r) or_return
	common.reader_expect(r, int(T.semicolon)) or_return
	return
}

parse_ir :: proc(src: string) -> (Grammar, ^shared.Error) {
	return parse_grammar(src, IR_TOKENS, int(T.title), unescape, ir_rule)
}

@(private = "file")
node :: proc(e: ^Syntax, kids: []^Railroad_Node, _: rawptr) -> ^Railroad_Node {
	#partial switch e.type {
	case .Railroad_Terminal_Expr:
		return terminal(e.value)
	case .Railroad_Non_Terminal_Expr:
		return nonterminal(e.name)
	case .Railroad_Special_Expr:
		return special(e.text)
	case .Railroad_Sequence_Expr:
		return sequence(kids)
	case .Railroad_Choice_Expr:
		return choice(kids)
	case .Railroad_Optional_Expr:
		return optional(kids[0])
	}
	return repetition(kids[0], e.type == .Railroad_One_Or_More_Expr ? 1 : 0)
}

ir_rules :: proc(ast: Grammar) -> [dynamic]Railroad_Rule {
	return to_rules(ast, node)
}
