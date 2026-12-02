// Port of src/diagrams/usecase/db.ts.
package diagram_usecase

import "core:slice"
import "core:strings"
import shared "../../shared"
import common "../common"

Draft_Label :: struct {
	text: string,
	type: Label_Type,
	span: Span,
}

// A metadata value: a string, or `true` and `false`.
Property_Value :: union {
	string,
	bool,
}

// key_span is also where an error about the property points.
Draft_Property :: struct {
	key:        string,
	span:       Span,
	key_span:   Span,
	value_span: Span,
	value:      Property_Value,
}

// What every mention of an id carries: where it is, and whether the id was made from a label.
Named :: struct {
	id:        string,
	label:     Draft_Label,
	span:      Span,
	generated: bool,
}

Draft_Element :: struct {
	using named: Named,
	kind:        Symbol_Kind, // .Actor or .Usecase
	parent:      ^Draft_Boundary,
	shape:       Maybe(Use_Case_Shape),
	metadata:    Maybe([]Draft_Property),
	stereotype:  Maybe(string),
	classes:     []string,
}

Draft_Boundary :: struct {
	using named: Named,
	classes:     []string,
}

Draft_Json :: struct {
	id:             string,
	value:          ^shared.Yaml_Object,
	property_order: ^shared.Ordered(string, [dynamic]string),
	span:           Span,
	classes:        []string,
}

Draft_Endpoint :: struct {
	using named: Named,
	// Whether this mention declares the element, and whether it carries a `:::` suffix.
	declares:    bool,
	classed:     bool,
}

Draft_Relationship :: struct {
	source:     Draft_Endpoint,
	target:     Draft_Endpoint,
	span:       Span,
	id:         Maybe(string),
	id_span:    Maybe(Span),
	type:       Relationship_Type,
	arrow_type: Arrow,
	label:      Maybe(Draft_Label),
	minlen:     f64,
}

Draft_Note :: struct {
	target: string,
	span:   Span,
	label:  Draft_Label,
}

Draft_Metadata :: struct {
	target:     string,
	span:       Span,
	properties: []Draft_Property,
	statement:  ^Graph_Statement,
}

Draft_Target :: struct {
	id:   string,
	span: Span,
}

Draft_Classes :: struct {
	targets: []Draft_Target,
	classes: []string,
}

Draft_Style :: struct {
	target: string,
	span:   Span,
	styles: []string,
}

Draft_Class_Def :: struct {
	ids:    []string,
	styles: []string,
}

// Everything the parser read, in source order, before any of it is resolved.
Drafts :: struct {
	elements:        [dynamic]^Draft_Element,
	boundaries:      [dynamic]^Draft_Boundary,
	jsons:           [dynamic]^Draft_Json,
	relationships:   [dynamic]Draft_Relationship,
	notes:           [dynamic]Draft_Note,
	metadata:        [dynamic]Draft_Metadata,
	classes:         [dynamic]Draft_Classes,
	styles:          [dynamic]Draft_Style,
	class_defs:      [dynamic]Draft_Class_Def,
	direction:       Maybe(Direction),
	acc_title:       string,
	acc_description: string,
}

empty_drafts :: proc() -> Drafts {
	return {
		elements = make([dynamic]^Draft_Element),
		boundaries = make([dynamic]^Draft_Boundary),
		jsons = make([dynamic]^Draft_Json),
		relationships = make([dynamic]Draft_Relationship),
		notes = make([dynamic]Draft_Note),
		metadata = make([dynamic]Draft_Metadata),
		classes = make([dynamic]Draft_Classes),
		styles = make([dynamic]Draft_Style),
		class_defs = make([dynamic]Draft_Class_Def),
		direction = nil,
		acc_title = "",
		acc_description = "",
	}
}

@(private = "file")
Origin :: struct {
	kind:      Symbol_Kind,
	span:      Span,
	generated: bool,
	// The label a generated id was derived from.
	label:     Maybe(string),
}

