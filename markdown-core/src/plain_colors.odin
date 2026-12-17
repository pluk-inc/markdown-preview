package mdcore

// The looks of the Markdown in the view of the source, as a source
// editor for Markdown shows it. Each kind of text has a color of a role
// of code, so the colors follow the theme: a heading with its "#"s, a
// rule, and the mark of a list item the keyword color; bold and italic
// text with their marks colors of their own; code in a line, the
// address and the title of a link the string and URL colors; raw HTML
// the colors of the HTML grammar. A heading and bold text are bold too,
// italic text is italic, and struck text has its line. The other marks
// (of a quote, the bars of a table) are gray, the code of a fence has
// the colors of its language, and front matter the colors of YAML.
//
// The marks are the ones of the parser, not of a second reading of the
// bytes: one parse of a piece of the document (a block of no list and no
// quote, or all of a list or a quote) with a note of each mark
// (`document.piece_marks`). The looks of a piece are kept by its place
// in the source, so a key makes the looks of one piece again.

import "base"
import "document"
import "extension"
import "layout"
import "source"

// The numbers of the colors of the looks (`source.Style.colors`).
PLAIN_SECONDARY :: 1 // the marks, and the text of a quote
PLAIN_LINK :: 2
PLAIN_CODE :: 2 // and after it a color for each role of code but `Plain`

// The kinds of Markdown text have colors of the roles of code, so they
// follow the theme: a heading (with its marks, and a rule), bold text
// and italic text (with their marks), code in a line, the address of a
// link, and the mark of a list item.
@(private)
PLAIN_TITLE :: PLAIN_CODE + int(extension.Role.Keyword)
@(private)
PLAIN_STRONG :: PLAIN_CODE + int(extension.Role.Preprocessor)
@(private)
PLAIN_EMPHASIS :: PLAIN_CODE + int(extension.Role.Function)
@(private)
PLAIN_LITERAL :: PLAIN_CODE + int(extension.Role.String)
@(private)
PLAIN_URL :: PLAIN_CODE + int(extension.Role.Url)
@(private)
PLAIN_LABEL :: PLAIN_CODE + int(extension.Role.Type) // a name: of a language, a reference

// The looks of a piece of the source: the spans are bytes of the piece.
Plain_Piece :: struct {
	start, end: int,
	spans:      []source.Span,
}

// More pieces than this are no longer near a view: all go, and the
// lines that show make theirs again.
@(private)
PLAIN_PIECES_MOST :: 4096

@(private)
plain_colors_clear :: proc(ctx: ^Ctx) {
	for piece in ctx.plain_pieces {
		delete(piece.spans)
	}
	clear(&ctx.plain_pieces)
}

// The colors of the looks, from the style of the page.
@(private)
plain_colors :: proc(ctx: ^Ctx) -> (colors: [source.COLORS]base.Color) {
	colors[PLAIN_SECONDARY] = ctx.style.secondary
	colors[PLAIN_LINK] = ctx.style.link
	for color, role in ctx.style.code {
		colors[PLAIN_CODE + 1 + role] = color
	}
	return
}

@(private)
role_look :: proc(role: extension.Role) -> source.Look {
	return role == .Plain ? 0 : source.look_of_color(PLAIN_CODE + int(role))
}

