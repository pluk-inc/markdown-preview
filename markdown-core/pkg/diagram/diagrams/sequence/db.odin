// Port of src/diagrams/sequence/db.ts.
package diagram_sequence

import "core:strings"
import shared "../../shared"

Seq_Db_Options :: struct {
	// The top-level `wrap` setting, which the `%%{wrap}%%` directive also sets.
	wrap:          Maybe(bool),
	// `sequence.wrap`.
	sequence_wrap: Maybe(bool),
}

// const RE_WRAP = /^:?wrap:/;
@(private = "file")
RE_WRAP :: proc(text: string) -> int {
	return wrap_prefix(text, "wrap:")
}

// const RE_NOWRAP = /^:?nowrap:/;
@(private = "file")
RE_NOWRAP :: proc(text: string) -> int {
	return wrap_prefix(text, "nowrap:")
}

// The length of `:?<word>` at the start of `text`, or -1.
@(private = "file")
wrap_prefix :: proc(text: string, word: string) -> int {
	at := strings.has_prefix(text, ":") ? 1 : 0
	return strings.has_prefix(text[at:], word) ? at + len(word) : -1
}

// const RE_WRAP_PREFIX = /^:?(?:no)?wrap:/;
// The length of its match at the start of `text`, or 0.
@(private = "file")
RE_WRAP_PREFIX :: proc(text: string) -> int {
	if n := RE_WRAP(text); n >= 0 {
		return n
	}
	return max(RE_NOWRAP(text), 0)
}

// const RE_BOX_FUNCTION = /^(?:rgba?|hsla?)\s*\(/;
// The length of its match, or -1.
@(private = "file")
RE_BOX_FUNCTION :: proc(str: string) -> int {
	i := 0
	if strings.has_prefix(str, "rgb") || strings.has_prefix(str, "hsl") {
		i = 3
	} else {
		return -1
	}
	if i < len(str) && str[i] == 'a' {
		i += 1
	}
	j := shared.skip_spaces(str, i)
	if j < len(str) && str[j] == '(' {
		return j + 1
	}
	// `a?` gives the `a` back when the rest does not match: `rgb` and then spaces is all.
	if i == 4 {
		j = shared.skip_spaces(str, 3)
		if j < len(str) && str[j] == '(' {
			return j + 1
		}
	}
	return -1
}

// const RE_LINE_TERMINATOR = /[\r\u2028\u2029]/;
@(private = "file")
RE_LINE_TERMINATOR :: proc(str: string) -> bool {
	return strings.contains_rune(str, '\r') || strings.contains_rune(str, '\u2028') || strings.contains_rune(str, '\u2029')
}

// const RE_WORD = /^\w*/;
@(private = "file")
RE_WORD :: proc(str: string) -> string {
	i := 0
	for i < len(str) && shared.is_word(rune(str[i])) {
		i += 1
	}
	return str[:i]
}

@(private = "file")
fail :: proc(message: string) -> ^shared.Error {
	return shared.new_error(message, .Semantic, {type = "sequence"})
}

@(private = "file")
extract_wrap :: proc(raw: string) -> Seq_Text {
	text := shared.js_trim(raw)
	wrap: Maybe(bool)
	if RE_WRAP(text) >= 0 {
		wrap = true
	} else if RE_NOWRAP(text) >= 0 {
		wrap = false
	}
	if wrap != nil {
		text = text[RE_WRAP_PREFIX(text):]
	}
	return {text = shared.js_trim(text), wrap = wrap}
}

