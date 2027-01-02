# Markdown Preview for Linux

A Qt Quick window around the Markdown core of this repository
(`markdown-core/`): it opens a file, scrolls it, edits it, and follows a change
of the file. On Omarchy it also takes its colors from the theme. It is a beta: the About box, the changelog, and the GitHub release say so.

Not here yet: settings, and animated PNG pictures and SVG pictures that CSS
animates (they show and do not move).

## Build

Needs Odin on the `PATH`, CMake, Qt 6 (base, declarative, svg, imageformats, wayland), and
the libraries of the core: harfbuzz, freetype, fontconfig, fribidi, libthai,
libunibreak, cairo, and EGL.

```bash
bin/build && build/markdown-preview --new-window ../samples/full.md
bin/test
```

`-DCMAKE_CXX_FLAGS=-DFRAME_TIMES` prints for each frame how long the window
waited for it, if it was the newest, if it had the right size, if it came
with no copy, and where the page was.

## Run it on a Mac

OrbStack 2.3 or later shows the window of a Linux app beside the Mac windows:

```bash
linux/bin/mac                        # samples/full.md
linux/bin/mac . README.md            # a folder in the sidebar, and a file
linux/bin/mac --test                 # the tests of the app, with options of ctest
```

It builds the checkout that it is in, with changes that are not committed, and
opens a new window. A window that is open keeps its old build. The first run
makes an Ubuntu 26.04 machine (`mdp-linux-gui-ubuntu`, or `MDP_MACHINE`) and
takes some minutes. The builds are in the machine, in
`~/markdown-preview-builds`, one for each checkout. That folder is safe to delete.

- The files are those of the Mac: a save in the window changes them.
- The machine has no Omarchy, so the script gives it a light theme
  (`~/.local/state/omarchy/current/theme/colors.toml`) and a stand-in for
  `hyprctl` with a corner radius of 8. Without them the app is dark and has
  sharp corners. Change the theme file to see other colors.
- OrbStack's own desktop portal has no file picker and no font, so each window
  runs on a session bus of its own with the GTK portal.
- The GPU is a virtual one: frames are shared as on a real computer, but
  speed and Hyprland need a test on real hardware.

## Packages

A pull request that changes a recipe builds all of them, and a tag
`linux-vX.Y.Z` also publishes them (`.github/workflows/linux-release.yml`).

- `packaging/archive/build` makes the archive for every recent distribution. It
  has the app, Qt, and the libraries that not every desktop has, and it unpacks
  into any folder.
- `packaging/arch/` is the recipe for Arch and what is based on it, such as
  Omarchy.
- `snap/snapcraft.yaml` at the root of this repository is the snap.

The archive is built on the oldest system that it is for, Ubuntu 24.04 (glibc
2.38). Debian 12 is too old: the core needs harfbuzz 7, and Qt for ARM needs that
glibc. To build one:

```bash
docker run --rm -v "$PWD:/source:ro" -v /tmp/work:/work ubuntu:24.04 /source/linux/packaging/archive/build /work
```

- `system` in that script lists the libraries that stay out. The graphics
  driver of the system loads into the app and needs its own, newer versions of
  them (libstdc++, wayland, xcb), so a copy of an older one breaks it.
- The GTK platform theme of Qt stays out for the same reason: it loads the GTK
  of the system beside the older cairo of the archive.
- `packaging/archive/check` opens a file with the archive on another
  distribution, and names each library that is missing there.

The snap brings the Qt of Ubuntu 26.04 (6.10). In that version
`QtSvg::DisableAnimations` crashes, so `SvgMotion::draw` avoids it before 6.12.

The snap runs in a sandbox: it reads the files of your home folder that are not
hidden, and it does not follow the Omarchy theme, so on Omarchy use the Arch
package.

## How a frame gets to the screen

`Frames` owns the core and a thread that draws. The core shares each frame as
a GPU buffer (DMABUF), `Frames::share` makes an EGL image of it, and
`MarkdownPage::updatePaintNode` shows that as a texture, so nothing is copied.
The core gets a buffer back one frame after it left the screen. Where the
scene graph has no EGL, as in the tests, frames come through memory.

