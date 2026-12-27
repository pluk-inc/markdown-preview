# Markdown Preview for Omarchy (prototype)

A Qt Quick window around the Markdown core of this repository
(`markdown-core/`). It is a trial beside the GTK app in `linux/`: it opens a
file, scrolls it, follows a change of the file, and takes its colors from the
Omarchy theme.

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

## Shortcuts

| Key | Action |
|---|---|
| O | Open another file |
| ↑ ↓, K J | Scroll |
| Space, Page Down / Shift+Space, Page Up | Scroll one page |
| Home, End | Go to the top or the end |
| T | Outline: shows it, takes the keys to it, or closes it |
| F | Files, in the same way |
| F9 | Show or hide the sidebar |
| ↑ ↓ ← →, Enter | Move and choose in the sidebar |
| /, Ctrl+F | Find in the page |
| Enter, N, Ctrl+G, F3 / with Shift | Next match / previous match |
| Escape | End the search, or close the sidebar |
| Ctrl + − 0, Ctrl+wheel | Change the text size |
| Ctrl+C, Ctrl+A | Copy, select all |
| F10 | Menu |
| ? | Show or hide the shortcuts |
| Q | Quit |

`src/portalfilepicker.cpp` and `src/theme.cpp` are adapted from
[Omacut](https://github.com/omacom/omacut) (MIT, David Heinemeier Hansson).
