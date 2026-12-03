// Port of src/diagrams/timeline/db.ts.
package diagram_timeline

import shared "../../shared"
import common "../common"

Timeline_Period :: struct {
	text:          string,
	events:        [dynamic]string,
	// Name of the section in force when the period was declared, "" before the first one.
	section:       string,
	// Index into `sections` of that section, -1 before the first one.
	section_index: int,
}

// The upstream's `TimelineModel` is the class below: the port has the one record. `direction`
// is "LR" or "TD".
Timeline_Db :: struct {
	title:           Maybe(string),
	acc_title:       Maybe(string),
	acc_descr:       Maybe(string),
	direction:       string,
	sections:        [dynamic]string,
	periods:         [dynamic]Timeline_Period,
	current_section: string,
}

timeline_db_make :: proc() -> ^Timeline_Db {
	db := new(Timeline_Db)
	db.direction = "LR"
	return db
}

// The grammar reaches the title and accessibility setters through this.
get_common_db :: proc(db: ^Timeline_Db) -> ^Timeline_Db {
	return db
}

set_diagram_title :: proc(db: ^Timeline_Db, text: string) {
	db.title = text
}

set_acc_title :: proc(db: ^Timeline_Db, text: string) {
	db.acc_title = shared.js_trim_start(text)
}

set_acc_description :: proc(db: ^Timeline_Db, text: string) {
	db.acc_descr = common.collapse_indents(text)
}

set_direction :: proc(db: ^Timeline_Db, direction: string) {
	db.direction = direction
}

add_section :: proc(db: ^Timeline_Db, text: string) {
	db.current_section = text
	append(&db.sections, text)
}

add_task :: proc(db: ^Timeline_Db, period: string, _length: f64 = 0, event := "") {
	events := make([dynamic]string)
	if event != "" {
		append(&events, event)
	}
	append(&db.periods, Timeline_Period{text = period, events = events, section = db.current_section, section_index = len(db.sections) - 1})
}

add_event :: proc(db: ^Timeline_Db, event: string) -> ^shared.Error {
	if len(db.periods) == 0 {
		// Mermaid fails here too, with a TypeError.
		return shared.new_error("An event needs a time period before it.", .Semantic, {type = "timeline"})
	}
	append(&db.periods[len(db.periods) - 1].events, event)
	return nil
}
