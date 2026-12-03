// Port of src/diagrams/gantt/dates.ts.
package diagram_gantt

import "core:math"
import "core:strings"
import layout "../../layout"
import shared "../../shared"

// The parts of dayjs 1.11 that Mermaid's gantt code relies on, with the plugins it loads (custom parse format,
// advanced format, ISO week) and the English locale: strict parsing against a format, formatting, and calendar
// arithmetic, all in local time. Quirks are kept, because a date is accepted only when formatting the parsed
// result gives back the input.

MONTHS := [12]string{"January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"}
WEEKDAYS := [7]string{"Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"}

@(private = "file")
DAY :: 86400000
@(private = "file")
WEEK :: 7 * DAY

Unit :: enum u8 {
	ms,
	s,
	m,
	h,
	d,
	w,
	M,
	y,
}

is_valid :: proc(date: f64) -> bool {
	return !math.is_nan(date)
}

@(private = "file")
pad :: proc(value: f64, length: int) -> string {
	s := shared.js_number(value)
	return len(s) >= length ? s : strings.concatenate({strings.repeat("0", length - len(s)), s})
}

@(private = "file")
ordinal :: proc(n: f64) -> string {
	s := [4]string{"th", "st", "nd", "rd"}
	v := math.mod(n, 100)
	suffix := s[0]
	// s[(v - 20) % 10] || s[v] || s[0]
	if k := math.mod(v - 20, 10); k >= 0 && k < 4 && k == math.floor(k) {
		suffix = s[int(k)]
	} else if v >= 0 && v < 4 && v == math.floor(v) {
		suffix = s[int(v)]
	}
	return strings.concatenate({shared.js_number(n), suffix})
}

@(private = "file")
utc_offset :: proc(date: f64) -> f64 {
	offset := -shared.js_round(get_timezone_offset(date) / 15) * 15
	return offset == 0 ? 0 : offset
}

@(private = "file")
zone_text :: proc(date: f64) -> string {
	offset := utc_offset(date)
	minutes := abs(offset)
	return strings.concatenate({offset >= 0 ? "+" : "-", pad(math.floor(minutes / 60), 2), ":", pad(math.mod(minutes, 60), 2)})
}

iso_weekday :: proc(date: f64) -> f64 {
	d := get_day(date)
	return d != 0 && !math.is_nan(d) ? d : 7
}

add_days :: proc(date: f64, days: f64) -> f64 {
	return set_date(date, get_date(date) + days)
}

@(private = "file")
days_in_month :: proc(date: f64) -> f64 {
	last := date_local(get_full_year(date), get_month(date) + 1, 0)
	last = set_hours(last, 23, 59, 59, 999)
	return get_date(last)
}

// Sets the month or the year, keeping the day of the month unless the new month is shorter.
@(private = "file")
set_calendar :: proc(date: f64, month: Maybe(f64), year: Maybe(f64)) -> f64 {
	next := set_date(date, 1)
	if m, ok := month.?; ok {
		next = set_month(next, m)
	} else {
		next = set_full_year(next, year.?)
	}
	return set_date(next, layout.js_min(get_date(date), days_in_month(next)))
}

add :: proc(date: f64, amount: f64, unit: Unit) -> f64 {
	#partial switch unit {
	case .M:
		return set_calendar(date, get_month(date) + amount, nil)
	case .y:
		return set_calendar(date, nil, get_full_year(date) + amount)
	case .d:
		return add_days(date, shared.js_round(amount))
	case .w:
		return add_days(date, shared.js_round(7 * amount))
	case .h:
		return time_clip(date + amount * 3600000)
	case .m:
		return time_clip(date + amount * 60000)
	case .s:
		return time_clip(date + amount * 1000)
	}
	return time_clip(date + amount)
}

@(private = "file")
week_thursday :: proc(date: f64) -> f64 {
	return add_days(date, 4 - iso_weekday(date))
}