`Frames::warmUp` draws a small page on a thread while the window loads, because
the first frame of a process waits for the driver, the shaders, and a font.

## Fonts and text color

`Fonts` follows the desktop live, through the settings portal: the window has
the interface font (`font-name`), the page has the document font
(`document-font-name`), and code has the
monospace font of fontconfig, which is what `omarchy font set` writes.
`Theme::readable` makes soft text on a light page darker.

## Editing

Edit in the toolbar, or Ctrl+E, makes the page a text area: the core edits the
Markdown, and `src/pageediting.cpp` gives it the keys, the pointer, and the
input method.
The row under the toolbar has the formats and the switch to the source.

Nothing is written before Ctrl+S. Edits that are not saved stay in the page
after Edit Mode ends, and the window asks before it closes a tab with them.
Another file then opens in a tab of its own. A save replaces the file in one step (`QSaveFile`) and keeps its line
breaks and permissions. It asks first when another program changed the file.
A file that is not UTF-8 can only be read.

## Tabs

`Tabs` (`src/tabs.cpp`) holds a `Tab` for each document: a `Backend` (the file)
and a `MarkdownPage` (the core with its text, undo, place, search, and text
size). Everything else in `Main.qml` is there once and shows
`tabs.current`. With one tab the strip is hidden.

- The picker and a drop open a file in a new tab in front. A link and a click in
  the sidebar open it in the tab that shows, so a look through a folder leaves
  one tab. A double click in the sidebar keeps both: the file before gets its
  tab back, at its place.
- A tab with changes that are not saved is never replaced: the file opens in a
  new one, with no question.
- Ctrl+click or a middle click on a link or a file, and Ctrl+Enter in the
  sidebar, open it in a tab behind this one, as Command+click does on the Mac.
  While editing, Ctrl+click follows the link and a middle click pastes. A right
  click on a file in the sidebar has "Open in new tab", in front.
- An empty tab is always used first.
- A file that is open already comes to the front, and does not open twice.
- A folder that is dropped or opened shows in the sidebar.
- A file or a folder that another program opens goes to the window that was used
  last, as tabs in front. `OneWindow` hands it over on the session bus, and the
  second program ends. If no window takes it within three seconds, or the window
  waits for an answer about changes, the file gets a window of its own.
  `--new-window` always gives one, and a launch with no file does too; such a
  window still takes the files that come later. Without it a build that you test
  hands its files to the installed app.
- More files on the command line or in a drop get a tab each.
- A new tab is empty, and the picker starts in the folder of the tab before.
- After a tab closes, the one used before it shows, as in Zed.
- Closing the window asks for each tab that is not saved. Nothing is given up
  until every one has its answer: Cancel keeps the changes of all of them.
- A hidden tab draws nothing and gives its frames back, and a tab that never
  showed has no core yet. Measured at 1920 x 1200 (2026-12-28): 3 MB for each
  hidden `samples/full.md`, 4 ms to switch to it, and 16 ms to a file of 5 MB.

## Code blocks

`CodeTools.qml` shows the language, Wrap, and Copy on the code block under the
pointer, and a scroll bar on code or a table that is wider than the page. The
pill (`Pill.qml`, `PillButton.qml`) has the sizes and icons of the web page's
(`controlPillCSS` in `MarkdownHTML+Stylesheet.swift`), so it is round also where
the theme has sharp corners. It has the fill of the code block it is on, and a
border as far from that fill as the border of the block is from the page
(`Theme::codeBlock`, `Theme::codePillBorder`). While editing, the language opens a list
(`codelanguages.cpp`), and a name that is not in it can be typed.

## Tables

