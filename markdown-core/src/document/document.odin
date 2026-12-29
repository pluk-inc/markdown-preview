// The document model: what a Markdown source says, with no fonts, colors,
// or sizes. The layout package gives it a look.
package document

import "../base"
import "base:intrinsics"
import "core:mem"
import "core:sync"

Inline :: enum u8 {
	Bold,
	Italic,
	Code,
	Link,
	Strike,
	// The number of a footnote, in the place of its reference in the
	// source ("[^label]", "^[text]"). `Span.link` is that number.
	Note,
	// A mark of the source that shows as text: the "**" of bold text
	// that the caret is in (`Document.reveal`).
	Mark,
	// The styles that only raw HTML gives (`html_tag_style`): a line
	// under the text ("<u>", "<ins>"), a color behind it ("<mark>"),
	// small text below or above the line ("<sub>", "<sup>"), a key of
	// a keyboard ("<kbd>": with `Code`, so it is one group as inline
	// code is, with the look of a key), and smaller text ("<small>").
	Underline,
	Highlight,
	Sub,
	Super,
	Key,
	Small,
	Shipped,
}

Inline_Set :: bit_set[Inline;u16]

// A run of text with one style. The spans of a text are in order and cover
// all of its bytes.
Span :: struct {
	start, end: int, // byte offsets in Text.bytes
	style:      Inline_Set,
	// An image: index + 1 in Document.links; 0 = no image. The span is
	// then the one character that stands for the image in the text
	// (`OBJECT`), where a layout puts the picture. Its style is the one
	// of the text around it.
	image:      u32,
	link:       int, // index + 1 in Document.links; 0 = no link
}

// A span is no larger for its image.
#assert(size_of(Span) == 32)

// The character that stands for an image in the text of a block: one
// thing of the text for all of the source of the image, as a caret and
// a selection see it. A layout gives it the size of the picture.
OBJECT :: "\uFFFC"

// True for the span of the character that stands for an image.
is_object :: proc(span: Span) -> bool {
	return span.image > 0
}

// What the image of a span names. False for a span with no image.
image_target :: proc(doc: ^Document, span: Span) -> (target: Target, ok: bool) {
	if span.image == 0 || int(span.image) > len(doc.links) {
		return
	}
	return doc.links[span.image - 1], true
}

// What a link or an image of the document names.
Target :: struct {
	address: string,
	alt:     string, // of an image: its alternative text
	// Of an image of raw HTML in a "<picture>" with a "<source>" for a
	// dark page ("prefers-color-scheme: dark"): the address of that
	// picture, which a dark page shows in place of `address` (a logo
	// with light letters). Empty for none.
	dark:    string,
	// Of an image of raw HTML ("<img width="128">"): the size that its
	// tag asks for in points, 0 for none, and its width as a part of
	// the width of the text ("50%" is 0.5), 0 for none. An image with
	// one of the two keeps its proportions.
	width, height: f32,
	width_part:    f32,
	// A formula of math ("$x^2$"), which is an object of the text as an
	// image is: `address` is its LaTeX, and `alt` is all of its source
	// with the "$", which is what a reader copies.
	math:          Math,
}

Math :: enum u8 {
	None,
	Inline, // "$…$": the style of a formula in a line of text
	Display, // "$$…$$": the style of a formula that stands alone
}

// The formula of a span. False for a span of no formula.
formula_target :: proc(doc: ^Document, span: Span) -> (target: Target, ok: bool) {
	target = image_target(doc, span) or_return
	return target, target.math != .None
}

// A text does not change after the parser made it (`text_make`). Its
// spans and its bytes are one piece of memory, the spans first, so a
// text costs one allocation and a block has two slices for it. A text
// with no span has no memory.
Text :: struct {
	bytes: []u8, // UTF-8
	spans: []Span,
}

// The source of a cell of a table between the pipes around it, from the
// start of its block. A cell that the line of its row does not have has
// `MISSING` in its start, and the end of the line of its row as both
// offsets: the edges of a table are in the order of the source.
Cell_Edge :: [2]u32

MISSING :: u32(1) << 31

edge_missing :: proc(edge: Cell_Edge) -> bool {
	return edge[0] & MISSING != 0
}

edge_start :: proc(edge: Cell_Edge) -> u32 {
	return edge[0] & ~MISSING
}

