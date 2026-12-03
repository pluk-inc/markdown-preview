// Port of src/diagrams/state/graph.ts.
package diagram_state

import "core:strings"
import shared "../../shared"

// The keys that a node has only sometimes: `Object.assign` copies a key that the node has, also
// when its value is undefined, and leaves the others.
State_Node_Key :: enum u8 {
	Parent_Id,
	Position,
	Note_For,
	Color_Index,
}

State_Node :: struct {
	id:                  string,
	// rect, rectWithTitle, stateStart, stateEnd, choice, fork, join, divider, roundedWithTitle, note or noteGroup.
	shape:               Maybe(string),
	label:               Maybe(string),
	description:         []string,
	css_classes:         string,
	css_compiled_styles: []string,
	css_styles:          []string,
	type:                Maybe(string),
	is_group:            bool,
	parent_id:           Maybe(string),
	// The direction inside a composite: its last `direction` statement, or TB.
	dir:                 Maybe(string),
	position:            Maybe(string),
	note_for:            Maybe(string),
	color_index:         Maybe(int),
	keys:                bit_set[State_Node_Key],
}

// Labels are markdown throughout, as in Mermaid.
State_Edge :: struct {
	id:      string,
	start:   string,
	end:     string,
	label:   string,
	classes: string,
	// "dashed", or none.
	pattern: Maybe(string),
}

State_Graph :: struct {
	nodes: [dynamic]^State_Node,
	edges: [dynamic]State_Edge,
}

@(private = "file")
Draft :: struct {
	shape:       Maybe(string),
	description: Description,
	css_classes: string,
	css_styles:  []string,
	type:        Maybe(string),
	dir:         Maybe(string),
	color_index: Maybe(int),
}

@(private = "file")
Frame :: struct {
	item: ^State_Stmt,
	doc:  ^[dynamic]Stmt,
	at:   int,
	alt:  bool,
}

@(private = "file")
direction :: proc(doc: ^[dynamic]Stmt) -> string {
	dir := "TB"
	for item in doc {
		if d, ok := item.(^Direction_Stmt); ok {
			dir = d.value
		}
	}
	return dir
}

// `description.length`: of the text in UTF-16 units, or of the list.
@(private = "file")
description_length :: proc(d: Description) -> int {
	switch v in d {
	case string:
		return shared.utf16_len(v)
	case []string:
		return len(v)
	}
	return 0
}

// `[a, b].flat()`, where each is a text or a list.
@(private = "file")
flat :: proc(parts: ..Description) -> []string {
	out := make([dynamic]string)
	for part in parts {
		switch v in part {
		case string:
			append(&out, v)
		case []string:
			append(&out, ..v)
		}
	}
	return out[:]
}

// What the upstream's closures share.
@(private = "file")
Builder :: struct {
	states:    map[string]^State_Stmt,
	classes:   map[string]^State_Class_Def,
	nodes:     [dynamic]^State_Node,
	edges:     [dynamic]State_Edge,
	by_id:     map[string]^State_Node,
	drafts:    map[string]^Draft,
	slots:     map[string]Maybe(int),
	counter:   int,
	next_slot: int,
	// The style declarations copied onto nodes so far, and the error when they pass the limit.
	copies:    int,
	err:       ^shared.Error,
}

// A state that carries a class gets a copy of the declarations of the class at each of its
// occurrences, so a short text can ask for a billion copies. Past this many the diagram is
// refused; the upstream has no such limit, and no diagram that a person writes comes near it.
@(private = "file")
MAX_STYLE_COPIES :: 1_000_000

