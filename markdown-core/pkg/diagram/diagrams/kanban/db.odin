// Port of src/diagrams/kanban/db.ts.
package diagram_kanban

import "core:strings"
import shared "../../shared"
import common "../common"

// The upstream's `KanbanSection` is a `KanbanNode` with `items`: the port has one record, whose
// `items` only a section uses.
Kanban_Node :: struct {
	id:          string,
	level:       int,
	label:       string,
	icon:        Maybe(string),
	assigned:    Maybe(string),
	ticket:      Maybe(string),
	priority:    Maybe(string),
	css_classes: Maybe(string),
	items:       [dynamic]^Kanban_Node,
}

// The upstream's `KanbanModel` is the database itself: its `title` and `sections`.
Kanban_Db :: struct {
	title:         Maybe(string),
	sections:      [dynamic]^Kanban_Node,
	last:          ^Kanban_Node,
	section_level: int,
	misplaced:     ^Kanban_Node,
}

// The database as the outline grammar calls it: `getType` is the shared one.
kanban_outline_db :: proc(db: ^Kanban_Db) -> common.Outline_Db {
	return {
		data = db,
		add_node = proc(data: rawptr, level: int, id: string, descr: string, type: int, shape_data: Maybe(string)) -> ^shared.Error {
			return add_node((^Kanban_Db)(data), level, id, descr, type, shape_data)
		},
		decorate_node = proc(data: rawptr, decoration: common.Decoration) {
			decorate_node((^Kanban_Db)(data), decoration)
		},
	}
}

@(private = "file")
kanban_error :: proc(message: string, code: shared.Error_Code) -> ^shared.Error {
	return shared.new_error(message, code, {type = "kanban"})
}

// `String(doc[key])` of a key that is set and truthy, or nil; `String` throws for an object
// with a `toString` of its own.
@(private = "file")
field :: proc(doc: ^shared.Yaml_Object, key: string) -> (Maybe(string), ^shared.Error) {
	value, _ := shared.yaml_get(doc, key)
	if !shared.yaml_truthy(value) {
		return nil, nil
	}
	return shared.yaml_to_string(value)
}

add_node :: proc(db: ^Kanban_Db, level: int, id: string, descr: string, _type: int, shape_data: Maybe(string)) -> ^shared.Error {
	node := new(Kanban_Node)
	node^ = {
		id    = id,
		level = level,
		label = descr,
	}

	if data, ok := shape_data.?; ok {
		yaml := strings.contains(data, "\n") ? strings.concatenate({data, "\n"}) : strings.concatenate({"{\n", data, "\n}"})
		doc, err := shared.parse_yaml(yaml)
		if err != nil {
			return kanban_error(strings.concatenate({`Metadata of "`, node.id, `" is not valid YAML. `, err.message}), .Syntax)
		}
		// Mermaid throws a TypeError on metadata that is empty or not a mapping. Here it is ignored.
		if record, is_record := shared.yaml_record(doc); is_record {
			shape := (field(record, "shape") or_return).? or_else ""
			if shape != shared.js_lower(shape) || strings.contains(shape, "_") {
				return kanban_error(strings.concatenate({"No such shape: ", shape, ". Shape names should be lowercase."}), .Semantic)
			}
			if label, has := (field(record, "label") or_return).?; has {
				node.label = label
			}
			if icon, has := (field(record, "icon") or_return).?; has {
				node.icon = icon
			}
			if assigned, has := (field(record, "assigned") or_return).?; has {
				node.assigned = assigned
			}
			if ticket, has := (field(record, "ticket") or_return).?; has {
				node.ticket = ticket
			}
			if priority, has := (field(record, "priority") or_return).?; has {
				node.priority = priority
			}
		}
	}

	// A node indented less than the first column becomes a card, and Mermaid rejects whatever follows it.
	if db.misplaced != nil {
		return kanban_error(strings.concatenate({`Items without section detected, found section ("`, db.misplaced.label, `")`}), .Semantic)
	}
	if len(db.sections) == 0 {
		db.section_level = level
	}
	db.last = node
	if level == db.section_level {
		node.items = make([dynamic]^Kanban_Node)
		append(&db.sections, node)
	} else {
		append(&db.sections[len(db.sections) - 1].items, node)
		if level < db.section_level {
			db.misplaced = node
		}
	}
	return nil
}

// Mermaid throws a TypeError when a decoration comes before any node. Here it is ignored.
decorate_node :: proc(db: ^Kanban_Db, decoration: common.Decoration) {
	node := db.last
	if node == nil {
		return
	}
	if icon, ok := decoration.icon.?; ok && icon != "" {
		node.icon = icon
	}
	if class, ok := decoration.class.?; ok && class != "" {
		node.css_classes = class
	}
}
