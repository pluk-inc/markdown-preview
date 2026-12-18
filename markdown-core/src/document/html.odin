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
	Caption,
	Center,
	Cite,
	Code,
	Del,
	Details,
	Dfn,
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
	Mark,
	P,
	Picture,
	Pre,
	S,
	Samp,
	Script,
	Small,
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
	Tfoot,
	Th,
	Thead,
	Title,
	Tr,
	Tt,
	U,
	Var,
}

@(private, rodata)
html_tag_names := [Html_Tag]string {
	.Unknown  = "",
	.A        = "a",
	.B        = "b",
	.Blockquote = "blockquote",
	.Br       = "br",
	.Caption  = "caption",
	.Center   = "center",
	.Cite     = "cite",
	.Code     = "code",
	.Del      = "del",
	.Details  = "details",
	.Dfn      = "dfn",
	.Div      = "div",
	.Em       = "em",
	.H1       = "h1",
	.H2       = "h2",
	.H3       = "h3",
	.H4       = "h4",
	.H5       = "h5",
	.H6       = "h6",
	.Hr       = "hr",
	.I        = "i",
	.Img      = "img",
	.Ins      = "ins",
	.Kbd      = "kbd",
	.Mark     = "mark",
	.P        = "p",
	.Picture  = "picture",
	.Pre      = "pre",
	.S        = "s",
	.Samp     = "samp",
	.Script   = "script",
	.Small    = "small",
	.Source   = "source",
	.Strike   = "strike",
	.Strong   = "strong",
	.Style    = "style",
	.Sub      = "sub",
	.Summary  = "summary",
	.Sup      = "sup",
	.Table    = "table",
	.Tbody    = "tbody",
	.Td       = "td",
	.Template = "template",
	.Textarea = "textarea",
	.Tfoot    = "tfoot",
	.Th       = "th",
	.Thead    = "thead",
	.Title    = "title",
	.Tr       = "tr",
	.Tt       = "tt",
	.U        = "u",
	.Var      = "var",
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

// Where the end tag of a tag whose text does not show starts, from an
// offset: the text of a script has "<" and ">" that are no tags, so it
// is not read as tags. The end of the text for none.
html_hidden_end :: proc(s: string, from: int, tag: Html_Tag) -> int {
	name := html_tag_names[tag]
	for i := from; i + 2 + len(name) <= len(s); i += 1 {
		if s[i] == '<' && s[i + 1] == '/' && same_letters(s[i + 2:i + 2 + len(name)], name) {
			// All of the name: "</scripts>" is no end of a script.
			after := i + 2 + len(name)
			if after >= len(s) || !is_name_byte(s[after]) {
				return i
			}
		}
	}
	return len(s)
}

// True for text that can be the start of a tag that did not end yet: a
// "<" with a name after it and no ">".
html_tag_starts :: proc(s: string) -> bool {
	if len(s) < 2 || s[0] != '<' {
		return false
	}
	c := s[1]
	return is_name_start(c) || c == '/' || c == '!'
}

// The tags that have blocks in them or are one: a text ends where one
// starts and where one ends.
html_is_block :: proc(tag: Html_Tag) -> bool {
	#partial switch tag {
	case .P, .Div, .Center, .H1, .H2, .H3, .H4, .H5, .H6, .Details, .Summary, .Blockquote, .Hr, .Pre:
		return true
	}
	return false
}

// The styles of the text in a tag that says one: the style that the
// marks of Markdown give it, or one that only HTML gives.
@(rodata)
html_tag_style := #partial [Html_Tag]Inline_Set {
	.B      = {.Bold},
	.Strong = {.Bold},
	.I      = {.Italic},
	.Em     = {.Italic},
	.Cite   = {.Italic},
	.Var    = {.Italic},
	.Dfn    = {.Italic},
	.S      = {.Strike},
	.Del    = {.Strike},
	.Strike = {.Strike},
	.Code   = {.Code},
	.Samp   = {.Code},
	.Tt     = {.Code},
	.U      = {.Underline},
	.Ins    = {.Underline},
	.Mark   = {.Highlight},
	.Sub    = {.Sub},
	.Sup    = {.Super},
	.Kbd    = {.Code, .Key},
	.Small  = {.Small},
}

// The level of a heading tag, 1 to 6; 0 for each other tag.
html_level :: proc(tag: Html_Tag) -> int {
	return tag >= .H1 && tag <= .H6 ? int(tag) - int(Html_Tag.H1) + 1 : 0
}

// `a` is `b` when large letters are small ones; `b` has only small ones.
@(private)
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

@(private)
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
	if s[start] == '<' {
		if tag, is_tag := html_tag_at(s, start); is_tag {
			at^ = tag.end
			return tag, true
		}
	}
	token.start = start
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
html_tag_at :: proc(s: string, start: int) -> (token: Html_Token, ok: bool) {
	i := start + 1
	if i >= len(s) {
		return
	}
	token.start = start
	token.kind = .Comment
	switch {
	case has_prefix_at(s, i, "!--"):
		// To "-->", or to the end of the text for a comment with no end.
		token.end = through(s, i + 3, "-->")
		return token, true
	case has_prefix_at(s, i, "![CDATA["):
		token.end = through(s, i + 8, "]]>")
		return token, true
	case s[i] == '?':
		token.end = through(s, i + 1, "?>")
		return token, true
	case s[i] == '!' && i + 1 < len(s) && is_name_start(s[i + 1]):
		token.end = through(s, i + 1, ">")
		return token, true
	}
	token.kind = .Open
	if s[i] == '/' {
		token.kind = .Close
		i += 1
	}
	if i >= len(s) || !is_name_start(s[i]) {
		return {}, false
	}
	name_start := i
	for i < len(s) && is_name_byte(s[i]) {
		i += 1
	}
	token.name = s[name_start:i]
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
		return {}, false
	}
	attributes_end := i
	// A "/" at the end says that the tag has no end tag, but one at
	// the end of a value with no quotes is of the value
	// ("<a href=/docs/>").
	if token.kind == .Open && attributes_end > attributes_start && s[attributes_end - 1] == '/' {
		before := attributes_end - 1 > attributes_start ? s[attributes_end - 2] : u8(' ')
		if is_html_space(before) || before == '"' || before == '\'' {
			token.closed = true
			attributes_end -= 1
		}
	}
	token.attributes, token.end = s[attributes_start:attributes_end], i + 1
	return token, true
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
