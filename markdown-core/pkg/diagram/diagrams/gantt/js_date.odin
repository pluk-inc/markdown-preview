// The JavaScript `Date` that the upstream's gantt code uses: a time value (milliseconds since
// 1970 in UTC, NaN for an invalid date), its fields in the local time zone, its setters, and
// `new Date(text)`, as V8 has them. No upstream file: the upstream gets these from the engine.
//
// A `Date` object is a value here. The upstream shares a date between two tasks only where
// neither changes it, so a copy behaves the same.
package diagram_gantt

import "base:runtime"
import "core:math"
import "core:os"
import "core:strings"
import "core:sync"
import "core:time"
import shared "../../shared"
import layout "../../layout"

MS_PER_DAY :: 86_400_000
// ECMAScript's limit of a time value: 100,000,000 days on either side of 1970.
MAX_TIME :: 8.64e15
// V8 converts a local time to UTC only within ten days of the limit.
MAX_TIME_BEFORE_UTC :: MAX_TIME + 864_000_000

// V8's `DoubleToInteger`: toward zero, NaN as 0, and no -0.
to_integer :: proc "contextless" (x: f64) -> f64 {
	if math.is_nan(x) {
		return 0
	}
	if math.is_inf(x) {
		return x
	}
	return (x >= 0 ? math.floor(x) : math.ceil(x)) + 0.0
}

time_clip :: proc "contextless" (t: f64) -> f64 {
	if -MAX_TIME <= t && t <= MAX_TIME {
		return to_integer(t)
	}
	return math.nan_f64()
}

// V8's `MakeDay`: the year and the month must be within a million years.
make_day :: proc "contextless" (year, month, date: f64) -> f64 {
	if !(-1_000_000 <= year && year <= 1_000_000 && -10_000_000 <= month && month <= 10_000_000 && layout.is_finite(date)) {
		return math.nan_f64()
	}
	y := i64(year)
	m := i64(month)
	y += m / 12
	m %= 12
	if m < 0 {
		m += 12
		y -= 1
	}
	YEAR_DELTA :: 399_999
	BASE_DAY :: 365 * (1970 + YEAR_DELTA) + (1970 + YEAR_DELTA) / 4 - (1970 + YEAR_DELTA) / 100 + (1970 + YEAR_DELTA) / 400
	day_from_year := 365 * (y + YEAR_DELTA) + (y + YEAR_DELTA) / 4 - (y + YEAR_DELTA) / 100 + (y + YEAR_DELTA) / 400 - BASE_DAY
	COMMON := [12]i64{0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334}
	LEAP := [12]i64{0, 31, 60, 91, 121, 152, 182, 213, 244, 274, 305, 335}
	if y % 4 != 0 || (y % 100 == 0 && y % 400 != 0) {
		day_from_year += COMMON[m]
	} else {
		day_from_year += LEAP[m]
	}
	return f64(day_from_year - 1) + to_integer(date)
}

make_time :: proc "contextless" (h, m, s, ms: f64) -> f64 {
	if !(layout.is_finite(h) && layout.is_finite(m) && layout.is_finite(s) && layout.is_finite(ms)) {
		return math.nan_f64()
	}
	return to_integer(h) * 3_600_000 + to_integer(m) * 60_000 + to_integer(s) * 1000 + to_integer(ms)
}

make_date :: proc "contextless" (day, t: f64) -> f64 {
	if !(layout.is_finite(day) && layout.is_finite(t)) {
		return math.nan_f64()
	}
	if t == 0 && day != 0 {
		return day * MS_PER_DAY
	}
	return t + day * MS_PER_DAY
}

floor_div :: proc "contextless" (a, b: i64) -> i64 {
	q := a / b
	if (a % b != 0) && ((a < 0) != (b < 0)) {
		q -= 1
	}
	return q
}

