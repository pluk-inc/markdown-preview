package document

import "core:slice"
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

// A tag that is open and that can say something of the blocks in it.
@(private)
Html_Open :: struct {
	tag:   Html_Tag,
	align: Maybe(base.Align),
	// A container tag with no container (`html_container_open`): its end tag
	// ends none.
	flat:  bool,
}

@(private)
Html_State :: struct {
	// The tags that are open, the outer ones first.
	open:   [dynamic]Html_Open,
	// The containers whose end tag came in the text of a block: they end
	// with that block (`html_containers_ended`).
	ending: int,
	// The lines of the block of HTML that the parser is in, with a line
	// break after each, and where each line is in what is parsed: the
	// offset in `text`, the offset in the source, and its length.
	text:   [dynamic]u8,
	lines:  [dynamic][3]int,
	// The line that the last offset was in (`html_block_source`): the
	// offsets are asked for from the start of the block to its end.
	line:   int,
	// The range of that block, from the parser.
	range:  [2]int,
	// How many tags were open before that block.
	outer:  int,
	// The last thing of the text was "<br>".
	broke:  bool,
	// The link of an "<a href>" is open (`Parser.link`).
	linked: bool,
	// How many of each tag of a style are open ("<b>", "<em>",
	// "<code>"), and the styles of the ones that are, which
	// `current_style` adds for each piece of text (a set, not a look at
	// each count: that is a cost of each piece of each document). An end
	// tag ends its own tag only: "</strong>" is no end of a "<b>". They
	// end with the block that they are in: a tag with no end tag does
	// not style the rest of the document.
	styles: [Html_Tag]u16,
	style:  Inline_Set,
	// A tag of code ("<kbd>", "<code>") opened that adds a style to the
	// open ones: its text is a span of its own, so two keys side by side
	// are two boxes, not one, also in "<code>". A tag of code that adds
	// nothing ("<code>" in "<kbd>") stays in its box.
	split:  bool,
	// The starts of the end tags in what is parsed that show as text at
	// the caret, as the start tags of theirs did (`html_tag_marks`).
	shown:  [dynamic]int,
	// The tags of a style or of a link of the text that is parsed, each
	// with its end tag (`html_tag_ends`), from offset `ends_from` to
	// `ends_to`: the text is read for them one time, not one time for
	// each tag. In the order of their start tags.
	ends:   [dynamic]Html_End,
	ends_from, ends_to: int,
	// The tag whose text does not show (`html_text_is_hidden`), to its
	// end tag: also in a later block of HTML, with the Markdown blocks
	// between the two, which are no blocks of the document.
	hidden: Html_Tag,
	// Where that tag ends in what is parsed: the start of its end tag,
	// or with no end tag the end of the block that it is in. What
	// starts there or later shows, also when the end tag was not read
	// as HTML (in the lines of a code block): a tag with no end that
	// the reader finds does not hide the rest of the document.
	hidden_end: int,
	// For each such tag: 1 + an offset of what is parsed with no end
	// tag of it at that offset or later, from a search that found none;
	// 0 for no such search. A source with many of these tags and no end
	// tags is searched one time for each kind of tag.
	no_end:     [Html_Tag]int,
	// A tag in the text of a paragraph that did not end on its line: the
	// parser gives the lines of it one by one. Its bytes so far, and
	// where it starts in what is parsed.
	pending:    [dynamic]u8,
	pending_at: int,
	// The block that the parser is in started in such a tag: with its
	// end in the tag too, it is no block (`add_block`).
	drops:  bool,
	// The addresses of the "<source>" tags of the "<picture>" that is
	// open, for a light page and for a dark one (`html_picture`): the
	// "<img>" in it takes them.
	picture: Html_Picture,
}

@(private)
Html_Picture :: struct {
	light, dark: string,
	// A "<picture>" start tag came, in this block: a "<source>" out of
	// one is of no image.
	open:        bool,
}

@(private)
html_state_destroy :: proc(h: ^Html_State) {
	delete(h.open)
	delete(h.text)
	delete(h.lines)
	delete(h.pending)
	delete(h.shown)
	delete(h.ends)
	html_picture_clear(h)
}

// A tag of a "<picture>": its "<source>" for a light page or for a dark
// one ("prefers-color-scheme") gives the address of the "<img>" after it
// on that page; a browser does the same. A source for another screen
// size or format is none, and so is a source out of a "<picture>" or in
// another block than its "<img>" (an empty line between them): the
// state ends with each block, so a parse of a part of the document
// that starts at the image gives what a parse of all of it gives.
// False for each other tag.
@(private)
html_picture :: proc(h: ^Html_State, tag: Html_Tag, token: Html_Token) -> bool {
	#partial switch tag {
	case .Picture:
		// Its start and its end tag: the sources are of no image after it.
		html_picture_clear(h)
		h.picture.open = token.kind == .Open && !token.closed
	case .Source:
		if token.kind != .Open || !h.picture.open {
			break
		}
		// The values with their entities as characters ("&#58;"), as a
		// browser reads them.
		media_raw, _ := html_attribute(token.attributes, "media")
		media := html_value(media_raw, context.temp_allocator)
		address := html_color_scheme(&h.picture, media)
		// The first source that matches is the one a browser takes.
		if address == nil || address^ != "" {
			break
		}
		// The first address of the set ("a.png 1x, b.png 2x"): up to
		// a space, with no commas at its end (a comma in it, as in a
		// "data:" address, stays).
		srcset_raw, _ := html_attribute(token.attributes, "srcset")
		srcset := html_value(srcset_raw, context.temp_allocator)
		first := html_trim_space(srcset)
		for c, i in transmute([]u8)first {
			if is_html_space(c) {
				first = first[:i]
				break
			}
		}
		first = strings.trim_right(first, ",")
		if first != "" {
			address^ = strings.clone(first)
		}
	case:
		return false
	}
	return true
}

@(private)
html_picture_clear :: proc(h: ^Html_State) {
	delete(h.picture.light)
	delete(h.picture.dark)
	h.picture = {}
}

// The address of a picture for the look of the page that a media query
// asks for: all of it is "(prefers-color-scheme: dark)" or "light", in
// large or small letters, with spaces. Nil for each other query, also
// one with more conditions ("print and (prefers-color-scheme: dark)").
@(private = "file")
html_color_scheme :: proc(picture: ^Html_Picture, media: string) -> ^string {
	rest := html_trim_space(media)
	if !strings.has_prefix(rest, "(") || !strings.has_suffix(rest, ")") {
		return nil
	}
	rest = html_trim_space(rest[1:len(rest) - 1])
	KEY :: "prefers-color-scheme"
	if len(rest) < len(KEY) || !same_letters(rest[:len(KEY)], KEY) {
		return nil
	}
	rest = html_trim_space(rest[len(KEY):])
	if !strings.has_prefix(rest, ":") {
		return nil
	}
	rest = html_trim_space(rest[1:])
	switch {
	case same_letters(rest, "dark"):
		return &picture.dark
	case same_letters(rest, "light"):
		return &picture.light
	}
	return nil
}

// A text with no spaces of HTML (space, tab, line break) at its ends.
@(private = "file")
html_trim_space :: proc(s: string) -> string {
	s := s
	for len(s) > 0 && is_html_space(s[0]) {
		s = s[1:]
	}
	for len(s) > 0 && is_html_space(s[len(s) - 1]) {
		s = s[:len(s) - 1]
	}
	return s
}

// A tag of a style or of a link and its end tag in what is parsed, -1
// for none (`html_tag_ends`). `text`: how many pieces of text that are
// no white space are before the tag, while the text is read; then
// whether there is one between the two (to the end of the text with no
// end tag).
@(private)
Html_End :: struct {
	open, close, close_end: int,
	text:                   int,
	has_text:               bool,
}

