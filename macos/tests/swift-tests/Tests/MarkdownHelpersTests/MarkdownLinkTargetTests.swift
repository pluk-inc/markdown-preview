import XCTest
@testable import MarkdownHelpers

/// Where a click on a link goes: the rule that the web page and the
/// native page share.
final class MarkdownLinkTargetTests: XCTestCase {
    private let folder = URL(fileURLWithPath: "/Users/reader/Notes/Project")

    private func target(_ href: String, folder: URL? = URL(fileURLWithPath: "/Users/reader/Notes/Project")) -> MarkdownLinkTarget? {
        guard let url = MarkdownLinkTarget.url(forHref: href, assetBase: folder) else { return nil }
        return MarkdownLinkTarget.resolve(url, assetBase: folder)
    }

    func testAnAddressOfTheWebIsExternal() {
        XCTAssertEqual(target("https://example.com/a?b=1#c"), .external(URL(string: "https://example.com/a?b=1#c")!))
        XCTAssertEqual(target("mailto:someone@example.com"), .external(URL(string: "mailto:someone@example.com")!))
    }

    func testAFragmentIsAPlaceOfTheDocument() {
        XCTAssertEqual(target("#the-part"), .fragment("the-part"))
        XCTAssertEqual(target("#caf%C3%A9"), .fragment("café"))
        XCTAssertEqual(target("#part", folder: nil), .fragment("part"))
        // Only "#" is the top of the page, not the folder of the document.
        XCTAssertEqual(target("#"), .fragment(""))
        XCTAssertEqual(target("#", folder: nil), .fragment(""))
        XCTAssertEqual(target("other.md#"), .markdownFile(URL(fileURLWithPath: "/Users/reader/Notes/Project/other.md")))
    }

    func testARelativeMarkdownFileKeepsItsFragment() {
        XCTAssertEqual(target("other.md"), .markdownFile(URL(fileURLWithPath: "/Users/reader/Notes/Project/other.md")))
        let withPart = target("../Guide/setup.markdown#install")
        guard case .markdownFile(let file)? = withPart else { return XCTFail("\(String(describing: withPart))") }
        XCTAssertEqual(file.path, "/Users/reader/Notes/Guide/setup.markdown")
        XCTAssertEqual(file.fragment, "install")
        XCTAssertEqual(target("a%20note.md"), .markdownFile(URL(fileURLWithPath: "/Users/reader/Notes/Project/a note.md")))
        // An encoded fragment is encoded one time.
        guard case .markdownFile(let encoded)? = target("other.md#caf%C3%A9") else { return XCTFail("no file") }
        XCTAssertEqual(encoded.fragment, "caf%C3%A9")
        XCTAssertEqual(encoded.fragment?.removingPercentEncoding, "café")
    }

    func testAnotherFileOpensInTheSystem() {
        XCTAssertEqual(target("images/plan.pdf"), .file(URL(fileURLWithPath: "/Users/reader/Notes/Project/images/plan.pdf")))
    }

    func testAFileOfADocumentWithNoFolderAndAVendorFileDoNothing() {
        XCTAssertNil(target("other.md", folder: nil))
        XCTAssertNil(target("/__vendor/script.js"))
        XCTAssertNil(target("   "))
    }

    func testTheTextOfWhereALinkGoes() {
        let home = "/Users/reader"
        XCTAssertEqual(target("https://example.com/a?b=1#c")?.displayText(home: home), "https://example.com/a?b=1#c")
        XCTAssertEqual(target("#the-part")?.displayText(home: home), "#the-part")
        XCTAssertEqual(target("../Guide/setup.md#install")?.displayText(home: home), "~/Notes/Guide/setup.md#install")
        XCTAssertEqual(target("images/plan.pdf")?.displayText(home: home), "~/Notes/Project/images/plan.pdf")
        // A file outside the home folder, and a folder with the same start.
        XCTAssertEqual(target("/tmp/a.md")?.displayText(home: home), "/tmp/a.md")
        XCTAssertEqual(target("/Users/reader2/a.md")?.displayText(home: home), "/Users/reader2/a.md")
    }

    func testTheHeadingOfAFragment() {
        let titles = ["Intro", "Set up: the app!", "Intro", "Intro-1", "Übersicht & Ziele", "C++ notes"]
        XCTAssertEqual(MarkdownLinkTarget.headingIndex(forFragment: "intro", titles: titles), 0)
        XCTAssertEqual(MarkdownLinkTarget.headingIndex(forFragment: "Set-up-the-app", titles: titles), 1)
        // The second one of a text has "-1", and a text that is that
        // already has the next free number.
        XCTAssertEqual(MarkdownLinkTarget.headingIndex(forFragment: "intro-1", titles: titles), 2)
        XCTAssertEqual(MarkdownLinkTarget.headingIndex(forFragment: "intro-1-1", titles: titles), 3)
        XCTAssertEqual(MarkdownLinkTarget.headingIndex(forFragment: "übersicht--ziele", titles: titles), 4)
        XCTAssertEqual(MarkdownLinkTarget.headingIndex(forFragment: "c-notes", titles: titles), 5)
        XCTAssertNil(MarkdownLinkTarget.headingIndex(forFragment: "missing", titles: titles))
        // As the script of the web page has them: a mark at the start
        // goes and the space after it stays, the two small sigmas are one
        // letter, and the spaces of the script are not all the system's.
        XCTAssertEqual(MarkdownLinkTarget.slug("! a  b "), "-a--b")
        XCTAssertEqual(MarkdownLinkTarget.slug("a\u{FEFF}b"), "a-b")
        XCTAssertEqual(MarkdownLinkTarget.slug("a\u{0085}b"), "ab")
        XCTAssertEqual(MarkdownLinkTarget.slug("a\u{00A0}b\tc"), "a-b-c")
        XCTAssertEqual(MarkdownLinkTarget.slug("cafe\u{0301}"), "cafe")
        XCTAssertEqual(MarkdownLinkTarget.headingIndex(forFragment: "οδος", titles: ["ΟΔΟΣ"]), 0)
        XCTAssertEqual(MarkdownLinkTarget.headingIndex(forFragment: "οδοσ", titles: ["ΟΔΟΣ"]), 0)
        XCTAssertTrue(MarkdownLinkTarget.isTopFragment("top"))
        XCTAssertTrue(MarkdownLinkTarget.isTopFragment(""))
        XCTAssertFalse(MarkdownLinkTarget.isTopFragment("intro"))
    }
}
