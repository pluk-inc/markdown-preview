// C API of the Markdown core (libmdcore.a).
//
// The host app owns a view with a surface (a CAMetalLayer on Apple systems,
// an mdcore_surface on Linux), the scroll position, and the input events.
// The core parses the Markdown, lays it out, and draws into the surface. Sizes and positions are in points; "document space" is the
// view's y plus the scroll offset.
//
// Threads: a call on a renderer can come from any thread. The core lets
// one call at a time work on a renderer, with one exception: mdcore_draw
// gives the renderer free before it waits for the display, so the other
// calls do not wait for a frame. Draws do not overlap, and mdcore_resize
// and mdcore_destroy wait for the draw in progress. Two renderers share
// nothing, so calls of mdcore_create can overlap, and so can calls on two
// renderers (a host warms the system with a renderer of its own on
// another thread). One thing stays with the host: no call uses a
// renderer after its mdcore_destroy began.
#ifndef MDCORE_H
#define MDCORE_H

#include <stdbool.h>
#include <stdint.h>

// A frame in a buffer of the GPU (DMABUF) that the core shares with a host on
// Linux. `fourcc` and `modifier` are those of drm_fourcc.h; the pixels are
// premultiplied, the top row first. The file descriptors stay the core's, and
// are open until the host calls `release`, one time, on any thread: the core
// then draws another frame there.
typedef struct mdcore_shared_image {
    int width, height;
    uint32_t fourcc;
    int planes;
    uint64_t modifier;
    int fds[4], strides[4], offsets[4];
    void (*release)(struct mdcore_shared_image *image);
} mdcore_shared_image;

// The surface of a view on Linux: memory for the pixels of a frame. The core
// draws a frame on the GPU and copies it there. `take` is called on the
// thread that draws, and can wait until the host has free memory. `give` is
// called there too, or in mdcore_resize, mdcore_release_drawables, and
// mdcore_destroy for memory that waited for a frame. The state of the
// renderer is not held then: `give` can ask for the page area. Its drawing
// is: neither may call mdcore_draw, mdcore_resize, mdcore_release_drawables,
// or mdcore_destroy, or wait for a thread that does.
typedef struct {
    void *user;
    // Memory for a frame of `width` by `height` pixels, or NULL for none:
    // the frame is then not drawn. `stride`: the bytes of a row, a multiple
    // of 4 and at least 4 * width.
    uint8_t *(*take)(void *user, int width, int height, int *stride);
    // Gives the memory back. `drawn`: it has a new frame, red, green, blue,
    // alpha, premultiplied, the top row first. Without it the host shows the
    // frame of before. `with_window`: of mdcore_draw_with_window.
    void (*give)(void *user, uint8_t *pixels, bool drawn, bool with_window);
    // NULL, or takes a new frame with no copy, on the thread that draws; `take`
    // and `give` are then not called for it. False when the host cannot show
    // such images: this frame and all later ones of the process go to memory.
    // So they do, with no call, where the driver cannot share. The GPU of the
    // core is held then: `share` keeps the image and returns, and makes no GL
    // call and waits for no other renderer.
    bool (*share)(void *user, mdcore_shared_image *image, bool with_window);
} mdcore_surface;

// Sets what the core calls, on the thread of the failure, before a failed
// check of its own ends the process. The message has the file, the line,
// and the numbers of the check, and no text of the document.
void mdcore_set_failure_handler(void (*handler)(const char *message));

// Creates a renderer that draws into the given surface: a CAMetalLayer, or
// on Linux a pointer to an mdcore_surface, which the core copies. With NULL, a
// renderer with no surface (for paper): it parses and lays out, and makes
// no GPU object. mdcore_draw and the calls that give pixels to it
// (mdcore_set_image_pixels, mdcore_set_image_frame, mdcore_draw_figures)
// do nothing: paper is laid out with mdcore_paper_lay_out.
void *mdcore_create(void *surface);

// Frees the renderer. The surface stays with the host.
void mdcore_destroy(void *ctx);

// A color: red, green, blue, alpha, not premultiplied.
typedef struct {
    uint8_t r, g, b, a;
} mdcore_color;

// The reader style. The fonts are font objects of the platform's text system
// (CTFont on Apple systems; on Linux those of mdcore_font_create) at any
// size; the core makes
// the sizes it needs and keeps its own reference. A null bold font falls back
// on the body font, a null heading font on the bold font, and a null body or
// code font on the system's.
typedef struct {
    const void *body_font;
    const void *bold_font;
    const void *heading_font;
    const void *code_font;
    double body_size;     // points
    double line_height;   // multiple of the body size
    double column_width;  // points; 0 = the full width of the view
    double page_padding;  // points, left and right of the column
    double column_inset;  // points, left and right inside the column
    mdcore_color text;
    mdcore_color secondary;
    mdcore_color link;
    mdcore_color code_background;
    mdcore_color code_border;
    mdcore_color code_block;   // the fill of the card of a code block
    mdcore_color rule;
    mdcore_color quote_bar;
    mdcore_color selection;
    mdcore_color find;         // the highlight of a match of Find
    mdcore_color find_active;  // and of the match that the reader is at
    mdcore_color selection_edge; // the line around selected cells of a table
    mdcore_color token;        // behind an item of a sequence of front matter
    mdcore_color token_hover;  // and behind the item below the pointer
    // The colors of the series of a chart in a diagram (the slices of a
    // pie, the boxes of a treemap) and of what a diagram marks as critical.
    // A color with alpha 0 keeps the diagram library's own color.
    mdcore_color chart[8];
    mdcore_color critical;
    // The colors of the roles of code, which a color extension gives the
    // text of a code block: keyword, string, comment, doc keyword, number,
    // type, builtin, declaration, function, variable, preprocessor,
    // attribute, url. A color with alpha 0 means the color of the text.
    mdcore_color code[13];
    // The zoom of the page: 1 (or 0) for none. The sizes above have it
    // already; a figure (a diagram) is made at the sizes of a page with no
    // zoom and is drawn this much larger, as a web page does it.
    double zoom;
    // The reader's alignment of the lines of paragraphs, headings, and
    // list items (the Text alignment setting): 0 the document's own, 1
    // left, 2 center, 3 right, 4 justified (each line as wide as the
    // column but the last one and one that ends with a line break). Text
    // that HTML aligns keeps its alignment, and code and tables keep
    // theirs.
    int text_align;
    // Settings → Reading → Strict line breaks: a line break of the source
    // in a paragraph is a space, and its lines flow into one. Off, as the
    // web page shows it: each such line break is a line break.
    bool strict_line_breaks;
    // Settings → Customize Theme → character and word spacing, in parts of
    // the size of the text (`em`), as the web page's `letter-spacing` and
    // `word-spacing`: room after each character, and more after each
    // space, of all text but code. 0 for none.
    double letter_spacing;
    double word_spacing;
    // The colors of the icon and the title of an alert or callout, by
    // kind, as the web page has them (`.markdown-alert-*`): note, tip,
    // important, warning, caution, abstract, question. The other kinds
    // take one of these, and a quote the soft color of text. A color with
    // alpha 0 takes the core's own one (GitHub's, on a light page).
    mdcore_color alert[7];
    // Paper, for print and export: the height of the printable area of a
    // page, in points; 0 for a view. On paper a table never scrolls
    // sideways (it fits its columns into the column of text), code wraps,
    // each alert shows open, and no picture or figure is higher than a
    // page. See mdcore_paper_lay_out.
    double paper;
    // Behind text in <mark> of raw HTML; the text keeps its color. Alpha
    // 0 takes the core's own one (the web page's yellow).
    mdcore_color highlight;
    // The page has the dark look of the system (or of the theme): a
    // picture of raw HTML with a <source> for prefers-color-scheme: dark
    // shows that picture, as a browser shows it.
    bool dark;
    // The room above the first block of the page, in points; 0 for the
    // core's own one (0.6 of the page padding). A page of one table has
    // the room of its sides there. The core uses the whole points of it,
    // as for the left edge of the column.
    double page_top;
    // The fonts of the page of release notes (mdcore_set_release_notes): of
    // its titles, and of its text of the medium weight. NULL takes the font
    // of headings.
    const void *title_font;
    const void *medium_font;
    // Paper that a host shows on a screen, with no surface of the core (a
    // pane of a terminal): a table that is wider than the text and a long
    // line of code keep their size and go sideways, as in a view
    // (mdcore_scrolling_codes, mdcore_code_scroll_to,
    // mdcore_paper_draw_wide). The rest stays as on paper.
    bool paper_scrolls;
} mdcore_style;

#ifdef __linux__
// A font for mdcore_style, of a family of the system ("sans-serif" and
// "monospace" too) with a CSS weight (400, 700). A family that is not
// installed gives the nearest one. The host releases it, also right after
// mdcore_set_style.
void *mdcore_font_create(const char *family, double size, int weight, bool italic);
void mdcore_font_release(void *font);

// Gives back the memory that the core keeps for the thread of the call. A
// host calls it at the end of each thread of its own that called the core.
void mdcore_thread_end(void);
#endif

// Sets the reader style. Call mdcore_resize after it to lay the document
// out with it. A renderer without a style uses the system fonts and the
// app's light palette. The page background is not part of the style: the
// core draws on a transparent surface.
void mdcore_set_style(void *ctx, const mdcore_style *style);

// The document is the page of release notes that the app writes, and shows
// with the layout of a changelog: a date, a large title, the version in a
// pill, and the items side by side. For a page that is only read: the items
// of a list are one block, so the calls that edit are not for it. Call it
// before mdcore_set_markdown: another value than before takes the text of
// the document away.
void mdcore_set_release_notes(void *ctx, bool on);

// Takes the text of the document, UTF-8. For a text that is the text
// before with a change (the same file, saved by another app), the layout
// stays for all that did not change: the core compares the blocks, makes
// only the changed parts again, and keeps the reader's place and the
// selection (one in the blocks that changed goes to the start of them). A
// text of another document is the same call; the host then scrolls to the
// top of the page and ends the selection. The text that the document
// has costs one comparison and no parse. Call mdcore_resize after it
// when the view has no layout yet.
void mdcore_set_markdown(void *ctx, const char *utf8, long length);

// Puts a text in the place of the bytes from `start` to `end` of the
// text of the document: the same result as mdcore_set_markdown with the
// full text after that change, for a host that knows what changed (a
// key that was typed). `start == end` puts the text in; an empty text
// takes the range out. The offsets are UTF-8 byte offsets in the text
// that the document has now (after each task that was set, see
// mdcore_set_task_checked), and must not cut a character. A range that
// reaches out of the text is cut to it.
void mdcore_replace_text(void *ctx, long start, long end, const char *utf8, long length);

// The caret of an editor: the place where typed text goes. A view has
// none until one of these calls gives it one, and the core draws it.
//
// Puts the caret at the text that is nearest to a point (x in the view,
// y in the space of the page) and ends the selection. False when no text
// is there, and for a point in the panel of front matter. In a document
// with no text, the caret is at its start.
bool mdcore_caret_set(void *ctx, double x, double y);

// Puts the caret at the start of the first text whose line is all in a
// range of the page (top to bottom, in the space of the page), and ends
// the selection: the place to type at when an editor starts with no
// click. With no such line (one tall thing fills the range), at the text
// that is nearest to the top of the range, which can be out of it. False
// when no text is there. In a document with no text, the caret is at its
// start.
bool mdcore_caret_set_in(void *ctx, double top, double bottom);

// Takes the caret away.
void mdcore_caret_clear(void *ctx);

// Shows the caret or not: the caret is still there and takes text. For a
// host that draws the caret itself (the system's own caret on Apple
// systems) and so wants none from the core. The next frame draws the
// change.
void mdcore_caret_show(void *ctx, bool shown);

// Where the caret is in the text of the document, as a UTF-8 byte
// offset; -1 for no caret. With mdcore_replace_text, a host puts text in
// the place of text that it put in before (the text of an input method
// that is not final yet).
long mdcore_caret_offset(void *ctx);