@(private = "file")
iso_week :: proc(date: f64) -> f64 {
	thursday := week_thursday(date)
	jan1 := date_local(get_full_year(thursday), 0, 1)
	weekday := iso_weekday(jan1)
	first := add_days(jan1, 4 - weekday + (weekday > 4 ? 7 : 0))
	zone_delta := (utc_offset(first) - utc_offset(thursday)) * 60000
	weeks := (thursday - first - zone_delta) / WEEK
	w := weeks < 0 ? math.ceil(weeks) : math.floor(weeks)
	if weeks < 0 && w == 0 {
		w = 0
	}
	return w + 1
}

// const RE_ADVANCED = /\[([^\]]+)]|Q|wo|ww|w|WW|W|zzz|z|gggg|GGGG|Do|X|x|k{1,2}|S/g;
// const RE_FORMAT = /\[([^\]]+)]|YYYY|YY|M{1,4}|D{1,2}|d{1,4}|H{1,2}|h{1,2}|a|A|m{1,2}|s{1,2}|Z{1,2}|SSS/g;
// Each has a matcher: the length of the match at `at`, or 0.

// `\[([^\]]+)]`
// `last_close` is the place of the last `]` of `s` (`last_close_of`), or -1: a `[` after it has no
// end, and is refused with no scan. A format of many `[` with no `]` then takes time in proportion
// to its length, not to the square of it.
@(private = "file")
match_literal :: proc(s: string, at: int, last_close: int) -> int {
	if s[at] != '[' || at >= last_close {
		return 0
	}
	i := at + 1
	for i < len(s) && s[i] != ']' {
		i += 1
	}
	return i < len(s) && i > at + 1 ? i + 1 - at : 0
}

@(private = "file")
last_close_of :: proc(s: string) -> int {
	return strings.last_index_byte(s, ']')
}

@(private = "file")
run_of :: proc(s: string, at: int, c: u8, most: int) -> int {
	n := 0
	for at + n < len(s) && s[at + n] == c && n < most {
		n += 1
	}
	return n
}

@(private = "file")
match_advanced :: proc(s: string, at: int, last_close: int) -> int {
	if n := match_literal(s, at, last_close); n > 0 {
		return n
	}
	ALTS := [?]string{"Q", "wo", "ww", "w", "WW", "W", "zzz", "z", "gggg", "GGGG", "Do", "X", "x"}
	for alt in ALTS {
		if strings.has_prefix(s[at:], alt) {
			return len(alt)
		}
	}
	if n := run_of(s, at, 'k', 2); n > 0 {
		return n
	}
	return s[at] == 'S' ? 1 : 0
}

@(private = "file")
match_format :: proc(s: string, at: int, last_close: int) -> int {
	if n := match_literal(s, at, last_close); n > 0 {
		return n
	}
	if strings.has_prefix(s[at:], "YYYY") {
		return 4
	}
	if strings.has_prefix(s[at:], "YY") {
		return 2
	}
	RUNS := [?]struct {
		c:    u8,
		most: int,
	}{{'M', 4}, {'D', 2}, {'d', 4}, {'H', 2}, {'h', 2}, {'a', 1}, {'A', 1}, {'m', 2}, {'s', 2}, {'Z', 2}}
	for r in RUNS {
		if n := run_of(s, at, r.c, r.most); n > 0 {
			return n
		}
	}
	return strings.has_prefix(s[at:], "SSS") ? 3 : 0
}

@(private = "file")
DEFAULT_FORMAT :: "YYYY-MM-DDTHH:mm:ssZ"

