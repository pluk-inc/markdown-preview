<h1 align="center">Markdown Preview</h1>

<p align="center">
  <img src="docs/markdown-logo.svg" width="128" alt="Markdown Preview logo" />
</p>

<p align="center">
  A fast, native macOS app for reading Markdown files.<br />
  Also on Linux, <a href="#linux-beta">in beta</a>.
</p>

<p align="center"><img alt="Platform" src="https://img.shields.io/badge/platform-macOS%2015%2B-blue" />&nbsp;<img alt="Swift" src="https://img.shields.io/badge/swift-6.0-orange" />&nbsp;<img alt="License" src="https://img.shields.io/badge/license-MIT-green" />&nbsp;<img alt="Latest release" src="https://img.shields.io/github/v/release/pluk-inc/markdown-preview" />&nbsp;<img alt="Homebrew cask" src="https://img.shields.io/homebrew/cask/v/markdown-preview" /></p>

<p align="center">
  <a href="https://discord.com/invite/NUtNMK7re2">
    <img src="https://img.shields.io/badge/Join%20our%20Discord-5865F2?logo=discord&amp;logoColor=white" alt="Join our Discord community" />
  </a>
</p>

<p align="center">
  <a href="https://buymeacoffee.com/pluk">
    <img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" height="42" alt="Buy Me a Coffee" />
  </a>
</p>

---

> Drop a `.md` on the icon (or set Markdown Preview as your default handler) and get a clean, scrollable preview with a real document outline — no Electron, no browser tab.

## Installation

