# Changelog of Markdown Preview for Linux

The Linux app has its own version numbers and releases (tags `linux-vX.Y.Z`).
The macOS app has its own in [`macos/CHANGELOG.md`](../macos/CHANGELOG.md).

## [0.1.2] – 2027-01-01 – Updates inside the app

Markdown Preview 0.1.2 for Linux brings updates inside the app, a What’s New page, and clearer spacing around headings.

### Added

- **Updates Inside the App.** The app now looks for a new version once a day, downloads it, and installs it when you quit or choose Relaunch Now. This works for the version from the install command, so run that command one more time to get it ([#1052](https://github.com/pluk-inc/markdown-preview/pull/1052), [#1053](https://github.com/pluk-inc/markdown-preview/pull/1053)).
- **What’s New After an Update.** After an update, a click on What’s New opens the notes of every version since your last one, so you see what changed without leaving the app ([#1054](https://github.com/pluk-inc/markdown-preview/pull/1054)).

### Changed

- **Headings Closer to Their Text.** Headings now have more space above them than below, so you can see at a glance which text each one belongs to ([#1046](https://github.com/pluk-inc/markdown-preview/pull/1046)).

### Fixed

- **No Gap Below Closed Sections.** A closed `<details>` section now takes up only its title line, so the text after it follows without a large empty space ([#1045](https://github.com/pluk-inc/markdown-preview/pull/1045)).

## [0.1.1] – 2026-12-30 – One download for every distribution

Markdown Preview 0.1.1 for Linux brings one download for every recent distribution, and fixes for bold Chinese text and links inside a document.

### Added

- **One Download for Every Distribution.** A single archive now brings everything the app needs, so it installs on Ubuntu 24.04, Debian 13, Fedora, Arch, and anything as recent, without a password ([#1005](https://github.com/pluk-inc/markdown-preview/pull/1005)).

### Fixed

- **Bold Chinese and Japanese Text.** Bold text that ends in a full-width bracket or colon now shows as bold instead of showing its asterisks ([#936](https://github.com/pluk-inc/markdown-preview/pull/936)).
- **Links to Anchors.** A link to an HTML anchor, such as `<a id="item-1">`, now goes to its place in the document ([#1004](https://github.com/pluk-inc/markdown-preview/pull/1004)).

### Contributors

- [@Hertaspace](https://github.com/Hertaspace) — bold text that ends in Chinese punctuation ([#936](https://github.com/pluk-inc/markdown-preview/pull/936)).
- [@xijianchi](https://github.com/xijianchi) — reported the bold text ([#559](https://github.com/pluk-inc/markdown-preview/issues/559)).
- [@dclairac](https://github.com/dclairac) — reported the links to anchors ([#1003](https://github.com/pluk-inc/markdown-preview/issues/1003)).

## [0.1.0] – 2026-12-30 – First beta for Linux

The first Markdown Preview for Linux: a fast, native reader and editor for Markdown files, for Arch and other distributions with snap. It is a beta: please [report what does not work](https://github.com/pluk-inc/markdown-preview/issues).

### Added

- **A Native Page.** Open a Markdown file and read it at the full rate of your display, with tables, callouts, footnotes, math, and colored code. The page reloads when another program changes the file ([#937](https://github.com/pluk-inc/markdown-preview/pull/937)).
- **Edit Mode.** Edit in the page or in its Markdown source, with undo, a formatting bar, and a warning when the file changed on the disk ([#937](https://github.com/pluk-inc/markdown-preview/pull/937)).
- **Code Blocks.** Copy a block, wrap its lines, scroll it sideways, and pick its language from a pill at its corner ([#941](https://github.com/pluk-inc/markdown-preview/pull/941)).
- **Tables.** Drag the edge of a column to resize it, double-click it to fit the header, and copy a whole table as Markdown from the pill above it. While editing, add, move, and delete rows and columns from the handles on its edges or the right-click menu ([#960](https://github.com/pluk-inc/markdown-preview/pull/960), [#961](https://github.com/pluk-inc/markdown-preview/pull/961)).
- **Diagrams You Can Read.** Mermaid diagrams zoom with Ctrl and the wheel or a pinch, and move with a drag ([#943](https://github.com/pluk-inc/markdown-preview/pull/943)).
- **Expand.** Open a table, a picture, or a diagram alone in a large window, zoom it, move it, and make it full screen ([#962](https://github.com/pluk-inc/markdown-preview/pull/962)).
- **Pictures.** Pictures from the web and beside the file, with GIF, WebP, and SVG that move ([#944](https://github.com/pluk-inc/markdown-preview/pull/944)).
- **Tabs.** Open several documents in one window, move their tabs, and reopen one that you closed. A file from the file manager opens as a tab in the window that you used last ([#945](https://github.com/pluk-inc/markdown-preview/pull/945), [#958](https://github.com/pluk-inc/markdown-preview/pull/958)).
- **Outline, Files, and Favorite Folders.** The sidebar shows the headings of the document or the files of its folder, and switches between the folders you keep ([#937](https://github.com/pluk-inc/markdown-preview/pull/937), [#946](https://github.com/pluk-inc/markdown-preview/pull/946)).
- **Open Markdown Files by Default.** The app asks once whether to open Markdown files, and the menu has the choice later ([#949](https://github.com/pluk-inc/markdown-preview/pull/949)).
- **Anonymous Usage Data.** Released packages send at most one anonymous event a day, with the version of the app, your distribution, and your language, so that we know how many people use the app and on what. It has nothing of your documents, and "Share anonymous usage data" in the menu or `DO_NOT_TRACK=1` turns it off ([#969](https://github.com/pluk-inc/markdown-preview/pull/969)).
- **About Markdown Preview.** The menu shows the version of the app and the links of the project ([#954](https://github.com/pluk-inc/markdown-preview/pull/954)).
