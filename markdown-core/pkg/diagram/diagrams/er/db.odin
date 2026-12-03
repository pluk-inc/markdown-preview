// Port of src/diagrams/er/db.ts.
package diagram_er

import "core:strings"
import shared "../../shared"
import common "../common"

@(private = "file")
label_type :: proc(type: Maybe(string)) -> Label_Type {
	t, ok := type.?
	return ok && (t == "markdown" || t == "string" || t == "text") ? t : "markdown"
}

// A `Map` keeps the order in which its keys were added: the port keeps the keys beside each map.
Er_Db :: struct {
	direction:       string,
	entities:        map[string]^Er_Entity,
	entity_keys:     [dynamic]string,
	relationships:   [dynamic]Er_Relationship,
	classes:         map[string]^Er_Class_Def,
	class_keys:      [dynamic]string,
	subgraphs:       [dynamic]^Er_Subgraph,
	title:           Maybe(string),
	acc_title:       Maybe(string),
	acc_descr:       Maybe(string),
	subgraph_lookup: map[string]^Er_Subgraph,
	claimed:         map[string]bool,
	// The style declarations that class definitions store, for `MAX_STYLE_COPIES`.
	style_copies:    int,
}

// A class definition stores its declarations for each name of its list, and each entity and
// subgraph that carries a class gets a copy of them, so a short text can ask for a billion
// copies. Past this many the diagram is refused; the upstream has no such limit, and no diagram
// that a person writes comes near it.
MAX_STYLE_COPIES :: 1_000_000

too_many_styles :: proc() -> ^shared.Error {
	return shared.new_error("ER diagram applies too many style declarations.", .Limit, {type = "er"})
}

er_db_make :: proc() -> ^Er_Db {
	db := new(Er_Db)
	db.direction = "TB"
	db.entities = make(map[string]^Er_Entity)
	db.entity_keys = make([dynamic]string)
	db.relationships = make([dynamic]Er_Relationship)
	db.classes = make(map[string]^Er_Class_Def)
	db.class_keys = make([dynamic]string)
	db.subgraphs = make([dynamic]^Er_Subgraph)
	db.subgraph_lookup = make(map[string]^Er_Subgraph)
	db.claimed = make(map[string]bool)
	return db
}

add_entity :: proc(db: ^Er_Db, name: string, alias := "") -> ^Er_Entity {
	entity, found := db.entities[name]
	if !found {
		entity = new(Er_Entity)
		entity^ = {
			id          = strings.concatenate({"entity-", name, "-", shared.js_int(len(db.entity_keys))}),
			label       = name,
			alias       = alias,
			attributes  = make([dynamic]Er_Attribute),
			css_classes = "default",
			css_styles  = make([dynamic]string),
		}
		db.entities[name] = entity
		append(&db.entity_keys, name)
	} else if entity.alias == "" && alias != "" {
		entity.alias = alias
	}
	return entity
}

// The grammar builds the list back to front, so the last attribute written comes first.
add_attributes :: proc(db: ^Er_Db, name: string, attributes: []Parsed_Attribute) {
	entity := add_entity(db, name)
	for i := len(attributes) - 1; i >= 0; i -= 1 {
		attribute := attributes[i]
		append(
			&entity.attributes,
			Er_Attribute{type = attribute.type, name = attribute.name, keys = attribute.keys.? or_else {}, comment = attribute.comment.? or_else ""},
		)
	}
}

add_relationship :: proc(db: ^Er_Db, ent_a: string, role_a: string, ent_b: string, rel_spec: Rel_Spec) {
	entity_a := ent_a in db.subgraph_lookup ? ent_a : add_entity(db, ent_a).id
	entity_b := ent_b in db.subgraph_lookup ? ent_b : add_entity(db, ent_b).id
	append(&db.relationships, Er_Relationship{entity_a, role_a, entity_b, rel_spec})
}

set_direction :: proc(db: ^Er_Db, dir: string) {
	db.direction = dir
}

add_css_styles :: proc(db: ^Er_Db, ids: []string, styles: Maybe([]string)) {
	list, ok := styles.?
	if !ok {
		return
	}
	for id in ids {
		if entity, found := db.entities[id]; found {
			for style in list {
				append(&entity.css_styles, style)
			}
		}
		if subgraph, found := db.subgraph_lookup[id]; found {
			for style in list {
				append(&subgraph.css_styles, style)
			}
		}
	}
}

add_class :: proc(db: ^Er_Db, ids: []string, styles: Maybe([]string)) -> ^shared.Error {
	if list, ok := styles.?; ok {
		db.style_copies += len(ids) * len(list)
		if db.style_copies > MAX_STYLE_COPIES {
			return too_many_styles()
		}
	}
	for id in ids {
		def, found := db.classes[id]
		if !found {
			def = new(Er_Class_Def)
			def^ = {id = id, styles = make([dynamic]string), text_styles = make([dynamic]string)}
			db.classes[id] = def
			append(&db.class_keys, id)
		}
		list, ok := styles.?
		if !ok {
			continue
		}
		for style in list {
			if strings.contains(style, "color") {
				// style.replace('fill', 'bgFill'): the first one.
				append(&def.text_styles, replace_first(style, "fill", "bgFill"))
			}
			append(&def.styles, style)
		}
	}
	return nil
}

@(private = "file")
replace_first :: proc(s, old, new: string) -> string {
	at := strings.index(s, old)
	if at < 0 {
		return s
	}
	return strings.concatenate({s[:at], new, s[at + len(old):]})
}

set_class :: proc(db: ^Er_Db, ids: []string, class_names: []string) {
	for id in ids {
		if entity, found := db.entities[id]; found {
			for name in class_names {
				entity.css_classes = strings.concatenate({entity.css_classes, " ", name})
			}
		}
		if subgraph, found := db.subgraph_lookup[id]; found {
			for name in class_names {
				append(&subgraph.classes, name)
			}
		}
	}
}

add_sub_graph :: proc(db: ^Er_Db, id_text: string, list: []Doc_Item, title_text: string, title_type: Maybe(string) = nil) -> string {
	id := shared.js_trim(id_text)
	seen := make(map[string]bool)
	nodes := make([dynamic]string)
	dir: Maybe(string)
	for item in list {
		text, is_text := item.(string)
		if !is_text {
			if d, is_dir := item.(Dir_Stmt); is_dir {
				dir = d.value
			}
			continue
		}
		trimmed := shared.js_trim(text)
		if trimmed == "" || trimmed in seen {
			continue
		}
		seen[trimmed] = true
		// A node belongs to the first subgraph that lists it.
		if !(text in db.claimed) {
			append(&nodes, text)
		}
	}
	for node in nodes {
		db.claimed[node] = true
	}
	subgraph := new(Er_Subgraph)
	subgraph^ = {
		id         = id,
		nodes      = nodes,
		title      = shared.js_trim(title_text),
		classes    = make([dynamic]string),
		css_styles = make([dynamic]string),
		dir        = dir,
		label_type = label_type(title_type),
	}
	append(&db.subgraphs, subgraph)
	db.subgraph_lookup[id] = subgraph
	return id
}

// text.replace(/^\s+/g, '')
set_acc_title :: proc(db: ^Er_Db, text: string) {
	db.acc_title = shared.js_trim_start(text)
}

set_acc_description :: proc(db: ^Er_Db, text: string) {
	db.acc_descr = common.collapse_indents(text)
}
