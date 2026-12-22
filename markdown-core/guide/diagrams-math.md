# Extensions, diagrams, math — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has the contract of extensions, diagrams, and formulas.

## Decisions

These came from the maintainer. Do not undo one without asking.

- **Extensions: libraries, plug-ins, and a contract** (2026-12-01, the
  maintainer's structure for diagrams; later math and syntax colors).
  `pkg/` has libraries that know nothing of Markdown (md4c, the diagram
  library `pkg/diagram`). `extensions/<name>/` has the plug-ins: a
  package that imports only the contract, `base`, and its libraries
  (`extensions/mermaid` is the first). `src/extension` is the contract:
  the types that an extension fills (`Block`: its languages and a
  procedure that makes a `Figure`) and that the core gives it (`Look`:
  a `Measurer` that measures with the fonts of the page through the
  text package, the size of the body text, the names of the font
  families, the colors of the theme). The core packages know only the
  contract; one file of the main package (`src/extensions.odin`) names
  the extensions that are built in and gives them to `extension.use`
  when the runtime starts. A block extension claims a fenced code block
  by its language; its figure is a size in points of a page with no zoom
  (known at once: the layout asks for it while it lays the block out)
  and SVG markup, which the core draws with its own SVG package. So an
  extension has no platform code and draws nothing itself (the first
  plan had a draw procedure in the contract; with SVG as the form of a
  figure the core does that, at each pixel size, off the main thread).
  The contract is for block figures and for syntax colors: those
  through a list of their own of another kind of extension (`Colors`:
  runs of color roles, no figure; see "Syntax colors" below), never
  through `claims`, which says that a block is a figure. The parser asks `claims` one time for each fenced
  code block, and the block keeps the answer (`Shape.figure`); no code
  after the parse asks the extensions. Math is not an extension and
  stays in the core: a formula is an object of the text (one character
  in its line, its source as marks at the caret, in the caret, the
  selection, and the copy), which a picture of a whole block has none
  of, and its layout is a library of its own (`formula`, RaTeX). The
  comments of `src/extension/extension.odin` say the same.
- **A diagram shows as the web page shows it** (2026-12-01; the size
  rule, the message, and the zoom the same day). A
  `mermaid` block whose figure is made (`layout/figures.odin`) is a
  frame of the width of the text with a line of the text color at 12 %
  and no background, corners of 15 points, the space of a table above
  it, and in it the drawing in the middle at its own size, smaller when
  the frame is narrower than the drawing with its padding of 16 points,
  never larger; the frame is as high as the drawing with its padding,
  and no higher than 720 points and than 70 % of the view below the
  strip that the host covers (the web page: `min(70vh, 720px)`, and its
  `vh` is the view below the toolbar: 565.5 points for a window of 860
  with a toolbar of 52, measured). The layout knows that height
  (`Layout.view_height`, from `mdcore_resize` less `mdcore_set_top_inset`),
  and a view of another height lays out again only the figures whose
  frame it changes (`figures_refit`). All of it is that much larger with
  the zoom (`base.Style.zoom`): the figure is made at the sizes of a page
  with no zoom, as the web page makes it. **One difference on purpose**
  (the maintainer agreed): a drawing more than about 16 times wider than
  high gets the room that its width gives it; the web rule (an
  aspect-ratio box less 32 points of padding) leaves it a few points
  high, which no one can read. The colors are the ones of the web page
  (`MarkdownHTML.diagramColorVariables`): the extension writes them into
  the style of the root of the SVG as `--diagram-*` values, as the web
  page writes them, `color-mix(in srgb, text p%, code background)`, and
  the SVG package mixes them as WebKit does (see "Colors of the page"),
  and the link color as the accent. A figure that fails shows what the
  web page shows: an error (or no text) is a frame with the message
  above the code (`Made.Failed`, `place_message`), and a type that the
  library knows but has not ported is a code block (`Made.Code`; the web
  page draws it, so a message would say that the text is wrong). The
  core makes the message from the words that the host gives in the
  language of the reader (`mdcore_set_figure_messages`, the app's
  strings of the web page): no extension and no package of the core has
  words of its own. The message is a text of the layout with no source
  (`Para.src` nil, as the number of a list item), so no caret and no
  selection is in it; the code under it is code of the block. The
  host shows the web reader's own pills (`BlockGlassHUD`) on hover; the zoom of each figure is the core's (`Zoom`, by the number
  of its block, moved through a change of the document), and a figure
  with a zoom is a picture of all of its frame, drawn again from the SVG
  for each zoom and move (`Picture.view`), so it is sharp and clipped to
  the round frame by the shader that draws pictures. In Edit Mode the
  block is code while the caret is in its lines
  (`Shape.as_code`, by the pair that the parser notes for the block, as
  for raw HTML): the rule that the maintainer chose for a block of HTML
  ("A block of HTML shows as its source at the caret"), which a diagram
  follows; it is no other rule of Edit Mode, since the caret makes it.
  A drag that moves the drawing is of Read mode only (in Edit Mode a
  click puts the caret); the pills and the wheel zoom in both modes.
  The SVG package draws the text of a drawing with no smoothing of the
  font (`svg.draw`), as the page text and the web page draw text: each
  SVG that the core draws has that, an SVG image of the host
  (`mdcore_svg_draw`) too.
- **The layout of a formula of math is a library, not code of the
  core** (2026-12-01). The maintainer wanted formulas with no web view
  ("im trying to avoid webview") and has readers who are students
  with many formulas, so coverage counts from the first day. A port of
  the layout of KaTeX to Odin is not the size of the SVG player: KaTeX
  is about 18,000 lines with no data, and a formula has no second path
  as a picture has (the system draws an SVG that the core refuses).
  The library is RaTeX (the layout of KaTeX in Rust) at one commit,
  behind a wrapper of this repository (`pkg/ratex/src/lib.rs`) and one
  package (`formula`); the built library is in the repository, so a
  build needs no Rust. If Rust is a burden later, the inside of
  `formula.layout` can be other code: the rest of the core sees only
  `formula.Formula`. What the web renderer shows not is no gap ("if it
  doesnt hanlde on web version we can sfealy ignore it"): the gaps are
  in `pkg/ratex/README.md`.
- **A formula is an object of the text, and its source at the caret**
  (2026-12-01). As an image, it is one character (`document.OBJECT`)
  with a `Target` (`math`, its LaTeX in `address`, its source in
  `alt`, which a reader copies). Not as an image: its two marks are a
  `Pair` with `whole`, so a caret at it shows the "$" as marks and the
  LaTeX in the style of code, which is what the web editor does and
  what a writer of formulas needs. A fenced block of `math` is a
  paragraph with that object, and the code block that it is while the
  caret is in it (`Block.formula`: two shapes, parsed again as a block
  of HTML is). One "$" with a blank on its inner side is no mark
  (`pkg/md4c/math-flanks.patch`), as in the web renderer.

## Open work

Diagrams (2026-12-01), left in the first form:

- All the types of the upstream are ported (2026-12-02;
  `pkg/diagram/registry.odin`). A block of a type that the library knows
  but has not ported (none now: a type that a later upstream adds) is a
  code block, where the web page draws it. A message ("not supported
  yet") would say that the text is wrong, so there is none. A drawing
  whose markup the SVG package does not read is a code block too, for
  the same reason.
- The pills of a diagram are the web reader's view of macOS 26
  (`BlockGlassHUD`). On macOS 15 the web page has pills of HTML, and
  the native page has the same view with a material of the system for
  the glass (2026-12-07). The keyboard does not reach them (the web
  page: they show with the focus on the figure).
- Hover, click, drag, the wheel, and a pinch on a diagram were not tried
  on the hidden display (it sends no pointer to the app): the zoom and
  the pills were checked through a launch argument of Debug builds
  (`-MarkdownPreview.debugFigureControls "block,act,..."`) and the tests
  of the core. The maintainer tries them by hand.
- A drag or a step of zoom draws the pixels of the frame again on the
  queue of figures (2 to 5 ms, more for a large frame). Until then the
  frame shows the pixels that there are, moved and scaled by the shader
  to the view of now (`zoom_pixels`, `Shown_Picture.view`): the pixels
  of a view before (a late draw is kept, with the view it was drawn
  for, and the newest view is drawn next), or before the first ones the
  pixels of the figure itself. The quad is the frame, which cuts them.
- The zoom of a figure goes when its block changes, and with a caret in
  the block in Edit Mode (its code shows), as a figure of the web page
  that is drawn again.
- The message of an error is a text of the layout (`Para.src` nil): a
  selection does not take it, and the line of a bullet beside a figure
  with a message stands at its code.
- The web page wraps the lines of a message with `text-wrap: pretty`
  (all of its body text has it); the native page breaks lines where the
  next word does not fit, so a long message can break one word earlier
  or later there.
- Mixed colors of a theme with color: the SVG package gives the colors
  that WebKit gives in an off-screen view (rounded to 8 bits), and the
  same as the web window on the gray themes; with a colored theme
  (text `#3d3229` on `#f3ead9`) the web window showed 237 229 211 where
  WebKit off screen and the native page give 238 228 212, one level in
  each channel. Not found why; the web window may draw that layer with
  more than 8 bits.
- With a zoom that puts the frame between pixels (120 %), its line of
  half a point covers two rows of pixels, where the web page puts it on
  one.
- Find finds text in the code of a diagram, which shows no highlight on
  the drawing (the view goes to the frame, `layout.figure_y`), and
  finds nothing of the text that the drawing shows.
- A figure is kept by its language and its text. After a change of the
  document, the figures that no block has go with their pixels
  (`figures_sweep`), but only when a figure was made since the last
  change: the figure of a block that an edit took out, with no new
  figure after it, stays until the next one is made. A new style makes
  each again when its fonts or colors are others (`figure_look_same`);
  a new zoom alone does not. The picture of a zoom of the reader
  (`Zoom`) goes with that sweep when no figure has the zoom now; it is
  found by its key (`zoom_key`), so a zoom outlives the pictures being
  forgotten (`pictures_clear`).
- The pixels are made on one queue of the host for all views, all that
  wait in one call; a large diagram is 2 to 5 ms. A view that goes
  stops the draw after the figure that it draws (`mdcore_stop_figures`).
  A drawing has 8 M pixels at most (`FIGURE_PIXELS_MOST`): a larger one
  on a large display with a zoom is less sharp.
  `bench.m` makes none (the benchmark has no host thread for it): the
  numbers of `BENCHMARKS.md` are of the layout with figures, and the
  draw was measured by itself.
- The height of a figure block that is not laid out is the estimate of
  its code; the scroll bar moves by the difference when the view comes
  to it.
- The change of Edit Mode was checked with tests of the document and
  the layout and with the caret walk, not in the app with the keys (the
  hidden display gives the app no key focus, and a window with no keys
  shows the figure).
- A copy of all of a figure is its fenced code, and a copy of an image
  is its alternative text, as the web page gives it: the two are not
  the same rule. A copy that gives the Markdown of each selection (an
  image as `![...](...)`, bold text with its marks), at least in Edit
  Mode as the web editor does, is the maintainer's to decide.
- A move up or down out of a block that shows its source at the caret
  moves the lines below that block when it gets its other height: the
  line that the caret goes to can be higher on the screen than the line
  it left (the reader's place, the first line of the view, stays where
  it is). The other way, the line of the caret staying where it is on
  the screen and the lines above it moving, is a change of where the
  page is kept, for the maintainer to decide.
- The text of a paragraph stands about 4 points higher in its line than
  in the web page (measured above and below a figure, and above a code
  block): the gaps around a figure are the same numbers as the web
  page's, from a line that is placed another way. Not of diagrams.
