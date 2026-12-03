// Port of src/diagrams/railroad/ebnf.ts.
package diagram_railroad

import "core:strings"
import shared "../../shared"
import common "../common"

// `railroad-ebnf-beta`: EBNF in the W3C and ISO 14977 styles.

@(private = "file")
T :: enum int {
	keyword,
	defines,
	equals,
	semicolon,
	bar,
	comma,
	group,
	groupEnd,
	option,
	optionEnd,
	repeat,
	repeatEnd,
	question,
	star,
	plus,
	minus,
	title,
	accTitle,
	accDescr,
	id,
	string,
	special,
}

// A question mark, text with something other than blanks in it and no `?` or `;`, and a question mark.
// Mermaid's pattern looks ahead with two nested runs, which rescans; this reads the text once.
@(private = "file")
special_sequence :: proc(src: string, at: int, _: int, _: ^Token_Type, _: ^Scan_State) -> int {
	if at >= len(src) || src[at] != '?' {
		return -1
	}
	solid := false
	for i := at + 1; i < len(src); {
		c := src[i]
		if c == '?' {
			return solid ? i + 1 : -1
		}
		if c == ';' {
			return -1
		}
		r, w := shared.decode_at(src, i)
		solid ||= !shared.is_space(r)
		i += w
	}
	return -1
}

// String.raw`[\w-]`, one character of it.
@(private = "file")
name_rest :: proc(src: string, at: int, _: ^Token_Type) -> int {
	return at < len(src) && (shared.is_word(rune(src[at])) || src[at] == '-') ? at + 1 : -1
}

// /\(\*/y
@(private = "file")
match_iso_opener :: proc(src: string, at: int, _: ^Token_Type) -> int {
	return strings.has_prefix(src[at:], "(*") ? at + 2 : -1
}

// /\(\*[\s\S]*?\*\)/y
@(private = "file")
match_iso_comment :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if !strings.has_prefix(src[at:], "(*") {
		return -1
	}
	close := strings.index(src[at + 2:], "*)")
	return close < 0 ? -1 : at + 2 + close + 2
}

@(private = "file")
ID := []string{"EBNF_ID"}
@(private = "file")
ISO_COMMENT := []string{"EBNF_ISO_COMMENT"}
@(private = "file")
SPECIAL := []string{"EBNF_SPECIAL_SEQUENCE"}
// `[HIDDEN[1]]`, the front matter.
@(private = "file")
YAML := []string{"EBNF_YAML"}

// /\?(?=[^?;]*[^?\s;][^?;]*\?)[^?;]*\?/y, read by `special_sequence`.
EBNF_TOKENS := []Token_Type {
	opening("railroad-ebnf-beta", ID),
	literal("::="),
	literal("="),
	literal(";"),
	literal("|"),
	literal(","),
	literal("(", ISO_COMMENT),
	literal(")"),
	literal("["),
	literal("]"),
	literal("{"),
	literal("}"),
	literal("?", SPECIAL),
	literal("*"),
	literal("+"),
	literal("-", YAML),
	title(name_rest),
	ACC_TITLE,
	ACC_DESCR,
	identifier("EBNF_ID"),
	quoted("EBNF_STRING"),
	{name = "EBNF_SPECIAL_SEQUENCE", first = "?", scanner = special_sequence},
	hidden_whitespace("EBNF_WHITESPACE"),
	hidden_yaml("EBNF_YAML"),
	hidden_directive("EBNF_DIRECTIVE"),
	hidden_comment("EBNF_SINGLE_LINE_COMMENT"),
	block_comment("EBNF_BLOCK_COMMENT"),
	{name = "EBNF_ISO_COMMENT", regex = match_iso_comment, hidden = true, first = "(", opener = match_iso_opener},
}

// One open bracket, or the rule itself at the bottom of the stack.
@(private = "file")
Frame :: struct {
	choice:   ^Syntax,
	sequence: ^Syntax,
	term:     ^Syntax,
	// The bracket's node, its closing token, and whether it is the right side of an exception.
	node:     ^Syntax,
	close:    int,
	except:   bool,
}

@(private = "file")
frame :: proc(node: ^Syntax, choice: ^Syntax, close: int, except: bool) -> Frame {
	sequence := syntax(.Ebnf_Sequence)
	append(&choice.alternatives, sequence)
	return {choice, sequence, nil, node, close, except}
}

@(private = "file")
BRACKETS := [3]Syntax_Type{.Ebnf_Group, .Ebnf_Optional, .Ebnf_Repetition}

@(private = "file")
kind :: proc "contextless" (r: ^Reader) -> T {
	return T(common.reader_kind(r))
}

@(private = "file")
postfix :: proc(type: Syntax_Type, operator: string) -> ^Syntax {
	node := syntax(type)
	node.operator = operator
	return node
}

