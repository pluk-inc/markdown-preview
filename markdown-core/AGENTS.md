# Markdown core — agent guide

Read this before you change `markdown-core/` or the native renderer's host
code in `macos/md-preview/Features/NativeRenderer/`. It says where the work
stands, what was decided for all of the core, and the rules for all of its
code. The decisions, the rules, and the open work of one subject are in a
file of `guide/` (see Subjects): read the file of the subject that you
change, not all of them. `README.md` in this folder explains the
structure. `TIMELINE.md` is the project log: open it only for the history
of a decision.

**Keep it current.** When a session changes the state, a decision, or the
list of open work, it updates this file or the file of the subject in the
same commit and adds an entry to `TIMELINE.md`. Do not rewrite the history
there. A fact of one subject goes in its file, not here: each session
that works on the core reads this file in full.

A text of these files and of `BENCHMARKS.md` can name a decision or open
work of another file ("see Open work", "Decisions, ..."). Find it with
`grep -rn "<its words>" markdown-core/AGENTS.md markdown-core/guide`. Do
the same before you change a behavior: its decision can be in a file
that you did not read.

## Goal

Replace the web view as the reader's renderer with a renderer that draws in
the app process: text on screen with the window, less memory, and one core
that can later build for other platforms and the web. Every install
starts with the native renderer (the web view on a Mac with no Metal
device). The web view stays as a choice in Settings, for a reader who
finds something that does not work.

## State

| | |
| --- | --- |
| Where | `markdown-core/` (the core), `macos/md-preview/Features/NativeRenderer/` (the host view and the style), a switch in `ContentViewController.display` |
| How a reader gets it | Settings → Advanced → "Use the classic renderer" (on for the web view; `RendererSetting`, key `MarkdownPreview.renderer`, `web` or `native`). The first launch of a build with `RendererSetting.startNativeOnce` stores `native` in every install, also over a stored `web`, one time only; a choice after that stays. With no Metal device it stores nothing, and `web` is the fallback. The call must come before the first read of `RendererSetting.current`. It is a stored value and not a native fallback, because a fallback needs a Metal check on the main thread at each launch. |
| For one launch | `--args -MarkdownPreview.renderer native` |
| First pull request | #665 |

What works: headings, paragraphs, bold, italic, strikethrough, inline code,
links that open, lists with nesting, task lists with check boxes
that a click checks and saves, quotes, code blocks, tables, rules, emoji,
images from files of the folder of the document,
raw HTML in its first form (paragraphs and headings with `align`,
`<img>` with a size, `<a>`, `<br>`, the tags of styles: bold, italic,
struck text, code, a line under text, a color behind it, text below
and above the line, small text, and keys),
formulas of math (`$…$`, `$$…$$`, a fenced block of `math`),
diagrams of all the types of the diagram library (a `mermaid` code
block, drawn by the core from the Odin diagram library), with the
message of an error, zoom and move in the frame, and the pills of the
web reader on hover,
text of any script that CoreText can shape.
Scrolling with the system scroll bar, selection by drag, Select All, Copy
(as the web reader in Read mode, the Markdown source in Edit Mode).
Edit Mode in its first form: a caret at a click, typed text (also from an
input method), Return, paste, cut, save, the keys that move the caret,
with Shift to select, the delete keys of the system, and the marks of
bold text, code, and a link that show at the caret. Text that is
selected goes out with a delete, and typed text takes its place.
The reader style from the app: font, text size and zoom, line spacing,
bold text, margins, content width, text alignment, strict line
breaks, character and word spacing, theme colors, light and dark.

The colors of code: the display gives each glyph of a code block the
color of its role, from the runs that a color extension gives
(`extension.Colors`) and the 13 colors of code of the style. One color
extension is registered (`src/extensions.odin`: the package
`extensions/syntax`, 38 languages with their other names), and the host
gives the palette of the app in `mdcore_style.code`
(`NativeRendererStyle`). A bold or italic run has that face of the font
of code, and a line that a diff adds or takes out has a tint behind it.