// The marks of the source at the caret show as text, as they do in a
// source: the two marks of bold, italic, and struck text, of code, and
// of a link (with its target) that the caret is in or at an end of.
// They are text for the caret then: it has a place before a mark and
// after it, and a delete takes one character of a mark. Each other
// mark does not show, and none shows with text selected, with no
// caret, and while the view does not take the keys. A selection of
// only characters of marks that show (Shift and a step over a "*") is
// no text selected for this: the marks stay, and a delete takes the
// selected mark. Such a selection keeps the marks also while the view
// does not take the keys.
//
// Says if the view takes the keys (true at the start).
void mdcore_set_focused(void *ctx, bool focused);

// Where the caret is: its x in the view, and the top and the height of
// its bar in the space of the page. The bar is as high as the text of
// its line (the font, larger in a heading), in the middle of the height
// of the line, as the text views of the system draw a caret. For a host
// that keeps the caret in view or puts an input window at it. In a
// document with no text, it is where the first line starts. False for no
// caret, and when the block of the caret has no layout.
bool mdcore_caret_rect(void *ctx, double *x, double *y, double *height);
// The start of the selection, as mdcore_caret_rect gives a caret there:
// the bar before the first selected character, in the space of the
// page, as high as the text of its line. For a host that shows a panel
// for the selected text at its place (Look Up). False for no selection,
// and when that block has no layout.
bool mdcore_selection_rect(void *ctx, double *x, double *y, double *height);
// The rectangle of the selected text in the space of the page: from the
// start to the end of one line, and the width of the column for more
// lines. For a host that puts a panel at the selected text (Writing
// Tools, Translate). False for no selection, and when the block of its
// start has no layout.
bool mdcore_selection_bounds(void *ctx, double *x, double *y, double *width, double *height);

// The moves of a caret. Left and right are against the reading order
// and in it.
typedef enum {
    MDCORE_MOVE_LEFT = 0,       // one character
    MDCORE_MOVE_RIGHT = 1,
    MDCORE_MOVE_WORD_LEFT = 2,  // to the start of a word
    MDCORE_MOVE_WORD_RIGHT = 3, // to the end of a word
    MDCORE_MOVE_UP = 4,         // one line, at the same x where the line has text there
    MDCORE_MOVE_DOWN = 5,
    MDCORE_MOVE_LINE_START = 6,
    MDCORE_MOVE_LINE_END = 7,
    MDCORE_MOVE_DOCUMENT_START = 8,
    MDCORE_MOVE_DOCUMENT_END = 9,
    // A text is one paragraph; each line of a code block is one.
    MDCORE_MOVE_PARAGRAPH_START = 10,
    MDCORE_MOVE_PARAGRAPH_END = 11,
} mdcore_move;

// Moves the caret. With `extend`, the text from where the caret was to
// where it is now is selected, or the selection that ends at the caret
// gets longer or shorter; with no `extend`, the selection ends, and a
// step to the left or to the right goes to that end of it. The caret
// goes over each place where the source has no room for text (a table
// cell with no text). The end of a line that goes on in the next line
// is the same place in the text as the start of that one: the caret
// shows at the end of the line after a move to it or a click right of
// it. Up in the first line goes to the start of the document, and down
// in the last line to its end. False when the caret did not move and
// the selection did not change, and for no caret.
bool mdcore_caret_move(void *ctx, mdcore_move move, bool extend);
// True when the last mdcore_caret_move was up in the first line of the
// text or down in the last one: there was no line to go to.
bool mdcore_caret_off_edge(void *ctx);

// For a caret in code in a fence or in a table that is the last block of
// the document, with no empty paragraph after it: makes that paragraph
// and puts the caret in it. The line of the closing fence of code does
// not show, and a table has no line below its last row, so a move has
// no place below such a block; a host calls this when a move down did
// not move the caret. A change of the source, and one step of Undo.
// False for each other caret, with nothing done.
bool mdcore_paragraph_below(void *ctx);

// Each line of the source with nothing in it after a block, but the
// last one, shows as an empty line of the page, and a caret can be in
// it (the line that Return makes after a paragraph).
//
// Text that goes in at the caret when the caret is in such a line
// starts a paragraph of its own there:
// the core puts a line break before it, with mdcore_insert and with
// mdcore_replace_text for an empty range at the caret. The text then
// ends at the caret, and starts its own length before it.
//
// Puts text in at the caret, as mdcore_replace_text does at its place in
// the source, and the caret is after the text. Text at the end of bold
// text is bold: it goes where the character before the caret is. With
// text selected, the new text comes in its place (see mdcore_delete for
// what goes). Does nothing with no caret. False when nothing changed: no
// caret, no text, or a selection that has no edit.
bool mdcore_insert(void *ctx, const char *utf8, long length);
// mdcore_insert for the text of an input method while the reader makes
// it (marked text): it goes in as it is, with no rule for a bracket or a
// quote mark, because the next form of the text takes the place of
// exactly these bytes.
bool mdcore_insert_marked(void *ctx, const char *utf8, long length);
// mdcore_insert for text that the reader did not type (a paste, Control-Y):
// it is one step of Undo of its own, and typed text after it is another.
bool mdcore_paste(void *ctx, const char *utf8, long length);
// The source between the two ends of the selection, as UTF-8, with the
// offsets of the two ends, read at one time: for a host that gives the
// selected source to a tool and puts what comes back in a part of it
// (Writing Tools, Services). Not the text of Copy, which can have more
// (see mdcore_selection_source). The pointer is valid until the next
// call of a function that gives the text of the selection. NULL, with -1
// offsets, with no caret or no text selected.
const char *mdcore_selection_part(void *ctx, long *from, long *to, long *length);
// mdcore_paste for a part of the range that mdcore_selection_part gave
// last: the part is selected, its text goes, the new text comes there,
// and the marks of the styles stay right as with a paste (see
// mdcore_delete). One step of Undo. The range keeps its end through
// these edits, so a tool can make more than one; each other change of
// the source ends it, and so does an edit that changed more than the
// part (marks that the core moved or took away): the tool's copy of the
// range would not be the source any more. A refused edit leaves the
// selection as it was. While the Markdown source shows
// (mdcore_set_source_mode), the new text takes the place of the bytes
// of the part as they are, and no mark moves. `was` is the source
// between the two offsets as the host read it. False, with no change,
// with no caret, for a part that is not in the range, for a source that
// has other text there now, and for a part that has no edit.
bool mdcore_replace_part(void *ctx, long from, long to, const char *was, long was_length, const char *utf8, long length);

// Return at the caret: what the block of the caret needs for it. In
// code, a new line. At the end of the text of a list item, a new item
// of the same kind. At the end of each other text, an empty line after
// the block, with the caret in it. In an empty line, one more. In the
// text, the rest of the text is a paragraph of its own. Text that is selected
// goes first. In a table cell, "<br>": a new line in the same cell (a
// row is one line of the source). Nothing with no caret.
void mdcore_insert_break(void *ctx);

// Takes out the text that is selected. With no text selected, the text
// from the caret to where the move of the caret goes (mdcore_move):
// MDCORE_MOVE_LEFT is the Delete key, MDCORE_MOVE_RIGHT a delete forward,
// the moves by a word, to an end of the line, and to an end of the
// paragraph take that much. True when the source changed.
//
// A character goes with all that the source has for it (an entity, a
// run of spaces that shows as one space). An empty paragraph goes as a
// whole. At the start of a block, MDCORE_MOVE_LEFT puts its text at the
// end of the block before it, which keeps its kind; a move by a word or
// to the end of a paragraph takes only that line break there.
//
// The text that stays keeps its styles: a mark of bold text and the
// like that is in the range stays when its other mark is not, and the
// two marks of a style go when all of its text goes. Text of more than
// one block goes on in the first block, and the blocks between go.
// Nothing changes for a range with one end in code or in a table and
// the other end in another block (but when it has all of the text of
// its blocks).
//
// In a table, in steps, so that no row goes at once: MDCORE_MOVE_LEFT at
// the start of a cell with no text selects its row (false: the source
// is the same); a delete over selected cells takes their text out and
// keeps them selected; one over whole rows with no text takes the rows
// out. A delete out of a cell with no selection does nothing.
bool mdcore_delete(void *ctx, mdcore_move move);

// The bytes of the source that the last call that took a range out
// removed (mdcore_delete, and typed text or Return over a selection),
// as UTF-8: the text with the marks that went with it, and no mark
// that stayed for the text around it. None after a call that changed
// nothing. Text that puts them in again at the caret gives the text
// of before (Control-Y after Control-K), but for what the edit moved
// to another place: the line under a heading and a definition of a
// link that stay are where the edit put them. Valid until the next
// such call; for the thread that makes those calls.
const char *mdcore_deleted_text(void *ctx, long *length);

// Takes out the lines of the source that the caret is in, or the text
// that is selected, with their line breaks. True when the source
// changed.
bool mdcore_delete_lines(void *ctx);

// Changes the places of the character before the caret and the one
// after it (the two before it, at the end of a text), and puts the
// caret after them. False, with no change, when there are no two such
// characters next to each other in the source, with text selected, and
// with no caret.
bool mdcore_transpose(void *ctx);

// Tab (`outdent` false) and Shift-Tab of Edit Mode, as the editor of the
// web view has them. Tab: where the first line of the selection (or the
// line of the caret) is a list item, four spaces at the start of each
// of its lines, one level deeper, but not deeper than one level below
// the item above it; in the code of a fenced block, and
// in other text after the spaces at the start of the line, a tab
// character at the caret. Shift-Tab: one level (four columns) less of
// the spaces and tabs at the start of each line. The selection stays
// at its text, and the change is one step of Undo. False, with no
// change, where the key changes nothing: a caret in the spaces at the
// start of a line of text, a caret in a table, no caret.
bool mdcore_indent(void *ctx, bool outdent);

// The styles of text that a command of the formatting bar sets or takes
// away. The bit of a style in the `formats` of mdcore_format_state is
// 1 << its number.
typedef enum {
    MDCORE_FORMAT_BOLD = 0,
    MDCORE_FORMAT_ITALIC = 1,
    MDCORE_FORMAT_STRIKE = 2,
    MDCORE_FORMAT_CODE = 3,
} mdcore_format;

// Sets a style for the text that is selected, or takes it away when
// all of that text has it. With no text selected it is for the word of
// the caret; a caret in no word gets the two marks of the style with
// nothing between them, and text that is typed next has the style. The
// text stays selected, and the change is one step of Undo. False, with
// no change: no caret, a selection over two blocks or two cells of a
// table, text in a code block, a selection that has only a part of a
// link or of another style, and a caret in no word at the start of a
// line (the marks alone would be a rule or a fence there).
bool mdcore_format_toggle(void *ctx, int format);

// Makes a heading of `level` (1 to 6) of the block of the caret, or
// body text with level 0. A heading gets the other number of "#"s, or
// loses them; a heading with a line under it loses that line. In a
// paragraph of some lines, each line that the selection has a part of
// (the line of the caret) is a heading then, and the other lines stay
// a paragraph. In an empty paragraph the "#"s of a heading with no text
// come. One step of Undo. False, with no change: no caret, a block that
// has the level, a block that is no paragraph and no heading, and a
// selection over two blocks.
bool mdcore_format_heading(void *ctx, int level);

// The lists that mdcore_format_list makes.
typedef enum {
    MDCORE_LIST_NONE = 0,
    MDCORE_LIST_BULLET = 1,
    MDCORE_LIST_ORDERED = 2,
    MDCORE_LIST_TASK = 3,
} mdcore_list;

// Makes list items of a style of the paragraphs and the headings that
// the selection has text of, or of the block of the caret; body text
// of them with MDCORE_LIST_NONE. The first block of a list item gets
// the other mark, and a block in no list gets a mark before its text.
// The items of a numbered list count from 1, or on from an item of
// the selection that has a number. Blocks of another kind stay as they
// are. In an empty paragraph the mark of an item with no text comes.
// With `toggle`, the blocks are body text when the first of them is an
// item of the style: a command that is on and off. One step of Undo.
// False, with no change: no caret, and no block that gets another mark.
bool mdcore_format_list(void *ctx, int style, bool toggle);