`TableTools.qml` shows Copy and Expand above the table under the pointer, out of the table,
as the Mac app does: a pointer that comes down to a table finds it there, and it
stays below the pinned header on a long table. Copy takes the Markdown.
`src/pagetables.cpp` asks the core for the table and moves the edges of the
columns: a drag gives a column another width, and stops at the width it had. A
double click fits the column to its header. The widths are not saved.

While editing, a handle (`TableHandle.qml`) shows on the top edge over the
column under the pointer, and on the left edge beside the row. It selects the
column or the row and opens its menu (`TableMenu.qml`): add, move, delete. The
right-click menu on a cell has the same two menus. The core says which edits a
cell has, and each one is one step of Undo. While a menu is open, the handles of
other cells still show, so a click on one goes straight to its menu.

## Diagrams

`DiagramTools.qml` shows the zoom, Copy, and Expand on the diagram under the pointer, and
`src/pagefigures.cpp` moves it as the Mac app does. Ctrl+wheel and a touchpad
pinch zoom at the pointer, from 25 to 800 %, and leave the text size alone. A
pinch that starts beside a diagram does nothing. While reading, a drag moves the
drawing, and a double click makes it twice as large, or 100 % again. The wheel
alone scrolls the page. Copy takes the source of the diagram.
The pills have the color of the page, as the frame of a diagram has.

## The viewer

Expand opens a table, a picture, or a diagram alone and large, in one window for
all three (`Viewer.qml`): the next one takes the place of the one before. It is
in the pill of each, a double click on a picture does the same while reading,
and the right-click menu has it for a table. A picture that is a link still
follows its link, and its pill has Expand. A picture smaller than 96 by 64
points has no pill.

- It is a window and not a layer over the page, as on the Mac: on Hyprland the
  document is often in a tile of half the screen, and a layer could not be
  larger than that. It is a dialog of the document window, so Hyprland floats it
  in the middle and the tiles stay where they are.
- It does not grow from its place in the page as on the Mac: on Wayland a
  program does not know where its windows are.
- It opens at the size it was closed with, the first time at 16:9 in 90 % of the
  screen. Escape leaves full screen first, and then closes it.
- It has no close button of its own: the desktop draws the window frame, and with
  `hyprbars` on Hyprland there would be two. Q and Ctrl+W also close it.
- A table is a second `MarkdownPage` with only the Markdown of that table, at
  the full width (`fillsWidth`). It starts at the text size of the document, and
  a zoom in it changes only that window. Its links resolve against the document
  it came from (`partOf`); one that opens in front also closes the viewer, which
  would cover it.
- A picture and a diagram are in `PictureCanvas`: smaller when they do not fit,
  and else at their own size. The wheel and a pinch zoom at the pointer, a drag
  moves, and a double click makes it twice as large or fits it again.
- `Drawing` records a diagram once with Cairo. Each zoom draws the part in view
  again on a thread, and the frame before it is stretched until then. So the
  viewer keeps its diagram, with the ink and the paper it had, when the document or the theme
  changes.

## Pictures

A page shows pictures of files, of the web, and those written in the document
itself (`data:`). `src/pagepictures.cpp` answers the core, `WebPictures` loads,
and `PictureReader` decodes on a thread of the page's pool.

- Only `https`: an `http` address is asked for as `https`, as on the Mac. No
  cookies and no referrer are sent, a redirect stays on `https`, and an SVG of
  the web that names other files does not show.
- At most 6 loads at a time, 64 MB and 5 minutes for a picture, 5 redirects,
  and 30 seconds of silence. A picture has at most 8192 pixels on a side.
- The first load waits until a thread has read the certificates of the system.
- For a picture out of the view, a load stops when the size is known (64 KB).
- The last pictures stay in memory while the document is open, and in the cache
  folder (256 MB) for as long as their server allows, so an edit or a change of
  the file loads nothing again.
- Until a picture is there, and when there is none, its place is a small box.
  A load that failed is tried again when the document is opened again.
- `SvgMotion` works out what the `animate`, `animateTransform` and `set`
  elements of an SVG give at a time, and Qt draws that: the animations of Qt's
  own SVG reader leave shapes out. An animation that starts at a click or after
  another one does not run.
  It aims for 60 frames a second: frames are drawn a few ahead on threads, and
  those of a loop are kept, packed, so only its first turn costs much.