Block_Kind :: enum u8 {
	Paragraph,
	Heading,
	Code,
	Rule,
	Table,
}

Marker :: enum u8 {
	None,
	Bullet,
	Number,
	Task_Open,
	Task_Done,
	// The first block of the definition of a footnote ("[^label]: "):
	// `number` is the number of the footnote, 0 for one with no
	// reference.
	Note,
	// The title of an alert ("> [!NOTE] Title"): the first block of text
	// in it, to the end of the line of its tag, with no text for the tag.
	// `number` has the kind and the fold (`alert_of`).
	Alert,
}

// A container that blocks are in (`Shape.nest`): a quote, or an item of
// a list (a level of a list: each item of it is one more container at
// that level).
Nest_Kind :: enum u8 {
	None,
	Quote,
	Item,
	// An alert or callout: a quote of the source ("> [!NOTE]") that the
	// page shows as a card. It counts in `quote_depth`, for the marks of
	// the source.
	Alert,
	// The kinds of raw HTML have the bit of 4 (`HTML_BITS`): they have no
	// marks in the source, and count in `html_depth`, not in
	// `quote_depth`.
	// A "<details>": a container that folds as an alert does, with no
	// card and no room at its sides.
	Details     = 4,
	// A "<blockquote>": a quote, with the bar and the room of one.
	Html_Quote  = 5,
}

// How many containers a block knows the kinds of (`Shape.nest`).
NEST_MOST :: 21

// The kind of the container at a level of a block, from 0 for the outer
// one; `.None` past the ones that it knows.
nest_at :: proc(b: ^Block, level: int) -> Nest_Kind {
	if level < 0 || level >= NEST_MOST {
		return .None
	}
	return Nest_Kind((b.nest >> uint(3 * level)) & 7)
}

// How many containers a block is in.
nest_depth :: proc(b: ^Block) -> int {
	return b.list_depth + b.quote_depth + html_depth(b)
}

// The lowest bit of each level of `Shape.nest`.
@(private)
LEVEL_BITS :: 0o111111111111111111111

// The bit of each level of `Shape.nest` that only the kinds of raw HTML
// have.
@(private)
HTML_BITS :: LEVEL_BITS << 2

// True for a kind of raw HTML (`HTML_BITS`).
nest_is_html :: proc(kind: Nest_Kind) -> bool {
	return u8(kind) & 4 != 0
}

// How many containers of raw HTML a block is in: no count of the source
// as `quote_depth` is, but the levels of its `nest`. One past `NEST_MOST`
// is none.
html_depth :: proc(b: ^Block) -> int {
	#assert(int(Nest_Kind.Details) & 4 != 0 && int(Nest_Kind.Html_Quote) & 4 != 0)
	return int(intrinsics.count_ones(b.nest & HTML_BITS))
}

// How many quote bars a block has (records of the layout, with the
// cards of alerts): one for each quote and alert of the source, and one
// for each "<blockquote>" of raw HTML; none for a list and a
// "<details>". A block in no container of raw HTML takes one load.
quote_bars :: proc(b: ^Block) -> int {
	return b.quote_depth + (b.nest & HTML_BITS == 0 ? 0 : html_quote_depth(b))
}

// True for two blocks in as many containers of each kind but lists:
// quotes of the source, and containers of raw HTML.
same_containers :: proc(a, b: ^Block) -> bool {
	return a.quote_depth == b.quote_depth && html_depth(a) == html_depth(b) && html_quote_depth(a) == html_quote_depth(b)
}

// True for code with no fence of the source: indented code, not the
// code of a "<pre>" (which shows as its HTML at the caret).
indented_code :: proc(b: ^Block) -> bool {
	return b.kind == .Code && !b.fenced && !b.two_shapes
}

// A table of Markdown, with a row on each line of pipes: not a table of
// raw HTML (`html_table`), which is edited as its HTML and whose cells
// have no pipes. The edits and the copies that write rows of pipes are
// for this one only.
markdown_table :: proc(b: ^Block) -> bool {
	return b.kind == .Table && !b.two_shapes
}