A table of many rows shapes only the cells that it must, and is laid
out down to the view (`layout/tables.odin`; Decisions, "A table shapes
only the cells that it must").

The card of a code block has no header row, and the core draws no
name of its language. The host shows the language of code in a fence
in a pill at the top right of the card and changes it there
(Decisions, "The card of code has no header, and the host shows the
language").

What does not work yet is the list at the end of `README.md`.

## Decisions

These came from the maintainer. Do not undo one without asking.

- **The native renderer is the only renderer while its switch is on.** A
  feature it does not have is a visible gap. There is no automatic fall
  back to the web view for a document that needs one.
- **With the native renderer on, Edit Mode is the native view**
  (2026-11-25). The maintainer chose this over a hidden switch for
  tests: the web editor is for the web renderer only. So Edit Mode has
  fewer features for a reader with the native renderer until they are
  built (the list is at the end of `README.md`), which is the rule
  above: a feature it does not have is a visible gap.
- **The core is built from source in the Xcode build.** No prebuilt binary
  in the repository. Odin is a build requirement (`brew install odin`).
- **Names say what the thing is, not what it is written in.** The folder is
  `markdown-core`, the C prefix is `mdcore_`. The core is meant to build
  for other platforms later.
- **The window comes first, then the document.** The host draws the native
  view right after the window's first frame. Of a new document of 4 MB
  or more, the first part comes first (256 KB), and all of it right
  after, parsed on a thread of its own (2026-11-29, `StagedOpen`): the
  first page of a document of 50 MB is there as fast as the one of a
  short document.
- **The host warms the renderer while the app starts** (2026-11-28,
  `NativeRendererWarmUp`). The first view of a process pays for what
  the system makes one time: Metal and the shaders, each font in each
  size, the image of each glyph. A thread of its own makes a view that
  no window has, with the reader's style and a text of each kind of
  block, draws one frame, and throws it away; the system keeps what it
  made, and the core keeps its Metal device and pipeline for all of its
  views. Two views share nothing else, so there is no lock between the
  two; the start of the runtime and the shared Metal state are made one
  time when two threads ask at one time (`sync.Once`). The glyph images
  of the warm-up view go with it. Not done: one call of the core for
  the warm-up (the text beside the layout that it is for, no drawable,
  and a step of `bench.m` for it), and glyph images that all views of
  the process share.
  The two reference programs do the same kind of thing at their start
  (one finds its fonts, the other makes one slow font and its Metal
  pipelines, each on a thread of its own); neither makes glyphs ahead.
- **The core is a product, not a prototype.** It was rewritten from zero
  into packages for that reason. Keep the package borders and the two
  platform seams (see below) when you add to it.
- **The base carries an editor before the reader gets its missing
  features** (2026-11-24). The editor of the app is to move to this core
  later. So the structure that an editor needs (a change to one block
  that costs the work of one block, text that is laid out where the view
  is and not from the top, addresses that stay true through a change)
  comes first, and links, Find, footnotes, images, and code colors come
  after it. The reason: a base made for a reader only would be made
  again for the editor, and that second time costs speed. See "The base
  for an editor" in Open work.
- **The copy of md4c with its patch stays** (2026-11-25). The other
  ways were looked at and not taken: to find the starts of blocks and
  the definitions of links with a scan of our own (a second parser that
  must agree with md4c each time), and another parser. A pull request
  to md4c for the calls (five now) is a thing to do only when the maintainer
  asks for it.
- **Read mode and Edit Mode show the same page** (2026-11-25): the
  same layout, heights, and lines. No rule of the layout is of the
  editor only. What an editor needs to show (an empty line for the
  caret) is a thing of the document that the two modes show, or goes
  with the caret itself. Ask before a difference between the two.
- **One pull request for one line of work.** Do not stack branches for
  parts of the same change. Since 2026-11-23 the first pull request (#665)
  is the base, and each later line of work is a pull request stacked on
  the one before it.

## Subjects

Each file has the decisions, the rules for the code, and the open work of
its subject.

| File | Read it before work on |
| --- | --- |
| `guide/document-layout.md` | the document model, an edit of the source, the parts, the layout records, the reader's place, speed and memory |
| `guide/render-loop.md` | frames, threads, drawables, the glyph atlas, the Swift host view |
| `guide/editor.md` | Edit Mode: the caret, keys, marks at the caret, Return, delete, Undo |
| `guide/commands.md` | the formatting bar, Tab, Copy and Cut, the menu of the right button |
| `guide/source-view.md` | the view of the Markdown source |
| `guide/tables.md` | tables |
| `guide/code.md` | code blocks, syntax colors, inline code |
| `guide/diagrams-math.md` | extensions, diagrams, formulas |
| `guide/images-html.md` | pictures and raw HTML |
| `guide/alerts.md` | containers of a block and alerts |
| `guide/front-matter.md` | the panel of front matter |
| `guide/navigation.md` | the outline, links, Find, footnotes |
| `guide/page-look.md` | colors, list marks, alignment, line breaks, spacing |
| `guide/accessibility.md` | VoiceOver in Read mode and Edit Mode |
| `guide/quick-look.md` | the Quick Look extension |
| `guide/linux.md` | the core on Linux |
| `guide/paper.md` | print and export (PDF, PNG, HTML, EPUB) |

## Rules for the code

- Platform code goes only in files with the platform at the end of
  their name (`text/*_darwin.odin`, `text/*_linux.odin`), in `text`,
  `renderer`, and `svg`. No CoreText,
  CoreGraphics, or Metal type anywhere else, and none in the document
  model.
- Outside the text backend, every text offset is a UTF-8 byte offset.
- A package uses only the packages before it: `base`, `extension`,
  `document`, `text`, `svg` (which uses no package of the core, but on Linux `base` and `text`
  for its text),
  `formula` (which uses only `base`), `layout`, `source` (which uses
  only `base` and `text`), `renderer`. `mdcore.odin` is the C API and uses all of them;
  `extensions.odin` beside it is the only file that names an extension
  (`extensions/<name>`).
- The C API in `include/mdcore.h` is the contract with hosts. A change to
  `mdcore_style` must be made in the header and in `base.Style` together;
  the two have the same fields in the same order.
- `pkg/md4c` is a copy of upstream with one change, which is also there
  as a patch file: the parser says where in the source each block starts,
  where each definition of a link is, and what each use of one counts
  for in its limit (`pkg/md4c/README.md`). Do not add another change, but for something
  that only the parser knows and that the core cannot do without.
- A change to the parser or the layout comes with a unit test
  (`*_test.odin`), and `markdown-core/test.sh` must pass.
- The rules of the document model and the layout are in
  `guide/document-layout.md`; the rules of the render loop and the host
  view are in `guide/render-loop.md`.
- An entry point starts with `context = base.core_context()`, not with the
  default context of Odin: a check that fails then tells the host first
  (`base/failure.odin`). The app answers with `fatalError`, because Sentry
  reads a crash message only from Swift's library. The text of a check goes
  into crash reports, so it never holds text of the document.

## Writing Odin

Odin changes from release to release, and the build uses the Homebrew
compiler, a monthly `dev-` release. The installed compiler is the source of
truth: syntax from memory or from an online example can be from another
release.

- Read an API where the compiler keeps it, not from memory. `odin root`
  prints the folder that holds `base/`, `core/`, and `vendor/`, and
  `odin doc core:strings -short` lists a package. The Homebrew install has
  no `examples/` folder; the tour of the language is
  <https://odin-lang.org/docs/demo/>, which can be newer than the compiler.
- Write Odin, not C or Swift with Odin's syntax. Before you write a
  helper, a container, or a loop by hand, look for what the language and
  `core` already have, because code carried over from another language
  misses it. The ones that fit this core: `bit_set` for flags, an array
  indexed by an enum (`[Kind]string`), a `union` with a `switch v in`,
  `#partial switch`, `or_return` and `or_else` for results, arithmetic on
  fixed arrays (`[2]f32` adds and scales as a value), `#soa` arrays for
  records that are read one field at a time, an arena
  (`core:mem/virtual`) in place of many single frees, and the packages
  `core:slice`, `core:strings`, `core:unicode/utf8`, and
  `core:container/small_array`. The core has one `#soa` array (the
  glyphs of a line) and vectors of `core:simd` for the scans of the
  source; it has no `union` and no arena of `core:mem/virtual` yet.
  Measure before you move hot code to one. The records of the layout
  (`layout.Line`, `Box`) are not columns, and that was not measured:
  they are read whole, and only for the parts near the view, so a
  profile of a 10 MB document showed no loop over them (`TIMELINE.md`,
  2026-11-29).
- Try a syntax or an API you are not sure of in a small package in the
  temporary folder, never in `src/`. Run `odin check <folder>` on it for a
  question about types, `odin test <folder>` for a question about
  behavior, and delete it after.
- The fast check after an edit is the type check of one package, which
  links nothing: `odin check markdown-core/src/layout -no-entry-point`.
  This works for every package but two. It fails for `renderer` and for
  `src` itself, because `metal_darwin.odin` loads
  `quad.metallib`, a file that only `build.sh` makes, in a copy of the
  source. Those two are checked by the app build,
  and their Linux files by `odin check markdown-core/src -no-entry-point
  -target:linux_arm64`.
- Take a new compiler flag from `odin help build` (or `check`, `test`),
  and put it in `build.sh` or `test.sh`, which hold the flags of the
  project.
- Do not write a procedure type in a struct field that has the name of an
  imported package (`layout: proc(nodes: []layout.CNode)`). The Homebrew
  compiler `2026-12a` reads the field there, not the package, and stops
  with "Illegal declaration cycle". Give the type a name outside the
  struct, as `Flow_Variant_Layout` in
  `pkg/diagram/diagrams/flowchart/render.odin`.
- For a compiler or linker failure, read the first error first, and note
  `odin version` with it.

## How to check a change

```bash
markdown-core/test.sh                      # unit tests, no window
markdown-core/test.sh src/text             # the tests of some packages
xcodebuild -project macos/md-preview.xcodeproj -scheme md-preview -configuration Debug build
```

Then look at it in the app in the background (Cua Driver, see
`macos/AGENTS.md`), launched with `-MarkdownPreview.renderer native`.
`samples/full.md` covers most block kinds.

Things that cost time before:

- Menu items such as Select All and Zoom In are disabled while the test
  app is not the front app, so a click through Accessibility does nothing.
- A launch argument sets the zoom only as a number of a property list:
  `-MarkdownPreview.pageZoom '<real>1.2</real>'` (a plain `1.2` is a
  string, which the app does not read). The appearance and the colors
  of a theme take launch arguments too, with no change of the settings
  that other builds share: `-MarkdownPreview.appearance dark`,
  `-MarkdownPreview.themeColor.light.textColor '#3d3229'`.
- The appearance setting is shared between development builds. Set it back
  after a dark mode check.
- The first launch after a build can need more than five seconds to show a
  window.
- `macos/tests/test-mode-transitions.py` copies the zoom functions and the zoom
  callback out of `ContentViewController` into a stub class. A new member
  used there needs a stub in that script.
- `MarkdownWebView.swift` is shared with the Quick Look target: no
  app-only type in it.
- `macos/ci_scripts/` is for Xcode Cloud workflows with the Build action, not
  Archive: that runs the Sentry upload phase. `ci_post_clone.sh` installs
  Odin. Xcode Cloud takes the package versions from the `Package.resolved`
  of the project and never resolves them, so commit that file with each
  change of a package. The script also sets the language of the machine to
  English: the machine prefers every language, and with Dutch, Turkish,
  Catalan, or Romanian in that list a font keeps more words, which a test
  of `layout/tables_test.odin` counts (`guide/tables.md`). After a build that works, `ci_post_xcodebuild.sh`
  runs the checks that the workflow names in its `MDP_CHECKS` variable:
  `swift` (the Swift tests and the two Python tests) and `core`
  (`markdown-core/test.sh`), at the same time; the log has each one when it
  ends. Xcode Cloud cannot run a script with no build before it, and the
  build of the app is half of a run, so there are two workflows:
  - `macOS tests` builds the scheme `macos-tests`, which is only the small
    service `quick-look-web-pictures`, and runs `swift core`. It starts for
    a pull request that changes `macos/`, `markdown-core/`, `tests/`, or
    `samples/`
    (a newer push stops the older build).
  - `macOS app` builds the scheme `md-preview` with no checks. It starts for
    a push to `main`, so a compile fault of the app that no test compiles
    shows after the merge, not on the pull request (a decision of
    2026-12-29, for a shorter wait). A release pull request has no build
    of its own: the `main` below it has one.
  The folders are set in the workflows, not in the repository. Start one by
  hand in Xcode: Integrate > md-preview > Start Build.
- `.github/workflows/macos.yml` runs the same two builds on Blacksmith Macs,
  with the same scripts, beside Xcode Cloud until its times are proven.
  Its app build takes `libmdcore.a` from a cache when no source of the core
  changed. A pull request can read only its own caches and those of `main`,
  so the app build on `main` also fills the package cache of the tests.
- No job tests on a Mac of GitHub: a job often waited 7 to 20 minutes for one,
  or got none. Only the release of the macOS app runs there
  (`macos-release.yml`, on `xcode-27`). On Linux, "core
  test" runs the tests of the core that work there, and "core pictures"
  compares the frames of `samples/` with the pictures in `tests/frames/`.
  After a change of the look of the page, or of a sample, make them again
  (`guide/linux.md`). A pull request runs them on amd64 only; arm64 runs
  after the merge, on `main`.
- `test.sh` builds the tests of `extensions/syntax` with `-o:speed`: the
  grammars read whole files, and with no optimization that package set
  the time of the script (40 s against 18 s on a Mac). For each other
  package the optimized build takes longer than the time that it saves.
- The tests of paper and `tests/frames/run.sh` build the library with no
  optimization (`MDCORE_OPTIMIZATION=none`, which `build.sh` reads; the
  default is `speed`): the build is then 1.5 s, not 47 s, on a Mac, and
  they draw only a few pages. The build of the app is the one that
  compiles the optimized library. For a time of a frame from `run.sh`,
  set `MDCORE_OPTIMIZATION=speed`.
- `MDCORE_SEPARATE_MODULES=1` makes `build.sh` compile each package of Odin
  on its own, also with `-o:speed`: 5 s, not 114 s, on a Mac. The library is
  larger and loses the optimization between packages, so only the CI of a
  pull request sets it. A push to `main` and a release build without it:
  do not measure a speed with it, and do not ship it.

## Numbers

The main numbers are recorded in `BENCHMARKS.md`, with the two programs
that measure them (`bench/core.py`, `bench/app.py`). Before a pull request
that changes the core or the host view, measure the base and the change
in turns in one run (`core.py --base origin/main`, `app.py <base.app>
<change.app>`), and add a row: `app.py` for each such pull request, and
`core.py` when files of the core changed. Judge the change from that
run, and from the instructions before the times; the rows of other days
are for the direction only. A run of `core.py` for a change with no core
code measures the same program two times; leave it out and say so in the
section. A change to the layout, the text, or the glyphs is measured
with `--documents all`: the two main documents have no long table, no
long paragraph, and no text of another script. For a feature that no
document of `corpus.py` contains (tasks in number), measure a document
that is full of it too, or add one to `corpus.py`.

While a change is made, do not run all of it. Run the case that the
change is in, against the base, which takes a few seconds:

```bash
markdown-core/bench/core.py --base origin/main --case type --documents long
```

The cases are `open`, `scroll`, `end`, `change`, `type`, `select`, and
`layout` (`BENCHMARKS.md`, "How to measure", has the time of each kind
of run). The run of all cases is for the pull request; it is short by
default (four runs, ten launches), and `--careful` is for a record or a
time that is in doubt. Rules for each run:

- A difference of the instructions is a difference of the work. A
  difference of a time with the same instructions is most often the Mac,
  which is in use: measure the case again before you report it.
- Do not build and do not run tests or agents while a benchmark runs.
- `app.py` needs Release builds of the base and of the change, each a
  copy with a bundle identifier of its own.
- The benchmark gives the cost of a frame, not frames a second: the
  display limits those. A change to the render loop, its clock, the
  threads, or the scroll events needs the check on the real screen too
  (the capture of the window in `BENCHMARKS.md`).

## Open work

The open work of a subject is at the end of its file in `guide/`. What
is of no one subject (a large document, known limits, speed and memory)
is in `guide/document-layout.md`.
