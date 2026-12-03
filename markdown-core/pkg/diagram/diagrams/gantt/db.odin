// Port of src/diagrams/gantt/db.ts.
package diagram_gantt

import "core:math"
import "core:strings"
import shared "../../shared"
import common "../common"
import layout "../../layout"

Gantt_Db_Options :: struct {
	warn: proc(message: string),
}

// const RE_NUMERIC_FORMAT = /^[YMDHhmsSZXx\-/.:, T]*$/;
@(private = "file")
is_numeric_format :: proc(s: string) -> bool {
	for i in 0 ..< len(s) {
		if strings.index_byte("YMDHhmsSZXx-/.:, T", s[i]) < 0 {
			return false
		}
	}
	return true
}

// const RE_TAG = /^\s*(active|done|crit|milestone|vert)\s*$/;
@(private = "file")
match_tag :: proc(s: string) -> (string, bool) {
	t := shared.js_trim(s)
	switch t {
	case "active", "done", "crit", "milestone", "vert":
		return t, true
	}
	return "", false
}

// const RE_AFTER = /^after\s+([\d\w- ]+)/;
// const RE_UNTIL = /^until\s+([\d\w- ]+)/;
// The captured list of ids, or false.
@(private = "file")
match_reference :: proc(s: string, word: string) -> (string, bool) {
	if !strings.has_prefix(s, word) {
		return "", false
	}
	in_class :: proc(c: u8) -> bool {
		return shared.is_word(rune(c)) || c == '-' || c == ' '
	}
	// The whitespace after the word, by the start of each character.
	ends: [dynamic]int
	e := len(word)
	for e < len(s) {
		r, w := shared.decode_at(s, e)
		if !shared.is_space(r) {
			break
		}
		e += w
		append(&ends, e)
	}
	// `\s+` gives back a character at a time until the list can start.
	for k := len(ends) - 1; k >= 0; k -= 1 {
		at := ends[k]
		if at < len(s) && in_class(s[at]) {
			stop := at
			for stop < len(s) && in_class(s[stop]) {
				stop += 1
			}
			return s[at:stop], true
		}
	}
	return "", false
}

// const RE_DURATION = /^(\d+(?:\.\d+)?)([Mdhmswy]|ms)$/;
@(private = "file")
match_duration :: proc(s: string) -> (number: string, unit: Unit, ok: bool) {
	i := 0
	for i < len(s) && s[i] >= '0' && s[i] <= '9' {
		i += 1
	}
	if i == 0 {
		return
	}
	if i + 1 < len(s) && s[i] == '.' && s[i + 1] >= '0' && s[i + 1] <= '9' {
		i += 1
		for i < len(s) && s[i] >= '0' && s[i] <= '9' {
			i += 1
		}
	}
	switch s[i:] {
	case "M":
		unit = .M
	case "d":
		unit = .d
	case "h":
		unit = .h
	case "m":
		unit = .m
	case "s":
		unit = .s
	case "w":
		unit = .w
	case "y":
		unit = .y
	case "ms":
		unit = .ms
	case:
		return
	}
	return s[:i], unit, true
}

// const RE_DIGITS = /^\d+$/;
@(private = "file")
is_digits :: proc(s: string) -> bool {
	if s == "" {
		return false
	}
	for i in 0 ..< len(s) {
		if s[i] < '0' || s[i] > '9' {
			return false
		}
	}
	return true
}

@(private = "file")
is_day_name :: proc(s: string) -> bool {
	for day in WEEKDAYS {
		if shared.js_lower(day) == s {
			return true
		}
	}
	return false
}

// Scheduling walks tasks day by day and parses dates with a format the diagram supplies. This bounds the
// total, in rough character operations, so a hostile diagram fails instead of hanging.
@(private = "file")
WORK_LIMIT :: 4e8
@(private = "file")
DAY_STEP :: 400
@(private = "file")
DATED_STEP :: 200
@(private = "file")
FORMAT_STEP :: 400

// The one place the current time is read.
clock :: proc(now: Maybe(f64)) -> f64 {
	given := now.? or_else math.nan_f64()
	return layout.is_finite(given) ? given : date_now()
}

