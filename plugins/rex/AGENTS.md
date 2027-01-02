# Markdown block for Rex: agent guide

The plugin is a host of `markdown-core`. Build it with `plugins/rex/build.sh`
and test it with
`python3 plugins/rex/test.py plugins/rex/build/markdown-rex`, which plays the
part of Rex. To try a build in Rex, give it to the plugin in `init.lua`
(`command`) and run `rex config reload`. After each new build at the same path,
run `rex api call server.plugin_restart '{"name":"markdown"}'`: Rex counts a
killed plugin as a crash. The plugin is in English only.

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
- `init.lua` works at the top of the plugin's folder, where the install puts it, and
  in `lua/markdown-preview/`, where the community installer `rexpkg` puts it.
- `install.sh` is served at `markdownpreview.app/rex.sh`, a redirect to
  the file on `main`, so a change is live with the merge. It takes the newest
  release with a tag `rex-v…`.

## Release

The plugin has its own releases, apart from the Mac app (the maintainer's
decision). The version is the first heading of `CHANGELOG.md`; the program and the
package take it from there.

1. Merge a new heading in `CHANGELOG.md`.
2. `gh workflow run rex-release.yml` builds, signs, notarizes, and tests the
   package and publishes nothing. With `-f publish=true` it also makes the tag
   `rex-vX.Y.Z` and the GitHub release. Both wait for the approval of the
   maintainer in the environment `macos-release`, which holds the keys and opens
   only for `main` and for tags `v*`. So the workflow makes the tag, and a
   pushed `rex-v…` starts nothing.

The release is never the latest one: the download of the Mac app is at
`releases/latest`. `rexpkg` reads only that one, so it cannot install the plugin.
