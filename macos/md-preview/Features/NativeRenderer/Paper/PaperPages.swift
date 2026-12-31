//
//  PaperPages.swift
//  md-preview
//
//  The pages of a document that the core laid out for paper: the pictures
//  of its images, its links, and its headings. With no AppKit, so the iOS
//  app has the same PDF.
//

import CoreGraphics
import Foundation
import ImageIO
import MDCore
import UniformTypeIdentifiers

/// The part of a layout for paper that the two apps share. The owner of
/// `ctx` gives the core the text and the style, and keeps `ctx` for as
/// long as this works.
@MainActor
final class PaperPages {
    /// What the session draws on a page over the core's drawing, in
    /// points of the layout from the top left of the page.
    nonisolated struct Page: Sendable {
        /// Where the page starts and how high it is, in the layout.
        var top = 0.0, height = 0.0
        var images: [(address: String, rect: CGRect, radius: CGFloat)] = []
        var tasks: [(rect: CGRect, checked: Bool)] = []
    }

    /// A link of a page: its target as the document has it, and its
    /// rectangle in points of the layout from the top left of the page.
    typealias Link = (target: String, rect: CGRect)

    /// A heading, for the outline of a PDF: its level, its text, its
    /// page (from 0), and its top in the layout from the top of the page.
    nonisolated struct Heading: Sendable {
        var level: Int
        var title: String
        var page: Int
        var y: CGFloat
    }

    nonisolated struct Picture: @unchecked Sendable {
        let image: CGImage
        let width: Int
        let height: Int

        var bytes: Int { image.bytesPerRow * image.height }
    }

    /// How long a print waits for the sizes of pictures of the web. Then
    /// it lays out with no picture for the ones that did not come.
    private static let webPictureWait: Duration = .seconds(5)

    nonisolated(unsafe) private let ctx: UnsafeMutableRawPointer
    private let images: NativeImageStore
    /// The pages of the last layout.
    private(set) var pages: [Page] = []
    /// The pixels of each picture, and their width: a later layout that
    /// wants no more pixels reads none.
    /// They stay while the panel is open: it draws a page again for each
    /// look at it, and `NSView.draw` cannot wait for a decode.
    private(set) var pictures: [String: Picture] = [:]
    /// The size of the file of each picture, as the store gave it.
    private(set) var natural: [String: NativeImageStore.Size] = [:]
    /// How many pictures decode at one time.
    private static let decodesAtOnce = 4

    init(ctx: UnsafeMutableRawPointer, images: NativeImageStore) {
        self.ctx = ctx
        self.images = images
    }

    /// Lays out all of the document with the text, the style, and the size
    /// that the core has. The pages stay the ones before until `take`.
    func layOut() async throws -> [Page] {
        try await settleImages()
        let core = Core(ctx: ctx)
        return await Self.offMain { Self.pages(of: core.ctx) }
    }

    func take(_ laid: [Page]) { pages = laid }

    func dropPictures(keep: Set<String>, limit: Int) {
        var room = limit
        let kept = pictures.filter { keep.contains($0.key) }.sorted { $0.value.bytes < $1.value.bytes }
            .prefix { room -= $0.value.bytes; return room >= 0 }
        pictures = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
    }

    func clear() {
        pages = []
        pictures = [:]
        natural = [:]
    }

    nonisolated static func pages(of ctx: UnsafeMutableRawPointer) -> [Page] {
        (0..<mdcore_paper_pages(ctx)).map { page($0, of: ctx) }
    }

    /// Draws the text and the pictures of a page into a context whose y
    /// goes down, at the top left of the text, at the scale of the layout.
    func draw(page: Int, in cg: CGContext) {
        Self.draw(page: page, pages[page], pictures: pictures, of: ctx, in: cg)
    }

    nonisolated static func draw(page: Int, _ content: Page, pictures: [String: Picture], of ctx: UnsafeMutableRawPointer, in cg: CGContext) {
        mdcore_paper_draw(ctx, page, Unmanaged.passUnretained(cg).toOpaque())
        for item in content.images {
            guard let image = pictures[item.address]?.image else { continue }
            cg.saveGState()
            cg.addPath(CGPath(roundedRect: item.rect, cornerWidth: item.radius, cornerHeight: item.radius, transform: nil))
            cg.clip()
            // An image stands up in a context whose y goes down.
            cg.translateBy(x: item.rect.minX, y: item.rect.maxY)
            cg.scaleBy(x: 1, y: -1)
            cg.interpolationQuality = .high
            cg.draw(image, in: CGRect(origin: .zero, size: item.rect.size))
            cg.restoreGState()
        }
    }