// The first piece that ends after an offset, or the count of them.
@(private)
plain_piece_after :: proc(pieces: []Plain_Piece, offset: int) -> int {
	lo, hi := 0, len(pieces)
	for lo < hi {
		mid := (lo + hi) / 2
		if pieces[mid].end <= offset {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

// `source.Spans_Of` of the view of the source: the looks of a line. The
// caller holds the lock of the state.
@(private)
plain_spans :: proc(user: rawptr, start, end: int, out: ^[dynamic]source.Span) {
	ctx := cast(^Ctx)user
	at := plain_piece_after(ctx.plain_pieces[:], start)
	if at == len(ctx.plain_pieces) || ctx.plain_pieces[at].start > start {
		piece, made := plain_piece_make(ctx, start)
		if !made || piece.start > start || piece.end <= start {
			delete(piece.spans)
			return
		}
		if len(ctx.plain_pieces) >= PLAIN_PIECES_MOST {
			plain_colors_clear(ctx)
			at = 0
		}
		// A piece that the document gives now can be over an old one
		// that a change did not take out: that one goes.
		for at < len(ctx.plain_pieces) && ctx.plain_pieces[at].start < piece.end {
			delete(ctx.plain_pieces[at].spans)
			ordered_remove(&ctx.plain_pieces, at)
		}
		inject_at(&ctx.plain_pieces, at, piece)
	}
	piece := ctx.plain_pieces[at]
	from, to := start - piece.start, end - piece.start
	for span in piece.spans[source.span_after(piece.spans, from):] {
		if int(span.start) >= to {
			break
		}
		append(out, source.Span{i32(max(int(span.start), from) - from), i32(min(int(span.end), to) - from), span.look})
	}
}

// The looks of the bytes of a piece, while they are made: one for each
// byte from `start`.
@(private)
Paint :: struct {
	looks: []source.Look,
	start: int,
}

@(private)
paint_range :: proc(p: ^Paint, from, to: int) -> []source.Look {
	from, to := clamp(from - p.start, 0, len(p.looks)), clamp(to - p.start, 0, len(p.looks))
	return from < to ? p.looks[from:to] : nil
}

// Another font or a line through the text; the color stays.
@(private)
paint_style :: proc(p: ^Paint, from, to: int, style: source.Look) {
	for &look in paint_range(p, from, to) {
		look |= style
	}
}

@(private)
paint_color :: proc(p: ^Paint, from, to: int, color: int) {
	for &look in paint_range(p, from, to) {
		look = look & (source.LOOK_BOLD | source.LOOK_ITALIC | source.LOOK_STRIKE) | source.look_of_color(color)
	}
}

// A mark: gray, in the plain font, also in bold text.
@(private)
paint_mark :: proc(p: ^Paint, from, to: int) {
	for &look in paint_range(p, from, to) {
		look = source.look_of_color(PLAIN_SECONDARY)
	}
}

// The runs of a language over a range of the source.
@(private)
paint_code :: proc(p: ^Paint, src: []u8, from, to: int, language: string) {
	colors := extension.colors_of(language)
	// (Not code with too much text, as on the page.)
	if colors == nil || to <= from || to - from > layout.CODE_COLORS_MOST {
		return
	}
	runs := make([dynamic]extension.Run, 0, (to - from) / 8 + 16)
	defer delete(runs)
	colors.runs(language, string(src[from:to]), &runs)
	for run in runs {
		look := role_look(run.role)
		if .Bold in run.flags {
			look |= source.LOOK_BOLD
		}
		if .Italic in run.flags {
			look |= source.LOOK_ITALIC
		}
		for &at in paint_range(p, from + int(run.start), from + int(run.end)) {
			at = look
		}
	}
}

@(private)
paint_spans :: proc(p: ^Paint) -> []source.Span {
	spans := make([dynamic]source.Span, 0, 16)
	for at := 0; at < len(p.looks); {
		look := p.looks[at]
		end := at + 1
		for end < len(p.looks) && p.looks[end] == look {
			end += 1
		}
		if look != 0 {
			append(&spans, source.Span{i32(at), i32(end), look})
		}
		at = end
	}
	shrink(&spans)
	return spans[:]
}

// Makes the looks of the piece of the source that an offset is in:
// front matter, or the piece of the block there.
@(private)
plain_piece_make :: proc(ctx: ^Ctx, offset: int) -> (piece: Plain_Piece, made: bool) {
	doc := &ctx.doc
	src := doc.source
	// (A byte order mark alone is hidden too: it is no front matter,
	// and the first line goes on after it.)
	front := doc.hidden > document.bom_size(src) ? doc.hidden : 0
	if offset < front {
		return plain_front_make(src, front), true
	}
	if doc.count == 0 {
		return plain_blockless_make(src, doc, front)
	}
	marks := document.piece_marks(doc, document.block_at_offset(doc, offset))
	defer document.piece_marks_destroy(&marks)
	piece.start, piece.end = max(marks.start, front), marks.end
	if piece.end <= piece.start {
		return
	}
	paint := Paint{make([]source.Look, piece.end - piece.start), piece.start}
	defer delete(paint.looks)
	// What a block is, first: the marks and the styles of its text go
	// over it.
	for block in marks.first ..< marks.last {
		b := document.block_at(doc, block)
		start := document.block_start(doc, block)
		end := min(start + int(b.lines), piece.end)
		if b.quote_depth > 0 {
			paint_color(&paint, start, end, PLAIN_SECONDARY)
		}
		switch b.kind {
		case .Heading:
			paint_color(&paint, start, end, PLAIN_TITLE)
			paint_style(&paint, start, end, source.LOOK_BOLD)
		case .Rule:
			// With the mark of a list item before it ("- > ---"), but
			// not the marks of its quotes, which keep their gray: the
			// parser reports no marks of the line of a rule. A rule has
			// no ">" of its own.
			for at in start ..< end {
				if src[at] != '>' {
					paint_color(&paint, at, at + 1, PLAIN_TITLE)
				}
			}
		case .Paragraph:
			// A formula in a fence ("```math") is a paragraph of the
			// document: its two fence lines are marks, as the ones of
			// code are. (A line that opens a fence always opens one, so
			// a paragraph that starts with one is this.)
			run := fence_open(src, start)
			if b.list_depth > 0 || b.quote_depth > 0 || run == 0 {
				break
			}
			first_end, _ := document.line_at(src, start)
			paint_mark(&paint, start, first_end)
			last := document.line_start(src, document.break_before(src, end))
			if last > start && fence_closes(src, last, src[start], run) {
				last_end, _ := document.line_at(src, last)
				paint_mark(&paint, last, last_end)
			}
		case .Table:
			// The bars around the cells are marks: the bytes just out of
			// the cells as the parser splits the lines (`Block.edges`).
			for edge in b.edges {
				if document.edge_missing(edge) {
					continue
				}
				for at in ([2]int{start + int(edge[0]) - 1, start + int(edge[1])}) {
					if at >= start && at < end && src[at] == '|' {
						paint_mark(&paint, at, at + 1)
					}
				}
			}
			// The line under the names of the columns. (In a list or
			// a quote the block can start a line before its text.)
			if b.list_depth > 0 || b.quote_depth > 0 {
				break
			}
			_, second := document.line_at(src, start)
			if second < end {
				line_end, _ := document.line_at(src, second)
				paint_mark(&paint, second, line_end)
			}
		case .Code:
			if !b.fenced {
				break
			}
			fence := document.fence_start(doc, block)
			fence_end, code := document.line_at(src, fence)
			paint_mark(&paint, fence, fence_end)
			if word, word_end, _, has := document.language_range(doc, block); has {
				paint_color(&paint, word, word_end, PLAIN_LABEL)
			}
			code_end := end
			if close, close_end, closed := document.code_close(doc, block); closed {
				paint_mark(&paint, close, close_end)
				code_end = close
			}
			// The lines of code in a list or a quote start with the
			// marks of those, which are no code: no colors there yet.
			if b.list_depth == 0 && b.quote_depth == 0 {
				paint_code(&paint, src, code, code_end, b.language)
			}
		}
	}
	// The styles of the texts, with their marks: an outer one before the
	// ones in it.
	for pair in marks.pairs {
		if pair.line || pair.close < 0 {
			continue
		}
		if pair.whole {
			// A reference to a footnote.
			paint_color(&paint, pair.from, pair.to, PLAIN_LABEL)
			continue
		}
		#partial switch pair.style {
		case .Bold:
			paint_color(&paint, pair.open, pair.close_end, PLAIN_STRONG)
			paint_style(&paint, pair.open_end, pair.close, source.LOOK_BOLD)
		case .Italic:
			paint_color(&paint, pair.open, pair.close_end, PLAIN_EMPHASIS)
			paint_style(&paint, pair.open_end, pair.close, source.LOOK_ITALIC)
		case .Strike:
			paint_style(&paint, pair.open_end, pair.close, source.LOOK_STRIKE)
		case .Code:
			paint_color(&paint, pair.open, pair.close_end, PLAIN_LITERAL)
		case .Link:
			paint_color(&paint, pair.open, pair.close_end, PLAIN_LINK)
		}
	}
	// Raw HTML: the colors of its grammar, also in styled text. (Over
	// the blocks: the lines of a block of it go with the block before
	// them.)
	for range in marks.html {
		paint_code(&paint, src, max(range[0], piece.start), min(range[1], piece.end), "html")
	}
	// The marks of the lines are gray (of a quote); the mark of a list
	// item and of a heading gets its color with the pairs below.
	for line in marks.lines {
		paint_mark(&paint, line.line, line.start)
	}
	for pair in marks.pairs {
		if pair.whole {
			continue
		}
		if pair.line {
			// The mark of a heading or of a list item; the marks of a
			// quote in it stay gray.
			for at in pair.open ..< pair.open_end {
				if src[at] != '>' {
					paint_color(&paint, at, at + 1, PLAIN_TITLE)
				}
			}
			continue
		}
		// The marks of bold and italic text, of code, and of a link have
		// the color of their text; the others are gray.
		#partial switch pair.style {
		case .Bold, .Italic, .Code, .Link:
		case:
			paint_mark(&paint, pair.open, pair.open_end)
			if pair.close >= 0 {
				paint_mark(&paint, pair.close, pair.close_end)
			}
		}
		if pair.close >= 0 {
			paint_target(&paint, src, pair.close, pair.close_end)
		}
	}
	for image in marks.images {
		if image.html {
			continue
		}
		paint_color(&paint, image.start, image.end, PLAIN_LINK)
		paint_target(&paint, src, image.label_end, image.end)
	}
	piece.spans = paint_spans(&paint)
	return piece, true
}

// The looks of a document with no block: only the raw HTML that the
// page hides has some (the colors of its grammar), after front matter.
@(private)
plain_blockless_make :: proc(src: []u8, doc: ^document.Document, front: int) -> (piece: Plain_Piece, made: bool) {
	html: [dynamic][2]int
	defer delete(html)
	if front >= len(src) {
		return
	}
	document.html_of_blockless(doc, &html)
	// A piece also with no HTML (only definitions of links): it has no
	// looks, and the next lines do not parse all of the source again.
	piece.start, piece.end = front, len(src)
	if len(html) == 0 {
		return piece, true
	}
	paint := Paint{make([]source.Look, piece.end - piece.start), piece.start}
	defer delete(paint.looks)
	for range in html {
		paint_code(&paint, src, max(range[0], front), min(range[1], piece.end), "html")
	}
	piece.spans = paint_spans(&paint)
	return piece, true
}

// The length of the fence that a line opens: three or more "`" or "~"
// at its start, and for "`" no other "`" in the line (else it is code
// in the text). 0 for a line that opens no fence.
@(private)
fence_open :: proc(src: []u8, line: int) -> (run: int) {
	end, _ := document.line_at(src, line)
	if line >= end || (src[line] != '`' && src[line] != '~') {
		return 0
	}
	for line + run < end && src[line + run] == src[line] {
		run += 1
	}
	if run < 3 {
		return 0
	}
	if src[line] == '`' {
		for i in line + run ..< end {
			if src[i] == '`' {
				return 0
			}
		}
	}
	return
}

// True for a line that closes a fence of `run` times `char`: as many of
// the same character or more, and then only spaces.
@(private)
fence_closes :: proc(src: []u8, line: int, char: u8, run: int) -> bool {
	end, _ := document.line_at(src, line)
	n := 0
	for line + n < end && src[line + n] == char {
		n += 1
	}
	if n < run {
		return false
	}
	for i in line + n ..< end {
		if src[i] != ' ' && src[i] != '\t' && src[i] != '\r' {
			return false
		}
	}
	return true
}

// The second mark of a link or an image, `from` to `to`, has its target
// in it: "](address "title")", or "][name]". The address and its
// brackets have the color of a URL, the title the color of a string,
// the name the color of a label.
@(private)
paint_target :: proc(p: ^Paint, src: []u8, from, to: int) {
	if from + 2 >= to || to > len(src) || src[from] != ']' {
		return
	}
	inner, inner_end := from + 2, to - 1
	// Spaces, tabs, and line breaks of each kind (a CRLF source too).
	white :: proc(ch: u8) -> bool {
		return ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r'
	}
	switch src[from + 1] {
	case '(':
		// (The address can have spaces before it.)
		for inner < inner_end && white(src[inner]) {
			inner += 1
		}
		title := inner
		if title < inner_end && src[title] == '<' {
			// An address in "<" and ">" can have spaces in it, and an
			// escaped ">" ("\>") that does not end it.
			for title < inner_end && src[title] != '>' && src[title] != '\n' && src[title] != '\r' {
				title += src[title] == '\\' && title + 1 < inner_end ? 2 : 1
			}
			title = min(title + 1, inner_end)
		} else {
			for title < inner_end && !white(src[title]) {
				title += 1
			}
		}
		paint_color(p, from + 1, title, PLAIN_URL)
		for title < inner_end && white(src[title]) {
			title += 1
		}
		paint_color(p, title, inner_end, PLAIN_LITERAL)
		paint_color(p, inner_end, to, PLAIN_URL)
	case '[':
		paint_color(p, inner, inner_end, PLAIN_LABEL)
	}
}

// The looks of front matter: its two lines of dashes are marks, and
// what is between them is YAML.
@(private)
plain_front_make :: proc(src: []u8, hidden: int) -> Plain_Piece {
	paint := Paint{make([]source.Look, hidden), 0}
	defer delete(paint.looks)
	start := document.bom_size(src)
	first_end, inner := document.line_at(src, start)
	paint_mark(&paint, start, first_end)
	// The last line: the second line of dashes.
	last_end := document.break_before(src, hidden)
	last := max(document.line_start(src, last_end), inner)
	// The parser takes spaces before the first line of dashes.
	mark := start
	for mark < first_end && (src[mark] == ' ' || src[mark] == '\t') {
		mark += 1
	}
	paint_code(&paint, src, inner, last, mark < first_end && src[mark] == '+' ? "toml" : "yaml")
	paint_mark(&paint, last, last_end)
	return {0, hidden, paint_spans(&paint)}
}

// After a change of the source, before the view takes it: the looks of
// the pieces that the change is in go, and the ones after it are that
// many bytes later. Gives the range of the source of now whose lines can
// have other looks: the pieces that went, and the blocks that the
// document made again (a fence that opens changes each block after it).
@(private)
plain_colors_changed :: proc(ctx: ^Ctx, edit: document.Edit, bytes: int, change: document.Change) -> (looks: [2]int) {
	looks = {edit.start, edit.end + bytes}
	if ctx.doc.count > 0 && change.added > 0 {
		first, _ := document.block_source(&ctx.doc, change.first)
		_, last := document.block_source(&ctx.doc, min(change.first + change.added, ctx.doc.count) - 1)
		looks = {min(looks[0], first), max(looks[1], last)}
	}
	// An edit in front matter (also one that makes it longer: a closing
	// line that goes takes the blocks up to the next line of dashes, and
	// the document gives no blocks for them): all of it has new looks.
	if hidden := ctx.doc.hidden; hidden > document.bom_size(ctx.doc.source) && edit.start < hidden {
		looks = {0, max(looks[1], hidden)}
	}
	kept := 0
	for piece in ctx.plain_pieces {
		piece := piece
		// The change is in the piece or at one of its ends, or the
		// piece is in what the document made again.
		changed := false
		if piece.start > edit.end {
			piece.start += bytes
			piece.end += bytes
		} else if piece.end >= edit.start {
			piece.end = max(piece.end + bytes, piece.start)
			changed = true
		}
		if changed || piece.start < looks[1] && piece.end > looks[0] {
			looks = {min(looks[0], piece.start), max(looks[1], piece.end)}
			delete(piece.spans)
			continue
		}
		ctx.plain_pieces[kept] = piece
		kept += 1
	}
	resize(&ctx.plain_pieces, kept)
	return
}
