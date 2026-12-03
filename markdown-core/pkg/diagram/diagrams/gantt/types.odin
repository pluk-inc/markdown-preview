// Port of src/diagrams/gantt/types.ts.
package diagram_gantt

// A date is a time value (`js_date.odin`); `nil` is the upstream's undefined.
Gantt_Task :: struct {
	id:              string,
	// The task's label, under the name Mermaid gives it.
	task:            string,
	section:         string,
	// Unset until `getTasks` has scheduled the task, and still unset when what it refers to never resolves.
	start_time:      Maybe(f64),
	end_time:        Maybe(f64),
	// Where the bar ends when excluded days pushed the task's end out; null when the end was given as a date.
	render_end_time: Maybe(f64),
	manual_end_time: bool,
	processed:       bool,
	active:          bool,
	done:            bool,
	crit:            bool,
	milestone:       bool,
	vert:            bool,
	// Row index in source order; -1 for vertical markers, which take no row.
	order:           int,
	classes:         [dynamic]string,
	prev_task_id:    Maybe(string),
	raw:             struct {
		data:  string,
		start: Maybe(string),
		end:   string,
	},
}

// The upstream's `GanttModel` is the interface that `Gantt_Db` (db.odin) implements: the port
// uses the record itself.