@(private = "file")
Element_State :: struct {
	using named: Named,
	kind:            Symbol_Kind, // .Actor or .Usecase
	parent:          ^Draft_Boundary,
	shape:           Maybe(Use_Case_Shape),
	stereotype:      Maybe(string),
	stereotype_span: Maybe(Span),
	classes:         [dynamic]string,
	// Normal, hollow or awesome: never an icon.
	actor_type:      Maybe(Actor_Type),
	icon:            Maybe(string),
	business:        Maybe(bool),
}

@(private = "file")
Boundary_State :: struct {
	using named: Named,
	classes:     [dynamic]string,
	type:        Maybe(Boundary_Type),
	members:     [dynamic]string,
}

push_unique :: proc(target: ^[dynamic]string, values: []string) {
	if len(values) == 0 {
		return
	}
	seen := make(map[string]bool, len(target) + len(values))
	for value in target {
		seen[value] = true
	}
	for value in values {
		if value in seen {
			continue
		}
		seen[value] = true
		append(target, value)
	}
}

// Which kind of element the keys of a metadata block could only belong to, for the error message.
@(private = "file")
infer_kind :: proc(properties: []Draft_Property) -> Maybe(string) {
	Possible :: bit_set[enum {
		Actor,
		Usecase,
		Boundary,
		Edge,
	}]
	possible := Possible{.Actor, .Usecase, .Boundary, .Edge}
	for property in properties {
		value, is_string := property.value.(string)
		switch property.key {
		case "icon":
			possible = {.Actor}
		case "animate", "animation":
			possible = {.Edge}
		case "type":
			possible = {}
			if is_string && (value == "rect" || value == "package") {
				possible += {.Boundary}
			} else if is_string && (value == "normal" || value == "hollow" || value == "awesome") {
				possible += {.Actor}
			}
		case "business":
			possible -= {.Boundary, .Edge}
		case:
			return nil
		}
	}
	switch possible {
	case {.Actor}:
		return "actor"
	case {.Usecase}:
		return "usecase"
	case {.Boundary}:
		return "boundary"
	case {.Edge}:
		return "edge"
	}
	return nil
}

// What the upstream's closures in `resolveUsecase` share.
@(private = "file")
Resolver :: struct {
	src:        string,
	model:      ^Usecase_Model,
	symbols:    map[string]Origin,
	elements:   ^shared.Ordered(string, ^Element_State),
	boundaries: ^shared.Ordered(string, ^Boundary_State),
	edges:      map[string]^Relationship,
	// The offset at which each id is first mentioned, which decides the order of the model.
	first:      map[string]int,
}

@(private = "file")
at :: proc(r: ^Resolver, span: Span) -> string {
	return location_text(r.src, span[0], span[1])
}

@(private = "file")
error :: proc(r: ^Resolver, message: string, span: Span) -> ^shared.Error {
	line, column := line_column(r.src, span[0])
	return shared.new_error(message, .Semantic, {type = "usecase", line = line, column = column})
}

@(private = "file")
fail :: proc(r: ^Resolver, message: string, span: Span) -> ^shared.Error {
	return error(r, strings.concatenate({message, " at ", at(r, span)}), span)
}

@(private = "file")
conflict :: proc(
	r: ^Resolver,
	message: string,
	current: Span,
	previous: Span,
	current_label: Maybe(string) = nil,
	previous_label: Maybe(string) = nil,
) -> ^shared.Error {
	suffix :: proc(label: Maybe(string)) -> string {
		l, ok := label.?
		return ok ? strings.concatenate({` (label "`, l, `")`}) : ""
	}
	return error(
		r,
		strings.concatenate(
			{message, " at ", at(r, current), suffix(current_label), "; previous declaration at ", at(r, previous), suffix(previous_label)},
		),
		current,
	)
}

@(private = "file")
invalid :: proc(r: ^Resolver, id: string, kind: string, property: Draft_Property) -> ^shared.Error {
	return fail(r, strings.concatenate({"Metadata property '", property.key, "' is invalid for ", kind, " '", id, "'"}), property.key_span)
}

@(private = "file")
mention :: proc(r: ^Resolver, id: string, offset: int) {
	previous, ok := r.first[id]
	if !ok || offset < previous {
		r.first[id] = offset
	}
}

