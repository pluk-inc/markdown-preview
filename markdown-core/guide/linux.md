# Linux

The core on Linux. State: `build.sh` builds the library, which lays out,
draws frames, and draws paper; `test.sh` runs the unit tests of every
package. The app is in `linux/` (`linux/README.md`).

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
- That white space can have another direction than its text
  (`Visual.level`, not the level of its item): its caret places are then
  the other way (`visual_mirrored`).
- The caret after a run with room (`Run.after`) is in the middle of the
  room, and before it at the end of a line, as in CoreText: the layout
  makes the box of inline code from this.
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
- The `textLength` of a text makes its glyphs wider or narrower here, and
  changes the space between them on Apple systems.

## How a frame is drawn

- **All GL calls are in `frame_draw`, on the thread that draws**, but for
  `shared_empty`: it frees the shared buffers on the thread of the host, under
  `gpu.lock` and with the context current, and gives the thread its own context
  back. The other calls copy what the GPU needs to memory (`Object.uploads`), on
  any thread, and the next frame that draws the object uploads it. A freed
  object puts its GL name in a list, which the next frame deletes.
- **One context for the process**, with no window (`EGL_MESA_platform_surfaceless`),
  and a lock for each frame. Two views draw one after the other. The
  context that the thread had before (that of a host) is current again after.
- **A frame goes to the host in a buffer of the GPU (DMABUF), with no copy**
  (`share` of `mdcore_surface`, `shared_linux.odin`). Measured on an M3 Pro
  at 3024 x 1872 and 120 Hz (2026-12-23), a scroll of `samples/full.md`: with
  the copy to memory and the upload by GTK, one paint took 11 ms and 36 to 46 %
  of the refreshes were missed; with the shared buffer 2.3 ms and below 1 %.
- Where the driver or the host cannot share, the frame is copied to memory of
  the host (`take` and `give`).
- A shared frame is finished (`glFinish`) before the host gets it, because the
  host reads it with no fence. A free buffer waits behind the others, because
  the display can still read it.
- The first time that the driver or the host cannot share, `shared.off` ends it
  for the process: no later frame tries again. That frame is drawn a second
  time, to memory, because `take` can wait and must not hold `gpu.lock`. The
  shared buffers end with the next frame, and one that the host gives back
  after that ends with the frame after it comes back.
- `release` of a shared buffer can come on any thread, so the lists of `shared`
  have a lock of their own, and a buffer ends only under `gpu.lock` with the
  context current (`shared_bury`). The free ones of another size end when the
  first of a new size is made.
- After `mdcore_release_drawables` a buffer that the host still has ends when it
  comes back (`shared.hidden`), until the next frame. So a host must not call
  `release` while it holds a lock that a frame waits for.
- A plane that the driver gives no file descriptor is in the buffer of the
  plane before it.
- The pixels of pictures and colored glyphs are blue first, those of a
  frame red first: the textures swap the two (`TEXTURE_SWIZZLE_R`).
- An upload that fails keeps its pixels, and the frame is given back as
  not drawn (`give` with `drawn` false).
- A texture has at most 4096 pixels on a side (`text.TEXTURE_MOST`), the
  limit of small GPUs. A larger picture is made smaller, and the atlas of
  the glyphs is wider (`ATLAS_WIDER`), so that it holds as much as on the
  Mac, where it can be 16384 high.
- The shaders are the twins of `shaders/quad.metal`: change them together.
- On paper, text goes through the same guard as in an SVG (`glyphs_show`).

A host links the library with `cairo`, `cairo-ft`, `egl`, `glesv2`,
`harfbuzz`, `fontconfig`, `freetype2`, `fribidi`, `libthai`, and
`unibreak` (`tests/frames/run.sh` has the full command). The fonts
of a style come from `mdcore_font_create`; the host gives them back with
`mdcore_font_release`, also right after `mdcore_set_style`, as the core
keeps its own reference. Null is the font of the system.

## Tests

`markdown-core/test.sh` works on Linux with the system packages of the
image of `.github/workflows/core-linux.yml`; that job runs it on amd64 for
a pull request, and also on arm64 for `main`. The macOS workflows run
it on a Mac, with the tests of paper (`macos/ci_scripts/`). A test that depends on a font of the Mac has its part in
`when ODIN_OS == .Darwin` or in a `*_darwin_test.odin` file with
`#+build darwin`.

The packages and the Odin compiler of that job are in a container image,
`.github/containers/core-linux/Dockerfile`, which the workflow "Core
(Linux) image" builds for both machines and publishes from `main` as
`ghcr.io/pluk-inc/markdown-preview-core-linux:<VERSION>`. To change a
package or the compiler: change the Dockerfile and raise `VERSION` in that
workflow, merge, and then change the image tag in `core-linux.yml` in a
second pull request, because the new image is there only after the merge.

`tests/frames/run.sh <output folder>` draws the first screen of each sample
and of `tests/frames/pictures.md` through the C API, and compares it with
the pictures in that folder (at most 0.1 % of the pixels can differ much).
It also writes each one as a PDF. It uses the fonts of `fonts.conf` only,
and the software renderer of Mesa, so the pictures are the same on each
machine. When a difference is intended, run it with `--update` on Linux,
look at the new pictures, and commit them.

The same pages drawn on a Mac with the same Noto fonts have the same
layout: only fallback fonts (Arabic, Hebrew, some symbols) differ.

Type-check the Linux files on a Mac with
`odin check markdown-core/src/text -no-entry-point -target:linux_arm64`.
Odin does not link for Linux on a Mac.

## Not tested

A computer with a real desktop, other fonts than Noto and DejaVu, bitmap
fonts, a real GPU other than that of an Apple M3 Pro, and a graphics driver without
`EGL_MESA_platform_surfaceless`: no frame is drawn there.