// Splits a box line into a leading color and the rest, as Mermaid's
// /^((?:rgba?|hsla?)\s*\(.*\)|\w*)(.*)$/ does. `.` stops at a line terminator, so a line that
// holds one outside the gap before the parenthesis does not match at all.
@(private = "file")
split_box :: proc(str: string) -> (head: string, rest: string, ok: bool) {
	if fn := RE_BOX_FUNCTION(str); fn >= 0 {
		close := strings.last_index_byte(str, ')')
		if close >= fn {
			if RE_LINE_TERMINATOR(str[fn:]) {
				return "", "", false
			}
			return str[:close + 1], str[close + 1:], true
		}
	}
	if RE_LINE_TERMINATOR(str) {
		return "", "", false
	}
	word := RE_WORD(str)
	return word, str[len(word):], true
}

// `Object.entries` of a parsed JSON value, and `[...value].map((ch, i) => [String(i), ch])`
// of a string.
@(private = "file")
entries :: proc(value: shared.Yaml_Value) -> []shared.Yaml_Entry {
	#partial switch v in value {
	case string:
		out := make([dynamic]shared.Yaml_Entry)
		for i := 0; i < len(v); i += shared.width_at(v, i) {
			append(&out, shared.Yaml_Entry{shared.js_int(len(out)), v[i:i + shared.width_at(v, i)]})
		}
		return out[:]
	case shared.Yaml_Array:
		out := make([]shared.Yaml_Entry, len(v))
		for item, i in v {
			out[i] = {shared.js_int(i), item}
		}
		return out
	case ^shared.Yaml_Object:
		return shared.yaml_entries(v)
	}
	return nil
}

Seq_Db :: struct {
	using model:    Sequence_Model,
	prev_actor:     Maybe(string),
	current_box:    ^Seq_Box,
	last_created:   Maybe(string),
	last_destroyed: Maybe(string),
	wrap_enabled:   Maybe(bool),
	sequence_wrap:  bool,
	active:         map[string]int,
}

seq_db_make :: proc(options: Seq_Db_Options = {}) -> ^Seq_Db {
	db := new(Seq_Db)
	db.actors = make(map[string]^Seq_Actor)
	db.actor_keys = make([dynamic]string)
	db.created_actors = make(map[string]int)
	db.created_keys = make([dynamic]string)
	db.destroyed_actors = make(map[string]int)
	db.destroyed_keys = make([dynamic]string)
	db.boxes = make([dynamic]^Seq_Box)
	db.messages = make([dynamic]Seq_Message)
	db.notes = make([dynamic]Seq_Note)
	db.active = make(map[string]int)
	db.wrap_enabled = options.wrap
	db.sequence_wrap = options.sequence_wrap.? or_else false
	return db
}

@(private = "file")
truthy :: proc(s: Maybe(string)) -> (string, bool) {
	v, ok := s.?
	return v, ok && v != ""
}

auto_wrap :: proc(db: ^Seq_Db) -> bool {
	return db.wrap_enabled.? or_else db.sequence_wrap
}

set_acc_title :: proc(db: ^Seq_Db, text: string) {
	db.acc_title = shared.js_trim_start(text)
}

// `text.replace(/\n\s+/g, '\n')`.
set_acc_description :: proc(db: ^Seq_Db, text: string) {
	if strings.index_byte(text, '\n') == -1 {
		db.acc_descr = text
		return
	}
	b := strings.builder_make(0, len(text))
	i := 0
	for i < len(text) {
		if text[i] == '\n' {
			j := shared.skip_spaces(text, i + 1)
			if j > i + 1 {
				strings.write_byte(&b, '\n')
				i = j
				continue
			}
		}
		strings.write_byte(&b, text[i])
		i += 1
	}
	db.acc_descr = strings.to_string(b)
}

set_diagram_title :: proc(db: ^Seq_Db, text: string) {
	db.title = text
}

parse_message :: proc(db: ^Seq_Db, str: string) -> Seq_Text {
	return extract_wrap(str)
}

