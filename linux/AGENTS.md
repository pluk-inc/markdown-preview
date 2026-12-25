# The Linux app — agent guide

A GTK 4 and libadwaita app in Odin that shows Markdown files. The page is
drawn by the core of the macOS app (`markdown-core/`; its Linux facts are in
`markdown-core/guide/linux.md`). The core is imported as an Odin package
(`mdcore`), so the calls of `include/mdcore.h` are called directly. State: a
reader window. No buttons on code and diagrams, a check box of
a task cannot be clicked, not in a store, and only English.

## Rules

- `src/frames.odin` owns the core of a page and its render thread. Each frame
  is a `GdkTexture` over a GPU buffer of the core (`frame_share`), or over
  memory from a pool where GTK cannot show such a buffer. The free buffers are
  those of all pages, and end when no page shows any more: a change of tabs
  hides one page before it shows the other, so that waits for an idle moment. A page that
  is hidden draws nothing, and drops the frame that was in progress.
- **A scroll asks for its frame at once, and `snapshot` waits for it**, at
  most 8 ms (100 ms for a new size, so that a resize does not show the old
  one; after that it does, because an empty page flashes). So the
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
- `src/pointer.odin` asks the core at each move of the pointer only for
  `mdcore_pointer_shape`, which never waits; the other questions wait for the
  frame that is drawn, so they come after a press, or for a tooltip on a link.
- A scroll by touch cancels the press of the page, and GTK then sends the end
  of the drag too: only `press_cancelled` keeps it from a click on a link.
- A link to a Markdown file opens a tab beside its page, and a tab that closes
  goes back to the page of its link, or first to another tab of that page. A file that is open already comes to the
  front, in its window. There is no way back in a tab.
- `AdwTabView` takes Ctrl+Home and Ctrl+End for the first and the last tab;
  `window.odin` turns that off, because they are keys of the page.
- `src/document.odin` has one file for its whole life, and reads it again when
  `GFileMonitor` says that a change is done, never at each change: a file that
  is half written would show. The monitor does not follow a link, so the
  target of one has a monitor of its own. So has a target that is not there yet
  (`link_chain`). A link in the middle of the path has
  none: `document_check` looks at it when the window becomes active. A file that goes away leaves its
  page, because an editor that saves can remove the file first.
- `src/find.odin`: each document has its own search bar. `GtkSearchBar` empties
  its field while it closes, and that is a change of the text too: a search
  that opens the bar there opens it again without end.
- `src/outline.odin` asks `mdcore_heading_at` after each frame, not at each
  scroll: the core has no answer while it draws. After a click the row stays
  marked until the page moves, because the last headings of a document cannot
  come to the top. `GtkListView` selects the row under the pointer when one
  click activates a row, so `row_selected` puts the mark back.
- `src/sidebar.odin` has the two panes of the sidebar, the outline and the
  files, with the switch below them. The choice stays (`sidebar` of the
  settings) for the next window; one that is open keeps its own pane.
- `src/files.odin` shows folders and Markdown files, as the project navigator
  of the macOS app. It reads a folder when it opens, and none before the pane
  shows. `GtkTreeListModel` also makes the model of a closed folder, to see if
  it can open, and drops it at once: `folder_read` waits, and reads only for a
  model that is still there. The root stays when the open file is below it. What changes the rows
  waits for `mark`: a change inside `items-changed` breaks the list. A reveal
  opens each folder on the way to the open file one time, so a folder that the
  user closes stays closed. A sort asks for the key of an entry at each
  comparison, so `entry_key` keeps it on the entry. A click on a file opens it
  in a tab, as a link does. The selection is only the mark of the open file, as
  in the outline, so `row_selected` puts it back.
- The `outline` action of a window holds its split view, so the tabs in it end
  after the `Window` is freed: `window_destroyed` disconnects the two first,
  and then the sidebar.
- `src/settings.odin`: `build.sh` compiles the schema (`data/`) beside the
  app, and the app reads it there before the ones of the system, so a build
  runs with no install. The themes are the presets of the macOS app
  (`ThemePreset.swift`) with the serif font of the system. Zoom makes the page
  larger, not the window: sizes, column and padding, as on macOS.
- `src/colors.odin`: the System theme, the default, takes its colors from
  `~/.config/markdown-preview/colors`, a file that the user or a tool of the
  desktop writes. The app knows no desktop: a tool that has a palette writes
  the file. A line is `name = #rrggbb`, and a line that is not is passed over.
  `background` and `foreground` make the theme; without the two it looks as
  Original does. `accent`, `code-background`, `sidebar-background` and the
  names of `CODE_NAMES` (`code-string`) are optional; without
  `accent` it is that of the system. The light or the dark look follows the
  background. On a light page `TEXT_CONTRAST` is the least contrast of the
  text: a softer `foreground` gets darker in its own hue, because the thin
  strokes of a document font look paler than the same color in a terminal.
  The order of `CODE_NAMES` is that of `nativeCodeRoles` in
  the macOS app. In a Flatpak `XDG_CONFIG_HOME` is the folder of the sandbox,
  so the app asks `HOST_XDG_CONFIG_HOME` first.
- The color file becomes the row of the theme in `THEMES`. A change of it
  emits `changed::theme`, as a choice of the user does, with an interned name:
  a binding of GSettings compares the address of the name and ends the app when
  it is another. If the folder of the file did not exist when the app started,
  GIO looks for it every few seconds. If the file is a link, each link on
  the way and its end are watched (`link_chain`), because a change of one does
  not change the others. GIO takes `..` out of a path without a look at links,
  so the chain has real folders. A link among the folders
  has no monitor: `colors_check` looks again when a window becomes active.
