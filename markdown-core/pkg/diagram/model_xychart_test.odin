// The model of each input of diagrams/xychart/testdata/model.json, compared with the one the
// upstream parses, or the error: the axes, the ranges and the series. diagrams/xychart/testdata/
// make_model.mjs writes the file, and says how to run it. No upstream file.
package diagram

import "core:strings"
import "core:testing"
import xychart "diagrams/xychart"
import shared "shared"

@(private = "file")
XYCHART_MODEL_JSON :: #load("diagrams/xychart/testdata/model.json", string)

@(private = "file")
string_list :: proc(b: ^strings.Builder, list: []string) {
	strings.write_byte(b, '[')
	for s, i in list {
		if i > 0 {
			strings.write_byte(b, ',')
		}
		strings.write_string(b, shared.json_quote(s))
	}
	strings.write_byte(b, ']')
}

@(private = "file")
axis :: proc(b: ^strings.Builder, name: string, a: xychart.Axis) {
	key(b, name)
	strings.write_byte(b, '{')
	maybe_string(b, "type", a.type == .Band ? "band" : "linear", true)
	maybe_string(b, "title", a.title)
	if a.type == .Band {
		key(b, "categories")
		string_list(b, a.categories)
	} else {
		maybe_number(b, "min", a.min)
		maybe_number(b, "max", a.max)
	}
	strings.write_byte(b, '}')
}

// The `dumpModel` of the generator.
@(private = "file")
dump_xychart_model :: proc(db: ^xychart.Xy_Chart_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", db.title, true)
	maybe_string(&b, "accTitle", db.acc_title)
	maybe_string(&b, "accDescr", db.acc_descr)
	maybe_string(&b, "orientation", db.orientation)
	axis(&b, "xAxis", db.x_axis)
	axis(&b, "yAxis", db.y_axis)
	boolean(&b, "hasSetXAxis", db.has_set_x_axis)
	boolean(&b, "hasSetYAxis", db.has_set_y_axis)
	key(&b, "plots")
	strings.write_byte(&b, '[')
	for p, i in db.plots {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "type", p.type == .Bar ? "bar" : "line", true)
		maybe_string(&b, "title", p.title)
		key(&b, "data")
		strings.write_byte(&b, '[')
		for d, k in p.data {
			if k > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_byte(&b, '[')
			strings.write_string(&b, shared.json_quote(d.place))
			strings.write_byte(&b, ',')
			if v, ok := d.value.?; ok {
				strings.write_string(&b, shared.dump_value(v))
			} else {
				strings.write_string(&b, "undefined")
			}
			strings.write_byte(&b, ']')
		}
		for place in p.rest {
			strings.write_string(&b, len(p.data) > 0 ? "," : "")
			strings.write_string(&b, "[")
			strings.write_string(&b, shared.json_quote(place))
			strings.write_string(&b, ",undefined]")
		}
		strings.write_byte(&b, ']')
		key(&b, "pointLabels")
		if labels, ok := p.point_labels.?; ok {
			string_list(&b, labels)
		} else {
			strings.write_string(&b, "undefined")
		}
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of an xy chart, or the error, as its generator's `dump` writes it.
@(private = "file")
dump_xychart :: proc(source: string, _: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_xychart_model((^xychart.Xy_Chart_Db)(parsed.model))
}

@(test)
xychart_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, XYCHART_MODEL_JSON, dump_xychart)
}
