import UIKit

final class MarkdownDocument: UIDocument {
    private var stored = Data()
    private weak var page: PageView?

    @MainActor
    func show(in page: PageView) {
        self.page = page
        page.open(stored)
        stored = Data()
        page.sourceDidChange = { [weak self] in self?.updateChangeCount(.done) }
    }

    @MainActor
    func readOutsideChange() {
        guard !hasUnsavedChanges, documentState == .normal, let known = fileModificationDate,
              let date = try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.modificationDate] as? Date, date != known else { return }
        revert(toContentsOf: fileURL)
    }

    override func close(completionHandler: (@Sendable (Bool) -> Void)? = nil) {
        if let page {
            stored = Self.onMain {
                page.sourceDidChange = nil
                return page.sourceData
            }
            self.page = nil
        }
        super.close(completionHandler: completionHandler)
    }

    override func contents(forType typeName: String) throws -> Any {
        let page = page
        return Self.onMain { page?.sourceData } ?? stored
    }

    override func load(fromContents contents: Any, ofType typeName: String?) throws {
        guard let data = contents as? Data, String(validating: data, as: UTF8.self) != nil else { throw CocoaError(.fileReadCorruptFile) }
        guard let page else {
            stored = data
            return
        }
        Self.onMain { page.replaceSource(data) }
    }

    private static func onMain<T: Sendable>(_ body: @MainActor @Sendable () -> T) -> T {
        Thread.isMainThread ? MainActor.assumeIsolated(body) : DispatchQueue.main.sync(execute: body)
    }
}