// `[...values].sort((a, b) => (first.get(a.id) ?? 0) - (first.get(b.id) ?? 0))`: stable.
@(private = "file")
in_order :: proc(r: ^Resolver, ids: []string) -> []string {
	Keyed :: struct {
		first: int,
		id:    string,
	}
	keyed := make([]Keyed, len(ids))
	for id, i in ids {
		keyed[i] = {r.first[id] or_else 0, id}
	}
	slice.stable_sort_by(keyed, proc(a, b: Keyed) -> bool {return a.first < b.first})
	out := make([]string, len(ids))
	for k, i in keyed {
		out[i] = k.id
	}
	return out
}

@(private = "file")
register :: proc(r: ^Resolver, named: Named, kind: Symbol_Kind) {
	r.symbols[named.id] = {
		kind      = kind,
		span      = named.span,
		generated = named.generated,
		label     = named.label.text,
	}
}

// An id means one thing in the whole diagram, and an id made from a label may be declared once.
@(private = "file")
claim :: proc(r: ^Resolver, draft: Named, kind: Symbol_Kind) -> ^shared.Error {
	origin, ok := r.symbols[draft.id]
	if !ok {
		return nil
	}
	label: Maybe(string) = draft.generated ? Maybe(string)(draft.label.text) : nil
	origin_label: Maybe(string) = origin.generated ? origin.label : nil
	if origin.kind != kind {
		return conflict(
			r,
			strings.concatenate(
				{"ID '", draft.id, "' is declared as both ", SYMBOL_KIND_NAMES[origin.kind], " and ", SYMBOL_KIND_NAMES[kind]},
			),
			draft.span,
			origin.span,
			label,
			origin_label,
		)
	}
	if origin.generated || draft.generated {
		return conflict(
			r,
			strings.concatenate({"Generated ID '", draft.id, "' collides with another declaration"}),
			draft.span,
			origin.span,
			label,
			origin_label,
		)
	}
	return nil
}

@(private = "file")
unique :: proc(r: ^Resolver, id: string, kind: Symbol_Kind, span: Span) -> ^shared.Error {
	if previous, ok := r.symbols[id]; ok {
		return conflict(
			r,
			strings.concatenate(
				{"ID '", id, "' is declared more than once (", SYMBOL_KIND_NAMES[previous.kind], " and ", SYMBOL_KIND_NAMES[kind], ")"},
			),
			span,
			previous.span,
			nil,
			previous.generated ? previous.label : nil,
		)
	}
	r.symbols[id] = {
		kind      = kind,
		span      = span,
		generated = false,
	}
	return nil
}

// A metadata statement replaces what a declaration said; two declarations have to agree.
@(private = "file")
actor_property :: proc(r: ^Resolver, state: ^Element_State, property: Draft_Property, replace: bool) -> ^shared.Error {
	key := property.key
	text, is_string := property.value.(string)
	flag, is_bool := property.value.(bool)
	clash :: proc(r: ^Resolver, state: ^Element_State, property: Draft_Property, replace: bool, differs: bool) -> ^shared.Error {
		if !replace && differs {
			return conflict(
				r,
				strings.concatenate({"Actor '", state.id, "' has conflicting ", property.key, " metadata"}),
				property.key_span,
				state.span,
			)
		}
		return nil
	}
	if key == "type" && is_string && (text == "normal" || text == "hollow" || text == "awesome") {
		value: Actor_Type = text == "normal" ? .Normal : text == "hollow" ? .Hollow : .Awesome
		previous, had := state.actor_type.?
		clash(r, state, property, replace, had && previous != value) or_return
		state.actor_type = value
	} else if key == "icon" && is_string {
		previous, had := state.icon.?
		clash(r, state, property, replace, had && previous != text) or_return
		state.icon = text
	} else if key == "business" && is_bool {
		previous, had := state.business.?
		clash(r, state, property, replace, had && previous != flag) or_return
		state.business = flag
	} else {
		return invalid(r, state.id, "actor", property)
	}
	return nil
}