// Returns undefined for the week-of-year and time zone name tokens, which need dayjs plugins Mermaid
// does not load and so fail there.
format :: proc(date: f64, template: string) -> Maybe(string) {
	if !is_valid(date) {
		return "Invalid Date"
	}
	str := template != "" ? template : DEFAULT_FORMAT
	if str == "YYYY-MM-DD" {
		return iso_date(date)
	}
	unsupported := false
	b := strings.builder_make()
	str_close := last_close_of(str)
	for i := 0; i < len(str); {
		n := match_advanced(str, i, str_close)
		if n == 0 {
			strings.write_byte(&b, str[i])
			i += 1
			continue
		}
		match := str[i:i + n]
		i += n
		switch match {
		case "Q":
			strings.write_string(&b, shared.js_number(math.ceil((get_month(date) + 1) / 3)))
		case "Do":
			strings.write_string(&b, strings.concatenate({"[", ordinal(get_date(date)), "]"}))
		case "GGGG":
			strings.write_string(&b, shared.js_number(get_full_year(week_thursday(date))))
		case "W":
			strings.write_string(&b, shared.js_number(iso_week(date)))
		case "WW":
			strings.write_string(&b, pad(iso_week(date), 2))
		case "k":
			h := get_hours(date)
			strings.write_string(&b, shared.js_number(h != 0 ? h : 24))
		case "kk":
			h := get_hours(date)
			strings.write_string(&b, pad(h != 0 ? h : 24, 2))
		case "X":
			strings.write_string(&b, shared.js_number(math.floor(date / 1000)))
		case "x":
			strings.write_string(&b, shared.js_number(date))
		case "gggg", "wo", "w", "ww", "z", "zzz":
			unsupported = true
			strings.write_string(&b, match)
		case:
			strings.write_string(&b, match)
		}
	}
	if unsupported {
		return nil
	}
	advanced := strings.to_string(b)
	hours := get_hours(date)
	out := strings.builder_make()
	advanced_close := last_close_of(advanced)
	for i := 0; i < len(advanced); {
		n := match_format(advanced, i, advanced_close)
		if n == 0 {
			strings.write_byte(&out, advanced[i])
			i += 1
			continue
		}
		match := advanced[i:i + n]
		i += n
		if match[0] == '[' {
			strings.write_string(&out, match[1:len(match) - 1])
			continue
		}
		switch match {
		case "YY":
			y := shared.js_number(get_full_year(date))
			strings.write_string(&out, y[max(0, len(y) - 2):])
		case "YYYY":
			strings.write_string(&out, pad(get_full_year(date), 4))
		case "M":
			strings.write_string(&out, shared.js_number(get_month(date) + 1))
		case "MM":
			strings.write_string(&out, pad(get_month(date) + 1, 2))
		case "MMM":
			strings.write_string(&out, MONTHS[int(get_month(date))][:3])
		case "MMMM":
			strings.write_string(&out, MONTHS[int(get_month(date))])
		case "D":
			strings.write_string(&out, shared.js_number(get_date(date)))
		case "DD":
			strings.write_string(&out, pad(get_date(date), 2))
		case "d":
			strings.write_string(&out, shared.js_number(get_day(date)))
		case "dd":
			strings.write_string(&out, WEEKDAYS[int(get_day(date))][:2])
		case "ddd":
			strings.write_string(&out, WEEKDAYS[int(get_day(date))][:3])
		case "dddd":
			strings.write_string(&out, WEEKDAYS[int(get_day(date))])
		case "H":
			strings.write_string(&out, shared.js_number(hours))
		case "HH":
			strings.write_string(&out, pad(hours, 2))
		case "h":
			h := math.mod(hours, 12)
			strings.write_string(&out, shared.js_number(h != 0 ? h : 12))
		case "hh":
			h := math.mod(hours, 12)
			strings.write_string(&out, pad(h != 0 ? h : 12, 2))
		case "a":
			strings.write_string(&out, hours < 12 ? "am" : "pm")
		case "A":
			strings.write_string(&out, hours < 12 ? "AM" : "PM")
		case "m":
			strings.write_string(&out, shared.js_number(get_minutes(date)))
		case "mm":
			strings.write_string(&out, pad(get_minutes(date), 2))
		case "s":
			strings.write_string(&out, shared.js_number(get_seconds(date)))
		case "ss":
			strings.write_string(&out, pad(get_seconds(date), 2))
		case "SSS":
			strings.write_string(&out, pad(get_milliseconds(date), 3))
		case "Z":
			strings.write_string(&out, zone_text(date))
		case:
			z, _ := strings.replace(zone_text(date), ":", "", 1)
			strings.write_string(&out, z)
		}
	}
	return strings.to_string(out)
}

