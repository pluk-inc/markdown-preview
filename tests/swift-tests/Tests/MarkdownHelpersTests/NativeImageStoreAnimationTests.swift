import Synchronization
import XCTest
@testable import MarkdownHelpers

/// The pictures of an animation, as the native page's store gives them to
/// the view: each one complete, with its time and the number of plays.
final class NativeImageStoreAnimationTests: XCTestCase {
    /// An animated GIF with no compression. The first frame fills the
    /// canvas with palette entry 0 (red) or 1 (blue). Later frames draw
    /// a blue square in the top left and keep the rest.
    /// `plays`: the number in the loop extension (0: with no end, N:
    /// starts again N times); `nil` for a file with no such extension,
    /// which plays one time.
    private func gif(width: Int = 16, height: Int = 16, frames: Int = 3, delay: Int = 20,
                     plays: Int? = 0, firstColor: UInt8 = 0) -> Data {
        func le(_ value: Int) -> [UInt8] { [UInt8(value & 0xFF), UInt8(value >> 8)] }
        func lzw(_ pixels: [UInt8]) -> [UInt8] {
            var bits: [Bool] = []
            func emit(_ code: Int) { for bit in 0..<9 { bits.append(code >> bit & 1 == 1) } }
            // A clear code before each 254 pixels: the codes stay 9 bits.
            for start in stride(from: 0, to: pixels.count, by: 254) {
                emit(256)
                pixels[start..<min(start + 254, pixels.count)].forEach { emit(Int($0)) }
            }
            emit(257)
            var bytes: [UInt8] = []
            for start in stride(from: 0, to: bits.count, by: 8) {
                var byte: UInt8 = 0
                for (offset, bit) in bits[start..<min(start + 8, bits.count)].enumerated() where bit { byte |= 1 << offset }
                bytes.append(byte)
            }
            var blocks: [UInt8] = [8]
            for start in stride(from: 0, to: bytes.count, by: 255) {
                let block = bytes[start..<min(start + 255, bytes.count)]
                blocks.append(UInt8(block.count))
                blocks += block
            }
            blocks.append(0)
            return blocks
        }
        var palette = [UInt8](repeating: 0, count: 256 * 3)
        palette.replaceSubrange(0..<6, with: [255, 0, 0, 0, 0, 255])
        // One part in each statement: the compiler of the test machines
        // cannot find the type of a long sum of arrays.
        var file: [UInt8] = Array("GIF89a".utf8)
        file += le(width)
        file += le(height)
        file += [0xF7, 0, 0] as [UInt8]
        file += palette
        if let plays {
            file += [0x21, 0xFF, 0x0B] as [UInt8]
            file += Array("NETSCAPE2.0".utf8)
            file += [3, 1] as [UInt8]
            file += le(plays)
            file.append(0)
        }
        for frame in 0..<frames {
            file += [0x21, 0xF9, 4, 0x04] as [UInt8]
            file += le(delay)
            file += [0, 0] as [UInt8]
            let whole = frame == 0
            let (wide, high) = whole ? (width, height) : (max(min(width, 16) / 4, 1), max(min(height, 16) / 4, 1))
            file.append(0x2C)
            for value in [0, 0, wide, high] { file += le(value) }
            file.append(0)
            file += lzw([UInt8](repeating: whole ? firstColor : 1, count: wide * high))
        }
        file.append(0x3B)
        return Data(file)
    }

    private func address(_ data: Data, type: String = "image/gif") -> String {
        "data:\(type);base64,\(data.base64EncodedString())"
    }

    private let store = NativeImageStore(assetBase: nil, loadsWebImages: false)

    private func pixels(of address: String, frame: Int = 0) async throws -> NativeImageStore.Pixels {
        let pixels = await store.pixels(of: address, width: 16, height: 16, frame: frame)
        return try XCTUnwrap(pixels)
    }

    private func animation(of address: String, frame: Int = 0) async throws -> NativeImageStore.Animation {
        let pixels = try await pixels(of: address, frame: frame)
        return try XCTUnwrap(pixels.animation)
    }

    @MainActor
    func testReloadReplacesCachedSizeAndAnimationInTheSameStore() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("pic.gif")
        let images = NativeImageStore(assetBase: folder, loadsWebImages: false)
        try gif(width: 16, frames: 2).write(to: file)
        var watched: [URL]?
        await images.sizes(of: ["pic.gif"], watch: { watched = $0["pic.gif"]?.map(\.url); return nil }) {
            XCTAssertEqual($0.first?.size?.width, 16)
        }
        XCTAssertEqual(watched, [file.resolvingSymlinksInPath()])

        let before = await images.pixels(of: "pic.gif", width: 16, height: 16)
        XCTAssertEqual(Array(try XCTUnwrap(before).bytes.prefix(4)), [0, 0, 255, 255])

        try gif(frames: 2, firstColor: 1).write(to: file, options: .atomic)
        await images.sizes(of: ["pic.gif"], reload: true) { XCTAssertEqual($0.first?.size?.width, 16) }
        let after = await images.pixels(of: "pic.gif", width: 16, height: 16)
        XCTAssertEqual(Array(try XCTUnwrap(after).bytes.prefix(4)), [255, 0, 0, 255])

