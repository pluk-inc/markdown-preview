// The model of each input of diagrams/usecase/testdata/model.json, compared with the one the
// upstream parses, or the error: the actors, use cases, boundaries, relationships, notes, JSON
// nodes, class definitions and the statements with their positions. The generator,
// diagrams/usecase/testdata/make_model.mjs, writes the file and says how to run it. No upstream
// file.
package diagram

import "core:strings"
import "core:testing"
import usecase "diagrams/usecase"
import shared "shared"

@(private = "file")
USECASE_MODEL_JSON :: #load("diagrams/usecase/testdata/model.json", string)

@(private = "file")
Writer :: struct {
	b:   strings.Builder,
	// The text that the parser got: spans are byte offsets of it, written as UTF-16 offsets.
	src: string,
}

@(private = "file")
span_value :: proc(w: ^Writer, s: usecase.Span) {
	strings.write_byte(&w.b, '[')
	strings.write_int(&w.b, shared.utf16_index(w.src, s[0]))
	strings.write_byte(&w.b, ',')
	strings.write_int(&w.b, shared.utf16_index(w.src, s[1]))
	strings.write_byte(&w.b, ']')
}

@(private = "file")
span :: proc(w: ^Writer, name: string, s: Maybe(usecase.Span)) {
	key(&w.b, name)
	if v, ok := s.?; ok {
		span_value(w, v)
	} else {
		strings.write_string(&w.b, "undefined")
	}
}

@(private = "file")
span_list :: proc(w: ^Writer, name: string, list: Maybe([]usecase.Span)) {
	key(&w.b, name)
	l, ok := list.?
	if !ok {
		strings.write_string(&w.b, "undefined")
		return
	}
	strings.write_byte(&w.b, '[')
	for s, i in l {
		if i > 0 {
			strings.write_byte(&w.b, ',')
		}
		span_value(w, s)
	}
	strings.write_byte(&w.b, ']')
}

@(private = "file")
metadata :: proc(w: ^Writer, name: string, list: Maybe([]usecase.Metadata_Occurrence)) {
	key(&w.b, name)
	l, ok := list.?
	if !ok {
		strings.write_string(&w.b, "undefined")
		return
	}
	strings.write_byte(&w.b, '[')
	for m, i in l {
		if i > 0 {
			strings.write_byte(&w.b, ',')
		}
		strings.write_byte(&w.b, '{')
		text(&w.b, "key", m.key, true)
		span(w, "span", m.span)
		span(w, "keySpan", m.key_span)
		span(w, "valueSpan", m.value_span)
		strings.write_byte(&w.b, '}')
	}
	strings.write_byte(&w.b, ']')
}

@(private = "file")
statement :: proc(w: ^Writer, s: ^usecase.Graph_Statement) {
	strings.write_byte(&w.b, '{')
	text(&w.b, "kind", usecase.STATEMENT_KIND_NAMES[s.kind], true)
	span(w, "span", s.span)
	key(&w.b, "nodes")
	if nodes, ok := s.nodes.?; ok {
		strings.write_byte(&w.b, '[')
		for n, i in nodes {
			if i > 0 {
				strings.write_byte(&w.b, ',')
			}
			strings.write_byte(&w.b, '{')
			text(&w.b, "id", n.id, true)
			span(w, "span", n.span)
			span(w, "idSpan", n.id_span)
			span(w, "labelSpan", n.label_span)
			key(&w.b, "defines")
			strings.write_string(&w.b, n.defines ? "true" : "undefined")
			span(w, "stereotypeSpan", n.stereotype_span)
			metadata(w, "metadata", n.metadata)
			span_list(w, "classSpans", n.class_spans)
			strings.write_byte(&w.b, '}')
		}
		strings.write_byte(&w.b, ']')
	} else {
		strings.write_string(&w.b, "undefined")
	}
	key(&w.b, "edges")
	if edges, ok := s.edges.?; ok {
		strings.write_byte(&w.b, '[')
		for e, i in edges {
			if i > 0 {
				strings.write_byte(&w.b, ',')
			}
			strings.write_byte(&w.b, '{')
			text(&w.b, "id", e.id, true)
			span(w, "span", e.span)
			span(w, "labelSpan", e.label_span)
			span(w, "idSpan", e.id_span)
			metadata(w, "metadata", e.metadata)
			strings.write_byte(&w.b, '}')
		}
		strings.write_byte(&w.b, ']')
	} else {
		strings.write_string(&w.b, "undefined")
	}
	maybe_string(&w.b, "group", s.group)
	span(w, "idSpan", s.id_span)
	span(w, "titleSpan", s.title_span)
	span(w, "endSpan", s.end_span)
	maybe_string(&w.b, "ref", s.ref)
	span(w, "refSpan", s.ref_span)
	key(&w.b, "children")
	if children, ok := s.children.?; ok {
		strings.write_byte(&w.b, '[')
		for c, i in children {
			if i > 0 {
				strings.write_byte(&w.b, ',')
			}
			statement(w, c)
		}
		strings.write_byte(&w.b, ']')
	} else {
		strings.write_string(&w.b, "undefined")
	}
	metadata(w, "metadata", s.metadata)
	span_list(w, "classSpans", s.class_spans)
	strings.write_byte(&w.b, '}')
}

