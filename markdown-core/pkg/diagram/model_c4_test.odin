// The model of each input of diagrams/c4/testdata/model.json, compared with the one the upstream
// parses, or the error: the shapes, boundaries and relations, with every field. The generator
// diagrams/c4/testdata/make_model.mjs writes the file, and says how to run it. No upstream file.
package diagram

import "core:strings"
import "core:testing"
import c4 "diagrams/c4"
import shared "shared"

@(private = "file")
C4_MODEL_JSON :: #load("diagrams/c4/testdata/model.json", string)

@(private = "file")
c4_named :: proc(b: ^strings.Builder, name: string, attr: Maybe(c4.C4_Named)) {
	key(b, name)
	if a, ok := attr.?; ok {
		strings.write_byte(b, '{')
		maybe_string(b, "key", a.key, true)
		maybe_string(b, "value", a.value)
		strings.write_byte(b, '}')
	} else {
		strings.write_string(b, "undefined")
	}
}

@(private = "file")
c4_extra :: proc(b: ^strings.Builder, extra: ^c4.C4_Extra) {
	key(b, "extra")
	if extra == nil {
		strings.write_string(b, "undefined")
		return
	}
	strings.write_byte(b, '[')
	for k, i in extra.keys {
		if i > 0 {
			strings.write_byte(b, ',')
		}
		strings.write_byte(b, '[')
		strings.write_string(b, shared.json_quote(k))
		strings.write_byte(b, ',')
		strings.write_string(b, shared.json_quote(extra.values[k]))
		strings.write_byte(b, ']')
	}
	strings.write_byte(b, ']')
}

@(private = "file")
c4_element :: proc(b: ^strings.Builder, db: ^c4.C4_Db, el: ^c4.C4_Element, is_shape: bool) {
	strings.write_byte(b, '{')
	maybe_string(b, "alias", el.alias, true)
	maybe_string(b, "label", el.label)
	c4_named(b, "aliasAttr", el.alias_attr)
	c4_named(b, "labelAttr", el.label_attr)
	// A boundary by its place in the list of boundaries.
	parent: Maybe(f64)
	if el.parent != nil {
		parent = -1
		for boundary, i in db.boundaries {
			if boundary == el.parent {
				parent = f64(i)
				break
			}
		}
	}
	maybe_number(b, "parent", parent)
	maybe_string(b, "type", el.type)
	maybe_string(b, "descr", el.descr)
	maybe_string(b, "techn", el.techn)
	maybe_string(b, "sprite", el.sprite)
	maybe_string(b, "tags", el.tags)
	maybe_string(b, "link", el.link)
	maybe_string(b, "bgColor", el.bg_color)
	maybe_string(b, "fontColor", el.font_color)
	maybe_string(b, "borderColor", el.border_color)
	maybe_string(b, "shadowing", el.shadowing)
	maybe_string(b, "shape", el.shape)
	maybe_string(b, "legendText", el.legend_text)
	maybe_string(b, "legendSprite", el.legend_sprite)
	c4_extra(b, el.extra)
	if is_shape {
		maybe_string(b, "kind", el.kind)
	} else {
		maybe_string(b, "nodeType", el.node_type)
	}
	strings.write_byte(b, '}')
}

// The `dumpModel` of the c4 generator.
@(private = "file")
dump_c4_model :: proc(db: ^c4.C4_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "c4Type", db.c4_type, true)
	maybe_string(&b, "title", db.title)
	maybe_string(&b, "accTitle", db.acc_title)
	maybe_string(&b, "accDescr", db.acc_descr)
	maybe_number(&b, "shapeInRow", db.shape_in_row)
	maybe_number(&b, "boundaryInRow", db.boundary_in_row)
	key(&b, "shapes")
	strings.write_byte(&b, '[')
	for s, i in db.shapes {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		c4_element(&b, db, s, true)
	}
	strings.write_byte(&b, ']')
	key(&b, "boundaries")
	strings.write_byte(&b, '[')
	for s, i in db.boundaries {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		c4_element(&b, db, s, false)
	}
	strings.write_byte(&b, ']')
	key(&b, "rels")
	strings.write_byte(&b, '[')
	for r, i in db.rels {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "type", r.type, true)
		maybe_string(&b, "from", r.from)
		maybe_string(&b, "to", r.to)
		maybe_string(&b, "label", r.label)
		c4_named(&b, "fromAttr", r.from_attr)
		c4_named(&b, "toAttr", r.to_attr)
		c4_named(&b, "labelAttr", r.label_attr)
		maybe_string(&b, "techn", r.techn)
		maybe_string(&b, "descr", r.descr)
		maybe_string(&b, "sprite", r.sprite)
		maybe_string(&b, "tags", r.tags)
		maybe_string(&b, "link", r.link)
		maybe_string(&b, "textColor", r.text_color)
		maybe_string(&b, "lineColor", r.line_color)
		maybe_number(&b, "offsetX", r.offset_x)
		maybe_number(&b, "offsetY", r.offset_y)
		c4_extra(&b, r.extra)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a c4 diagram, or the error, as its generator's `dump` writes it.
@(private = "file")
dump_c4 :: proc(source: string, _config: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_c4_model((^c4.C4_Db)(parsed.model))
}

@(test)
c4_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, C4_MODEL_JSON, dump_c4)
}
