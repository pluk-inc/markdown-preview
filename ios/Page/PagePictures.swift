import ImageIO
import MDCore
import UIKit
import UniformTypeIdentifiers

final class PagePictures {
    var didChangePixels: (() -> Void)?
    var didChangeSizes: (() -> Void)?
    var didMissFiles: (([URL]) -> Void)?
    var hasAnimation: ((Bool) -> Void)?

    private let core: UnsafeMutableRawPointer
    private let animator = NativeImageAnimator()
    private var store = NativeImageStore(assetBase: nil, loadsWebImages: true)
    private(set) var folder: URL?
    var loadsWebImages = true
    private var sizes: [(address: String, size: NativeImageStore.Size?)] = []

    init(core: UnsafeMutableRawPointer, canMove: @escaping () -> Bool) {
        self.core = core
        NativeSVGDrawing.register()
        animator.ctx = core
        animator.canMove = canMove
        animator.didShow = { [weak self] in self?.didChangePixels?() }
    }

    isolated deinit {
        Task { [store] in await store.close() }
    }

    func open(folder: URL?) {
        let old = store
        store = NativeImageStore(assetBase: folder, loadsWebImages: loadsWebImages)
        self.folder = folder
        sizes = []
        animator.reset(store: store)
        hasAnimation?(false)
        Task { await old.close() }
        mdcore_forget_images(core)
    }

    func play() { animator.play() }

    func open(at point: CGPoint, with open: @escaping (_ file: URL, _ isCopy: Bool) -> Void) {
        var image = mdcore_image()
        guard mdcore_image_at(core, point.x, point.y, &image), let bytes = image.address else { return }
        let address = String(decoding: UnsafeRawBufferPointer(start: bytes, count: image.address_length), as: UTF8.self)
        if let file = file(of: address) { return open(file, false) }
        let longest = max(image.width, image.height, 1)
        let width = Int((image.width / longest * Self.previewSize).rounded(.up))
        let height = Int((image.height / longest * Self.previewSize).rounded(.up))
        Task { [weak self, store] in
            guard let pixels = await store.pixels(of: address, width: width, height: height),
                  let file = await Self.copy(pixels) else { return }
            guard let self, store === self.store else {
                try? FileManager.default.removeItem(at: file)
                return
            }
            open(file, true)
        }
    }

    private static let previewSize = 4096.0

    @concurrent private static func copy(_ pixels: NativeImageStore.Pixels) async -> URL? {
        let file = URL.temporaryDirectory.appending(path: "Picture \(UUID().uuidString).png")
        guard let image = pixels.cgImage,
              let output = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(output, image, nil)
        return CGImageDestinationFinalize(output) ? file : nil
    }

    private func file(of address: String) -> URL? {
        MarkdownLinkTarget.url(forHref: address, assetBase: folder).flatMap { MarkdownAssetResolution.fileURL(for: $0) }
    }

    func load() {
        dropRemoved()
        var length = 0, width = 0, height = 0
        var unsized: [String] = []
        while let bytes = mdcore_image_wanted(core, &length, &width, &height) {
            let address = String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
            if width > 0, height > 0 { loadPixels(of: address, width: width, height: height) } else { unsized.append(address) }
        }
        if !unsized.isEmpty { loadSizes(of: unsized) }
    }

    private func dropRemoved() {
        var length = 0
        var removed: Set<String> = []
        while let bytes = mdcore_image_removed(core, &length) {
            let address = String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
            animator.stop(address)
            removed.insert(address)
        }
        if !removed.isEmpty { sizes.removeAll { removed.contains($0.address) } }
    }

    private func loadPixels(of address: String, width: Int, height: Int) {
        let frame = animator.frame(of: address)
        Task { [weak self, store] in
            guard let pixels = await store.pixels(of: address, width: width, height: height, frame: frame),
                  let self, store === self.store else { return }
            pixels.give(to: core, for: address)
            if let animation = pixels.animation {
                animator.start(address, after: animation.delay)
                hasAnimation?(true)
            }
            didChangePixels?()
        }
    }

    private func loadSizes(of addresses: [String]) {
        Task { [weak self, store] in
            await store.sizes(of: addresses) { answers in
                guard let self, store === self.store else { return }
                if self.sizes.isEmpty { DispatchQueue.main.async { [weak self] in self?.giveSizes() } }
                self.sizes += answers
            }
        }
    }

    private func giveSizes() {
        guard !sizes.isEmpty else { return }
        NativeImageStore.give(sizes, to: core)
        let missed = sizes.filter { $0.size == nil }.compactMap { file(of: $0.address) }
        sizes = []
        didChangeSizes?()
        if !missed.isEmpty { didMissFiles?(missed) }
    }
}
