// Port of src/diagrams/wardley/model.ts.
package diagram_wardley

import "core:strings"
import shared "../../shared"
import common "../common"

Wardley_Model :: struct {
	using result: Wardley_Build_Result,
	title:        Maybe(string),
	acc_title:    Maybe(string),
	acc_descr:    Maybe(string),
}

// Values up to 1 are fractions; larger ones are already percentages.
@(private = "file")
to_percent :: proc(value: f64, ctx: string) -> (f64, ^shared.Error) {
	normalized := value <= 1 ? value * 100 : value
	if normalized < 0 || normalized > 100 {
		return 0, shared.new_error(
			strings.concatenate({ctx, " must be between 0-1 (decimal) or 0-100 (percentage). Received: ", shared.js_number(value)}),
			.Semantic,
			{type = "wardley"},
		)
	}
	return normalized, nil
}

@(private = "file")
to_coordinates :: proc(visibility: f64, evolution: f64, ctx: string) -> (x: f64, y: f64, err: ^shared.Error) {
	x = to_percent(evolution, strings.concatenate({ctx, " evolution"})) or_return
	y = to_percent(visibility, strings.concatenate({ctx, " visibility"})) or_return
	return
}

@(private = "file")
flow_from_port :: proc(port: Maybe(string)) -> Maybe(Flow) {
	p := port.? or_else ""
	return p == "+<>" ? .Bidirectional : p == "+<" ? .Backward : p == "+>" ? .Forward : nil
}

@(private = "file")
flow_from_arrow :: proc(arrow: Maybe(string)) -> (flow: Maybe(Flow), label: Maybe(string)) {
	a, ok := arrow.?
	if !ok || !strings.has_prefix(a, "+") {
		return
	}
	// `arrow.indexOf("'", 2)`: the first two characters are ASCII, so bytes count as units.
	end := -1
	if len(a) > 2 {
		if i := strings.index_byte(a[2:], '\''); i >= 0 {
			end = 2 + i
		}
	}
	if len(a) > 1 && a[1] == '\'' && end != -1 {
		label = a[2:end]
	}
	if strings.contains(a, "<>") {
		return .Bidirectional, label
	}
	if strings.contains(a, "<") {
		return .Backward, label
	}
	if strings.contains(a, ">") {
		return .Forward, label
	}
	return nil, label
}

@(private = "file")
offsets :: proc(label: Maybe(Label_Ast)) -> (Maybe(f64), Maybe(f64)) {
	l, ok := label.?
	if !ok {
		return nil, nil
	}
	sx: f64 = l.neg_x ? -1 : 1
	sy: f64 = l.neg_y ? -1 : 1
	return sx * l.offset_x, sy * l.offset_y
}

@(private = "file")
strategy_of :: proc(decorator: Maybe(string)) -> Maybe(Source_Strategy) {
	switch decorator.? or_else "" {
	case "build":
		return .Build
	case "buy":
		return .Buy
	case "outsource":
		return .Outsource
	case "market":
		return .Market
	}
	return nil
}