        let paper = NativeImageStore(forPaper: images)
        await paper.sizes(of: ["pic.gif"]) { XCTAssertEqual($0.first?.size?.width, 16) }
        await images.forget(["pic.gif"])
        try gif(width: 24, frames: 1).write(to: file, options: .atomic)
        await paper.sizes(of: ["pic.gif"]) { XCTAssertEqual($0.first?.size?.width, 16) }
        await paper.close()
        await images.sizes(of: ["pic.gif"]) { XCTAssertEqual($0.first?.size?.width, 24) }
        let pixels = await images.pixels(of: "pic.gif", width: 24, height: 16)
        XCTAssertNil(try XCTUnwrap(pixels).animation)
    }

    func testPaperReusesCachedAndPendingPicturesAfterPreviewRemoval() async throws {
        let data = gif()
        let names = ["https://example.org/cached.gif", "https://example.org/pending.gif"]
        let downloads = expectation(description: "one download each")
        downloads.expectedFulfillmentCount = names.count
        downloads.assertForOverFulfill = true
        let images = NativeImageStore(assetBase: nil, loadsWebImages: true) { url, _ in
            downloads.fulfill()
            if url.absoluteString == names[1] {
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return nil }
            }
            return .init(data: data, whole: true, isDrawing: false)
        }
        await images.sizes(of: [names[0]]) { XCTAssertEqual($0.first?.size?.width, 16) }
        async let preview: Void = images.sizes(of: [names[1]]) { _ in }
        await fulfillment(of: [downloads], timeout: 2)
        let paper = NativeImageStore(forPaper: images)
        async let job: Void = paper.sizes(of: names) { XCTAssertEqual($0.first?.size?.width, 16) }
        try await Task.sleep(for: .milliseconds(50))
        await images.forget(names)
        await images.close()
        _ = await (preview, job)
        for name in names {
            let pixels = await paper.pixels(of: name, width: 16, height: 16)
            XCTAssertNotNil(pixels)
        }
        await paper.close()
    }

    func testPaperAndPreviewShareSixDownloadSlots() async {
        let active = Mutex(0)
        let remaining = Mutex(12)
        let (headers, gate) = AsyncStream<Void>.makeStream()
        let allHeaders = Task { for await _ in headers {} }
        defer { gate.finish() }
        let data = gif()
        let images = NativeImageStore(assetBase: nil, loadsWebImages: true) { _, first in
            active.withLock { $0 += 1; XCTAssertLessThanOrEqual($0, 6) }
            if first == nil {
                await allHeaders.value
            } else {
                remaining.withLock { $0 -= 1; if $0 == 0 { gate.finish() } }
            }
            try? await Task.sleep(for: .milliseconds(30))
            active.withLock { $0 -= 1 }
            return .init(data: first == nil ? data : Data(), whole: first == nil, isDrawing: false)
        }
        let paper = NativeImageStore(forPaper: images)
        let done = expectation(description: "full pictures after short headers")
        done.expectedFulfillmentCount = 12
        for (store, range) in [(images, 0..<6), (paper, 6..<12)] {
            Task {
                await store.sizes(of: range.map { "https://example.org/\($0).gif" }) {
                    XCTAssertEqual($0.first?.size?.width, 16)
                    done.fulfill()
                }
            }
        }
        await fulfillment(of: [done], timeout: 5)
        await paper.close()
        await images.close()
    }

    func testEachPictureOfAnAnimationHasItsNumberAndItsTime() async throws {
        let picture = address(gif(frames: 3, delay: 20))
        for frame in 0..<3 {
            let animation = try await animation(of: picture, frame: frame)
            XCTAssertEqual(animation.frame, frame)
            XCTAssertEqual(animation.delay, 0.2, accuracy: 0.001)
            XCTAssertEqual(animation.plays, 0, "the file says: with no end")
        }
    }

    func testThePictureAfterTheLastIsTheFirst() async throws {
        let picture = address(gif(frames: 3))
        let animation = try await animation(of: picture, frame: 3)
        XCTAssertEqual(animation.frame, 0)
    }

    func testALaterPictureIsComplete() async throws {
        // The second picture of the file is only a blue square at the top
        // left: the rest of what the store gives is the red of the first.
        let pixels = try await pixels(of: address(gif()), frame: 1)
        XCTAssertEqual([pixels.width, pixels.height], [16, 16])
        func color(x: Int, y: Int) -> [UInt8] {
            let at = y * pixels.bytesPerRow + x * 4
            return Array(pixels.bytes[at..<at + 4])
        }
        // Blue, green, red, alpha.
        XCTAssertEqual(color(x: 1, y: 1), [255, 0, 0, 255])
        XCTAssertEqual(color(x: 14, y: 14), [0, 0, 255, 255])
    }

    func testTheNumberOfPlaysIsTheOneOfTheFile() async throws {
        // The number in the file is how many times the animation starts
        // again: the system gives the plays, one more.
        let again = try await animation(of: address(gif(plays: 2)), frame: 0)
        XCTAssertEqual(again.plays, 3)
        // A file that says nothing plays one time, as in a browser.
        let once = try await animation(of: address(gif(plays: nil)), frame: 0)
        XCTAssertEqual(once.plays, 1)
    }

    func testAVeryShortTimeIsATenthOfASecond() async throws {
        let animation = try await animation(of: address(gif(delay: 1)), frame: 0)
        XCTAssertEqual(animation.delay, 0.1, accuracy: 0.001)
    }

    func testAPictureWithOnePictureIsNoAnimation() async throws {
        let pixels = try await pixels(of: address(gif(frames: 1)), frame: 2)
        XCTAssertNil(pixels.animation)
    }
}