parse_duration :: proc(str: string) -> (f64, Unit) {
	number, unit, ok := match_duration(shared.js_trim(str))
	return ok ? shared.js_parse_float(number) : math.nan_f64(), ok ? unit : .ms
}

// const RE_TOKEN_SPLIT = /[\s,]+/;
@(private = "file")
add_token :: proc(merged: ^[dynamic]string, seen: ^map[string]struct {}, token: string) {
	if token not_in seen {
		seen[token] = {}
		append(merged, token)
	}
}

@(private = "file")
merge_tokens :: proc(existing: []string, txt: string) -> []string {
	// `existing` is the result of an earlier merge, so each of its tokens is there one time.
	merged := make([dynamic]string, 0, len(existing))
	seen := make(map[string]struct {}, len(existing))
	for t in existing {
		seen[t] = {}
		append(&merged, t)
	}
	lower := shared.js_lower(txt)
	start := 0
	i := 0
	for i <= len(lower) {
		if i == len(lower) {
			if i > start {
				add_token(&merged, &seen, lower[start:i])
			}
			break
		}
		r, w := shared.decode_at(lower, i)
		if r == ',' || shared.is_space(r) {
			if i > start {
				add_token(&merged, &seen, lower[start:i])
			}
			i += w
			start = i
		} else {
			i += w
		}
	}
	return merged[:]
}

Gantt_Db :: struct {
	title:              Maybe(string),
	acc_title:          Maybe(string),
	acc_descr:          Maybe(string),
	date_format:        string,
	axis_format:        string,
	tick_interval:      Maybe(string),
	today_marker:       string,
	includes:           []string,
	excludes:           []string,
	inclusive_end_dates: bool,
	top_axis:           bool,
	display_mode:       string,
	weekday:            Maybe(string),
	weekend:            string,
	sections:           [dynamic]string,
	links:              map[string]string,
	// The ids of `links`, in the order they were set.
	link_keys:          [dynamic]string,
	tasks:              [dynamic]^Gantt_Task,
	by_id:              map[string]^Gantt_Task,
	current_section:    string,
	task_count:         int,
	last_order:         int,
	last_task_id:       Maybe(string),
	options:            Gantt_Db_Options,
	now:                f64,
	work:               f64,
	include_set:        map[string]struct {},
	exclude_set:        map[string]struct {},
	excluded_days:      [7]bool,
	dated_tokens:       bool,
}

gantt_db_make :: proc(options := Gantt_Db_Options{}) -> ^Gantt_Db {
	db := new(Gantt_Db)
	db.weekend = "saturday"
	db.options = options
	db.links = make(map[string]string)
	db.by_id = make(map[string]^Gantt_Task)
	return db
}

set_date_format :: proc(db: ^Gantt_Db, txt: string) {
	db.date_format = txt
}

enable_inclusive_end_dates :: proc(db: ^Gantt_Db) {
	db.inclusive_end_dates = true
}

// Mermaid's grammar calls a method its database does not define, so `topAxis` crashes there.
top_axis :: proc(db: ^Gantt_Db) {
	db.top_axis = true
}

set_axis_format :: proc(db: ^Gantt_Db, txt: string) {
	db.axis_format = txt
}

set_tick_interval :: proc(db: ^Gantt_Db, txt: string) {
	db.tick_interval = txt
}

set_today_marker :: proc(db: ^Gantt_Db, txt: string) {
	db.today_marker = txt
}

set_includes :: proc(db: ^Gantt_Db, txt: string) {
	db.includes = merge_tokens(db.includes, txt)
}

set_excludes :: proc(db: ^Gantt_Db, txt: string) {
	db.excludes = merge_tokens(db.excludes, txt)
}

set_weekday :: proc(db: ^Gantt_Db, txt: string) {
	db.weekday = txt
}

set_weekend :: proc(db: ^Gantt_Db, start_day: string) {
	db.weekend = start_day
}

set_diagram_title :: proc(db: ^Gantt_Db, txt: string) {
	db.title = txt
}

set_acc_title :: proc(db: ^Gantt_Db, txt: string) {
	db.acc_title = shared.js_trim_start(txt)
}

set_acc_description :: proc(db: ^Gantt_Db, txt: string) {
	db.acc_descr = common.collapse_indents(txt)
}