// Puts the blocks that the selection has text of, or the block of the
// caret, in one quote: ">" at the start of each of their lines and of
// the empty lines between them. When the first of them is in a quote,
// each of those lines loses its first ">" instead. A paragraph of one
// line in a list item gets the ">" before its text, in its item; some
// blocks from the start of an item of a list of the page go into the
// quote with their list. In an empty paragraph the ">" of a quote with
// no text comes. One step of Undo. False, with no change: no caret, one
// block in a list item that is no such paragraph (or its item has a
// check box), and blocks that start or end in a list in a list, or
// start in an item after its first block.
bool mdcore_format_quote(void *ctx);

// The styles of a block that mdcore_format_block makes.
typedef enum {
    MDCORE_BLOCK_NONE = 0,
    MDCORE_BLOCK_QUOTE = 1,
    // Code in a line of text: the style of mdcore_format_toggle.
    MDCORE_BLOCK_CODE = 2,
    // Code in a fence with no language.
    MDCORE_BLOCK_PLAIN = 3,
    // Code in a fence with the language of the call.
    MDCORE_BLOCK_FENCED = 4,
    MDCORE_BLOCK_TABLE = 5,
} mdcore_block;

// Gives the blocks that the selection has text of, or the block of the
// caret, a style. One step of Undo. `language` is UTF-8, `length`
// bytes: the language of MDCORE_BLOCK_FENCED.
//
// - MDCORE_BLOCK_QUOTE puts them in a quote, as mdcore_format_quote
//   does for blocks that are in none.
// - MDCORE_BLOCK_CODE makes code of the selection or of the word of the
//   caret, as mdcore_format_toggle does for text that is none.
// - MDCORE_BLOCK_PLAIN and MDCORE_BLOCK_FENCED make one block of code
//   in a fence of the paragraphs, the headings, and the code by its
//   indent: the lines of the source, with their marks, are the lines of
//   the code. Code in a fence gets the language. In an empty paragraph,
//   code with no line comes, with the caret in it.
// - MDCORE_BLOCK_TABLE puts a new table after the last of the blocks,
//   or in the empty paragraph of the caret: two columns, a first row
//   with a text and one row with none. The text of its first cell is
//   selected.
// - MDCORE_BLOCK_NONE takes the style of the block of the caret away
//   (`mdcore_formatting.block`): the quote, the code in a line, or the
//   fence or the indent of code, whose lines are read as Markdown then.
//
// False, with no change: no caret, a block that has the style, code or
// a new table in a quote or in a list, a language that the line of a
// fence cannot have, MDCORE_BLOCK_NONE for a table or for a block with
// no style, and a change that makes another block of a block at its
// side.
bool mdcore_format_block(void *ctx, int style, const char *language, long length);

bool mdcore_insert_table(void *ctx, const char *first, long first_length,
                         const char *second, long second_length);

// The range of the source that a link command is for, and its text:
// the selection in one block, or the caret (an empty text). With
// `expand`, a selection or a caret in a link gives all of the link, and
// the text between its marks. The text is UTF-8 with no NUL at its end,
// `length` bytes, in memory of the core that stays until the next call
// of this or of a function that gives the text of the selection; it
// can be NULL for an empty text. `from` and `to` are -1 for no range:
// no caret, a selection over two blocks or two
// cells, and a block that is no paragraph, heading, or table.
const char *mdcore_link_selection(void *ctx, bool expand, long *from, long *to, long *length);

// Puts the link "[text](target)" in the place of the range `from` to
// `to` of the source, which mdcore_link_selection gave, and puts the
// caret after it. A text with nothing in it is the target. The bytes
// that would end the text or the target are escaped. One step of Undo.
// False, with no change: a target with nothing in it or with a line
// break, a range that is not of the block of the caret or has not all
// of the selection, a range that has a part of a link or is in one, a
// range that cuts another element, and a range in code.
bool mdcore_format_link(void *ctx, const char *text, long text_length,
                        const char *target, long target_length, long from, long to);

// What mdcore_format_state says of the text at the caret.
typedef struct {
    // The styles that all of the text of the selection has, or the
    // text at the caret: the ones that mdcore_format_toggle takes away.
    unsigned int formats;
    // The level of the heading that the caret is in, 0 for no heading.
    int heading;
    // The list (`mdcore_list`) of the item that the first block of the
    // selection, or the block of the caret, is the first block of.
    int list;
    // That block is in a quote: mdcore_format_quote takes it out.
    bool quote;
    // All of the selection, or the caret, is in a link.
    bool link;
    // The style (`mdcore_block`) of the block of the caret: the one
    // that mdcore_format_block with MDCORE_BLOCK_NONE takes away.
    // MDCORE_BLOCK_PLAIN is code with no language, in a fence or by its
    // indent.
    int block;
} mdcore_formatting;

// Says the styles of the text at the caret. False where
// mdcore_format_toggle does nothing for each style, with no style in
// `formats`; the other values are right also then.
bool mdcore_format_state(void *ctx, mdcore_formatting *state);

// Undo and Redo. The core keeps each change that a call made at the
// caret (text that came, text that went, a task that was set), in the
// order that they came. mdcore_undo takes the last one back, and
// mdcore_redo makes it again; the caret is where it was before the
// change (after it, for Redo), and Undo selects the text again that was
// selected before the change. False, with no change, when there is no
// such change.
//
// One Undo takes back what one call changed, and with it the calls
// before it that go on from each other in a short time: characters that
// came one after the other at the caret, characters that went one after
// the other, the forms of the text of an input method
// (mdcore_replace_text for the end of the text that the calls before
// put in). A move of the caret and a click end such a run. A change
// after an Undo ends what Redo can make again. A new text of the
// document (mdcore_set_markdown with another text) ends both.
bool mdcore_undo(void *ctx);
bool mdcore_redo(void *ctx);
// The next change is a step of Undo of its own: for text that the host
// puts in the place of the text of an input method (a paste), which
// would else go on in the step of that text.
void mdcore_end_undo_group(void *ctx);
// The wait in seconds after which typed text is a step of Undo of its
// own; 0 for the 0.3 s of a hardware keyboard.
void mdcore_set_undo_gap(void *ctx, double seconds);
// Ends the history: for another document, also one with the same text
// (two empty files).
void mdcore_forget_history(void *ctx);
// True when mdcore_undo (mdcore_redo) has a change.
bool mdcore_can_undo(void *ctx);
bool mdcore_can_redo(void *ctx);

// The text of the document as it is now, UTF-8: what a host saves after
// edits. The pointer is good until the next call of this.
const char *mdcore_source(void *ctx, long *length);

// A heading of the document: its level (1 to 6), the source line where it
// starts (from 1), and its text as a range of the bytes of `titles`.
typedef struct {
    long level;
    long line;
    long title_start;
    long title_end;
} mdcore_heading;

// The headings of the document, in their order, for an outline, with
// their texts in `titles` (UTF-8): each text as it shows on the page,
// with no Markdown marks and no spaces at its ends. Empty headings are in
// it. Front matter at the top of the source ("---" or "+++" lines) is no
// Markdown for the core: it makes no heading and does not show. The core
// reads its records for this, with no parse, so a host can ask after
// each change. The pointers are good until the next call of this.
const mdcore_heading *mdcore_outline(void *ctx, long *count, const unsigned char **titles);

// Sets the view size and backing scale. Starts a new layout when the
// document, the style, or the width changed; the next frame lays out
// what it shows. A new scale only makes the glyph bitmaps again.
void mdcore_resize(void *ctx, double width, double height, double scale);

// The page is laid out in the left `width` points of the view, and the
// rest stays empty: for a host that covers a strip at the right edge of
// the view (a scroll bar that takes room). 0, the default, is the full
// width. Call mdcore_resize after it.
void mdcore_set_page_width(void *ctx, double width);

// Shows the source of the document as plain text, or the page again: each
// line of the Markdown with its number, in the font of code, and no
// picture, table, or formula. The Markdown has its looks (bold, italic,
// the color of links, gray marks, the colors of code in a fence), from
// the colors of the style. The document, its text, and the steps of
// Undo are the same ones in the two. The text at the top of the view
// stays there: the page of the other view has another height and
// another top (mdcore_page_area). The caret and the selection go with
// the switch, as offsets of the same source. While the source shows, the
// calls for the caret, the selection, the mouse, typed text, the delete
// keys, the copy, Undo, and the format commands (mdcore_format_*,
// mdcore_format_state) are for the source. The keys have the rules of
// an editor of text there: mdcore_insert_break goes on with the mark of
// a list item, the marks of a quote, or the indent of code (and takes
// the mark of an item with no text away), mdcore_indent makes a level
// of a list or puts in a tab, and one typed bracket or quote mark
// (mdcore_insert) gets the one that closes it. Find (mdcore_find) looks
// in the source then, and a search that is on goes on in the other
// view after the switch, from the top of that view. A call that asks
// for a thing of the page (an image, a table, a task) finds none.
void mdcore_set_source_mode(void *ctx, bool on);

// The core lays out a document where the view is, not from its top. What
// nobody looked at has a height that is estimated from its text. So the
// height of the page is near the real one from the start, and gets exact
// where the reader goes.
//
// Text that the view shows stays at its height when a part above it gets
// its real height: the top of the page moves in its place, below 0 or
// above it. All heights of the page in this API (a scroll position, a
// place, a task, the pointer) count in the same space, in which the page
// is from its top down for its height (mdcore_page_area). A host gives
// its scroll area that range.

// A number that goes up each time the layout gave something a place or a
// height: a frame or a layout call laid out a part, or a new layout
// started. A host that keeps something from the layout (the range of the
// page, the places of its controls) takes it again when this changed.
long mdcore_layout_revision(void *ctx);

// How many times the view emptied its glyph cache: after a change of the
// text sizes with a half full atlas, or once for a display whose glyphs
// are more than the atlas holds. For a log and a check of a pinch.
long mdcore_glyph_cache_empties(void *ctx);

// The top and the height of the page, and the number of the layout that
// they are of (mdcore_layout_revision), from one look: a frame on another
// thread can change each between two calls.
long mdcore_page_area(void *ctx, double *top, double *height);

// Paper (mdcore_style.paper): lays out all of the document, from the top
// to the end, with its final heights. False while a picture waits for its
// size: the host answers mdcore_image_wanted with mdcore_set_image_sizes
// and calls this again, until it says true (a picture with no answer can
// be given a failed size). Then mdcore_page_area has the full page. Call
// it after mdcore_resize, as a draw comes after it. It can take seconds
// for a large document: call it off the main thread.
bool mdcore_paper_lay_out(void *ctx);

// Paper: cuts the page into pages of paper, each at most mdcore_style.paper
// high, after a true mdcore_paper_lay_out, and returns how many (1 for an
// empty document). A cut goes only between lines, rows of a table, and
// the drawings of figures (a row higher than a page: between its lines).
// When the page above keeps something, a heading or a rule is not the
// last block of a page, and a block shorter than a third of a page is not
// cut; one that starts at the top of a page is cut as needed. A record
// that crosses a cut (the card of a code block, the bar of a quote, the
// frame of a table) is drawn on both pages, each with its part.
long mdcore_paper_pages(void *ctx);

// The range of the page (as mdcore_page_area counts it) that a page of
// paper shows, from the last mdcore_paper_pages: its top, and its height.
// Pages do not overlap. The space between one page and the next has
// nothing drawn (the empty space at a cut is on no page). False for a
// number of no page.
bool mdcore_paper_page(void *ctx, long page, double *top, double *height);

// Paper: draws a page of the last mdcore_paper_pages into a drawing
// context of the system (a CGContextRef, or a cairo_t on Linux)
// whose user space is the page: points, x as the layout has it (the
// column is where mdcore_resize put it), y down from the top of the page.
// A host with a margin translates the context first; a context of
// CoreGraphics goes up, so a host flips it (an NSView that is flipped
// does it). Text is real text (a PDF can be searched), and the rest is
// vector graphics but for a figure with a mask (pixels at three times
// its size). Nothing is drawn outside the height of the page, but for the
// edge of a box at the start of the first page and at the end of the last
// one (one point, times the zoom). The core
// draws no background, no pictures of images (mdcore_paper_images), and
// no check boxes of tasks (mdcore_tasks with the range of the page).
void mdcore_paper_draw(void *ctx, long page, void *context);

