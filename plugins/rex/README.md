# Markdown block for Rex

A plugin that shows a Markdown file in a Rex pane, drawn by
`markdown-core` with no web view. macOS only.

## Use it

Needs Rex Server 1.1 (a preview version now), Xcode, and Odin
(`brew install odin`).

```sh
plugins/rex/build.sh
```

Add the plugin to `~/.config/rex/init.lua`, then run `rex config reload`:

```lua
if rex.plugin then
  rex.plugin{
    name = "markdown",
    command = { "/path/to/plugins/rex/build/markdown-rex", "--rex-plugin" },
  }
end
```

Open a file in a pane, with its absolute path:

```sh
rex block new sh.pluk.markdown.page '{"path":"/path/to/README.md"}'
```

The same program shows a file in a terminal that has the Kitty graphics
protocol and reports its size in pixels: `markdown-rex README.md`. Only Rex
was tried.

Keys: `j`, `k`, and the arrows scroll; Space and `b` go a page down and up;
`g` and `G` go to the start and the end; `+`, `-`, and `0` set the text size;
Backspace goes
back after a link; `q` quits in a terminal.

A click on a link opens a web address in the browser of the computer that
shows the pane, another Markdown file in the same pane, and a `#part` at its
heading. Other links only show their address: a document cannot start a
program.

## How it works

- `plugin.m`: `--rex-plugin` speaks Rex's block protocol on the two pipes of
  `REX_PLUGIN_PIPES`, one JSON object on each line, and starts one
  `--rex-page` process for each block. Rex does not document the protocol:
  it was read from a recording of 1.1.0-preview.5 (API revision 77), so an
  update of Rex can break the plugin.
- `page.m`: a page is laid out as paper (`mdcore_create(NULL)`, `mdcore_paper_*`).
  Its colors are copies of the app's (`NativeRendererStyle.swift`,
  `MarkdownHTML+Highlight.swift`), mixed with the background of the terminal.
- The places of the links come from the paper drawing: `mdcore_link_at` is
  wrong in a wide table that paper makes smaller.
- `strips.m`: the page is drawn in strips of 512 pixels on a second thread.
  Each strip goes to the terminal one time, as a Kitty image in shared
  memory; a scroll only moves the strips.
- Rex misses a few frames when it shows a strip for the first time. So strips
  are sent ahead while the page rests, each with one hidden pixel on the
  screen.
- A file over 1 MB shows its first 256 KB, and the rest when a second thread
  has laid it out: 16 to 23 seconds for 50 MB, because paper lays out all of
  the document. A core call that draws only a range of the page would end
  that.
- SVG files are drawn by the core (`mdcore_svg_*`): the system took gigabytes
  of memory for the logo of this repository.

`--png FILE` draws to a picture, and `--bench FILE` writes the times of a
scroll of 600 frames. `python3 plugins/rex/test.py
plugins/rex/build/markdown-rex` plays the part of Rex and
tests the protocol, a scroll, a new size, and a change of the file.

## What does not work yet

- Text selection, copy, and Find.
- The place on the page after a restart of Rex.
- Remote hosts were not tried (the pictures use shared memory).
- The bottom line of a code block or a diagram that ends the document is cut
  (the paper drawing of the core).
