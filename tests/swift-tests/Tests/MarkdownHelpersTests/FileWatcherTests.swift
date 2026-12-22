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
        watcher.watch(["pic.svg": file])
        watcher.watch(["./pic.svg": file, "note.md": fileURL.resolvingSymlinksInPath()])

        try Data("b".utf8).write(to: file, options: .atomic)
        try await waitUntil { !changed.isEmpty }
        XCTAssertEqual(changed, ["pic.svg", "./pic.svg"])

        changed = []
        watcher.watch([:], removing: ["./pic.svg"])
        XCTAssertEqual(watcher.addresses[file], ["pic.svg"])
        watcher.watch(["pic.svg": file], replacing: true)
        XCTAssertEqual(watcher.addresses.count, 1)
        try Data("c".utf8).write(to: file)
        try await waitUntil { !changed.isEmpty }
        XCTAssertEqual(changed, ["pic.svg"])
        watcher.watch([:], removing: ["pic.svg"])
        XCTAssertTrue(watcher.addresses.isEmpty)
    }

    func testImageWatchRejectsADirectoryAfterReplacement() async throws {
        var changed = false
        let watcher = ImageWatches { _ in changed = true }
        watcher.watch(["pic.png": fileURL])
        try FileManager.default.removeItem(at: fileURL)
        try FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: false)
        try await waitUntil { changed }
        XCTAssertTrue(watcher.addresses.isEmpty)
        watcher.watch(["pic.png": fileURL], replacing: true)
        XCTAssertTrue(watcher.addresses.isEmpty)
    }

    func testImageWatchesEndOnDeletionAndRename() async throws {
        let first = directory.appendingPathComponent("first.png")
        let second = directory.appendingPathComponent("second.png")
        try Data().write(to: first)
        try Data().write(to: second)
        var changed = Set<String>()
        let watcher = ImageWatches { changed.formUnion($0) }
        watcher.watch(["first.png": first, "second.png": second])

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
