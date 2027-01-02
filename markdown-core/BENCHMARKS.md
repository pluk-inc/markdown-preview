# Benchmarks of the native renderer

The main numbers of the native renderer, recorded over time, so that each
new feature shows what it costs. Add a row when a pull request changes
`markdown-core/` or the host view: `app.py` each time, `core.py` when
files of the core changed. Do not edit old rows.

## How to measure

Two programs, and the documents that they read.

```bash
markdown-core/bench/core.py --base origin/main      # the core alone, no window, against the core of a commit
markdown-core/bench/app.py <base.app> <change.app>  # the app, from its launch to the first frame; add --renderer web
markdown-core/bench/launch_parts.py <base.app> <change.app>  # the parts of a launch, between two signposts of the app
markdown-core/bench/corpus.py                       # makes the documents and lists them
```

**On Linux**, `linux.py` measures the Qt app and the core in it:

```bash
markdown-core/bench/linux.py                                   # this checkout, about a minute and a half
markdown-core/bench/linux.py --base ../other --cpus 6-10       # against the app of another checkout, in turns
markdown-core/bench/linux.py --base ../other --case type       # one case; --case launch is the launch alone
```

`--case use` runs only by name, about 25 seconds for each document and build: the
share of one CPU while nothing happens, during a scroll, and during typing, and
the memory after each of them and after tabs were opened and closed.

It builds `linux.cpp` with the sources of the app and runs the real `main`
in a headless `sway`, so no window comes on the desktop and frames still go
through the GPU. With no `sway` it runs offscreen, where frames go through
memory. A step has three numbers: the CPU time of all threads, the longest
time that the thread of the window was busy with one event, and the time until
the frame is given to the compositor. There are no instructions, so judge a
time from runs in turns, and give `--cpus` on a computer with slow and fast
CPUs. Pictures of the web do not load. The `core` case is the core alone, in
CPU time of its thread.

**Judge a change from two builds in one sitting.** Each program takes
the base and the change, runs them in turns (base, change, change, base,
and so on), and prints the median of each number with how far the runs
are from it (`±`). It marks a difference with `**` only when the runs of
the two builds are apart (an exact rank test, chance below 0.05) and the medians
differ by 5 % or more for a time, 1 % or more for instructions and
memory. The limit for a time is that high because the place that the
linker gives a hot function moves a time by 3 to 5 % with no change of
the work. With one build and no base, a program prints that build's
numbers, for a row of the table.

**Read the instructions before the time.** Beside each time is the number
of instructions that the process ran for it. A time on a busy Mac was up
to 55 % apart between two builds of the same work in one sitting; the
instructions were below 1 % apart. A change of the instructions is a
change of the work. A change of the time alone is most often the Mac.
For the core, the instructions are of the measured step. For the app
there is one number, of all that the process did until six seconds after
the frame: it shows that the launch does more or less work, not if the
work before the frame changed.

**How long it takes.** The defaults are the short routine: four runs of
each build for the core (the fewest that can show a difference) and ten
launches of each app. Judge such a run from the instructions.

| When | What | Time |
| --- | --- | --- |
| While a change is made | one case against the base: `core.py --base origin/main --case type --documents long` | 4 to 6 seconds |
| Before a pull request, when the core changed | `core.py --base origin/main` | about 2.5 minutes |
| Before a pull request | `app.py <base.app> <change.app>` | about 6 minutes |
| A change to the layout, the text, or the glyphs | `core.py --base origin/main --documents all` | about 10 minutes |
| For a record, or when a time is in doubt | the same with `--careful`: ten runs, twenty launches | three times as long |

The scroll passes are 10 of the 15 seconds of one run on the long
document, and the other cases are below half a second each (`layout`: 4
seconds), so name the case that the change is in while you work on it. A
case that runs alone starts with no glyphs and fonts from the cases
before it, so compare its numbers with a run of the same case, not with
a row of the table. The core of a base commit is built one time and
kept.

**One benchmark at a time.** A program stops when the other one runs, and
says so when the Mac is busy. Do not build and do not run tests during a
run.

- **`core.py`** builds the core and `bench/bench.m` and runs the core
  through its C API in a new process each time. With
  `--base` it also builds the core of that commit, or of the checkout in
  that folder, with the same `bench.m`; more than one `--base` shows all
  of them beside each other, which is the way to see a direction over
  commits. `bench.m` is a list of cases, and each case makes what it
  needs (a view with the document, the view at the end) before it
  measures:
  - `open`: the start of the system (a first view with one word: Metal,
    the shaders, the first font), the parse, and the layout of the first
    view with its frame, one time with the fonts and glyphs of the
    document new and then in later views of the process.
  - `scroll`: two scroll passes of 24,000 points (the first lays out what
    it comes to and makes the glyph bitmaps, the second has them) and a
    jump back to the top between them. For the frames of a pass: the
    mean, the median, the value that 99 of 100 are below, the longest,
    and how many need more CPU time than the 8.3 ms of a 120 Hz display.
  - `end`: a jump to the end, and a new width there.
  - `change`: the same text again with one paragraph more in its middle.
  - `type`: ten characters typed into that paragraph, ten at the end of
    the text, ten at a caret that a click put in the view, and ten steps
    of that caret.
  - `select`: Select All and a copy of all of the text.
  - `find`: a search for a common word in all of the text, a step to
    the next match, and a typed character with the matches on the page.
  - `layout`: frames through all of the document, so all of it is laid
    out, and the heap.

  `--case scroll` runs one case, also for a profile: each measured step
  is a signpost interval (subsystem `sh.pluk.md-preview.bench`, Points of
  Interest). Before the runs, when no case is named, `core.py` walks the
  caret through two documents with each key that moves it, and stops with
  a message when a move is wrong (`mdcore-bench <file> --caret-walk`). A frame is CPU time
  of the drawing thread, because a draw waits for the display.
- **`app.py`** starts Release builds of the app with a document, in the
  background, and measures from the `open`
  command to two signposts of the first document frame: the frame is
  drawn (`nativeDraw`, `webDraw`), and the frame is committed to the
  window server (`nativePaint`, `webPaint`), which is when it can come on
  screen. It also gives the time from the start of the process to the
  drawn frame, which has no time of the `open` command in it. Six seconds after the frame it
  reads the app process from the kernel: CPU time, instructions, memory,
  and the highest memory until then. Six seconds, because the memory of
  the GPU driver for a frame goes away five seconds after it. Use copies
  of the app with a bundle identifier of their own, so the run does not
  use the settings of the installed app.

  A build from before 2026-11-27 has only `nativePaint`, at the draw:
  `app.py` sees that in the first launch of a build, which is not
  counted, and reads the signpost as the drawn frame, so compare such a
  build by that row. The files of the app are in the cache of the system after the
  first launch, which is not counted: this is not the launch after a
  restart of the Mac. The windows open behind the front app, so it is
  not the launch of an app that comes to the front either.
- **`corpus.py`** makes each document but the first one time, with a
  fixed seed, in `markdown-core/build/bench/corpus`, so each run and each
  build reads the same bytes (`long` is made again when `short.md`
  changed). `--documents` of the two programs takes a list of them,
  or `all`; the default is the first two.

  | Document | Size | What it is |
  | --- | --- | --- |
  | `short` | 9 KB | `bench/short.md`: most block kinds |
  | `long` | 1.1 MB | `short` 128 times. After its first copy each word and glyph is one that the caches have, so it shows the cost of size, not of new text |
  | `prose` | 1 MB | each block kind in an order and with words that do not repeat |
  | `cjk` | 290 KB | Chinese and Japanese text from 3,000 characters: new glyphs on each screen |
  | `cjk-bold` | 290 KB | the text of `cjk` with bold text in each sentence that has punctuation at its marks and no blank after it. Only by name |
  | `table` | 190 KB | one table of 2,000 rows |
  | `paragraph` | 60 KB | one paragraph with no empty line |
  | `real` | 270 KB | three documents of this repository as they were at one commit |
  | `front` | 9 KB | `short` below front matter of 16 entries in 24 lines: plain values, a value of two lines, a value that is empty, and two sequences |
  | `notes` | 500 KB | text with a footnote in most paragraphs (about 700), some inline, and the definitions at the end |
  | `pictures` | 55 KB | text with 180 images of 60 files beside it (`corpus/pictures`): large ones alone in a paragraph, badges in a row in a line |
  | `prose5`, `prose10` | 4.9 MB, 9.8 MB | `prose` at 5 and 10 times its size: what grows with the size of a document. Only by name: `all` does not include them (a run of all cases takes 30 and 60 seconds for each build) |

The main table below is for the direction over months only: its rows are
from different days and loads of the Mac, and two rows that are less than
about 60 ms of launch time apart say nothing (the same build gave 613 and
651 ms in one sitting). To see what a past change did, build its commit
and the one before it and measure the two now.

With the web renderer most of the work is in WebKit's helper processes,
which `app.py` does not count. Compare its first frame with the native
one; do not compare its CPU and memory.

## Main numbers

Short / long document. M3 Pro, 36 GB, macOS 27.0.

| Date | Commit | App: launch to first frame (ms) | App: memory (MB) | App: CPU to 3 s after (ms) | Core: first frame (ms) | Core: layout of the rest (ms) | Core: scroll frame, new glyphs / ready (CPU ms, long) | Core: heap at the end (MB) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-11-23 | a29a58e9 | 684 / 960 | 64 / 235 | 510 / 1460 | 69 / 46 | 3.3 / 299 | 0.36 / 0.33 | 10.8 / 133 |
| 2026-11-23 | shaped text only near the view | 647 / 918 | 65 / 111 | 505 / 1245 | 59 / 65 | 3.0 / 311 | 0.34 / 0.32 | 10.6 / 28.1 |
| 2026-11-23 | outline and inspector numbers off the main thread | 648 / 653 | 69 / 103 | 600 / 1090 | – | – | – | – |
| 2026-11-23 | frames from a CVDisplayLink, at the rate of the display | 704 / 717 | 66 / 111 | 575 / 1235 | – | – | – | – |
| 2026-11-23 | cleanup of the core; no growth slack kept in the document model | – | – | – | 60 / 70 | 2.9 / 301 | – | 6.6 / 20.2 |
| 2026-11-23 | task check boxes (system buttons on the page); a resize frame in step with the window | 562 / 543 | 58 / 99 | 460 / 1080 | – | – | – | – |
| 2026-11-24 | the view goes under the toolbar on macOS 26, so the page shows through it | 674 / 592 | 57 / 101 | 510 / 1080 | – | – | – | – |
| 2026-11-24 | a task changes in place; the page beside a scroll bar that takes room; Go menu scroll actions | 653 / 667 | 61 / 104 | 470 / 1120 | – | – | 0.33 / 0.33 | 6.7 / 20.7 |
| 2026-11-24 | the text cursor only over text; the core gives the shape of the pointer | 583 / 607 | 55 / 96 | 480 / 1020 | – | – | – | 6.6 / 20.7 |
| 2026-11-24 | the system backing of the covered top edge covers the find bar too | 621 / 633 | 54 / 96 | 510 / 1090 | – | – | – | – |
| 2026-11-24 | the reader keeps their place when the text is laid out again | 683 / 665 | 56 / 99 | 620 / 1260 | – | – | 0.44 / 0.35 | 6.6 / 20.7 |
| 2026-11-24 | blocks and layout records in parts of the document | 623 / 611 | 54 / 96 | 500 / 1040 | 64 / 75 | 2.9 / 301 | 0.42 / 0.40 | 6.7 / 20.0 |
| 2026-11-24 | the layout is made where the view is; estimated heights for the rest | 617 / 634 | 53 / 92 | 490 / 740 | 69 / 45 | none (see the section) | 0.52 / 0.44 | 6.9 / 20.4 (15.5 before Select All) |
| 2026-11-24 | a selection is two addresses in the document; a copy reads the document | 586 / 570 | 58 / 97 | 560 / 820 | 69 / 68 | none | 0.46 / 0.39 | 7.0 / 21.5 (15.4 before all of it was laid out) |
| 2026-11-24 | the core keeps the reader's place across a new layout | 553 / 537 | 53 / 87 | 490 / 710 | 63 / 66 | none | 0.48 / 0.40 | 7.0 / 21.4 (15.3 before all of it was laid out) |
| 2026-11-24 | a changed text changes the document in place | 566 / 577 | 57 / 92 | 540 / 800 | 61 / 67 | none | 0.43 / 0.39 | 7.0 / 22.9 with the changed text of the benchmark (15.4 before all of it was laid out) |
| 2026-11-24 | the document keeps its source; each block knows its lines of it | 558 / 576 | 61 / 107 | 470 / 700 | 59 / 69 | none | 0.45 / 0.39 | 7.0 / 25.3 (16.2 at the first frame) |
| 2026-11-24 | a change of the source as a range and a text | 574 / 582 | 62 / 108 | 465 / 705 | 59 / 71 | none | 0.43 / 0.37 | 7.0 / 25.4 (16.2 at the first frame) |
| 2026-11-24 | an edit parses only the blocks around it | 577 / 599 | 62 / 107 | 460 / 700 | 60 / 74 | none | 0.47 / 0.42 | 7.0 / 25.3 (16.1 at the first frame) |
| 2026-11-24 | a key lays out its block again, not its part | 558 / 560 | 62 / 108 (see the section) | 450 / 695 | 60 / 70 | none | 0.50 / 0.42 | 7.2 / 25.5 (16.1 at the first frame) |
| 2026-11-25 | a caret, and text that is typed at it | 596 / 587 | 53 / 98 | 505 / 730 | 66 / 72 | none | 0.51 / 0.43 | 7.1 / 26.7 (16.2 at the first frame) |
| 2026-11-25 | Edit Mode in the native view | 569 / 579 | 53 / 99 | 475 / 720 | 61 / 71 | none | 0.52 / 0.44 | 7.2 / 26.7 (16.2 at the first frame) |
| 2026-11-25 | the keys that move the caret | 650 / 628 | 59 / 105 | 545 / 875 | 56 / 81 | none | none / 0.42 | 7.1 / 26.6 (16.2 at the first frame) |
| 2026-11-25 | Return, and the empty line that it makes | 616 / 565 | 61 / 107 | 490 / 775 | 48 / 61 | none | none / 0.34 | 7.2 / 26.6 (16.1 at the first frame) |
| 2026-11-25 | the bullet of a list item as a circle | 598 / 596 | 51 / 96 | 490 / 740 | 62 / 78 | none | 0.49 / 0.41 | 7.0 / 26.2 (16.1 at the first frame) |
| 2026-11-25 | a caret after a space at the end of a text | 635 / 619 | 56 / 103 | 545 / 840 | 66 / 81 | none | none | 7.1 / 26.2 (16.1 at the first frame) |
| 2026-11-25 | a selection that goes, and the delete keys | 620 / 613 | 52 / 100 | 495 / 745 | 69 / 82 | none | none | 7.0 / 26.2 (16.1 at the first frame) |
| 2026-11-25 | the marks at the caret | 580 / 591 | 53 / 99 | 485 / 725 | 63 / 80 | none | none | 7.0 / 26.2 (16.1 at the first frame) |
| 2026-11-25 | the mark of a heading at the caret | 557 / 603 | 53 / 100 | 470 / 735 | 59 / 76 | none | none | 7.0 / 26.1 (16.1 at the first frame) |
| 2026-11-25 | the mark of a list item and of a quote at the caret | 601 / 609 | 62 / 108 (the base too) | 480 / 715 | 61 / 75 | none | none | 7.0 / 26.3 (16.1 at the first frame) |
| 2026-11-25 | the frame for a key does not wait for the refresh | 611 / 586 | 65 / 110 (the base too) | 490 / 800 | none | none | none (the core is the same) | none |
| 2026-11-25 | Undo and Redo | 608 / 601 | 65 / 111 (the base too) | 485 / 785 | 62 / 76 | not recorded | not recorded | 7.0 / 26.4 (the base too) |
| 2026-11-26 | Control-T keeps each space | 598 / 588 | 52 / 100 (the base too) | 490 / 725 | 67 / 85 | not recorded | not recorded | 7.1 / 26.4 (the base too) |
| 2026-11-26 | list marks as in other Markdown editors | 576 / 555 | 60 / 107 (the base too) | 485 / 770 | 59 / 72 | not recorded | not recorded | 7.0 / 26.3 (the base too) |
| 2026-11-26 | the outline of native Edit Mode from the core | 574 / 559 | 64 / 110 (the base too) | 475 / 755 | 58 / 74 | not recorded | not recorded | 7.0 / 26.3 (the base too) |
| 2026-11-26 | the caret at its place after Up from a list mark | 568 / 591 | 60 / 108 (the base too) | 490 / 800 | 60 / 74 | not recorded | not recorded | 7.1 / 26.4 (the base too) |
| 2026-11-26 | a caret when Edit Mode starts | 566 / 579 | 61 / 95 (the base too) | 460 / 605 | 56 / 73 | not recorded | not recorded | 7.0 / 26.3 (the base 26.4) |
| 2026-11-26 | the caret as high as the text of its line | 572 / 592 | 61 / 95 (the base too) | 465 / 615 | 60 / 74 | not recorded | not recorded | 7.0 / 26.4 (the base too) |
| 2026-11-26 | a code block that is typed | 538 / 548 | 61 / 94 (the base 61 / 93) | 420 / 550 | 62 / 75 | not recorded | not recorded | 7.0 / 26.3 (the base too) |
| 2026-11-27 | the first outline of a document from the core, not from a second parse | 584 / 596 (see the section) | 55 / 79 (the base 55 / 89) | 498 / 583 (the base 510 / 700) | – | – | – | – |
| 2026-11-27 | the corners of the card of a code block, as the web renderer has them | 579 / 591 | 52 / 86 (the base too) | 495 / 640 (the base 475 / 620) | 63 / 75 | not recorded | 0.49 / 0.40 | 7.0 / 26.3 (the base 26.4) |
| 2026-11-27 | the method of the benchmark: two builds in turns, instructions, cases, more documents (see the section; the columns have other meanings from here) | 584 / 587 to the drawn frame, 593 / 596 to the committed one | 50 / 85, six seconds after the frame (the base too); highest 143 / 178 | 471 / 583, six seconds after the frame | 11.5 / 10.9 with the system started; the parse 0.16 / 11.6 apart | none | 0.42 / 0.35, 99 of 100 frames below 9.5 / 4.0 | 6.95 / 23.4 in a view that only this case used |
| 2026-11-27 | the panel of front matter at the top of the native page (see the section) | 516 / 532 to the drawn frame, 524 / 553 to the committed one (the base 520 / 524 and 528 / 544) | 50 / 72 (the base too); highest 143 / 165 | 412 / 451 (the base 415 / 450) | 10.7 / 10.1 (the base 10.9 / 9.9) | none | 0.49 / 0.43 (the base 0.51 / 0.43) | 6.78 / 20.7 (the base too) |
| 2026-11-29 | footnotes in the native page, read by the parser (see the section) | 639 / 633 to the drawn frame, 646 / 654 to the committed one (the base 659 / 669 and 666 / 691; the Mac had load) | 61 / 83 (the base too); highest 156 / 178 (the base too) | 460 / 484 (the base 457 / 488) | 11.0 / 11.5 (the base 10.9 / 10.4, with a spread of 7 to 25 %); the parse 0.14 / 12.6 apart (the base 0.14 / 11.3) | none | 0.32 / 0.41 ready (the base 0.34 / 0.38) | 6.77 / 20.8 (the base 6.83 / 20.8) |
| 2026-11-28 | the warm-up of the renderer on a thread of its own at the start of the app (see the section) | 545 / 537 to the drawn frame (the base 568 / 535; not marked) | 63 / 85 (the base 60 / 82) | 478 / 487 (the base 453 / 460) | 11.1 / 10.9 (the base 12.2 / 10.9; the same instructions); the parse 0.14 / 12.1 apart (the base 0.16 / 12.2) | 9.56 / 1349 CPU, all laid out (the base 9.36 / 1415; the same instructions) | 0.35 / 0.34 (the base 0.40 / 0.34) | 6.92 / 20.9 (the base 6.83 / 20.9) |
| 2026-11-29 | Find in the native page (see the section) | 609 / 614 to the drawn frame, 616 / 637 to the committed one (the base 609 / 634 and 619 / 657; the Mac had load) | 63 / 86 (the base 63 / 86); highest 157 / 180 (the base 157 / 179) | 491 / 496 (the base 468 / 502; not marked) | 10.4 / 10.2 (the base 10.6 / 10.3); the parse 0.13 / 11.3 apart (the base 0.14 / 11.2) | none | 0.40 / 0.35 (the base 0.45 / 0.36) | 6.81 / 20.8 (the base 6.85 / 20.7) |
| 2026-11-29 | links that open, the outline with the page, the address of a link under the pointer, a link in a new tab (see the section) | 599 / 618 to the drawn frame, 623 / 711 to the committed one (the base 603 / 628 and 627 / 714; the Mac had load) | 66 / 91 (the base 85 / 91, with a spread of 50 %); highest 160 / 185 (the base 162 / 185) | 473 / 562 (the base 472 / 564) | 9.88 / 10.4 (the base 10.5 / 10.1); the parse 0.14 / 11.2 apart (the base 0.14 / 11.0) | none | 0.43 / 0.37 (the base 0.43 / 0.36) | 6.80 / 20.8 (the base 6.81 / 20.7) |
| 2026-11-29 | a large document: the parse, a typed character, the glyphs of a frame (see the section) | 612 / 624 to the drawn frame, 621 / 647 to the committed one (the base 598 / 591 and 607 / 614; the Mac had load) | 60 / 79 (the base 63 / 85); highest 156 / 174 (the base 158 / 181) | 441 / 461 (the base 457 / 474) | 11.4 / 10.3 (the base 10.4 / 11.4); the parse 0.12 / 6.7 apart (the base 0.15 / 12.1) | none | 0.50 / 0.43, glyphs ready 0.29 / 0.34 (the base 0.49 / 0.42 and 0.30 / 0.38) | 6.71 / 19.9 (the base 6.85 / 20.8) |
| 2026-11-29 | a large new document opens in two steps: its first part, then all of it on a thread of its own (see the section) | 616 / – to the drawn frame, 640 / – to the committed one (the base 596 and 620; not marked); 10 MB: 640 and 676 (the base 697 and 877); 50 MB: 676 and 712 (the base 1122 and 3755) | 63 / – (the base too); 10 MB 181 (162); 50 MB 407 (398) | 517 / – (the base 486); 50 MB 1680 (3929) | – (no core code) | – | – | – |
| 2026-11-30 | no web view in a native window; the pictures of menu items after the first frame (see the section) | 556 / 536 to the drawn frame, 563 / 554 to the committed one (the base 573 / 556 and 581 / 575; not marked) | 72 / 91 (the base 76 / 95); highest 167 / 186 (the base 172 / 190) | 518 / 527 (the base 507 / 517; not marked) | none (the core is the same) | none | none | none |
| 2026-11-30 | the Metal layer in the scroll view's document view, so the system's edge under the toolbar and the tab bar covers the page (see the section) | 588 / 622 to the drawn frame, 598 / 644 to the committed one (the base 558 / 600 and 566 / 622; not marked, the Mac had load) | 57 / 95 (the base 65 / 95); highest 150 / 190 (the base too) | 448 / 489 (the base 457 / 494) | – (no core code) | – | – | – |

| 2026-12-01 | diagrams of the flowchart type as figures, drawn by the core (see the section) | – (no app run) | – | – | 10.3 / 10.6 (the base 10.4 / 10.3; the same instructions) | none | 0.36 / 0.32 new glyphs (the base 0.22 / 0.33; the same instructions, the Mac had load) | 6.98 / 20.2 (the base 6.89 / 20.0), before the working memory of a draw of figures was made at its first use; then 5.35 at the first frame of `short` (the base 5.34) |
| 2026-12-03 | the colors of code in the native page, and the header of a code card (see the section) | 477 / 479 to the drawn frame, 485 / 500 to the committed one (the base 470 / 480 and 479 / 501; not marked) | 63 / 83 (the base 64 / 83); highest 158 / 176 (the base too) | 425 / 464 (the base 425 / 463) | 10.7 / 11.0 (the base 10.7 / 10.9; the same instructions); the parse 0.10 / 7.08 (the base 0.11 / 7.06) | none | 0.069 / 0.052 (the base 0.070 / 0.051; both lower than the rows before, see the section) | 7.58 / 20.8 (the base 7.55 / 20.2) |
| 2026-12-03 | a measured paragraph shaped one time, a pattern of a grammar tried only where it can match, a grammar built in less time (see the section) | 497 / 497 to the drawn frame, 506 / 519 to the committed one (the base 483 / 489 and 492 / 511; not marked, the Mac had load) | 72 / 86 (the base 66 / 86; `short` marked with a spread of 24 %, see the section); highest 167 / 181 (the base 166 / 181) | 445 / 490 (the base 446 / 493) | 11.2 / 11.2 (the base 11.2 / 11.5; the same instructions); the parse 0.11 / 7.19 (the base 0.12 / 7.31) | 4.15 / 370 (the base 3.42 / 380; instructions -1.2 % / -0.9 %) | 0.076 / 0.061 (the base 0.087 / 0.068; instructions -1.0 % / -2.4 %) | 7.52 / 20.8 (the base 7.54 / 20.8) |
| 2026-12-04 | a code card with no header row; the language of a block in the pill of the host (see the section) | 522 / 520 to the drawn frame, 531 / 541 to the committed one (the base 515 / 523 and 524 / 544; not marked, the Mac had load) | 53 / 72 (the base 53 / 73); highest 145 / 165 (the base 146 / 165) | 476 / 499 (the base 472 / 485; not marked) | 11.0 / 11.7 (the base 11.6 / 11.2; instructions -0.5 % / -0.4 %); the parse 0.11 / 7.45 (the base 0.12 / 7.15; the same instructions) | 3.24 / 388 (the base 3.93 / 393; instructions -1.9 % / -0.2 %) | 0.095 / 0.067 (the base 0.104 / 0.067; instructions -1.7 % / +0.9 %) | 7.55 / 20.3 (the base 7.54 / 20.8) |
| 2026-12-05 | a table of many rows shapes only the cells that it must, and is laid out in steps (see the section) | 556 / 562 to the drawn frame, 564 / 583 to the committed one (the base 589 / 594 and 597 / 615; not marked, the Mac had load) | 59 / 79 (the base 59 / 79); highest 159 / 175 (the base too) | 465 / 503 (the base 460 / 505; not marked) | 10.3 / 11.1 (the base 10.4 / 11.0; instructions +0.0 % / -0.7 %); the parse 0.11 / 7.08 (the base 0.11 / 7.12; the same instructions) | 3.15 / 377 (the base 3.23 / 374; the same instructions) | 0.088 / 0.060 (the base 0.089 / 0.074; instructions +0.6 % / -0.4 %) | 7.43 / 20.3 (the base 7.50 / 20.2) |
| 2026-12-06 | an edit in a large table lays out only its changed rows (see the section) | – (the app row is the one of the last pull request of the stack) | – | – | 11.5 / 11.5 (the base 12.2 / 11.5; instructions -0.2 % / -0.3 %); the parse 0.12 / 7.33 (the base 0.13 / 7.38) | none | 0.54 / 0.53 (the base 0.64 / 0.52; the same instructions) | 5.75 / 14.3 at the first frame (the base too) |
| 2026-12-06 | a key in a row of a large table parses only that row (see the section) | – (the app row is the one of the last pull request of the stack) | – | – | 10.4 / 11.1 (the base 10.4 / 11.6; instructions -0.0 % / +0.1 %); the parse 0.11 / 6.89 (the base 0.10 / 7.22) | none | 0.40 / 0.36 (the base 0.36 / 0.46; the same instructions) | 5.75 / 14.3 at the first frame (the base too) |
| 2026-12-06 | the map of the caret in a large table is of its row; with the two rows above, a typed character in a table of 20,000 rows is 11.3 ms of the core, from 368 (see the section) | 534 / 531 to the drawn frame, 543 / 552 to the committed one (the base 531 / 523 and 539 / 545; not marked, the Mac had load) | 72 / 80 (the base 72 / 81); highest 167 / 174 (the base 167 / 181, marked) | 503 / 512 (the base 462 / 567; not marked) | 11.3 / 13.5 (the base 11.4 / 11.4; instructions -0.1 % / +0.2 %); the parse 0.12 / 7.93 (the base 0.11 / 7.36; the same instructions) | none | 0.58 / 0.51 (the base 0.62 / 0.54; the same instructions) | 5.75 / 14.3 at the first frame (the base too) |
| 2026-12-06 | Tab and Shift-Tab in native Edit Mode (see the section) | 507 / 515 to the drawn frame, 514 / 532 to the committed one (the base 514 / 509 and 522 / 528; not marked, the Mac had load) | 59.6 / 79.4 (the base 59.3 / 79.2); highest 154 / 174 (the base too) | 474 / 491 (the base 475 / 499) | 11.2 / 11.3 (the base 12.1 / 11.0; instructions -0.3 % / +0.0 %); the parse 0.11 / 6.73 (the base 0.11 / 6.66) | none | 0.63 / 0.51 (the base 0.63 / 0.51; the same instructions) | 5.78 / 14.3 at the first frame (the base 5.79 / 14.3) |
| 2026-12-06 | Settings → Reading → Text alignment in the native page (see the section) | 510 / 497 to the drawn frame, 518 / 515 to the committed one (the base 495 / 504 and 502 / 522; not marked) | 59.3 / 79.4 (the base 59.5 / 79.5); highest 157 / 174 (the base 154 / 174) | 459 / 471 (the base 451 / 477) | 12.0 / 12.0 (the base 11.8 / 12.1; instructions -0.1 % / -0.1 %); the parse 0.12 / 7.97 (the base 0.12 / 7.94) | none | 0.51 / 0.39 (the base 0.51 / 0.39; the same instructions) | 5.78 / 14.4 at the first frame (the base 5.79 / 14.3) |
| 2026-12-06 | line breaks of the source show in the native page, as the web page shows them with Strict line breaks off (see the section; the documents of the benchmark have more lines from here) | 493 / 514 to the drawn frame, 500 / 532 to the committed one (the base 499 / 523 and 506 / 541; not marked, the Mac had load) | 59.5 / 79.4 (the base 59.6 / 79.5); highest 155 / 174 (the base 156 / 174) | 450 / 486 (the base 454 / 496) | 11.5 / 11.3 (the base 11.3 / 11.4; instructions -0.2 % / +0.1 %); the parse 0.11 / 7.40 (the base 0.11 / 7.42) | none | 0.57 / 0.48 (the base 0.51 / 0.42; instructions +0.5 % / -2.7 %) | 5.78 / 14.3 at the first frame (the base too) |
| 2026-12-06 | the character and word spacing of Customize Theme in the native page; with the two pull requests below it (see the section) | 490 / 498 to the drawn frame, 497 / 516 to the committed one (the base 494 / 497 and 501 / 515; not marked, the Mac had load) | 59.5 / 79.3 (the base 59.6 / 79.4); highest 158 / 174 (the base 156 / 174) | 445 / 469 (the base 452 / 476) | 12.5 / 12.0 (the base 14.6 / 12.1; instructions -0.1 % / +0.2 %); the parse 0.14 / 7.44 (the base 0.13 / 7.24) | none | 0.57 / 0.47 (the base 0.63 / 0.50; instructions -1.7 % / +1.9 %) | 5.78 / 14.3 at the first frame (the base 5.79 / 14.3) |
| 2026-12-07 | each block knows its containers in order (`Shape.nest`, `opens`, `closes`), and a quote has one bar (see the section) | 556 / 625 to the drawn frame, 569 / 646 to the committed one (the base 555 / 620 and 565 / 641; not marked, the Mac had load) | 52.7 / 72.5 (the base 52.7 / 72.4); highest 145 / 165 (the base too) | 500 / 565 (the base 499 / 567) | 12.5 / 11.1 (the base 11.5 / 11.3; instructions -0.9 % / +0.0 %); the parse 0.13 / 7.41 (the base 0.11 / 7.14; instructions +0.8 % / +1.2 %, marked for `long`) | none | 0.38 / 0.33 (the base 0.41 / 0.40; instructions -0.3 % / -1.4 %) | 5.81 / 14.4 at the first frame (the base too) |
| 2026-12-07 | alerts and callouts in the native page: a card with the icon, the color, and the title of their kind (see the section) | 512 / 527 to the drawn frame, 522 / 548 to the committed one (the base 542 / 511 and 551 / 532; not marked, the Mac had load) | 52.9 / 72.7 (the base 52.9 / 72.6); highest 145 / 165 (the base too) | 494 / 554 (the base 509 / 509; not marked) | 12.7 / 12.3 (the base 13.4 / 12.6; instructions -0.5 % / +1.1 %); the parse 0.13 / 7.80 (the base 0.12 / 7.69; instructions +0.9 % / +0.6 %) | none | 0.27 / 0.25 (the base 0.18 / 0.22; instructions -0.7 % / -1.7 %) | 5.80 / 14.4 at the first frame (the base too) |
| 2026-12-08 | the panel of front matter in the font of code with a token for each item, a value that a reader changes in place, and a drag that selects rows of the panel (see the section) | 575 / 615 to the drawn frame, 583 / 635 to the committed one (the base 645 / 628 and 652 / 647; not marked, the Mac had load) | 58.5 / 78.4 (the base 58.7 / 78.6); highest 152 / 172 (the base too) | 508 / 527 (the base 516 / 533; not marked) | 10.5 / 11.8 (the base 10.6 / 11.1; instructions -1.0 % / -0.5 %); the parse 0.11 / 7.50 (the base 0.11 / 7.56; instructions -0.3 % / -0.1 %) | 1.5 / 1.5 with new glyphs (the base 0.5 / 0.5; not marked, the Mac had load) | 0.38 / 0.38 (the base 0.25 / 0.16; instructions -1.5 % / -0.7 %, the Mac had load) | 5.78 / 14.4 at the first frame (the base 5.77 / 14.3) |
| 2026-12-12 | Localized callout titles and generated table headings (#828, M1 Pro, 16 GB) | 488 / 503 drawn, 498 / 528 committed (base 494 / 501 and 505 / 527) | 70.2 / 90.5 (base 70.4 / 90.7), peak 76.7 / 97.0 (base 77.0 / 97.2) | 498 / 533 at 6 s (base 497 / 527) | 13.1 / 13.3 (base 13.0 / 13.2) | 6.36 / 1150 for full layout in CPU ms (base 5.34 / 1163) | 0.407 / 0.386 (base 0.414 / 0.387) | 7.28 / 20.1 (same as base) |
| 2026-12-16 | paper: a layout with no surface, pages, and a drawing into CoreGraphics (#851–#853, see the section) | 513 / 499 to the drawn frame, 523 / 520 to the committed one (the base 542 / 501 and 551 / 522; not marked) | 59.9 / 81.2 (the base 60.0 / 79.8); highest 154 / 174 (the base too) | 498 / 515, 6 s after (the base 523 / 500) | 11.0 / 10.9 | 4.7 / 2390 | 0.47 / 0.39 | 7.5 / 20.7 |
| 2026-12-16 | Print… of a native page draws the core's pages of paper (no change to the view; see the paper section) | 556 / 503 to the drawn frame, 566 / 524 to the committed one (the base 542 / 502 and 551 / 522; not marked) | 60.7 / 79.7 (the base 60.0 / 79.6); highest 155 / 174 (the base 154 / 174) | 502 / 506, 6 s after (the base 523 / 511) | – | – | – | – |
| 2026-12-22 | Local image refresh, M1 Pro, macOS 27.3.1 (see below) | – | – | – | 11.6 / 13.8 | 7.44 / 985 | 0.252 / 0.279 | 6.84 / 20.3 |

The web renderer in the same build on the same day as the first row, for
the first frame only: 945 ms for the short document, 13,283 ms for the
long one.

## Native renderer against the web view (2026-11-23)

One Release build (the top of the stack at that time), the renderer chosen
with the launch argument, three runs each, median. "All processes" is the
app and each helper process that it is responsible for; the web view does
most of its work in WebKit's helpers. Not from `app.py`: a script that is
not in the repository yet did the launches, found the helpers, and sent
the key presses.

| 9 KB document | Web view | Native |
| --- | --- | --- |
| Launch to first document frame | 939 ms | 630 ms |
| Processes | 12 | 7 |
| Memory at rest, app process | 75 MB | 65 MB |
| Memory at rest, all processes | 205 MB | 107 MB |
| CPU until 4 s after the first frame, all processes | 2.26 s | 1.73 s |
| CPU for 30 Page Down presses, all processes | 0.74 s | 0.42 s |

| 1.1 MB document | Web view | Native |
| --- | --- | --- |
| Launch to first document frame | 13,881 ms | 611 ms |
| Processes | 12 | 7 |
| Memory at rest, app process | 165 MB | 105 MB |
| Memory at rest, all processes | 653 MB | 147 MB |
| CPU until 4 s after the first frame, all processes | 16.87 s | 2.28 s |
| CPU for 30 Page Down presses, all processes | 7.44 s | 1.18 s |

At rest both use almost no CPU (0 to 4 ms a second). The native window
still has a `WKWebView` object, so WebKit's GPU process is among its
helpers.

Frame rate on the built-in 120 Hz display, in a keyboard scroll of 18
pages, one run each. A capture of the window at 120 samples a second
(ScreenCaptureKit) gave the times at which the window changed; the share
is of the gaps inside the scroll animations.

| | Web view | Native |
| --- | --- | --- |
| 9 KB document: gaps of one refresh (8.3 ms) | 373 of 435 | 361 of 406 |
| 1.1 MB document: gaps of one refresh (8.3 ms) | 9 of 321 | 583 of 606 |
| 1.1 MB document: updates a second while it moves | 44 | 101 |

So for a short document both run at the rate of the display, and for the
long one the web view falls to two or three refreshes for each frame. The
test windows were not the front window, and the scroll came from the
keyboard; a trackpad scroll in the front window was not measured.

## Cleanup of the core (2026-11-23)

Only `core.py`, base and change in turns, two times each. Heap of the
long document at the first frame 17.2 MB before and 13.4 MB after, at the
end 24.2 MB and 20.2 MB: a finished text gives back the room that its
arrays grew ahead (most texts have one span, and the first one reserved
room for eight). First frame and layout time did not change. The base's
heap is 4 MB lower than in the first rows of the table. The reason was
not checked; a likely one is that a view has its own small working memory
since the render thread change, in place of the thread's 4 MB one.

## Frame rate (2026-11-23)

`app.py` does not scroll, so it cannot show this change; its row above
says only that launch, CPU, and memory stayed the same (the base in that
sitting: 674 / 646 ms, 65 / 111 MB, 565 / 1190 ms). The rate was measured
with a recording build on the built-in 120 Hz display, in a keyboard
scroll of 14 pages: all 172 frame gaps were 16.7 ms before, and 314 of 322
are 8.3 ms now. `bench/core.py` was not run: the core did not change.

## Shaped text only near the view (2026-11-23)

Measured against its base in the same sitting, two times each. The base
in that sitting: app launch 665 / 872 ms, app memory 64 / 214 MB, core
scroll frame 0.34 / 0.32 CPU ms, heap 10.9 / 133 MB.

- The heap of the long document went from 133 MB to 28 MB, and the app's
  memory with it from 214 MB to 111 MB. The short document does not change.
- The mean scroll frame, the launch time, and the layout time did not
  change beyond the noise.
- The frame that makes new quads now also shapes the text that came into
  view: the longest frame with the glyphs ready went from 2 ms to 4 to 6 ms
  of CPU.
- `core.py` has a new number from this record on, the frame after a jump
  to the top: 1.2 ms on the base, 3.5 to 4.1 ms now.

## What the first record shows

- The first frame of the core does not grow with the document: the layout
  runs in steps. The first frame of the short document includes the start
  of Metal and of the fonts, which changes from run to run (35 to 69 ms).
- The app needs about 280 ms more to show the long document than the short
  one. The first frame of the core does not account for it; where the app
  spends it is not found yet.
- The heap is about 120 bytes for each byte of the source after the full
  layout. The app's memory for the long document follows it.
- The longest scroll frame was 9 ms of CPU with new glyphs and 2 ms with
  the glyphs ready.

## Task check boxes (2026-11-23)

The benchmark documents have no tasks, so they do not show what a check
box costs. Two documents of tasks only: 320 tasks (24 KB) and 9,600 tasks
(725 KB). Three Release builds, one after the other on the same Mac, five
launches each, median, app process only. Not from `app.py`: the script
that made the comparison with the web view, which also sends 30 Page Down
presses.

| 320 tasks / 9,600 tasks | Base (core cleanup) | Resize frame in step | Task check boxes |
| --- | --- | --- | --- |
| Launch to first document frame (ms) | 575 / 566 | 549 / 541 | 574 / 561 |
| Memory at rest (MB) | 58 / 80 | 58 / 79 | 63 / 80 |
| CPU until 4 s after the first frame (s) | 0.48 / 0.88 | 0.45 / 0.82 | 0.49 / 0.80 |
| CPU for 30 Page Down presses (s) | 0.69 / 1.00 | 0.66 / 1.04 | 1.09 / 1.82 |

The check boxes cost nothing at launch and about 5 MB for the buttons.
They cost main-thread time in a scroll: 13 to 27 ms more for each Page
Down in a document that is tasks from top to bottom, where each press
puts about 25 buttons on new tasks. The frames of the text do not wait for
it; they come from the render thread. The first version cost 1.76 s for
the 320 tasks. What brought it down: no question to the core and no move
of a button while the view stays in the part that has its boxes, the
size of the system's check box asked for one time, and no cursor
rectangles of the page that change with the boxes. What is left is the
system's check box itself, which on macOS 27 answers and draws through
its own view tree (a sample showed its layout, its drawing, and the
tracking areas of the window). Why the larger document costs more for
each press was not checked.

## The view under the toolbar (2026-11-24)

`app.py`, the base (task check boxes) and the change one after the other,
two and three runs of five launches. Launch to the first frame, short /
long document: base 613 / 594 and 651 / 582 ms; change 668 / 594,
674 / 554 and 687 / 592 ms. The long document shows no change. The short
one is 20 to 60 ms later in each run, at the edge of what the runs differ
by; if it is real, the view now draws the strip under the toolbar too and
the system makes its edge effect at the first frame. Not looked into.
Memory and CPU did not change. The core is not touched, so `core.py` was
not run.

## A click on a task (2026-11-24)

One click on a check box at the end of the 9,600-task document (725 KB),
by the accessibility press action, three clicks, CPU of the app process
from just before the click to 3 s after it. Not from `app.py`.

| | A click was a new document | The task changes in place |
| --- | --- | --- |
| CPU for one click (s) | 0.64, 0.72, 0.64 | 0.30, 0.42, 0.30 |
| Scroll bar | moved to another place and back (before the page kept its height) | does not move |

What is left is not in the renderer: a sample showed about 20 ms on the
main thread for the click (the change of the source text and the save),
and the rest on the queue that makes the sidebar outline and the
inspector numbers again for the full document. See Open work.

## Numbers that earlier rows left out (2026-11-24)

Two rows above have a dash where a program was not run. What is known:

- "frames from a CVDisplayLink": that pull request changed no file of the
  core, so `core.py` would have measured the same core two times.
- "cleanup of the core": `app.py` on that commit, measured on 2026-11-23
  as the base of the next pull request: 620 / 530 ms to the first frame,
  460 / 1090 ms of CPU. Its own base was not measured with `app.py` on
  the same day, so there is no pair; the row before it (704 / 717 ms) is
  from another run and another load of the Mac.
- "the view goes under the toolbar": no file of the core changed.

## Review findings on the lower pull requests (2026-11-24)

The two programs, the base (a task changes in place) and the change one
after the other. `app.py`, launch to the first frame, short / long: base
686 / 609 ms, change 653 / 667 ms; CPU 480 / 1130 against 470 / 1120 ms;
memory 57 / 101 against 61 / 104 MB. The two launch numbers move in
opposite directions, which is what the runs differ by. `core.py`: the
same in each line that is stable (scroll frame with the glyphs ready 0.285
/ 0.335 against 0.293 / 0.331 ms, CPU for the full run 244 / 1291 against
242 / 1298 ms, heap at the end 6.7 / 20.7 MB for the two). The heap of
the long document is 0.5 MB above the cleanup row: each block got the
number of its list item with the change before this one.

## The shape of the pointer (2026-11-24)

The two programs, the base (the review findings) and the change one after
the other. `app.py`, short / long: launch to the first frame 587 / 580
against 583 / 607 ms (two earlier pairs: 599 / 593 and 602 / 608 against
569 / 610 and 601 / 608), CPU 490 / 1030 against 480 / 1020 ms, memory
54 / 96 against 55 / 96 MB. `core.py`: heap 6.6 / 20.7 MB for the two, CPU
for the full run 314 / 1581 against 304 / 1576 ms. No difference.

Neither program moves the pointer, so they do not show the new work
itself: one question to the core for each move of the pointer and each
step of a scroll. Measured apart, in a loop over the layout of the long
document (15,360 blocks, 27,136 lines): 173 ns for one answer. The
question never waits for the core: when a layout step or a frame has it,
the answer is "busy" and the view asks again 30 ms later. Before that
change it waited, up to the 4 ms of a layout step, on the main thread.
Not measured: the main thread during a scroll with the pointer on the
page of the front window.

## The backing behind the find bar (2026-11-24)

`app.py`, `main` and the change one after the other, short / long: launch
to the first frame 586 / 638 against 621 / 633 ms, CPU 500 / 1090 against
510 / 1090 ms, memory 53 / 95 against 54 / 96 MB. Two pairs of an earlier
form of the change gave 588 / 616 and 574 / 583 against 590 / 598 and
580 / 640 ms. No difference outside what the runs differ by. No file of
the core changed, so `core.py` was not run. The benchmark opens no find
bar; the change does work only when the covered strip changes its height.

## The reader's place across a new layout (2026-11-24)

The two programs, the base (the find bar backing) and the change one after
the other, on a Mac that was busier than for the rows above (the base is
682 / 651 ms here against 621 / 633 ms some hours before). `app.py`, short
/ long: launch to the first frame 682 / 651 against 683 / 665 ms, CPU
630 / 1240 against 620 / 1260 ms, memory 58 / 102 against 56 / 99 MB.
`core.py`: heap at the end 6.6 / 20.7 MB for the two, CPU for the full
run 317 / 1638 against 352 / 1485 ms. No difference outside what the runs
differ by.

Neither program changes the width, which is where the change works. So
one more measure, not from `app.py`: the 1.1 MB document, the view at its
end, 20 changes of the window width sent one after the other, CPU of the
app process, two runs each.

| | Base | With the place kept |
| --- | --- | --- |
| CPU for 20 width changes at the end (s) | 7.43, 7.50 | 7.54, 7.54 |
| What shows after them | text from another part of the document | the same line as before |

The place costs nothing that this shows. The cost that was there before
is large: 0.37 s for each width change at the end of a long document,
because each new layout goes from the top down to the reader, on the
main thread. See Open work.

## Blocks and records in parts (2026-11-24)

The change puts the blocks of the document and the records of the layout
in parts, and shows the same page. So the question for the two programs
is only if something got slower or larger. The base (the reader's place)
and the change one after the other, short / long.

| | Base | In parts |
| --- | --- | --- |
| `core.py`: first frame (ms) | 71 / 75 | 64 / 75 |
| `core.py`: layout of the rest (ms) | 3.0 / 303 | 2.9 / 301 |
| `core.py`: heap at the first frame (MB) | 5.2 / 13.7 | 5.1 / 13.6 |
| `core.py`: heap at the end (MB) | 6.6 / 20.7 | 6.7 / 20.0 |
| Scroll frame, new glyphs / ready (CPU ms, long), 7 runs in turn | 0.400 / 0.379 | 0.407 / 0.368 |
| `app.py`: launch to the first frame (ms), two times | 625 / 624, 587 / 591 | 623 / 611, 587 / 616 |
| `app.py`: CPU to 3 s after (ms) | 500 / 1040, 490 / 1030 | 500 / 1040, 470 / 1040 |
| `app.py`: memory (MB) | 53 / 92, 53 / 96 | 54 / 96, 53 / 97 |

No difference in time. The heap of the long document is 0.7 MB smaller.

The first form of the change was 2 MB larger (22.7 MB), from two things
that only a measurement showed:

- The system's allocator has few sizes above 1 KB (16 KB, then 20 KB). A
  part of 64 blocks is 16.9 KB and took 20 KB. A part is now as many
  blocks as go in 16 KB with the header of the core's allocator (61).
- An array that is made smaller in place keeps its memory. The five
  record arrays of each part had 6.6 MB for 4.4 MB of records. The layout
  now builds a part in arrays that it uses again for each part, and
  copies the finished records into one piece of memory of their size:
  4.9 MB.

The layout was also compared record by record with the base, for a
document of 1,841 blocks at two widths: the same lines, boxes,
decorations, and tasks, at heights that differ by 0.11 points at most
(85,566 points down). That difference is the error that the base adds up
in a 32-bit height; a part now counts from its own top.

## The layout where the view is (2026-11-24)

Before this change the core laid out all of a document, the part after
the first view in steps in the background, because the height of the page
came from that. Now a part that no frame showed has a height that is
estimated from its text, and nothing lays out the rest. `core.py` got
three new numbers for this, and lost "layout of the rest", which is no
step any more. The base (blocks in parts) and the change one after the
other, short / long.

| | Base | Change |
| --- | --- | --- |
| `core.py`: first frame (ms) | 64 / 75 | 69 / 45 |
| To the end of the document: layout and the first frame there (ms) | 3 / 301 and a frame | 8 / 11 |
| A new width with the reader at the end: layout and frame (ms) | – / 370 | 15 / 10 |
| Select All (ms) | 2.9 / 301, the layout of the rest | 5.4 / 4.4 |
| Layout of all of the document (ms) | 2.9 / 301 | 5.7 / 332, only for a copy of all of it |
| Scroll frame, new glyphs (CPU ms) | 0.47 / 0.41 | 0.63 / 0.52 |
| Scroll frame, glyphs ready (CPU ms) | 0.32 / 0.37 | 0.43 / 0.44 |
| Heap at the first frame (MB) | 5.1 / 13.6 | 5.3 / 13.8 |
| Heap after the two scroll passes (MB) | 6.7 / 20.0 | 6.6 / 15.5 |
| Heap with all of it laid out (MB) | 6.7 / 20.0 | 6.9 / 20.4 |
| `app.py`: launch to the first frame (ms) | 615 / 641 | 617 / 634 |
| `app.py`: CPU to 3 s after (ms) | 510 / 1060 | 490 / 740 |
| `app.py`: memory (MB) | 53 / 96 | 53 / 92 |

The base numbers for the end and for the new width are from the records
above (the layout of the rest, and the 0.37 s for each step of a live
resize at the end), not from a new run: the base has no call for them.

What to read from it:

- The run of the change was on a busier Mac than the one of the base
  (the frames with glyphs ready do the same work in the two, 0.44
  against 0.37 ms).
- The first frame of the long document lays out the view and a view and
  a half below it. Before, it also had the background layout behind it.
- A scroll frame that comes to new text is slower (0.52 against 0.41 ms),
  because it now lays out that text too. Before, the background had done
  that work, 300 ms of it for 1 MB, also for text that nobody went to.
- The app does 0.3 s less work for the long document, and keeps the
  records only of what was shown.
- The estimated height of the page, before anything but the first view
  was laid out, against the real one in the same width: -1.3% for the
  long benchmark document (-0.4% for the short one),
  0.0% for a 725 KB document of tasks, -0.5% and 0.2% for two documents
  of this repository (`AGENTS.md` of the core, `CHANGELOG.md`). `core.py`
  prints it.

## A selection as addresses in the document (2026-11-24)

The base (the layout where the view is) and the change, one after the
other, short / long.

| | Base | Change |
| --- | --- | --- |
| Select All (ms) | 5.4 / 4.4 | 0.00 / 0.00 |
| Copy of all of the text (ms) | 0.04 / 355, with the layout of all of it | 0.03 / 1.9 |
| First frame (ms), 7 runs in turn, long | 62 | 44 |
| Scroll frame, new glyphs / ready (CPU ms), 7 runs in turn, long | 0.446 / 0.370 | 0.468 / 0.397 |
| Heap after the scroll passes and a copy of all (MB) | 6.9 / 20.4 | 6.6 / 15.4 plus the copied text |
| `app.py`: launch to the first frame (ms) | 578 / 619 | 586 / 570 |
| `app.py`: CPU to 3 s after (ms) | 570 / 830 | 560 / 820 |
| `app.py`: memory (MB) | 57 / 92 | 58 / 97 |

A copy does not lay out anything any more, so the heap stays at what the
reader went through. The first frame and the scroll frames do the same
work in the two; the differences are what two runs on this Mac differ by
(the base ran first in each pair).

The app memory of the long document was 5 MB higher for the change in
the run of the table (97 against 92 MB). So the two builds ran again in
turn, three times each with three launches: launch 566, 544, 561 against
548, 551, 541 ms; CPU 800, 770, 770 against 770, 780, 770 ms; memory 96,
96, 95 against 96, 96, 96 MB. No difference. One run of `app.py` can be
5 MB off for the memory.

`core.py` has a new last step for the number "all of the document laid
out": frames from the top to the end, each second view height. It costs
2.1 s of CPU for the long document, most of it for the quads and the
glyph bitmaps of each frame, not for the layout (0.33 s when the base
measured that alone).

## The reader's place in the core (2026-11-24)

The base (a selection as addresses) and the change. `core.py`, short /
long: first frame 63 / 66 ms, a new width at the end 17 / 10 ms, scroll
frames 0.48 and 0.40 ms, heap 13.7 MB at the first frame and 15.3 MB
after the scroll passes. The same as the base (62 / 66, 17 / 10, 0.48 and
0.40, 13.7, 15.4). The new width at the end now has the place kept by the
core, where the benchmark asked for it before.

`app.py`, long document, the two builds in turn with three launches for
each number. The base first, two pairs: launch 552, 537 against 565,
569 ms; CPU 710, 720 against 720, 720 ms; memory 92, 91 against 92,
91 MB. That looked like 10 to 30 ms more for the launch. The change
first, three pairs: launch 537, 621, 603 against 620, 618, 616 ms; CPU
710, 760, 750 against 770, 760, 760 ms; memory 87, 91, 91 against 91, 92,
91 MB. So the build that runs second in a pair is the slower one, and
the two builds do not differ. To judge a launch time of this size,
measure in the two orders.

## A changed text in place (2026-11-24)

`core.py` has a new step: with the reader at the end, the document gets
the same text again with one paragraph more in its middle. The time is
for the parse of the new text, the comparison with the old blocks, the
one part that is made again, and the frame at the same scroll position:
8.6 ms for the short document, 28.6 ms for the long one. About 24 ms of
the long one is the parse of all of the text, which this change does not
remove. The other numbers of `core.py` are the ones of the base (the
reader's place in the core): first frame 61 / 67 ms, scroll frames 0.43
and 0.39 ms, heap 13.7 MB at the first frame and 15.4 MB after the scroll
passes.

What the number does not show is what changed for the reader. Before, a
new text was a new document: the view kept its distance from the top of
the page, so text that came in above the reader moved what they read,
and all that was laid out was laid out again when the reader came to
it. Now the first line that shows stays where it is, and the parts that
did not change keep their records.

`app.py`, short / long, the base, the step before it (a selection as
addresses), and the change, in three orders with three launches for each
number. The builds at the two ends of an order were 20 to 30 ms faster
at launch than the ones in its middle, whichever build that was:

| Order | Launch to the first frame (ms), short |
| --- | --- |
| selection, place, change, change, place, selection | 540, 566, 562, 560, 581, 549 |
| change, selection, selection, place, selection, change | 566, 564, 566, 555, 531, 554 |

So the three builds do not differ: CPU 520 to 560 ms short and 780 to
820 ms long, memory 56 to 57 MB short and 90 to 96 MB long for each of
them.

## The source kept, and a block's lines of it (2026-11-24)

The document keeps the Markdown text, and each block has the start of its
first line in it. The parser copy says the start of each block through one
new callback.

`core.py`, short / long, the base (a changed text in place) and the
change, one after the other, two times each:

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 59 / 72 | 59 / 69 |
| Scroll frame, new glyphs / ready (CPU ms, long) | 0.51 / 0.42 | 0.45 / 0.39 |
| A change of the text in its middle (ms) | 8.4 / 26 | 8.5 / 27 |
| Heap at the first frame (MB) | 5.3 / 15.6 | 5.3 / 16.2 |
| Heap with all of the document laid out (MB) | 7.0 / 24.7 | 7.0 / 25.3 |

No time changed. The heap of the long document has 1.1 MB more for the
kept source and 0.5 MB less because the arrays of a text are copied to
their exact size (an array that is made smaller in place keeps its room
in the system's allocator).

One number is not explained, and it is not from this change: with a block
of 280 bytes (58 in a part) the heap at the first frame is 1.6 MB lower
than with one of 264 bytes (61 in a part): 14.0 MB against 15.6 MB on the
base with 16 bytes added to the block, 14.6 MB against 16.2 MB on the
change. The base with 58 blocks of 264 bytes in a part shows 15.8 MB, so
it is not the number of blocks in a part. The block of the change has 264
bytes (its small fields stand together). See Open work in `AGENTS.md`.

The footprint of the process for the parse of the long document alone
(a small program, not `core.py`): +16.2 MB on the base and +17.0 MB with
the change, of which 7.4 and 8.0 MB are in use after it.

`app.py`, short / long, three launches for each number, the base built
from the same commit of `main` on the same day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 624 / 626 | 62 / 108 | 470 / 760 |
| change | 558 / 576 | 61 / 107 | 470 / 700 |
| change | 543 / 573 | 61 / 107 | 460 / 710 |
| base | 574 / 635 | 62 / 104 | 460 / 750 |

Memory is the same. The long document shows about 50 ms less to the
first frame and 50 ms less CPU. The reason is not verified: a text that
the host sets a second time at launch would explain it, because that is
now one comparison with the kept source and not a parse. (A first
comparison used a copy of the base app that was
built before the last commits of the base, and showed 7 MB less memory
for it; a base must be built from the commit that the change starts
from.)

## A change as a range of the source (2026-11-24)

`core.py` has two new steps, with the reader at the end of the text: ten
characters typed into a paragraph in the middle of the text, and ten at
the end of its last line, one call and one frame for each
(`mdcore_replace_text`). The number is the CPU time for one of them (a
frame waits for the display, so the time on the clock says nothing).

| | Short | Long |
| --- | --- | --- |
| A typed character in the middle of the text (CPU ms) | 5.0 | 10.4 |
| A typed character at the end of the text (CPU ms) | 4.8 | 10.5 |

The end of the text is the end of its last line that shows on the page
(the benchmark document ends with definitions of links, which show
nothing).

An editor has 8.3 ms for a key at 120 Hz. Two costs are in these
numbers:

- The parse of all of the new source and the comparison of all blocks:
  it is most of the 10 ms of the long document, and 0.1 ms of the short
  one.
- The layout of the part of the document that has the changed block:
  all blocks of the part are laid out again, with their text shaped
  again, when the part is near the view. It is the 5 ms of the short
  document, where all of the text is near the view.

So two things are between this and a key that costs less than 1 ms: the
parse of only what changed, and a layout that makes only the changed
block again, not its part.

The other numbers of `core.py` are the ones of the base (the source
kept): first frame 58 / 70 ms against 56 / 70 ms, scroll frames 0.44 and
0.37 ms against 0.42 and 0.37 ms, heap 16.2 MB at the first frame for
the two.

`app.py`, short / long, five launches for each number, the base built
from its commit on the same day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 529 / 568 | 62 / 108 | 450 / 700 |
| change | 572 / 584 | 62 / 107 | 460 / 700 |
| change | 575 / 579 | 62 / 108 | 470 / 710 |
| base | 552 / 562 | 61 / 108 | 450 / 700 |

Memory and CPU are the same. The change is in the middle of the order,
where a build is 20 to 30 ms slower at launch than at the two ends,
whichever build it is (see "A changed text in place"); the launch path
has the same work in the two builds.

A run before this one, with three launches for each number, showed 155
to 198 MB in four of its eight numbers, for the base and for the change.
The run above did not show it. The reason is not known; a number that
is 90 MB over the others is a sign of it, and the run is then made
again.

## The parse of only what changed (2026-11-24)

An edit parses the blocks around it, not all of the source. `core.py`,
short / long, the base (a change as a range) and the change, with the
same benchmark program, one after the other:

| | Base | Change |
| --- | --- | --- |
| A change of the text in its middle, the full text given (ms) | 8.5 / 26 | 8.6 / 8.0 |
| A typed character in the middle of the text (CPU ms) | 5.0 / 10.4 | 4.9 / 1.5 |
| A typed character at the end of the text (CPU ms) | 4.8 / 10.5 | 4.8 / 6.1 |
| First frame (ms) | 59 / 64.7 | 59 / 65.9 |
| Heap at the first frame (MB) | 5.3 / 16.2 | 5.3 / 16.1 |

What a key in the long document has in it now, from a timer in the
core (not in `core.py`):

- In the middle, which the view at the end does not show: 0.5 ms to
  make the edit ready (the copy of the 1.1 MB source with the change,
  and the parse of the piece), 0.03 ms to put the blocks in, and
  the frame.
- At the end, which the view shows: about 1.2 ms to make the edit ready
  and 3.5 ms for the layout of the part that changed. The piece there
  has the definitions of links that the document ends with, and so it
  gets each definition of the document with one of those names: the
  long document is the short one 128 times, so each definition is there
  128 times. A document has a definition one time, as a rule.

The short document did not change: its 5 ms are the layout of the
changed part, which is the next step. With it, the two costs that the
section before names are one less.

The first frame of the long document is the median of ten runs of the
benchmark program for each, in turns: 1 ms more (1.5%). The parse of
all now also notes each definition of a link and counts the lines to
each part. The copy of all of the
text went from 0.3 ms to 1.1 ms in this run order. The code of the
copy did not change. The reason is not verified; the likely one is
that on the base each of the twenty keys before it made all texts of
the document again, so the copy read memory that was just written, and
now the texts are the ones of the first parse.

`app.py`, short / long, five launches for each number, the base built
from its commit on the same day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 603 / 586 | 62 / 108 | 480 / 710 |
| change | 582 / 599 | 61 / 108 | 460 / 700 |
| change | 572 / 598 | 62 / 106 | 460 / 700 |
| base | 568 / 594 | 62 / 109 | 460 / 710 |

The app is the same at launch: no part of it types into the core yet.

## A key lays out its block, not its part (2026-11-24)

An edit that leaves the number of blocks (each key in a block) changes
the block at its place, and the layout makes only its records again.
`core.py`, short / long, the base (the parse of only what changed) and
the change:

| | Base | Change |
| --- | --- | --- |
| A typed character in the middle of the text (CPU ms) | 4.9 / 1.5 | 1.3 / 1.4 |
| A typed character at the end of the text (CPU ms) | 4.8 / 6.1 | 1.3 / 3.1 |
| A change of the text in its middle, the full text given (ms) | 8.6 / 8.9 | 8.4 / 8.8 |
| First frame (ms) | 59 / 70 | 60 / 70 |
| Heap at the first frame (MB) | 5.3 / 16.1 | 5.3 / 16.1 |

The short document is all near the view, so each key in it paid for the
layout of a full part (up to 58 blocks); now it pays for one block. In
the long document the middle is not near the view at the end, so that
number had no layout in it and did not change.

Where the time of a key goes now, from a timer in the core (not in
`core.py`). Short document: 0.07 ms to make the edit ready, 0.01 ms to
put the block in, 0.1 to 0.25 ms for the layout of the block and the
reader's place, and about 1 ms for the frame after it. Long document,
at the end: 2.5 ms to make the edit ready, 0.01 ms, 0.3 ms, and the
frame. The 2.5 ms are the parse of a piece that has all 3,200
definitions of links of the document with it: the benchmark document
has each of its 25 definitions 128 times, and the piece at its end has
the last of those definitions in it, with their names. Which rule
makes each definition count there was not looked at. A document has a
definition one time, as a rule.

What is left of a key that the view shows is the frame after it, about
1 ms. The step that puts a paragraph in the middle (one block more)
did not change: a change of the number of blocks still makes its part
again.

`app.py`, short / long, five launches for each number, the base built
from its commit on the same day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 552 / 565 | 155 / 201 | 460 / 700 |
| change | 565 / 557 | 155 / 200 | 450 / 690 |
| change | 551 / 563 | 155 / 108 | 450 / 700 |
| base | 583 / 644 | 62 / 107 | 500 / 760 |

Launch and CPU are the same. The memory numbers of the first five
documents are 93 MB over the usual ones, for the base and for the
change, and the last three are the usual ones (62 and 107 MB): the same
jump as in one run of "A change as a range of the source", again not
from a build. The reason is still not known. One built-in display was
on; no other display was there when it was looked at after the run.

## A caret, and text typed at it (2026-11-25)

`core.py` has one step more: a click in the middle of the view puts a
caret in the text there, ten characters are typed at the caret with a
frame after each, and then each is taken out again. The benchmark stops
with an error when the caret did not move to the right or the text is
not the one of before at the end.

| | Short | Long |
| --- | --- | --- |
| A typed character at an offset in the middle of the text (CPU ms) | 1.3 | 1.5 |
| A typed character at an offset at the end of the text (CPU ms) | 1.4 | 2.7 |
| A typed character at a caret that a click put in the view (CPU ms) | 2.0 | 1.8 |

The other numbers of `core.py` are the ones of the base (a key lays out
its block): the first frame is 51 to 58 ms (short) and 61 to 75 ms
(long) for the two over ten runs of the benchmark program each, in
turns; scroll frames 0.50 and 0.42 ms against 0.51 and 0.43 ms. The heap
with all of the document laid out has 1.2 MB more for the long document
(26.7 MB): the benchmark asks for the source two times, and the core
keeps the copy that it gave.

A key at the caret has more in it than a key at an offset of the source
that the caller knows: the place of the caret on the page after the key
is found by a parse of the lines around its block.

`app.py`, short / long, five launches for each number, the base built
from its commit on the same day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 613 / 609 | 54 / 100 | 500 / 750 |
| change | 588 / 586 | 53 / 96 | 510 / 730 |
| change | 603 / 588 | 53 / 100 | 500 / 730 |
| base | 611 / 596 | 53 / 100 | 500 / 750 |

The app is the same: no part of it has a caret yet. The memory is 8 MB
under the numbers of the day before for the two builds alike, as the
launch time is 30 ms over them: the state of the Mac, not the builds.

## Edit Mode in the native view (2026-11-25)

The host side of the caret: with the native renderer on, Edit Mode makes
the native view take the keys. Nothing of it runs before the reader
turns Edit Mode on. `app.py`, short / long, five launches for each
number, the base built from its commit on the same day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 562 / 591 | 53 / 100 | 480 / 720 |
| change | 571 / 582 | 53 / 100 | 470 / 720 |
| change | 566 / 576 | 53 / 98 | 480 / 720 |
| base | 554 / 569 | 53 / 100 | 470 / 720 |

The core changed by two small calls for the host (`mdcore_caret_show`,
`mdcore_caret_offset`). `core.py`, short / long, the base and the
change, two runs each in turns:

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 60 / 73 | 61 / 71 |
| Scroll frame, new glyphs / ready (CPU ms, long) | 0.52 / 0.44 | 0.52 / 0.44 |
| A typed character in the middle of the text (CPU ms) | 1.3 / 1.4 | 1.2 / 1.5 |
| A typed character at the end of the text (CPU ms) | 1.5 / 3.3 | 1.3 / 3.3 |
| A typed character at a caret (CPU ms) | 1.8 / 2.0 | 1.6 / 2.1 |
| Heap at the first frame (MB) | 5.3 / 16.2 | 5.3 / 16.2 |

The same for the two, as it must be: the benchmark calls neither of
the new calls.

## The keys that move the caret (2026-11-25)

The arrow keys and the other keys that move the caret, with the
selection. Nothing of it runs before a key. The Mac was busier than for
the rows above (other builds ran), so read this row against its own
base only. `app.py`, short / long, five launches for each number, the
base built from its commit on the same day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 644 / 623 | 66 / 108 | 510 / 810 |
| change | 665 / 632 | 56 / 104 | 530 / 870 |
| change | 635 / 624 | 61 / 106 | 560 / 880 |
| base | 597 / 607 | 59 / 112 | 510 / 800 |

`core.py`, short / long, the base and the change, two runs each in
turns (base, change, change, base):

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 63, 60 / 71, 76 | 43, 70 / 75, 88 |
| Scroll frame, glyphs ready (CPU ms) | 0.32, 0.34 / 0.41, 0.43 | 0.48, 0.42 / 0.39, 0.45 |
| A typed character in the middle of the text (CPU ms) | 1.1, 1.5 / 1.3, 1.8 | 1.4, 1.4 / 1.3, 1.7 |
| A typed character at the end of the text (CPU ms) | 1.1, 1.4 / 2.2, 2.6 | 1.5, 1.3 / 2.8, 2.4 |
| A typed character at a caret (CPU ms) | 1.8, 1.8 / 1.4, 2.0 | 1.8, 1.6 / 1.9, 2.1 |
| A step of the caret to the left or to the right (CPU ms) | none | 0.58, 0.50 / 0.46, 0.53 |
| Heap at the first frame (MB) | 5.3 / 16.2 | 5.3 / 16.2 |
| Heap with all of the document laid out (MB) | 7.1 / 26.7 | 7.1 / 26.6 |

No number moved by more than the two runs of one build differ. A step
of the caret is 0.5 ms with its frame, in 9 KB and in 1.1 MB: it makes
the map of the caret's block (one parse of the lines of that block) and
the quads of the selection, not the quads of the page. The first form
of the step made the quads of the page too and was 1.2 ms. The 20 ms
that the app's CPU number is higher in the long document is inside
what the two base runs of the row above it differ by on a busy Mac; the
launch runs no code of this change.

## Return, and the empty line that it makes (2026-11-25)

Each block has the number of empty lines after it that show, the
layout gives each a line, and Return is a call that knows its block.
The number is in two bytes that a block had spare, so a block is no
larger. `app.py`, short / long, five launches for each number, the
base built from its commit on the same day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 599 / 557 | 54 / 100 | 510 / 780 |
| change | 603 / 587 | 60 / 107 | 470 / 780 |
| change | 629 / 543 | 61 / 107 | 510 / 770 |
| base | 534 / 532 | 64 / 109 | 450 / 770 |

`core.py`, short / long, the base and the change, two runs each in
turns (base, change, change, base):

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 49, 49 / 60, 62 | 48, 49 / 63, 60 |
| Scroll frame, glyphs ready (CPU ms) | 0.28, 0.29 / 0.38, 0.35 | 0.28, 0.30 / 0.34, 0.34 |
| A typed character in the middle of the text (CPU ms) | 1.1, 1.0 / 1.5, 1.3 | 1.1, 1.1 / 1.3, 1.4 |
| A typed character at the end of the text (CPU ms) | 1.1, 1.0 / 2.8, 2.7 | 1.0, 0.8 / 2.6, 2.4 |
| A typed character at a caret (CPU ms) | 1.2, 1.2 / 1.8, 1.4 | 1.3, 1.0 / 1.3, 1.8 |
| A step of the caret to the left or to the right (CPU ms) | 0.32, 0.34 / 0.39, 0.32 | 0.34, 0.28 / 0.30, 0.33 |
| Heap at the first frame (MB) | 5.3 / 16.1 | 5.3 / 16.1 |
| Heap with all of the document laid out (MB) | 7.1, 7.2 / 26.7, 26.6 | 7.2, 7.1 / 26.6, 26.6 |

No number moved by more than the two runs of one build differ. The
parse counts the empty lines after each block with one more read of
the lines of the block (to find where they end): that is in the first
frame, which did not move. The memory of the app is what the two base
runs differ by (54 to 64 MB). The walk of the caret before the runs
now also presses Return, types, and deletes, and stops when the text
is not the text of before.

## The bullet of a list item as a circle (2026-11-25)

The bullet is a record of its box and no paragraph of one character,
and the check box of a task has its height from the font. `app.py`,
short / long, five launches for each number, the base built from its
commit on the same day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 595 / 598 | 51 / 96 | 500 / 740 |
| change | 593 / 587 | 51 / 94 | 490 / 740 |
| change | 602 / 605 | 51 / 97 | 490 / 740 |
| base | 613 / 653 | 50 / 97 | 500 / 770 |

`core.py`, short / long, the base and the change, two runs each in
turns (base, change, change, base):

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 64, 61 / 80, 80 | 61, 63 / 79, 77 |
| Scroll frame, new glyphs (CPU ms) | 0.63, 0.61 / 0.47, 0.48 | 0.57, 0.58 / 0.48, 0.50 |
| Scroll frame, glyphs ready (CPU ms) | 0.34, 0.33 / 0.41, 0.43 | 0.35, 0.42 / 0.42, 0.40 |
| A typed character in the middle of the text (CPU ms) | 1.2, 1.2 / 1.4, 1.7 | 1.2, 1.4 / 1.6, 1.5 |
| Heap at the first frame (MB) | 5.3 / 16.2 | 5.3 / 16.1 |
| Heap with all of the document laid out (MB) | 7.1, 7.2 / 26.6 | 7.0 / 26.2 |

No time moved. The heap with all of the long document laid out is
0.4 MB lower: a bullet was a paragraph record and a line record with a
shaped line, and is one record of its box now. A first run of this
benchmark showed 40 ms more for a launch of the change; two reviewer
agents had started in the middle of it. This run had the Mac to
itself.

## A caret after a space at the end of a text (2026-11-25)

The caret knows the spaces of the source before it that the text has
not. Nothing of it runs before a key. `app.py`, short / long, five
launches for each number, the base built from its commit on the same
day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 644 / 667 | 53 / 100 | 530 / 800 |
| change | 639 / 613 | 53 / 102 | 510 / 830 |
| change | 630 / 624 | 58 / 103 | 580 / 850 |
| base | 627 / 628 | 53 / 96 | 510 / 760 |

`core.py`, short / long, the base and the change, two runs each in
turns (base, change, change, base):

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 64, 68 / 80, 95 | 66, 66 / 82, 79 |
| A typed character in the middle of the text (CPU ms) | 1.2, 1.5 / 1.5, 1.6 | 1.1, 1.3 / 1.6, 1.7 |
| A typed character at the end of the text (CPU ms) | 1.4, 1.5 / 2.7, 3.3 | 1.3, 1.3 / 3.9, 3.5 |
| A typed character at a caret (CPU ms) | 1.9, 1.7 / 1.8, 2.1 | 1.5, 1.4 / 2.2, 2.2 |
| A step of the caret to the left or to the right (CPU ms) | 0.39, 0.43 / 0.37, 0.50 | 0.37, 0.34 / 0.49, 0.49 |
| Heap at the first frame (MB) | 5.3 / 16.1 | 5.3 / 16.1 |
| Heap with all of the document laid out (MB) | 7.2, 7.0 / 26.2 | 7.2, 7.0 / 26.2 |

No number moved by more than the two runs of one build differ (the
character at the end of the long text is 2.7 and 3.3 for the base and
3.9 and 3.5 for the change; unit tests of another branch ran on the
Mac for some seconds of this run). The walk of the caret before the
runs types two spaces at the end of a paragraph and goes back over
them.

## A selection that goes, and the delete keys (2026-11-25)

A delete is a move of the caret with the selection and then one edit of
a range of the source. The parser says where the marks of the styles
are, only for the parse that makes the map of one block; the map of
the block of the caret keeps them. Nothing of it runs before a key.
`app.py`, short / long, five launches for each number, the base built
from its commit on the same day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 592 / 540 | 53 / 99 | 480 / 680 |
| change | 620 / 613 | 52 / 100 | 490 / 740 |
| change | 620 / 613 | 52 / 99 | 500 / 750 |
| base | 625 / 639 | 53 / 98 | 500 / 760 |

`core.py`, short / long, the base and the change, three runs each in
turns (base, change, change, base, change, base):

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 68, 55, 63 / 83, 84, 89 | 68, 69, 69 / 87, 82, 81 |
| A typed character in the middle of the text (CPU ms) | 1.09, 0.98, 1.00 / 1.62, 1.32, 1.33 | 0.83, 1.49, 1.04 / 1.36, 1.13, 1.34 |
| A typed character at the end of the text (CPU ms) | 0.78, 0.96, 0.88 / 2.08, 1.79, 1.91 | 0.89, 1.38, 0.90 / 1.97, 1.84, 1.99 |
| A typed character at a caret (CPU ms) | 1.11, 1.20, 1.09 / 1.38, 1.24, 1.30 | 1.06, 1.66, 1.25 / 1.61, 1.22, 1.49 |
| A step of the caret to the left or to the right (CPU ms) | 0.28, 0.49, 0.35 / 0.42, 0.34, 0.45 | 0.27, 0.58, 0.40 / 0.41, 0.29, 0.42 |
| Heap at the first frame (MB) | 5.3 / 16.1 | 5.3 / 16.1 |
| Heap with all of the document laid out (MB) | 7.0 / 26.1, 26.2 | 7.0 / 26.1, 26.2 |

The Mac was not quiet: another session built and measured on it, with
a load of 6 to 12 through these runs (and 20 to 100 through a first
set, which is not here). So the runs of one build differ by as much as
the two builds do. The launch, the memory, and the heap are the same.
The median of a typed character at a caret is 1.25 / 1.49 against
1.11 / 1.30: this can be the marks that the map of the caret's block
keeps now, or the load (the second run of the change is the high one
in each row of the short document, also in the rows that the change
has no part in). To measure again on a quiet Mac. The time of a
delete key has no number yet: the benchmark does deletes to check
them, not to time them.

## The marks at the caret (2026-11-25)

The marks of the element that the caret is in show as text. A parse
looks at each mark only while a caret is there, and a block is made
again only when the caret goes into an element or out of it. `app.py`,
short / long, five launches for each number, the base (the delete
keys) built from its commit on the same day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 575 / 577 | 53 / 96 | 480 / 730 |
| change | 577 / 578 | 53 / 99 | 480 / 720 |
| change | 582 / 604 | 53 / 99 | 490 / 730 |
| base | 603 / 628 | 53 / 99 | 480 / 750 |

`core.py`, short / long, the base and the change, two runs each in
turns (base, change, change, base):

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 57, 60 / 80, 84 | 66, 60 / 86, 73 |
| A typed character in the middle of the text (CPU ms) | 1.08, 1.37 / 1.52, 1.60 | 1.15, 1.24 / 1.50, 1.51 |
| A typed character at the end of the text (CPU ms) | 1.27, 1.32 / 2.77, 3.72 | 1.20, 1.34 / 3.45, 2.82 |
| A typed character at a caret (CPU ms) | 1.57, 1.59 / 2.02, 2.14 | 1.41, 1.70 / 1.81, 1.72 |
| A step of the caret to the left or to the right (CPU ms) | 0.40, 0.43 / 0.52, 0.47 | 0.35, 0.36 / 0.40, 0.35 |
| Heap at the first frame (MB) | 5.3 / 16.1 | 5.3 / 16.1 |
| Heap with all of the document laid out (MB) | 7.0, 7.2 / 26.2, 26.1 | 7.0 / 26.2 |

No number moved by more than the two runs of one build differ. The Mac
was quiet for the runs of the change (a load of 3 to 4) and had more
load for the first and the last one of the base (8, and 30 at the end
of the last launch set). The steps of the caret in the benchmark go
through the styled text of the document, so they have the changes of
the marks in them; the walk before the runs also selects and steps
back at each place.

## The mark of a heading at the caret (2026-11-25)

The "#" of a heading shows for a caret in its line. The parser gives
the lines of the text of a heading only to a parse that notes the
marks. `app.py`, short / long, five launches for each number, the base
(the marks at the caret) built from its commit on the same day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 593 / 603 | 54 / 96 | 480 / 730 |
| change | 522 / 598 | 53 / 100 | 460 / 730 |
| change | 591 / 608 | 53 / 100 | 480 / 740 |
| base | 578 / 597 | 53 / 101 | 490 / 730 |

`core.py`, short / long, two runs each in turns (base, change, change,
base):

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 56, 58 / 76, 74 | 59, 59 / 78, 74 |
| A typed character in the middle of the text (CPU ms) | 1.17, 1.36 / 1.55, 1.60 | 1.31, 1.31 / 1.53, 1.52 |
| A typed character at the end of the text (CPU ms) | 0.92, 1.51 / 3.49, 2.89 | 1.43, 1.11 / 2.99, 3.47 |
| A typed character at a caret (CPU ms) | 1.11, 1.94 / 2.04, 2.04 | 1.84, 1.54 / 2.02, 2.02 |
| A step of the caret to the left or to the right (CPU ms) | 0.35, 0.43 / 0.35, 0.48 | 0.44, 0.36 / 0.41, 0.37 |
| Heap with all of the document laid out (MB) | 7.0 / 26.1 | 7.0 / 26.0, 26.1 |

No number moved by more than the two runs of one build differ. The
Mac had other work for some minutes of the launch sets (a load of 38
at the end of the first set of the change, 18 and 10 after the next
two). The measure was of the form that looked for the "#" back from
the first text; the form that has the lines from the parser came
after it and does less work for each heading.

## The mark of a list item and of a quote at the caret (2026-11-25)

The mark of a block shows before its text for a caret in the block.
The parser gives the lines of paragraphs too, to a parse that notes
marks; a block has one flag more. `app.py`, short / long, five launches
for each number, the base (the mark of a heading) built from its commit
on the same day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 611 / 626 | 62 / 108 | 480 / 730 |
| change | 600 / 608 | 62 / 108 | 480 / 710 |
| change | 602 / 610 | 62 / 107 | 480 / 720 |
| base | 595 / 631 | 62 / 108 | 470 / 730 |

`core.py`, short / long, two runs each in turns (base, change, change,
base):

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 44, 62 / 76, 69 | 64, 58 / 75, 75 |
| A typed character in the middle of the text (CPU ms) | 1.11, 1.33 / 1.40, 1.45 | 1.22, 1.15 / 1.47, 1.36 |
| A typed character at the end of the text (CPU ms) | 1.27, 1.40 / 2.56, 2.85 | 1.29, 1.07 / 2.42, 2.42 |
| A typed character at a caret (CPU ms) | 1.65, 1.60 / 1.33, 1.80 | 1.64, 1.77 / 1.75, 1.83 |
| A step of the caret to the left or to the right (CPU ms) | 0.38, 0.34 / 0.39, 0.40 | 0.35, 0.37 / 0.32, 0.43 |
| Heap with all of the document laid out (MB) | 7.1, 7.0 / 26.2 | 7.0 / 26.3, 26.4 |

No number moved by more than the two runs of one build differ, but the
heap of the long document: 0.1 to 0.2 MB more, which is the flag in
each of its 15 000 blocks. The memory of the app process is 62 / 108 MB
for the two builds in this set, and was 53 / 100 in the sets of the
morning: the two builds moved together, so it is the state of the Mac
(the same jump is in the section of the key that lays out its block).
The load was 4 to 9.

## The frame for a key does not wait for the refresh (2026-11-25)

A key asked for a frame at the next refresh of the display, so the
reader saw it up to one refresh later. The frame is now drawn at once
on the queue of the render loop, when no frame was drawn in the last
refresh and no scroll is in progress. The view also sets the caret, the
check boxes, and the pointer only when the layout or the page area
changed, not after each key. The core is the same, so `core.py` did not
run.

The time from a key to its frame has no program in `bench/` yet (see
Open work in `AGENTS.md`). It was measured with a build that has time
stamps in `keyDown` and around the draw of the frame: 200 keys, 50 ms
apart, at a caret in the middle of the text, on a 60 Hz display, from
the time of the key event to the frame handed to the display system,
the median and the slowest of each set, in ms:

| | Short document | Long document (1 MB) |
| --- | --- | --- |
| Base | 11.9 / 18.2 | not recorded |
| Change | 3.4 / 5.4 | 4.0 / 9.1 |

The CPU of the app process for each key, measured from outside for the
same keys, was 5.6 ms (short) and 6.5 ms (long) with the change.

`app.py`, short / long, five launches for each number, the base (the
mark of a list item) built from its commit on the same day, in the
order that they ran:

| Order | Launch to the first frame (ms) |
| --- | --- |
| change | 623 / 598 |
| base | 614 / 612 |
| base | 638 / 620 |
| change | 589 / 580 |
| base | 617 / 620 |
| change | 611 / 586 |

Memory and CPU of a set before it, with the same build of the change:
65 / 110 MB and 490 / 800 ms, against 64 / 108 MB and 470 to 510 / 790
to 810 ms for the base. No number of a launch moved by more than the
runs of one build differ. The load was 4 to 5.

## Undo and Redo (2026-11-25)

Each change of the reader is a step of a history in the core: a copy of
the bytes that went and that came, and the caret and the selection of
its group. A typed character adds a step of one byte. The walk of
`bench.m` now takes back each of its changes (some thousands of
deletes, typed text, Ctrl+T) and checks the first source byte for byte,
then makes them again and takes them back again.

`app.py`, short / long, five launches for each number, the base (the
frame for a key) built from its commit on the same day:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 619 / 611 | 65 / 111 | 490 / 800 |
| change | 603 / 598 | 65 / 110 | 480 / 790 |
| change | 612 / 603 | 65 / 112 | 490 / 780 |
| base | 598 / 613 | 65 / 114 | 480 / 800 |

`core.py`, short / long, in turns (base, change, change, base):

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 56, 58 / 75, 75 | 62, 62 / 78, 74 |
| A typed character in the middle of the text (CPU ms) | 1.17, 1.26 / 1.31, 1.53 | 1.28, 1.18 / 1.67, 1.41 |
| A typed character at the end of the text (CPU ms) | 1.33, 1.37 / 3.35, 2.82 | 1.27, 1.26 / 2.90, 3.77 |
| A typed character at a caret (CPU ms) | 1.71, 1.77 / 1.78, 2.12 | 1.50, 1.35 / 1.66, 1.97 |
| A step of the caret to the left or to the right (CPU ms) | 0.38, 0.37 / 0.35, 0.49 | 0.39, 0.41 / 0.42, 0.38 |
| Heap with all of the document laid out (MB) | 7.0 / 26.3, 26.4 | 7.0 / 26.4 |

No number moved by more than the two runs of one build differ. The load
was 2 to 7.

## Control-T keeps each space (2026-11-26)

The rule runs only for Control-T: no launch, scroll, or typing path
calls it. Two sets, each in turns (base, change, change, base), the
base (Undo and Redo) built from its commit on the same day.

The first set, `core.py` only, with a load of 5 to 9 from other work on
the Mac, short / long:

| | Base | Change |
| --- | --- | --- |
| A typed character at the end of the text (CPU ms) | 1.14, 1.33 / 3.48, 3.16 | 1.20, 1.37 / 2.02, 2.32 |
| A typed character at a caret (CPU ms) | 1.49, 1.51 / 2.04, 2.06 | 1.53, 1.57 / 1.59, 1.32 |

Those two rows of the long document were lower for the change by more
than the two runs of one build differ. The change does not run there,
so the set was made again with a lower load (2 to 4.5):

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 72, 56 / 79, 80 | 69, 65 / 82, 87 |
| A typed character in the middle of the text (CPU ms) | 1.25, 1.12 / 1.40, 1.55 | 1.08, 1.24 / 1.49, 1.54 |
| A typed character at the end of the text (CPU ms) | 1.29, 0.92 / 2.64, 2.88 | 1.37, 1.47 / 3.25, 2.81 |
| A typed character at a caret (CPU ms) | 1.31, 1.27 / 1.58, 1.94 | 1.57, 1.72 / 2.03, 2.01 |
| A step of the caret to the left or to the right (CPU ms) | 0.41, 0.39 / 0.36, 0.44 | 0.35, 0.45 / 0.42, 0.43 |
| Heap with all of the document laid out (MB) | 7.2, 7.0 / 26.5, 26.4 | 7.0, 7.2 / 26.3, 26.4 |

In this set the rows of the end of the text and of the middle overlap
between the builds, and a typed character at a caret is higher for the
change in both documents (short 1.57, 1.72 against 1.27, 1.31; long
2.01, 2.03 against 1.58, 1.94). So the two rows went down for the change
in the first set and up in the second: the change does not run there
(only Control-T calls the rule), and the gaps are the spread of this Mac
under load. `app.py`, short / long, five launches for each number, in the
order that they ran:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 636 / 616 | 51 / 97 | 510 / 750 |
| change | 592 / 602 | 52 / 100 | 500 / 720 |
| change | 604 / 573 | 51 / 99 | 480 / 730 |
| base | 610 / 653 | 52 / 94 | 480 / 760 |

The launches of the change were 20 to 50 ms earlier in this set. No
code of a launch changed, so that is the spread of launches at this
load.

## List marks as in other Markdown editors (2026-11-26)

The new work runs at the caret in a list item: a parse of the blocks
around a line that is only a list mark when the caret comes or goes, and
a look for a new list after a typed space. No launch or scroll path
runs it. `core.py`, short / long, in turns (base, change, change, base),
with a load of 2 to 4:

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 61, 62 / 74, 73 | 61, 57 / 73, 72 |
| A typed character in the middle of the text (CPU ms) | 0.99, 1.13 / 1.42, 1.41 | 0.95, 1.08 / 1.34, 1.27 |
| A typed character at the end of the text (CPU ms) | 1.19, 1.39 / 2.76, 3.13 | 0.94, 1.30 / 3.44, 2.86 |
| A typed character at a caret (CPU ms) | 1.73, 1.75 / 2.00, 1.97 | 1.65, 1.68 / 1.94, 1.65 |
| A step of the caret to the left or to the right (CPU ms) | 0.34, 0.36 / 0.36, 0.35 | 0.38, 0.34 / 0.36, 0.30 |
| Heap with all of the document laid out (MB) | 7.0 / 26.3, 26.3 | 7.0 / 26.3, 26.4 |

Each row overlaps between the two builds. `app.py`, short / long, five
launches each, in the order that they ran (a load of 13 at the start,
3.5 at the end):

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 566 / 597 | 60 / 108 | 490 / 790 |
| change | 576 / 570 | 60 / 106 | 490 / 770 |
| change | 576 / 540 | 60 / 108 | 480 / 770 |
| base | 624 / 644 | 60 / 107 | 510 / 820 |

The second run of the base was the slowest of the set at a lower load;
no code of a launch changed, so that is the spread of the Mac.
## The outline of native Edit Mode from the core (2026-11-26)

With the outline open, native Edit Mode got all of the text after each
key and parsed it again for the outline (`MarkdownTOC.parse`). The core
now gives its headings (`mdcore_outline`). The parse of the text for the
outline, in a release build of the tests, and the call of the core in
the same document, the fastest of five and of fifty runs:

| Document | `MarkdownTOC.parse` | `mdcore_outline` |
| --- | --- | --- |
| 1 MB fixture (3,456 headings) | 91 to 92 ms | 0.24 ms |
| short.md (8 KB) | 0.7 ms | 0.002 ms |

The app with the key hook of the test builds on the hidden display (60
Hz), the 1 MB fixture, the outline open, Edit Mode, 200 keys 50 ms apart,
the CPU of the app process for each key and its memory (`footprint`)
before and after the keys, in the order that they ran:

| Order | CPU for each key (ms) | Memory before / after the keys (MB) |
| --- | --- | --- |
| base | 46.3 | 126 / 148 |
| change | 9.3 | 126 / 145 |
| change | 8.0 | 125 / 126 |
| base | 45.4 | 125 / 149 |

A first set of the same, earlier on the same day: 47.4 and 46.3 for the
base, 8.8 and 10.2 for the change. The memory after the keys grew by 23
to 24 MB for the base and by 1 to 19 MB for the change; two runs are too
few to say more than that it did not grow more.

`core.py`, short / long, in turns (base, change, change, base), with a
load of 1.3 to 2.3:

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 62, 58 / 71, 74 | 59, 57 / 72, 76 |
| A typed character in the middle of the text (CPU ms) | 0.93, 1.22 / 1.37, 1.55 | 1.25, 1.00 / 1.29, 1.46 |
| A typed character at the end of the text (CPU ms) | 1.34, 1.11 / 2.37, 2.43 | 1.48, 1.18 / 2.89, 2.55 |
| A typed character at a caret (CPU ms) | 1.43, 1.42 / 1.83, 1.65 | 1.85, 1.52 / 1.63, 1.77 |
| A step of the caret to the left or to the right (CPU ms) | 0.36, 0.34 / 0.33, 0.41 | 0.42, 0.36 / 0.32, 0.36 |
| Heap with all of the document laid out (MB) | 7.0 / 26.4, 26.4 | 7.0 / 26.3, 26.3 |

The rows overlap but for a typed character at the end of the long text,
which is higher for the change in both runs (2.89, 2.55 against 2.37,
2.43). The change adds no work to a typed character in the core but
the check for front matter in each edit, which reads the first line of
the source (and the front matter, when there is one): the outline is
read only when the app asks. So this is noted, not explained. `app.py`, short / long, five launches each:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 575 / 557 | 64 / 112 | 500 / 750 |
| change | 575 / 558 | 64 / 108 | 470 / 760 |
| change | 572 / 560 | 64 / 112 | 480 / 750 |
| base | 581 / 551 | 64 / 113 | 500 / 770 |

The outline of a document that opens did not change: it still comes
from `MarkdownTOC.parse` (see Open work).

## The caret at its place after Up from a list mark (2026-11-26)

One look for the place of the caret after the parse around a line that
is only a list mark: no launch, scroll, or typing path of the benchmark
runs it. `core.py`, short / long, in turns (base, change, change, base),
with a load of 1.6 to 4:

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 62, 63 / 72, 71 | 59, 61 / 74, 75 |
| A typed character in the middle of the text (CPU ms) | 1.30, 1.16 / 1.04, 1.38 | 1.10, 1.24 / 1.67, 1.43 |
| A typed character at the end of the text (CPU ms) | 1.19, 1.09 / 2.04, 3.48 | 1.14, 1.37 / 2.65, 2.89 |
| A typed character at a caret (CPU ms) | 1.91, 1.28 / 1.62, 1.96 | 1.52, 1.54 / 1.79, 1.94 |
| A step of the caret to the left or to the right (CPU ms) | 0.47, 0.39 / 0.44, 0.48 | 0.41, 0.34 / 0.42, 0.39 |
| Heap with all of the document laid out (MB) | 7.1, 7.0 / 26.4 | 7.1, 7.0 / 26.4 |

The rows overlap but for a typed character in the middle of the long
text, where the two runs of the change (1.67, 1.43) are above the two of
the base (1.04, 1.38); the change is not on that path. `app.py`, short /
long, five launches each, in the order that they ran:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 593 / 632 | 60 / 107 | 520 / 830 |
| change | 583 / 559 | 60 / 108 | 500 / 770 |
| change | 552 / 622 | 60 / 107 | 480 / 830 |
| base | 637 / 633 | 60 / 107 | 530 / 830 |

The launches of the base were slower in this set; no code of a launch
changed, so that is the spread of the Mac (other apps were in use).

## A caret when Edit Mode starts (2026-11-26)

One new call of the core puts the first caret of Edit Mode, and the
host calls it one time when the mode starts: no launch, scroll, or
typing path of the benchmark runs it. `core.py`, short / long, the two
runs of each in the order base, change, change, base (the runs of
another change were around them), with a load of 1.8 to 4.9:

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 60, 62 / 75, 74 | 57, 56 / 71, 76 |
| A typed character in the middle of the text (CPU ms) | 1.16, 1.23 / 1.33, 1.28 | 1.02, 1.20 / 1.37, 1.46 |
| A typed character at the end of the text (CPU ms) | 0.84, 1.18 / 2.42, 2.25 | 1.34, 1.29 / 2.99, 2.87 |
| A typed character at a caret (CPU ms) | 1.10, 1.32 / 1.63, 1.48 | 1.67, 1.75 / 1.59, 1.85 |
| A step of the caret to the left or to the right (CPU ms) | 0.40, 0.33 / 0.33, 0.36 | 0.35, 0.31 / 0.36, 0.34 |
| Heap with all of the document laid out (MB) | 7.0, 7.0 / 26.4, 26.4 | 7.0, 7.0 / 26.3, 26.3 |

The rows overlap but for three. The first frame of the short document:
both runs of the change (57, 56) are below both of the base (60, 62).
A typed character in the long document, in the middle and at the end:
both runs of the change (1.37, 1.46 and 2.99, 2.87) are above both of
the base (1.33, 1.28 and 2.42, 2.25). The change is on none of these
paths (the program of the benchmark got one more check before its
measures, in a document of its own), and the rows of the day before
have this spread too. `app.py`, short / long, five launches each, in
the order that they ran:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 560 / 582 | 61 / 95 | 470 / 600 |
| change | 576 / 578 | 61 / 95 | 460 / 600 |
| change | 556 / 579 | 61 / 94 | 460 / 610 |
| base | 565 / 588 | 61 / 95 | 470 / 600 |

The sets overlap.

## The caret as high as the text of its line (2026-11-26)

The bar of the caret takes the height of the font of its line, where it
took the height of the line: one look for the metrics of a font where
the caret is drawn and where the host asks for its rectangle. `core.py`,
short / long, the two runs of each in the order base, change, change,
base (the runs of another change were between them), with a load of 1.8
to 4.9:

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 60, 62 / 75, 74 | 61, 59 / 74, 74 |
| A typed character in the middle of the text (CPU ms) | 1.16, 1.23 / 1.33, 1.28 | 1.27, 1.04 / 1.23, 1.35 |
| A typed character at the end of the text (CPU ms) | 0.84, 1.18 / 2.42, 2.25 | 1.42, 0.86 / 2.74, 2.20 |
| A typed character at a caret (CPU ms) | 1.10, 1.32 / 1.63, 1.48 | 1.77, 1.21 / 1.47, 1.53 |
| A step of the caret to the left or to the right (CPU ms) | 0.40, 0.33 / 0.33, 0.36 | 0.37, 0.36 / 0.33, 0.34 |
| Heap with all of the document laid out (MB) | 7.0, 7.0 / 26.4, 26.4 | 7.0, 7.0 / 26.4, 26.3 |

The rows overlap. `app.py`, short / long, five launches each, in the
order that they ran:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 560 / 582 | 61 / 95 | 470 / 600 |
| change | 590 / 590 | 61 / 95 | 480 / 610 |
| change | 553 / 593 | 61 / 95 | 450 / 620 |
| base | 565 / 588 | 61 / 95 | 470 / 600 |

The benchmark opens the document in Read mode, which has no caret, so
no code of the change runs in it, and the sets show none. A set of an
earlier commit of this change showed 12 MB more memory one time (69 /
103 against 57 / 91, with a load of 4.9 at its start) and its second
set did not; these sets of the final code do not show it.

## A code block that is typed (2026-11-26)

The rules for a fence that a reader types: one look at the block of the
caret when a command of the reader starts and one when it ends, which
stop at once for a caret that is not in code in a fence. `core.py`,
short / long, in turns (base, change, change, base), with a load of 1.4
to 2.9:

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 62, 59 / 75, 79 | 61, 63 / 74, 76 |
| A typed character in the middle of the text (CPU ms) | 1.18, 1.23 / 1.59, 1.57 | 1.15, 1.24 / 1.61, 1.53 |
| A typed character at the end of the text (CPU ms) | 1.41, 1.39 / 3.79, 3.71 | 1.40, 1.40 / 3.73, 3.76 |
| A typed character at a caret (CPU ms) | 1.82, 1.84 / 2.01, 2.04 | 1.84, 1.86 / 2.00, 2.00 |
| A step of the caret to the left or to the right (CPU ms) | 0.38, 0.38 / 0.38, 0.35 | 0.40, 0.43 / 0.37, 0.36 |
| Heap with all of the document laid out (MB) | 7.0, 7.0 / 26.3, 26.4 | 7.0, 7.0 / 26.3, 26.3 |

The rows overlap but for a step of the caret in the short document,
where the two runs of the change (0.40, 0.43) are above the two of the
base (0.38, 0.38); a step of the caret is no command that changes the
source, so the new rules do not run in it. `app.py`, short / long, five
launches each, in the order that they ran:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 541 / 546 | 61 / 95 | 410 / 550 |
| change | 544 / 546 | 61 / 96 | 420 / 550 |
| change | 531 / 549 | 61 / 92 | 420 / 550 |
| base | 535 / 553 | 61 / 90 | 420 / 560 |

The sets overlap.

## The first outline from the core (2026-11-27)

In native mode the app made the first outline of a document with a
second parse of all of the text by its own parser, off the main thread
for a document of more than 64 KB. The outline now comes from the core,
which has the headings from its parse. `bench/core.py` was not run: the
core did not change. `app.py`, short / long, five launches each, two
runs of four sets in the order that they ran (the load at the start of
each set is in the last column):

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) | Load |
| --- | --- | --- | --- | --- |
| base | 565 / 567 | 55 / 90 | 500 / 680 | 5.9 |
| change | 581 / 589 | 55 / 80 | 490 / 580 | 3.6 |
| change | 573 / 585 | 55 / 79 | 480 / 560 | 3.6 |
| base | 550 / 567 | 55 / 90 | 480 / 680 | 3.4 |
| change | 558 / 585 | 55 / 79 | 500 / 570 | 2.7 |
| base | 657 / 648 | 55 / 85 | 550 / 730 | 3.2 |
| base | 640 / 624 | 55 / 89 | 510 / 710 | 5.2 |
| change | 622 / 623 | 54 / 79 | 520 / 620 | 4.5 |

For the long document (1.1 MB), the CPU of the app is 60 to 160 ms less
in each set of the change than in each set of the base (560 to 620
against 680 to 730), and the memory 5 to 11 MB less (79 to 80 against
85 to 90): the second parse and its tree are gone. The short document
shows no difference in CPU or memory. The launch times are not clear: in
the first run the change is about 20 ms above the base in both sets, in
the second run it is below it (the base was 60 to 100 ms slower there,
with other work on the Mac). No code before the first frame got more
work (the outline is set after the frame that the benchmark reads), so
the first run is taken for the spread of the Mac, but the numbers do not
prove it.

## The corners of the card of a code block (2026-11-27)

One number of the card of a code block changed: the radius of its
corners, 16 pt where it was 8. `core.py`, short / long, in turns (base,
change, change, base), with a load of 2.0 to 3.1:

| | Base | Change |
| --- | --- | --- |
| First frame (ms) | 58, 68 / 73, 80 | 63, 64 / 73, 77 |
| Scroll frame, new glyphs (CPU ms) | 0.53, 0.46 / 0.49, 0.44 | 0.55, 0.61 / 0.50, 0.49 |
| Scroll frame, glyphs ready (CPU ms) | 0.34, 0.38 / 0.40, 0.40 | 0.30, 0.33 / 0.41, 0.40 |
| A typed character at a caret (CPU ms) | 1.77, 1.51 / 1.97, 1.89 | 1.76, 1.86 / 1.85, 1.96 |
| Heap with all of the document laid out (MB) | 7.0, 7.0 / 26.4, 26.4 | 7.0, 7.0 / 26.3, 26.3 |

A scroll frame with new glyphs in the short document is above the base
in both runs of the change (0.55, 0.61 against 0.53, 0.46), and with the
glyphs ready it is below in both (0.30, 0.33 against 0.34, 0.38); the
other rows overlap. `app.py`, short / long, five launches each, in the
order that they ran:

| Order | Launch to the first frame (ms) | Memory (MB) | CPU (ms) |
| --- | --- | --- | --- |
| base | 587 / 577 | 52 / 86 | 480 / 630 |
| change | 590 / 597 | 52 / 86 | 500 / 640 |
| change | 568 / 585 | 52 / 86 | 490 / 640 |
| base | 549 / 563 | 52 / 86 | 470 / 610 |

The CPU of the app is above the base in both sets of the change: 500
and 490 against 480 and 470 ms for the short document, 640 and 640
against 630 and 610 for the long one, so 10 to 30 ms. The launch times
overlap. The change is one constant of a rectangle with round corners,
and the short document has three such cards; no cause for 10 to 30 ms
is known, and the differences are near the spread between the two sets
of the base (10 and 20 ms).

## The method of the benchmark (2026-11-27)

No code of the core changed; the app got a second signpost for the first
frame. What changed is how the numbers are made, after a review of the
method against the benchmarks of a terminal that is known for them. Four
faults, and what stands in their place now:

- **The spread hid the result.** The same build gave 613 and 651 ms of
  launch in one sitting, and most rows of the main table differ by less.
  Now the base and the change run in turns in one run, with the spread
  beside each median and a rank test before a difference counts. Each time has its instructions beside it.
- **The first frame ended too early.** `nativePaint` was written right
  after the draw call, before the commit that sends the frame to the
  window server, and `webPaint` when the page said that it painted. Now
  each renderer has two signposts, the frame drawn and the frame
  committed in the app process; `webPaint` waits for WebKit's next
  presentation update. The committed frame is 10 ms after the drawn one
  for the native renderer and 16 ms for the web one. It is still not the
  moment that the display shows the frame.
- **The long document was the short one 128 times.** Five documents more
  (`corpus.py`), made one time from a fixed seed.
- **Weak numbers.** CPU time had a step of 10 ms, memory was read while
  the GPU driver still held the memory of the first frame, a scroll pass
  gave a mean and one longest frame, and the first frame of the core had
  the start of Metal in it. Now the kernel's own counters, the highest
  memory, the median and the 99th of 100 frames, and the start of the
  system as a number of its own.

The numbers of a row from here on are not the ones of the rows before:
the first frame of the core has no start of the system in it, each case
has a view of its own (so the heap at the end has no typed text and no
Undo history), and the app's memory is read six seconds after the frame.

**The app, the base (`origin/main`) against this change**, 20 launches
each in turns, short / long (load 4 to 10: the Mac was in use):

| | Base | Change |
| --- | --- | --- |
| Launch to the first frame, drawn (ms) | 595 ±18% / 609 ±14% | 584 ±18% / 587 ±20% |
| Launch to the first frame, committed (ms) | no such signpost | 593 / 596 |
| The start of the process to the drawn frame (ms) | 564 / 569 | 553 / 558 |
| CPU, six seconds after the frame (ms) | 455 / 603 | 471 / 583 |
| Instructions then (millions) | 3104 / 5266 | 3098 / 5247 |
| Memory then (MB) | 50.3 / 85.0 | 50.4 / 85.1 |
| Highest memory until then (MB) | 143 / 178 | 143 / 178 |

No difference counts. The instructions of the two builds are 0.2 and
0.4 % apart while the launch times of one build are 14 to 20 % apart: the
second signpost costs nothing. The highest memory is a new number: the
app holds 93 MB more for a moment at launch than it keeps.

**The core against itself**, to see how often the method finds a
difference that is not there: `core.py --base origin/main --documents
all --careful`, the same core two times, ten runs each (load 2 to 4).
Of about 210 compared numbers, six were marked: two times the
instructions of a step of the caret (-1.9 and -2.0 %; the step is 0.7 to
4 million instructions), two heaps of the `paragraph` document (0.2 MB
of 12, when the heap had one decimal place), and two times of that
document with the same instructions. After this run the rules got
tighter: instructions below 2 million are not judged, the heap has two
decimal places, the rank test is exact, and a time that differs with the
same instructions is listed as one to measure again. The first run of
this kind, on a busier Mac, marked two (a time of 2 microseconds, not
judged any more, and the instructions of a copy). So expect a few false
marks in a run of all documents, and measure a marked case again before
it is believed.

This checkout, medians of those ten runs. Times and memory:

| | short | long | prose | cjk | table | paragraph | real |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Parse (ms) | 0.159 | 11.6 | 8.41 | 0.929 | 2.49 | 0.372 | 2.22 |
| First view, fonts and glyphs new (ms) | 11.5 | 10.9 | 11.5 | 111 | 139 | 141 | 11.0 |
| First view, later in the process (ms) | 2.83 | 3.07 | 3.72 | 22.9 | 129 | 127 | 3.75 |
| Scroll frame, new glyphs: mean (CPU ms) | 0.419 | 0.352 | 0.409 | 1.55 | 0.449 | 0.370 | 0.556 |
| Scroll frame, new glyphs: 99 of 100 are below (CPU ms) | 9.47 | 3.98 | 6.62 | 48.1 | 7.88 | 6.04 | 12.8 |
| Scroll frames, new glyphs: above 8.3 ms of CPU | 2 | 2 | 4.50 | 18 | 4.50 | 0 | 11 |
| Scroll frame, glyphs ready: mean (CPU ms) | 0.319 | 0.382 | 0.430 | 0.524 | 0.506 | 0.311 | 0.480 |
| Scroll frame, glyphs ready: 99 of 100 are below (CPU ms) | 2.35 | 4.35 | 6.53 | 10.4 | 7.76 | 3.03 | 8.70 |
| To the end (ms) | 9.38 | 8.81 | 8.98 | 39.0 | 8.72 | 8.37 | 14.2 |
| A new width at the end (ms) | 8.08 | 8.38 | 8.30 | 8.61 | 126 | 127 | 8.35 |
| A typed character at the end of the text (CPU ms) | 0.932 | 1.02 | 0.681 | 0.701 | 4.08 | 1.14 | 0.448 |
| A typed character at a caret (CPU ms) | 1.55 | 1.22 | 1.46 | 1.55 | 133 | 128 | 1.26 |
| All of the document laid out (CPU ms) | 7.62 | 1553 | 1021 | 218 | 271 | 5.73 | 207 |
| Estimated page height against the real one (%) | -0.800 | -0.800 | -1.50 | 31.9 | 0 | 0 | 3.50 |
| Heap at the first frame (MB) | 5.30 | 14.5 | 12.4 | 15.7 | 14.1 | 11 | 6.60 |
| Heap with all of the document laid out (MB) | 6.95 | 23.4 | 21.3 | 45.2 | 15.5 | 12.8 | 11.2 |

The instructions for the same steps (millions). These are the numbers to
compare a later day with, on the same Mac and the same documents; the
times above are of this day:

| | short | long | prose | cjk | table | paragraph | real |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Parse | 1.78 | 218 | 137 | 23.0 | 47.5 | 10.3 | 42.5 |
| Layout of the first view and its frame, fonts and glyphs new | 146 | 111 | 114 | 1369 | 2163 | 2288 | 156 |
| The same in a later view of the process | 39.0 | 36.4 | 47.3 | 250 | 2040 | 2148 | 51.4 |
| Scroll frame, new glyphs: mean | 1.42 | 0.980 | 1.45 | 9.15 | 1.02 | 0.904 | 1.78 |
| Scroll frame, glyphs ready: mean | 0.651 | 0.748 | 0.963 | 1.13 | 0.996 | 0.733 | 1.19 |
| To the end: layout and first frame there | 45.5 | 43.6 | 64.0 | 404 | 34.1 | 12.6 | 109 |
| A new width at the end: layout and frame | 33.7 | 31.8 | 40.1 | 53.8 | 2039 | 2185 | 65.4 |
| A change of the text in its middle: parse, compare, and frame | 29.9 | 15.9 | 14.5 | 12.6 | 2108 | 2149 | 9.75 |
| A typed character in the middle of the text, the view at the end | 3.00 | 4.40 | 4.10 | 4.54 | 58.5 | 10.3 | 3.67 |
| A typed character at the end of the text, the view at the end | 2.14 | 8.43 | 3.81 | 5.45 | 57.8 | 9.81 | 2.74 |
| A typed character at a caret that a click put in the view | 2.71 | 3.07 | 5.75 | 5.69 | 2143 | 2149 | 3.36 |
| A step of the caret to the left or to the right | 0.678 | 0.663 | 0.755 | 0.923 | 5.09 | 3.96 | 0.741 |
| All of the document laid out, by frames through it | 51.9 | 6147 | 6613 | 2639 | 1406 | 65.0 | 1601 |
| CPU for the full run, with what each case makes ready | 1492 | 10949 | 11115 | 14997 | 82519 | 80822 | 5534 |

What the new documents show, which the two old ones could not:

- **One long paragraph and one long table are laid out in one step, each
  time.** The first view of a 60 KB paragraph or a 2,000-row table takes
  127 to 141 ms, a new width the same, and each typed character at a
  caret in it 128 to 133 ms of CPU (2.1 billion instructions, against 3
  to 6 million in the other documents): typing there shows about eight
  characters a second. A 195 KB paragraph took 1.4 s for each of the
  three. This is the first limit of Open work in `AGENTS.md`, with its
  cost.
- **Text of another script.** The first view of the `cjk` document takes
  111 ms when its font is new to the process and 23 ms after that; in the
  first scroll pass 18 of 601 frames are above 8.3 ms and one in 100 is
  above 48 ms (the glyph bitmaps of a screen of new characters); the heap
  is 45 MB for 290 KB of source; and the estimated page height is 32 %
  from the real one, where it is below 4 % for the other documents.
- **New text against repeated text.** With new glyphs, 11 frames of 601
  are late in `real` and 2 in `long`, and a scroll frame of `prose` is
  1.45 million instructions against 0.98 million in `long`: the long
  document is the kind case, as its name in the table of documents says.

## The panel of front matter (2026-11-27)

The native page shows front matter as a panel of keys and values above
the first block. `core.py --base` against the commit below it, all
documents, four runs of each build in turns; `app.py`, ten launches of
each build in turns, for `short`, `long`, and `front`. `front` is new in
`corpus.py` with this change: the short document below front matter of
16 entries, because no document had front matter. The load of the Mac was
2 to 4, so the instructions are what counts.

A document with no front matter costs what it did. In `long`, `prose`,
`cjk`, `table`, `paragraph`, and `real` no number is marked. In `short`
the three typed characters are marked with 1.0, 1.5, and 1.2 % more
instructions (about 2 million each, at the limit below which a number
is not judged); the same case alone, against the base, gave -0.3 to
+0.5 % in four runs.

The first run of this change did not show that. A typed character was 3
to 9 % more instructions in each document, with no front matter in it.
The cause was the compiler and not the work of the panel: the lookup of
a glyph in the cache had one caller, the loop of the glyphs of a frame,
so it was inline there; the panel was a second caller, and the lookup
became a call for each glyph. It is inline by force in the loop now
(`display_part`). The lesson for a later change: a procedure of the
frame loop that gets a second caller can make each frame slower, and the
`type` case shows it in seconds.

With front matter (`front` against the same document in the base, which
hides its front matter):

| | Base | Change | Instructions |
| --- | --- | --- | --- |
| Layout of the first view and its frame, fonts and glyphs new (ms) | 10.2 | 13.4 | +15.9 % |
| The same in a later view of the process (ms) | 2.43 | 2.48 | +2.0 % |
| A new width at the end: layout and frame (ms) | 8.38 | 8.48 | +14.2 % |
| All of the document laid out, by frames through it (CPU ms) | 9.82 | 9.98 | +13.7 % |
| A typed character at the end of the text (CPU ms) | 1.12 | 1.14 | +4.0 % |
| Heap at the first frame (MB) | 5.31 | 6.50 | |
| Heap with all of the document laid out (MB) | 6.78 | 8.18 | |
| App: launch to the drawn frame (ms) | 515 | 517 | +0.9 % (not marked) |
| App: memory six seconds after the frame (MB) | 50.3 | 51.4 | |

The first frame of a new process is 3 ms later: the panel is about 40
texts in two sizes of the font that the page has nowhere else, so their
fonts and glyphs are new. In a later view of the process, with those
made, it is 2 % more instructions. The 1.2 MB of heap is the same thing:
the glyphs of two more sizes in the cache, and the shaped text of the
panel, which the panel keeps (it is laid out one time; see Open work in
`AGENTS.md` for a panel of thousands of rows). A new width makes the
panel again. The typed character is 2 to 4 % more instructions in this
document, of which about 1 % is also in `short`; the rest is not
explained, and a typed character does not make or draw the panel when
the view is at the end. The launch of the app does not show the panel:
its time and its instructions are in the spread of the base.

After this record the text of the panel got the size of the text of the
page (it was 0.92 of it, and a pill 0.95 of that): the two sizes were
two fonts with each glyph made new. `core.py --case open` for `front`
against the base, with each form:

| Size of the panel text / of a pill | First frame, new process: instructions |
| --- | --- |
| 0.92 / 0.95 of it (the record above) | +15.9 % |
| 0.92 / the same | +12.2 % |
| the size of the page / the same (now) | +4.7 % |

What is left is the layout of about 40 texts. The heap at the first
frame is as it was (6.39 MB against 5.29): it is not the fonts, and not
the typesetters of the texts (with those freed after the line breaks it
was 6.45 where it was 6.49); the lines of the texts and their strings
are what the panel keeps.

## Footnotes (2026-11-29)

The native page reads footnotes, and the parser reads them for it
(`pkg/md4c/README.md`). `core.py` with two bases, all documents, four
runs of each build in turns: the commit below (the panel of front
matter), and the first form of this change, which read the footnotes in
a scan of the source before the parse and never was in `main`.
`app.py`, ten launches of each build in turns, the panel build against
this one, for `short`, `long`, and `notes`. `notes` is new in
`corpus.py` with this change: 500 KB of text with a footnote in most
paragraphs (588 definitions at the end, 108 inline ones). `short` has
one footnote, so `long` has 128, and `front` one. The load of the Mac
was 3 to 4, so the times have a wide spread: the instructions are what
to read.

Instructions (millions):

| | Base | The first form | This change | |
| --- | --- | --- | --- | --- |
| Parse, `short` | 1.83 | 2.95 | 1.86 | +1.6 % |
| Parse, `long` | 219 | 371 | 222 | +1.4 % |
| Parse, `notes` | 62.5 | 132 | 77.0 | +23 % |
| Parse, `prose` (no footnote) | 139 | 142 | 140 | in the spread (2 %) |
| A typed character in the middle of the text, `notes` | 5.11 | 5.04 | 4.92 | -3.7 % |
| A typed character at the end of the text, `notes` | 4.42 | 71.9 | 4.39 | the same |
| A typed character at a caret that a click put in the view, `notes` | 9.69 | 117 | 9.01 | -7.0 % |
| To the end: layout and first frame there, `notes` | 225 | 132 | 128 | -43 % |
| A new width at the end, `notes` | 179 | 86.8 | 86.3 | -52 % |
| All of the document laid out, `notes` | 3935 | 3589 | 3580 | -9.0 % |
| The full run, `long` | 11050 | 12757 | 11093 | +0.4 % |
| The full run, `notes` | 9396 | 11965 | 8394 | -10.7 % |

- **The parse** of a source with footnotes is the work of the parser
  for them: a table of the labels, and a span for each reference. In
  `notes`, with 700 footnotes in 500 KB, that is 23 % (3.57 to 4.57 ms).
  The first form was one more pass of the parser over the source and a
  scan of its lines: 61 to 111 %.
- **The two typed characters that are the same as the base** are in the
  text of a definition at the end of `notes`. In the first form a
  definition was an item of one list with the ones next to it, and a
  change parsed all 588 (16 and 12 times the instructions). A piece
  starts at a definition now.
- **The layout rows of `notes` that are faster** than the base: the
  base lays out the lines of 588 definitions as paragraphs of text with
  their marks, and the change as short blocks with a number.
- **What a document with no footnote pays**: the rows of `prose`,
  `cjk`, `table`, `paragraph`, and `real` are within 3 % of the base in
  instructions, most of them within 1.5 %. Known for it: the parser asks
  at each line if it starts a definition and at each pair of brackets if
  a "^" is before it, and the layout asks at each span if it is the
  number of a footnote. The start of the system is 1.4 to 1.9 % more in
  four documents and 3.5 % less in one.
- **Rows that are more than the base**: the frame after a jump to the
  top of `notes` (+5.0 %), the scroll frames of `notes` and `paragraph`
  (+2.4 to +2.9 % in the mean), a step of the caret in `short` (+2.0 %),
  and the heap of `notes` (8.71 to 8.99 MB at the first frame: the
  footnotes that the document keeps).
- **The copy of all of the text of `long`** is 25 % fewer instructions
  here and was 107 % more in a run before: the instructions are of all
  threads of the process, and work of another thread after the jump to
  the end is in that span or not. With a wait of 0.2 s before the span,
  the two builds were the same (4.13 million, +3.5 %). The row is no
  measure of the copy as it is.

The app, the panel build against this one:

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: the start of the process to the drawn frame (ms) | 595 | 580 | not marked |
| `short`: instructions (millions) / memory (MB) | 3182 / 61.1 | 3174 / 61.2 | -0.2 % |
| `long`: the start of the process to the drawn frame (ms) | 602 | 563 | not marked |
| `long`: instructions (millions) / memory (MB) | 3741 / 83.4 | 3732 / 83.3 | -0.2 % |
| `notes`: the start of the process to the drawn frame (ms) | 603 | 600 | not marked |
| `notes`: instructions (millions) / memory (MB) | 3319 / 65.1 | 3318 / 65.6 | the same |

These are the times from the start of the process. The table of the
main numbers at the top has the same run with the time of the `open`
command in it (639 / 633 ms for `short` / `long`, the base 659 / 669).
No row of the app is marked. The first form was 3.4 % more instructions
and 4 MB more in `long` (the pass over 1.1 MB and a second copy of the
source for it).

Faults that the benchmark and the reviews showed in the first form, and
why it is out: a key next to a footnote parsed all of the source; the
footnote code used the working memory of the thread where no one frees
it (4 MB); and each review round found a source where the scan and the
parser did not agree on what is code, raw HTML, or the target of a
link. With one reader of the source there is no such case. A reviewer
with the task to break this form found two faults, both fixed before
this record: labels with letters that are not ASCII were matched by a
rule of the core that was not the parser's (the parser is the only one
that compares labels now), and 100 000 inline footnotes in each other
took 5 s (each mark is looked at one time now).

The walk of `bench.m` also found a fault of the caret that no test had:
Shift and a step into a reference that shows as its source, and the step
back, did not end where they started.

## The warm-up of the renderer at the start of the app (2026-11-28)

The app starts a thread at its first code that makes a view of the
native renderer with no window, draws one frame of a text with each kind
of block, and throws the view away. In the core only the first start
changed (the runtime and the shared Metal state are made one time for
two threads). `core.py --base origin/main`, `short` / `long`, four runs
in turns at a load of 14: one number of 60 is marked for instructions,
a typed character at a caret in `long` with 1.3 % more (a step of 3
million); each other one is within 1 %, the start of the system too. The
times are of a busy Mac and say nothing. A second run on 2026-11-29,
against `main` with the panel and the footnotes in it, at a load of 5:
no difference that counts, and its numbers are in the table of the main
numbers. The walk of `bench.m` now
starts with two first views that two threads make at the same time. What the warm-up can give, from the core alone (a program of
its own, the first view of the short document after the start of the
system, four runs): 10.8 ms with no warm-up, 6.6 ms after a first view
of the warm-up text; for `prose` 19.0 and 17.1 ms. And the start of the
system (Metal, the shaders, the first font) is 25 ms on the thread that
makes the first view.

`app.py`, base and change in turns. Ten launches, load 3 to 18 (another
session worked), then twenty launches of `short` at a load of 3:

| | Base | Change | |
| --- | --- | --- | --- |
| `short`, ten: the start of the process to the drawn frame (ms) | 500 ±10 % | 476 ±3 % | -4.7 %, not marked |
| `long`, ten: the same (ms) | 497 ±6 % | 484 ±4 % | -2.6 %, not marked |
| `short`, twenty: the same (ms) | 485 ±7 % | 469 ±11 % | -3.3 %, not marked |
| Instructions of the app, `short` / `long` (millions) | 2919 / 3452 | 3035 / 3580 | +4.0 % / +3.7 % |
| CPU of the app, six seconds after the frame (ms) | 453 / 460 | 478 / 487 | marked |
| Memory of the app then (MB) | 60.0 / 82.1 | 63.4 / 85.3 | marked |

The time of all of a launch leans to the change in each run and is
marked in none: it differs by 7 to 11 % from run to run, and the gain
is 3 %. `launch_parts.py` gives the parts, the two builds in turns (the
median, and half of the range of the runs):

| | Base | Change |
| --- | --- | --- |
| `short`, 12 launches: the app's code starts, to the document frame drawn (ms) | 277 ±19 | 263 ±14 |
| the window is made, to the frame drawn (ms) | 208 ±12 | 192 ±8 |
| the render of the document starts, to its frame drawn (ms) | 119 ±7 | 106 ±7 |
| `short`, 14 launches, a second run: the same three (ms) | 275 ±25 / 204 ±17 / 117 ±10 | 266 ±16 / 194 ±11 / 107 ±8 |
| `long`, 10 launches: the same three (ms) | 303 ±23 / 221 ±15 / 129 ±11 | 279 ±19 / 206 ±8 / 120 ±7 |
| The warm-up, start to end (ms) | – | 35 ±4 |
| The end of the warm-up, to the start of the render of the document (ms) | – | 119 ±14 |

The document frame is 9 to 24 ms earlier in each of the nine pairs, and
the ranges of the two builds overlap in each: it is a gain of the size
of one frame, shown by its direction in each run and not by one run.
The form that is in the code (a shorter text for the warm-up, and the
shared state of the renderer made one time for two threads) was
measured at a load of 7 to 8, where each time is longer: from the start
of the render to the drawn frame 179 ±33 to 161 ±31 ms for `short` (14
launches) and 197 ±57 to 175 ±18 ms for `long` (10), and the warm-up
32 ms.
The warm-up is done 119 ms before the render of the document starts, so
the two do not work at the same time.

What it costs: 120 million instructions and 25 ms of CPU, on a thread
that the main thread does not wait for, and 3 MB of memory that stays
(what the text system keeps for the fonts of each heading level, which
a document with fewer levels would not make). The glyph images of the
warm-up view go with that view: each view has its own. A reader with the web
renderer pays none of it: the warm-up runs only with the native one.

Seen with the parts and not looked into here: from the start of the
render of the document to its drawn frame is 106 to 129 ms, and the
core's part of that is about 10 ms.

## Find in the native page (2026-11-29)

The core finds a text in the text that the page shows. `core.py --base
origin/main`, all documents, four runs of each build in turns, at a
load of 3 (the times of that run have a wide spread; the instructions
are what to read); `app.py`, ten launches of each build in turns, for
`short` and `long`. The case `find` is new in `bench.m` with this
change: a search for "the" in all of the text, twenty steps to the next
match, and ten typed characters with the matches on the page. A base
from before Find has no such call, so `bench.m` leaves the case out for
it (the call is a weak symbol), and the CPU of the full run is 3 to 9 %
more instructions in each document for that reason only.

No row that the base has is marked for instructions: a document with no
search pays one test of a flag in the frame and one in a change. The app
has no marked row (3262 and 3785 million instructions for `short` and
`long` in the two builds, and the same memory).

The rows of Find, measured apart (`core.py --case find --case type`,
four runs):

| | `short` | `long` | `prose` | `cjk` | `table` | `notes` |
| --- | --- | --- | --- | --- | --- | --- |
| Matches of "the" | 54 | 6658 | 2851 | 2 | 570 | 1492 |
| A search in all of the text (ms) | 0.08 | 1.40 | 2.06 | 1.69 | 0.39 | 1.07 |
| The same (millions of instructions) | 0.87 | 16.6 | 18.4 | 26.4 | 3.95 | 9.98 |
| A step to the next match (ms) | 0.03 | 0.03 | 0.12 | 0 | 0.02 | 0.06 |
| A typed character, no search (CPU ms) | 0.30 | 0.37 | 0.39 | 0.31 | 3.33 | 0.46 |
| A typed character with the matches on the page (CPU ms) | 0.30 | 1.68 | 2.34 | 0.55 | 3.71 | 1.51 |

- **A search** is one pass over the text of each block, with no layout:
  1.4 to 2.1 ms for 1 MB, on the thread of the call. So there is no
  thread for it. `cjk` is the most instructions for its size: each byte
  of its text is looked at, and a text of letters with three bytes each
  has no short word of the needle to skip.
- **A typed character with a search open** finds all of the matches
  again for the frame after it: 1.3 to 1.9 ms more in the 1 MB
  documents. The form to make it less: only the blocks that changed
  (Open work in `AGENTS.md`).
- **The memory** of a search is its list of matches, 16 bytes each:
  107 KB for the 6658 matches in `long`. A search for one letter that
  is in each word ("e": 82 000 matches in `long`) is 1.3 MB while it is
  open; the list is given back when the search ends. The bounce of a
  match makes no glyph: it draws the glyphs that are there, larger.

Four faults that the measures showed, fixed before this record:

- A needle that is its own start again and again (2000 "a" and a "b"
  in a text of "a") was 0.4 s for one search: the search went back in
  the text after each byte that did not fit. It is one pass now, with
  the table of the needle (a reviewer found it; the pass is 0.5 ms more
  for 1 MB than the short loop was, 1.4 against 0.8 ms).
- A typed character with a search open was 128 to 181 million
  instructions in `table`, against 60 without: the match that the
  reader is at was looked for in the source for each key, which is a
  parse of its block, and the block there is a table of 2000 rows. The
  match keeps its address while no change is in the lines of its block:
  63 million now.
- The bounce sent the display list to the GPU again for each of its
  frames (some hundred KB). It has a list of its own with the few quads
  of the match.
- The first form of this case slept 0.2 s before its span, so that work
  of another thread was not in the instructions of the span (the copy
  row of the footnotes record has that fault). After a sleep the system
  runs the thread slowly for a time: the same instructions took 1.4 or
  4.5 ms from run to run, in all three rows together. The case waits
  with no sleep now, and the times are within 4 %.

## Links, the outline, and the pointer on a link (2026-11-29)

Four changes that are four pull requests, one on the other: links that
open, the outline with the page, the address of a link under the
pointer, and a link in a new tab. They were measured as one, the last
of them against `main`: `core.py --base origin/main`, all documents,
four runs in turns, and `app.py`, ten launches in turns, for `short` and
`long`. The load of the Mac was 7, so the times have a wide spread and
the instructions are what to read.

No row is marked for instructions. The parse is 0.3 % more in `short`
and 0.4 % more in `long`: the target of each link is read with its
entities as characters (`attribute_text`), where it was a copy of the
bytes. Three rows are marked for time only, with the same instructions
(a scroll frame in `cjk`, a typed character in `front`, the start of
the system in `notes`): the load. The app has no marked row (3365 and
3377 million instructions for `short`, 4705 and 4708 for `long`).

What the benchmark does not measure, because no case of it does these:
the question of the pointer (`mdcore_pointer_shape` looks for a link
under each move of the pointer, in a block that has a link: one line
of text), the heading at a height for each step of a scroll
(`mdcore_heading_at`: a count through the blocks above the height), and
the target of a link for a click and for the address under the
pointer. The second, third, and fourth change have no code on a path
that a case measures: they are calls for the host, and code of the app.

## A large document: the parse, a typed character, the glyphs of a frame (2026-11-29)

The maintainer asked if the vectors and the columns of the language
(`core:simd`, `#soa`) give a gain for a document of 5 or 10 MB. A
profile of the 10 MB document came first, and it said where the time
was: about 60 % of the parse was the core's own code around the parser
copy, not the parser; a typed character copied all of the source into
new memory; and a frame looked each glyph up in a hash map. So most of
the gain is from work that is no longer done, and the vectors are a
part of it.

What changed:

- **The parse.** The adapter took text a word at a time (4 million
  calls for 10 MB); text now goes in up to the next white space that
  becomes one space, so text with only single spaces is the piece that
  the parser gives (`space_run_at`, 16 bytes in a step). A
  text was two arrays that grew and were then copied to their exact
  size; it is one piece of memory, made one time from a builder that
  the parser uses again. Two loops read a line to its end or back to
  its start for an answer that its first or last bytes give, which was
  all of the source two more times for a document of long lines
  (`empty_lines`, `end_spaces_line`); each now reads only the bytes
  that give the answer. The count of the lines is one
  pass with vectors (`count_line_ends`), not a search for a CR and then
  a count.
- **A block is 176 bytes** (272 before): a text is two slices, and the
  cells of a table are slices of exact size. A part keeps 59 blocks, in
  12 KB of the system's allocator and not 16 KB.
- **An edit.** The source of an edit was all of the source in new
  memory, which the system gives as new pages for a large size. It is
  made in the memory of the source of before the last edit, with a copy
  of the bytes after the place where the two start to differ
  (`next_source`).
- **A frame.** The glyphs of a line are a `#soa` array that the text
  system fills a run at a time; before, each glyph was copied into a
  record of 32 bytes. The glyph cache is a small table for each font
  with the number of the glyph as its key, in place of a map with a
  struct as its key. The quads of a run get their room one time.
- **The estimated height of code** finds each line break
  (`bytes.index_byte`), in place of a step with a number for each byte.

`core.py --base origin/main` (6ee99887) with all documents and the two
large ones, four runs, the Mac with load (4.1): judge from the
instructions.

| | `long` 1.1 MB | `prose` 1 MB | `prose5` 4.9 MB | `prose10` 9.8 MB |
| --- | --- | --- | --- | --- |
| Parse (ms) | 12.1 → 6.73, -41.9 % | 8.19 → 4.18, -56.8 % | 42.4 → 20.5, -60.4 % | 83.4 → 38.4, -60.4 % |
| A typed character in the middle (CPU ms) | 0.408 → 0.342, -14.0 % | 0.373 → 0.296, -29.1 % | 0.450 → 0.340, -34.2 % | 0.722 → 0.398, -34.8 % |
| A typed character at the end (CPU ms) | 0.983 → 1.14, -9.2 % | 0.569 → 0.672, -28.7 % | 0.912 → 0.624, -28.0 % | 1.00 → 0.427, -53.7 % |
| A typed character at a caret (CPU ms) | 1.18 → 1.10, -24.4 % | 1.62 → 1.68, -21.1 % | 2.87 → 2.24, -18.4 % | 2.54 → 1.20, -38.4 % |
| The first view in a later view of the process (ms) | 3.18 → 2.76, -1.6 % | 3.17 → 3.66, -2.3 % | 4.47 → 4.97, -8.5 % | 5.07 → 4.80, -14.4 % |
| Scroll frame, glyphs ready: mean (CPU ms) | 0.379 → 0.336, -4.5 % | 0.469 → 0.426, -4.0 % | 0.434 → 0.420, -4.3 % | 0.482 → 0.464, -5.4 % |
| CPU for the full run (ms) | 3653 → 3682, -13.0 % | 3006 → 2896, -12.3 % | 8508 → 8279, -15.0 % | 15603 → 14430, -15.4 % |
| Heap with all of the document laid out (MB) | 20.8 → 19.9 | 18.9 → 18.0 | 56.2 → 51.4 | 102 → 92.2 |

Each cell: the base, the change, and the difference of the
instructions. The times of a typed character have a spread of 20 to
40 % in this run, so three of them are higher with fewer instructions.

The other documents, the instructions only: the parse is 43 to 60 %
fewer in each (`short` -42.9 %, `cjk` -52.7 %, `table` -50.7 %,
`paragraph` -46.1 %, `real` -56.6 %, `front` -42.1 %, `notes`
-59.5 %), and a typed character 11 to 48 % fewer. No document has a
number that is marked as higher but the two below.

Two numbers that are higher, and why:

- **The first view of `notes`, with fonts and glyphs new: 23 % more
  instructions, the same time (14.8 and 14.7 ms).** The instructions
  are of all threads of the process, and work of a thread of the system
  that starts with the first view of the process is in the span of the
  parse or in the span after it. The parse is 2 ms shorter, so more of
  that work is in the next span. With a wait of 0.4 s before the two
  spans, the base has 152 million instructions and the change 151.
- **A change of the text in the middle of `prose10`: 3 % more
  instructions** (78 million), the time not marked. Not looked for.

The glyph cache was first a table with a page of 64 glyphs for each
font, which this run has: it was 0.4 MB more heap for `short` and
1.8 MB more for `cjk`, because the glyphs of a font have numbers far
from each other (101 pages for the body font of `notes`). The table
with a key took its place. Three documents again with it, in turns
with the base:

| | `short` | `cjk` | `prose10` |
| --- | --- | --- | --- |
| Heap with all of the document laid out (MB) | 6.85 → 6.71 | 44.5 → 44.1 | 102 → 91.7 |
| A typed character in the middle (instructions) | -16.1 % | -14.9 % | -34.9 % |
| A typed character at a caret (instructions) | -17.3 % | -11.6 % | -38.8 % |
| Scroll frame, glyphs ready: mean (instructions) | -3.5 % | -2.3 % | -3.8 % |

After the review of the change (one path for text with runs of white
space, the rule for the spaces at the end of a text as one loop, room
for the quads of a line one time), four documents again against the
base (a12ce0f4), instructions: the parse -43.1 % / -41.9 % / -59.5 % /
-60.2 % for `short` / `long` / `notes` / `prose10`, a typed character
in the middle -18.1 % / -15.9 % / -33.2 % / -36.8 %, at a caret
-20.1 % / -27.8 % / -20.8 % / -40.4 %, and the heap 6.76 → 6.82 (not
marked) / 20.8 → 19.6 / 11.7 → 11.6 / 102 → 91.8 MB.

After the merge of `main` with Find in the native page (673b8e48), the
same three documents against that base, in turns, instructions: the
parse -43.1 % / -41.9 % / -60.2 % for `short` / `long` / `prose10`, a
typed character in the middle -19.1 % / -16.1 % / -37.4 %, at a caret
-21.2 % / -27.9 % / -40.9 %, the new case of a typed character with the
matches of Find on the page -12.7 % / -3.6 % / -1.5 %, and the heap
6.88 → 6.92 (not marked) / 20.9 → 19.6 / 102 → 91.9 MB. One number is
higher, as before: a change of the text in the middle of `prose10`,
+3.0 % of the instructions. So the numbers of the first runs hold
against the base that the change merges into.

The app with the final form of the change, `app.py` against `main` at
e16423d1, ten launches each in turns: `short` 628 to 594 ms to the drawn
frame (not marked), the same instructions and memory; `long` 650 to
616 ms (not marked), instructions -2.7 %; `prose10` 707 to 639 ms to the
drawn frame and 885 to 811 ms to the committed one (-9.6 % / -8.3 %,
marked), CPU -5.4 %, instructions -10.7 %, memory 154 to 140 MB, the
highest 247 to 233 MB.

The app, `app.py` with Release builds of the base and of this one (the
form before the review), ten
launches each, the native renderer, the Mac with load (4.5):

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: the start of the process to the drawn frame (ms) | 545 | 554 | not marked |
| `short`: instructions (millions) / memory (MB) | 2988 / 62.9 | 2924 / 60.3 | -2.1 % / -4.2 % |
| `long`: the start of the process to the drawn frame (ms) | 530 | 562 | not marked |
| `long`: instructions (millions) / memory (MB) | 3524 / 85.3 | 3340 / 79.4 | -5.2 % / -6.9 % |
| `prose10`: the start of the process to the drawn frame (ms) | 664 | 603 | not marked (-9.2 %) |
| `prose10`: instructions (millions) / memory (MB) | 6724 / 158 | 5786 / 141 | -14.0 % / -10.3 % |

No time of a launch is marked: the spread of the launches was 8 to
16 %. The instructions and the memory are marked for each document.

How the change was checked, beside the unit tests: a program that
parses a file with the core of the base and with this one and compares
each block (its range of the source, its shape, its texts and spans,
its cells) gave the same for 32 files, with the documents of the
corpus, the samples of the repository, and four made for this (CR LF,
CR alone, mixed line ends, and runs of spaces and tabs with marks of
quotes at the ends of lines). Screenshots of the window of the base app
and of this one are the same pixel for pixel in four states of
`samples/full.md`: the top, three pages down, the end, and Edit Mode
with typed text.

A trap of this work: a jump to the end lays out the last part from its
top, so its cost is the number of blocks in the last part. A first
form had 63 blocks in a part, and the jump to the end of `prose5` was
81 % more instructions: the last part had 8 blocks there and 27 in the
base, so the part before it was laid out too. With the same number as
the base (59) the jump costs the same. A number of blocks in a part is
a choice for the speed of a jump, not what fits in a size of memory.

What stays, in the order of what it costs for a large document:

- The parser copy is about half of the parse now (`md_collect_marks`,
  `md_analyze_marks`). The core does not change it.
- A typed character still copies the source after it: half of a
  document for a key in its middle. A source in pieces (a rope) takes
  that away, and is a change of each reader of the source.
- A typed character makes the quads of all that the view keeps (five
  screens) again and sends them in a new buffer of the GPU. Quads that
  are kept for each line, and made again only for the lines that
  changed, are the next step for the cost of a key.
- The records of the layout (`layout.Line`, `Box`) are not columns. Not
  measured: no loop over them was in the profile, because they are
  read for the parts near the view only.

## A large document in two steps (2026-11-29)

A new document of 4 MB or more shows its first 256 KB at once, and a
thread of its own gives the core all of the text right after
(`StagedOpen`, `NativeRendererView.loadRest`). No core code changed, so
there is no `core.py` run: it would measure the same program two times.

`app.py` with Release builds of the base (a12ce0f4) and of this one, ten
launches each in turns, the native renderer. `prose10` and `prose50` are
`prose` of 10 and 50 MB, made for this run and not in the corpus here.

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: launch to the committed frame / the drawn frame (ms) | 620 / 596 | 640 / 616 | not marked (a spread of 14 to 17 %) |
| `short`: instructions (millions) / memory (MB) | 3332 / 63.2 | 3327 / 63.4 | the same |
| `prose10`: launch to the committed frame / the drawn frame (ms) | 877 / 697 | 676 / 640 | -22.9 % marked / -8.1 % not marked |
| `prose10`: instructions (millions) / memory (MB) / highest memory | 8133 / 162 / 256 | 7076 / 181 / 275 | -13.0 % / +11.8 % / +7.4 % |
| `prose50`: launch to the committed frame / the drawn frame (ms) | 3755 / 1122 | 712 / 676 | -81.0 % / -39.8 %, marked |
| `prose50`: CPU to six seconds after the frame (ms) | 3929 | 1680 | -57.3 % |
| `prose50`: instructions (millions) / memory (MB) / highest memory | 66104 / 398 / 617 | 20409 / 407 / 691 | -69.1 % / +2.2 % / +12.0 % |

A run of the first form of the change, before its review, gave the same
within the spread (`prose50`: 3574 / 1107 to 694 / 658 ms).

After the merge of `main` with Find and the links of the native page
(e16423d1), the same run against that base, with the final form of the
change: `short` 671 / 640 to 655 / 625 ms (committed / drawn, not
marked); `prose10` 930 / 749 to 684 / 648 ms (-26.5 % / -13.5 %),
instructions -12.8 %, memory 162 to 180 MB; `prose50` 3649 / 1151 to
721 / 684 ms (-80.2 % / -40.5 %), CPU 3684 to 1651 ms, instructions
-68.2 %, memory 398 to 407 MB, the highest 619 to 691 MB. The numbers of
the first run hold against the base that the change merges into.

What the numbers say:

- **The frame of a 50 MB document is committed 3.0 s sooner** (the signpost is the commit to the window server, not a measure of the screen). In the
  base the frame was drawn after the parse (1.1 s) and committed only
  after the outline of 15,000 headings (2.7 s on the main thread, which
  the pull request for the outline takes to 0.3 s). Now the frame is
  drawn and committed with the first part, and the outline of all of
  the document comes after the load.
- **The instructions of `prose50` are 69 % fewer**, more than the parse
  alone. The outline is made two times now (of the first part, then of
  all), and the second time cost 1.3 s in a profile where the one of the
  base cost 2.7 s; why it is cheaper was not looked for.
- **Memory is a little higher**: 9 to 19 MB at rest and 19 to 74 MB at
  the highest point, in the load, when the text, the first part, and
  the new source are there together.
- A short document opens in one step and shows no difference.

Checked in the running app with `prose50`: the window with the outline
open is the same pixel for pixel as the one of the base at the top,
three pages down, at the end, and after Home, when the load is over;
Edit Mode and typed text right after the window is there give the same
page as in the base. Not checked in the running app: a window that
closes in the load, and a save in the load.

## Images (2026-11-30)

An image of a file in the folder of the document shows as its picture,
in the line of its text. Before, it was its alternative text. A new
document of the corpus is full of them: `pictures` (55 KB of text, 180
images of 60 files beside it: 20 of 1600 × 900 px, 20 of 800 × 600, 20
badges of 90 × 20).

`core.py --base origin/main --documents all` (base fbcd7723, four runs).
The benchmark program gives the core no answer for a picture, so each
image is the small box of a picture with no size: this run measures
what an image costs as a thing of the text, not its pixels. The cases
with a marked difference of the instructions of 2 % or more:

| | Base | Change | Instructions |
| --- | --- | --- | --- |
| `long`: Copy of all of the text (ms) | 0.732 | 0.750 | +6.5 % |
| `pictures`: Parse (ms) | 0.253 | 0.265 | +8.8 % |
| `pictures`: Find, a search for a common word (ms) | 0.158 | 0.176 | +29.3 % |
| `pictures`: Copy of all of the text (ms) | 0.058 | 0.066 | +22.6 %, not marked |
| `pictures`: a new width at the end, layout and frame (ms) | 8.55 | 8.54 | +2.0 % |
| `long`: heap at the first frame / after the scroll passes (MB) | 13.5 / 15.1 | 13.7 / 15.3 | – |

The layout of the first view has 1.2 to 1.7 % fewer instructions in
`short`, `long`, `front`, and `pictures`. Each other marked difference
is below 2 %. `long` is the short document 128 times, with 256 images:
its Copy goes through the spans of each text that has one, and each
link of a document is 16 bytes more for the alternative text of an
image (`document.Target`), which is the heap. In `pictures` the parser
keeps the address and the alternative text of each image, and Find
goes over a character of three bytes for each one.

`app.py` with Release builds of the base and of this one, ten launches
each in turns, the native renderer. The pictures are read and drawn
here.

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: launch to the committed frame / the drawn frame (ms) | 509 / 500 | 518 / 509 | +1.8 %, not marked |
| `short`: instructions (millions) / memory (MB) / highest memory | 3021 / 52.4 / 145 | 3031 / 55.7 / 149 | +0.4 % / +6.1 % / +2.3 %, memory marked |
| `long`: launch to the committed frame / the drawn frame (ms) | 525 / 505 | 534 / 513 | +1.5 %, not marked |
| `long`: instructions (millions) / memory (MB) / highest memory | 3420 / 71.4 / 164 | 3421 / 74.8 / 168 | the same / +4.7 % / +2.1 %, memory marked |
| `pictures`: launch to the committed frame / the drawn frame (ms) | 564 / 555 | 576 / 568 | +2.2 %, not marked |
| `pictures`: CPU to six seconds after the frame (ms) | 463 | 516 | +11.5 % |
| `pictures`: instructions (millions) / memory (MB) / highest memory | 3059 / 59.5 / 153 | 3677 / 123 / 233 | +20.2 % / +107 % / +52 % |
| `prose` (no image): launch to the drawn frame (ms) | 583 | 596 | +2.2 %, not marked |
| `prose`: instructions (millions) / memory (MB) / highest memory | 3204 / 71.9 / 167 | 3194 / 71.8 / 167 | the same |

The first frame comes at the same time: it has the boxes, and the
pictures come after it. A document with no image costs nothing more.
`short` and `long` have images of the web, which show as boxes: the
3 MB more are not memory of the heap (two launches of one document,
one with an image of a file that is not there and one with none, had
30 and 29 MB of it) but of the surfaces of the window, 6 or 12 MB from
one launch to the next: a page with an image draws a frame more right
after its first one, when the answers for its pictures come, and the
window then has a second surface sooner. This is a reading of two
launches, not a measurement of the cause.

For `pictures`, the 64 MB more six seconds after the frame are the
pictures: the display list has the ones of some views around the first
one, each large one as 1040 × 585 px (2.4 MB), and what the decoder of
the system keeps. Not measured: how much of it is the decoder's, and
the memory after a scroll through all of the document, where the limit
for the pictures far from the view (64 MB) works.

## An image stays a picture in Edit Mode (2026-11-30)

An image has no form as its source any more: the parser makes one
character for it each time, with no pair of marks. The core gives the
image under a point (`mdcore_image_at`), and the pointer over a picture
is found before the text under it (`mdcore_pointer_shape`).

`core.py --base feature/native-images --documents all` (the base is the
pull request below this one, four runs). The marked differences are in
`pictures` and are less work, but one step of the caret:

| | Base | Change | Instructions |
| --- | --- | --- | --- |
| `pictures`: parse (ms) | 0.295 | 0.264 | -1.2 % |
| `pictures`: to the end, layout and first frame there (ms) | 20.1 | 19.7 | -2.7 % |
| `pictures`: a new width at the end, layout and frame (ms) | 8.87 | 8.79 | -2.2 % |
| `pictures`: a typed character at a caret that a click put in the view (CPU ms) | 1.22 | 1.84 | -1.4 % |
| `pictures`: a step of the caret to the left or to the right (CPU ms) | 0.329 | 0.397 | +1.4 % |
| `pictures`: all of the document laid out, by frames through it (CPU ms) | 29.7 | 30.8 | -1.1 % |
| `cjk`: a step of the caret to the left or to the right (CPU ms) | 0.496 | 0.412 | -2.0 % |

`short`, `long`, `prose`, `table`, `paragraph`, `real`, `front`, and
`notes` have no marked difference. The times of the two steps of the
caret and of the typed character differ more than their instructions:
the Mac was in use for this run.

`app.py` with Release builds of the base and of this one, ten launches
each in turns, the native renderer: no marked difference.

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: launch to the committed frame / the drawn frame (ms) | 655 / 647 | 632 / 622 | -3.6 % / -3.9 %, not marked |
| `short`: instructions (millions) / memory (MB) / highest memory | 3014 / 65.9 / 160 | 3010 / 57.6 / 150 | the same / not marked (a spread of 15 to 17 %) |
| `pictures`: launch to the committed frame / the drawn frame (ms) | 643 / 635 | 638 / 630 | -0.8 % / -0.9 %, not marked |
| `pictures`: instructions (millions) / memory (MB) / highest memory | 3665 / 123 / 238 | 3652 / 123 / 237 | the same |

Not measured: the cost of a move of the pointer, which asks for the
picture under it before the text; no case of the benchmark moves the
pointer.

## Pictures of the web and SVG (2026-11-30)

The app loads a picture of an `http`, `https`, or `data:` address now,
and draws an SVG file. For the size of a picture of the web it asks for
only the start of the file. One store for each document keeps the read
pictures. No file of the core changed, thus `core.py` did not run.

`app.py` with Release builds of the base (the pull request below this
one) and of this one, ten launches each in turns, the native renderer:

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: launch to the committed frame / the drawn frame (ms) | 633 / 624 | 617 / 608 | -2.6 % / -2.7 %, not marked |
| `short`: CPU of the app, 6 s after the frame (ms) | 490 | 533 | +8.7 %, marked |
| `short`: instructions (millions) | 3015 | 3153 | +4.6 %, marked |
| `short`: memory (MB) / highest memory | 75.1 / 170 | 75.8 / 171 | not marked |
| `pictures`: launch to the committed frame / the drawn frame (ms) | 609 / 600 | 616 / 607 | +1.2 % / +1.2 %, not marked |
| `pictures`: CPU of the app, 6 s after the frame (ms) | 555 | 551 | -0.6 %, not marked |
| `pictures`: instructions (millions) | 3694 | 3784 | +2.4 %, marked |
| `pictures`: memory (MB) / highest memory | 123 / 233 | 127 / 227 | +3.1 % / -2.8 %, marked |

`short` has two images of the web. The base shows a box for each; this
change loads the two files, which is the 43 ms of CPU and the 138
million instructions more. The first frame does not wait for them.
`pictures` has only files: its 90 million instructions and 4 MB more
are the store (an actor and its cache of read pictures) in place of the
read in a detached task.

A trap of this run: a benchmark copy of the app with its own signature
cannot read the files beside a document below `~/Desktop` (the privacy
rule of the system), thus each picture stays a box and the numbers of
`pictures` are too low. Run `app.py` from a copy of `markdown-core`
outside that folder, and check that the memory of `pictures` is near
125 MB.

Not measured: the time from the frame to a shown picture of the web. It
is the time of the network.

## Pictures that move (2026-11-30)

An animated GIF, PNG, or WebP moves. The host gives the core each next
picture (`mdcore_set_image_frame`); the draw list of the renderer has
the number of each picture, and a frame takes the texture of that number
when it starts.

`core.py --base feature/native-web-images` (the pull request below this
one, four runs, `short` and `long`): no marked difference in a case.

`app.py` with Release builds of the base and of this one, ten launches
each in turns, the native renderer: no marked difference. The Mac was in
use for this run (the spread of the launch is 10 to 15 %, and the memory
of `pictures` was read while the system had a part of it compressed), so
the table shows that the two are the same, not what the numbers are.

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: launch to the committed frame / the drawn frame (ms) | 581 / 571 | 625 / 617 | +7.7 % / +8.0 %, not marked (a spread of 10 to 15 %) |
| `short`: CPU, 6 s after the frame (ms) / instructions (millions) | 508 / 3125 | 513 / 3112 | not marked |
| `short`: memory (MB) / highest memory | 75.9 / 172 | 76.0 / 172 | the same |
| `pictures`: launch to the committed frame / the drawn frame (ms) | 573 / 563 | 552 / 542 | -3.7 %, not marked |
| `pictures`: CPU, 6 s after the frame (ms) / instructions (millions) | 537 / 4047 | 523 / 4044 | not marked |
| `pictures`: memory (MB) / highest memory | 65.2 / 165 | 65.3 / 166 | the same |

No document of the benchmark has an animation. Measured by hand on the
hidden display, a Release build, from the CPU time of the process in
windows of 8 to 10 seconds: a document with a GIF of 800 by 600 at 20
pictures a second (60 pictures, each a part of the picture before) and a
small one of 240 by 160 at 12 a second costs 15 to 16 % of one processor
while the two are in the view, and 0 % with the two out of the view and
in a minimized window. A form with two textures for an animation, which
took the pictures in turns, cost the same (16 %, the two builds in
turns): a new texture for each picture is not what costs. Before the
store kept the decoder of an animated file, the same document cost 38 %
in a Debug build (20 % after). The memory is that of a document that is
drawn again and again (about 90 MB of surfaces of the window, the same
as a document with no picture after some scrolls), not of the pictures.

Not measured: an animation of the web, more than two animations in the
view, and the cost of the frame of all the view that each new picture
asks for.

## A launch with nothing in the disk cache (2026-11-30)

A launch right after the file cache of the system was emptied
(`sudo purge`), which is near a launch after a restart of the Mac. No
program of `bench/` measures it: `app.py` does not count the first
launch of a build. Measured with a recorder of the screen: from the
`open` command to the first frame after which no later frame of the
window differs from the last one by more than 0.5 % (the window with its
open animation done). A document of 20 KB, Release builds, the two builds
in turns, 8 launches of each, the load of the Mac 2.5 to 3.7.

| | Base | Change | |
| --- | --- | --- | --- |
| The window covers its place (ms) | 1215 | 1099 | -9.5 % |
| The window is complete (ms) | 1476 (1342 to 1498) | 1349 (1245 to 1389) | -8.6 % |

The same launch with the cache full takes about 950 ms in this measure
for both builds, and the core's work for the document is about 11 ms of
it: a launch from a cold cache is the time to read what the launch uses
from the disk. The process read about 100 MB before its first frame: 74
MB of the system's libraries, 15.6 MB of the system's symbol pictures,
and the 14 MB of the app in one read of 10 ms.

What the change removes:

- **The web view of a native window.** `ContentViewController` made a
  `WKWebView` in each window, hidden under the native page. With it WebKit
  and JavaScriptCore start, and a helper process. A test app with one
  window measured it alone: 788 ms with no web view, 875 ms with a hidden
  one, from a cold cache (with a full cache 20 to 30 ms). The web view
  is now made when the web renderer, the web editor's hand-off, or a
  received share in the web renderer needs it. A native launch starts
  no helper process, and the text size is the native view's until a web
  view is there.
- **The pictures of menu items before the first frame.** The app set
  them in `applicationDidFinishLaunching`: a read of 5.6 MB of the symbol
  file in about 40 ms of disk time, for menus that are closed. They are
  set with the other work that waits 0.75 s, or when a menu opens before
  that.

The two were measured together, not each alone. Not a cause, measured
with the same test app: the frameworks that the app links (WebKit,
SwiftUI, TipKit, and nine more) cost nothing until they are used (776 ms
with none of them, 737 ms with all).

`app.py`, ten launches of each build (the launch with a full cache; the
load of the Mac 4.6):

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: launch to the committed frame / the drawn frame (ms) | 581 / 573 | 563 / 556 | -3.0 %, not marked |
| `short`: CPU, 6 s after the frame (ms) / instructions (millions) | 507 / 3065 | 518 / 2912 | CPU not marked; instructions -5.0 % ** |
| `short`: memory (MB) / highest memory | 76.2 / 172 | 72.1 / 167 | -5.4 % ** / -2.7 % ** |
| `long`: launch to the committed frame / the drawn frame (ms) | 575 / 556 | 554 / 536 | -3.6 %, not marked |
| `long`: CPU, 6 s after the frame (ms) / instructions (millions) | 517 / 3458 | 527 / 3312 | CPU not marked; instructions -4.2 % ** |
| `long`: memory (MB) / highest memory | 94.6 / 190 | 91.2 / 186 | -3.6 % ** / -2.2 % ** |

A trap of the measure: a copy of the app with an ad hoc signature cannot
read the app group, and each read of a shared setting then waits for the
settings daemon (39 ms of the main thread in a profile of such a copy, 4
ms in a build with the team's signature). Profile a build with the
team's signature.

Not measured: a launch after a restart of the Mac, and each of the two
changes alone.

## The Metal layer in the scroll view (2026-11-30)

The native page showed sharp behind the tab bar: the system makes its
edge under the toolbar and the tab bar from the content and the
background of a scroll view, and the Metal layer was behind the scroll
view. The layer is now a view in the scroll view's document view, moved
to the part that shows at each scroll, and the scroll view paints the
page color. No file of the core changed, so `core.py` would measure the
same program two times and is left out.

`app.py` with Release builds of the base (`c1266714`) and of this one,
ten launches each in turns, the native renderer: no marked difference.
The Mac was in use for this run (load 10; the spread of the launch is 15
to 33 %), so judge it from the instructions, which are 0.3 % and 0.5 %
apart.

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: launch to the committed frame / the drawn frame (ms) | 566 / 558 | 598 / 588 | +5.5 %, not marked (a spread of 28 to 33 %) |
| `short`: CPU, 6 s after the frame (ms) / instructions (millions) | 457 / 3189 | 448 / 3179 | not marked (-0.3 % of the instructions) |
| `short`: memory (MB) / highest memory | 64.8 / 150 | 56.6 / 150 | not marked (the base has a spread of 41 %) |
| `long`: launch to the committed frame / the drawn frame (ms) | 622 / 600 | 644 / 622 | +3.5 %, not marked |
| `long`: CPU, 6 s after the frame (ms) / instructions (millions) | 494 / 3529 | 489 / 3545 | not marked (+0.5 % of the instructions) |
| `long`: memory (MB) / highest memory | 94.9 / 190 | 95.2 / 190 | the same |

The change to full screen and back, which no program of the benchmark
runs, measured with `sample` on the hidden display (the time of the main
thread in `-[CAMetalLayer nextDrawable]` during the change): none on the
base. With the layer moved and `updateLayer` of the view still drawing a
frame, 377 ms on the way in and 772 ms on the way out: the view's own
layer is a plain one then, and the system asks a plain layer to show
itself at each step of the change, for a window that is not on the
screen. With an empty `updateLayer`, 17 ms and 8 ms, which is the frame
for the new size that the base draws too.

A scroll moves the view of the layer one time for each step (one
comparison of two rectangles and one new frame of a view that AppKit
never draws); the frame itself comes from the render loop as before.

The scroll on the real screen, because the scroll path changed: Release
builds of the base and of this one in turns on the built-in 120 Hz
display, a keyboard scroll of 18 pages, a capture of the window at 120
samples a second (ScreenCaptureKit). A gap is the time between two
frames in which the window changed; the gaps inside the scroll
animations are counted (below 40 ms). The test windows were not the
front window, and the Mac was in use (load 4 to 5).

| | Base | Change |
| --- | --- | --- |
| 1.1 MB document: updates a second while it moves, four runs | 57, 85, 86, 85 | 74, 90, 84, 85 |
| 1.1 MB document: gaps of one refresh (8.3 ms), the last two runs | 571 of 725, 567 of 739 | 581 of 746, 570 of 733 |
| 9 KB document: updates a second while it moves, two runs | 73, 77 | 74, 79 |
| 9 KB document: gaps of one refresh (8.3 ms) | 432 of 649, 491 of 686 | 436 of 653, 480 of 669 |

The two builds are the same: the runs of one build are farther apart
than the two builds are (the first run of each build on the long
document is the low one). Not measured: a trackpad scroll in the front
window.

## Raw HTML, the first step (2026-11-30)

The text of raw HTML shows: a block of HTML is paragraphs and headings
with the place that `align` says, with `<img>`, `<a>`, and `<br>`. The
parser gave raw HTML before; the core did not read it.

`core.py --base origin/main --documents all` (four runs). A document
with no HTML has no marked difference in the instructions of a case:
`short`, `long`, `prose`, `cjk`, `table`, `paragraph`, `front`, `notes`,
and `pictures` (their marked times are times only, for the same work,
in the two directions; the largest is the frame after a jump to the top
of `cjk`, 9.73 to 16.1 ms with +0.8 % of instructions).

`real` has raw HTML (the top of a README: a heading, pictures, and
badges in `<p align="center">`), which shows now, so the page has more
blocks and more pictures:

| `real` | Base | Change | Instructions |
| --- | --- | --- | --- |
| Parse (ms) | 0.911 | 0.998 | +1.7 % |
| To the end: layout and first frame there (ms) | 14.3 | 17.1 | +22.4 % |
| A new width at the end: layout and frame (ms) | 8.33 | 8.38 | +35.2 % |
| A change of the text in its middle: parse, compare, and frame (ms) | 8.36 | 8.22 | +1.4 % |
| A typed character in the middle of the text, the view at the end (CPU ms) | 0.371 | 0.376 | +4.8 % |
| A typed character at a caret that a click put in the view (CPU ms) | 1.35 | 1.41 | +4.9 % |
| Find: a search for a common word in all of the text (ms) | 0.585 | 0.555 | -4.7 % |
| Heap with all of the document laid out (MB) | 10.5 | 10.7 | +2.3 % |

`app.py` with Release builds of main and of this branch, ten launches
each in turns, the native renderer:

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: launch to the committed frame / the drawn frame (ms) | 667 / 643 | 619 / 610 | -7.2 % marked / -5.1 % |
| `short`: instructions (millions) / memory (MB) | 3438 / 58.9 | 3128 / 56.4 | -9.0 % / -4.2 %, marked |
| `real`: launch to the committed frame / the drawn frame (ms) | 668 / 644 | 632 / 622 | -5.4 % marked / -3.3 % |
| `real`: instructions (millions) / memory (MB) | 3414 / 57.9 | 3338 / 59.1 | -2.2 % / +2.0 %, marked |
| `pictures`: launch to the committed frame / the drawn frame (ms) | 596 / 584 | 564 / 556 | not marked |
| `pictures`: instructions (millions) / memory (MB) | 4077 / 67.5 | 4056 / 65.1 | not marked / -3.5 % marked |

The app numbers are less for this branch, and nothing in the change is
a reason for less work in `short`, which has no HTML: the base copy of
this run was the first build of main in a new folder, and its `short`
has 10 % more instructions than the same code had in the run of the
record before this one (3112). Read the table as "no more work", not as
a gain.

Not measured: a long block of HTML (a table of many lines written in
HTML). The reader of a block finds the line of each word from the line
of the word before it, so its work is the size of the block; no
document of the benchmark has such a block.

## Raw HTML with its source at the caret, and SVG that the core draws (2026-11-30)

The same pull request as the record before this one, at its end: a
block of HTML shows as its source at the caret in Edit Mode, a tag
whose text does not show hides to its end tag, the core draws and plays
an SVG with an animation, and the store makes the pixels of a picture
outside its own turn.

`core.py --base origin/main --documents all` (four runs). A document
with no HTML: no marked difference in the instructions of a case but
one, the parse of `pictures` (0.274 to 0.281 ms, +1.2 %); the parse of
`long` has +2.2 % of instructions and is not marked. `real`, which has
raw HTML that shows now, is as in the record before:

| `real` | Base | Change | Instructions |
| --- | --- | --- | --- |
| Parse (ms) | 0.954 | 0.966 | +2.1 % |
| To the end: layout and first frame there (ms) | 10.4 | 10.8 | +22.5 % |
| A new width at the end: layout and frame (ms) | 8.48 | 8.21 | +35.1 % |
| A typed character in the middle of the text, the view at the end (CPU ms) | 0.330 | 0.379 | +4.1 % |
| A typed character at a caret that a click put in the view (CPU ms) | 0.684 | 1.36 | +4.5 % (the times have a spread of 50 %) |
| Find: a search for a common word in all of the text (ms) | 0.611 | 0.603 | -4.8 % |
| Heap with all of the document laid out (MB) | 10.4 | 10.7 | +3.0 % |

`app.py` with Release builds of main and of this branch, ten launches
each in turns, the native renderer. A window of a test build with an
animation in it was open on the Mac during the run.

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: launch to the committed frame / the drawn frame (ms) | 583 / 556 | 546 / 537 | not marked |
| `short`: instructions (millions) / memory (MB) / highest memory | 3463 / 74.7 / 169 | 3114 / 75.8 / 171 | -10.1 % / +1.5 % / +1.3 %, marked |
| `real`: launch to the committed frame / the drawn frame (ms) | 597 / 571 | 561 / 551 | -6.1 % marked / not marked |
| `real`: instructions (millions) / memory (MB) / highest memory | 3623 / 73.3 / 167 | 3551 / 80.9 / 176 | not marked |
| `pictures`: launch to the committed frame / the drawn frame (ms) | 567 / 552 | 534 / 525 | not marked |
| `pictures`: instructions (millions) / memory (MB) / highest memory | 4578 / 122 / 220 | 3791 / 123 / 232 | -17.2 % / +1.1 % / +5.4 %, marked |

The base copy has more instructions in `short` and `pictures` again,
as in the record before, and with a spread of 12 % where the change has
none. The cause is not found (the base is built from another checkout
of the same commit of main); the lower numbers of the change are not a
gain of this work. What is of this work: the highest memory of
`pictures` is 12 MB more, because the pixels of pictures are made at
the same time now and not one after the other.

Measured by hand, not by a program of the benchmark:

| | Before | After |
| --- | --- | --- |
| The first draw of the README logo (an SVG with nine masks of 20000 by 20000 units), by the system | 16.5 s | 0.1 to 0.6 s with the regions of the masks limited |
| All pictures of the README there after launch, on the hidden display | not after 9 s | in the first capture, 2.6 s (with the move of the window) |
| One frame of the README logo by the core's own SVG code, in a loop of the core alone | – | 2.4 ms at 256 px, 5.6 ms at 512 px |
| The README with its logo in the view, the app (CPU of one processor) | 0 % (a still picture, and a wrong one) | 30 to 35 % at 30 frames a second, 13 to 19 % at 20, which is what the app has |
| The same with the logo out of the view | 0 % | 0 % |

Not measured: the change of a block of HTML to its source and back (a
parse of its piece and a new layout of it for each), and a document
with many animated SVG files.

## Formulas of math (2026-12-01)

The native page draws formulas: `$…$`, `$$…$$`, and a fenced block of
`math`, with a library for the layout (`pkg/ratex`) and the glyphs in
the atlas of the core. Measured with the last code of the pull request.

`core.py --base origin/main --documents all` (four runs; load 6.6, so
the instructions count more than the times). Three documents of the
benchmark have formulas, which were text with "$" before and are
formulas now: `short` (2), `front` (2), and `long` (256 of them, the
two of `short` again and again).

A document with no formula (`prose`, `cjk`, `table`, `paragraph`,
`notes`, `pictures`, `real`): no marked difference in the parse, in the
first view, or in the memory. The marked rows there are typed
characters and frames with 1 to 4 % more instructions and a spread of
the times of 5 to 70 %.

| With formulas | Base | Change | Instructions |
| --- | --- | --- | --- |
| `short`: parse (ms) | 0.099 | 0.115 | +0.0 %, not marked |
| `short`: layout of the first view and its frame (ms) | 10.5 | 11.4 | +4.4 % |
| `short`: the same in a later view of the process (ms) | 2.56 | 3.47 | +18.5 % |
| `short`: heap at the first frame / with all laid out (MB) | 5.33 / 6.95 | 5.76 / 7.53 | +8.0 % / +8.3 % |
| `long`: parse (ms) | 7.25 | 7.53 | -0.9 %, not marked |
| `long`: layout of the first view and its frame (ms) | 10.5 | 11.5 | +6.8 % |
| `long`: the same in a later view of the process (ms) | 3.05 | 3.96 | +20.2 % |
| `long`: heap at the first frame / with all laid out (MB) | 13.8 / 20.0 | 14.3 / 20.5 | +3.4 % / +2.3 % |
| `front`: heap with all laid out (MB) | 8.11 | 8.43 | +4.0 % |

The cost in the first view is the first formula of a process: the
library makes its tables then (3.5 ms in a program with only the
library, 15 to 35 µs for each later formula, 0.2 ms for one of
chemistry). A later view of the process makes the layout of its
formulas again, because the layouts are kept for a view. The memory is
about 0.45 MB for a process that showed a formula (the tables, and the
fonts of the files that the formula uses).

`app.py` with Release builds of main and of this branch, ten launches
each in turns, the native renderer: no difference that counts.

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: launch to the committed frame / the drawn frame (ms) | 542 / 533 | 547 / 538 | not marked |
| `short`: instructions (millions) / memory (MB) / highest memory | 2983 / 72.6 / 167 | 2981 / 71.9 / 167 | not marked |
| `long`: launch to the committed frame / the drawn frame (ms) | 594 / 572 | 553 / 532 | not marked |
| `long`: instructions (millions) / memory (MB) / highest memory | 3383 / 92.1 / 187 | 3388 / 92.5 / 187 | not marked |
| The program of the app (MB) | 14.3 | 17.9 | +3.5 MB (two architectures) |

Measured by hand with `mdcore-bench`:

| | |
| --- | --- |
| A document of 915 formulas in tables (35 KB, each example of KaTeX's list of functions): parse | 0.5 ms |
| Its first view and frame | 8 ms |
| A jump to its end: layout and frame there | 38 ms |
| Heap with all of it laid out | 12.3 MB |

Not measured: the frame of a page full of formulas against the same
page as text, and the change of a formula to its source and back at the
caret.

## Code blocks that scroll sideways, with Copy and Wrap (2026-12-01)

A line of code is one line now, as wide as its text, and a code block
that is wider than its card scrolls sideways in a scroll view of the
system over the card. Measured with the last code of the pull request,
after a merge of `main` with the formulas.

`core.py --base origin/main --documents all` (four runs; load 15.9, so
the instructions count more than the times). No marked difference. The
first view of `long` (+14.2 %), `notes` (+16.9 %) and `pictures`
(+28.3 %) had more instructions in that run; a run of the open case
again for those three gave -0.1 %, -0.1 % and +0.0 %, the start of the
process in the first run. Each other row: instructions within a few
per cent both ways, and the same memory.

| Run of the open case again | Base | Change | Instructions |
| --- | --- | --- | --- |
| `long`: layout of the first view and its frame (ms) | 11.6 | 11.4 | -0.1 % |
| `notes`: layout of the first view and its frame (ms) | 14.5 | 15.1 | -0.1 % |
| `pictures`: layout of the first view and its frame (ms) | 12.2 | 12.2 | +0.0 % |

`app.py` with Release builds of main and of this branch, ten launches
each in turns, the native renderer (load 9.5): no difference in the
times or the instructions. The memory at 6 s of `short` is marked lower
(122 to 71.7 MB), with a spread of 32 and 55 %; nothing of this change
runs then, so it is not a gain of it.

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: launch to the committed frame / the drawn frame (ms) | 578 / 570 | 603 / 595 | not marked |
| `short`: instructions (millions) / highest memory (MB) | 2990 / 167 | 2990 / 166 | not marked |
| `long`: launch to the committed frame / the drawn frame (ms) | 595 / 574 | 592 / 571 | not marked |
| `long`: instructions (millions) / highest memory (MB) | 3398 / 186 | 3388 / 186 | not marked |

No document of `corpus.py` has a code line wider than its card. The
sideways scroll was measured on the real screen instead, with a log of
each frame (a test build only), the maintainer's trackpad, and a
document of 200 KB with 200 code blocks with long lines: while a block
moves, one step and one frame every 8.3 ms, each frame drawn in about
0.2 ms of the render thread, and 0.01 ms on the main thread for each
step. A first form of the scroll view with a `scrollWheel` of its own
moved at about 60 steps a second (AppKit turns off its responsive
scrolling then).

A scroll of the page from top to end of that document, with its scroll
bar moved through Accessibility on the hidden display, had about 30
frames of 40 to 60 ms in each run, with main and with this branch: the
render thread waits in `CAMetalLayer.nextDrawable` then. Open.

## Drawable waits in a fast scroll (2026-12-02)

The long frames of a scroll (the section before) wait in
`CAMetalLayer.nextDrawable`. A test build with a log of each frame (the
wait for the drawable, the GPU time from the command buffer, the time
the presented handler of the drawable came, the time from the read of
the scroll offset to the commit) and a driver in the app: 16 flings of
the page, steps of 70 to 130 points that slow down, at 120 steps a
second, over a document of 42 KB with 60 code blocks, on the hidden
display. The log and the driver are not in the repository.

Where the wait comes from: the wait of a frame ends within 1 ms of the
presented handler of the frame before it, so the drawables are on the
screen or with the compositor, and the compositor showed no new frame
for 50 to 67 ms. The GPU time of a frame is 0.7 ms (median, at most
7 ms). A driver that asked the render loop for frames and did not move
the scroll view had as many waits (29 against 26). A program with a
bare Metal layer and no work in its frames, 16 s each:

| Bare Metal layer, `CVDisplayLink` | Waits over 12 ms | Pauses of the screen over 40 ms |
| --- | --- | --- |
| Hidden display, 60 Hz, two drawables | 29 | 26 |
| Hidden display, 60 Hz, three drawables | 30 | 28 |
| Built-in 120 Hz display, two drawables (10 s) | 17 | 16 |
| External 60 Hz display, two drawables (10 s) | 16 | 17 |

The pauses came in one pattern again every 5 s on each display, so
they are of the system, not of the app (see `TIMELINE.md`,
2026-12-02). The hidden display set to 120 Hz shows 60 frames a second
(the bare program's frames come 16.7 ms apart there too).

The app, base (`10f0e973`) against this change, two runs each in turns
(load 4 to 6). "Offset age" is the time from the read of the scroll
offset to the commit of the frame:

| Hidden display at 60 Hz | Base | Change |
| --- | --- | --- |
| Frames | 726, 718 | 718, 724 |
| Waits over 12 ms: count / total (ms) | 23 / 865, 28 / 1128 | 22 / 987, 18 / 814 |
| Longest wait (ms) | 54, 60 | 74, 76 |
| Waits over 8.3 / 16.7 ms | 190 / 19, 79 / 27 | 49 / 22, 122 / 18 |
| Offset age: median / 90 % / 99 % / longest (ms) | 0.41 / 9.9 / 45.8 / 54.6, 0.35 / 8.8 / 47.5 / 60.1 | 0.26 / 0.42 / 2.4 / 8.0, 0.23 / 0.41 / 2.6 / 5.4 |
| Pauses of the screen over 40 ms | 34, 41 | 38, 33 |

| Hidden display at "120 Hz" (60 shown) | Base | Change |
| --- | --- | --- |
| Waits over 12 ms: count / total (ms) | 32 / 1316, 34 / 1344 | 26 / 1063, 20 / 861 |
| Longest wait (ms) | 54, 100 | 52, 81 |
| Offset age: 90 % / 99 % / longest (ms) | 4.9 / 45.2 / 54.3, 5.0 / 45.5 / 99.9 | 0.40 / 2.0 / 9.8, 0.41 / 1.4 / 6.5 |
| Pauses of the screen over 40 ms | 44, 40 | 43, 37 |

The pauses of the compositor stay, and so do most long waits: three
drawables take a few of them away (each frame waits behind one more).
What changed is the frame after a pause: it showed the page where it
was before the wait, up to 60 ms of a fling behind, and now shows
where it is. Three drawables without the drawable first (two runs at each rate):
offset age at 99 % 39 to 44 ms, so that part is the order of the frame.
The frames for a new size (20 sizes in a row) waited 15 ms in all, the
same in the two builds.

`app.py` with Release builds of the base and the change, ten launches
each in turns (load 4.6): no marked difference. The highest memory of
`long` is 9 % higher (170 to 186 MB, not marked): one drawable more is
about that much for the window of the benchmark.

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: launch to the committed frame / the drawn frame (ms) | 560 / 552 | 564 / 556 | not marked |
| `short`: instructions (millions) / highest memory (MB) | 2966 / 167 | 2970 / 166 | not marked |
| `long`: launch to the committed frame / the drawn frame (ms) | 602 / 581 | 599 / 578 | not marked |
| `long`: instructions (millions) / highest memory (MB) | 3370 / 170 | 3380 / 186 | not marked |

`core.py --base origin/main` (`3bbe3bb8`, four runs): no marked
difference; the instructions of each row are within 1 % but the start
of the system (+1.3 %, a spread of 63 % in the time) and a step of the
caret (-2.9 %). `bench.m` does not call the new export, and its layer
keeps the default of three drawables.

Not measured: the real 120 Hz screen with a trackpad.

## Review fixes: no second drawable wait, memory of hidden views (2026-12-02)

The same driver and document as the section before, hidden display at
60 Hz, main (`10f0e973`) against the branch with the two fixes (a frame
with no drawable after the timeout is not drawn; the run loop is woken
after the observer of a window frame is added, and a refresh with
nothing wanted counts as idle), two runs each in turns. The load was 8
(4 to 6 in the section before), so all waits are longer.

| Hidden display at 60 Hz, load 8 | Main | Branch |
| --- | --- | --- |
| Frames | 535, 529 | 544, 541 |
| Waits over 12 ms: count / total (ms) | 114 / 5382, 113 / 4970 | 107 / 4305, 97 / 3771 |
| Longest wait (ms) | 357, 102 | 86, 100 |
| Offset age: 90 % / 99 % / longest (ms) | 42.6 / 85.4 / 357.5, 44.8 / 59.0 / 101.8 | 0.37 / 2.2 / 9.2, 0.45 / 16.8 / 22.3 |
| Pauses of the screen over 40 ms | 130, 124 | 119, 114 |
| Longest turn of the main thread (ms) | 363, 70 | 35, 47 |
| Drawable timeouts | 0, 0 | 0, 0 |

No turn of the main thread came near 1 s, and no drawable wait reached
the timeout, in either build.

The window frame of a theme switch: a log of `Thread.callStackSymbols` in
`frameNow` had `CA::Transaction::commit` in each of 6 switches, but on
macOS 27.2 that commit runs from a source of the update cycle
(`UC::DriverCore::continueProcessing` → `stepTransactionFlush`), not
from Core Animation's run loop observer, so the observer that ends the
wait was called in the same turn with and without the wake-up (12 to
24 ms after the frame, at the run loop's exit). With the switch made in
a run loop observer of a test build, the run loop slept after the
callout: the next wake came 6 ms after the frame without the wake-up and
3 ms with it (the rest of the callout). A theme switch draws its frame
44 ms after the change of the appearance, in one frame.

Memory, `footprint` of the app (the `IOSurface` row) with long
documents (420 KB each), after the driver scrolled each view (4
flings). Release builds of main, of the branch before the last fix
(three drawables), and of the branch (three drawables, given back when
the window does not show). One drawable of the window (1,100 by 720
points at 2x) is about 13 MB.

| Surfaces (MB) | Main | Three drawables | Given back |
| --- | --- | --- | --- |
| 1 tab | 71 | 85 | 57 |
| 4 tabs | 92 | 170 | 113 |
| 8 tabs, scrolled after they went to the back | 240 | 339, 311 | 170 |
| 8 tabs, each scrolled in front, then the next one opened | 226, 226 | 325, 142 | 141 |
| 8 windows, one on the other | 226 | 311 | 142 |

With no scroll, the three builds had the same surfaces (42, 71, 127 MB
for 1, 4, 8 tabs; 32, 64, 117 MB for 1, 4, 8 windows): a layer makes its
third drawable only when a frame waits for one. The numbers of one build
can differ by 100 MB from run to run (325 and 142 above); the given-back
build was at or below main in each run. A tab that came to the front
again showed its page at once (screenshot 0.15 s after the switch).

## Diagrams (2026-12-01)

A fenced `mermaid` code block of the flowchart type is a figure: the
layout asks the extension for it (the diagram library, with the widths of
its text measured in the fonts of the page), and the pixels are made off
the main thread by the SVG package of the core (`mdcore_draw_figures`). A
new document of the corpus is full of them: `diagrams` (41 KB, 60
flowcharts of 4 to 16 nodes, across and down, some with groups and
styles, a paragraph between each two; `corpus.py` VERSION 2).

`core.py --base origin/main --documents short,long,diagrams` (base
552d117e, four runs; the Mac had a load of 20, so the times have noise
and the instructions are what to read). `bench.m` makes no pixels of a
figure (no host thread for it), so these are the numbers of the layout.

| | Base | Change | Instructions |
| --- | --- | --- | --- |
| `short`, `long`: each case | – | – | within 1 % (a step of the caret −2.8 % / +1.8 %, not marked) |
| `short`: heap at the first frame (MB) | 5.34 | 5.35 | – (5.43 before the working memory of a draw of figures was made at its first use) |
| `diagrams`: layout of the first view and its frame (ms) | 11.3 | 10.2 | −10.1 % |
| `diagrams`: all of the document laid out, by frames (CPU ms) | 20.0 | 23.6 | +34.5 % |
| `diagrams`: a new width at the end (ms) | 8.20 | 8.32 | −34.3 % |
| `diagrams`: a step of the caret to the left or to the right (CPU ms) | 0.179 | 0.432 | +563 % |
| `diagrams`: Find, a step to the next match (ms) | 0.146 | 0.201 | +26.4 % |
| `diagrams`: a typed character at a caret that a click put in the view (CPU ms) | 0.833 | 0.909 | +24.0 % |
| `diagrams`: heap with all of the document laid out (MB) | 8.36 | 7.67 | – |
| `diagrams`: estimated page height against the real one (%) | +0.7 | −7.6 | – |

A document with no diagram costs nothing more. In `diagrams` a view has
fewer lines (a drawing is one record), so the first view, a new width
(the figures are kept: a new layout makes none again), and the heap cost
less; the first layout of all of it costs more, for the 60 figures and
the widths of their labels. A step of the caret in the benchmark
crosses into a diagram and out of it: the block is code with the caret
in it and a figure out of it, two layouts of the block for each such
step (4 million instructions, about 1 ms). The estimate of a figure
block that is not laid out is the one of its code, which is lower than
its drawing.

The draw of the pixels, measured by itself with the 60 diagrams of the
document (each made with the metrics of the library, drawn at twice its
size as on a Retina display): the diagram library 0.10 to 0.12 ms for a
figure, the SVG package 2.3 ms for its pixels. A view draws the figures
that it shows on a queue of the host, after the frame that showed them,
so they come one frame or more after their frame (an empty frame until
then).


## Diagrams as the web page has them: colors, size, message, zoom (2026-12-01)

Four changes for diagrams that look and act as in the web page: the
Metal layer is sRGB (and the bitmaps of emoji), the tones of a diagram
are `color-mix()` expressions that the SVG package mixes, a frame is no
higher than 70 % of the view below the toolbar, a diagram with an error
shows its message, and a diagram zooms and moves in its frame.

`core.py --base 7bede5ee --documents short,long,diagrams` (four runs,
short routine; the Mac was in use, so read the instructions):

| | Base | Change | Instructions |
| --- | --- | --- | --- |
| `short`, `long`: each case | – | – | within 2 % (cases of less than 1 million instructions ±2 to 7 %, the noise of those cases) |
| `short`: heap with all of the document laid out (MB) | 7.05 | 7.08 | – |
| `long`: heap at the first frame (MB) | 13.8 | 13.8 | – |
| `diagrams`: layout of the first view and its frame (ms) | 17.2 | 10.5 | +0.4 % |
| `diagrams`: all of the document laid out, by frames (CPU ms) | 34.0 | 28.8 | −0.6 % |
| `diagrams`: a step of the caret to the left or to the right (CPU ms) | 0.570 | 0.486 | −0.3 % |
| `diagrams`: estimated page height against the real one (%) | −7.6 | −2.4 | – |
| `diagrams`: heap after the scroll passes (MB) | 7.54 | 8.16 | – |
| `diagrams`: heap with all of the document laid out (MB) | 7.78 | 8.57 | – |

A document with no diagram costs nothing more. In `diagrams` the work
is the same (the instructions), and the heap is 0.6 to 0.8 MB higher:
the frames of the high diagrams are lower now (70 % of the view of the
benchmark), so the page is lower (its estimate is 2.4 % off and not 7.6
%), and a view and the lines around it that keep their shaped text have
more lines of text in them. Not measured further.

What the colors were measured with: an off-screen WebKit view drew 270
rectangles, solid and with a fill opacity, of `color-mix(in srgb, …)`
values of five pairs of colors (the default light and dark themes and
three colored ones) and gray fills with opacities over white and over
a dark color, and its snapshot gave the pixels (in sRGB). A solid mixed
color is the mix rounded to 8 bits (no case off); a fill with an opacity
is `round(c × a) + round(back × (255 − a8) / 255)` with the mixed color
`c` before its rounding and `a8 = round(a × 255)` (135 of 135 cases). On
the screen (the hidden display), before and after, the default light
theme:

| | Web | Native before | Native after |
| --- | --- | --- | --- |
| node of a group (text 3 % into `#f9f9f9`) | 242 | 242 | 242 |
| group, 5 % at half opacity over the page | 245 | 246 | 245 |

The dark default theme gives the same on the two pages after the change
(node 43, group 37). A colored theme (text `#3d3229` on `#f3ead9`)
differs by one level in a channel (open work in `AGENTS.md`).

The color space: on two hidden displays, one with the profile of the
display (near sRGB) and one with the Display P3 profile, the native page
gave the colors of the web page before and after the change (`#f96`:
255 153 102 and 241 158 112; the link 0 104 218 and 43 102 211; the code
background, the text, and a picture the same): the system matched the
layer with no color space as sRGB there. The difference that the
maintainer measured (`#f96` as 252 152 99 in the web window and as given
in the native one) was on the real screen; with the layer that says sRGB
it has the rule of the rest of the window, which is what the change is
for. To be checked on the real screen.


## Diagrams as the web page has them: all documents (2026-12-02)

The rule for a change of the glyphs (the sRGB atlas of color glyphs in
the change above) asks for all documents. `core.py --base
origin/feature/native-diagrams --documents all` (base b71cd68d, the
change 61208d47 with the review fixes of round four; four runs, short
routine; the Mac had a load of 4.9, so read the instructions):

| | Base | Change | Instructions |
| --- | --- | --- | --- |
| `short`, `long`, `prose`, `cjk`, `table`, `paragraph`, `real`, `front`, `notes`, `pictures`: each case | – | – | none marked; within 5 % (cases below 1 million instructions, such as a step of the caret and a copy of a small document, ±2 to 5 %, the noise of those cases) |
| the same documents: heap at the first frame, after the scroll passes, all laid out | – | – | within 1 % |
| `diagrams`: layout of a later first view (ms) | 2.43 | 2.38 | +2.4 % |
| `diagrams`: to the end, layout and first frame there (ms) | 8.58 | 8.85 | +4.1 % |
| `diagrams`: copy of all of the text (ms) | 23.2 | 24.9 | +8.9 % |
| `diagrams`: Find, a step to the next match (ms) | 0.247 | 0.260 | +4.4 % |
| `diagrams`: all of the document laid out, by frames (CPU ms) | 43.0 | 41.1 | +5.1 % |
| `diagrams`: estimated page height against the real one (%) | −7.6 | −2.4 | – |
| `diagrams`: heap after the scroll passes (MB) | 7.36 | 8.06 | – |
| `diagrams`: heap with all of the document laid out (MB) | 7.59 | 8.45 | – |

The color glyphs in the sRGB atlas cost nothing that the documents
show: no row of the ten documents without diagrams moved in its
instructions or its heap (`cjk` and `notes` have emoji). The rows of
`diagrams` that moved are the ones of the change above: the frames of
the high diagrams are lower (70 % of the view of the benchmark), so a
view has more lines of text, which a layout, a jump to the end, and a
step of Find lay out. Why a copy of all of the text does 8.9 % more
work (it asks the layout for each figure) was not measured further. The heap is 0.7 to 0.9 MB
higher, as in the run of `short,long,diagrams`. The caret walk passes
on `diagrams`, `short.md`, and `samples/full.md`.

## A scroll of a document with diagrams (2026-12-02)

The maintainer saw the page stop for a frame and then jump in flings
through the document of diagrams of the demo (on the built-in display,
the window in front, the pointer on a diagram with its pills). Measured
on a Release build of this branch on a hidden display, at 60 and at
120 Hz, with a temporary log of each frame (the times of `draw` in the
core: the layout, the display list, the wait for a drawable, and the
draw of each figure on its queue; the time of each turn of the main
thread and of each scroll step), and 16 flings driven in the app at
each refresh (events of the wheel sent to the process do not reach a
window that is not in front). The same documents with `text` in place
of `mermaid` are the base. The log is not in the code.

| 120 Hz, 16 flings, `diagrams` of the corpus | Diagrams | As code |
| --- | --- | --- |
| Frames | 1412 | 1399 |
| CPU of a frame in the core (under its lock): 99 of 100 below / longest (ms) | 0.64 / 13.8 | 1.16 / 9.4 |
| Frames that waited more than 12 ms for a drawable | 19 | 23 |
| Time of those waits (ms) | 794 | 720 |
| Main thread turns above 8 ms | 2 | 1 |

At 60 Hz, two runs of each (with the pills shown at the place of the
pointer, and with none): waits above 12 ms 7 to 13 with diagrams, 7 to
14 as code. The draws of the figures were 14 to 18 for a run (2 to 6
ms each, on their own queue), and no picture was freed by the limit of
memory. `core.py --case scroll --documents diagrams,real`: the frames of
`diagrams` cost less than the ones of `real` (99 of 100 below 9.1 and
14.2 ms with new glyphs).

So the diagrams add no work to a frame that the reader sees: each long
frame waited for a drawable (30 to 170 ms), as often in the document as
code. The frames that lay out a part with figures for the first time
are the longest of the core (5 to 14 ms, 8 above 8.3 ms in a pass of
`core.py`; text: 2 to 9 ms), one time for each part. A layer with three
drawables in place of two had fewer waits (11 to 14 against 19 to 23 in
two runs each), but not none; the frame for the window
(`mdcore_draw_with_window`) depends on two, so that is not changed. Not
measured: the same on the built-in display with the window in front.

## The series colors of charts in the style (2026-12-03)

The host gives the core nine more colors in `mdcore_style` (eight series
of a chart and the critical color), and the diagram extension writes
them as CSS variables on the root of a themed diagram, one time for each
diagram that is made.

`core.py --base origin/main --documents short,long` (the short routine,
4 runs, the Mac with load 6): the instructions of each case of `short`
and of `long` are within 1.1 % of the base, most within 0.3 %, so the
change costs nothing that the benchmark sees. One time was apart, the
99th percentile of a scroll frame of `long` with its glyphs ready (3.53
to 4.38 CPU ms), with the same instructions for that case (the mean
0.729 million): the load of the Mac. No document of these two has a
diagram. Not measured: `app.py`, and the time to make a diagram with the
nine variables in its root style.

## All types of diagram (2026-12-03)

A document with one diagram of each of the 33 types, each the first
case of its type in the oracle that is no error (27 KB of Markdown; not
in `corpus.py`). A Release build of this branch, the Mac with load 5 to
7.

`app.py --runs 10`, the same build with each renderer:

|  | native | web |
| --- | --- | --- |
| Launch to the first document frame, drawn (ms) | 654 ±9% | 964 ±12% |
| The start of the process to the drawn frame (ms) | 557 ±10% | 861 ±13% |

The memory of the app process 6 s after the launch, three launches in
turns with a Release build of `main` (which shows 31 of the types as
code): 51 to 64 MB for `main`, 58 to 89 MB for this branch; the highest
until then 144 to 155 MB and 150 to 182 MB. The same builds with `short`
(no diagram): 55 to 75 MB and 55 to 72 MB, the highest 147 to 166 MB for
both. So the figures of the first view cost about 17 MB (10 MB of it in
the pictures on the GPU), and the launch has two settled values about
20 MB apart with any document, on `main` too (not found why).

The library by itself, the 33 diagrams, 30 passes (a program on
`render_into` and on `svg.open` and `svg.draw`, `-o:speed`), against the
build of the JavaScript library that the web page has, in the
JavaScriptCore command-line tool (no page, so no text measured in a
canvas):

|  | this library | the JavaScript build |
| --- | --- | --- |
| Loading the library (ms) | – | 17.9 |
| The first render of each of the 33 (ms, sum) | 4.76 | 62.4 |
| A later render of each (ms, sum of medians) | 1.40 | 3.29 |

The pixels of the 33 at two times their size (a Retina display): 96.5 ms
for the first draw of each, 49.4 ms for a later one (sum of medians).
The most: c4 8.4 ms, cynefin 4.9, sankey 4.8, treemap 2.9, packet 2.8.
Not measured: `core.py` with this document, a scroll through it, and
the web page's time for the pixels.

## The colors of code, and the header of a code card (2026-12-03)

A color extension is registered in the core, the layout asks it for the
runs of each code block one time, the display takes the color of each
glyph of code from the runs, a bold or italic run has its face of the
font of code, a line of a diff has a tint, and each code card has a row
with its language at the top. M3 Pro, 36 GB, macOS 27.2.1. The base is
`origin/main` (95fa197f), which has no color extension at all; the
change is 330d8e68. The short routine: four runs for the core, ten
launches for the app, the two builds in turns. The load was 2.1 to 3.0
for the core and 3.9 to 4.9 for the app, and the Mac was at the login
window (the screen locked) for all of it.

**The caret walk of `core.py` stopped on this branch** when these
numbers were made: "text typed in a new code block is not in its code"
(`typed_code_check` of `bench.m`, the case that clicked at 96 points
down into the second of two code blocks). The header rows move that
block 56 points down, so the click was in the first block. The runs
below name each case (`--case open --case scroll --case end --case
change --case type --case select --case find --case layout`), which is
the same measurement with no walk. The click is at 152 points now, and
`core.py` runs with the walk again.

`core.py --base origin/main --documents all`, the instructions of the
change against the base:

| | Base | Change | Instructions |
| --- | --- | --- | --- |
| Each case of the eleven documents that has no row below | – | – | within 2.1 %, but: the scroll frame of `real` with new glyphs -2.8 %; a copy of all of the text of `short`, `prose`, and `pictures` -3.3 %, -3.6 %, and -3.1 %; Select All of `diagrams` +6.9 % (0.06 million). None marked, but a step of the caret in `diagrams` (+2.0 %) |
| `short`, `long`, `paragraph`, `front`: all of the document laid out (CPU ms) | 3.13 / 369 / 3.17 / 4.47 | 3.22 / 371 / 3.16 / 4.56 | +2.3 % / +1.0 % / +1.4 % / +1.8 %, marked |
| `long`: to the end, layout and first frame there (ms) | 9.59 | 8.95 | +1.6 %, marked |
| `long`: a new width at the end (ms) | 8.52 | 8.57 | +1.7 %, marked |
| `prose`: a typed character at the end of the text (CPU ms) | 0.194 | 0.204 | +11.3 %, marked |
| `prose`: Find, a step to the next match (ms) | 0.116 | 0.122 | +7.7 %, marked |
| `prose`: a typed character at a caret that a click put in the view (CPU ms) | 0.299 | 0.292 | +2.5 %, marked |
| `prose`: all of the document laid out (CPU ms) | 393 | 398 | +1.4 %, marked |
| `diagrams`: a typed character at a caret that a click put in the view (CPU ms) | 0.252 | 0.276 | +7.7 %, marked (the time too) |
| `front`: scroll frame, glyphs ready, mean (CPU ms) | 0.042 | 0.045 | +8.0 %, not marked |
| `short`: scroll frame, new glyphs, mean (CPU ms) | 0.111 | 0.110 | +4.0 %, not marked |
| `long`, `prose`: scroll frame, new glyphs / glyphs ready, mean (CPU ms) | 0.070 / 0.051, 0.101 / 0.065 | 0.069 / 0.052, 0.103 / 0.065 | +0.7 % / +0.1 %, +0.3 % / +0.2 % |
| `long`: heap with all of the document laid out (MB) | 20.2 | 20.8 | marked |
| `prose`: the same (MB) | 18.2 | 18.5 | marked |
| `table`: heap at the first frame / after the scroll passes / all laid out (MB) | 13.0 / 14.0 / 13.9 | 13.3 / 14.2 / 14.1 | marked |
| `real`: heap after the scroll passes (MB) | 9.04 | 8.82 | marked (lower) |

The first view and its frame have the same instructions in each of the
eleven documents (within 0.3 %; `diagrams` +0.8 %), and the parse too
(within 0.4 %; `paragraph` +1.5 % with a spread of 66 %). `long` has 256
code blocks of two languages, and `prose` 303, of which 226 name a
language that has colors: a full layout of them is 1.0 and 1.4 % more
work, and the heap is 0.6 and 0.3 MB higher. `paragraph` has no code
and `table` has none: why the full layout of the first is 1.4 % more
work, and the heap of the second 0.2 to 0.3 MB higher, was not looked
for. The mean scroll frame of each document is 0.04 to 0.12 CPU ms in
both builds (`cjk` 0.71 with new glyphs), lower than the rows of the
days before (0.3 to 0.4); not found why, so compare these rows with
each other only.

A document that is full of the change (not in `corpus.py`): 200 code
blocks in a fence, 30 lines each, of swift, javascript, python, json,
diff, and markdown in turns, with one line of text between two blocks
(257 KB). The same command with this document:

| `code`, 200 blocks | Base | Change | Instructions |
| --- | --- | --- | --- |
| Layout of the first view and its frame, fonts and glyphs new (ms) | 5.94 | 6.91 | +9.1 %, marked |
| The same in a later view of the process (ms) | 1.17 | 1.36 | +15.2 %, marked |
| Scroll frame, new glyphs: mean / 99 of 100 below / longest (CPU ms) | 0.051 / 0.587 / 0.980 | 0.058 / 0.714 / 2.43 | +10.0 % for the mean |
| Scroll frame, glyphs ready: mean / 99 of 100 below (CPU ms) | 0.046 / 0.435 | 0.046 / 0.433 | +0.8 % |
| To the end: layout and first frame there (ms) | 9.04 | 8.60 | +30.0 %, marked |
| A new width at the end: layout and frame (ms) | 8.28 | 8.60 | +13.9 %, marked |
| A typed character at the end of the text (CPU ms) | 0.219 | 0.255 | +29.7 %, marked |
| A typed character at a caret that a click put in the view (CPU ms) | 0.233 | 0.281 | +25.8 %, marked |
| A typed character in the middle of the text (CPU ms) | 0.153 | 0.145 | +1.8 %, marked |
| Find: a step to the next match (ms) | 0.064 | 0.086 | +32.9 % |
| All of the document laid out, by frames through it (CPU ms) | 31.7 | 40.0 | +27.4 %, marked |
| Parse, a change of the text, Select All, the search of Find | – | – | within 1 % |
| Copy of all of the text (ms) | 0.041 | 0.038 | -4.1 % |
| Heap at the first frame / after the scroll passes / all laid out (MB) | 5.67 / 7.27 / 7.96 | 5.69 / 7.49 / 8.45 | the last two marked |

So the colors cost work only where a code block is laid out: 8.3 ms
more CPU for the 200 blocks (about 0.04 ms for a block of 30 lines, 27 %
of the layout of a page that is all code), 1 ms more for the first view
of such a page, 0.04 to 0.05 ms more for a typed character at the end
of the text or at a caret in the view, a step of Find 0.02 ms more, and
0.5 MB more heap. A frame that only draws, with its
glyphs ready, has the same instructions (+0.8 %), so the branch for
each glyph in the display is not seen. In the eleven documents of the
corpus a full layout is 0 to 2.3 % more work and the first view is the
same, and a typed character is 7.7 to 11.3 % more work in two of them
(`prose` at the end of the text, `diagrams` at a caret). The +8.0 % of
`front` and the +4.0 % of `short` in a mean scroll frame were not
marked; the scroll case again for the two (`--case scroll --documents
front,short`) gave +0.7 % for `front` with its glyphs ready, so that
was the run, and +1.8 % and +2.1 % for `front` and `short` with new
glyphs (`short`: 0.101 to 0.106 CPU ms, marked for the time), the
layout of their two code blocks in the pass. The times of a jump
to the end went down with more instructions (`long`, `code`): a time of
the Mac, not of the work. `bench.m` gives the core no style, so the
palette of code is empty there and each glyph has the color of the
text: the runs, the fonts, and the header are measured, the colors of
the style and the tint of a diff are not.

`app.py` with Release builds of the base and of the change (the host
gives the palette), ten launches each in turns, the native renderer:

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: launch to the committed frame / the drawn frame (ms) | 479 / 470 | 485 / 477 | +1.3 %, not marked |
| `short`: the start of the process to the drawn frame (ms) | 432 | 440 | +1.9 %, not marked |
| `short`: CPU (ms) / instructions (millions) | 425 / 2941 | 425 / 2942 | +0.0 % |
| `short`: memory 6 s after the frame / highest (MB) | 63.7 / 158 | 63.4 / 158 | not marked |
| `long`: launch to the committed frame / the drawn frame (ms) | 501 / 480 | 500 / 479 | -0.2 % |
| `long`: the start of the process to the drawn frame (ms) | 443 | 443 | +0.1 % |
| `long`: CPU (ms) / instructions (millions) | 463 / 3343 | 464 / 3348 | +0.1 % |
| `long`: memory 6 s after the frame / highest (MB) | 83.3 / 176 | 83.1 / 176 | not marked |
| `code`: launch to the committed frame / the drawn frame (ms) | 477 / 469 | 483 / 475 | +1.3 %, not marked |
| `code`: the start of the process to the drawn frame (ms) | 432 | 438 | +1.4 %, not marked |
| `code`: CPU (ms) / instructions (millions) | 402 / 2874 | 402 / 2891 | +0.6 % |
| `code`: memory 6 s after the frame / highest (MB) | 63.9 / 158 | 64.6 / 159 | +1.0 %, marked / +0.6 % |

No difference of a launch is marked. With `short` and `code` the frame
is 6 to 8 ms later (1.3 to 1.9 %, with a spread of 3 to 7 %), which ten
launches cannot tell from the Mac; the 17 million instructions and the
0.7 MB more of `code` fit the grammars of the first view and their
runs. The times of both builds are about 100 ms shorter than the rows
of the days before; the screen was locked, and it was not checked that
this is the cause.

Not measured: a scroll on the real screen (the fps harness), a
document with all 37 languages (each grammar is built one time), a code
block near the limit of 256 KB, and the label field of Edit Mode.

## Less work for the colors of code, and one shaping of a measured paragraph (2026-12-03)

Where the work of the section above is, found with builds that leave a
part out (the document of 200 code blocks, instructions): of the 141
million more of a full layout, 107 are the colors (the engine about 60,
the fonts of bold and italic runs 26, the first use of the six
grammars the rest) and 34 are the header rows. The runs of a block
were already kept: only the block of a key is colored again. Four
changes, base 94daaa59, the same Mac, seven processes for each build
in turns, the median of the instructions (`bench.m`, the cases of the
row):

| | `origin/main` | Before | After |
| --- | --- | --- | --- |
| `code`: all of the document laid out (million instructions) | 506 | 646 (+27.8 %) | 628 (+24.1 %) |
| `code`: layout of the first view and its frame | 96.0 | 105.5 (+9.8 %) | 101.9 (+6.1 %) |
| `code`: the same in a later view of the process | 15.6 | 18.0 (+15.4 %) | 17.5 (+12.4 %) |
| `code`: a typed character at the end of the text | 3.17 | 4.09 (+28.9 %) | 3.73 (+17.8 %) |
| `code`: a typed character at a caret in the view | 3.68 | 4.60 (+25.0 %) | 4.24 (+15.0 %) |
| `code`: Find, a step to the next match | 1.08 | 1.42 (+31.0 %) | 1.36 (+25.4 %) |
| `prose`: a typed character at the end of the text | 2.76 | 3.06 (+10.8 %) | 2.99 (+8.2 %) |
| `table`: layout of the first view and its frame | 2172 | 2175 | 1348 (-37.9 %) |
| `table`: a typed character at a caret in the view | 2091 | 2091 | 1268 (-39.3 %) |

- **A paragraph that is measured is shaped one time.**
  `text.paragraph_natural_width` made a line of its own from the text,
  and the line break after it shaped the text again. It now takes the
  line from the typesetter of the paragraph, which the lines come from.
  Each cell of a table is measured so (the two `table` rows: not a
  change of the colors, and the base has the same cost), and the label
  of a code card.
- **A pattern is not tried where the byte before says no.** A pattern
  says that its expression starts with `^` or `\b` (`Pattern.before`),
  or what its second byte can be (`Pattern.second`, for the templates
  of JavaScript, which start with `.?` and were tried at each byte,
  1.2 tries for a byte with no match). 79 patterns have a mark: those
  whose procedure gives "no" in its first statement for such a place.
  The engine alone, the texts of `code`: JavaScript 27.2 to 15.6 ns for
  a byte, all six languages 14.3 to 12.7.
- **A grammar is built in less time.** The table of first bytes of a
  mode is filled from the bytes of each set and not from 256 questions
  to each set, it is memory of its own (a mode was 2 KB that the build
  copied), and the index of a list of words is made in one pass.
  Swift 0.154 to 0.102 ms, Python 0.064 to 0.045, CSS 0.149 to 0.046,
  PHP 0.125 to 0.064, Ruby 0.096 to 0.059 (a later build of the
  process; the first one also pays for memory that is new).

`core.py --base 94daaa59 --documents all` (the short routine, four
runs, a load of 2.4 to 3.2), the instructions of the change against the
base, and the same command with the document of 200 code blocks:

| | Base | Change | Instructions |
| --- | --- | --- | --- |
| `table`: layout of the first view and its frame (ms) | 140 | 91.4 | -38.3 %, marked |
| `table`: the same in a later view of the process (ms) | 130 | 81.4 | -40.2 %, marked |
| `table`: a new width at the end (ms) | 127 | 78.3 | -40.2 %, marked |
| `table`: a change of the text in its middle (ms) | 130 | 80.9 | -39.4 %, marked |
| `table`: a typed character at a caret in the view (CPU ms) | 130 | 81.2 | -39.3 %, marked |
| `prose`: layout of the first view and its frame (ms) | 10.9 | 10.1 | -11.4 %, marked |
| `prose`: the same in a later view of the process (ms) | 3.29 | 2.59 | -28.0 %, marked |
| `prose`: all of the document laid out (CPU ms) | 403 | 390 | -7.2 %, marked |
| `prose`: to the end / a new width at the end (ms) | 8.46 / 8.43 | 9.08 / 8.36 | -4.1 % / -5.7 %, marked |
| `code`: layout of the first view / in a later view (ms) | 6.95 / 1.35 | 6.77 / 1.35 | -2.3 % / -2.7 %, marked |
| `code`: a typed character at the end of the text / at a caret (CPU ms) | 0.262 / 0.285 | 0.247 / 0.275 | -8.4 % / -7.5 %, marked |
| `code`: to the end / a new width at the end (ms) | 9.11 / 7.95 | 9.00 / 8.35 | -4.1 % / -2.8 %, marked |
| `code`: all of the document laid out (CPU ms) | 41.7 | 39.3 | -3.3 %, marked |
| `short`, `long`, `front`, `paragraph`, `real`: the cases with a mark | – | – | -1.1 % to -2.2 % |
| `diagrams`: a copy of all of the text (ms) | 14.5 | 15.4 | +1.3 %, marked |
| `diagrams`: the frame after a jump, a mean scroll frame with glyphs ready, all laid out (CPU ms) | 0.647 / 0.047 / 25.7 | 0.710 / 0.062 / 29.0 | +1.2 % / +3.1 % / +1.0 %, the times marked and not the instructions |
| `prose`: frame after a jump to the top (CPU ms) | 1.81 | 1.76 | +1.4 %, marked |
| Each other case of the twelve documents | – | – | no mark |

The times of `diagrams` went up with nearly the same instructions, and
those of `short` too (all laid out 3.42 to 4.15 CPU ms with 1.2 % fewer
instructions): the Mac, which was in use. The 1.3 % more for a copy of
`diagrams` was not looked for.

`app.py` with Release builds of the base (the stack before this
change) and of the change, ten launches each in turns, a load of 3.6
to 5.7: no difference of a launch is marked (`short` 483 to 497 ms to
the drawn frame, `long` 489 to 497, `code` 475 to 470, each with a
spread of 4 to 7 %); the instructions of the app process are 0.9 to
1.1 % lower; the memory of `long` and `code` is the same (85.6 to
86.1 MB, 60.4 to 60.4). The memory of `short` 6 s after the frame is
marked, 65.9 to 72.2 MB, with a spread of 24 % in the base and the
highest memory the same (166 to 167): not seen in the two other
documents, and not measured again.

`prose` ends with a code block of Swift, so its typed character at the
end of the text is a key in that block: the +11.3 % of the section
above, which had no cause there. The 0.2 to 0.3 MB more heap of
`table` is there with the colors left out too; its cause is not found.
What is left of the cost is the engine (about 240 instructions for a
byte of these texts, most of it the steps of a token and not the tries
of patterns), the bold and italic fonts, and the header rows. Not
done: colors of only the lines of a block that changed.

## A code card with no header row, and the language in the pill of the host (2026-12-04)

The header row of a code card and its label are out of the core (the
maintainer's choice of this day); the host shows the language in the
pill of the block and changes it with a popover. The core lays out one
paragraph less for each code block in a fence, and the page has no new
view: the pill is the one that was there, made one time and shown on
the block under the pointer, and the popover is made at a press. The
base is `origin/main` (169b27d4), the change is 63abddb0, the same
Mac. The Mac was in use for all of it (a load of 4 to 11, and more
while the two Release builds were made), so the times have noise and
the instructions are what to read.

`core.py --base origin/main --documents all`, the instructions of the
change against the base, and the same command with the document of
200 code blocks:

| | Base | Change | Instructions |
| --- | --- | --- | --- |
| `code`: layout of the first view and its frame (ms) | 7.07 | 6.93 | -1.3 %, marked |
| `code`: to the end / a new width at the end (ms) | 9.08 / 8.06 | 9.00 / 7.96 | -3.3 % / -5.6 %, marked |
| `code`: all of the document laid out (CPU ms) | 49.4 | 48.0 | -3.1 %, marked |
| `code`: a typed character at the end of the text / at a caret (CPU ms) | 0.311 / 0.345 | 0.376 / 0.442 | -1.1 % / -1.1 %, not marked (the times with a spread of 12 to 28 %) |
| `code`: Find, a step to the next match (ms) | 0.088 | 0.083 | -6.6 %, not marked |
| `prose`: Find, a step to the next match (ms) | 0.128 | 0.120 | -6.1 %, marked |
| `prose`: a typed character at a caret / a new width at the end | 0.407 / 8.42 | 0.347 / 8.34 | -2.2 % / -1.4 %, marked |
| `diagrams`: a typed character at a caret / a step of the caret (CPU ms) | 0.288 / 0.319 | 0.270 / 0.265 | -5.3 % / -1.6 %, marked |
| `short`, `long`, `real`, `front`: the layout cases with a mark | – | – | -1.0 % to -2.3 % |
| Heap with all of the document laid out: `long` / `prose` / `table` (MB) | 20.8 / 18.5 / 14.2 | 20.3 / 18.1 / 13.9 | marked (lower) |
| `paragraph`: all of the document laid out (CPU ms) | 3.22 | 3.32 | +1.2 %, marked |
| `real`: heap after the scroll passes (MB) | 8.80 | 9.04 | marked |
| `short`: a typed character at a caret (CPU ms) | 0.170 | 0.185 | +1.2 %, the time marked and not the instructions |
| Each other case of the twelve documents | – | – | no mark |

`paragraph` has no code block and `real` has few: the two rows that
went up were not looked for, and not measured again. The heap of
`code` is the same (8.57 to 8.64 MB with all laid out, not marked).

`app.py` with Release builds of the base and of the change, ten
launches each in turns: no difference is marked. To the drawn frame:
`short` 515 to 522 ms, `long` 523 to 520, `code` 467 to 462, each with
a spread of 3 to 8 %. The instructions of the app process are the
same (-0.1 %, -0.1 %, +0.1 %), and so is its memory 6 s after the
frame (53.1 to 52.9 MB, 72.6 to 71.9, 50.6 to 50.2).

Not measured: the pill and the popover themselves (a view of the
host on the block under the pointer, with no part in a frame of the
page), and a scroll on the real screen.

## The formatting bar: style and heading commands (2026-12-04)

The commands of the formatting bar add no work to a path that the
programs measure: a mark pair of the parser has a style (a byte in the
padding of `Pair`, 64 bytes as before), and the lines of the text of a
block are noted only for a heading command. `core.py --base
origin/main` (169b27d4), the short run (four runs in turns) on a busy
Mac (load 14), with the heading command in the checkout: no difference
that counts.

| | `origin/main` | The change | Instructions |
| --- | --- | --- | --- |
| Parse, short (ms) | 0.111 | 0.103 | +0.3 % |
| Parse, long (ms) | 7.09 | 7.10 | +0.1 % |
| A typed character at a caret that a click put in the view, short (CPU ms) | 0.174 | 0.172 | −0.8 % |
| The same, long (CPU ms) | 0.174 | 0.185 (±88 %) | +1.0 % |
| Heap with all of the document laid out, long (MB) | 20.8 | 20.8 | – |

`app.py`, the base (169b27d4) and the change in turns, ten launches of
each document, the native renderer. The change is the top of the stack
of the formatting bar (the styles, the heading, the lists and the
quote), so the one run is for its three pull requests: no difference
that counts.

| | Base | The change | Difference |
| --- | --- | --- | --- |
| Launch to the first document frame, committed, short (ms) | 541 ±4% | 545 ±9% | +0.7 % |
| The same, long (ms) | 576 ±3% | 566 ±6% | −1.8 % |
| Instructions of the app process 6 s after the frame, short (millions) | 3129 ±14% | 3129 ±23% | 0.0 % |
| The same, long (millions) | 3815 | 3819 | +0.1 % |
| Memory of the app process then, long (MB) | 75.8 | 75.8 | 0.0 % |
| Highest memory until then, long (MB) | 169 | 169 | +0.1 % |

The view asks the core for the styles at the caret after a change of
the caret in Edit Mode only, when the bar listens. No program measures
a format command itself; it is one edit of the source, as a paste is.

## The formatting bar: link and block style commands (2026-12-04)

The commands for a link and for the style of a block (code in a fence,
a table, a quote) are one edit of the source each, with one or two
parses of the blocks around it for its check; no program measures a
command. The state that the bar asks for after a change of the caret
has the style of the block too, from the record of the block and the
pairs that the caret has. `core.py --base origin/main` (05bb7f5d), the
short run on a busy Mac (load 8), with all of the stack in the
checkout: no difference that counts.

| | `origin/main` | The change | Instructions |
| --- | --- | --- | --- |
| Parse, short (ms) | 0.106 | 0.106 | +0.4 % |
| Parse, long (ms) | 7.04 | 7.09 | +0.1 % |
| A step of the caret to the left or to the right, short (CPU ms) | 0.042 | 0.040 | −0.7 % |
| The same, long (CPU ms) | 0.041 | 0.041 | −0.6 % |
| A typed character at a caret that a click put in the view, long (CPU ms) | 0.172 | 0.172 | −0.3 % |
| Heap with all of the document laid out, long (MB) | 20.1 | 20.1 | – |

`app.py`, Release builds of the base (05bb7f5d) and of the top of the
stack in turns, ten launches of each document, the native renderer: no
difference that counts.

| | Base | The change | Difference |
| --- | --- | --- | --- |
| Launch to the first document frame, committed, short (ms) | 518 ±3% | 518 ±8% | −0.1 % |
| The same, long (ms) | 541 ±5% | 538 ±3% | −0.6 % |
| Instructions of the app process 6 s after the frame, short (millions) | 3129 | 3127 | −0.1 % |
| The same, long (millions) | 3520 | 3518 | 0.0 % |
| Memory of the app process then, long (MB) | 72.5 | 72.7 | +0.2 % |
| Highest memory until then, long (MB) | 165 | 165 | 0.0 % |

## A table of many rows shapes only the cells that it must (2026-12-05)

A table shaped each of its cells with the text system at each layout
(about 110,000 instructions for a cell), and was laid out in one step.
Now a table of 256 cells or more measures its cells with no shaping:
a word of ASCII from the widths of the characters and the pairs of a
font, a character that is another glyph between two others (the `:`
of the font of the system) from a number for each two, and any other
word from its shaped width, made one time for a font and kept. The
four widest cells of each column are shaped for the width of the
column, the lines of a plain cell are made with no shaping (they are
shaped when the page shows them), and the rows are laid out down to
where the caller wants them. A table of fewer cells is laid out as
before. The base is `origin/main` (e7911dab). `core.py` ran on
55074dca and `app.py` on eab30148, which changes a path that these
documents do not take. The same Mac, in use for all of it (a load of
5 to 14), so the times have noise and the instructions are what to
read.

A first version of this change measured only `table`, a table of
plain words, where 4 % of the cells are not ASCII. A test in the app
with cells of a real table (`12:30`, `To:`, Cyrillic words) still
took seconds: a quarter of the cells had no measure and were shaped
for all rows, and a list that grew by one element copied 2.8 GB for
20,000 rows. So the corpus has two documents more, by name only:
`table-mixed` (2,000 rows of seven columns, with a different time in
each row, bold, code, and Cyrillic rows) and `table-mixed20` (20,000
such rows).

`core.py --base origin/main --documents
short,long,prose,cjk,table,paragraph,real,front,notes,pictures,diagrams,table-mixed,table-mixed20`
(the eleven documents of `all` and the two new ones, which `all` does
not have):

| | Base | Change | Instructions |
| --- | --- | --- | --- |
| `table`: layout of the first view and its frame, fonts and glyphs new (ms) | 87.7 | 10.1 | -88.9 %, marked |
| `table`: a new width at the end / a change of the text (ms) | 75.9 / 78.8 | 8.45 / 8.15 | -92.0 % / -90.3 %, marked |
| `table`: a typed character at a caret that a click put in the view (CPU ms) | 79.4 | 8.52 | -88.4 %, marked |
| `table`: to the end: layout and first frame there (ms) | 8.32 | 8.82 | +148.3 %, marked (the time is not) |
| `table`: a step of the caret (CPU ms) | 0.177 | 0.314 | +70.6 %, marked |
| `table`: all of the document laid out, by frames (CPU ms) | 87.4 | 91.7 | +1.1 %, marked |
| `table`: heap at the first frame / after the scroll passes (MB) | 13.0 / 13.9 | 7.58 / 9.71 | marked (lower) |
| `table-mixed`: layout of the first view and its frame (ms) | 127 | 10.6 | -91.7 %, marked |
| `table-mixed`: a new width / a change / a typed character at a caret (ms) | 119 / 123 / 123 | 34.5 / 34.0 / 36.1 | -68.8 % / -69.4 % / -68.3 %, marked |
| `table-mixed`: to the end (ms) | 9.04 | 33.3 | +1,680 %, marked |
| `table-mixed`: heap at the first frame (MB) | 10.4 | 6.98 | marked (lower) |
| `table-mixed20`: layout of the first view and its frame (ms) | 1,217 | 16.6 | -98.6 %, marked |
| `table-mixed20`: a new width / a change / a typed character at a caret (ms) | 1,182 / 1,186 / 1,206 | 351 / 353 / 376 | -69.1 % / -68.8 % / -67.5 %, marked |
| `table-mixed20`: to the end (ms) | 9.41 | 343 | +8,483 %, marked |
| `table-mixed20`: all of the document laid out, by frames (CPU ms) | 2,068 | 1,810 | -18.2 %, marked |
| `table-mixed20`: frame after a jump to the top (CPU ms) | 2.13 | 1.70 | -33.3 %, marked |
| `table-mixed20`: heap at the first frame / after the scroll passes (MB) | 71.6 / 72.6 | 24.1 / 25.9 | marked (lower) |
| `table`, `table-mixed`: parse (ms) | 1.27 / 1.74 | 1.28 / 1.75 | +21.5 % / +12.6 %, marked (the times are not) |
| Each case of the ten other documents | – | – | no mark |

The rows that went up are work that moved. The base laid out all of
the table when it opened, so a jump to the end found its rows there;
the change makes the records of the rows above the view at the jump.
For `table` that is the same time. For the mixed tables it is the
cost that is left: the table is wider than its page, the column of
the time is narrower than a time, and a line that is cut in a word
beside a `:` has no width with no shaping (up to 0.6 points off), so
such a cell is shaped when its row gets its records; so is a cell
with inline code. The same cost is in a new width, a change, and a
typed character of those tables, which lay out the rows above the
view again: 351 to 376 ms for 20,000 rows, from 1.2 s. The step of
the caret of `table` comes after ten deletes at the caret: the base
shaped the lines of the view in the edit, and the change shapes them
in the first frame after it.

The instructions of the parse are those of all threads of the
process. With a pause of 200 ms before the parse the count of the
change is below the one of the base (the base 24.7 million, the
change 23.3, measured with the first version): the rise is work of
another thread that
fell into the long first view before, and no work of the parser,
which did not change. The estimate of the page height is not exact
now while rows have no records (0.6 % off for `table`): a row with
none is as high as the mean of the rows above it.

`app.py` with Release builds of the base and of the change, ten
launches each in turns:

| | Base | Change | |
| --- | --- | --- | --- |
| `table`: launch to the first document frame, drawn (ms) | 655 | 532 | marked |
| `table`: instructions of the app process, 6 s after the frame (millions) | 4,445 | 3,227 | marked |
| `table`: memory of the app process then / highest (MB) | 87.2 / 183 | 61.4 / 158 | marked |
| `table-mixed`: launch to the first document frame, drawn (ms) | 686 | 534 | marked |
| `table-mixed`: instructions (millions) | 5,206 | 3,263 | marked |
| `table-mixed`: memory then / highest (MB) | 71.1 / 199 | 60.6 / 161 | marked |
| `table-mixed20`: launch to the first document frame, drawn (ms) | 1,809 | 556 | marked |
| `table-mixed20`: CPU of the app process, 6 s after the frame (ms) | 1,656 | 477 | marked |
| `table-mixed20`: instructions (millions) | 23,655 | 3,863 | marked |
| `table-mixed20`: memory then / highest (MB) | 199 / 689 | 86.8 / 184 | marked |
| `short`, `long` | – | – | no mark |

The page of a document with small tables and one table of 400 rows
(wrapped cells, the three alignments, bold, code, text that is not
ASCII, a table in a quote and in a list) was the same picture in the
base and in the first version, pixel for pixel, at the top, one page
down, at the end, and one page above the end. Not compared again for
the words and the contextual characters; the tests compare the
records of such tables with the ones of shaped text.

Not measured: a scroll on the real screen, a table of 100,000 rows in
the app, and a font of the reader's choice with ligatures. Not
bounded: one cell of more than 4,096 bytes is shaped as one
paragraph, as before.

## Selected cells of a table, and a new line in a cell (2026-12-06)

A selection over two cells of a table is a rectangle of cells, drawn as
one box with the quads of the selection; Copy gives a Markdown table,
Return in a cell puts `<br>` in it, and Backspace takes a row out in
steps. A table has a frame with round corners and more room in its
cells. `core.py --base origin/main` (bb7412f4), all documents (four
runs in turns) on a busy Mac (load 11.5): no difference that counts in
a time. The table document has fewer instructions in each case that
counts and less heap; the cause was not measured apart (the base has
#792, the background of inline code, and this branch does not).

| | `origin/main` | The change | Instructions |
| --- | --- | --- | --- |
| Parse, long (ms) | 7.18 | 7.15 | 0.0 % |
| Parse, table (ms) | 1.30 | 1.40 (±12 %) | −0.4 % |
| Layout of the first view and its frame, table (ms) | 11.0 | 11.2 | −6.8 % |
| A change of the text in its middle, table (ms) | 7.77 | 8.29 | −14.9 % |
| A typed character at a caret that a click put in the view, table (CPU ms) | 10.2 | 10.6 | −12.3 % |
| A step of the caret to the left or to the right, table (CPU ms) | 0.384 | 0.452 (±23 %) | −1.1 % |
| Copy of all of the text, long (ms) | 0.657 | 0.519 | −26.1 % |
| Heap with all of the document laid out, table (MB) | 13.8 | 12.8 | – |

`app.py`, Release builds of the base (bb7412f4) and of the change in
turns, ten launches of each document, the native renderer, on a busy
Mac (load 5.7): no difference that counts.

| | Base | The change | Difference |
| --- | --- | --- | --- |
| Launch to the first document frame, committed, short (ms) | 716 ±15% | 700 ±13% | −2.2 % |
| The same, long (ms) | 672 ±14% | 729 ±14% | +8.6 % |
| Instructions of the app process 6 s after the frame, short (millions) | 3496 | 3483 | −0.4 % |
| The same, long (millions) | 3980 | 3990 | +0.2 % |
| Memory of the app process then, long (MB) | 80.4 | 81.0 | +0.8 % |
| Highest memory until then, long (MB) | 174 | 175 | +0.5 % |

The check of `bench.m` that no text is selected after a delete lets
selected cells stay selected when their text goes: the next delete
takes the rows out.

The edges of the cells come from the parser (a patch of md4c, see
`pkg/md4c/README.md`), so the edits of cells split a line where the
parser does: a table keeps one more pair of numbers for each cell.
`core.py --base e1cd9852`, the table and long documents (four runs in
turns) on a busy Mac (load 14.7): the parse of the table document has
2.0 % more instructions (1.32 to 1.45 ms, ±8 %), the heap at its first
frame 0.1 MB more (7.58 to 7.68 MB); no difference that counts for the
long document.

## Word selection: double and triple clicks, and the right button (2026-12-05)

A double click selects a word, a triple click a paragraph, and the
right button the word under the pointer; no program measures a click
with its word. A press keeps its place, and the caret that a click puts
keeps its offset of the source for the next click; no step of a frame,
a parse, or a layout changed. `core.py --base` the right-click menu
(3fb18602, the base of this stacked change), the short run on a busy
Mac (load 9): no difference that counts. A first run had one: Select
All made its highlight at once through the new selection call, 0.002 to
0.76 ms for the long document; it makes it with the next frame again.

| | Base | The change | Instructions |
| --- | --- | --- | --- |
| Parse, long (ms) | 32.6 | 25.7 | −0.1 % |
| A typed character at a caret that a click put in the view, short (CPU ms) | 1.80 | 1.67 | +1.0 % |
| The same, long (CPU ms) | 1.25 | 0.976 | +0.5 % |
| Select All, long (ms) | 0.005 | 0.004 | −0.8 % |
| Heap with all of the document laid out, long (MB) | 20.5 | 20.4 | – |

`app.py`, Release builds of the base (3fb18602) and of the change in
turns, ten launches of each document, the native renderer, on the same
busy Mac (load 11). The launch of the long document is marked, 485 to
530 ms, but from the start of the process to the frame it is 439 to
444 ms (+1.2 %, not marked), and the instructions are the same: the
time is before the process of the app starts. A first run of the same
two builds had 503 to 533 ms there, with −3.3 % from the start of the
process.

| | Base | The change | Difference |
| --- | --- | --- | --- |
| Launch to the first document frame, drawn, short (ms) | 525 ±8% | 545 ±6% | +3.9 % |
| The same, long (ms) | 485 ±16% | 530 ±3% | +9.2 % |
| The start of the process to the drawn frame, long (ms) | 439 ±9% | 444 ±2% | +1.2 % |
| Instructions of the app process 6 s after the frame, short (millions) | 3180 | 3177 | −0.1 % |
| The same, long (millions) | 3571 | 3575 | +0.1 % |
| Highest memory until then, long (MB) | 186 | 187 | +0.3 % |

## The menu of the right button (2026-12-06)

The menu of the right button on the native page has the system's items
for selected text, and Writing Tools through a coordinator. No step of
a frame, a parse, or a layout changed: the core has four new calls that
only a menu item uses, and the view links two more frameworks
(AVFAudio for Speech, the Translation part of SwiftUI). `core.py
--base` main at the merge (6dea6456), the short run on a busy Mac (load
6.5): no difference that counts.

| | Base | The change | Instructions |
| --- | --- | --- | --- |
| Parse, long (ms) | 7.00 | 7.19 | −0.2 % |
| Start of the system: a first view with one word, long (ms) | 44.1 | 42.3 | +1.7 % |
| A typed character at a caret that a click put in the view, long (CPU ms) | 1.41 | 1.78 | +0.7 % |
| Select All, long (ms) | 0.002 | 0.003 | −0.6 % |
| Heap with all of the document laid out, long (MB) | 20.2 | 20.1 | – |

`app.py`, Release builds of the base and of the change in turns, ten
launches of each document, the native renderer; the Mac got busier
during the run (load 5 at its start, 110 at its end). The launch of the
long document is marked, 552 to 600 ms drawn, but from the start of the
process to the frame it is 509 to 485 ms (−4.7 %, not marked), and the
instructions of the process are +0.2 %: the time that moved is before
the process starts (the `open` command). The two frameworks load in
the process, so their cost (about 0.7 ms in a test program) is in the
time after its start.

| | Base | The change |
| --- | --- | --- |
| Short: start of the process to the drawn frame (ms) | 513 | 508 |
| Short: instructions 6 s after the frame (millions) | 3253 | 3256 |
| Long: launch to the drawn frame (ms) | 552 | 600 |
| Long: start of the process to the drawn frame (ms) | 509 | 485 |
| Long: instructions 6 s after the frame (millions) | 3663 | 3672 |
| Long: memory 6 s after the frame (MB) | 72.4 | 72.9 |

## An edit in a large table lays out only its rows (2026-12-06)

The first of three pull requests for a key in a large table. `core.py
--base origin/main --documents short,long,table,table-mixed,table-mixed20`,
four runs of each build in turns, the Mac at a load of 13 to 50 (other
work): read the instructions.

| | Base | Change | Instructions |
| --- | --- | --- | --- |
| `table-mixed20`: a typed character at a caret that a click put in the view (CPU ms) | 372 | 57.9 | -85.1 %, marked |
| `table-mixed20`: a step of the caret (CPU ms) | 1.72 | 1.56 | -17.5 %, marked |
| `table-mixed20`: CPU for the full run (ms) | 19,536 | 11,837 | -45.8 %, marked |
| `table-mixed`: a typed character at a caret (CPU ms) | 36.7 | 7.02 | -83.6 %, marked |
| `table-mixed`: a step of the caret (CPU ms) | 0.344 | 0.264 | -39.7 %, marked |
| `table`: a typed character at a caret (CPU ms) | 8.71 | 5.22 | -45.2 %, marked |
| `table`: a step of the caret (CPU ms) | 0.358 | 0.269 | -43.3 %, marked |
| `long`: a typed character at a caret (CPU ms) | 1.11 | 1.43 | -1.4 %, marked for the time only (±65 % and ±49 %) |
| Each other case of the five documents | – | – | no mark |

The typed character in the table of 20,000 rows is 959 million
instructions now, of 6,400: the layout of the rows above the view is
gone, and what is left is a parse of all of the table (the next pull
request) and the map of the caret, which is a parse of all of the
table too (the one after it). The case `change`
(a new text with a change in its middle, 353 ms) did not change: it
is not the key at a caret that this pull request is for.
The step of the caret is lower because a step lays out the block of
the caret when its marks show or go, and that is a table.

No `app.py` run for this one: it changes no code of the host, and the
launch does not edit a table. The last pull request of the stack has
the run of the app with all three.

## A key in a row of a large table parses only that row (2026-12-06)

The second of the three pull requests, with the first. The same run as
for the first (five documents, four runs each, against origin/main),
the Mac at a load of 13 to 50.

| | Base | Change | Instructions |
| --- | --- | --- | --- |
| `table-mixed20`: a typed character at a caret that a click put in the view (CPU ms) | 365 | 33.7 | -91.0 %, marked |
| `table-mixed20`: a step of the caret (CPU ms) | 1.63 | 1.53 | -15.7 %, marked |
| `table-mixed20`: CPU for the full run (ms) | 19,675 | 13,503 | -49.0 %, marked |
| `table-mixed`: a typed character at a caret (CPU ms) | 35.9 | 5.37 | -89.6 %, marked |
| `table-mixed`: a step of the caret (CPU ms) | 0.344 | 0.275 | -34.0 %, marked |
| `table`: a typed character at a caret (CPU ms) | 9.27 | 4.56 | -65.4 %, marked |
| `table`: a step of the caret (CPU ms) | 0.342 | 0.229 | -48.9 %, marked |
| `table-mixed`: Find, a common word (ms) | 0.428 | 0.463 | -0.0 %, marked for the time only (the same work) |
| Each other case of the five documents | – | – | no mark |

The typed character in the table of 20,000 rows is 579 million
instructions, from 959 with the first pull request alone: what is
left is mostly the map of the caret, a parse of all of the table after
each key (the next pull request). The heap did not change: the cells
of the rows are in their place.

## The map of the caret in a large table is of its row (2026-12-06)

The third of the three pull requests, with the two before it. The
same five documents against origin/main, four runs each, the Mac at a
load of 13 to 50.

| | Base | Change | Instructions |
| --- | --- | --- | --- |
| `table-mixed20`: a typed character at a caret that a click put in the view (CPU ms) | 368 | 11.3 | -96.8 %, marked |
| `table-mixed20`: a step of the caret (CPU ms) | 1.73 | 1.39 | -26.8 %, marked |
| `table-mixed20`: CPU for the full run (ms) | 20,521 | 13,337 | -52.2 %, marked |
| `table-mixed`: a typed character at a caret (CPU ms) | 36.6 | 3.41 | -95.3 %, marked |
| `table-mixed`: a step of the caret (CPU ms) | 0.349 | 0.438 | -36.6 %, marked (the time is up, ±32 %) |
| `table`: a typed character at a caret (CPU ms) | 9.28 | 2.59 | -84.4 %, marked |
| `table`: a step of the caret (CPU ms) | 0.415 | 0.549 | -47.1 %, marked (the time is up, ±25 %) |
| `table`: all of the document laid out, by frames (CPU ms) | 302 | 303 | +1.1 %, marked |
| `table`: a copy of all of the text (ms) | 0.195 | 0.321 | -3.4 %, marked for the time only |
| `long`: scroll frame, glyphs ready, mean (CPU ms) | 0.486 | 0.426 | +0.5 %, marked for the time only |
| `table-mixed20`: Find, a common word (ms) | 3.92 | 4.44 | -0.0 %, marked for the time only |
| Each other case of the five documents | – | – | no mark |

The typed character in the table of 20,000 rows is 208 million
instructions, of 6,400 on main (959 with the first pull request,
579 with the second). The times of a step of the caret that went up
have fewer instructions, by a third and by half: the time of such a
short case is the Mac at that load. The 1.1 % of the layout of all of
`table` by frames is not in the first two pull requests and has no
code of this one in its path (a layout of frames moves no caret): to
measure again.

`app.py` with Release builds of the base of the stack (6dea6456) and
of this pull request (the three together), ten launches of each in
turns, load 37:

| | Base | Change | |
| --- | --- | --- | --- |
| `short`: launch to the first document frame, drawn (ms) | 531 | 534 | not marked |
| `short`: CPU / instructions / memory 6 s after the frame | 462 ms / 2,961 M / 72.1 MB | 503 ms / 2,991 M / 72.2 MB | not marked |
| `long`: launch to the first document frame, drawn (ms) | 523 | 531 | not marked |
| `long`: CPU / instructions / memory 6 s after the frame | 567 ms / 3,434 M / 81.0 MB | 512 ms / 3,378 M / 80.1 MB | not marked |
| `long`: highest memory until then (MB) | 181 | 174 | marked (lower) |
| `table-mixed20`: launch to the first document frame, drawn (ms) | 582 | 580 | not marked |
| `table-mixed20`: CPU / instructions / memory 6 s after the frame | 527 ms / 3,558 M / 87.4 MB | 524 ms / 3,557 M / 87.1 MB | not marked |

The launch does not edit a table, so the app shows the same work. The
lower highest memory of `long` has no cause in these changes.

## Tab and Shift-Tab in native Edit Mode (2026-12-06)

A new command for two keys (`mdcore_indent`, `document.tab_edit`), and
the view's `insertTab:` and `insertBacktab:`; no step of a frame, a
parse, or a layout changed. `core.py --base origin/main` (short and
long, four runs, load 4) has one mark, the median of a scroll frame
with its glyphs ready for `long` (0.272 to 0.291 ms, +7.2 %), a time of
a path that the change does not touch, with no count of instructions
for it; the mean of the same frames has the same instructions (+0.5
%). The caret walk now presses Tab and Shift-Tab and checks that Undo
gives the source of before; it passed. `app.py`, Release builds of the
base (afc73736) and of the change in turns, ten launches of each
document (load 30 in the run; a first run stopped at a first launch
that drew no frame in 30 s at that load):

| | Base | The change | Difference |
| --- | --- | --- | --- |
| Launch to the first document frame, drawn, short / long (ms) | 514 / 509 | 507 / 515 | not marked |
| CPU of the app process 6 s after the frame, short / long (ms) | 475 / 499 | 474 / 491 | not marked |
| Instructions then, short / long (millions) | 2946 / 3340 | 2948 / 3338 | +0.1 % / -0.1 % |
| Memory then, short / long (MB) | 59.3 / 79.2 | 59.6 / 79.4 | not marked |

## Text alignment in the native page (2026-12-06)

The first of three pull requests for the Reading settings, on top of
Tab and Shift-Tab. `core.py --base origin/main` (short and long, four
runs, load 3): the setting is the document's own alignment there, and
nothing of a frame, a parse, or a layout moved. One mark, a change of
the text of `long` (+1.7 % instructions, the time the same), was not
there in a run of that case alone (-0.1 %): work of other threads in
the full run.

`core.py --base origin/main --documents all` (main 097ff5ec, so Tab and
Shift-Tab below it are in the numbers too; all eleven documents, load 6)
has four marks. Three are times with the same instructions: a Find
search of `short` (-17.8 %), the median of a frame with glyphs ready of
`cjk` (-6.2 %), and a change of the text of `table` (-13.7 %). One is
fewer instructions: a step of the caret in `table` (-12.1 %). No case
is more work.

`app.py`, a Release build of this pull request against main (afc73736,
the base of the stack), ten launches of each document in turns:

| | Base | The change | Difference |
| --- | --- | --- | --- |
| Launch to the first document frame, drawn, short / long (ms) | 495 / 504 | 510 / 497 | not marked |
| CPU of the app process 6 s after the frame, short / long (ms) | 451 / 477 | 459 / 471 | not marked |
| Instructions then, short / long (millions) | 2951 / 3340 | 2910 / 3312 | -1.4 % (marked) / -0.8 % |
| Memory then, short / long (MB) | 59.5 / 79.5 | 59.3 / 79.4 | not marked |

## Line breaks of the source in the native page (2026-12-06)

The second of three pull requests for the Reading settings. A core with
no style has the default of the app now, Strict line breaks off: a
line break of the source in a paragraph is a line break, and the
documents of `core.py` are laid out with more lines than the base lays
them out. `core.py --base origin/main` (short and long, four runs, load
6) has eight marks; the one that is more work is a typed character at
a caret that a click put in the view: +76.4 % instructions for `short`
(1.24 to 1.90 ms), +8.3 % for `long`. The click is at the same point of
the view, which the taller paragraphs put in other text. With the core
made to join the lines, as the base does (a run of that case only), the
same case is -0.4 % / +0.2 % instructions: the code of the change costs
nothing there, the other document does. The other marks are 1 to 3.5 %
fewer instructions, of the same cause.

`core.py --base origin/main --documents all` (main 097ff5ec, with the
two pull requests below; all eleven documents, load 3) shows the same
cause in two more documents. `paragraph` is one paragraph of many
source lines: as lines of their own they are much less work than one
long paragraph to break, so its first view is -86 % instructions (129
to 19.2 ms), a new width and a change of the text -91 % (117 to 11.7
ms, 115 to 8.68 ms), and the full run -88 %. Only the frames through
all of it are more work (+16.3 % instructions, 3.80 to 6.59 ms): more
lines to draw. `real` is 10 % fewer instructions for its first view and
its full run, and all of it laid out is -4.8 % instructions (the time
+19 %, not in the instructions). `front` has the typed character at a
caret of `short` again (+74.2 %), with the same cause. No other case is
more work.

`app.py`, a Release build of this pull request against main (afc73736),
ten launches of each document in turns (load 4):

| | Base | The change | Difference |
| --- | --- | --- | --- |
| Launch to the first document frame, drawn, short / long (ms) | 499 / 523 | 493 / 514 | not marked |
| CPU of the app process 6 s after the frame, short / long (ms) | 454 / 496 | 450 / 486 | not marked |
| Instructions then, short / long (millions) | 2950 / 3340 | 2910 / 3311 | -1.4 % (marked) / -0.9 % |
| Memory then, short / long (MB) | 59.6 / 79.5 | 59.5 / 79.4 | not marked |

## Character and word spacing in the native page (2026-12-06)

The last of the three pull requests for the Reading settings, with the
two below it and the fixes of `/simplify` in each. The spacing is 0
with no style, so the benchmark has none of it; the numbers are of the
three together. `core.py --base origin/main` (short and long, four
runs, load 8) has the marks of the line breaks of the pull request
below (a typed character at a caret, +74.3 % / +10.6 % instructions,
a click in other text of the documents that have more lines now), and
one more: a copy of all of the text of `long`, +92.2 % instructions,
which a run of that case alone does not have (-0.6 %): work of other
threads in the full run.

`core.py --base origin/main --documents all` (main 097ff5ec, with the
two pull requests below; all eleven documents) has the marks of
the line breaks above, with the same sizes (`paragraph` -86 to -91 %
instructions, a typed character at a caret of `short` and `front` +77 %
and +74 %). Four marks are new, all small: a new width and a typed
character at a caret in `table` (+1.1 % and +2.2 % instructions), the
start of `notes` (+3.4 %), and the full run of `front` (+1.2 %).

`app.py`, a Release build of the three pull requests against main
(afc73736, the base of the stack), ten launches of each document in
turns (load 5):

| | Base | The change | Difference |
| --- | --- | --- | --- |
| Launch to the first document frame, drawn, short / long (ms) | 494 / 497 | 490 / 498 | not marked |
| CPU of the app process 6 s after the frame, short / long (ms) | 452 / 476 | 445 / 469 | not marked |
| Instructions then, short / long (millions) | 2950 / 3343 | 2907 / 3311 | -1.5 % (marked) / -1.0 % |
| Memory then, short / long (MB) | 59.6 / 79.4 | 59.5 / 79.3 | not marked |

## Pictures that are pasted or dragged in native Edit Mode (2026-12-07)

The view takes a paste and a drag of pictures (`putImage`, the drag
methods of the page area), and the core gives text with line breaks
that is pasted into a cell of a table the break of a cell
(`document.cell_text`, one look at the block of the caret for each
`mdcore_insert` and `mdcore_paste`). No step of a frame, a parse, or a
layout changed. `core.py --base origin/main` (2921cb1b; short and long,
four runs, load 6 to 8) marks no difference, also not for the cases of
a typed character. `app.py`, Release builds of the base (2921cb1b) and
of the change in turns, ten launches of each document (load 8, so the
times have more noise than the instructions), marks none either:

| | Base | The change | Difference |
| --- | --- | --- | --- |
| Launch to the first document frame, drawn, short / long (ms) | 535 / 555 | 569 / 557 | not marked (±13 % and ±22 % for short) |
| CPU of the app process 6 s after the frame, short / long (ms) | 540 / 572 | 564 / 560 | not marked |
| Instructions then, short / long (millions) | 3090 / 3500 | 3134 / 3504 | +1.4 % (±14 % and ±13 %, not marked) / +0.1 % |
| Memory then, short / long (MB) | 52.9 / 72.6 | 53.2 / 72.8 | not marked |

The paste and the drop themselves have no case: they run one time for
an action of the reader, with the save of a file, which is most of
their time (on the main thread, as the copy of Replace… is).

## Containers: a block knows the quotes and items around it (2026-12-07)

The first of three pull requests for alerts. The parser keeps a stack
of the quotes and the items of lists that are open, and each block gets
their kinds (`Shape.nest`), how many start at it (`opens`), and how
many end at it (`closes`); the layout draws one bar for a quote of many
blocks. `Shape` is no larger: the new fields took the room of a heading
level that was an `int`.

A first `core.py --base origin/main --documents all` found a bug of the
change: a change of the text in the middle of `prose` was +465 %
instructions (the time the same, 8.2 to 8.6 ms), and so in a run of
that case alone. The parse of a piece compares two blocks after the
edit with the ones of the document, and parses only to the end of the
last one; a quote that goes on after it ends there in that parse, so
the block had another `closes`, the compare failed, and the edit was a
parse of all of the document (`first 0`, 4,300 blocks, in the place of
9). The compare now leaves `closes` of that last block out (the
document keeps its own of these blocks), and a test checks such an
edit (`containers_test.odin`). The `paragraph` parse mark of that run
(+142 %) was not there in a run of that case alone (-0.1 %).

The run again with the fix (all eleven documents, load 32: the times
have the noise of that load) has four marks of instructions: the parse
of `long`, +1.2 % (7.14 to 7.41 ms), the work of the stack of
containers for each block; and three that are fewer: the way to the
end of `paragraph` (-1.2 %), a typed character at a caret in `real`
(-2.0 %), and one in the middle of `pictures` (-1.0 %). One time mark,
the way to the end of `diagrams` (-9.6 %), has the same instructions.

`app.py`, Release builds of main (f32f46f5) and of the change in turns,
ten launches of each document (load 4.5):

| | Base | The change | Difference |
| --- | --- | --- | --- |
| Launch to the first document frame, drawn, short / long (ms) | 555 / 620 | 556 / 625 | not marked |
| CPU of the app process 6 s after the frame, short / long (ms) | 499 / 567 | 500 / 565 | not marked |
| Instructions then, short / long (millions) | 3027 / 3416 | 3014 / 3418 | -0.4 % / +0.1 % |
| Memory then, short / long (MB) | 52.7 / 72.4 | 52.7 / 72.5 | not marked |

## Alerts and callouts in the native page (2026-12-07)

The second of three pull requests for alerts: the parser copy reads the
tags of alerts (`MD_FLAG_ADMONITIONS` with `alert-tags.patch`), and the
layout draws a card for each alert, with an icon of the gray atlas and
the title of its kind. The documents of `core.py` have no alert, so it
measures the cost of the flag and of the reads of the containers of
each block (`nest_x`, `quoted`, `alert_room`), not of the cards: with
no alert, a layout makes no card record. A first run of `core.py --documents all` had a base that moved
during it (the merge of main into the pull request below, with the
pictures of #806), so its marks were of that code; the run again
against the same base (`origin/refactor/core-containers`, 2060e0d2;
all eleven documents, load 36, so the times have the noise of that
load) has one mark of more instructions: the parse of `prose`, +4.1 %.
A run of that case alone (load 4) has it at +0.6 %, not marked, and
the parse of `long` at +0.7 %. The other marks are three times with
the same instructions and one case with 1.4 % fewer.

`app.py`, Release builds of the pull request below (b84b089c) and of
this one in turns, ten launches of each document (load 4.3):

| | Base | The change | Difference |
| --- | --- | --- | --- |
| Launch to the first document frame, drawn, short / long (ms) | 542 / 511 | 512 / 527 | not marked |
| CPU of the app process 6 s after the frame, short / long (ms) | 509 / 509 | 494 / 554 | not marked |
| Instructions then, short / long (millions) | 3023 / 3423 | 3032 / 3433 | +0.3 % / +0.3 % |
| Memory then, short / long (MB) | 52.9 / 72.6 | 52.9 / 72.7 | not marked |

## Front matter: the font of code, tokens, values that change in place, and rows that a drag selects (2026-12-08)

The panel of front matter is in the font of code with a token behind
each item of a sequence, a reader changes a value in a text view of the
host over the value, and a drag selects whole rows of the panel
(`Panel.rows`, `front_drag`). The font of code is a second font for a
document with no code: its glyphs are made new in the first frame of a
new process. `core.py --base origin/main --documents short,long,front`
(27a2bac9; four runs, load 6 to 11) marks no difference for the short
and the long document, which have no front matter. For `front`:

| | Base | The change | Instructions |
| --- | --- | --- | --- |
| Layout of the first view and its frame, fonts and glyphs new (ms) | 11.5 | 12.0 | +5.0 % (marked) |
| The same in a later view of the process (ms) | 2.36 | 2.40 | -1.3 % |
| A new width at the end: layout and frame (ms) | 8.50 | 8.50 | -5.1 % |
| All of the document laid out, by frames through it (CPU ms) | 5.29 | 4.77 | -2.0 % |
| Heap at the first frame (MB) | 6.43 | 6.49 | – |

The 5 % of the first view (8 million instructions, about 0.5 ms) is the
glyphs of the second font, one time for a process. A pointer that moves
over the panel swaps two colors and makes no layout (`panel_point`).
The cases ran before the last changes to the drag of rows, which no
case of the benchmark runs: a drag in the text of a document with a
panel has one look at the card more for each event (`panel_row_at`).

`app.py`, Release builds of the base (27a2bac9) and of the change in
turns, ten launches of each document (load 4 to 11, so the times have
more noise than the instructions), marks no difference:

| | Base | The change | Difference |
| --- | --- | --- | --- |
| Launch to the first document frame, drawn, short / long / front (ms) | 645 / 628 / 611 | 575 / 615 / 608 | not marked (±8 to 13 %) |
| CPU of the app process 6 s after the frame, short / long / front (ms) | 516 / 533 / 505 | 508 / 527 / 501 | not marked |
| Instructions then, short / long / front (millions) | 3424 / 3846 / 3469 | 3424 / 3847 / 3486 | +0.0 % / +0.0 % / +0.5 % (not marked) |
| Memory then, short / long / front (MB) | 58.7 / 78.6 / 60.1 | 58.5 / 78.4 / 60.2 | not marked |

## Alerts that fold, with a slide of the body (2026-12-09)

The third of three pull requests for alerts: a callout with a fold mark
opens and closes at a click on its title in Read mode, and its body
slides. For a document with no alert the change is in three places of
each run: a layout asks for each block in a quote if a closed alert
hides it (`block_hidden`, a read of `quote_depth` for the others), a
change of the document looks at the block before and after it
(`folds_spread`), and each frame has one more value for the shader
(`fade`, with a multiply in the fragment) and draws its quads in the
last of three bands (`renderer.Slide`). The documents of `core.py` have
no alert that folds, so it measures that cost and not a slide.

`core.py --base origin/main --documents all` (4130c283; four runs, load
21, so the times have the noise of that load) marks one difference of
all eleven documents: the start of the system for `cjk`, 36.7 to
45.4 ms with 2.0 % fewer instructions, which is the load. The frame of
a scroll with its glyphs ready has from 1.1 % fewer to 0.6 % more
instructions in ten documents and 2.9 % more in `paragraph` (0.63
million instructions, not marked).

`app.py`, Release builds of the base (4130c283) and of the change in
turns, ten launches of each document, marks no difference:

| | Base | The change | Difference |
| --- | --- | --- | --- |
| Launch to the first document frame, drawn, short / long (ms) | 660 / 662 | 654 / 663 | not marked (±10 to 13 %) |
| CPU of the app process 6 s after the frame, short / long (ms) | 505 / 607 | 510 / 606 | not marked |
| Instructions then, short / long (millions) | 3577 / 4686 | 3580 / 4683 | +0.1 % / -0.1 % |
| Memory then, short / long (MB) | 54.7 / 77.1 | 54.9 / 77.0 | not marked |

The frames of a slide were not measured: about 26 frames after a click,
each with three draws of the same quads, and a new display list for
each of the twelve steps of the chevron.

## Table columns that the reader sets, and wide tables that scroll sideways (2026-12-10)

A table of the page itself that is too wide for the text is no longer
made as narrow as the text: only its columns over 24 sizes of the text
get narrower, and what is still too wide scrolls sideways. So the cells
of such a table wrap less, its rows are lower, and all of the table is
shorter. That is a change of what the page shows, and the numbers below
are of it, not of a faster or slower way to do the same work. The drag
of an edge and the line on it cost nothing in a document where the
pointer is on no edge.

`core.py --base origin/main --documents table,table-mixed,prose`
(4426c4bb; four runs, load 5, so judge from the instructions):

| | origin/main | The change | Instructions |
| --- | --- | --- | --- |
| `table`: to the end, layout and first frame there (ms) | 11.8 | 8.75 | -33.5 % |
| `table`: all of the document laid out, by frames through it (CPU ms) | 221 | 180 | -36.1 % |
| `table`: scroll frame, glyphs ready, mean (CPU ms) | 0.510 | 0.516 | +3.6 %, not marked |
| `table-mixed`: to the end, layout and first frame there (ms) | 51.3 | 13.3 | -78.9 % |
| `table-mixed`: a new width at the end (ms) | 35.2 | 9.49 | -76.0 % |
| `table-mixed`: a change of the text in its middle (ms) | 34.3 | 9.83 | -68.8 % |
| `table-mixed`: all of the document laid out (CPU ms) | 597 | 228 | -46.4 % |
| `table-mixed`: frame after a jump to the top (CPU ms) | 9.62 | 13.0 | +25.8 % |
| `prose`: layout of the first view and its frame (ms) | 11.3 | 12.4 | +19.2 % |
| `prose`: the same in a later view (ms) | 2.46 | 2.78 | +14.4 % |

The two that cost more are of the same cause: lower rows, so a view has
more rows and more text. `prose` has a table in its first view; with the
sideways scroll turned off for one run, its first view has the
instructions of `origin/main` to 0.1 % (100 million, against 120 with
the scroll). The other nine documents of `core.py` (a run of all of
them before the cut below) have no marked difference in instructions
that is not of a table.

A first run showed 25 % to 44 % more instructions for a scroll frame of
the two table documents: a frame also shaped the lines of the cells
that were out of the view at the right, and made their quads. A frame
now leaves out a line that is more than 24 points out of the view at a
side (`LINE_SIDE_ROOM` in `display`), and the scroll frames are at the
numbers of `origin/main` again (not marked).

`app.py`, Release builds of the base (4426c4bb) and of the change in
turns, ten launches of each document:

| | Base | The change | Difference |
| --- | --- | --- | --- |
| Launch to the first document frame, drawn, short / long (ms) | 676 / 676 | 661 / 592 | -2.2 % / -12.4 % (marked for long) |
| The start of the process to the drawn frame, short / long (ms) | 570 / 572 | 544 / 544 | not marked (±10 to 15 %) |
| CPU of the app process 6 s after the frame, short / long (ms) | 508 / 592 | 513 / 603 | not marked |
| Instructions then, short / long (millions) | 3537 / 4641 | 3533 / 4632 | -0.1 % / -0.2 % |
| Memory then, short / long (MB) | 69.2 / 91.1 | 69.0 / 90.9 | not marked |

The marked time of `long` is not of the change: the instructions are the
same to 0.2 %, and the time from the start of the process is not
marked, so the difference is in the time of the `open` command.

Not measured: a drag of an edge on a table of many rows (each step lays
out all the rows that had records), and a step of the sideways scroll
(it moves each line and each record of the table). Both are in the open
work of `AGENTS.md`.

## Rows and columns of a table that the menu adds, deletes, and moves (2026-12-11)

The edits run for one item of a menu, and the page asks for the cell at
a point only for a press of the right button: no code of a launch, a
frame, or a key changed. The numbers are the check that nothing else
moved. The base is the branch before it
(`feature/native-table-column-resize`, e088c441).

`app.py`, Release builds, ten launches each:

| | Base | The change | Difference |
| --- | --- | --- | --- |
| `short`: instructions of the app process, 6 s after the frame (millions) | 3557 | 3565 | +0.2 % |
| `short`: memory then (MB) | 68.9 | 69.2 | +0.4 % |
| `short`: the start of the process to the drawn frame (ms) | 598 ±8 % | 531 ±13 % | -11.2 %, marked |
| `long`: instructions of the app process (millions) | 4667 | 4675 | +0.2 % |
| `long`: memory then (MB) | 91.1 | 91.3 | +0.2 % |
| `long`: launch to the first document frame, drawn (ms) | 634 ±9 % | 693 ±8 % | +9.4 %, marked |

The two marked times go in opposite directions with the same
instructions: the load of the Mac, not the change.

`core.py --base feature/native-table-column-resize --documents
short,long,table,table-mixed` (four runs): no row differs by its
instructions but "Copy of all of the text" of `long`, +48.6 % in the
first run and -31.1 % in a second run of `long,table`. That case of
`long` moves by ±32 % to ±45 % from run to run in the two builds, so it
says nothing here; `table`, whose copy goes through the code that
changed (the line of the alignments), is at +0.2 %.

## Controls on the edges of a table that open its menus (2026-12-11)

In native Edit Mode the page asks for the cell under the pointer at each
move of the pointer (`mdcore_table_cell_near`), which is new work on a
path that runs often. No code of a launch, a frame, or a key changed.
The base is `main` (137c73c7).

`app.py`, Release builds, ten launches each:

| | Base | The change | Difference |
| --- | --- | --- | --- |
| `short`: instructions of the app process, 6 s after the frame (millions) | 3577 | 3583 | +0.2 % |
| `short`: memory then (MB) | 68.7 | 69.2 ±6 % | +0.7 % |
| `short`: launch to the first document frame, drawn (ms) | 652 ±9 % | 684 ±15 % | +5.0 %, not marked |
| `long`: instructions of the app process (millions) | 4682 | 4685 | +0.1 % |
| `long`: memory then (MB) | 91.0 | 91.5 ±5 % | +0.4 % |
| `long`: launch to the first document frame, drawn (ms) | 656 ±10 % | 699 ±9 % | +6.5 %, not marked |

The program marked no row: the launch times are in the spread of the
runs, with the same instructions.

`core.py --base origin/main --documents short,long,table,table-mixed`,
on a busy Mac (load 4.1): two rows marked, the 99th scroll frame of
`short` (+12.1 % of time, mean instructions +0.8 %) and the heap of
`table-mixed` after the scroll passes (9.03 to 9.18 MB). A second run of
`short,table-mixed` has the two at +0.2 % and -0.7 %, and marks a step
of the caret in `short` (+3.4 % of instructions), which was -2.6 % in
the first run. No row is marked in the two runs: the noise of the runs.

The look at the pointer, from the code and not measured: a point in no
table is two binary searches (the part, the box); a point in a table is
also a loop over its columns in the records of its frame, so its time
does not grow with the rows. The row is a walk of the rows that are
laid out (`table_grid`), and the look does it only for a point at most
24 points from the left edge of the table, and the host does not ask
again while the pointer stays in the same row there. A press on the
control of a column selects the column with the caret in the header
row: with the caret in the last row, the selection laid out all of the
rows, 351 to 376 ms for 20,000 rows (the table edits section above).

In the app (Debug build, the core at `-o:speed` as in Release), a
table of 4 columns and 20,000 rows, timers around the calls, the real
pointer:

| | Part of the table laid out | All of it laid out |
| --- | --- | --- |
| The look at a move of the pointer, in the table (µs, median) | 4 | 5 |
| The same at the left edge, with the row (µs, median / most) | 4 / 27 | 33 / 226 |
| A press on the control of a column (ms) | 0.32 to 0.39 | 1.9 to 3.4 |
| A press on the control of a row (ms) | 0.13 | – |

The press on a column took 27 to 33 ms first. Two maps of all of the
table were in it: the caret in the header cell had no map of the rows
around it (the map of the first row did not cover the start of the
header line), and `address_of` mapped all of the block for the end of
the selection in the last row. The map of the first row now covers the
header from the start of the table, and `address_of` and `source_of`
take the map of the rows around the offset or the cell. A click in a
header cell of a large table had the same 20 ms and has it no more.
The rest of the press with all rows laid out is the box of the
selection over them. A row index that the layout keeps (a binary search
for the row, with no walk) is the next step for the look at the left
edge and for that box.

`core.py --base origin/main` again after the change of the maps (load
3.4): one row marked, a change in the middle of `table` (+7.5 % of time,
+0.0 % of instructions), and no row differs by its instructions: the
documents of the benchmark have no caret in a header and no selection
that ends far from the caret.

## Colors of Scala code (2026-12-14)

The syntax extension has a grammar of Scala, and two matchers that the
grammars of YAML and PHP had for themselves are shared now
(`regex.odin`). A grammar is built at the first block of its language,
so a document with no Scala block does no new work. M3 Pro, 36 GB,
macOS 27.2.1. The base is `origin/main` (e96a377d). The short routine:
four runs for the core, ten launches for the app, the two builds in
turns.

`app.py`, Release builds, ten launches each (load 5.8):

| | Base | The change | Difference |
| --- | --- | --- | --- |
| `short`: instructions of the app process, 6 s after the frame (millions) | 3576 | 3576 | +0.0 % |
| `short`: memory then (MB) | 64.6 ±8 % | 60.6 ±8 % | -6.2 %, not marked |
| `short`: the start of the process to the drawn frame (ms) | 568 ±13 % | 531 ±13 % | -6.5 %, not marked |
| `long`: instructions of the app process (millions) | 4679 | 4682 | +0.1 % |
| `long`: memory then (MB) | 82.3 ±6 % | 82.7 ±6 % | +0.5 % |
| `long`: the start of the process to the drawn frame (ms) | 564 ±15 % | 525 ±12 % | -7.0 %, not marked |

The program marked no row.

`core.py --base origin/main --documents short,long`: no row is marked,
and each case has the instructions of the base within 2.4 %, but the
copy of all of the text of `long` (-31.0 %), a case that moves by ±32 %
to ±45 % from run to run in the two builds.

A document that is full of the change (not in `corpus.py`): 200 code
blocks of Scala, 53 lines each (the sample `real.txt` of the oracle),
with one line of text between two blocks (294 KB). The base has no
grammar of Scala, so it shows the blocks in one color: the rows are the
cost of the colors.

| `scala`, 200 blocks | Base | Change | Instructions |
| --- | --- | --- | --- |
| Layout of the first view and its frame, fonts and glyphs new (ms) | 4.97 | 4.92 | +2.1 %, marked |
| The same in a later view of the process (ms) | 0.971 | 0.982 | +6.0 % |
| To the end: layout and first frame there (ms) | 10.1 | 12.4 | +12.8 %, marked |
| A typed character at the end of the text (CPU ms) | 0.935 | 0.992 | +10.0 %, marked |
| A typed character at a caret that a click put in the view (CPU ms) | 1.20 | 1.13 | +9.1 %, marked |
| Find: a step to the next match (ms) | 0.134 | 0.149 | +13.7 %, marked |
| All of the document laid out, by frames through it (CPU ms) | 234 | 335 | +11.3 %, marked |
| Heap with all of the document laid out (MB) | 7.79 | 8.34 | +7.2 %, marked |

The same order as the colors of the first languages on a document of
200 code blocks (2026-12-03: +9.1 % for the first view, +29.7 % for a
typed character at the end). The work of the grammar stays below 1.5
of the limit of 64 for a byte on each test text of Scala.

## A record of each row of a table, for the rows in a range (2026-12-12)

The layout keeps a record of each row of a table that is laid out (its
top, its first record, its first line). The frame of a view, the
highlights of text and of Find, the looks at the pointer (text, link,
picture, cell), a click, the line of the caret, the box of selected
cells, and the edit of rows find their rows with a binary search, and
no more walk all the records of the table. One walk over the table
stays: after an edit of rows, `cells_of` gives each text of a cell its
new cell. The base is `main` with the controls on the edges of a table
(#820).

In the core, a table of 4 columns and 20,000 rows, all laid out
(timers in a test, `-o:speed`, three turns each):

| | Base | The change |
| --- | --- | --- |
| The look at the left edge, with the row (`table_cell_at`, µs, median / most) | 25.8 / 40 | 0.1 / 1.8 |
| The box of a selected column of all rows (`selection_quads`, µs, median) | 21.7 | under 0.1 |
| A frame of the view in the middle of the table (`display`, µs, median) | 156 | 9 |
| The look for text at the pointer and the reader's place (`text_at` and `place_at`, µs, median) | 77 | 0.3 |
| A click (`caret_hit`: the line at the point, then the place of the caret on it, µs, median) | 197 | 8.5 |

The frame has the same 481 quads in the two builds. A click looked at
each line of the table two times: for the line nearest to the point
(`hit_test`), and for the line of the caret that it found
(`line_of_byte`, which each place of a caret in a table uses: each key
and each frame with the caret there). Both look at the rows around the
point or at the row of the cell now. The click numbers are from a later
run, against `main`. A record of a row
is 12 bytes: 240 KB for 20,000 rows. A box (each block) has 8 bytes
more.

`app.py`, Release builds, ten launches each:

| | Base | The change | Difference |
| --- | --- | --- | --- |
| `short`: instructions of the app process, 6 s after the frame (millions) | 3598 | 3596 | -0.1 % |
| `short`: launch to the first document frame, drawn (ms) | 617 ±8 % | 582 ±12 % | -5.7 %, not marked |
| `long`: instructions (millions) | 4706 | 4705 | -0.0 % |
| `long`: memory then (MB) | 82.6 | 82.6 | -0.0 % |
| `table`: instructions (millions) | 3463 | 3462 | -0.0 % |
| `table-mixed20`: instructions (millions) | 4221 | 4217 | -0.1 % |
| `table-mixed20`: memory then (MB) | 86.6 | 86.7 | +0.1 % |
| `table-mixed20`: launch to the first document frame, drawn (ms) | 649 ±8 % | 609 ±10 % | -6.2 %, not marked |

The program marked no row.

`core.py --base origin/feature/native-table-handles --documents
short,long,table,table-mixed`, two runs (load 14, then 2.3): each
marked row of `table` and `table-mixed` has fewer instructions, -1 % to
-19 % (a typed character at the end of `table-mixed`), Find -4.9 %,
Select All -79 %. No row has more instructions. The rows marked by time
only (`short` typing +24 % in the busy run, `long` Find +6 to +9.5 %)
have the same instructions: the noise of the runs.

## An address in a table keeps its row across an edit (2026-12-12)

An edit in a table moved the reader's place, the selection ends, and
the Find match to the top of the table: on each key the view went there,
and the scroll to the caret brought it back some rows lower. An address
in the rows that the edit did not change keeps its row now. The base is
the record of each row of a table (#823).

`app.py`, Release builds, ten launches each: no row marked for a
regression. `short`, the start of the process to the drawn frame:
581 ±10 % to 529 ±12 % (the time only; the instructions are the same,
4731 and 4735 million). `table` and `table-mixed20`: the same
instructions (+0.0 %, +0.1 %) and memory.

`core.py --base perf/native-table-row-index --documents
short,long,table,table-mixed`:

| | Base | The change |
| --- | --- | --- |
| `table`: a typed character at a caret that a click put in the view, instructions | | -7.6 % |
| `table-mixed`: the same, instructions | | -5.9 % |
| `table`: a new width at the end, and a change of the text in its middle, instructions | | +1.1 % each |

A key in a table no longer moves the reader's place, so the layout
lays out no rows at the top of the table for it. The +1.1 % of `table`
is in the two rows that compare the rows of a table; the times of the
two are 8.84 to 8.74 ms and 8.74 to 7.67 ms. No other row is marked by
its instructions.

`core.py --base perf/native-table-row-index --documents all` (each
document, for the change of the layout): no row marked for a
regression. `table`: a step of the caret to the left or to the right,
-36.3 % instructions (0.317 to 0.229 ms), a typed character at a caret
that a click put in the view, -9.9 %, and a new width at the end,
-1.2 %. `prose`: a change of the text in its middle, 8.29 to 7.62 ms
(the time only; the instructions are +0.2 %).

## The color lookups take their list (2026-12-12)

The tests of the color extensions set a global list at the same time
and failed at random; the lookups take a list now, and the app's
lookups pass the global one (one more call for each code block). The
base is #824.

`app.py`, Release builds, ten launches each: no row marked. The
instructions of `short`, `table`, and `table-mixed20` are the same
(-0.1 %, +0.0 %, +0.0 %), and so is memory.

`core.py --base fix/native-table-edit-keeps-reader-place --documents
short,long,table,table-mixed`: no case of `short`, `long`, or `table`
marked by its instructions. `table-mixed`: the frame after a jump to
the top +1.6 % instructions (11.4 to 10.0 ms), and the heap after the
scroll passes and with all laid out 9.07 to 9.18 MB and 12.5 to
12.6 MB (+1.2 %). The change has no memory of its own and no work for
tables, so these are of the runs, from one run only.

## Expand Table opens a table in a native window (2026-12-14)

A small control at the top right corner of a table opens the table
alone in a window of the native renderer; the core gives the table as
Markdown (`mdcore_table_markdown`). The look at the pointer is the one
the controls of a table already had (`mdcore_table_cell_near`), now
also in Read mode. The base is #825.

`app.py`, Release builds, ten launches each: no row marked. The
instructions of `short`, `long`, `table`, and `table-mixed20` are the
same (-0.1 % to +0.8 %, inside their spread), and so is memory.

`core.py --base fix/extension-tests-no-shared-colors --documents
short,long,table,table-mixed`: one row marked, `table` parse -1.0 %
instructions (1.30 to 1.31 ms). The core change is a new call that the
benchmark does not make, so this is of the runs.

## The Row and Column menus of a table in Read mode (2026-12-14)

The controls on the edges of a table and the Row and Column menus of
the right button work in Read mode too, and an edit saves the file at
once. In the core, `mdcore_table_op` in a view with no caret changes
the source with `edit_away`; no other path changed. The base is `main`
with Expand Table (#831).

`app.py --renderer native --documents short,table`, Release builds,
ten launches each: no row marked; the instructions are the same
(+0.1 %), and so is memory.

`core.py --base origin/main --documents short,long,table`: no case
marked. The benchmark makes no table edit, so this is the check that
the rest is the same.

## No column edge line while a table scrolls sideways (2026-12-14)

The line of a column edge showed for a moment at each edge that went
under the pointer while a wide table scrolled sideways. The host now
shows an edge only after the page and the tables have stopped for
0.15 s; no core change. Each move of the page or a table moves the
date of one timer, so the cost is in the scroll, not in the launch.

`app.py --renderer native --documents short,table`, Release builds of
`main` and the change, ten launches each: no row marked; the
instructions are the same (+0.0 %, +0.1 %), and so is memory.

## Quick Look previews with the native page (2026-12-15)

With the renderer setting on native, the Quick Look extension draws a
preview with the native page. No core change. The measure is the
preview itself: `qlmanage -p` with a Release copy of the app, the
extension stopped before each run, web and native in turns, six runs,
medians. "Window": the preview window is on the screen. "Text": the
first text of the document is on the screen.

| Document | Window, web | Window, native | Text, web | Text, native |
| --- | --- | --- | --- | --- |
| 9 KB, no picture | 630 ms | 499 ms | 817 ms | 545 ms |
| README, 26 KB, 7 web pictures | 590 ms | 503 ms | 774 ms | 546 ms |

The first web run after a pause was 1255 / 1516 ms (WebKit starts its
processes); the native runs do not have such a run.

Memory (`footprint`, 4 s after the open). Web: the extension and the
WebKit processes that it starts. Native: the extension, and for a
document with web pictures the service that loads them (about 17 MB).

| Document | Web | Native |
| --- | --- | --- |
| 9 KB, no picture | 30 + 60 MB | 41 MB |
| README, 7 web pictures | 29 + 66 MB | 140 MB + service |
| 2 web pictures | not measured | 43 MB + service |

The README is not smaller in memory with the native page, and the
cause is not in the page. Its logo is an animated SVG drawing, so the
page draws frames all the time, and a process that draws Metal frames
has about 90 MB more of the system's graphics memory for as long as it
draws (`footprint`: "Owned physical footprint (unmapped) (graphics)",
33 blocks). Measured on 2026-12-15, macOS 27.2, Apple Silicon:

| Case | Still | While it draws frames |
| --- | --- | --- |
| The app, a changelog with no picture, native page | 75 MB | 186 MB (a scroll), then 93 MB |
| The app, only a still copy of the logo | 74 MB | — |
| The app, only the animated logo | — | 173 MB |
| A program of 30 lines that only clears a Metal view of 700 by 500 points | 24 MB | 121 MB |

The 90 MB are the same for a window of 700 by 500 and of 1,400 by 900
points, with two and with three drawables, and for each document.
`MTLDevice.currentAllocatedSize` of the app does not change between
still and a scroll (31 MB for the default window), and the layers of
the window with contents are the same. Each frame of the logo is 256
by 258 px, and one texture for all its frames changed nothing. So this
is a cost of the system for a process that draws with Metal, not of
the drawing, its frames, or the textures of the page: there is nothing
to remove in the core. What the page can do is not draw: it draws no
frame while nothing moves, and an animation that is not in the view
makes no frame.

The app, for the changes in the host view: `app.py --renderer native
--documents short,pictures`, Release builds, the base at `main` with
#836, ten launches each: no row marked. Instructions are the same
(0.0 %), memory is the same (-0.5 %), and the times are inside the
spread of the runs (-1 to -4 %).

## A key in a large table measures only the cells of its rows (2026-12-15)

The widths of the columns of a table come from each of its cells, so
each key in a table measured each cell of it: over 90 % of a key in a
table of 20,000 rows (a profile of `bench.m` with 1,500 keys at the
caret). The layout now keeps the width of each cell of the table of
the last change of rows, four bytes for a cell, and a key measures the
cells of the rows that it changed.

`core.py --case type --base origin/main --documents
table,table-mixed,table-mixed20,long,real`, four runs. A typed
character at a caret that a click put in the view:

| Document | `main` | The change | Instructions |
| --- | --- | --- | --- |
| `table`, 2,000 rows | 3.63 ms | 1.26 ms | 29 M to 6.3 M, -78.8 % |
| `table-mixed`, 2,000 rows | 4.20 ms | 1.49 ms | -79.9 % |
| `table-mixed20`, 20,000 rows | 13.6 ms | 3.66 ms | 304 M to 46.9 M, -84.6 % |
| `long`, `real` (no large table) | 0.86, 1.24 ms | 0.81, 1.20 ms | +0.2 %, -0.0 % |

The Mac was busy for this run, so the times of the two small tables
are high; an earlier run of the same code gave 1.43 to 0.66 ms for
`table`. The other cases of `type` change text with
`mdcore_replace_text`, which parses the table as a piece: no change.

In the app (Release builds of `main` and the change, native Edit Mode,
the caret near the top of the document, 40 keys sent to the process
150 ms apart, CPU and instructions of the app process for each key,
with what the app does when it is idle taken off). The app was not in
front, so read the instructions before the times:

| Document and keys | `main` | The change |
| --- | --- | --- |
| `table`, a character and Backspace in turns | 12.0 ms, 31.0 M | 2.4 ms, 6.6 M |
| `table-mixed20`, a character and Backspace in turns | 42.9 ms, 324 M | 6.5 ms, 45.4 M |
| `table-mixed20`, 40 characters into one cell | 65.6 ms, 1,328 M | 52.6 ms, 792 M |
| `real` (no large table), 40 characters | 5.6 ms, 7.3 M | no change, 7.3 M |

The third row is a cell that becomes the widest of its column: each
key then changes the width of the column, and all of the table is laid
out again. The kept widths take away the two measures of all cells
there, not the layout; that is the next step (`AGENTS.md`, Open work).

What is left of a key that keeps the widths, from a profile of the
core: the copies of the records of the part (about 45 %), and a read of
all the kept numbers (0.1 to 0.25 ms for 120,000 cells).

`app.py --renderer native --documents short,table`, the two Release
builds, ten launches each: no row marked; instructions -0.1 %, memory
-0.2 %.

## A key that changes the width of a column moves the rows (2026-12-15)

A cell that becomes the widest of its column changes the width of the
column with each key. The rows-only path of the layout then gave up,
and all rows of the table were laid out again. The rows that stay now
move sideways to the new widths, when each cell keeps its lines (no
column that is narrower than its widest cell gets another width).

In the app (Release builds of `main` and the change in turns, native
Edit Mode, the caret near the top of the document, 40 keys sent to the
process 150 ms apart, CPU and instructions of the app process for each
key, with what the app does when it is idle taken off). The app was
not in front, so read the instructions before the times:

| Document and keys | `main` | The change |
| --- | --- | --- |
| `table-mixed20` (20,000 rows), 40 characters into one cell | 52.5 ms, 791 M | 14.6 to 16.7 ms, 52 M |
| `table-mixed20`, a character and Backspace in turns | 12.5 ms, 45.1 M | 12.6 ms, 45.1 M |
| `table`, a character and Backspace in turns | 4.9 ms, 6.5 M | 4.8 ms, 6.5 M |
| `real` (no large table), a character and Backspace in turns | 5.5 ms, 7.0 M | 5.6 ms, 6.9 M |

In the core, a copy of `bench.m` that puts the caret in a cell of the
body of `table-mixed20` and types into it (CPU and instructions for
each key):

| Keys | `main` | The change |
| --- | --- | --- |
| 19 characters (8 of them change the width of the column) | 21.7 ms, 393 M | 4.4 ms, 40.5 M |
| 40 characters (one more takes the column over its widest) | 13.1 ms, 219 M | 5.3 ms, 51.8 M |

A key that moves the rows costs what a key that leaves the widths
costs: the move is about 3 M instructions for 140,000 lines. The one
key that takes a column over the widest that a column can be
(`TABLE_COLUMN_MOST`) still lays out all of the table: its cells wrap
from there on.

`core.py --case type --base origin/main --documents
long,real,table,table-mixed,table-mixed20`: a typed character at a
caret and a step of the caret, instructions -0.1 % to +0.1 % (the keys
of that case leave the widths).

`app.py --renderer native --documents short,table`, the two Release
builds, ten launches each: no row marked; instructions -0.1 % and
+0.0 %, memory -0.1 % and -0.3 %.

## The source view: the display and the switch (2026-12-15)

The Markdown source as plain text (`src/source`), with a new case of
`bench.m`, `source`: the switch from the page at the top, a scroll
pass, the jump to the end, new widths there, and the switch back.

`core.py --base origin/main --documents long,cjk --runs 6`: no row of
the page is marked, and the instructions of each are within 1.3 % of
`main` (scroll frame, glyphs ready: +0.5 % and +0.6 %; a typed
character: 0.0 to +0.5 %). Only the CPU of the full run is more, by the
new case, which `main` does not have.

| | long (1.1 MB) | cjk (293 KB) | prose10 (9.8 MB) |
| --- | --- | --- | --- |
| The switch from the page at the top, with its frame (ms) | 8.74 | 98.3 | 7.80 |
| Scroll frame, mean (CPU ms) | 0.322 | 1.83 | 0.374 |
| Scroll frame, 99 of 100 are below (CPU ms) | 2.88 | 60.9 | 4.42 |
| To the end, layout and first frame there (ms) | 7.89 | 18.5 | 7.99 |
| A new width at the end, layout and frame (ms) | 8.29 | 8.55 | 8.08 |
| The switch back to the page at the end, with its frame (ms) | 7.80 | 89.4 | 29.2 |

(`prose10` from a run of the case alone, before the last changes of
the review.) The times of one frame have the wait for the display in
them (about 8 ms). The numbers of `cjk` are the cost of the pictures of
glyphs that the process draws for the first time, which the page has
too: its first view of that document is 104 ms, and its scroll frames
with new glyphs are 1.82 ms in the mean and 58 ms for 99 of 100.

## The source view: the caret and the keys (2026-12-15)

The caret, the selection, and the edits of the source view, with new
steps in the case `source` of `bench.m`: ten typed characters at a
caret with the view at the end of the text and ten with the view at
its top (each with its frame), Return, Undo, ten steps of the caret up
and down, and the same count of Backspace. The case fails when the
length of the text or the offset of the caret is not what the keys must
give (it does not compare the bytes, nor the place of each step of the
caret).

`core.py --base feature/native-source-view --documents long,prose10
--runs 6` (the branch of the part before): no row of the page is
marked, and each heap is the same. Two rows of the page had a wide
spread in that run (a step of the caret, +33 % for `prose10`; the copy
of all of the text, +31 % for `long`): eight more runs of their cases
(`--case select --case type`) give +0.5 to +1.4 % and +0.7 to +0.8 %,
and a typed character −0.4 to +0.3 %. The switch back to the page has
10.9 % more instructions for `long`: the case has a caret in the source
now, and the switch puts it on the page.

The Mac was busy for these runs (load 9), so the rows are instructions
(millions), which the load does not change.

| | long (1.1 MB) | prose10 (9.8 MB) |
| --- | --- | --- |
| A typed character, the view at the end | 7.26 | 2.54 |
| A typed character, the view at the top | 18.2 | 4.39 |
| Return at the caret | 6.79 | 1.08 |
| A step of the caret up or down | 1.17 | 0.76 |
| Heap after the scroll, the jump, and the new widths (MB) | 16.3 | 62.0 |

A key in the page at the same two offsets of `long` is 14.2 and 23.4
million instructions (one run of a copy of the case with those steps):
the source view does less for a key than the page, and most of its
work is the parse of the blocks around the edit, which the two share.
In a quiet run before the review of the code, a typed character in
`long` was 0.46 ms of CPU at the end and 1.15 ms at the top, and a step
of the caret 0.09 ms. `long` costs more than `prose10` for a key
because its blocks around the edit are larger, not because of its
count of lines.

The heap row is read before the keys: the checks of the case ask the
core for a copy of all of the source (`mdcore_source`, the copy of
Select All), and the core keeps those copies, which is 48 MB for
`prose10` and is no memory of the source view.

## The source view: the looks of the Markdown (2026-12-15)

The source view gives its lines the looks of their Markdown: one parse
of a piece of the document for its marks, the grammar of the language
for code in a fence, and fonts and colors for the parts of a line.

`core.py --base feature/native-source-editing --documents
long,prose10,real --runs 6` (the branch of the part before): no row of
the page is marked for its instructions (the largest difference of a
page row is 1.3 %), so the page costs what it did. The rows of the
source view, in millions of instructions (before, after):

| | long (1.1 MB) | prose10 (9.8 MB) | real (270 KB) |
| --- | --- | --- | --- |
| The switch from the page, with its frame | 50.0, 117 | 59.8, 75.6 | 44.7, 64.2 |
| Scroll frame, mean | 0.63, 1.17 | 0.74, 0.84 | 0.71, 0.76 |
| To the end, layout and first frame | 4.93, 12.6 | 6.34, 9.01 | 8.74, 11.9 |
| A typed character, the view at the end | 7.36, 13.7 | 1.66, 2.03 | 1.26, 1.57 |
| A typed character, the view at the top | 18.1, 19.5 | 4.32, 4.76 | 3.25, 4.19 |
| Return at the caret | 6.80, 12.9 | 1.07, 1.33 | 0.98, 1.07 |
| A step of the caret up or down | 1.12, 1.12 | 1.16, 1.13 | 1.05, 0.83 |

(The "before" numbers are from the percent of the run, so their last
digit is not exact.) The heap after the case is 16.3 to 16.7 MB for
`long`, 62.9 to 63.3 MB for `prose10`, and 9.28 to 9.60 MB for `real`.

The new work is the parse of the pieces of the lines that show, one
time for each piece. `prose10` and `real` are what a document costs: a
key is 0.3 to 0.9 million instructions more, and the switch 16 to 20
million more (the times of the run do not show it: the switch is 8 to
10 ms with its frame for the two builds). `long` is the short document
128 times, so it has 3,200 definitions of links with 25 names: a piece
that uses a name is parsed with each definition of that name, 128 of
them, as the page parses it for a key (a key at the end of the page of
`long` is 7.65 million instructions). A typed key parses its piece two
times now, one for the document and one for the marks; a step of the
caret makes no looks.

The Mac was busy for this run too, so the times have a wide spread and
the instructions are the numbers to read.

## The source view: the rules of the keys and the format commands (2026-12-15)

The source view has the rules of an editor for Return, Tab, and
brackets, and the format commands of the bar. Each format command reads
a target that the view makes from its caret, so the commands of the
page go through the same code as before with one more record.

`core.py --base feature/native-source-colors --documents
long,prose10,real --runs 6` (the branch of the part before), two runs:
no row of the page is marked for its instructions, and the largest
difference of a page row is 2.5 % in one run and 1.3 % in the other. The
full run has the same count (+0.3 %, 0.0 %, +0.1 %). The rows of the
keys in the source view, in millions of instructions (before, after):

| | long (1.1 MB) | prose10 (9.8 MB) | real (270 KB) |
| --- | --- | --- | --- |
| A typed character, the view at the end | 13.6, 13.6 | 2.24, 2.24 | 1.36, 1.37 |
| A typed character, the view at the top | 19.5, 19.4 | 4.75, 4.75 | 4.20, 4.20 |
| Return at the caret | 12.8, 12.8 | 1.32, 1.31 | 1.07, 1.08 |
| A typed character and the state of the bar | 13.2, 19.1 | 1.72, 1.80 | 1.37, 1.38 |

(The "before" numbers are from the percent of the run.) The last row is
new with this part: the app asks for the state of the formatting bar
(`mdcore_format_state`) after each change of the text, and before this
part the source view had no answer to give. The answer needs the marks
of the block of the caret, which is one parse of that block (of one row
in a table), kept until the source changes: a step of the caret in the
block parses nothing. In `prose10` and `real` that is 0.01 to 0.08
million instructions for a key. In `long` it is 5.9 million: each
paragraph there has links by name, and the document has 128 definitions
of each name (the same cause as for the looks, in the section before).
The piece of the looks is parsed for the same key, so one parse could
give the two; that is open.

In `real`, the rows "a new width at the end" and "a step of the caret"
of the source view differ by 20 to 30 % between runs of one build, and
"a typed character, the view at the end" did so in the first run: work
moves between them with the order of the threads, and the count of the
full run does not change. Read them with the full run.

The app, `app.py` with Release builds of this part and the part
before it (2026-12-17, after the review fixes), the Mac busy (load 13
to 28), ten launches each in turns: no row counts. The instructions of
the app process 6 s after the first frame are 3,688 and 3,699 million
for `short` (+0.3 %) and 4,807 and 4,799 million for `long` (-0.2 %),
the drawn first frame 625 and 628 ms, and 632 and 634 ms, and the
memory the same (65 and 91 MB). The rules of the keys run only for a
key in the source, which a launch does not have.

## The source view: Find, the rows of an item, and the band of the caret (2026-12-16)

The source view has Find (its own matches, as ranges of bytes), the
rows of a long item or quote under its text, lines from right to left,
a band behind the line of the caret, and Writing Tools.

`core.py --base feature/native-source-rules --documents
long,prose10,real --runs 6` (the branch of the part before): no row of
the page is marked for its instructions, the three rows of Find on the
page have the same count (-0.1 %, 0.0 %, 0.0 %), and the full run has
+0.2 %, +0.4 %, +0.3 %. One page row moves between runs and not with
the code, as in the part before: a step of the caret to the left or to
the right in `prose10` (1.15 million ±21 %).

The rows of the source view, in millions of instructions (before,
after; "–" for a row that this part made):

| | long (1.1 MB) | prose10 (9.8 MB) | real (270 KB) |
| --- | --- | --- | --- |
| To the end, layout and first frame there | 12.6, 12.6 | 9.1, 9.2 | 11.9, 11.9 |
| A new width at the end, layout and frame | 7.0, 7.5 | 14.9, 14.9 | 9.4, 9.5 |
| A typed character, the view at the end | 13.6, 13.6 | 2.24, 2.23 | 1.35, 1.32 |
| A step of the caret up or down | 1.09, 1.19 | 1.11, 1.20 | 1.03, 1.12 |
| Find, a new text in all of the source, with its frame | –, 29.6 | –, 229 | –, 13.3 |
| Find, a step to the next match | –, 0.72 | –, 1.17 | –, 0.96 |
| A typed character while the matches show | 13.1, 13.2 | 1.72, 1.74 | 1.35, 1.47 |

- A step of the caret is 8 to 9 % more: the band, and the colors of the
  numbers of two lines, which are changed in the display list as it is
  and sent again. The first form made the display list again for each
  step to another line (the glyphs of five views); a review found it
  before it was measured.
- A key while the matches show costs what a key costs (+0.02 to +0.12
  million): the search reads the text around the change only, and
  stops where it is the search of before again. The page finds all of
  its matches again after a key (184 million in `prose10`).
- A new text in 10 MB is 229 million instructions, near the 182 million
  of the page for the same word (the source has the marks and the
  addresses of links too). Its time in the table of the run is 50 ms
  against 18 ms for the page. That is the place of the case in the
  program and not the code: the same scan three times in a row there
  took 53, 32, and 22 ms, and 20.5 ms alone in a test. (The two rows
  do not measure the same work: the row of the source has its frame
  in it, the one of the page has not, in its time and in its
  instructions. So neither compares the scans alone; the three scans
  in a row and the test alone do.)

Three things were found by these runs and taken out, each one a
regression that a table of times alone did not show:

- One procedure for the step of the two searches (a finding of the
  review) made the search of the page 13 to 15 % more instructions.
  The page has its loop as it was, and the source has a copy of it.
  The same when the search of the source called the procedure of the
  page: +2 to 3 % for the page, which then was no part of its caller
  any more.
- The hang of a row asked the shaped text where the prefix ends: +47 %
  for the layout at the end of `real`, and +56 % for a key there. A
  prefix is spaces and marks of one width in the font of code, so the
  hang is their count times that width; the shaped text is asked only
  for a prefix with a tab.
- A guess of the rows of a line that counts the hang read the prefix
  of each line at each new width: +27 % for that step in `prose10`.
  The guess is as it was.

## The source view as a whole (2026-12-16)

The five parts above made the source view. This is the page of the
core with all of them, against the commit of `main` that the first part
started from, and the source view by itself in the core and in the app.

**The page.** `core.py --base 6d9d8720 --documents long,prose10,real
--runs 6`: the instructions of each row of the page are in ±1.3 % of
the base (the parse −0.2 % in the three documents; a scroll frame −0.3
to +0.2 %; a typed character −0.0 to +1.3 %; a step of the caret −1.0 to
+0.7 %; Find −0.1 to +0.1 %; to the end −0.1 to +0.1 %). The heap at the
first frame, after the scroll passes, and with all of the document laid
out is the same (14.4, 16.1, 20.7 MB in `long`; 58.0, 60.5, 92.6 MB in
`prose10`; 6.44, 8.4, 10.4 MB in `real`). One row is marked: Copy of all
of the text in `long`, −47 %, a row of 0.7 ms with ±25 to 37 % between
its runs. The full run has +20.6 %, +2.7 %, +15.9 % instructions: the
program runs the case of the source view too, which the base does not
have.

**The source view, in the core** (millions of instructions; the time of
the same run for a sense of size):

| | long (1.1 MB) | prose10 (9.8 MB) | real (270 KB) |
| --- | --- | --- | --- |
| The switch from the page, with its frame | 117 (13.5 ms) | 75.3 (9.1 ms) | 64.2 (9.3 ms) |
| Scroll frame, mean | 1.15 (0.45 ms) | 0.83 (0.43 ms) | 0.74 (0.37 ms) |
| To the end, layout and first frame there | 12.7 | 9.27 | 11.8 |
| A new width at the end, layout and frame | 8.94 | 14.8 | 9.37 |
| A typed character, the view at the end | 13.4 | 2.24 | 1.34 |
| A typed character, the view at the top | 19.5 | 4.24 | 4.09 |
| A typed character and the state of the bar | 19.1 | 1.80 | 1.34 |
| Return at the caret | 13.0 | 1.42 | 1.22 |
| A step of the caret up or down | 1.19 | 1.19 | 1.16 |
| Find, a new text in all of the source | 29.6 | 229 | 13.3 |
| Find, a step to the next match | 0.72 | 1.16 | 0.96 |
| A typed character while the matches show | 13.2 | 1.74 | 1.47 |
| Heap after the new width, before the keys and Find (MB) | 16.6 | 63.2 | 9.53 |

In these three documents only the search of a new text shows the size
of the document plainly (it reads all of it). Two more steps grow with
it, by less: a new width guesses the rows of each line (14.8 million at
9.8 MB against 9.37 at 270 KB), and a typed character moves the start
of each later line (4.24 against 4.09 million at the top; nothing at
the end). Do not read the table as flat for a larger file. The heap of
the row is read before the keys and Find (the checks of those rows ask
the core for copies of all of the source), and it is below the heap of
the page with all of the document laid out (20.7, 92.6, 10.4 MB): the
view keeps the lines near it only. `long` costs more for a key than a
document ten times its size: it has 3,200 link definitions with 128
copies of each name, and a piece is parsed with the definitions that it
uses (section "The looks of the Markdown").

**The source view, in the app.** A Release build of the stack, in the
background, 40 keys (a letter and Backspace in turns, 150 ms apart) at
the top of the document in Edit Mode; the CPU and the instructions of
the process for each key less its idle rate, and its memory footprint
after the keys:

| | The source view | The page |
| --- | --- | --- |
| `real`, a key | 13.1 million (8.8 ms) | 14.9 million (10.1 ms) |
| `real`, footprint | 89 MB | 80 MB |
| `prose10`, a key | 48.6 million (19.2 ms) | 63.6 million (34.6 ms) |
| `prose10`, footprint | 213 MB | 202 MB |

(The times are of the slow cores, which a process in the background
runs on; read the instructions.) A key in the source view costs 12 to
24 % less than a key in the page, and the source view adds 9 to 11 MB
(the lines of the source and the colors of the ones near the view; the
page keeps what it had, for the switch back). A profile of 60 keys in
`real` (`sample`, a build with its names): 3.1 ms a key on the main
thread for the source view against 4.6 ms for the page. The page lays
out and shapes the paragraph of the key (1.3 ms), which the source view
does not do. What is left is the same in the two: the refresh of the
inspector and the outline of all of the document after a key (0.4 to
0.6 ms; 3 ms at 10 MB), which is in Open work for the page since
2026-12-15. The core row for the same place is 4.09 of the 13.1
million (a typed character with the view at the top; the keys of the
app are a letter and Backspace in turns, and the bar asks for its
state after each, so the two are near and not the same step).

The web editor is not in the table. Its keys could not be measured
this way: a key that is sent to the process reaches the web view only
when it has a caret, and a click in the background does not give it
one. Its memory for the same step, for the direction only: 255 MB in six
processes for `real` in Edit Mode, and 1.7 GB for `prose10`, which was
still at work 45 s after the switch to Edit Mode.

**The launch of the app.** `app.py base.app change.app --renderer
native --documents short,long`, Release builds of `6d9d8720` and of the
stack with its review fixes, ten launches each in turns: no row is
marked. This is the record of `app.py` for the six parts together; the
parts did not have one each.

| | short | long |
| --- | --- | --- |
| Launch to the first document frame, committed (ms) | 690 ±15%, 668 ±16% | 768 ±14%, 773 ±11% |
| The start of the process to the drawn frame (ms) | 549 ±17%, 521 ±18% | 582 ±16%, 570 ±15% |
| Instructions of the app process 6 s after the frame (millions) | 3419, 3413 (−0.2 %) | 4521, 4515 (−0.1 %) |
| Memory of the app process then (MB) | 87.2 ±54%, 139 ±34% | 83.0 ±6%, 83.1 ±1% |
| Highest memory until then (MB) | 158, 158 | 177, 177 |

The memory of `short` 6 s after the frame is one of two values in each
build (the runs are ±54 % and ±34 % around their medians, and the
highest memory is the same 158 MB): the medians fell on the two sides,
and the row is not marked.

## The page describes itself for accessibility (2026-12-16)

The calls that describe the page to an accessibility client of a host
(`mdcore_blocks`, `mdcore_block_text`, `mdcore_block_inlines`,
`mdcore_block_frames`). A new case of `bench.m`, `describe`, with the
view at the end of the document: each block, the text of each block and
each cell, and the items of each text that has some; then the frames of
all blocks in one call, with no layout (an estimate where the page has
none). `core.py --base origin/main --documents short,long,real`, four
runs in turns, the Mac busy (load 9.8), so read the instructions:

| Document | Blocks | Blocks, texts, and items | Frames of all blocks |
| --- | --- | --- | --- |
| `short` (9 KB) | 120 | 0.021 ms, 0.18 M | 0.003 ms, 0.07 M |
| `real` (270 KB) | 1,231 | 0.23 ms, 1.6 M | 0.036 ms, 0.34 M |
| `long` (1.1 MB) | 15,360 | 2.5 ms, 24 M | 0.43 ms, 4.1 M |

A first form asked the frame of each block with its own call, which
adds the estimates of the blocks of its part before it: 5.1 ms and
107 M instructions for `long`. The call for many blocks walks each part
one time.

With no accessibility client nothing of this runs. In the same
sitting, the instructions of each other case are within ±0.4 % of
`main`, but for two cases that this change does not touch and whose
counts move from run to run: Select All (-10 %, 0.055 M) and the copy of
all of the text of `long` (+93 % ±25 %). The total of each run is
marked (+2.2 % to +4.0 %): it has the new case in it.

## VoiceOver's tree of the page in Read mode (2026-12-16)

The elements that the app makes from the calls above
(`PageAccessibility.swift`), measured from a client that reads them
through `AXUIElement` (a test program in the scratchpad, as
`markdown-core/tests/axdump.swift` reads them), the Debug app with
`long` (1.1 MB, 15,360 blocks), three runs:

| Step | Time |
| --- | --- |
| First children of the page: the tree made (11,136 top elements) | 12 ms, then 3 ms (no change, no new tree) |
| The children again | 54 ms, then 7–8 ms |
| Role, value, and frame of all 22,784 elements | 1.46–1.55 s |

The last row is mostly the client's calls between processes: a sample
of the app in that time shows it waiting. A first form copied the list
of top elements for each item to find its list (14.7 s for the tree),
then made a string key for each element and read all frames again for
each element when the core wrote fewer than asked (21 ms, and 4.7 s for
the walk).

With no client nothing is made. A new layout with a tree (each key in
Edit Mode after a client asked) only posts one notice in a turn of the
run loop while VoiceOver is on; the tree is made again when the client
asks.

The links, footnote numbers, and pictures in a text (the next PR of the
stack) are children made when a client asks, only for a block with
items. The same tool on `long`: the tree made in 10 ms, then 4 ms; the
children again 50 ms, then 8 ms; role, value, and frame of all 27,136
elements (4,352 more) 1.8–2.1 s, again mostly the client's calls.

## Paper: a layout with no surface, pages, and a drawing (2026-12-16)

The three pull requests of native print and export in the core (#851 a
renderer with no surface lays out all of a document for paper, #852
pages, #853 the drawing of a page into a CoreGraphics context), measured
once at the top of the stack. Paper code runs only for paper; on the
view the change is a check of the surface and of folds.

`core.py --base d65b0df5 --documents all`, four runs: no time is marked
in any document; heap is the same. The instructions of a typed
character are 1 to 3 % higher in some documents, but they do not follow
the code: the same case for each pull request alone (`--case type
--documents prose`) gave +0.8 % for #851, +1.8 % for #852, which adds
no code to the view, and +1.2 % for #853. That is variation between two
builds, not work of the change.

`app.py` (native, short and long, 10 launches), the base and the top of
the stack in turns: the instructions of the app are the same (2,996 and
3,425 million; the base 3,011 and 3,417), and so is the memory; the
times are inside the spread of the runs (513 / 499 ms to the drawn
frame, the base 542 / 501).

Print… of a native page (the host only: the view gives its text
and its store of pictures to a print, and the core is the same) with
`app.py`, the base and the change in turns: the same instructions
(2,996 / 3,398 million, the base 3,011 / 3,411) and memory. The long
document measured again alone was 503 ms to the drawn frame against the
base's 502 ms; no difference counts.
## Raw HTML, the tags of a style (2026-12-16)

`<b>`, `<i>`, `<s>`, `<code>` and their other names give their styles,
in the text of a paragraph and in a block of HTML.

`core.py --base origin/main --documents long,real` (four runs): no
difference that counts. Parse: `long` 7.50 to 7.54 ms (+0.1 % of
instructions), `real` 0.980 to 0.986 ms (+0.2 %).

A first form read the set of styles from the counts of the tags for
each piece of text (a loop over the styles in `current_style`): that
was +1.4 % of the instructions of the parse of `long` and `real`, which
have no such tags. The parser keeps the set beside the counts, so a
piece of text adds one set, as before.

## Raw HTML, keys, underline, highlight, sub- and superscript (2026-12-16)

`<kbd>`, `<u>`, `<ins>`, `<mark>`, `<sub>`, `<sup>`, and `<small>` give
styles of their own; `Inline_Set` is 16 bits. A new document of the
corpus, `html` (300 KB of prose with these tags and `<b>`, `<em>`,
`<code>` in most paragraphs), is full of them.

`core.py --base origin/feature/native-html-styles --documents all`
(four runs, a busy Mac). The eleven documents with none of these tags:
no difference that counts in the instructions of a case. The one marked
row is the heap of `real` with all of it laid out, 10.4 to 9.93 MB:
nothing in the change is a reason for less memory there, so read it as
"no more memory", not as a gain.

`html`: the base shows the new tags as plain text; this change draws
them (a box and the box under it for each key, a box behind each
highlight, lines, text of three more sizes), so it does more work:

| `html` | Base | Change | Instructions |
| --- | --- | --- | --- |
| Parse (ms) | 1.43 | 1.51 | +3.3 % |
| Layout of the first view and its frame, fonts and glyphs new (ms) | 14.2 | 15.9 | +14.0 % |
| The same in a later view of the process (ms) | 4.54 | 5.65 | +23.3 % |
| Scroll frame, new glyphs: mean (CPU ms) | 0.159 | 0.204 | +20.7 % |
| To the end: layout and first frame there (ms) | 12.9 | 16.6 | +28.3 % |
| A typed character in the middle of the text, the view at the end (CPU ms) | 0.218 | 0.234 | +4.8 % |
| A typed character at the end of the text, the view at the end (CPU ms) | 0.322 | 0.388 | +12.5 % |
| All of the document laid out, by frames through it (CPU ms) | 142 | 208 | +25.7 % |
| Heap with all of the document laid out (MB) | 10.8 | 11.7 | +7.7 % |

Not profiled yet: how much of this is the cost of what is drawn, and
how much can go (the room of each key is measured from its glyphs, as
for inline code, and each size of text is a font of its own).

`app.py` with Release builds of the base and of this change (before the
last fixes of the review, which only change how the boxes of code are
grouped and ordered), `--documents short,long,html`, ten launches each:
no difference that counts. On `html` the first frame is 661 to 639 ms
(±15 %), the instructions of the app process 3499 to 3517 million
(+0.5 %), and its memory 60.0 to 60.2 MB: the first view is a small part
of the work that `core.py` measures to the end of the document.

## Raw HTML, the tags at the caret (2026-12-17)

A tag of a style or of a link in a paragraph shows with its end tag
while the caret is in the element, as `**` does. The parser looks for
the end tag in the rest of the block, only for the block of the caret
and for the block that `block_map` maps.

`core.py --base origin/feature/native-html-new-styles --documents
short,long,html` (four runs). `short` and `long`: no difference that
counts. `html` (tags in most paragraphs): one row counts, a typed
character at a caret that a click put in the view, 1.05 to 1.11 ms
(instructions +9.9 %). The caret is in a paragraph with tags there:
the change parses, lays out, and draws the tags that show, which the
base hid, and looks for the end tag of each start tag before the
caret. Not profiled yet: how much of it is the search and how much the
text that shows. Parse with no caret: +0.5 % instructions, no
difference that counts.

## Raw HTML, `<details>` (2026-12-17)

A `<details>` is a container that folds, with its level in
`Shape.nest` (three bits a level now, two before), and `nest_depth`
counts those levels with one count of bits (`details_depth`).

`core.py --base origin/feature/native-html-tags-at-caret --documents
all`. No time that counts. The instructions count in two rows of
`long`, the same in a later view (3.93 ms both) and a new width at
the end (8.32 to 8.28 ms): +1.4 % each, the count of bits in each
`nest_depth` of the layout. The other rows that the report marks are
times with the same instructions, which it says to measure again.
No document of the corpus has a `<details>`.

## Raw HTML, `<blockquote>`, `<hr>`, and `<pre>` (2026-12-17)

`<blockquote>` is a second container of raw HTML, and the layout reads
the bars of a block with `quote_bars` (`quote_depth`, plus the
`<blockquote>` levels of `Shape.nest` when the block has a level of raw
HTML).

`core.py --base origin/feature/native-html-details --documents all`.
No time that counts. The instructions count in two rows of `long`, the
same in a later view (4.06 to 4.32 ms, ±7 %) and a new width at the end
(8.09 to 8.07 ms): +2.4 % each. A build whose `quote_bars` was only
`quote_depth` had +1.3 %, so half of it is the bar count of each block
of a list (its `nest` is not 0), and `#force_inline` did not change it.
`Shape` has no free byte for a count of the parser. The other rows that
the report marks are times with the same instructions. No document of
the corpus has these tags.

## The clock of the render loop (2026-12-19)

No code changed. The question: is the display link of a view
(`NSView.displayLink`, a `CADisplayLink`) a better clock for the render
loop than the `CVDisplayLink` that it has. A framework for apps in Rust
made that change (zed-industries/zed#67486), and on 2026-11-23 the
display link of a view fired only 64 times a second here (`AGENTS.md`,
Numbers). All of it on an M3 Pro with the built-in 120 Hz display and
macOS 27.2.1; the Mac had 27.0.1 on 2026-11-23. The programs and the
test build are not in the repository.

**A bare Metal layer.** A window that is not the key window, with a
Metal layer of three drawables and a frame of one clear color for each
call of the clock, runs of 10 to 20 s (2026-12-18). The times of the
frames on the screen are the `presentedTime` of the drawables.

| Clock | Calls a second | Frames on the screen a second | Gaps of the screen over 20 ms | Wait in `nextDrawable`: median (ms) |
| --- | --- | --- | --- | --- |
| `CVDisplayLink`, frames on its thread | 120.0 | 120.0 | 0 | 0.17, 0.17, 0.18 |
| `NSView.displayLink` on the main run loop, frames in its call | 119.9 to 120.0 | 120.0 | 0 | 0.13, 1.31, 1.35 |
| The same, frames on a queue | 120.0 | 120.0 | 0 | 8.11 |
| `NSView.displayLink` on the run loop of a thread of its own, frames there | 120.0 | 120.0 | 0 | 1.75, 8.07 |
| `NSView.displayLink`, no frame drawn | 120.0 | none | none | none |

So the display link of a view has the full rate on this system. The
pauses of 50 to 67 ms of "Drawable waits in a fast scroll" (16 to 17
in 10 s on this display then) did not come with any clock; the
ColorSync processes, at 40 to 60 % of a core then, used none now.

**The app.** A Debug build with the clock of `NativeRenderLoop` as a
launch argument: `CVDisplayLink` (as it is), the display link of the
view on the main run loop with the frames on the main thread, and the
same link on the run loop of a thread of its own with the frames
there. The Metal layer was a subclass that notes the wait of each
`nextDrawable` and the `presentedTime` of each drawable, and the loop
noted each request for a frame and each call of the clock. The scroll:
16 flings of 90 scroll wheel events, steps of 110 points that slow
down, posted to the system (`CGEvent`, the HID event tap) from another
process, 125 a second, with the pointer on the window; the document
`real` of the corpus (277 KB) in a window of 1100 by 820 points that
shows over the other windows and is not the key window. Two runs for
each clock, in turns.

| | `CVDisplayLink` | View link, main thread | View link, thread of its own |
| --- | --- | --- | --- |
| A request for a frame to that frame on the screen: median (ms) | 6.74, 6.69 | 15.00, 14.91 | 15.04, 14.98 |
| The same: 90 % (ms) | 14.78, 14.67 | 15.32, 15.27 | 15.28, 15.20 |
| The same: 99 % (ms) | 23.40, 23.38 | 31.83, 31.53 | 31.72, 31.54 |
| Frames on the screen a second, in the flings | 103.2, 103.0 | 102.9, 103.8 | 102.3, 103.9 |
| Calls of the clock with no frame wanted | 249, 256 | 273, 258 | 127, 260 |
| Waits in `nextDrawable` over 12 ms | 0, 0 | 1, 0 | 0, 0 |
| Requests in the first quarter of a refresh | 97 %, 97 % | 79 %, 86 % | 98 %, 97 % |
| Calls of the clock: quarter of a refresh | third | first | first |

A quarter of a refresh counts from the time a frame came to the
screen. The events were posted at a rate that is not the one of the
display, and the requests still came in the first quarter: the system
gives the app the scroll events at the start of a refresh. The display
link of a view calls in that quarter too, before the event is handled,
so the frame for the event waits for the next call; `CVDisplayLink`
calls 4 to 6 ms into the refresh, after it, and its frame is on the
screen at the next refresh. That is the 8.3 ms between the two. The
frames a second are the same: the calls with no frame wanted are
refreshes with no event, as many for each clock. The first run of the
third column noted only 6.3 s of its scroll (the others 15 s).

**Keys.** In the same build, 30 typed characters 0.3 s apart (through
`insertText`, in a window that is not the key window), after the
scroll of a first set of runs. A key does not wait for the clock
("The frame for a key does not wait for the refresh"), and the clocks
are the same: the key to the end of the draw of its frame 2.8 to 3.4
ms (median), and to that frame on the screen 24.8 ms (median; 29.0 at
90 %) in each of 18 runs. The first key of each run showed about 340
ms to the screen, in each clock; not looked at, and it can be the
measure (a frame that goes with the window's transaction reports no
time).

**A driver that misleads.** The first runs scrolled with a timer on
the main thread of the app, 120 steps a second. Its steps came in the
third quarter of a refresh in most runs, the time of the call of
`CVDisplayLink`: the call came before the step about one time in five,
and `CVDisplayLink` showed 91 to 107 frames a second where the view
links showed 112 to 115 (in the one run with the steps in the second
quarter, 114). No event of the system comes at that time, so those
runs say nothing of a scroll of a reader.

Not measured: a trackpad under a hand, a Release build, the display
link of a view on a system before macOS 27.2.1, an external display
that sleeps and wakes (zed-industries/zed#67878: the display link of a
view can stop for good there, and that framework makes a new one when
the window shows again), and a base M4 or M5
Mac, where that framework had waits of 33 ms in `nextDrawable` with
`CVDisplayLink` (zed-industries/zed#65472; its frames were drawn on
the main thread after a call on the link's thread, and the native
renderer draws on the link's thread).

## The room above the first block, and the table and diagram windows (2026-12-20)

`Style.page_top` gives the page of a table window the room of its sides
above the first block (one comparison in `page_top` of the layout; the
document page gives 0 and has the room of before). In the host, the
scroll views of code read one flag more, and the table and diagram
windows grow from their block with a move of the window server, which a
launch does not run.

`core.py --base origin/main --documents all`, four runs, the Mac with
load 3 to 4. No difference that counts in the layout: the instructions
of the first view, a later view, the end, a new width at the end, and
all of the document are within 0.5 % in each of the 12 documents. The
report marks one count of instructions, `diagrams`, a change of the
text in its middle: +1.3 % (7.16 to 7.94 ms, ±13 %), not measured
again. The seven other marked rows are times with the same
instructions. "Source: a new width at the end" has instructions from
-23 % to +59 % and is not marked: the runs of one build are 12 to 33 %
apart in that row.

The walk of the caret, which `core.py` runs first, stops on
`bench/short.md` with "text typed after Up from a list mark is not where
the caret is". The core of `origin/main` (`1f74d0c8`) stops the same
way, so this run names each case (`--case open` … `--case describe`),
which leaves the walk out and measures the same work.

`app.py` with Release builds of the base (`1f74d0c8`) and of the
change, native, short and long, ten launches each: no difference that
counts. To the drawn frame 538 / 549 ms (the base 538 / 550), the
instructions of the app process 2991 / 3409 million (the base 2985 /
3406), its memory 63.6 / 83.5 MB (the base 63.5 / 83.5), the highest
158 / 174 MB (the base too).

Not measured: the move of a window that opens or closes, and a window
of one table.

## The store of the pictures in shared code (2026-12-22)

The pictures of a renderer moved from the Metal backend to
`renderer/pictures.odin`. Base `0238a18b`. The Mac was in use (load 20 to
50), so the change is judged from the instructions.

`core.py`, short, long, and pictures, each case by name (the walk of the
caret stops on `bench/short.md`, as in the section above): one count of
instructions was marked, a typed character in the middle of `short`,
+2.0 %. With ten runs of the cases `type` and `scroll` on `short` and
`pictures` it is -0.3 %, each other count is within 1 %, and no
difference counts.

`app.py`, native, short, ten launches each: no difference that counts. To
the drawn frame 543 ms (the base 523, with runs 23 % apart), 2996 million
instructions and 59.6 MB (the base 2999 and 59.4).

Not measured: the pixels of images. `bench.m` gives the core none, so its
run of `pictures` is the text and the places of the images. The copies of the app for `app.py`, of
the base too, showed the document `pictures` with its places empty, so
that run is left out. A signed Debug build draws its images and the
diagrams of another document.

## Localized callout titles and generated table headings (2026-12-12, #828)

Measured on a MacBookPro18,1 (Apple M1 Pro, 16 GiB), macOS 27.2.1,
Xcode 27.2, and Odin 709b1cf. The base is `main` at `e96a377d`. The
change is `b8e2b405` with the review follow-up for the editor's test
bundle. The two programs ran in sequence and alternated the builds.
The documents are the standard `short` and `long` corpus. These runs
measure the normal native rendering and editing workload. They do
not time inserting a table or updating a callout title separately.

`core.py --base e96a377 --runs 4 --documents short,long`:

| | Base | The change | Difference |
| --- | --- | --- | --- |
| `short`: layout of the first view and its frame, fonts and glyphs new (ms) | 13.0 ±5% | 13.1 ±3% | +0.8% time, -0.9% instructions |
| `long`: layout of the first view and its frame, fonts and glyphs new (ms) | 13.2 ±6% | 13.3 ±2% | +0.9% time, +0.2% instructions |
| `long`: same in a later view of the process (ms) | 5.40 ±1% | 4.91 ±5% | -9.2% time (marked), -0.4% instructions |
| `long`: all of the document laid out, by frames through it (CPU ms) | 1163 ±14% | 1150 ±15% | -1.1% time, -0.0% instructions |
| `long`: heap with all of the document laid out (MB) | 20.1 | 20.1 | +0.0% |

The Mac had a starting load of 5.4. The only marked core change was
the timing of a later view of `long`, with instructions within 0.4%.
The program reported no marked change in instructions or heap.

`app.py --runs 10 --documents short,long <base.app> <change.app>`:
Release arm64 builds with separate bundle identifiers. Both benchmark
copies used ad hoc signatures, with extensions, updates, and telemetry
disabled for the measurement.

| | Base | The change | Difference |
| --- | --- | --- | --- |
| `short`: launch to the first document frame, committed (ms) | 505 ±8% | 498 ±8% | -1.4% |
| `short`: CPU of the app process, 6 s after the frame (ms) | 497 ±17% | 498 ±30% | +0.3% |
| `short`: instructions of the app process then (millions) | 2665 ±11% | 2650 ±22% | -0.6% |
| `short`: memory of the app process then (MB) | 70.4 ±14% | 70.2 ±19% | -0.2% |
| `long`: launch to the first document frame, committed (ms) | 527 ±8% | 528 ±8% | +0.3% |
| `long`: CPU of the app process, 6 s after the frame (ms) | 527 ±2% | 533 ±4% | +1.1% |
| `long`: instructions of the app process then (millions) | 3049 ±1% | 3051 ±1% | +0.1% |
| `long`: memory of the app process then (MB) | 90.7 ±1% | 90.5 ±1% | -0.2% |

The program marked no app measurement. The launch times overlap, and
the median instruction counts are within 0.6% on both documents.

### Full layout comparison for #828 (2026-12-24)

`core.py --base e96a377d --runs 4 --documents all` ran each document
four times per build, alternating the base and `9e1c9326`. The same
M1 Pro ran macOS 27.3.1 with a starting load of 11.9. Both cached
builds used Xcode 27.2 and Odin 709b1cf. The corpus has no callouts,
so these measurements cover general layout cost. They do not measure
the lookup of a translated title.

| Document | First view, base (ms) | First view, change (ms) | Full layout, base (CPU ms) | Full layout, change (CPU ms) | Full layout instructions (Δ) |
| --- | --- | --- | --- | --- | --- |
| `short` | 14.9 ±18% | 14.7 ±7% | 5.46 ±12% | 5.90 ±3% | -0.2% |
| `long` | 14.3 ±85% | 14.0 ±6% | 967 ±29% | 986 ±28% | +0.2% |
| `prose` | 16.9 ±29% | 15.5 ±3% | 665 ±8% | 624 ±8% | +0.0% |
| `cjk` | 166 ±39% | 198 ±96% | 327 ±14% | 317 ±5% | +0.0% |
| `table` | 14.4 ±6% | 13.9 ±1% | 92.3 ±12% | 102 ±4% | +0.1% |
| `paragraph` | 25.5 ±29% | 26.2 ±5% | 7.73 ±5% | 7.37 ±12% | -0.4% |
| `real` | 11.7 ±10% | 11.8 ±2% | 157 ±3% | 154 ±3% | -0.2% |
| `front` | 15.8 ±8% | 15.5 ±4% | 7.92 ±9% | 7.60 ±7% | -0.8% |
| `notes` | 18.0 ±4% | 18.5 ±3% | 307 ±4% | 310 ±4% | +0.1% |
| `pictures` | 16.0 ±18% | 15.2 ±17% | 34.1 ±4% | 30.2 ±2% | +0.1% |
| `diagrams` | 17.4 ±16% | 14.5 ±6% | 42.2 ±9% | 42.9 ±9% | +0.0% |

The full run marked no difference in instructions or heap. It flagged a
slower caret step in `short` and faster Find and full layout in
`pictures`. None of these differences remained marked with
`core.py --base e96a377d --careful --documents short,pictures` (ten
runs per build, starting load 2.9). Full layout of `pictures` took
31.4 vs 31.3 CPU ms on that repeat. The repeat marked only a faster
Find in `short` (-12.3%) and fewer startup instructions in `pictures`
(-3.3%).

### Default callout titles for #828 (2026-12-25)

The document has 1,000 callouts. Repeat `NOTE`, `TIP`, `IMPORTANT`,
`WARNING`, `CAUTION` in order 200 times. Each block has a line such as
`> [!WARNING]` with no authored title, then `> Body 4.` (numbered 1 to
1,000) and a blank line. In a local copy of `bench.m`, `open_view` passed
the app's 27 French tag and title pairs to `mdcore_set_alert_titles`
before loading the document on the PR build. The base used its built-in
titles. The timed layout starts after the first view.

`core.py --case layout --careful` alternated ten runs per build on the
same M1 Pro with macOS 27.3.1, Xcode 27.3 and Odin 709b1cf (load 15.6).
Both builds used the same cached Metal library from unchanged shader source.

| Metric | Base `869e03d4` | PR `314d2d16` (French) | Difference |
| --- | --- | --- | --- |
| Full layout (CPU ms) | 31.2 ±15% | 31.9 ±7% | +2.4% time, +5.5% instructions (marked) |
| Whole run including setup (CPU ms) | 74.3 ±13% | 75.3 ±5% | +1.4% time, +4.3% instructions (marked) |
| Heap after layout (MB) | 5.22 | 5.24 ±3% | +0.4% |

Only the instruction counts were marked in this comparison.
A second run added a control with the same lookup and English titles
on the PR build (ten runs each, load 4.9). The extra work appeared when
the displayed text changed.

| Full layout | Base | PR (English) | PR (French) |
| --- | --- | --- | --- |
| CPU ms | 31.1 ±8% | 30.9 ±10% | 31.8 ±5% |
| Instructions (millions) | 222 ±2% | 221 ±2% | 229 ±2% |

## Local image refresh (2026-12-22)

Four alternating runs of all core cases on all 12 documents compared
`e293e1f` with `aa2d70b` on an M1 Pro running macOS 27.3.1. The Mac
was busy. The cases ran individually because the separate caret walk
failed after moving up from a list marker on both builds.

On the pictures document the core heap after layout was 7.99 MB on
the base and 7.97 MB with the change. Typing at a caret placed by a
click took 2.2% more instructions. A ten-run check of the typing case
on prose and pictures measured 1.7% more for that step on pictures.
The initial increase for a caret step in prose did not repeat.
These measurements cover the core only. The app and its file watchers
were outside the benchmark.

## Right-to-left layout in the native renderer (2026-12-24)

Per-paragraph RTL detection, container/marker mirroring, per-cell table
auto-RTL alignment, and multi-run mixed-bidi selection and decorations.
Base `695f6600`.

`core.py --base origin/main --documents all --case open --case layout --case type --case select --case source`
(four runs; the caret walk stops on `bench/short.md` on `origin/main` as
in the entries above): no regression on `short`, `cjk`, `table`, `real`,
or `front`. `prose`, `paragraph`, `html`, `notes`, `pictures`, and
`diagrams` ran with fewer instructions (-1.5 % to -16.6 %) because
`decorate_line` avoids redundant offset queries on code-only spans. On
`long`, first view was +1.3 % and later view +3.6 % instructions while
full layout was -0.4 % and total CPU instructions stayed flat.

Not measured: `app.py` (no Swift host changes).

## The text measuring in shared code (2026-12-22)

The widths with no shaping, the state of a line, and the box of a shape
moved from the CoreText backend to files that each backend shares. Base
`aa2d70b9`.

`core.py`, short, table, cjk, and paragraph, the cases `open`, `layout`,
and `type`: no difference that counts. The instructions of each number
are within 0.7 % of the base, but for a step of the caret in `cjk`
(-2.8 %, not marked).

Not measured: `app.py`. The host did not change, and the instructions of
the core are the same.

## A frame on Linux (2026-12-22)

`mdcore_draw` for 300 steps of a scroll of 7 points in `samples/full.md`,
in a virtual machine (Ubuntu 26.04, arm64, 6 cores) with no GPU: Mesa draws
on the processor. With the copy of the pixels to the memory of the host.

| Size | Median | 95 % |
| --- | --- | --- |
| 1920 by 1080, scale 1 | 1.12 ms | 1.82 ms |
| 3840 by 2160, scale 2 | 3.42 ms | 5.47 ms |

On the Mac the same samples have the same pixels as before the change,
byte for byte (13 frames).
`core.py` on the Mac, short and long, the cases `type` and `scroll`: the
instructions are within 1 % of the base. One time was marked (long, the
frame after a jump to the top, 3.7 to 6.4 ms) with the same instructions
(+0.1 %), so it is noise of the computer.

Not measured: a real GPU, a real screen, and the work of a host to show
the frame.

## A shared frame on Linux (2026-12-23)

A scroll of `samples/full.md` at a constant speed in the Linux app, in a full
screen of 3024 by 1872 at 120 Hz: MacBook Pro M3 Pro, Asahi Linux, Hyprland,
GTK 4.24 with its Vulkan renderer. Base `710037b`, which copies each frame to
memory. Three runs each.

| | Base | Shared buffer |
| --- | --- | --- |
| Refreshes with no new frame | 36 to 46 % | 0.1 to 0.7 % |
| One paint of GTK | 11 ms | 2.3 ms |

In a small window the missed refreshes went from 4.5 to 0.2 %.

Not measured: a scroll by hand with a touchpad or a wheel, another GPU, and the
clean-up of the code after these runs, which did not change how a frame is
drawn.

## Some time of use on Linux, and the memory of closed tabs (2026-12-28)

`linux.py --case use` with two runs of each build in turns: MacBook Pro M3 Pro,
Asahi Linux, a window of 900 by 800 at scale 2 in a headless sway. The base is
`a201ec3`. Short / long document.

| | Base | Change |
| --- | --- | --- |
| No input: CPU, percent of one | 0.28 / 0.27 | 0.28 / 0.32 |
| Scrolling at 125 frames per second | 4.7 / 4.4 | 4.2 / 4.0 |
| Typing 10 characters a second | 2.0 / 10.7 | 1.6 / 10.8 |
| Private memory after the first frame (MB) | 80 / 91 | 80 / 91 |
| Private memory after 5 more tabs were opened and closed two times (MB) | 118 / 243 | 92 / 113 |

The heap after the tabs closed was the same (58 / 71 MB): the pages were free,
and glibc kept them. The app now gives them back.

A diagram kept 4 MB of the heap for each closed tab. The layout of a diagram
reads `TZ` with `os.lookup_env`, which makes an arena for the thread, and Odin
frees it only at the end of a thread that Odin started. Each page of the Linux
app has a thread of its own, which now ends with `mdcore_thread_end`. Four
closed tabs kept 16.2 MB of the heap before, and 0.1 MB after.

Found, and not changed here, since it is in the shared core: a character typed in
the first block of a document parses all of it. In the long document that is
18 ms, and 0.2 ms in any other block. It is why typing there takes 10.7 percent
of a CPU.

## A mark before a letter of another script (2026-12-29, #972)

A text with such a mark is one word that is shaped and kept, where the text
system splits the line there. Base `1f9a5812`, a Mac with English.

`core.py`, short, `--case open --documents table`: the first view +0.4 % of the
instructions, a later view of the process +1.2 % (76.9 million), and no time
that counts. That is about one million instructions for each view, probably the one short
text that asks if the font splits; the table has cells of Cyrillic and Latin.
An earlier form of the change, with the same path for a Mac with English, had
no other difference that counts in `--documents all`, the cases `open` and
`layout`.

Not measured: `app.py` (the host did not change), and a Mac with one of the
four languages.

## The app with the performance HUD of Metal (2026-12-29)

`app.py`, ten launches of each build in turns, with the HUD off, against
`1f9a5812`. The Mac was busy (load 8), so the times have noise. No difference
counts. The change is in the host view only, so `core.py` was left out.
Short / long document.

| | Base | Change |
| --- | --- | --- |
| Launch to the first document frame, committed (ms) | 528 / 589 | 514 / 588 |
| Instructions of the app process, 6 s after the frame (millions) | 3027 / 3455 | 3003 / 3425 |
| Memory of the app process then (MB) | 72.0 / 91.9 | 72.1 / 92.0 |

## The caret in a text with no block (2026-12-29, #979)

Base `1f9a5812`, in turns, on a Mac in use. `core.py` with each case named, as
the walk of the caret still stops on `bench/short.md`: no difference that
counts. `app.py`, ten launches: no difference that counts; short / long, to the
committed frame 574 / 559 ms (the base 571 / 575), instructions 3011 / 3432
million (the base 3056 / 3439), memory 72.3 / 92.0 MB (the base 72.0 / 91.8).

## The message of a failed check for the host (2026-12-29, #980)

Base `1f9a5812`, in turns, on a Mac in use. `core.py` with each case named, as
the walk of the caret still stops on `bench/short.md`: a copy of all of the
long text runs 49 % fewer instructions (0.41 to 0.37 ms), for a reason not
looked for; one other marked row is a time with the same instructions.
`app.py`, ten launches: the instructions for the short document are marked,
-1.4 %, with runs up to 12 % apart. Short / long, to the committed frame
593 / 489 ms (the base 555 / 501, not marked), instructions 3002 / 3434 million
(the base 3043 / 3459), memory 72.0 / 92.0 MB (the base 72.0 / 91.8).

## Release notes in the native renderer (2026-12-29)

`core.py --base 11522e90 --documents all`, four runs of each build in turns,
with each case of `bench.m` named (open, scroll, end, change, type, select,
layout, describe). The Mac was busy (load 3 to 10), so the instructions are the
measure. No instructions of a document count as more work, and the heap is
between -1.1% and +0.7% of the base. "Parse" of `paragraph` had +41%, with a
spread of 29%: ten runs of that case alone gave +0.1%.

With no `--case`, `core.py` stops at its walk of the caret, in the base too:
"text typed after Up from a list mark is not where the caret is".

`app.py`, ten launches of each build in turns, against `f3946b61`. No
difference that counts is a cost. Short / long document.

| | Base | Change |
| --- | --- | --- |
| Launch to the first document frame, committed (ms) | 530 / 546 | 542 / 537 |
| Instructions of the app process, 6 s after the frame (millions) | 2825 / 3234 | 2825 / 3239 |
| Memory of the app process then (MB) | 71.6 / 79.4 | 71.7 / 78.7 |

The page of release notes: the history of all releases (203 KB), in one core,
as a plain document and with `mdcore_set_release_notes`, six runs of each in
turns. `bench.m` had one more line for it, which is not in the repository.
Millions of instructions, and MB for the heap.

| | Plain | Release notes |
| --- | --- | --- |
| Parse | 23.3 | 27.8 |
| First view and its frame | 117 | 147 |
| Scroll frame, glyphs ready: mean | 0.74 | 0.84 |
| To the end: layout and first frame there | 52.4 | 64.6 |
| All of the document laid out | 805 | 824 |
| Heap with all of the document laid out | 8.6 | 9.5 |

## Bold text that ends beside a CJK character (2026-12-30, #936)

The parser looks for a CJK character at a run of two or more "*" that has
punctuation beside it. Base `961ef6e2`, a MacBook Pro with M5 Max that had load
from other programs, so read the instructions before the times.

`core.py --documents short,long,cjk`, the cases `open`, `change`, `type`, and
`layout`: no difference that counts. The parse, short / long / cjk: 0.089 / 5.81 /
0.288 ms (the base 0.099 / 5.89 / 0.288), instructions +0.9 % / +0.6 % / +4.4 % (the
last with a spread of 23 %).

`app.py`, two times, since the first run marked one time: `short` to the
committed frame, 350 to 371 ms, with the same instructions. The second run marked
nothing.

| Short / long document | Base | Change | Base, again | Change, again |
| --- | --- | --- | --- | --- |
| To the committed frame (ms) | 350 / 365 | 371 / 410 | 360 / 408 | 371 / 419 |
| Instructions, 6 s after the frame (millions) | 2819 / 3288 | 2817 / 3260 | 2899 / 3323 | 2905 / 3329 |
| Memory then (MB) | 74.2 / 94.4 | 74.8 / 94.4 | 74.2 / 94.3 | 74.4 / 94.4 |

The cases `scroll`, `end`, and `select`, against `d532112d` with the same three
documents, four runs of each build in turns: no difference that counts. The
instructions of a scroll frame are between -0.5 % and +0.0 % of the base on long
and cjk, and the heap after the scroll passes between -0.1 % and +0.2 % on all
three.

None of those documents has bold text beside a CJK character, so `corpus.py` has
`cjk-bold` now: 293 KB with 2,861 of them. Against `d532112d`, four runs of each
build in turns, the cases `open`, `change`, `type`, and `layout`. The two builds
show another page here (bold text, and no asterisks), so only the parse compares
the same work.

| `cjk-bold` | Base | Change | Instructions |
| --- | --- | --- | --- |
| Parse (ms) | 0.786 | 0.836 | +8.5 %, marked |
| Layout of the first view and its frame, fonts and glyphs new (ms) | 103 | 103 | -0.2 % |
| A change of the text in its middle (ms) | 8.19 | 8.26 | +1.3 % |
| A typed character in the middle / at the end (CPU ms) | 0.429 / 0.792 | 0.408 / 0.826 | -6.8 % / -4.2 %, marked |
| A typed character at a caret that a click put in the view (CPU ms) | 2.29 | 2.97 | +48.2 %, marked |
| A step of the caret (CPU ms) | 0.422 | 0.349 | +89.5 %, marked |
| All of the document laid out (CPU ms) | 1414 | 845 | -39.5 %, marked |
| Heap with all of the document laid out (MB) | 49.7 | 43.2 | marked |

## A link to a place that raw HTML names (2026-12-30, #1003)

Opening, scrolling, and typing do nothing for these names: `core.py --documents
short,long`, the cases `open`, `scroll`, `type`, and `change`, against `e0b7eb44`,
has instructions between -1.2 % and +1.3 % of the base for each number, and the
same heap. The Mac had load from other programs, so the times moved both ways.

`app.py`, ten launches of each build in turns: no difference that counts.

| Short / long document | Base | Change |
| --- | --- | --- |
| To the committed frame (ms) | 608 / 546 | 587 / 559 |
| Instructions, 6 s after the frame (millions) | 3325 / 3745 | 3323 / 3740 |
| Memory then (MB) | 72.6 / 92.6 | 72.3 / 92.6 |

The search runs when a reader follows a link to `#name`. The `long` document, one
time and ten times, with a tag added at its end; the median of nine calls:

| `mdcore_anchor_top` (ms) | 1.1 MB | 11.4 MB |
| --- | --- | --- |
| No tag | 0.57 | 4.83 |
| A tag with another name | 0.48 | 4.95 |
| The tag of the link (a parse of all of the source) | 7.67 | 72.0 |

## The iOS app on the same core (2026-12-30, #1014 to #1025)

The stack changes the core for the text input of UIKit and for the selection in
Read mode, and takes parts of the Mac's picture store and paper session into files
that both apps use. The Mac app has the same speed: `core.py` with all cases, four
runs of each build in turns against `c1e87dc7`, has instructions between -1.3 % and
+1.4 % of the base, the same heap, and no marked difference.

`app.py`, ten launches of each build in turns: no difference that counts.

| Short / long document | Base | Change |
| --- | --- | --- |
| To the committed frame (ms) | 527 / 546 | 539 / 562 |
| Instructions, 6 s after the frame (millions) | 3300 / 3718 | 3307 / 3720 |
| Memory then (MB) | 71.6 / 91.7 | 71.8 / 91.8 |

The iOS app, a Release build in the simulator, one run. The simulator does not count
the memory of the GPU, so a number on a device is higher.

| | 1 MB | 10 MB |
| --- | --- | --- |
| Memory with the document open (MB) | 36 | 94 |
| Memory after typing in it (MB) | 48 | 131 |
| A PDF: time (s) / highest memory (MB) | 3.1 / 178 | 22 / 1597 |

A page with twelve photos of 12 megapixels has 33 MB open, and its PDF takes 1.1 s
with 71 MB at the highest. The layout of all of a document for paper is what costs
the memory of a PDF, so the app does not start one that has no room.

## A PDF keeps the text of one page (2026-12-31)

Each read of a page of paper shaped its lines, and nothing released them, so the
shaped text of the full document was in memory at the end. Now a page releases the
text of the others. The PDFs have the same bytes as before but for their date.

The iOS app, a Release build on an iPhone 14 Pro, one run of each: time (s) / highest
memory (MB).

| Document | Before | After |
| --- | --- | --- |
| README, 31 KB | 0.9 / 156 | 0.9 / 143 |
| 1 MB, 714 pages | 3.1 / 307 | 3.6 / 180 |
| 10 MB, 7395 pages | 25.3 / 1960 | 33.9 / 371 |

The time is higher because a page is shaped once for its pictures and once more when
it is drawn. Pictures of the web are part of these times, which change by some
seconds between runs. 657 MB stayed after the PDF of 10 MB before, 233 MB now.

The same build with no PDF: a document opens in 0.11 to 0.14 s (31 KB and 1 MB) and
0.20 s (10 MB), with 73 to 81 MB and 130 MB of memory, and the app's part of a typed
key is 3 to 6 ms.

## Less space below a closed part, more above a heading (2027-01-01)

Two pull requests, measured together against `main` (ce39ff83).

`core.py --documents all`, all cases by name, four runs, with the Mac in use: the
layout of all of a document has -0.8 to +1.3 % of the instructions of the base in
each document, and the heap is the same. `real` shows +33 % for a typed character
at a caret that a click put in the view. That is the place, not the work: the page
is higher, so the click is in another block. With lines added at the end of that
document the base itself has 2.2 to 3.4 million instructions there, and each build
is the lower one at some places.

The cases are by name because the walk of the caret stops on `main` too ("text
typed after Up from a list mark is not where the caret is").

`app.py`, ten launches of each build in turns: no difference that counts.

| Short / long document | Base | Change |
| --- | --- | --- |
| To the committed frame (ms) | 565 / 594 | 584 / 605 |
| Instructions, 6 s after the frame (millions) | 2971 / 3387 | 2972 / 3392 |
| Memory then (MB) | 72.0 / 92.0 | 71.9 / 91.9 |

## Paper that keeps wide tables and code at their size (2027-01-01, #1065)

`core.py --base feature/rex-copy-button --documents short --case open --case layout`,
four runs of each build: no difference that counts. Only the block of the Rex
terminal sets `paper_scrolls`; a view and print take the paths of before.

| Short document | Base | Change | Instructions |
| --- | --- | --- | --- |
| Layout of the first view and its frame, fonts new (ms) | 8.73 | 8.60 | -0.1 % |
| The same in a later view of the process (ms) | 2.09 | 2.05 | -0.1 % |
| All of the document laid out, by frames through it (CPU ms) | 10.4 | 10.1 | -0.2 % |
| Heap with all of the document laid out (MB) | 6.86 | 6.88 | – |

With `--documents all` and the same two cases, on a busy computer, no difference
that counts in any of the twelve documents: the layout of all of each one is
between -0.4 % and +0.4 % of the instructions. `app.py` was not run, because no
host of the app sets `paper_scrolls`.

## The places of Find matches for a host that draws them (2027-01-01, #1067)

`core.py --base feature/rex-expand-diagram --documents short --case open --case layout`,
four runs of each build: no difference that counts. The instructions tell it,
because the computer was busy. Each line of a selection asks if its table is
made smaller (`line_scale`), which a layout never does.

| Short document | Base | Change | Instructions |
| --- | --- | --- | --- |
| Layout of the first view and its frame, fonts new (ms) | 8.99 | 9.19 | 0.0 % |
| The same in a later view of the process (ms) | 2.12 | 2.18 | 0.0 % |
| All of the document laid out, by frames through it (CPU ms) | 10.7 | 10.8 | +0.1 % |
| Heap with all of the document laid out (MB) | 6.87 | 6.86 | – |

With `--documents all --base feature/rex-sideways-scroll`, on a busy computer, no
difference that counts in any of the twelve documents: the layout of all of each
one is between -0.7 % and +0.6 % of the instructions. `app.py` was not run: a
view has no table that is made smaller, and a frame with no selection does not
ask for the scale.

## Alerts that fold on paper of a screen (2027-01-01, #1070)

`core.py --base perf/rex-large-files --documents short --case open --case layout`,
four runs of each build, on a busy computer: no difference that counts. Only
paper asks the changed question, so a view takes the path of before.

| Short document | Base | Change | Instructions |
| --- | --- | --- | --- |
| Layout of the first view and its frame, fonts new (ms) | 20.5 | 17.2 | +0.1 % |
| The same in a later view of the process (ms) | 5.58 | 4.59 | +0.2 % |
| All of the document laid out, by frames through it (CPU ms) | 26.5 | 20.6 | 0.0 % |
| Heap with all of the document laid out (MB) | 6.86 | 6.85 | – |

With `--documents all --base perf/rex-large-files` and all cases, on a busy
computer: the layouts, the whole run of each of the twelve documents, and a
change of the text are between -1.1 % and +0.7 % of the instructions. Four small
measures differ by more in one document each, in code that this change does not
touch: a copy of all text (-38 %, prose), the frames for accessibility (+21 %,
short), a typed character with Find open (+13 %, front), and a step of Find in
the source view (+36 %, front). `app.py` was not run: a view is no paper.

## Edges of the paper and selected front matter (2027-01-01)

`core.py --base feature/rex-outline --documents all --case open --case layout`:
no difference that counts in any of the twelve documents, each measure between
-1.0 % and +1.1 % of the instructions. `app.py` was not run: the changes are in
`mdcore_paper_draw` and in a new call, and a view makes neither.

## Speed of a held scroll key (2027-01-02, #1085)

The down key held for 2.5 s with the default repeat of macOS (83 ms) over a
document of 800 paragraphs, Release builds in turns, two runs each. The speed is
that of the steps that the render loop drew, over 25 ms, from one second after
the press to the release. The updates are the changes of the window on the
built-in 120 Hz display, in a capture at 120 samples a second
(ScreenCaptureKit). The repeats were made in the app: the system drops those
sent to an app in the background. The test code is not in the repository.

| | Base | Change |
| --- | --- | --- |
| Speed, 5 % to 95 % of the frames (points a second) | 396–756 | 574–577 |
| Standard deviation of the speed | 114 | 1–2 |
| Way and time to rest after the release | 76 points, 243 ms | 50 points, 192 ms |
| Updates of the window a second | 111, 107 | 111, 110 |
| Gaps of one refresh (8.3 ms) | 223 of 223, 206 of 214 | 224 of 224, 220 of 222 |

`app.py <base.app> <change.app>`, ten launches each, on a busy computer: no
difference that counts.

| | Base | Change | Difference |
| --- | --- | --- | --- |
| Short: launch to the first frame, drawn (ms) | 671 | 647 | -3.6 % |
| Short: instructions (millions) | 3084 | 3074 | -0.3 % |
| Short: memory (MB) | 73.0 | 72.8 | -0.2 % |
| Long: launch to the first frame, drawn (ms) | 570 | 560 | -1.7 % |
| Long: instructions (millions) | 3476 | 3473 | -0.1 % |
| Long: memory (MB) | 92.1 | 92.1 | +0.1 % |

`core.py` was not run: nothing in the core changed.

## Small pictures keep their own corners (2027-01-02, #1084)

Each picture that shows asks for its size one more time, with no limit of the
text width. `pictures` is the document that it can change. Two builds in turns
on a busy computer: no difference that counts.

| `pictures` | Base | Change | Instructions |
| --- | --- | --- | --- |
| Layout of the first view and its frame, fonts new (ms) | 13.7 | 14.8 | +1.2 % |
| The same in a later view of the process (ms) | 3.07 | 3.60 | +0.2 % |
| All of the document laid out, by frames through it (CPU ms) | 32.3 | 34.6 | 0.0 % |
| Scroll frame, new glyphs: mean (CPU ms) | 0.140 | 0.164 | +1.8 % |
| Scroll frame, glyphs ready: mean (CPU ms) | 0.129 | 0.143 | +2.8 % |
| Heap with all of the document laid out (MB) | 7.87 | 7.86 | – |
| App: launch to the committed frame (ms) | 533 | 537 | -1.0 % |
| App: memory, 6 s after the frame (MB) | 116 | 114 | – |

The rows of the core are from `core.py --base origin/main` with `--documents all
--case open --case layout`, and the two of the scroll with `--documents pictures
--case scroll --case end --case change --case type --case select`. The rows of
the app are from `app.py --documents short,pictures`; with `short` it took 563
and 560 ms to the committed frame.

With all twelve documents, the layout of all of each one is between -0.7 % and
0.0 % of the instructions. The other five cases marked two slower times with the
same instructions (a typed character in `paragraph`, a scroll frame in `html`);
a second run, with the last form of the change, marked none. The walk of the
caret in `core.py` stops in `short.md` ("text typed after Up from a list mark")
with the base too, so the cases were run by name.

## The header of a table at the top of the view (2027-01-02, #901)

The display list has the header row of a table that goes past the top of the
view, and the frame draws it in one more band. `table` (192 KB, one table) is
the document that it can change. Two builds in turns on a busy computer, so
read the instructions.

| `table` | Base | Change | Instructions |
| --- | --- | --- | --- |
| Scroll frame, new glyphs: mean (CPU ms) | 0.118 ±145 % | 0.351 ±45 % | +5.6 % |
| Scroll frame, glyphs ready: mean (CPU ms) | 0.171 ±112 % | 0.279 ±61 % | +4.7 % |
| To the end: layout and first frame there (ms) | 8.63 | 9.15 | +2.6 % |
| A typed character in the middle of the text, the view at the end (CPU ms) | 2.10 | 2.21 | +1.9 % |
| A typed character at a caret that a click put in the view (CPU ms) | 0.901 | 0.862 | +9.9 % |
| A typed character with the matches of Find on the page (CPU ms) | 2.30 | 2.26 | +2.2 % |
| All of the document laid out, by frames through it (CPU ms) | 112 | 84.2 | +3.6 % |
| App: launch to the committed frame (ms) | 663 | 709 | -0.1 % |
| App: memory, 6 s after the frame (MB) | 72.6 | 72.6 | – |

The 9.9 % are about 0.6 million instructions for a key: the header row is
shaped again for each display list when it is far above the view
(`header_trim`). In the other eleven documents no number of the page counts as
different. The cases were run by name, as the walk of the caret stops in
`short.md` with the base too. One of the 44 launches of this build had no
signpost of its frame in 30 s; 20 more launches with the same document all had
one.
