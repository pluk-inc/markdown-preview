// Port of src/diagrams/block/db.ts.
package diagram_block

import "core:strings"
import shared "../../shared"

// The upstream's `BlockDbOptions` has a `warn` callback, which `index.ts` never passes: the port
// leaves it out, and the warning of `set_hierarchy` with it.

@(private = "file")
MAX_SPACES :: 100000

// The upstream's `undefined` is a `Maybe` with no value.
type_str_2_type :: proc(type_str: Maybe(string)) -> string {
	s, ok := type_str.?
	if !ok {
		return "na"
	}
	switch s {
	case "[]":
		return "square"
	case "()":
		return "round"
	case "(())":
		return "circle"
	case ">]":
		return "rect_left_inv_arrow"
	case "{}":
		return "diamond"
	case "{{}}":
		return "hexagon"
	case "([])":
		return "stadium"
	case "[[]]":
		return "subroutine"
	case "[()]":
		return "cylinder"
	case "((()))":
		return "doublecircle"
	case "[//]":
		return "lean_right"
	case `[\\]`:
		return "lean_left"
	case `[/\]`:
		return "trapezoid"
	case `[\/]`:
		return "inv_trapezoid"
	case "<[]>":
		return "block_arrow"
	case:
		return "na"
	}
}

// A link is ASCII, and blanks around it are trimmed: its first and last characters are bytes.
edge_str_to_edge_data :: proc(type_str: string) -> string {
	t := shared.js_trim(type_str)
	if len(t) == 0 {
		return ""
	}
	switch t[len(t) - 1] {
	case 'x':
		return "arrow_cross"
	case 'o':
		return "arrow_circle"
	case '>':
		return "arrow_point"
	case:
		return ""
	}
}

edge_str_to_edge_start_data :: proc(type_str: string) -> string {
	t := shared.js_trim(type_str)
	if len(t) == 0 {
		return "arrow_open"
	}
	switch t[0] {
	case 'x':
		return "arrow_cross"
	case 'o':
		return "arrow_circle"
	case '<':
		return "arrow_point"
	case:
		return "arrow_open"
	}
}

edge_str_to_thickness :: proc(type_str: string) -> string {
	return strings.contains(type_str, "==") ? "thick" : "normal"
}

edge_str_to_pattern :: proc(type_str: string) -> string {
	return strings.contains(type_str, ".-") ? "dotted" : "solid"
}

@(private = "file")
Frame :: struct {
	list:     [dynamic]^Block,
	at:       int,
	parent:   ^Block,
	children: [dynamic]^Block,
	columns:  f64,
}

@(private = "file")
frame :: proc(statements: []Statement, parent: ^Block) -> Frame {
	// `statements.flat()`
	list := make([dynamic]^Block)
	for s in statements {
		switch v in s {
		case ^Block:
			append(&list, v)
		case [dynamic]^Block:
			for b in v {
				append(&list, b)
			}
		}
	}
	columns: f64 = -1
	for block in list {
		if block.type == "column-setting" {
			columns = block.columns.? or_else -1
			break
		}
	}
	return {list = list, parent = parent, children = make([dynamic]^Block), columns = columns}
}

// The upstream's `Map`s keep their keys in a list beside them, in the order they were added.
Block_Db :: struct {
	title:      Maybe(string),
	root:       ^Block,
	blocks:     [dynamic]^Block,
	edges:      [dynamic]^Block,
	classes:    map[string]^Block_Class_Def,
	class_keys: [dynamic]string,
	// Mermaid keeps the root in here too, which makes a block called `root` vanish. Here it stays out.
	by_id:      map[string]^Block,
	by_id_keys: [dynamic]string,
	// Ids that a class or style statement named before any block had them.
	pending:    map[string]bool,
	edge_count: map[string]int,
	ids:        int,
	colors:     int,
	spaces:     f64,
}

block_db_make :: proc() -> ^Block_Db {
	db := new(Block_Db)
	db.root = new(Block)
	db.root^ = {id = "root", type = "composite", columns = -1}
	db.blocks = make([dynamic]^Block)
	db.edges = make([dynamic]^Block)
	db.classes = make(map[string]^Block_Class_Def)
	db.class_keys = make([dynamic]string)
	db.by_id = make(map[string]^Block)
	db.by_id_keys = make([dynamic]string)
	db.pending = make(map[string]bool)
	db.edge_count = make(map[string]int)
	return db
}

@(private = "file")
set_by_id :: proc(db: ^Block_Db, id: string, block: ^Block) {
	if id not_in db.by_id {
		append(&db.by_id_keys, id)
	}
	db.by_id[id] = block
}

// Mermaid's ids are random. These are counted, so the same text always gives the same output.
generate_id :: proc(db: ^Block_Db) -> string {
	db.ids += 1
	return strings.concatenate({"id-", shared.js_int(db.ids)})
}

