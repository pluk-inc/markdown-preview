// Port of src/diagrams/pie/model.ts.
package diagram_pie

import "core:strings"
import shared "../../shared"
import common "../common"

// The upstream's `sections` is a `Map`: `labels` keeps its keys in the order they were added.
Pie_Model :: struct {
	title:     Maybe(string),
	acc_title: Maybe(string),
	acc_descr: Maybe(string),
	show_data: bool,
	labels:    [dynamic]string,
	sections:  map[string]f64,
}

build_pie :: proc(ast: Pie_Ast, title: Maybe(string)) -> (^Pie_Model, ^shared.Error) {
	model := new(Pie_Model)
	model.sections = make(map[string]f64)
	for section in ast.sections {
		label, value := section.label, section.value
		if value < 0 {
			return nil, shared.new_error(
				strings.concatenate(
					{
						`"`,
						label,
						`" has invalid value: `,
						shared.js_number(value),
						". Negative values are not allowed in pie charts. All slice values must be >= 0.",
					},
				),
				.Semantic,
				{type = "pie"},
			)
		}
		if label not_in model.sections {
			append(&model.labels, label)
			model.sections[label] = value
		}
	}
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
	model.show_data = ast.show_data
	return model, nil
}

