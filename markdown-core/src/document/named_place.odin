package document

// The place in the source that raw HTML names: a tag with that `id`, or
// else an "<a>" with that `name`. `tag` is where the tag starts, and
// `shows` where the page shows what is after it, but the tag itself at the
// end of a line of text.
named_place :: proc(doc: ^Document, name: string) -> (tag, shows: int, ok: bool) {
	if name == "" || !may_name(doc.source, name) {
		return
	}
	ranges := make([dynamic][2]int, context.temp_allocator)
	html_ranges_of(doc, &ranges)
	source := string(doc.source)
	search: for range in ranges {
		text := source[:min(range[1], len(source))]
		for at := range[0]; at < len(text); {
			token := html_next(text, &at) or_break
			if token.kind != .Open {
				continue
			}
			if names(token, "id", name) {
				tag, ok = token.start, true
				break search
			}
			known := html_tag(token.name)
			if !ok && known == .A && names(token, "name", name) {
				tag, ok = token.start, true
			}
			if html_text_is_hidden(known) && !token.closed {
				at = html_hidden_end(text, at, known)
			}
		}
	}
	if ok {
		shows = shown_after(doc.source, ranges[:], tag)
	}
	return
}

@(private = "file")
names :: proc(token: Html_Token, attribute, name: string) -> bool {
	value := html_attribute(token.attributes, attribute) or_return
	return value == name || html_value(value, context.temp_allocator) == name
}

// A look at the bytes with no parse: false when no `id` and no `name` can
// have that value. An entity in a value ("&amp;") can be any character.
@(private = "file")
may_name :: proc(source: []u8, name: string) -> bool {
	for c, i in source {
		if c != '=' {
			continue
		}
		end := i
		for end > 0 && is_html_space(source[end - 1]) {
			end -= 1
		}
		if !(end >= 2 && same_letters(string(source[end - 2:end]), "id") || end >= 4 && same_letters(string(source[end - 4:end]), "name")) {
			continue
		}
		at := i + 1
		for at < len(source) && is_html_space(source[at]) {
			at += 1
		}
		if at < len(source) && (source[at] == '"' || source[at] == '\'') {
			at += 1
		}
		same := 0
		for same < len(name) && at + same < len(source) && source[at + same] == name[same] && source[at + same] != '&' {
			same += 1
		}
		if same == len(name) || at + same < len(source) && source[at + same] == '&' {
			return true
		}
	}
	return false
}

@(private = "file")
shown_after :: proc(source: []u8, ranges: [][2]int, tag: int) -> int {
	shows := next_shown(string(source), ranges, line_start(source, tag))
	if shows >= tag {
		return shows
	}
	shows = next_shown(string(source), ranges, tag)
	line_end, _ := line_at(source, tag)
	return shows < line_end ? shows : tag
}

@(private = "file")
next_shown :: proc(source: string, ranges: [][2]int, from: int) -> int {
	at, n := from, 0
	for at < len(source) {
		if is_html_space(source[at]) || source[at] == '>' {
			at += 1
			continue
		}
		for n < len(ranges) && ranges[n][1] <= at {
			n += 1
		}
		if n == len(ranges) || at < ranges[n][0] {
			return at
		}
		html := source[:ranges[n][1]]
		next := at
		token := html_next(html, &next) or_break
		tag := html_tag(token.name)
		if token.kind == .Text || token.kind == .Open && (tag == .Img || tag == .Hr) {
			return at
		}
		if token.kind == .Open && html_text_is_hidden(tag) && !token.closed {
			next = html_hidden_end(html, next, tag)
		}
		at = next
	}
	return len(source)
}