@(private = "file")
element_metadata :: proc(r: ^Resolver, state: ^Element_State, properties: Maybe([]Draft_Property), replace: bool) -> ^shared.Error {
	for property in properties.? or_else nil {
		if state.kind == .Actor {
			actor_property(r, state, property, replace) or_return
		} else if flag, is_bool := property.value.(bool); property.key == "business" && is_bool {
			if previous, had := state.business.?; !replace && had && previous != flag {
				return conflict(
					r,
					strings.concatenate({"Use case '", state.id, "' has conflicting business metadata"}),
					property.key_span,
					state.span,
				)
			}
			state.business = flag
		} else {
			invalid(r, state.id, "usecase", property) or_return
		}
	}
	return nil
}

@(private = "file")
truthy :: proc(value: Maybe(string)) -> bool {
	s, ok := value.?
	return ok && s != ""
}

@(private = "file")
publish :: proc(r: ^Resolver, state: ^Element_State) {
	actors := r.model.actors
	use_cases := r.model.use_cases
	if state.kind == .Actor {
		shared.ordered_delete(use_cases, state.id)
		styles: [dynamic]string
		if previous, ok := shared.ordered_get(actors, state.id); ok {
			styles = previous.styles
		} else {
			styles = make([dynamic]string)
		}
		actor := new(Actor)
		actor^ = {
			id         = state.id,
			label      = state.label.text,
			label_type = state.label.type,
			business   = state.business.? or_else false,
			classes    = slice.clone_to_dynamic(state.classes[:]),
			type       = truthy(state.icon) ? .Icon : state.actor_type.? or_else .Normal,
			styles     = styles,
		}
		if truthy(state.icon) {
			actor.icon = state.icon
		}
		if truthy(state.stereotype) {
			actor.stereotype = state.stereotype
		}
		if state.parent != nil && state.parent.id != "" {
			actor.parent_id = state.parent.id
		}
		shared.ordered_set(actors, state.id, actor)
	} else {
		shared.ordered_delete(actors, state.id)
		styles: [dynamic]string
		if previous, ok := shared.ordered_get(use_cases, state.id); ok {
			styles = previous.styles
		} else {
			styles = make([dynamic]string)
		}
		use_case := new(Use_Case)
		use_case^ = {
			id         = state.id,
			label      = state.label.text,
			label_type = state.label.type,
			business   = state.business.? or_else false,
			classes    = slice.clone_to_dynamic(state.classes[:]),
			shape      = state.shape.? or_else .Ellipse,
			styles     = styles,
		}
		if truthy(state.stereotype) {
			use_case.stereotype = state.stereotype
		}
		if state.parent != nil && state.parent.id != "" {
			use_case.parent_id = state.parent.id
		}
		shared.ordered_set(use_cases, state.id, use_case)
	}
}

@(private = "file")
declare_element :: proc(r: ^Resolver, draft: ^Draft_Element) -> ^shared.Error {
	claim(r, draft.named, draft.kind) or_return
	parent := draft.parent != nil && draft.parent.id != "" ? draft.parent : nil
	existing, found := shared.ordered_get(r.elements, draft.id)
	if !found {
		state := new(Element_State)
		state^ = {
			kind            = draft.kind,
			named           = draft.named,
			classes         = slice.clone_to_dynamic(draft.classes),
			parent          = parent,
			shape           = draft.shape,
			stereotype      = draft.stereotype,
			stereotype_span = truthy(draft.stereotype) ? Maybe(Span)(draft.span) : nil,
		}
		element_metadata(r, state, draft.metadata, false) or_return
		shared.ordered_set(r.elements, draft.id, state)
		register(r, draft.named, draft.kind)
		return nil
	}
	if existing.label.text != draft.label.text || existing.label.type != draft.label.type {
		return conflict(r, strings.concatenate({"ID '", draft.id, "' has conflicting labels"}), draft.span, existing.span)
	}
	{
		shape, has := draft.shape.?
		old, had := existing.shape.?
		if has && had && shape != old {
			return conflict(r, strings.concatenate({"Use case '", draft.id, "' has conflicting shapes"}), draft.span, existing.span)
		}
	}
	// A boundary whose title makes an empty id is no parent, but it still takes the place of one.
	if parent != nil && existing.parent != nil && existing.parent.id != "" && parent.id != existing.parent.id {
		return conflict(
			r,
			strings.concatenate({"Element '", draft.id, "' belongs to more than one system boundary"}),
			parent.span,
			existing.parent.span,
		)
	}
	if truthy(draft.stereotype) && truthy(existing.stereotype) && draft.stereotype.? != existing.stereotype.? {
		return conflict(
			r,
			strings.concatenate({"Element '", draft.id, "' has conflicting stereotypes"}),
			draft.span,
			existing.stereotype_span.? or_else existing.span,
		)
	}
	if existing.shape == nil {
		existing.shape = draft.shape
	}
	if existing.parent == nil {
		existing.parent = draft.parent
	}
	if existing.stereotype == nil {
		existing.stereotype = draft.stereotype
	}
	if existing.stereotype_span == nil {
		existing.stereotype_span = truthy(draft.stereotype) ? Maybe(Span)(draft.span) : nil
	}
	push_unique(&existing.classes, draft.classes)
	return element_metadata(r, existing, draft.metadata, false)
}