// The year, the month (from 0) and the day of a count of days since 1970.
year_month_day :: proc "contextless" (days: i64) -> (year, month, day: i64) {
	z := days + 719_468
	era := floor_div(z, 146_097)
	doe := z - era * 146_097
	yoe := (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
	doy := doe - (365 * yoe + yoe / 4 - yoe / 100)
	mp := (5 * doy + 2) / 153
	day = doy - (153 * mp + 2) / 5 + 1
	month = mp < 10 ? mp + 2 : mp - 10
	year = yoe + era * 400 + (month <= 1 ? 1 : 0)
	return
}

// The local time zone of JavaScript, which the port takes from the render's options
// (`time_zone`): the zone of a TZif file, with the rule of its footer after its last change. A
// name that has no file is UTC, as it is for JavaScript.

@(private = "file")
Rule_Date :: struct {
	kind:  enum u8 {
		Month_Week_Day,
		Julian, // Jn: 1 to 365, February 29 never counted
		Day, // n: 0 to 365
	},
	month: i64,
	week:  i64,
	day:   i64,
	// Seconds after midnight, local time before the change.
	time:  i64,
}

@(private = "file")
Rule :: struct {
	std_offset: i64,
	dst_offset: i64,
	has_dst:    bool,
	start, end: Rule_Date,
}

@(private = "file")
Zone :: struct {
	// Transitions in seconds since 1970 (UTC), and the offset in seconds after each.
	times:   []i64,
	offsets: []i64,
	initial: i64,
	rule:    Maybe(Rule),
}

// The zones that renders have used, by name, each read one time and kept for the program.
// Renders on several threads share them, behind a lock; a zone does not change once it is read.
@(private = "file")
zones: map[string]^Zone

@(private = "file")
zones_lock: sync.Mutex

// The zone of the render on this thread (`use_zone`): nil for UTC.
@(private = "file", thread_local)
current: ^Zone

// The zone of this thread as a value to give back to `restore_zone`. A render that starts inside
// a callback of another render (a measurer that renders a chart) must not change the outer zone.
zone_in_use :: proc() -> rawptr {
	return current
}

restore_zone :: proc(zone: rawptr) {
	current = (^Zone)(zone)
}

// Makes a zone the local time zone of this thread: a name of the time zone database
// (`Europe/Paris`), or the path of a TZif file (`/etc/localtime`); nil, "" or "UTC" for UTC.
use_zone :: proc(name: Maybe(string)) {
	n := strings.trim_prefix(name.? or_else "", ":")
	if n == "" || n == "UTC" {
		current = nil
		return
	}
	sync.mutex_lock(&zones_lock)
	defer sync.mutex_unlock(&zones_lock)
	if z, found := zones[n]; found {
		current = z
		return
	}
	context.allocator = runtime.heap_allocator()
	z := new(Zone)
	path := strings.has_prefix(n, "/") ? n : strings.concatenate({"/usr/share/zoneinfo/", n})
	if data, err := os.read_entire_file(path, context.allocator); err == nil {
		read_tzif(z, data)
	}
	zones[strings.clone(n)] = z
	current = z
}

@(private = "file")
be :: proc "contextless" (b: []u8, at, n: int) -> i64 {
	v: u64 = 0
	for i in 0 ..< n {
		v = v << 8 | u64(b[at + i])
	}
	if n == 4 {
		return i64(i32(u32(v)))
	}
	return i64(v)
}

// A TZif file (RFC 8536), version 2 or later: the 64-bit block and the footer's rule.
@(private = "file")
read_tzif :: proc(zone: ^Zone, b: []u8) {
	if len(b) < 44 || string(b[:4]) != "TZif" || b[4] < '2' {
		return
	}
	counts :: proc(b: []u8, at: int) -> (isut, isstd, leap, time, type, char: int) {
		return int(be(b, at + 20, 4)), int(be(b, at + 24, 4)), int(be(b, at + 28, 4)), int(be(b, at + 32, 4)), int(be(b, at + 36, 4)), int(be(b, at + 40, 4))
	}
	isut, isstd, leap, timecnt, typecnt, charcnt := counts(b, 0)
	at := 44 + timecnt * 5 + typecnt * 6 + charcnt + leap * 8 + isstd + isut
	if len(b) < at + 44 || string(b[at:at + 4]) != "TZif" {
		return
	}
	isut, isstd, leap, timecnt, typecnt, charcnt = counts(b, at)
	at += 44
	end := at + timecnt * 9 + typecnt * 6 + charcnt + leap * 12 + isstd + isut
	if len(b) < end || typecnt == 0 {
		return
	}
	times := make([]i64, timecnt)
	offsets := make([]i64, timecnt)
	types := at + timecnt * 8
	infos := types + timecnt
	for i in 0 ..< timecnt {
		times[i] = be(b, at + i * 8, 8)
		type := int(b[types + i])
		if type >= typecnt {
			return
		}
		offsets[i] = be(b, infos + type * 6, 4)
	}
	zone.times = times
	zone.offsets = offsets
	zone.initial = be(b, infos, 4)
	if end < len(b) && b[end] == '\n' {
		footer := string(b[end + 1:])
		if nl := strings.index_byte(footer, '\n'); nl >= 0 {
			zone.rule = parse_rule(footer[:nl])
		}
	}
}

// A POSIX TZ rule, such as `EST5EDT,M3.2.0,M11.1.0`.
@(private = "file")
parse_rule :: proc(s: string) -> Maybe(Rule) {
	i := 0
	name :: proc(s: string, i: ^int) -> bool {
		if i^ < len(s) && s[i^] == '<' {
			for i^ < len(s) && s[i^] != '>' {
				i^ += 1
			}
			i^ += 1
			return i^ <= len(s)
		}
		start := i^
		for i^ < len(s) && ((s[i^] >= 'A' && s[i^] <= 'Z') || (s[i^] >= 'a' && s[i^] <= 'z')) {
			i^ += 1
		}
		return i^ - start >= 3
	}
	number :: proc(s: string, i: ^int) -> (n: i64, ok: bool) {
		start := i^
		for i^ < len(s) && s[i^] >= '0' && s[i^] <= '9' {
			n = n * 10 + i64(s[i^] - '0')
			i^ += 1
		}
		return n, i^ > start
	}
	// [+-]hh[:mm[:ss]], in seconds.
	clock :: proc(s: string, i: ^int) -> (t: i64, ok: bool) {
		sign: i64 = 1
		if i^ < len(s) && (s[i^] == '+' || s[i^] == '-') {
			sign = s[i^] == '-' ? -1 : 1
			i^ += 1
		}
		h := number(s, i) or_return
		t = h * 3600
		if i^ < len(s) && s[i^] == ':' {
			i^ += 1
			m := number(s, i) or_return
			t += m * 60
			if i^ < len(s) && s[i^] == ':' {
				i^ += 1
				sec := number(s, i) or_return
				t += sec
			}
		}
		return sign * t, true
	}
	date :: proc(s: string, i: ^int) -> (d: Rule_Date, ok: bool) {
		if i^ >= len(s) {
			return
		}
		switch s[i^] {
		case 'M':
			i^ += 1
			d.kind = .Month_Week_Day
			d.month = number(s, i) or_return
			if i^ >= len(s) || s[i^] != '.' {
				return
			}
			i^ += 1
			d.week = number(s, i) or_return
			if i^ >= len(s) || s[i^] != '.' {
				return
			}
			i^ += 1
			d.day = number(s, i) or_return
		case 'J':
			i^ += 1
			d.kind = .Julian
			d.day = number(s, i) or_return
		case:
			d.kind = .Day
			d.day = number(s, i) or_return
		}
		d.time = 7200
		if i^ < len(s) && s[i^] == '/' {
			i^ += 1
			d.time = clock(s, i) or_return
		}
		return d, true
	}
	r: Rule
	if !name(s, &i) {
		return nil
	}
	std, ok := clock(s, &i)
	if !ok {
		return nil
	}
	r.std_offset = -std
	if i >= len(s) {
		return r
	}
	if !name(s, &i) {
		return nil
	}
	r.has_dst = true
	r.dst_offset = r.std_offset + 3600
	if i < len(s) && s[i] != ',' {
		dst, dst_ok := clock(s, &i)
		if !dst_ok {
			return nil
		}
		r.dst_offset = -dst
	}
	if i >= len(s) || s[i] != ',' {
		return nil
	}
	i += 1
	r.start = date(s, &i) or_else Rule_Date{}
	if i >= len(s) || s[i] != ',' {
		return nil
	}
	i += 1
	end_ok: bool
	r.end, end_ok = date(s, &i)
	if !end_ok {
		return nil
	}
	return r
}

@(private = "file")
is_leap :: proc "contextless" (y: i64) -> bool {
	return y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)
}