@(private = "file")
insert :: proc(g: ^Builder, node: ^State_Node) {
	// The two literal ids are what DOMPurify leaves of `<<fork>>` and `<<choice>>` in Mermaid; kept for parity.
	if node.id == "" || node.id == "</join></fork>" || node.id == "</choice>" {
		return
	}
	if node.css_classes != "" {
		// One copy, however many classes: a state named in a class statement many times has a long list.
		compiled: [dynamic]string
		has_compiled := false
		for name in strings.split(node.css_classes, " ") {
			def := g.classes[name] or_else nil
			if def == nil {
				continue
			}
			g.copies += len(def.styles) + (has_compiled ? 0 : len(node.css_compiled_styles))
			if g.copies > MAX_STYLE_COPIES {
				if g.err == nil {
					g.err = shared.new_error("State diagram applies too many style declarations.", .Limit, {type = "state"})
				}
				return
			}
			if !has_compiled {
				compiled = make([dynamic]string)
				append(&compiled, ..node.css_compiled_styles)
				has_compiled = true
			}
			append(&compiled, ..def.styles[:])
		}
		if has_compiled {
			node.css_compiled_styles = compiled[:]
		}
	}
	existing := g.by_id[node.id] or_else nil
	if existing != nil {
		parent_id := node.parent_id
		if parent_id == nil {
			parent_id = existing.parent_id
		}
		// Object.assign(existing, node)
		existing.id = node.id
		existing.shape = node.shape
		existing.label = node.label
		existing.description = node.description
		existing.css_classes = node.css_classes
		existing.css_compiled_styles = node.css_compiled_styles
		existing.css_styles = node.css_styles
		existing.type = node.type
		existing.is_group = node.is_group
		existing.dir = node.dir
		if .Parent_Id in node.keys {
			existing.parent_id = node.parent_id
		}
		if .Position in node.keys {
			existing.position = node.position
		}
		if .Note_For in node.keys {
			existing.note_for = node.note_for
		}
		if .Color_Index in node.keys {
			existing.color_index = node.color_index
		}
		existing.keys += node.keys
		if parent_id != nil {
			existing.parent_id = parent_id
			existing.keys += {.Parent_Id}
		}
	} else {
		g.by_id[node.id] = node
		append(&g.nodes, node)
	}
}

@(private = "file")
visit :: proc(g: ^Builder, parent: ^State_Stmt, item: ^State_Stmt, alt: bool) {
	id := item.id
	if id == "root" {
		return
	}
	known := g.states[id] or_else nil
	class_str := ""
	styles: []string
	if known != nil {
		if known.classes != nil {
			class_str = strings.join(known.classes[:], " ")
		}
		if known.styles != nil {
			styles = known.styles[:]
		}
	}

	draft := g.drafts[id] or_else nil
	if draft == nil {
		shape: Maybe(string) = "rect"
		if start, ok := item.start.?; ok {
			shape = start ? "stateStart" : "stateEnd"
		}
		if t, ok := item.type.?; !ok || t != "default" {
			shape = item.type
		}
		draft = new_clone(
			Draft {
				shape = shape,
				description = id,
				css_classes = strings.concatenate({class_str, " statediagram-state"}),
				css_styles = styles,
			},
		)
		g.drafts[id] = draft
	}

	truthy := false
	switch v in item.description {
	case string:
		truthy = v != ""
	case []string:
		truthy = true
	}
	if truthy {
		if list, is_list := draft.description.([]string); is_list {
			draft.shape = "rectWithTitle"
			draft.description = flat(list, item.description)
		} else if description_length(draft.description) > 0 {
			draft.shape = "rectWithTitle"
			text := draft.description.(string)
			draft.description = text == id ? flat(item.description) : flat(text, item.description)
		} else {
			draft.shape = "rect"
			if list, ok := item.description.([]string); ok {
				draft.description = flat(list)
			} else {
				draft.description = item.description
			}
		}
	}
	if description_length(draft.description) == 1 && (draft.shape.? or_else "") == "rectWithTitle" {
		draft.shape = (draft.type.? or_else "") == "group" ? "roundedWithTitle" : "rect"
	}

	if (draft.type.? or_else "") == "" && item.doc != nil {
		draft.type = "group"
		draft.dir = direction(item.doc)
		draft.shape = (item.type.? or_else "") == "divider" ? "divider" : "roundedWithTitle"
		// A container takes the next palette slot unless it is a region, which shares its composite's.
		if (draft.shape.? or_else "") == "divider" && parent != nil && parent.id in g.slots {
			draft.color_index = g.slots[parent.id]
		} else {
			slot := g.next_slot
			g.next_slot += 1
			draft.color_index = shared.js_trim(class_str) != "" || len(styles) > 0 ? nil : slot
		}
		g.slots[id] = draft.color_index
		draft.css_classes = strings.concatenate({draft.css_classes, " statediagram-cluster ", alt ? "statediagram-cluster-alt" : ""})
	}

	node := new(State_Node)
	label: Maybe(string)
	description: []string
	switch v in draft.description {
	case string:
		label = v
	case []string:
		if len(v) > 0 {
			label = v[0]
			description = v[1:]
		}
	}
	type := draft.type
	node^ = {
		id                  = id,
		shape               = draft.shape,
		label               = label,
		description         = description,
		css_classes         = draft.css_classes,
		css_compiled_styles = nil,
		css_styles          = draft.css_styles,
		type                = type,
		is_group            = (type.? or_else "") == "group",
		dir                 = draft.dir,
		color_index         = draft.color_index,
		keys                = {.Color_Index},
	}
	if (node.shape.? or_else "") == "divider" {
		node.label = ""
	}
	if parent != nil && parent.id != "root" {
		node.parent_id = parent.id
		node.keys += {.Parent_Id}
	}

	note := item.note
	if note == nil {
		insert(g, node)
		return
	}
	// Mermaid puts each note in a group of its own, named after the state. The port keeps that
	// group in the model and lays the note out beside its state instead.
	aside :: proc(note: ^State_Note, aside_id: string, shape: string, css_classes: string, is_group: bool) -> ^State_Node {
		n := new(State_Node)
		n^ = {
			id          = aside_id,
			shape       = shape,
			label       = note.text,
			css_classes = css_classes,
			type        = is_group ? "group" : "node",
			is_group    = is_group,
			position    = note.position,
			keys        = {.Position},
		}
		return n
	}
	note_node := aside(note, strings.concatenate({id, "----note-", shared.js_int(g.counter)}), "note", "statediagram-note", false)
	g.counter += 1
	note_node.parent_id = strings.concatenate({id, "----parent"})
	note_node.note_for = id
	note_node.keys += {.Parent_Id, .Note_For}
	insert(g, aside(note, note_node.parent_id.?, "noteGroup", draft.css_classes, true))
	insert(g, note_node)
	insert(g, node)
	left := (note.position.? or_else "") == "left of"
	from := left ? note_node.id : id
	to := left ? id : note_node.id
	append(&g.edges, State_Edge{id = strings.concatenate({from, "-", to}), start = from, end = to, label = "", classes = "transition note-edge", pattern = "dashed"})
}