// How many levels of a kind a block knows, with no loop over them.
nest_count :: proc(b: ^Block, kind: Nest_Kind) -> int {
	k := u64(kind)
	match := u64(LEVEL_BITS)
	for bit in 0 ..< u64(3) {
		plane := (b.nest >> bit) & LEVEL_BITS
		match &= (k >> bit) & 1 != 0 ? plane : ~plane
	}
	return int(intrinsics.count_ones(match))
}

// How many "<details>" a block is in (`Nest_Kind.Details`).
details_depth :: proc(b: ^Block) -> int {
	return nest_count(b, .Details)
}

// How many "<blockquote>" of raw HTML a block is in
// (`Nest_Kind.Html_Quote`).
html_quote_depth :: proc(b: ^Block) -> int {
	return nest_count(b, .Html_Quote)
}

// How many containers start at a block and end at it (`Shape.opens`,
// `Shape.closes`). Each is one byte, which stops at 255: that is all of
// the containers of a block in more than 255 of them.
nest_opens :: proc(b: ^Block) -> int {
	return b.opens == 255 ? nest_depth(b) : int(b.opens)
}

nest_closes :: proc(b: ^Block) -> int {
	return b.closes == 255 ? nest_depth(b) : int(b.closes)
}

// Where a block stands in a list, for the space above it.
Spacing :: enum u8 {
	Block, // a block of its own
	List_Start, // first block of the first item of a top-level list
	Item, // first block of another item
	Continuation, // a later block of an item
}

// What a block is for a layout, but its texts: each field has one value,
// so two of these compare with `==`. A new field that a layout reads goes
// in here (or, a text, in `Block` and in `layout_equal`).
Shape :: struct {
	kind:        Block_Kind,
	marker:      Marker,
	spacing:     Spacing,
	level:       u8, // heading: 1 to 6
	// How many empty paragraphs come after the block: lines of the
	// source with nothing in them that are a paragraph of their own when
	// text is typed into them (`empties.odin`). The page shows each as
	// an empty line. Small, and here, so a block is no larger for it.
	empties:     u16,
	// How many of the containers of the block (`nest`), from the inner
	// one out, start at it: it is their first block. The others go on
	// from the block before it. A quote with two paragraphs is one
	// container for the two; two quotes are two.
	opens:       u8,
	// How many of its containers end at it, from the inner one out: it is
	// their last block.
	closes:      u8,
	number:      int, // marker == .Number
	list_depth:  int,
	// The quotes of the source (its ">" marks), which the edits read; no
	// "<blockquote>" of raw HTML. The bars of a block are `quote_bars`.
	quote_depth: int,
	columns:     int, // table
	// The containers that the block is in, from the outer one in: a
	// kind (`Nest_Kind`) in each 3 bits, the outer one in the lowest
	// three. `nest_depth` of them, up to `NEST_MOST`; a
	// deeper one is not in here. A list in a quote and a quote in a list
	// differ in this.
	nest:        u64,
	// The mark of the line of the block is in its text, as a mark that
	// shows (`Document.reveal`): the "#" of a heading, the ">" of a quote.
	mark_shown:  bool,
	// The block is of the definition of a footnote: its first block
	// (`marker` is `.Note`), a later block of its item, or a block of a
	// list in its text. The bubble of a footnote has the text of these
	// (`note_text`).
	noted:       bool,
	// A list item with nothing in it at the caret whose mark has nothing
	// after it ("-", "1."): the mark is plain text that is being typed,
	// no list item yet (`typed_mark`). A layout draws no bullet and no
	// number for it and puts it where its line starts.
	typed:       bool,
	// Where the lines of a paragraph or a heading stand in its width:
	// raw HTML says it ("<p align="center">", "<center>"), for its own
	// text and for the Markdown blocks in it.
	align:       base.Align,
	// Raw HTML before the lines of the block says something of it: a
	// tag that started before it says where its lines stand
	// ("<div align="center">" and Markdown after an empty line), or it
	// is a later block of one block of HTML. A parse that starts at
	// such a block does not know what that HTML said (`starts_piece`).
	// No layout reads this; it is here so that the compare of two
	// blocks sees a tag that an edit opened or closed before a block.
	inside:      bool,
	// The text of the paragraph shows as the text of a code block does:
	// in the card of one, in the font of code. For a block of HTML as
	// its source (`Block.html_source`), which is a paragraph for the
	// keys and a code block for the eye.
	card:        bool,
	// A fenced code block that an extension draws as a figure (a
	// diagram): the number of that extension (`extension.claims`), 0 for
	// each other block. The parser asks the extensions one time; all
	// code after it reads this.
	figure:      u8,
	// A block with a `figure` shows as code: the caret is in it
	// (`Document.reveal`), as a block of HTML shows as its source there.
	// A layout draws the figure of such a block only while this is false.
	as_code:     bool,
}