// The `dumpModel` of the generator.
@(private = "file")
dump_model :: proc(m: ^usecase.Usecase_Model) -> string {
	w := Writer {
		b   = strings.builder_make(),
		src = m.source,
	}
	strings.write_byte(&w.b, '{')
	text(&w.b, "direction", m.direction, true)
	maybe_string(&w.b, "title", m.title)
	text(&w.b, "accTitle", m.acc_title)
	text(&w.b, "accDescr", m.acc_descr)
	text(&w.b, "accDescription", m.acc_description)
	span(&w, "headerSpan", m.header_span)
	key(&w.b, "actors")
	strings.write_byte(&w.b, '[')
	for id, i in m.actors.keys {
		a := m.actors.values[id]
		if i > 0 {
			strings.write_byte(&w.b, ',')
		}
		strings.write_byte(&w.b, '{')
		text(&w.b, "id", a.id, true)
		text(&w.b, "label", a.label)
		text(&w.b, "labelType", usecase.LABEL_TYPE_NAMES[a.label_type])
		text(&w.b, "type", usecase.ACTOR_TYPE_NAMES[a.type])
		maybe_string(&w.b, "icon", a.icon)
		boolean(&w.b, "business", a.business)
		maybe_string(&w.b, "stereotype", a.stereotype)
		maybe_string(&w.b, "parentId", a.parent_id)
		strings_field(&w.b, "classes", a.classes[:])
		strings_field(&w.b, "styles", a.styles[:])
		strings.write_byte(&w.b, '}')
	}
	strings.write_byte(&w.b, ']')
	key(&w.b, "useCases")
	strings.write_byte(&w.b, '[')
	for id, i in m.use_cases.keys {
		u := m.use_cases.values[id]
		if i > 0 {
			strings.write_byte(&w.b, ',')
		}
		strings.write_byte(&w.b, '{')
		text(&w.b, "id", u.id, true)
		text(&w.b, "label", u.label)
		text(&w.b, "labelType", usecase.LABEL_TYPE_NAMES[u.label_type])
		text(&w.b, "shape", usecase.USE_CASE_SHAPE_NAMES[u.shape])
		boolean(&w.b, "business", u.business)
		maybe_string(&w.b, "stereotype", u.stereotype)
		maybe_string(&w.b, "parentId", u.parent_id)
		strings_field(&w.b, "classes", u.classes[:])
		strings_field(&w.b, "styles", u.styles[:])
		strings.write_byte(&w.b, '}')
	}
	strings.write_byte(&w.b, ']')
	key(&w.b, "systemBoundaries")
	strings.write_byte(&w.b, '[')
	for id, i in m.system_boundaries.keys {
		s := m.system_boundaries.values[id]
		if i > 0 {
			strings.write_byte(&w.b, ',')
		}
		strings.write_byte(&w.b, '{')
		text(&w.b, "id", s.id, true)
		text(&w.b, "label", s.label)
		text(&w.b, "labelType", usecase.LABEL_TYPE_NAMES[s.label_type])
		text(&w.b, "type", usecase.BOUNDARY_TYPE_NAMES[s.type])
		strings_field(&w.b, "members", s.members[:])
		strings_field(&w.b, "classes", s.classes[:])
		strings_field(&w.b, "styles", s.styles[:])
		strings.write_byte(&w.b, '}')
	}
	strings.write_byte(&w.b, ']')
	key(&w.b, "relationships")
	strings.write_byte(&w.b, '[')
	for r, i in m.relationships {
		if i > 0 {
			strings.write_byte(&w.b, ',')
		}
		strings.write_byte(&w.b, '{')
		text(&w.b, "id", r.id, true)
		boolean(&w.b, "explicitId", r.explicit_id)
		text(&w.b, "source", r.source)
		text(&w.b, "target", r.target)
		text(&w.b, "type", usecase.RELATIONSHIP_TYPE_NAMES[r.type])
		number(&w.b, "arrowType", f64(r.arrow_type))
		maybe_string(&w.b, "label", r.label)
		label_type: Maybe(string)
		if t, ok := r.label_type.?; ok {
			label_type = usecase.LABEL_TYPE_NAMES[t]
		}
		maybe_string(&w.b, "labelType", label_type)
		number(&w.b, "minlen", r.minlen)
		strings_field(&w.b, "classes", r.classes[:])
		strings_field(&w.b, "styles", r.styles[:])
		boolean(&w.b, "animate", r.animate)
		animation: Maybe(string)
		if a, ok := r.animation.?; ok {
			animation = usecase.ANIMATION_NAMES[a]
		}
		maybe_string(&w.b, "animation", animation)
		strings.write_byte(&w.b, '}')
	}
	strings.write_byte(&w.b, ']')
	key(&w.b, "notes")
	strings.write_byte(&w.b, '[')
	for id, i in m.notes.keys {
		n := m.notes.values[id]
		if i > 0 {
			strings.write_byte(&w.b, ',')
		}
		strings.write_byte(&w.b, '{')
		text(&w.b, "id", n.id, true)
		text(&w.b, "target", n.target)
		text(&w.b, "label", n.label)
		text(&w.b, "labelType", usecase.LABEL_TYPE_NAMES[n.label_type])
		strings.write_byte(&w.b, '}')
	}
	strings.write_byte(&w.b, ']')
	key(&w.b, "jsonNodes")
	strings.write_byte(&w.b, '[')
	for id, i in m.json_nodes.keys {
		j := m.json_nodes.values[id]
		if i > 0 {
			strings.write_byte(&w.b, ',')
		}
		strings.write_byte(&w.b, '{')
		text(&w.b, "id", j.id, true)
		key(&w.b, "value")
		strings.write_string(&w.b, shared.dump_value(j.value))
		key(&w.b, "propertyOrder")
		strings.write_byte(&w.b, '[')
		for pointer, k in j.property_order.keys {
			if k > 0 {
				strings.write_byte(&w.b, ',')
			}
			strings.write_byte(&w.b, '[')
			strings.write_string(&w.b, shared.json_quote(pointer))
			strings.write_byte(&w.b, ',')
			order := j.property_order.values[pointer]
			strings.write_byte(&w.b, '[')
			for name, n in order {
				if n > 0 {
					strings.write_byte(&w.b, ',')
				}
				strings.write_string(&w.b, shared.json_quote(name))
			}
			strings.write_string(&w.b, "]]")
		}
		strings.write_byte(&w.b, ']')
		strings_field(&w.b, "classes", j.classes[:])
		strings_field(&w.b, "styles", j.styles[:])
		strings.write_byte(&w.b, '}')
	}
	strings.write_byte(&w.b, ']')
	key(&w.b, "classDefs")
	strings.write_byte(&w.b, '[')
	for id, i in m.class_defs.keys {
		c := m.class_defs.values[id]
		if i > 0 {
			strings.write_byte(&w.b, ',')
		}
		strings.write_byte(&w.b, '{')
		text(&w.b, "id", c.id, true)
		strings_field(&w.b, "styles", c.styles[:])
		strings.write_byte(&w.b, '}')
	}
	strings.write_byte(&w.b, ']')
	key(&w.b, "statements")
	strings.write_byte(&w.b, '[')
	for s, i in m.statements {
		if i > 0 {
			strings.write_byte(&w.b, ',')
		}
		statement(&w, s)
	}
	strings.write_byte(&w.b, ']')
	strings.write_byte(&w.b, '}')
	return strings.to_string(w.b)
}

@(private = "file")
dump :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^usecase.Usecase_Model)(parsed.model))
}

@(test)
usecase_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, USECASE_MODEL_JSON, dump)
}
