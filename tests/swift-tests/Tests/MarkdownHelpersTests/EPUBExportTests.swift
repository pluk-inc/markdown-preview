import XCTest
@testable import MarkdownHelpers

@MainActor
final class EPUBExportTests: XCTestCase {
    override class func setUp() {
        TestVendor.installHighlighterGrammar()
    }

    func testMetadataComesFromFrontmatterThenTheText() {
        let declared = EPUBExport.metadata(from: """
            ---
            Title: "Quoted: title"
            authors: [Ada, Grace]
            language: ja
            ---
            English body text that would otherwise decide the language.
            """)
        XCTAssertEqual(declared, .init(title: "Quoted: title", authors: ["Ada", "Grace"], language: "ja"))

        let detected = EPUBExport.metadata(from: """
            ---
            lang: not a language
            ---
            Ceci est un document entièrement rédigé en français, avec assez de mots pour le reconnaître.
            """)
        XCTAssertEqual(detected, .init(title: nil, authors: [], language: "fr"))

        func language(declared: String) -> String {
            EPUBExport.metadata(from: "---\nlang: \(declared)\n---\nCeci est un document entièrement rédigé en français.").language
        }
        // A locale identifier is read as the tag it stands for.
        XCTAssertEqual(language(declared: "en_GB"), "en-GB")
        for tag in ["zh-Hans-CN", "de-CH-1901", "de-DE-u-co-phonebk", "en-x-a"] {
            XCTAssertEqual(language(declared: tag), tag)
        }
        // A lone letter with nothing after it is not a tag.
        for malformed in ["en-x", "en-a", "en-GB-u"] {
            XCTAssertEqual(language(declared: malformed), "fr", malformed)
        }
    }
}
