package document

import "core:strconv"
import "core:strings"
import "../base"

// Raw HTML as text of the document. The parser gives raw HTML in two
// ways: a block of HTML (lines from a tag at the start of a line to an
// empty line), and a tag in the text of a paragraph. The page shows the
// tags that it knows and the text in each other tag; it shows nothing
// of a comment and nothing of the text of a script or a style sheet.
// No tag can do something: the page has no scripts, and a link or a
// picture of raw HTML is one of the document as each other.
//
// A block of HTML is no block of the document, but its text is: a
// paragraph or a heading for each run of text, with the place in its
// width that the tags around it say. A tag that has other blocks in it
// ("<div align="center">", "<center>") stays open after its block of
// HTML, for the Markdown blocks after it, to its end tag.

// A tag that is open and that says something of the blocks in it.
@(private)
Html_Open :: struct {
	tag:   Html_Tag,
	align: Maybe(base.Align),
	level: int, // of a heading: 1 to 6; 0 for each other tag
}

@(private)
Html_State :: struct {
	// The tags that are open, the outer ones first.
	open:     [dynamic]Html_Open,
	// The lines of the block of HTML that the parser is in, with a line
	// break after each, and where each line is in what is parsed: the
	// offset in `text`, the offset in the source, and its length.
	text:     [dynamic]u8,
	lines:    [dynamic][3]int,
	// The range of that block, from the parser.
	range:    [2]int,
	// The last thing of the text was "<br>".
	broke:    bool,
	// The link of an "<a href>" is open (`Parser.link`).
	linked:   bool,
	// How many tags were open before the block of HTML that the parser
	// is in.
	outer:    int,
}

@(private)
html_state_destroy :: proc(h: ^Html_State) {
	delete(h.open)
	delete(h.text)
	delete(h.lines)
}

// Where the lines of a block stand: what the innermost open tag with
// an alignment says.
@(private)
html_align :: proc(p: ^Parser) -> base.Align {
	#reverse for open in p.html.open {
		if align, has := open.align.?; has {
			return align
		}
	}
	return .Left
}

// The text of the value of an attribute, or of a piece of text, with
// its entities as the characters that they are. Memory of `allocator`.
@(private)
html_value :: proc(s: string, allocator := context.allocator) -> string {
	out := make([dynamic]u8, 0, len(s), allocator)
	for i := 0; i < len(s); {
		if end := html_entity_end(s, i); end > i {
			if text, n, known := entity_text(s[i:end]); known {
				append(&out, ..text[:n])
				i = end
				continue
			}
		}
		append(&out, s[i])
		i += 1
	}
	return string(out[:])
}

// The end of what can be an entity at an "&": after its ";". `at` for
// none.
@(private)
html_entity_end :: proc(s: string, at: int) -> int {
	if at >= len(s) || s[at] != '&' {
		return at
	}
	for i := at + 1; i < len(s) && i < at + 34; i += 1 {
		switch s[i] {
		case ';':
			return i > at + 1 ? i + 1 : at
		case 'a' ..= 'z', 'A' ..= 'Z', '0' ..= '9', '#':
		case:
			return at
		}
	}
	return at
}

// A length of an attribute: "128" and "128px" are points, "50%" is a
// part of the width of the text. 0 and 0 for what is none of these.
@(private)
html_length :: proc(s: string) -> (points, part: f32) {
	text := strings.trim_space(s)
	percent := strings.has_suffix(text, "%")
	if percent {
		text = text[:len(text) - 1]
	} else if strings.has_suffix(text, "px") {
		text = text[:len(text) - 2]
	}
	value, ok := strconv.parse_f32(strings.trim_space(text))
	if !ok || value <= 0 || value != value || value > 100000 {
		return 0, 0
	}
	if percent {
		return 0, min(value / 100, 1)
	}
	return value, 0
}

@(private)
html_align_of :: proc(attributes: string) -> Maybe(base.Align) {
	value, has := html_attribute(attributes, "align")
	if !has {
		return nil
	}
	lower: [8]u8
	if len(value) > len(lower) {
		return nil
	}
	for c, i in transmute([]u8)value {
		lower[i] = c >= 'A' && c <= 'Z' ? c + ('a' - 'A') : c
	}
	switch string(lower[:len(value)]) {
	case "center", "middle":
		return .Center
	case "right":
		return .Right
	case "left":
		return .Left
	}
	return nil
}

