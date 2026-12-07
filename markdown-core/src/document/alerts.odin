package document

import "core:strings"

// The kind of an alert or callout ("> [!NOTE]", "> [!faq]"): the look of
// its icon and of its title. GitHub's five kinds, then the other kinds
// of Obsidian; their other names are in `alert_kind`. The web renderer
// has the same list (`EscapingHTMLFormatter.AlertKind`).
Alert_Kind :: enum u8 {
	Note,
	Tip,
	Important,
	Warning,
	Caution,
	Abstract,
	Info,
	Todo,
	Success,
	Question,
	Failure,
	Danger,
	Bug,
	Example,
	Quote,
}

// A fold mark after the tag of a callout: "-" closes it, "+" opens it.
// One with a mark folds with a click on its title.
Fold :: enum u8 {
	None,
	Closed,
	Open,
}

// The kind of a type as written in a tag, of any case. A type that is
// no kind and no other name of one looks like a note, as in Obsidian.
alert_kind :: proc(type: string) -> Alert_Kind {
	lower := strings.to_lower(type, context.temp_allocator)
	for name, kind in ALERT_NAMES {
		if name == lower {
			return kind
		}
	}
	switch lower {
	case "summary", "tldr":
		return .Abstract
	case "hint":
		return .Tip
	case "check", "done":
		return .Success
	case "help", "faq":
		return .Question
	case "attention":
		return .Warning
	case "fail", "missing":
		return .Failure
	case "error":
		return .Danger
	case "cite":
		return .Quote
	}
	return .Note
}

@(private)
ALERT_NAMES := [Alert_Kind]string {
	.Note      = "note",
	.Tip       = "tip",
	.Important = "important",
	.Warning   = "warning",
	.Caution   = "caution",
	.Abstract  = "abstract",
	.Info      = "info",
	.Todo      = "todo",
	.Success   = "success",
	.Question  = "question",
	.Failure   = "failure",
	.Danger    = "danger",
	.Bug       = "bug",
	.Example   = "example",
	.Quote     = "quote",
}

// The kind and the fold of an alert in the number of its title block
// (`Shape.number` of a block with `Marker.Alert`).
alert_number :: proc(kind: Alert_Kind, fold: Fold) -> int {
	return int(kind) | int(fold) << 8
}

// The kind and the fold of the alert of a title block.
alert_of :: proc(b: ^Block) -> (kind: Alert_Kind, fold: Fold) {
	return Alert_Kind(b.number & 0xFF), Fold((b.number >> 8) & 0xFF)
}

// The type of the alert of a title block as its tag has it ("NOTE",
// "faq"), from the source: the title that the page shows when the tag has
// no title after it. Empty for no tag there.
alert_type :: proc(doc: ^Document, block: int) -> string {
	start := block_start(doc, block)
	line, _ := line_at(doc.source, start)
	for at := start; at + 2 < line; at += 1 {
		if doc.source[at] == '[' && doc.source[at + 1] == '!' {
			end := at + 2
			for end < line && type_byte(doc.source[end]) {
				end += 1
			}
			return string(doc.source[at + 2:end])
		}
	}
	return ""
}

// A byte of the type of a tag: a letter, a digit, "-" or "_" (the parser
// copy reads the same, `MD_BLOCK_ADMONITION_DETAIL`).
@(private)
type_byte :: proc(c: u8) -> bool {
	return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_'
}

// The text of a callback in the title of an alert with no bytes of the
// tag ("[!faq]-") and of the one space after it: the tag is a mark of the
// title, as the "#" of a heading is of its text.
@(private)
alert_text :: proc(p: ^Parser, text: [^]u8, s: string, at: int) -> (string, int) {
	from := source_offset(p, text)
	if from < 0 || from + len(s) <= p.alert.tag_beg {
		return s, at
	}
	skip := clamp(p.alert.tag_end - from, 0, len(s))
	if from + skip == p.alert.tag_end && skip < len(s) && s[skip] == ' ' {
		skip += 1
	}
	return s[skip:], at >= 0 ? at + skip : at
}

// The first line break of the title of an alert: the title block ends at
// the end of the line of the tag, and the text after it is a paragraph
// of its own, from the next line to where the block of the parser ends.
@(private)
alert_body :: proc(p: ^Parser) {
	_, next := line_at(p.bytes, p.alert.tag_beg)
	end := p.block.source + int(p.block.lines)
	p.block.lines = u32(max(next - p.block.source, 0))
	close_text(p)
	p.at, p.at_known = next, true
	p.at_end, p.at_end_known = end, true
	p.first_line, p.line_waits = true, false
	open_text(p, .Paragraph)
}
