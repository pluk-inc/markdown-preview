// Bindings for the md4c parser in pkg/md4c. build.sh compiles it into the
// library with these two names.
package document

import "core:c"

foreign import md4c_lib "system:mdcore_md4c"

Md_Block :: enum c.int {
	Doc,
	Quote,
	Ul,
	Ol,
	Li,
	Hr,
	H,
	Code,
	Html,
	P,
	Table,
	Thead,
	Tbody,
	Tr,
	Th,
	Td,
	Footnote_Def_Section,
	Footnote_Def,
	Admonition,
	Blank,
}

Md_Span :: enum c.int {
	Em,
	Strong,
	A,
	Img,
	Code,
	Ins,
	Del,
	Latexmath,
	Latexmath_Display,
	Wikilink,
	U,
	Spoiler,
	Superscript,
	Subscript,
	Footnote_Ref,
	Mark,
}

Md_Text :: enum c.int {
	Normal,
	Nullchar,
	Br,
	Softbr,
	Entity,
	Code,
	Html,
	Latexmath,
}

Md_Align :: enum c.int {
	Default,
	Left,
	Center,
	Right,
}

Md_Attribute :: struct {
	text:           [^]u8,
	size:           c.uint,
	substr_types:   [^]Md_Text,
	substr_offsets: [^]c.uint,
}

Md_Ol_Detail :: struct {
	start:          c.uint,
	is_tight:       c.int,
	mark_delimiter: c.char,
}

Md_Li_Detail :: struct {
	is_task:          c.int,
	task_mark:        c.char,
	task_mark_offset: c.uint,
}

Md_H_Detail :: struct {
	level: c.uint,
}

Md_Code_Detail :: struct {
	info:       Md_Attribute,
	lang:       Md_Attribute,
	fence_char: c.char,
}

Md_Table_Detail :: struct {
	col_count:      c.uint,
	head_row_count: c.uint,
	body_row_count: c.uint,
}

Md_Td_Detail :: struct {
	align:   Md_Align,
	// The source of the cell between its pipes (the patch of the table
	// cells, `pkg/md4c/README.md`); `missing`: the row has no such cell.
	beg:     c.uint,
	end:     c.uint,
	missing: c.int,
}

Md_A_Detail :: struct {
	href:        Md_Attribute,
	title:       Md_Attribute,
	is_autolink: c.int,
}

Md_Img_Detail :: struct {
	src:   Md_Attribute,
	title: Md_Attribute,
}

MD_FLAG_PERMISSIVEAUTOLINKS :: 0x4 | 0x8 | 0x400
MD_FLAG_TABLES :: 0x100
MD_FLAG_STRIKETHROUGH :: 0x200
MD_FLAG_TASKLISTS :: 0x800

// The Markdown that the core reads. Each pass of the parser has these.
MD_FLAGS :: MD_FLAG_TABLES | MD_FLAG_STRIKETHROUGH | MD_FLAG_TASKLISTS | MD_FLAG_PERMISSIVEAUTOLINKS | MD_FLAG_FOOTNOTES | MD_FLAG_FOOTNOTESINPLACE | MD_FLAG_LATEXMATHSPANS | MD_FLAG_ADMONITIONS

// Alerts and callouts: a quote whose first line starts with a tag
// ("> [!NOTE]", "> [!faq]- Title"); the parser copy reads any type, a
// fold mark, and a title (pkg/md4c/README.md).
MD_FLAG_ADMONITIONS :: 0x80000

// The tag of an alert, where it is in the input. `type` is the type as
// written; the line of the tag is the first line of text of the first
// block in it.
Md_Admonition_Detail :: struct {
	type:             Md_Attribute,
	tag_beg, tag_end: c.uint,
	fold:             c.char,
}

// "$…$" and "$$…$$" are formulas of math.
MD_FLAG_LATEXMATHSPANS :: 0x1000

// Footnotes, with each definition as a block in its place and the inline
// form (the second flag is not in upstream md4c: pkg/md4c/README.md).
MD_FLAG_FOOTNOTES :: 0x100000
MD_FLAG_FOOTNOTESINPLACE :: 0x1000000