iso_date :: proc(date: f64) -> string {
	year := get_full_year(date)
	month := get_month(date) + 1
	day := get_date(date)
	return strings.concatenate(
		{
			year >= 1000 && year <= 9999 ? shared.js_number(year) : pad(year, 4),
			month < 10 ? "-0" : "-",
			shared.js_number(month),
			day < 10 ? "-0" : "-",
			shared.js_number(day),
		},
	)
}

@(private = "file")
Fields :: struct {
	year:         Maybe(f64),
	month:        Maybe(f64),
	day:          Maybe(f64),
	day_given:    bool,
	hours:        Maybe(f64),
	minutes:      Maybe(f64),
	seconds:      Maybe(f64),
	milliseconds: Maybe(f64),
	week:         Maybe(f64),
	offset:       Maybe(f64),
	afternoon:    Maybe(bool),
}

// The text is in UTF-16 units, as the upstream slices and searches it.
@(private = "file")
Reader :: proc(fields: ^Fields, input: []u16) -> bool

// The upstream's matchers, unanchored: where the first match is, and its length.
@(private = "file")
Matcher :: proc(s: []u16) -> (at: int, n: int, ok: bool)

@(private = "file")
Read_Step :: struct {
	re:   Matcher,
	read: Reader,
}

// A literal (its length in UTF-16 units), or a reader.
@(private = "file")
Step :: union {
	int,
	Read_Step,
}

// const RE_TOKENS =
//   /(\[[^[]*\])|([-_:/.,()\s]+)|(A|a|Q|YYYY|YY?|ww?|MM?M?M?|Do|DD?|hh?|HH?|mm?|ss?|S{1,3}|z|ZZ?)/g;
@(private = "file")
match_token :: proc(s: string, at: int) -> int {
	if s[at] == '[' {
		last := -1
		for i := at + 1; i < len(s) && s[i] != '['; i += 1 {
			if s[i] == ']' {
				last = i
			}
		}
		if last >= 0 {
			return last + 1 - at
		}
	}
	i := at
	for i < len(s) {
		c := s[i]
		if c == '-' || c == '_' || c == ':' || c == '/' || c == '.' || c == ',' || c == '(' || c == ')' {
			i += 1
			continue
		}
		r, w := shared.decode_at(s, i)
		if !shared.is_space(r) {
			break
		}
		i += w
	}
	if i > at {
		return i - at
	}
	switch s[at] {
	case 'A', 'a', 'Q', 'z':
		return 1
	case 'Y':
		if strings.has_prefix(s[at:], "YYYY") {
			return 4
		}
		return run_of(s, at, 'Y', 2)
	case 'w':
		return run_of(s, at, 'w', 2)
	case 'M':
		return run_of(s, at, 'M', 4)
	case 'D':
		if strings.has_prefix(s[at:], "Do") {
			return 2
		}
		return run_of(s, at, 'D', 2)
	case 'h':
		return run_of(s, at, 'h', 2)
	case 'H':
		return run_of(s, at, 'H', 2)
	case 'm':
		return run_of(s, at, 'm', 2)
	case 's':
		return run_of(s, at, 's', 2)
	case 'S':
		return run_of(s, at, 'S', 3)
	case 'Z':
		return run_of(s, at, 'Z', 2)
	}
	return 0
}

@(private = "file")
digit :: proc(c: u16) -> bool {
	return c >= '0' && c <= '9'
}

// const MATCH_1 = /\d/; MATCH_2 = /\d\d/; MATCH_3 = /\d{3}/; MATCH_4 = /\d{4}/;
@(private = "file")
digits_n :: proc(s: []u16, n: int) -> (int, int, bool) {
	run := 0
	for i in 0 ..< len(s) {
		run = digit(s[i]) ? run + 1 : 0
		if run == n {
			return i + 1 - n, n, true
		}
	}
	return 0, 0, false
}

@(private = "file")
match_1 :: proc(s: []u16) -> (int, int, bool) {return digits_n(s, 1)}
@(private = "file")
match_2 :: proc(s: []u16) -> (int, int, bool) {return digits_n(s, 2)}
@(private = "file")
match_3 :: proc(s: []u16) -> (int, int, bool) {return digits_n(s, 3)}
@(private = "file")
match_4 :: proc(s: []u16) -> (int, int, bool) {return digits_n(s, 4)}

