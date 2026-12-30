import XCTest

@testable import MarkdownHelpers

/// Runs the real watcher against a temporary file: a save that deletes the
/// file and writes it again later must re-arm the watcher (#615).
@MainActor
final class FileWatcherTests: XCTestCase {
    private var directory: URL!
    private var fileURL: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FileWatcherTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("note.md")
        try "# v1\n".write(to: fileURL, atomically: false, encoding: .utf8)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testReloadsAfterFileIsDeletedAndRecreatedLater() async throws {
        var changes = 0
        let watcher = FileWatcher(url: fileURL) { changes += 1 }
        defer { watcher.cancel() }

        try FileManager.default.removeItem(at: fileURL)
        // The old watcher gave up after one failed try.
        try await waitUntil { watcher.failedReopenCount >= 2 }
        XCTAssertEqual(changes, 0)

        try "# v2\n".write(to: fileURL, atomically: false, encoding: .utf8)
        try await waitUntil { changes > 0 }
        let afterRecreate = changes

        // The watcher is armed on the new file: a later in-place write reloads.
        try "# v3\n".write(to: fileURL, atomically: false, encoding: .utf8)
        try await waitUntil { changes > afterRecreate }
    }

    func testCancelStopsPendingRetries() async throws {
        var changes = 0
        let watcher = FileWatcher(url: fileURL) { changes += 1 }

        try FileManager.default.removeItem(at: fileURL)
        try await waitUntil { watcher.failedReopenCount >= 1 }
        watcher.cancel()

        // A leaked retry would be due 50 ms later and reload 80 ms after.
        try "# v2\n".write(to: fileURL, atomically: false, encoding: .utf8)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(changes, 0)
    }

    func testImageWatchFollowsAtomicReplacementAndKeepsAliases() async throws {
        let file = directory.resolvingSymlinksInPath().appendingPathComponent("pic.svg")
        try Data("a".utf8).write(to: file)
        var changed = Set<String>()
        let watcher = ImageWatches { changed.formUnion($0) }
        let images = NativeImageStore(assetBase: directory, loadsWebImages: false)
        let names = ["pic.svg", "./pic.svg"]
        var attempts = 0
        await images.sizes(of: names, watch: { files in
            attempts += 1
            if attempts == 1 {
                do { try Data().write(to: file, options: .atomic) } catch { XCTFail(error.localizedDescription) }
            }
            return watcher.watch(files)
        }) { _ in }
        XCTAssertEqual(attempts, 2)

        try Data("b".utf8).write(to: file, options: .atomic)
        try await waitUntil { !changed.isEmpty }
        XCTAssertEqual(changed, ["pic.svg", "./pic.svg"])

        await images.sizes(of: Array(changed), reload: true, watch: { watcher.watch($0) }) { _ in }
        changed = []
        watcher.watch([:], removing: ["./pic.svg"])
        XCTAssertEqual(watcher.addresses, [file: ["pic.svg"]])
        try Data("c".utf8).write(to: file)
        try await waitUntil { !changed.isEmpty }
        XCTAssertEqual(changed, ["pic.svg"])
        watcher.watch([:], removing: ["pic.svg"])
        XCTAssertTrue(watcher.addresses.isEmpty)
    }

    func testReplacingAnImageLinkRechecksItsTarget() async throws {
        let folder = directory.resolvingSymlinksInPath()
        let target = folder.appendingPathComponent("original.png")
        let link = folder.appendingPathComponent("pic.png")
        let next = folder.appendingPathComponent("next")
        try Data().write(to: target)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let images = NativeImageStore(assetBase: folder, loadsWebImages: false)
        var changed = Set<String>()
        let watcher = ImageWatches { changed.formUnion($0) }
        let name = "pic.png"
        await images.sizes(of: [name], watch: { watcher.watch($0) }) { _ in }
        XCTAssertEqual(watcher.addresses, [target: [name], link: [name]])

        try Data().write(to: next)
        XCTAssertEqual(rename(next.path, link.path), 0)
        try await waitUntil { changed == [name] }
        await images.sizes(of: [name], reload: true, watch: { watcher.watch($0) }) { _ in }
        XCTAssertEqual(watcher.addresses, [link: [name]])

        changed = []
        try FileManager.default.createSymbolicLink(at: next, withDestinationURL: fileURL)
        XCTAssertEqual(rename(next.path, link.path), 0)
        try await waitUntil { changed == [name] }
        await images.sizes(of: [name], reload: true, watch: { watcher.watch($0) }) { _ in }
        XCTAssertTrue(watcher.addresses.isEmpty)
    }