- GIF, WebP and SVG pictures move while they are in the view, the window shows, and
  the desktop does not ask for less motion (Qt 6.12). A GIF or WebP larger
  than 4096 by 4096 pixels does not move.

## Folders

The name above the file tree is a button: its menu has the Favorites and the
Recent folders, adds the shown folder to Favorites, and opens another one. A
right click on a folder in the tree adds that one. A file inside a favorite
opens with the whole favorite in the tree (the outer one, when one is inside
another), and not only its own folder. With a favorite, the app starts without
a file name where the reader left: the favorite shown last, and the last file
read in it. A folder can also be given on the command line.

`FolderPlaces` keeps them in `markdown-preview/folders.conf` in the config folder
(`~/.config`, or `XDG_CONFIG_HOME`) and reads
the file at each use, because each window is a program of its own.

## The default app

When the app is installed and another one opens Markdown files, it asks once,
after the first file, whether to take over, and never does so by itself. The
menu has the same choice later. `DefaultApp` reads and changes it with
`xdg-mime`.

## Usage data

`UsageReport` (`src/usagereport.cpp`) counts the installations in use, as
`UsageAnalyticsReporter` does on the Mac, with the same event (`app became
active`) in the same PostHog project. At most once in a UTC day, a second after
a window with a file became active, it sends: a random identifier of the installation, the
version of the app, `platform` (`linux`), the distribution and its version
(`ID` and `VERSION_ID` of `os-release`, or `rolling`), the kernel (`7.3`), the
desktop (`XDG_CURRENT_DESKTOP`), the display server, the version of Qt, the
package (`snap`, `archive`, or `system`), the architecture, the
region of the locale, and the language. Nothing of a document, no file name, and
no host name. It turns off GeoIP and the person profile of PostHog.

- "Share anonymous usage data" in the menu turns it off, and `DO_NOT_TRACK=1`
  in the environment does too. The row shows only in a build that can send.
  An empty window has no menu, so it sends nothing.
- Another window can change the choice, so the menu reads it again when it
  opens, and the row sets what it does not show: a row that is out of date
  never turns the report on. An event that waits for the certificates is
  dropped when the choice is off by then.
- An event is sent only after its day is saved, or each window would send one.
  The day is read under the lock of the file, and an event that still waits when
  the day ends is dropped, or that window could send a second one for the new day.
- The names of the distribution and of the desktop are free text, so only 40
  plain characters of them are sent. In a snap, `/etc/os-release` is that of
  the base, and the one of the system is under `/var/lib/snapd/hostfs`.
- It sends by a plain POST with Qt, as the Mac does, and with no PostHog
  library. The certificates of the system are read on a thread first.
- The choice, the identifier, and the day of the last event are in
  `markdown-preview/usage.conf` in the config folder. Each window is a program
  of its own, so the one that writes the day there is the one that sends.
- A build has no token and sends nothing, unless `POSTHOG_PROJECT_TOKEN` is in
  the environment of the first `cmake`, or in the file `linux/posthog-token`,
  which git ignores. Never put the token in a tracked file.
  `linux-release.yml` gives it to the packages of a tag, from the secret
  `POSTHOG_PROJECT_TOKEN`. A package that somebody builds from the AUR recipe
  has none.
- The tests and a screenshot run (`OMARCHY_LOOK_SCREENSHOT`) send nothing.

## Updates

`Updater` (`src/updater.cpp`) updates the archive, as Zed does on Linux. The
snap and the Arch package belong to their package manager, so there it is off
(`PACKAGE_KIND`), and so it is for a folder that the user cannot write.

- Five seconds after the start and then each hour it looks if a day has passed
  since the last check. It reads the releases of this repository from GitHub and
  takes the highest `linux-vX.Y.Z` with an archive for the processor, pre-releases
  too. The website's `install.sh` reads the same list.
