# md4c

The Markdown parser of the core: https://github.com/mity/md4c, commit
`f9e5eb232b95b737373ae706648cb75bd259ed1a` (0.6.0 development), MIT license
(`LICENSE.md`).

Only the files the core needs are here: `md4c.c`, `md4c.h`, and the
entity table `entity.c`, `entity.h`. They are the files of that commit
with six changes, each a patch file here. The first, `source-offsets.patch`: the parser says where things
are in the source, through five new optional callbacks at the end of
`MD_PARSER`. `block_offset` gives the start of each block and where its
lines end (the closing fence of code and the line under a heading are
lines of the block; the blank lines after it are not), `ref_def` the
range of each definition of a link, `ref_def_use` each use of a
definition with what it counts for in the parser's limit for such uses,
`mark_offset` the range of each mark of the inline syntax (the two
marks of bold text, of code, of a link) with the range of its element,
and `line_offset` each line of the text of a heading and of a
paragraph with the start of its line of the source (what is between the two is the marks of the
line).
The parser knows these, but upstream gives them to no callback, and the
core needs them: a block must know its range of the source and its lines, and a parse
of a piece of the source must have the definitions of the rest of it
and must know that the limit, which is of the size of the text that is
parsed, cuts no use in the piece that a parse of all would keep; and an
edit that takes text out must know the two marks of each style, to keep
the one whose text stays, and an editor shows the marks of the element
that its caret is in.

The second, `footnotes-in-place.patch`, is the flag
`MD_FLAG_FOOTNOTESINPLACE` beside upstream's `MD_FLAG_FOOTNOTES`.
Upstream reads a definition as lines of a paragraph, gives the
definitions that have a reference at the end of the document, and has
no inline footnote. An editor shows a definition where it is in the
source. With the flag, a definition `[^label]:` is a container, as an
item of a list is, and `MD_BLOCK_FOOTNOTE_DEF` is around its blocks in
their place (its lines go on with an indent of two columns from the
mark; one with no reference is given too, and one with no text can
come right after a paragraph); `^[text]` is an inline footnote
(`MD_SPAN_FOOTNOTE_REF_DETAIL.is_inline`); blanks around the label of a
reference are not of the label, and a label has no line break; a
footnote can be in the text of a link; the detail of a reference says
where it and its label are in the input and which definition it is of;
and the callback `footnote_known` at the end of `MD_PARSER` lets a
parse of a piece of a document ask if a label has a definition in the
rest of it. For that answer the host keeps the labels, and two
functions give it the parser's own hash and comparison of labels
(`md_footnote_label_hash`, `md_footnote_label_same`), so the parser is
the only one that says which labels are the same. Without the flag the
parser is as upstream.

There is no other change, and there must be none without the same
reason: something that only the parser knows. A form of Markdown that
the parser reads is read there, not by a scan of the source in the
core: two readers of the same source do not agree in each case. `build.sh` compiles them into
`libmdcore.a` with the public names changed (`mdcore_md_parse`,
`mdcore_entity_lookup`, and the two for labels), so a host app that links another copy has no
symbol conflict.

To update: copy the same four files from a newer commit, apply the six
patches in this folder (`patch -p1 < source-offsets.patch`, then
`patch -p1 < footnotes-in-place.patch`, then
`patch -p1 < math-flanks.patch`, then
`patch -p1 < table-cells.patch`, then
`patch -p1 < alert-tags.patch`, then
`patch -p1 < cjk-emphasis.patch`), make each patch file again
from the files before and after it, and change the commit above. The
tests of the core check each block's place and each definition
(`markdown-core/test.sh`).

The third, `math-flanks.patch`, is for `MD_FLAG_LATEXMATHSPANS`, and
makes the marks of an equation what the web renderer of the app reads
as such. One "$" with a blank on its inner side is no mark, so
"a $ b $ c" is text with two signs of money ("$$" has no such rule: a
formula that stands alone can start with a line break). And what is on
the outer side of a mark does not count: upstream wants a blank or
punctuation there, so "a$x$b" and a formula in text of a script with no
blanks between its words would be text.

The fourth, `table-cells.patch`, puts the source of each cell of a
table in `MD_BLOCK_TD_DETAIL`: `beg` and `end` are what is between the
pipes around it (with its spaces), and `missing` is a cell that the line
of its row does not have (its `beg` and `end` are the end of that line,
so the cells are in the order of the source). Only the parser knows which pipes end a cell:
one in a code span or in a tag of raw HTML does not, and a run of more
than 32 backticks opens no code span. The edits of an editor that clear
cells or move a row up to the header need these edges.

The fifth, `alert-tags.patch`, is for `MD_FLAG_ADMONITIONS`, and reads
the tags of alerts as the web renderer of the app reads them: any type
of a letter and then letters, digits, "-" and "_" ("> [!NOTE]", the
callouts of Obsidian, "> [!faq]"), with a fold mark ("-" or "+") after
the "]" or not, and a title after the tag. Upstream reads only GitHub's
five types, alone on their line, and makes the line blank. The line of
the tag is the first block of the admonition, an `MD_BLOCK_H` of level
0 whose text is the title (none for no title), so its tag is the mark
of its line, as the "#" of a header is; the detail of
`MD_BLOCK_ADMONITION` gives the type as written, where the tag is, and
its fold mark.

The sixth, `cjk-emphasis.patch`, is for bold text in a script
with no blanks between its words. CommonMark reads "**" after
punctuation as the end of bold text only when a blank or punctuation
comes next, so the marks of "**注意：**文字" stay as text. With the patch,
punctuation at a run of two or more "*" counts as a letter when a CJK
character is on either side of the run. Fullwidth and halfwidth forms are
CJK characters here, fullwidth letters and digits too. A single "*", runs
of "_", and text with no CJK character are read as upstream reads them.
