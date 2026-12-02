// Port of src/preprocess.ts.
package diagram_shared

import "core:strconv"
import "core:strings"

// A JavaScript object of options, as the front matter and the init directives give it.
Config :: ^Yaml_Object

Preprocessed :: struct {
	text:          string,
	title:         Maybe(string),
	config:        Config,
	// The text before its comment lines are removed, and the number of front matter lines before it.
	with_comments: string,
	line_offset:   int,
}

// The edits of each step, in UTF-16 units (see `Edit`). A nil pointer is the upstream's
// `undefined`: nothing is recorded.
Steps :: ^[dynamic][]Edit

// const RE_COMMENT = /^\s*%%(?!{)[^\n]+\n?/gm;
// const RE_DIRECTIVE = /%{2}{\s*(?:(\w+)\s*:|(\w+))\s*(?:(\w+)|((?:(?!}%{2}).|\r?\n)*))?\s*(?:}%{2})?/gi;
// const RE_HTML_TAG = /<(\w+)([^>]*)>/g;
// const RE_ATTR = /="([^"]*)"/g;
// Each has a matcher below.

@(private = "file")
is_unsafe_key :: proc(key: string) -> bool {
	return key == "__proto__" || key == "constructor" || key == "prototype"
}

// `text.replace(re, '')` for the byte ranges a matcher found, recording the edits.
@(private = "file")
remove_all :: proc(text: string, matches: [][2]int, steps: Steps) -> string {
	if steps != nil {
		append(steps, replacements(text, matches, 0))
	}
	if len(matches) == 0 {
		return text
	}
	b := strings.builder_make(0, len(text))
	last := 0
	for m in matches {
		strings.write_string(&b, text[last:m[0]])
		last = m[1]
	}
	strings.write_string(&b, text[last:])
	return strings.to_string(b)
}

// Whether a line starts at byte `at`: `^` with the `m` flag.
@(private = "file")
line_start :: proc(text: string, at: int) -> bool {
	return at == 0 || is_line_end(rune_before(text, at))
}

// The matches of RE_COMMENT.
@(private = "file")
comment_matches :: proc(text: string) -> [][2]int {
	out := make([dynamic][2]int)
	p := 0
	for p <= len(text) {
		if !line_start(text, p) {
			r := rune_at(text, p)
			if r == -1 {
				break
			}
			p += width_at(text, p)
			continue
		}
		// `\s*` may run over line breaks.
		q := p
		for q < len(text) {
			r := rune_at(text, q)
			if !is_space(r) {
				break
			}
			q += width_at(text, q)
		}
		if strings.has_prefix(text[q:], "%%") && q + 2 < len(text) && text[q + 2] != '{' && text[q + 2] != '\n' {
			e := q + 2
			nl := strings.index_byte(text[e:], '\n')
			e = nl == -1 ? len(text) : e + nl + 1
			append(&out, [2]int{p, e})
			p = e
			continue
		}
		// Every line start up to `q` reaches the same `q`, and fails the same way.
		if q == p {
			r := rune_at(text, p)
			if r == -1 {
				break
			}
			p += width_at(text, p)
		} else {
			p = q
		}
	}
	return out[:]
}

cleanup_comments :: proc(text: string, steps: Steps = nil) -> string {
	text := text
	if strings.contains(text, "%%") {
		text = remove_all(text, comment_matches(text), steps)
	}
	trimmed := js_trim_start(text)
	if steps != nil {
		edits := make([]Edit, 1)
		edits[0] = {0, utf16_len(text[:len(text) - len(trimmed)]), 0}
		append(steps, edits)
	}
	return trimmed
}

normalize_line_breaks :: proc(text: string) -> string {
	if !strings.contains_rune(text, '\r') {
		return text
	}
	// .replace(/\r\n?/g, '\n')
	b := strings.builder_make(0, len(text))
	for i := 0; i < len(text); i += 1 {
		if text[i] == '\r' {
			strings.write_byte(&b, '\n')
			if i + 1 < len(text) && text[i + 1] == '\n' {
				i += 1
			}
		} else {
			strings.write_byte(&b, text[i])
		}
	}
	return strings.to_string(b)
}