parse_box_data :: proc(db: ^Seq_Db, str: string) -> Seq_Box_Data {
	head, rest, ok := split_box(str)
	color := ok && head != "" ? shared.js_trim(head) : "transparent"
	title: Maybe(string) = ok && rest != "" ? shared.js_trim(rest) : nil
	if !is_css_color(color) {
		color = "transparent"
		title = shared.js_trim(str)
	}
	t, has_title := title.?
	if !has_title {
		return {text = nil, color = color, wrap = nil}
	}
	parsed := extract_wrap(t)
	return {text = parsed.text != "" ? parsed.text : nil, color = color, wrap = parsed.wrap}
}

add_box :: proc(db: ^Seq_Db, data: Seq_Box_Data) {
	db.current_box = new(Seq_Box)
	db.current_box^ = {name = data.text, wrap = data.wrap.? or_else auto_wrap(db), fill = data.color, actor_keys = make([dynamic]string)}
	append(&db.boxes, db.current_box)
}

// The upstream's `description` also has a `type`, which it never reads.
add_actor :: proc(
	db: ^Seq_Db,
	id: string,
	name: string,
	description: Maybe(Seq_Text),
	type: Maybe(string),
	metadata: Maybe(string),
) -> ^shared.Error {
	description, type := description, type
	assigned_box := db.current_box
	doc: ^shared.Yaml_Object
	if meta, has_meta := metadata.?; has_meta {
		parsed, yaml_err := shared.parse_yaml(
			strings.contains_rune(meta, '\n') ? strings.concatenate({meta, "\n"}) : strings.concatenate({"{\n", meta, "\n}"}),
		)
		if yaml_err != nil {
			return shared.new_error(
				strings.concatenate({`Config of participant "`, id, `" is not valid YAML. `, yaml_err.message}),
				.Syntax,
				{type = "sequence"},
			)
		}
		if record, ok := shared.yaml_record(parsed); ok {
			doc = record
		}
	}
	doc_type, has_type := shared.yaml_get(doc, "type")
	doc_alias, _ := shared.yaml_get(doc, "alias")
	if _, is_null := doc_type.(shared.Yaml_Null); has_type && !is_null {
		type = shared.yaml_to_string(doc_type) or_return
	}
	if shared.yaml_truthy(doc_alias) {
		d, has := description.?
		if !has || d.text == name {
			alias := shared.yaml_to_string(doc_alias) or_return
			description = Seq_Text{text = alias, wrap = has ? d.wrap : nil}
		}
	}

	if old, has_old := db.actors[id]; has_old {
		if db.current_box != nil && old.box != nil && db.current_box != old.box {
			return fail(
				strings.concatenate(
					{
						"A same participant should only be defined in one Box: ",
						old.name,
						" can't be in '",
						old.box.name.? or_else "undefined",
						"' and in '",
						db.current_box.name.? or_else "undefined",
						"' at the same time.",
					},
				),
			)
		}
		assigned_box = old.box != nil ? old.box : db.current_box
		old.box = assigned_box
		if name == old.name && description == nil {
			return nil
		}
	}
	// A participant that is only mentioned in a message has no kind and takes its name as its label.
	if description == nil || type == nil {
		description = Seq_Text{text = name}
	}
	d := description.?

	actor := new(Seq_Actor)
	actor^ = {
		box         = assigned_box,
		name        = name,
		description = d.text,
		wrap        = d.wrap.? or_else auto_wrap(db),
		prev_actor  = db.prev_actor,
		links       = {keys = make([dynamic]string), values = make(map[string]shared.Yaml_Value)},
		properties  = {keys = make([dynamic]string), values = make(map[string]shared.Yaml_Value)},
		type        = type.? or_else "participant",
	}
	if id not_in db.actors {
		append(&db.actor_keys, id)
	}
	db.actors[id] = actor
	if prev, ok := truthy(db.prev_actor); ok {
		if p, has := db.actors[prev]; has {
			p.next_actor = id
		}
	}
	if db.current_box != nil {
		append(&db.current_box.actor_keys, id)
	}
	db.prev_actor = id
	return nil
}

