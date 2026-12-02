// Port of src/diagrams/quadrant/db.ts.
package diagram_quadrant

import "core:strings"
import shared "../../shared"
import common "../common"

// The upstream's `type: 'text' | 'markdown'`: `markdown` is true for the second.
Quadrant_Text :: struct {
	text:     string,
	markdown: bool,
}

// A style the upstream leaves `undefined` is a `Maybe` with no value.
Point_Style :: struct {
	radius:       Maybe(f64),
	color:        Maybe(string),
	stroke_color: Maybe(string),
	stroke_width: Maybe(string),
}

Quadrant_Point :: struct {
	using style: Point_Style,
	x:           f64,
	y:           f64,
	text:        Quadrant_Text,
	class_name:  string,
}

// The upstream's `QuadrantModel` is the `Quadrant_Db` below.

// const RE_NUMBER = /^\d+$/;
@(private = "file")
is_number :: proc(s: string) -> bool {
	if s == "" {
		return false
	}
	for i in 0 ..< len(s) {
		if !shared.is_digit(rune(s[i])) {
			return false
		}
	}
	return true
}

// const RE_HEX = /^#?([\dA-Fa-f]{6}|[\dA-Fa-f]{3})$/;
@(private = "file")
is_hex :: proc(s: string) -> bool {
	s := s
	if strings.has_prefix(s, "#") {
		s = s[1:]
	}
	if len(s) != 6 && len(s) != 3 {
		return false
	}
	for i in 0 ..< len(s) {
		if !shared.is_hex(rune(s[i])) {
			return false
		}
	}
	return true
}

// const RE_PIXELS = /^\d+px$/;
@(private = "file")
is_pixels :: proc(s: string) -> bool {
	return strings.has_suffix(s, "px") && is_number(s[:len(s) - 2])
}

@(private = "file")
invalid :: proc(style: string, value: string, kind: string) -> ^shared.Error {
	return shared.new_error(
		strings.concatenate({"value for ", style, " ", value, " is invalid, please use a valid ", kind}),
		.Semantic,
		{type = "quadrantChart"},
	)
}

// The first two parts of Mermaid's `style.trim().split(/\s*:\s*/)`, found in one pass.
@(private = "file")
key_value :: proc(style: string) -> (string, string) {
	s := shared.js_trim(style)
	colon := strings.index_byte(s, ':')
	if colon == -1 {
		return s, "undefined"
	}
	rest := shared.js_trim_start(s[colon + 1:])
	next := strings.index_byte(rest, ':')
	return shared.js_trim_end(s[:colon]), next == -1 ? rest : shared.js_trim_end(rest[:next])
}

parse_styles :: proc(styles: []string) -> (out: Point_Style, err: ^shared.Error) {
	for style in styles {
		key, value := key_value(style)
		if key == "radius" {
			if !is_number(value) {
				return {}, invalid(key, value, "number")
			}
			out.radius = shared.js_string_to_number(value)
		} else if key == "color" {
			if !is_hex(value) {
				return {}, invalid(key, value, "hex code")
			}
			out.color = value
		} else if key == "stroke-color" {
			if !is_hex(value) {
				return {}, invalid(key, value, "hex code")
			}
			out.stroke_color = value
		} else if key == "stroke-width" {
			if !is_pixels(value) {
				return {}, invalid(key, value, "number of pixels (eg. 10px)")
			}
			out.stroke_width = value
		} else {
			return {}, shared.new_error(strings.concatenate({"style named ", key, " is not supported."}), .Semantic, {type = "quadrantChart"})
		}
	}
	return
}

@(private = "file")
trimmed :: proc(label: Quadrant_Text) -> Quadrant_Text {
	return {text = shared.js_trim(label.text), markdown = label.markdown}
}

Quadrant_Db :: struct {
	title:         Maybe(string),
	acc_title:     Maybe(string),
	acc_descr:     Maybe(string),
	// Quadrants 1 to 4: top right, top left, bottom left, bottom right.
	quadrants:     [4]Maybe(Quadrant_Text),
	x_axis_left:   Maybe(Quadrant_Text),
	x_axis_right:  Maybe(Quadrant_Text),
	y_axis_bottom: Maybe(Quadrant_Text),
	y_axis_top:    Maybe(Quadrant_Text),
	points:        [dynamic]Quadrant_Point,
	// A `Map`: the keys in the order they were first set.
	classes:       map[string]Point_Style,
	class_keys:    [dynamic]string,
}

quadrant_db_make :: proc() -> ^Quadrant_Db {
	db := new(Quadrant_Db)
	db.points = make([dynamic]Quadrant_Point)
	db.classes = make(map[string]Point_Style)
	db.class_keys = make([dynamic]string)
	return db
}

set_quadrant_text :: proc(db: ^Quadrant_Db, k: int, label: Quadrant_Text) {
	db.quadrants[k] = trimmed(label)
}

set_x_axis_left_text :: proc(db: ^Quadrant_Db, label: Quadrant_Text) {
	db.x_axis_left = trimmed(label)
}

set_x_axis_right_text :: proc(db: ^Quadrant_Db, label: Quadrant_Text) {
	db.x_axis_right = trimmed(label)
}

set_y_axis_bottom_text :: proc(db: ^Quadrant_Db, label: Quadrant_Text) {
	db.y_axis_bottom = trimmed(label)
}

set_y_axis_top_text :: proc(db: ^Quadrant_Db, label: Quadrant_Text) {
	db.y_axis_top = trimmed(label)
}

add_point :: proc(db: ^Quadrant_Db, label: Quadrant_Text, class_name: string, x: string, y: string, styles: []string) -> ^shared.Error {
	x_value := shared.js_string_to_number(x)
	y_value := shared.js_string_to_number(y)
	style := parse_styles(styles) or_return
	append(&db.points, Quadrant_Point{style = style, x = x_value, y = y_value, text = trimmed(label), class_name = class_name})
	return nil
}

add_class :: proc(db: ^Quadrant_Db, class_name: string, styles: []string) -> ^shared.Error {
	style := parse_styles(styles) or_return
	if class_name not_in db.classes {
		append(&db.class_keys, class_name)
	}
	db.classes[class_name] = style
	return nil
}

set_diagram_title :: proc(db: ^Quadrant_Db, text: string) {
	db.title = text
}

set_acc_title :: proc(db: ^Quadrant_Db, text: string) {
	db.acc_title = shared.js_trim_start(text)
}

set_acc_description :: proc(db: ^Quadrant_Db, text: string) {
	db.acc_descr = common.collapse_indents(text)
}