Markdown Preview is available in the official [Homebrew cask repository](https://formulae.brew.sh/cask/markdown-preview):

```sh
brew install --cask markdown-preview
```

Or grab the latest signed and notarized DMG from the [Releases](https://github.com/pluk-inc/markdown-preview/releases/latest) page.

### Linux (beta)

The Linux app is a **beta**, so expect rough edges and [report what does not work](https://github.com/pluk-inc/markdown-preview/issues). It has its own versions and [changelog](linux/CHANGELOG.md). The screenshots and features below are those of the macOS app.

```sh
curl -f https://markdownpreview.app/install.sh | sh
```

This installs the newest version in `~/.local`, with no password. The app then updates itself: it looks for a new version once a day, and installs it when you quit or choose **Relaunch Now**. Turn this off with "Update automatically" in the menu. Version 0.1.1 and older cannot do this, so run the command once more to update them. It needs a system as recent as Ubuntu 24.04, Debian 13, or Fedora 39, on x86_64 or ARM64. To remove the app, put `-s -- --uninstall` after `sh`. If you already have the app from `pacman` or as a snap, the script changes nothing until you remove that one with `sudo pacman -R markdown-preview` or `sudo snap remove markdown-preview`. The settings of a snap do not move over: if you turned off "Share anonymous usage data" there, turn it off again in the menu.

There are also packages for `pacman` and snap, and the snap works on older systems too. Download one from the [Linux releases](https://github.com/pluk-inc/markdown-preview/releases?q=Linux&expanded=true), then install it from the folder it is in:

| System | Package | Install |
| --- | --- | --- |
| Arch (x86_64) | `.pkg.tar.zst` | `sudo pacman -U ./markdown-preview-*.pkg.tar.zst` |
| With snap (x86_64, ARM64) | `.snap` for your processor | `sudo snap install --dangerous ./markdown-preview_*.snap` |

`--dangerous` is what snap asks for with a file that is not from its store. The `pacman` and snap packages do not update themselves yet.

## Screenshots

<p align="center">
  <img src="docs/screenshot-main.png" width="820" alt="Main window with document outline sidebar" />
</p>

<p align="center">
  <em>Edit Markdown directly with a native formatting toolbar:</em>
</p>

<p align="center">
  <img src="docs/screenshot-edit-mode.png" width="820" alt="Edit Mode with document outline and Markdown formatting toolbar" />
</p>

<p align="center">
  <em>Quick Look preview — spacebar a <code>.md</code> in Finder:</em>
</p>

<p align="center">
  <img src="docs/screenshot-quicklook.png" width="640" alt="Quick Look preview from Finder" />
</p>

<p align="center">
  <em>Customize the toolbar — drag in Print, Copy, Zoom and the rest from <em>View → Customize Toolbar…</em></em>
</p>

<p align="center">
  <img src="docs/screenshot-toolbar-customize.png" width="820" alt="Native macOS toolbar customization sheet showing draggable items" />
</p>

## Features

**App language:** Choose **Settings → General → Language** to use a bundled translation independently of your system language. The app offers to restart right away so the choice applies to settings, menus, and document controls; choose **Later** to keep working, and it applies the next time you open the app. **System Default** removes the app override and follows macOS again. This preference persists across launches and affects only the app; Quick Look previews continue to use their system-selected language. Available languages are discovered from the app’s bundled translations.

Settings uses toolbar tabs. **General** holds the language, how files open, Always on Top, automatic saving, and the app the Open button uses. **Reading** contains text size, content width, text alignment, Markdown line breaks, and outline highlighting. **Appearance** contains the light/dark choice, themes, and their font, spacing, and color customization, with a live sample; resetting a theme leaves global Reading preferences unchanged. **Advanced** holds the command line tools installer and the app link approvals.

**Text alignment:** Choose **Settings → Reading → Text alignment** for Automatic, Left, Center, Right, or Justified prose. Automatic preserves the document’s existing alignment, including right-to-left text. This global preference persists across launches and theme changes, updates open reading views immediately, and applies to Quick Look when reopened. Code, tables, and explicit HTML alignment remain unchanged. Justification leaves the final paragraph line naturally aligned; enable Strict line breaks to join ordinary source wraps into flowing paragraphs.

Single source newlines remain visible by default. Enable **Settings → Reading → Markdown → Strict line breaks** to let ordinary source lines flow into paragraphs in reading view and Quick Look. Two trailing spaces or a backslash still create an explicit line break; blank lines still separate paragraphs. Reopen an existing Quick Look preview after changing this setting.

- **Native rendering** — `WKWebView` pipeline backed by [swift-markdown](https://github.com/swiftlang/swift-markdown), with heading anchors and link handling. Bare `http://` and `https://` URLs are clickable in the app and Quick Look previews.
- **Read Mode** — select and copy text, follow links, and browse tables. Copying whole blocks writes their Markdown source; **Edit → Copy as Plain Text** (⌥⇧⌘C, also in the context menu) copies the text as it reads, with list bullets and numbers but no Markdown, for plain text fields. Click task checkboxes to save each change directly to the file. Quick Look previews remain read-only. Table words and inline code retain their natural widths, and in Markdown table cells Chinese and Japanese text wraps at spaces and punctuation instead of between characters; wide tables scroll horizontally. Drag the edge between two header cells to resize a column, and double-click an edge to fit that column to its header text; the widths reset when the document renders again. In Read or Edit mode, use **Expand Table** above a table to open a read-only snapshot in its own window, which you can resize, minimize, or make fullscreen. The table window opens at the document's text size, and **View → Zoom In** and **Zoom Out** change it there without changing the document. For tables with a single-row header, the header stays at the top of the table window while you scroll. With the native renderer, the header of each table also stays at the top of the page, in Read and Edit mode and in Quick Look, while its rows scroll; a pill with **Copy** (the table as Markdown; a table written in HTML as its HTML) and **Expand Table** shows above the top right corner of the table while the pointer is on the table, with the look of the buttons of a code block, and stays below the header while a long table scrolls, the right-click menu has Expand Table too, and the table window draws the table natively at the full window width, in a window with the look of a Quick Look preview and Share and Copy (Markdown) buttons; the window grows from the table when it opens and goes back to it when it closes. Press Escape or close the table window to return to the document.
- **App links** — Read Mode and Quick Look support custom URL schemes. Before opening an unapproved custom link with a registered app, a compact dialog names the app and offers Cancel, Allow, and Always Allow, with Cancel as the default. For an unapproved custom link with no registered app, an alert reports that no application can open the link. Use Copy Link in the context menu to inspect the destination. “Always Allow” saves approval for that URL scheme across documents, app restarts, and Quick Look. Reset approvals in Settings → Advanced → App links. HTTP, HTTPS, mailto, and the app’s own `md-preview:` links open without this prompt, even after resetting approvals. In the app, local `file://` links open Markdown files in Markdown Preview; other local file links ask before opening in their default app, with “Always Allow” saved per app and file extension and cleared by the same reset. Application bundles, Finder aliases, remote `file://` hosts, and executable URLs remain blocked, and embedded resources cannot load `file://` paths or launch custom app links.
- **Edit Mode** — edit Markdown in place with a formatting toolbar for headings, emphasis, lists, quotes, code, and links. Table cells show inline formatting until focused, then reveal their Markdown syntax for editing. Task markers become checkboxes once you finish typing the closing bracket; Enter continues a task list, and Enter on an empty task exits it. Toggle it from the toolbar or with <kbd>⌘E</kbd>, then save with <kbd>⌘S</kbd>. To edit the file as plain text, choose **View → Show Markdown Source** (<kbd>⇧⌘E</kbd>) the source button at the end of the formatting toolbar, or **Show Source** in the editor's context menu (**Show Markdown** there switches back): every Markdown marker stays visible, in a fixed-width font with line numbers, light syntax colors, and a highlight on the current line, and wrapped list items and quotations continue under their text. The switch keeps the selection, unsaved changes, and undo history, applies to every open window, and is remembered the next time you open Edit Mode. Files keep their own line endings (LF, CRLF, or CR) when saved. The editor's context menu is short: **Format** has the formatting commands, the inline styles, the code blocks, and Insert Table are one click away, and a nearby iPhone or iPad can add a photo, a scan, or a sketch, which is saved beside the file as a pasted image is (a scan of several pages keeps its first page only). In the Markdown source, the menu has **Find…** and **Navigate** (Reveal in Project Navigator, Show in Finder) instead.
- **Mermaid diagrams** — fenced `mermaid` code blocks render as diagrams in both the app and Quick Look previews, using a bundled renderer so previews work offline without a CDN request.
- **Math equations** — LaTeX inline (`$x_1 + x_2$`), display (`$$\int_0^1 x^2\,dx$$`), and fenced `math` blocks render with bundled KaTeX in reading and edit modes. In edit mode, click a formula to edit its highlighted LaTeX source; move the caret away to render it again. Inline math source uses inline-code styling; spaces immediately inside either `$` delimiter leave the expression literal. `$$` source on its own lines, standalone or inside a paragraph, uses the code-block card with hidden delimiters and no header controls (a delimiter line of a multiline formula shows again while the caret or the current search match is on it); fenced `math` uses the usual code-block controls with hidden fences. Pressing Enter after a standalone `$$` inserts a matching closing delimiter and places the caret between them; single-line `$$ equation $$` stays on one source line. Unclosed math stays editable as source. Selecting a rendered formula and copying yields the original LaTeX source (via the official `copy-tex` extension). The native renderer draws formulas with no web view, with the KaTeX fonts; it does not read `\(…\)` and `\[…\]` as formulas and has not `\reflectbox`, `\mathreflectbox`, and `\mapsfrom` (the list is in [`markdown-core/pkg/ratex/README.md`](markdown-core/pkg/ratex/README.md)), and it has chemistry (`\ce`), which the web view has not. It shows a formula as its source while the caret is at it, and a formula with an error as its source in red.
- **Document outline** — sidebar TOC that mirrors your headings; click to jump.
- **Collapsible sidebar** — the outline and file picker hides when the sidebar collapses; the sidebar toggle stays available to reopen it.
- **File navigator** — browse Markdown files in the sidebar. Click a folder's name, icon, or empty row space to expand or collapse it, or use its disclosure triangle. Click a file to open it in the current reading or editing mode. A file that takes a moment to load, such as one iCloud Drive is still downloading, shows a spinner beside its name until it opens. The folder button above the tree shows the folder the tree starts at; its menu lists your **Favorites** and the **Recent** folders, and adds the current folder to Favorites or removes it (also *File → Add to Favorites*, or right-click a folder in the tree). A file inside a favorite folder always opens with that whole folder in the tree, instead of only the file's own folder. With a favorite folder, the app also skips the file chooser when it has no window to show (at launch without a file, or when you click the Dock icon after closing the last window): it opens the favorite the tree showed last (the outer one, when that favorite is inside another favorite), with the last file you opened in it. The bar at the bottom has a **+** menu (New Empty File, New File from Clipboard, New Folder, Add Files to the folder) and a **Filter** field that narrows the tree to matching file names (Escape clears it); the clock button shows only recently opened files. The filter uses the same folder walk as Search for Document, so it skips the same dependency and build folders. New files and folders appear in the tree at once with their name ready to type, as in Xcode: Return keeps the typed name (a file without an extension gets `.md`), Escape keeps the default name, and a new file then opens. They go into the selected folder, or else the open file's folder. When that is a folder inside the tree's folder, the **+** menu also has New File and New Folder items for the tree's folder itself. If the app has no write access to that folder (for example, when you opened a single file from it), it asks once for access to the project folder and remembers it, so later launches do not ask again.
- **Loading feedback** — while a file takes a moment to load, a Loading panel with a spinner sits in the middle of the window until the page appears. This includes files opened from a link or with Back and Forward, not just from the sidebar. A document that is still downloading — a shared link, or the release notes — opens its window or tab at once and shows the same panel there until the document arrives.
- **Inspector panel** — toggleable side panel with file metadata.
- **In-document search** — toolbar search field (or a search sheet when the field is not in the toolbar) plus standard <kbd>⌘F</kbd> / <kbd>⌘G</kbd> / <kbd>⌘⇧G</kbd> for next/previous match.
- **Search for Document** — find a file by name, as against searching inside one. <kbd>⇧⌘O</kbd>, or a toolbar button you can drag in via *View → Customize Toolbar…*, opens a draggable floating palette over the current document, with native Liquid Glass on macOS 26 and later (Escape or clicking outside dismisses it); the palette remembers where you drag it relative to the document window and stays on that window’s current screen; the empty query shows up to 10 recently opened files across folders, newest first, including when no document is open. Typing keeps matching recents above project file results without duplicates; clearing the query restores recents. History persists across launches and follows *File → Open Recent → Clear Menu*. Results update in place when each search finishes, with the matched letters picked out in bold and a breadcrumb path beneath each filename. <kbd>↑</kbd> and <kbd>↓</kbd> move through the results (<kbd>Home</kbd>, <kbd>End</kbd>, <kbd>Page Up</kbd> and <kbd>Page Down</kbd> work too). <kbd>↩</kbd> opens the highlighted file in the current tab, <kbd>⌘↩</kbd> in a new tab, <kbd>⌥↩</kbd> in a new window. It searches the folder the sidebar has mounted and recognizes the same Markdown extensions as the navigator, but leaves out dependency and build folders (`node_modules`, `vendor`, `build`, `DerivedData`, `Pods`, `target`, and similar), the contents of packages such as `.app` or `.rtfd` bundles, and folders more than 12 levels deep. In very large projects it indexes the first 20,000 files and says so.
- **Open With** — switch to your real editor (VS Code, Cursor, Zed, Sublime, BBEdit, Nova, CotEditor, TextMate, MacVim, Xcode, TextEdit) without leaving the preview. The list filters to apps that actually declare an editor role for Markdown, and remembers your pick.
- **Open in LLM** — send the current Markdown file to Codex, Claude, or ChatGPT from the toolbar. Supported apps open with file or folder context where possible, with a copy-and-open fallback for longer prompts.
- **Text zoom** — bump text up or down in Read or Edit mode with the toolbar's <kbd>A A</kbd> control or <kbd>⌘+</kbd> / <kbd>⌘−</kbd> / <kbd>⌘0</kbd>, or pinch the trackpad in Read mode (in both modes with the native renderer). Discrete Safari-style stops from 50% to 300%.
- **Paper printing** — the Markdown Preview pane in the print dialog provides Font Size (6–48 pt) and Scale (50–200%). Scaling refits tables before pagination and updates the native preview. Font Size is remembered; Scale applies to the current print dialog. Standard PDF and PNG exports preserve the preview’s appearance. Export also offers **PDF Document (A4 Serif)**: portrait A4, 12 pt serif text on white paper, with no headers or footers. Install **Liberation Serif** for English and digits and **Noto Serif CJK SC** for Chinese to use those exact faces; otherwise the system’s serif fonts take their place. The app uses its native HTML print pipeline, so Chrome is not required. With the native renderer, **Print** and **Export as PDF** lay the pages out and draw them themselves, with no web view, as real, searchable text and vector shapes, with the text as it is in the window, unsaved changes included. Both give the page as the window shows it, scaled to the width of the paper, with the same line breaks, so the print dialog has no Font Size and Scale for them; Print always uses the light appearance. A table too wide for the page first gets narrower columns, each at least as wide as its widest word; only when those widths do not fit is it made smaller as one piece. So its words do not break (only a word wider than the page itself, such as a long address, wraps in its cell), and the text around it keeps its size. A PDF they save has the `title` and `author` of the frontmatter and, unless only some pages are selected in the dialog's sidebar, links that open and an outline of the headings. Under the native renderer, Export also offers PNG, a picture of the page as the window shows it (its width, text size, and appearance), HTML, and EPUB.
- **EPUB export** — *File → Export…* offers **EPUB Book** alongside PDF, HTML, and PNG, for reading long documents in Apple Books or on an e-reader, where the reader sets the text size and spacing. The book is split into sections at the shallowest heading level that repeats, with a table of contents built from the headings. Images are embedded (one that cannot load keeps its alternative text), Mermaid diagrams become pictures (one that cannot be drawn keeps its source), math is exported as MathML (as pictures under the native renderer), and `title`, `author`, and `lang` frontmatter name the book. Typeface and page colours come from the reading app, not the preview’s theme.
- **Customizable toolbar** — drag in the items you actually use (Print, Copy, Zoom, Sidebar, Open With, Inspector, Share, Search, Search for Document) via *View → Customize Toolbar…* Standard AppKit affordance, your layout sticks across launches.
- **Share = copy the source** — the share toolbar feeds the picker the Markdown text itself, so **Copy** writes the raw source to the clipboard (great for pasting into ChatGPT / Claude), and Mail, Messages, and Notes get the content in the body instead of a file URL. The popover header shows the file name, word count, and size, and **Export** and **Print** sit above the system services.
- **Share as Link** — *File → Share as Link…* or the Share popover uploads the document and copies a link that anyone can read in a browser, or in the app if they have it. Links last 7 days, carry the document's images, and the document is updated behind the same link when you share it again. *File → Manage Shared Document…* copies the link again or stops sharing. See [Share links](#share-links) for what the server can see.
- **Quick Look extension** — system-wide `.md` previews from Finder spacebar, Spotlight, and Mail attachments without launching the app.
- **Command line tools** — install `mdp`, `md-preview`, and `markdown-preview` from the app menu, then open files or folders from any shell with commands like `mdp README.md` or `mdp .`. The commands link to the app, so they stay current when the app updates; after moving the app, install them again.
- **URL scheme** — open a file or folder from a browser link or another app with `md-preview://file/<absolute path>` (e.g. `md-preview://file/Users/me/project/README.md`), the same shape as `cursor://file/…`. Percent-encode special characters in the path (a space becomes `%20`).
- **Default handler** — offers to register itself as the default `.md` opener on first launch.
- **Fast opening** — a document you open again shows its first screen at once from a saved image while the page loads (documents that look final on first paint, so not ones with images, math, Mermaid diagrams, or code highlighted after load); the app keeps the images for the 40 most recent documents in its own cache, and they never leave your Mac. After the first document, the app keeps one web view prepared in the background, also while it has no window, so the next document shows its text as its window opens.

## Supported file types

`.md`, `.markdown`, `.mdown`, `.mdx`, `.txt`
UTI: `net.daringfireball.markdown`

## Requirements

- macOS 15 or later
- Apple Silicon or Intel

## Building from source

```sh
brew install odin
git clone git@github.com:pluk-inc/markdown-preview.git
cd markdown-preview
open markdown-preview.xcodeproj
```

The build needs the [Odin](https://odin-lang.org) compiler for the native renderer in [`markdown-core/`](markdown-core/README.md). The app starts with that renderer (the web view on a Mac with no Metal device), also in an install that used the web view before. Switch back to the web view with Settings → Advanced → **Use the classic renderer**. The setting is also for Quick Look previews: with it off, a preview is drawn by the native renderer.

Build and run the `markdown-preview` scheme. Swift Package Manager will resolve [Sparkle](https://github.com/sparkle-project/Sparkle), [Sentry](https://github.com/getsentry/sentry-cocoa), and [swift-markdown](https://github.com/swiftlang/swift-markdown) on first build.

### Crash reporting

Release builds submit native crash reports to the `pluk-inc/markdown-preview` Sentry project. The integration does not collect performance traces, session data, breadcrumbs, network requests, user information, document contents, or file paths. Users can turn reporting off in Markdown Preview > Settings > Privacy; on later launches, the Sentry SDK will not initialize at all.

The committed DSN is a public client key. Release archives upload the app dSYM with `sentry-cli`; authenticate locally with `sentry-cli login` and keep that authentication token outside the repository. The release workflow has its own token.

### Anonymous usage analytics

Release builds can submit at most one anonymous `app became active` event per installation per UTC day when Markdown Preview becomes active. The event contains a random installation identifier, app version, macOS version, processor architecture, locale country or region, system language (the first language in System Settings, without its region, such as `de` or `zh-Hans`), the renderer in use (`web` or `native`, at the time of the event, whether it comes from Settings or from a launch argument), and the flag that prevents PostHog from creating a person profile. It is used to count daily and monthly active installations, understand basic platform compatibility, choose which languages to translate the app into, and measure how many active installations use the native renderer, so that we know when it can replace the web renderer. It does not contain document contents, file names or paths, actions, screens, precise location, personal information, or advertising identifiers. Users can disable it from Settings > Privacy.

The Linux app sends the same event from its released packages, with the Linux distribution and its version in place of the macOS version: see "Usage data" in [`linux/README.md`](linux/README.md). There, "Share anonymous usage data" in the menu turns it off.

The PostHog project token is injected from the gitignored `macos/Secrets.xcconfig`. Copy `macos/Secrets.xcconfig.example` to `macos/Secrets.xcconfig` and set `POSTHOG_PROJECT_TOKEN` before making a release build. If the token is absent, or for a Debug build, analytics remains disabled. Every event disables GeoIP enrichment, and the PostHog project must also be configured to discard IP data in Project Settings > General.

### Share links

Share as Link encrypts the document on your Mac (AES-256-GCM) before it is uploaded to `md-preview.app`, which runs on Cloudflare. The key is only in the part of the link after `#`, which browsers never send to a server, so the server stores only encrypted bytes and cannot read the document, its title, or its images. Anyone who has the full link can read the document until it expires after 7 days or you stop sharing it. The server does see who connects (IP address), how large each share is, and when it was made and when it expires, and it keeps no account. The web viewer is a page that `md-preview.app` serves, so you trust that page as you trust any web-based encrypted paste service: a changed viewer page could read the documents it opens. A shared document can have images from the web: in the app, the native renderer loads them, as it does for each document. The classic renderer loads none of them for a received share, so their servers do not learn that you opened it.

## Project layout

```
macos/                          The macOS app: Xcode project, changelog, and the folders below
  md-preview/                   Main app target (AppKit, WKWebView)
  quick-look/                   Quick Look extension (.appex)
  quick-look-web-pictures/      Service of the extension that loads web images for a native preview
  tests/                        Swift tests and the script checks
  scripts/                      Release & rollback automation
  Version.xcconfig              Marketing & build version of the macOS app (single source of truth)
linux/                          The Linux app
markdown-core/                  The native renderer that both apps use (Odin)
server/                         The share link service
samples/, tests/fixtures/       Documents and data that the tests read
```

## Releasing

Releases are driven by [Amore](http://amore.computer/) — it handles building, code signing, notarization, DMG creation, S3 upload, and Sparkle appcast publishing in one shot.

The macOS and the Linux app have their own versions and changelogs: `macos/Version.xcconfig` with `macos/CHANGELOG.md`, and `linux/CMakeLists.txt` with [`linux/CHANGELOG.md`](linux/CHANGELOG.md). The steps here are for macOS.

To prepare a release PR, start from latest `main`, update both `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `macos/Version.xcconfig`, and add the matching `macos/CHANGELOG.md` entry with contributor credits. Submit these together in a ready PR; see the [release-process skill](.agents/skills/release-process/SKILL.md) for naming and validation.

Two ways publish a prepared release. On GitHub, push the tag `vX.Y.Z` on the merged release commit, and approve the run of [`macos-release.yml`](.github/workflows/macos-release.yml). A run that you start by hand only checks the signing keys; with its `draft` option, it also makes a draft that readers do not get, for a build that is not published yet.

On a Mac, run the following from a clean working tree. This builds, notarizes, uploads, tags, and publishes the release:

```sh
./macos/scripts/release.sh
```

Use `./macos/scripts/rollback-release.sh` to revert the appcast pointer if a release misbehaves.

### Contributing


Pull requests are welcome. For larger changes, please open an issue first to discuss what you'd like to change.

1. Fork the repo and create your branch from `main`.
2. Run the app and verify the change end-to-end (UI changes need a manual smoke test — there's no UI test suite yet).
3. Keep PRs focused; one logical change per PR.
4. Match the existing Swift style (no formatter is enforced; mirror nearby code).

<h2 align="center" style="color: #8a8a8a;">Sponsors</h2>

<br />

<p align="center">
  <a href="https://www.blacksmith.sh"><img src="docs/sponsors/blacksmith-logo.png" height="140" alt="CI powered by Blacksmith" /></a>
</p>

<p align="center">
  <a href="https://amore.computer"><img src="docs/sponsors/amore-logo.png" height="54" alt="Amore" /></a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://lokalise.com"><img src="docs/sponsors/lokalise-logo.png" height="54" alt="Lokalise" /></a>
</p>

## Support

Markdown Preview is free and MIT-licensed. If it saved you a browser tab, you can [buy us a coffee](https://buymeacoffee.com/pluk).

## Acknowledgments
- [Amore](http://amore.computer/) — MacOS release automation (signing, notarization, DMG, hosting, appcast)
- [Lokalise](https://lokalise.com) — Translation management for the app's languages
- [Blacksmith](https://www.blacksmith.sh) — Machines for the CI checks
- [swift-markdown](https://github.com/swiftlang/swift-markdown) — Markdown parser (Apple, cmark-gfm-backed)
- [md4c](https://github.com/mity/md4c) — Markdown parser of the native renderer
- [Pele](https://pele.run/) — Bundled renderer for Mermaid diagrams in `mermaid` fenced code blocks
- [KaTeX](https://katex.org/) — Bundled math typesetter for inline `$…$`, display `$$…$$`, and ` ```math ` blocks
- [RaTeX](https://github.com/erweixin/RaTeX) — Math layout of the native renderer, with the KaTeX fonts
- [Sparkle](https://sparkle-project.org) — Auto-update framework
- [Sentry](https://sentry.io) — Privacy-filtered native crash reporting
- [LottieFiles](https://lottiefiles.com/) — Animated README logo

## License

[MIT](LICENSE)