// The containers of a block took the room of a heading level that was
// an `int`: a part of the document has room for its blocks
// (`PART_ROOM`), so a shape is no larger.
#assert(size_of(Shape) == 56)

Block :: struct {
	// What a layout reads: the shape and the texts. Two blocks that are
	// the same in these get the same records (`layout_equal`).
	using shape: Shape,
	text:        Text, // paragraph, heading, code
	language:    string, // code: the info string's first word
	// Table: row-major cells, the first row is the header. Each of the
	// two is memory of its exact size, which the parser makes when the
	// table ends.
	cells:       []Text,
	aligns:      []base.Align,

	// What no layout reads. A change to one of these needs no new records.
	// The start of the block's first line in the source; for the first
	// block of a list item or a quote, the line of their mark. Counted
	// from the start of the block's part (`Part.source`), so a change
	// of the source moves the blocks after it with one number for each
	// part. See `block_source`.
	source:      int,
	// Table: the source of each cell between the pipes around it, as the
	// parser splits the lines, counted from `source` (`cell_edge`).
	edges:       []Cell_Edge,
	// A task marker: the byte between its "[" and "]", counted as
	// `source` is; 0 for no task. Its line: `task_line`.
	task_mark:   int,
	done:        bool, // the block stands directly in a checked task item
	fenced:      bool, // code: between two fence lines, not code by its indent
	// A text of the block has an image (`is_object`): a layout looks
	// for the sizes of the pictures of such a block only.
	pictured:    bool,
	// Code in a fence that has its closing fence: the last line of the
	// block. The parser says: a line of the block after the fence that
	// is no line of the code.
	closed:      bool,
	// A tag of raw HTML says where the lines stand (`Shape.align`, also
	// `left`): the reader's text alignment does not change it
	// (`layout.block_align`). In the room that the block has before
	// `end_spaces`.
	aligned:     bool,
	// How many spaces and tabs the source has after the end of the text
	// of a paragraph or a heading, on its last line: Markdown leaves
	// them out of the text, and a caret has a place after each of them
	// (`Address.spaces`). 0 for each other block. Counted with the empty
	// paragraphs (`count_empties`).
	end_spaces:  u16,
	// The block has another shape with the caret in it in Edit Mode, so
	// the blocks are parsed again for a caret that comes to it or goes
	// (`reveal_block` of the core). It is text of a block of raw HTML
	// (`html_block_end`): the HTML shows as its source and not as what
	// it says, in one block for all of it. Or it is a fenced code block
	// of the language "math" (`math_block`): a paragraph with one
	// formula, and the code block that it is in the source.
	two_shapes:  bool,
	// The block is such a block of HTML as its source: each line of it
	// as it is, in the font of code. Return in it is a line break.
	html_source: bool,
	release:     Release_Role,
	// How many bytes of the source the lines of the block have, from
	// `source`: to the start of the line after its last one (the
	// parser says; the closing fence of code and the line under a
	// heading are lines of the block, the empty lines after it are not).
	lines:       u32,
	item:        int, // the list item that the block stands directly in: a number from 1, 0 for none
	// For each level of `nest` (a bit from the outer one): an item of a
	// numbered list, also when it is a task.
	ordered:     u32,
	// For each level of `nest`: the block is the first of a list there
	// (two lists can follow each other, as `1.` and `2)` do).
	lists:       u32,
}

// The limit of the parser for the uses of definitions of links, for a
// text of a size: see `MD_PARSER.ref_def_use` in the parser copy.
@(private)
defs_limit :: proc(size: int) -> int {
	return 16 * min(size, 1024 * 1024 / 16)
}

// The definition of a link in the source ("[name]: target").
Def :: struct {
	start, end: int, // its range of the source
	// A number for the first word of its name, small letters for
	// capital ones (`word_number`). Text that uses the definition has
	// that word. `always`: the name has a byte that this does not
	// cover (a letter that is not ASCII, a backslash), so each text
	// can use it.
	word:       u64,
	always:     bool,
}