// const MATCH_1_TO_2 = /\d\d?/;
@(private = "file")
match_1_to_2 :: proc(s: []u16) -> (int, int, bool) {
	for i in 0 ..< len(s) {
		if digit(s[i]) {
			return i, i + 1 < len(s) && digit(s[i + 1]) ? 2 : 1, true
		}
	}
	return 0, 0, false
}

// const MATCH_SIGNED = /[+-]?\d+/;
@(private = "file")
match_signed :: proc(s: []u16) -> (int, int, bool) {
	for i in 0 ..< len(s) {
		start := i
		j := i
		if s[j] == '+' || s[j] == '-' {
			j += 1
		}
		if j < len(s) && digit(s[j]) {
			for j < len(s) && digit(s[j]) {
				j += 1
			}
			return start, j - start, true
		}
	}
	return 0, 0, false
}

// const MATCH_OFFSET = /[+-]\d\d:?(\d\d)?|Z/;
@(private = "file")
match_offset :: proc(s: []u16) -> (int, int, bool) {
	for i in 0 ..< len(s) {
		if (s[i] == '+' || s[i] == '-') && i + 2 < len(s) && digit(s[i + 1]) && digit(s[i + 2]) {
			j := i + 3
			if j < len(s) && s[j] == ':' {
				j += 1
			}
			if j + 1 < len(s) && digit(s[j]) && digit(s[j + 1]) {
				j += 2
			}
			return i, j - i, true
		}
		if s[i] == 'Z' {
			return i, 1, true
		}
	}
	return 0, 0, false
}

// const MATCH_WORD = /\d*[^-_:/,()\s\d]+/;
@(private = "file")
match_word :: proc(s: []u16) -> (int, int, bool) {
	word :: proc(c: u16) -> bool {
		switch c {
		case '-', '_', ':', '/', ',', '(', ')':
			return false
		}
		return !digit(c) && !shared.is_space(rune(c))
	}
	for i := 0; i < len(s); {
		j := i
		for j < len(s) && digit(s[j]) {
			j += 1
		}
		if j < len(s) && word(s[j]) {
			k := j
			for k < len(s) && word(s[k]) {
				k += 1
			}
			return i, k - i, true
		}
		// No match starts inside the digits either.
		i = j > i ? j : i + 1
	}
	return 0, 0, false
}

// `+input` of text that a matcher above took: ASCII.
@(private = "file")
number :: proc(input: []u16) -> f64 {
	b := make([]u8, len(input))
	for c, i in input {
		b[i] = u8(c)
	}
	return shared.js_string_to_number(string(b))
}

@(private = "file")
equals :: proc(input: []u16, text: string) -> bool {
	if len(input) != len(text) {
		return false
	}
	for c, i in input {
		if c != u16(text[i]) {
			return false
		}
	}
	return true
}

@(private = "file")
read_offset :: proc(f: ^Fields, input: []u16) -> bool {
	if equals(input, "Z") {
		f.offset = 0
		return true
	}
	// const parts = input.match(/([+-]|\d\d)/g)!;
	parts: [dynamic][]u16
	for i := 0; i < len(input); {
		if input[i] == '+' || input[i] == '-' {
			append(&parts, input[i:i + 1])
			i += 1
		} else if i + 1 < len(input) && digit(input[i]) && digit(input[i + 1]) {
			append(&parts, input[i:i + 2])
			i += 2
		} else {
			i += 1
		}
	}
	m2 := len(parts) > 2 ? number(parts[2]) : math.nan_f64()
	minutes := number(parts[1]) * 60 + (m2 != 0 && !math.is_nan(m2) ? m2 : 0)
	f.offset = minutes == 0 ? 0 : equals(parts[0], "+") ? -minutes : minutes
	return true
}

@(private = "file")
month_name :: proc(f: ^Fields, input: []u16, short: bool) -> bool {
	index := 0
	for m, i in MONTHS {
		if equals(input, short ? m[:3] : m) {
			index = i + 1
			break
		}
	}
	if index < 1 {
		return false
	}
	f.month = f64(index % 12 != 0 ? index % 12 : index)
	return true
}

