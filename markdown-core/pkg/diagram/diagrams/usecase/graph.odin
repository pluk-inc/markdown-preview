// Port of src/diagrams/usecase/graph.ts.
package diagram_usecase

import "core:strings"
import shared "../../shared"

Json_Row :: struct {
	// Blank on the second and later values of an array.
	key:            string,
	// The key again, for every row.
	accessible_key: string,
	value:          string,
}

// Mermaid's shape names.
Graph_Shape :: enum u8 {
	Usecase_Actor,
	Usecase_Actor_Hollow,
	Usecase_Actor_Awesome,
	Usecase_Actor_Icon,
	Usecase_Ellipse,
	Usecase_Business,
	Rect,
	Note,
	Usecase_Json_Table,
	Usecase_System_Boundary,
}

GRAPH_SHAPE_NAMES := [Graph_Shape]string {
	.Usecase_Actor           = "usecaseActor",
	.Usecase_Actor_Hollow    = "usecaseActorHollow",
	.Usecase_Actor_Awesome   = "usecaseActorAwesome",
	.Usecase_Actor_Icon      = "usecaseActorIcon",
	.Usecase_Ellipse         = "usecaseEllipse",
	.Usecase_Business        = "usecaseBusiness",
	.Rect                    = "rect",
	.Note                    = "note",
	.Usecase_Json_Table      = "usecaseJsonTable",
	.Usecase_System_Boundary = "usecaseSystemBoundary",
}

Usecase_Graph_Node :: struct {
	id:                  string,
	label:               string,
	label_type:          Label_Type,
	shape:               Graph_Shape,
	is_group:            bool,
	padding:             f64,
	css_classes:         string,
	css_styles:          []string,
	css_compiled_styles: []string,
	actor_type:          Maybe(Actor_Type),
	business:            Maybe(bool),
	icon:                Maybe(string),
	stereotype:          Maybe(string),
	parent_id:           Maybe(string),
	note_target:         Maybe(string),
	json_rows:           Maybe([]Json_Row),
	boundary_type:       Maybe(Boundary_Type),
}

// A relationship's type, or a note's connector.
Graph_Edge_Type :: enum u8 {
	Association,
	Include,
	Extend,
	Generalization,
	Note,
}

GRAPH_EDGE_TYPE_NAMES := [Graph_Edge_Type]string {
	.Association    = "association",
	.Include        = "include",
	.Extend         = "extend",
	.Generalization = "generalization",
	.Note           = "note",
}

Usecase_Graph_Edge :: struct {
	id:                  string,
	start:               string,
	end:                 string,
	relationship_type:   Graph_Edge_Type,
	dotted:              bool, // the upstream's pattern: 'dotted', or 'solid'
	arrow_type_start:    string,
	arrow_type_end:      string,
	label:               Maybe(string),
	label_type:          Maybe(Label_Type),
	classes:             string,
	style:               []string,
	css_compiled_styles: []string,
	animate:             bool,
	animation:           Maybe(Animation),
	minlen:              f64,
	explicit_id:         bool,
	// The dotted line from a note to what it is about.
	internal:            bool,
}

Usecase_Graph :: struct {
	nodes: [dynamic]Usecase_Graph_Node,
	edges: [dynamic]Usecase_Graph_Edge,
}

@(private = "file")
ACTOR_SHAPES := [Actor_Type]Graph_Shape {
	.Normal  = .Usecase_Actor,
	.Hollow  = .Usecase_Actor_Hollow,
	.Awesome = .Usecase_Actor_Awesome,
	.Icon    = .Usecase_Actor_Icon,
}

// Start and end markers for each arrow type, in the order of the Arrow enum.
@(private = "file")
MARKERS := [Arrow][2]string {
	.SOLID_ARROW           = {"none", "arrow_point"},
	.BACK_ARROW            = {"arrow_point", "none"},
	.LINE_SOLID            = {"none", "none"},
	.CIRCLE_ARROW          = {"none", "arrow_circle"},
	.CROSS_ARROW           = {"none", "arrow_cross"},
	.CIRCLE_ARROW_REVERSED = {"arrow_circle", "none"},
	.CROSS_ARROW_REVERSED  = {"arrow_cross", "none"},
}

