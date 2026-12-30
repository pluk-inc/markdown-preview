import UIKit
import UniformTypeIdentifiers

final class FolderAccess: NSObject, UIDocumentPickerDelegate {
    private static let bookmarksKey = "folderBookmarks"
    private static let declinedKey = "declinedFolders"

    private var opened: Set<String> = []
    private var didChoose: (() -> Void)?

    func canRead(_ folder: URL) -> Bool {
        if FileManager.default.isReadableFile(atPath: folder.path) { return true }
        openBookmarks(above: folder)
        return FileManager.default.isReadableFile(atPath: folder.path)
    }

    private func openBookmarks(above folder: URL) {
        let path = folder.standardizedFileURL.path + "/"
        for (known, bookmark) in bookmarks where path.hasPrefix(known + "/") && !opened.contains(known) {
            var isStale = false
            guard let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale),
                  url.startAccessingSecurityScopedResource() else { continue }
            opened.insert(known)
            if isStale { save(url) }
        }
    }

    private var bookmarks: [String: Data] {
        get { UserDefaults.standard.dictionary(forKey: Self.bookmarksKey) as? [String: Data] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: Self.bookmarksKey) }
    }

    private func save(_ folder: URL) {
        guard let bookmark = try? folder.bookmarkData() else { return }
        bookmarks[folder.standardizedFileURL.path] = bookmark
    }

    func offer(_ folder: URL, in controller: UIViewController, then didChoose: @escaping () -> Void) {
        var declined = UserDefaults.standard.stringArray(forKey: Self.declinedKey) ?? []
        guard controller.presentedViewController == nil, !declined.contains(folder.path) else { return }
        let alert = UIAlertController(
            title: String(localized: "Show the pictures of this document?"),
            message: String(localized: "The pictures are in the folder “\(folder.lastPathComponent)”. Choose that folder to let the app read it."),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Not Now"), style: .cancel) { _ in
            declined.append(folder.path)
            UserDefaults.standard.set(declined, forKey: Self.declinedKey)
        })
        let choose = UIAlertAction(title: String(localized: "Choose Folder…"), style: .default) { [weak self, weak controller] _ in
            if let controller { self?.ask(for: folder, in: controller, then: didChoose) }
        }
        alert.addAction(choose)
        alert.preferredAction = choose
        controller.present(alert, animated: true)
    }

    func ask(for folder: URL, in controller: UIViewController, then didChoose: @escaping () -> Void) {
        self.didChoose = didChoose
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.directoryURL = folder
        picker.delegate = self
        controller.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let folder = urls.first, folder.startAccessingSecurityScopedResource() else { return }
        opened.insert(folder.standardizedFileURL.path)
        save(folder)
        didChoose?()
        didChoose = nil
    }
}