// The local time (seconds since 1970, as if it were UTC) at which a rule changes in a year.
@(private = "file")
rule_local :: proc "contextless" (d: Rule_Date, year: i64) -> i64 {
	start := i64(make_day(f64(year), 0, 1))
	day: i64
	switch d.kind {
	case .Julian:
		day = d.day - 1
		if is_leap(year) && d.day >= 60 {
			day += 1
		}
	case .Day:
		day = d.day
	case .Month_Week_Day:
		first := i64(make_day(f64(year), f64(d.month - 1), 1))
		weekday := (first + 4) %% 7
		day = first - start + (d.day - weekday + 7) % 7 + (d.week - 1) * 7
		days_in_month := i64(make_day(f64(year), f64(d.month), 1)) - first
		for day - (first - start) >= days_in_month {
			day -= 7
		}
	}
	return (start + day) * 86_400 + d.time
}

// The offset, in seconds, of the rule at an instant (seconds since 1970).
@(private = "file")
rule_offset :: proc "contextless" (r: Rule, at: i64) -> i64 {
	if !r.has_dst {
		return r.std_offset
	}
	year, _, _ := year_month_day(floor_div(at + r.std_offset, 86_400))
	start := rule_local(r.start, year) - r.std_offset
	end := rule_local(r.end, year) - r.dst_offset
	if start < end {
		return start <= at && at < end ? r.dst_offset : r.std_offset
	}
	return end <= at && at < start ? r.std_offset : r.dst_offset
}

// The offset, in seconds, at an instant in seconds since 1970.
@(private = "file")
offset_at :: proc "contextless" (at: i64) -> i64 {
	zone := current
	if zone == nil {
		return 0
	}
	n := len(zone.times)
	if n == 0 || at < zone.times[0] {
		if n == 0 {
			if r, ok := zone.rule.?; ok {
				return rule_offset(r, at)
			}
		}
		return zone.initial
	}
	if at >= zone.times[n - 1] {
		if r, ok := zone.rule.?; ok {
			return rule_offset(r, at)
		}
		return zone.offsets[n - 1]
	}
	lo, hi := 0, n - 1
	for lo < hi {
		mid := (lo + hi + 1) / 2
		if zone.times[mid] <= at {
			lo = mid
		} else {
			hi = mid - 1
		}
	}
	return zone.offsets[lo]
}

// V8's `LocalOffsetInMs` from a UTC time: the offset that ICU gives.
local_offset :: proc(t: i64) -> i64 {
	return offset_at(floor_div(t, 1000)) * 1000
}

