import XCTest
@testable import MarkdownHelpers

final class TextAlignmentTests: XCTestCase {
    func testPersistenceAndInvalidValueFallback() throws {
        let suite = "TextAlignmentTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(TextAlignmentSetting.read(from: nil), .automatic)
        XCTAssertEqual(TextAlignmentSetting.read(from: defaults), .automatic)
        for setting in TextAlignmentSetting.allCases {
            TextAlignmentSetting.write(setting, to: defaults)
            XCTAssertEqual(TextAlignmentSetting.read(from: UserDefaults(suiteName: suite)), setting)
        }
        defaults.set("invalid", forKey: TextAlignmentSetting.defaultsKey)
        XCTAssertEqual(TextAlignmentSetting.read(from: defaults), .automatic)
        TextAlignmentSetting.write(.automatic, to: defaults)
        XCTAssertNil(defaults.object(forKey: TextAlignmentSetting.defaultsKey))
    }

    func testAlignmentDoesNotRewriteMarkdownOrBreakSemantics() {
        let source = "First\nsecond  \nthird\\\nfourth\n\n- Item\n\n```text\n  indented\n```"
        for strict in [false, true] {
            let original = MarkdownHTML.render(markdown: source, strictLineBreaks: strict,
                                               textAlignment: .automatic).articleHTML
            for setting in TextAlignmentSetting.allCases {
                XCTAssertEqual(MarkdownHTML.render(markdown: source, strictLineBreaks: strict,
                                                    textAlignment: setting).articleHTML, original)
            }
        }
    }
}
