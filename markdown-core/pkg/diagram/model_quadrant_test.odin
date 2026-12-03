// The model of each input of diagrams/quadrant/testdata/model.json, compared with the one the
// upstream parses, or the error: the quadrants, the axis labels, the points and the classes.
// diagrams/quadrant/testdata/make_model.mjs writes the file, and says how to run it. No upstream
// file.
package diagram

import "core:strings"
import "core:testing"
import quadrant "diagrams/quadrant"
import shared "shared"

@(private = "file")
QUADRANT_MODEL_JSON :: #load("diagrams/quadrant/testdata/model.json", string)

@(private = "file")
text_value :: proc(b: ^strings.Builder, v: Maybe(quadrant.Quadrant_Text)) {
	t, ok := v.?
	if !ok {
		strings.write_string(b, "undefined")
		return
	}
	strings.write_byte(b, '{')
	maybe_string(b, "text", t.text, true)
	maybe_string(b, "type", t.markdown ? "markdown" : "text")
	strings.write_byte(b, '}')
}

@(private = "file")
text_field :: proc(b: ^strings.Builder, name: string, v: Maybe(quadrant.Quadrant_Text)) {
	key(b, name)
	text_value(b, v)
}

@(private = "file")
style_fields :: proc(b: ^strings.Builder, s: quadrant.Point_Style, first: bool) {
	maybe_number(b, "radius", s.radius, first)
	maybe_string(b, "color", s.color)
	maybe_string(b, "strokeColor", s.stroke_color)
	maybe_string(b, "strokeWidth", s.stroke_width)
}

// The `dumpModel` of the generator.
@(private = "file")
dump_quadrant_model :: proc(db: ^quadrant.Quadrant_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", db.title, true)
	maybe_string(&b, "accTitle", db.acc_title)
	maybe_string(&b, "accDescr", db.acc_descr)
	key(&b, "quadrants")
	strings.write_byte(&b, '[')
	for q, i in db.quadrants {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		text_value(&b, q)
	}
	strings.write_byte(&b, ']')
	text_field(&b, "xAxisLeft", db.x_axis_left)
	text_field(&b, "xAxisRight", db.x_axis_right)
	text_field(&b, "yAxisBottom", db.y_axis_bottom)
	text_field(&b, "yAxisTop", db.y_axis_top)
	key(&b, "points")
	strings.write_byte(&b, '[')
	for p, i in db.points {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_number(&b, "x", p.x, true)
		maybe_number(&b, "y", p.y)
		text_field(&b, "text", p.text)
		maybe_string(&b, "className", p.class_name)
		strings.write_byte(&b, ',')
		style_fields(&b, p.style, true)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "classes")
	strings.write_byte(&b, '[')
	for k, i in db.class_keys {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '[')
		strings.write_string(&b, shared.json_quote(k))
		strings.write_string(&b, ",{")
		style_fields(&b, db.classes[k], true)
		strings.write_string(&b, "}]")
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a quadrant chart, or the error, as its generator's `dump` writes it.
@(private = "file")
dump_quadrant :: proc(source: string, _: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_quadrant_model((^quadrant.Quadrant_Db)(parsed.model))
}

@(test)
quadrant_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, QUADRANT_MODEL_JSON, dump_quadrant)
}