// Paper with mdcore_style.paper_scrolls: draws one block of
// mdcore_scrolling_codes alone, as wide as it is and as if it never moved,
// from `top` to `bottom` below its top: for a host that keeps it as a
// picture, and shows another part of the picture when the reader moves it.
// x is from the left of the block when it is not moved, as
// mdcore_scrolling_codes has its `x` (a table: the left of the view; code: the
// left of its card), y from `top`. Code has the color
// of its card behind it, with no edge and no round corners. A line is drawn
// only when it starts in the range, so a host gives some room above. False
// for no such block.
bool mdcore_paper_draw_wide(void *ctx, long id, double top, double bottom, void *context);

// A picture of an image on a page of paper: its address (as
// mdcore_image_wanted gives it, valid until the next call that changes
// the document or the layout), and its rectangle with round corners, in
// the user space of mdcore_paper_draw.
typedef struct {
    const char *address;
    long length;
    double x, y, w, h, radius;
} mdcore_paper_image;

// The pictures of images of a page of paper, which the host draws after
// mdcore_paper_draw: at most `capacity` into `out`; returns how many
// there are.
long mdcore_paper_images(void *ctx, long page, mdcore_paper_image *out, long capacity);

// A link on a page of paper: its target as the document has it (as
// mdcore_link_at gives it: not resolved), valid until the next call that
// changes the document, and the rectangle of its text on one line (the
// height of the line), in the user space of mdcore_paper_draw. A link on
// two lines has a rectangle on each.
typedef struct {
    const char *target;
    long length;
    double x, y, w, h;
} mdcore_paper_link;

// The links of a page of paper, for a host that makes a PDF with links:
// at most `capacity` into `out`; returns how many there are.
long mdcore_paper_links(void *ctx, long page, mdcore_paper_link *out, long capacity);

// Lays out the last view heights of the document, so its end is at its
// real height: for a scroll to the end. The text that the view shows now
// stays where it is.
void mdcore_layout_end(void *ctx);

// Draws one frame at the given scroll offset. Can wait for the display;
// see "Threads" above.
void mdcore_draw(void *ctx, double scroll_y);

// The same, for a frame that must show together with a change of the
// window or of the host's views (a new size, a control that the host
// moved): the frame goes to the screen with the Core Animation
// transaction of the calling thread. Call it on the thread that changes
// the views.
void mdcore_draw_with_window(void *ctx, double scroll_y);

// Waits for a free drawable of the layer and keeps it for the next frame
// (of mdcore_draw, mdcore_draw_toward, or mdcore_draw_with_window). The
// other calls go on while it waits. A host calls it before it takes the
// scroll offset of a frame. A new size gives the kept drawable back. Returns false when no drawable came
// (the layer's timeout of one second), and the frame should not be drawn:
// a draw would wait for one more. True for a layer with no size, whose
// frame draws nothing and waits for nothing.
bool mdcore_wait_for_drawable(void *ctx);

// Gives the drawables of the layer back to the system, also the one that
// mdcore_wait_for_drawable kept: for a view that does not show (a tab
// that is not in front, a covered window). The next frame makes them
// again.
void mdcore_release_drawables(void *ctx);

// A frame of a scroll that the host animates to a fixed place of the
// document (its top, its end): target_y is where the scroll ends. A part
// that this frame lays out on the way leaves the text at the target
// where it is, so the scroll ends at the place it started for.
void mdcore_draw_toward(void *ctx, double scroll_y, double target_y);

typedef struct {
    double x, y, size; // the box: its top left and its side, in document space
    long line;         // source line of the "[ ]", from 1
    bool checked;
} mdcore_task;

// The core draws no check box for a task: it keeps the place free, and
// the host puts its own control there (the system's check box on Apple
// systems). This gives the tasks whose boxes are between two heights of
// the page that is laid out now, down the page. Writes at most `capacity`
// of them and returns how many there are: with a larger number, call
// again with more room. To check one, see mdcore_set_task_checked.
long mdcore_tasks(void *ctx, double top, double bottom, mdcore_task *out, long capacity);

// Checks or opens the task whose "[ ]" is on a source line, in place: the
// document that is set stays, with no new parse and no new layout, and
// the next frame shows the text of the item in its new color. The result
// is the same as mdcore_set_markdown with that one mark changed (the
// source that the core keeps gets the mark too), so a host that then
// gets the changed source from its own save does not have to set it
// again. False when no task has its mark on that line.
bool mdcore_set_task_checked(void *ctx, long line, bool checked);

// Images. An image of the document has its place in the line of its text
// (between words, in a row, or alone in a paragraph), and that place has
// the size of its picture. The core reads no file and no address: it
// asks the host for the picture of each image by the address that the
// image has in the source ("pic.png", "../a/b.jpg", "https://..."), as
// its layout meets it, and the host answers when it knows. Until then,
// and for an image with no picture, the place is a small box.
//
// The next address that the core wants something for, not ended by a
// zero byte, and its length; null when it wants nothing now. With a
// pixel size of 0, it wants the size of the picture
// (mdcore_set_image_sizes); with another one, the pixels of the picture
// at that size (mdcore_set_image_pixels): the size that the page shows
// it at, never more than its file has. An address comes one time for its
// size, also when many images have it, and one time for each size of
// pixels (a wider window, a picture that comes back into the view after
// its pixels were freed). The bytes are valid until the next call for
// the same renderer. Ask after each new layout (mdcore_layout_revision)
// and after each frame that showed more of the page.
const char *mdcore_image_wanted(void *ctx, long *length, long *pixel_width, long *pixel_height);

const char *mdcore_image_removed(void *ctx, long *length);

// True when either call has an address to give, or when a figure
// waits for its pixels (mdcore_wants_figures): a host looks after each
// frame, which can show an image or a figure for the first time.
bool mdcore_wants_images(void *ctx);

// Figures. A fenced code block of a language that an extension of the
// core draws ("mermaid", a diagram) shows as a figure, which the core
// makes itself: the host reads no file for it and gives no pixels. A
// figure that fails shows a message above its code in the frame of a
// figure (an error in the diagram, no text: see
// mdcore_set_figure_messages), or the code block (a type of diagram that
// is not drawn yet). In Edit Mode the block shows as its code while the
// caret is in it. A frame is no higher than 720 points (with the zoom)
// and than 70 % of the height of the view (mdcore_resize) below the strip
// that the host covers (mdcore_set_top_inset), as in the web page.
//
// True when figures wait for their pixels.
bool mdcore_wants_figures(void *ctx);

// Draws the pixels of the figures that wait, on the thread of the call,
// at the sizes that the page shows them: a few milliseconds each. The
// view's state is not held while they are drawn, so a host calls this off
// the main thread (a queue of its own) when mdcore_wants_figures says so,
// and then asks for a frame, which shows them. True when it gave pixels.
// One call at a time draws; a second one waits for it.
bool mdcore_draw_figures(void *ctx);

// The seconds until a figure whose draw gave no pixels (the system had
// no memory for them) is drawn again, after a wait that grows with each
// failure; -1 when no figure waits. Nothing else asks for a frame then,
// so a host asks for one at that time, after a call of
// mdcore_draw_figures; that frame asks for the figure again
// (mdcore_wants_figures).
double mdcore_figures_retry_in(void *ctx);

// Ends the draws of figures for a view that goes: one that runs stops
// after the figure that it draws (a few milliseconds), and each later one
// draws nothing. Any thread, with no wait; a host calls it before it waits
// for a draw that runs, and before mdcore_destroy.
void mdcore_stop_figures(void *ctx);

// The words of the messages of figures that failed, in the language of
// the reader, UTF-8 and ended by a zero byte: one for each kind of
// failure, and the place of an error, with "%d" (or "%1$d") for the
// line and "%d" (or "%2$d") for the column ("Line %d, column %d"). The
// message is the words of its kind, a space, and the place (when the
// error has one), as the web page writes it. A null field keeps the
// English words, which a renderer has until this call. The core copies
// them. Call it before the first document; at another time, call
// mdcore_resize after it.
typedef struct {
    const char *other;        // "The diagram could not be drawn."
    const char *unsupported;  // "This diagram type is not supported."
    const char *syntax;       // "The diagram has a syntax error."
    const char *semantic;     // "The diagram is not valid."
    const char *limit;        // "The diagram is too large to draw."
    const char *empty;        // "This diagram is empty."
    const char *position;     // "Line %d, column %d"
    const char *details;      // "Details": the title of a <details> with no <summary>
} mdcore_figure_messages;

void mdcore_set_figure_messages(void *ctx, const mdcore_figure_messages *messages);

void mdcore_set_alert_titles(void *ctx, const char *const *pairs, long count);

// Zoom and move. The reader can make the drawing of a figure larger and
// smaller in its frame, and move it, as in the web page: the frame stays,
// and the drawing is drawn again at each zoom (sharp, not a larger
// picture of it). The core keeps the zoom of each figure while its block
// does not change. A figure is known by the number of its block, which
// a change of the document above it changes: ask again after a change.
typedef struct {
    long block;
    double x, y, width, height; // the frame, in document space
    long percent;               // the zoom, as the web page shows it ("100%")
} mdcore_figure;

// The figure whose drawing is at a point of the page (a figure with a
// message is text, and none): 1, and the figure in `out`; 0 for a point
// on none, also one whose part has no layout yet (it lays out nothing).
// The host asks at each move of the pointer, so the call never waits:
// -1 while a layout call or a frame works on the view, as
// mdcore_code_block_at.
long mdcore_figure_at(void *ctx, double x, double y, mdcore_figure *out);

// The figure of a block again (its place after a scroll, its zoom after
// a step), laid out when it has no layout. False for a block that shows
// no drawing.
bool mdcore_figure_place(void *ctx, long block, mdcore_figure *out);

// Makes the drawing `factor` times larger (smaller below 1) at a point
// of the page, which stays where it is: 25 % to 800 %. At 100 % or less
// the drawing is in the middle of its frame. The web page: 1.25 for a
// step in, 0.8 for a step out (at the middle of the frame), e^(-dy/100)
// for a wheel with Command or Control (dy in points, down positive), 2
// for a double click at 100 %. True when the zoom changed: draw a frame.
bool mdcore_figure_zoom(void *ctx, long block, double factor, double x, double y);

// Moves the drawing by a distance in points (a drag), with no limit.
bool mdcore_figure_pan(void *ctx, long block, double dx, double dy);

// The drawing as the frame shows it with no zoom and no move.
bool mdcore_figure_reset(void *ctx, long block);

// The text of the block of a figure (null for a block that is not one),
// with no white space at its end (for Copy), and the SVG markup of its drawing, with the colors of the page
// (for a window of its own). Not ended by a zero byte; valid until the
// next call for the same renderer. Null for none.
const char *mdcore_figure_source(void *ctx, long block, long *length);
const char *mdcore_figure_markup(void *ctx, long block, long *length);

// The figure of a block as a picture, for a file (a book): its size in
// points as the laid out page shows it at no zoom (a drawing higher than
// the page is fitted, as there), with the colors of the look
// of the renderer (a book wants a light one: a renderer for paper). With
// a CGContextRef or a cairo_t (`cg`), whose y goes down from the top left, it also
// draws the figure there at that size; a host scales the context for
// more pixels. False for a block with no figure, for a figure that is
// not drawn yet or not laid out, and for one that the core cannot draw.
bool mdcore_figure_picture(void *ctx, long block, void *cg, double *width, double *height);

// A formula of a text as a file of SVG, for a book: the outlines of its
// glyphs, its rules and its shapes, with no text and no font, in the text
// color of the look where the formula gives none. It is the formula that
// starts at the byte `from` of the text of a block or a cell (as
// mdcore_block_inlines gives it). Its size in em of the text around it:
// `height` above the line that the text stands on, `depth` below. Not
// ended by a zero byte; valid until the next call of this (no other call
// writes these bytes). Null for no formula there and for one with an
// error.
const char *mdcore_formula_svg(void *ctx, long block, long cell, long from,
                               double *width, double *height, double *depth, long *length);

