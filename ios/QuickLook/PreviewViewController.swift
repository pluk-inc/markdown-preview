import QuickLook
import UIKit

final class PreviewViewController: UIViewController, QLPreviewingController {
    nonisolated private static let mostBytes = 2_000_000
    nonisolated private static let mostBlockBytes = 100_000

    private let pageView = PageView()

    override func viewDidLoad() {
        super.viewDidLoad()
        pageView.frame = view.bounds
        pageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(pageView)
        pageView.isLocked = true
        pageView.pictures.loadsWebImages = false
        pageView.pageColor = .systemBackground
        pageView.linkTapped = { [weak self] in self?.follow($0) }
        pageView.noteTapped = { [weak self] text, rect in
            guard let self else { return }
            present(NotePopover(text, on: pageView, at: rect), animated: true)
        }
    }

    func preparePreviewOfFile(at url: URL) async throws {
        let data = try await Self.read(url)
        loadViewIfNeeded()
        pageView.open(data, folder: url.deletingLastPathComponent())
    }

    private func follow(_ link: String) {
        guard case .fragment(let fragment) = MarkdownLinkTarget.resolve(href: link, assetBase: nil) else { return }
        pageView.scroll(toFragment: fragment)
    }

    @concurrent private static func read(_ url: URL) async throws -> Data {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= mostBytes, !hasLongBlock(data) else { throw CocoaError(.fileReadTooLarge) }
        guard String(validating: data, as: UTF8.self) != nil else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }

    nonisolated private static func hasLongBlock(_ data: Data) -> Bool {
        data.withUnsafeBytes { bytes in
            var start = 0, lineIsBlank = true, previous: UInt8 = 0
            for (index, byte) in bytes.enumerated() {
                switch byte {
                case UInt8(ascii: "\n") where previous == UInt8(ascii: "\r"), UInt8(ascii: " "), UInt8(ascii: "\t"): break
                case UInt8(ascii: "\n"), UInt8(ascii: "\r"):
                    if lineIsBlank { start = index + 1 }
                    lineIsBlank = true
                default: lineIsBlank = false
                }
                previous = byte
                if index - start >= mostBlockBytes { return true }
            }
            return false
        }
    }
}