- It checks the size and the SHA-256 that GitHub gives for the file. There is no
  signature of our own: who can publish a release here can update the app.
- It unpacks the archive and runs the new app with `--version`. A version that
  does not start on this system is never installed, and the app does not load it
  again by itself. So `--version` must keep working, and print only the version.
- The new version waits in `.update/<version>` in the folder of the app, so
  `install.sh`, also with `--uninstall`, removes it with the app. The two folders
  then change places in one step (`renameat2`), after the event loop has ended.
  There is no way around it with two renames: a stop between them would leave no
  app. Where the file system cannot do it (NFS), the version is refused at the
  unpacking, which puts it in its place in the same way.
- That happens at "Relaunch Now", and at a quit when no other window runs
  from the folder: a window loads parts of Qt late, and must not get those of
  another version. A restart does not wait for other windows, so an older one can
  still get them; it also offers the restart.
- A restart opens the files of the tabs again, the one in front first. The places
  in them and the empty tabs are lost. Cancel in the question about changes also
  cancels the restart.
- `UpdateCapsule.qml` shows the steps at the bottom of the window. It has the look,
  the words, and the steps of the capsule of the Mac app
  (`macos/md-preview/Features/Updates/UpdatePill.swift`): change one, change the
  other. A check that the user asks for in the About box shows each step and waits
  for "Download". A check of the app itself downloads with no word, and only
  "Update installed." shows (`m_asked`). That step comes back at the next start if
  the user closes it.
- The icon of its close button shows only when it is inside the capsule (`drawn`).
  The software renderer of Qt does not clip a `Shape`, so the icon left marks
  beside the capsule while the width grew.
- The first start of a newer version says "Updated to X" with "What's New"
  (`version` in `update.conf` is the version that ran before). Nothing is loaded
  before that click. `ReleaseNotes` then writes the notes of every version since
  the one before in the cache folder, and a tab shows them, read-only, with the
  changelog layout of the core (`mdcore_set_release_notes`). It writes the same
  Markdown as the Mac app (`ReleaseNotesFormatter.swift`), without the pictures of
  the authors: those need one more request for each pull request. With no network,
  the page of the releases opens in the browser.
- The `.desktop` file and the icon that `install.sh` wrote are not updated.
- The choice and the day of the last check are in `markdown-preview/update.conf`
  in the config folder. The lock of the updater is `update.conf.busy`, because
  `QSettings` locks `update.conf.lock` itself and would wait for it forever.

## The About box

The menu opens it. It shows the version, which is the one in `CMakeLists.txt`,
the same links as the About pane of the Mac app, and in the archive a button to
check for updates. That button closes the box: the capsule shows the answer.

## Things that are easy to break

- The keys of the document window also work in a window that belongs to it, so
  the viewer takes each key before them (`Keys.onShortcutOverride`) and has no
  `Shortcut` of its own.
- `QNetworkReply::disconnect()` with no receiver also cuts the reply from its
  connection, and `abort` then leaves the connection open.
- An item that is hidden keeps the keys, so `Main.qml` gives them to the page
  when the tab changes.
- The outline gets the headings only while it shows: 15,000 of them take 90 ms
  at each change of the tab.
- A thread of the app that calls the core ends with `mdcore_thread_end`, or 4 MB
  stay for each closed tab that had a diagram.
- glibc keeps the memory of closed tabs for the app, so `Tabs` gives it back to
  the system half a second after the last one closed.
- The core answers no question while it draws, so the heading of the page and
  the code block under the pointer are looked up after a frame.
- The last headings of a page cannot come to its top, so a jump marks its
  heading itself until the page moves.
- The page has whole pixels of the screen, or text blurs at 125 and 150 %.
- Qt rounds the movement of a touchpad to whole points. On Wayland the angle
  is the same movement in twelfths of a point, so `ScrollMotion` takes the
  rest from it. Its speeds are those of Zed on Linux, and as there the page
  stops when the fingers lift.