// The size of the picture of an address.
typedef struct {
    const char *address;   // as mdcore_image_wanted gave it
    long length;
    // In points of the page: for a picture of pixels, a pixel of its file
    // is a point, as it is in a web page. A width or a height of 0: the
    // address has no picture.
    double width, height;
    // How many pixels its file has across: the core asks for no more. 0
    // for a picture that the host can make at any size (a drawing of
    // lines and curves).
    long pixels_wide;
} mdcore_image_size;

// The sizes of the pictures of some addresses, in one call: the blocks
// with these images get their new height in one pass, and the text that
// the reader is at stays where it is in the view. A host that has many
// answers at one time gives them in one call. An answer for an address
// that the core did not ask for is kept too.
void mdcore_set_image_sizes(void *ctx, const mdcore_image_size *sizes, long count);

// The pixels of the picture of an address: rows from the top down, 4
// bytes for each pixel in the order blue, green, red, alpha, with the
// colors multiplied by the alpha, in the color space of the page's
// colors (sRGB). `bytes_per_row`: from the start of one row to the next.
// The core copies them in this call. The place of the image shows them
// in the next frame, in all of its size: the host can give fewer pixels
// than were asked for. The core frees the pixels of pictures far from
// the view when they are many, and asks again.
void mdcore_set_image_pixels(void *ctx, const char *address, long length, const void *pixels, long width, long height, long bytes_per_row);

// A picture that moves (an animated GIF) is the work of the host: it
// gives the pixels of each next picture of the animation at its time
// with mdcore_set_image_frame, which is mdcore_set_image_pixels but the
// pixels take the place of the ones before at each size (not only when
// they are more), and then asks for a frame. The core knows nothing of
// the animation, and makes no new display list for the pixels.
void mdcore_set_image_frame(void *ctx, const char *address, long length, const void *pixels, long width, long height, long bytes_per_row);

// True when the picture of an address has a place in the view now, with
// the pixels that the place shows (of its widest place when it has more
// than one). False for a picture above or below the view, and before
// the first frame: a host gives no next picture of an animation that
// the reader does not see.
bool mdcore_image_shown(void *ctx, const char *address, long length, long *pixel_width, long *pixel_height);

// An image of the page.
typedef struct {
    double x, y, width, height;     // its place: x in the view, y in document space
    long source_start, source_end;  // all of the image in the text of the document: from its "!" to after its ")", or its tag of raw HTML
    const char *address;            // of the picture the page shows, as the source has it (on a dark page the dark
                                    // source of a "<picture>", which is not in the image's own tag); not ended by a zero byte
    long address_length;
    const char *alt;                // its alternative text, with no marks; not ended by a zero byte
    long alt_length;
    const char *source;             // the text of the document from source_start to source_end
    bool has_address;               // its address is in its source, not in a definition with a name
    bool html;                      // it is a tag of raw HTML: mdcore_set_image and mdcore_remove_image do not change it
} mdcore_image;

// The image at a point (x in the view, y in document space). False for a
// point on no image. An image is one thing of the text for a caret, and
// it shows as its picture also with the caret at it: a host that lets a
// reader change an image uses mdcore_set_image and mdcore_remove_image
// with its source_start. With a null `out` the call only says if an
// image is there, with no look at the source. The three texts are valid
// until the next call of mdcore_image_at, mdcore_image_removed or
// mdcore_image_wanted for the same renderer.
bool mdcore_image_at(void *ctx, double x, double y, mdcore_image *out);

// Front matter: the page shows it as a panel of keys and values at its
// top, which is no text of the document (no caret, and a selection of
// whole rows only, see mdcore_mouse). A host
// lets a reader change a value in a field of its own over the value, with
// no background: the panel gives the field its room and does not draw
// the value while the field shows it (mdcore_front_typing).
//
// A value that a reader can change: its room on the page (x in the view,
// y in document space), and its text as the panel shows it, with no
// quotes; the items of a sequence have ", " between them. The text is
// not ended by a zero byte, and is valid until the next call of
// mdcore_front_value_of for the same renderer.
typedef struct {
    double x, y, width, height;
    const char *text;
    long text_length;
    bool items;                     // the value is a sequence: the page shows each item on a token
    long entry;                     // the number of its entry in the front matter: the same one after a change
                                    // that gives the value another index (an entry before it that is read-only now)
    bool quoted;                    // the value has quotes in the source: the text has their escapes, as written
} mdcore_front_value;

// How many values of the panel a reader can change, in their order on
// the page. A folded text (">") in lines below its key is one of them.
// Another value of more than one line (a literal text, a line that goes
// on), and a sequence with a comma in an item, is none of them. 0 with
// no layout.
long mdcore_front_value_count(void *ctx);
// The number of the value at a point, or -1 for a point on none.
long mdcore_front_value_at(void *ctx, double x, double y);
// True for a point in the panel (x in the view, y in document space).
bool mdcore_front_has(void *ctx, double x, double y);
// A value by its number. False for a number that is none.
bool mdcore_front_value_of(void *ctx, long index, mdcore_front_value *out);
// The field of the host over a value shows the value now: the panel does
// not draw it, and gives the field its room. For a value that is no
// sequence, the room of the text in the field (a row as high as its
// lines); for a sequence, a row of `height` points, which is how high
// the field is with its items. Call it when the field opens and after
// each change in it, and with an index below 0 when the field goes. The
// numbers of the values stay. A new layout of the panel: the page can
// have another height. False for a number that is none, for a call
// that changes nothing, and for an end with no field.
bool mdcore_front_typing(void *ctx, long index, const char *utf8, long length, double height);
// How wide the panel makes a text, in points: for a host that shows the
// items of a sequence in a view of its own, at their places on the page
// (mdcore_front_panel has the room of a token around it). 0 with no
// layout.
double mdcore_front_text_width(void *ctx, const char *utf8, long length);
// The pointer is at a point of the page, or (inside false) on no part of
// it: the item of a sequence below it has a darker token. True when the
// page is another one, for a host to draw it again; the layout is the
// same one.
bool mdcore_front_point(void *ctx, double x, double y, bool inside);
// The panel, for the control of a host that closes it: the right edge
// of the room for that control beside the first row (x), the top
// (document space) and the height of its first row, how many
// entries the front matter has, and if it is closed. And the numbers
// of its text for a view of a host at the place of a value, in points
// with the zoom of the page: the size of its font (the font of code),
// the height of a row (line), and the token of an item: its room at
// each side of the text, the room between two tokens, its height (in
// the middle of the row), and the radius of its corners. False with no
// panel.
typedef struct {
    double x, y, line;
    long entries;
    bool closed;
    double size;
    double token_inset, token_gap, token_height, token_radius;
} mdcore_front_panel_place;
bool mdcore_front_panel(void *ctx, mdcore_front_panel_place *out);
// Closes the panel to its first row, or opens it. A closed panel has no
// value that a reader can change. Not a part of the document: a host
// keeps it, and gives it to each new renderer.
void mdcore_set_front_closed(void *ctx, bool closed);
// Gives a value another text. The core writes the YAML or the TOML: the
// value keeps its form (its quotes; a sequence in brackets or in lines,
// with the items between the commas of the text), a text that the format
// would read as something else gets quotes, and a line break is a space.
// One step of Undo of its own, as mdcore_set_image. False, with no
// change, for the same text, for a number that is none, and when the
// front matter changed since the last layout. `typed`: the text is of a
// field that got its text from a value with no quotes (`quoted` was
// false), so it has no escapes of quotes, also when an earlier change of
// the same field gave the value quotes.
bool mdcore_set_front_value(void *ctx, long index, const char *utf8, long length, bool typed);

// A reader adds an entry to the front matter: the panel shows an empty
// row below the entry `after` (mdcore_front_value.entry), with the room
// of the key typed in a field of the host (`utf8`), and does not draw
// that key. Call it when the field opens and after each change in it,
// and with `after` below 0 when the field goes. A new layout of the
// panel. False for an entry that is none, for a closed panel, for a
// call that changes nothing, and for an end with no row.
bool mdcore_front_adding(void *ctx, long after, const char *utf8, long length);
// The room of the field of the key in that row: x, y, width, and height
// as mdcore_front_value has them (no text, entry -1). False with no row.
bool mdcore_front_new_key(void *ctx, mdcore_front_value *out);
// Adds an entry with a key and no value below the entry `after`: the
// core writes "key:" (YAML) or `key = ""` (TOML) in a line of its own.
// The new entry is the one after `after`. One step of Undo of its own.
// False, with no change, for an empty key, for a key that the front
// matter has, for one that the panel would not read again as it is (a
// colon in a key of YAML, a key of TOML that needs quotes), and when
// the front matter changed since the last layout.
bool mdcore_add_front_entry(void *ctx, long after, const char *utf8, long length);
// The same entry as mdcore_add_front_entry, with no change: the line
// that it writes (not ended by a zero byte, valid until the next call of
// this function for the same renderer) and the offset of the source
// where it goes, for a host that gives the text of the document with a
// key that the reader did not keep yet. -1 when it writes none.
long mdcore_front_entry_line(void *ctx, long after, const char *utf8, long length, const char **line, long *line_length);

// Gives the image whose source starts at an offset of the text another
// alternative text, another address, or the two; a length below 0
// leaves that part as it is. The core writes the Markdown: the
// alternative text goes in as text (a character that Markdown reads as
// a mark gets a backslash), and the title of the image stays. The
// address is a path or an address as a source has it, with its
// characters encoded. One step for Undo, of its own: it goes on in no
// step before it, and none after it goes on in it. False, with no
// change, when no image starts at the offset (the text changed since mdcore_image_at),
// and for a new address of an image that has none of its own
// (has_address).
bool mdcore_set_image(void *ctx, long source_start, const char *alt, long alt_length,
                      const char *address, long address_length);

// Takes the image whose source starts at an offset out of the text. One
// step for Undo, of its own. False, with no change, when no image starts
// there.
bool mdcore_remove_image(void *ctx, long source_start);

// Forgets each picture: for a document whose addresses are of other
// files than before (another folder). Call it after mdcore_set_markdown
// with that document; the core then asks for each picture again.
void mdcore_forget_images(void *ctx);

// The core keeps the reader's place: the first line of text that the view
// shows. A new layout of the same document (another width, another style)
// puts that line at the height of the page that it had, so the host draws
// at the scroll position that it has and sees the same text. At the top of
// the page there is no place, and the top stays the top.
//
// The height of the strip at the top of the view that the host covers (a
// toolbar that the page scrolls under). The first line that shows is the
// one below it. 0 when nothing covers the view.
void mdcore_set_top_inset(void *ctx, double inset);
// The height of the strip at the bottom of the view that the host covers (a
// keyboard). Only the limit of a pinned table header uses it: a header that
// is high for the rest of the view is not pinned. 0 when nothing covers it.
void mdcore_set_bottom_inset(void *ctx, double inset);

// A table whose header is above the first line that shows has its header
// at the top of the view, over its rows (a frame draws it there, and no
// layout changes). The calls for a place of the pointer know it. For each
// other call: the height of the page that shows at a height, which is a
// height of the header row for one on a pinned header.
double mdcore_shown_y(void *ctx, double y);

// How high the header is that covers the page below `y` when the view
// starts at `y`: 0 for a height in no table, and in the header itself. A
// host that scrolls to a place adds it to the room above the place.
double mdcore_header_over(void *ctx, double y);

// The scroll position of the view. The host calls this each time the
// position changes, and before the first frame; it never waits. The core
// takes the place from the last position in each call that changes the
// layout (mdcore_resize with a new width, mdcore_set_style,
// mdcore_set_markdown), so the host has nothing to do there.
void mdcore_note_scroll(void *ctx, double scroll_y);