add_signal :: proc(
	db: ^Seq_Db,
	from: Maybe(string),
	to: Maybe(string),
	message: Maybe(Seq_Text),
	type: Maybe(LINETYPE),
	activate := false,
	central_connection: Maybe(int) = nil,
) -> ^shared.Error {
	// Mermaid recounts every earlier message here. A running count per participant says the same.
	if t, ok := type.?; ok && t == .ACTIVE_END {
		f, has_from := truthy(from)
		count := has_from ? db.active[f] : 0
		if count < 1 {
			return fail(strings.concatenate({"Trying to inactivate an inactive participant (", from.? or_else "undefined", ")"}))
		}
		db.active[f] = count - 1
	} else if ok && t == .ACTIVE_START {
		if f, has_from := truthy(from); has_from {
			db.active[f] = db.active[f] + 1
		}
	}
	m, has_message := message.?
	append(
		&db.messages,
		Seq_Message {
			id = shared.js_int(len(db.messages)),
			from = from,
			to = to,
			message = has_message ? m.text : "",
			wrap = (has_message ? m.wrap : nil).? or_else auto_wrap(db),
			type = type,
			activate = activate,
			central_connection = central_connection.? or_else 0,
		},
	)
	return nil
}

add_note :: proc(db: ^Seq_Db, actor: Seq_Note_Actor, placement: PLACEMENT, message: Seq_Text) {
	wrap := message.wrap.? or_else auto_wrap(db)
	note := Seq_Note{actor, placement, message.text, wrap}
	pair: [2]string
	switch a in actor {
	case string:
		pair = {a, a}
	case [2]string:
		pair = a
	}
	append(&db.notes, note)
	append(
		&db.messages,
		Seq_Message {
			id = shared.js_int(len(db.messages)),
			from = pair[0],
			to = pair[1],
			message = message.text,
			wrap = wrap,
			type = .NOTE,
			placement = placement,
		},
	)
}

// Mermaid logs and ignores menu text that is not valid JSON. It also undoes the `&amp;` and
// `&equals;` its sanitizer writes; the port has no sanitizer, and a `;` cannot occur in the text.
add_links :: proc(db: ^Seq_Db, actor_id: string, text: Seq_Text) {
	actor, ok := db.actors[actor_id]
	if !ok {
		return
	}
	parsed, valid := shared.json_parse(text.text)
	if !valid {
		return
	}
	for e in entries(parsed) {
		seq_map_set(&actor.links, e.key, e.value)
	}
}

add_a_link :: proc(db: ^Seq_Db, actor_id: string, text: Seq_Text) {
	actor, ok := db.actors[actor_id]
	if !ok {
		return
	}
	t := text.text
	// `indexOf('@')`, and slices by UTF-16 indexes around it: `slice(0, sep - 1)` can cut a pair
	// in two, and a negative end counts from the end.
	units := shared.utf16_units(t)
	sep := -1
	for u, i in units {
		if u == '@' {
			sep = i
			break
		}
	}
	end := sep - 1
	if end < 0 {
		end = max(len(units) + end, 0)
	}
	key := shared.js_trim(shared.utf16_text(units[:min(end, len(units))]))
	value := shared.js_trim(shared.utf16_text(units[min(sep + 1, len(units)):]))
	seq_map_set(&actor.links, key, value)
}

add_properties :: proc(db: ^Seq_Db, actor_id: string, text: Seq_Text) {
	actor, ok := db.actors[actor_id]
	if !ok {
		return
	}
	parsed, valid := shared.json_parse(text.text)
	if !valid {
		return
	}
	for e in entries(parsed) {
		seq_map_set(&actor.properties, e.key, e.value)
	}
}

// Mermaid reads the properties and links from a page element with this id. The port keeps the id.
add_details :: proc(db: ^Seq_Db, actor_id: string, text: Seq_Text) {
	if actor, ok := db.actors[actor_id]; ok {
		actor.details = text.text
	}
}