// Where a piece of what the parser gives is in what is parsed; -1 for
// text that the parser made.
@(private)
html_source :: proc(p: ^Parser, text: [^]u8) -> int {
	if uintptr(text) < uintptr(raw_data(p.bytes)) {
		return -1
	}
	from := int(uintptr(text) - uintptr(raw_data(p.bytes)))
	return from < len(p.bytes) ? from : -1
}

// The image of an "<img>": one object of the text, as an image of
// Markdown is (`object_open`), for all of its tag. `at`: where the tag
// is in what is parsed, -1 for a parse that notes no places.
@(private)
html_image :: proc(p: ^Parser, token: Html_Token, at, length: int) {
	src, has := html_attribute(token.attributes, "src")
	if !has || len(src) == 0 || p.object > 0 || !text_open(p) {
		return
	}
	target := Target {
		address = html_value(strings.trim_space(src)),
	}
	if alt, has_alt := html_attribute(token.attributes, "alt"); has_alt {
		target.alt = html_value(alt)
	}
	if width, has_width := html_attribute(token.attributes, "width"); has_width {
		target.width, target.width_part = html_length(width)
	}
	if height, has_height := html_attribute(token.attributes, "height"); has_height {
		// A height as a part of the page is no height of a picture.
		target.height, _ = html_length(height)
	}
	append(&p.doc.links, target)
	if p.images != nil && p.doc.count == p.places_block && at >= 0 {
		append(p.images, Image_Source{start = at, end = at + length, html = true})
	}
	append_text(p, OBJECT, p.places != nil ? at : -1, length, whole = true, image = u32(len(p.doc.links)))
	if p.in_table {
		p.table.pictured = true
	} else {
		p.block.pictured = true
	}
}

// Starts the link of an "<a href>": the text to its end tag is the
// text of the link.
@(private)
html_link_open :: proc(p: ^Parser, token: Html_Token) {
	href, has := html_attribute(token.attributes, "href")
	if !has || p.link != 0 || p.object > 0 {
		return
	}
	append(&p.doc.links, Target{address = html_value(strings.trim_space(href))})
	p.link = len(p.doc.links)
	p.html.linked = true
}

@(private)
html_link_close :: proc(p: ^Parser) {
	if p.html.linked {
		p.link = 0
		p.html.linked = false
	}
}

// Raw HTML in the text of a paragraph: the parser gives each tag as a
// piece of its own, between the pieces of the text.
@(private)
html_inline :: proc(p: ^Parser, text: [^]u8, s: string) {
	// In the alternative text of an image nothing is text of the block.
	if p.object > 0 {
		return
	}
	source := html_source(p, text)
	at := 0
	for {
		token := html_next(s, &at) or_break
		if token.kind != .Open && token.kind != .Close {
			continue
		}
		tag := html_tag(token.name)
		if token.kind == .Close {
			if tag == .A {
				html_link_close(p)
			}
			continue
		}
		#partial switch tag {
		case .Br:
			if text_open(p) {
				append_text(p, "\n", line_break = true)
				p.html.broke = true
			}
		case .A:
			html_link_open(p, token)
		case .Img:
			html_image(p, token, source < 0 ? -1 : source + token.start, token.end - token.start)
		}
	}
}

@(private)
html_block_start :: proc(p: ^Parser) {
	p.html.outer = len(p.html.open)
	clear(&p.html.text)
	clear(&p.html.lines)
}

// A line of a block of HTML, or the line break after one.
@(private)
html_block_piece :: proc(p: ^Parser, text: [^]u8, s: string, type: Md_Text) {
	if type != .Html {
		return
	}
	if source := html_source(p, text); source >= 0 {
		append(&p.html.lines, [3]int{len(p.html.text), source, len(s)})
	}
	append(&p.html.text, s)
}

