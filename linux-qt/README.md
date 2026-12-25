# Markdown Preview for Omarchy (prototype)

A Qt Quick window around the Markdown core of this repository
(`markdown-core/`). It is a trial beside the GTK app in `linux/`: it opens a
file, scrolls it, follows a change of the file, and takes its colors from the
Omarchy theme.

Not here yet: tabs, the sidebar with the outline and the files, find,
settings, pictures from the web, animated pictures, scroll bars on wide code,
and dragging or zooming a diagram.

## Build

Needs Odin on the `PATH`, CMake, Qt 6 (base, declarative, svg, wayland), and
the libraries of the core: harfbuzz, freetype, fontconfig, fribidi, libthai,
libunibreak, cairo, and EGL.

```bash
bin/build && build/markdown-preview ../samples/full.md
bin/test
```

`-DCMAKE_CXX_FLAGS=-DFRAME_TIMES` prints for each frame how long the window
waited for it, if it was the newest, if it had the right size, and if it came
with no copy.

## How a frame gets to the screen

`Frames` owns the core and a thread that draws. The core shares each frame as
a GPU buffer (DMABUF), `Frames::share` makes an EGL image of it, and
`MarkdownPage::updatePaintNode` shows that as a texture, so nothing is copied.
The core gets a buffer back one frame after it left the screen. Where the
scene graph has no EGL, as in the tests, frames come through memory.

## Shortcuts

| Key | Action |
|---|---|
| O | Open another file |
| ↑ ↓, K J | Scroll |
| Space, Page Down / Shift+Space, Page Up | Scroll one page |
| Home, End | Go to the top or the end |
| Ctrl + − 0, Ctrl+wheel | Change the text size |
| Ctrl+C, Ctrl+A | Copy, select all |
| ? | Show or hide the shortcuts |
| Q | Quit |

`src/portalfilepicker.cpp` and `src/theme.cpp` are adapted from
[Omacut](https://github.com/omacom/omacut) (MIT, David Heinemeier Hansson).