    func testReloadDropsOnlyFilesTheResolverRefuses() async throws {
        let gif = try XCTUnwrap(Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw=="))
        let images = NativeImageStore(assetBase: directory, loadsWebImages: false)
        let watcher = ImageWatches { _ in }
        let names = ["pic", "pic.gif"]
        let files = names.map { directory.resolvingSymlinksInPath().appendingPathComponent($0) }
        for file in files { try gif.write(to: file) }
        await images.sizes(of: names, watch: { watcher.watch($0) }) { _ in }
        XCTAssertEqual(watcher.addresses.count, 2)
        for file in files { try Data().write(to: file) }
        await images.sizes(of: names, reload: true, watch: { watcher.watch($0) }) { _ in }
        XCTAssertEqual(watcher.addresses, [files[1]: ["pic.gif"]])
    }

    func testReloadFollowsAReplacedImageFolder() async throws {
        let folder = directory.appendingPathComponent("images")
        let file = folder.appendingPathComponent("pic.png")
        let images = NativeImageStore(assetBase: directory, loadsWebImages: false)
        var changed = false
        let watcher = ImageWatches { _ in changed = true }
        for reload in [false, true] {
            if reload { try FileManager.default.moveItem(at: folder, to: directory.appendingPathComponent("old")) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            try Data().write(to: file)
            await images.sizes(of: ["images/pic.png"], reload: reload, watch: { watcher.watch($0) }) { _ in }
        }
        try Data([1]).write(to: file)
        try await waitUntil { changed }
    }

    func testImageWatchRejectsReplacedFilesAndDirectories() async throws {
        var changed = false
        let watcher = ImageWatches { _ in changed = true }
        let original = try XCTUnwrap(AssetFile(fileURL))
        try Data().write(to: fileURL, options: .atomic)
        watcher.watch(["pic.png": [original]])
        XCTAssertTrue(watcher.addresses.isEmpty)

        let file = try XCTUnwrap(AssetFile(fileURL))
        watcher.watch(["pic.png": [file]])
        try FileManager.default.removeItem(at: fileURL)
        try FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: false)
        try await waitUntil { changed }
        XCTAssertTrue(watcher.addresses.isEmpty)
        watcher.watch(["pic.png": [file]])
        XCTAssertTrue(watcher.addresses.isEmpty)
    }

    func testImageWatchesEndOnDeletionAndRename() async throws {
        let first = directory.appendingPathComponent("first.png")
        let second = directory.appendingPathComponent("second.png")
        try Data().write(to: first)
        try Data().write(to: second)
        var changed = Set<String>()
        let watcher = ImageWatches { changed.formUnion($0) }
        watcher.watch(["first.png": [try XCTUnwrap(AssetFile(first))], "second.png": [try XCTUnwrap(AssetFile(second))]])

        try FileManager.default.removeItem(at: first)
        try FileManager.default.moveItem(at: second, to: directory.appendingPathComponent("moved.png"))
        try await waitUntil { changed.count == 2 }
        XCTAssertTrue(watcher.addresses.isEmpty)
        XCTAssertEqual(changed, ["first.png", "second.png"])
    }

    private func waitUntil(
        timeout: Duration = .seconds(3),
        _ condition: () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            guard ContinuousClock.now < deadline else {
                return XCTFail("condition not met within \(timeout)")
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