// The shape that the pointer has over a point in document space. The core
// decides it and the host shows it: the text cursor on a line of text,
// the default one in the margin, between blocks, and at a list marker or
// a check box. Ask again when the pointer moves and when the page moves
// under it. This call never waits: when a layout call or a frame works on
// the renderer, it returns MDCORE_POINTER_BUSY, and the host keeps the
// shape that it shows and asks again a little later.
// The edge of a column of a table (mdcore_table_edge_at).
typedef struct {
    long id, column;
    double width, least, most;
} mdcore_table_edge;
typedef enum {
    MDCORE_POINTER_DEFAULT = 0,
    MDCORE_POINTER_TEXT = 1,
    MDCORE_POINTER_BUSY = 2,
    MDCORE_POINTER_LINK = 3, // on a link: a click opens it
    MDCORE_POINTER_NOTE = 4, // on the number of a footnote: a click follows it
    MDCORE_POINTER_PICTURE = 5, // on a picture that is in a link: the host says what a click does
    MDCORE_POINTER_FIGURE = 6, // on the drawing of a figure: a drag moves it (mdcore_figure_pan)
    MDCORE_POINTER_COLUMN = 7, // at the edge of a column of a table: a drag moves it (mdcore_table_edge_at)
} mdcore_pointer;
// `note`: for a point on the number of a reference to a footnote, that
// number; it is not changed for each other point. NULL for a caller that
// does not need it.
mdcore_pointer mdcore_pointer_shape(void *ctx, double x, double y, long *note, mdcore_table_edge *edge);

// Links. The target of the link that a point of the page is on, as the
// document has it (UTF-8, not resolved: "https://…", "other.md#part",
// "#heading"), for a host that opens it. The pointer is good until the
// next call of this or of mdcore_note_text. NULL for a
// point on no link.
const char *mdcore_link_at(void *ctx, double x, double y, long *length);
// Code blocks. A line of code is one line, as wide as its text: a long
// one goes past the right edge of its card, and the reader scrolls the
// block sideways (with the host's scroll view on it), or wraps it. Each
// block keeps that state while the document is in the view. A block
// has a number (`id`) for the calls below; an edit above it in its part
// gives it another one, and the state of a new block.
//
// The card of the code block that a point of the page is on, for a host
// that shows its buttons (Copy, Wrap) on it: x and width in the view, y
// (its top) and height in document space. 1 for a point on a code
// block, 0 for a point on none. The host asks at each move of the
// pointer, so the call never waits: -1 while a layout call or a frame
// works on the renderer, and for a view with no layout yet; the host
// keeps what it shows and asks again later.
typedef struct {
    double x, y, width, height;
    long id;
    bool wrapped;   // the reader wrapped its lines
    bool fenced;    // code in a fence: it has a language, which can be empty
    // The first word of the line of the fence, for a host that shows it
    // at the pointer with no wait (UTF-8, `language_length` bytes, not
    // ended by a zero byte; a longer one is cut to the 64 bytes).
    // mdcore_code_language gives all of it.
    long language_length;
    char language[64];
} mdcore_code_block;
long mdcore_code_block_at(void *ctx, double x, double y, mdcore_code_block *out);
// All of a table as a Markdown table, with the source of each cell and no
// marks of a quote or a list around it (UTF-8, not ended by a zero byte),
// for a host that shows it alone. After it come the definitions of links
// and of footnotes of the document, so the links and the notes of its
// cells work in a page of the table only. Good until the next call of this or of
// a call that gives text as mdcore_code_text. NULL for no such table.
const char *mdcore_table_markdown(void *ctx, long id, long *length);
// The text of a code block, with no fence lines (UTF-8, not ended by a
// zero byte), for Copy. It is good until the next call of this, of
// mdcore_code_language, of mdcore_link_at or of
// mdcore_note_text. NULL for no such block.
const char *mdcore_code_text(void *ctx, long id, long *length);
// The language of a code block as its source has it: the first word of
// the line of its fence, in the letters of the source (UTF-8, not ended
// by a zero byte; length 0 for a fence with no language). It is good
// until the next call of this, of mdcore_code_text, of mdcore_link_at or of
// mdcore_note_text. NULL for no such block, and for
// code by its indent. The core draws no name of the language on the card
// of a code block: a host that shows it asks here, and changes it with
// mdcore_code_set_language (the lines of a fence do not show in Edit
// Mode, so the reader cannot type it there).
const char *mdcore_code_language(void *ctx, long id, long *length);
// The names of the languages whose code has colors, for a host that
// lists languages: the name with the number `index` from 0 on, in small
// letters, each language one time by its first name ("javascript", and
// not "js"), in no order that a reader knows (UTF-8, not ended by a
// zero byte). NULL after the last one. The names are the same for the
// life of the process, and so is their memory. A code block can have
// any other name too (mdcore_code_set_language).
const char *mdcore_code_language_name(long index, long *length);
// Gives a code block another language: the first word of the line of
// its fence becomes `utf8`, as it is given. The characters of the fence, the marks before it (an indent,
// a quote, a list item), and what comes after the word stay. Length 0
// takes the word out; what came after it is then the first word of the
// line. One change of the document and one step of Undo, of its own; the
// colors of the code are made again for the new language.
// False, with no change, for no such block, for code by its indent, for
// the name that is there, and for a name that the line of a fence cannot
// have: one with white space or a control character, one with "`"
// after a fence of "`", and one that starts with the character of its
// fence. The block keeps its number.
bool mdcore_code_set_language(void *ctx, long id, const char *utf8, long length);
// The code blocks between two heights of the page whose lines are wider
// than their cards (and are not wrapped), down the page: for a host that
// puts its own scroll view on each. The core draws no scroll bar. The
// card, in the space of mdcore_code_block_at; how far the lines start
// left of their place, and how far they can. A table of the page itself
// that is wider than the text is in the list too, with a number as a
// code block has one: its place is all of the width of the view, from
// its top to 20 points below it (the room for a scroll bar, in the
// space below the table: no block is lower for it), and all of
// the table moves. Writes at most `capacity`
// of them and returns how many there are: with a larger number, call
// again with more room.
typedef struct {
    double x, y, width, height;
    long id;
    double scroll_x, most_x;
    bool table; // a table, not code
} mdcore_scrolling_code;
long mdcore_scrolling_codes(void *ctx, double top, double bottom, mdcore_scrolling_code *out, long capacity);
// Moves a code block, or a table that is wider than the text, sideways:
// `to` is how far its lines start left of their place, as `scroll_x`. For the host's scroll view on the block,
// which the reader scrolls: also past the two edges, in its bounce. True
// when the block moved; the page is the same for the host, only the
// next frame is another. A caret in a code block moves its block for
// itself, as far as it must to show.
bool mdcore_code_scroll_to(void *ctx, long id, double to);
// Moves a table that is wider than the text sideways, as little as it
// takes for a cell (mdcore_block_text's number) to show in the width of
// the text, as a caret in it does: for a reader with no caret there (an
// accessibility client). With `from` 0 or more, it shows the bytes `from`
// to `to` of the cell's text in place of the whole cell (a link in a
// cell wider than the text); -1 for the cell. The row of the cell must
// be laid out (mdcore_block_lay_out). True when the table moved; the
// host shows its new `scroll_x` (mdcore_scrolling_codes).
bool mdcore_block_reveal_cell(void *ctx, long block, long cell, long from, long to);
// The edge of a column of a table at a point of the view: in a row of
// the table, at most 5 points from the right edge of one of its
// columns. The reader gives the column another width with a drag of it.
// `id` is the table, as a code block has one, and `width` is the width
// of the column with its padding. `least` and `most` are the least and
// the most width that mdcore_table_set_column gives it: a column that
// the room of its table squeezed can be narrower than `least`. False, with nothing written, for each
// other point. mdcore_pointer_shape writes the same to its `edge` (when
// that is not NULL) for MDCORE_POINTER_COLUMN, with no wait.
bool mdcore_table_edge_at(void *ctx, double x, double y, mdcore_table_edge *out);
// Shows the edge of a column as a line down its table, for the edge
// that the pointer is at and the one that a drag moves; a column below
// 0 shows none. The line follows the edge when the column gets another
// width. True when what shows changed: the host draws a frame.
bool mdcore_table_edge_show(void *ctx, long id, long column);
// Gives a column of a table the width `width` (with its padding), for a
// drag of its edge. Each column of the table then keeps the width that
// it has, and a cell that is wider than its column wraps. The width is
// not less than the least width of a column. A table of the page itself
// can get wider than the text, and then scrolls sideways
// (mdcore_scrolling_codes); a column of a table in a quote, a list, or
// an alert is not wider than what the width of its room leaves beside
// the other columns. The widths are of
// the view: the document does not change, a zoom keeps them, and
// mdcore_forget_code_views forgets them. An edit above the table in its
// part of the document also forgets them. The table gets another
// height; the text that the reader is at stays where it is. True when
// the table changed. A width of 0 or less is the width of the text of
// the header of the column on one line: for a double click on the edge.
bool mdcore_table_set_column(void *ctx, long id, long column, double width);


// An edit of the rows or the columns of a table, at one of its cells.
// A new row has no text; a new column has no text and no alignment. A
// row or a column moves by one place. The header stays the first row:
// no row goes above it or changes places with it, and a delete of it
// makes the next row the header. A table keeps one column.
typedef enum {
    MDCORE_TABLE_ROW_ABOVE = 0,
    MDCORE_TABLE_ROW_BELOW = 1,
    MDCORE_TABLE_ROW_DELETE = 2,
    MDCORE_TABLE_ROW_UP = 3,
    MDCORE_TABLE_ROW_DOWN = 4,
    MDCORE_TABLE_COLUMN_LEFT = 5,
    MDCORE_TABLE_COLUMN_RIGHT = 6,
    MDCORE_TABLE_COLUMN_DELETE = 7,
    MDCORE_TABLE_COLUMN_MOVE_LEFT = 8,
    MDCORE_TABLE_COLUMN_MOVE_RIGHT = 9,
} mdcore_table_op_kind;
// The cell of a table that a point of the view is in: the table (as
// mdcore_table_edge has it), the row (0 is the header) and the column of
// the cell, and in `allowed` a bit for each edit that the table has at
// the cell (1 << MDCORE_TABLE_ROW_ABOVE, ...): for the state of the
// items of a menu. With the places in the view's page: the left and the width of the column,
// the top and the height of the row, and the frame of the rows of the
// table that are laid out (a table of many rows has some of them).
// `header` is how much of the view the header covers while it is pinned
// (its row and a little room above it), 0 for a table that
// pins none.
// False, with nothing written, for each other point.
typedef struct {
    long id, row, column, allowed;
    double x, width, y, height;
    double frame_x, frame_y, frame_width, frame_height;
    double header;
} mdcore_table_cell;
bool mdcore_table_cell_at(void *ctx, double x, double y, mdcore_table_cell *out);
// The same for a move of the pointer: it does not wait, and returns -1
// when the core works on a frame (ask again a little later), 0 for a
// point in no cell, 1 for a cell. The row, with its top and height, is
// only there for a point at most `row_band` points from the left edge of
// the table, and is -1 for each other point (the edits of a row are
// only for a point near that edge): `allowed` then has the edits of the
// column only.
long mdcore_table_cell_near(void *ctx, double x, double y, double row_band, mdcore_table_cell *out);
// Selects all of the cells of a column of a table (`row` below 0) or of
// a row (`column` below 0), as a drag over them does, in a view with a
// caret. True when the table has the column or the row.
bool mdcore_table_select(void *ctx, long id, long row, long column);
// Makes the edit, as one step of Undo, in a view with a caret. The caret
// goes to the new row or column, to the one that moved, or to where the
// one that went was. An edit of columns writes each line of the table
// again, with one space at each side of each cell. True when the source
// changed.
bool mdcore_table_op(void *ctx, long id, long row, long column, mdcore_table_op_kind op);
// Wraps the lines of a code block, or makes them one line each again.
// The block gets another height; the text that the reader is at stays
// where it is. True when the block changed.
bool mdcore_code_set_wrapped(void *ctx, long id, bool wrapped);
// The caret is in a code block that moved sideways, out of its card: the
// text there does not show. A host that draws its own caret hides it.
bool mdcore_caret_hidden(void *ctx);
// Another document: each code block is as a new one again (not wrapped,
// at its left edge), also one that the change kept. The text that the
// reader is at stays where it is.
void mdcore_forget_code_views(void *ctx);
// The height of the page where a heading starts: `index` counts the
// headings from 0 in their order, as mdcore_outline gives them. The core
// lays that part of the page out, so the page can be another height after
// this (mdcore_page_area). False for no such heading.
bool mdcore_heading_top(void *ctx, long index, double *y);
// The height of the page of the place that raw HTML names: a tag with the
// `id` (`<a id="part"></a>`), or else an "<a>" with the `name`. The name is
// UTF-8 of `length` bytes, with no "#" and no percent encoding; large and
// small letters differ, as in a browser. It lays out as mdcore_heading_top
// does. False for no such tag. It can parse all of the source, so a host
// asks when the reader follows a link, not at each frame.
bool mdcore_anchor_top(void *ctx, const unsigned char *name, long length, double *y);
// The heights where all of the headings start, in the same order, in one
// walk of the document (mdcore_heading_top walks to its heading each
// time): up to `capacity` of them in `out`. It lays out what is not laid
// out, as mdcore_heading_top does, but opens no alert: a heading in a
// closed one has the height below its title. Returns the number of headings.
long mdcore_heading_tops(void *ctx, double *out, long capacity);
// The last heading that starts at a height of the page or above it, with
// the same count: for a host that shows in an outline where the reader
// is. -1 for no heading there. The host asks at each step of a scroll, so
// this never waits: -2 while a layout call or a frame works on the
// renderer, and for a view with no layout yet, and the host keeps what
// it shows.
long mdcore_heading_at(void *ctx, double y);