@(private = "file")
is_line_break :: proc(ch: rune) -> bool {
	return ch == '\n' || ch == '\r'
}

@(private = "file")
Front_Matter :: struct {
	indent: string,
	body:   string,
	length: int,
}

// `text.lastIndexOf(needle, from)`: the last match that starts at `from` or before.
@(private = "file")
last_index_from :: proc(text, needle: string, from: int) -> int {
	end := min(max(from, 0) + len(needle), len(text))
	return strings.last_index(text[:end], needle)
}

// Finds a `---` fenced YAML block at the start of the text the way Mermaid's front matter regex does.
@(private = "file")
match_front_matter :: proc(text: string) -> (Front_Matter, bool) {
	cursor := 0
	for cursor < len(text) {
		r := rune_at(text, cursor)
		if !is_space(r) || is_line_break(r) {
			break
		}
		cursor += width_at(text, cursor)
	}
	indent := text[:cursor]
	if !strings.has_prefix(text[cursor:], "---") {
		return {}, false
	}

	opening_ends := make([dynamic]int)
	for i := cursor + 3; i < len(text); {
		r := rune_at(text, i)
		if !is_space(r) {
			break
		}
		if is_line_break(r) {
			append(&opening_ends, i)
		}
		i += width_at(text, i)
	}
	if len(opening_ends) == 0 {
		return {}, false
	}

	fence := strings.concatenate({indent, "---"})
	closing_end :: proc(text, fence: string, i: int) -> int {
		if !is_line_break(rune_at(text, i)) || !strings.has_prefix(text[i + 1:], fence) {
			return -1
		}
		last := -1
		for j := i + 1 + len(fence); j < len(text); {
			r := rune_at(text, j)
			if !is_space(r) {
				break
			}
			if is_line_break(r) {
				last = j
			}
			j += width_at(text, j)
		}
		return last
	}

	needle := strings.concatenate({"\n", fence})
	last_fence := -1
	for i := strings.last_index(text, needle); i > opening_ends[0]; i = last_index_from(text, needle, i - 1) {
		if closing_end(text, fence, i) != -1 {
			last_fence = i
			break
		}
	}
	if last_fence == -1 {
		return {}, false
	}

	opening_end := opening_ends[0]
	for candidate in opening_ends {
		if candidate < last_fence {
			opening_end = candidate
		}
	}

	body_start := opening_end + 1
	first_at := body_start > 0 ? body_start - 1 : 0
	for i := index_from(text, needle, first_at); i != -1 && i <= last_fence; i = index_from(text, needle, i + 1) {
		if i < body_start {
			continue
		}
		end := closing_end(text, fence, i)
		if end != -1 {
			return {indent, text[body_start:i], end + 1}, true
		}
	}
	return {}, false
}

is_record :: yaml_record

// The most calls of `merge` that are open at one time. The upstream's `merge` recurses until
// the stack runs out, which throws a `RangeError` at a depth that depends on the engine and on
// the thread (about 5,500 in Node, about 24,500 in JavaScriptCore). The port keeps the open
// calls on a stack of its own, which cannot run out, and stops at this depth as the upstream
// stops at the end of its stack.
MERGE_DEPTH :: 5000