// The offset of a local time, as ICU's `getOffsetFromLocal` gives it with the former offset
// for a skipped and for a repeated time: the offset after a change applies from the later of
// its two local times on.
local_offset_from_local :: proc(local: i64) -> i64 {
	l := floor_div(local, 1000)
	// The changes within two days of the local time.
	Change :: struct {
		at, before, after: i64,
	}
	changes: [16]Change
	count := 0
	lo, hi := l - 2 * 86_400, l + 2 * 86_400
	add :: proc(changes: ^[16]Change, count: ^int, at: i64) {
		before, after := offset_at(at - 1), offset_at(at)
		if before != after && count^ < 16 {
			for k in 0 ..< count^ {
				if changes[k].at == at {
					return
				}
			}
			changes[count^] = {at, before, after}
			count^ += 1
		}
	}
	zone := current
	if zone == nil {
		return 0
	}
	// The first change at `lo` or later, then each up to `hi`.
	first, last := 0, len(zone.times)
	for first < last {
		mid := (first + last) / 2
		if zone.times[mid] < lo {
			first = mid + 1
		} else {
			last = mid
		}
	}
	for i := first; i < len(zone.times) && zone.times[i] <= hi; i += 1 {
		add(&changes, &count, zone.times[i])
	}
	if r, ok := zone.rule.?; ok && r.has_dst {
		year, _, _ := year_month_day(floor_div(l, 86_400))
		for y in year - 1 ..= year + 1 {
			for t in ([2]i64{rule_local(r.start, y) - r.std_offset, rule_local(r.end, y) - r.dst_offset}) {
				if t >= lo && t <= hi && (len(zone.times) == 0 || t > zone.times[len(zone.times) - 1]) {
					add(&changes, &count, t)
				}
			}
		}
	}
	if count == 0 {
		return offset_at(l) * 1000
	}
	for i in 1 ..< count {
		for j := i; j > 0 && changes[j].at < changes[j - 1].at; j -= 1 {
			changes[j], changes[j - 1] = changes[j - 1], changes[j]
		}
	}
	offset := changes[0].before
	for c in changes[:count] {
		if local >= (c.at + max(c.before, c.after)) * 1000 {
			offset = c.after
		}
	}
	return offset * 1000
}

to_local :: proc(t: f64) -> i64 {
	ms := i64(t)
	return ms + local_offset(ms)
}

to_utc :: proc(local: i64) -> i64 {
	return local - local_offset_from_local(local)
}

// V8's `SetLocalDateValue`: a local time value made UTC.
set_local_value :: proc(t: f64) -> f64 {
	if t >= -MAX_TIME_BEFORE_UTC && t <= MAX_TIME_BEFORE_UTC {
		return time_clip(f64(to_utc(i64(t))))
	}
	return math.nan_f64()
}

Local :: struct {
	year, month, day, weekday, hours, minutes, seconds, ms: i64,
	days, time_in_day:                                      i64,
}

local_fields :: proc(t: f64) -> Local {
	l := to_local(t)
	f: Local
	f.days = floor_div(l, MS_PER_DAY)
	f.time_in_day = l - f.days * MS_PER_DAY
	f.year, f.month, f.day = year_month_day(f.days)
	f.weekday = (f.days + 4) %% 7
	f.hours = f.time_in_day / 3_600_000
	f.minutes = f.time_in_day / 60_000 % 60
	f.seconds = f.time_in_day / 1000 % 60
	f.ms = f.time_in_day % 1000
	return f
}

get_full_year :: proc(t: f64) -> f64 {
	return math.is_nan(t) ? t : f64(local_fields(t).year)
}
get_month :: proc(t: f64) -> f64 {
	return math.is_nan(t) ? t : f64(local_fields(t).month)
}
get_date :: proc(t: f64) -> f64 {
	return math.is_nan(t) ? t : f64(local_fields(t).day)
}
get_day :: proc(t: f64) -> f64 {
	return math.is_nan(t) ? t : f64(local_fields(t).weekday)
}
get_hours :: proc(t: f64) -> f64 {
	return math.is_nan(t) ? t : f64(local_fields(t).hours)
}
get_minutes :: proc(t: f64) -> f64 {
	return math.is_nan(t) ? t : f64(local_fields(t).minutes)
}
get_seconds :: proc(t: f64) -> f64 {
	return math.is_nan(t) ? t : f64(local_fields(t).seconds)
}
get_milliseconds :: proc(t: f64) -> f64 {
	return math.is_nan(t) ? t : f64(local_fields(t).ms)
}
get_utc_seconds :: proc(t: f64) -> f64 {
	return math.is_nan(t) ? t : f64(floor_div(i64(t), 1000) %% 60)
}
// Whole minutes, toward zero, as V8 gives them.
get_timezone_offset :: proc(t: f64) -> f64 {
	if math.is_nan(t) {
		return t
	}
	ms := i64(t)
	return f64((ms - to_local(t)) / 60_000)
}

set_date :: proc(t: f64, dt: f64) -> f64 {
	if math.is_nan(t) {
		return t
	}
	f := local_fields(t)
	return set_local_value(make_date(make_day(f64(f.year), f64(f.month), dt), f64(f.time_in_day)))
}

set_month :: proc(t: f64, month: f64, dt: Maybe(f64) = nil) -> f64 {
	if math.is_nan(t) {
		return t
	}
	f := local_fields(t)
	return set_local_value(make_date(make_day(f64(f.year), month, dt.? or_else f64(f.day)), f64(f.time_in_day)))
}

