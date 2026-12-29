import XCTest
@testable import MarkdownHelpers

final class QuickLookLinkNavigationTests: XCTestCase {

    func testPageFragmentAcceptsPlainAndEncodedHash() throws {
        XCTAssertEqual(PreviewViewController.pageFragment(of: try XCTUnwrap(URL(string: "about:blank#intro"))), "intro")
        XCTAssertEqual(PreviewViewController.pageFragment(of: try XCTUnwrap(URL(string: "about:blank%23intro"))), "intro")
        XCTAssertEqual(PreviewViewController.pageFragment(of: try XCTUnwrap(URL(string: "about:blank#caf%C3%A9"))), "café")
        XCTAssertEqual(PreviewViewController.pageFragment(of: try XCTUnwrap(URL(string: "about:blank#"))), "")
        XCTAssertNil(PreviewViewController.pageFragment(of: try XCTUnwrap(URL(string: "about:srcdoc#intro"))))
        XCTAssertNil(PreviewViewController.pageFragment(of: try XCTUnwrap(URL(string: "https://example.com/#intro"))))
    }
}