// Mermaid's populateDb: fills the builder from the syntax tree, in Mermaid's order.
populate :: proc(ast: ^Wardley_Ast, db: ^Wardley_Builder) -> ^shared.Error {
	if size, ok := ast.size.?; ok {
		set_size(db, size.width, size.height)
	}

	if evolution, ok := ast.evolution.?; ok {
		stages := make([]string, len(evolution))
		boundaries := make([dynamic]f64)
		for stage, i in evolution {
			if second, has_second := stage.second_name.?; has_second {
				stages[i] = strings.concatenate({shared.js_trim(stage.name), " / ", shared.js_trim(second)})
			} else {
				stages[i] = shared.js_trim(stage.name)
			}
		}
		for stage in evolution {
			if boundary, has_boundary := stage.boundary.?; has_boundary {
				append(&boundaries, boundary)
			}
		}
		set_axes(db, {stages = stages, stage_boundaries = boundaries[:]})
	}

	for anchor in ast.anchors {
		x, y := to_coordinates(anchor.visibility, anchor.evolution, strings.concatenate({`Anchor "`, anchor.name, `"`})) or_return
		add_node(db, {id = anchor.name, label = anchor.name, x = x, y = y, class_name = "anchor"}, false)
	}

	for component in ast.components {
		x, y := to_coordinates(component.visibility, component.evolution, strings.concatenate({`Component "`, component.name, `"`})) or_return
		label_offset_x, label_offset_y := offsets(component.label)
		add_node(
			db,
			{
				id = component.name,
				label = component.name,
				x = x,
				y = y,
				class_name = "component",
				label_offset_x = label_offset_x,
				label_offset_y = label_offset_y,
				inertia = component.inertia,
				source_strategy = strategy_of(component.decorator),
			},
			true,
		)
	}

	for note in ast.notes {
		x, y := to_coordinates(note.visibility, note.evolution, strings.concatenate({`Note "`, note.text, `"`})) or_return
		add_note(db, {text = note.text, x = x, y = y})
	}

	for pipeline in ast.pipelines {
		parent := get_node(db, pipeline.parent)
		if parent == nil || parent.y == nil {
			return shared.new_error(
				strings.concatenate({`Pipeline "`, pipeline.parent, `" must reference an existing component with coordinates.`}),
				.Semantic,
				{type = "wardley"},
			)
		}
		y := parent.y.?
		start_pipeline(db, pipeline.parent)
		for component in pipeline.components {
			id := strings.concatenate({pipeline.parent, "_", component.name})
			label_offset_x, label_offset_y := offsets(component.label)
			x := to_percent(component.evolution, strings.concatenate({`Pipeline component "`, component.name, `" evolution`})) or_return
			add_node(
				db,
				{
					id = id,
					label = component.name,
					x = x,
					y = y,
					class_name = "pipeline-component",
					label_offset_x = label_offset_x,
					label_offset_y = label_offset_y,
					inertia = nil,
					source_strategy = nil,
				},
				true,
			)
			add_pipeline_component(db, pipeline.parent, id)
		}
	}

	for link in ast.links {
		arrow := link.arrow.? or_else ""
		dashed := link.arrow != nil && (strings.contains(arrow, "-.->") || strings.contains(arrow, ".-."))
		from_arrow_flow, from_arrow_label := flow_from_arrow(link.arrow)
		flow := flow_from_port(link.from_port)
		if flow == nil {
			flow = flow_from_port(link.to_port)
		}
		if flow == nil {
			flow = from_arrow_flow
		}
		label := from_arrow_label
		if label == nil {
			label = link.link_label
		}
		add_link(db, {source = resolve_node_id(db, link.from), target = resolve_node_id(db, link.to), dashed = dashed, label = label, flow = flow})
	}

	for evolve in ast.evolves {
		node := get_node(db, evolve.component)
		if node != nil && node.y != nil {
			target_x := to_percent(evolve.target, strings.concatenate({`Evolve target for "`, evolve.component, `"`})) or_return
			add_trend(db, {node_id = evolve.component, target_x = target_x, target_y = node.y.?})
		}
	}

	if len(ast.annotations) > 0 {
		x, y := to_coordinates(ast.annotations[0].x, ast.annotations[0].y, "Annotations box") or_return
		set_annotations_box(db, x, y)
	}

	for annotation in ast.annotation {
		x, y := to_coordinates(annotation.x, annotation.y, strings.concatenate({"Annotation ", shared.js_number(annotation.number)})) or_return
		coordinates := make([]Wardley_Point, 1)
		coordinates[0] = {x, y}
		add_annotation(db, {number = annotation.number, coordinates = coordinates, text = annotation.text})
	}

	for accelerator in ast.accelerators {
		x, y := to_coordinates(accelerator.x, accelerator.y, strings.concatenate({`Accelerator "`, accelerator.name, `"`})) or_return
		add_accelerator(db, {name = accelerator.name, x = x, y = y})
	}

	for deaccelerator in ast.deaccelerators {
		x, y := to_coordinates(deaccelerator.x, deaccelerator.y, strings.concatenate({`Deaccelerator "`, deaccelerator.name, `"`})) or_return
		add_deaccelerator(db, {name = deaccelerator.name, x = x, y = y})
	}
	return nil
}

build_wardley :: proc(ast: ^Wardley_Ast, title: Maybe(string)) -> (model: ^Wardley_Model, err: ^shared.Error) {
	db := wardley_builder_make()
	populate(ast, db) or_return
	model = new(Wardley_Model)
	model.result = build(db) or_return
	model.title = title
	if t, ok := ast.title.?; ok && t != "" {
		model.title = t
	}
	if t, ok := ast.acc_title.?; ok && t != "" {
		model.acc_title = shared.js_trim_start(t)
	}
	if d, ok := ast.acc_descr.?; ok && d != "" {
		model.acc_descr = common.collapse_indents(d)
	}
	return
}
