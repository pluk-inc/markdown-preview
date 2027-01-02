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

    func testLocalFileURLsResolveNonExecutableMarkdownAndSourceFiles() {
        let mdWithLine = target("file:///Users/reader/Notes/guide.md#L10-L20", folder: nil)
        guard case .markdownFile(let mdFile)? = mdWithLine else {
            return XCTFail("\(String(describing: mdWithLine))")
        }
        XCTAssertEqual(mdFile.path, "/Users/reader/Notes/guide.md")
        XCTAssertEqual(mdFile.fragment, "L10-L20")

        XCTAssertEqual(
            target("file://localhost/Users/reader/Notes/guide.md", folder: nil),
            .markdownFile(URL(fileURLWithPath: "/Users/reader/Notes/guide.md"))
        )
        XCTAssertEqual(
            target("FILE:///Users/reader/My%20Notes/%E8%AF%B4%E6%98%8E.md", folder: nil),
            .markdownFile(URL(fileURLWithPath: "/Users/reader/My Notes/说明.md"))
        )
        XCTAssertEqual(
            target("file:///Users/reader/Project/App.swift#L10-L20", folder: nil),
            .file(URL(fileURLWithPath: "/Users/reader/Project/App.swift"))
        )
        XCTAssertEqual(
            target("file:///Users/reader/Project/script.py", folder: nil),
            .file(URL(fileURLWithPath: "/Users/reader/Project/script.py"))
        )
        XCTAssertEqual(
            target("file:///Users/reader/Project/spec.pdf", folder: nil),
            .file(URL(fileURLWithPath: "/Users/reader/Project/spec.pdf"))
        )
    }

    func testRemoteAndMalformedFileURLsAreBlocked() {
        XCTAssertNil(target("file://evil.example/share/notes.md"))
        XCTAssertNil(target("file://127.0.0.1/Users/reader/notes.md"))
        XCTAssertNil(target("file:///"))
        XCTAssertNil(target("file:///../"))
        XCTAssertNil(target("file:/Users/reader/notes.md"))
    }

    func testExecutableExtensionsAreBlockedForFileAndRelativeLinks() {
        for href in [
            "file:///Applications/Calculator.app",
            "file:///Applications/Calculator.app/",
            "file:///Applications/Calculator.APP",
            "file:///Users/reader/run.command",
            "file:///Users/reader/helper.tool",
            "file:///Users/reader/flow.workflow",
            "file:///Users/reader/script.scpt",
            "file:///Users/reader/installer.pkg",
            "file:///Users/reader/disk.dmg",
            "file:///Users/reader/app.jar",
            "file:///Users/reader/shortcut.webloc",
            "../Tools/run.command",
            "Apps/Tool.app",
        ] {
            XCTAssertNil(target(href), "Expected \(href) to be blocked")
        }
    }

    func testDiskExecutablesSymlinksAndAliasesAreBlockedWhileSourceAndMarkdownOpen() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownLinkTargetTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sourceFile = root.appendingPathComponent("App.swift")
        try "let x = 1\n".write(to: sourceFile, atomically: true, encoding: .utf8)
        XCTAssertEqual(target(sourceFile.absoluteString), .file(sourceFile.standardizedFileURL))

        let markdownFile = root.appendingPathComponent("notes.md")
        try "# Notes\n".write(to: markdownFile, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: markdownFile.path)
        XCTAssertEqual(target(markdownFile.absoluteString), .markdownFile(markdownFile.standardizedFileURL))

        let executablePdf = root.appendingPathComponent("spec.pdf")
        try Data("%PDF-1.4\n".utf8).write(to: executablePdf)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executablePdf.path)
        XCTAssertEqual(target(executablePdf.absoluteString), .file(executablePdf.standardizedFileURL))
        XCTAssertEqual(target("spec.pdf", folder: root), .file(executablePdf.standardizedFileURL))

        let executableScript = root.appendingPathComponent("run.sh")
        try "#!/bin/sh\necho hi\n".write(to: executableScript, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executableScript.path)
        XCTAssertNil(target(executableScript.absoluteString))

        let fakeApp = root.appendingPathComponent("Fake.app", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeApp, withIntermediateDirectories: true)
        XCTAssertNil(target(fakeApp.absoluteString))

        let symlinkToApp = root.appendingPathComponent("innocent.md")
        try FileManager.default.createSymbolicLink(at: symlinkToApp, withDestinationURL: fakeApp)
        XCTAssertNil(target(symlinkToApp.absoluteString))

        let symlinkToScript = root.appendingPathComponent("readme.txt")
        try FileManager.default.createSymbolicLink(at: symlinkToScript, withDestinationURL: executableScript)
        XCTAssertNil(target(symlinkToScript.absoluteString))

        let symlinkToMarkdown = root.appendingPathComponent("linked.md")
        try FileManager.default.createSymbolicLink(at: symlinkToMarkdown, withDestinationURL: markdownFile)
        XCTAssertEqual(target(symlinkToMarkdown.absoluteString), .markdownFile(symlinkToMarkdown.standardizedFileURL))

        let plainFolder = root.appendingPathComponent("docs", isDirectory: true)
        try FileManager.default.createDirectory(at: plainFolder, withIntermediateDirectories: true)
        XCTAssertEqual(target(plainFolder.absoluteString), .file(plainFolder.standardizedFileURL))

        let aliasFile = root.appendingPathComponent("alias.txt")
        let bookmark = try sourceFile.bookmarkData(
            options: .suitableForBookmarkFile,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        try URL.writeBookmarkData(bookmark, to: aliasFile)
        XCTAssertNil(target(aliasFile.absoluteString))
    }
}