// Alerts that fold. An alert with a fold mark after its tag ("[!faq]-",
// "[!faq]+") shows a chevron after its title, closed or open as the mark
// says. In a view with no caret (a reader), a click on the title opens
// and closes it: the host gives the point of the click here. True when
// the point was on such a title and the alert changed; the page has
// another height then (mdcore_page_area), with the text that the reader
// was at where it was. With `slide`, the body comes into view or goes
// out of it in the next frames (mdcore_animates), and the page below it
// moves with it (a host leaves it out for a reader who asked for less
// motion); the page of an alert that closes has its new height after
// the last one of those frames. The change is of the view only: the source keeps
// its mark, and a title block whose mark changes starts as its mark
// says again. A view with a caret (an editor) shows each alert open, and this
// is false there. Find opens a closed alert that its match is in.
// mdcore_pointer_shape gives the arrow over such a title.
bool mdcore_fold_toggle(void *ctx, double x, double y, bool slide);
// The same for the title block of an alert (mdcore_blocks): for a host
// that has no point, such as an accessibility client. False for a block
// that is no title of an alert that folds, and in an editor.
bool mdcore_fold_toggle_block(void *ctx, long block, bool slide);
// True for a point of the page on the title of an alert that
// mdcore_fold_toggle opens and closes: a press there is one on a
// control, which selects no word with its second click.
bool mdcore_fold_at(void *ctx, double x, double y);

// Footnotes. A reference in the text shows as the number of its
// footnote, and the text of a footnote has that number as its mark. The
// text is where its definition is in the source, in a page that is read
// and in one that is edited.

// The footnote that a point of the page is on: the number of a reference
// (`definition` false), or the number mark of the text of a footnote
// (`definition` true). False for each other point.
bool mdcore_note_at(void *ctx, double x, double y, long *number, bool *definition);
// The height of the page where the block of a footnote starts: of its
// text (`reference` 0), or of one of its references, counted from 1. The
// core lays that part of the page out, so the page can be another height
// after this (mdcore_page_area). False for no such footnote.
bool mdcore_note_top(void *ctx, long number, long reference, double *y);
// Find. Looks for a text in the text that the page shows (not in the
// source: the marks of Markdown are not found, but for the ones that show
// around the caret of an editor, which are text of the page then), or
// in the Markdown source as it is while that shows
// (mdcore_set_source_mode), with small and large
// ASCII letters as the same letter; `word_start`: only at the start of a
// word. The matches have a highlight on the page until a call with an
// empty text. A call with a new text (or another `word_start`) goes to
// the first match at or after the first line of the view, or stays at the match
// that the reader is at when the new text is there too; a call with the
// same text again goes to the next match, or with `backwards` to the one
// before, and from the last one to the first. `index` (from 1; 0 for no
// match) and `total` say which match the reader is at. True with the
// range of the page that the first line of that match has (`top`,
// `height`, points), for a host that scrolls to it: the core lays that
// part of the page out, so the page can be another height after this
// (mdcore_page_area). With `bounce`, the match that the call went to
// grows and comes back in the next frames, as the find indicator of the
// system does (a host leaves it out for a reader who asked for less
// motion). The matches follow a change of the text.
bool mdcore_find(void *ctx, const char *query, long length, bool word_start, bool backwards, bool bounce,
                 long *index, long *total, double *top, double *height);
// True while the page moves with no call of the host: the match that
// mdcore_find went to has its bounce, or the body of an alert slides
// (mdcore_fold_toggle). The host draws one more frame after each frame
// until this is false. While the body of an alert slides, mdcore_tasks
// and mdcore_scrolling_codes give the places of the frame, and leave
// out what the frame hides: a host asks them again after each frame.
bool mdcore_animates(void *ctx);
// Which match the reader is at and how many there are, as mdcore_find
// gives them: for a host that shows the two, after a change of the text.
void mdcore_find_count(void *ctx, long *index, long *total);
// The text of a footnote, plain, UTF-8: for a host that shows it beside
// its number (a pointer over the number). The pointer is good until the
// next call of this or of mdcore_link_at. NULL for no
// such footnote.
const char *mdcore_note_text(void *ctx, long number, long *length);

// Selection. phase: 0 = mouse down, 1 = drag, 2 = the mouse down of a
// double click, 3 = of a triple click. x, y are in document space.
// The pointer is in a drag when it is some points away from where the
// button went down: before that, a call with phase 1 does nothing, so a
// click selects nothing (the text under the pointer can be another one
// after a click that made marks show).
// A view with a caret has it at the end of the selection that a drag
// moves, where the source has room for text there.
// A double click selects the word at the point, or the character there
// (a space, a sign); a triple click the text of the paragraph, the
// heading, or the table cell, and the line of a code block. Both select
// at the source under the first click: that click can make marks show
// at the caret, and they move the text. A drag after either selects by
// whole words or lines.
// A press in the panel of front matter starts a selection of its rows,
// which a drag makes (whole rows, as the cells of a table: from the row
// of the press to another row at the pointer, and below the panel to the
// last row with the text from its start; a drag from the text up into
// the panel selects the rows from the pointer down). A copy of the
// selection has the lines of the rows before the text, and all of the
// front matter for all of its rows. mdcore_has_selection is true with
// rows selected and no text.
void mdcore_mouse(void *ctx, double x, double y, int phase);
// The click of the right button: selects the word at the point, as a
// double click, unless the selection has the point. A point on no word
// (a space, a sign, after the end of a line) ends the selection, as a
// click there: a view with a caret gets it there. True when text is
// selected after it.
bool mdcore_select_word(void *ctx, double x, double y);
// A view with a caret has it at the end of the selection after this.
void mdcore_select_all(void *ctx);
// Ends the selection. mdcore_set_markdown keeps a selection through a
// change of the text; a host calls this for the text of another document.
void mdcore_select_none(void *ctx);
// True when text is selected. A host that draws the caret itself shows
// none then.
bool mdcore_has_selection(void *ctx);
// The selected text as UTF-8, as the page shows it: for Copy as Plain
// Text in Read mode. The pointer is valid until the next call of this,
// mdcore_selection_source, or mdcore_selection_reader_copy.
const char *mdcore_selection_text(void *ctx, long *length);
// The Markdown source of the selected text as UTF-8, for a copy in Edit
// Mode: the bytes of the source from the first selected character to
// the last one, with the marks of an element whose text is all selected,
// all the lines of a first or last block whose text is all selected, and
// all of the source for all of the text (with no byte order mark). The
// pointer is valid until the next call of this,
// mdcore_selection_reader_copy, or mdcore_selection_text.
const char *mdcore_selection_source(void *ctx, long *length);
// What a copy in Read mode gives, as UTF-8, as the web reader copies: the
// text that the page shows for a part of one block; the source lines of
// a block whose text is all selected; for a selection over blocks, the
// source from the first to the last, with the page text of a first or
// last block that is not all selected; all of the source for all of the
// text (with no byte order mark). The pointer is valid until the next
// call of this, mdcore_selection_source, or mdcore_selection_text.
const char *mdcore_selection_reader_copy(void *ctx, long *length);

// The page for a reader who does not see it. These calls describe the
// blocks of the document, their texts, and where they are, so a host can
// make an accessibility tree (VoiceOver on Apple systems) or test the page
// with no pixels. They know no platform. Offsets are UTF-8 bytes of the
// text of a block or a cell (not of the source); y is in document space.
// A text is addressed as a caret is: a block and a cell, which is 0 for a
// block that is no table, and counts the cells of a table from 0, row by
// row, the header row first.
//
// While the rest of a large document that opens in two steps is parsed,
// these calls describe the part that is there; the revision goes up when
// the rest comes. No call here lays out but mdcore_block_lay_out, and
// none moves the caret or the selection. A block number is no identity:
// it changes when a block is added above it. Pointers are good until the
// next call of the same function.

// Says that this header has these calls, for a program that is also
// built with a core from before them (bench/bench.m).
#define MDCORE_DESCRIBES 1

// Goes up with each change of what mdcore_blocks says: an edit, a parse,
// a task that is checked, the marks that show at a caret, another setting
// of line breaks, an alert that opens or closes (its blocks are hidden or
// not), a figure whose drawing fails (it is code then). It says when a host makes its tree again; mdcore_layout_revision
// says when its frames change. Never waits.
long mdcore_document_revision(void *ctx);
// Goes up with each change of the source (mdcore_source): an edit, a new
// text from the host, a task that is checked. Not with the marks at a
// caret, a fold, or a layout. Never waits.
long mdcore_source_revision(void *ctx);

// How many blocks the document has.
long mdcore_block_count(void *ctx);

typedef enum {
    MDCORE_KIND_PARAGRAPH = 0,
    MDCORE_KIND_HEADING = 1,
    MDCORE_KIND_CODE = 2,
    MDCORE_KIND_RULE = 3,
    MDCORE_KIND_TABLE = 4,
    MDCORE_KIND_FIGURE = 5,  // a diagram: a code block that the core draws (one whose drawing failed is code)
    MDCORE_KIND_FORMULA = 6, // a paragraph that is one formula ("$$…$$", a fenced block of math)
} mdcore_kind;

typedef enum {
    MDCORE_MARKER_NONE = 0,
    MDCORE_MARKER_BULLET = 1,
    MDCORE_MARKER_NUMBER = 2,
    MDCORE_MARKER_TASK_OPEN = 3,
    MDCORE_MARKER_TASK_DONE = 4,
    MDCORE_MARKER_NOTE = 5,  // the first block of the text of a footnote; `number` is its number
    MDCORE_MARKER_ALERT = 6, // the title of an alert; `alert_kind` and `fold` say more
} mdcore_marker;

typedef enum {
    MDCORE_FOLD_NONE = 0,   // the alert does not fold
    MDCORE_FOLD_CLOSED = 1,
    MDCORE_FOLD_OPEN = 2,
} mdcore_fold;