add_section :: proc(db: ^Gantt_Db, txt: string) {
	db.current_section = txt
	append(&db.sections, txt)
}

add_task :: proc(db: ^Gantt_Db, descr: string, data_str: string) -> ^shared.Error {
	data := strings.split(strings.has_prefix(data_str, ":") ? data_str[1:] : data_str, ",")
	task := new(Gantt_Task)
	task^ = Gantt_Task {
		task         = descr,
		section      = db.current_section,
		order        = -1,
		prev_task_id = db.last_task_id,
	}
	task.raw.data = data_str

	for len(data) > 0 {
		tag, ok := match_tag(data[0])
		if !ok {
			break
		}
		switch tag {
		case "active":
			task.active = true
		case "done":
			task.done = true
		case "crit":
			task.crit = true
		case "milestone":
			task.milestone = true
		case "vert":
			task.vert = true
		}
		data = data[1:]
	}
	// Mermaid fails with a TypeError on both of these.
	if len(data) == 0 {
		return shared.new_error(
			strings.concatenate({`Task "`, shared.js_trim(descr), `" needs a duration or an end date.`}),
			.Semantic,
			{type = "gantt"},
		)
	}
	if len(data) > 3 {
		return shared.new_error(
			strings.concatenate({`Task "`, shared.js_trim(descr), `" has too many fields. A task takes an id, a start, and an end or duration.`}),
			.Semantic,
			{type = "gantt"},
		)
	}
	for &d in data {
		d = shared.js_trim(d)
	}

	if len(data) == 3 {
		task.id = data[0]
	} else {
		db.task_count += 1
		task.id = strings.concatenate({"task", shared.js_number(f64(db.task_count))})
	}
	if len(data) > 1 {
		task.raw.start = data[len(data) - 2]
	}
	task.raw.end = data[len(data) - 1]

	if !task.vert {
		task.order = db.last_order
		db.last_order += 1
	}
	append(&db.tasks, task)
	db.last_task_id = task.id
	db.by_id[task.id] = task
	return nil
}

set_link :: proc(db: ^Gantt_Db, ids: string, link: string) {
	href := shared.safe_url(link)
	for id in strings.split(ids, ",") {
		if id in db.by_id {
			if id not_in db.links {
				append(&db.link_keys, id)
			}
			db.links[id] = href
		}
	}
	set_class(db, ids, "clickable")
}

// Callbacks are recognized and never run; the task is only marked clickable, as in Mermaid.
set_click_event :: proc(db: ^Gantt_Db, ids: string, _function_name: string, _function_args: Maybe(string)) {
	set_class(db, ids, "clickable")
}

set_class :: proc(db: ^Gantt_Db, ids: string, class_name: string) {
	for id in strings.split(ids, ",") {
		if task, ok := db.by_id[id]; ok {
			append(&task.classes, class_name)
		}
	}
}

// Resolves every task's start and end, from scratch on each call. A task may refer to tasks defined
// after it, so, like Mermaid, this makes up to eleven passes, each of which schedules every task again.
get_tasks :: proc(db: ^Gantt_Db, now: Maybe(f64) = nil) -> (tasks: []^Gantt_Task, err: ^shared.Error) {
	db.now = clock(now)
	db.work = 0
	db.include_set = token_set(db.includes)
	db.exclude_set = token_set(db.excludes)
	weekend_start := db.weekend == "friday" ? 5.0 : db.weekend == "saturday" ? 6.0 : math.nan_f64()
	weekends := "weekends" in db.exclude_set
	for name, day in WEEKDAYS {
		iso := f64(day != 0 ? day : 7)
		db.excluded_days[day] = (weekends && (iso == weekend_start || iso == weekend_start + 1)) || shared.js_lower(name) in db.exclude_set
	}
	// A date written with only these tokens and separators can never read as a weekday name, so when
	// nothing else is excluded or included there is no need to format each day.
	db.dated_tokens = len(db.includes) > 0 || !is_numeric_format(shared.js_trim(db.date_format))
	for token in db.excludes {
		if token != "weekends" && !is_day_name(token) {
			db.dated_tokens = true
		}
	}

	for task in db.tasks {
		task.start_time = nil
		task.end_time = nil
		task.render_end_time = nil
		task.processed = false
		task.manual_end_time = false
	}

	all_processed := compile_tasks(db) or_return
	for i := 0; !all_processed && i < 10; i += 1 {
		all_processed = compile_tasks(db) or_return
	}
	return db.tasks[:], nil
}

