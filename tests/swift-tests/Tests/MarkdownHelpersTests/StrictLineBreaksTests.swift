import XCTest
@testable import MarkdownHelpers

final class StrictLineBreaksTests: XCTestCase {
    private let sample = "# Title goes here\n\nThis is a test\nof the emergency broadcasting\nsystem.  I repeat: this is\nonly a test.\n"

    func testPreferenceDefaultsOffAndPersistsAcrossReaders() throws {
        let suite = "StrictLineBreaksTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertFalse(StrictLineBreaksSetting.read(from: nil))
        XCTAssertFalse(StrictLineBreaksSetting.read(from: defaults))
        StrictLineBreaksSetting.write(true, to: defaults)
        XCTAssertTrue(StrictLineBreaksSetting.read(from: UserDefaults(suiteName: suite)))
        StrictLineBreaksSetting.write(false, to: defaults)
        XCTAssertFalse(StrictLineBreaksSetting.read(from: defaults))
        XCTAssertNil(defaults.object(forKey: StrictLineBreaksSetting.defaultsKey))
    }

    func testExplicitBreaksAndParagraphsSurviveBothModes() {
        for strict in [false, true] {
            let html = EscapingHTMLFormatter.format(
                "First  \nSecond\\\nThird\n\nAnother paragraph.", strictLineBreaks: strict)
            XCTAssertEqual(html.components(separatedBy: "<br />").count - 1, 2)
            XCTAssertEqual(html.components(separatedBy: "<p ").count - 1, 2)
        }
    }

    func testSoftBreakPolicyReachesNestedBlocksAndFootnotes() {
        let markdown = "> Quote first\n> quote second\n\n- List first\n  list second\n\nNote[^1]\n\n[^1]: Footnote first\n    footnote second\n"
        for strict in [false, true] {
            let html = MarkdownHTML.render(markdown: markdown, strictLineBreaks: strict).articleHTML
            XCTAssertEqual(html.components(separatedBy: "<br />").count - 1, strict ? 0 : 3)
        }
    }

    func testCodeAndRawHTMLBreaksAreUnaffected() {
        let markdown = "```text\nfirst\nsecond\n```\n\nFirst<br>Second"
        XCTAssertEqual(
            MarkdownHTML.render(markdown: markdown, strictLineBreaks: false).articleHTML,
            MarkdownHTML.render(markdown: markdown, strictLineBreaks: true).articleHTML)
    }
}