// Where the lines of a block stand: what the innermost open tag with
// an alignment says. `said`: such a tag is open.
@(private)
html_align :: proc(p: ^Parser) -> (align: base.Align, said: bool) {
	#reverse for open in p.html.open {
		if value, has := open.align.?; has {
			return value, true
		}
	}
	return .Left, false
}

// The text of a tag does not show from here: to its end tag after an
// offset of what is parsed, or with none to `block_end`.
@(private)
html_hide :: proc(p: ^Parser, tag: Html_Tag, from, block_end: int) {
	h := &p.html
	h.hidden = tag
	h.hidden_end = block_end
	p.doc.hides = true
	if from < 0 || (h.no_end[tag] > 0 && from >= h.no_end[tag] - 1) {
		return
	}
	if end := html_hidden_end(string(p.bytes), from, tag); end < len(p.bytes) {
		h.hidden_end = end
	} else {
		h.no_end[tag] = from + 1
	}
}

// What starts at an offset of what is parsed is after the tag whose
// text does not show: it shows.
@(private)
html_hidden_to :: proc(p: ^Parser, offset: int) {
	if p.html.hidden != .Unknown && offset >= p.html.hidden_end {
		p.html.hidden = .Unknown
	}
}

// The text of the value of an attribute with its entities as the
// characters that they are. Memory of `allocator`.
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
	// "&#123;" and "&#x7b;" have digits only; a name has letters and
	// digits.
	first := at + 1
	number, hex := false, false
	if first < len(s) && s[first] == '#' {
		number = true
		first += 1
		if first < len(s) && (s[first] == 'x' || s[first] == 'X') {
			hex = true
			first += 1
		}
	}
	for i := first; i < len(s) && i < at + 34; i += 1 {
		switch s[i] {
		case ';':
			return i > first ? i + 1 : at
		case '0' ..= '9':
		case 'a' ..= 'f', 'A' ..= 'F':
			if number && !hex {
				return at
			}
		case 'g' ..= 'z', 'G' ..= 'Z':
			if number {
				return at
			}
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
	switch {
	case !has:
	case same_letters(value, "center"), same_letters(value, "middle"):
		return .Center
	case same_letters(value, "right"):
		return .Right
	case same_letters(value, "left"):
		return .Left
	}
	return nil
}

// The image of an "<img>": one object of the text, as an image of
// Markdown is (`object_open`), for all of its tag. `at`: where the tag
// is in what is parsed, -1 for a tag of no place, and how many bytes
// it has there.
@(private)
html_image :: proc(p: ^Parser, token: Html_Token, at, length: int) {
	// An image ends its "<picture>": its sources are for it only.
	defer html_picture_clear(&p.html)
	src, has := html_attribute(token.attributes, "src")
	if !has || len(src) == 0 || p.object > 0 || !text_open(p) {
		return
	}
	// The "<img>" is the picture of a page that no source is for. The
	// image takes the addresses of the sources.
	own := html_value(strings.trim_space(src))
	light, dark := p.html.picture.light, p.html.picture.dark
	p.html.picture = {}
	switch {
	case light == "":
		light = own
	case dark == "":
		dark = own
	case:
		delete(own)
	}
	if dark == light {
		delete(dark)
		dark = ""
	}
	target := Target {
		address = light,
		dark    = dark,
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
	if p.images != nil && noted(p) && at >= 0 {
		append(p.images, Image_Source{start = at, end = at + length, html = true})
	}
	append_object(p, at, length, len(p.doc.links))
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

// A tag of a style starts or ends its style: false for each other tag.
// An end tag with no start does nothing.
@(private)
html_style :: proc(h: ^Html_State, tag: Html_Tag, open: bool) -> bool {
	if html_tag_style[tag] == {} {
		return false
	}
	count := &h.styles[tag]
	if open && .Code in html_tag_style[tag] && html_tag_style[tag] - h.style != {} {
		h.split = true
	}
	if open {
		// (A count stays at its most: a source of more than 65535 such
		// tags does not end the style.)
		if count^ < max(u16) {
			count^ += 1
		}
	} else if count^ > 0 {
		count^ -= 1
	} else {
		return true
	}
	// Two tags can give one style ("<b><strong>"): the set is of all
	// the tags that are open.
	h.style = {}
	for n, open_tag in h.styles {
		if n > 0 {
			h.style += html_tag_style[open_tag]
		}
	}
	return true
}

// The styles of the tags end where a text ends (`push_block`), at the
// end of a cell, and at the end of a block of HTML (which can end with
// no text open).
@(private)
html_styles_end :: proc(h: ^Html_State) {
	h.styles, h.style, h.split = {}, {}, false
	clear(&h.shown)
	clear(&h.ends)
}

// A tag of a style or of a link in the text of a paragraph, at bytes
// [start, end) of what is parsed, is a mark as the "**" of bold text
// is: with its end tag, the two marks of a pair for an edit
// (`note_mark`), and text (`.Mark`) for a caret from the start of the
// tag to the end of its end tag (`Document.reveal`), the end tag when it
// comes (`html_end_mark`). Of the source: the parser gives no range of
// the element, so its own end tag is looked for in the rest of the
// block, only for the block that the caret is in or that is mapped.
// Not with no text between the two (an item of a list that is only
// "<b></b>"): the marks would be the text of a block that a parse with
// none does not make.
@(private)
html_tag_marks :: proc(p: ^Parser, tag: Html_Tag, start, end: int) {
	if !html_tag_is_mark(tag) {
		return
	}
	reveal, shows := p.reveal.?
	shows &&= !p.in_html
	noted := p.pairs != nil && p.doc.count == p.places_block
	if start < 0 || end <= start || (!noted && !shows) {
		return
	}
	text_end := html_text_end(p, end)
	if !noted && (reveal < start || reveal > text_end) {
		return
	}
	found := html_tag_ends(p, start, text_end)
	if found == nil {
		return
	}
	close, close_end, has_text := found.close, found.close_end, found.has_text
	closed := close >= 0
	to := closed ? close_end : end
	if noted && closed {
		append(p.pairs, Pair{start, end, close, close_end, false, start, to, false, false, .Other})
	}
	if shows && has_text && reveal >= start && reveal <= to && text_open(p) {
		append_mark_lines(p, start, end, reveal)
		if closed {
			append(&p.html.shown, close)
		}
	}
}

// A tag that is a mark of the text as a mark of Markdown is: one of a
// style or of a link.
@(private)
html_tag_is_mark :: proc(tag: Html_Tag) -> bool {
	return tag == .A || html_tag_style[tag] != {}
}

// The end tag at bytes [start, end) of what is parsed shows as text when
// its start tag did (`html_tag_marks`).
@(private)
html_end_mark :: proc(p: ^Parser, start, end: int) {
	for at, i in p.html.shown {
		if at == start {
			unordered_remove(&p.html.shown, i)
			append_mark_lines(p, start, end, p.reveal.?)
			return
		}
	}
}

// The end of the text that the tag that ends at `end` is in: of the cell
// of a table, of the line where the parser has not opened the text yet
// (the first line of an item of a tight list, which has no range of its
// own; its block has that line too), or of the block.
@(private)
html_text_end :: proc(p: ^Parser, end: int) -> int {
	switch {
	case p.in_table:
		return clamp(p.table.source + int(p.edge[1]), end, len(p.bytes))
	case p.cur == nil:
		line_end, _ := line_at(p.bytes, end)
		return line_end
	}
	return break_before(p.bytes, clamp(p.block.source + int(p.block.lines), end, len(p.bytes)))
}

// The tag of a style or of a link that starts at `start`, with its end
// tag: the first one of its name that no start tag of the same name
// before it ends, in the text to `to`. The text from the tag to `to` is
// read one time for all of its tags (`Html_State.ends`).
@(private)
html_tag_ends :: proc(p: ^Parser, start, to: int) -> ^Html_End {
	h := &p.html
	if len(h.ends) == 0 || start < h.ends_from || to != h.ends_to {
		clear(&h.ends)
		h.ends_from, h.ends_to = start, to
		// For each tag, the last of its start tags with no end yet; for
		// each start tag, the one before it of its name.
		last: [Html_Tag]int
		for &i in last {
			i = -1
		}
		before := make([dynamic]int, context.temp_allocator)
		texts := 0
		s := string(p.bytes[start:to])
		at := 0
		for at < len(s) {
			token := html_next(s, &at) or_break
			#partial switch token.kind {
			case .Text:
				if strings.trim_space(s[token.start:token.end]) != "" {
					texts += 1
				}
			case .Open:
				tag := html_tag(token.name)
				// Text that does not show is no text of a tag around it.
				if html_text_is_hidden(tag) && !token.closed {
					at = html_hidden_end(s, at, tag)
					continue
				}
				if html_tag_is_mark(tag) && !token.closed {
					append(&h.ends, Html_End{open = start + token.start, close = -1, close_end = -1, text = texts})
					append(&before, last[tag])
					last[tag] = len(h.ends) - 1
				}
			case .Close:
				tag := html_tag(token.name)
				if i := last[tag]; html_tag_is_mark(tag) && i >= 0 {
					e := &h.ends[i]
					e.close, e.close_end, e.has_text = start + token.start, start + token.end, texts > e.text
					last[tag] = before[i]
				}
			}
		}
		for &e in h.ends {
			if e.close < 0 {
				e.has_text = texts > e.text
			}
		}
	}
	i, found := slice.binary_search_by(h.ends[:], start, proc(e: Html_End, at: int) -> slice.Ordering {return slice.cmp(e.open, at)})
	return found ? &h.ends[i] : nil
}

@(private)
html_link_close :: proc(p: ^Parser) {
	if p.html.linked {
		p.link = 0
		p.html.linked = false
	}
}

// A tag in the text of a paragraph that goes on in the next line can
// have this many bytes; a longer one is no tag.
@(private = "file")
HTML_PENDING_MOST :: 4096

// Raw HTML in the text of a paragraph: the parser gives each tag as a
// piece of its own, between the pieces of the text, and a tag on more
// than one line as a piece for each line.
@(private)
html_inline :: proc(p: ^Parser, text: [^]u8, piece: string) {
	// In the alternative text of an image nothing is text of the block.
	if p.object > 0 {
		return
	}
	h := &p.html
	source := source_offset(p, text)
	// With the lines before of a tag that did not end.
	s := piece
	before := len(h.pending)
	if before > 0 {
		append(&h.pending, piece)
		s = string(h.pending[:])
	}
	// Where an offset of `s` is in what is parsed: the start of the
	// lines before, or a byte of this piece.
	place :: proc(h: ^Html_State, source, before, offset: int) -> int {
		if offset < before {
			return offset == 0 ? h.pending_at : -1
		}
		return source < 0 ? -1 : source + offset - before
	}
	at := 0
	for at < len(s) {
		if h.hidden != .Unknown {
			// To its end tag, with no tags read in its text.
			at = html_hidden_end(s, at, h.hidden)
			if at >= len(s) {
				break
			}
			h.hidden = .Unknown
		}
		token := html_next(s, &at) or_break
		tag := html_tag(token.name)
		#partial switch token.kind {
		case .Text:
			// The start of a tag that goes on in the next line.
			if token.end == len(s) && html_tag_starts(s[token.start:]) && len(s) - token.start <= HTML_PENDING_MOST {
				started := place(h, source, before, token.start)
				rest := strings.clone(s[token.start:], context.temp_allocator)
				clear(&h.pending)
				append(&h.pending, rest)
				h.pending_at = started
				return
			}
		case .Close:
			if tag == .A {
				html_link_close(p)
			} else if html_picture(h, tag, token) {
			} else {
				html_style(h, tag, false)
			}
			if len(h.shown) > 0 {
				html_end_mark(p, place(h, source, before, token.start), place(h, source, before, token.end - 1) + 1)
			}
		case .Open:
			// Before the style starts: the mark has none.
			html_tag_marks(p, tag, place(h, source, before, token.start), place(h, source, before, token.end - 1) + 1)
			if html_style(h, tag, true) || html_picture(h, tag, token) {
				continue
			}
			if html_text_is_hidden(tag) {
				if !token.closed {
					// With no end tag: to the end of the lines of the
					// block that the text is in.
					last := place(h, source, before, token.end - 1)
					html_hide(p, tag, last < 0 ? -1 : last + 1, p.cur != nil ? p.block.source + int(p.block.lines) : len(p.bytes))
				}
				continue
			}
			#partial switch tag {
			case .Br:
				if text_open(p) {
					html_break(p, place(h, source, before, token.start), place(h, source, before, token.end - 1))
					h.broke = true
				}
			case .A:
				html_link_open(p, token)
			case .Img:
				from, to := place(h, source, before, token.start), place(h, source, before, token.end - 1)
				html_image(p, token, from, from >= 0 && to >= from ? to + 1 - from : token.end - token.start)
			}
		}
	}
	clear(&h.pending)
}

