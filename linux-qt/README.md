# Markdown Preview for Omarchy (prototype)

A Qt Quick window around the Markdown core of this repository
(`markdown-core/`). It is a trial beside the GTK app in `linux/`: it opens a
file, scrolls it, edits it, follows a change of the file, and takes its colors
from the Omarchy theme.

Not here yet: tabs, settings, pictures from the web, animated pictures,
scroll bars on wide code, and dragging or zooming a diagram.

## Build

Needs Odin on the `PATH`, CMake, Qt 6 (base, declarative, svg, wayland), and
the libraries of the core: harfbuzz, freetype, fontconfig, fribidi, libthai,
libunibreak, cairo, and EGL.

```bash
bin/build && build/markdown-preview ../samples/full.md
bin/test
```

`-DCMAKE_CXX_FLAGS=-DFRAME_TIMES` prints for each frame how long the window
waited for it, if it was the newest, if it had the right size, if it came
with no copy, and where the page was.

## How a frame gets to the screen

`Frames` owns the core and a thread that draws. The core shares each frame as
a GPU buffer (DMABUF), `Frames::share` makes an EGL image of it, and
`MarkdownPage::updatePaintNode` shows that as a texture, so nothing is copied.
The core gets a buffer back one frame after it left the screen. Where the
scene graph has no EGL, as in the tests, frames come through memory.

## Fonts and text color

`Fonts` follows the desktop live, through the settings portal: the window has
the interface font (`font-name`), the page has the document font
(`document-font-name`), and code has the
monospace font of fontconfig, which is what `omarchy font set` writes. The
GTK app takes the monospace font of GNOME's settings instead.
`Theme::readable` makes soft text on a light page darker, as the GTK app does.

## Editing

Edit in the toolbar, or Ctrl+E, makes the page a text area: the core edits the Markdown,
and `src/pageediting.cpp` gives it the keys, the pointer, and the input method.
The row under the toolbar has the formats and the switch to the source.

Nothing is written before Ctrl+S. Edits that are not saved stay in the page
after Edit Mode ends, and the window asks before it closes or opens another
file. A save replaces the file in one step (`QSaveFile`) and keeps its line
breaks and permissions. It asks first when another program changed the file.
A file that is not UTF-8 can only be read.

## Shortcuts

The keys that are a letter or a sign alone work while reading. While editing
they are text, and the keys with Ctrl do the same.

| Key | Action |
|---|---|
| Ctrl+O, or O | Open another file |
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
| F9 | Show or hide the sidebar |
| ↑ ↓ ← →, Enter | Move and choose in the sidebar |
| /, Ctrl+F | Find in the page |
| Enter, N, Ctrl+G, F3 / with Shift | Next match / previous match |
| Escape | End the search or editing, or close the sidebar |
| Ctrl + − 0, Ctrl+wheel | Change the text size |
| Ctrl+C, Ctrl+A | Copy, select all |
| Ctrl+X, Ctrl+V | Cut, paste, while editing |
| F10 | Menu |
| F1, or ? | Show or hide the shortcuts |
| Ctrl+Q, or Q | Quit |

While editing, letters are text: only the keys with Ctrl and the F keys work.

The icons in `src/LineIcon.qml` are from [Lucide](https://lucide.dev) 1.96.0, at 60 %
so that their lines are 1.2 px (`licenses/lucide.txt`).

`src/portalfilepicker.cpp` and `src/theme.cpp` are adapted from
[Omacut](https://github.com/omacom/omacut) (MIT, David Heinemeier Hansson).
