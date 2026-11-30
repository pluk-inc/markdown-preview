package document

// Raw HTML in a Markdown source. The parser finds it (a block of HTML,
// or a tag in the text of a paragraph) and gives its bytes as they are;
// this file reads those bytes as tags, text, and comments. It is no
// HTML parser of a browser: it reads what a person writes in a README,
// and what it does not know is text or nothing, never an error.

// One piece of raw HTML.
Html_Token_Kind :: enum u8 {
	// Text between tags, with its entities not decoded.
	Text,
	// "<name attributes>" or "<name attributes/>".
	Open,
	// "</name>".
	Close,
	// What a page does not show: a comment, a declaration
	// ("<!DOCTYPE html>"), a processing instruction, a CDATA section.
	Comment,
}

Html_Token :: struct {
	kind:       Html_Token_Kind,
	// Where the piece is in the text that was read.
	start, end: int,
	// For a tag: its name as it is written (`html_tag` knows it with
	// large or small letters), and the text of its attributes.
	name:       string,
	attributes: string,
	// "<br/>": a tag that says that it has no end tag.
	closed:     bool,
}

// The tags that the page knows. Each other name is `.Unknown`: a tag
// that does not show, with the text in it as text.
Html_Tag :: enum u8 {
	Unknown,
	A,
	B,
	Blockquote,
	Br,
	Center,
	Code,
	Del,
	Details,
	Div,
	Em,
	H1,
	H2,
	H3,
	H4,
	H5,
	H6,
	Hr,
	I,
	Img,
	Ins,
	Kbd,
	Li,
	Mark,
	Ol,
	P,
	Picture,
	Pre,
	S,
	Script,
	Source,
	Strike,
	Strong,
	Style,
	Sub,
	Summary,
	Sup,
	Table,
	Tbody,
	Td,
	Template,
	Textarea,
	Th,
	Thead,
	Title,
	Tr,
	U,
	Ul,
}

@(private = "file", rodata)
html_tag_names := [Html_Tag]string {
	.Unknown    = "",
	.A          = "a",
	.B          = "b",
	.Blockquote = "blockquote",
	.Br         = "br",
	.Center     = "center",
	.Code       = "code",
	.Del        = "del",
	.Details    = "details",
	.Div        = "div",
	.Em         = "em",
	.H1         = "h1",
	.H2         = "h2",
	.H3         = "h3",
	.H4         = "h4",
	.H5         = "h5",
	.H6         = "h6",
	.Hr         = "hr",
	.I          = "i",
	.Img        = "img",
	.Ins        = "ins",
	.Kbd        = "kbd",
	.Li         = "li",
	.Mark       = "mark",
	.Ol         = "ol",
	.P          = "p",
	.Picture    = "picture",
	.Pre        = "pre",
	.S          = "s",
	.Script     = "script",
	.Source     = "source",
	.Strike     = "strike",
	.Strong     = "strong",
	.Style      = "style",
	.Sub        = "sub",
	.Summary    = "summary",
	.Sup        = "sup",
	.Table      = "table",
	.Tbody      = "tbody",
	.Td         = "td",
	.Template   = "template",
	.Textarea   = "textarea",
	.Th         = "th",
	.Thead      = "thead",
	.Title      = "title",
	.Tr         = "tr",
	.U          = "u",
	.Ul         = "ul",
}

// The tag of a name, with large or small letters.
html_tag :: proc(name: string) -> Html_Tag {
	for known, tag in html_tag_names {
		if tag != .Unknown && same_letters(name, known) {
			return tag
		}
	}
	return .Unknown
}

// The tags whose text is no text of the page: a browser runs it, uses
// it as a style sheet, or shows it in a control.
html_text_is_hidden :: proc(tag: Html_Tag) -> bool {
	#partial switch tag {
	case .Script, .Style, .Template, .Textarea, .Title:
		return true
	}
	return false
}

// The tags that have no end tag: nothing is in them.
html_is_void :: proc(tag: Html_Tag) -> bool {
	#partial switch tag {
	case .Br, .Hr, .Img, .Source:
		return true
	}
	return false
}

// `a` is `b` when large letters are small ones; `b` has only small ones.
@(private = "file")
same_letters :: proc(a, b: string) -> bool {
	if len(a) != len(b) {
		return false
	}
	for i in 0 ..< len(a) {
		c := a[i]
		if c >= 'A' && c <= 'Z' {
			c += 'a' - 'A'
		}
		if c != b[i] {
			return false
		}
	}
	return true
}