// The upstream recurses:
//
//   for (const key of Object.keys(source)) {
//     if (UNSAFE_KEYS.has(key)) continue;
//     const value = source[key];
//     const current = target[key];
//     if (isRecord(value) && isRecord(current)) merge(current, value);
//     else if (isRecord(value)) target[key] = merge({}, value);
//     else target[key] = value;
//   }
//   return target;
//
// The port keeps each open call in a frame. `ok` is false where the upstream throws: the
// calls that are open then stop where they are, so a record that `merge({}, value)` was making
// is not set, and what was set before stays set, as when the throw unwinds them.
@(private = "file")
merge :: proc(target: Config, source: Config) -> (ok: bool) {
	Frame :: struct {
		target:  Config,
		entries: []Yaml_Entry,
		next:    int,
		// Where the target goes when its call returns: `parent[key] = merge({}, value)`.
		parent:  Config,
		key:     string,
	}
	stack := make([dynamic]Frame)
	append(&stack, Frame{target = target, entries = yaml_entries(source)})
	for len(stack) > 0 {
		top := &stack[len(stack) - 1]
		if top.next == len(top.entries) {
			done := pop(&stack)
			if done.parent != nil {
				yaml_set(done.parent, done.key, done.target)
			}
			continue
		}
		entry := top.entries[top.next]
		top.next += 1
		if is_unsafe_key(entry.key) {
			continue
		}
		value := entry.value
		current, _ := yaml_get(top.target, entry.key)
		value_record, value_is_record := is_record(value)
		current_record, current_is_record := is_record(current)
		if value_is_record && len(stack) == MERGE_DEPTH {
			return false
		}
		if value_is_record && current_is_record {
			append(&stack, Frame{target = current_record, entries = yaml_entries(value_record)})
		} else if value_is_record {
			append(&stack, Frame{target = yaml_object_make(), entries = yaml_entries(value_record), parent = top.target, key = entry.key})
		} else {
			yaml_set(top.target, entry.key, value)
		}
	}
	return true
}

// The error that the upstream's `guarded` makes of a `RangeError`.
nested_too_deeply :: proc() -> ^Error {
	return new_error("Diagram is nested too deeply.", .Limit)
}

@(private = "file")
Directive :: struct {
	start, end: int,
	type:       string, // `match[1] ?? match[2]`
	body:       Maybe(string), // `match[4]`
}

// RE_DIRECTIVE at byte `at`. Every part after the type is optional, so the greedy choice of
// each part is the match.
@(private = "file")
match_directive :: proc(text: string, at: int) -> (d: Directive, ok: bool) {
	if !strings.has_prefix(text[at:], "%%{") {
		return
	}
	i := skip_spaces(text, at + 3)
	j := i
	for j < len(text) && is_word(rune(text[j])) {
		j += 1
	}
	if j == i {
		return
	}
	d.start = at
	d.type = text[i:j]
	// (\w+)\s*: or else (\w+)
	k := skip_spaces(text, j)
	i = k < len(text) && text[k] == ':' ? k + 1 : j
	i = skip_spaces(text, i)
	if i < len(text) && is_word(rune(text[i])) {
		// (\w+)
		for i < len(text) && is_word(rune(text[i])) {
			i += 1
		}
	} else {
		// ((?:(?!}%{2}).|\r?\n)*)
		start := i
		for i < len(text) {
			if strings.has_prefix(text[i:], "}%%") {
				break
			}
			r := rune_at(text, i)
			if r == '\n' {
				i += 1
			} else if r == '\r' {
				if i + 1 < len(text) && text[i + 1] == '\n' {
					i += 2
				} else {
					break
				}
			} else if is_line_end(r) {
				break
			} else {
				i += width_at(text, i)
			}
		}
		d.body = text[start:i]
	}
	i = skip_spaces(text, i)
	if strings.has_prefix(text[i:], "}%%") {
		i += 3
	}
	d.end = i
	return d, true
}

@(private = "file")
directive_matches :: proc(text: string) -> []Directive {
	out := make([dynamic]Directive)
	from := 0
	for {
		at := index_from(text, "%%{", from)
		if at == -1 {
			break
		}
		if d, ok := match_directive(text, at); ok {
			append(&out, d)
			from = d.end
		} else {
			from = at + 1
		}
	}
	return out[:]
}

