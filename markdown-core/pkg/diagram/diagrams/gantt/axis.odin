// Port of src/diagrams/gantt/axis.ts.
package diagram_gantt

import "core:math"
import "core:strings"
import layout "../../layout"
import shared "../../shared"

// Time axis support, following d3-time and d3-time-format (English locale, local time), which Mermaid uses:
// the `axisFormat` specifiers, tick intervals with d3's `every` rule, and its choice of automatic ticks.

@(private = "file")
SECOND :: 1000
@(private = "file")
MINUTE :: 60 * SECOND
@(private = "file")
HOUR :: 60 * MINUTE
@(private = "file")
DAY :: 24 * HOUR
@(private = "file")
WEEK :: 7 * DAY
@(private = "file")
MONTH :: 30 * DAY
@(private = "file")
YEAR :: 365 * DAY

Tick_Unit :: enum u8 {
	millisecond,
	second,
	minute,
	hour,
	day,
	week,
	month,
	year,
}

// The upstream's `Calendar` is an object of closures: here a record of what they capture, and
// `floor`, `offset` and `field` below switch on it. `every` is the interval of `every(unit,
// step)`, or none for the unit's own calendar.
@(private = "file")
Every :: enum u8 {
	None,
	Millisecond,
	Year,
	Week,
	Field,
}

@(private = "file")
Calendar :: struct {
	unit:       Tick_Unit,
	week_start: f64,
	every:      Every,
	step:       f64,
	epoch:      f64,
	// How many values `field` cycles through, which bounds how far apart filtered ticks can be.
	cycle:      f64,
	ms:         f64,
}

@(private = "file")
start_of_day :: proc(d: f64) -> f64 {
	return set_hours(d, 0, 0, 0, 0)
}

@(private = "file")
week_calendar :: proc(week_start: f64) -> Calendar {
	return {unit = .week, week_start = week_start, cycle = math.inf_f64(1), ms = WEEK}
}

@(private = "file")
CALENDARS := [Tick_Unit]Calendar {
	.millisecond = {unit = .millisecond, cycle = math.INF_F64, ms = 1},
	.second      = {unit = .second, cycle = 60, ms = SECOND},
	.minute      = {unit = .minute, cycle = 60, ms = MINUTE},
	.hour        = {unit = .hour, cycle = 24, ms = HOUR},
	.day         = {unit = .day, cycle = 31, ms = DAY},
	.week        = {},
	.month       = {unit = .month, cycle = 12, ms = MONTH},
	.year        = {unit = .year, cycle = math.INF_F64, ms = YEAR},
}

// The unit's own floor.
@(private = "file")
base_floor :: proc(c: Calendar, d: f64) -> f64 {
	switch c.unit {
	case .millisecond:
		return d
	case .second:
		return time_clip(d - get_milliseconds(d))
	case .minute:
		return time_clip(d - get_milliseconds(d) - get_seconds(d) * SECOND)
	case .hour:
		return time_clip(d - get_milliseconds(d) - get_seconds(d) * SECOND - get_minutes(d) * MINUTE)
	case .day:
		return start_of_day(d)
	case .week:
		return start_of_day(set_date(d, get_date(d) - math.mod(get_day(d) + 7 - c.week_start, 7)))
	case .month:
		return start_of_day(set_date(d, 1))
	case .year:
		return start_of_day(set_month(d, 0, 1))
	}
	return d
}

@(private = "file")
base_offset :: proc(c: Calendar, d: f64, step: f64) -> f64 {
	switch c.unit {
	case .millisecond:
		return time_clip(d + step)
	case .second:
		return time_clip(d + step * SECOND)
	case .minute:
		return time_clip(d + step * MINUTE)
	case .hour:
		return time_clip(d + step * HOUR)
	case .day:
		return set_date(d, get_date(d) + step)
	case .week:
		return set_date(d, get_date(d) + step * 7)
	case .month:
		return set_month(d, get_month(d) + step)
	case .year:
		return set_full_year(d, get_full_year(d) + step)
	}
	return d
}