// Mermaid's dataFetcher: walks the documents and resolves them into the nodes and edges that are drawn.
build_state_graph :: proc(
	root_doc: ^[dynamic]Stmt,
	states: map[string]^State_Stmt,
	classes: map[string]^State_Class_Def,
) -> (
	graph: State_Graph,
	err: ^shared.Error,
) {
	g := Builder {
		states  = states,
		classes = classes,
		nodes   = make([dynamic]^State_Node),
		edges   = make([dynamic]State_Edge),
		by_id   = make(map[string]^State_Node),
		drafts  = make(map[string]^Draft),
		slots   = make(map[string]Maybe(int)),
	}

	stack := make([dynamic]Frame)
	append(&stack, Frame{item = nil, doc = root_doc, at = 0, alt = true})
	for len(stack) > 0 {
		if g.err != nil {
			return {}, g.err
		}
		frame := &stack[len(stack) - 1]
		if frame.at >= len(frame.doc) {
			pop(&stack)
			continue
		}
		item := frame.doc[frame.at]
		frame.at += 1
		parent := frame.item
		alt := frame.alt
		#partial switch v in item {
		case ^State_Stmt:
			visit(&g, parent, v, alt)
			if v.doc != nil {
				append(&stack, Frame{item = v, doc = v.doc, at = 0, alt = !alt})
			}
		case ^Relation_Stmt:
			visit(&g, parent, v.state1, alt)
			visit(&g, parent, v.state2, alt)
			append(
				&g.edges,
				State_Edge {
					id = strings.concatenate({"edge", shared.js_int(g.counter)}),
					start = v.state1.id,
					end = v.state2.id,
					label = v.description.? or_else "",
					classes = "transition",
				},
			)
			g.counter += 1
		}
	}

	for node in g.nodes {
		if node.is_group && len(node.description) > 0 {
			return {}, shared.new_error(
				strings.concatenate({"Group nodes can only have label. Remove the additional description for node [", node.id, "]"}),
				.Semantic,
				{type = "state"},
			)
		}
	}
	if g.err != nil {
		return {}, g.err
	}
	return {g.nodes, g.edges}, nil
}