@(private = "file")
directives :: proc(text: string, config: Config, steps: Steps) -> string {
	if !strings.contains(text, "%%{") {
		return text
	}
	normalized, _ := strings.replace_all(js_trim(text), "'", "\"")
	for d in directive_matches(normalized) {
		if d.type == "wrap" {
			yaml_set(config, "wrap", true)
		} else if body, has := d.body.?; (d.type == "init" || d.type == "initialize") && has && body != "" {
			// Mermaid ignores an init directive whose body is not valid JSON.
			if args, ok := json_parse(js_trim(body)); ok {
				// A throw in `merge` (the stack ran out) is caught here too: the rest of the
				// directive is ignored.
				if record, is := is_record(args); is {
					_ = merge(config, record)
				}
			}
		}
	}
	found := directive_matches(text)
	ranges := make([][2]int, len(found))
	for d, i in found {
		ranges[i] = {d.start, d.end}
	}
	return remove_all(text, ranges, steps)
}

// /<(\w+)([^>]*)>/g, replaced by '<' + tag + attrs.replace(RE_ATTR, "='$1'") + '>'. The
// text ends with '>', so each `<` and word has one.
@(private = "file")
quote_attributes :: proc(text: string) -> string {
	b := strings.builder_make(0, len(text))
	last := 0
	i := 0
	for i < len(text) {
		if text[i] != '<' || i + 1 >= len(text) || !is_word(rune(text[i + 1])) {
			i += 1
			continue
		}
		j := i + 1
		for j < len(text) && is_word(rune(text[j])) {
			j += 1
		}
		close := strings.index_byte(text[j:], '>')
		if close == -1 {
			i += 1
			continue
		}
		close += j
		strings.write_string(&b, text[last:j])
		// /="([^"]*)"/g, replaced by ='$1'
		attrs := text[j:close]
		at := 0
		for at < len(attrs) {
			k := index_from(attrs, "=\"", at)
			if k == -1 {
				break
			}
			end := strings.index_byte(attrs[k + 2:], '"')
			if end == -1 {
				break
			}
			end += k + 2
			strings.write_string(&b, attrs[at:k])
			strings.write_string(&b, "='")
			strings.write_string(&b, attrs[k + 2:end])
			strings.write_byte(&b, '\'')
			at = end + 1
		}
		strings.write_string(&b, attrs[at:])
		strings.write_byte(&b, '>')
		last = close + 1
		i = close + 1
	}
	if last == 0 {
		return text
	}
	strings.write_string(&b, text[last:])
	return strings.to_string(b)
}

// `steps` maps normalized source to `withComments`.
preprocess :: proc(source: string, steps: Steps = nil) -> (result: Preprocessed, err: ^Error) {
	text := normalize_line_breaks(source)
	// A tag needs a closing bracket, so nothing after the last one can match.
	last_close := strings.contains_rune(text, '<') ? strings.last_index_byte(text, '>') : -1
	if last_close > 0 {
		text = strings.concatenate({quote_attributes(text[:last_close + 1]), text[last_close + 1:]})
	}

	config := yaml_object_make()
	title: Maybe(string)
	line_offset := 0

	front: Front_Matter
	has_front := false
	if strings.contains(text, "---") {
		front, has_front = match_front_matter(text)
	}
	if has_front {
		body := front.body
		if front.indent != "" {
			lines := strings.split(front.body, "\n")
			for &line in lines {
				if strings.has_prefix(line, front.indent) {
					line = line[len(front.indent):]
				}
			}
			body = strings.join(lines, "\n")
		}
		parsed, yaml_err := parse_yaml(body)
		if yaml_err != nil {
			return {}, new_error(strings.concatenate({"Front matter is not valid YAML. ", yaml_err.message}), .Syntax)
		}
		if record, ok := is_record(parsed); ok {
			if value, has := yaml_get(record, "title"); has && yaml_truthy(value) {
				title = yaml_to_string(value) or_return
			}
			if value, has := yaml_get(record, "config"); has {
				if c, is := is_record(value); is && !merge(config, c) {
					// The front matter nests at most `MAX_DEPTH` levels, so this is not reached.
					return {}, nested_too_deeply()
				}
			}
			if value, has := yaml_get(record, "displayMode"); has && yaml_truthy(value) {
				existing, _ := yaml_get(config, "gantt")
				gantt, is := is_record(existing)
				if !is {
					gantt = yaml_object_make()
					yaml_set(config, "gantt", gantt)
				}
				yaml_set(gantt, "displayMode", yaml_to_string(value) or_return)
			}
		}
		for i := strings.index_byte(text, '\n'); i != -1 && i < front.length; i = index_from(text, "\n", i + 1) {
			line_offset += 1
		}
		if steps != nil {
			edits := make([]Edit, 1)
			edits[0] = {0, utf16_len(text[:front.length]), 0}
			append(steps, edits)
		}
		text = text[front.length:]
	}

	text = directives(text, config, steps)
	return {text = cleanup_comments(text), title = title, config = config, with_comments = text, line_offset = line_offset}, nil
}

