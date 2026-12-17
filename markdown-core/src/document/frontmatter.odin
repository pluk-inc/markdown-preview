package document

import "core:strings"

// The entries of front matter, for the panel that the page shows in its
// place: each "key: value" line of YAML ("---") or "key = value" line of
// TOML ("+++"). The rules are the ones of the app's parser for the web
// page (`MarkdownFrontmatter`), which reads no more of the two formats:
// a value is shown as it is written (with no quotes around it), a line
// that starts with a space goes on with the value before it, and a
// sequence ("- item" lines, or "[a, b]") is the items of its key.

// One entry. `items` is the items of a sequence, and `value` is then the
// items with ", " between them; nil for a value that is no sequence.
// `blank`: a sequence of TOML with no item, which the web page shows as
// nothing (a value that is empty shows as a dash).
Front_Entry :: struct {
	key, value: string,
	items:      []string,
	blank:      bool,
	// How the value is written, and where: for a reader who changes it
	// (`front_value_edit`).
	form:       Front_Form,
	at:         [2]int, // in the source; see `Front_Form`
	// All of the lines of the entry in the source, with their line
	// breaks: the line of its key and the lines that go on below it.
	lines:      [2]int,
}

// How a value of front matter is written in the source, and what
// `Front_Entry.at` is the range of.
Front_Form :: enum u8 {
	// A value on the line of its key: the value as it is written, with
	// its quotes and with no comment after it. An empty range after the
	// key for no value.
	Plain,
	// A sequence in brackets on the line of its key: all of it.
	Flow,
	// A sequence of "- item" lines below its key: from the end of the
	// line of the key to the end of the last item line.
	Block,
	// A folded text (">", ">-", ">+") in lines below its key, with no
	// empty line in it: from the end of the mark on the line of the key
	// to the end of the last line of the text.
	Folded,
	// Another value of more than one line, or one that the parser reads
	// in two ways: a reader does not change it in the panel.
	Fixed,
}