@(private = "file")
declare_boundary :: proc(r: ^Resolver, draft: ^Draft_Boundary) -> ^shared.Error {
	claim(r, draft.named, .Boundary) or_return
	if existing, found := shared.ordered_get(r.boundaries, draft.id); found {
		if existing.label.text != draft.label.text || existing.label.type != draft.label.type {
			return conflict(r, strings.concatenate({"Boundary '", draft.id, "' has conflicting titles"}), draft.span, existing.span)
		}
		push_unique(&existing.classes, draft.classes)
		return nil
	}
	state := new(Boundary_State)
	state^ = {
		named   = draft.named,
		classes = slice.clone_to_dynamic(draft.classes),
		members = make([dynamic]string),
	}
	shared.ordered_set(r.boundaries, draft.id, state)
	register(r, draft.named, .Boundary)
	return nil
}

// An end of a relationship that nothing declares becomes a use case.
@(private = "file")
endpoint :: proc(r: ^Resolver, end: Draft_Endpoint) -> (kind: Symbol_Kind, err: ^shared.Error) {
	if end.classed && !end.declares {
		return .Usecase, fail(r, strings.concatenate({"Relationship endpoint '", end.id, "' uses ::: without declaring the node"}), end.span)
	}
	if origin, ok := r.symbols[end.id]; ok {
		return origin.kind, nil
	}
	state := new(Element_State)
	state^ = {
		named   = end.named,
		kind    = .Usecase,
		shape   = .Ellipse,
		classes = make([dynamic]string),
	}
	shared.ordered_set(r.elements, end.id, state)
	register(r, end.named, .Usecase)
	mention(r, end.id, end.span[0])
	return .Usecase, nil
}

// The classes and the styles of what a `class` or `style` statement names.
@(private = "file")
stylable :: proc(r: ^Resolver, id: string, span: Span) -> (classes: ^[dynamic]string, styles: ^[dynamic]string, err: ^shared.Error) {
	origin, known := r.symbols[id]
	if !known {
		origin.kind = .Edge
	}
	switch origin.kind {
	case .Actor:
		if target, ok := shared.ordered_get(r.model.actors, id); ok {
			return &target.classes, &target.styles, nil
		}
	case .Usecase:
		if target, ok := shared.ordered_get(r.model.use_cases, id); ok {
			return &target.classes, &target.styles, nil
		}
	case .Boundary:
		if target, ok := shared.ordered_get(r.model.system_boundaries, id); ok {
			return &target.classes, &target.styles, nil
		}
	case .Json:
		if target, ok := shared.ordered_get(r.model.json_nodes, id); ok {
			return &target.classes, &target.styles, nil
		}
	case .Edge:
		if target, ok := r.edges[id]; ok {
			return &target.classes, &target.styles, nil
		}
	}
	return nil, nil, fail(r, strings.concatenate({"Class/style target '", id, "' is unresolved or anonymous"}), span)
}

@(private = "file")
Declaration_Kind :: enum u8 {
	Element,
	Boundary,
	Json,
	Edge,
}

