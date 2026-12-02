// Port of src/diagrams/c4/db.ts.
package diagram_c4

import shared "../../shared"
import common "../common"

// const ELEMENT_FIELDS = new Set(['label', 'type', 'descr', 'techn', 'sprite', 'tags', 'link', 'bgColor',
//   'fontColor', 'borderColor', 'shadowing', 'shape', 'legendText', 'legendSprite']);
// const REL_FIELDS = new Set(['label', 'descr', 'techn', 'sprite', 'tags', 'link', 'textColor', 'lineColor']);
// The port reaches a field by its name through `field_of`, and `label` (a string, not an
// optional one) apart.

// `C4Element | C4Rel`.
Target :: union {
	^C4_Element,
	^C4_Rel,
}

// The optional field of a target that a name of the sets above names, or nil.
@(private = "file")
field_of :: proc(target: Target, name: string) -> ^Maybe(string) {
	switch t in target {
	case ^C4_Element:
		switch name {
		case "type":
			return &t.type
		case "descr":
			return &t.descr
		case "techn":
			return &t.techn
		case "sprite":
			return &t.sprite
		case "tags":
			return &t.tags
		case "link":
			return &t.link
		case "bgColor":
			return &t.bg_color
		case "fontColor":
			return &t.font_color
		case "borderColor":
			return &t.border_color
		case "shadowing":
			return &t.shadowing
		case "shape":
			return &t.shape
		case "legendText":
			return &t.legend_text
		case "legendSprite":
			return &t.legend_sprite
		}
	case ^C4_Rel:
		switch name {
		case "descr":
			return &t.descr
		case "techn":
			return &t.techn
		case "sprite":
			return &t.sprite
		case "tags":
			return &t.tags
		case "link":
			return &t.link
		case "textColor":
			return &t.text_color
		case "lineColor":
			return &t.line_color
		}
	}
	return nil
}

@(private = "file")
set_label :: proc(target: Target, value: string) {
	switch t in target {
	case ^C4_Element:
		t.label = value
	case ^C4_Rel:
		t.label = value
	}
}

@(private = "file")
set_label_attr :: proc(target: Target, value: Maybe(C4_Named)) {
	switch t in target {
	case ^C4_Element:
		t.label_attr = value
	case ^C4_Rel:
		t.label_attr = value
	}
}

// `(target.extra ??= new Map()).set(key, value)`.
@(private = "file")
set_extra :: proc(target: Target, key, value: string) {
	extra: ^^C4_Extra
	switch t in target {
	case ^C4_Element:
		extra = &t.extra
	case ^C4_Rel:
		extra = &t.extra
	}
	if extra^ == nil {
		extra^ = shared.ordered_make(string, string)
	}
	shared.ordered_set(extra^, key, value)
}

// Mermaid assigns a named argument to whatever property it names, structural ones included.
// Here it reaches only the fields above; any other name is kept aside in `extra`.
@(private = "file")
named :: proc(target: Target, attr: C4_Named) {
	key, value := attr.key, attr.value
	if rel, is_rel := target.(^C4_Rel); is_rel && (key == "offsetX" || key == "offsetY") {
		if key == "offsetX" {
			rel.offset_x = shared.js_parse_int(value)
		} else {
			rel.offset_y = shared.js_parse_int(value)
		}
	} else if key == "label" {
		set_label(target, value)
	} else if field := field_of(target, key); field != nil {
		field^ = value
	} else {
		set_extra(target, key, value)
	}
}

// A positional argument fills the field of its slot. A named one fills the field it names, whichever slot it is in.
@(private = "file")
put :: proc(target: Target, field: string, attr: C4_Attr) {
	switch a in attr {
	case string:
		field_of(target, field)^ = a
	case C4_Named:
		named(target, a)
	}
}

@(private = "file")
text :: proc(target: Target, field: string, attr: C4_Attr) {
	if attr == nil {
		f := field_of(target, field)
		if f^ == nil {
			f^ = ""
		}
	} else {
		put(target, field, attr)
	}
}

@(private = "file")
label :: proc(target: Target, attr: C4_Attr) {
	set_label_attr(target, nil)
	switch a in attr {
	case C4_Named:
		set_label(target, "")
		set_label_attr(target, a)
		named(target, a)
	case string:
		set_label(target, a)
	case:
		set_label(target, "")
	}
}

// `attrs[i]`: nil past the end.
@(private = "file")
arg :: proc(attrs: []C4_Attr, i: int) -> C4_Attr {
	return i < len(attrs) ? attrs[i] : nil
}

