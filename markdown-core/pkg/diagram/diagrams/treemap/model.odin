// Port of src/diagrams/treemap/model.ts.
package diagram_treemap

import "core:strings"
import shared "../../shared"
import common "../common"

Treemap_Node :: struct {
	name:                string,
	// Sections have a list, which may be empty. Leaves have none: `section` is false.
	section:             bool,
	children:            [dynamic]^Treemap_Node,
	value:               Maybe(f64),
	class_selector:      Maybe(string),
	// nil for none.
	css_compiled_styles: []string,
}

Treemap_Item :: struct {
	level:               int,
	name:                string,
	leaf:                bool,
	value:               Maybe(f64),
	class_selector:      Maybe(string),
	css_compiled_styles: []string,
}

Treemap_Model :: struct {
	title:       Maybe(string),
	acc_title:   Maybe(string),
	acc_descr:   Maybe(string),
	roots:       []^Treemap_Node,
	// A `Map`: the names in the order they were added, and the styles of each.
	class_names: []string,
	classes:     map[string]^[dynamic]string,
}

// A row belongs to the nearest section above it that is indented less.
build_hierarchy :: proc(items: []Treemap_Item) -> []^Treemap_Node {
	roots := make([dynamic]^Treemap_Node)
	Entry :: struct {
		node:  ^Treemap_Node,
		level: int,
	}
	stack := make([dynamic]Entry)
	for item in items {
		leaf := item.leaf
		node := new(Treemap_Node)
		node.name = item.name
		node.section = !leaf
		node.class_selector = item.class_selector
		if item.css_compiled_styles != nil {
			node.css_compiled_styles = item.css_compiled_styles
		}
		if v, ok := item.value.?; leaf && ok {
			node.value = v
		}

		for len(stack) > 0 && stack[len(stack) - 1].level >= item.level {
			pop(&stack)
		}
		if len(stack) == 0 {
			append(&roots, node)
		} else {
			append(&stack[len(stack) - 1].node.children, node)
		}
		if !leaf {
			append(&stack, Entry{node, item.level})
		}
	}
	return roots[:]
}

build_treemap :: proc(ast: ^Treemap_Ast, title: Maybe(string)) -> ^Treemap_Model {
	classes := make(map[string]^[dynamic]string)
	class_names := make([dynamic]string)
	for row in ast.treemap_rows {
		def, ok := row.(Class_Def_Ast)
		if !ok {
			continue
		}
		styles, found := classes[def.class_name]
		if !found {
			styles = new([dynamic]string)
			classes[def.class_name] = styles
			append(&class_names, def.class_name)
		}
		// An escaped comma stays in the value; the others separate declarations.
		text, _ := strings.replace_all(def.style_text.? or_else "", `\,`, "§§§")
		text, _ = strings.replace_all(text, ",", ";")
		text, _ = strings.replace_all(text, "§§§", ",")
		for style in strings.split(text, ";") {
			append(styles, style)
		}
	}

	items := make([dynamic]Treemap_Item)
	for row in ast.treemap_rows {
		tree_row, ok := row.(Treemap_Row_Ast)
		if !ok {
			continue
		}
		item: Treemap_Item
		item.level = tree_row.indent.? or_else 0
		switch v in tree_row.item {
		case Leaf_Ast:
			item.name = v.name
			item.leaf = true
			item.value = v.value
			item.class_selector = v.class_selector
		case Section_Ast:
			item.name = v.name
			item.class_selector = v.class_selector
		}
		if selector, has := item.class_selector.?; has && selector != "" {
			if styles, found := classes[selector]; found && len(styles) > 0 {
				item.css_compiled_styles = styles[:]
			}
		}
		append(&items, item)
	}

	model := new(Treemap_Model)
	model.title = title
	if t, ok := ast.title.?; ok && t != "" {
		model.title = t
	}
	if t, ok := ast.acc_title.?; ok && t != "" {
		model.acc_title = shared.js_trim_start(t)
	}
	if d, ok := ast.acc_descr.?; ok && d != "" {
		model.acc_descr = common.collapse_indents(d)
	}
	model.roots = build_hierarchy(items[:])
	model.class_names = class_names[:]
	model.classes = classes
	return model
}
