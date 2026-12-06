//
//  MarkdownHTML.swift
//  md-preview
//

import CoreGraphics
import Foundation
import Markdown

// Pure string transforms — no UI state — so the whole namespace runs off
// the main actor. This lets MarkdownWebView.display dispatch the render
// to a concurrent task instead of stalling the main thread on large docs.
nonisolated enum MarkdownHTML {
    /// How the KaTeX and Pele (diagram) bundles are delivered.
    /// - inline: bundles are embedded as `<script>…</script>` blocks in the
    ///   HTML. Self-contained, used by Quick Look (which delivers HTML as a
    ///   single QLPreviewReply payload). The heavy scripts sit at body-end
    ///   behind an early populate call (see `VendorEmission`) so document
    ///   text paints before the bundles parse.
    /// - lazy: only small init stubs are inline; the heavy vendor JS is
    ///   fetched via `md-asset:///__vendor/<file>` after first paint, so the
    ///   document text is visible while the bundles are still parsing.
    enum VendorLoading {
        case inline
        case lazy
    }

    /// A vendor renderer's contribution to the document, split by insertion
    /// point. In `.inline` mode only the CSS stays in `head` (so layout is
    /// stable from the first paint — no FOUC when the renderer decorates the
    /// article later) while the multi-megabyte `<script>` bundles move to
    /// `body`, after the article and an early populate call. That lets the
    /// parser paint the document text before it grinds through the vendor
    /// JS — `.inline`'s answer to `.lazy`'s deferred fetch. `.lazy` emissions
    /// keep everything in `head`, byte-identical to the pre-split output.
    struct VendorEmission {
        var head: String = ""
        var body: String = ""
    }

    /// Layout of the rendered article column.
    /// - centered: capped at `contentColumnWidth` and centered by CSS auto
    ///   margins, so wide windows read like a paged document. Quick Look,
    ///   whose full-bleed panel minus the body gutters is exactly one
    ///   column.
    /// - hostCentered: capped at `contentColumnWidth` but anchored to the
    ///   leading gutter; the app centers the column by *positioning* the
    ///   web view (see ContentViewController.loadView). Anchoring keeps the
    ///   column glued to the web view's leading edge so host-driven width
    ///   changes never re-center it asynchronously (#162), while the web
    ///   view's trailing edge reaches the window for the native scrollbar.
    /// - full: span the whole window.
    enum ContentWidth {
        case centered
        case hostCentered
        case full
    }

    /// Native appearance supplied by hosts whose WebKit media-query result
    /// can disagree with the surface they render into (notably Quick Look).
    enum ColorScheme: String {
        case light
        case dark
    }

    /// id of the `<style>` element carrying user theme overrides. Emitted at
    /// render time and rewritten in place by the host when the user edits a
    /// color, so a live page restyles without a reload.
    static let themeStyleElementID = "mdp-theme-overrides"
    /// Reader layout lives in its own element, rewritten in place when the
    /// Customize Theme sliders move — the same trick the theme colors use, so
    /// a drag restyles the loaded page instead of re-rendering it.
    static let readerLayoutStyleElementID = "mdp-reader-layout"

    /// User color overrides injected after the stylesheet. Values are
    /// sanitized hex colors — anything else is dropped, never emitted —
    /// so stored strings can't break out of the style element.
    struct ThemeOverrides: Equatable, Sendable {
        var lightCodeBackground: String?
        var darkCodeBackground: String?
        /// Page (window background) overrides. Painted by the page itself —
        /// not only the native view behind it — so WebKit's scroll-edge
        /// pocket under a transparent titlebar frosts with the theme color.
        var lightPageBackground: String?
        var darkPageBackground: String?
        /// Body text (`--text`) overrides.
        var lightText: String?
        var darkText: String?
        /// Link (`--link`) overrides — the theme's primary accent.
        var lightLink: String?
        var darkLink: String?

        /// "#RRGGBB" (or #RRGGBBAA), or nil for anything else.
        static func sanitizedHexColor(_ value: String?) -> String? {
            guard let value,
                  value.range(
                    of: "^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$",
                    options: .regularExpression
                  ) != nil else { return nil }
            return value
        }

        /// Override rules mirroring the stylesheet's three palette buckets:
        /// bare `:root` (light), the host color-scheme attribute (Quick
        /// Look), and the media query (app windows following the system).
        var css: String {
            var rules: [String] = []
            // A theme's code block color fills a fenced code block as it is,
            // not as the default's diagram group box.
            if let light = Self.sanitizedHexColor(lightCodeBackground) {
                rules.append(":root { --code-bg: \(light); \(codeBlockFillVariable): \(light); }")
            }
            if let dark = Self.sanitizedHexColor(darkCodeBackground) {
                let values = "--code-bg: \(dark); \(codeBlockFillVariable): \(dark);"
                rules.append(":root[data-mdp-color-scheme=\"dark\"] { \(values) }")
                rules.append("""
                @media (prefers-color-scheme: dark) {
                    :root:not([data-mdp-color-scheme="light"]) { \(values) }
                }
                """)
            }
            if let light = Self.sanitizedHexColor(lightText) {
                rules.append(":root { --text: \(light); }")
            }
            if let dark = Self.sanitizedHexColor(darkText) {
                rules.append(":root[data-mdp-color-scheme=\"dark\"] { --text: \(dark); }")
                rules.append("""
                @media (prefers-color-scheme: dark) {
                    :root:not([data-mdp-color-scheme="light"]) { --text: \(dark); }
                }
                """)
            }
            if let light = Self.sanitizedHexColor(lightLink) {
                rules.append(":root { --link: \(light); }")
            }
            if let dark = Self.sanitizedHexColor(darkLink) {
                rules.append(":root[data-mdp-color-scheme=\"dark\"] { --link: \(dark); }")
                rules.append("""
                @media (prefers-color-scheme: dark) {
                    :root:not([data-mdp-color-scheme="light"]) { --link: \(dark); }
                }
                """)
            }
            if let light = Self.sanitizedHexColor(lightPageBackground) {
                rules.append("html { background: \(light); --mdp-page-bg: \(light); }")
            }
            if let dark = Self.sanitizedHexColor(darkPageBackground) {
                rules.append(":root[data-mdp-color-scheme=\"dark\"] { background: \(dark); --mdp-page-bg: \(dark); }")
                rules.append("""
                @media (prefers-color-scheme: dark) {
                    html:not([data-mdp-color-scheme="light"]) { background: \(dark); --mdp-page-bg: \(dark); }
                }
                """)
            }
            guard !rules.isEmpty else { return "" }
            // Scoped to screen so the print stylesheet's forced-light
            // palette is never overridden — dark theme text on white paper
            // printed nearly invisible otherwise.
            return "@media screen {\n" + rules.joined(separator: "\n") + "\n}"
        }
    }

    /// Width the Quick Look panel requests for its preview window.
    static let preferredPageWidth: CGFloat = 900
    /// The centered article measure: `preferredPageWidth` minus the 40px
    /// body gutter on either side, so the app's centered column and the
    /// Quick Look panel wrap lines identically.
    static let contentColumnWidth = Int(preferredPageWidth) - 80

    // Shared reading/editing design tokens. The two surfaces intentionally
    // keep different renderers, but their page geometry and base typography
    // must come from one source of truth.
    static let bodyFontFamily = "-apple-system, BlinkMacSystemFont, \"SF Pro Text\", system-ui, sans-serif"
    static let codeFontFamily = "ui-monospace, \"SF Mono\", Menlo, monospace"
    /// Body text: pure black on light, rather than the label's 85% ink; the
    /// system label color on dark.
    static let textColorCSS = "--text: light-dark(#000, -apple-system-label);"
    /// One quote level's indent. Whole pixels: at 1x the editor snaps a
    /// fractional indent to the pixel grid, so its lines would wrap wider.
    /// In body ems: the editor's --mdp-body-em keeps a code line's smaller
    /// font from shrinking it; the preview falls back to the element's em.
    static let quoteIndentCSS = "--mdp-quote-indent: round(calc(1.5 * var(--mdp-body-em, 1em)), 1px);"
    /// Full kerning, and no lone short word on a paragraph's last line. Both
    /// modes share it so entering edit mode keeps every line break.
    static let bodyTextRenderingCSS = "text-rendering: optimizeLegibility; text-wrap: pretty;"
    /// Monospace reads larger than the body face at the same size, so block
    /// code steps down to the inline code size, on whole-pixel lines for the
    /// editor's 1x snapping. Wrapped code breaks greedily, not `pretty`.
    static let codeBlockTypeCSS = "font-size: 0.9em; line-height: round(1.3em, 1px); text-wrap-style: auto;"
    /// Body text sits two points above the system Body text style (13pt on
    /// macOS) for comfortable reading; the heading scale in the stylesheet steps
    /// through the system title styles (Large Title 26, Title 1 22, Title 2
    /// 17, Title 3 15, Headline 13, Subheadline 11) as em ratios of the body
    /// size, so it scales with this value.
    static let bodyFontSize: CGFloat = 15
    /// Keep `sourceLineHeight` a whole pixel: at 1x the editor snaps each
    /// line box to the pixel grid, so a fractional line drifts from the reader.
    static let bodyLineHeight: CGFloat = 1.6
    static let pagePaddingTop: CGFloat = 32
    /// App-only breathing room for floating controls, shared by read/edit
    /// pages. It scrolls with the document, leaving the scroll track full-height.
    static var appPageTopClearance: CGFloat {
        // 8pt above the 28pt pills, then 2pt before the document. The
        // normal page padding already supplies part of that total.
        if #available(macOS 26.0, *) { return 8 + 28 + 2 - pagePaddingTop }
        return 0
    }
    static let pagePaddingHorizontal: CGFloat = 40
    static let pagePaddingBottom: CGFloat = 48
    static let sourceLineHeight = bodyFontSize * bodyLineHeight

    /// Preview-style PDFs opt out of the paper-specific restyling below so the
    /// print pipeline paginates the same read-only page shown on screen.
    static let previewPrintClass = "md-preview-print-fidelity"

    /// Preview-style PDF export keeps the column width and colors, with margins
    /// on every page. Oversized tables are fitted before printing.
    static let previewPrintOverrideCSS = """
    /* The body is the column here and has no padding to lend, so the article
       keeps the full width for the table fit that runs before printing. */
    html.\(previewPrintClass) { --mdp-inline-slack: 0px; }
    html.\(previewPrintClass) body {
        box-sizing: border-box;
        width: \(contentColumnWidth)px;
        padding: 0;
    }
    html.\(previewPrintClass) article.markdown-body {
        display: block;
    }
    @media print {
        @page {
            margin: \(Int(pagePaddingTop))px \(Int(pagePaddingHorizontal))px \(Int(pagePaddingBottom))px;
        }
        html.\(previewPrintClass),
        html.\(previewPrintClass) body {
            background: Canvas;
        }
        /* The figure clips an absolutely-positioned stage, so a page break
           through it discards everything past the break. */
        html.\(previewPrintClass) .mermaid-figure {
            break-inside: avoid;
        }
    }
    """

    /// Body size, in points, used by the print stylesheet when the app hasn't
    /// injected an explicit choice. CSS `pt` reaches paper 1:1, so this is the
    /// literal printed size at 100% scale. The on-screen 15px body would print at 11.25pt,
    /// small for paper, so the print default stays at 12pt.
    static let defaultPrintPointSize = 12

    /// Printed page box. WKWebView ignores `NSPrintInfo`'s margins and falls
    /// back to its own 1in default, so these are the only knob. The top is
    /// deliberately smaller than the sides: the first line of every page adds
    /// roughly 20pt of its own leading above the glyphs, so equal margins make
    /// the top read as a much deeper gap than the sides.
    static let printPageMarginTopPoints: CGFloat = 36
    static let printPageMarginSidePoints: CGFloat = 54
    static let printPageMarginBottomPoints: CGFloat = 43.2

    // Block margin-top tokens. The editor bundle receives these through
    // MDEditor.create's `spacing` option so both surfaces space blocks
    // identically — change them here, never in entry-cm.js.
    static let paragraphSpacing = bodyFontSize * 0.8
    /// Height of the final blank line in a run of authored blanks. A single
    /// blank between paragraphs then reads as blankLineGap + paragraphSpacing
    /// (≈16px), matching the paragraph rhythm of other Markdown renderers,
    /// while every additional authored blank still grows the gap by a full
    /// source line.
    static let blankLineGap: CGFloat = 4
    static let quoteSpacing = bodyFontSize * 1.2
    static let mathSpacing = bodyFontSize * 1.2  // .math-display (1.2em)
    static let largeBlockSpacing = bodyFontSize * 1.6  // alerts, tables, mermaid
    /// hr margin-top only. The rule carries no margin-bottom: the following
    /// block's own margin-top provides the space below, so the gaps above and
    /// below a rule both equal the paragraph gap (blankLineGap + this).
    static let hrSpacing = bodyFontSize * 0.8
    static let listItemSpacing = bodyFontSize * 0.2

    struct RenderedHTML: Sendable {
        let html: String
        let articleHTML: String
        /// The Markdown the article was rendered from; the page keeps it for
        /// copy-as-source and body swaps pass it along with the article.
        let markdown: String
        let containsMath: Bool
        let containsMermaid: Bool
        let containsCode: Bool
        /// The page carries `releaseNotesCSS`; only such a page can take a
        /// release-notes article in place, and the other way round.
        let isReleaseNotes: Bool
    }

    static func makeHTML(from markdown: String,
                         allowsScroll: Bool = false,
                         assetBaseHref: String? = nil,
                         vendorLoading: VendorLoading = .inline,
                         colorScheme: ColorScheme? = nil,
                         documentFont: DocumentFontSetting = .current,
                         readerLayout: ReaderLayoutSetting = .current,
                         strictLineBreaks: Bool = StrictLineBreaksSetting.current,
                         textAlignment: TextAlignmentSetting = .current) -> String {
        render(markdown: markdown,
               allowsScroll: allowsScroll,
               assetBaseHref: assetBaseHref,
               vendorLoading: vendorLoading,
               colorScheme: colorScheme,
               documentFont: documentFont,
               readerLayout: readerLayout,
               strictLineBreaks: strictLineBreaks,
               textAlignment: textAlignment).html
    }

    /// The page scrolls in the root, so a wide table or formula scrolls
    /// sideways inside the article. Exported to the share viewer by
    /// ShareViewerKitTests.
    static let scrollOverrideCSS = """
    html { overflow-x: hidden !important; overflow-y: auto !important; overscroll-behavior-x: none; }
    body { overflow: visible !important; }
    /* Keep vertical gestures on the page: overflow-x:auto otherwise makes
       overflow-y:auto, and even 1px of article overflow can swallow a wheel gesture. */
    article.markdown-body { overflow-x: auto; overflow-y: hidden; overscroll-behavior-x: contain; overflow-wrap: anywhere; }
    article.markdown-body table { overflow-wrap: normal; }
    """

    /// WebKit does not reserve room for the cloned end padding of an inline
    /// box that wraps (inline code, highlights), so the first fragment can
    /// end a few pixels past its line. The article is the sideways scroller,
    /// so that overshoot made the whole page scroll left and right. With this
    /// slack the article takes a strip of the page padding as its own
    /// padding (see the stylesheet), and the overshoot lands inside the
    /// article instead of in its scrollable overflow. The largest overshoot
    /// is inline code in an h1: 0.3em of padding at a 2em font size, plus the
    /// border. Never more than the page padding, so the text column does not
    /// move. Screen only: print sets its own page box.
    static let inlineOverflowSlackCSS = """
    @media screen {
        :root { --mdp-inline-slack: min(0.7em, var(--mdp-page-padding, \(pagePaddingHorizontal)px)); }
    }
    """

    static func render(markdown: String,
                       allowsScroll: Bool = false,
                       assetBaseHref: String? = nil,
                       vendorLoading: VendorLoading = .inline,
                       contentWidth: ContentWidth = .centered,
                       colorScheme: ColorScheme? = nil,
                       themeOverrides: ThemeOverrides? = nil,
                       documentFont: DocumentFontSetting = .current,
                       readerLayout: ReaderLayoutSetting = .current,
                       strictLineBreaks: Bool = StrictLineBreaksSetting.current,
                       textAlignment: TextAlignmentSetting = .current,
                       warmup: Bool = false,
                       preloadsMathAndCode: Bool = false,
                       pageTopClearance: CGFloat = 0,
                       chromeZoom: CGFloat = 1,
                       highlightsCode: Bool = true) -> RenderedHTML {
        let frontmatter = MarkdownFrontmatter.split(markdown)
        let body = frontmatter.body
        let sourceLineOffset: Int
        if frontmatter.raw != nil,
           let bodyRange = markdown.range(of: body, options: .backwards) {
            sourceLineOffset = markdown[..<bodyRange.lowerBound].count(where: \.isNewline)
        } else {
            sourceLineOffset = 0
        }
        let footnotes = extractFootnotes(from: body)
        let math = extractMath(from: footnotes.markdown)
        let formatted = EscapingHTMLFormatter.format(
            math.processedMarkdown,
            sourceLineOffset: sourceLineOffset,
            sourceMarkdown: body,
            highlightsCode: highlightsCode,
            strictLineBreaks: strictLineBreaks
        )
        let mermaidResult = renderMermaidBlocks(in: formatted)
        let mathResult = renderMathBlocks(in: mermaidResult.html, with: math)
        let footnoteReferenceHTML = renderFootnoteReferences(in: mathResult.html, with: footnotes)
        let footnoteDefinitions = renderFootnoteDefinitions(
            footnotes,
            sourceLineOffset: sourceLineOffset,
            strictLineBreaks: strictLineBreaks
        )
        let headingsHTML = injectHeadingIDs(in: footnoteReferenceHTML + footnoteDefinitions.html)
        // Direction inference scans every rendered block. Most documents
        // contain no RTL text, so avoid walking the much larger generated
        // HTML unless the Markdown could produce an RTL first character.
        let renderedBodyHTML = sourceMayNeedRTLDirection(body)
            ? injectRTLDirection(in: headingsHTML)
            : headingsHTML
        let frontmatterHTML: String
        if let raw = frontmatter.raw,
           let format = frontmatter.format {
            frontmatterHTML = renderFrontmatter(
                raw,
                format: format,
                sourceEndLine: sourceLineOffset
            )
        } else {
            frontmatterHTML = ""
        }
        let bodyHTML = frontmatterHTML + renderedBodyHTML
        // A preloading page carries the math and code renderers before it
        // has content, so later documents that need them can reuse it.
        let containsMath = preloadsMathAndCode
            || mathResult.containsMath || footnoteDefinitions.containsMath
        let containsMermaid = mermaidResult.containsMermaid || footnoteDefinitions.containsMermaid
        let containsCode = preloadsMathAndCode || detectHighlightableCode(in: bodyHTML)
        let scrollOverride = allowsScroll ? "<style>\n\(scrollOverrideCSS)\n\(inlineOverflowSlackCSS)\n</style>" : ""
        let contentWidthOverride: String
        switch contentWidth {
        case .centered:
            contentWidthOverride = ""
        case .hostCentered:
            contentWidthOverride = """
            <style>
            article.markdown-body { margin-left: 0; }
            </style>
            """
        case .full:
            contentWidthOverride = """
            <style>
            article.markdown-body { max-width: none; }
            </style>
            """
        }
        // Headings inherit the family deliberately: the heading scale is a
        // ratio off the body em, tuned against one x-height, so keeping system
        // headings over a serif body would silently change how big each step
        // looks. Code keeps its own face and takes only a size correction.
        let documentFontOverride = """
        <style>
        :root {
            --mdp-doc-font: \(documentFont.fontFamily);
            --mdp-code-font-size: \(documentFont.codeFontSize);
        }
        </style>
        """
        // Always emitted, possibly empty, and last of the style blocks: a
        // live rewrite has a stable element to target and wins the cascade
        // against the blocks above it.
        let readerLayoutBlock = """
        <style id="\(readerLayoutStyleElementID)">\(readerLayout.pageCSS)</style>
        """

        // The href may carry a real folder path (percent-encoded, but `&`
        // and `'` survive URL path encoding) — escape it for the attribute.
        let baseTag = assetBaseHref.map {
            let escaped = $0
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "\"", with: "&quot;")
            return "<base href=\"\(escaped)\">"
        } ?? ""
        let sanitizerBlock = dompurifyBlock
        let morphBlock = morphdomBlock
        let mathBlock = containsMath ? katexHead(mode: vendorLoading) : VendorEmission()
        let mermaidBlock = containsMermaid ? mermaidScript(mode: vendorLoading) : VendorEmission()
        let highlightBlock = containsCode ? highlightHead(mode: vendorLoading) : VendorEmission()
        // Inline documents populate the article as soon as its <template> has
        // parsed — before the body-end vendor bundles below it — so the text
        // is paintable while the parser is still working through the JS. The
        // vendor init IIFEs still see readyState 'loading' at body-end and
        // keep their DOMContentLoaded wiring; `populateFromTemplate` removes
        // the template, so the later `start()` populate is a no-op. Under
        // `.lazy` every emission's body is empty and the populate hook is
        // skipped, keeping the app-path body unchanged.
        let earlyPopulate = vendorLoading == .inline
            ? "<script>window.MdPreview && MdPreview.populateNow && MdPreview.populateNow();</script>"
            : ""
        let bodyParts = [earlyPopulate, mathBlock.body, mermaidBlock.body, highlightBlock.body]
            .filter { !$0.isEmpty }
        let bodyScripts = bodyParts.isEmpty ? "" : "\n" + bodyParts.joined(separator: "\n")
        // Warmup keeps the article in layout (so the diagram IntersectionObserver
        // still fires and the renderer actually executes) but invisible —
        // otherwise the synthetic diagram flashes on screen before the first
        // real document arrives. `MdPreview.update` clears the inline style.
        let articleStyle = warmup
            ? " style=\"opacity:0;pointer-events:none\""
            : ""
        let warmupAttr = warmup ? " data-warmup=\"1\"" : ""
        // Article body is delivered inside an inert <template> element rather
        // than inlined into <article>. WebKit parses <template> contents into
        // a DocumentFragment with a separate owner document — scripts don't
        // execute, images don't fetch, and event-handler attributes never fire.
        // The bootstrap then reads template.innerHTML, runs it through
        // DOMPurify, and assigns the sanitized result to article.innerHTML.
        //
        // That inertness lasts exactly as long as the element does, so a
        // document must not be able to close it early. Raw HTML reaches here
        // unescaped, and end tags are case-insensitive: matching only the
        // lowercase spelling let `</TEMPLATE>` terminate the element, putting
        // everything after it straight into the live document, where the
        // parser fires event-handler attributes before the sanitizer has seen
        // them. Match the terminator the way the HTML parser does.
        let safeBody = bodyHTML.replacingOccurrences(
            of: "</template",
            with: "<\\/template",
            options: [.caseInsensitive]
        )
        // The Markdown source rides along for copy-as-source. Every `<` is
        // escaped inside the string literal, so a fence containing
        // `</script>` cannot end the element, and Quick Look's HTML rewrites
        // cannot mistake raw `<img>` or `<a>` in the source for page markup.
        let sourceBlock = warmup ? "" : """
        <script>window.MdPreview = window.MdPreview || {}; window.MdPreview.source = \(javaScriptStringLiteral(markdown).replacingOccurrences(of: "<", with: "\\u003C"));</script>
        """
        let colorSchemeAttribute = colorScheme.map {
            " data-mdp-color-scheme=\"\($0.rawValue)\""
        } ?? ""
        // Always emitted (possibly empty) so a live theme edit has a stable
        // element to rewrite instead of creating one per page variant.
        let themeStyleBlock =
            "<style id=\"\(themeStyleElementID)\">\(themeOverrides?.css ?? "")</style>"
        // Only the app's release notes start with the marker; other pages skip
        // the rules, and the :has() matching they would cost.
        let isReleaseNotes = body.hasPrefix(releaseNotesMarker)
        let releaseNotesStyleBlock = isReleaseNotes ? "<style>\(releaseNotesCSS)</style>" : ""
        let html = """
        <!DOCTYPE html>
        <html\(colorSchemeAttribute)>
        <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        \(baseTag)
        <style>\(stylesheet)</style>
        \(releaseNotesStyleBlock)
        <style>:root { --mdp-page-top-clearance: \(pageTopClearance)px; --mdp-chrome-zoom: \(chromeZoom); }</style>
        \(themeStyleBlock)
        \(scrollOverride)
        \(contentWidthOverride)
        \(documentFontOverride)
        \(readerLayoutBlock)
        \(textAlignment.styleBlock)
        \(sanitizerBlock)
        \(morphBlock)
        \(hostBridgeScript)
        \(sourceBlock)
        \(mathBlock.head)
        \(mermaidBlock.head)
        \(highlightBlock.head)
        </head>
        <body>
        <article class="markdown-body"\(warmupAttr)\(articleStyle)></article>
        <template id="md-article-source">\(safeBody)</template>\(bodyScripts)
        </body>
        </html>
        """
        return RenderedHTML(
            html: html,
            articleHTML: bodyHTML,
            markdown: markdown,
            containsMath: containsMath,
            containsMermaid: containsMermaid,
            containsCode: containsCode,
            isReleaseNotes: isReleaseNotes
        )
    }

    private static let headingTagRegex: NSRegularExpression = {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: "<h([1-6])([^>]*)>")
    }()

    private static func injectHeadingIDs(in html: String) -> String {
        let nsHtml = html as NSString
        let matches = headingTagRegex.matches(
            in: html,
            range: NSRange(location: 0, length: nsHtml.length)
        )
        guard !matches.isEmpty else { return html }

        var result = ""
        result.reserveCapacity(html.count + matches.count * 24)
        var cursor = 0

        for (index, match) in matches.enumerated() {
            let level = nsHtml.substring(with: match.range(at: 1))
            let attributes = nsHtml.substring(with: match.range(at: 2))
            let prefix = nsHtml.substring(with: NSRange(
                location: cursor,
                length: match.range.location - cursor
            ))
            result += prefix
            result += "<h\(level)\(attributes) id=\"md-heading-\(index)\">"
            cursor = match.range.location + match.range.length
        }
        result += nsHtml.substring(from: cursor)
        return result
    }


}
