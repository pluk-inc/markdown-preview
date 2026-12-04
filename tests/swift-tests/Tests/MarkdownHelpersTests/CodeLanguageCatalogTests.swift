import XCTest
@testable import MarkdownHelpers

final class CodeLanguageCatalogTests: XCTestCase {
    func testFilteringMatchesNamesAndAliases() {
        XCTAssertEqual(CodeLanguageCatalog.matching("  SWIFT ").map(\.id), ["swift"])
        XCTAssertEqual(CodeLanguageCatalog.matching("terraform").map(\.id), ["hcl"])
        XCTAssertEqual(CodeLanguageCatalog.matching("objc").map(\.id), ["objective-c"])
        XCTAssertEqual(CodeLanguageCatalog.matching("C++").map(\.id), ["cpp"])
        XCTAssertTrue(CodeLanguageCatalog.matching("not-a-language").isEmpty)
        XCTAssertEqual(CodeLanguageCatalog.matching(" "), CodeLanguageCatalog.all)
    }

    func testRecentLanguagesAreDeduplicatedBoundedAndPersisted() throws {
        let suite = "CodeLanguageCatalogTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertTrue(CodeLanguageCatalog.recent(defaults: defaults).isEmpty)
        for id in ["swift", "python", "bash", "cpp", "json", "html", "python"] {
            CodeLanguageCatalog.remember(id, defaults: defaults)
        }
        XCTAssertEqual(CodeLanguageCatalog.recent(defaults: defaults).map(\.id),
                       ["python", "html", "json", "cpp", "bash"])
        CodeLanguageCatalog.remember("unknown", defaults: defaults)
        XCTAssertEqual(CodeLanguageCatalog.recent(defaults: defaults).count, 5)
        defaults.set(["swift", "unknown", "swift", "json"], forKey: CodeLanguageCatalog.recentKey)
        XCTAssertEqual(CodeLanguageCatalog.recent(defaults: defaults).map(\.id), ["swift", "json"])
    }

    func testCommonLanguagesExistAndCatalogIdentifiersAreUnique() {
        XCTAssertEqual(CodeLanguageCatalog.options(for: CodeLanguageCatalog.commonIDs).count,
                       CodeLanguageCatalog.commonIDs.count)
        XCTAssertEqual(Set(CodeLanguageCatalog.all.map(\.id)).count, CodeLanguageCatalog.all.count)
    }

    func testTheListOfTheNativePageAddsOnlyTheLanguagesThatItsCoreOffers() {
        let list = CodeLanguageCatalog.list(with: ["swift", "lua", "xml", "not-a-language"])
        XCTAssertEqual(Set(list.map(\.id)), Set(CodeLanguageCatalog.all.map(\.id)).union(["lua", "xml"]))
        XCTAssertEqual(list.map(\.name), list.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        // No language is in the two lists: a list would have it two times.
        XCTAssertTrue(Set(CodeLanguageCatalog.all.map(\.id)).isDisjoint(with: CodeLanguageCatalog.nativeOnly.map(\.id)))
    }

    func testTheNameOfAFenceWordIsOfItsLanguageBeforeAnotherName() {
        let list = CodeLanguageCatalog.list(with: ["xml", "scss"])
        XCTAssertEqual(CodeLanguageCatalog.name(of: "JS", in: list), "JavaScript")
        XCTAssertEqual(CodeLanguageCatalog.name(of: "objectivec", in: list), "Objective-C")
        // "xml" is another name of HTML in the catalog, and a language
        // of its own in the list of the native page.
        XCTAssertEqual(CodeLanguageCatalog.name(of: "xml"), "HTML")
        XCTAssertEqual(CodeLanguageCatalog.name(of: "xml", in: list), "XML")
        XCTAssertEqual(CodeLanguageCatalog.name(of: "scss", in: list), "SCSS")
        XCTAssertNil(CodeLanguageCatalog.name(of: "mermaid", in: list))
        XCTAssertEqual(CodeLanguageCatalog.matching("lua", in: CodeLanguageCatalog.list(with: ["lua"])).map(\.id), ["lua"])
    }
}