// The value d3 tests against a step: a tick falls where it is a multiple of the step.
@(private = "file")
field :: proc(c: Calendar, d: f64) -> f64 {
	#partial switch c.unit {
	case .second:
		return get_utc_seconds(d)
	case .minute:
		return get_minutes(d)
	case .hour:
		return get_hours(d)
	case .day:
		return get_date(d) - 1
	case .month:
		return get_month(d)
	}
	return math.nan_f64()
}

@(private = "file")
test :: proc(c: Calendar, d: f64) -> bool {
	return math.mod(field(c, d), c.step) == 0
}

@(private = "file")
floor :: proc(c: Calendar, d: f64) -> f64 {
	d := d
	switch c.every {
	case .None:
		return base_floor(c, d)
	case .Millisecond:
		return time_clip(math.floor(d / c.step) * c.step)
	case .Year:
		d = set_full_year(d, math.floor(get_full_year(d) / c.step) * c.step)
		return base_floor(c, d)
	case .Week:
		d = base_floor(c, d)
		return base_offset(c, d, -mod(span(c.epoch, d, WEEK), c.step))
	case .Field:
		// Date overflow makes field(d) NaN, which can never match the interval.
		for d = base_floor(c, d); layout.is_finite(d) && !test(c, d); d = base_floor(c, d) {
			d = time_clip(d - 1)
		}
		return d
	}
	return d
}

@(private = "file")
offset :: proc(c: Calendar, d: f64, n: f64) -> f64 {
	d := d
	switch c.every {
	case .None:
		return base_offset(c, d, n)
	case .Millisecond:
		return time_clip(d + n * c.step)
	case .Year:
		return set_full_year(d, get_full_year(d) + n * c.step)
	case .Week:
		return base_offset(c, d, n * c.step)
	case .Field:
		for i: f64 = 0; i < n && layout.is_finite(d); i += 1 {
			for {
				d = base_offset(c, d, 1)
				if !(layout.is_finite(d) && !test(c, d)) {
					break
				}
			}
		}
		return d
	}
	return d
}

// Whole units between two floored dates, discounting a change of UTC offset between them.
@(private = "file")
span :: proc(start, end: f64, unit: f64) -> f64 {
	return math.floor((end - start - (get_timezone_offset(end) - get_timezone_offset(start)) * MINUTE) / unit)
}

@(private = "file")
mod :: proc(a, b: f64) -> f64 {
	return math.mod(math.mod(a, b) + b, b)
}

// The interval d3's `unit.every(step)` gives.
@(private = "file")
every :: proc(unit: Tick_Unit, step: f64, week_start: f64) -> Calendar {
	base := unit == .week ? week_calendar(week_start) : CALENDARS[unit]
	if step <= 1 {
		return base
	}
	c := base
	c.step = step
	if unit == .millisecond {
		c.every = .Millisecond
		return c
	}
	if unit == .year {
		c.every = .Year
		return c
	}
	if unit == .week {
		c.every = .Week
		c.epoch = base_floor(base, 0)
		return c
	}
	c.every = .Field
	return c
}

// Ticks from start to stop inclusive, or undefined when there would be more than `limit`.
@(private = "file")
range :: proc(calendar: Calendar, start, stop: f64, limit: f64) -> ([]f64, bool) {
	d := time_clip(start - 1)
	d = floor(calendar, d)
	d = offset(calendar, d, 1)
	d = floor(calendar, d)
	out := make([dynamic]f64)
	previous := math.inf_f64(-1)
	for d <= stop && d > previous {
		if f64(len(out)) >= limit {
			return nil, false
		}
		previous = d
		append(&out, previous)
		d = offset(calendar, d, 1)
		d = floor(calendar, d)
	}
	return out[:], true
}

@(private = "file")
tick_step :: proc(start, stop, count: f64) -> f64 {
	step := (stop - start) / layout.js_max(0, count)
	power := math.floor(shared.js_log10(step))
	error := step / shared.power_of_ten(power)
	factor: f64 = error >= math.sqrt(f64(50)) ? 10 : error >= math.sqrt(f64(10)) ? 5 : error >= math.SQRT_TWO ? 2 : 1
	return shared.power_of_ten(power) * factor
}