@(private)
html_block_start :: proc(p: ^Parser) {
	h := &p.html
	html_hidden_to(p, h.range[0])
	h.outer, h.line = len(h.open), 0
	clear(&h.text)
	clear(&h.lines)
}

// A line of a block of HTML, or the line break after one.
@(private)
html_block_piece :: proc(p: ^Parser, text: [^]u8, s: string, type: Md_Text) {
	if type != .Html {
		return
	}
	if source := source_offset(p, text); source >= 0 {
		append(&p.html.lines, [3]int{len(p.html.text), source, len(s)})
	}
	append(&p.html.text, s)
}

// Where an offset of the text of the block of HTML is in what is
// parsed: in its line, or at the start of the next line for a line
// break. -1 with no lines.
@(private)
html_block_source :: proc(p: ^Parser, offset: int) -> int {
	h := &p.html
	lines := h.lines[:]
	if len(lines) == 0 {
		return -1
	}
	// From the line of the offset before this one; an earlier offset
	// starts again.
	if h.line >= len(lines) || offset < lines[h.line][0] {
		h.line = 0
	}
	for h.line + 1 < len(lines) && offset >= lines[h.line + 1][0] {
		h.line += 1
	}
	line := lines[h.line]
	if offset < line[0] + line[2] {
		return line[1] + max(offset - line[0], 0)
	}
	// The line break after the line.
	return h.line + 1 < len(lines) ? lines[h.line + 1][1] : line[1] + line[2]
}

// What the reader of a block of HTML knows of the run of text that it
// is in.
@(private = "file")
Html_Run :: struct {
	// How many blocks the document had before the block of HTML.
	first:       int,
	// The white space that the text has before its next word, from an
	// offset of the block of HTML to another; -1 for none. It is one
	// space of the text only with a word after it, so no text starts
	// with a space.
	space:       int,
	space_end:   int,
	// The run that is open ended at a tag: the next text starts another
	// one.
	ended:       bool,
	// The line of the source that the open run started at.
	line:        int,
	// Where the last text that the block of HTML put in a block ends, in
	// its text; -1 for none. And how far after it the text is known to
	// have no line break (`html_after_text`).
	text_end:    int,
	no_break:    int,
	// The first "</pre>" after an offset of the block of HTML that a
	// "<pre>" looked for (`html_pre`), and that offset: a later "<pre>"
	// before it finds the same one, with no second search. -1: none yet.
	pre_from:    int,
	pre_close:   int,
	// An offset with no "</table>" after it (`html_table`), -1 for none.
	table_none:  int,
	// The block of HTML shows as its source (the caret is in it): its
	// tags are read for what they say of the blocks after it, and no
	// text of it is made.
	source:      bool,
}