@(private = "file")
scalar :: proc(value: shared.Yaml_Value) -> string {
	switch v in value {
	case string:
		return v
	case shared.Yaml_Null:
		return "null"
	case bool:
		return v ? "true" : "false"
	case f64:
		return shared.js_number(v)
	case shared.Yaml_Array, ^shared.Yaml_Object:
	}
	// `String(undefined)`: a key that the object does not have.
	return "undefined"
}

@(private = "file")
Pending :: struct {
	value:   shared.Yaml_Value,
	// The last step of its path in the list of steps, or -1 for the root.
	step:    int,
	order:   ^Json_Order,
	// The upstream's `undefined`, which `value` cannot hold.
	missing: bool,
}

// One step of the path of a value: a key of an object, or an index of an array. The upstream
// gives each value its path as a string. Here a path becomes a string when a row needs it: a
// string for each level of a deep value took more than a gigabyte.
@(private = "file")
Step :: struct {
	parent: int,
	key:    string,
	// -1 for a key.
	index:  int,
}

// `${path}[${i}]` for an index, and `path ? `${path}.${key}` : key` for a key, from the root.
@(private = "file")
path_text :: proc(steps: []Step, last: int, chain: ^[dynamic]int) -> string {
	clear(chain)
	size := 0
	for at := last; at >= 0; at = steps[at].parent {
		append(chain, at)
		size += steps[at].index >= 0 ? 8 : len(steps[at].key) + 1
	}
	b := strings.builder_make(0, size)
	#reverse for at in chain {
		step := steps[at]
		if step.index >= 0 {
			strings.write_byte(&b, '[')
			strings.write_int(&b, step.index)
			strings.write_byte(&b, ']')
		} else {
			if strings.builder_len(b) > 0 {
				strings.write_byte(&b, '.')
			}
			strings.write_string(&b, step.key)
		}
	}
	return strings.to_string(b)
}

// One row for each leaf of a JSON object, depth first in the order the keys were written.
// Nesting is kept on a stack of its own, so depth is limited by memory and not by the call stack.
flatten_json_rows :: proc(value: ^shared.Yaml_Object, property_order: ^Json_Order) -> []Json_Row {
	rows := make([dynamic]Json_Row)
	stack := make([dynamic]Pending)
	append(&stack, Pending{value = value, step = -1, order = property_order})
	children := make([dynamic]Pending)
	steps := make([dynamic]Step)
	chain := make([dynamic]int)
	for len(stack) > 0 {
		current := pop(&stack)
		clear(&children)
		order := current.order
		if current.missing {
			path := path_text(steps[:], current.step, &chain)
			append(&rows, Json_Row{key = path, accessible_key = path, value = "undefined"})
			continue
		}
		#partial switch v in current.value {
		case shared.Yaml_Array:
			if len(v) == 0 {
				path := path_text(steps[:], current.step, &chain)
				append(&rows, Json_Row{key = path, accessible_key = path, value = "[]"})
			} else {
				leaves := true
				for item in v {
					switch _ in item {
					case shared.Yaml_Array, ^shared.Yaml_Object:
						leaves = false
					case shared.Yaml_Null, bool, f64, string:
					}
				}
				if leaves {
					path := path_text(steps[:], current.step, &chain)
					for item, i in v {
						append(&rows, Json_Row{key = i == 0 ? path : "", accessible_key = path, value = scalar(item)})
					}
				} else {
					items: []Json_Order_Item
					if order != nil && !order.object {
						items = order.items[:]
					}
					for item, i in v {
						child: ^Json_Order
						if len(items) > 0 && items[0].index == i {
							child = items[0].order
							items = items[1:]
						}
						append(&children, Pending{value = item, step = len(steps), order = child})
						append(&steps, Step{parent = current.step, index = i})
					}
				}
			}
		case ^shared.Yaml_Object:
			keys: []string
			if order != nil && order.object {
				keys = order.keys[:]
			} else {
				order = nil
				object_keys := make([]string, len(v.entries))
				for entry, i in shared.yaml_entries(v) {
					object_keys[i] = entry.key
				}
				keys = object_keys
			}
			if len(keys) == 0 {
				path := path_text(steps[:], current.step, &chain)
				append(&rows, Json_Row{key = path, accessible_key = path, value = "{}"})
			}
			for key in keys {
				child, has := shared.yaml_get(v, key)
				append(
					&children,
					Pending{value = child, missing = !has, step = len(steps), order = order != nil ? order.members[key] : nil},
				)
				append(&steps, Step{parent = current.step, key = key, index = -1})
			}
		case:
			path := path_text(steps[:], current.step, &chain)
			append(&rows, Json_Row{key = path, accessible_key = path, value = scalar(current.value)})
		}
		#reverse for child in children {
			append(&stack, child)
		}
	}
	return rows[:]
}