set_full_year :: proc(t: f64, year: f64, month: Maybe(f64) = nil, dt: Maybe(f64) = nil) -> f64 {
	m, d, time_in_day: f64 = 0, 1, 0
	if !math.is_nan(t) {
		f := local_fields(t)
		m, d, time_in_day = f64(f.month), f64(f.day), f64(f.time_in_day)
	}
	return set_local_value(make_date(make_day(year, month.? or_else m, dt.? or_else d), time_in_day))
}

set_hours :: proc(t: f64, h: f64, m: Maybe(f64) = nil, s: Maybe(f64) = nil, ms: Maybe(f64) = nil) -> f64 {
	if math.is_nan(t) {
		return t
	}
	f := local_fields(t)
	return set_local_value(
		make_date(
			f64(f.days),
			make_time(h, m.? or_else f64(f.time_in_day / 60_000 % 60), s.? or_else f64(f.time_in_day / 1000 % 60), ms.? or_else f64(f.time_in_day % 1000)),
		),
	)
}

// `new Date(year, month, day, hours, minutes, seconds, ms)`.
date_local :: proc(year: f64, month: f64, day: f64 = 1, h: f64 = 0, m: f64 = 0, s: f64 = 0, ms: f64 = 0) -> f64 {
	year := year
	if !math.is_nan(year) {
		y := to_integer(year)
		if 0 <= y && y <= 99 {
			year = 1900 + y
		}
	}
	return set_local_value(make_date(make_day(year, month, day), make_time(h, m, s, ms)))
}

// `Date.UTC(year, month, day, hours, minutes, seconds, ms)`.
date_utc :: proc(year: f64, month: f64, day: f64 = 1, h: f64 = 0, m: f64 = 0, s: f64 = 0, ms: f64 = 0) -> f64 {
	year := year
	if !math.is_nan(year) {
		y := to_integer(year)
		if 0 <= y && y <= 99 {
			year = 1900 + y
		}
	}
	return time_clip(make_date(make_day(year, month, day), make_time(h, m, s, ms)))
}

// `Date.now()`.
date_now :: proc() -> f64 {
	return f64(floor_div(time.to_unix_nanoseconds(time.now()), 1_000_000))
}

// `new Date(text)`: V8's date parser, which reads ES5 ISO dates and the legacy forms that
// browsers accept. It reads UTF-16 units; a NUL ends the text.

@(private = "file")
NONE :: min(i32)

@(private = "file")
Token_Tag :: enum {
	Invalid,
	Unknown,
	White_Space,
	Number,
	Symbol,
	End_Of_Input,
	Keyword,
}

@(private = "file")
Keyword_Type :: enum {
	Invalid,
	Month_Name,
	Time_Zone_Name,
	Time_Separator,
	Am_Pm,
}

@(private = "file")
Token :: struct {
	tag:     Token_Tag,
	keyword: Keyword_Type,
	length:  i32,
	value:   i32,
}

@(private = "file")
KEYWORDS := [?]struct {
	prefix: [3]u16,
	type:   Keyword_Type,
	value:  i32,
} {
	{{'j', 'a', 'n'}, .Month_Name, 1},
	{{'f', 'e', 'b'}, .Month_Name, 2},
	{{'m', 'a', 'r'}, .Month_Name, 3},
	{{'a', 'p', 'r'}, .Month_Name, 4},
	{{'m', 'a', 'y'}, .Month_Name, 5},
	{{'j', 'u', 'n'}, .Month_Name, 6},
	{{'j', 'u', 'l'}, .Month_Name, 7},
	{{'a', 'u', 'g'}, .Month_Name, 8},
	{{'s', 'e', 'p'}, .Month_Name, 9},
	{{'o', 'c', 't'}, .Month_Name, 10},
	{{'n', 'o', 'v'}, .Month_Name, 11},
	{{'d', 'e', 'c'}, .Month_Name, 12},
	{{'a', 'm', 0}, .Am_Pm, 0},
	{{'p', 'm', 0}, .Am_Pm, 12},
	{{'u', 't', 0}, .Time_Zone_Name, 0},
	{{'u', 't', 'c'}, .Time_Zone_Name, 0},
	{{'z', 0, 0}, .Time_Zone_Name, 0},
	{{'g', 'm', 't'}, .Time_Zone_Name, 0},
	{{'c', 'd', 't'}, .Time_Zone_Name, -5},
	{{'c', 's', 't'}, .Time_Zone_Name, -6},
	{{'e', 'd', 't'}, .Time_Zone_Name, -4},
	{{'e', 's', 't'}, .Time_Zone_Name, -5},
	{{'m', 'd', 't'}, .Time_Zone_Name, -6},
	{{'m', 's', 't'}, .Time_Zone_Name, -7},
	{{'p', 'd', 't'}, .Time_Zone_Name, -7},
	{{'p', 's', 't'}, .Time_Zone_Name, -8},
	{{'t', 0, 0}, .Time_Separator, 0},
}

@(private = "file")
Scanner :: struct {
	units: []u16,
	index: int,
	ch:    u32,
	next:  Token,
}

@(private = "file")
reader_next :: proc(s: ^Scanner) {
	s.ch = s.index < len(s.units) ? u32(s.units[s.index]) : 0
	s.index += 1
}