- The `nil` that ends the arguments of a C function such as
  `g_build_filename` needs a type (`cstring(nil)`): a bare one does not reach C
  as a null.
- The outline of a wide window is a choice that stays (`Window.beside` and the
  settings); the one over a narrow page is not, and `outline_uncover` closes
  it before anything on the page needs the keys.
- `src/figures.odin` draws diagrams off the main thread, in a `GTask` with no
  source object: a task that holds the page lets its `dispose` run on the
  thread of the task. `Figure_Drawer` lives as long as its last task.
- `src/boxes.odin` has two real check buttons, and `snapshot` draws one of them
  at each task. The tasks come from the render thread with their frame, so a
  late frame has its own boxes.
- `src/wide.odin` puts a real scrolled window on each wide code block and
  table, for its scroll bar and its momentum; the core draws the text. Some
  versions of GTK let such a window take a vertical scroll too, so the page
  turns its scroll controllers off for one (`wide_direct`). CI cannot show
  this: its GTK does not do it, and its wheel has no touchpad.
- `src/images.odin` answers what the core asks of pictures, with the decoder of
  the system (`gdk-pixbuf`, which runs each decode in a sandbox of its own on
  new systems). It gives no size without a full decode, so sizes come in groups
  of 8 and not all in one layout. Each picture that moves has a decoder of its
  own, which only its task uses: `gdk-pixbuf` changes the animation when it is
  read. It starts again when it comes back into the view,
  or goes on when it was away for less than one of its pictures. How many times it
  plays is what the decoder says; the new one of `gdk-pixbuf` plays forever.
- `src/headers.odin` reads the size of a picture before the decode and refuses
  more than 64 megapixels: the decoder of the system took 3 GB for a PNG of
  150 KB. An SVG is never decoded at the size it gives, only at the size that is
  shown. A format it does not know is shown only from a file, not from the web.
- `src/web.odin` loads the pictures of the web with `libsoup`, on the main loop,
  6 at a time, and stops each at 32 MB. It follows redirects itself, so that none goes to plain
  `http`, and ends each other answer than 200 at its headers. It asks `http` addresses as `https`, as the macOS app
  does. `MARKDOWN_PREVIEW_TEST_WEB` permits plain `http` to `127.0.0.1`, only
  for `tests/web.test.sh`.
- `free_all` of the temporary memory is only for the end of a handler of GTK.
  A helper that a handler can call uses `DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD`:
  with `free_all` it takes away the strings of its caller.
- A task that uses the temporary memory of Odin gives it back at its end: a
  thread of the pool of GLib that ends would keep its 4 MB.
- GTK animates the scroll of Home and End (`scroll-child` of the scrolled
  window). The arrow and page keys move the page at once: that animation
  starts again at each repeat of a held key and loses a part of each step.
- GTK paints the page color (the CSS class `view`), and the frame is
  transparent. The colors of the page, text, links, and selections are what
  the CSS says, so the `gtk.css` of a user works too: `Hues` reads them from
  widgets that draw nothing, because libadwaita has no call for the color of a
  CSS variable. They have to be visible, or GTK does not tell them of a change.
  The backgrounds of code are the page with a little of the text color. The app has no code for one desktop. The colors of code text,
  alerts, and charts are those of the macOS app: `style.odin` is the twin of
  `NativeRendererStyle.swift` and of `codePalette`, so change them together.
- `src/divider.odin` makes the sidebar resizable, which `AdwOverlaySplitView`
  cannot do. Its grip is on the side of the page, because the scroll bar of the
  sidebar is at the edge. The grip moves with the edge, so a drag counts from the
  window. Over a narrow page the sidebar leaves a part of the page to click on.
- The bindings are a copy (`bindings/README.md`).

## Build and check

On Linux, with the packages of `.github/workflows/linux.yml`:

```bash
linux/build.sh /tmp/app && /tmp/app/markdown-preview samples/full.md
linux/build.sh /tmp/app test
linux/tests/run.sh /tmp/app /tmp/shots
```

`tests/run.sh` drives the app with real key, wheel, and pointer events on a
virtual screen, and keeps a picture of each step. A comparison leaves out the
strip of the scroll bar, which fades. Look at the pictures after a change of
the page. `xdotool` sends Alt with a function key: send its number (F9 is 75).
It does not test a fractional scale: the virtual screen has none. `-define:TIMES=true` after the output folder of
`build.sh` prints how long each `snapshot` waited, and if its frame was the
newest and had the right size.
CI runs it as root, who may read each file: a test about permissions starts
the app with `setpriv`, without that right (`reload.test.sh`).

## The package

`sh.pluk.md-preview.yml` builds the Flatpak, and `install.sh` puts a
build in a prefix for any other package:

```bash
flatpak-builder --user --install --force-clean --state-dir=state out linux/sh.pluk.md-preview.yml
```

- The app may read all files of the user (`--filesystem=host:ro`): a file from
  a portal comes alone, without the pictures beside it, and a change of it is
  not seen. It has no right to write.
- `/tmp` is not in that right, so a file there has the limits of the portal.
- The dark look of the desktop comes only through the portal. The driven tests
  turn it off, so `look` fails on an installed Flatpak; and all its runs share
  one folder of settings, so run the parts one at a time.
- A new Odin version changes three files together: this manifest, and
  `linux.yml` and `core-linux.yml` in `.github/workflows/`. CI does not build
  the Flatpak, so an old version there does not show.
- Before a store takes it, the metadata needs a release and pictures of the
  app, and the formula library (`markdown-core/pkg/ratex/lib`) must be built
  from its source.