// The white space that waits becomes one space of the text, for the
// bytes of the source to `end`. Not at the start of a text or of a line
// of it, and not after a space.
@(private = "file")
html_space :: proc(p: ^Parser, run: ^Html_Run, end: int) {
	from := run.space
	run.space = -1
	if from < 0 || p.cur == nil {
		return
	}
	n := len(p.cur.bytes)
	if n == 0 || p.cur.bytes[n - 1] == '\n' || p.cur.bytes[n - 1] == ' ' {
		return
	}
	source, length := -1, end - from
	if p.places != nil {
		source = html_block_source(p, from)
		if to := html_block_source(p, end); source >= 0 && to > source {
			length = to - source
		}
	}
	append_text(p, " ", source, length, whole = true)
}

// A run of text ends at a tag: the white space after its last word is
// no text.
@(private = "file")
html_run_end :: proc(p: ^Parser, run: ^Html_Run) {
	run.space = -1
	run.ended = p.cur != nil
}

// Text or an image at an offset of the block of HTML: it goes on in the
// run that is open, or it starts a paragraph or a heading. False where
// no text goes.
@(private = "file")
html_run_text :: proc(p: ^Parser, run: ^Html_Run, offset: int) -> bool {
	if run.source {
		return false
	}
	// What comes at the offset goes in the block that is open.
	run.text_end = max(run.text_end, offset + 1)
	if p.cur != nil && !run.ended {
		return true
	}
	h := &p.html
	line := max(html_block_source(p, offset), 0)
	line = line_start(p.bytes, line)
	if p.cur != nil {
		run.ended = false
		// A later run of the same line of the source goes on in the
		// block of the run before it, after a line break: a block has
		// lines of its own.
		if line <= run.line {
			append_text(p, "\n", line_break = true)
			return true
		}
		// The block before has the lines to this one. The tags of a
		// style that are open go on in the next run.
		p.block.lines = u32(max(line - p.block.source, 0))
		styles, style := h.styles, h.style
		close_text(p)
		h.styles, h.style = styles, style
	}
	if p.in_table {
		return false
	}
	level := 0
	#reverse for open in h.open {
		if level = html_level(open.tag); level > 0 {
			break
		}
	}
	later := html_place_block(p, run, line)
	open_text(p, level > 0 ? .Heading : .Paragraph, level)
	html_made_block(p, &p.block, later)
	// A new run: the next text on its line goes on in it.
	run.ended = false
	run.line = line
	return true
}

// Where the next block that a block of HTML makes starts: the first one
// has the lines of the block of HTML from its start, as each block has
// what the parser says; a later one starts at its own line. True for a
// later one.
@(private = "file")
html_place_block :: proc(p: ^Parser, run: ^Html_Run, line: int) -> (later: bool) {
	h := &p.html
	later = p.doc.count > run.first
	if later {
		p.at, p.at_known, p.at_depth = line, true, p.open
	} else if !p.at_known {
		p.at, p.at_known, p.at_depth = h.range[0], true, p.open
	}
	p.at_end, p.at_end_known = h.range[1], true
	p.first_line, p.line_waits = false, false
	return
}

// What a block that a block of HTML made says of it: it has two shapes
// (it shows as the source of the HTML at the caret), the caret in it is
// in the block of HTML, and the tags of its own block of HTML are in the
// lines of the first block; a later one does not have them.
@(private = "file")
html_made_block :: proc(p: ^Parser, b: ^Block, later: bool) {
	b.two_shapes = true
	html_note_block(p)
	b.inside = later || html_outer_says(&p.html)
}

// One piece of the text of the block of HTML, from `i` to `limit` at the
// most: an entity as its character, or the text to the next "&" or line
// break (and with `to_space`, to the next white space). A piece is on
// one line: the lines of the source can have more bytes before them
// than the text has (the marks of a quote). Returns where the next piece
// starts.
@(private = "file")
html_text_piece :: proc(p: ^Parser, s: string, i, limit: int, to_space: bool) -> int {
	source := p.places != nil ? html_block_source(p, i) : -1
	if end := html_entity_end(s[:limit], i); end > i {
		append_entity(p, s[i:end], source)
		return end
	}
	end := i + 1
	for end < limit && s[end] != '&' && s[end] != '\n' && !(to_space && is_html_space(s[end])) {
		end += 1
	}
	append_text(p, s[i:end], source, end - i)
	return end
}

// A block that a tag of a block of HTML made ends with the line of the
// end of the tag (`end`, an offset of the text of the block of HTML): the
// lines after it are of the next blocks.
@(private = "file")
html_block_ends :: proc(p: ^Parser, b: ^Block, end: int) {
	if at := html_block_source(p, max(end - 1, 0)); at >= 0 {
		_, next := line_at(p.bytes, min(at, len(p.bytes)))
		b.lines = u32(max(min(next, b.source + int(b.lines)) - b.source, 0))
	}
}

// True when only white space is before an offset on its line of the
// block of HTML.
@(private = "file")
html_starts_line :: proc(s: string, at: int) -> bool {
	for i := at - 1; i >= 0 && s[i] != '\n' && s[i] != '\r'; i -= 1 {
		if !is_html_space(s[i]) {
			return false
		}
	}
	return true
}

// True when only white space is after an offset on its line.
@(private = "file")
html_ends_line :: proc(s: string, at: int) -> bool {
	for i := at; i < len(s) && s[i] != '\n' && s[i] != '\r'; i += 1 {
		if !is_html_space(s[i]) {
			return false
		}
	}
	return true
}

// An "<hr>" alone on its line is a rule (`Block_Kind.Rule`). Next to
// text it is no block, as each block has lines of its own.
@(private = "file")
html_rule :: proc(p: ^Parser, run: ^Html_Run, token: Html_Token, s: string) {
	if run.source || p.in_table || !html_starts_line(s, token.start) || !html_ends_line(s, token.end) {
		return
	}
	line := html_split(p, run, token.start)
	later := html_place_block(p, run, line)
	b := start_block(p, .Rule)
	html_made_block(p, &b, later)
	html_block_ends(p, &b, token.end)
	add_block(p, b)
	run.line = line
}