@(private = "file")
AUTO := [?]struct {
	unit: Tick_Unit,
	step: f64,
	ms:   f64,
} {
	{.second, 1, SECOND},
	{.second, 5, 5 * SECOND},
	{.second, 15, 15 * SECOND},
	{.second, 30, 30 * SECOND},
	{.minute, 1, MINUTE},
	{.minute, 5, 5 * MINUTE},
	{.minute, 15, 15 * MINUTE},
	{.minute, 30, 30 * MINUTE},
	{.hour, 1, HOUR},
	{.hour, 3, 3 * HOUR},
	{.hour, 6, 6 * HOUR},
	{.hour, 12, 12 * HOUR},
	{.day, 1, DAY},
	{.day, 2, 2 * DAY},
	{.week, 1, WEEK},
	{.month, 1, MONTH},
	{.month, 3, 3 * MONTH},
	{.year, 1, YEAR},
}

// About `count` ticks at round times, chosen the way d3's time scale chooses them.
auto_ticks :: proc(start, stop: f64, count: f64) -> []f64 {
	target := (stop - start) / count
	i := 0
	for i < len(AUTO) && AUTO[i].ms <= target {
		i += 1
	}
	calendar: Calendar
	if i == len(AUTO) {
		calendar = every(.year, layout.js_max(1, tick_step(start / YEAR, stop / YEAR, count)), 0)
	} else if i == 0 {
		calendar = every(.millisecond, layout.js_max(tick_step(start, stop, count), 1), 0)
	} else {
		a := AUTO[target / AUTO[i - 1].ms < AUTO[i].ms / target ? i - 1 : i]
		calendar = every(a.unit, a.step, 0)
	}
	ticks, ok := range(calendar, start, stop, 4 * count + 8)
	return ok ? ticks : nil
}

// const RE_INTERVAL = /^([1-9]\d*)(millisecond|second|minute|hour|day|week|month)$/;
@(private = "file")
match_interval :: proc(s: string) -> (step: f64, unit: Tick_Unit, ok: bool) {
	if s == "" || s[0] < '1' || s[0] > '9' {
		return
	}
	i := 1
	for i < len(s) && s[i] >= '0' && s[i] <= '9' {
		i += 1
	}
	switch s[i:] {
	case "millisecond":
		unit = .millisecond
	case "second":
		unit = .second
	case "minute":
		unit = .minute
	case "hour":
		unit = .hour
	case "day":
		unit = .day
	case "week":
		unit = .week
	case "month":
		unit = .month
	case:
		return
	}
	return shared.js_string_to_number(s[:i]), unit, true
}

@(private = "file")
WEEK_STARTS := [7]string{"sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"}

// Ticks for a `tickInterval` such as `1week`, or undefined when it is not one or asks for more than `limit`.
interval_ticks :: proc(interval: string, weekday: string, start, stop: f64, limit: f64) -> ([]f64, bool) {
	step, unit, ok := match_interval(interval)
	if !ok {
		return nil, false
	}
	week_start := -1
	for name, i in WEEK_STARTS {
		if name == weekday {
			week_start = i
			break
		}
	}
	calendar := every(unit, step, f64(max(0, week_start)))
	if (stop - start) / (layout.js_min(step, calendar.cycle) * calendar.ms) > limit {
		return nil, false
	}
	return range(calendar, start, stop, limit)
}

@(private = "file")
pad :: proc(value: f64, fill: string, width: int) -> string {
	sign := value < 0 ? "-" : ""
	digits := shared.js_number(sign != "" ? -value : value)
	return strings.concatenate({sign, len(digits) < width ? strings.concatenate({strings.repeat(fill, width - len(digits)), digits}) : digits})
}

@(private = "file")
floored :: proc(date: f64, calendar: Calendar) -> f64 {
	return floor(calendar, date)
}

// Weeks since the last `weekStart` day before the year began, which is d3's %U and %W.
@(private = "file")
week_of_year :: proc(date: f64, week_start: f64) -> f64 {
	week := week_calendar(week_start)
	year_start := floored(date, CALENDARS[.year])
	return span(floored(time_clip(year_start - 1), week), floored(date, week), WEEK)
}

// The Thursday that decides which ISO week and ISO year a date belongs to.
@(private = "file")
iso_thursday :: proc(date: f64) -> f64 {
	thursday := week_calendar(4)
	day := get_day(date)
	d := floored(day >= 4 || day == 0 ? date : time_clip(date - 1), thursday)
	if !(day >= 4 || day == 0) {
		d = offset(thursday, d, 1)
		d = floor(thursday, d)
	}
	return d
}