// `id`, `ref_id`, and `label` are not read: the core counts the
// footnotes, with the inline ones (`append_reference`).
Md_Footnote_Ref_Detail :: struct {
	id:         c.uint,
	ref_id:     c.uint,
	label:      Md_Attribute,
	is_inline:  c.int,
	// Where the label (or the text of an inline footnote) is in the
	// input, with no blanks around it, and its size there.
	offset:     c.uint,
	size:       c.uint,
	// All of the reference, from its "[^" or "^[" to after its "]".
	beg, end:   c.uint,
	// Which of the definitions of the input it is of, from 0 in their
	// order; -1 for an inline footnote and for a label that the
	// document knows (`on_footnote_known`).
	definition: c.int,
}

// `id` and `ref_count` are not read: the core counts the footnotes, with
// the inline ones (`append_reference`).
Md_Footnote_Def_Detail :: struct {
	id:        c.uint,
	ref_count: c.uint,
	label:     Md_Attribute,
	offset:    c.uint, // where the label is in the input
}

Md_Parser :: struct {
	abi_version: c.uint,
	flags:       c.uint,
	enter_block: proc "c" (type: Md_Block, detail: rawptr, userdata: rawptr) -> c.int,
	leave_block: proc "c" (type: Md_Block, detail: rawptr, userdata: rawptr) -> c.int,
	enter_span:  proc "c" (type: Md_Span, detail: rawptr, userdata: rawptr) -> c.int,
	leave_span:  proc "c" (type: Md_Span, detail: rawptr, userdata: rawptr) -> c.int,
	text:        proc "c" (type: Md_Text, text: [^]u8, size: c.uint, userdata: rawptr) -> c.int,
	debug_log:   proc "c" (msg: cstring, userdata: rawptr),
	syntax:      proc "c" (),
	// Not in upstream md4c (pkg/md4c/README.md): the start of the source
	// line where a block starts, and of the line after its last line (for
	// a container block, its start), before the block comes.
	block_offset: proc "c" (type: Md_Block, beg, end: c.uint, userdata: rawptr),
	// Not in upstream md4c either: the range of the source of each
	// definition of a link, in the order of the source.
	ref_def:      proc "c" (start, end: c.uint, userdata: rawptr),
	// And: each use of a definition, with the size that it counts for
	// in the parser's limit for such uses, and if the limit had room.
	ref_def_use:  proc "c" (size: c.uint, accepted: c.int, userdata: rawptr),
	// And: the range of the source of each mark of the inline syntax,
	// right before the spans that the mark starts or ends.
	// With the range of the element that the mark starts or ends.
	mark_offset:  proc "c" (start, end, element_start, element_end: c.uint, userdata: rawptr),
	// And: each line of the text of a heading and of a paragraph, with
	// the start of its line of the source, before the text comes.
	line_offset:  proc "c" (line, start, end: c.uint, userdata: rawptr),
	// And: for a "[^label]" with no definition in what is parsed, if the
	// label has one elsewhere (what is parsed is a piece of a document).
	footnote_known: proc "c" (label: [^]u8, size: c.uint, userdata: rawptr) -> c.int,
}

Md_Entity :: struct {
	name:       cstring,
	codepoints: [2]c.uint,
}

@(default_calling_convention = "c")
foreign md4c_lib {
	@(link_name = "mdcore_md_parse")
	md_parse :: proc(text: [^]u8, size: c.uint, parser: ^Md_Parser, userdata: rawptr) -> c.int ---
	// The parser's hash of the label of a footnote, and true for two
	// labels that it reads as one: no second rule for that in the core.
	@(link_name = "mdcore_md_footnote_label_hash")
	md_footnote_label_hash :: proc(label: [^]u8, size: c.uint) -> c.uint ---
	@(link_name = "mdcore_md_footnote_label_same")
	md_footnote_label_same :: proc(a: [^]u8, a_size: c.uint, b: [^]u8, b_size: c.uint) -> c.int ---
	@(link_name = "mdcore_entity_lookup")
	entity_lookup :: proc(name: [^]u8, name_size: c.size_t) -> ^Md_Entity ---
}