- Programs save in steps, or put a new file in the place of the old one, and
  a theme or a font changes through a symlink. So the folders are watched
  too, a watch is set again after each change, and a file that is gone keeps
  its page.
- A running fontconfig does not see a change of its files: `Fonts` reads a
  new configuration.
- `PortalFilePicker` listens for the answer before it asks, and gives up a
  request that gets none, or the next dialog would wait for it.
- `Translator` is also asked on worker threads, so its catalog has a lock.
- A document opens only web and mail addresses and Markdown files, never a
  program.

The tests need two monospace families. `.github/workflows/linux-app.yml` builds
and tests the app in a clean Arch container, where a compiler warning is an
error. A pull request compiles the core the fast way
(`MDCORE_SEPARATE_MODULES`, `markdown-core/AGENTS.md`). A push to `main`
builds it as a release does, and keeps `libmdcore.a` in a cache by the hash of
the core's source. It touches the fetched library, because `build.sh` builds
again when a source file is newer than the library.

`ctest -j8` runs the tests in eight groups at the same time, because they mostly
wait. A test must not share a file, a port, or a bus name with another one. To
run one test: `build/markdown-preview_tests <name>` with
`QT_QPA_PLATFORM=offscreen`.

## Shortcuts

The keys that are a letter or a sign alone work while reading. While editing
they are text, and the keys with Ctrl do the same.

| Key | Action |
|---|---|
| Ctrl+O, or O | Open another file |
| Ctrl+T | New tab |
| Ctrl+W | Close the tab, or the window with the last one |
| Ctrl+Shift+T | Open the last closed tab again |
| Ctrl+Tab / Ctrl+Shift+Tab | Next tab / previous tab |
| Alt+1 … Alt+8, Alt+9 | Go to that tab, or to the last one |
| Ctrl+E | Edit, or stop editing |
| Ctrl+S | Save |
| Ctrl+Z / Ctrl+Shift+Z | Undo / redo |
| Ctrl+B, Ctrl+I, Ctrl+K | Bold, italic, link |
| Ctrl+Shift+V | Markdown source, while editing |
| Ctrl+click | Follow a link, while editing |
| ↑ ↓, K J | Scroll |
| Space, Page Down / Shift+Space, Page Up | Scroll one page |
| Home, End | Go to the top or the end |
| Ctrl+Shift+B, or T | Outline: shows it, takes the keys to it, or closes it |
| Ctrl+Shift+E, or F | Files, in the same way |
| Ctrl+Shift+O | Switch to another folder |
| Ctrl+D | Add the folder to Favorites or remove it, with the files shown |
| F9 | Show or hide the sidebar |
| ↑ ↓ ← →, Enter | Move and choose in the sidebar |
| Ctrl+Enter | Open the file of the sidebar in a new tab |
| /, Ctrl+F | Find in the page |
| Enter, N, Ctrl+G, F3 / with Shift | Next match / previous match |
| Alt+W | Find only at the start of words |
| Escape | End the search or editing, or close the sidebar |
| Ctrl + − 0, Ctrl+wheel | Change the text size, or with the wheel over a diagram its zoom |
| Ctrl+C, Ctrl+A | Copy, select all |
| Ctrl+X, Ctrl+V | Cut, paste, while editing |
| F10 | Menu |
| F1, or ? | Show or hide the shortcuts |
| Ctrl+Q, or Q | Quit |

In the viewer: Escape, Q, or Ctrl+W closes it, F or F11 is full screen, + − 0
zoom, Space fits a picture or a diagram again, and Ctrl+C copies. A table scrolls
with the keys of the page.

The icons in `src/LineIcon.qml` are from [Lucide](https://lucide.dev) 1.96.0, at 60 %
so that their lines are 1.2 px (`licenses/lucide.txt`). Those of the
pills are the web page's own.

`src/portalfilepicker.cpp` and `src/theme.cpp` are adapted from
[Omacut](https://github.com/omacom/omacut) (MIT, David Heinemeier Hansson).
