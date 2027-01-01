import UIKit
import UniformTypeIdentifiers

final class FolderAccess: NSObject, UIDocumentPickerDelegate {
    private static let bookmarksKey = "folderBookmarks"

    private static let home = URL.homeDirectory.standardizedFileURL

    private var folders: Set<URL> = []
    private var accessed: [URL] = []
    private var offered: Set<URL> = []
    private var wanted: (folder: URL, didEnd: (Bool) -> Void)?
    private lazy var restoring = Task { @MainActor [bookmarks] in
        let known = await Task.detached {
            bookmarks.map { bookmark -> (folder: URL?, bookmark: Data) in
                var isStale = false
                guard let folder = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale),
                      folder.startAccessingSecurityScopedResource() else { return (nil, bookmark) }
                return (folder, isStale ? (try? folder.bookmarkData()) ?? bookmark : bookmark)
            }
        }.value
        accessed += known.compactMap(\.folder)
        folders.formUnion(accessed.map(\.standardizedFileURL))
        self.bookmarks = known.map(\.bookmark)
    }

    isolated deinit {
        for folder in accessed { folder.stopAccessingSecurityScopedResource() }
    }

    private var bookmarks: [Data] {
        get { UserDefaults.standard.array(forKey: Self.bookmarksKey) as? [Data] ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: Self.bookmarksKey) }
    }

    func restore() async { await restoring.value }

    var isEmpty: Bool { folders.isEmpty }

    func isNeeded(for file: URL) -> Bool {
        let folder = file.standardizedFileURL.deletingLastPathComponent()
        return !FileManager.default.isReadableFile(atPath: file.path)
            && !Self.contains(Self.home, folder)
            && !folders.contains { Self.contains($0, folder) }
    }

    private static func contains(_ parent: URL, _ folder: URL) -> Bool {
        folder.pathComponents.starts(with: parent.pathComponents)
    }

    func offer(_ folder: URL, in controller: UIViewController, then didEnd: @escaping (Bool) -> Void) {
        guard controller.presentedViewController == nil, offered.insert(folder.standardizedFileURL).inserted else { return }
        let alert = UIAlertController(
            title: String(localized: "Show the pictures of this document?"),
            message: String(localized: "The pictures are in the folder “\(folder.lastPathComponent)”. Choose that folder to let the app read it."),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Not Now"), style: .cancel))
        let choose = UIAlertAction(title: String(localized: "Choose Folder…"), style: .default) { [weak self, weak controller] _ in
            if let controller { self?.ask(for: folder, in: controller, then: didEnd) }
        }
        alert.addAction(choose)
        alert.preferredAction = choose
        controller.present(alert, animated: true)
    }

    func ask(for folder: URL, in controller: UIViewController, then didEnd: @escaping (Bool) -> Void) {
        wanted = (folder.standardizedFileURL, didEnd)
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.directoryURL = folder
        picker.delegate = self
        controller.present(picker, animated: true)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { wanted = nil }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let picked = urls.first, let wanted else { return }
        self.wanted = nil
        let folder = picked.standardizedFileURL
        let isRight = Self.contains(folder, wanted.folder)
        if isRight, !folders.contains(folder), picked.startAccessingSecurityScopedResource() {
            accessed.append(picked)
            folders.insert(folder)
            if let bookmark = try? picked.bookmarkData() { bookmarks.append(bookmark) }
        }
        let didEnd = { wanted.didEnd(isRight) }
        if controller.presentingViewController == nil {
            didEnd()
        } else if let transition = controller.transitionCoordinator {
            transition.animate(alongsideTransition: nil) { _ in didEnd() }
        } else {
            controller.dismiss(animated: true, completion: didEnd)
        }
    }
}