C4_Db :: struct {
	c4_type:        Maybe(string),
	title:          Maybe(string),
	acc_title:      Maybe(string),
	acc_descr:      Maybe(string),
	shapes:         [dynamic]^C4_Shape,
	// The first boundary is the unnamed one that holds everything at the top level.
	boundaries:     [dynamic]^C4_Boundary,
	rels:           [dynamic]^C4_Rel,
	shape_in_row:   f64,
	boundary_in_row: f64,
	shape_index:    map[string]^C4_Shape,
	// The top-level boundary is not listed, so a boundary a diagram names `global` is its own box.
	// In Mermaid it replaces the top level and nothing is drawn.
	boundary_index: map[string]^C4_Boundary,
	rel_index:      map[string]map[string]^C4_Rel,
	current:        ^C4_Boundary,
	stack:          [dynamic]^C4_Boundary,
}

c4_db_make :: proc() -> ^C4_Db {
	db := new(C4_Db)
	global := new(C4_Boundary)
	global^ = {
		alias = "global",
		label = "global",
		type  = "global",
	}
	db.shapes = make([dynamic]^C4_Shape)
	db.boundaries = make([dynamic]^C4_Boundary)
	append(&db.boundaries, global)
	db.rels = make([dynamic]^C4_Rel)
	db.shape_in_row = 4
	db.boundary_in_row = 2
	db.shape_index = make(map[string]^C4_Shape)
	db.boundary_index = make(map[string]^C4_Boundary)
	db.rel_index = make(map[string]map[string]^C4_Rel)
	db.current = global
	db.stack = make([dynamic]^C4_Boundary)
	return db
}

set_c4_type :: proc(db: ^C4_Db, type: string) {
	db.c4_type = type
}

set_title :: proc(db: ^C4_Db, title: string) {
	db.title = title
}

// `descr.replace(/\n\s+/g, '\n')`
set_acc_description :: proc(db: ^C4_Db, descr: string) {
	db.acc_descr = common.collapse_indents(descr)
}

@(private = "file")
element :: proc(list: ^[dynamic]^C4_Element, index: ^map[string]^C4_Element, alias: C4_Attr, title: C4_Attr) -> ^C4_Element {
	el: ^C4_Element
	key, is_string := alias.(string)
	if is_string {
		el = index[key]
	}
	if el == nil {
		el = new(C4_Element)
		append(list, el)
		if is_string {
			el.alias = key
			index[key] = el
		} else {
			n := alias.(C4_Named)
			el.alias_attr = n
			named(el, n)
		}
	}
	label(el, title)
	return el
}

// alias, label, ?descr, ?sprite, ?tags, $link
add_person_or_system :: proc(db: ^C4_Db, kind: string, attrs: []C4_Attr) {
	shape := element(&db.shapes, &db.shape_index, arg(attrs, 0), arg(attrs, 1))
	text(shape, "descr", arg(attrs, 2))
	finish_shape(db, shape, kind, attrs, 3)
}

// alias, label, ?techn, ?descr, ?sprite, ?tags, $link
add_container :: proc(db: ^C4_Db, kind: string, attrs: []C4_Attr) {
	shape := element(&db.shapes, &db.shape_index, arg(attrs, 0), arg(attrs, 1))
	text(shape, "techn", arg(attrs, 2))
	text(shape, "descr", arg(attrs, 3))
	finish_shape(db, shape, kind, attrs, 4)
}

add_component :: proc(db: ^C4_Db, kind: string, attrs: []C4_Attr) {
	add_container(db, kind, attrs)
}

@(private = "file")
finish_shape :: proc(db: ^C4_Db, shape: ^C4_Shape, kind: string, attrs: []C4_Attr, at: int) {
	put(shape, "sprite", arg(attrs, at))
	put(shape, "tags", arg(attrs, at + 1))
	put(shape, "link", arg(attrs, at + 2))
	shape.kind = kind
	shape.parent = db.current
}

@(private = "file")
boundary :: proc(db: ^C4_Db, attrs: []C4_Attr, fallback: string) -> ^C4_Boundary {
	b := element(&db.boundaries, &db.boundary_index, arg(attrs, 0), arg(attrs, 1))
	if arg(attrs, 2) == nil {
		b.type = fallback
	} else {
		put(b, "type", arg(attrs, 2))
	}
	return b
}

@(private = "file")
open :: proc(db: ^C4_Db, boundary: ^C4_Boundary) {
	boundary.parent = db.current
	append(&db.stack, db.current)
	db.current = boundary
}

// alias, label, ?type, ?tags, $link
add_person_or_system_boundary :: proc(db: ^C4_Db, attrs: []C4_Attr, fallback := "system") {
	b := boundary(db, attrs, fallback)
	put(b, "tags", arg(attrs, 3))
	put(b, "link", arg(attrs, 4))
	open(db, b)
}

add_container_boundary :: proc(db: ^C4_Db, attrs: []C4_Attr) {
	add_person_or_system_boundary(db, attrs, "container")
}

