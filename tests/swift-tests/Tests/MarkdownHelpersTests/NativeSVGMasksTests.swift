import XCTest
@testable import MarkdownHelpers

/// The regions of very large masks of an SVG drawing are limited before
/// the system draws it (it draws a mask of all of its region).
final class NativeSVGMasksTests: XCTestCase {
    private func limited(_ svg: String) -> String {
        String(decoding: NativeSVGMasks.limited(Data(svg.utf8)), as: UTF8.self)
    }

    func testAVeryLargeMaskRegionIsNearThePicture() {
        let svg = """
        <svg viewBox="0 0 100 200" xmlns="http://www.w3.org/2000/svg"><mask height="20000" width="20000" y="-10000" x="-10000" \
        maskUnits="userSpaceOnUse" id="m"><rect width="50" height="50" fill="#fff"/></mask><rect mask="url(#m)" width="100" height="200"/></svg>
        """
        // The picture and one picture more on each side.
        XCTAssertTrue(limited(svg).contains(#"<mask height="600" width="300" y="-200" x="-100" maskUnits="userSpaceOnUse" id="m">"#),
                      limited(svg))
        // The rest of the drawing is as it was.
        XCTAssertTrue(limited(svg).hasSuffix(#"<rect mask="url(#m)" width="100" height="200"/></svg>"#))
    }

    func testARegionThatIsPartlyNearThePictureKeepsThatPart() {
        let svg = #"<svg viewBox="0 0 100 100"><mask maskUnits="userSpaceOnUse" x="50" y="-5000" width="9000" height="9000" id="m"/></svg>"#
        XCTAssertTrue(limited(svg).contains(#"x="50" y="-100" width="150" height="300""#), limited(svg))
    }

    func testOtherDrawingsAreTheSameBytes() {
        let same = [
            // A mask of a usual size.
            #"<svg viewBox="0 0 100 100"><mask maskUnits="userSpaceOnUse" x="-10" y="-10" width="120" height="120" id="m"/></svg>"#,
            // A region as a part of the thing that has the mask.
            #"<svg viewBox="0 0 100 100"><mask x="-10000" y="-10000" width="20000" height="20000" id="m"/></svg>"#,
            // No view box to compare with.
            #"<svg width="100" height="100"><mask maskUnits="userSpaceOnUse" x="-10000" y="-10000" width="20000" height="20000"/></svg>"#,
            // A region with no x or y written: nothing to change.
            #"<svg viewBox="1000 0 100 100"><mask maskUnits="userSpaceOnUse" width="20000" height="20000" id="m"/></svg>"#,
            // No mask, and a name that starts as one.
            #"<svg viewBox="0 0 100 100"><masked maskUnits="userSpaceOnUse" width="20000" height="20000"/></svg>"#,
        ]
        for svg in same {
            XCTAssertEqual(NativeSVGMasks.limited(Data(svg.utf8)), Data(svg.utf8), svg)
        }
        let bytes = Data([0xFF, 0xD8, 0x3C, 0x6D, 0x61, 0x73, 0x6B])
        XCTAssertEqual(NativeSVGMasks.limited(bytes), bytes)
    }
}