// Where an offset of the text of the block of HTML is in what is
// parsed: in its line, or at the start of the next line for a line
// break. -1 with no lines.
@(private)
html_block_source :: proc(p: ^Parser, offset: int) -> int {
	lines := p.html.lines[:]
	for line, i in lines {
		if offset < line[0] + line[2] {
			return line[1] + max(offset - line[0], 0)
		}
		if i + 1 == len(lines) || offset < lines[i + 1][0] {
			// The line break after the line.
			return i + 1 < len(lines) ? lines[i + 1][1] : line[1] + line[2]
		}
	}
	return -1
}

// The text of a block of HTML that the parser read: its runs of text
// become paragraphs and headings of the document.
@(private)
html_block_end :: proc(p: ^Parser) {
	h := &p.html
	s := string(h.text[:])
	first := p.doc.count
	// A space that the text has before its next word: it is text only
	// with a word after it, so no text starts or ends with a space.
	space, space_at, space_end := false, 0, 0
	// Where the spaces and tabs at the start of that space end: before
	// its first line break. They are the spaces after a word on the line
	// of the word.
	space_first := 0
	// The tag whose text does not show, to its end tag.
	hidden := Html_Tag.Unknown
	// The run of text that is open ends before the next text: a later
	// run of the same line of the source goes on in its block, after a
	// line break, since a block has lines of its own.
	ended := false
	open_at := -1 // the line of the block that is open

	text_start :: proc(p: ^Parser, first: int, offset: int, ended: ^bool, open_at: ^int) -> bool {
		h := &p.html
		source := html_block_source(p, offset)
		line := source
		for line > 0 && p.bytes[line - 1] != '\n' && p.bytes[line - 1] != '\r' {
			line -= 1
		}
		if p.cur != nil && ended^ {
			ended^ = false
			if line <= open_at^ {
				append_text(p, "\n", line_break = true)
				return true
			}
			close_text(p)
		}
		if p.cur != nil {
			return true
		}
		if p.in_table {
			return false
		}
		level := 0
		#reverse for open in h.open {
			if open.level > 0 {
				level = open.level
				break
			}
		}
		// The first run has the lines of the block of HTML from its
		// start, as each block has what the parser says; a later one
		// starts at its own line.
		if p.doc.count == first {
			if !p.at_known {
				p.at, p.at_known, p.at_depth = h.range[0], true, p.open
			}
		} else {
			p.at, p.at_known, p.at_depth = line, true, p.open
		}
		p.at_end, p.at_end_known = h.range[1], true
		p.first_line, p.line_waits = false, false
		open_text(p, level > 0 ? .Heading : .Paragraph, level)
		// The tags of its own block of HTML are in its lines.
		p.block.inside = h.outer > 0 || p.doc.count > first
		open_at^ = line
		return true
	}

	// The space that waits becomes text: one space for a run of spaces
	// and line breaks of the source. Not at the start of a text or of a
	// line of it, and not after a space.
	space_text :: proc(p: ^Parser, space: ^bool, space_at, space_end: int) {
		if !space^ || p.cur == nil {
			return
		}
		space^ = false
		n := len(p.cur.bytes)
		if n == 0 || p.cur.bytes[n - 1] == '\n' || p.cur.bytes[n - 1] == ' ' {
			return
		}
		from := p.places != nil ? html_block_source(p, space_at) : -1
		to := p.places != nil ? html_block_source(p, space_end) : -1
		append_text(p, " ", from, from >= 0 && to > from ? to - from : space_end - space_at, whole = true)
	}

	// A run of text ends at a tag. The spaces after its last word, on
	// the line of the word, are one space of the text: a reader who
	// types a space at the end of the text has the caret after it, and
	// the next word after that. A line break before the tag (the tag on
	// a line of its own) is no text.
	text_end :: proc(p: ^Parser, space: ^bool, space_at, space_first: int, ended: bool) {
		if space_first > space_at && !ended {
			space_text(p, space, space_at, space_first)
		}
		space^ = false
	}

	word :: proc(p: ^Parser, s: string, from, to: int, whole := false, replaced := "") {
		source := p.places != nil ? html_block_source(p, from) : -1
		append_text(p, replaced != "" ? replaced : s[from:to], source, to - from, whole = whole)
	}

	at := 0
	for {
		token := html_next(s, &at) or_break
		switch token.kind {
		case .Comment:
		case .Text:
			if hidden != .Unknown {
				continue
			}
			for i := token.start; i < token.end; {
				c := s[i]
				if c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f' {
					if !space {
						space, space_at, space_first = true, i, i
					}
					if space_first == i && (c == ' ' || c == '\t') {
						space_first = i + 1
					}
					i += 1
					space_end = i
					continue
				}
				if !text_start(p, first, i, &ended, &open_at) {
					break
				}
				space_text(p, &space, space_at, space_end)
				if end := html_entity_end(s[:token.end], i); end > i {
					if text, n, known := entity_text(s[i:end]); known {
						word(p, s, i, end, true, string(text[:n]))
						i = end
						continue
					}
				}
				end := i + 1
				for end < token.end && s[end] != '&' && s[end] != ' ' && s[end] != '\t' && s[end] != '\n' && s[end] != '\r' && s[end] != '\f' {
					end += 1
				}
				word(p, s, i, end)
				i = end
			}
		case .Open:
			if hidden != .Unknown {
				continue
			}
			tag := html_tag(token.name)
			if html_text_is_hidden(tag) {
				if !token.closed {
					hidden = tag
				}
				continue
			}
			#partial switch tag {
			case .P, .Div, .Center, .H1, .H2, .H3, .H4, .H5, .H6:
				text_end(p, &space, space_at, space_first, ended)
				ended = p.cur != nil
				// A paragraph or a heading ends where the next block
				// starts, with no end tag too.
				html_close_text_tags(h)
				open := Html_Open {
					tag   = tag,
					align = html_align_of(token.attributes),
				}
				if tag == .Center {
					open.align = base.Align.Center
				}
				if tag >= .H1 && tag <= .H6 {
					open.level = int(tag) - int(Html_Tag.H1) + 1
				}
				if !token.closed {
					append(&h.open, open)
				}
			case .Br:
				if p.cur != nil && !ended {
					append_text(p, "\n", line_break = true)
					space = false
				}
			case .A:
				// The space before a link is no text of the link.
				if p.cur != nil && !ended {
					space_text(p, &space, space_at, space_end)
				}
				html_link_open(p, token)
			case .Img:
				if text_start(p, first, token.start, &ended, &open_at) {
					space_text(p, &space, space_at, space_end)
					html_image(p, token, html_block_source(p, token.start), token.end - token.start)
				}
			}
		case .Close:
			tag := html_tag(token.name)
			if hidden != .Unknown {
				if tag == hidden {
					hidden = .Unknown
				}
				continue
			}
			#partial switch tag {
			case .P, .Div, .Center, .H1, .H2, .H3, .H4, .H5, .H6:
				text_end(p, &space, space_at, space_first, ended)
				ended = p.cur != nil
				// To the tag that it ends, with the tags in that one;
				// nothing for an end tag with no start.
				#reverse for open, i in h.open {
					if open.tag == tag {
						resize(&h.open, i)
						break
					}
				}
			case .A:
				html_link_close(p)
			}
		}
	}
	text_end(p, &space, space_at, space_first, ended)
	html_link_close(p)
	close_text(p)
	// A paragraph and a heading do not go on after their block of HTML:
	// the Markdown after it is other blocks.
	html_close_text_tags(h)
	// Each run but the last one has the lines to the next run.
	for i in first ..< p.doc.count - 1 {
		block, next := block_at(p.doc, i), block_at(p.doc, i + 1)
		block.lines = u32(max(next.source - block.source, 0))
	}
	clear(&h.text)
	clear(&h.lines)
}

// Ends the tags of a paragraph and of a heading that are open at the
// top: a browser ends them where the next block starts.
@(private)
html_close_text_tags :: proc(h: ^Html_State) {
	for len(h.open) > 0 {
		top := h.open[len(h.open) - 1].tag
		if top != .P && !(top >= .H1 && top <= .H6) {
			break
		}
		pop(&h.open)
	}
}