// const RE_ENTITY = /#\w+;/g;
// const RE_INT = /^\+?\d+$/;
// const RE_LINE_BREAK = new RegExp('[\\n\\r' + String.fromCharCode(0x2028, 0x2029) + ']', 'g');

// The UTF-16 index of byte offsets that only grow: a running count.
@(private = "file")
Unit_Counter :: struct {
	text:   string,
	byte_i: int,
	unit_i: int,
}

@(private = "file")
unit_of :: proc(c: ^Unit_Counter, at: int) -> int {
	if at < c.byte_i {
		c.byte_i, c.unit_i = 0, 0
	}
	c.unit_i += utf16_len(c.text[c.byte_i:at])
	c.byte_i = at
	return c.unit_i
}

// Does what Mermaid's `text.replace(/keyword.*:\S*#.*;/g, drop the last character)` does:
// on a line where the keyword is followed by a colon, a color-like `#`, and later a semicolon,
// the last semicolon goes. Mermaid's regex backtracks without bound; this is one pass.
@(private = "file")
drop_color_semicolons :: proc(text: string, keyword: string, steps: Steps) -> string {
	// `recording(steps)`: the step is added even when nothing is dropped.
	edits := make([dynamic]Edit)
	defer if steps != nil {
		append(steps, edits[:])
	}
	counter := Unit_Counter {
		text = text,
	}
	from := strings.index(text, keyword)
	if from == -1 {
		return text
	}
	b := strings.builder_make(0, len(text))
	last := 0
	for from != -1 {
		line_end := len(text)
		break_width := 0
		for j := from; j < len(text); {
			r := rune_at(text, j)
			if is_line_end(r) {
				line_end = j
				break_width = width_at(text, j)
				break
			}
			j += width_at(text, j)
		}
		after_colon := false
		hash := -1
		for j := from + len(keyword); j < line_end; {
			c := rune_at(text, j)
			if c == ':' {
				after_colon = true
			} else if c == '#' {
				if after_colon {
					hash = j
					break
				}
			} else if is_space(c) {
				after_colon = false
			}
			j += width_at(text, j)
		}
		if hash != -1 {
			// The last ';' of the line, after the '#': a search of that part only.
			semi := strings.last_index_byte(text[hash + 1:line_end], ';')
			if semi != -1 {
				semi += hash + 1
				if steps != nil {
					u := unit_of(&counter, semi)
					append(&edits, Edit{u, u + 1, 0})
				}
				strings.write_string(&b, text[last:semi])
				last = semi + 1
			}
		}
		from = line_end >= len(text) ? -1 : index_from(text, keyword, line_end + break_width)
	}
	if last == 0 {
		return text
	}
	strings.write_string(&b, text[last:])
	return strings.to_string(b)
}