@(private = "file")
Declaration :: struct {
	offset: int,
	kind:   Declaration_Kind,
	index:  int,
}

// Resolves what the parser read into a model, once the whole diagram is read: which ids are
// actors, use cases, boundaries, JSON nodes or edges, in what order they appear, and whether the
// statements about them agree. Ports Mermaid's UsecaseModelBuilder, with its messages.
resolve_usecase :: proc(
	src: string,
	drafts: ^Drafts,
	header_span: Span,
	statements: []^Graph_Statement,
	title: Maybe(string),
) -> (
	result: ^Usecase_Model,
	err: ^shared.Error,
) {
	model := empty_model()
	actors := model.actors
	use_cases := model.use_cases
	system_boundaries := model.system_boundaries
	resolver := Resolver {
		src        = src,
		model      = model,
		symbols    = make(map[string]Origin),
		elements   = shared.ordered_make(string, ^Element_State),
		boundaries = shared.ordered_make(string, ^Boundary_State),
		edges      = make(map[string]^Relationship),
		first      = make(map[string]int),
	}
	r := &resolver

	declarations := make([dynamic]Declaration)
	for rel in drafts.relationships {
		mention(r, rel.source.id, rel.source.span[0])
		mention(r, rel.target.id, rel.target.span[0])
	}
	for draft, i in drafts.elements {
		mention(r, draft.id, draft.span[0])
		append(&declarations, Declaration{draft.span[0], .Element, i})
	}
	for draft, i in drafts.boundaries {
		mention(r, draft.id, draft.span[0])
		append(&declarations, Declaration{draft.span[0], .Boundary, i})
	}
	for draft, i in drafts.jsons {
		mention(r, draft.id, draft.span[0])
		append(&declarations, Declaration{draft.span[0], .Json, i})
	}
	for rel, i in drafts.relationships {
		_, has_id := rel.id.?
		if id_span, ok := rel.id_span.?; has_id && ok {
			append(&declarations, Declaration{id_span[0], .Edge, i})
		}
	}
	slice.stable_sort_by(declarations[:], proc(a, b: Declaration) -> bool {return a.offset < b.offset})
	for d in declarations {
		switch d.kind {
		case .Element:
			declare_element(r, drafts.elements[d.index]) or_return
		case .Boundary:
			declare_boundary(r, drafts.boundaries[d.index]) or_return
		case .Json:
			draft := drafts.jsons[d.index]
			unique(r, draft.id, .Json, draft.span) or_return
		case .Edge:
			rel := drafts.relationships[d.index]
			unique(r, rel.id.?, .Edge, rel.id_span.?) or_return
		}
	}

	for id in in_order(r, r.elements.keys[:]) {
		publish(r, r.elements.values[id])
	}
	for id in in_order(r, r.boundaries.keys[:]) {
		state := r.boundaries.values[id]
		boundary := new(System_Boundary)
		boundary^ = {
			id         = state.id,
			label      = state.label.text,
			label_type = state.label.type,
			type       = .Rect,
			members    = make([dynamic]string),
			classes    = make([dynamic]string),
			styles     = make([dynamic]string),
		}
		shared.ordered_set(system_boundaries, state.id, boundary)
	}
	{
		json_ids := make([]string, len(drafts.jsons))
		by_id := make(map[string]^Draft_Json)
		for draft, i in drafts.jsons {
			json_ids[i] = draft.id
			by_id[draft.id] = draft
		}
		// The ids are unique by now: `unique` refused a second one.
		for id in in_order(r, json_ids) {
			draft := by_id[id]
			node := new(Usecase_Json_Node)
			node^ = {
				id             = draft.id,
				value          = draft.value,
				property_order = draft.property_order,
				classes        = slice.clone_to_dynamic(draft.classes),
				styles         = make([dynamic]string),
			}
			shared.ordered_set(model.json_nodes, draft.id, node)
		}
	}

	anonymous := 0
	related :: proc(kind: Symbol_Kind) -> bool {
		return kind == .Actor || kind == .Usecase || kind == .Json
	}
	for &draft in drafts.relationships {
		source := draft.source
		target := draft.target
		type := draft.type
		source_kind := endpoint(r, source) or_return
		target_kind := endpoint(r, target) or_return
		if !related(source_kind) {
			return nil, conflict(
				r,
				strings.concatenate({"Relationship source '", source.id, "' cannot be ", SYMBOL_KIND_NAMES[source_kind]}),
				source.span,
				r.symbols[source.id].span,
			)
		}
		if !related(target_kind) {
			return nil, conflict(
				r,
				strings.concatenate({"Relationship target '", target.id, "' cannot be ", SYMBOL_KIND_NAMES[target_kind]}),
				target.span,
				r.symbols[target.id].span,
			)
		}
		if (type == .Include || type == .Extend) && (source_kind != .Usecase || target_kind != .Usecase) {
			return nil, fail(r, strings.concatenate({RELATIONSHIP_TYPE_NAMES[type], " relationship requires use-case endpoints"}), draft.span)
		}
		if type == .Generalization && (source_kind == .Json || source_kind != target_kind) {
			return nil, fail(r, "Generalization requires actor-to-actor or use-case-to-use-case endpoints", draft.span)
		}
		if type == .Association && (source_kind == .Json || target_kind == .Json) && int(draft.arrow_type) > 2 {
			return nil, fail(
				r,
				strings.concatenate(
					{
						"JSON relationship '",
						source.id,
						"' to '",
						target.id,
						"' permits only point, reversed-point, or markerless solid association",
					},
				),
				draft.span,
			)
		}
		id, explicit := draft.id.?
		if !explicit {
			id = strings.concatenate({"edge-", shared.js_int(anonymous)})
			anonymous += 1
		}
		relationship := new(Relationship)
		relationship^ = {
			id          = id,
			explicit_id = explicit && id != "",
			source      = source.id,
			target      = target.id,
			type        = type,
			arrow_type  = draft.arrow_type,
			minlen      = draft.minlen,
			classes     = make([dynamic]string),
			styles      = make([dynamic]string),
			animate     = false,
		}
		if label, ok := draft.label.?; ok {
			relationship.label = label.text
			relationship.label_type = label.type
		}
		append(&model.relationships, relationship)
		r.edges[id] = relationship
	}

	// The relationships may have added use cases; put all elements back in the order of first mention.
	{
		declared_actors := actors.values
		declared_use_cases := use_cases.values
		actors.keys = make([dynamic]string)
		actors.values = make(map[string]^Actor)
		use_cases.keys = make([dynamic]string)
		use_cases.values = make(map[string]^Use_Case)
		for id in in_order(r, r.elements.keys[:]) {
			if actor, ok := declared_actors[id]; ok {
				shared.ordered_set(actors, id, actor)
			} else if use_case, found := declared_use_cases[id]; found {
				shared.ordered_set(use_cases, id, use_case)
			} else {
				publish(r, r.elements.values[id])
			}
		}
	}

	for m in drafts.metadata {
		target := m.target
		origin, known := r.symbols[target]
		if !known {
			inferred, has := infer_kind(m.properties).?
			return nil, fail(
				r,
				strings.concatenate(
					{"Metadata target '", target, "' is unresolved", has ? strings.concatenate({" (metadata implies ", inferred, ")"}) : ""},
				),
				m.span,
			)
		}
		kind := origin.kind
		if kind == .Actor || kind == .Usecase {
			element_metadata(r, r.elements.values[target], m.properties, true) or_return
		} else if kind == .Edge {
			statement := m.statement
			statement.kind = .Edge_Metadata
			edges := make([]Edge_Occurrence, 1)
			edges[0] = {
				id       = target,
				span     = statement.span,
				id_span  = m.span,
				metadata = statement.metadata,
			}
			statement.edges = edges
			statement.nodes = nil
		}
		boundary, _ := shared.ordered_get(r.boundaries, target)
		edge := r.edges[target]
		if kind == .Actor || kind == .Usecase {
			continue
		}
		for property in m.properties {
			key := property.key
			text, is_string := property.value.(string)
			flag, is_bool := property.value.(bool)
			if kind == .Boundary && boundary != nil && key == "type" && is_string && (text == "rect" || text == "package") {
				boundary.type = text == "rect" ? .Rect : .Package
			} else if kind == .Edge && edge != nil && key == "animate" && is_bool {
				edge.animate = flag
			} else if kind == .Edge && edge != nil && key == "animation" && is_string && (text == "fast" || text == "slow") {
				edge.animation = text == "fast" ? .Fast : .Slow
				edge.animate = true
			} else {
				invalid(r, target, SYMBOL_KIND_NAMES[kind], property) or_return
			}
		}
	}
	for relationship in model.relationships {
		if relationship.animation != nil {
			relationship.animate = true
		}
	}

	for id in r.elements.keys {
		state := r.elements.values[id]
		if state.kind == .Actor {
			actor_type, has_type := state.actor_type.?
			if truthy(state.icon) && has_type && actor_type != .Normal {
				return nil, fail(
					r,
					strings.concatenate({"Actor '", state.id, "' cannot combine icon with type '", ACTOR_TYPE_NAMES[actor_type], "'"}),
					state.span,
				)
			}
			if (state.business.? or_else false) && (truthy(state.icon) || (has_type && actor_type == .Awesome)) {
				return nil, fail(r, strings.concatenate({"Business actor '", state.id, "' must use normal or hollow geometry"}), state.span)
			}
		} else if shape, ok := state.shape.?; ok && shape == .Rect && (state.business.? or_else false) {
			return nil, fail(r, strings.concatenate({"Rectangular use case '", state.id, "' cannot be a business use case"}), state.span)
		}
		publish(r, state)
	}

	{
		sorted := slice.clone(drafts.elements[:])
		slice.stable_sort_by(sorted, proc(a, b: ^Draft_Element) -> bool {return a.span[0] < b.span[0]})
		for draft in sorted {
			if draft.parent == nil || draft.parent.id == "" {
				continue
			}
			members := &r.boundaries.values[draft.parent.id].members
			if !slice.contains(members[:], draft.id) {
				append(members, draft.id)
			}
		}
	}
	for id in r.boundaries.keys {
		state := r.boundaries.values[id]
		boundary := system_boundaries.values[id]
		boundary.type = state.type.? or_else .Rect
		boundary.members = state.members
		boundary.classes = slice.clone_to_dynamic(state.classes[:])
	}

	notes := 0
	for draft in drafts.notes {
		origin, known := r.symbols[draft.target]
		if !known {
			return nil, fail(r, strings.concatenate({"Note target '", draft.target, "' is unresolved"}), draft.span)
		}
		if origin.kind != .Actor && origin.kind != .Usecase {
			return nil, conflict(
				r,
				strings.concatenate({"Note target '", draft.target, "' must be an actor or use case, not ", SYMBOL_KIND_NAMES[origin.kind]}),
				draft.span,
				origin.span,
			)
		}
		id := strings.concatenate({"note-", shared.js_int(notes)})
		notes += 1
		note := new(Usecase_Note)
		note^ = {
			id         = id,
			target     = draft.target,
			label      = draft.label.text,
			label_type = draft.label.type,
		}
		shared.ordered_set(model.notes, id, note)
	}

	for definition in drafts.class_defs {
		for id in definition.ids {
			class_def := new(Class_Def)
			class_def^ = {
				id     = id,
				styles = slice.clone_to_dynamic(definition.styles),
			}
			shared.ordered_set(model.class_defs, id, class_def)
		}
	}
	for assignment in drafts.classes {
		for target in assignment.targets {
			classes, _ := stylable(r, target.id, target.span) or_return
			push_unique(classes, assignment.classes)
		}
	}
	for assignment in drafts.styles {
		_, styles := stylable(r, assignment.target, assignment.span) or_return
		append(styles, ..assignment.styles)
	}

	if direction, ok := drafts.direction.?; ok {
		model.direction = direction
	}
	model.title = title
	model.acc_title = drafts.acc_title
	model.acc_description = drafts.acc_description
	model.acc_descr = common.collapse_indents(drafts.acc_description)
	model.source = src
	model.header_span = header_span
	model.statements = statements
	return model, nil
}
