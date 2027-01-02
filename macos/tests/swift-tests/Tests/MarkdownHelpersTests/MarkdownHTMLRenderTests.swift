import WebKit
import XCTest
@testable import MarkdownHelpers

final class MarkdownHTMLRenderTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        TestVendor.installHighlighterGrammar()
    }

    func testTableCellsBreakCJKPhrasesAcrossInlineFormatting() {
        let html = MarkdownHTML.render(markdown: "| A |\n| --- |\n| 第一句，**第二句**（第三句）`代码` |\n", vendorLoading: .lazy).html
        XCTAssertTrue(html.contains("第一句，<strong><wbr>第二句</strong><wbr>（第三句）<code>代码</code>"), html)
        // Paragraph text keeps its original markup.
        XCTAssertTrue(MarkdownHTML.render(markdown: "第一句，**第二句**", vendorLoading: .lazy).html.contains("第一句，<strong>第二句</strong>"))
    }

    func testLocalMarkdownImagesRemainReadOnlyInPreview() {
        let rendered = MarkdownHTML.render(
            markdown: "![1](notes-pictures/1.png)",
            assetBaseHref: "md-asset:///Users/me/notes/",
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.contains("<img src=\"notes-pictures/1.png\""))
        XCTAssertTrue(rendered.html.contains("<base href=\"md-asset:///Users/me/notes/\">"))
        XCTAssertFalse(rendered.html.contains("kind: 'imageClick'"))
    }

    func testYamlFrontmatterRendersAsTableBeforeDocumentBody() {
        let rendered = MarkdownHTML.render(
            markdown: """
            ---
            name: build-validator
            description: Validate R&D < 5 & ship safely.
            ---
            You are a **build validator**.
            """,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.hasPrefix("<section class=\"md-frontmatter\""))
        XCTAssertTrue(rendered.articleHTML.contains(
            "data-source-line=\"1\" data-source-start=\"1\" data-source-end=\"4\""
        ))
        XCTAssertTrue(rendered.articleHTML.contains(
            "<tr><th scope=\"row\" dir=\"auto\">name</th><td dir=\"auto\">build-validator</td></tr>"
        ))
        XCTAssertTrue(rendered.articleHTML.contains(
            "<td dir=\"auto\">Validate R&amp;D &lt; 5 &amp; ship safely.</td>"
        ))
        XCTAssertTrue(rendered.articleHTML.contains(
            "<p data-source-line=\"5\" data-source-start=\"5\" data-source-end=\"5\">You are a <strong>build validator</strong>.</p>"
        ))
    }

    func testFrontmatterListValuesRenderAsPillsAndScalarsUnquote() {
        let rendered = MarkdownHTML.render(
            markdown: """
            ---
            name: "openai-docs"
            category: core features
            tags:
              - links
              - "second tag"
            empty:
            ---
            Body.
            """,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.contains(
            "<tr><th scope=\"row\" dir=\"auto\">name</th><td dir=\"auto\">openai-docs</td></tr>"
        ))
        XCTAssertTrue(rendered.articleHTML.contains(
            "<td dir=\"auto\"><span class=\"md-fm-pill\" dir=\"auto\">links</span>"
            + "<span class=\"md-fm-pill\" dir=\"auto\">second tag</span></td>"
        ))
        XCTAssertTrue(rendered.articleHTML.contains(
            "<tr><th scope=\"row\" dir=\"auto\">empty</th>"
            + "<td dir=\"auto\"><span class=\"md-fm-empty\" aria-hidden=\"true\"></span></td></tr>"
        ))
    }

    func testTomlFrontmatterRendersAsTable() {
        let rendered = MarkdownHTML.render(
            markdown: """
            +++
            title = "Draft"
            tags = ["markdown", "frontmatter"]
            +++
            Body.
            """,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.hasPrefix("<section class=\"md-frontmatter\""))
        XCTAssertTrue(rendered.articleHTML.contains(
            "<tr><th scope=\"row\" dir=\"auto\">title</th><td dir=\"auto\">Draft</td></tr>"
        ))
        XCTAssertTrue(rendered.articleHTML.contains(
            "<span class=\"md-fm-pill\" dir=\"auto\">markdown</span>"
            + "<span class=\"md-fm-pill\" dir=\"auto\">frontmatter</span>"
        ))
    }

    func testDocumentWithoutFrontmatterDoesNotRenderFrontmatterTable() {
        let rendered = MarkdownHTML.render(
            markdown: "# Plain document",
            vendorLoading: .lazy
        )

        XCTAssertFalse(rendered.articleHTML.contains("md-frontmatter"))
    }

    func testObsidianHighlightRendersInPreviewWithDedicatedStyling() {
        let rendered = MarkdownHTML.render(
            markdown: "==Highlighted **text**==",
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.contains(
            "<mark class=\"md-highlight\">Highlighted <strong>text</strong></mark>"
        ))
        XCTAssertTrue(rendered.html.contains("mark.md-highlight"))
    }

    func testContentWidthModesEmitExpectedArticleOverrides() {
        let centered = MarkdownHTML.render(
            markdown: "# Doc", vendorLoading: .lazy, contentWidth: .centered)
        XCTAssertFalse(centered.html.contains("article.markdown-body { margin-left: 0; }"))
        XCTAssertFalse(centered.html.contains("article.markdown-body { max-width: none; }"))

        // The app centers the column by positioning the web view, so the
        // article must stay glued to the leading gutter instead of
        // re-centering when the web view's trailing edge tracks the window.
        let hostCentered = MarkdownHTML.render(
            markdown: "# Doc", vendorLoading: .lazy, contentWidth: .hostCentered)
        XCTAssertTrue(hostCentered.html.contains("article.markdown-body { margin-left: 0; }"))

        let full = MarkdownHTML.render(
            markdown: "# Doc", vendorLoading: .lazy, contentWidth: .full)
        XCTAssertTrue(full.html.contains("article.markdown-body { max-width: none; }"))
    }

    func testThemeOverridesEmitSanitizedCodeBackgroundRules() {
        let overrides = MarkdownHTML.ThemeOverrides(
            lightCodeBackground: "#ABCDEF",
            darkCodeBackground: "#123456"
        )
        let rendered = MarkdownHTML.render(
            markdown: "# Doc", vendorLoading: .lazy, themeOverrides: overrides)
        XCTAssertTrue(rendered.html.contains(
            "<style id=\"\(MarkdownHTML.themeStyleElementID)\">"))
        XCTAssertTrue(rendered.html.contains(
            ":root { --code-bg: #ABCDEF; \(MarkdownHTML.codeBlockFillVariable): #ABCDEF; }"))
        XCTAssertTrue(rendered.html.contains(
            ":root[data-mdp-color-scheme=\"dark\"] { --code-bg: #123456; \(MarkdownHTML.codeBlockFillVariable): #123456; }"))

        // Without overrides the element is still emitted (empty) so a live
        // theme edit has a stable node to rewrite.
        let plain = MarkdownHTML.render(markdown: "# Doc", vendorLoading: .lazy)
        XCTAssertTrue(plain.html.contains(
            "<style id=\"\(MarkdownHTML.themeStyleElementID)\"></style>"))
    }

    func testThemeOverridesEmitTextColorRules() {
        let overrides = MarkdownHTML.ThemeOverrides(
            lightText: "#101010",
            darkText: "#EFEFEF"
        )
        let rendered = MarkdownHTML.render(
            markdown: "# Doc", vendorLoading: .lazy, themeOverrides: overrides)
        XCTAssertTrue(rendered.html.contains(":root { --text: #101010; }"))
        XCTAssertTrue(rendered.html.contains(
            ":root[data-mdp-color-scheme=\"dark\"] { --text: #EFEFEF; }"))
        // The dark value also covers the system-dark media bucket.
        XCTAssertTrue(rendered.html.contains(
            ":root:not([data-mdp-color-scheme=\"light\"]) { --text: #EFEFEF; }"))
    }

    func testThemeOverridesRejectNonHexValues() {
        XCTAssertEqual(MarkdownHTML.ThemeOverrides.sanitizedHexColor("#A1B2C3"), "#A1B2C3")
        XCTAssertEqual(MarkdownHTML.ThemeOverrides.sanitizedHexColor("#A1B2C3D4"), "#A1B2C3D4")
        XCTAssertNil(MarkdownHTML.ThemeOverrides.sanitizedHexColor(nil))
        XCTAssertNil(MarkdownHTML.ThemeOverrides.sanitizedHexColor("#FFF"))
        XCTAssertNil(MarkdownHTML.ThemeOverrides.sanitizedHexColor("red"))
        XCTAssertNil(MarkdownHTML.ThemeOverrides.sanitizedHexColor(
            "#FFFFFF; } </style><script>alert(1)</script>"))

        // A malicious stored value never reaches the emitted page.
        let hostile = MarkdownHTML.ThemeOverrides(
            lightCodeBackground: "#FFFFFF}</style><script>alert(1)</script>",
            darkCodeBackground: nil
        )
        XCTAssertEqual(hostile.css, "")
    }

    func testReadModeLeavesSelectionPaintingToWebKit() {
        let rendered = MarkdownHTML.render(
            markdown: "Select this text.",
            vendorLoading: .lazy
        )
        let styleBlocks = rendered.html
            .components(separatedBy: "<style>")
            .dropFirst()
            .compactMap { $0.components(separatedBy: "</style>").first }
        let stylesheet = styleBlocks.joined(separator: "\n").lowercased()
        let nonSelectableRules = stylesheet
            .components(separatedBy: "}")
            .filter { $0.contains("user-select: none") }

        XCTAssertFalse(stylesheet.contains("::selection"))
        XCTAssertFalse(stylesheet.contains("::-webkit-selection"))
        XCTAssertFalse(stylesheet.contains("::-moz-selection"))
        // Code UI is not document text. The generated language label and
        // card header may opt out, and so may the page while a table column
        // is being dragged, but the Markdown content must not.
        let allowedSelectors = ["pre[data-code-language]::before", ".md-code-header",
                                "html.mdp-column-resizing"]
        XCTAssertEqual(nonSelectableRules.count, allowedSelectors.count)
        for selector in allowedSelectors {
            XCTAssertTrue(nonSelectableRules.contains { $0.contains(selector) }, selector)
        }
    }

    func testTypographyFollowsTheSystemTextStyles() {
        XCTAssertEqual(MarkdownHTML.bodyFontSize, 15)
        // At 1x the editor snaps line boxes to whole pixels; a fractional
        // body line would drift from the reader line by line.
        XCTAssertEqual(MarkdownHTML.sourceLineHeight, MarkdownHTML.sourceLineHeight.rounded())
        let css = MarkdownHTML.stylesheet
        XCTAssertTrue(css.contains(MarkdownHTML.textColorCSS))
        XCTAssertTrue(css.contains("--secondary: -apple-system-secondary-label;"))
        XCTAssertTrue(css.contains("--grid: -apple-system-separator;"))
        XCTAssertTrue(css.contains("--accent: var(--link);"))
        XCTAssertTrue(css.contains("h1 { font-size: 2em; }"))
        XCTAssertTrue(css.contains("h6 { font-size: 0.846em; }"))
        // The highlighting palette is declared once and consumed by class rules.
        XCTAssertTrue(css.contains("--hl-keyword:"))
        XCTAssertTrue(MarkdownHTML.highlightThemeCSS.contains(".hljs-keyword"))
        XCTAssertTrue(MarkdownHTML.highlightThemeCSS.contains("var(--hl-keyword)"))
        XCTAssertFalse(MarkdownHTML.highlightThemeCSS.contains("#"))
    }

    func testCodeCopyButtonFallsBackToQuickLookPasteboardHandler() {
        // Quick Look has no `mdPreviewHost` bridge and its sandbox rejects
        // `navigator.clipboard`, so the copy button must reach the extension's
        // dedicated pasteboard handler before giving up.
        let html = MarkdownHTML.render(markdown: "```sh\nls\n```", vendorLoading: .lazy)
        XCTAssertTrue(html.html.contains("messageHandlers?.mdPreviewCopyCode"))
        XCTAssertTrue(html.html.contains("document.execCommand('copy')"))
    }

    func testBlockquoteUsesItsContentDirectionForLogicalBorder() {
        let rtl = MarkdownHTML.render(
            markdown: "> هذا اقتباس بالعربية.",
            vendorLoading: .lazy
        )
        let ltr = MarkdownHTML.render(
            markdown: "> An English blockquote.",
            vendorLoading: .lazy
        )

        XCTAssertTrue(rtl.articleHTML.contains(
            #"<blockquote data-source-line="1" data-source-start="1" data-source-end="1" dir="rtl">"#
        ))
        XCTAssertFalse(ltr.articleHTML.contains(
            #"<blockquote data-source-line="1" data-source-start="1" data-source-end="1" dir="rtl">"#
        ))
        XCTAssertTrue(rtl.html.contains(
            "border-inline-start: 4px solid var(--quote-border);"
        ))
    }

    func testRTLDirectionRecognizesHebrewAndNumericCharacterReferences() {
        let samples = [
            "שלום עולם.",
            "&#1513;&#1500;&#1493;&#1501;",
            "&#x05E9;&#x05DC;&#x05D5;&#x05DD;",
            "&#X05E9;&#X05DC;&#X05D5;&#X05DD;",
        ]

        for markdown in samples {
            let rendered = MarkdownHTML.render(
                markdown: markdown,
                vendorLoading: .lazy
            )

            XCTAssertTrue(
                rendered.articleHTML.contains(#" dir="rtl">"#),
                "Expected RTL direction for \(markdown)"
            )
        }
    }

    func testReadOnlyRenderingPreservesEveryBlankSourceLine() {
        let rendered = MarkdownHTML.render(
            markdown: "First paragraph.\n\n\n## Heading\n\nSecond paragraph.",
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.contains(
            "<div class=\"md-source-blank-line\" aria-hidden=\"true\"></div>\n<div class=\"md-source-blank-line\" aria-hidden=\"true\"></div>\n<h2 data-source-line=\"4\""
        ))
        XCTAssertTrue(rendered.articleHTML.contains(
            "<div class=\"md-source-blank-line\" aria-hidden=\"true\"></div>\n<p data-source-line=\"6\""
        ))
        XCTAssertEqual(
            rendered.articleHTML.components(separatedBy: "md-source-blank-line").count - 1,
            3
        )
        XCTAssertTrue(rendered.html.contains(".md-source-blank-line {"))
        XCTAssertTrue(rendered.html.contains("height: 4.0px;"))
        XCTAssertTrue(rendered.html.contains(".md-source-blank-line:has(+ .md-source-blank-line)"))
        XCTAssertTrue(rendered.html.contains("height: \(MarkdownHTML.sourceLineHeight)px;"))
        XCTAssertFalse(rendered.html.contains(".md-source-blank-line + *"))
        XCTAssertTrue(rendered.html.contains(".md-source-blank-line + h3,"))
        XCTAssertTrue(rendered.html.contains("margin-top: \(MarkdownHTML.sourceLineHeight)px;"))
    }

    func testListsAndDecoratedCodeBlocksOwnTheirOuterSpacing() {
        let rendered = MarkdownHTML.render(
            markdown: "## Heading\n\n- First\n- Second\n\n```sh\necho hello\n```",
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.html.contains("li:first-child { margin-top: 0; }"))
        XCTAssertTrue(rendered.html.contains("ul { list-style: none; }"))
        XCTAssertTrue(rendered.html.contains(".md-code-wrap > pre { margin: 0;"))
        XCTAssertTrue(rendered.html.contains(".md-code-wrap {"))
        XCTAssertTrue(rendered.html.contains("margin: \(MarkdownHTML.paragraphSpacing)px 0 0;"))
    }

    /// The native page's code block fill: the bytes the web page shows.
    func testCodeBlockFillMatchesTheWebPageBytes() {
        typealias C = MarkdownHTML.SRGBColor
        func gray(_ byte: Double, alpha: Double = 1) -> C { C(red: byte / 255, green: byte / 255, blue: byte / 255, alpha: alpha) }
        // The light default: black text, #f9f9f9 code, white page.
        XCTAssertEqual(MarkdownHTML.codeBlockFill(text: gray(0), code: gray(0xf9), themeCode: nil, page: gray(255)),
                       MarkdownHTML.RGBBytes(red: 0xF5, green: 0xF5, blue: 0xF5))
        // The dark default: the label color (white at 0.85), #262626 code,
        // the #1C1C1C page.
        XCTAssertEqual(MarkdownHTML.codeBlockFill(text: gray(255, alpha: 0.85), code: gray(0x26), themeCode: nil,
                                                  page: gray(0x1C)),
                       MarkdownHTML.RGBBytes(red: 0x25, green: 0x25, blue: 0x25))
        // A theme's code color: that color, whatever the text.
        let midnightCode = C(red: 0x31 / 255.0, green: 0x33 / 255.0, blue: 0x43 / 255.0)
        XCTAssertEqual(MarkdownHTML.codeBlockFill(text: gray(255), code: midnightCode, themeCode: midnightCode,
                                                  page: C(red: 0x36 / 255.0, green: 0x38 / 255.0, blue: 0x46 / 255.0)),
                       MarkdownHTML.RGBBytes(red: 0x31, green: 0x33, blue: 0x43))
    }

    func testInlineTabsRemainVisibleInReadMode() {
        let rendered = MarkdownHTML.render(
            markdown: "Plain \tparagraph.",
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.contains(
            "Plain <span class=\"md-inline-tab\" aria-hidden=\"true\">&#9;</span>paragraph."
        ))
        XCTAssertTrue(rendered.html.contains(".md-inline-tab {"))
        XCTAssertTrue(rendered.html.contains("tab-size: 4;"))
    }

    func testDeepAuthoredListIndentationRemainsVisibleInReadMode() {
        let source = """
        - Parent
            - Child
                    - Deep bullet
                    1. Deep ordered
                    - [x] Deep task
        """
        let articleHTML = EscapingHTMLFormatter.format(
            source,
            sourceMarkdown: source
        )

        XCTAssertEqual(
            articleHTML.components(separatedBy: "class=\"md-source-list-line\"").count - 1,
            3
        )
        XCTAssertEqual(
            articleHTML.components(separatedBy: "class=\"md-source-list-indent-step\"").count - 1,
            6
        )
        XCTAssertTrue(articleHTML.contains(
            "<span class=\"md-source-list-marker\" aria-hidden=\"true\">•</span>Deep bullet"
        ))
        XCTAssertTrue(articleHTML.contains(
            "<span class=\"md-source-list-marker\" aria-hidden=\"true\">1.</span>Deep ordered"
        ))
        XCTAssertTrue(articleHTML.contains(
            "class=\"task-list-item-checkbox\" disabled=\"\" checked=\"\""
        ))
        XCTAssertTrue(articleHTML.contains(" /></span>Deep task"))
        XCTAssertFalse(articleHTML.contains("<br />\n- Deep bullet"))

        let rendered = MarkdownHTML.makeHTML(from: source)
        XCTAssertTrue(rendered.contains(".md-source-list-indent-step {"))
        XCTAssertTrue(rendered.contains(".md-source-list-line {"))
        XCTAssertTrue(rendered.contains(
            "padding-inline-start: var(--mdp-list-indent);"
        ))
    }

    func testStandaloneListLikeIndentedCodeRemainsCodeInReadMode() {
        let source = "    - literal code output"
        let articleHTML = EscapingHTMLFormatter.format(
            source,
            sourceMarkdown: source
        )

        XCTAssertTrue(articleHTML.contains("<pre"))
        XCTAssertTrue(articleHTML.contains("- literal code output"))
        XCTAssertFalse(articleHTML.contains("md-source-list-line"))
    }

    func testMermaidPostProcessingAcceptsSourceMappedPreTag() {
        let rendered = MarkdownHTML.render(
            markdown: """
            ```mermaid
            flowchart LR
                A --> B
            ```
            """,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.contains(
            "<figure data-source-line=\"1\" data-source-start=\"1\" data-source-end=\"4\" class=\"mermaid-figure\""
        ))
        XCTAssertFalse(rendered.articleHTML.contains("<code class=\"language-mermaid\""))
    }

    func testExplicitColorSchemeIsExposedToRendererScripts() {
        let light = MarkdownHTML.render(
            markdown: "# Light",
            colorScheme: .light
        )
        let dark = MarkdownHTML.render(
            markdown: "# Dark",
            colorScheme: .dark
        )
        let automatic = MarkdownHTML.render(markdown: "# Automatic")

        XCTAssertTrue(light.html.contains(#"<html data-mdp-color-scheme="light">"#))
        XCTAssertTrue(dark.html.contains(#"<html data-mdp-color-scheme="dark">"#))
        XCTAssertTrue(light.html.contains(#":root[data-mdp-color-scheme="light"]"#))
        XCTAssertTrue(dark.html.contains(#":root[data-mdp-color-scheme="dark"]"#))
        XCTAssertTrue(light.html.contains(#":root:not([data-mdp-color-scheme="light"])"#))
        XCTAssertTrue(light.html.contains("background: Canvas;"))
        XCTAssertTrue(automatic.html.contains("<html>"))
        XCTAssertFalse(automatic.html.contains(#"<html data-mdp-color-scheme="#))
    }

    func testMermaidPopupButtonIsEmitted() {
        let rendered = MarkdownHTML.render(
            markdown: """
            ```mermaid
            flowchart LR
                A --> B
            ```
            """,
            vendorLoading: .lazy
        )

        XCTAssertTrue(
            rendered.articleHTML.contains(
                #"data-mm-act="popup" tabindex="-1" aria-label="Open in Window""#
            ),
            rendered.articleHTML
        )
        XCTAssertTrue(
            rendered.articleHTML.contains(#"class="mermaid-hud-btn mermaid-hud-popup""#),
            rendered.articleHTML
        )
        XCTAssertTrue(
            rendered.articleHTML.contains(#"class="mermaid-hud-group mermaid-hud-zoom""#),
            rendered.articleHTML
        )
        XCTAssertTrue(
            rendered.articleHTML.contains(#"class="mermaid-hud-group mermaid-hud-actions""#),
            rendered.articleHTML
        )
        XCTAssertTrue(
            rendered.articleHTML.contains(#"data-mm-act="copy" tabindex="-1" aria-label="Copy" title="Copy"></button>"#),
            rendered.articleHTML
        )
        // Assert the shared production wiring as well as the emitted controls.
        XCTAssertTrue(MarkdownHTML.mermaidInitWiring.contains("kind: 'mermaidPopup'"))
        XCTAssertTrue(MarkdownHTML.mermaidInitWiring.contains("function openPopup"))
        XCTAssertTrue(MarkdownHTML.mermaidInitWiring.contains("case 'popup'"))
        XCTAssertTrue(MarkdownHTML.mermaidInitWiring.contains("openPopup(figure)"))
    }

    func testCodeBlockLayoutMatchesDeferredHighlightingFromFirstPaint() throws {
        let rendered = MarkdownHTML.render(
            markdown: """
            ```swift
            let answer = 42
            ```
            """,
            vendorLoading: .lazy
        )

        let codeRuleStart = try XCTUnwrap(rendered.html.range(of: "pre code {"))
        let codeRuleEnd = try XCTUnwrap(
            rendered.html.range(of: "}", range: codeRuleStart.upperBound..<rendered.html.endIndex)
        )
        let codeRule = rendered.html[codeRuleStart.lowerBound..<codeRuleEnd.upperBound]

        XCTAssertTrue(codeRule.contains("display: block;"))
    }

    func testShellFenceAliasesUseBashReadModeGrammar() {
        for language in ["shell", "sh", "zsh", "console", "bash"] {
            let rendered = MarkdownHTML.render(
                markdown: """
                ```\(language)
                git status --short
                ```
                """,
                vendorLoading: .lazy
            )

            XCTAssertTrue(
                rendered.articleHTML.contains("<code class=\"language-bash\" data-hljs-done=\"1\">"),
                "\(language): \(rendered.articleHTML)"
            )
        }
    }

    func testUntypedCodeBlockKeepsDetectedLanguageInRenderedHTML() {
        for (source, language) in [
            ("const answer = 42", "javascript"),
            ("int main(){\nreturn 0;\n}", "c"),
        ] {
            let rendered = MarkdownHTML.render(
                markdown: "```\n\(source)\n```",
                vendorLoading: .lazy
            )

            // Highlighted at render time, so the page needs no in-page runtime.
            XCTAssertFalse(rendered.containsCode)
            XCTAssertTrue(
                rendered.articleHTML.contains(
                    "<code class=\"language-\(language)\" data-md-detected-language=\"true\" data-hljs-done=\"1\">"
                ),
                rendered.articleHTML
            )
        }
    }

    func testBlockMathKeepsValidWrapperAndSourceLine() {
        let rendered = MarkdownHTML.render(
            markdown: """
            ```math
            E = mc^2
            ```
            """,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.contains(
            "<div data-source-line=\"1\" data-source-start=\"1\" data-source-end=\"3\" class=\"math math-display\">"
        ), rendered.articleHTML)
        XCTAssertFalse(rendered.articleHTML.contains("<p data-source-line=\"1\" data-source-start=\"1\" data-source-end=\"3\"><div"))
    }

    func testQuotedDisplayMathDropsQuoteMarkers() {
        let rendered = MarkdownHTML.render(
            markdown: """
            > $$
            > x = \\sqrt{y}
            > $$
            >
            > After
            """,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.contains(
            "class=\"math math-display\">\nx = \\sqrt{y}\n</div>"
        ), rendered.articleHTML)
        XCTAssertEqual(rendered.articleHTML.components(separatedBy: "<blockquote").count, 2, rendered.articleHTML)
        XCTAssertTrue(rendered.articleHTML.contains("After</p>"), rendered.articleHTML)

        let comparison = MarkdownHTML.render(markdown: "> $$\n> a\n> > b\n> $$", vendorLoading: .lazy)
        XCTAssertTrue(comparison.articleHTML.contains("\na\n&gt; b\n</div>"), comparison.articleHTML)
    }

    func testEscapedDollarDoesNotCloseInlineMath() {
        let rendered = MarkdownHTML.render(
            markdown: #"Prices: $5 and $10. Escaped dollar: \$x$."#,
            vendorLoading: .lazy
        )

        XCTAssertFalse(rendered.articleHTML.contains("math-inline"), rendered.articleHTML)
    }

    func testLatexDelimitersRenderAsMath() {
        let rendered = MarkdownHTML.render(
            markdown: #"""
            Inline \( E=mc^2 \) expression.

            \[
            \begin{equation}
            E=mc^2
            \end{equation}
            \]
            """#,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.containsMath)
        XCTAssertTrue(rendered.articleHTML.contains(
            #"<span class="math math-inline"> E=mc^2 </span>"#
        ), rendered.articleHTML)
        XCTAssertTrue(rendered.articleHTML.contains(
            #"data-source-line="3" data-source-start="3" data-source-end="7" class="math math-display""#
        ), rendered.articleHTML)
        XCTAssertTrue(rendered.articleHTML.contains(
            #"""
            \begin{equation}
            E=mc^2
            \end{equation}
            """#
        ), rendered.articleHTML)
    }

    func testMarkdownEscapedLatexDelimitersRenderAsMath() {
        let rendered = MarkdownHTML.render(
            markdown: #"""
            Inline \\(\frac{\pi}{2}\\) expression.

            \\[\int_0^1 f(t) \mathrm{d}t\\]

            \\[\sum_j \gamma_j^2/d_j\\]
            """#,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.containsMath)
        XCTAssertTrue(rendered.articleHTML.contains(
            #"<span class="math math-inline">\frac{\pi}{2}</span>"#
        ), rendered.articleHTML)
        XCTAssertTrue(rendered.articleHTML.contains(
            #"class="math math-display">\int_0^1 f(t) \mathrm{d}t</div>"#
        ), rendered.articleHTML)
        XCTAssertTrue(rendered.articleHTML.contains(
            #"class="math math-display">\sum_j \gamma_j^2/d_j</div>"#
        ), rendered.articleHTML)
        XCTAssertEqual(
            rendered.articleHTML.components(separatedBy: "class=\"math ").count - 1,
            3
        )
    }

    func testEscapedBracketsInLinkTextRemainLinkText() {
        let rendered = MarkdownHTML.render(
            markdown: #"""
            Citation [\[4\]][source].
            Related [see \[5\] for context](https://example.com/related).

            [source]: https://example.com
            """#,
            vendorLoading: .lazy
        )

        XCTAssertFalse(rendered.containsMath)
        XCTAssertTrue(rendered.articleHTML.contains(
            #"Citation <a href="https://example.com">[4]</a>."#
        ), rendered.articleHTML)
        XCTAssertTrue(rendered.articleHTML.contains(
            #"Related <a href="https://example.com/related">see [5] for context</a>."#
        ), rendered.articleHTML)
        XCTAssertFalse(rendered.articleHTML.contains("class=\"math"))
    }

    func testEscapedCitationBracketsRemainLiteral() {
        let rendered = MarkdownHTML.render(
            markdown: "- Higher requirements.\\[18\\]\\[19\\]\\[3, 4\\]\\[5–7\\]\\[8,\u{00A0}9\\]",
            vendorLoading: .lazy
        )

        XCTAssertFalse(rendered.containsMath, rendered.articleHTML)
        XCTAssertTrue(rendered.articleHTML.contains(
            "Higher requirements.[18][19][3, 4][5–7][8,\u{00A0}9]"
        ), rendered.articleHTML)
    }

    func testEscapedCitationNextToDisplayMathStaysLiteral() {
        let rendered = MarkdownHTML.render(
            markdown: #"""
            Requirements.\[18\] Area is \[x^2\] here.

            \[
            5-3
            \]
            """#,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.contains("Requirements.[18] Area is"), rendered.articleHTML)
        // Inside the sentence the formula is a <span>, so the paragraph stays whole.
        XCTAssertTrue(rendered.articleHTML.contains(#"class="math math-display">x^2</span>"#), rendered.articleHTML)
        XCTAssertTrue(rendered.articleHTML.contains("class=\"math math-display\">\n5-3\n</div>"), rendered.articleHTML)
    }

    func testLiteralMathTokenTextDoesNotIndexPastExtractedMath() {
        let rendered = MarkdownHTML.render(
            markdown: #"\[x\] MdPreviewMathBlock7Token MdPreviewMathInline3Token"#,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.containsMath)
        XCTAssertTrue(rendered.articleHTML.contains("MdPreviewMathBlock7Token MdPreviewMathInline3Token"), rendered.articleHTML)
    }

    func testEscapedLinkBracketsDoNotHideAdjacentDisplayMath() {
        let rendered = MarkdownHTML.render(
            markdown: #"""
            Résumé ✨ [\[4\]][source].

            \[
            x^2
            \]

            [source]: https://example.com
            """#,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.containsMath)
        XCTAssertTrue(rendered.articleHTML.contains(
            #"Résumé ✨ <a href="https://example.com">[4]</a>."#
        ), rendered.articleHTML)
        XCTAssertEqual(
            rendered.articleHTML.components(separatedBy: "class=\"math math-display\"").count - 1,
            1
        )
        XCTAssertTrue(rendered.articleHTML.contains("class=\"math math-display\">\nx^2\n</div>"))
    }

    func testEscapedBracketsInSeparateLinksCannotPairAsDisplayMath() {
        let rendered = MarkdownHTML.render(
            markdown: #"[open \[](https://a.example) prose [close \]](https://b.example)"#,
            vendorLoading: .lazy
        )

        XCTAssertFalse(rendered.containsMath)
        XCTAssertTrue(rendered.articleHTML.contains(
            #"<a href="https://a.example">open [</a> prose <a href="https://b.example">close ]</a>"#
        ), rendered.articleHTML)
        XCTAssertFalse(rendered.articleHTML.contains("class=\"math"))
    }

    func testLatexDelimitersInsideCodeRemainLiteral() {
        let rendered = MarkdownHTML.render(
            markdown: #"""
            `\(inline\)`
            `\\(markdown escaped inline\\)`

            ```latex
            \[
            \frac{a}{b}
            \]

            \\[\sum_i x_i\\]
            ```
            """#,
            vendorLoading: .lazy
        )

        XCTAssertFalse(rendered.containsMath)
        XCTAssertTrue(rendered.articleHTML.contains(#"<code>\(inline\)</code>"#))
        XCTAssertTrue(rendered.articleHTML.contains(#"<code>\\(markdown escaped inline\\)</code>"#))
        XCTAssertTrue(rendered.articleHTML.contains(#"\["#))
        XCTAssertTrue(rendered.articleHTML.contains(#"\\[\sum_i x_i\\]"#))
        XCTAssertFalse(rendered.articleHTML.contains("class=\"math"))
    }

    func testProtectedCodeTokensRestoreInOnePassWithoutChangingContent() {
        let codeSpans = (0..<100)
            .map { "`literal-\($0)-$not-math$`" }
            .joined(separator: " ")
        let rendered = MarkdownHTML.render(
            markdown: "MdPreviewProtectNotAToken \(codeSpans)",
            vendorLoading: .lazy
        )

        XCTAssertFalse(rendered.containsMath)
        XCTAssertTrue(rendered.articleHTML.contains("MdPreviewProtectNotAToken"))
        XCTAssertTrue(rendered.articleHTML.contains("<code>literal-0-$not-math$</code>"))
        XCTAssertTrue(rendered.articleHTML.contains("<code>literal-50-$not-math$</code>"))
        XCTAssertTrue(rendered.articleHTML.contains("<code>literal-99-$not-math$</code>"))
        XCTAssertFalse(rendered.articleHTML.contains("MdPreviewProtect0Token"))
        XCTAssertFalse(rendered.articleHTML.contains("MdPreviewFootnoteProtect0Token"))
    }

    /// The cases that the native renderer's core is tested with too
    /// (`markdown-core/src/document/footnote_cases.json`): the footnotes
    /// that show, with their numbers and labels, and the number and the
    /// place in the count of each reference. A case with `web` false is a
    /// kind of footnote that only the core reads.
    func testSharedFootnoteCases() throws {
        struct Note: Decodable { let number: Int; let label: String; let inline: Bool }
        struct Reference: Decodable { let text: String; let number: Int; let ordinal: Int }
        struct Case: Decodable { let source: String; let notes: [Note]; let references: [Reference]; let web: Bool }
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../../markdown-core/src/document/footnote_cases.json")
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
        XCTAssertFalse(cases.isEmpty)
        for test in cases where test.web {
            let got = MarkdownHTML.extractFootnotes(from: test.source)
            let shown = test.notes.filter { $0.number > 0 }.sorted { $0.number < $1.number }
            XCTAssertEqual(got.definitions.map(\.number), shown.map(\.number), test.source)
            XCTAssertEqual(got.definitions.map(\.label), shown.map(\.label), test.source)
            XCTAssertEqual(got.references.map(\.number), test.references.map(\.number), test.source)
            XCTAssertEqual(got.references.map(\.ordinal), test.references.map(\.ordinal), test.source)
        }
    }

    func testFootnoteRemovalDoesNotShiftFollowingSourceLines() {
        let rendered = MarkdownHTML.render(
            markdown: """
            Prelude.

            Reference.[^note]

            [^note]: First definition line.
                Second definition line.
                Third definition line.

            ## Target
            """,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.contains(
            "<h2 data-source-line=\"9\" data-source-start=\"9\" data-source-end=\"9\" id=\"md-heading-0\">Target</h2>"
        ))
        XCTAssertTrue(rendered.articleHTML.contains(
            "<p data-source-line=\"5\" data-source-start=\"5\" data-source-end=\"7\">First definition line."
        ))
    }

    func testFootnoteSourceLinesIncludeFrontmatterOffset() {
        let rendered = MarkdownHTML.render(
            markdown: """
            ---
            title: Footnotes
            ---
            Prelude.

            Reference.[^note]

            [^note]: First definition line.
                Second definition line.
            """,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.contains(
            "<p data-source-line=\"8\" data-source-start=\"8\" data-source-end=\"9\">First definition line."
        ))
    }

    func testMultipleFootnoteReferencesRestoreInSourceOrder() {
        let rendered = MarkdownHTML.render(
            markdown: """
            First[^one], repeated[^one], and second[^two]. Literal `[^one]`.

            [^one]: First note.
            [^two]: Second note.
            """,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.contains("id=\"fnref-1\" href=\"#fn-1\""))
        XCTAssertTrue(rendered.articleHTML.contains("id=\"fnref-1-2\" href=\"#fn-1\""))
        XCTAssertTrue(rendered.articleHTML.contains("id=\"fnref-2\" href=\"#fn-2\""))
        XCTAssertTrue(rendered.articleHTML.contains("<code>[^one]</code>"))
        XCTAssertFalse(rendered.articleHTML.contains("MdPreviewFootnoteRef"))
        XCTAssertFalse(rendered.articleHTML.contains("MdPreviewFootnoteProtect"))
    }

    func testTablesExposeSourceRangeAndStableCellCoordinates() {
        let rendered = MarkdownHTML.render(
            markdown: """
            ---
            title: Editable table
            ---

            | Name | Score |
            | --- | ---: |
            | Ada | 10 |
            """,
            vendorLoading: .lazy
        )

        XCTAssertTrue(rendered.articleHTML.contains(
            "<table data-source-line=\"5\" data-source-start=\"5\" data-source-end=\"7\">"
        ), rendered.articleHTML)
        XCTAssertTrue(rendered.articleHTML.contains(
            "<th data-table-row=\"0\" data-table-column=\"0\" data-table-markdown=\"Name\">Name</th>"
        ), rendered.articleHTML)
        XCTAssertTrue(rendered.articleHTML.contains(
            "<td data-table-row=\"1\" data-table-column=\"1\" data-table-markdown=\"10\" align=\"right\">10</td>"
        ), rendered.articleHTML)
        XCTAssertFalse(rendered.html.contains("kind: 'tableEdit'"))
        XCTAssertFalse(rendered.html.contains("kind: 'tableContextMenu'"))
    }

    func testRenderedTableCellsRetainOriginalMarkdownForSourceAwareEditing() throws {
        let markdown = """
        | Plain | Link | Emphasis | Code | Image |
        | --- | --- | --- | --- | --- |
        | Text | [Docs](https://example.com) | **Bold** | `a|b` | ![Alt](image.png) |
        """
        let rendered = MarkdownHTML.render(markdown: markdown, vendorLoading: .lazy)

        XCTAssertTrue(rendered.articleHTML.contains(
            "data-table-row=\"1\" data-table-column=\"0\" data-table-markdown=\"Text\""
        ), rendered.articleHTML)
        XCTAssertTrue(rendered.articleHTML.contains(
            "data-table-row=\"1\" data-table-column=\"1\" data-table-markdown=\"[Docs](https://example.com)\""
        ), rendered.articleHTML)
        XCTAssertTrue(rendered.articleHTML.contains(
            "data-table-row=\"1\" data-table-column=\"2\" data-table-markdown=\"**Bold**\""
        ), rendered.articleHTML)
        XCTAssertTrue(rendered.articleHTML.contains(
            "data-table-row=\"1\" data-table-column=\"3\" data-table-markdown=\"`a|b`\""
        ), rendered.articleHTML)
        XCTAssertTrue(rendered.articleHTML.contains(
            "data-table-row=\"1\" data-table-column=\"4\" data-table-markdown=\"![Alt](image.png)\""
        ), rendered.articleHTML)

        let updated = try XCTUnwrap(MarkdownTableSource.applying(
            .setCell(row: 1, column: 1, markdown: "[Docs](https://example.com)!"),
            fromLine: 1,
            throughLine: 3,
            in: markdown
        ))
        XCTAssertTrue(updated.contains("[Docs](https://example.com)!"), updated)
        XCTAssertTrue(updated.contains("**Bold**"), updated)
        XCTAssertTrue(updated.contains("`a|b`"), updated)
        XCTAssertTrue(updated.contains("![Alt](image.png)"), updated)
    }

    func testTableCellEditTargetsExactSourceRangeAndEscapesPipes() throws {
        let markdown = """
        Before

        | Name | Value |
        | :--- | ---: |
        | Existing | `a|b` |

        After
        """
        let updated = try XCTUnwrap(MarkdownTableSource.applying(
            .setCell(row: 1, column: 0, markdown: "A | B"),
            fromLine: 3,
            throughLine: 5,
            in: markdown
        ))

        XCTAssertTrue(updated.contains("| A \\| B"), updated)
        XCTAssertTrue(updated.contains("`a|b`"), updated)
        XCTAssertTrue(updated.hasPrefix("Before\n\n"))
        XCTAssertTrue(updated.hasSuffix("\n\nAfter"))
    }

    func testTableRowsAndColumnsCanBeInsertedAndDeleted() throws {
        let markdown = """
        | Name | Value |
        | --- | --- |
        | One | 1 |
        """
        let withRow = try XCTUnwrap(MarkdownTableSource.applying(
            .insertRowAfter(1), fromLine: 1, throughLine: 3, in: markdown
        ))
        XCTAssertEqual(withRow.components(separatedBy: "\n").count, 4)

        let rowBefore = try XCTUnwrap(MarkdownTableSource.applying(
            .insertRowBefore(1), fromLine: 1, throughLine: 3, in: markdown
        ))
        XCTAssertEqual(rowBefore.components(separatedBy: "\n").count, 4)
        XCTAssertTrue(rowBefore.components(separatedBy: "\n")[2]
            .components(separatedBy: "|")
            .dropFirst()
            .first?
            .trimmingCharacters(in: .whitespaces)
            .isEmpty == true)

        let withColumn = try XCTUnwrap(MarkdownTableSource.applying(
            .insertColumnAfter(0), fromLine: 1, throughLine: 4, in: withRow
        ))
        XCTAssertTrue(withColumn.components(separatedBy: "\n").allSatisfy {
            $0.filter { $0 == "|" }.count == 4
        }, withColumn)

        let columnBefore = try XCTUnwrap(MarkdownTableSource.applying(
            .insertColumnBefore(0), fromLine: 1, throughLine: 3, in: markdown
        ))
        let headerCells = columnBefore.components(separatedBy: "\n")[0]
            .components(separatedBy: "|")
            .dropFirst()
        XCTAssertTrue(headerCells.first?.trimmingCharacters(in: .whitespaces).isEmpty == true)
        XCTAssertEqual(headerCells.dropFirst().first?.trimmingCharacters(in: .whitespaces), "Name")

        let withoutRow = try XCTUnwrap(MarkdownTableSource.applying(
            .deleteRow(2), fromLine: 1, throughLine: 4, in: withColumn
        ))
        let withoutColumn = try XCTUnwrap(MarkdownTableSource.applying(
            .deleteColumn(1), fromLine: 1, throughLine: 3, in: withoutRow
        ))
        XCTAssertEqual(withoutColumn.components(separatedBy: "\n").count, 3)
        XCTAssertTrue(withoutColumn.contains("| Name"))
        XCTAssertTrue(withoutColumn.contains("| One"))
    }

    @MainActor
    func testSanitizerPreservesLocalFileAnchorsWhileBlockingOtherFileAttributes() async throws {
        let html = MarkdownHTML.render(
            markdown: """
            <a id="local" href="file:///Users/me/notes.md">Local</a>
            <a id="localhost" href="file://localhost/Users/me/notes.md">Localhost</a>
            <a id="remote" href="file://evil.example/notes.md">Remote</a>
            <img id="img" src="file:///etc/passwd" alt="Img">
            <svg><a id="svglink" href="file:///Users/me/notes.md">SVG</a></svg>
            """,
            vendorLoading: .lazy
        ).html

        let webView = WKWebView(frame: .zero)
        let loader = SanitizerTestNavigationDelegate()
        webView.navigationDelegate = loader
        try await loader.load(html: html, in: webView)

        let raw = try await webView.evaluateJavaScript("""
        (() => ({
            local: document.getElementById('local')?.getAttribute('href'),
            localhost: document.getElementById('localhost')?.getAttribute('href'),
            remote: document.getElementById('remote')?.getAttribute('href'),
            img: document.getElementById('img')?.getAttribute('src'),
            svglink: document.getElementById('svglink')?.getAttribute('href')
        }))()
        """)
        let result = try XCTUnwrap(raw as? [String: Any])
        XCTAssertEqual(result["local"] as? String, "file:///Users/me/notes.md")
        XCTAssertEqual(result["localhost"] as? String, "file://localhost/Users/me/notes.md")
        XCTAssertTrue(result["remote"] is NSNull || result["remote"] == nil)
        XCTAssertTrue(result["img"] is NSNull || result["img"] == nil)
        XCTAssertTrue(result["svglink"] is NSNull || result["svglink"] == nil)
    }
}

@MainActor
private final class SanitizerTestNavigationDelegate: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Void, Error>?

    func load(html: String, in webView: WKWebView) async throws {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        continuation?.resume()
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }
}