// The tokens of a calendar list, for the lookup of each day.
@(private = "file")
token_set :: proc(tokens: []string) -> map[string]struct {} {
	set := make(map[string]struct {}, len(tokens))
	for t in tokens {
		set[t] = {}
	}
	return set
}

// Whether a day is excluded. A day matches a token by its weekday name, by its date as YYYY-MM-DD,
// or by its date written in the chart's own format.
is_invalid_date :: proc(db: ^Gantt_Db, date: f64) -> (invalid: bool, err: ^shared.Error) {
	day := get_day(date)
	weekday := !math.is_nan(day) && db.excluded_days[int(day)]
	if !db.dated_tokens {
		return weekday, nil
	}
	template := shared.js_trim(db.date_format)
	date_only := iso_date(date)
	formatted: Maybe(string) = date_only
	spend(db, DATED_STEP) or_return
	if template != "YYYY-MM-DD" {
		spend(db, FORMAT_STEP + f64(shared.utf16_len(template)) * 8) or_return
		formatted = format(date, template)
	}
	listed :: proc(set: map[string]struct {}, date_only: string, formatted: Maybe(string)) -> bool {
		f, ok := formatted.?
		return date_only in set || (ok && f in set)
	}
	if listed(db.include_set, date_only, formatted) {
		return false, nil
	}
	return weekday || listed(db.exclude_set, date_only, formatted), nil
}

@(private = "file")
spend :: proc(db: ^Gantt_Db, units: f64) -> ^shared.Error {
	db.work += units
	if db.work > WORK_LIMIT {
		return shared.new_error("The gantt chart takes too much work to schedule.", .Limit, {type = "gantt"})
	}
	return nil
}

@(private = "file")
parse :: proc(db: ^Gantt_Db, str: string, template: string) -> (date: Maybe(f64), err: ^shared.Error) {
	spend(db, f64(shared.utf16_len(template) + 1) * f64(shared.utf16_len(str) + 1)) or_return
	return parse_strict(str, template, db.now), nil
}

@(private = "file")
today :: proc(db: ^Gantt_Db) -> f64 {
	return set_hours(time_clip(db.now), 0, 0, 0, 0)
}

@(private = "file")
compile_tasks :: proc(db: ^Gantt_Db) -> (all: bool, err: ^shared.Error) {
	all_processed := true
	for task in db.tasks {
		compile_task(db, task) or_return
		all_processed = all_processed && task.processed
	}
	return all_processed, nil
}

@(private = "file")
compile_task :: proc(db: ^Gantt_Db, task: ^Gantt_Task) -> ^shared.Error {
	start, has_start := task.raw.start.?
	if !has_start {
		// Mermaid fails with a TypeError when the first task has no start. It starts today here.
		previous: ^Gantt_Task
		if id, ok := task.prev_task_id.?; ok {
			previous = db.by_id[id]
		}
		task.start_time = previous != nil ? previous.end_time : today(db)
	} else {
		start_time := get_start_date(db, start) or_return
		if t, ok := start_time.?; ok {
			task.start_time = t
		}
	}
	start_time, ok := task.start_time.?
	if !ok {
		return nil
	}
	task.end_time = get_end_date(db, start_time, task.raw.end) or_return
	if task.end_time == nil {
		return nil
	}
	task.processed = true
	manual := parse(db, task.raw.end, "YYYY-MM-DD") or_return
	task.manual_end_time = manual != nil
	return check_task_dates(db, task)
}

// The `<` and `>` of two dates that may be undefined: NaN, which compares false.
@(private = "file")
value :: proc(d: Maybe(f64)) -> f64 {
	return d.? or_else math.nan_f64()
}