add_style_class :: proc(db: ^Block_Db, id: string, style_attributes := "") {
	found, ok := db.classes[id]
	if !ok {
		found = new(Block_Class_Def)
		found^ = {id = id, styles = make([dynamic]string), text_styles = make([dynamic]string)}
		db.classes[id] = found
		append(&db.class_keys, id)
	}
	for attribute in strings.split(style_attributes, ",") {
		semi := strings.index_byte(attribute, ';')
		fixed := shared.js_trim(semi == -1 ? attribute : strings.concatenate({attribute[:semi], attribute[semi + 1:]}))
		if strings.contains(attribute, "color") {
			bg, _ := strings.replace(fixed, "fill", "bgFill", 1)
			text, _ := strings.replace(bg, "color", "fill", 1)
			append(&found.text_styles, text)
		}
		append(&found.styles, fixed)
	}
}

add_style_2_node :: proc(db: ^Block_Db, id: string, styles := "") {
	named(db, id).styles = strings.split(styles, ",")
}

// Mermaid looks each id up before trimming it, so `class a, b hot` misses b. Here it is trimmed first.
set_css_class :: proc(db: ^Block_Db, item_ids: string, css_class_name: string) {
	for id in strings.split(item_ids, ",") {
		block := named(db, shared.js_trim(id))
		if block.classes == nil {
			block.classes = make([dynamic]string)
		}
		append(&block.classes, css_class_name)
	}
}

// Mermaid throws on a style for an unknown id, and a class for one makes the block of that id
// disappear when it is declared later. Here both wait for the block.
@(private = "file")
named :: proc(db: ^Block_Db, id: string) -> ^Block {
	block, ok := db.by_id[id]
	if !ok {
		block = new(Block)
		block^ = {id = id, type = "na"}
		set_by_id(db, id, block)
		db.pending[id] = true
	}
	return block
}

set_hierarchy :: proc(db: ^Block_Db, statements: [dynamic]Statement) -> ^shared.Error {
	stack := make([dynamic]Frame)
	append(&stack, frame(statements[:], db.root))
	for len(stack) > 0 {
		f := &stack[len(stack) - 1]
		if f.at == len(f.list) {
			f.parent.children = f.children
			pop(&stack)
			continue
		}
		block := f.list[f.at]
		f.at += 1
		// The upstream warns here, through the `warn` callback that it is never given, of a
		// block wider than the columns of its container.
		switch block.type {
		case "classDef":
			add_style_class(db, block.id.? or_else "", block.css.? or_else "")
			continue
		case "applyClass":
			set_css_class(db, block.id.? or_else "", block.style_class.? or_else "")
			continue
		case "applyStyles":
			if s, ok := block.styles_str.?; ok && s != "" {
				add_style_2_node(db, block.id.? or_else "", s)
			}
			continue
		case "column-setting":
			f.parent.columns = block.columns.? or_else -1
			continue
		case "edge":
			id := block.id.? or_else ""
			count := (db.edge_count[id] or_else 0) + 1
			db.edge_count[id] = count
			block.id = strings.concatenate({shared.js_int(count), "-", id})
			append(&db.edges, block)
			continue
		}

		// A composite whose header was a link statement has no id of its own.
		if block.id == nil {
			block.id = generate_id(db)
		}
		id := block.id.? or_else ""
		if label, ok := block.label.?; !ok || label == "" {
			block.label = block.type == "composite" ? "" : id
		}
		known, has_known := db.by_id[id]
		fresh := !has_known
		if !fresh && id in db.pending {
			delete_key(&db.pending, id)
			fresh = true
		}
		if !fresh {
			if block.type != "na" {
				known.type = block.type
			}
			if (block.label.? or_else "") != id {
				known.label = block.label
			}
		} else {
			if has_known {
				block.classes = known.classes
				block.styles = known.styles
			}
			if block.type == "composite" {
				block.color_index = db.colors
				db.colors += 1
			}
			set_by_id(db, id, block)
		}

		inner := block.inner
		block.inner = nil
		block.children = nil
		if block.type == "space" {
			width := block.width.? or_else 1
			if !(width <= MAX_SPACES - db.spaces) {
				return shared.new_error(
					strings.concatenate({"A block diagram can hold at most ", shared.js_int(MAX_SPACES), " space blocks."}),
					.Limit,
					{type = "block"},
				)
			}
			db.spaces += max(width, 0)
			for j := 0; f64(j) < width; j += 1 {
				copy := new(Block)
				copy^ = block^
				copy.id = strings.concatenate({id, "-", shared.js_int(j)})
				copy.children = nil
				set_by_id(db, copy.id.? or_else "", copy)
				append(&f.children, copy)
			}
		} else if fresh {
			append(&f.children, block)
		}
		if len(inner) > 0 {
			// `f` may move when the stack grows.
			append(&stack, frame(inner[:], block))
		}
	}
	db.blocks = db.root.children
	return nil
}