// JavaScript's WhiteSpace, without the line terminators.
@(private = "file")
is_white_space :: proc(c: u32) -> bool {
	return shared.is_space(rune(c)) && c != 10 && c != 13 && c != 0x2028 && c != 0x2029
}

@(private = "file")
scan :: proc(s: ^Scanner) -> Token {
	pre := s.index
	if s.ch == 0 {
		return {tag = .End_Of_Input}
	}
	if shared.is_digit(rune(s.ch)) {
		// At most nine significant digits; the rest are read and dropped.
		n: i32 = 0
		i := 0
		for s.ch == '0' {
			reader_next(s)
		}
		for shared.is_digit(rune(s.ch)) {
			if i < 9 {
				n = n * 10 + i32(s.ch - '0')
			}
			i += 1
			reader_next(s)
		}
		return {tag = .Number, value = n, length = i32(s.index - pre)}
	}
	switch s.ch {
	case ':', '-', '+', '.', ')':
		c := s.ch
		reader_next(s)
		return {tag = .Symbol, value = i32(c)}
	}
	if s.ch >= 'A' && !is_white_space(s.ch) {
		prefix: [3]u16
		length: i32 = 0
		for ; s.ch >= 'A' && !is_white_space(s.ch); length += 1 {
			if length < 3 {
				prefix[length] = u16(s.ch | 0x20)
			}
			reader_next(s)
		}
		for k in KEYWORDS {
			if k.prefix == prefix && (length <= 3 || k.type == .Month_Name) {
				return {tag = .Keyword, keyword = k.type, value = k.value, length = length}
			}
		}
		return {tag = .Keyword, keyword = .Invalid, length = length}
	}
	if shared.is_space(rune(s.ch)) {
		reader_next(s)
		return {tag = .White_Space, length = i32(s.index - pre)}
	}
	if s.ch == '(' {
		balance := 0
		for {
			if s.ch == ')' {
				balance -= 1
			} else if s.ch == '(' {
				balance += 1
			}
			reader_next(s)
			if !(balance > 0 && s.ch != 0) {
				break
			}
		}
		return {tag = .Unknown}
	}
	reader_next(s)
	return {tag = .Unknown}
}

@(private = "file")
take :: proc(s: ^Scanner) -> Token {
	t := s.next
	s.next = scan(s)
	return t
}

@(private = "file")
skip_symbol :: proc(s: ^Scanner, c: u32) -> bool {
	if is_symbol(s.next, c) {
		s.next = scan(s)
		return true
	}
	return false
}

@(private = "file")
is_symbol :: proc(t: Token, c: u32) -> bool {
	return t.tag == .Symbol && u32(t.value) == c
}

@(private = "file")
is_sign :: proc(t: Token) -> bool {
	return t.tag == .Symbol && (t.value == '+' || t.value == '-')
}

@(private = "file")
is_fixed :: proc(t: Token, n: i32) -> bool {
	return t.tag == .Number && t.length == n
}

@(private = "file")
is_keyword_z :: proc(t: Token) -> bool {
	return t.tag == .Keyword && t.keyword == .Time_Zone_Name && t.length == 1 && t.value == 0
}

@(private = "file")
between :: proc(x, lo, hi: i32) -> bool {
	return x >= lo && x <= hi
}

@(private = "file")
Time_Zone :: struct {
	sign, hour, minute: i32,
}

@(private = "file")
tz_set :: proc(tz: ^Time_Zone, offset_in_hours: i32) {
	tz.sign = offset_in_hours < 0 ? -1 : 1
	tz.hour = offset_in_hours * tz.sign
	tz.minute = 0
}

@(private = "file")
Clock :: struct {
	comp:        [4]i32,
	index:       int,
	hour_offset: i32,
}

@(private = "file")
clock_add :: proc(c: ^Clock, n: i32) -> bool {
	if c.index < 4 {
		c.comp[c.index] = n
		c.index += 1
		return true
	}
	return false
}

@(private = "file")
clock_add_final :: proc(c: ^Clock, n: i32) -> bool {
	if !clock_add(c, n) {
		return false
	}
	for c.index < 4 {
		c.comp[c.index] = 0
		c.index += 1
	}
	return true
}

@(private = "file")
clock_expecting :: proc(c: Clock, n: i32) -> bool {
	return (c.index == 1 && between(n, 0, 59)) || (c.index == 2 && between(n, 0, 59)) || (c.index == 3 && between(n, 0, 999))
}

@(private = "file")
Day :: struct {
	comp:        [3]i32,
	index:       int,
	named_month: i32,
	iso:         bool,
}

@(private = "file")
day_add :: proc(d: ^Day, n: i32) -> bool {
	if d.index < 3 {
		d.comp[d.index] = n
		d.index += 1
		return true
	}
	return false
}

@(private = "file")
read_milliseconds :: proc(t: Token) -> i32 {
	number, length := t.value, t.length
	if length == 1 {
		number *= 100
	} else if length == 2 {
		number *= 10
	} else if length > 3 {
		if length > 9 {
			length = 9
		}
		factor: i32 = 1
		for {
			factor *= 10
			length -= 1
			if length <= 3 {
				break
			}
		}
		number /= factor
	}
	return number
}