@(private = "file")
references :: proc(db: ^Gantt_Db, keyword: string, list: string) -> []^Gantt_Task {
	found := make([dynamic]^Gantt_Task)
	unknown: [dynamic]string
	for id in strings.split(list, " ") {
		if id == "" {
			continue
		}
		if task, ok := db.by_id[id]; ok {
			append(&found, task)
		} else {
			append(&unknown, id)
		}
	}
	if len(unknown) > 0 && db.options.warn != nil {
		db.options.warn(
			strings.concatenate({`Gantt: "`, keyword, `" refers to task ids that do not exist: `, strings.join(unknown[:], ", "), "."}),
		)
	}
	return found[:]
}

@(private = "file")
get_start_date :: proc(db: ^Gantt_Db, raw: string) -> (result: Maybe(f64), err: ^shared.Error) {
	str := shared.js_trim(raw)
	template := shared.js_trim(db.date_format)

	if (template == "x" || template == "X") && is_digits(str) {
		return checked(time_clip(shared.js_string_to_number(str)), str)
	}

	if list, ok := match_reference(str, "after"); ok {
		tasks := references(db, "after", list)
		latest: ^Gantt_Task
		for task in tasks {
			if latest == nil || value(task.end_time) > value(latest.end_time) {
				latest = task
			}
		}
		return latest != nil ? latest.end_time : today(db), nil
	}

	parsed := parse(db, str, template) or_return
	if parsed != nil {
		return parsed, nil
	}

	// What does not fit the format gets a second chance with the JavaScript date parser, as in Mermaid.
	date := date_parse(str)
	year := get_full_year(date)
	if !is_valid(date) || year < -10000 || year > 10000 {
		return nil, shared.new_error(strings.concatenate({"Invalid date:", str}), .Semantic, {type = "gantt"})
	}
	return date, nil
}

@(private = "file")
checked :: proc(date: f64, str: string) -> (Maybe(f64), ^shared.Error) {
	if !is_valid(date) {
		return nil, shared.new_error(strings.concatenate({"Invalid date:", str}), .Semantic, {type = "gantt"})
	}
	return date, nil
}

@(private = "file")
get_end_date :: proc(db: ^Gantt_Db, start_time: f64, raw: string) -> (result: Maybe(f64), err: ^shared.Error) {
	str := shared.js_trim(raw)

	if list, ok := match_reference(str, "until"); ok {
		tasks := references(db, "until", list)
		earliest: ^Gantt_Task
		for task in tasks {
			if earliest == nil || value(task.start_time) < value(earliest.start_time) {
				earliest = task
			}
		}
		return earliest != nil ? earliest.start_time : today(db), nil
	}

	template := shared.js_trim(db.date_format)
	parsed := parse(db, str, template) or_return
	if p, ok := parsed.?; ok {
		return db.inclusive_end_dates ? add_days(p, 1) : p, nil
	}

	amount, unit := parse_duration(str)
	if math.is_nan(amount) {
		if db.options.warn != nil {
			db.options.warn(
				strings.concatenate(
					{`Gantt: "`, str, `" is neither a date in the "`, template, `" format nor a duration such as "3d", so the task gets no duration.`},
				),
			)
		}
		return start_time, nil
	}
	end := add(start_time, amount, unit)
	return is_valid(end) ? end : start_time, nil
}

// Pushes the end of a task out by one day for every excluded day it covers.
@(private = "file")
check_task_dates :: proc(db: ^Gantt_Db, task: ^Gantt_Task) -> ^shared.Error {
	if len(db.excludes) == 0 || task.manual_end_time {
		return nil
	}
	cursor := add_days(task.start_time.?, 1)
	end_time := time_clip(task.end_time.?)
	max_end_time := add_days(end_time, 10000)
	invalid := false
	render_end_time: Maybe(f64)
	for cursor <= end_time {
		spend(db, DAY_STEP) or_return
		if !invalid {
			render_end_time = end_time
		}
		invalid = is_invalid_date(db, cursor) or_return
		if invalid {
			end_time = set_date(end_time, get_date(end_time) + 1)
			if end_time > max_end_time {
				return shared.new_error(
					"Failed to find a valid date that was not excluded by `excludes` after 10,000 iterations.",
					.Semantic,
					{type = "gantt"},
				)
			}
		}
		cursor = set_date(cursor, get_date(cursor) + 1)
	}
	task.end_time = end_time
	task.render_end_time = render_end_time
	return nil
}
