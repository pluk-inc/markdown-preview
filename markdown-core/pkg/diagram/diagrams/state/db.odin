// Port of src/diagrams/state/db.ts.
package diagram_state

import "core:strings"
import shared "../../shared"
import common "../common"

@(private = "file")
Root :: struct {
	id:  string,
	doc: ^[dynamic]Stmt,
}

// Mermaid's StateDB in its version 2 form, which is what Mermaid uses for both `stateDiagram`
// and `stateDiagram-v2`. The legacy version, which numbers `[*]` states, is not ported.
//
// A `Map` is an Odin map and a list of its keys in the order they were added.
State_Db :: struct {
	root_doc:      ^[dynamic]Stmt,
	states:        map[string]^State_Stmt,
	state_keys:    [dynamic]string,
	relations:     [dynamic]State_Relation,
	classes:       map[string]^State_Class_Def,
	class_keys:    [dynamic]string,
	// The declarations that `style` statements copied onto states.
	style_copies:  int,
	links:         map[string]State_Link,
	link_keys:     [dynamic]string,
	graph:         State_Graph,
	title:         Maybe(string),
	acc_title:     Maybe(string),
	acc_descr:     Maybe(string),
	divider_count: int,
}

state_db_make :: proc() -> ^State_Db {
	db := new(State_Db)
	db.root_doc = new([dynamic]Stmt)
	db.states = make(map[string]^State_Stmt)
	db.classes = make(map[string]^State_Class_Def)
	db.links = make(map[string]State_Link)
	return db
}

// The direction the root document is laid out in: its last `direction` statement.
state_direction :: proc(db: ^State_Db) -> string {
	dir := "TB"
	for item in db.root_doc {
		if d, ok := item.(^Direction_Stmt); ok {
			dir = d.value
		}
	}
	return dir
}

set_root_doc :: proc(db: ^State_Db, doc: ^[dynamic]Stmt) -> ^shared.Error {
	db.root_doc = doc
	translate(db)
	return extract(db, doc)
}

// Only the root document's statements become states, relations and classes here; the
// statements inside composites are read when the graph is built.
extract :: proc(db: ^State_Db, doc: ^[dynamic]Stmt) -> ^shared.Error {
	db.states = make(map[string]^State_Stmt)
	db.state_keys = make([dynamic]string)
	db.relations = make([dynamic]State_Relation)
	db.classes = make(map[string]^State_Class_Def)
	db.class_keys = make([dynamic]string)
	for item in doc {
		switch v in item {
		case string:
			continue
		case ^State_Stmt:
			add_state(db, shared.js_trim(v.id), v.type, v.doc, v.description, v.note)
		case ^Relation_Stmt:
			add_relation(db, v.state1, v.state2, v.description)
		case ^Class_Def_Stmt:
			add_style_class(db, shared.js_trim(v.id), v.classes)
		case ^Style_Stmt:
			parts := strings.split(v.style_class, ",")
			styles := make([]string, len(parts))
			for s, i in parts {
				removed, _ := strings.remove_all(s, ";")
				styles[i] = shared.js_trim(removed)
			}
			targets := named(db, shared.js_trim(v.id))
			// Each named state gets its own copy, so a long list of ids with a long list of
			// declarations has the limit of the copies of a class (`MAX_STYLE_COPIES`).
			db.style_copies += len(targets) * len(styles)
			if db.style_copies > MAX_STYLE_COPIES {
				return shared.new_error("State diagram applies too many style declarations.", .Limit, {type = "state"})
			}
			for state in targets {
				copy := new([dynamic]string)
				append(copy, ..styles)
				state.styles = copy
			}
		case ^Apply_Class_Stmt:
			set_css_class(db, shared.js_trim(v.id), v.style_class)
		case ^Click_Stmt:
			add_link(db, v.id.id, v.url, v.tooltip)
		case ^Direction_Stmt:
		}
	}
	db.graph = build_state_graph(doc, db.states, db.classes) or_return
	return nil
}

// Mermaid's docTranslator: gives each `[*]` an id scoped to its parent, and turns a document
// split by `--` into one region per part.
translate :: proc(db: ^State_Db) {
	Pending :: struct {
		parent_id: string,
		node:      Stmt,
		root:      ^Root,
		first:     bool,
	}
	pending := make([dynamic]Pending)
	append(&pending, Pending{"root", nil, new_clone(Root{id = "root", doc = db.root_doc}), true})
	for len(pending) > 0 {
		e := pop(&pending)
		id: string
		doc: ^^[dynamic]Stmt
		if e.root != nil {
			id = e.root.id
			doc = &e.root.doc
		} else {
			#partial switch node in e.node {
			case ^Relation_Stmt:
				append(&pending, Pending{e.parent_id, node.state2, nil, false}, Pending{e.parent_id, node.state1, nil, true})
				continue
			case ^State_Stmt:
				if node.id == "[*]" {
					node.id = strings.concatenate({e.parent_id, e.first ? "_start" : "_end"})
					node.start = e.first
				} else {
					node.id = shared.js_trim(node.id)
				}
				id = node.id
				doc = &node.doc
			case:
				continue
			}
		}
		if doc^ == nil {
			continue
		}

		regions := new([dynamic]Stmt)
		current := new([dynamic]Stmt)
		for item in doc^ {
			if s, ok := item.(^State_Stmt); ok && (s.type.? or_else "") == "divider" && s.doc == nil {
				region := new_clone(s^)
				region.doc = current
				append(regions, region)
				current = new([dynamic]Stmt)
			} else {
				append(current, item)
			}
		}
		// Mermaid names the region after the last divider with a random id; here it continues the
		// divider numbering. Mermaid also leaves a document that ends with a divider ungrouped and
		// then fails to draw it; here the regions before that divider are kept.
		if len(regions) > 0 {
			if len(current) > 0 {
				region := new(State_Stmt)
				region^ = {id = get_divider_id(db), type = "divider", doc = current}
				append(regions, region)
			}
			doc^ = regions
		}
		for i := len(doc^) - 1; i >= 0; i -= 1 {
			append(&pending, Pending{id, doc^[i], nil, true})
		}
	}
}