@(private = "file")
definition :: proc(r: ^Reader) -> (result: ^Syntax, err: ^shared.Error) {
	stack := make([dynamic]Frame)
	top := frame(nil, syntax(.Ebnf_Choice), -2, false)
	except := false
	for {
		primary: ^Syntax
		k := kind(r)
		#partial switch k {
		case .string:
			primary = syntax(.Ebnf_Terminal)
			primary.value = unescape(common.reader_take(r))
		case .id:
			primary = syntax(.Ebnf_Non_Terminal)
			primary.name = common.reader_take(r)
		case .special:
			primary = syntax(.Ebnf_Special)
			primary.text = shared.js_trim(slice_inner(common.reader_take(r)))
		case .group, .option, .repeat:
			r.i += 1
			element := syntax(.Ebnf_Choice)
			append(&stack, top)
			bracket := syntax(BRACKETS[(int(k) - int(T.group)) >> 1])
			bracket.element = element
			top = frame(bracket, element, int(k) + 1, except)
			except = false
			continue
		case:
			return nil, common.reader_fail(r, "a terminal, a name, or an opening bracket")
		}
		for {
			if except {
				p := syntax(.Ebnf_Exception_Postfix)
				p.except = primary
				append(&top.term.postfixes, p)
				except = false
			} else {
				top.term = syntax(.Ebnf_Term)
				top.term.base = primary
				append(&top.sequence.elements, top.term)
			}
			postfixes := &top.term.postfixes
			for {
				#partial switch kind(r) {
				case .question:
					append(postfixes, postfix(.Ebnf_Optional_Postfix, common.reader_take(r)))
					continue
				case .star:
					append(postfixes, postfix(.Ebnf_Zero_Or_More_Postfix, common.reader_take(r)))
					continue
				case .plus:
					append(postfixes, postfix(.Ebnf_One_Or_More_Postfix, common.reader_take(r)))
					continue
				}
				break
			}
			k := common.reader_kind(r)
			if k == top.close {
				r.i += 1
				primary = top.node
				except = top.except
				top = pop(&stack)
				continue
			}
			if t := T(k); t == .minus {
				r.i += 1
				except = true
			} else if t == .comma {
				r.i += 1
			} else if t == .bar {
				r.i += 1
				top.sequence = syntax(.Ebnf_Sequence)
				append(&top.choice.alternatives, top.sequence)
			} else if t != .string && t != .id && t != .special && t != .group && t != .option && t != .repeat {
				if len(stack) == 0 {
					return top.choice, nil
				}
				return nil, common.reader_fail(r, strings.concatenate({"token of type '", EBNF_TOKENS[top.close].name, "'"}))
			}
			break
		}
	}
}

@(private = "file")
ebnf_rule :: proc(r: ^Reader) -> (rule: Syntax_Rule, err: ^shared.Error) {
	rule.name = common.reader_expect(r, int(T.id)) or_return
	if !common.reader_accept(r, int(T.equals)) {
		common.reader_expect(r, int(T.defines)) or_return
	}
	rule.definition = definition(r) or_return
	common.reader_expect(r, int(T.semicolon)) or_return
	return
}

parse_ebnf :: proc(src: string) -> (Grammar, ^shared.Error) {
	return parse_grammar(src, EBNF_TOKENS, int(T.title), unescape, ebnf_rule)
}

@(private = "file")
node :: proc(part: ^Syntax, kids: []^Railroad_Node, _: rawptr) -> ^Railroad_Node {
	#partial switch part.type {
	case .Ebnf_Choice:
		return choice(kids)
	case .Ebnf_Sequence:
		return sequence(kids)
	case .Ebnf_Term:
		// Each postfix operator applies to everything before it in the term.
		result := kids[0]
		next := 1
		for postfix in part.postfixes {
			#partial switch postfix.type {
			case .Ebnf_Optional_Postfix:
				result = optional(result)
			case .Ebnf_Exception_Postfix:
				elements := make([]^Railroad_Node, 3)
				elements[0] = result
				elements[1] = terminal("-")
				elements[2] = kids[next]
				next += 1
				result = sequence_of(elements)
			case:
				result = repetition(result, postfix.type == .Ebnf_One_Or_More_Postfix ? 1 : 0)
			}
		}
		return result
	case .Ebnf_Terminal:
		return terminal(part.value)
	case .Ebnf_Non_Terminal:
		return nonterminal(part.name)
	case .Ebnf_Special:
		return special(part.text)
	case .Ebnf_Group:
		return kids[0]
	case .Ebnf_Optional:
		return optional(kids[0])
	case .Ebnf_Repetition:
		return repetition(kids[0], 0)
	}
	return nil
}

ebnf_rules :: proc(ast: Grammar) -> [dynamic]Railroad_Rule {
	return to_rules(ast, node)
}
