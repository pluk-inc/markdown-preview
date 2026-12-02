// Port of src/diagrams/info/model.ts.
package diagram_info

import "core:strings"
import shared "../../shared"
import common "../common"

Info_Model :: struct {
	title:     Maybe(string),
	acc_title: Maybe(string),
	acc_descr: Maybe(string),
}

build_info :: proc(ast: ^Info_Ast, title: Maybe(string)) -> ^Info_Model {
	model := new(Info_Model)
	model.title = title
	if t, ok := ast.title.?; ok && t != "" {
		model.title = t
	}
	// .replace(/^\s+/g, '')
	if t, ok := ast.acc_title.?; ok && t != "" {
		model.acc_title = shared.js_trim_start(t)
	}
	if d, ok := ast.acc_descr.?; ok && d != "" {
		model.acc_descr = common.collapse_indents(d)
	}
	return model
}
