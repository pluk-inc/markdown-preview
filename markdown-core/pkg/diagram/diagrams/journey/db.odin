// Port of src/diagrams/journey/db.ts.
package diagram_journey

import "core:slice"
import "core:strings"
import shared "../../shared"
import common "../common"

Journey_Task :: struct {
	task:    string,
	// As written: any number, or NaN when the score is not one.
	score:   f64,
	people:  []string,
	// Name of the section in force when the task was declared, "" before the first one.
	section: string,
}

// The upstream's `JourneyModel` is the class below: the port has the one record.
Journey_Db :: struct {
	title:           Maybe(string),
	acc_title:       Maybe(string),
	acc_descr:       Maybe(string),
	sections:        [dynamic]string,
	tasks:           [dynamic]Journey_Task,
	current_section: string,
}

// Everyone named on a task, once each, in code unit order.
journey_actors :: proc(tasks: []Journey_Task) -> []string {
	seen := make(map[string]bool)
	names := make([dynamic]string)
	for task in tasks {
		for name in task.people {
			if name not_in seen {
				seen[name] = true
				append(&names, name)
			}
		}
	}
	slice.stable_sort_by(names[:], proc(a, b: string) -> bool {return shared.utf16_less(a, b)})
	return names[:]
}

set_diagram_title :: proc(db: ^Journey_Db, text: string) {
	db.title = text
}

set_acc_title :: proc(db: ^Journey_Db, text: string) {
	db.acc_title = shared.js_trim_start(text)
}

set_acc_description :: proc(db: ^Journey_Db, text: string) {
	db.acc_descr = common.collapse_indents(text)
}

add_section :: proc(db: ^Journey_Db, text: string) {
	db.current_section = text
	append(&db.sections, text)
}

// `data` is the rest of the line from its first colon: `:score` or `:score:actor, actor`.
add_task :: proc(db: ^Journey_Db, task: string, data: string) {
	pieces := strings.split(data[1:], ":")
	people: []string
	if len(pieces) > 1 {
		names := strings.split(pieces[1], ",")
		for &name in names {
			name = shared.js_trim(name)
		}
		people = names
	}
	append(&db.tasks, Journey_Task{task = task, score = shared.js_string_to_number(pieces[0]), people = people, section = db.current_section})
}

get_actors :: proc(db: ^Journey_Db) -> []string {
	return journey_actors(db.tasks[:])
}
