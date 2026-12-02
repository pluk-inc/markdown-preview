// Port of src/diagrams/treeview/model.ts.
package diagram_treeview

import "core:strings"
import shared "../../shared"
import common "../common"

Node_Type :: enum u8 {
	File,
	Directory,
}

Tree_Node :: struct {
	id:          int,
	level:       int,
	name:        string,
	node_type:   Node_Type,
	// An icon name as written (`pack:name`, `file`, `folder`), or `none` to hide the icon.
	icon:        Maybe(string),
	css_class:   Maybe(string),
	description: Maybe(string),
	children:    [dynamic]^Tree_Node,
}

Tree_View_Model :: struct {
	title:     Maybe(string),
	acc_title: Maybe(string),
	acc_descr: Maybe(string),
	// A directory named `/` at level -1 that holds the top-level entries.
	root:      ^Tree_Node,
	count:     int,
}

// Mermaid's treeView database: nodes arrive in source order with their indentation.
Tree_View_Db :: struct {
	count: int,
	root:  ^Tree_Node,
	stack: [dynamic]^Tree_Node,
}

tree_view_db_make :: proc() -> Tree_View_Db {
	root := new(Tree_Node)
	root^ = {id = 0, level = -1, name = "/", node_type = .Directory}
	db := Tree_View_Db {
		count = 1,
		root  = root,
	}
	append(&db.stack, root)
	return db
}

add_node :: proc(
	db: ^Tree_View_Db,
	level: int,
	name: string,
	node_type: Node_Type,
	css_class: Maybe(string) = nil,
	icon: Maybe(string) = nil,
	description: Maybe(string) = nil,
) {
	for level <= db.stack[len(db.stack) - 1].level {
		pop(&db.stack)
	}
	node := new(Tree_Node)
	node^ = {id = db.count, level = level, name = name, node_type = node_type, icon = icon, css_class = css_class, description = description}
	db.count += 1
	append(&db.stack[len(db.stack) - 1].children, node)
	append(&db.stack, node)
}

// `text || undefined`.
@(private = "file")
present :: proc(text: Maybe(string)) -> Maybe(string) {
	if t, ok := text.?; ok && t != "" {
		return t
	}
	return nil
}

populate :: proc(ast: ^Tree_View_Ast, db: ^Tree_View_Db) {
	for node in ast.nodes {
		level := node.indent.? or_else 0
		name := node.name
		is_directory := strings.has_suffix(name, "/")
		if is_directory {
			name = name[:len(name) - 1]
		}
		icon: Maybe(string)
		if raw, ok := node.icon_annotation.?; ok {
			icon = raw != "" ? raw : "none"
		}
		add_node(
			db,
			level,
			name,
			is_directory ? .Directory : .File,
			present(node.class_annotation),
			icon,
			present(node.desc_annotation),
		)
	}
}

// Reads the source to a syntax tree, accepting box-drawing input. Errors name lines of the original text.
read_tree_view :: proc(source: string) -> (result: ^Tree_View_Ast, err: ^shared.Error) {
	pre := preprocess_box_drawing(source) or_return
	text := pre.text
	ast, error := parse_tree_view(text)
	if error == nil {
		return ast, nil
	}
	// The parser already located errors in unchanged text.
	if text == source {
		return nil, error
	}
	if error.line < 1 || error.line > len(pre.line_map) {
		return nil, error
	}
	line := pre.line_map[error.line - 1]
	at := 0
	if error.column > 0 {
		at = error.column - 1
		if column, ok := pre.columns[error.line]; ok {
			at = before_tabs(column.line, column.pos + max(at - column.indent, 0))
		}
	}
	written := shared.locate(source, line_start(source, line) + at)
	head := strings.index_byte(error.message, '\n')
	if head == -1 {
		head = len(error.message)
	}
	rest := error.message[head:]
	if error.snippet != "" {
		rest, _ = strings.replace(rest, error.snippet, written.snippet, 1)
	}
	message := strings.concatenate({remap_error_lines(error.message[:head], error.line, written.line), rest})
	return nil, shared.new_error(
		message,
		error.code,
		{
			type = error.type,
			line = written.line,
			column = error.column > 0 ? written.column : 0,
			snippet = error.snippet != "" ? written.snippet : "",
		},
	)
}

build_tree_view :: proc(ast: ^Tree_View_Ast, title: Maybe(string)) -> ^Tree_View_Model {
	db := tree_view_db_make()
	populate(ast, &db)
	model := new(Tree_View_Model)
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
	model.root = db.root
	model.count = db.count
	return model
}