@(private = "file")
read_do :: proc(f: ^Fields, input: []u16) -> bool {
	// const digits = input.match(/\d+/);
	start := -1
	end := 0
	for c, i in input {
		if digit(c) {
			if start < 0 {
				start = i
			}
			end = i + 1
		} else if start >= 0 {
			break
		}
	}
	if start < 0 {
		return false
	}
	// dayjs keeps the digits as a string here, so even "0" counts as a day having been given.
	f.day = number(input[start:end])
	f.day_given = true
	for i in 1 ..= 31 {
		if equals(input, ordinal(f64(i))) {
			f.day = f64(i)
		}
	}
	return true
}

// The READERS map: the step of a token, or false.
@(private = "file")
reader_of :: proc(token: string) -> (Read_Step, bool) {
	switch token {
	case "A":
		return {match_word, proc(f: ^Fields, input: []u16) -> bool {f.afternoon = equals(input, "PM");return true}}, true
	case "a":
		return {match_word, proc(f: ^Fields, input: []u16) -> bool {f.afternoon = equals(input, "pm");return true}}, true
	case "Q":
		return {match_1, proc(f: ^Fields, input: []u16) -> bool {f.month = (number(input) - 1) * 3 + 1;return true}}, true
	case "S":
		return {match_1, proc(f: ^Fields, input: []u16) -> bool {f.milliseconds = number(input) * 100;return true}}, true
	case "SS":
		return {match_2, proc(f: ^Fields, input: []u16) -> bool {f.milliseconds = number(input) * 10;return true}}, true
	case "SSS":
		return {match_3, proc(f: ^Fields, input: []u16) -> bool {f.milliseconds = number(input);return true}}, true
	case "s", "ss":
		return {match_1_to_2, proc(f: ^Fields, input: []u16) -> bool {f.seconds = number(input);return true}}, true
	case "m", "mm":
		return {match_1_to_2, proc(f: ^Fields, input: []u16) -> bool {f.minutes = number(input);return true}}, true
	case "H", "h", "HH", "hh":
		return {match_1_to_2, proc(f: ^Fields, input: []u16) -> bool {f.hours = number(input);return true}}, true
	case "D":
		return {match_1_to_2, proc(f: ^Fields, input: []u16) -> bool {f.day = number(input);return true}}, true
	case "DD":
		return {match_2, proc(f: ^Fields, input: []u16) -> bool {f.day = number(input);return true}}, true
	case "Do":
		return {match_word, read_do}, true
	case "w":
		return {match_1_to_2, proc(f: ^Fields, input: []u16) -> bool {f.week = number(input);return true}}, true
	case "ww":
		return {match_2, proc(f: ^Fields, input: []u16) -> bool {f.week = number(input);return true}}, true
	case "M":
		return {match_1_to_2, proc(f: ^Fields, input: []u16) -> bool {f.month = number(input);return true}}, true
	case "MM":
		return {match_2, proc(f: ^Fields, input: []u16) -> bool {f.month = number(input);return true}}, true
	case "MMM":
		return {match_word, proc(f: ^Fields, input: []u16) -> bool {return month_name(f, input, true)}}, true
	case "MMMM":
		return {match_word, proc(f: ^Fields, input: []u16) -> bool {return month_name(f, input, false)}}, true
	case "Y":
		return {match_signed, proc(f: ^Fields, input: []u16) -> bool {f.year = number(input);return true}}, true
	case "YY":
		return {match_2, proc(f: ^Fields, input: []u16) -> bool {
				n := number(input)
				f.year = n + (n > 68 ? 1900 : 2000)
				return true
			}}, true
	case "YYYY":
		return {match_4, proc(f: ^Fields, input: []u16) -> bool {f.year = number(input);return true}}, true
	case "Z", "ZZ":
		return {match_offset, read_offset}, true
	}
	return {}, false
}

