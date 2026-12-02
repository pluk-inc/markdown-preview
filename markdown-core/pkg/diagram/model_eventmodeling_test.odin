// The model of each input of diagrams/eventmodeling/testdata/model.json, compared with the one
// the upstream parses, or the error: the lanes, boxes, relations, notes, specifications and the
// rest. diagrams/eventmodeling/testdata/make_model.mjs writes the file, and says how to run it.
// No upstream file.
package diagram

import "core:slice"
import "core:strings"
import "core:testing"
import eventmodeling "diagrams/eventmodeling"
import shared "shared"

@(private = "file")
MODEL_JSON :: #load("diagrams/eventmodeling/testdata/model.json", string)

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

// The `dumpModel` of the generator.
@(private = "file")
dump_model :: proc(m: ^eventmodeling.Event_Modeling_Model) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", m.title, true)
	maybe_string(&b, "accTitle", m.acc_title)
	maybe_string(&b, "accDescr", m.acc_descr)
	key(&b, "lanes")
	strings.write_byte(&b, '[')
	for lane, i in m.lanes {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		value(&b, "index", lane.index, true)
		maybe_string(&b, "label", lane.label)
		maybe_string(&b, "group", eventmodeling.LANE_GROUP_NAMES[lane.group])
		maybe_string(&b, "namespace", lane.namespace)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "boxes")
	strings.write_byte(&b, '[')
	for box, i in m.boxes {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", box.id, true)
		maybe_string(&b, "kind", eventmodeling.ENTITY_KIND_NAMES[box.kind])
		maybe_string(&b, "entity", box.entity)
		maybe_string(&b, "name", box.name)
		maybe_string(&b, "namespace", box.namespace)
		value(&b, "reset", box.reset)
		lane, _ := slice.linear_search(m.lanes, box.lane)
		value(&b, "lane", f64(lane))
		maybe_string(&b, "data", box.data)
		maybe_string(&b, "dataType", box.data_type)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "relations")
	strings.write_byte(&b, '[')
	for r, i in m.relations {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		source, _ := slice.linear_search(m.boxes, r.source)
		target, _ := slice.linear_search(m.boxes, r.target)
		strings.write_byte(&b, '{')
		value(&b, "source", f64(source), true)
		value(&b, "target", f64(target))
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "notes")
	strings.write_byte(&b, '[')
	for n, i in m.notes {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "frame", n.frame, true)
		maybe_string(&b, "text", n.text)
		maybe_string(&b, "dataType", n.data_type)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "specifications")
	strings.write_byte(&b, '[')
	for s, i in m.specifications {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "frame", s.frame, true)
		strings_field(&b, "given", s.given)
		strings_field(&b, "when", s.when_)
		strings_field(&b, "then", s.then)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	strings_field(&b, "entities", m.entities)
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of an event model, or the error, as the generator's `dump` writes it.
@(private = "file")
dump :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^eventmodeling.Event_Modeling_Model)(parsed.model))
}

@(test)
eventmodeling_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, MODEL_JSON, dump)
}
