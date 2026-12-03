// Port of src/diagrams/cynefin/model.ts.
package diagram_cynefin

import shared "../../shared"
import common "../common"

Cynefin_Item :: struct {
	label: string,
}

Cynefin_Domain :: struct {
	name:  Domain_Name,
	items: [dynamic]Cynefin_Item,
}

Cynefin_Transition :: struct {
	from:  Domain_Name,
	to:    Domain_Name,
	label: Maybe(string),
}

Cynefin_Model :: struct {
	title:       Maybe(string),
	acc_title:   Maybe(string),
	acc_descr:   Maybe(string),
	// The domains the source declares. All five are drawn either way. A `Map`: the entries in
	// the order in which their keys were first set.
	domains:     [dynamic]Cynefin_Domain,
	transitions: [dynamic]Cynefin_Transition,
}

// The upstream's `DomainBlock` and `Transition` are the parser's blocks and transitions.

Cynefin_Db :: struct {
	domains:     [dynamic]Cynefin_Domain,
	transitions: [dynamic]Cynefin_Transition,
}

// `domains.get(name)`.
domain_of :: proc(domains: []Cynefin_Domain, name: Domain_Name) -> (^Cynefin_Domain, bool) {
	for &d in domains {
		if d.name == name {
			return &d, true
		}
	}
	return nil, false
}

// A later block for a domain replaces an earlier one.
set_domains :: proc(db: ^Cynefin_Db, blocks: []Domain_Block_Ast) {
	for block in blocks {
		name := block.domain
		items := make([dynamic]Cynefin_Item, 0, len(block.items))
		for item in block.items {
			append(&items, Cynefin_Item{label = item.label})
		}
		if d, ok := domain_of(db.domains[:], name); ok {
			d^ = {name = name, items = items}
		} else {
			append(&db.domains, Cynefin_Domain{name = name, items = items})
		}
	}
}

set_transitions :: proc(db: ^Cynefin_Db, transitions: []Transition_Ast) {
	db.transitions = make([dynamic]Cynefin_Transition)
	for t in transitions {
		if t.from == t.to {
			continue
		}
		label: Maybe(string)
		if l, ok := t.label.?; ok && l != "" {
			label = l
		}
		append(&db.transitions, Cynefin_Transition{from = t.from, to = t.to, label = label})
	}
}

build_cynefin :: proc(ast: ^Cynefin_Ast, title: Maybe(string)) -> ^Cynefin_Model {
	db: Cynefin_Db
	set_domains(&db, ast.domains[:])
	set_transitions(&db, ast.transitions[:])
	model := new(Cynefin_Model)
	if t, ok := ast.title.?; ok && t != "" {
		model.title = t
	} else {
		model.title = title
	}
	if t, ok := ast.acc_title.?; ok && t != "" {
		model.acc_title = shared.js_trim_start(t)
	}
	if d, ok := ast.acc_descr.?; ok && d != "" {
		model.acc_descr = common.collapse_indents(d)
	}
	model.domains = db.domains
	model.transitions = db.transitions
	return model
}
