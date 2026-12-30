import MDCore
import UIKit

final class PagePictures {
    var didChange: (() -> Void)?
    var didMissFile: (() -> Void)?

    private let core: UnsafeMutableRawPointer
    private let animator = NativeImageAnimator()
    private var store = NativeImageStore(assetBase: nil, loadsWebImages: true)
    private var folder: URL?
    private var sizes: [(address: String, size: NativeImageStore.Size?)] = []

    init(core: UnsafeMutableRawPointer, canMove: @escaping () -> Bool) {
        self.core = core
        NativeSVGDrawing.register()
        animator.ctx = core
        animator.canMove = canMove
        animator.didShow = { [weak self] in self?.didChange?() }
    }

    func open(folder: URL?) {
        let old = store
        store = NativeImageStore(assetBase: folder, loadsWebImages: true)
        self.folder = folder
        sizes = []
        animator.reset(store: store)
        Task { await old.close() }
        mdcore_forget_images(core)
    }

    func play() { animator.play() }

    func file(at point: CGPoint) -> URL? {
        var image = mdcore_image()
        guard mdcore_image_at(core, point.x, point.y, &image), let bytes = image.address else { return nil }
        return file(of: String(decoding: UnsafeRawBufferPointer(start: bytes, count: image.address_length), as: UTF8.self))
    }

    private func file(of address: String) -> URL? {
        MarkdownLinkTarget.url(forHref: address, assetBase: folder).flatMap { MarkdownAssetResolution.fileURL(for: $0) }
    }

    func load() {
        var length = 0, width = 0, height = 0
        var unsized: [String] = []
        while let bytes = mdcore_image_wanted(core, &length, &width, &height) {
            let address = String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
            if width > 0, height > 0 { loadPixels(of: address, width: width, height: height) } else { unsized.append(address) }
        }
        if !unsized.isEmpty { loadSizes(of: unsized) }
    }

    private func loadPixels(of address: String, width: Int, height: Int) {
        let frame = animator.frame(of: address)
        Task { [weak self, store] in
            guard let pixels = await store.pixels(of: address, width: width, height: height, frame: frame),
                  let self, store === self.store else { return }
            pixels.give(to: core, for: address)
            if let animation = pixels.animation { animator.start(address, after: animation.delay) }
            didChange?()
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
        let missesFile = sizes.contains { $0.size == nil && file(of: $0.address) != nil }
        sizes = []
        didChange?()
        if missesFile { didMissFile?() }
    }
}