// Formats a date with a d3 time format specifier such as `%Y-%m-%d`.
time_format :: proc(specifier: string, date: f64) -> string {
	out := strings.builder_make()
	from := 0
	n := len(specifier)
	for i := 0; i < n; i += 1 {
		if specifier[i] != 37 {
			continue
		}
		strings.write_string(&out, specifier[from:i])
		i += 1
		c, w := char_at(specifier, i)
		fill: string
		padded := true
		switch c {
		case "-":
			fill = ""
		case "_":
			fill = " "
		case "0":
			fill = "0"
		case:
			padded = false
			fill = c == "e" ? " " : "0"
		}
		if padded {
			i += w
			c, w = char_at(specifier, i)
		}
		strings.write_string(&out, directive(c, date, fill))
		from = min(i + w, n)
		i = i + w - 1
	}
	strings.write_string(&out, specifier[from:])
	return strings.to_string(out)
}

// `charAt`, a whole character at a time: the upstream gives the halves of a pair one after the
// other, which writes the same text. The width in bytes, 0 past the end.
@(private = "file")
char_at :: proc(s: string, i: int) -> (string, int) {
	if i >= len(s) {
		return "", 0
	}
	_, w := shared.decode_at(s, i)
	return s[i:i + w], w
}

@(private = "file")
directive :: proc(c: string, d: f64, p: string) -> string {
	switch c {
	case "a":
		return WEEKDAYS[int(get_day(d))][:3]
	case "A":
		return WEEKDAYS[int(get_day(d))]
	case "b":
		return MONTHS[int(get_month(d))][:3]
	case "B":
		return MONTHS[int(get_month(d))]
	case "c":
		return time_format("%x, %X", d)
	case "d", "e":
		return pad(get_date(d), p, 2)
	case "f":
		return strings.concatenate({pad(get_milliseconds(d), p, 3), "000"})
	case "g":
		return pad(math.mod(get_full_year(iso_thursday(d)), 100), p, 2)
	case "G":
		return pad(math.mod(get_full_year(iso_thursday(d)), 10000), p, 4)
	case "H":
		return pad(get_hours(d), p, 2)
	case "I":
		h := math.mod(get_hours(d), 12)
		return pad(h != 0 ? h : 12, p, 2)
	case "j":
		return pad(1 + span(floored(d, CALENDARS[.year]), floored(d, CALENDARS[.day]), DAY), p, 3)
	case "L":
		return pad(get_milliseconds(d), p, 3)
	case "m":
		return pad(get_month(d) + 1, p, 2)
	case "M":
		return pad(get_minutes(d), p, 2)
	case "p":
		return get_hours(d) >= 12 ? "PM" : "AM"
	case "q":
		return shared.js_number(1 + math.floor(get_month(d) / 3))
	case "Q":
		return shared.js_number(d)
	case "s":
		return shared.js_number(math.floor(d / 1000))
	case "S":
		return pad(get_seconds(d), p, 2)
	case "u":
		day := get_day(d)
		return shared.js_number(day != 0 ? day : 7)
	case "U":
		return pad(week_of_year(d, 0), p, 2)
	case "V":
		thursday := iso_thursday(d)
		year_start := floored(thursday, CALENDARS[.year])
		first := floored(year_start, week_calendar(4))
		return pad(span(first, thursday, WEEK) + (get_day(year_start) == 4 ? 1 : 0), p, 2)
	case "w":
		return shared.js_number(get_day(d))
	case "W":
		return pad(week_of_year(d, 1), p, 2)
	case "x":
		return time_format("%-m/%-d/%Y", d)
	case "X":
		return time_format("%-I:%M:%S %p", d)
	case "y":
		return pad(math.mod(get_full_year(d), 100), p, 2)
	case "Y":
		return pad(math.mod(get_full_year(d), 10000), p, 4)
	case "Z":
		z := get_timezone_offset(d)
		a := abs(z)
		return strings.concatenate({z > 0 ? "-" : "+", pad(math.floor(a / 60), "0", 2), pad(math.mod(a, 60), "0", 2)})
	case "%":
		return "%"
	}
	return c
}
