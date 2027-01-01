import UIKit

final class FileActions: NSObject, UIDocumentPickerDelegate {
    private var didPick: ((URL) -> Void)?

    nonisolated static func freeFile(_ name: String, type: String, in folder: URL) -> URL {
        var file = folder.appending(path: "\(name).\(type)"), number = 2
        while FileManager.default.fileExists(atPath: file.path) {
            file = folder.appending(path: "\(name) \(number).\(type)")
            number += 1
        }
        return file
    }

    static func duplicate(_ file: URL) async throws -> URL {
        try await Task.detached {
            let copy = freeFile(file.deletingPathExtension().lastPathComponent, type: file.pathExtension, in: file.deletingLastPathComponent())
            try FileManager.default.copyItem(at: file, to: copy)
            return copy
        }.value
    }

    func pickPlace(for file: URL, isCopy: Bool, in controller: UIViewController, then didPick: ((URL) -> Void)? = nil) {
        self.didPick = didPick
        let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: isCopy)
        picker.shouldShowFileExtensions = true
        picker.delegate = self
        controller.present(picker, animated: true)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { didPick = nil }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let didPick = didPick
        self.didPick = nil
        if let url = urls.first { didPick?(url) }
    }
}