@(private = "file")
parse_es5 :: proc(s: ^Scanner, day: ^Day, clock: ^Clock, tz: ^Time_Zone) -> Token {
	// Parse mandatory date: [('-'|'+')yy]yyyy[':'MM[':'DD]]
	if is_sign(s.next) {
		// Keep the sign token, so invalid dates can be detected later.
		sign_token := take(s)
		if !is_fixed(s.next, 6) {
			return sign_token
		}
		sign: i32 = sign_token.value == '+' ? 1 : -1
		year := take(s).value
		if sign < 0 && year == 0 {
			return sign_token
		}
		day_add(day, sign * year)
	} else if is_fixed(s.next, 4) {
		day_add(day, take(s).value)
	} else {
		return take(s)
	}
	if skip_symbol(s, '-') {
		if !is_fixed(s.next, 2) || !between(s.next.value, 1, 12) {
			return take(s)
		}
		day_add(day, take(s).value)
		if skip_symbol(s, '-') {
			if !is_fixed(s.next, 2) || !between(s.next.value, 1, 31) {
				return take(s)
			}
			day_add(day, take(s).value)
		}
	}
	// Check for optional time: 'T'HH':'mm[':'ss['.'sss]]Z
	if !(s.next.tag == .Keyword && s.next.keyword == .Time_Separator) {
		if s.next.tag != .End_Of_Input {
			return take(s)
		}
	} else {
		// ES5 Date Time String time part is present.
		take(s)
		if !is_fixed(s.next, 2) || !between(s.next.value, 0, 24) {
			return {tag = .Invalid}
		}
		// Allow 24:00[:00[.000]], but no other time starting with 24.
		hour_is_24 := s.next.value == 24
		clock_add(clock, take(s).value)
		if !skip_symbol(s, ':') {
			return {tag = .Invalid}
		}
		if !is_fixed(s.next, 2) || !between(s.next.value, 0, 59) || (hour_is_24 && s.next.value > 0) {
			return {tag = .Invalid}
		}
		clock_add(clock, take(s).value)
		if skip_symbol(s, ':') {
			if !is_fixed(s.next, 2) || !between(s.next.value, 0, 59) || (hour_is_24 && s.next.value > 0) {
				return {tag = .Invalid}
			}
			clock_add(clock, take(s).value)
			if skip_symbol(s, '.') {
				if s.next.tag != .Number || (hour_is_24 && s.next.value > 0) {
					return {tag = .Invalid}
				}
				// Allow more or less than the mandated three digits.
				clock_add(clock, read_milliseconds(take(s)))
			}
		}
		// Check for optional timezone designation: 'Z' | ('+'|'-')hh':'mm
		if is_keyword_z(s.next) {
			take(s)
			tz_set(tz, 0)
		} else if is_sign(s.next) {
			tz.sign = take(s).value == '+' ? 1 : -1
			if is_fixed(s.next, 4) {
				// hhmm extension syntax.
				hourmin := take(s).value
				hour := hourmin / 100
				minute := hourmin % 100
				if !between(hour, 0, 23) || !between(minute, 0, 59) {
					return {tag = .Invalid}
				}
				tz.hour = hour
				tz.minute = minute
			} else {
				if !is_fixed(s.next, 2) || !between(s.next.value, 0, 23) {
					return {tag = .Invalid}
				}
				tz.hour = take(s).value
				if !skip_symbol(s, ':') {
					return {tag = .Invalid}
				}
				if !is_fixed(s.next, 2) || !between(s.next.value, 0, 59) {
					return {tag = .Invalid}
				}
				tz.minute = take(s).value
			}
		}
		if s.next.tag != .End_Of_Input {
			return {tag = .Invalid}
		}
	}
	// Successfully parsed ES5 Date Time String: a date alone is UTC, a date and a time local.
	if tz.hour == NONE && clock.index == 0 {
		tz_set(tz, 0)
	}
	day.iso = true
	return {tag = .End_Of_Input}
}