// The upstream keeps the steps of the last format it compiled. The port compiles each time: what
// it would keep is in the arena of one render.
@(private = "file")
compile :: proc(template: string) -> ([]Step, bool) {
	// dayjs expands localized tokens through a locale table the English locale does not have, and fails.
	// /[Ll]/.test(template.replace(RE_LITERAL, ''))
	template_close := last_close_of(template)
	for i := 0; i < len(template); {
		if n := match_literal(template, i, template_close); n > 0 {
			i += n
			continue
		}
		if template[i] == 'L' || template[i] == 'l' {
			return nil, false
		}
		i += 1
	}
	steps: [dynamic]Step
	for i := 0; i < len(template); {
		n := match_token(template, i)
		if n == 0 {
			i += 1
			continue
		}
		token := template[i:i + n]
		i += n
		if step, ok := reader_of(token); ok {
			append(&steps, step)
		} else {
			// token.replace(/^\[|\]$/g, '')
			literal := strings.trim_prefix(token, "[")
			literal = strings.trim_suffix(literal, "]")
			append(&steps, shared.utf16_len(literal))
		}
	}
	if len(steps) == 0 {
		return nil, false
	}
	return steps[:], true
}

@(private = "file")
index_of :: proc(s: []u16, part: []u16) -> int {
	outer: for i in 0 ..= len(s) - len(part) {
		for c, k in part {
			if s[i + k] != c {
				continue outer
			}
		}
		return i
	}
	return -1
}

@(private = "file")
loose :: proc(input: string, template: string, now: f64) -> Maybe(f64) {
	if template == "x" || template == "X" {
		return time_clip((template == "X" ? 1000 : 1) * shared.js_string_to_number(input))
	}
	steps, compiled := compile(template)
	if !compiled {
		return nil
	}
	f: Fields
	rest := shared.utf16_units(input)
	start := 0
	for step in steps {
		switch s in step {
		case int:
			start += s
		case Read_Step:
			from := min(start, len(rest))
			at, n, found := s.re(rest[from:])
			if !found {
				return nil
			}
			match := rest[from + at:from + at + n]
			if !s.read(&f, match) {
				return nil
			}
			// dayjs drops the first occurrence of the matched text, wherever it is, and does not move `start`.
			k := index_of(rest, match)
			next := make([]u16, len(rest) - n)
			copy(next, rest[:k])
			copy(next[k:], rest[k + n:])
			rest = next
		}
	}
	if afternoon, ok := f.afternoon.?; ok {
		if hours, has := f.hours.?; has {
			if afternoon {
				if hours < 12 {
					f.hours = hours + 12
				}
			} else if hours == 12 {
				f.hours = 0
			}
		}
	}
	truthy :: proc(v: Maybe(f64)) -> bool {
		n, ok := v.?
		return ok && n != 0 && !math.is_nan(n)
	}
	or_zero :: proc(v: Maybe(f64)) -> f64 {
		return truthy(v) ? v.? : 0
	}
	day: f64
	if f.day_given || truthy(f.day) {
		day = f.day.? or_else math.nan_f64()
	} else if !truthy(f.year) && !truthy(f.month) {
		day = get_date(now)
	} else {
		day = 1
	}
	year := truthy(f.year) ? f.year.? : get_full_year(now)
	month: f64 = 0
	if !(truthy(f.year) && !truthy(f.month)) {
		m, has := f.month.?
		month = has && m > 0 ? m - 1 : get_month(now)
	}
	hours := or_zero(f.hours)
	minutes := or_zero(f.minutes)
	seconds := or_zero(f.seconds)
	ms := or_zero(f.milliseconds)
	if offset, ok := f.offset.?; ok {
		return date_utc(year, month, day, hours, minutes, seconds, ms + offset * 60000)
	}
	// Applying a week number needs a dayjs plugin Mermaid does not load.
	if truthy(f.week) {
		return nil
	}
	return date_local(year, month, day, hours, minutes, seconds, ms)
}

// Parses the way `dayjs(input, format, true)` does. `now` supplies the fields the format leaves out.
parse_strict :: proc(input: string, template: string, now: f64) -> Maybe(f64) {
	date, ok := loose(input, template, now).?
	if !ok || !is_valid(date) {
		return nil
	}
	formatted, has := format(date, template).?
	return has && formatted == input ? date : nil
}
