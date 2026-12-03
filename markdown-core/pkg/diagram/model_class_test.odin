// The model of each input of diagrams/class/testdata/model.json, compared with the one the
// upstream parses, or the error: the classes and their members, the relations, notes,
// namespaces, interfaces and style classes. diagrams/class/testdata/make_model.mjs writes the
// file, and says how to run it. No upstream file.
package diagram

import "core:strings"
import "core:testing"
import class "diagrams/class"
import shared "shared"

@(private = "file")
CLASS_MODEL_JSON :: #load("diagrams/class/testdata/model.json", string)

// A `RelationEnd`: a number, or 'none'.
@(private = "file")
relation_end :: proc(b: ^strings.Builder, name: string, v: class.Relation_End, first := false) {
	key(b, name, first)
	if n, ok := v.?; ok {
		strings.write_string(b, shared.dump_value(f64(n)))
	} else {
		strings.write_string(b, `"none"`)
	}
}

@(private = "file")
members :: proc(b: ^strings.Builder, name: string, list: []^class.Class_Member) {
	key(b, name)
	strings.write_byte(b, '[')
	for m, i in list {
		if i > 0 {
			strings.write_byte(b, ',')
		}
		strings.write_byte(b, '{')
		maybe_string(b, "id", m.id, true)
		maybe_string(b, "memberType", class.MEMBER_TYPE_NAMES[m.member_type])
		maybe_string(b, "visibility", m.visibility)
		maybe_string(b, "classifier", m.classifier)
		maybe_string(b, "parameters", m.parameters)
		maybe_string(b, "returnType", m.return_type)
		strings.write_byte(b, '}')
	}
	strings.write_byte(b, ']')
}

// The `dumpModel` of the class generator.
@(private = "file")
dump_class_model :: proc(db: ^class.Class_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "direction", db.direction, true)
	maybe_string(&b, "title", db.title)
	maybe_string(&b, "accTitle", db.acc_title)
	maybe_string(&b, "accDescr", db.acc_descr)
	key(&b, "classes")
	strings.write_byte(&b, '[')
	for id, i in db.classes.keys {
		c := db.classes.values[id]
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", c.id, true)
		maybe_string(&b, "type", c.type)
		maybe_string(&b, "label", c.label)
		maybe_string(&b, "cssClasses", c.css_classes)
		members(&b, "methods", c.methods[:])
		members(&b, "members", c.members[:])
		strings_field(&b, "annotations", c.annotations[:])
		strings_field(&b, "styles", c.styles[:])
		maybe_string(&b, "parent", c.parent)
		maybe_string(&b, "link", c.link)
		maybe_string(&b, "linkTarget", c.link_target)
		maybe_bool(&b, "haveCallback", c.have_callback)
		maybe_string(&b, "tooltip", c.tooltip)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "relations")
	strings.write_byte(&b, '[')
	for r, i in db.relations {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id1", r.id1, true)
		maybe_string(&b, "id2", r.id2)
		maybe_string(&b, "relationTitle1", r.relation_title1)
		maybe_string(&b, "relationTitle2", r.relation_title2)
		maybe_string(&b, "title", r.title)
		key(&b, "relation")
		strings.write_byte(&b, '{')
		relation_end(&b, "type1", r.relation.type1, true)
		relation_end(&b, "type2", r.relation.type2)
		number(&b, "lineType", f64(r.relation.line_type))
		strings.write_string(&b, "}}")
	}
	strings.write_byte(&b, ']')
	key(&b, "notes")
	strings.write_byte(&b, '[')
	for id, i in db.notes.keys {
		n := db.notes.values[id]
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", n.id, true)
		maybe_string(&b, "class", n.class)
		maybe_string(&b, "text", n.text)
		number(&b, "index", f64(n.index))
		maybe_string(&b, "parent", n.parent)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "namespaces")
	strings.write_byte(&b, '[')
	for id, i in db.namespaces.keys {
		n := db.namespaces.values[id]
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", n.id, true)
		maybe_string(&b, "label", n.label)
		strings_field(&b, "classes", n.classes.keys[:])
		strings_field(&b, "notes", n.notes.keys[:])
		strings_field(&b, "children", n.children.keys[:])
		maybe_string(&b, "parent", n.parent)
		maybe_bool(&b, "explicit", n.explicit)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "interfaces")
	strings.write_byte(&b, '[')
	for x, i in db.interfaces {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", x.id, true)
		maybe_string(&b, "label", x.label)
		maybe_string(&b, "classId", x.class_id)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "styleClasses")
	strings.write_byte(&b, '[')
	for id, i in db.style_classes.keys {
		c := db.style_classes.values[id]
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", c.id, true)
		strings_field(&b, "styles", c.styles[:])
		strings_field(&b, "textStyles", c.text_styles[:])
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a class diagram, or the error, as its generator's `dump` writes it.
@(private = "file")
dump_class :: proc(source: string, _: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_class_model((^class.Class_Db)(parsed.model))
}

@(test)
class_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, CLASS_MODEL_JSON, dump_class)
}