// `[...].filter(Boolean).join(' ')`.
@(private = "file")
class_list :: proc(names: ..string) -> string {
	b := strings.builder_make()
	for name in names {
		if name == "" {
			continue
		}
		if strings.builder_len(b) > 0 {
			strings.write_byte(&b, ' ')
		}
		strings.write_string(&b, name)
	}
	return strings.to_string(b)
}

@(private = "file")
markers :: proc(relationship: ^Relationship) -> [2]string {
	if relationship.type == .Generalization {
		return {"none", "extension"}
	}
	if relationship.type != .Association {
		return MARKERS[.SOLID_ARROW]
	}
	return MARKERS[relationship.arrow_type]
}

// A later class wins a property but keeps the place the property first took.
@(private = "file")
compiled :: proc(model: ^Usecase_Model, class_names: []string) -> []string {
	keys := make([dynamic]string)
	values := make(map[string]string)
	for i in -1 ..< len(class_names) {
		name := i < 0 ? "default" : class_names[i]
		definition, ok := shared.ordered_get(model.class_defs, name)
		if !ok {
			continue
		}
		for raw in definition.styles {
			style := shared.js_trim(raw)
			colon := strings.index_byte(style, ':')
			property := shared.js_trim(colon == -1 ? style : style[:colon])
			if property != "" {
				if !(property in values) {
					append(&keys, property)
				}
				values[property] = style
			}
		}
	}
	out := make([]string, len(keys))
	for key, i in keys {
		out[i] = values[key]
	}
	return out
}

@(private = "file")
truthy :: proc(value: Maybe(string)) -> Maybe(string) {
	s, ok := value.?
	return ok && s != "" ? value : nil
}

