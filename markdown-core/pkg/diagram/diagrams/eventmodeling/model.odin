// Port of src/diagrams/eventmodeling/model.ts.
package diagram_eventmodeling

import "core:slice"
import "core:strings"
import shared "../../shared"
import common "../common"

Entity_Kind :: enum u8 {
	ui,
	processor,
	command,
	readmodel,
	event,
}

ENTITY_KIND_NAMES := [Entity_Kind]string {
	.ui        = "ui",
	.processor = "processor",
	.command   = "command",
	.readmodel = "readmodel",
	.event     = "event",
}

Lane_Group :: enum u8 {
	trigger,
	state,
	stream,
}

LANE_GROUP_NAMES := [Lane_Group]string {
	.trigger = "trigger",
	.state   = "state",
	.stream  = "stream",
}

Em_Lane :: struct {
	// Mermaid's ordering key: 0 for UI/Automation, 100 for Command/Read Model, 200 for Events,
	// and the next free number after those for each namespace.
	index:     f64,
	label:     string,
	group:     Lane_Group,
	namespace: Maybe(string),
}

Em_Box :: struct {
	// The frame number as written, such as "01".
	id:        string,
	kind:      Entity_Kind,
	entity:    string,
	name:      string,
	namespace: Maybe(string),
	reset:     bool,
	lane:      ^Em_Lane,
	// Example data from the frame or from the data block it refers to.
	data:      Maybe(string),
	data_type: Maybe(string),
}

Em_Relation :: struct {
	source: ^Em_Box,
	target: ^Em_Box,
}

Em_Note :: struct {
	frame:     string,
	text:      string,
	data_type: Maybe(string),
}

Em_Specification :: struct {
	frame: string,
	given: []string,
	when_: []string,
	then:  []string,
}

Event_Modeling_Model :: struct {
	title:          Maybe(string),
	acc_title:      Maybe(string),
	acc_descr:      Maybe(string),
	boxes:          []^Em_Box,
	// Sorted from top to bottom.
	lanes:          []^Em_Lane,
	relations:      []Em_Relation,
	notes:          []Em_Note,
	specifications: []Em_Specification,
	entities:       []string,
}

@(private = "file")
kind_of :: proc(name: string) -> (Entity_Kind, bool) {
	switch name {
	case "ui":
		return .ui, true
	case "pcr", "processor":
		return .processor, true
	case "rmo", "readmodel":
		return .readmodel, true
	case "cmd", "command":
		return .command, true
	case "evt", "event":
		return .event, true
	}
	return .event, false
}

// [first index, label, label prefix for a namespace]
@(private = "file")
GROUPS := [Lane_Group]struct {
	first:  f64,
	label:  string,
	prefix: string,
} {
	.trigger = {0, "UI/Automation", "UI/A: "},
	.state   = {100, "Command/Read Model", "C/RM: "},
	.stream  = {200, "Events", "Stream: "},
}

@(private = "file")
group_of :: proc(kind: Entity_Kind) -> Lane_Group {
	return kind == .ui || kind == .processor ? .trigger : kind == .event ? .stream : .state
}

// The text between the outer braces, without the indentation its lines share.
@(private = "file")
block_text :: proc(raw: string) -> string {
	open := strings.index_byte(raw, '{')
	close := strings.last_index_byte(raw, '}')
	inner := ""
	if open != -1 && close > open {
		inner = raw[open + 1:close]
	} else if open == -1 && shared.utf16_len(raw) >= 2 {
		// raw.slice(1, -1)
		inner = raw[shared.utf16_offset(raw, 1):shared.utf16_offset(raw, shared.utf16_len(raw) - 1)]
	}
	lines := strings.split(remove_cr(inner), "\n")
	from, to := 0, len(lines)
	for from < to && shared.js_trim(lines[from]) == "" {
		from += 1
	}
	for to > from && shared.js_trim(lines[to - 1]) == "" {
		to -= 1
	}
	kept := lines[from:to]
	indent := max(int)
	for line in kept {
		if shared.js_trim(line) == "" {
			continue
		}
		indent = min(indent, shared.utf16_len(line) - shared.utf16_len(shared.js_trim_start(line)))
	}
	out := make([]string, len(kept))
	for line, i in kept {
		cut := min(indent, shared.utf16_len(line))
		out[i] = shared.js_trim_end(line[shared.utf16_offset(line, cut):])
	}
	return strings.join(out, "\n")
}

// .replace(/\r/g, '')
@(private = "file")
remove_cr :: proc(text: string) -> string {
	if strings.index_byte(text, '\r') < 0 {
		return text
	}
	out, _ := strings.remove_all(text, "\r")
	return out
}

