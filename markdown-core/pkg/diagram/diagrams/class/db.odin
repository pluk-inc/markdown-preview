// Port of src/diagrams/class/db.ts.
package diagram_class

import "core:slice"
import "core:strings"
import shared "../../shared"
import common "../common"

LINE_TYPE_LINE :: 0
LINE_TYPE_DOTTED_LINE :: 1

RELATION_TYPE_AGGREGATION :: 0
RELATION_TYPE_EXTENSION :: 1
RELATION_TYPE_COMPOSITION :: 2
RELATION_TYPE_DEPENDENCY :: 3
RELATION_TYPE_LOLLIPOP :: 4

// Mermaid looks up ids that start with a digit under this prefix, so they never match a class.
@(private = "file")
DOM_ID_PREFIX :: "classId-"

@(private = "file")
Split_Name :: struct {
	class_name: string,
	type:       string,
}

@(private = "file")
split_name :: proc(id: string) -> Split_Name {
	at := strings.index_byte(id, '~')
	if at <= 0 {
		return {id, ""}
	}
	end := strings.index_byte(id[at + 1:], '~')
	return {id[:at], id[at + 1:end == -1 ? len(id) : at + 1 + end]}
}

@(private = "file")
lookup_id :: proc(id: string) -> string {
	c := len(id) > 0 ? id[0] : 0
	return split_name(c >= '0' && c <= '9' ? strings.concatenate({DOM_ID_PREFIX, id}) : id).class_name
}

// A class definition is stored for each of its names and copied onto each class that carries
// the name, so a short text can ask for a billion copies. Past this many the diagram is
// refused; the upstream has no such limit, and no diagram that a person writes comes near it.
@(private = "file")
MAX_STYLE_COPIES :: 1_000_000

@(private = "file")
count_styles :: proc(db: ^Class_Db, count: int) -> ^shared.Error {
	db.style_copies += count
	if db.style_copies > MAX_STYLE_COPIES {
		return shared.new_error("Class diagram applies too many style declarations.", .Limit, {type = "class"})
	}
	return nil
}

// A `Set` of classes, in the order they were added.
@(private = "file")
Node_Set :: struct {
	list: [dynamic]^Class_Node,
	has:  map[^Class_Node]bool,
}

Class_Db :: struct {
	direction:       string,
	classes:         shared.Ordered(string, ^Class_Node),
	relations:       [dynamic]^Class_Relation,
	notes:           shared.Ordered(string, ^Class_Note),
	namespaces:      shared.Ordered(string, ^Namespace_Node),
	interfaces:      [dynamic]Class_Interface,
	style_classes:   shared.Ordered(string, ^Style_Class),
	title:           Maybe(string),
	acc_title:       Maybe(string),
	acc_descr:       Maybe(string),
	namespace_stack: [dynamic]string,
	with_css_class:  map[string]^Node_Set,
	style_copies:    int,
}

class_db_make :: proc() -> ^Class_Db {
	db := new(Class_Db)
	db.direction = "TB"
	return db
}

add_class :: proc(db: ^Class_Db, id: string) {
	split := split_name(id)
	if shared.ordered_has(&db.classes, split.class_name) {
		return
	}
	node := new(Class_Node)
	node^ = {
		id          = split.class_name,
		type        = split.type,
		label       = split.class_name,
		css_classes = "default",
	}
	shared.ordered_set(&db.classes, split.class_name, node)
	tag(db, node, "default")
}

@(private = "file")
tag :: proc(db: ^Class_Db, node: ^Class_Node, css_class: string) {
	tagged, ok := db.with_css_class[css_class]
	if !ok {
		tagged = new(Node_Set)
		db.with_css_class[css_class] = tagged
	}
	if node not_in tagged.has {
		tagged.has[node] = true
		append(&tagged.list, node)
	}
}

// Returns the class for a name that may carry a generic type, creating it if needed.
// Mermaid throws a TypeError where this creates, as for an annotation on a class not yet declared.
@(private = "file")
ensure :: proc(db: ^Class_Db, id: string) -> ^Class_Node {
	add_class(db, id)
	return db.classes.values[split_name(id).class_name]
}

set_class_label :: proc(db: ^Class_Db, id: string, label: string) {
	ensure(db, id).label = label
}