// The entries of the front matter at the start of a source that hides
// `hidden` bytes (`hidden_start`). None for a source with no front
// matter. All of the memory is of `allocator`: an arena, or a caller that
// frees all of it at one time.
front_matter :: proc(source: []u8, hidden: int, allocator := context.allocator) -> []Front_Entry {
	context.allocator = allocator
	open := opening_line(source)
	if open == "" || hidden <= bom_size(source) {
		return nil
	}
	toml := open == "+++"
	entries := make([dynamic]Front_Entry)
	items := make([dynamic][dynamic]string)
	// The value of the last entry while lines go on in it, and which
	// entry that is: each line is added to these bytes, so a value of
	// many lines is copied a fixed number of times, not one time for each
	// line.
	joined: [dynamic]u8
	joined_for := -1
	// The entry with an empty line or a comment line after it: a folded
	// text that goes on after such a line is not one that the panel
	// writes again.
	gap_for := -1
	// Where a piece of a line of the source is, and where a line ends
	// with no blank characters.
	place :: proc(source: []u8, piece: string) -> [2]int {
		start := int(uintptr(raw_data(piece)) - uintptr(raw_data(source)))
		return {start, start + len(piece)}
	}
	// An empty value: the range is the end of what is before it.
	after :: proc(source: []u8, before: string) -> [2]int {
		end := place(source, before)[1]
		return {end, end}
	}
	_, at := line_at(source, bom_size(source))
	for at < min(hidden, len(source)) {
		end, next := line_at(source, at)
		line := string(source[at:end])
		lines := [2]int{at, next}
		at = next
		if closes(open, transmute([]u8)line) {
			break
		}
		trimmed := trim_blank(line)
		if trimmed == "" || trimmed[0] == '#' {
			gap_for = len(entries) - 1
			// A line with "#" below a folded text is a line of that text
			// for YAML and a comment for this reader: the panel does
			// not know which lines the text has.
			if trimmed != "" && !toml && (line[0] == ' ' || line[0] == '\t') && gap_for >= 0 && entries[gap_for].form == .Folded {
				entries[gap_for].form = .Fixed
			}
			continue
		}
		if toml {
			if trimmed[0] == '[' {
				continue
			}
			equals := strings.index_byte(line, '=')
			if equals < 0 {
				continue
			}
			key := trim_blank(line[:equals])
			value := without_comment(trim_blank(line[equals + 1:]), true)
			if key == "" {
				continue
			}
			sequence, is_sequence := flow_items(value)
			// A text of some lines (three quotes that do not close on
			// the line) has its other lines below: the panel does not
			// change it.
			some_lines := len(value) >= 3 && (value[:3] == `"""` || value[:3] == "'''") && !(len(value) >= 6 && strings.has_suffix(value, value[:3]))
			// And no value whose range or whose form the panel does not
			// know: a key in quotes (the mark of the value can be in
			// it), an array or a table that does not end on the line,
			// and an array with an item that is no text in quotes (the
			// panel writes each item as a text).
			fixed := some_lines || quoted(trimmed) || (is_sequence ? !all_quoted(value) || has_empty_item(value) : opens_group(value))
			append(
				&entries,
				Front_Entry {
					key = key,
					value = is_sequence ? "" : unquote(value),
					blank = is_sequence && len(sequence) == 0,
					form = fixed ? .Fixed : is_sequence ? .Flow : .Plain,
					at = value == "" ? after(source, line[:equals + 1]) : place(source, value),
					lines = lines,
				},
			)
			append(&items, sequence)
			continue
		}
		// The items of a sequence are of the key before them, at its
		// indent or deeper: before the rule for a line that goes on.
		if (trimmed == "-" || strings.has_prefix(trimmed, "- ")) && len(entries) > 0 {
			written := trim_blank(trimmed[1:])
			if item := unquote(written); item != "" {
				append(&items[len(items) - 1], item)
			}
			// An item with a key ("- name: Jane"), and one that is a
			// sequence or a table itself ("- - a", "- [a]"), is no
			// text: the panel would write it as one.
			// And an item with no text, which the panel does not show
			// and would not write again.
			mapping := unquote(written) == "" || !quoted(written) && (strings.has_suffix(written, ":") || strings.contains(written, ": ") || written == "-" || strings.has_prefix(written, "- ") || opens_group(written))
			// The items of a key with no value on its line are its
			// value. Items after a value are read, and not changed.
			last := &entries[len(entries) - 1]
			last.lines[1] = lines[1]
			switch {
			case mapping:
				last.form = .Fixed
			case gap_for == len(entries) - 1:
				// A comment or an empty line is in the sequence: the
				// panel writes only item lines, and would drop it.
				last.form = .Fixed
			case last.form == .Block || (last.form == .Plain && last.at[0] == last.at[1]):
				last.form = .Block
				last.at[1] = place(source, trimmed)[1]
			case:
				last.form = .Fixed
			}
			continue
		}
		if (line[0] == ' ' || line[0] == '\t') && len(entries) > 0 {
			last := &entries[len(entries) - 1]
			last.lines[1] = lines[1]
			if last.form == .Folded && gap_for != len(entries) - 1 {
				last.at[1] = place(source, trimmed)[1]
			} else {
				last.form = .Fixed
			}
			if joined_for != len(entries) - 1 {
				joined_for = len(entries) - 1
				joined = make([dynamic]u8)
				append(&joined, last.value)
			}
			if len(joined) > 0 {
				append(&joined, ' ')
			}
			append(&joined, trimmed)
			last.value = string(joined[:])
			continue
		}
		colon := strings.index_byte(line, ':')
		if colon < 0 {
			continue
		}
		key := trim_blank(line[:colon])
		value := trim_blank(line[colon + 1:])
		if key == "" {
			continue
		}
		if quoted(value) {
			// The comment after a text in quotes is no part of it.
			value = without_comment(value, false)
		}
		if sequence, is_sequence := flow_items(value); is_sequence {
			append(&entries, Front_Entry{key = key, form = quoted(trimmed) || has_empty_item(value) ? .Fixed : .Flow, at = place(source, value), lines = lines})
			append(&items, sequence)
			continue
		}
		form := Front_Form.Plain
		spot := value == "" ? after(source, line[:colon + 1]) : place(source, value)
		switch value {
		case ">", ">-", ">+":
			// The value is the lines after it, which go on with it.
			spot = after(source, value)
			value = ""
			form = .Folded
		case "|", "|-", "|+":
			// The same, with line breaks that the panel does not show.
			value = ""
			form = .Fixed
		case:
			if value != "" && value[0] != '"' && value[0] != '\'' {
				if comment := strings.index(value, " #"); comment >= 0 {
					value = trim_blank(value[:comment])
					spot = place(source, value)
				}
			}
		}
		if quoted(trimmed) || opens_group(value) {
			// As for TOML: the range of the value is not known.
			form = .Fixed
		}
		append(
			&entries,
			Front_Entry{key = key, value = unquote(value), form = form, at = spot, lines = lines},
		)
		append(&items, nil)
	}
	for &entry, i in entries {
		if len(items[i]) > 0 {
			entry.items = items[i][:]
			entry.value = strings.join(entry.items, ", ")
			// The panel takes the items of a sequence back with commas
			// between them: an item with a comma in it would come back
			// as two.
			for item in entry.items {
				if strings.index_byte(item, ',') >= 0 {
					entry.form = .Fixed
				}
			}
		}
	}
	return entries[:]
}