// Resolves a parsed use case diagram into what is drawn: every actor, use case, note, JSON table
// and boundary as a node with its class styles, and every relationship and note connector as an
// edge with its markers. Ports getData from Mermaid's use case DB.
build_usecase_graph :: proc(model: ^Usecase_Model) -> Usecase_Graph {
	nodes := make([dynamic]Usecase_Graph_Node)
	edges := make([dynamic]Usecase_Graph_Edge)

	for id in model.actors.keys {
		actor := model.actors.values[id]
		classes := make([dynamic]string)
		append(
			&classes,
			"default",
			"usecase-actor",
			strings.concatenate({"usecase-actor-", ACTOR_TYPE_NAMES[actor.type]}),
			actor.business ? "usecase-business" : "",
		)
		append(&classes, ..actor.classes[:])
		append(
			&nodes,
			Usecase_Graph_Node {
				id = actor.id,
				label = actor.label,
				label_type = actor.label_type,
				shape = ACTOR_SHAPES[actor.type],
				is_group = false,
				padding = 10,
				css_classes = class_list(..classes[:]),
				css_styles = actor.styles[:],
				css_compiled_styles = compiled(model, actor.classes[:]),
				actor_type = actor.type,
				business = actor.business,
				icon = truthy(actor.icon),
				stereotype = truthy(actor.stereotype),
				parent_id = truthy(actor.parent_id),
			},
		)
	}
	for id in model.use_cases.keys {
		use_case := model.use_cases.values[id]
		ellipse := use_case.shape == .Ellipse
		classes := make([dynamic]string)
		append(
			&classes,
			"default",
			"usecase-element",
			strings.concatenate({"usecase-", USE_CASE_SHAPE_NAMES[use_case.shape]}),
			use_case.business ? "usecase-business" : "",
		)
		append(&classes, ..use_case.classes[:])
		append(
			&nodes,
			Usecase_Graph_Node {
				id = use_case.id,
				label = use_case.label,
				label_type = use_case.label_type,
				shape = !ellipse ? .Rect : use_case.business ? .Usecase_Business : .Usecase_Ellipse,
				is_group = false,
				padding = ellipse ? 20 : 10,
				css_classes = class_list(..classes[:]),
				css_styles = use_case.styles[:],
				css_compiled_styles = compiled(model, use_case.classes[:]),
				business = use_case.business,
				stereotype = truthy(use_case.stereotype),
				parent_id = truthy(use_case.parent_id),
			},
		)
	}
	for id in model.notes.keys {
		note := model.notes.values[id]
		append(
			&nodes,
			Usecase_Graph_Node {
				id = note.id,
				label = note.label,
				label_type = note.label_type,
				shape = .Note,
				is_group = false,
				padding = 10,
				css_classes = "default usecase-note",
				css_styles = {},
				css_compiled_styles = compiled(model, {}),
				note_target = note.target,
			},
		)
	}
	for id in model.json_nodes.keys {
		json := model.json_nodes.values[id]
		classes := make([dynamic]string)
		append(&classes, "default", "usecase-json-table")
		append(&classes, ..json.classes[:])
		append(
			&nodes,
			Usecase_Graph_Node {
				id = json.id,
				label = json.id,
				label_type = .Text,
				shape = .Usecase_Json_Table,
				is_group = false,
				padding = 10,
				css_classes = class_list(..classes[:]),
				css_styles = json.styles[:],
				css_compiled_styles = compiled(model, json.classes[:]),
				json_rows = flatten_json_rows(json.value, json.property_order),
			},
		)
	}
	for id in model.system_boundaries.keys {
		boundary := model.system_boundaries.values[id]
		classes := make([dynamic]string)
		append(&classes, "default", "system-boundary", strings.concatenate({"system-boundary-", BOUNDARY_TYPE_NAMES[boundary.type]}))
		append(&classes, ..boundary.classes[:])
		append(
			&nodes,
			Usecase_Graph_Node {
				id = boundary.id,
				label = boundary.label,
				label_type = boundary.label_type,
				shape = .Usecase_System_Boundary,
				is_group = true,
				padding = 20,
				css_classes = class_list(..classes[:]),
				css_styles = boundary.styles[:],
				css_compiled_styles = compiled(model, boundary.classes[:]),
				boundary_type = boundary.type,
			},
		)
	}

	for relationship in model.relationships {
		semantic := relationship.type == .Include || relationship.type == .Extend
		ends := markers(relationship)
		animated := relationship.animate || relationship.animation != nil
		classes := make([dynamic]string)
		append(&classes, "default", "relationship", strings.concatenate({"relationship-", RELATIONSHIP_TYPE_NAMES[relationship.type]}))
		append(&classes, ..relationship.classes[:])
		if animated {
			animation := relationship.animation.? or_else .Fast
			append(&classes, strings.concatenate({"edge-animation-", ANIMATION_NAMES[animation]}))
		}
		edge := Usecase_Graph_Edge {
			id                  = relationship.id,
			start               = relationship.source,
			end                 = relationship.target,
			relationship_type   = Graph_Edge_Type(relationship.type),
			dotted              = semantic,
			arrow_type_start    = ends[0],
			arrow_type_end      = ends[1],
			classes             = class_list(..classes[:]),
			style               = relationship.styles[:],
			css_compiled_styles = compiled(model, relationship.classes[:]),
			animate             = relationship.animate,
			animation           = relationship.animation,
			minlen              = relationship.minlen,
			explicit_id         = relationship.explicit_id,
			internal            = false,
		}
		// Include and extend are labelled with their kind, whatever label the relationship carries.
		if semantic {
			edge.label = RELATIONSHIP_TYPE_NAMES[relationship.type]
			edge.label_type = .Text
		} else if relationship.type == .Association {
			if truthy(relationship.label) != nil {
				edge.label = relationship.label
			}
			if relationship.label_type != nil {
				edge.label_type = relationship.label_type
			}
		}
		append(&edges, edge)
	}
	for id in model.notes.keys {
		note := model.notes.values[id]
		append(
			&edges,
			Usecase_Graph_Edge {
				id = strings.concatenate({note.id, "-edge"}),
				start = note.id,
				end = note.target,
				relationship_type = .Note,
				dotted = true,
				arrow_type_start = "none",
				arrow_type_end = "none",
				classes = "default relationship relationship-note",
				style = {},
				css_compiled_styles = compiled(model, {}),
				animate = false,
				minlen = 1,
				explicit_id = false,
				internal = true,
			},
		)
	}
	return {nodes, edges}
}