// A number for a word, the same for capital and small ASCII letters
// (the FNV-1a hash of its bytes, with small letters for capital ones).
@(private)
word_number :: proc(word: []u8) -> (number: u64) {
	number = 0xcbf29ce484222325
	for ch in word {
		number = (number ~ u64(ch >= 'A' && ch <= 'Z' ? ch + 32 : ch)) * 0x100000001b3
	}
	return
}

// True for a byte that ends a word of a name: white space and the two
// brackets.
@(private)
ends_word :: proc(ch: u8) -> bool {
	return ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' || ch == '[' || ch == ']'
}

// True for a word of a name that `word_number` covers: the parser takes
// two names as one by rules for all of Unicode (capital and small
// letters, kinds of white space), and a backslash is a byte of a name.
@(private)
plain_word :: proc(word: []u8) -> bool {
	for ch in word {
		if ch >= 0x80 || ch == '\\' || ch < ' ' {
			return false
		}
	}
	return true
}

// Fills in what a definition says of its name. `text` is its source,
// from the "[" of the name on.
@(private)
def_name :: proc(def: ^Def, text: []u8) {
	at := 1
	for at < len(text) && (text[at] == ' ' || text[at] == '\t') {
		at += 1
	}
	first := at
	for at < len(text) && !ends_word(text[at]) {
		at += 1
	}
	def.word = word_number(text[first:at])
	// A name that starts in the next line is not covered either.
	def.always = first == at || !plain_word(text[first:at])
}

// How many blocks a part of the document has at most: the number that
// a part had when it was 16 KB of larger blocks, kept so that a smaller
// block changes no number of the layout. A jump to a place lays out a
// part from its top, so another number moves the cost of a jump. With
// a block of 176 bytes a part is a little over 10 KB, for which the
// system's allocator gives `PART_ROOM`.
PART_BLOCKS :: 59

// The size of the system's allocator that a part is in (its sizes
// there are 10, 12, 14, 16, and 20 KB), less the few bytes that the
// allocator of the core puts before a part.
PART_ROOM :: 12 * 1024 - 64

// A part of the document: blocks that are next to each other. The blocks
// are in parts, not in one array, so that a change to the document moves
// the blocks of one part only, and so that the layout can keep its records
// for each part by itself (`layout.Part`). A block stays at its address
// while its part has the same blocks.
Part :: struct {
	blocks: [PART_BLOCKS]Block,
	count:  int,
	// Where the part is in the source: the start of the first line of
	// its first block, and how many lines of the source end before it.
	// The offsets of its blocks count from here.
	source: int,
	line:   int,
}

// A larger block is a larger size of the allocator for each part.
#assert(size_of(Part) <= PART_ROOM)