    /// The headings of the last layout, with their pages, for the outline
    /// of a PDF.
    func headings(outline: [(level: Int, title: String)]) -> [Heading] {
        guard !pages.isEmpty else { return [] }
        var tops = [Double](repeating: 0, count: outline.count)
        let count = tops.withUnsafeMutableBufferPointer { mdcore_heading_tops(ctx, $0.baseAddress, $0.count) }
        guard count == outline.count else { return [] }
        // The page where each starts, from the last one's: the headings
        // are in order. The space at a cut is of no page, and a heading
        // there starts the next page.
        var page = 0
        return zip(outline, tops).map { heading, y in
            while page < pages.count - 1, pages[page].top + pages[page].height <= y { page += 1 }
            return Heading(level: heading.level, title: heading.title, page: page, y: max(0, y - pages[page].top))
        }
    }

    /// Lays out all of the document, and answers the core's asks for the
    /// sizes of pictures until it has all of them. A picture of the web
    /// that does not come in time gets no picture.
    private func settleImages() async throws {
        let core = Core(ctx: ctx)
        var asked: Set<String> = []
        var answers: [(address: String, size: NativeImageStore.Size?)] = []
        while true {
            try Task.checkCancellation()
            let given = answers
            if await Self.offMain({
                if !given.isEmpty { NativeImageStore.give(given, to: core.ctx) }
                return mdcore_paper_lay_out(core.ctx)
            }) { return }
            var addresses: [String] = []
            var length = 0, pixelWidth = 0, pixelHeight = 0
            while let bytes = mdcore_image_wanted(ctx, &length, &pixelWidth, &pixelHeight) {
                // Paper draws no frame, so the core asks for no pixels; the
                // session reads them itself.
                guard pixelWidth == 0 || pixelHeight == 0 else { continue }
                addresses.append(String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self))
            }
            guard !addresses.isEmpty else { return }
            // The core asks for the size of an address once: an answer,
            // also "no picture", ends its wait.
            guard asked.isDisjoint(with: addresses) else {
                assertionFailure("The core asked again for the size of a picture that it has")
                return
            }
            asked.formUnion(addresses)
            answers = await Self.sizes(of: addresses, in: images)
            for answer in answers { natural[answer.address] = answer.size }
        }
    }

    /// The sizes of the pictures of addresses, as the store gives them
    /// within the wait for the web. An address with no answer by then has
    /// no picture.
    private static func sizes(of addresses: [String], in store: NativeImageStore)
        async -> [(address: String, size: NativeImageStore.Size?)] {
        let answers = SizeAnswers()
        await withCheckedContinuation { finished in
            answers.finished = finished
            let load = Task {
                await store.sizes(of: addresses) { answers.add($0) }
                answers.finish()
            }
            Task {
                try? await Task.sleep(for: webPictureWait)
                load.cancel()
                answers.finish()
            }
        }
        return addresses.map { ($0, answers.sizes[$0] ?? nil) }
    }

    /// Reads the pixels of the pictures of the pages, each at the largest
    /// size that a page has it, all at once. Before the panel shows:
    /// `NSView.draw` cannot wait.
    func loadPictures(of pages: [Page], scale: CGFloat, compressesPhotos: Bool = false) async throws {
        // The largest width and the largest height that a page has each
        // picture at: a tag of HTML can give it another shape.
        var wanted: [String: (width: Int, height: Int)] = [:]
        for image in pages.flatMap(\.images) {
            let known = wanted[image.address] ?? (0, 0)
            wanted[image.address] = (max(known.width, Int((image.rect.width * scale).rounded(.up))),
                                     max(known.height, Int((image.rect.height * scale).rounded(.up))))
        }
        var missing: [(address: String, width: Int, height: Int)] = []
        for (address, size) in wanted {
            // No more pixels than its file has: a drawing (no pixels of
            // its own) has as many as are asked for.
            // The decoder limits the longest edge: compare those.
            var cap = 1.0
            if let file = natural[address], file.pixelsWide > 0, file.width > 0 {
                let fileLongest = Double(file.pixelsWide) * max(1, file.height / file.width)
                cap = min(1, fileLongest / Double(max(size.width, size.height, 1)))
            }
            let width = Int((Double(size.width) * cap).rounded(.up)), height = Int((Double(size.height) * cap).rounded(.up))
            guard width > 0, height > 0 else { continue }
            if let have = pictures[address], have.width >= width, have.height >= height { continue }
            missing.append((address, width, height))
        }
        try Task.checkCancellation()
        let store = images
        await withTaskGroup(of: (String, Int, Int, CGImage?).self) { group in
            var next = missing.makeIterator()
            func start() {
                guard let item = next.next() else { return }
                group.addTask {
                    let pixels = await store.pixels(of: item.address, width: item.width, height: item.height)
                    let image = pixels?.isPhoto == true && compressesPhotos ? pixels?.photo : pixels?.cgImage
                    return (item.address, item.width, item.height, image)
                }
            }
            for _ in 0..<Self.decodesAtOnce { start() }
            for await (address, width, height, image) in group {
                if let image { pictures[address] = Picture(image: image, width: width, height: height) }
                start()
            }
        }
    }

    /// The core context, for work off the main thread: the core
    /// serializes the calls of one context (`hold`).
    nonisolated struct Core: @unchecked Sendable {
        let ctx: UnsafeMutableRawPointer
    }

    /// The answers of the store, as they come, and the end of the wait.
    private final class SizeAnswers {
        var sizes: [String: NativeImageStore.Size?] = [:]
        var finished: CheckedContinuation<Void, Never>?
        func add(_ batch: [(address: String, size: NativeImageStore.Size?)]) {
            for entry in batch { sizes[entry.address] = entry.size }
        }
        func finish() {
            finished?.resume()
            finished = nil
        }
    }

    /// Runs work of the core off the main thread: a layout of all of a
    /// large document takes seconds.
    nonisolated static func offMain<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await Task.detached(priority: .userInitiated) { work() }.value
    }

    /// The links of a page of the last layout, for a PDF that is saved:
    /// read when it is, not at each layout.
    func links(ofPage page: Int) -> [Link] {
        guard pages.indices.contains(page) else { return [] }
        return Self.links(ofPage: page, of: ctx)
    }

    nonisolated static func links(ofPage page: Int, of ctx: UnsafeMutableRawPointer) -> [Link] {
        readAll(mdcore_paper_link(), { mdcore_paper_links(ctx, page, $0, $1) }).map { link in
            (String(decoding: UnsafeRawBufferPointer(start: link.target, count: link.length), as: UTF8.self),
             CGRect(x: link.x, y: link.y, width: link.w, height: link.h))
        }
    }

    /// The place, the pictures, and the tasks of a page of the last
    /// layout.
    nonisolated private static func page(_ page: Int, of ctx: UnsafeMutableRawPointer) -> Page {
        var top = 0.0, height = 0.0
        mdcore_paper_page(ctx, page, &top, &height)
        var out = Page(top: top, height: height)
        for image in readAll(mdcore_paper_image(), { mdcore_paper_images(ctx, page, $0, $1) }) {
            let address = String(decoding: UnsafeRawBufferPointer(start: image.address, count: image.length), as: UTF8.self)
            out.images.append((address, CGRect(x: image.x, y: image.y, width: image.w, height: image.h), image.radius))
        }
        for task in readAll(mdcore_task(), { mdcore_tasks(ctx, top, top + height, $0, $1) }) {
            out.tasks.append((CGRect(x: task.x, y: task.y - top, width: task.size, height: task.size), task.checked))
        }
        return out
    }

    /// A list of the core, read into a buffer that grows once when the
    /// core has more items than it holds.
    nonisolated private static func readAll<T>(_ empty: T, _ read: (UnsafeMutablePointer<T>, Int) -> Int) -> [T] {
        var out = [T](repeating: empty, count: 64)
        var count = out.withUnsafeMutableBufferPointer { read($0.baseAddress!, $0.count) }
        if count > out.count {
            out = [T](repeating: empty, count: count)
            count = out.withUnsafeMutableBufferPointer { read($0.baseAddress!, $0.count) }
        }
        return Array(out.prefix(min(count, out.count)))
    }
}

extension NativeImageStore.Pixels {
    nonisolated fileprivate var photo: CGImage? {
        let data = NSMutableData()
        guard let image = cgImage, let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return cgImage }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination), let provider = CGDataProvider(data: data) else { return image }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) ?? image
    }
}
