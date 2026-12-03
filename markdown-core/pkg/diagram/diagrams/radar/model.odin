// Port of src/diagrams/radar/model.ts.
package diagram_radar

import "core:strings"
import shared "../../shared"
import common "../common"

Radar_Axis :: struct {
	name:  string,
	label: string,
}

Radar_Curve :: struct {
	name:    string,
	label:   string,
	entries: []f64,
}

// `graticule` is "circle" or "polygon". A `max` with no value is the upstream's null.
Radar_Options :: struct {
	show_legend: bool,
	ticks:       f64,
	max:         Maybe(f64),
	min:         f64,
	graticule:   string,
}

Radar_Model :: struct {
	title:     Maybe(string),
	acc_title: Maybe(string),
	acc_descr: Maybe(string),
	axes:      []Radar_Axis,
	curves:    []Radar_Curve,
	options:   Radar_Options,
}

@(private = "file")
MAX_TICKS :: 32

@(private = "file")
invalid :: proc(message: string) -> ^shared.Error {
	return shared.new_error(message, .Semantic, {type = "radar"})
}

build_radar :: proc(ast: Radar_Ast, title: Maybe(string)) -> (^Radar_Model, ^shared.Error) {
	axes := make([]Radar_Axis, len(ast.axes))
	for axis, i in ast.axes {
		axes[i] = {name = axis.name, label = axis.label.? or_else axis.name}
	}

	// A curve with names has one point for each axis, so many axes and many curves in a short
	// text ask for millions of points. Past this many the diagram is refused; the upstream has
	// no such limit, and no diagram that a person writes comes near it.
	MAX_POINTS :: 1_000_000
	if len(ast.curves) * len(axes) > MAX_POINTS {
		return nil, shared.new_error("Radar diagram has too many points.", .Limit, {type = "radar"})
	}

	curves := make([]Radar_Curve, len(ast.curves))
	for curve, c in ast.curves {
		entries: []f64
		if _, detailed := curve.entries[0].axis.?; !detailed {
			entries = make([]f64, len(curve.entries))
			for entry, i in curve.entries {
				entries[i] = entry.value
			}
		} else {
			if len(axes) == 0 {
				return nil, invalid("Axes must be populated before curves for reference entries")
			}
			by_axis := make(map[string]f64)
			for entry in curve.entries {
				if name, ok := entry.axis.?; ok && name not_in by_axis {
					by_axis[name] = entry.value
				}
			}
			entries = make([]f64, len(axes))
			for axis, i in axes {
				value, ok := by_axis[axis.name]
				if !ok {
					return nil, invalid(strings.concatenate({"Missing entry for axis ", axis.label}))
				}
				entries[i] = value
			}
		}
		curves[c] = {name = curve.name, label = curve.label.? or_else curve.name, entries = entries}
	}

	options := Radar_Options{show_legend = true, ticks = 5, max = nil, min = 0, graticule = "circle"}
	for option in ast.options {
		switch option.name {
		case "showLegend":
			options.show_legend = option.value.(bool)
		case "graticule":
			options.graticule = option.value.(string)
		case "ticks":
			options.ticks = option.value.(f64)
		case "max":
			options.max = option.value.(f64)
		case "min":
			options.min = option.value.(f64)
		}
	}
	if options.ticks > MAX_TICKS {
		options.ticks = MAX_TICKS
	}

	model := new(Radar_Model)
	model^ = {
		axes    = axes,
		curves  = curves,
		options = options,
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
	return model, nil
}