build_event_model :: proc(ast: ^Event_Model_Ast, title: Maybe(string)) -> (^Event_Modeling_Model, ^shared.Error) {
	ids := make(map[string]bool)
	for frame in ast.frames {
		if frame.name in ids {
			line := shared.locate(ast.source, shared.utf16_index(ast.source, frame.offset)).line
			return nil, shared.new_error(
				strings.concatenate({`Duplicate event modeling frame ID "`, frame.name, `" on line `, shared.js_int(line)}),
				.Semantic,
				{type = "eventmodeling", line = line},
			)
		}
		ids[frame.name] = true
	}

	data := make(map[string]string)
	for entity in ast.data_entities {
		if !(entity.name in data) {
			data[entity.name] = entity.data_block_value
		}
	}

	// One lane per group, and one more per namespace within a group.
	lane_of := make(map[string]^Em_Lane)
	lane_order := make([dynamic]^Em_Lane)
	next: [Lane_Group]Maybe(f64)
	lane :: proc(
		kind: Entity_Kind,
		namespace: Maybe(string),
		lane_of: ^map[string]^Em_Lane,
		lane_order: ^[dynamic]^Em_Lane,
		next: ^[Lane_Group]Maybe(f64),
	) -> ^Em_Lane {
		group := group_of(kind)
		ns, has_ns := namespace.?
		key := has_ns ? strings.concatenate({LANE_GROUP_NAMES[group], " ", ns}) : LANE_GROUP_NAMES[group]
		found, ok := lane_of[key]
		if !ok {
			g := GROUPS[group]
			index := g.first
			if has_ns {
				index = next[group].? or_else g.first + 1
				next[group] = index + 1
			}
			found = new(Em_Lane)
			found^ = {index, has_ns ? strings.concatenate({g.prefix, ns}) : g.label, group, namespace}
			lane_of[key] = found
			append(lane_order, found)
		}
		return found
	}

	boxes := make([dynamic]^Em_Box)
	relations := make([dynamic]Em_Relation)
	for &frame, index in ast.frames {
		// Only a two-part name has a namespace.
		parts := strings.split(frame.entity_identifier, ".")
		namespace: Maybe(string)
		if len(parts) == 2 {
			namespace = parts[0]
		}
		kind, _ := kind_of(frame.model_entity_type)
		text: Maybe(string)
		if inline, ok := frame.data_inline_value.?; ok {
			text = block_text(inline)
		}
		if reference, ok := frame.data_reference.?; ok {
			if block, found := data[reference]; found {
				text = block_text(block)
			}
		}
		box := new(Em_Box)
		box^ = {
			id        = frame.name,
			kind      = kind,
			entity    = frame.entity_identifier,
			name      = len(parts) == 2 ? parts[1] : frame.entity_identifier,
			namespace = namespace,
			reset     = frame.type == .EmResetFrame,
			lane      = lane(kind, namespace, &lane_of, &lane_order, &next),
			data      = text,
			data_type = frame.data_type,
		}
		append(&boxes, box)

		if len(frame.source_frames) > 0 {
			// Sources connect in frame order, and only frames that already have a box.
			for source in boxes {
				if slice.contains(frame.source_frames[:], source.id) {
					append(&relations, Em_Relation{source, box})
				}
			}
		} else if index > 0 && !box.reset {
			// Otherwise the nearest earlier frame in another lane feeds this one.
			for i := index - 1; i >= 0; i -= 1 {
				if boxes[i].lane != box.lane {
					append(&relations, Em_Relation{boxes[i], box})
					break
				}
			}
		}
	}

	names :: proc(statements: [dynamic]Em_Gwt_Statement) -> []string {
		out := make([]string, len(statements))
		for s, i in statements {
			out[i] = s.entity_identifier
		}
		return out
	}
	model := new(Event_Modeling_Model)
	model.title = title
	if t, ok := ast.title.?; ok {
		if value := common.title_value(t); value != "" {
			model.title = value
		}
	}
	if t, ok := ast.acc_title.?; ok && t != "" {
		model.acc_title = shared.js_trim_start(common.acc_title_value(t))
	}
	if d, ok := ast.acc_descr.?; ok && d != "" {
		model.acc_descr = common.collapse_indents(common.acc_descr_value(d))
	}
	model.boxes = boxes[:]
	lanes := lane_order[:]
	slice.stable_sort_by(lanes, proc(a, b: ^Em_Lane) -> bool {
		return a.index < b.index
	})
	model.lanes = lanes
	model.relations = relations[:]
	notes := make([]Em_Note, len(ast.note_entities))
	for note, i in ast.note_entities {
		notes[i] = {note.source_frame, block_text(note.data_block_value), note.data_type}
	}
	model.notes = notes
	specifications := make([]Em_Specification, len(ast.gwt_entities))
	for gwt, i in ast.gwt_entities {
		specifications[i] = {gwt.source_frame, names(gwt.given_statements), names(gwt.when_statements), names(gwt.then_statements)}
	}
	model.specifications = specifications
	model.entities = ast.model_entities[:]
	return model, nil
}
