// The model of each input of diagrams/gantt/testdata/model.json, compared with the one the
// upstream parses, or the error: the settings, the sections, the links and the tasks, and the
// schedule that `getTasks` gives (in UTC at `ORACLE_NOW`), or its error.
// diagrams/gantt/testdata/make_model.mjs writes the file, and says how to run it. No upstream
// file.
package diagram

import "core:strings"
import "core:testing"
import gantt "diagrams/gantt"
import shared "shared"

@(private = "file")
GANTT_MODEL_JSON :: #load("diagrams/gantt/testdata/model.json", string)

// A date: its time value, or undefined (`nil`), or null where the upstream has null.
@(private = "file")
time :: proc(b: ^strings.Builder, name: string, v: Maybe(f64), absent := "undefined") {
	key(b, name)
	if t, ok := v.?; ok {
		strings.write_string(b, shared.dump_value(t))
	} else {
		strings.write_string(b, absent)
	}
}

// The `dumpModel` of the gantt generator.
@(private = "file")
dump_gantt_model :: proc(db: ^gantt.Gantt_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", db.title, true)
	maybe_string(&b, "accTitle", db.acc_title)
	maybe_string(&b, "accDescr", db.acc_descr)
	maybe_string(&b, "dateFormat", db.date_format)
	maybe_string(&b, "axisFormat", db.axis_format)
	maybe_string(&b, "tickInterval", db.tick_interval)
	maybe_string(&b, "todayMarker", db.today_marker)
	strings_field(&b, "includes", db.includes)
	strings_field(&b, "excludes", db.excludes)
	boolean(&b, "inclusiveEndDates", db.inclusive_end_dates)
	boolean(&b, "topAxis", db.top_axis)
	maybe_string(&b, "displayMode", db.display_mode)
	maybe_string(&b, "weekday", db.weekday)
	maybe_string(&b, "weekend", db.weekend)
	strings_field(&b, "sections", db.sections[:])
	key(&b, "links")
	strings.write_byte(&b, '[')
	for id, i in db.link_keys {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_string(&b, strings.concatenate({"[", shared.json_quote(id), ",", shared.json_quote(db.links[id]), "]"}))
	}
	strings.write_byte(&b, ']')
	key(&b, "tasks")
	strings.write_byte(&b, '[')
	for t, i in db.tasks {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", t.id, true)
		maybe_string(&b, "task", t.task)
		maybe_string(&b, "section", t.section)
		boolean(&b, "active", t.active)
		boolean(&b, "done", t.done)
		boolean(&b, "crit", t.crit)
		boolean(&b, "milestone", t.milestone)
		boolean(&b, "vert", t.vert)
		key(&b, "order")
		strings.write_string(&b, shared.dump_value(f64(t.order)))
		strings_field(&b, "classes", t.classes[:])
		maybe_string(&b, "prevTaskId", t.prev_task_id)
		key(&b, "raw")
		strings.write_byte(&b, '{')
		maybe_string(&b, "data", t.raw.data, true)
		maybe_string(&b, "start", t.raw.start)
		maybe_string(&b, "end", t.raw.end)
		strings.write_string(&b, "}}")
	}
	strings.write_byte(&b, ']')
	key(&b, "schedule")
	tasks, err := gantt.get_tasks(db, ORACLE_NOW)
	if err != nil {
		strings.write_byte(&b, '{')
		maybe_string(&b, "code", code_name(err.code), true)
		maybe_string(&b, "message", err.message)
		strings.write_byte(&b, '}')
	} else {
		strings.write_byte(&b, '[')
		for t, i in tasks {
			if i > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_byte(&b, '{')
			key(&b, "startTime", true)
			time_value(&b, t.start_time)
			time(&b, "endTime", t.end_time)
			time(&b, "renderEndTime", t.render_end_time, "null")
			boolean(&b, "processed", t.processed)
			boolean(&b, "manualEndTime", t.manual_end_time)
			strings.write_byte(&b, '}')
		}
		strings.write_byte(&b, ']')
	}
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

@(private = "file")
time_value :: proc(b: ^strings.Builder, v: Maybe(f64)) {
	if t, ok := v.?; ok {
		strings.write_string(b, shared.dump_value(t))
	} else {
		strings.write_string(b, "undefined")
	}
}

// The model of a gantt chart, or the error, as its generator's `dump` writes it.
@(private = "file")
dump_gantt :: proc(source: string, _: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_gantt_model((^gantt.Gantt_Db)(parsed.model))
}

@(test)
gantt_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, GANTT_MODEL_JSON, dump_gantt)
}
