// Port of src/diagrams/railroad/db.ts.
package diagram_railroad

import shared "../../shared"
import common "../common"

// The upstream's `RailroadModel` is the interface of this record.
Railroad_Db :: struct {
	notation:  Notation,
	title:     Maybe(string),
	acc_title: Maybe(string),
	acc_descr: Maybe(string),
	// Every rule in source order. A name defined twice appears twice.
	rules:     [dynamic]Railroad_Rule,
	by_name:   map[string]int,
}

set_title :: proc(db: ^Railroad_Db, text: string) {
	db.title = text
}

// .replace(/^\s+/g, '')
set_acc_title :: proc(db: ^Railroad_Db, text: string) {
	db.acc_title = shared.js_trim_start(text)
}

// .replace(/\n\s+/g, '\n')
set_acc_description :: proc(db: ^Railroad_Db, text: string) {
	db.acc_descr = common.collapse_indents(text)
}

// A name defined again is drawn again; looking the name up gives the later definition.
add_rule :: proc(db: ^Railroad_Db, rule: Railroad_Rule) {
	append(&db.rules, rule)
	db.by_name[rule.name] = len(db.rules) - 1
}

get_rule :: proc(db: ^Railroad_Db, name: string) -> (Railroad_Rule, bool) {
	at, ok := db.by_name[name]
	return ok ? db.rules[at] : {}, ok
}

// const RE_KEYWORD = /^\s*railroad-(ebnf-|abnf-|peg-)?beta/i;
//
// Mermaid has a detector per keyword, each matching without regard to case.
notation_of :: proc(source: string) -> (Notation, bool) {
	at := shared.skip_spaces(source, 0)
	if !common.word_at(source, at, "railroad-") {
		return {}, false
	}
	at += 9
	INFIXES :: [?]struct {
		word:     string,
		notation: Notation,
	}{{"ebnf-", .Ebnf}, {"abnf-", .Abnf}, {"peg-", .Peg}}
	for infix in INFIXES {
		if common.word_at(source, at, infix.word) && common.word_at(source, at + len(infix.word), "beta") {
			return infix.notation, true
		}
	}
	return .Railroad, common.word_at(source, at, "beta")
}

// The upstream's `Parsed` is the head of a `Grammar`.

@(private = "file")
grammar :: proc(source: string, notation: Notation) -> (ast: Grammar, rules: [dynamic]Railroad_Rule, err: ^shared.Error) {
	switch notation {
	case .Ebnf:
		ast = parse_ebnf(source) or_return
		return ast, ebnf_rules(ast), nil
	case .Abnf:
		ast = parse_abnf(source) or_return
		return ast, abnf_rules(ast), nil
	case .Peg:
		ast = parse_peg(source) or_return
		return ast, peg_rules(ast), nil
	case .Railroad:
	}
	ast = parse_ir(source) or_return
	return ast, ir_rules(ast), nil
}

// Parses the text in one notation and loads the result into the model, as Mermaid's four parsers do.
populate :: proc(db: ^Railroad_Db, source: string, notation: Notation) -> ^shared.Error {
	ast, rules := grammar(source, notation) or_return
	db.notation = notation
	if ast.acc_descr != "" {
		set_acc_description(db, ast.acc_descr)
	}
	if ast.acc_title != "" {
		set_acc_title(db, ast.acc_title)
	}
	if ast.title != "" {
		set_title(db, ast.title)
	}
	for rule in rules {
		add_rule(db, rule)
	}
	return nil
}

parse_railroad :: proc(source: string, title: Maybe(string)) -> (result: ^Railroad_Db, err: ^shared.Error) {
	notation, ok := notation_of(source)
	if !ok {
		return nil, shared.new_error("No railroad diagram keyword found.", .Syntax, {type = "railroad"})
	}
	db := new(Railroad_Db)
	db.rules = make([dynamic]Railroad_Rule)
	db.by_name = make(map[string]int)
	if t, has := title.?; has && t != "" {
		db.title = t
	}
	populate(db, source, notation) or_return
	return db, nil
}
