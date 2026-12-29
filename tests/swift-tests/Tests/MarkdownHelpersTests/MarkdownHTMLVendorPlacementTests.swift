import XCTest
@testable import MarkdownHelpers

/// Placement of the vendor bundles in the rendered document. `.inline`
/// (Quick Look) moves the heavy `<script>` blocks to body-end behind an
/// early populate call so text paints before the bundles parse; `.lazy`
/// (app) keeps its head-only stub layout.
///
/// These tests load the real vendor resources and cover the assembly contract
/// `render()` owns: where early population lands, and whether `.lazy` bodies
/// stay script-free.
final class MarkdownHTMLVendorPlacementTests: XCTestCase {
    func testProductionVendorResourcesResolve() throws {
        for (name, directory) in [("purify.min", "DOMPurify"), ("pele.global", "Pele"),
                                  ("katex.min", "KaTeX"), ("highlight.min", "Highlight"),
                                  ("morphdom.min", "Morphdom"), ("mdedit.min", "CodeMirror")] {
            let source = try XCTUnwrap(MarkdownHTML.bundledVendorResource(name, ext: "js", subdir: "Vendor/\(directory)"),
                                      "Missing production asset \(directory)/\(name).js")
            XCTAssertGreaterThan(source.utf8.count, 1000)
        }
    }

    private let sample = """
    # Title

    Inline math $x^2$ and a paragraph.

    ```swift
    let answer = 42
    ```

    ```mermaid
    graph TD; A-->B;
    ```
    """

    private let earlyPopulateCall = "MdPreview.populateNow && MdPreview.populateNow()"

    func testInlineModeEmitsEarlyPopulateAfterTemplate() throws {
        let rendered = MarkdownHTML.render(markdown: sample, vendorLoading: .inline, highlightsCode: false)
        XCTAssertTrue(rendered.containsMath)
        XCTAssertTrue(rendered.containsMermaid)
        XCTAssertTrue(rendered.containsCode)

        let html = rendered.html
        // DOMPurify contains its own HTML-document string inside JavaScript.
        let headEnd = try XCTUnwrap(html.range(of: "\n</head>\n<body>"))
        let templateEnd = try XCTUnwrap(html.range(of: "</template>"))
        let head = html[..<headEnd.lowerBound]
        let bodyEnd = html[templateEnd.upperBound...]

        // The populate hook is exposed by the head bridge and called from a
        // body-end script sitting between the template and the vendor blocks.
        XCTAssertTrue(head.contains("window.MdPreview.populateNow = populateFromTemplate;"))
        XCTAssertFalse(head.contains(earlyPopulateCall))
        XCTAssertTrue(bodyEnd.contains(earlyPopulateCall))
    }

    func testLazyModeKeepsBodyFreeOfVendorScripts() throws {
        let rendered = MarkdownHTML.render(markdown: sample, vendorLoading: .lazy, highlightsCode: false)
        XCTAssertTrue(rendered.containsMath)
        XCTAssertTrue(rendered.containsMermaid)
        XCTAssertTrue(rendered.containsCode)

        // The app path is unchanged: nothing between the template and </body>.
        XCTAssertTrue(rendered.html.contains("</template>\n</body>"))
        XCTAssertFalse(rendered.html.contains(earlyPopulateCall))
    }
}