// A "<pre>" whose start tag starts its line and whose end tag ends its
// line is a code block (`Block_Kind.Code`): its text as it is, with its
// spaces and line breaks, its entities as their characters, and no tags
// (a "<br>" is a line break). The language is the one of `lang`, or of
// a "<code class="language-x">" in it. The line break right after the
// start tag is no text of it, as in a browser, and nor is the one before
// the end tag: it is left out of the source that is read, so no piece
// of the text maps past the end of the text. Another "<pre>" is a plain tag (false). `at`: where the
// text of the block of HTML goes on, after the end tag.
@(private = "file")
html_pre :: proc(p: ^Parser, run: ^Html_Run, token: Html_Token, s: string, at: ^int) -> bool {
	if run.source || p.in_table || !html_starts_line(s, token.start) {
		return false
	}
	// A "<pre>" whose end tag has text after it on its line is a plain
	// tag, and the next "<pre>" before that end tag finds it again.
	if run.pre_from < 0 || at^ < run.pre_from || at^ > run.pre_close {
		run.pre_from, run.pre_close = at^, html_hidden_end(s, at^, .Pre)
	}
	close := run.pre_close
	close_end := close
	if close < len(s) {
		close_end = close + strings.index_byte(s[close:], '>') + 1
		if close_end <= close || !html_ends_line(s, close_end) {
			return false
		}
	}
	// A paragraph or a heading ends where the code starts.
	html_close_text_tags(&p.html)
	lang, _ := html_attribute(token.attributes, "lang")
	language := html_value(lang, context.temp_allocator)
	text_at := at^
	if text_at < close && s[text_at] == '\r' {
		text_at += 1
	}
	if text_at < close && s[text_at] == '\n' {
		text_at += 1
	}
	// The last line break is the end of the block, not a line of it.
	text_end := close
	if text_end > text_at && s[text_end - 1] == '\n' {
		text_end -= 1
		if text_end > text_at && s[text_end - 1] == '\r' {
			text_end -= 1
		}
	}
	line := html_split(p, run, token.start)
	later := html_place_block(p, run, line)
	p.block = start_block(p, .Code)
	html_made_block(p, &p.block, later)
	p.cur = &p.text
	inner := s[:text_end]
	for i := text_at; i < text_end; {
		t := html_next(inner, &i) or_break
		switch t.kind {
		case .Text:
			for j := t.start; j < t.end; {
				if inner[j] != '\n' {
					j = html_text_piece(p, inner, j, t.end, false)
					continue
				}
				// A line break: its bytes in the source, from the end of
				// its line to the start of the text of the next line.
				source, length := -1, 1
				if p.places != nil {
					source, length = html_break_source(p, j)
				}
				append_text(p, "\n", source, length)
				j += 1
			}
		case .Open:
			tag := html_tag(t.name)
			if html_text_is_hidden(tag) && !t.closed {
				// Its text does not show: on at its end tag. With none
				// in the code, also not in the blocks after it, to its
				// end tag (`html_hide`), as in the other text of HTML.
				i = html_hidden_end(inner, i, tag)
				if i >= len(inner) {
					html_hide(p, tag, html_block_source(p, t.end - 1) + 1, p.html.range[1])
				}
				continue
			}
			#partial switch tag {
			case .Br:
				append_text(p, "\n", line_break = true)
			case .Code:
				if class, has := html_attribute(t.attributes, "class"); has && language == "" {
					names := html_value(class, context.temp_allocator)
					for name in strings.fields_iterator(&names) {
						if strings.has_prefix(name, "language-") {
							language = name[len("language-"):]
							break
						}
					}
				}
			}
		case .Close, .Comment:
		}
	}
	if language != "" {
		p.block.language = strings.clone(language)
	}
	html_block_ends(p, &p.block, close_end)
	push_block(p)
	run.line = line
	run.text_end = close_end
	at^ = close_end
	return true
}

// A "<table>" whose start tag starts its line and whose end tag ends its
// line, in the same block of HTML, is a table (`Block_Kind.Table`), as
// the web page shows it: a row for each "<tr>", a cell for each "<td>"
// or "<th>", and the first row the header (the table of the document
// has one). A cell has the text, the styles, the links, the pictures,
// and the line breaks of its tags; a tag of a block in it ("<p>",
// "<div>") starts a line. `align` on a cell aligns its column (the
// first cell of the column that has one). `colspan` and `rowspan` give
// empty cells after the cell and below it, so the text stays in its
// column; the cells are not joined. Text out of the cells (a
// "<caption>") does not show. The edge of a cell is the source between
// its tags, for a click in it; the table is edited as its HTML, never
// as Markdown (`two_shapes`, `markdown_table`). A table in a cell, or
// an end tag in a later block of HTML (an empty line in the table),
// leaves the tags plain (false).
@(private = "file")
html_table :: proc(p: ^Parser, run: ^Html_Run, token: Html_Token, s: string, at: ^int) -> bool {
	if run.source || p.in_table || !html_starts_line(s, token.start) {
		return false
	}
	// Its "</table>", read as tags are (not in a comment, a value, or
	// the text of a "<script>"); a "<table>" before it is a table in a
	// cell. With no "</table>" after an offset, none of the "<table>"
	// tags after it has one (`Html_Run.table_none`), so a block of many
	// is read one time.
	if run.table_none >= 0 && at^ >= run.table_none {
		return false
	}
	close, close_end := -1, -1
	for i := at^; i < len(s); {
		tag_token := html_next(s, &i) or_break
		if tag_token.kind != .Open && tag_token.kind != .Close {
			continue
		}
		tag := html_tag(tag_token.name)
		if tag_token.kind == .Open && html_text_is_hidden(tag) && !tag_token.closed {
			i = html_hidden_end(s, i, tag)
		} else if tag == .Table {
			if tag_token.kind == .Open {
				return false
			}
			close, close_end = tag_token.start, tag_token.end
			break
		}
	}
	if close < 0 {
		run.table_none = at^
		return false
	}
	if !html_ends_line(s, close_end) {
		return false
	}
	html_close_text_tags(&p.html)
	line := html_split(p, run, token.start)
	run.space = -1
	t := Html_Table {
		rows     = make([dynamic]Html_Row, context.temp_allocator),
		down     = make([dynamic]int, context.temp_allocator),
		reserved = make([dynamic]int, context.temp_allocator),
	}
	p.in_table = true
	inner := s[:close]
	for i := at^; i < close; {
		token := html_next(inner, &i) or_break
		switch token.kind {
		case .Comment:
		case .Text:
			if p.cur != &p.cell {
				continue
			}
			for j := token.start; j < token.end; {
				if is_html_space(inner[j]) {
					if run.space < 0 {
						run.space = j
					}
					j += 1
					run.space_end = j
					continue
				}
				html_cell_line(p, &t)
				html_space(p, run, run.space_end)
				j = html_text_piece(p, inner, j, token.end, true)
			}
		case .Open:
			tag := html_tag(token.name)
			if html_text_is_hidden(tag) && !token.closed {
				i = html_hidden_end(inner, i, tag)
				continue
			}
			#partial switch tag {
			case .Tr:
				html_cell_end(p, &t, token.start)
				html_row_end(p, &t)
				html_row_start(p, &t)
			case .Td, .Th:
				html_cell_end(p, &t, token.start)
				html_cell_start(p, &t, token)
				run.space = -1
			case:
				if p.cur != &p.cell {
					break
				}
				// The space before a link or a style is no text of it.
				if html_tag_is_mark(tag) {
					html_cell_line(p, &t)
					html_space(p, run, run.space_end)
				}
				if html_style(&p.html, tag, true) || html_picture(&p.html, tag, token) {
					break
				}
				from, last := html_block_source(p, token.start), html_block_source(p, token.end - 1)
				if tag == .A {
					html_cell_line(p, &t)
					html_space(p, run, run.space_end)
					html_link_open(p, token)
				} else if tag == .Img {
					html_cell_line(p, &t)
					html_space(p, run, run.space_end)
					html_image(p, token, from, last + 1 - from)
				} else if tag == .Br {
					t.line = nil
					html_break(p, from, last)
					run.space = -1
				} else if html_is_block(tag) {
					html_block_line(p, &t, run, from, last)
				}
			}
		case .Close:
			tag := html_tag(token.name)
			#partial switch tag {
			case .Td, .Th, .Thead, .Tbody, .Tfoot:
				html_cell_end(p, &t, token.start)
			case .Tr:
				html_cell_end(p, &t, token.start)
				html_row_end(p, &t)
			case .A:
				html_link_close(p)
			case:
				if html_is_block(tag) && p.cur == &p.cell {
					html_block_line(p, &t, run, html_block_source(p, token.start), html_block_source(p, token.end - 1))
				} else if !html_style(&p.html, tag, false) {
					html_picture(&p.html, tag, token)
				}
			}
		}
	}
	html_cell_end(p, &t, close)
	html_row_end(p, &t)
	run.space = -1
	p.in_table = false
	// A picture in a cell marks the table that the parser has open
	// (`append_object`): this one.
	defer p.table.pictured = false
	if t.columns == 0 {
		return false
	}
	later := html_place_block(p, run, line)
	b := start_block(p, .Table)
	html_made_block(p, &b, later)
	b.columns = t.columns
	b.pictured = p.table.pictured
	// The rows that are in the limit of cells (`max_cells`), the ones
	// that the table keeps.
	kept := min(len(t.rows), p.max_cells / t.columns)
	cells := make([dynamic]Text, 0, t.columns * kept)
	edges := make([dynamic]Cell_Edge, 0, t.columns * kept)
	aligns := make([]base.Align, t.columns)
	known := make([]bool, t.columns, context.temp_allocator)
	if kept < len(t.rows) || t.full {
		p.doc.cells_cut = true
	}
	// The text of the rows that are cut, and its places: from the first
	// of them on, the places are of no cell.
	for &row in t.rows[kept:] {
		for &cell in row {
			if cell.from >= 0 && p.places != nil {
				resize(p.places, min(len(p.places), cell.places[0]))
			}
			text_destroy(&cell.text)
		}
	}
	for row in t.rows[:kept] {
		for column in 0 ..< t.columns {
			cell := column < len(row) ? row[column] : Html_Cell{from = -1, to = -1}
			if cell.from >= b.source && cell.to >= cell.from {
				append(&edges, Cell_Edge{u32(cell.from - b.source), u32(cell.to - b.source)})
			} else {
				// A cell with no source of its own: a place at the end of
				// the one before it.
				end := len(edges) > 0 ? edges[len(edges) - 1][1] : 0
				append(&edges, Cell_Edge{MISSING | end, end})
			}
			// The pieces of its text are of this cell of the table.
			if p.places != nil {
				for &place in p.places^[cell.places[0]:cell.places[1]] {
					place.cell = len(cells)
				}
			}
			append(&cells, cell.text)
			if align, has := cell.align.?; has && !known[column] {
				aligns[column], known[column] = align == .Left ? .Force_Left : align, true
			}
		}
	}
	b.cells, b.aligns, b.edges = cells[:], aligns, edges[:]
	p.doc.cells_most = max(p.doc.cells_most, len(b.cells))
	html_block_ends(p, &b, close_end)
	add_block(p, b)
	run.line = line
	run.text_end = close_end
	at^ = close_end
	return true
}

