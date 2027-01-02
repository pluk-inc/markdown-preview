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
            var start = 0, lineIsBlank = true
            for (index, byte) in bytes.enumerated() {
                if byte == UInt8(ascii: "\n") {
                    if lineIsBlank { start = index + 1 }
                    lineIsBlank = true
                } else if byte != UInt8(ascii: "\r"), byte != UInt8(ascii: " "), byte != UInt8(ascii: "\t") {
                    lineIsBlank = false
                }
                if index - start >= mostBlockBytes { return true }
            }
            return false
        }
    }
}