Document :: struct {
	// A line break of the source in a paragraph (a soft break) is a line
	// break of its text, as the web page shows it when Settings → Reading
	// → Strict line breaks is off; false: a space, so the lines flow into
	// one. The same number of bytes in the text either way. Each parse of
	// a piece of the document takes it from the document.
	line_breaks: bool,
	release:     bool,
	// An offset of the source whose marks show as text: each element
	// that has the offset in it or at one of its ends (bold text, code,
	// a link) has its two marks in the text of its block, as text of
	// the style `.Mark`. An editor sets it to the place of its caret,
	// so the marks around the caret show (`prepare`, `reveal_block`).
	// It is there only while a text has such marks: none for a reader,
	// and none for an offset that is in no element.
	reveal: Maybe(int),
	// The bytes at the start of the source that are no Markdown
	// (`hidden_start`: a byte order mark, front matter), and if its first
	// line opens front matter that nothing closes. A parse of all sets
	// them; an edit that can change them is one (`prepare`).
	hidden:   int,
	unclosed: bool,
	parts:  [dynamic]^Part,
	starts: [dynamic]int, // for each part, the number of its first block
	count:  int, // the blocks of all parts
	// What the links and the images of the texts name (`Span.link`,
	// `Span.image`).
	links:  [dynamic]Target,
	// The footnotes of the document, from the last parse of all of the
	// source. A change of a piece keeps them: it is a parse of the piece
	// only when the piece has the footnotes that it had, in their order,
	// and then only their offsets change (`piece_notes`,
	// `notes_commit`).
	notes:       Footnotes,
	// The definitions among them in the order of the parser's hash of
	// their labels: for a label, if a definition has it (`label_known`).
	note_labels: []Note_Label,
	// How many links the last parse of all of the source gave. An edit
	// adds the links of its blocks and takes none out; see `prepare`.
	links_parsed: int,
	// A table keeps a number of cells that is of the size of all of
	// the source at most (`MIN_TABLE_CELLS`), so another size can be
	// another table at any distance: the cells of the largest table so
	// far, and if a table lost rows to the limit. An edit takes
	// nothing off the first; see `prepare`.
	cells_most:  int,
	cells_cut:   bool,
	// The parser has a limit for the uses of definitions: 16 times the
	// size of what it parses, 1 MB at most (`defs_limit`). What the
	// uses so far count for in it, if a use had no room (it is text
	// then, and each use after it), and the longest definition. An
	// edit adds to the first and takes nothing off; see `prepare`.
	defs_used:   int,
	defs_cut:    bool,
	// The source has a tag of raw HTML whose text does not show
	// ("<script>", "<template>"). Where such a tag ends is its end tag,
	// which can be far from it: an edit of such a document is a parse
	// of all of it, since an edit at the end tag changes what shows at
	// the start tag.
	hides:       bool,
	def_longest: int,
	// The list items so far: an item gets the next number, and no item
	// of the document has the number of another, also after edits.
	items:  int,
	// The definitions of links in the source ("[name]: target"): their
	// ranges of it, in its order. One changes text at any distance, so
	// a parse of a piece of the source gets the definitions of the
	// rest of it, and an edit that changes one is a parse of all.
	defs:   [dynamic]Def,
	// A definition has the mark of a quote between its lines, so its
	// text is no definition at another place. Then each edit is a parse
	// of all of the source.
	defs_marked: bool,
	// The Markdown text that the blocks came from. Each block has a range
	// of it (`block_source`), and a change to a block in place changes it
	// too (`set_task_done`), so it is always the text of the blocks.
	source: []u8,
	// How many bytes the memory of the source has, when that is more
	// than the source (`next_source`); 0 for no more.
	source_room: int,
	// The memory of the source of before the last edit, all of its
	// room, and how many of its first bytes are the ones of the source
	// now. The source of the next edit is made in it, with a copy of
	// only the bytes after those: a key that is typed into a large
	// text copies the text after the key, into memory that is there,
	// and not all of the text into new memory.
	spare:      []u8,
	spare_same: int,
	// Goes up with each change of the blocks or of their texts
	// (`changed`), for a reader of them that keeps what it read (an
	// accessibility client of a host). Atomic: read with no lock.
	revision:   int,
}

// Notes a change of the blocks of a document or of their texts
// (`Document.revision`).
changed :: proc(doc: ^Document) {
	sync.atomic_add(&doc.revision, 1)
}

// The range of the source that a block has: from the start of its first
// line to the start of the first line of the next block. So the ranges
// of all blocks are the source, with no byte two times. A block has the
// lines after it that are not a block: empty lines, the end of a code
// fence, raw HTML, the definition of a link. The first block also has
// such lines before it.
block_source :: proc(doc: ^Document, block: int) -> (start, end: int) {
	start = block == 0 ? 0 : block_start(doc, block)
	end = block + 1 < doc.count ? block_start(doc, block + 1) : len(doc.source)
	return
}

// The start of the first line of a block in the source.
block_start :: proc(doc: ^Document, block: int) -> int {
	part, slot := locate(doc, block)
	return doc.parts[part].source + doc.parts[part].blocks[slot].source
}