// The items of "[a, b]". False for a value that is no such sequence; one
// with a sequence or a mapping in it stays a value as it is written.
@(private)
flow_items :: proc(value: string) -> (items: [dynamic]string, ok: bool) {
	if !strings.has_prefix(value, "[") || !strings.has_suffix(value, "]") || len(value) < 2 {
		return nil, false
	}
	inner := value[1:len(value) - 1]
	if strings.contains_any(inner, "[{") {
		return nil, false
	}
	items = make([dynamic]string)
	take :: proc(items: ^[dynamic]string, piece: string) {
		if item := unquote(trim_blank(piece)); item != "" {
			append(items, item)
		}
	}
	start := 0
	quote: u8
	for i := 0; i < len(inner); i += 1 {
		ch := inner[i]
		switch {
		case quote == '"' && ch == '\\':
			// An escape, which can be of a quote.
			i += 1
		case quote != 0:
			if ch == quote {
				quote = 0
			}
		case ch == '"' || ch == '\'':
			quote = ch
		case ch == ',':
			take(&items, inner[start:i])
			start = i + 1
		}
	}
	take(&items, inner[start:])
	return items, true
}

// A value with no comment after it: a "#" that is in no quotes, and for
// YAML after a space.
@(private)
without_comment :: proc(value: string, toml: bool) -> string {
	quote: u8
	for i := 0; i < len(value); i += 1 {
		ch := value[i]
		switch {
		case quote == '"' && ch == '\\':
			i += 1
		case quote != 0:
			if ch == quote {
				quote = 0
			}
		case ch == '"' || ch == '\'':
			quote = ch
		case ch == '#' && (toml || (i > 0 && value[i - 1] == ' ')):
			return trim_blank(value[:i])
		}
	}
	return value
}

// A line that starts with a quote: its key is in quotes.
@(private)
quoted :: proc(line: string) -> bool {
	return line != "" && (line[0] == '"' || line[0] == '\'')
}

// A value that starts a sequence or a table and is no sequence of one
// line (`flow_items`): it goes on in other lines, or has one in it.
@(private)
opens_group :: proc(value: string) -> bool {
	return value != "" && (value[0] == '[' || value[0] == '{')
}