// Mermaid hides `#name;` entity codes behind placeholder characters so `#` and `;` survive parsing.
encode_entities :: proc(text: string, steps: Steps = nil) -> string {
	if strings.index_byte(text, '#') == -1 {
		return text
	}
	text := text
	text = drop_color_semicolons(drop_color_semicolons(text, "style", steps), "classDef", steps)
	edits := make([dynamic]Edit)
	defer if steps != nil {
		append(steps, edits[:])
	}
	counter := Unit_Counter {
		text = text,
	}
	b := strings.builder_make(0, len(text) + 16)
	last := 0
	i := 0
	for i < len(text) {
		if text[i] != '#' {
			i += 1
			continue
		}
		j := i + 1
		numeric := true
		for j < len(text) && is_word(rune(text[j])) {
			if !is_digit(rune(text[j])) {
				numeric = false
			}
			j += 1
		}
		if j == i + 1 || j >= len(text) || text[j] != ';' {
			i += 1
			continue
		}
		inner := text[i + 1:j]
		strings.write_string(&b, text[last:i])
		strings.write_string(&b, numeric ? "ﬂ°°" : "ﬂ°")
		strings.write_string(&b, inner)
		strings.write_string(&b, "¶ß")
		if steps != nil {
			at := unit_of(&counter, i)
			append(&edits, Edit{at, at + j + 1 - i, len(inner) + (numeric ? 5 : 4)})
		}
		last = j + 1
		i = j + 1
	}
	if last == 0 {
		return text
	}
	strings.write_string(&b, text[last:])
	return strings.to_string(b)
}

// `JSON.parse`, for the body of an init directive (and the menus of a sequence diagram's
// participants). False where it throws. An object keeps its keys as JavaScript does (a
// repeated key keeps its first place and its last value). The nesting is kept on a stack of
// its own, not in recursion, as JavaScript does: a deep body cannot run out of stack.
json_parse :: proc(text: string) -> (Yaml_Value, bool) {
	Frame :: struct {
		object: ^Yaml_Object,
		array:  [dynamic]Yaml_Value,
		key:    string,
	}
	skip_ws :: proc(text: string, i: int) -> int {
		i := i
		for i < len(text) && (text[i] == ' ' || text[i] == '\t' || text[i] == '\n' || text[i] == '\r') {
			i += 1
		}
		return i
	}
	read_key :: proc(text: string, i: int) -> (key: string, end: int, ok: bool) {
		if i >= len(text) || text[i] != '"' {
			return
		}
		key, end = json_string(text, i) or_return
		end = skip_ws(text, end)
		if end >= len(text) || text[end] != ':' {
			return "", 0, false
		}
		return key, end + 1, true
	}
	stack := make([dynamic]Frame)
	i := 0
	for {
		i = skip_ws(text, i)
		if i >= len(text) {
			return nil, false
		}
		value: Yaml_Value
		switch text[i] {
		case '{':
			i = skip_ws(text, i + 1)
			if i < len(text) && text[i] == '}' {
				value = yaml_object_make()
				i += 1
			} else {
				key, end, ok := read_key(text, i)
				if !ok {
					return nil, false
				}
				append(&stack, Frame{object = yaml_object_make(), key = key})
				i = end
				continue
			}
		case '[':
			i = skip_ws(text, i + 1)
			if i < len(text) && text[i] == ']' {
				value = Yaml_Array{}
				i += 1
			} else {
				append(&stack, Frame{array = make([dynamic]Yaml_Value)})
				continue
			}
		case '"':
			s, end, ok := json_string(text, i)
			if !ok {
				return nil, false
			}
			value = s
			i = end
		case 't':
			if !strings.has_prefix(text[i:], "true") {
				return nil, false
			}
			value = true
			i += 4
		case 'f':
			if !strings.has_prefix(text[i:], "false") {
				return nil, false
			}
			value = false
			i += 5
		case 'n':
			if !strings.has_prefix(text[i:], "null") {
				return nil, false
			}
			value = Yaml_Null{}
			i += 4
		case '-', '0' ..= '9':
			n, end, ok := json_number(text, i)
			if !ok {
				return nil, false
			}
			value = n
			i = end
		case:
			return nil, false
		}
		// The value is complete: put it in its container, and close what it ends.
		attach: for {
			if len(stack) == 0 {
				return value, skip_ws(text, i) == len(text)
			}
			top := &stack[len(stack) - 1]
			if top.object != nil {
				yaml_set(top.object, top.key, value)
			} else {
				append(&top.array, value)
			}
			i = skip_ws(text, i)
			if i >= len(text) {
				return nil, false
			}
			switch {
			case text[i] == ',':
				i += 1
				if top.object != nil {
					key, end, ok := read_key(text, skip_ws(text, i))
					if !ok {
						return nil, false
					}
					top.key = key
					i = end
				}
				break attach
			case top.object != nil && text[i] == '}':
				value = top.object
			case top.object == nil && text[i] == ']':
				value = Yaml_Array(top.array[:])
			case:
				return nil, false
			}
			i += 1
			pop(&stack)
		}
	}
}