// alias, label, ?type, ?descr, ?sprite, ?tags, $link
add_deployment_node :: proc(db: ^C4_Db, node_type: string, attrs: []C4_Attr) {
	b := boundary(db, attrs, "node")
	text(b, "descr", arg(attrs, 3))
	// Mermaid drops whatever is in the sprite slot, a named argument included.
	put(b, "sprite", arg(attrs, 4))
	put(b, "tags", arg(attrs, 5))
	put(b, "link", arg(attrs, 6))
	b.node_type = node_type
	open(db, b)
}

pop_boundary_parse_stack :: proc(db: ^C4_Db) {
	if len(db.stack) > 0 {
		db.current = pop(&db.stack)
	} else {
		db.current = db.boundaries[0]
	}
}

@(private = "file")
rel_of :: proc(db: ^C4_Db, from, to: string) -> ^C4_Rel {
	targets, ok := db.rel_index[from]
	if !ok {
		return nil
	}
	return targets[to]
}

// from, to, label, ?techn, ?descr, ?sprite, ?tags, $link
add_rel :: proc(db: ^C4_Db, type: string, attrs: []C4_Attr) {
	from := arg(attrs, 0)
	to := arg(attrs, 1)
	if from == nil || to == nil || arg(attrs, 2) == nil {
		return
	}
	from_key, from_known := from.(string)
	to_key, to_known := to.(string)
	known := from_known && to_known
	rel := known ? rel_of(db, from_key, to_key) : nil
	if rel == nil {
		rel = new(C4_Rel)
		rel.type = type
		append(&db.rels, rel)
		if known {
			if from_key not_in db.rel_index {
				db.rel_index[from_key] = make(map[string]^C4_Rel)
			}
			targets := &db.rel_index[from_key]
			targets[to_key] = rel
		}
		if from_known {
			rel.from = from_key
		} else {
			rel.from_attr = from.(C4_Named)
		}
		if to_known {
			rel.to = to_key
		} else {
			rel.to_attr = to.(C4_Named)
		}
	}
	rel.type = type
	label(rel, arg(attrs, 2))
	text(rel, "techn", arg(attrs, 3))
	text(rel, "descr", arg(attrs, 4))
	put(rel, "sprite", arg(attrs, 5))
	put(rel, "tags", arg(attrs, 6))
	put(rel, "link", arg(attrs, 7))
}

get_c4_shape :: proc(db: ^C4_Db, alias: string) -> ^C4_Element {
	if shape := db.shape_index[alias]; shape != nil {
		return shape
	}
	return db.boundary_index[alias]
}

// elementName, ?bgColor, ?fontColor, ?borderColor, ?shadowing, ?shape, ?sprite, ?techn, ?legendText, ?legendSprite
update_el_style :: proc(db: ^C4_Db, _type: string, attrs: []C4_Attr) {
	name, ok := arg(attrs, 0).(string)
	el := ok ? get_c4_shape(db, name) : nil
	if el == nil {
		return
	}
	put(el, "bgColor", arg(attrs, 1))
	put(el, "fontColor", arg(attrs, 2))
	put(el, "borderColor", arg(attrs, 3))
	put(el, "shadowing", arg(attrs, 4))
	put(el, "shape", arg(attrs, 5))
	put(el, "sprite", arg(attrs, 6))
	put(el, "techn", arg(attrs, 7))
	put(el, "legendText", arg(attrs, 8))
	put(el, "legendSprite", arg(attrs, 9))
}

// from, to, ?textColor, ?lineColor, ?offsetX, ?offsetY
update_rel_style :: proc(db: ^C4_Db, _type: string, attrs: []C4_Attr) {
	from, from_ok := arg(attrs, 0).(string)
	to, to_ok := arg(attrs, 1).(string)
	rel := from_ok && to_ok ? rel_of(db, from, to) : nil
	if rel == nil {
		return
	}
	put(rel, "textColor", arg(attrs, 2))
	put(rel, "lineColor", arg(attrs, 3))
	switch x in arg(attrs, 4) {
	case string:
		rel.offset_x = shared.js_parse_int(x)
	case C4_Named:
		named(rel, x)
	}
	switch y in arg(attrs, 5) {
	case string:
		rel.offset_y = shared.js_parse_int(y)
	case C4_Named:
		named(rel, y)
	}
}

// ?c4ShapeInRow, ?c4BoundaryInRow. As in Mermaid, the slot decides which one a value sets, not its name.
update_layout_config :: proc(db: ^C4_Db, _type: string, attrs: []C4_Attr) {
	count :: proc(attr: C4_Attr) -> f64 {
		switch a in attr {
		case string:
			return shared.js_parse_int(a)
		case C4_Named:
			return shared.js_parse_int(a.value)
		}
		return shared.js_parse_int("")
	}
	shapes := count(arg(attrs, 0))
	boundaries := count(arg(attrs, 1))
	if shapes >= 1 {
		db.shape_in_row = shapes
	}
	if boundaries >= 1 {
		db.boundary_in_row = boundaries
	}
}