// The last block that starts at an offset of the source or before it; 0
// when the first block starts after it. The document has a block.
block_at_offset :: proc(doc: ^Document, offset: int) -> int {
	// The last part that starts at the offset or before it, then the
	// last block in it.
	lo, hi := 0, len(doc.parts)
	for lo < hi {
		mid := (lo + hi) / 2
		if doc.parts[mid].source <= offset {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	if lo == 0 {
		return 0
	}
	part := doc.parts[lo - 1]
	first, last := 0, part.count
	for first < last {
		mid := (first + last) / 2
		if part.source + part.blocks[mid].source <= offset {
			first = mid + 1
		} else {
			last = mid
		}
	}
	return doc.starts[lo - 1] + first - 1
}

// `block_at_offset`, and if the offset is in the lines of the block:
// false for one in the empty lines after it, and before the first block
// (front matter, a definition of a link at the start).
block_of_offset :: proc(doc: ^Document, offset: int) -> (block: int, inside: bool) {
	block = block_at_offset(doc, offset)
	return block, offset >= block_start(doc, block) && offset <= content_end(doc, block)
}

// How many lines of the source end between two offsets. A line ends
// with LF, CR LF (counted at its LF), or CR alone, as the parser reads
// lines.
@(private)
count_lines :: proc(source: []u8, from, to: int) -> (count: int) {
	first, last := max(from, 0), min(to, len(source))
	if first >= last {
		return 0
	}
	return count_line_ends(source, first, last)
}

// A walk over the lines of a part: the line of an offset, then of a
// later one, with a count of the lines between the two only. It starts
// at the part (`part_lines`).
Line_Walk :: struct {
	line, counted: int, // the line of the offset `counted`, from 1
}

part_lines :: proc(part: ^Part) -> Line_Walk {
	return {part.line + 1, part.source}
}

// The source line, from 1, of an offset at `counted` of the walk or
// later.
line_to :: proc(doc: ^Document, walk: ^Line_Walk, at: int) -> int {
	walk.line += count_lines(doc.source, walk.counted, at)
	walk.counted = at
	return walk.line
}

// The source line of the mark of a task, from 1; 0 for a block that is
// no task. `part` is the part of the block.
task_line :: proc(doc: ^Document, part: ^Part, b: ^Block) -> int {
	if b.task_mark == 0 {
		return 0
	}
	return part.line + count_lines(doc.source, part.source, part.source + b.task_mark) + 1
}

// Makes the offsets of the blocks of some parts count from their part,
// and says where each of those parts is in the source. Before it, the
// offsets of their blocks count from the start of the source; the part
// before them, when there is one, is in order.
@(private)
anchor :: proc(doc: ^Document, first, last: int) {
	for p in first ..= min(last, len(doc.parts) - 1) {
		part := doc.parts[p]
		base := part.blocks[0].source
		part.line = p == 0 ? count_lines(doc.source, 0, base) : doc.parts[p - 1].line + count_lines(doc.source, doc.parts[p - 1].source, base)
		part.source = base
		for &b in part_blocks(part) {
			move_block(&b, -base)
		}
	}
}

// Moves the offsets of a block in the source.
@(private)
move_block :: proc(b: ^Block, by: int) {
	b.source += by
	if b.task_mark > 0 {
		b.task_mark += by
	}
}

// Adds a block at the end of the document.
append_block :: proc(doc: ^Document, b: Block) {
	if len(doc.parts) == 0 || doc.parts[len(doc.parts) - 1].count == PART_BLOCKS {
		append(&doc.parts, new(Part))
		append(&doc.starts, doc.count)
	}
	part := doc.parts[len(doc.parts) - 1]
	part.blocks[part.count] = b
	part.count += 1
	doc.count += 1
}

// The part that has the block with a number, and the place of the block
// in it. The number must be one of a block of the document.
locate :: proc(doc: ^Document, block: int) -> (part, slot: int) {
	// The last part that starts at or before the block.
	lo, hi := 0, len(doc.starts)
	for lo < hi {
		mid := (lo + hi) / 2
		if doc.starts[mid] <= block {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo - 1, block - doc.starts[lo - 1]
}

// The block with a number, from 0. For one block: a procedure that goes
// through the blocks goes through the parts.
block_at :: proc(doc: ^Document, block: int) -> ^Block {
	part, slot := locate(doc, block)
	return &doc.parts[part].blocks[slot]
}

// The blocks of a part.
part_blocks :: proc(part: ^Part) -> []Block {
	return part.blocks[:part.count]
}

text_destroy :: proc(t: ^Text) {
	// The memory of a text starts at its spans.
	free(raw_data(t.spans))
	t^ = {}
}

// A text while the parser makes it. The parser has one for the text of
// a block and one for a table cell, and uses them again for each text:
// their arrays grow a few times for a document, not for each block.
@(private)
Builder :: struct {
	bytes: [dynamic]u8,
	spans: [dynamic]Span,
}

// The text that a builder holds, in memory of its exact size. The
// builder is empty after it and keeps its room.
@(private)
text_make :: proc(b: ^Builder) -> (t: Text) {
	if len(b.spans) > 0 {
		spans_size := len(b.spans) * size_of(Span)
		memory, _ := mem.alloc_bytes_non_zeroed(spans_size + len(b.bytes), align_of(Span))
		t.spans = mem.slice_data_cast([]Span, memory[:spans_size])
		t.bytes = memory[spans_size:]
		copy(t.spans, b.spans[:])
		copy(t.bytes, b.bytes[:])
	}
	clear(&b.bytes)
	clear(&b.spans)
	return
}

@(private)
builder_destroy :: proc(b: ^Builder) {
	delete(b.bytes)
	delete(b.spans)
	b^ = {}
}

// Sets the state of the task whose mark is on a source line, in place: the
// marker of the item, and `done` of each block that stands directly in it
// (not of the items inside it, which have their own state). False when no
// task has its mark on that line. The result is the same as a new parse
// of the source with that mark changed, and the source gets that mark.
// `mark` gets the offset of the byte of the mark in the source when that
// byte changed, and `was` the byte that it had ("x" or "X").
set_task_done :: proc(doc: ^Document, line: int, done: bool, mark: ^int = nil, was: ^u8 = nil) -> bool {
	// The last part that starts on the line or before it.
	lo, hi := 0, len(doc.parts)
	for lo < hi {
		mid := (lo + hi) / 2
		if doc.parts[mid].line < line {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	if line <= 0 || lo == 0 {
		return false
	}
	p := lo - 1
	part := doc.parts[p]
	// The lines of the marks go up with the blocks.
	lines := part_lines(part)
	for &b, slot in part_blocks(part) {
		if b.task_mark == 0 {
			continue
		}
		at := line_to(doc, &lines, part.source + b.task_mark)
		counted := lines.counted
		if at < line {
			continue
		}
		if at > line {
			break
		}
		b.marker = done ? .Task_Done : .Task_Open
		b.done = done
		changed(doc)
		if mark != nil && doc.source[counted] != (done ? 'x' : ' ') {
			mark^ = counted
			if was != nil {
				was^ = doc.source[counted]
			}
		}
		doc.source[counted] = done ? 'x' : ' '
		// The memory for the source of the next edit has this byte too
		// when it is one of the bytes that the two have in common: a
		// write of the source in place writes there as well.
		if counted < doc.spare_same {
			doc.spare[counted] = doc.source[counted]
		}
		// The later blocks of the same item, which can come after
		// lists inside it. The item is over where its list is.
		from := slot + 1
		for later in doc.parts[p:] {
			for &next in part_blocks(later)[from:] {
				if next.list_depth < b.list_depth {
					return true
				}
				if next.item == b.item {
					next.done = done
				}
			}
			from = 0
		}
		return true
	}
	return false
}

// Frees all that a block owns.
@(private)
block_destroy :: proc(b: ^Block) {
	text_destroy(&b.text)
	delete(b.language)
	for &cell in b.cells {
		text_destroy(&cell)
	}
	delete(b.cells)
	delete(b.edges)
	delete(b.aligns)
	b^ = {}
}

destroy :: proc(doc: ^Document) {
	notes_destroy(&doc.notes)
	delete(doc.note_labels)
	doc.note_labels = nil
	for part in doc.parts {
		for &b in part_blocks(part) {
			block_destroy(&b)
		}
		free(part)
	}
	delete(doc.parts)
	delete(doc.starts)
	for link in doc.links {
		delete(link.address)
		delete(link.alt)
		delete(link.dark)
	}
	delete(doc.links)
	delete(doc.defs)
	delete(doc.source)
	delete(doc.spare)
	doc^ = {}
}

// The span that holds the byte at `index`.
span_at :: proc(t: ^Text, index: int) -> ^Span {
	return &t.spans[span_index(t, index)]
}

// The number of the span that holds the byte at `index`: the first one
// that ends after it. The text has one span or more.
span_index :: proc(t: ^Text, index: int) -> int {
	lo, hi := 0, len(t.spans) - 1
	for lo < hi {
		mid := (lo + hi) / 2
		if t.spans[mid].end <= index {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}
