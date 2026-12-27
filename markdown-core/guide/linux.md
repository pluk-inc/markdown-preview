# Linux

The core on Linux. State: text, SVG, formulas, and the layout work, and
`test.sh` runs the unit tests of every package. The renderer, paper, and
the library itself do not build there yet. There is no app.

## Decisions

- **The text comes from HarfBuzz, FreeType, and Fontconfig directly, not
  from Pango** (2026-12-22). Measured on one arm64 machine: a table cell
  is shaped in 1.2 µs (low-level Pango 2.3), 1 MB of Latin text is shaped
  and broken in 105 to 111 ms (245 to 264). In Pango the width of a word
  depends on the words beside it (a space takes the font of its
  neighbour), so the sums of `text.Widths` are wrong by up to 16 points,
  and four threads with one font map crash.
- **FriBidi** gives the direction of text, **libunibreak** the places of
  line breaks and carets, **libthai** the words of Thai. **Cairo** draws
  the images of glyphs and shapes. Its bindings are in `pkg/cairo`, and
  the ones of the text libraries in `text/bindings_linux.odin`: only what
  is called.

## How the text backend works

- **A `Face` is a font file with its variations; the process keeps each
  one.** A `Font` is a face at a size, with a count of its owners. The
  fonts that stand in for missing characters belong to the font that asked
  for them (`Font.fallbacks`), so they live as long as it. Fontconfig is
  asked one time for each face, script, and character.
- `font_named` gives the nearest family of the system when the name is not
  installed, as CoreText does. A family with no italic face or no heavier
  face keeps the one that it has: Fontconfig's own slant and weight by
  force are taken off, because the widths would not have them.
- **The script and the font of a space are those of the word before it and
  of the text**, never of the word after it. This is what makes the width
  of a text the sum of its words.
- A paragraph is shaped as a whole. A line takes a part of those glyphs,
  and shapes again only where HarfBuzz says that a cut changes them
  (`Shaped.unsafe`). `CUT_KEEPS_KERNING` is false: a cut in a word has no
  kerning with the letter after it.
- libunibreak gives no break in `"x" (note)`. The backend adds one before
  an opening bracket after a space, because `widths_breaks_known` says
  that a line breaks there.
- Each hard line has its own direction (`Item.base`); the `dir`
  of `paragraph_create` sets it for all of them, also for a line of only
  ASCII, which skips FriBidi in every other case.
- The white space at the end of a line from right to left is left of its
  text, at a negative x, as in CoreText. The text itself starts at 0.
- Many fonts of Linux join "fi" in one glyph (the font of the Mac does
  not). A word with it has no sum of widths, so it is shaped one time,
  and a table cell is shaped when a line has to break inside such a word. A
  break at a space needs no shaping, but where a word fills the column to
  within 0.001 points, the cell is shaped to be sure.
- At a change of direction, the first caret place is the start of the
  character after the caret, and the second one the end of the character
  before it. CoreText gives the two in another order there.
- A tab goes to the next multiple of 28 points, the stops of CoreText. The
  stops are of the paragraph and not of the line, so a tab after a soft
  line break is not on a stop of its line.

## How SVG is drawn

- `svg/draw_linux.odin` is the Cairo twin of `draw_darwin.odin`; what is
  no drawing is shared. All fixtures of the diagrams draw, and compared
  with the Mac only the fonts differ.
- **An error of Cairo stays in its context: nothing after it is drawn.**
  So a transform that cannot be inverted is not set (`concat`), and
  `text.line_show` leaves out text below half a pixel, and fills the
  outlines from HarfBuzz for text that is very large, or both turned and
  stretched. A tiny emoji is such an error too.
- Cairo has no blur: a shadow is three box blurs of the cover of the
  element, the approximation that the SVG specification gives. An element
  outside the picture casts no shadow into it (no diagram has one).

## Tests

`markdown-core/test.sh` works on Linux with the system packages that
`.github/workflows/core-linux.yml` installs; that job runs it on amd64 and
arm64. A test that depends on a font of the Mac has its part in
`when ODIN_OS == .Darwin` or in a `*_darwin_test.odin` file with
`#+build darwin`.

Type-check the Linux files on a Mac with
`odin check markdown-core/src/text -no-entry-point -target:linux_arm64`.
Odin does not link for Linux on a Mac.

## Not tested

A computer with a real desktop, other fonts than Noto and DejaVu, bitmap
fonts, and a PDF from the paper procedures.
