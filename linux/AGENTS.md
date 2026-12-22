# The Linux app — agent guide

A GTK 4 and libadwaita app in Odin that shows Markdown files. The page is
drawn by the core of the macOS app (`markdown-core/`; its Linux facts are in
`markdown-core/guide/linux.md`). The core is imported as an Odin package
(`mdcore`), so the calls of `include/mdcore.h` are called directly. State: a
reader window. No pictures, diagrams, or check boxes of tasks, no selection,
no tabs, no settings, no package; a file is read on the main thread.

## Rules

- `src/frames.odin` owns the core of a page and its render thread. Each frame
  is a `GdkTexture` over memory from a pool.
- **A scroll asks for its frame at once, and `snapshot` waits for it**, at
  most 8 ms (100 ms for a new size, which must not show the old one). So the
  frame is on the screen in the refresh of its event; a frame that is shown
  when it is ready came one refresh later. With a frame that is late,
  `snapshot` shows the one before, and `frame_done` asks for a new snapshot.
- The page is on whole pixels of the device (`page_place`), or it blurs at
  125 and 150 %. Never `gtk_snapshot_append_scaled_texture`: it blurs above
  100 %.
- The range of the page changes when a frame lays out a part, and its top is
  not always 0 (`mdcore_page_area`). `update_area` gives it to the
  adjustment, only on the main thread and never in `snapshot`:
  what needs a new layout there waits for the next refresh (`refresh_later`).
- Home and End go to a place of the document, not to a distance: `goal` is
  that place, and the core keeps the text there while the scroll runs.
- GTK animates the keyboard scroll (`scroll-child` of the scrolled window).
- GTK paints the page color (the CSS class `view`), and the frame is
  transparent. The colors of text, links, and selections are those of the
  theme and the accent color; the colors of code, alerts, and charts are
  those of the macOS app: `style.odin` is the twin of
  `NativeRendererStyle.swift` and of `codePalette`, so change them together.
- The bindings are a copy (`bindings/README.md`). `gio.application_run`
  loses two small blocks of memory, one time.

## Build and check

On Linux, with the packages of `.github/workflows/linux.yml`:

```bash
linux/build.sh /tmp/app && /tmp/app/markdown-preview samples/full.md
linux/tests/run.sh /tmp/app /tmp/shots
```

`tests/run.sh` drives the app with real key, wheel, and pointer events on a
virtual screen, and keeps a picture of each step. Look at the pictures after
a change of the page. `-define:TIMES=true` after the output folder of
`build.sh` prints how long each `snapshot` waited, and if its frame was the
newest and had the right size.
