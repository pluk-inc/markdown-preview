// Port of src/diagrams/xychart/db.ts.
package diagram_xychart

import "core:math"
import shared "../../shared"
import common "../common"

// The upstream's `type: 'text' | 'markdown'`: `markdown` is true for the second. The parser
// gives only text.
Xy_Text :: struct {
	text:     string,
	markdown: bool,
}

Data_Point :: struct {
	value: f64,
	label: string,
}

Axis_Type :: enum u8 {
	Band,
	Linear,
}

// The upstream's `BandAxis | LinearAxis`: `categories` is for a band, `min` and `max` for a
// linear axis.
Axis :: struct {
	type:       Axis_Type,
	title:      string,
	categories: []string,
	min:        f64,
	max:        f64,
}

// Each value with its place on the x axis: a category, or a number written as text.
// On a band axis the records end with the last value: a category after it has no record, where
// the upstream has one with `undefined`.
Plot_Datum :: struct {
	place: string,
	value: Maybe(f64),
}

Plot_Data :: []Plot_Datum

Plot_Type :: enum u8 {
	Line,
	Bar,
}

Plot :: struct {
	type:         Plot_Type,
	title:        string,
	data:         Plot_Data,
	// The categories after the last value of `data`, each of which is a record with `undefined`
	// in the upstream's data. A slice of the axis: it takes no memory of its own.
	rest:         []string,
	point_labels: Maybe([]string),
}

// The upstream's `XyChartModel` is the `Xy_Chart_Db` below. `orientation` is "vertical",
// "horizontal", or nil for undefined.
Xy_Chart_Db :: struct {
	title:          Maybe(string),
	acc_title:      Maybe(string),
	acc_descr:      Maybe(string),
	orientation:    Maybe(string),
	x_axis:         Axis,
	y_axis:         Axis,
	has_set_x_axis: bool,
	// False while the y range comes from the data and not from a `y-axis` statement.
	has_set_y_axis: bool,
	plots:          [dynamic]Plot,
}

xy_chart_db_make :: proc() -> ^Xy_Chart_Db {
	db := new(Xy_Chart_Db)
	db.x_axis = {type = .Band, title = "", categories = {}}
	db.y_axis = {type = .Linear, title = "", min = math.INF_F64, max = math.NEG_INF_F64}
	db.plots = make([dynamic]Plot)
	return db
}

set_orientation :: proc(db: ^Xy_Chart_Db, orientation: string) {
	db.orientation = orientation == "horizontal" ? "horizontal" : "vertical"
}

set_x_axis_title :: proc(db: ^Xy_Chart_Db, title: Xy_Text) {
	db.x_axis.title = shared.js_trim(title.text)
}

set_x_axis_range_data :: proc(db: ^Xy_Chart_Db, min: f64, max: f64) {
	db.x_axis = {type = .Linear, title = db.x_axis.title, min = min, max = max}
	db.has_set_x_axis = true
}

set_x_axis_band :: proc(db: ^Xy_Chart_Db, categories: []Xy_Text) {
	trimmed := make([]string, len(categories))
	for c, i in categories {
		trimmed[i] = shared.js_trim(c.text)
	}
	db.x_axis = {type = .Band, title = db.x_axis.title, categories = trimmed}
	db.has_set_x_axis = true
}

set_y_axis_title :: proc(db: ^Xy_Chart_Db, title: Xy_Text) {
	db.y_axis.title = shared.js_trim(title.text)
}

set_y_axis_range_data :: proc(db: ^Xy_Chart_Db, min: f64, max: f64) {
	db.y_axis = {type = .Linear, title = db.y_axis.title, min = min, max = max}
	db.has_set_y_axis = true
}

@(private = "file")
plot_data :: proc(db: ^Xy_Chart_Db, values: []f64) -> Plot_Data {
	values := values
	if len(values) == 0 {
		return {}
	}
	// The first series fixes the x range when no x-axis statement did.
	if !db.has_set_x_axis {
		set_x_axis_range_data(db, 1, f64(len(values)))
	}
	x := db.x_axis
	if x.type == .Band && len(values) > len(x.categories) {
		values = values[:len(x.categories)]
	}
	if !db.has_set_y_axis {
		min, max := db.y_axis.min, db.y_axis.max
		for value in values {
			if value < min {
				min = value
			}
			if value > max {
				max = value
			}
		}
		db.y_axis = {type = .Linear, title = db.y_axis.title, min = min, max = max}
	}
	if x.type == .Band {
		// The upstream has a record for each category, with `undefined` after the last value. The
		// port keeps the records that have a value: many series of few values on an axis of many
		// categories would take memory for the product of the two.
		out := make([]Plot_Datum, len(values))
		for value, i in values {
			out[i] = {place = x.categories[i], value = value}
		}
		return out
	}
	if len(values) == 1 {
		out := make([]Plot_Datum, 1)
		out[0] = {place = shared.js_number(x.min), value = values[0]}
		return out
	}
	step := (x.max - x.min) / f64(len(values) - 1)
	out := make([]Plot_Datum, len(values))
	for value, i in values {
		out[i] = {place = shared.js_number(x.min + f64(i) * step), value = value}
	}
	return out
}

@(private = "file")
add_plot :: proc(db: ^Xy_Chart_Db, type: Plot_Type, title: Xy_Text, data: []Data_Point) {
	values := make([]f64, len(data))
	for d, i in data {
		values[i] = d.value
	}
	plot := Plot {
		type  = type,
		title = shared.js_trim(title.text),
		data  = plot_data(db, values),
	}
	if db.x_axis.type == .Band && len(plot.data) > 0 {
		plot.rest = db.x_axis.categories[len(plot.data):]
	}
	// Mermaid accepts labels on the points of a bar series and ignores them.
	if type == .Line {
		labelled := false
		for d in data {
			if shared.js_trim(d.label) != "" {
				labelled = true
				break
			}
		}
		if labelled {
			labels := make([]string, len(data))
			for d, i in data {
				labels[i] = shared.js_trim(d.label)
			}
			plot.point_labels = labels
		}
	}
	append(&db.plots, plot)
}

set_line_data :: proc(db: ^Xy_Chart_Db, title: Xy_Text, data: []Data_Point) {
	add_plot(db, .Line, title, data)
}

set_bar_data :: proc(db: ^Xy_Chart_Db, title: Xy_Text, data: []Data_Point) {
	add_plot(db, .Bar, title, data)
}

set_diagram_title :: proc(db: ^Xy_Chart_Db, text: string) {
	db.title = text
}

set_acc_title :: proc(db: ^Xy_Chart_Db, text: string) {
	db.acc_title = shared.js_trim_start(text)
}

set_acc_description :: proc(db: ^Xy_Chart_Db, text: string) {
	db.acc_descr = common.collapse_indents(text)
}