add_state :: proc(
	db: ^State_Db,
	id: string,
	type: Maybe(string) = nil,
	doc: ^[dynamic]Stmt = nil,
	descr: Description = nil,
	note: ^State_Note = nil,
	classes: ^[dynamic]string = nil,
) {
	trimmed_id := shared.js_trim(id)
	state, found := db.states[trimmed_id]
	if !found {
		state = new(State_Stmt)
		state^ = {
			id           = trimmed_id,
			descriptions = new([dynamic]string),
			type         = type.? or_else "default",
			doc          = doc,
			note         = note,
			classes      = new([dynamic]string),
			styles       = new([dynamic]string),
			text_styles  = new([dynamic]string),
		}
		db.states[trimmed_id] = state
		append(&db.state_keys, trimmed_id)
	} else {
		if state.doc == nil {
			state.doc = doc
		}
		if t, ok := state.type.?; !ok || t == "" {
			state.type = type.? or_else "default"
		}
	}
	switch d in descr {
	case string:
		if d != "" {
			add_description(db, trimmed_id, shared.js_trim(d))
		}
	case []string:
		for text in d {
			add_description(db, trimmed_id, shared.js_trim(text))
		}
	}
	if note != nil {
		state.note = note
	}
	if classes != nil {
		for name in classes {
			set_css_class(db, trimmed_id, shared.js_trim(name))
		}
	}
}

get_state :: proc(db: ^State_Db, id: string) -> ^State_Stmt {
	return db.states[id] or_else nil
}

add_link :: proc(db: ^State_Db, state_id: string, url: string, tooltip: string) {
	if state_id not_in db.links {
		append(&db.link_keys, state_id)
	}
	db.links[state_id] = {url, tooltip}
}

add_relation :: proc(db: ^State_Db, item1, item2: ^State_Stmt, title: Maybe(string) = nil) {
	for item in ([2]^State_Stmt{item1, item2}) {
		add_state(db, item.id, item.type, item.doc, item.description, item.note, item.classes)
	}
	append(&db.relations, State_Relation{id1 = shared.js_trim(item1.id), id2 = shared.js_trim(item2.id), relation_title = title.? or_else ""})
}

add_description :: proc(db: ^State_Db, id: string, descr: string) {
	state := db.states[id] or_else nil
	if state == nil || state.descriptions == nil {
		return
	}
	append(state.descriptions, strings.has_prefix(descr, ":") ? shared.js_trim(descr[1:]) : descr)
}

get_divider_id :: proc(db: ^State_Db) -> string {
	db.divider_count += 1
	return strings.concatenate({"divider-id-", shared.js_int(db.divider_count)})
}

add_style_class :: proc(db: ^State_Db, id: string, style_attributes := "") {
	found := db.classes[id] or_else nil
	if found == nil {
		found = new(State_Class_Def)
		found.id = id
		db.classes[id] = found
		append(&db.class_keys, id)
	}
	if style_attributes == "" {
		return
	}
	for attrib in strings.split(style_attributes, ",") {
		fixed := shared.js_trim(replace_first(attrib, ";", ""))
		if strings.contains(attrib, "color") {
			append(&found.text_styles, replace_first(replace_first(fixed, "fill", "bgFill"), "color", "fill"))
		}
		append(&found.styles, fixed)
	}
}

// `text.replace(search, with)` for a string: the first occurrence only.
@(private = "file")
replace_first :: proc(text, search, with: string) -> string {
	at := strings.index(text, search)
	if at == -1 {
		return text
	}
	return strings.concatenate({text[:at], with, text[at + len(search):]})
}

set_css_class :: proc(db: ^State_Db, item_ids: string, css_class_name: string) {
	for state in named(db, item_ids) {
		if state.classes != nil {
			append(state.classes, css_class_name)
		}
	}
}

get_direction :: proc(db: ^State_Db) -> string {
	for item in db.root_doc {
		if d, ok := item.(^Direction_Stmt); ok {
			return d.value
		}
	}
	return "TB"
}

// The grammar calls this while it is still building the document, so the statement lands in the
// previous root document and the direction is read from the parsed `dir` statements instead.
set_direction :: proc(db: ^State_Db, dir: string) {
	for item in db.root_doc {
		if d, ok := item.(^Direction_Stmt); ok {
			d.value = dir
			return
		}
	}
	inject_at(db.root_doc, 0, new_clone(Direction_Stmt{value = dir}))
}

trim_colon :: proc(db: ^State_Db, text: string) -> string {
	return strings.has_prefix(text, ":") ? shared.js_trim(text[1:]) : shared.js_trim(text)
}

set_acc_title :: proc(db: ^State_Db, text: string) {
	db.acc_title = shared.js_trim_start(text)
}

set_acc_description :: proc(db: ^State_Db, text: string) {
	db.acc_descr = common.collapse_indents(text)
}

// The states a comma-separated list of ids names, created where they do not exist yet. As in
// Mermaid, an id is looked up as written and trimmed only when it has to be created.
@(private = "file")
named :: proc(db: ^State_Db, ids: string) -> []^State_Stmt {
	out := make([dynamic]^State_Stmt)
	for id in strings.split(ids, ",") {
		state := db.states[id] or_else nil
		if state == nil {
			add_state(db, id)
			state = db.states[shared.js_trim(id)] or_else nil
		}
		if state != nil {
			append(&out, state)
		}
	}
	return out[:]
}