// True for a sequence in brackets with an item that is an empty text
// in quotes: the panel does not show it, and would not write it again.
@(private)
has_empty_item :: proc(value: string) -> bool {
	quote: u8
	for i := 0; i < len(value); i += 1 {
		ch := value[i]
		switch {
		case quote == '"' && ch == '\\':
			i += 1
		case quote != 0:
			if ch == quote {
				quote = 0
			}
		case ch == '"' || ch == '\'':
			// The quote that opens a text, and the one that ends it
			// right after.
			if i + 1 < len(value) && value[i + 1] == ch {
				return true
			}
			quote = ch
		}
	}
	return false
}

// True when each item of a sequence in brackets is a text in quotes.
@(private)
all_quoted :: proc(value: string) -> bool {
	quote: u8
	for i := 1; i < len(value) - 1; i += 1 {
		ch := value[i]
		switch {
		case quote == '"' && ch == '\\':
			// An escape, which can be of a quote.
			i += 1
		case quote != 0:
			if ch == quote {
				quote = 0
			}
		case ch == '"' || ch == '\'':
			quote = ch
		case ch != ',' && ch != ' ' && ch != '\t':
			return false
		}
	}
	return true
}

// A text with no blank characters at its two ends: the space, the tab,
// and the other spaces of Unicode (a no-break space before a colon, a
// wide space of Chinese and Japanese text), as the app's parser takes
// them off.
@(private)
trim_blank :: proc(s: string) -> string {
	blank :: proc(r: rune) -> bool {
		switch r {
		case ' ', '\t', 0x00A0, 0x1680, 0x2000 ..= 0x200A, 0x202F, 0x205F, 0x3000:
			return true
		}
		return false
	}
	return strings.trim_right_proc(strings.trim_left_proc(s, blank), blank)
}

// If a value that the panel changes has quotes in the source: its text
// in the panel has the escapes of them, as they are written.
front_value_quoted :: proc(source: []u8, entry: Front_Entry) -> bool {
	if entry.form != .Plain || entry.at[0] < 0 || entry.at[1] > len(source) || entry.at[0] > entry.at[1] {
		return false
	}
	old := string(source[entry.at[0]:entry.at[1]])
	return unquote(old) != old
}

// A value with no quotes around it.
@(private)
unquote :: proc(value: string) -> string {
	if n := len(value); n >= 2 && value[0] == value[n - 1] && (value[0] == '"' || value[0] == '\'') {
		return value[1:n - 1]
	}
	return value
}