@(private = "file")
is_name_start :: proc(c: u8) -> bool {
	return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

@(private = "file")
is_name_byte :: proc(c: u8) -> bool {
	return is_name_start(c) || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == ':' || c == '.'
}

@(private = "file")
is_html_space :: proc(c: u8) -> bool {
	return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f'
}

// The next piece of raw HTML from `at^`, which goes to its end. False at
// the end of the text. A "<" that starts no tag is text, with what is
// after it.
html_next :: proc(s: string, at: ^int) -> (token: Html_Token, ok: bool) {
	start := at^
	if start >= len(s) {
		return
	}
	token.start = start
	if s[start] == '<' {
		if end, kind, name, attributes, closed, is_tag := html_tag_at(s, start); is_tag {
			token.kind, token.end, token.name, token.attributes, token.closed = kind, end, name, attributes, closed
			at^ = end
			return token, true
		}
	}
	// Text to the next "<" (not the one that it starts with).
	end := start + 1
	for end < len(s) && s[end] != '<' {
		end += 1
	}
	token.kind, token.end = .Text, end
	at^ = end
	return token, true
}

// The tag, the comment, or the declaration that starts at a "<".
@(private = "file")
html_tag_at :: proc(s: string, start: int) -> (end: int, kind: Html_Token_Kind, name, attributes: string, closed, ok: bool) {
	i := start + 1
	if i >= len(s) {
		return
	}
	switch {
	case has_prefix_at(s, i, "!--"):
		// To "-->", or to the end of the text for a comment with no end.
		return through(s, i + 3, "-->"), .Comment, "", "", false, true
	case has_prefix_at(s, i, "![CDATA["):
		return through(s, i + 8, "]]>"), .Comment, "", "", false, true
	case s[i] == '?':
		return through(s, i + 1, "?>"), .Comment, "", "", false, true
	case s[i] == '!' && i + 1 < len(s) && is_name_start(s[i + 1]):
		return through(s, i + 1, ">"), .Comment, "", "", false, true
	}
	kind = .Open
	if s[i] == '/' {
		kind = .Close
		i += 1
	}
	if i >= len(s) || !is_name_start(s[i]) {
		return
	}
	name_start := i
	for i < len(s) && is_name_byte(s[i]) {
		i += 1
	}
	name = s[name_start:i]
	// The attributes, to the ">" that is in no quoted value.
	attributes_start := i
	quote: u8
	for i < len(s) {
		c := s[i]
		if quote != 0 {
			if c == quote {
				quote = 0
			}
		} else if c == '"' || c == '\'' {
			quote = c
		} else if c == '>' {
			break
		}
		i += 1
	}
	if i >= len(s) {
		// No ">": no tag.
		return 0, .Text, "", "", false, false
	}
	attributes_end := i
	if kind == .Open && attributes_end > attributes_start && s[attributes_end - 1] == '/' {
		closed = true
		attributes_end -= 1
	}
	return i + 1, kind, name, s[attributes_start:attributes_end], closed, true
}

@(private = "file")
has_prefix_at :: proc(s: string, at: int, prefix: string) -> bool {
	return at + len(prefix) <= len(s) && s[at:at + len(prefix)] == prefix
}

// The offset after the next `mark` from `from`, or the end of the text.
@(private = "file")
through :: proc(s: string, from: int, mark: string) -> int {
	for i := from; i + len(mark) <= len(s); i += 1 {
		if s[i:i + len(mark)] == mark {
			return i + len(mark)
		}
	}
	return len(s)
}

// The value of an attribute of a tag (`Html_Token.attributes`), by its
// name with small letters: the text between its quotes, or the word
// after its "=", with its entities not decoded. `has` with no value for
// an attribute that is only a name ("<details open>").
html_attribute :: proc(attributes: string, name: string) -> (value: string, has: bool) {
	value, _, _, has = html_attribute_at(attributes, name)
	return
}

// `html_attribute`, with where the attribute is in the text of the
// attributes: from its name to the end of its value.
html_attribute_at :: proc(attributes: string, name: string) -> (value: string, start, end: int, has: bool) {
	i := 0
	for i < len(attributes) {
		for i < len(attributes) && (is_html_space(attributes[i]) || attributes[i] == '/') {
			i += 1
		}
		name_start := i
		for i < len(attributes) && !is_html_space(attributes[i]) && attributes[i] != '=' {
			i += 1
		}
		if i == name_start {
			// A "=" with no name before it.
			i += 1
			continue
		}
		found := same_letters(attributes[name_start:i], name)
		name_end := i
		for i < len(attributes) && is_html_space(attributes[i]) {
			i += 1
		}
		this: string
		this_end := name_end
		if i < len(attributes) && attributes[i] == '=' {
			i += 1
			for i < len(attributes) && is_html_space(attributes[i]) {
				i += 1
			}
			if i < len(attributes) && (attributes[i] == '"' || attributes[i] == '\'') {
				quote := attributes[i]
				i += 1
				value_start := i
				for i < len(attributes) && attributes[i] != quote {
					i += 1
				}
				this = attributes[value_start:i]
				i = min(i + 1, len(attributes))
			} else {
				value_start := i
				for i < len(attributes) && !is_html_space(attributes[i]) {
					i += 1
				}
				this = attributes[value_start:i]
			}
			this_end = i
		}
		if found {
			// The first one with the name, as in a browser.
			return this, name_start, this_end, true
		}
	}
	return
}

// The text of a start tag with another value for an attribute, or with
// the attribute as a new one at its end. The value goes in as text: in
// double quotes, with the characters that end a value or start an
// entity as entities. `tag` for what is no start tag. Memory of
// `allocator`.
html_tag_with :: proc(tag: string, name, value: string, allocator := context.allocator) -> string {
	at := 0
	token, ok := html_next(tag, &at)
	out := make([dynamic]u8, 0, len(tag) + len(name) + len(value) + 8, allocator)
	if !ok || token.kind != .Open || token.end != len(tag) {
		append(&out, tag)
		return string(out[:])
	}
	// Where the attributes are in the tag: after "<" and the name.
	from := 1 + len(token.name)
	_, start, end, has := html_attribute_at(token.attributes, name)
	if !has {
		// After the last attribute, before the spaces and the "/" at
		// the end of the tag.
		start = len(token.attributes)
		for start > 0 && is_html_space(token.attributes[start - 1]) {
			start -= 1
		}
		end = start
	}
	append(&out, tag[:from + start])
	if !has {
		append(&out, ' ')
	}
	append(&out, name)
	append(&out, "=\"")
	for i in 0 ..< len(value) {
		switch value[i] {
		case '&':
			append(&out, "&amp;")
		case '"':
			append(&out, "&quot;")
		case '<':
			append(&out, "&lt;")
		case '>':
			append(&out, "&gt;")
		case '\n', '\r':
			append(&out, ' ')
		case:
			append(&out, value[i])
		}
	}
	append(&out, '"')
	append(&out, tag[from + end:])
	return string(out[:])
}
