//
//  MarkdownHTML+Stylesheet.swift
//  md-preview
//
//  The document stylesheet.
//

import Foundation

// `nonisolated` matters: the targets default to MainActor isolation, and
// rendering runs off the main actor.
nonisolated extension MarkdownHTML {
    static let mathStylesheet = """
    .math-display {
        /* A formula inside a paragraph is a <span>. */
        display: block;
        margin: 1.2em 0 0;
        overflow-x: auto;
        overflow-y: hidden;
    }
    .math-display .katex-display {
        margin: 0;
    }
    .math-error {
        color: #b00020;
        background: var(--code-bg);
        padding: 4px 8px;
        border-radius: 6px;
        font-family: \(codeFontFamily);
        font-size: 0.88em;
        white-space: pre-wrap;
    }
    :root[data-mdp-color-scheme="dark"] .math-error {
        color: #ff6e6e;
    }
    @media (prefers-color-scheme: dark) {
        :root:not([data-mdp-color-scheme="light"]) .math-error { color: #ff6e6e; }
    }
    .katex { direction: ltr !important; unicode-bidi: isolate; }
    """

    // Shared document typography, spacing, and controls. Logical positioning
    // keeps lists, quotations, and table alignment consistent in both directions.
    /// The shared document stylesheet plus the code highlighting class rules.
    /// The class rules live here, not with the in-page highlighter, because a
    /// page whose code arrived highlighted from the renderer never loads that
    /// runtime, yet its spans still need their colors.
    static let stylesheet = baseStylesheet + "\n" + highlightThemeCSS + "\n" + tableControlsCSS

    /// Pele's SVG reads its colours from these, so diagrams follow the theme,
    /// appearance changes and the paper palette without a re-render. Shared by
    /// the preview's figure and the editor's widget, and resolved into the
    /// popup's copy.
    ///
    /// Tones follow Craft's Beautiful Mermaid recipe: every role is the text
    /// colour mixed into the background at a fixed weight (secondary text
    /// 60%, lines 50%, borders 20%, group tint 5%, node tint 3%), so each
    /// theme preset gets a coherent mono hierarchy in its own colours. The
    /// background is the code-block tray (`--code-bg`), the link colour stays
    /// the one accent, and chart series reuse the code highlighting palette,
    /// which already has light and dark values.
    static let diagramColorVariables: [(name: String, value: String)] = [
        ("--pele-bg", "var(--code-bg)"),
        ("--pele-fg", "var(--text)"),
        ("--pele-muted", "color-mix(in srgb, var(--text) 60%, var(--code-bg))"),
        ("--pele-line", "color-mix(in srgb, var(--text) 50%, var(--code-bg))"),
        ("--pele-surface", "color-mix(in srgb, var(--text) 3%, var(--code-bg))"),
        ("--pele-surface-alt", diagramGroupColor),
        ("--pele-border", "color-mix(in srgb, var(--text) 20%, var(--code-bg))"),
        ("--pele-accent", "var(--link)"),
        ("--pele-critical", "var(--hl-\(diagramCriticalCodeColor))"),
        ("--pele-series-1", "var(--link)"),
    ] + diagramSeriesCodeColors.enumerated().map { ("--pele-series-\($0.offset + 2)", "var(--hl-\($0.element))") }
    /// The code colors (`codePalette`) of the chart series 2 to 8; series 1
    /// is the link color. Series 2 is magenta so the first two slices stay
    /// apart whatever hue the theme's accent has (Calm's is amber, like
    /// --hl-attribute). The native renderer gives its diagrams the same.
    static let diagramSeriesCodeColors = ["keyword", "variable", "attribute", "string", "type", "preprocessor", "comment"]
    /// The code color of what a diagram marks as critical.
    static let diagramCriticalCodeColor = "string"
    /// Non-colour inputs, sent to the popup as these literal values: weights
    /// match table headers and alert titles, and the radius sits between
    /// inline code (5px) and code blocks (8px).
    static let diagramStyleVariables: [(name: String, value: String)] = [
        ("--pele-radius", "6px"),
        ("--pele-title-weight", "600"),
        ("--pele-heading-weight", "600"),
        ("--pele-font-mono", codeFontFamily),
    ]
    /// The theme's document font, or the system body stack.
    static let documentFontFamilyCSS = "var(--mdp-doc-font, \(bodyFontFamily))"
    /// Pele draws labels in `--pele-font`, falling back to generic sans-serif
    /// (Helvetica in WebKit) while it measures them in `fontFamily` below.
    /// Not a literal popup input: the popup resolves it from the page.
    static let diagramFontVariableCSS = "--pele-font: \(documentFontFamilyCSS);"
    static let diagramVariablesCSS = (diagramColorVariables + diagramStyleVariables)
        .map { "\($0.name): \($0.value);" }
        .joined(separator: "\n") + "\n" + diagramFontVariableCSS
    static let diagramColorVariableNamesJS = "["
        + diagramColorVariables.map { javaScriptStringLiteral($0.name) }.joined(separator: ", ") + "]"
    static let diagramStyleVariablesJS = "{"
        + diagramStyleVariables
            .map { "\(javaScriptStringLiteral($0.name)): \(javaScriptStringLiteral($0.value))" }
            .joined(separator: ", ") + "}"

    /// Options every `pele.render` call shares, in the preview and the editor.
    /// Copying the object reads the body's font and size, so theme changes
    /// reach the next diagram (Pele draws flowchart labels at `fontSize`,
    /// class and sequence text at 0.875 of it). It keeps the author's
    /// flowchart direction: the figure scales and zooms instead of re-laying
    /// out for a narrow window.
    static let diagramRenderOptionsJS = """
    { autoDirection: false,
      get fontFamily() { return getComputedStyle(document.body).fontFamily; },
      get fontSize() { return parseFloat(getComputedStyle(document.body).fontSize); } }
    """

    /// A diagram HUD icon as a CSS mask, drawn like the code block header's
    /// (`codeBlockScript`). CSS, not inline SVG, because the share viewer's
    /// sanitizer drops SVG from the shared page.
    private static func diagramHUDIcon(_ shapes: String) -> String {
        cssMaskURL(svg: lineIconSVGOpen(stroke: "black") + shapes + "</svg>")
    }

    /// An SVG document as a CSS `url()` for a mask.
    private static func cssMaskURL(svg: String) -> String {
        // Single quotes inside, as the url() is double-quoted.
        let encoded = svg.replacingOccurrences(of: "\"", with: "'")
            .replacingOccurrences(of: "<", with: "%3C").replacingOccurrences(of: ">", with: "%3E")
        return #"url("data:image/svg+xml,\#(encoded)")"#
    }

    /// The fold chevron of a foldable callout: the Octicon chevron-right, the
    /// icon set of the callout kinds. A mask, as the share viewer drops SVG.
    private static let alertChevronMask = cssMaskURL(
        svg: #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16"><path d="M6.22 3.22a.75.75 0 0 1 1.06 0l4.25 4.25a.75.75 0 0 1 0 1.06l-4.25 4.25a.751.751 0 0 1-1.042-.018.751.751 0 0 1-.018-1.042L9.94 8 6.22 4.28a.75.75 0 0 1 0-1.06Z"/></svg>"#)

    /// How much of the text color a subgraph's box in a diagram mixes into
    /// `--code-bg`, in percent.
    static let diagramGroupTextPercent = 5
    /// The opacity at which Pele fills a subgraph's box over the page; a
    /// fenced code block takes the same color at the same opacity.
    static let codeBlockOpacity = 0.5
    /// The tint of a subgraph's box in a diagram (`--pele-surface-alt`),
    /// which Pele fills at `codeBlockOpacity` over the page.
    static let diagramGroupColor = "color-mix(in srgb, var(--text) \(diagramGroupTextPercent)%, var(--code-bg))"
    /// A fenced code block's fill when the theme has no code block color of
    /// its own: a diagram's group box, so it lies on the page as that box
    /// does. `--code-bg` itself stays the base that this and the diagram
    /// colors mix from.
    static let codeBlockFillCSS =
        "color-mix(in srgb, \(diagramGroupColor) \(Int(codeBlockOpacity * 100))%, transparent)"
    /// The variable that holds a theme's code block color for a fenced code
    /// block (`ThemeOverrides.css`, `ThemeColorsSetting.editorOverrideCSS`),
    /// so the block shows that color as it is. Every palette bucket clears
    /// it (`codeBlockFillDefaultCSS`), so a light-only theme color does not
    /// reach the dark page.
    static let codeBlockFillVariable = "--mdp-code-block-fill"
    static let codeBlockFillDefaultCSS = "\(codeBlockFillVariable): initial;"
    /// A fenced code block's background: the theme's color, or else
    /// `codeBlockFillCSS`. The fallback resolves on the block itself, so a
    /// `--code-bg` that a container sets (the share viewer's sheet) counts.
    static let codeBlockBackgroundCSS = "var(\(codeBlockFillVariable), \(codeBlockFillCSS))"

    /// An sRGB color, channels and alpha from 0 to 1.
    struct SRGBColor: Equatable, Sendable {
        var red: Double
        var green: Double
        var blue: Double
        var alpha: Double = 1
    }

    /// An opaque color in bytes.
    struct RGBBytes: Equatable, Sendable {
        var red: UInt8
        var green: UInt8
        var blue: UInt8
    }

    /// The fill of a fenced code block, opaque, as the web page shows it
    /// over the page. With no theme code block color (`themeCode` nil), it
    /// is `codeBlockFillCSS` (#F5F5F5 for the light default), with the
    /// steps of the web page: `color-mix` of `diagramGroupTextPercent` text
    /// into the code background (premultiplied, as the text color can be
    /// translucent), at `codeBlockOpacity`; the web view keeps that in
    /// premultiplied bytes, and the window puts it over the page color. A
    /// gray page gets the bytes of the web page; on a colored one the web
    /// view mixes in the display's color space, so a channel can be one step
    /// from it. With a theme color, it is that color over the page.
    ///
    /// The page counts as opaque. A theme page color can have an alpha
    /// (#RRGGBBAA), but what shows through it is not knowable here: the
    /// window paints the same translucent color under the page, and the
    /// system decides what is behind the window.
    static func codeBlockFill(text t: SRGBColor, code c: SRGBColor, themeCode: SRGBColor?,
                              page p: SRGBColor) -> RGBBytes {
        let textWeight: Double, codeWeight: Double, opacity: Double
        if let themeCode {
            (textWeight, codeWeight, opacity) = (0, themeCode.alpha, 1)
        } else {
            let textShare = Double(diagramGroupTextPercent) / 100
            (textWeight, codeWeight, opacity) = (textShare * t.alpha, (1 - textShare) * c.alpha, codeBlockOpacity)
        }
        let code = themeCode ?? c
        let alpha = ((textWeight + codeWeight) * opacity * 255).rounded()
        func channel(_ text: Double, _ code: Double, _ page: Double) -> UInt8 {
            let premultiplied = ((textWeight * text + codeWeight * code) * opacity * 255).rounded()
            let over = premultiplied + page * (255 - alpha)
            return UInt8(min(max(over.rounded(), 0), 255))
        }
        return RGBBytes(red: channel(t.red, code.red, p.red),
                        green: channel(t.green, code.green, p.green),
                        blue: channel(t.blue, code.blue, p.blue))
    }

    /// The hairline of a diagram's frame and of the control pills, so the two
    /// match: the text colour, faint, in light and dark alike.
    static let blockEdgeColor = "color-mix(in srgb, var(--text) 12%, transparent)"

    /// The control pill shared by code block headers (preview and editor)
    /// and the diagram HUD's zoom and actions pills: 24px round buttons, 4px
    /// inside a 32px pill (`BlockGlassHUD` draws the same as native glass).
    static let controlPillCSS = """
    box-sizing: border-box;
    padding: 3.5px;
    border: 0.5px solid \(blockEdgeColor);
    border-radius: 16px;
    /* No page colour in CSS: the app's window paints the theme behind a
       clear page, so a faint tint lets that colour through. */
    background: color-mix(in srgb, var(--text) 4%, transparent);
    """
    static let controlPillButtonCSS = """
    display: inline-flex; align-items: center; justify-content: center;
    flex: none; width: 24px; height: 24px; padding: 0;
    appearance: none; border: 0; border-radius: 12px;
    color: var(--text); background: transparent; cursor: pointer;
    """

    /// Inset between a diagram and its tray, in both modes.
    static let diagramStagePadding = 16
    /// Tray geometry shared by the preview figure and the editor widget. The
    /// tray spans the column like a code block; its height follows the
    /// diagram's aspect ratio, capped by the window and by the diagram's own
    /// height plus the stage padding, so a diagram narrower than the column
    /// draws at its natural size instead of scaling up to the width.
    static let diagramFigureSizingCSS = """
    --mm-max-height: min(70vh, 720px);
    width: 100%;
    aspect-ratio: var(--mm-aspect, 4 / 3);
    max-height: min(var(--mm-max-height), calc(var(--mm-height, var(--mm-max-height)) + \(2 * diagramStagePadding)px));
    """

    /// The tray's frame in both modes: no fill, a hairline edge. An inset
    /// outline, so the frame adds nothing to the sizing above.
    static let diagramFrameCSS = """
    background: transparent;
    outline: 0.5px solid \(blockEdgeColor);
    outline-offset: -0.5px;
    """

    /// Text shown in a diagram's place (an error, or an empty block), shared
    /// by the preview and the editor widget so both modes match.
    static let diagramMessageCSS = """
    padding: 12px 16px;
    text-align: start;
    white-space: pre-wrap;
    font-family: \(codeFontFamily);
    font-size: 0.88em;
    """

    /// Marks a page as the app's release notes (see `ReleaseNotesFormatter`):
    /// an empty element with this class at the top of the Markdown turns on
    /// `releaseNotesCSS`. Keyed on the content, not the page, so it holds when
    /// an update swaps the article in place.
    static let releaseNotesClass = "mdp-release-notes"
    /// The element itself; a page whose Markdown holds it gets
    /// `releaseNotesCSS`, and no other page does.
    static let releaseNotesMarker = "<div class=\"\(releaseNotesClass)\"></div>"
    /// True for the Markdown of the release notes: it starts with the marker.
    static func isReleaseNotes(_ markdown: String) -> Bool {
        markdown.hasPrefix(releaseNotesMarker)
    }
    /// Every rule is scoped to an article that holds the marker.
    private static let releaseNotesPage = "article.markdown-body:has(> .\(releaseNotesClass))"

    /// Lays the release notes out as a changelog page: per release a gray
    /// date, a large serif title, the version in a pill, a bold intro and the
    /// items in columns. The Markdown is
    ///
    ///     October 28, 2026
    ///     ### Title
    ///     `v0.0.70`
    ///
    ///     Intro.
    ///
    ///     - **Item title**
    ///
    ///       Text.
    ///
    ///       <span class="mdp-rn-shipped">…Shipped by …</span>
    ///
    ///       <span class="mdp-rn-links">[#1](…)</span>
    ///
    /// under `# Year` and `## Month` headings, which only the outline shows.
    /// Blank source lines keep their spacer elements in the page, so the
    /// rules allow one between blocks; the spacing here replaces them.
    static let releaseNotesCSS = """
    \(releaseNotesPage) {
        --mdp-rn-muted: color-mix(in srgb, var(--text) 55%, transparent);
    }
    \(releaseNotesPage) > :is(.\(releaseNotesClass), .md-source-blank-line) {
        display: none;
    }
    /* Year and month are the outline's rail, not page labels: each release
       shows its own date. They stay in the flow at zero size, so the
       outline still scrolls to them. */
    \(releaseNotesPage) > :is(h1, h2) {
        border: 0;
        font-size: 0;
        height: 0;
        line-height: 0;
        margin: 0;
        overflow: hidden;
        padding: 0;
    }
    /* The date opens a release; the first one opens the page. */
    \(releaseNotesPage) > p:has(+ h3) {
        color: var(--mdp-rn-muted);
        margin-top: 4.5em;
    }
    \(releaseNotesPage) > .\(releaseNotesClass) + .md-source-blank-line + h1 + h2 + p:has(+ h3) {
        margin-top: 0;
    }
    \(releaseNotesPage) > h3 {
        font-family: ui-serif, "New York", Georgia, serif;
        font-size: 2.6em;
        font-weight: 400;
        letter-spacing: -0.02em;
        line-height: 1.1;
        margin-top: 0.15em;
        text-wrap: balance;
    }
    /* The version pill. */
    \(releaseNotesPage) > h3 + p { margin-top: 1.1em; }
    \(releaseNotesPage) > h3 + p > code {
        background: transparent;
        border: 1px solid var(--grid);
        border-radius: 999px;
        color: var(--text);
        font-family: inherit;
        font-size: 0.923em;
        font-weight: 500;
        padding: 0.25em 0.75em;
    }
    /* The intro. */
    \(releaseNotesPage) > h3 + p + .md-source-blank-line + p {
        font-size: 1.154em;
        font-weight: 600;
        line-height: 1.45;
        margin-top: 1.6em;
        max-width: 36em;
    }
    /* The items in two columns, or one when two would be narrower than
       15em: each column is at least half the row (less the gap), so a third
       never fits. */
    \(releaseNotesPage) > ul {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(max(15em, calc((100% - 3em) / 2)), 1fr));
        gap: 2.4em 3em;
        margin-top: 2.6em;
        padding-inline-start: 0;
    }
    \(releaseNotesPage) > ul > li { display: block; margin: 0; }
    \(releaseNotesPage) > ul > li::before { content: none; }
    \(releaseNotesPage) > ul > li > p { margin-top: 0.5em; }
    \(releaseNotesPage) > ul > li > p:first-child { margin-top: 0; }
    \(releaseNotesPage) > ul > li > p:first-child > strong:only-child {
        font-size: 1.154em;
        font-weight: 500;
    }
    \(releaseNotesPage) > ul > li > p:not(:first-child),
    \(releaseNotesPage) > ul > li > p:first-child:not(:has(> strong:only-child)) {
        color: var(--mdp-rn-muted);
        line-height: 1.55;
    }
    /* A highlight takes the full row, with a larger title. */
    \(releaseNotesPage) > ul > li:has(> p > .mdp-rn-highlight) { grid-column: 1 / -1; }
    \(releaseNotesPage) > ul > li > p:has(> .mdp-rn-highlight) { display: none; }
    \(releaseNotesPage) > ul > li:has(> p > .mdp-rn-highlight) > p:first-child > strong:only-child {
        font-size: 1.385em;
    }
    /* Who shipped it: avatars, then the first name in medium weight. */
    \(releaseNotesPage) > ul > li > p:has(> .mdp-rn-shipped) {
        color: var(--text);
        margin-top: 1.2em;
    }
    \(releaseNotesPage) .mdp-rn-shipped {
        align-items: center;
        display: inline-flex;
        gap: 0.4em;
    }
    \(releaseNotesPage) .mdp-rn-shipped img {
        background: var(--code-bg);
        border-radius: 50%;
        height: 1.85em;
        object-fit: cover;
        width: 1.85em;
    }
    \(releaseNotesPage) .mdp-rn-shipped img:last-of-type { margin-inline-end: 0.3em; }
    \(releaseNotesPage) .mdp-rn-name { font-weight: 500; }
    /* Pull requests and issues as pills, each with its icon; "+N" opens
       the release, which lists the rest. */
    \(releaseNotesPage) > ul > li > p:has(> .mdp-rn-links) { margin-top: 0.8em; }
    \(releaseNotesPage) .mdp-rn-links {
        display: flex;
        flex-wrap: wrap;
        gap: 0.35em;
    }
    \(releaseNotesPage) .mdp-rn-links a {
        align-items: center;
        border: 1px solid var(--grid);
        border-radius: 999px;
        color: var(--mdp-rn-muted);
        display: inline-flex;
        font-size: 0.846em;
        font-variant-numeric: tabular-nums;
        gap: 0.3em;
        line-height: 1.4;
        padding: 0.2em 0.65em 0.2em 0.5em;
        text-decoration: none;
        transition: color 0.15s, border-color 0.15s, background-color 0.15s;
    }
    \(releaseNotesPage) .mdp-rn-links a::before {
        background: currentColor;
        content: "";
        height: 1em;
        width: 1em;
        -webkit-mask: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16' fill='none' stroke='black' stroke-width='1.5' stroke-linecap='round' stroke-linejoin='round'%3E%3Ccircle cx='4' cy='3.5' r='1.75'/%3E%3Ccircle cx='4' cy='12.5' r='1.75'/%3E%3Ccircle cx='12' cy='12.5' r='1.75'/%3E%3Cpath d='M4 5.25v5.5M12 10.75V6.5A2.5 2.5 0 0 0 9.5 4H7.5M9 2.5 7.5 4 9 5.5'/%3E%3C/svg%3E") center / contain no-repeat;
    }
    \(releaseNotesPage) .mdp-rn-links a[href*="/issues/"]::before {
        -webkit-mask-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16' fill='none' stroke='black' stroke-width='1.5'%3E%3Ccircle cx='8' cy='8' r='6.25'/%3E%3Ccircle cx='8' cy='8' r='1.25' fill='black' stroke='none'/%3E%3C/svg%3E");
    }
    \(releaseNotesPage) .mdp-rn-links a[href*="/releases/"] { padding-inline-start: 0.65em; }
    \(releaseNotesPage) .mdp-rn-links a[href*="/releases/"]::before { content: none; }
    \(releaseNotesPage) .mdp-rn-links a:hover {
        background: color-mix(in srgb, var(--link) 8%, transparent);
        border-color: color-mix(in srgb, var(--link) 45%, transparent);
        color: var(--link);
        text-decoration: none;
    }
    /* The contributors line. */
    \(releaseNotesPage) > ul + .md-source-blank-line + p {
        color: var(--mdp-rn-muted);
        margin-top: 2.4em;
    }
    """

    static let tableControlsCSS = """
    /* Shrink to the table so the Expand button sits at the table's edge, not the column's. */
    .md-table-wrap { position: relative; margin-top: \(largeBlockSpacing)px; padding-top: 28px; width: fit-content; max-width: 100%; }
    .md-table-wrap > table, .md-table-scroll > table { margin-top: 0; }
    .md-table-actions { display: flex; justify-content: flex-end; height: 28px; }
    .md-table-wrap > .md-table-actions { position: absolute; top: 0; inset-inline-end: 0; }
    .md-table-expand {
        appearance: none; border: 0; border-radius: 5px; padding: 3px 7px;
        background: transparent; color: var(--secondary, var(--text));
        font: inherit; font-size: 13px; cursor: pointer;
    }
    .md-table-expand:hover { background: var(--code-bg); color: var(--text); }
    .md-table-expand:focus-visible { outline: none; }
    th code, td code, .cm-md-table-cell .cm-md-inline-code { overflow-wrap: inherit; word-break: inherit; }
    /* Column resize. A short divider between header cells shows where to
       grab a column edge; the edge under the pointer is darker, and the last
       edge has a divider only then. A border, not a 1px background, so
       WebKit snaps it to whole pixels and it stays as sharp as the row lines
       at every zoom. :where keeps these weaker than the table window's
       sticky header. */
    @media screen {
        :where(.md-table-wrap, .md-table-scroll) > table > thead th { position: relative; }
        :where(.md-table-wrap, .md-table-scroll) > table > thead th::after {
            content: '';
            position: absolute;
            inset-inline-end: 0;
            top: 25%;
            bottom: 25%;
            border-inline-end: 1px solid transparent;
        }
        :where(.md-table-wrap, .md-table-scroll) > table > thead th:not(:last-child)::after { border-color: var(--grid); }
        :where(.md-table-wrap, .md-table-scroll) > table > thead th.mdp-column-edge-active::after { border-color: var(--secondary); }
        .md-table-scroll {
            max-width: 100%;
            overflow-x: auto;
            overflow-y: hidden;
            overscroll-behavior-x: contain;
        }
        table.mdp-columns-resized { display: table; table-layout: fixed; max-width: none; }
        table.mdp-columns-resized :is(th, td) { overflow-wrap: anywhere; }
        /* The hover cursor sits on the one cell under the pointer: a class on
           the root would restyle the whole page at each edge crossing. */
        thead th.mdp-column-edge-active, html.mdp-column-resizing * { cursor: col-resize !important; }
        html.mdp-column-resizing { -webkit-user-select: none; user-select: none; }
    }
    html.\(previewPrintClass) :is(.md-table-wrap, .md-table-scroll) > table > thead th::after { content: none; }
    html.\(previewPrintClass) table.mdp-columns-resized {
        display: block; table-layout: auto; max-width: 100%; width: auto !important;
    }
    html.\(previewPrintClass) colgroup[data-mdp-resize] { display: none; }
    @media print {
        table.mdp-columns-resized { width: auto !important; }
        colgroup[data-mdp-resize] { display: none; }
    }
    html.\(previewPrintClass) .md-table-actions { display: none; }
    html.\(previewPrintClass) .md-table-wrap { padding-top: 0; }
    @media print {
        .md-table-actions { display: none !important; }
        .md-table-wrap { padding-top: 0; }
    }
    """

    /// One gutter rule per `data-mdp-digits` value the formatter can emit.
    private static let markerGutterRules = (3...EscapingHTMLFormatter.maximumMarkerDigits).map { digits in
        "ol[data-mdp-digits=\"\(digits)\"] { --mdp-list-indent: calc(2.1em + \(digits - 2)ch); }"
    }.joined(separator: "\n    ")

    private static let baseStylesheet = """
    :root {
        color-scheme: light dark;
        /* Semantic system colors. WebKit resolves them for the element's own
           color scheme, so the forced-scheme attribute and the media query
           below both get the right appearance without a second palette, and
           labels and separators follow increased-contrast settings.
           Accent colors follow the theme's link color. */
        \(textColorCSS)
        \(quoteIndentCSS)
        --secondary: -apple-system-secondary-label;
        --tertiary: -apple-system-tertiary-label;
        --quote-border: -apple-system-quaternary-label;
        --grid: -apple-system-separator;
        --accent: var(--link);
        --link: rgb(0, 104, 218);
        --code-bg: #f9f9f9;
        --code-border: #f0f0f0;
        \(codeBlockFillDefaultCSS)
        /* Shared with the editor; class mappings live in MarkdownHTML+Highlight.swift. */
        \(lightCodePaletteCSS)
        --mdp-list-indent: 2.1em;
        --mdp-list-gap: 0.75em;
    }
    :root[data-mdp-color-scheme="light"] {
        color-scheme: light;
    }
    :root[data-mdp-color-scheme="dark"] {
        color-scheme: dark;
        --link: rgb(65, 156, 255);
        --code-bg: #262626;
        --code-border: #323232;
        \(codeBlockFillDefaultCSS)
        \(darkCodePaletteCSS)
    }
    :root[data-mdp-color-scheme],
    :root[data-mdp-color-scheme] body {
        background: Canvas;
    }
    @media (prefers-color-scheme: dark) {
        :root:not([data-mdp-color-scheme="light"]) {
            --link: rgb(65, 156, 255);
            --code-bg: #262626;
            --code-border: #323232;
            \(codeBlockFillDefaultCSS)
            \(darkCodePaletteCSS)
        }
    }

    * { box-sizing: border-box; }
    mark.md-search-highlight {
        background: #ffd84d;
        color: #1d1d1f;
        -webkit-box-decoration-break: clone;
    }
    mark.md-search-highlight-current {
        background: #ffbf00;
    }
    mark.md-highlight {
        background: rgba(255, 216, 77, 0.55);
        color: inherit;
        -webkit-box-decoration-break: clone;
        box-decoration-break: clone;
    }
    .md-search-burst {
        position: absolute;
        pointer-events: none;
        background: rgba(255, 191, 0, 0.5);
        border-radius: 6px;
        box-shadow: 0 0 4px rgba(0, 0, 0, 0.12),
                    0 2px 6px rgba(0, 0, 0, 0.15);
        z-index: 9999;
        transform-origin: center center;
        will-change: transform;
        animation: md-search-burst 250ms forwards;
    }
    /* Per-segment timing: accelerate into the peak (cubic-bezier ease-in),
       then decelerate out of it (strong ease-out). High matching velocity
       at the peak means the motion flows through without pausing — the
       "stuck" feel of multi-stop ease-out keyframes. */
    @keyframes md-search-burst {
        0% {
            transform: scale(1.0);
            animation-timing-function: cubic-bezier(0.55, 0, 1, 0.45);
        }
        50% {
            transform: scale(1.32);
            animation-timing-function: cubic-bezier(0, 0.55, 0.45, 1);
        }
        100% {
            transform: scale(1.0);
        }
    }
    @media (prefers-reduced-motion: reduce) {
        .md-search-burst { animation-duration: 1ms; }
    }
    html, body {
        margin: 0;
        padding: 0;
        overflow: hidden;
    }
    /* Hide inner scrollers' bars (tables, math) but never match the root:
       any custom ::-webkit-scrollbar style on <html>/<body> — including a
       later "restore" override — swaps the page's native macOS overlay
       scrollbar for WebKit's legacy one. Exclude code blocks as well so
       horizontal overflow retains its native scrollbar, and any element
       marked data-mdp-scroller (a page that scrolls in a box, such as the
       share viewer's). */
    :where(:not(html):not(body):not(pre):not([data-mdp-scroller]))::-webkit-scrollbar {
        display: none;
        width: 0;
        height: 0;
    }
    body {
        font-family: \(documentFontFamilyCSS);
        font-size: \(bodyFontSize)px;
        font-weight: var(--mdp-body-weight, 400);
        line-height: var(--mdp-line-height, \(bodyLineHeight));
        letter-spacing: var(--mdp-letter-spacing, normal);
        word-spacing: var(--mdp-word-spacing, normal);
        color: var(--text);
        background: transparent;
        padding: calc((\(pagePaddingTop)px + var(--mdp-page-top-clearance, 0px)) / var(--mdp-chrome-zoom, 1)) calc(var(--mdp-page-padding, \(pagePaddingHorizontal)px) - var(--mdp-inline-slack, 0px)) \(pagePaddingBottom)px;
        -webkit-font-smoothing: antialiased;
        \(bodyTextRenderingCSS)
    }
    /* Reader spacing tweaks stop at code — whitespace fidelity wins. */
    pre, code {
        letter-spacing: normal;
        word-spacing: normal;
    }

    /* --mdp-inline-slack (0 unless the page sets it) moves a strip of the
       page padding into the article's own padding. The text column stays
       where it is; see inlineOverflowSlackCSS for why the article needs it. */
    article.markdown-body {
        max-width: calc(\(contentColumnWidth)px + 2 * var(--mdp-inline-slack, 0px));
        margin-left: auto;
        margin-right: auto;
        /* Reader margins: symmetric padding inside the column, so they hold
           in every content-width mode instead of fighting max-width. */
        padding-left: calc(var(--mdp-page-inset, 0px) + var(--mdp-inline-slack, 0px));
        padding-right: calc(var(--mdp-page-inset, 0px) + var(--mdp-inline-slack, 0px));
    }
    article.markdown-body > *:first-child { margin-top: 0 !important; }
    /* A flex column keeps WebKit from painting the selection across the gaps
       between blocks, so a selection highlights text, not empty space. The
       same applies inside every block container that holds other blocks:
       lists, quotations, alerts, and code blocks. List items stay list items, so their
       markers survive copy and paste. Screen only: flex containers do not
       fragment across printed pages. Blocks keep their top-only margins, so
       nothing relied on margin collapsing. */
    @media screen {
        article.markdown-body,
        article.markdown-body ul,
        article.markdown-body ol,
        article.markdown-body blockquote,
        article.markdown-body .markdown-alert,
        article.markdown-body .md-code-wrap,
        article.markdown-body pre {
            display: flex;
            flex-direction: column;
            align-items: stretch;
        }
        /* Stretching suits block content, but an inline-level element sitting
           at the top level gets stretched too, and a <button> drawn edge to
           edge reads as a real control rather than the inert leftover it is:
           DOMPurify removes a <form> and keeps its children, so a credential
           prompt's button lands here. Media keeps its own width for the same
           reason — a raw <img> should not be widened to the column. */
        article.markdown-body > button,
        article.markdown-body > input,
        article.markdown-body > select,
        article.markdown-body > textarea,
        article.markdown-body > img,
        article.markdown-body > svg,
        article.markdown-body > video,
        article.markdown-body > audio {
            align-self: flex-start;
        }
    }
    .md-inline-tab {
        white-space: pre;
        tab-size: 4;
    }
    .md-source-list-indent-step {
        display: block;
        box-sizing: border-box;
        padding-inline-start: var(--mdp-list-indent);
    }
    .md-source-list-line {
        display: block;
        margin-top: \(listItemSpacing)px;
    }
    .md-source-list-marker {
        display: inline-block;
        box-sizing: border-box;
        width: var(--mdp-list-indent);
        margin-inline-start: calc(-1 * var(--mdp-list-indent));
        padding-inline-end: var(--mdp-list-gap);
        text-align: end;
    }
    .md-source-task-marker {
        text-align: center;
        padding-inline-end: 0.25em;
    }

    /* Frontmatter properties — a quiet metadata panel. Deliberately
       quieter than document content: no row borders (content tables own
       horizontal rules), a muted key column, and a single hairline that
       hands off to the document body. */
    .md-frontmatter {
        margin: 0 0 1.2em;
        padding: 0 0 1em;
        border-bottom: 1px solid var(--grid);
    }
    .md-frontmatter table {
        display: table;
        width: 100%;
        table-layout: fixed;
        margin: 0;
        overflow: visible;
        font-size: 0.92em;
        line-height: 1.5;
    }
    .md-frontmatter th,
    .md-frontmatter td {
        padding: 0.28em 0;
        border: 0;
        vertical-align: baseline;
        overflow-wrap: anywhere;
        text-align: left;
    }
    .md-frontmatter th {
        width: 26%;
        padding-right: 1.4em;
        font-weight: 500;
        color: var(--secondary);
    }
    .md-frontmatter td {
        white-space: pre-wrap;
    }
    .md-fm-pill {
        display: inline-block;
        margin: 0 0.4em 0.2em 0;
        padding: 0.08em 0.7em;
        border-radius: 999px;
        background: color-mix(in srgb, var(--link) 12%, transparent);
        color: var(--link);
        font-size: 0.95em;
        overflow-wrap: anywhere;
    }
    .md-fm-empty::before {
        content: "—";
        color: var(--secondary);
    }

    p {
        margin: \(paragraphSpacing)px 0 0;
    }
    /* A display formula with no blank line around it is part of the
       paragraph: its lines follow each other without a block gap, as they do
       in Edit mode. The soft break after the formula would add an empty line. */
    p .math-display {
        margin-top: 0;
    }
    .math-display + br {
        display: none;
    }
    /* The final blank of a run shrinks to a small gap so a single authored
       blank plus the next block's margin matches other renderers' paragraph
       rhythm. Earlier blanks in the run keep their natural line height, so
       extra authored blanks still grow the gap. */
    .md-source-blank-line {
        height: \(blankLineGap)px;
    }
    .md-source-blank-line:has(+ .md-source-blank-line) {
        height: \(sourceLineHeight)px;
    }

    h1, h2, h3, h4, h5, h6 {
        font-weight: 600;
        line-height: 1.25;
        /* Top-only, like every block: the next block's own top margin is the
           gap below a heading. In the flex column margins no longer collapse,
           so a bottom margin here would add to it. */
        margin: calc(0.6rem + 0.5em) 0 0;
        overflow-wrap: anywhere;
    }
    /* System title scale as ratios of a 13px body: Large Title 26, Title 1
       22, Title 2 17, Title 3 15, Headline 13, Subheadline 11. */
    h1 { font-size: 2em; }
    h2 { font-size: 1.692em; }
    h3 { font-size: 1.308em; }
    h4 { font-size: 1.154em; }
    h5 { font-size: 1em; }
    h6 { font-size: 0.846em; }
    :is(h1, h2, h3, h4, h5, h6) code { font-size: inherit; }
    /* The blank before a heading shrinks like every final blank; the
       heading's own margin restores the one-line gap, keeping the total at
       one source line plus the small breathing room (blank + margin). */
    .md-source-blank-line + h1,
    .md-source-blank-line + h2,
    .md-source-blank-line + h3,
    .md-source-blank-line + h4,
    .md-source-blank-line + h5,
    .md-source-blank-line + h6 {
        margin-top: \(sourceLineHeight)px;
    }

    a { color: var(--link); text-decoration: none; }
    a:hover { text-decoration: underline; }
    .footnote-ref {
        font-size: 0.75em;
        line-height: 0;
        vertical-align: super;
    }
    .footnote-ref a {
        padding: 0 0.12em;
    }
    .footnotes {
        margin-top: 2.35em;
        color: var(--text);
        font-size: 0.9em;
        line-height: 1.45;
    }
    .footnotes hr {
        margin: 0 0 1em;
    }
    /* No padding of its own: footnotes use the ordered-list gutter, which
       fits "10." and grows from "100." on. */
    .footnotes ol {
        margin-top: 0;
    }
    .footnotes li {
        margin-top: 0.72em;
        padding-left: 0.12em;
    }
    .footnotes li:first-child {
        margin-top: 0;
    }
    .footnotes li > p:first-child {
        margin-top: 0;
    }
    .footnote-backrefs {
        display: inline-flex;
        gap: 0.28em;
        margin-left: 0.28em;
        white-space: nowrap;
    }
    .footnote-backref {
        font-size: 0.78em;
        opacity: 0.65;
        vertical-align: baseline;
    }
    .footnote-backref:hover {
        opacity: 1;
    }

    code {
        font-family: \(codeFontFamily);
        font-size: var(--mdp-code-font-size, 0.9em);
        padding: 0.15em 0.3em;
        background: var(--code-bg);
        border: 0.5px solid var(--code-border);
        border-radius: 5px;
    }
    :not(pre) > code {
        overflow-wrap: anywhere;
        -webkit-box-decoration-break: clone;
        box-decoration-break: clone;
    }
    pre {
        position: relative;
        margin: \(paragraphSpacing)px 0 0;
        padding: 16px;
        background: \(codeBlockBackgroundCSS);
        border: 0.5px solid var(--code-border);
        border-radius: 8px;
        overflow-x: auto;
        line-height: 1.3;
    }
    pre[data-code-language]::before {
        content: attr(data-code-language);
        display: block;
        position: sticky;
        left: 0;
        height: 20px;
        color: var(--secondary);
        font: 11px/14px -apple-system, BlinkMacSystemFont, sans-serif;
        user-select: none;
        -webkit-user-select: none;
    }
    pre code {
        /* highlight.js adds display:block with the .hljs class after its
           deferred pass. Match that layout from first paint so syntax
           coloring cannot change the code block's line boxes. */
        display: block;
        padding: 0;
        background: transparent;
        border: 0;
        \(codeBlockTypeCSS)
    }
    /* Code blocks and alerts share one card. With no theme code color, a
       code block fills it as a diagram fills a group box; an alert keeps
       the code background. */
    .md-code-wrap,
    .markdown-alert {
        border: 0.5px solid var(--code-border);
        border-radius: 16px;
    }
    .markdown-alert { background: var(--code-bg); }
    .md-code-wrap {
        background: \(codeBlockBackgroundCSS);
        position: relative;
        margin: \(paragraphSpacing)px 0 0;
        overflow: hidden;
    }
    .md-code-wrap > pre { margin: 0; border: 0; border-radius: 0; padding-top: 8px; background: transparent; }
    .md-code-wrap > pre::before { display: none; }
    .md-code-wrap.is-wrapped > pre { white-space: pre-wrap; overflow-wrap: anywhere; }
    .md-code-header {
        box-sizing: content-box;
        display: flex;
        align-items: center;
        gap: 4px;
        height: 28px;
        padding: 8px 10px 0 16px;
        /* Above the code, which the pill's lower edge overlaps. */
        position: relative;
        z-index: 1;
        user-select: none;
        -webkit-user-select: none;
        cursor: default;
    }
    .md-code-language { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis;
        color: var(--secondary); font: 11px/14px -apple-system, BlinkMacSystemFont, sans-serif; }
    /* The 32px pill hangs 2px above and below the 28px header row and 4px
       into its end padding, so the code keeps its place and the pill sits
       6.5px from the block's top and right edges, as a diagram's does. */
    .md-code-actions {
        display: flex;
        align-items: center;
        gap: 2px;
        flex: none;
        margin: -2px -4px -2px 0;
        \(controlPillCSS)
    }
    .md-code-action { \(controlPillButtonCSS) }
    .md-code-action:hover { background: color-mix(in srgb, var(--text) 10%, transparent); }
    .md-code-action:active { background: color-mix(in srgb, var(--text) 16%, transparent); }
    /* Inside the button, so the ring stays within the pill. */
    .md-code-action:focus-visible { outline: 2px solid AccentColor; outline-offset: -2px; }
    .mermaid-figure {
        position: relative;
        margin: \(largeBlockSpacing)px 0 0;
        \(diagramFrameCSS)
        border-radius: 15px;
        overflow: hidden;
        /* The stage is absolutely positioned, so the figure needs an explicit
           width; a tall diagram stays centred inside the height cap. */
        \(diagramFigureSizingCSS)
        contain: layout paint;
        \(diagramVariablesCSS)
    }
    .mermaid-figure:focus-visible {
        box-shadow: 0 0 0 3px color-mix(in srgb, AccentColor 60%, transparent);
    }
    .mermaid-stage {
        position: absolute;
        inset: 0;
        overflow: hidden;
        contain: strict;
    }
    .mermaid-figure .mermaid-stage { cursor: grab; }
    .mermaid-figure .mermaid-stage:active { cursor: grabbing; }
    .mermaid {
        position: absolute;
        inset: 0;
        display: flex;
        align-items: center;
        justify-content: center;
        padding: \(diagramStagePadding)px;
        box-sizing: border-box;
    }
    .mermaid svg {
        display: block;
        width: 100%;
        max-width: none !important;
        height: 100%;
    }
    /* A zoom pill and an actions pill, 6px apart, 6.5px from the figure's
       top and right edges, where a code block's pill sits. */
    .mermaid-hud {
        position: absolute;
        top: 6.5px;
        right: 6.5px;
        display: flex;
        flex-wrap: wrap;
        justify-content: flex-end;
        gap: 6px;
        max-width: calc(100% - 13px);
        opacity: 0;
        /* The gap between the pills takes no clicks: a drag there pans. */
        pointer-events: none;
        transition: opacity 0.12s ease;
        z-index: 2;
        color: var(--secondary);
    }
    .mermaid-hud-group {
        display: flex;
        align-items: center;
        gap: 2px;
        \(controlPillCSS)
        /* Over the drawing, a blur keeps its lines from showing through. */
        backdrop-filter: blur(16px);
        -webkit-backdrop-filter: blur(16px);
    }
    .mermaid-figure:hover .mermaid-hud,
    .mermaid-figure:focus-within .mermaid-hud {
        opacity: 1;
    }
    .mermaid-figure:hover .mermaid-hud-group,
    .mermaid-figure:focus-within .mermaid-hud-group {
        pointer-events: auto;
    }
    .mermaid-hud-btn { \(controlPillButtonCSS) }
    .mermaid-hud-btn:hover {
        background: color-mix(in srgb, var(--text) 10%, transparent);
    }
    .mermaid-hud-btn:active {
        background: color-mix(in srgb, var(--text) 16%, transparent);
    }
    .mermaid-hud-level {
        width: auto;
        min-width: 44px;
        padding: 0 4px;
        font: 11px/14px -apple-system, BlinkMacSystemFont, sans-serif;
        font-variant-numeric: tabular-nums;
    }
    .mermaid-hud-btn:not(.mermaid-hud-level)::before {
        content: "";
        width: 16px;
        height: 16px;
        background: currentColor;
        -webkit-mask: var(--mm-icon) center / 16px no-repeat;
        mask: var(--mm-icon) center / 16px no-repeat;
    }
    .mermaid-hud-btn[data-mm-act="out"] { --mm-icon: \(diagramHUDIcon("<path d='M6 12h12'/>")); }
    .mermaid-hud-btn[data-mm-act="in"] { --mm-icon: \(diagramHUDIcon("<path d='M12 6v12M6 12h12'/>")); }
    .mermaid-hud-btn[data-mm-act="copy"] { --mm-icon: \(diagramHUDIcon(codeIconShapes["copy"] ?? "")); }
    .mermaid-hud-btn[data-mm-act="copy"].is-copied { --mm-icon: \(diagramHUDIcon(codeIconShapes["check"] ?? "")); }
    .mermaid-hud-btn[data-mm-act="popup"] { --mm-icon: \(diagramHUDIcon("<path d='M14 4h6v6M10 20H4v-6M20 4l-6 6M4 20l6-6'/>")); }
    @media (prefers-reduced-motion: reduce) {
        .mermaid-hud { transition: none; }
    }
    /* The app on macOS 26 draws these as native glass on hover
       (BlockGlassHUD). The HTML ones stay, unseen, for the keyboard: they
       show while keyboard focus is in them, or on their diagram. */
    :root[data-mdp-native-hud] .mermaid-figure:not(:focus-visible):not(:has(:focus-visible)) .mermaid-hud,
    :root[data-mdp-native-hud] .mermaid-figure:not(:focus-visible):not(:has(:focus-visible)) .mermaid-hud-group,
    :root[data-mdp-native-hud] .md-code-actions:not(:has(:focus-visible)) {
        opacity: 0;
        pointer-events: none;
    }
    /* A diagram that cannot be drawn shows the message and its source in
       flow, so the figure sizes to the text instead of the aspect ratio. */
    .mermaid-figure.mermaid-error {
        aspect-ratio: auto;
        max-width: none;
        max-height: none;
    }
    .mermaid-figure.mermaid-error .mermaid-stage {
        position: static;
        contain: none;
    }
    .mermaid-figure.mermaid-error .mermaid-hud { display: none; }
    .mermaid-figure.mermaid-error .mermaid {
        position: static;
        display: block;
        \(diagramMessageCSS)
    }
    /* An empty block is a placeholder, not content. */
    .mermaid-figure.mermaid-empty .mermaid { color: var(--secondary); }
    \(mathStylesheet)

    blockquote {
        position: relative;
        margin: \(quoteSpacing)px 0 0;
        padding: 0.4em 1em;
        padding-inline-start: var(--mdp-quote-indent);
        color: var(--secondary);
    }
    blockquote::before {
        content: "";
        position: absolute;
        inset-inline-start: 0.3em;
        top: 0.4em;
        bottom: 0.4em;
        border-inline-start: 4px solid var(--quote-border);
        border-radius: 999px;
        pointer-events: none;
    }
    blockquote > *:first-child { margin-top: 0; }

    /* Alerts sit on the code block's card (above). Only the icon and title
       carry the kind's colour, with a brighter value in dark mode. */
    .markdown-alert {
        margin: \(largeBlockSpacing)px 0 0;
        padding: 12px 16px;
        color: var(--text);
    }
    .markdown-alert > *:first-child { margin-top: 0; }
    /* The title labels the body, so it sits closer to the body than to the
       card's top edge, as the code block's language label does. */
    .markdown-alert > .markdown-alert-title + * { margin-top: 6px; }
    .markdown-alert-title {
        font-weight: 600;
        margin: 0;
        display: flex;
        align-items: center;
        line-height: 1;
        /* A step below the body, so it reads as a label. */
        font-size: 0.87em;
        color: var(--mdp-alert-color);
    }
    .markdown-alert-icon {
        width: 1em;
        height: 1em;
        margin-right: 0.5em;
        flex: 0 0 auto;
        fill: currentColor;
    }
    /* GitHub's alert colours, light and dark. */
    .markdown-alert-note,
    .markdown-alert-info,
    .markdown-alert-todo { --mdp-alert-color: light-dark(#0969da, #4493f8); }
    .markdown-alert-tip,
    .markdown-alert-success { --mdp-alert-color: light-dark(#1a7f37, #3fb950); }
    .markdown-alert-important,
    .markdown-alert-example { --mdp-alert-color: light-dark(#8250df, #ab7df8); }
    .markdown-alert-warning { --mdp-alert-color: light-dark(#9a6700, #d29922); }
    .markdown-alert-caution,
    .markdown-alert-failure,
    .markdown-alert-danger,
    .markdown-alert-bug { --mdp-alert-color: light-dark(#d1242f, #f85149); }
    .markdown-alert-abstract { --mdp-alert-color: light-dark(#1b7c83, #39c5cf); }
    .markdown-alert-question { --mdp-alert-color: light-dark(#bc4c00, #db6d28); }
    .markdown-alert-quote { --mdp-alert-color: var(--secondary); }
    /* Foldable callouts (`[!faq]-`, `[!faq]+`): the title is the toggle,
       with a chevron after it that points down while open. */
    summary.markdown-alert-title {
        cursor: default;
        list-style: none;
    }
    summary.markdown-alert-title::-webkit-details-marker { display: none; }
    summary.markdown-alert-title::after {
        content: "";
        flex: 0 0 auto;
        width: 1em;
        height: 1em;
        margin-left: 0.35em;
        background: currentColor;
        -webkit-mask: \(alertChevronMask) center / contain no-repeat;
        transition: transform 0.15s ease;
    }
    details.markdown-alert[open] > summary.markdown-alert-title::after {
        transform: rotate(90deg);
    }
    @media (prefers-reduced-motion: reduce) {
        summary.markdown-alert-title::after { transition: none; }
    }

    ul, ol {
        /* Each list owns its gutter, so a nested list does not inherit the
           wider gutter of a long ordered list around it. */
        --mdp-list-indent: 2.1em;
        margin: \(paragraphSpacing)px 0 0;
        padding-inline-start: var(--mdp-list-indent);
        padding-inline-end: 0;
    }
    /* A two-digit marker fits the default gutter; from "100." on, the
       formatter tags the list with its digit count and the gutter grows by one
       digit per extra digit. 1ch is the width of "0", which no document font
       renders narrower than its tabular digits, so the marker never wraps or
       hangs past the page edge. The editor mirrors this in entry-cm.js. */
    \(markerGutterRules)
    ol > li::marker { color: var(--link); font-variant-numeric: tabular-nums; }
    /* A numbered item that opens with a diagram has no text line for its
       ::marker (the drawing is absolutely positioned), so the number never
       painted. A zero-height first line gives it one without moving the
       diagram; bulleted items paint their own dot in ::before. */
    ol > li:has(> .mermaid-figure:first-child)::before {
        content: "\u{200B}";
        display: block;
        height: 0;
    }
    /* No text marker: it would paint as a selected box beside every item.
       The gutter comes from the list padding, a 0.4em circle is painted in
       its place, and copying a list yields its Markdown source, bullets
       included. Drawn with a border, not a background, so PDF export keeps
       it even when backgrounds are not printed. */
    ul { list-style: none; }
    ul > li { position: relative; }
    ul > li:not(.task-list-item)::before {
        content: "";
        position: absolute;
        inset-inline-start: calc(-1 * var(--mdp-list-gap) - 0.4em);
        top: calc(0.5lh - 0.2em);
        width: 0;
        height: 0;
        border: 0.2em solid var(--link);
        border-radius: 50%;
    }
    li { margin-top: \(listItemSpacing)px; }
    li:first-child { margin-top: 0; }
    li > ul, li > ol { margin-top: \(listItemSpacing)px; }
    li > p:first-child { margin-top: 0; }

    li.task-list-item { list-style: none; }
    /* Completed tasks read as done by muting, without a strikethrough, so a
       long checklist stays legible. The mute stops short of --secondary so
       the text stays readable beside its checkbox. Only the item's own
       checkbox counts, and nested lists keep their own state: a checked
       sub-item must not mark its parent done, and a checked parent must not
       mute unchecked sub-items. */
    li.task-list-item:has(> input.task-list-item-checkbox:checked) > :not(ul, ol) {
        color: color-mix(in srgb, var(--secondary), var(--text) 30%);
    }
    li.task-list-item > p:first-of-type { display: inline; margin-top: 0; }
    /* The system draws the box, so it matches every other macOS checkbox:
       accent colour, dark mode, and the grey tick of an inactive window.
       Left to itself WebKit draws it 12px square at any font-size, which
       reads tiny beside body text; an explicit size scales the system
       drawing, so it is sized in em like the text. Its baseline does not
       scale with the text, so it is centred with `middle` (half the
       x-height) and moved up to half the cap height instead. */
    .task-list-item-checkbox {
        font: inherit;
        width: 1.1em;
        height: 1.1em;
        margin: 0;
        margin-inline-start: calc(-1.1em - 0.25em);
        margin-inline-end: 0.25em;
        vertical-align: middle;
        position: relative;
        top: calc(0.5ex - 0.5cap);
        flex: 0 0 auto;
    }

    table {
        margin: \(largeBlockSpacing)px 0 0;
        border-collapse: collapse;
        display: block;
        overflow-x: auto;
        max-width: 100%;
    }
    th, td {
        padding: 8px 12px;
        border-top: 1px solid var(--grid);
        border-bottom: 1px solid var(--grid);
        text-align: start;
        vertical-align: top;
    }
    /* Chinese and Japanese have no spaces, so a cell's min-content width is
       otherwise one character and short labels wrap two or three characters
       per line. keep-all keeps CJK runs whole; the renderer adds <wbr> after
       CJK punctuation in Markdown cells so long text still wraps by phrase.
       Latin text is unaffected. Raw HTML tables keep the default. */
    :is(th, td)[data-table-row] { word-break: keep-all; }
    th { font-weight: 600; }
    :is(th, td)[align="center"] { text-align: center; }
    :is(th, td)[align="right"] { text-align: right; }
    :is(th, td)[align="left"] { text-align: left; }

    hr {
        border: 0;
        height: 1px;
        background: var(--grid);
        margin: \(hrSpacing)px 0 0;
    }

    img {
        /* Follow the surrounding text, including explicit HTML alignment. */
        display: inline-block;
        max-width: 100%;
        margin: \(paragraphSpacing)px 0 0;
        border-radius: 8px;
    }
    /* Keep downscaled images proportional, but let explicit width/height
       attributes (e.g. GitHub-style <img height="54">) take effect. */
    img:not([width]):not([height]) {
        height: auto;
    }
    /* The paragraph owns the block gap; image margins must not add to it. */
    p img {
        display: inline-block;
        vertical-align: middle;
        margin: 0 0.35em 0 0;
    }
    p > img:only-child {
        margin: 0;
    }

    strong { font-weight: 600; }
    em { font-style: italic; }

    [dir="rtl"] { text-align: right; }

    /* ---------------------------------------------------------------------
       Paper-optimized printing.

       WebKit lays print out at a viewport of the printable width in CSS px
       (96px per inch), and 1 CSS px maps to exactly 0.75pt on paper. Sizing
       the body in `pt` here therefore lands at that literal point size, with
       no scaling factor to compensate for. The app applies the selected
       point size to a temporary copy before printing.

       The on-screen palette is dark-mode aware; paper is not, so regular
       printing restores the light values unconditionally. Preview-style PDF
       export adds `previewPrintClass` before entering WebKit's print pipeline, which
       excludes these paper-only changes and preserves the read-only page.
       --------------------------------------------------------------------- */
    @media print {
        :root:not(.\(previewPrintClass)) {
            color-scheme: light;
            --text: #1d1d1f;
            --secondary: #6e6e73;
            --link: #0066cc;
            --quote-border: #d2d2d7;
            --code-bg: #f9f9f9;
            --code-border: #f0f0f0;
            --grid: #d2d2d7;
        }
        html,
        body {
            overflow: visible;
        }
        :root:not(.\(previewPrintClass)),
        :root:not(.\(previewPrintClass)) body {
            background: #fff;
        }
        @page {
            margin: \(printPageMarginTopPoints)pt \(printPageMarginSidePoints)pt \(printPageMarginBottomPoints)pt;
        }
        body {
            -webkit-print-color-adjust: exact;
            print-color-adjust: exact;
        }
        :root:not(.\(previewPrintClass)) body {
            font-size: \(defaultPrintPointSize)pt;
            padding: 0;
        }
        /* The article fills the area inside the CSS page margins. */
        :root:not(.\(previewPrintClass)) article.markdown-body {
            max-width: none;
            margin: 0;
        }

        /* Interaction affordances are screen-only. */
        .md-code-action,
        .md-search-burst,
        .mermaid-hud { display: none !important; }
        mark.md-search-highlight,
        mark.md-search-highlight-current {
            background: transparent;
            color: inherit;
        }

        /* Splitting these across a page break loses the reading order. */
        :root:not(.\(previewPrintClass)) pre,
        :root:not(.\(previewPrintClass)) blockquote,
        :root:not(.\(previewPrintClass)) table,
        :root:not(.\(previewPrintClass)) figure,
        :root:not(.\(previewPrintClass)) .md-frontmatter,
        :root:not(.\(previewPrintClass)) .markdown-alert {
            break-inside: avoid;
        }
        :root:not(.\(previewPrintClass)) tr,
        :root:not(.\(previewPrintClass)) li { break-inside: avoid; }
        :root:not(.\(previewPrintClass)) h1,
        :root:not(.\(previewPrintClass)) h2,
        :root:not(.\(previewPrintClass)) h3,
        :root:not(.\(previewPrintClass)) h4,
        :root:not(.\(previewPrintClass)) h5,
        :root:not(.\(previewPrintClass)) h6 { break-after: avoid; }
        :root:not(.\(previewPrintClass)) pre {
            white-space: pre-wrap;
            word-wrap: break-word;
        }
        /* Inner scrollers can't scroll on paper — let them wrap instead of
           clipping their overflow. */
        :root:not(.\(previewPrintClass)) .md-code-wrap,
        :root:not(.\(previewPrintClass)) table,
        :root:not(.\(previewPrintClass)) pre {
            overflow: visible !important;
        }
        :root:not(.\(previewPrintClass)) img,
        :root:not(.\(previewPrintClass)) svg {
            max-width: 100% !important;
            height: auto;
        }
        /* Anything wider than the printable area makes WebKit shrink the whole
           document to fit, which silently overrides the chosen point size — a
           request for 18pt came out at ~15pt. Keep every block inside the
           measure so the size stays honest. */
        :root:not(.\(previewPrintClass)) body { overflow-wrap: break-word; }
        :root:not(.\(previewPrintClass)) table { width: 100%; }
        :root:not(.\(previewPrintClass)) th,
        :root:not(.\(previewPrintClass)) td { overflow-wrap: anywhere; }
        :root:not(.\(previewPrintClass)) pre,
        :root:not(.\(previewPrintClass)) code { overflow-wrap: anywhere; }
    }

    """
}
