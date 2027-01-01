import UIKit

final class MarkdownDocument: UIDocument {
    @MainActor
    private final class Content {
        var stored = Data()
        weak var page: PageView?

        nonisolated init() {}
    }

    private let content = Content()
    private(set) var lastError: any Error?

    @MainActor
    func show(in page: PageView) {
        content.page = page
        page.isLocked = false
        page.open(content.stored, folder: fileURL.deletingLastPathComponent())
        content.stored = Data()
        page.sourceDidChange = { [weak self, weak page] in
            self?.updateChangeCount(.done)
            if page?.isEditing == false { self?.autosave() }
        }
    }

    @MainActor
    func leavePage() {
        guard let page = content.page else { return }
        content.stored = page.sourceData
        page.sourceDidChange = nil
        content.page = nil
    }

    @MainActor
    func readOutsideChange() {
        guard !hasUnsavedChanges, documentState == .normal, let known = fileModificationDate,
              let date = try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.modificationDate] as? Date, date != known else { return }
        revert(toContentsOf: fileURL)
    }

    override func contents(forType typeName: String) throws -> Any {
        let content = content
        return Self.onMain { content.page?.sourceData ?? content.stored }
    }

    override func load(fromContents contents: Any, ofType typeName: String?) throws {
        guard let data = contents as? Data, String(validating: data, as: UTF8.self) != nil else { throw CocoaError(.fileReadCorruptFile) }
        let content = content
        Self.onMain {
            if let page = content.page { page.replaceSource(data) } else { content.stored = data }
        }
    }

    override func disableEditing() { lockPage(true) }
    override func enableEditing() { lockPage(false) }

    private func lockPage(_ isLocked: Bool) {
        let content = content
        Self.onMain { content.page?.isLocked = isLocked }
    }

    override func handleError(_ error: any Error, userInteractionPermitted: Bool) {
        lastError = error
        super.handleError(error, userInteractionPermitted: userInteractionPermitted)
    }

    private static func onMain<T: Sendable>(_ body: @MainActor @Sendable () -> T) -> T {
        Thread.isMainThread ? MainActor.assumeIsolated(body) : DispatchQueue.main.sync(execute: body)
    }
}
