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
	// A "<details>" of raw HTML, no kind of a callout: it has no name of
	// a tag ("[!details]" is a note) and the web renderer has no such
	// kind.
	Details,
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
	for name, kind in ALERT_NAMES {
		if name != "" && strings.equal_fold(name, type) {
			return kind
		}
	}
	for other in ALERT_OTHER_NAMES {
		if strings.equal_fold(other.name, type) {
			return other.kind
		}
	}
	return .Note
}

// The other names of the kinds, as Obsidian has them.
@(private)
ALERT_OTHER_NAMES := [?]struct {
	name: string,
	kind: Alert_Kind,
} {
	{"summary", .Abstract},
	{"tldr", .Abstract},
	{"hint", .Tip},
	{"check", .Success},
	{"done", .Success},
	{"help", .Question},
	{"faq", .Question},
	{"attention", .Warning},
	{"fail", .Failure},
	{"missing", .Failure},
	{"error", .Danger},
	{"cite", .Quote},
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
	.Details   = "",
}

// The kind and the fold of an alert in the number of its title block
// (`Shape.number` of a block with `Marker.Alert`), and a hash of its type
// as written, of any case: the title of a block with no title of its own
// is the type (`alert_type`), so a block with another type is another
// block for a layout (`layout_equal` compares the shape).
alert_number :: proc(kind: Alert_Kind, fold: Fold, type: string) -> int {
	h := u32(2166136261)
	for c in transmute([]u8)type {
		h = (h ~ u32(c >= 'A' && c <= 'Z' ? c + 32 : c)) * 16777619
	}
	return int(kind) | int(fold) << 8 | int(h) << 16
}

// The kind and the fold of the alert of a title block.
alert_of :: proc(b: ^Block) -> (kind: Alert_Kind, fold: Fold) {
	return Alert_Kind(b.number & 0xFF), Fold((b.number >> 8) & 0xFF)
}

// The type of the alert of a title block as its tag has it ("NOTE",
// "faq"), from the source: the title that the page shows when the tag has
// no title after it. The tag is the mark of the last line of the block
// (the parser copy says where the type ends: at the "]"); lines before it
// are of the containers that open with the block ("> >", "- "), as in
// ">\n> > [!TIP]", and have no "[!". Empty for none.
alert_type :: proc(doc: ^Document, block: int) -> string {
	start := block_start(doc, block)
	b := block_at(doc, block)
	text := string(doc.source[start:min(start + int(b.lines), len(doc.source))])
	open := strings.index(text, "[!")
	if open < 0 {
		return ""
	}
	close := strings.index_byte(text[open:], ']')
	return close < 0 ? "" : text[open + 2:open + close]
}

// The title that a title block with no text shows: the type of its tag
// with a capital first letter ("[!NOTE]" reads "Note", "[!faq]" "Faq"),
// as the web page has it. Empty for a tag with no type. In the temporary
// memory.
alert_title :: proc(doc: ^Document, block: int) -> string {
	type := alert_type(doc, block)
	if type == "" {
		return ""
	}
	lower := strings.to_lower(type, context.temp_allocator)
	return strings.concatenate({strings.to_upper(lower[:1], context.temp_allocator), lower[1:]}, context.temp_allocator)
}