typedef struct {
    int kind;       // mdcore_kind
    int marker;     // mdcore_marker: the mark of the list item that the block is the first block of
    int level;      // a heading: 1 to 6
    // The title of an alert: its kind, from 0: note, tip, important,
    // warning, caution, abstract, info, todo, success, question, failure,
    // danger, bug, example, quote. And its fold (mdcore_fold) as the view
    // shows it, also after the reader opened or closed it.
    int alert_kind;
    int fold;
    unsigned int ordered; // a bit for each level of nest, from the outer one: an item of a numbered
                          // list there (also a task)
    unsigned int lists;   // a bit for each level of nest: the block is the first one of a list there
    bool hidden;    // in the body of a closed alert: the page does not show it
    bool has_items; // its text or a cell has a link, an image, a formula, or a note (mdcore_block_inlines)
    long number;    // MDCORE_MARKER_NUMBER: the number of the item; MDCORE_MARKER_NOTE: of the footnote
    long item;      // the list item that the block stands directly in, a number from 1 that the
                    // blocks of one item share; 0 for none. Only for one revision: an edit can
                    // give the item another number
    long line;      // MDCORE_MARKER_TASK_OPEN and _DONE: the source line of its "[ ]", from 1, as
                    // mdcore_set_task_checked takes it
    // The containers that the block is in, from the outer one in: 3 bits
    // for each (1 quote, 2 list item, 3 alert, 4 <details>, 5 <blockquote>
    // of raw HTML), the outer one in the lowest three; `depth` of them (up
    // to 21 in `nest`). `opens`: how many of them,
    // from the inner one out, start at this block; `closes`: end at it.
    unsigned long long nest;
    long depth, opens, closes;
    long columns, rows; // a table, with its header row
    long source_start, source_end; // the range of the source that the block has
    long line_start;    // the start of its first line: the first block's range also has the
                        // front matter and the empty lines before it
    long text_len;      // bytes of its text (mdcore_block_text with cell 0); 0 for a table
    // The name that the page shows for the block: the language of a code
    // block or a figure; the title of an alert (its own, or the type of
    // its tag, "Note"). Cut at 64 bytes, at a whole character.
    long name_len;
    char name[64];
} mdcore_block_info;

// The blocks from `first` on, at most `capacity` of them, in their order.
// Returns how many it wrote. It reads the document only, so a host can
// ask for all blocks of a large document.
long mdcore_blocks(void *ctx, long first, mdcore_block_info *out, long capacity);

// The text of a block or of a cell of a table, UTF-8, not ended by a
// zero byte: the text that the page shows, with no Markdown marks. An
// image and a formula are each one character, U+FFFC, where
// mdcore_block_inlines says what they are; a reference to a footnote is
// its number. Code has its lines with no fences. NULL for a rule and for
// no such block or cell.
const char *mdcore_block_text(void *ctx, long block, long cell, long *length);

typedef enum {
    MDCORE_INLINE_LINK = 0,    // the run of its text; `number` is the same for each part of one link
    MDCORE_INLINE_IMAGE = 1,   // `target` its address, `label` its alternative text
    MDCORE_INLINE_FORMULA = 2, // `target` its LaTeX, `label` its source with the "$"
    MDCORE_INLINE_NOTE = 3,    // a reference to a footnote: `number` is the number (mdcore_note_text)
} mdcore_inline_kind;

typedef struct {
    int kind;       // mdcore_inline_kind
    long from, to;  // its bytes of the text (mdcore_block_text)
    long number;
    const char *target; // UTF-8, not ended by a zero byte, not resolved ("other.md#part")
    long target_len;
    const char *label;
    long label_len;
    // An image of raw HTML ("<img width="128">"): the size that its tag
    // asks for in points, 0 for none, and its width as a part of the
    // width of the text ("50%" is 0.5), 0 for none.
    double width, height, width_part;
} mdcore_inline;

// The links, images, formulas, and references to footnotes of the text
// of a block or a cell, in their order.
// An image in a link is an item of its own as well. Writes at most
// `capacity` and returns how many there are. The strings are good until
// the next call of this.
long mdcore_block_inlines(void *ctx, long block, long cell, mdcore_inline *out, long capacity);

// The styles of the text of a block or a cell: a run for each span of
// it, in order, that covers all of the text (mdcore_block_text). Two
// runs next to each other can have the same style (a link ends between
// them). What a link, an image, a formula, or a note names is in
// mdcore_block_inlines, at the same bytes.
typedef enum {
    MDCORE_RUN_BOLD = 1,
    MDCORE_RUN_ITALIC = 2,
    MDCORE_RUN_CODE = 4,
    MDCORE_RUN_STRUCK = 8,
    MDCORE_RUN_LINK = 16,    // in a link
    MDCORE_RUN_NOTE = 32,    // the number of a footnote
    MDCORE_RUN_OBJECT = 64,  // an image or a formula (U+FFFC)
    // The styles that only raw HTML gives: <u>/<ins>, <mark>, <sub>,
    // <sup>, <kbd> (with MDCORE_RUN_CODE), <small>.
    MDCORE_RUN_UNDERLINE = 128,
    MDCORE_RUN_HIGHLIGHT = 256,
    MDCORE_RUN_SUB = 512,
    MDCORE_RUN_SUPER = 1024,
    MDCORE_RUN_KEY = 2048,
    MDCORE_RUN_SMALL = 4096,
} mdcore_run_style;

typedef struct {
    long from, to;  // its bytes of the text
    int style;      // mdcore_run_style bits
} mdcore_run;

// Writes at most `capacity` and returns how many there are.
long mdcore_block_runs(void *ctx, long block, long cell, mdcore_run *out, long capacity);

// The alignment of each column of a table, from the line under its
// header: 0 none (left), 1 center, 2 right. Writes at most `capacity` and
// returns how many columns there are; 0 for a block that is no table.
long mdcore_table_aligns(void *ctx, long block, int *out, long capacity);

typedef struct {
    double x, y, width, height; // x in the view, y in document space
} mdcore_rect;

typedef struct {
    double x, y, width, height; // x in the view, y in document space
    // False when the block has no layout yet: the rectangle is then from
    // the estimated height of its part of the page, a hint until
    // mdcore_block_lay_out (or a scroll) gives it its place.
    bool exact;
} mdcore_frame;

// Where the blocks from `first` on are, at most `capacity` of them, in
// one walk of the page: for a host that needs many (a tree of all of the
// blocks). It never lays out. A block in a closed alert has no height.
// Returns how many it wrote.
long mdcore_block_frames(void *ctx, long first, mdcore_frame *out, long capacity);

// Where one block is (`cell` -1), or a cell of a table (a cell whose row
// has no layout yet gives the frame of its table, not exact). It never
// lays out. False for no such block or cell.
bool mdcore_block_frame(void *ctx, long block, long cell, mdcore_frame *out);

// Lays out the part of the page that has a block, so mdcore_block_frame
// is exact for it, and keeps the text at the reader's view where it is:
// the page can be another height after this (mdcore_page_area), but the
// scroll offset shows the same text. It opens no closed alert. False for
// no such block.
bool mdcore_block_lay_out(void *ctx, long block);

// The rectangles of a range of the text of a block or a cell (`from`
// before `to`), one for each line that the
// range is on, for a host that shows where words are. An empty range
// gives the place of a caret there, with no width. Only a block with a
// layout has them (mdcore_block_lay_out). Writes at most `capacity` and
// returns how many there are.
long mdcore_block_range_rects(void *ctx, long block, long cell, long from, long to, mdcore_rect *out, long capacity);
// The first byte of each line of the text of a block or a cell, as the
// page breaks it (after a line break of the text, and where it wraps),
// in their order. None for a block with no layout. Writes at most
// `capacity` and returns how many there are.
long mdcore_block_line_starts(void *ctx, long block, long cell, long *out, long capacity);

// The text nearest to a point of the page (x in the view, y in document
// space) in what is laid out: its block, its cell, and its byte. No caret
// and no selection moves. False for a page with no text there.
bool mdcore_place_at(void *ctx, double x, double y, long *block, long *cell, long *byte);

// Edit Mode for a client: the view is a text area of the Markdown
// source. Offsets are UTF-8 bytes of the source (mdcore_source). None
// of these lays out; each waits for a frame that is being drawn. In the
// view of the source (mdcore_set_source_mode) they are of its caret, its
// selection, and its rows.

// The selection as a range of the source, in the order of the source:
// the bytes that a copy in Edit Mode takes (mdcore_selection_source), so
// bold text that is all selected comes with its "**", and a range that
// mdcore_select_range set can read back other. A caret is an empty range
// at it. No side effect. False for no caret and no selection.
bool mdcore_selection_range(void *ctx, long *from, long *to);
// Selects a range of the source, with the caret at `to`, which can be
// before `from`; an empty range puts the caret there. The marks of the source at the caret show, as
// after a move of the caret. With no caret (Read mode) it selects the text
// of the range, and an empty range ends the selection. False for a
// range that is not in the source: nothing changes then. `upstream`: the
// caret is at the end of a line that wraps there, not at the start of the
// next one, which has the same offset.
bool mdcore_select_range(void *ctx, long from, long to, bool upstream);
// The offset of the source where a caret at `offset` goes with a move. No
// caret moves. -1 for no place to go to, in the view of the source, and
// for an offset with no layout. A move up or down goes to the x `*goal`;
// when that is below 0, it is the x of the offset, and is given back for
// the next move of the run. NULL for no run. `*upstream` is the side of the
// offset, as mdcore_select_range has it (the caret's own side counts too),
// and then of the result. NULL for a host that does not need it.
long mdcore_source_move(void *ctx, long offset, mdcore_move move, double *goal, bool *upstream);
// The rectangles of a range of the source, as mdcore_block_range_rects
// gives them (x in the view, y in document space): one for each line
// of the text of the range, and the frame of each block or cell that is
// all in it. A range of text that does not show (marks away from the
// caret, the line of a fence) gives the place of a caret at the text
// nearest to it. Only what is laid out. Writes at most `capacity` and
// returns how many there are.
long mdcore_source_rects(void *ctx, long from, long to, mdcore_rect *out, long capacity);
// The box of the rows of front matter that a drag selected (x in the view, y
// in document space), for a host with no surface, which draws it beside
// the rectangles of the selected text (mdcore_source_rects). False when
// no row is selected.
bool mdcore_front_rows_rect(void *ctx, mdcore_rect *out);
// The highlights of the matches of mdcore_find between two heights of the
// page, or with `active` only of the match that the reader is at, one
// rectangle for each line of a match:
// at most `capacity` into `out`; returns how many there are. For a host
// with no surface, which marks them itself.
long mdcore_find_rects(void *ctx, bool active, double top, double bottom, mdcore_rect *out, long capacity);
// The offset of the source where a caret at a point goes (x in the view,
// y in document space; for a pointer, mdcore_shown_y first), in what is
// laid out. No caret moves. -1 for no
// text there. `*upstream` is the side, as mdcore_select_range has it; NULL
// for a host that does not need it.
long mdcore_source_at(void *ctx, double x, double y, bool *upstream);

// SVG drawings that the core draws itself: the kind that an export tool
// writes, with an animation in it (groups, shapes, gradients, masks,
// values that change with time), and the badges of a README. The system draws no animation of
// an SVG and draws such a file wrong. This is a part of SVG:
// mdcore_svg_open gives null for a file with something that the core
// does not draw (`use`, a style sheet, a picture of pixels), and for what is no SVG; the host
// draws that file in its own way. These calls need no mdcore context. A
// drawing is used by one thread at a time.
void *mdcore_svg_open(const void *bytes, long length);

// The size of a drawing in points, how long its animation is in seconds
// (0 for a drawing that does not move), and if the animation starts
// again at its end.
void mdcore_svg_info(void *drawing, double *width, double *height, double *duration, bool *repeats);

// Draws the drawing at a time of its animation into pixels, in all of
// their size: rows from the top down, 4 bytes for each pixel in the
// order blue, green, red, alpha, the colors multiplied by the alpha
// (what mdcore_set_image_pixels takes). False for no draw.
bool mdcore_svg_draw(void *drawing, double time, long width, long height, void *pixels, long bytes_per_row);

// A number for all that the animation of a drawing says at a time: with
// the same number at two times, the picture is the same. A host draws
// no new picture for a time of a wait, where nothing moves.
unsigned long long mdcore_svg_state(void *drawing, double time);

void mdcore_svg_close(void *drawing);

#endif