@(private = "file")
Html_Table :: struct {
	rows:    [dynamic]Html_Row,
	// For each column: how many rows below a cell of `rowspan` still
	// have an empty cell there, and the columns where that is more than
	// 0 (some of them 0 already, until a row ends): the end of a row
	// looks at these only, not at all columns.
	down:     [dynamic]int,
	reserved: [dynamic]int,
	// The last row is open: a cell after it is in it, not in a new row.
	row_open: bool,
	// The cells made so far, empty ones too, and that they are as many
	// as a table can have (`max_cells`): the cells after that are cut
	// (their text is read and dropped), with no memory for them.
	made:     int,
	full:     bool,
	// A tag of a block came in the text of the cell (its source): the
	// next text of the cell starts on a new line (`html_cell_line`).
	line:     Maybe([2]int),
	// The most cells of a row, and the cell that is open in the last row
	// (-1 for a cell that is cut, whose places start at `cut_places`).
	columns:    int,
	cell:       int,
	cut_places: int,
}

@(private = "file")
Html_Row :: [dynamic]Html_Cell

@(private = "file")
Html_Cell :: struct {
	text:     Text,
	align:    Maybe(base.Align),
	// The source between its start tag and the tag that ends it, -1
	// for none.
	from, to: int,
	// Its pieces in `Parser.places`.
	places:   [2]int,
}

// A "<td>" or a "<th>": its cell, with the empty cells of its `colspan`
// after it and of its `rowspan` below it.
@(private = "file")
html_cell_start :: proc(p: ^Parser, t: ^Html_Table, token: Html_Token) {
	if !t.row_open {
		html_row_start(p, t)
	}
	t.line = nil
	t.cell = -1
	t.cut_places = p.places != nil ? len(p.places) : 0
	p.cur = &p.cell
	if !t.row_open {
		return
	}
	row := &t.rows[len(t.rows) - 1]
	// The cells that a "rowspan" above covers come first.
	html_cells_down(p, t, row)
	first := p.places != nil ? len(p.places) : 0
	if !html_cell_add(p, t, row, Html_Cell{from = html_block_source(p, token.end), to = -1, align = html_align_of(token.attributes), places = {first, first}}) {
		return
	}
	column, span, down := len(row) - 1, html_count(token, "colspan"), html_count(token, "rowspan") - 1
	t.cell = column
	for len(t.down) < column + span {
		append(&t.down, 0)
	}
	for c in column ..< column + span {
		if c > column && !html_cell_add(p, t, row, Html_Cell{from = -1, to = -1}) {
			break
		}
		if t.down[c] == 0 && down > 0 {
			append(&t.reserved, c)
		}
		t.down[c] = max(t.down[c], down)
	}
}

// A new row, if the table can have more cells.
@(private = "file")
html_row_start :: proc(p: ^Parser, t: ^Html_Table) {
	if !t.full {
		append(&t.rows, make(Html_Row, context.temp_allocator))
		t.row_open = true
	}
}

// A cell at the end of a row, false when the table has as many cells as
// it can have.
@(private = "file")
html_cell_add :: proc(p: ^Parser, t: ^Html_Table, row: ^Html_Row, cell: Html_Cell) -> bool {
	if t.made >= p.max_cells {
		t.full = true
		return false
	}
	append(row, cell)
	t.made += 1
	return true
}

// The end of the cell that is open: its text, and the end of its source.
@(private = "file")
html_cell_end :: proc(p: ^Parser, t: ^Html_Table, end: int) {
	if p.cur != &p.cell {
		return
	}
	p.cur = nil
	html_link_close(p)
	html_styles_end(&p.html)
	html_picture_clear(&p.html)
	if t.cell < 0 {
		// A cell that is cut: no text, and no places.
		cut := text_make(&p.cell)
		text_destroy(&cut)
		if p.places != nil {
			resize(p.places, t.cut_places)
		}
		return
	}
	row := &t.rows[len(t.rows) - 1]
	cell := &row[t.cell]
	cell.text = text_make(&p.cell)
	cell.places[1] = p.places != nil ? len(p.places) : 0
	if to := html_block_source(p, end); to >= cell.from {
		cell.to = to
	}
	html_cells_down(p, t, row)
	t.columns = max(t.columns, len(row))
}

// The end of a row ("</tr>", or a "<tr>" or the end of the table after
// it): the cells of a "rowspan" above it that no cell of the row came
// to are in it too, so a row with only such cells is a row. A row with
// no cells at all ("<tr></tr>") is none, as a browser shows it with no
// height.
@(private = "file")
html_row_end :: proc(p: ^Parser, t: ^Html_Table) {
	if !t.row_open {
		return
	}
	t.row_open = false
	row := &t.rows[len(t.rows) - 1]
	last, kept := -1, 0
	for c in t.reserved {
		if c >= len(row) && t.down[c] > 0 {
			t.down[c] -= 1
			last = max(last, c)
		}
		if t.down[c] > 0 {
			t.reserved[kept] = c
			kept += 1
		}
	}
	resize(&t.reserved, kept)
	for len(row) <= last && html_cell_add(p, t, row, Html_Cell{from = -1, to = -1}) {
	}
	if len(row) == 0 {
		pop(&t.rows)
	}
	t.columns = max(t.columns, len(row))
}

// A start or an end tag of a block in a cell ("<p>", "</div>"): the text
// after it is on a new line, with the tag as the source of the break.
@(private = "file")
html_block_line :: proc(p: ^Parser, t: ^Html_Table, run: ^Html_Run, from, last: int) {
	if t.line == nil {
		t.line = [2]int{from, last}
	}
	run.space = -1
}

// Before text or an object of a cell: the line break of a tag of a block
// before it, if the cell has text before the tag and that text does not
// end its line already. So "<p>one</p>two" is two lines and "<p>one</p>"
// is one, with no empty line at its end.
@(private = "file")
html_cell_line :: proc(p: ^Parser, t: ^Html_Table) {
	tag, has := t.line.?
	if !has {
		return
	}
	t.line = nil
	if n := len(p.cell.bytes); n > 0 && p.cell.bytes[n - 1] != '\n' {
		html_break(p, tag[0], tag[1])
	}
}

