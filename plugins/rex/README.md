# Markdown Preview for Rex

A [Rex](https://www.superlogical.com/rex) plugin that shows a Markdown file in a
pane, as the [Markdown Preview](https://github.com/pluk-inc/markdown-preview) app draws it: tables, code with
colors, math, Mermaid diagrams, alerts, footnotes, and pictures. It takes the
colors of your terminal and follows the file when it changes.

## Install

You need a Mac with macOS 15 or later and Rex Server 1.1, which is a preview
version now.

```sh
curl -fL https://markdownpreview.app/rex.sh | sh
```

This downloads the plugin into `~/.config/rex/plugins/markdown-preview`, adds one
line to `~/.config/rex/init.lua`, and loads it. Your `init.lua` as it was stays
beside it, in `init.lua.before-markdown-preview`. If Rex cannot check your
`init.lua`, the script does not change it and prints the line for you to add. The plugin comes with each
release of Markdown Preview after 0.0.81.

- **Update:** run the same command again.
- **Remove:** put `-s -- --uninstall` after `sh`. If you gave `setup` your own
  options, take that part out of `init.lua` first.

<details>
<summary>Install it by hand</summary>

1. Download `markdown-rex-…-macos.tar.gz` from the
   [latest release](https://github.com/pluk-inc/markdown-preview/releases/latest)
   and unpack it, with the version you downloaded in the name:

   ```sh
   mkdir -p ~/.config/rex/plugins/markdown-preview
   tar -xzf ~/Downloads/markdown-rex-v0.0.82-macos.tar.gz -C ~/.config/rex/plugins/markdown-preview --strip-components 1
   ```

2. Add this line to `~/.config/rex/init.lua`:

   ```lua
   require("plugins.markdown-preview").setup{}
   ```

3. Run `rex config reload`.

</details>

## Open a file

Choose **Open Markdown File** in the command palette and write a path. In a
terminal pane the path can start at the folder of that pane; elsewhere, write the
full path or start it with `~/`.

From a shell, with a full path:

```sh
rex block new sh.pluk.markdown.page '{"path":"/path/to/README.md"}'
```

After a restart of Rex, the pane shows the same file at the same place.

## Keys

| Key | What it does |
| --- | --- |
| `j` `k`, arrows | Scroll |
| Space, `b` | One page down, one page up |
| `g`, `G` | Start, end |
| `o` | Outline: the arrows move, Return stays there, Escape goes back |
| `/`, Control-F | Find: Return goes to the next match, Escape ends it |
| `+`, `-`, `0` | Text size |
| `y` | Copy the selection again |
| Backspace | Back, after a link |
| `q` | Close the pane |

## With the pointer

- **Text:** a drag selects it, and the text is copied when you release the button.
- **Diagram or picture:** a click opens it large in Quick Look. A picture that is
  a link opens the link.
- **Link:** a web address opens in your browser, and another Markdown file in the
  same pane. A document cannot start a program.
- **Code block:** the button at its top right copies the code.
- **Wide table or code:** scroll sideways over it.
- **Alert that folds, footnote number:** a click opens it or goes there.
- **Task box:** a click **changes your file**. It writes only the one character
  between the brackets.

## Configure

All settings are optional.

```lua
require("plugins.markdown-preview").setup{
  key     = "ctrl+b>m",              -- a key for Open Markdown File; none without it
  command = "/path/to/markdown-rex", -- another build of the program
}
```

## What does not work yet

- Blocks are new in Rex, so an update of Rex can break the plugin.
- Hosts other than your own Mac were not tried. Quick Look opens on the computer
  that Rex runs on.
- A table in a quote, a list, or an alert is made smaller to fit.
- Some animated SVG files do not move.
- All of a very large file takes time: 16 to 23 seconds for 50 MB. Its first page
  shows at once.

## Build it from source

Only to change the plugin. With Xcode and Odin (`brew install odin`), run
`plugins/rex/build.sh`, and give the program to `setup` as `command`. How it
works is in [`AGENTS.md`](https://github.com/pluk-inc/markdown-preview/blob/main/plugins/rex/AGENTS.md).