// Mermaid walks the nested statement lists by recursion; an explicit stack takes any depth.
apply :: proc(db: ^Seq_Db, root: [dynamic]Seq_Item) -> ^shared.Error {
	lists := make([dynamic][dynamic]Seq_Item)
	at := make([dynamic]int)
	item: Seq_Item = root
	for {
		switch v in item {
		case [dynamic]Seq_Item:
			append(&lists, v)
			append(&at, 0)
		case ^Seq_Statement:
			apply_one(db, v) or_return
		case string:
		}
		depth := len(lists) - 1
		if depth < 0 {
			return nil
		}
		list := lists[depth]
		if at[depth] < len(list) {
			item = list[at[depth]]
			at[depth] += 1
		} else {
			pop(&lists)
			pop(&at)
			item = nil
		}
	}
}

@(private = "file")
apply_one :: proc(db: ^Seq_Db, param: ^Seq_Statement) -> ^shared.Error {
	actor, _ := param.actor.(string)
	switch param.type {
	case .sequenceIndex:
		append(
			&db.messages,
			Seq_Message {
				id = shared.js_int(len(db.messages)),
				message = Seq_Numbering{start = param.sequence_index, step = param.sequence_index_step, visible = param.sequence_visible},
				wrap = false,
				type = param.signal_type,
			},
		)
	case .addParticipant:
		add_actor(db, actor, actor, param.description, param.draw, param.config) or_return
	case .createParticipant:
		if actor in db.actors {
			return fail(
				"It is not possible to have actors with the same id, even if one is destroyed before the next is created. Use 'AS' aliases to simulate the behavior",
			)
		}
		db.last_created = actor
		add_actor(db, actor, actor, param.description, param.draw, param.config) or_return
		if actor not_in db.created_actors {
			append(&db.created_keys, actor)
		}
		db.created_actors[actor] = len(db.messages)
	case .destroyParticipant:
		db.last_destroyed = actor
		if actor not_in db.destroyed_actors {
			append(&db.destroyed_keys, actor)
		}
		db.destroyed_actors[actor] = len(db.messages)
	case .activeStart, .activeEnd, .centralConnection, .centralConnectionReverse:
		add_signal(db, actor, nil, nil, param.signal_type) or_return
	case .addNote:
		add_note(db, param.actor, param.placement, param.text)
	case .addLinks:
		add_links(db, actor, param.text)
	case .addALink:
		add_a_link(db, actor, param.text)
	case .addProperties:
		add_properties(db, actor, param.text)
	case .addDetails:
		add_details(db, actor, param.text)
	case .addMessage:
		if created, ok := truthy(db.last_created); ok {
			if param.to != created {
				return fail(
					strings.concatenate(
						{
							"The created participant ",
							created,
							" does not have an associated creating message after its declaration. Please check the sequence diagram.",
						},
					),
				)
			}
			db.last_created = nil
		} else if destroyed, is_destroyed := truthy(db.last_destroyed); is_destroyed {
			if param.to != destroyed && param.from != destroyed {
				return fail(
					strings.concatenate(
						{
							"The destroyed participant ",
							destroyed,
							" does not have an associated destroying message after its declaration. Please check the sequence diagram.",
						},
					),
				)
			}
			db.last_destroyed = nil
		}
		add_signal(db, param.from, param.to, param.msg, param.signal_type, param.activate, param.central_connection) or_return
	case .boxStart:
		add_box(db, param.box_data)
	case .boxEnd:
		db.current_box = nil
	case .loopStart, .rectStart, .optStart, .altStart, .else_, .parStart, .and, .criticalStart, .option, .breakStart:
		add_signal(db, nil, nil, param.block_text, param.signal_type) or_return
	case .loopEnd, .rectEnd, .optEnd, .altEnd, .parEnd, .criticalEnd, .breakEnd:
		add_signal(db, nil, nil, nil, param.signal_type) or_return
	}
	return nil
}