// The empty cells of a row where a cell above it has a "rowspan".
@(private = "file")
html_cells_down :: proc(p: ^Parser, t: ^Html_Table, row: ^Html_Row) {
	for len(row) < len(t.down) && t.down[len(row)] > 0 {
		t.down[len(row)] -= 1
		if !html_cell_add(p, t, row, Html_Cell{from = -1, to = -1}) {
			break
		}
	}
}

// The line break of a "<br>" whose first and last bytes are at `from`
// and `last` of the source (-1 for none): the tag is the source of the
// break, so an offset after it is on the new line (the caret after a
// Return in a cell of a table).
@(private = "file")
html_break :: proc(p: ^Parser, from, last: int) {
	if from >= 0 && last >= from {
		append_text(p, "\n", from, last + 1 - from, line_break = true, whole = true)
	} else {
		append_text(p, "\n", line_break = true)
	}
}

// The number of a "colspan" or a "rowspan": 1 to 100, 1 for none.
@(private = "file")
html_count :: proc(token: Html_Token, name: string) -> int {
	value, has := html_attribute(token.attributes, name)
	if !has {
		return 1
	}
	n, ok := strconv.parse_int(strings.trim_space(value), 10)
	return ok ? clamp(n, 1, 100) : 1
}

// The bytes of the source of a line break of the text of the block of
// HTML: from the end of its line (a "\r" of CRLF too) to the start of
// the text of the next line (after the marks of a quote).
@(private = "file")
html_break_source :: proc(p: ^Parser, offset: int) -> (source, length: int) {
	if html_block_source(p, offset) < 0 {
		return -1, 1
	}
	h := &p.html
	line := h.lines[h.line]
	source = line[1] + line[2]
	to := h.line + 1 < len(h.lines) ? h.lines[h.line + 1][1] : source + 1
	return source, max(to - source, 1)
}

// The block of HTML of the block that is open, for the caret.
@(private = "file")
html_note_block :: proc(p: ^Parser) {
	note_source_range(p, p.html.range[0], p.html.range[1])
}

// A block of HTML as its source: one block with each line of it as it
// is, in the card and the font of a code block (`Shape.card`). Each byte of the text is the byte of the
// source, so a caret in it changes the HTML as text.
@(private = "file")
html_source_block :: proc(p: ^Parser, reveal: int) {
	h := &p.html
	if len(h.lines) == 0 || p.in_table {
		return
	}
	close_text(p)
	if !p.at_known {
		p.at, p.at_known, p.at_depth = h.range[0], true, p.open
	}
	p.at_end, p.at_end_known = h.range[1], true
	p.first_line, p.line_waits = false, false
	// The source is no title of a "<details>" (an editor shows each
	// one open).
	if p.alert.kind == .Details {
		p.alert.waits = false
	}
	open_text(p, .Paragraph)
	p.block.two_shapes, p.block.html_source = true, true
	p.block.card = true
	// The source shows also when a tag in it hides the text after it
	// (a `<script>` with no end in the block): it is no hidden block.
	p.html.drops = false
	// Its lines stand at the left, also in a tag that says another
	// place: it is the source.
	p.block.align = .Left
	p.block.inside = html_outer_says(h)
	html_note_block(p)
	for line, i in h.lines {
		if i > 0 {
			append_text(p, "\n", line_break = true)
		}
		if line[2] > 0 {
			append_text(p, string(h.text[line[0]:line[0] + line[2]]), p.places != nil ? line[1] : -1, line[2])
		}
	}
	close_text(p)
	p.doc.reveal = reveal
}

// True when a tag that was open before the block of HTML says where
// the lines of a block stand.
@(private = "file")
html_outer_says :: proc(h: ^Html_State) -> bool {
	for open in h.open[:min(h.outer, len(h.open))] {
		if _, has := open.align.?; has {
			return true
		}
	}
	return false
}

// The text of a block of HTML that the parser read: its runs of text
// become paragraphs and headings of the document.
@(private)
html_block_end :: proc(p: ^Parser) {
	h := &p.html
	s := string(h.text[:])
	run := Html_Run {
		first     = p.doc.count,
		space     = -1,
		text_end  = -1,
		pre_from  = -1,
		pre_close = -1,
		table_none = -1,
	}
	// With the caret in the block of HTML (in Edit Mode, where marks
	// show at the caret), it shows as its source.
	reveal, shows := p.reveal.?
	run.source = shows && reveal >= h.range[0] && reveal <= h.range[1] && h.hidden == .Unknown && len(h.lines) > 0
	at := 0
	for {
		if h.hidden != .Unknown {
			// To its end tag, with no tags read in its text.
			at = html_hidden_end(s, at, h.hidden)
			if at >= len(s) {
				break
			}
			h.hidden = .Unknown
		}
		token := html_next(s, &at) or_break
		tag := html_tag(token.name)
		switch token.kind {
		case .Comment:
		case .Text:
			for i := token.start; i < token.end; {
				if is_html_space(s[i]) {
					if run.space < 0 {
						run.space = i
					}
					i += 1
					run.space_end = i
					continue
				}
				if !html_run_text(p, &run, i) {
					break
				}
				html_space(p, &run, run.space_end)
				i = html_text_piece(p, s, i, token.end, true)
				run.text_end = i
			}
		case .Open:
			switch {
			case html_picture(h, tag, token):
			case html_text_is_hidden(tag):
				if !token.closed {
					// With no end tag: to the end of this block of HTML.
					html_hide(p, tag, html_block_source(p, token.end - 1) + 1, h.range[1])
				}
			case tag == .Pre && html_pre(p, &run, token, s, &at):
			case tag == .Table && html_table(p, &run, token, s, &at):
			case html_is_block(tag):
				html_run_end(p, &run)
				// A paragraph or a heading ends where the next block
				// starts, with no end tag too.
				html_close_text_tags(h)
				if tag == .Hr {
					html_rule(p, &run, token, s)
				} else if !token.closed {
					align := html_align_of(token.attributes)
					append(&h.open, Html_Open{tag = tag, align = tag == .Center ? base.Align.Center : align})
					if kind := html_container(tag); kind != .None {
						html_container_open(p, &run, token, s, at, kind)
					}
				}
			case run.source:
				// Only the tags that say something of later blocks.
			case tag == .Br:
				// Also at the start of a text: an empty line, as in a
				// browser.
				if html_run_text(p, &run, token.start) {
					append_text(p, "\n", line_break = true)
					run.space = -1
				}
			case html_tag_is_mark(tag):
				// The space before a link or a style is no text of it.
				if !run.ended {
					html_space(p, &run, run.space_end)
				}
				if tag == .A {
					html_link_open(p, token)
				} else {
					html_style(h, tag, true)
				}
			case tag == .Img:
				if html_run_text(p, &run, token.start) {
					html_space(p, &run, run.space_end)
					// A tag on more than one line has more bytes in the
					// source than here: the line breaks as they are, and
					// the marks of a quote at the start of a line.
					from := html_block_source(p, token.start)
					html_image(p, token, from, html_block_source(p, token.end - 1) + 1 - from)
				}
			}
		case .Close:
			switch {
			case html_picture(h, tag, token):
			case html_is_block(tag):
				html_run_end(p, &run)
				#partial switch tag {
				case .Summary:
					// An empty "<summary>" is a title with no text, not
					// the next block.
					if p.alert.waits && p.alert.kind == .Details && html_run_text(p, &run, token.start) {
						html_run_end(p, &run)
					}
				}
				// To the tag that it ends, with the tags in that one;
				// nothing for an end tag with no start. As in a browser,
				// the containers whose start tags go end too ("</div>"
				// ends a "<blockquote>" that is open in the "<div>").
				#reverse for open, i in h.open {
					if open.tag == tag {
						// A container that a Markdown container in it keeps
						// open keeps its start tag, for a later end tag.
						keep := p.in_table ? 0 : html_containers_close(p, h.open[i:])
						resize(&h.open, keep > 0 ? i + keep : i)
						break
					}
				}
			case tag == .A:
				html_link_close(p)
			case:
				html_style(h, tag, false)
			}
		}
		// A tag that put something in a block (a picture, a line break,
		// a title with no text) is in it to its end, which can be on a
		// later line. Not text, whose end is its last word
		// (`html_block_end`, `.Text`), not the white space after it.
		if token.kind != .Text && run.text_end > token.start {
			run.text_end = max(run.text_end, token.end)
		}
	}
	html_run_end(p, &run)
	html_link_close(p)
	html_styles_end(h)
	close_text(p)
	if run.source {
		html_source_block(p, reveal)
	}
	// A paragraph and a heading do not go on after their block of HTML:
	// the Markdown after it is other blocks.
	html_close_text_tags(h)
}