// The change of the source that gives an entry of front matter another
// value: `text` as a reader typed it in the panel, where the items of a
// sequence have a comma between them. The value keeps its form: quotes
// stay, a sequence stays a sequence in brackets or in lines, and a value
// with no quotes gets them only when YAML or TOML would read the text
// as something else, and a folded text stays one in lines below its key.
// A line break in the text is a space. False for an
// entry that the panel does not change (`Front_Form.Fixed`). `typed`:
// the text is of a field that got it from a value with no quotes
// (`front_value_quoted`), and an earlier change of the same field gave
// the value quotes: the text has no escapes of them. `with` is memory
// of `allocator`.
front_value_edit :: proc(source: []u8, entry: Front_Entry, text: string, allocator := context.allocator, typed := false) -> (start, end: int, with: string, ok: bool) {
	if entry.form == .Fixed || entry.at[0] < 0 || entry.at[1] > len(source) || entry.at[0] > entry.at[1] {
		return
	}
	toml := opening_line(source) == "+++"
	old := string(source[entry.at[0]:entry.at[1]])
	out := strings.builder_make(allocator)
	// One line: the value of a key is on its line.
	flat, _ := strings.replace_all(text, "\r", " ", context.temp_allocator)
	flat, _ = strings.replace_all(flat, "\n", " ", context.temp_allocator)
	flat = trim_blank(flat)
	// A value right after the mark of its key gets a space before it.
	lead := entry.at[0] == entry.at[1] && entry.at[0] > 0 && (source[entry.at[0] - 1] == ':' || source[entry.at[0] - 1] == '=')
	switch entry.form {
	case .Plain:
		quote: u8
		if unquote(old) != old {
			quote = old[0]
		}
		if flat != "" || quote != 0 || toml {
			if lead {
				strings.write_byte(&out, ' ')
			}
			write_scalar(&out, flat, quote, toml, toml && quote == 0 && old != "" && toml_bare(flat), false, quote != 0 && !typed)
		}
	case .Flow, .Block:
		pieces := make([dynamic]string, context.temp_allocator)
		for piece in strings.split(flat, ",", context.temp_allocator) {
			if item := trim_blank(piece); item != "" {
				append(&pieces, item)
			}
		}
		if entry.form == .Block && len(pieces) > 0 {
			// Each item in a line of its own, with the indent and the
			// line break that the first item has.
			first := strings.index_byte(old, '-')
			indent := old[:max(first, 0)]
			if at := strings.last_index_any(indent, "\r\n"); at >= 0 {
				indent = indent[at + 1:]
			}
			nl := line_ending(source)
			for piece in pieces {
				strings.write_string(&out, nl)
				strings.write_string(&out, indent)
				strings.write_string(&out, "- ")
				write_scalar(&out, piece, 0, false, false, false)
			}
			break
		}
		// In brackets; also a sequence of lines with no item left, which
		// stays a sequence so.
		if entry.form == .Block || lead {
			strings.write_byte(&out, ' ')
		}
		strings.write_byte(&out, '[')
		for piece, i in pieces {
			if i > 0 {
				strings.write_string(&out, ", ")
			}
			write_scalar(&out, piece, 0, toml, false, true)
		}
		strings.write_byte(&out, ']')
	case .Folded:
		// The lines of the text again, with the indent that they had,
		// and as long as the longest of them was or `FOLDED_WIDTH`.
		indent := "  "
		width := FOLDED_WIDTH
		rest := old
		first := true
		for line in strings.split_lines_iterator(&rest) {
			content := trim_blank(line)
			if content == "" {
				continue
			}
			if first {
				indent = line[:strings.index(line, content)]
				first = false
			}
			width = max(width, len(content))
		}
		nl := line_ending(source)
		if flat == "-" || strings.has_prefix(flat, "- ") || strings.has_prefix(flat, "#") {
			// The first word starts the first line, and the reader takes
			// such a line for an item or a comment: the text goes on the
			// line of its key, with quotes, in the place of the mark.
			start := entry.at[0]
			for start > 0 && (source[start - 1] == '>' || source[start - 1] == '-' || source[start - 1] == '+') {
				start -= 1
			}
			write_scalar(&out, flat, 0, false, false, false)
			return start, entry.at[1], strings.to_string(out), true
		}
		length := -1 // of the line that is written now; -1 for none
		spaces := 1 // before the word, as the reader typed them
		for word in strings.split(flat, " ", context.temp_allocator) {
			if word == "" {
				spaces += 1
				continue
			}
			defer spaces = 1
			// A word that the parser reads as an item or a comment at the
			// start of a line does not start one.
			starts := word != "-" && word[0] != '#'
			if length < 0 || (starts && length + 1 + len(word) > width) {
				strings.write_string(&out, nl)
				strings.write_string(&out, indent)
				length = 0
			} else {
				for _ in 0 ..< spaces {
					strings.write_byte(&out, ' ')
				}
				length += spaces
			}
			strings.write_string(&out, word)
			length += len(word)
		}
	case .Fixed:
	}
	return entry.at[0], entry.at[1], strings.to_string(out), true
}

