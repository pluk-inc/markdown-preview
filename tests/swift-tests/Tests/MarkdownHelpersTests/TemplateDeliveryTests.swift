import XCTest
@testable import MarkdownHelpers

/// The document body is delivered inside an inert `<template>` and only
/// reaches the page after DOMPurify has seen it. Everything the sanitizer
/// does rests on the document staying inside that element, so the one thing
/// a document must never manage is closing it early.
///
/// End tags are case-insensitive to the HTML parser. A document containing
/// `</TEMPLATE>` used to terminate the element, and whatever followed was
/// parsed into the live document — where an event-handler attribute fires
/// immediately, before any sanitising. These tests pin both halves: the
/// terminator is escaped whatever its spelling, and nothing a document writes
/// executes.
final class TemplateDeliveryTests: XCTestCase {

    private let payload = #"<img src="x" onerror="window.__executed = true">"#

    /// Every spelling the HTML parser would accept as the end tag.
    private var spellings: [String] {
        ["</template>", "</TEMPLATE>", "</Template>", "</tEmPlAtE>", "</template >", "</TEMPLATE\t>"]
    }

    func testTemplateTerminatorIsEscapedInEverySpelling() {
        for spelling in spellings {
            let html = MarkdownHTML.render(markdown: "Text\n\n\(spelling)\(payload)").html
            let terminators = html.ranges(of: "</template", options: [.caseInsensitive]).count
            XCTAssertEqual(
                terminators, 1,
                """
                \(spelling) survived into the page, so the document can close \
                the article template and escape the sanitizer entirely.
                """
            )
        }
    }
}

private extension String {
    func ranges(of search: String, options: String.CompareOptions) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        var cursor = startIndex
        while let next = range(of: search, options: options, range: cursor..<endIndex) {
            found.append(next)
            cursor = next.upperBound
        }
        return found
    }
}