add_relation :: proc(db: ^Class_Db, relation: ^Class_Relation) {
	type1 := relation.relation.type1
	type2 := relation.relation.type2
	if t, ok := type1.?; ok && t == RELATION_TYPE_LOLLIPOP && type2 == nil {
		add_class(db, relation.id2)
		relation.id1 = add_interface(db, relation.id1, relation.id2)
	} else if t, ok := type2.?; ok && t == RELATION_TYPE_LOLLIPOP && type1 == nil {
		add_class(db, relation.id1)
		relation.id2 = add_interface(db, relation.id2, relation.id1)
	} else {
		add_class(db, relation.id1)
		add_class(db, relation.id2)
	}
	relation.id1 = split_name(relation.id1).class_name
	relation.id2 = split_name(relation.id2).class_name
	relation.relation_title1 = shared.js_trim(relation.relation_title1)
	relation.relation_title2 = shared.js_trim(relation.relation_title2)
	append(&db.relations, relation)
}

@(private = "file")
add_interface :: proc(db: ^Class_Db, label: string, class_id: string) -> string {
	id := strings.concatenate({"interface", shared.js_int(len(db.interfaces))})
	append(&db.interfaces, Class_Interface{id, label, class_id})
	return id
}

add_annotation :: proc(db: ^Class_Db, class_name: string, annotation: string) {
	append(&ensure(db, class_name).annotations, annotation)
}

add_member :: proc(db: ^Class_Db, class_name: string, member: string) {
	node := ensure(db, class_name)
	text := shared.js_trim(member)
	if strings.has_prefix(text, "<<") && strings.has_suffix(text, ">>") {
		// `text.substring(2, text.length - 2)`: the bounds swap where they cross, as for `<<>`.
		a, b := 2, len(text) - 2
		if b < a {
			a, b = b, a
		}
		append(&node.annotations, text[a:b])
	} else if strings.index_byte(text, ')') > 0 {
		parsed := class_member_make(text, .Method)
		append(parsed.member_type == .Method ? &node.methods : &node.members, parsed)
	} else if text != "" {
		append(&node.members, class_member_make(text, .Attribute))
	}
}

add_members :: proc(db: ^Class_Db, class_name: string, members: []string) {
	slice.reverse(members)
	for member in members {
		add_member(db, class_name, member)
	}
}

add_note :: proc(db: ^Class_Db, text: string, class_name: Maybe(string) = nil) -> string {
	index := shared.ordered_len(&db.notes)
	id := strings.concatenate({"note", shared.js_int(index)})
	note := new(Class_Note)
	note^ = {
		id    = id,
		class = class_name,
		text  = text,
		index = index,
	}
	shared.ordered_set(&db.notes, id, note)
	return id
}

cleanup_label :: proc(label: string) -> string {
	return shared.js_trim(strings.has_prefix(label, ":") ? label[1:] : label)
}

set_css_class :: proc(db: ^Class_Db, ids: string, class_name: string) {
	for id in strings.split(ids, ",") {
		node, ok := db.classes.values[lookup_id(id)]
		if !ok {
			continue
		}
		node.css_classes = strings.concatenate({node.css_classes, " ", class_name})
		for word in strings.split(class_name, " ") {
			tag(db, node, word)
		}
	}
}

define_class :: proc(db: ^Class_Db, ids: []string, style: []string) -> ^shared.Error {
	for id in ids {
		count_styles(db, len(style)) or_return
		style_class, ok := db.style_classes.values[id]
		if !ok {
			style_class = new(Style_Class)
			style_class.id = id
			shared.ordered_set(&db.style_classes, id, style_class)
		}
		for s in style {
			if strings.contains(s, "color") {
				replaced, _ := strings.replace(s, "fill", "bgFill", 1)
				append(&style_class.text_styles, replaced)
			}
			append(&style_class.styles, s)
		}
		// Mermaid tests `cssClasses.includes(id)`, which also matches part of a longer name
		// (a classDef named `def` styles every class, through `default`). Whole names are compared here.
		tagged, has := db.with_css_class[id]
		if !has {
			continue
		}
		parts := make([dynamic]string)
		for s in style {
			append(&parts, ..strings.split(s, ","))
		}
		count_styles(db, len(tagged.list) * len(parts)) or_return
		for node in tagged.list {
			for part in parts {
				append(&node.styles, part)
			}
		}
	}
	return nil
}

set_tooltip :: proc(db: ^Class_Db, ids: string, tooltip: Maybe(string)) {
	text, ok := tooltip.?
	if !ok {
		return
	}
	for id in strings.split(ids, ",") {
		if node, has := db.classes.values[split_name(id).class_name]; has {
			node.tooltip = text
		}
	}
}