// `new Date(text)` for a string: the time value, or NaN.
date_parse :: proc(text: string) -> f64 {
	s := Scanner{units = shared.utf16_units(text)}
	reader_next(s = &s)
	s.next = scan(&s)
	tz := Time_Zone{NONE, NONE, NONE}
	clock := Clock{hour_offset = NONE}
	day := Day{named_month = NONE}

	token := parse_es5(&s, &day, &clock, &tz)
	if token.tag == .Invalid {
		return math.nan_f64()
	}
	has_read_number := day.index > 0
	for ; token.tag != .End_Of_Input; token = take(&s) {
		if token.tag == .Number {
			has_read_number = true
			n := token.value
			if skip_symbol(&s, ':') {
				if skip_symbol(&s, ':') {
					// n + "::"
					if clock.index != 0 {
						return math.nan_f64()
					}
					clock_add(&clock, n)
					clock_add(&clock, 0)
				} else {
					// n + ":"
					if !clock_add(&clock, n) {
						return math.nan_f64()
					}
					if is_symbol(s.next, '.') {
						take(&s)
					}
				}
			} else if skip_symbol(&s, '.') && clock_expecting(clock, n) {
				clock_add(&clock, n)
				if s.next.tag != .Number {
					return math.nan_f64()
				}
				ms := read_milliseconds(take(&s))
				if ms < 0 {
					return math.nan_f64()
				}
				clock_add_final(&clock, ms)
			} else if tz.hour != NONE && tz.minute == NONE && between(n, 0, 59) {
				tz.minute = n
			} else if clock_expecting(clock, n) {
				clock_add_final(&clock, n)
				// Require end, white space, "Z", "+" or "-" immediately after finalizing time.
				peek := s.next
				if peek.tag != .End_Of_Input && peek.tag != .White_Space && !is_keyword_z(peek) && !is_sign(peek) {
					return math.nan_f64()
				}
			} else {
				if !day_add(&day, n) {
					return math.nan_f64()
				}
				skip_symbol(&s, '-')
			}
		} else if token.tag == .Keyword {
			if token.keyword == .Am_Pm && clock.index != 0 {
				clock.hour_offset = token.value
			} else if token.keyword == .Month_Name {
				day.named_month = token.value
				skip_symbol(&s, '-')
			} else if token.keyword == .Time_Zone_Name && has_read_number {
				tz_set(&tz, token.value)
			} else {
				// Garbage words are illegal if a number has been read.
				if has_read_number {
					return math.nan_f64()
				}
				// The first number has to be separated from garbage words by whitespace or other
				// separators.
				if s.next.tag == .Number {
					return math.nan_f64()
				}
			}
		} else if is_sign(token) && ((tz.hour == 0 && tz.minute == 0) || clock.index != 0) {
			// Parse UTC offset (only after UTC or time).
			tz.sign = token.value == '+' ? 1 : -1
			// The following number may be empty.
			n: i32 = 0
			length: i32 = 0
			if s.next.tag == .Number {
				t := take(&s)
				length = t.length
				n = t.value
			}
			has_read_number = true
			if is_symbol(s.next, ':') {
				tz.hour = n
				tz.minute = NONE
			} else if length == 2 || length == 1 {
				// Handle time zones like GMT-8
				tz.hour = n
				tz.minute = 0
			} else if length == 4 || length == 3 {
				// Handle time zones like GMT-0800
				tz.hour = n / 100
				tz.minute = n % 100
			} else {
				// No need to accept time zones like GMT-12345
				return math.nan_f64()
			}
		} else if (is_sign(token) || is_symbol(token, ')')) && has_read_number {
			// Extra sign or ')' is illegal if a number has been read.
			return math.nan_f64()
		}
		// Ignore other characters and whitespace.
	}

	// The day.
	if day.index < 1 {
		return math.nan_f64()
	}
	for day.index < 3 {
		day.comp[day.index] = 1
		day.index += 1
	}
	year: i32 = 0 // Default year is 0 (=> 2000) for KJS compatibility.
	month, mday: i32
	if day.named_month == NONE {
		if day.iso || !between(day.comp[0], 1, 31) {
			year, month, mday = day.comp[0], day.comp[1], day.comp[2]
		} else {
			month, mday, year = day.comp[0], day.comp[1], day.comp[2]
		}
	} else {
		month = day.named_month
		if !between(day.comp[0], 1, 31) {
			year, mday = day.comp[0], day.comp[1]
		} else {
			mday, year = day.comp[0], day.comp[1]
		}
	}
	if !day.iso {
		if between(year, 0, 49) {
			year += 2000
		} else if between(year, 50, 99) {
			year += 1900
		}
	}
	if !between(month, 1, 12) || !between(mday, 1, 31) {
		return math.nan_f64()
	}

	// The time.
	for clock.index < 4 {
		clock.comp[clock.index] = 0
		clock.index += 1
	}
	hour, minute, second, milli := clock.comp[0], clock.comp[1], clock.comp[2], clock.comp[3]
	if clock.hour_offset != NONE {
		if !between(hour, 0, 12) {
			return math.nan_f64()
		}
		hour %= 12
		hour += clock.hour_offset
	}
	if !between(hour, 0, 23) || !between(minute, 0, 59) || !between(second, 0, 59) || !between(milli, 0, 999) {
		// A 24th hour is allowed if minutes, seconds, and milliseconds are 0
		if hour != 24 || minute != 0 || second != 0 || milli != 0 {
			return math.nan_f64()
		}
	}

	// The time zone.
	offset := math.nan_f64()
	if tz.sign != NONE {
		if tz.hour == NONE {
			tz.hour = 0
		}
		if tz.minute == NONE {
			tz.minute = 0
		}
		// Unsigned, as V8 counts them, and at most a small integer.
		total := u32(tz.hour) * 3600 + u32(tz.minute) * 60
		if total > u32(max(i32)) {
			return math.nan_f64()
		}
		offset = f64(i32(total))
		if tz.sign < 0 {
			offset = -offset
		}
	}

	date := make_date(make_day(f64(year), f64(month - 1), f64(mday)), make_time(f64(hour), f64(minute), f64(second), f64(milli)))
	if math.is_nan(offset) {
		if date < -MAX_TIME_BEFORE_UTC || date > MAX_TIME_BEFORE_UTC || math.is_nan(date) {
			return math.nan_f64()
		}
		date = f64(to_utc(i64(date)))
	} else {
		date -= offset * 1000
	}
	return time_clip(date)
}