// The container of a tag of raw HTML (`HTML_BITS`), or none.
@(private = "file")
html_container :: proc(tag: Html_Tag) -> Nest_Kind {
	#partial switch tag {
	case .Details:
		return .Details
	case .Blockquote:
		return .Html_Quote
	}
	return .None
}

// The text of the block of HTML before an offset ends: the run that is
// open, and the block that is open, with its lines to the line of the
// offset (`html_run_text`), not the lines after it.
@(private = "file")
html_split :: proc(p: ^Parser, run: ^Html_Run, offset: int) -> int {
	html_run_end(p, run)
	line := line_start(p.bytes, max(html_block_source(p, offset), 0))
	if p.cur != nil {
		p.block.lines = u32(max(line - p.block.source, 0))
	}
	close_text(p)
	return line
}

// A "<details>" or a "<blockquote>" starts a container of its kind
// (`html_container`): the Markdown blocks and the HTML after it are in it
// to its end tag (`html_container_close`). Not in a table, after text on
// its line (each block has lines of its own: the new one would start
// where that text does), and past the containers that a block knows the
// kinds of (`NEST_MOST`): there it is a plain tag (`Html_Open.flat`).
// A "<details>" folds as an alert does: closed, or open with the
// attribute `open`. Its first block is its title (`Marker.Alert`,
// `Alert_Kind.Details`), the text of its "<summary>"; with no "<summary>"
// after the tag, a title with no text of its own at the line of the tag,
// which shows the word of the host ("Details").
@(private = "file")
html_container_open :: proc(p: ^Parser, run: ^Html_Run, token: Html_Token, s: string, at: int, kind: Nest_Kind) {
	if p.in_table || len(p.nest) >= NEST_MOST || html_after_text(p, run, s, token.start) {
		p.html.open[len(p.html.open) - 1].flat = true
		return
	}
	html_split(p, run, token.start)
	nest_push(p, kind)
	if kind != .Details {
		return
	}
	_, open := html_attribute(token.attributes, "open")
	p.alert = {kind = .Details, fold = open ? .Open : .Closed, waits = true}
	next := s[at:]
	at := 0
	ended := true
	for {
		t := html_next(next, &at) or_break
		if t.kind == .Comment || (t.kind == .Text && strings.trim_space(next[t.start:t.end]) == "") {
			continue
		}
		if t.kind == .Open && html_tag(t.name) == .Summary {
			return
		}
		ended = false
		break
	}
	// The block of HTML ends after the tag (an empty line before its
	// "<summary>"): the source after it says if a "<summary>" comes.
	if ended && html_summary_next(p.bytes, p.html.range[1]) {
		return
	}
	if html_run_text(p, run, token.start) {
		html_run_end(p, run)
	}
}

// True when the next text of the source from an offset, past white
// space and the marks of quotes, is a "<summary>" tag.
@(private = "file")
html_summary_next :: proc(source: []u8, from: int) -> bool {
	i := from
	for i < len(source) && (is_html_space(source[i]) || source[i] == '>') {
		i += 1
	}
	TAG :: "<summary"
	if i + len(TAG) >= len(source) || !same_letters(string(source[i:i + len(TAG)]), TAG) {
		return false
	}
	after := source[i + len(TAG)]
	return after == '>' || after == '/' || is_html_space(after)
}

// True when the text of the block that is open is on the line of an
// offset of the text of the block of HTML: no line break between the
// two. What was looked at is not looked at again (`Html_Run.no_break`),
// so many tags on one long line take one pass over it.
@(private = "file")
html_after_text :: proc(p: ^Parser, run: ^Html_Run, s: string, offset: int) -> bool {
	if p.cur == nil || run.text_end < 0 {
		return false
	}
	from := max(run.text_end, run.no_break)
	for i in from ..< offset {
		if s[i] == '\n' || s[i] == '\r' {
			return false
		}
	}
	run.no_break = offset
	return true
}

// An end tag ends the inner container when it is one of its kind: not
// one that a Markdown container in it still has open, and none for an
// end tag with no start. With the text of a block open, it ends with
// that block: the text after it on its line goes on in the block
// (`html_containers_ended`).
@(private = "file")
html_container_close :: proc(p: ^Parser, kind: Nest_Kind) -> bool {
	top := len(p.nest) - 1 - p.html.ending
	if top < 0 || p.nest[top].kind != kind {
		return false
	}
	if p.cur != nil {
		p.html.ending += 1
		return true
	}
	html_container_pop(p)
	return true
}

// Ends the containers of some start tags that go from `h.open` (the
// ones that are no plain tags), from the inner one out: not past a
// Markdown container that is open in them. Returns how many of the
// start tags stay: to the last one whose container stays open, 0 when
// all of them end.
@(private = "file")
html_containers_close :: proc(p: ^Parser, opens: []Html_Open) -> (keep: int) {
	n := 0
	for open in opens {
		n += int(!open.flat && html_container(open.tag) != .None)
	}
	for ; n > 0; n -= 1 {
		top := len(p.nest) - 1 - p.html.ending
		if top < 0 || !nest_is_html(p.nest[top].kind) || !html_container_close(p, p.nest[top].kind) {
			break
		}
	}
	// The start tag of the n-th container from the outer one.
	for open, i in opens {
		if n == 0 {
			break
		}
		if !open.flat && html_container(open.tag) != .None {
			n -= 1
			keep = i + 1
		}
	}
	return
}

// The inner container ends, and with a "<details>" the state of its
// title.
@(private = "file")
html_container_pop :: proc(p: ^Parser) {
	nest_close(p)
	if pop(&p.nest).kind == .Details {
		p.alert = {}
	}
}

// Ends the containers whose end tag came in the text of the block that
// was just added (`push_block`).
@(private)
html_containers_ended :: proc(p: ^Parser) {
	for ; p.html.ending > 0; p.html.ending -= 1 {
		html_container_pop(p)
	}
}

// Ends each container of raw HTML that is open in the inner Markdown
// container: that container ends (and the document, at its end).
@(private)
html_containers_end :: proc(p: ^Parser) {
	if len(p.nest) == 0 || !nest_is_html(p.nest[len(p.nest) - 1].kind) {
		return
	}
	close_text(p)
	h := &p.html
	for len(p.nest) > 0 {
		top := p.nest[len(p.nest) - 1].kind
		if !nest_is_html(top) {
			break
		}
		html_container_close(p, top) or_break
		// Its start tag, and the tags in it, are no longer open: no
		// `align` of them goes on to the blocks after the container.
		#reverse for open, i in h.open {
			if !open.flat && html_container(open.tag) == top {
				resize(&h.open, i)
				break
			}
		}
	}
}

// Ends the tags of a paragraph and of a heading that are open at the
// top: a browser ends them where the next block starts.
@(private)
html_close_text_tags :: proc(h: ^Html_State) {
	for len(h.open) > 0 {
		top := h.open[len(h.open) - 1].tag
		if top != .P && html_level(top) == 0 {
			break
		}
		pop(&h.open)
	}
}