set_link :: proc(db: ^Class_Db, ids: string, link: string, target: Maybe(string) = nil) {
	// Entity codes are resolved first, so that what is checked is what a browser would follow.
	url := shared.js_trim(shared.decode_entities(link))
	for id in strings.split(ids, ",") {
		if node, has := db.classes.values[lookup_id(id)]; has {
			node.link = url != "" ? Maybe(string)(shared.sanitize_url(url)) : nil
			node.link_target = target.? or_else "_blank"
		}
	}
	set_css_class(db, ids, "clickable")
}

// Callbacks are never executed; the class is only marked clickable, as in Mermaid's strict mode.
set_click_event :: proc(db: ^Class_Db, ids: string, _function_name: Maybe(string) = nil, _function_args: Maybe(string) = nil) {
	for id in strings.split(ids, ",") {
		if node, has := db.classes.values[split_name(id).class_name]; has {
			node.have_callback = true
		}
	}
	set_css_class(db, ids, "clickable")
}

set_direction :: proc(db: ^Class_Db, dir: string) {
	db.direction = dir
}

set_acc_title :: proc(db: ^Class_Db, text: string) {
	db.acc_title = shared.js_trim_start(text)
}

set_acc_description :: proc(db: ^Class_Db, text: string) {
	db.acc_descr = common.collapse_indents(text)
}

add_namespace :: proc(db: ^Class_Db, id: string, label: Maybe(string) = nil) -> string {
	prefix := len(db.namespace_stack) > 0 ? db.namespace_stack[len(db.namespace_stack) - 1] : ""
	qualified := prefix != "" ? strings.concatenate({prefix, ".", id}) : id
	append(&db.namespace_stack, qualified)
	label_text, has_label := label.?
	has_label = has_label && label_text != ""

	if existing, ok := db.namespaces.values[qualified]; ok {
		existing.explicit = true
		if has_label {
			existing.label = label_text
		}
		return qualified
	}

	// The enclosing namespace and its ancestors exist already, so only the parts of `id` are walked.
	parent_id: Maybe(string) = prefix != "" ? Maybe(string)(prefix) : nil
	from := prefix != "" ? len(prefix) + 1 : 0
	for {
		dot := strings.index_byte(qualified[from:], '.')
		if dot != -1 {
			dot += from
		}
		leaf := dot == -1
		current := leaf ? qualified : qualified[:dot]
		node, ok := db.namespaces.values[current]
		if !ok {
			part := qualified[from:leaf ? len(qualified) : dot]
			node = new(Namespace_Node)
			node^ = {
				id       = current,
				label    = leaf && has_label ? label_text : part,
				parent   = parent_id,
				explicit = leaf,
			}
			shared.ordered_set(&db.namespaces, current, node)
		} else if leaf {
			node.explicit = true
		}
		parent: ^Namespace_Node
		if p, has := parent_id.?; has && p != "" {
			parent = db.namespaces.values[p] or_else nil
		}
		if parent != nil {
			if !shared.ordered_has(&parent.children, current) {
				shared.ordered_set(&parent.children, current, node)
			}
			if node.parent == nil {
				node.parent = parent_id
			}
		}
		if leaf {
			return qualified
		}
		parent_id = current
		from = dot + 1
	}
}

pop_namespace :: proc(db: ^Class_Db) {
	if len(db.namespace_stack) > 0 {
		pop(&db.namespace_stack)
	}
}

add_classes_to_namespace :: proc(db: ^Class_Db, id: string, class_names: []string, note_names: []string) {
	namespace, ok := db.namespaces.values[id]
	if !ok {
		return
	}
	for name in class_names {
		class_name := split_name(name).class_name
		node, has := db.classes.values[class_name]
		if !has {
			continue
		}
		node.parent = id
		shared.ordered_set(&namespace.classes, class_name, node)
	}
	for name in note_names {
		note, has := db.notes.values[name]
		if !has {
			continue
		}
		note.parent = id
		shared.ordered_set(&namespace.notes, name, note)
	}
}

set_css_style :: proc(db: ^Class_Db, id: string, styles: []string) {
	node, ok := db.classes.values[id]
	if !ok {
		return
	}
	for s in styles {
		append(&node.styles, ..strings.split(s, ","))
	}
}