// The change of the source that adds an entry with `key` and no value
// below an entry of the front matter, for a reader who adds a row in
// the panel: "key:" for YAML, `key = ""` for TOML, in a line of its own
// after all of the lines of `after`, with their indent. False for a key
// that the front matter has, and for one that the parser does not read
// back as that key with a value that the panel changes (a colon in a
// key of YAML, a mark of YAML at its start, a key of TOML that needs
// quotes): the source with the line is read again. `with` is memory of
// `allocator`.
front_entry_add :: proc(source: []u8, entries: []Front_Entry, after: int, key: string, allocator := context.allocator) -> (at: int, with: string, ok: bool) {
	key := trim_blank(key)
	if key == "" || after < 0 || after >= len(entries) {
		return
	}
	toml := opening_line(source) == "+++"
	// A bare key of TOML: this parser reads others too, as TOML does not.
	for i in 0 ..< len(key) {
		switch key[i] {
		case 'a' ..= 'z', 'A' ..= 'Z', '0' ..= '9', '_', '-':
		case:
			if toml do return
		}
	}
	// A key of YAML that another reader takes for something else: this
	// parser reads it as a key all the same.
	if !toml && yaml_needs_quotes(key, false) {
		return
	}
	// A key in quotes is the same key as the one with none.
	for entry in entries {
		if unquote(entry.key) == key {
			return
		}
	}
	lines := entries[after].lines
	if lines[0] < 0 || lines[1] > len(source) || lines[0] >= lines[1] {
		return
	}
	first := string(source[lines[0]:lines[1]])
	indent := first[:len(first) - len(strings.trim_left(first, " \t"))]
	nl := line_ending(source)
	// The last line of the entry can be the last one of the source.
	ends := source[lines[1] - 1] == '\n'
	out := strings.builder_make(allocator)
	if !ends {
		strings.write_string(&out, nl)
	}
	strings.write_string(&out, indent)
	strings.write_string(&out, key)
	strings.write_string(&out, toml ? ` = ""` : ":")
	if ends {
		strings.write_string(&out, nl)
	}
	with = strings.to_string(out)
	// The parser reads the new line back as that key, after `after`.
	again := strings.concatenate({string(source[:lines[1]]), with, string(source[lines[1]:])}, context.temp_allocator)
	hidden, unclosed := hidden_start(transmute([]u8)again)
	read := unclosed ? nil : front_matter(transmute([]u8)again, hidden, context.temp_allocator)
	if len(read) != len(entries) + 1 || read[after + 1].key != key || read[after + 1].form != .Plain {
		delete(with, allocator)
		return 0, "", false
	}
	return lines[1], with, true
}

// How long a line of a folded text is at the least before the next
// one starts.
@(private)
FOLDED_WIDTH :: 72

// One value as YAML or TOML has it. `quote`: the quote that the value
// had (0 for none), which it keeps. TOML has quotes around each text;
// `bare` is for a number, a date, or true and false, which have none.
// `in_flow`: an item of a sequence in brackets, where more characters
// end a value.
@(private)
write_scalar :: proc(out: ^strings.Builder, value: string, quote: u8, toml, bare, in_flow: bool, raw := false) {
	quote, raw := quote, raw
	// `raw`: the panel shows a value that has quotes as it is written
	// between them, with its escapes (`unquote`): they are written as
	// they are, and not escaped a second time.
	if quote == 0 && !bare && (toml || yaml_needs_quotes(value, in_flow)) {
		quote = '"'
	}
	if quote == 0 {
		strings.write_string(out, value)
		return
	}
	if !raw && strings.index_byte(value, '\\') >= 0 && (!toml || strings.index_byte(value, '\'') < 0) {
		// A text that gets its first quotes, with a backslash: in single
		// quotes the backslash is what the reader typed, and it is the
		// same text when the field writes the value a second time (the
		// value has quotes then, and its escapes are written as they
		// are).
		quote = '\''
	}
	switch {
	case toml && quote == '\'' && strings.index_byte(value, '\'') >= 0:
		// A literal text of TOML has no escape for its quote.
		quote, raw = '"', false
	case strings.index_byte(value, quote) >= 0 && strings.index_byte(value, '\\') < 0 && !strings.contains(value, "''"):
		// The quote that the text does not have needs no mark in the
		// text. Not with an escape in the text, which the other quote
		// reads in another way.
		other: u8 = quote == '"' ? '\'' : '"'
		if strings.index_byte(value, other) < 0 {
			quote = other
		}
	}
	strings.write_byte(out, quote)
	for i := 0; i < len(value); i += 1 {
		ch := value[i]
		pair := raw && i + 1 < len(value)
		switch {
		case quote == '\'' && ch == '\'':
			// Two of them are one in the text.
			strings.write_string(out, "''")
			if pair && value[i + 1] == '\'' {
				i += 1
			}
		case quote == '"' && ch == '\\' && pair:
			// An escape of the text, with the character after it.
			strings.write_byte(out, ch)
			strings.write_byte(out, value[i + 1])
			i += 1
		case quote == '"' && (ch == '"' || ch == '\\'):
			strings.write_byte(out, '\\')
			strings.write_byte(out, ch)
		case:
			strings.write_byte(out, ch)
		}
	}
	strings.write_byte(out, quote)
}