// A JSON string at `text[at] == '"'`, and the index after it.
@(private = "file")
json_string :: proc(text: string, at: int) -> (value: string, end: int, ok: bool) {
	i := at + 1
	plain := true
	for j := i; j < len(text); j += 1 {
		c := text[j]
		if c == '"' {
			break
		}
		if c == '\\' || c < 0x20 {
			plain = false
			break
		}
	}
	if plain {
		close := strings.index_byte(text[i:], '"')
		if close == -1 {
			return
		}
		return text[i:i + close], i + close + 1, true
	}
	// Escapes can make the two halves of a pair: build the UTF-16 units.
	units := make([dynamic]u16)
	for i < len(text) {
		r := rune_at(text, i)
		switch {
		case r == '"':
			return utf16_text(units[:]), i + 1, true
		case r < 0x20:
			return
		case r == '\\':
			if i + 1 >= len(text) {
				return
			}
			e := text[i + 1]
			i += 2
			switch e {
			case '"', '\\', '/':
				append(&units, u16(e))
			case 'b':
				append(&units, 0x08)
			case 'f':
				append(&units, 0x0c)
			case 'n':
				append(&units, '\n')
			case 'r':
				append(&units, '\r')
			case 't':
				append(&units, '\t')
			case 'u':
				if i + 4 > len(text) {
					return
				}
				v: u16
				for k in 0 ..< 4 {
					c := text[i + k]
					if !is_hex(rune(c)) {
						return
					}
					v = v * 16 + u16(c <= '9' ? c - '0' : (c | 0x20) - 'a' + 10)
				}
				append(&units, v)
				i += 4
			case:
				return
			}
			continue
		case r > 0xffff:
			v := u32(r) - 0x10000
			append(&units, u16(0xd800 + (v >> 10)), u16(0xdc00 + (v & 0x3ff)))
		case:
			append(&units, u16(r))
		}
		i += width_at(text, i)
	}
	return
}

// /-?(0|[1-9]\d*)(\.\d+)?([eE][+-]?\d+)?/ at `at`.
@(private = "file")
json_number :: proc(text: string, at: int) -> (value: f64, end: int, ok: bool) {
	i := at
	if text[i] == '-' {
		i += 1
	}
	if i >= len(text) || !is_digit(rune(text[i])) {
		return
	}
	if text[i] == '0' {
		i += 1
	} else {
		for i < len(text) && is_digit(rune(text[i])) {
			i += 1
		}
	}
	if i < len(text) && text[i] == '.' {
		i += 1
		start := i
		for i < len(text) && is_digit(rune(text[i])) {
			i += 1
		}
		if i == start {
			return
		}
	}
	if i < len(text) && (text[i] == 'e' || text[i] == 'E') {
		i += 1
		if i < len(text) && (text[i] == '+' || text[i] == '-') {
			i += 1
		}
		start := i
		for i < len(text) && is_digit(rune(text[i])) {
			i += 1
		}
		if i == start {
			return
		}
	}
	value, _ = strconv.parse_f64(text[at:i])
	return value, i, true
}
