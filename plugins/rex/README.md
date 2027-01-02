# Markdown block for Rex

A plugin that shows a Markdown file in a Rex pane, drawn by
`markdown-core` with no web view. macOS only.

## Use it

Needs only Rex Server 1.1 (a preview version now). Each release of the Mac app after
0.0.81 has the plugin for Apple and Intel Macs, signed and notarized:
`markdown-rex-<tag>-macos.tar.gz`. Unpack it:

```sh
mkdir -p ~/.config/rex/plugins/markdown-preview
tar -xzf markdown-rex-*-macos.tar.gz -C ~/.config/rex/plugins/markdown-preview --strip-components 1
```

Add it to `~/.config/rex/init.lua`, then run `rex config reload`:

```lua
package.path = os.getenv("HOME") .. "/.config/rex/plugins/markdown-preview/lua/?/init.lua;" .. package.path
require("markdown-preview").setup{}
```

The command palette then has "Open Markdown File", which takes a path, also one
from the folder of the pane. `setup{ key = "ctrl+b>m" }` puts it on a key.

Or open a file in a pane from a shell, with its absolute path:

```sh
rex block new sh.pluk.markdown.page '{"path":"/path/to/README.md"}'
```

After a restart of Rex the pane shows the same file at the same place, with the
same text size.

The same program shows a file in a terminal that has the Kitty graphics
protocol and reports its size in pixels: `markdown-rex README.md`. Only Rex
was tried.

Keys: `j`, `k`, and the arrows scroll; Space and `b` go a page down and up;
`g` and `G` go to the start and the end; `+`, `-`, and `0` set the text size;
Backspace goes
back after a link; `y` copies the selection again and Escape ends it; `q`
closes the pane, or quits in a terminal.

`/` or Control-F looks for a text while you write it; Return and the arrows go
to the next match and the one before, and Escape ends it.

A click on a picture with no link opens it in Quick Look; the arrows go to the
other pictures near it.

Animated GIF, PNG, WebP, and SVG pictures play, at up to 30 pictures a second.
They stop two minutes after the last key or pointer move in the pane, and do
not play with Reduce Motion.

A click on a diagram, or on the button that it shows under the pointer, opens it
in Quick Look too, where it can be made larger and moved. It is a PDF, so it
stays sharp.

A table that is wider than the page and a long line of code go sideways with a
sideways scroll over them, as in the app.

A button at the top right of a code block copies its code while the pointer is
on the block.

A drag selects text, a double click a word, and a triple click a paragraph.
The text goes to the clipboard of the computer that shows the pane when the
button goes up (`OSC 52`), as the app copies it in Read mode.

`o` shows the headings of the file. The arrow keys go through them and the page
follows, `Return` or a click stays at a heading, and `Escape` goes back to the
place before.

A click on the title of an alert that folds opens or closes it. A click on the
number of a footnote goes to its text, a click on the number there goes back,
and the pointer over the number shows the text in the last line.

A click on the box of a task checks or opens it in the file, as in Read mode of
the Mac app. It writes only the one character between the brackets, and nothing
when the file changed since the page read it.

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
  Its colors are those of the terminal: text, background, and the entries 1 to
  6 of the palette for links, code, and alerts. They follow a change of the
  theme (mode 2031). A terminal that does not give all six gets the colors of
  the app (copies of `MarkdownHTML+Highlight.swift`).
- `strips.m`: the page is drawn in strips of 512 pixels on a second thread.
  Each strip goes to the terminal one time, as a Kitty image in shared
  memory; a scroll only moves the strips.
- `sideways.m`: a wide table or code block that the reader moves gets pictures of
  its own, at its full width, over the strips (`mdcore_style.paper_scrolls`,
  `mdcore_paper_draw_wide`). A move shows another part of them and draws
  nothing. The core hears of the move when it ends, for links and the selection.
- `moving.m`: each picture of an animation is an image of its own over the strip.
  The one before stays below it for one step more, because Rex can miss a frame
  when it shows an image for the first time.
- `preview.m`: a click on a picture or a diagram starts the program again with `--preview`,
  which shows the system's Quick Look panel and ends with it. Pictures of the
  web go to a temporary file for it.
- `find.m`: the core finds the matches and gives their places
  (`mdcore_find_rects`). They are marked as the selection is, and the match that
  the reader is at is a small picture of its own, with its mark below the text.
- `outline.m`: the list of headings is one picture over the page, drawn again when
  another heading is selected.
- `select.m`: the selection is a transparent image over the page, so a drag
  draws no strip again.
- Rex misses a few frames when it shows a strip for the first time. So strips
  are sent ahead while the page rests, each with one hidden pixel on the
  screen.
- A file over 256 KB shows its first 64 KB at once. A second thread lays out the
  rest in parts, each eight times as long as the one before, so the page grows
  while the reader goes down. All of 50 MB takes 16 to 23 seconds, because paper
  lays out all of the document. `G` and Find go on to the end as the parts come.
- SVG files are drawn by the core (`mdcore_svg_*`): the system took gigabytes
  of memory for the logo of this repository.
  The files that the core refuses (`use`, a style sheet, some animations) are drawn
  by the system, without their animation, as in the Mac app.

`--png FILE` draws to a picture, and `--bench FILE` writes the times of a
scroll of 600 frames. `python3 plugins/rex/test.py
plugins/rex/build/markdown-rex` plays the part of Rex and
tests the protocol, a scroll, a new size, and a change of the file.

## What does not work yet

- A table in a quote, a list, or an alert, or with a picture in it, is still made
  smaller to fit, and a selection in such a table can be at another place.
- Quick Look opens on the computer that Rex runs on, not on a remote one that
  shows the pane.
- Remote hosts were not tried (the pictures use shared memory).

## Build it from source

Only to change the plugin: a downloaded one needs none of this. With Xcode and
Odin (`brew install odin`), run `plugins/rex/build.sh`. Then put the `lua` folder
of `plugins/rex` in `package.path`, and give `setup` the program:

```lua
require("markdown-preview").setup{ command = "/path/to/plugins/rex/build/markdown-rex" }
```