// A text that YAML reads as something else with no quotes around it: a
// comment, a key, a sequence, a mark at its start.
@(private)
yaml_needs_quotes :: proc(value: string, in_flow: bool) -> bool {
	if value == "" {
		return in_flow
	}
	switch value[0] {
	case '!', '&', '*', '[', ']', '{', '}', '|', '>', '@', '`', '"', '\'', '#', '%', ',':
		return true
	case '-', '?', ':':
		if len(value) == 1 || value[1] == ' ' {
			return true
		}
	}
	if value[len(value) - 1] == ':' || strings.contains(value, ": ") || strings.contains(value, " #") {
		return true
	}
	// A tab is a blank as a space is, after a mark and before a "#".
	if strings.index_byte(value, '\t') >= 0 {
		return true
	}
	return in_flow && strings.contains_any(value, ",[]{}")
}

// A text that TOML reads with no quotes: true, false, a number, a date
// or a time.
@(private)
toml_bare :: proc(value: string) -> bool {
	if value == "true" || value == "false" {
		return true
	}
	digit :: proc(ch: u8) -> bool {
		return ch >= '0' && ch <= '9'
	}
	// A run of digits from `at`, with one `_` between two of them.
	digits :: proc(value: string, at: int) -> int {
		at := at
		for at < len(value) && (digit(value[at]) || (value[at] == '_' && at > 0 && digit(value[at - 1]) && at + 1 < len(value) && digit(value[at + 1]))) {
			at += 1
		}
		return at
	}
	if value == "" {
		return false
	}
	// A date or a time: digits with the marks of one, in its form.
	if len(value) >= 8 && digit(value[0]) && ((digit(value[3]) && value[4] == '-') || value[2] == ':') {
		for i in 0 ..< len(value) {
			switch value[i] {
			case '0' ..= '9', '.', '-', '+', ':', 'T', 'Z', ' ':
			case:
				return false
			}
		}
		return digit(value[len(value) - 1]) || value[len(value) - 1] == 'Z'
	}
	// A number: a sign, digits with no zero before them, a part after a
	// point, an exponent.
	at := value[0] == '+' || value[0] == '-' ? 1 : 0
	whole := digits(value, at)
	if whole == at || (value[at] == '0' && whole > at + 1) {
		return false
	}
	at = whole
	if at < len(value) && value[at] == '.' {
		part := digits(value, at + 1)
		if part == at + 1 {
			return false
		}
		at = part
	}
	if at < len(value) && (value[at] == 'e' || value[at] == 'E') {
		at += 1
		if at < len(value) && (value[at] == '+' || value[at] == '-') {
			at += 1
		}
		exponent := digits(value, at)
		if exponent == at {
			return false
		}
		at = exponent
	}
	return at == len(value)
}
