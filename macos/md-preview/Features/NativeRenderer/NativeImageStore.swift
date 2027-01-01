//
//  NativeImageStore.swift
//  md-preview
//
//  The pictures of the images of one document of the native page: read
//  from files or from the web, off the main thread.
//

#if canImport(AppKit)
import AppKit
#endif
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The core reads no file and no address: it asks for the picture of an
/// image by the address that the image has in the source
/// (`mdcore_image_wanted`), first for its size and later for its pixels,
/// and the view answers from a store. A store is of one document in one
/// folder; another document gets a new one.
///
/// An address is one of three things. A file of the document's folder is
/// the one that the web page loads for it: resolved against that folder,
/// and only a file that the page may load (`MarkdownAssetResolution`). An
/// address of the web is loaded with the cache of the system for such
/// loads, so a picture that was seen comes from the disk the next time.
/// And an address can have the picture in it (`data:`).
///
/// A picture is pixels (PNG, JPEG, and what else the system reads) or a
/// drawing of lines and curves (SVG), which has no pixels of its own: it
/// is drawn at each size that the page asks for. A picture that moves
/// (an animated GIF, PNG, or WebP) has more than one picture of pixels,
/// each with the time that it shows: the store gives one of them at a
/// time, and the view asks for the next one at its time.
///
/// One load for an address at a time: an ask for an address that is
/// loaded waits for that load. For the size of a picture of the web the
/// store reads only the start of it, so a document with many pictures
/// loads in full only the ones that the page shows. A few loads of the
/// web go on at one time, and `close` stops all of them.
actor NativeImageStore {
    /// The size of a picture.
    struct Size: Sendable {
        /// In points of the page. A pixel of a file is a point.
        var width: Double
        var height: Double
        /// How many pixels its file has across; 0 for a drawing, which
        /// has as many as are asked for.
        var pixelsWide: Int
    }

    /// The pixels of a picture, as the core takes them
    /// (`mdcore_set_image_pixels`): rows from the top down, 4 bytes for
    /// each pixel (blue, green, red, alpha), colors multiplied by the
    /// alpha, sRGB.
    struct Pixels: Sendable {
        let bytes: Data
        let width: Int
        let height: Int
        let bytesPerRow: Int
        /// For one picture of an animation.
        var animation: Animation?
        var isPhoto = false

        /// The format of the bytes, for CoreGraphics.
        static let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        /// The pixels as an image.
        var cgImage: CGImage? {
            guard let provider = CGDataProvider(data: bytes as CFData),
                  let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: bytesPerRow, space: space, bitmapInfo: CGBitmapInfo(rawValue: Self.bitmapInfo),
                           provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    /// What the view needs for the next picture of an animation.
    struct Animation: Sendable {
        /// Which picture of the animation this is, from 0.
        let frame: Int
        /// How long this picture shows, in seconds.
        let delay: Double
        /// How many times the animation plays; 0 for one with no end.
        let plays: Int
    }

    private let preview: NativeImageStore?
    private let assetBase: URL?
    private let loadsWebImages: Bool
    /// The bytes of an address of the web, or only its first bytes; nil
    /// for no picture.
    typealias WebLoader = @Sendable (_ url: URL, _ first: Int?) async -> WebPictureDownload.Loaded?
    private let webLoader: WebLoader
    private enum SizeRead {
        case queued, ready(Size?)
    }
    private var sizes: [String: SizeRead] = [:]
    private var loads: [String: Task<ImageRead?, Never>] = [:]
    /// The pictures that were loaded, while the system has room for them:
    /// an ask for other pixels of one (a wider window) needs no new load.
    private let pictures: NSCache<NSString, Picture> = {
        let cache = NSCache<NSString, Picture>()
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    /// - Parameters:
    ///   - assetBase: the folder of the document. `nil` for a document
    ///     with no file, which has no pictures of files.
    ///   - loadsWebImages: pictures of the web are loaded. With false,
    ///     an image with such an address has no picture.
    ///   - webLoader: loads a picture of the web, or its first bytes.
    init(assetBase: URL?, loadsWebImages: Bool, webLoader: @escaping WebLoader = WebPictureDownload.load) {
        preview = nil
        self.webLoader = webLoader
        self.assetBase = assetBase
        self.loadsWebImages = loadsWebImages
    }

    init(forPaper preview: NativeImageStore) {
        self.preview = preview
        assetBase = preview.assetBase
        loadsWebImages = preview.loadsWebImages
        webLoader = preview.webLoader
    }

    // MARK: - What the view asks for

    /// The document of the store shows no more: its loads stop, and each
    /// ask that waits or comes later has no answer.
    func close() {
        isClosed = true
        loads.values.forEach { $0.cancel() }
        sizes.removeAll()
        loads.removeAll()
        pictures.removeAllObjects()
    }

    /// The store's page shows another document now: it loads no picture.
    private(set) var isClosed = false

    func forget(_ addresses: some Sequence<String>) {
        for address in addresses {
            sizes[address] = nil
            loads.removeValue(forKey: address)?.cancel()
            pictures.removeObject(forKey: address as NSString)
        }
    }

    /// The sizes of the pictures of some addresses, given to `answer` on
    /// the main thread: the ones of files in one call, so the page gets
    /// one new layout for all of them; then the one of each picture of
    /// the web in a call of its own, when the read of its start ends.
    /// `nil` for an address with no picture.
    func sizes(of addresses: [String], reload: Bool = false,
               watch: (@MainActor @Sendable ([String: [AssetFile]]) -> ImageWatchRetry?)? = nil,
               answer: @escaping @MainActor @Sendable ([(address: String, size: Size?)]) -> Void) async {
        var web: [String] = []
        var files: [String: [AssetFile]] = [:]
        var local: [String] = []
        guard !isClosed, !Task.isCancelled else { return }
        if reload { forget(addresses) }
        for address in addresses {
            if sizes[address] == nil { sizes[address] = .queued }
            let source = source(of: address)
            if case .web = source { web.append(address); continue }
            if watch != nil {
                let paths = watchFiles(source)
                if reload || !paths.isEmpty { files[address] = paths }
            }
            local.append(address)
        }
        if !files.isEmpty, let watch, let retry = await watch(files) {
            await withCheckedContinuation { ready in
                retry.closing.notify(queue: .main) { ready.resume() }
            }
            guard !isClosed, !Task.isCancelled else { return }
            files.removeAll()
            for address in retry.addresses where sizes[address] != nil {
                files[address] = watchFiles(source(of: address))
            }
            if !files.isEmpty { _ = await watch(files) }
        }
        var answers: [(address: String, size: Size?)] = []
        for address in local { answers.append((address, await size(of: address))) }
        if !answers.isEmpty { await answer(answers) }
        guard !web.isEmpty else { return }
        await withTaskGroup(of: Void.self) { group in
            for address in web {
                group.addTask {
                    let size = await self.size(of: address)
                    await MainActor.run { answer([(address, size)]) }
                }
            }
        }
    }

    /// The pixels of the picture of an address at a size. `frame`: which
    /// picture of an animation, where the one after the last is the
    /// first; each other picture has only one.
    func pixels(of address: String, width: Int, height: Int, frame: Int = 0) async -> Pixels? {
        var result = await read(address, first: nil)
        while case .header = result { result = await read(address, first: nil) }
        guard case .picture(let picture) = result else { return nil }
        // Not in the turn of the store: a picture that the system draws
        // slowly (a drawing with many parts, a very large photo) does not
        // hold the sizes and the pixels of the other pictures.
        return await Task.detached(priority: .userInitiated) {
            picture.pixels(width: width, height: height, frame: frame)
        }.value
    }

    private func size(of address: String) async -> Size? {
        if case .queued = sizes[address] { _ = await read(address, first: Self.startLength) }
        guard case .ready(let size) = sizes[address] else { return nil }
        return size
    }

    // MARK: - Where the bytes of a picture are

    private enum Source {
        case file(AssetFile, asset: URL)
        case web(URL)
        /// A picture in its address, with the type that the address names.
        case bytes(Data, isDrawing: Bool)
    }

    private func watchFiles(_ source: Source?) -> [AssetFile] {
        guard case .file(let file, let asset) = source else { return [] }
        let path = URL(fileURLWithPath: asset.path, isDirectory: false)
        guard path != file.url, let link = AssetFile(path, link: true),
              path.resolvingSymlinksInPath() == file.url else { return [file] }
        return [file, link]
    }

    private func source(of address: String) -> Source? {
        guard let url = MarkdownLinkTarget.url(forHref: address, assetBase: assetBase) else { return nil }
        switch url.scheme?.lowercased() {
        case "http", "https":
            // An address with no TLS as one with it: the system loads no
            // other, and most hosts of pictures have the two.
            guard loadsWebImages, let secure = SecureWebAddress.url(url.absoluteString) else { return nil }
            return .web(secure)
        case "data":
            // The system reads the address: its bytes.
            guard let data = try? Data(contentsOf: url) else { return nil }
            return .bytes(data, isDrawing: address.lowercased().hasPrefix("data:image/svg+xml"))
        case MarkdownAssetResolution.scheme:
            // A document with no folder has no files, as in the web page.
            guard assetBase != nil, let media = MarkdownAssetResolution.servableFile(for: url) else { return nil }
            return .file(media.file, asset: url)
        default:
            return nil
        }
    }

    // MARK: - Loads of the web

    /// How much of a picture of the web is read for its size.
    private static let startLength = 64 * 1024

    /// How many loads of the web go on at one time. A server that gives
    /// all of a picture when only its start is asked for makes each load
    /// for a size a load of a whole picture: the limit is also one of
    /// the memory of the loads together.
    private static let mostDownloads = 6

    private enum ImageRead: Sendable {
        case header(Size?)
        case needsFullDownload
        case picture(Picture)

        var size: Size? {
            switch self {
            case .header(let size): return size
            case .needsFullDownload: return nil
            case .picture(let picture): return picture.size
            }
        }
    }

    private struct Download {
        let ticket: UUID
        var first: Int?
        var task: Task<Void, Never>?
        var readers: [UUID: CheckedContinuation<ImageRead?, Never>] = [:]
    }

    private var downloads: [URL: Download] = [:]
    private var queue: ArraySlice<(url: URL, ticket: UUID)> = []
    private var running = 0

    private func download(_ url: URL, address: String, first: Int?) async -> ImageRead? {
        guard !Task.isCancelled else { return nil }
        if let picture = cached(address) { return .picture(picture) }
        if first != nil, case .ready(let size?) = sizes[address] { return .header(size) }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { reader in
                downloads[url, default: Download(ticket: id, first: first)].readers[id] = reader
                guard downloads[url]?.readers.count == 1 else { return }
                queue.append((url, id))
                startNextDownload()
            }
        } onCancel: {
            Task { await self.cancelDownload(url, reader: id) }
        }
    }

    private func cancelDownload(_ url: URL, reader: UUID) {
        downloads[url]?.readers.removeValue(forKey: reader)?.resume(returning: nil)
        guard downloads[url]?.readers.isEmpty == true else { return }
        downloads.removeValue(forKey: url)?.task?.cancel()
        if queue.count > 2 * max(0, downloads.count - running) {
            queue = queue.filter { downloads[$0.url]?.ticket == $0.ticket }[...]
        }
    }

    private func startNextDownload() {
        while running < Self.mostDownloads, let (url, ticket) = queue.popFirst() {
            if queue.isEmpty { queue = [] }
            guard let download = downloads[url], download.ticket == ticket else { continue }
            running += 1
            downloads[url]?.task = Task { [first = download.first] in
                let result = await readWebPicture(url, first: first)
                running -= 1
                defer { startNextDownload() }
                guard !Task.isCancelled else { return }
                if case .needsFullDownload = result {
                    downloads[url]?.first = nil
                    downloads[url]?.task = nil
                    queue.append((url, ticket))
                } else if let finished = downloads.removeValue(forKey: url) {
                    for reader in finished.readers.values { reader.resume(returning: result) }
                }
            }
        }
    }

    private func readWebPicture(_ url: URL, first: Int?) async -> ImageRead? {
        guard !Task.isCancelled else { return nil }
        guard let response = await webLoader(url, first) else { return first == nil ? nil : .header(nil) }
        guard !Task.isCancelled else { return nil }
        if first != nil, !response.whole {
            guard !response.isDrawing else { return .needsFullDownload }
            let source = CGImageSourceCreateIncremental(nil)
            CGImageSourceUpdateData(source, response.data as CFData, false)
            return Picture.size(of: source).map(ImageRead.header) ?? .needsFullDownload
        }
        return Picture(bytes: response.data, isDrawing: response.isDrawing).map(ImageRead.picture)
    }

    // MARK: - A picture

    /// A picture that is read: pixels, or a drawing. Only the store uses
    /// it. Its pixels are made outside the turn of the store, so it has
    /// a lock: one call at a time for one picture, and the calls of two
    /// pictures at the same time.
    private final class Picture: @unchecked Sendable {
        private enum Form {
            case pixels(CGImageSource)
            #if canImport(AppKit)
            case drawing(NSImage)
            #endif
            /// A drawing that the core draws itself, with its animation.
            case vector(any NativeVectorDrawing)
        }

        let byteCount: Int
        private let form: Form
        private let lock = NSLock()

        /// From a file of pixels, read from the disk as far as an ask
        /// needs it (its start for its size), or from an SVG file.
        init?(file: URL) {
            byteCount = 0
            if let pixels = CGImageSourceCreateWithURL(file as CFURL, nil), CGImageSourceGetCount(pixels) > 0 {
                form = .pixels(pixels)
            } else if file.pathExtension.lowercased() == "svg", let data = try? Data(contentsOf: file),
                      let form = Self.drawingForm(data) {
                self.form = form
            } else {
                return nil
            }
        }

        /// From the bytes of a picture. `isDrawing`: their type says that
        /// they are SVG; with false, bytes that start as SVG are read as
        /// one too (a server that names no type).
        init?(bytes: Data, isDrawing: Bool) {
            byteCount = bytes.count
            if !isDrawing, let pixels = CGImageSourceCreateWithData(bytes as CFData, nil), CGImageSourceGetCount(pixels) > 0 {
                form = .pixels(pixels)
            } else if isDrawing || String(decoding: bytes.prefix(4096), as: UTF8.self).contains("<svg"),
                      let form = Self.drawingForm(bytes) {
                self.form = form
            } else {
                return nil
            }
        }

        /// The form of an SVG drawing: the core's own, for a file that
        /// the core draws (the system draws no animation, no blur, and no
        /// length of a text); the system's for each other.
        private static func drawingForm(_ data: Data) -> Form? {
            if let vector = NativeVectorDrawings.open?(data) { return .vector(vector) }
            #if canImport(AppKit)
            return drawing(data).map { .drawing($0) }
            #else
            return nil
            #endif
        }

        /// How many pictures a second an animation of a drawing has.
        private static let vectorFramesPerSecond = 20.0
        /// No animation of a drawing is longer, in seconds (the core
        /// takes none; this is for the count of its pictures).
        private static let vectorLongest = 600.0

        #if canImport(AppKit)
        /// An SVG drawing from its bytes. Not each format that the system
        /// reads here (a PDF), which the web page shows as no picture:
        /// the caller knows that the bytes are SVG.
        private static func drawing(_ data: Data) -> NSImage? {
            // With the regions of its masks near the picture: the system
            // draws a mask of all of a very large region, in seconds.
            guard let image = NSImage(data: NativeSVGMasks.limited(data)), image.size.width > 0,
                  image.size.height > 0 else { return nil }
            return image
        }
        #endif

        var size: Size? {
            lock.lock()
            defer { lock.unlock() }
            switch form {
            #if canImport(AppKit)
            case .drawing(let image):
                return Size(width: image.size.width, height: image.size.height, pixelsWide: 0)
            #endif
            case .vector(let vector):
                return Size(width: vector.width, height: vector.height, pixelsWide: 0)
            case .pixels(let source):
                return Self.size(of: source)
            }
        }

        static func size(of source: CGImageSource) -> Size? {
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
                  let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
                  width > 0, height > 0 else { return nil }
            // The orientations 5 to 8 turn the picture by a quarter: a
            // photo that the camera held on its side is upright.
            let turned = (5...8).contains((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1)
            return Size(width: turned ? height : width, height: turned ? width : height,
                        pixelsWide: Int(turned ? height : width))
        }

        /// The picture at a size in pixels, upright. A file of pixels is
        /// decoded at that size, not at its own and then made smaller, so
        /// a large photo costs the memory of what the page shows.
        /// `frame`: which picture of an animation.
        func pixels(width: Int, height: Int, frame: Int = 0) -> Pixels? {
            guard width > 0, height > 0 else { return nil }
            lock.lock()
            defer { lock.unlock() }
            // A very high picture in a narrow place (a drawing that says
            // it is a thousand times as high as wide) gets fewer pixels
            // than its place has, with the same proportions: the page
            // makes them larger.
            let most = Self.mostPixelsOnASide
            let less = min(1, Double(most) / Double(max(width, height)))
            let width = max(Int(Double(width) * less), 1), height = max(Int(Double(height) * less), 1)
            switch form {
            case .pixels(let source) where timing != nil:
                return animationPixels(of: source, width: width, height: height, frame: frame)
            case .pixels(let source):
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: max(width, height),
                ]
                guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
                // The decoder gives the size that it has for the limit,
                // with the proportions of the file. Each pixel is copied,
                // in the form that the core takes.
                var pixels = Self.bitmap(width: image.width, height: image.height) { context, all in
                    context.interpolationQuality = .none
                    context.draw(image, in: all)
                }
                let type = (CGImageSourceGetType(source) as String?).flatMap { UTType($0) }
                let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
                pixels?.isPhoto = (type == .jpeg || type == .heic) && properties?[kCGImagePropertyHasAlpha] as? Bool != true
                return pixels
            #if canImport(AppKit)
            case .drawing(let drawing):
                // A drawing is drawn at the size that is asked for.
                return Self.bitmap(width: width, height: height) { context, all in
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                    drawing.draw(in: all, from: .zero, operation: .sourceOver, fraction: 1)
                    NSGraphicsContext.restoreGraphicsState()
                }
            #endif
            case .vector(let vector):
                // At the size that is asked for, at the time of the
                // picture of its animation: so many pictures a second,
                // and after the last one the first.
                // One that plays one time has one picture more: its end.
                let duration = min(max(vector.duration, 0), Self.vectorLongest)
                let frames = max(Int((duration * Self.vectorFramesPerSecond).rounded(.up)), 1) + (vector.repeats ? 0 : 1)
                let frame = max(frame, 0) % frames
                let time = min(Double(frame) / Self.vectorFramesPerSecond, duration)
                guard let bytes = vector.draw(time: time, width: width, height: height) else { return nil }
                var pixels = Pixels(bytes: bytes, width: width, height: height, bytesPerRow: width * 4)
                if vector.duration > 0 {
                    pixels.animation = Animation(frame: frame, delay: 1 / Self.vectorFramesPerSecond, plays: vector.repeats ? 0 : 1)
                }
                return pixels
            }
        }

        /// The formats with animations, with the keys of the time of a
        /// picture and of the number of plays.
        nonisolated(unsafe) private static let animated: [(format: CFString, delay: CFString, clampedDelay: CFString, plays: CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime,
             kCGImagePropertyGIFDelayTime, kCGImagePropertyGIFLoopCount),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime,
             kCGImagePropertyAPNGDelayTime, kCGImagePropertyAPNGLoopCount),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime,
             kCGImagePropertyWebPDelayTime, kCGImagePropertyWebPLoopCount),
        ]

        /// The times of the pictures of an animation and how many times
        /// it plays (0: with no end), read from the file one time.
        private struct Timing {
            let delays: [Double]
            let plays: Int
        }

        /// A picture of an animation is decoded at the size of the file
        /// (the decoder makes each one from the one before): an
        /// animation with more pixels than this (64 MB for each picture)
        /// does not move, and shows its first picture at the size of
        /// its place, as a picture that is none.
        private static let mostAnimatedPixels = 4096 * 4096

        /// `nil` for a file with one picture, for a file with many that
        /// is no animation (the pages of a TIFF, the sizes of an icon),
        /// and for an animation that is too large to move.
        private lazy var timing: Timing? = {
            guard case .pixels(let source) = form else { return nil }
            let frames = CGImageSourceGetCount(source)
            guard frames > 1, let size = Self.size(of: source),
                  size.width * size.height <= Double(Self.mostAnimatedPixels), let file = CGImageSourceCopyProperties(source, nil) as? [CFString: Any],
                  let keys = Self.animated.first(where: { file[$0.format] != nil }) else { return nil }
            var delays: [Double] = []
            for frame in 0..<frames {
                guard let picture = (CGImageSourceCopyPropertiesAtIndex(source, frame, nil) as? [CFString: Any])?[keys.format]
                        as? [CFString: Any],
                      let delay = ((picture[keys.delay] ?? picture[keys.clampedDelay]) as? NSNumber)?.doubleValue else { return nil }
                // A time of a hundredth of a second or less is a tenth,
                // as in each browser: such files were made for that.
                delays.append(delay < 0.011 ? 0.1 : delay)
            }
            let plays = ((file[keys.format] as? [CFString: Any])?[keys.plays] as? NSNumber)?.intValue ?? 0
            return Timing(delays: delays, plays: max(plays, 0))
        }()

        /// It has more than one picture, each with its time.
        var isAnimation: Bool {
            lock.lock()
            defer { lock.unlock() }
            if case .vector(let vector) = form { return vector.duration > 0 }
            return timing != nil
        }

        /// One picture of an animation, complete (the decoder puts a
        /// picture that has only what changed on the ones before it),
        /// drawn one time into the form that the core takes. The picture
        /// after the last is the first.
        private func animationPixels(of source: CGImageSource, width: Int, height: Int, frame: Int) -> Pixels? {
            guard let timing else { return nil }
            let frame = max(frame, 0) % timing.delays.count
            guard let image = CGImageSourceCreateImageAtIndex(source, frame, nil) else { return nil }
            // In the size that is asked for, and not larger than the file.
            let less = min(1, Double(max(width, height)) / Double(max(image.width, image.height)))
            var pixels = Self.bitmap(width: max(Int((Double(image.width) * less).rounded()), 1),
                                     height: max(Int((Double(image.height) * less).rounded()), 1)) { context, all in
                context.interpolationQuality = less == 1 ? .none : .medium
                context.draw(image, in: all)
            }
            pixels?.animation = Animation(frame: frame, delay: timing.delays[frame], plays: timing.plays)
            return pixels
        }

        /// No picture has more pixels on a side: 256 MB of pixels at
        /// the most, and a size that the GPU takes as one texture.
        private static let mostPixelsOnASide = 8192

        private static func bitmap(width: Int, height: Int, draw: (CGContext, CGRect) -> Void) -> Pixels? {
            guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            let bytesPerRow = width * 4
            var bytes = Data(count: bytesPerRow * height)
            let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow, space: space,
                    bitmapInfo: Pixels.bitmapInfo
                ) else { return false }
                draw(context, CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            return drawn ? Pixels(bytes: bytes, width: width, height: height, bytesPerRow: bytesPerRow) : nil
        }
    }

    private func read(_ address: String, first: Int?) async -> ImageRead? {
        guard !isClosed, !Task.isCancelled else { return nil }
        if let kept = cached(address) {
            if case .queued = sizes[address] { sizes[address] = .ready(kept.size) }
            return .picture(kept)
        }
        if let load = loads[address] { return await load.value }
        let load = Task<ImageRead?, Never> {
            guard !Task.isCancelled else { return nil }
            let result = await loadImage(address, first: first)
            guard !Task.isCancelled else { return nil }
            loads[address] = nil
            if case .queued = sizes[address] { sizes[address] = .ready(result?.size) }
            return result
        }
        loads[address] = load
        return await load.value
    }

    private func loadImage(_ address: String, first: Int?) async -> ImageRead? {
        switch source(of: address) {
        case .web(let url):
            let result = await (preview ?? self).download(url, address: address, first: first)
            guard case .picture(let picture) = result else { return result }
            return keep(picture, for: address)
        case .file(let asset, _):
            let file = asset.url
            // Not kept: a file is opened again with no cost. But an
            // animation is: its decoder makes each picture from the one
            // before, and a new one starts at the first each time.
            guard let picture = Picture(file: file) else { return nil }
            guard picture.isAnimation else { return .picture(picture) }
            let length = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            return keep(picture, for: address, cost: length)
        case .bytes(let data, let isDrawing):
            return keep(Picture(bytes: data, isDrawing: isDrawing), for: address)
        case nil: return nil
        }
    }

    private func cached(_ address: String) -> Picture? {
        pictures.object(forKey: address as NSString)
    }

    private func keep(_ picture: Picture?, for address: String, cost: Int? = nil) -> ImageRead? {
        guard let picture, !Task.isCancelled else { return nil }
        pictures.setObject(picture, forKey: address as NSString, cost: cost ?? picture.byteCount)
        return .picture(picture)
    }
}

/// An SVG drawing that the core draws itself (`mdcore_svg_open`): one
/// with an animation in it, of the kind that an export tool writes. The
/// store reads no core: the app gives it the way to open one, so the
/// tests of the store, which have no core, use the system for each SVG.
nonisolated protocol NativeVectorDrawing: AnyObject, Sendable {
    /// Its size in points.
    var width: Double { get }
    var height: Double { get }
    /// How long its animation is in seconds; 0 for one that does not
    /// move. `repeats`: it starts again at its end.
    var duration: Double { get }
    var repeats: Bool { get }
    /// Its pixels at a time, as the core takes them: `width` by `height`,
    /// rows from the top down, 4 bytes for each pixel.
    func draw(time: Double, width: Int, height: Int) -> Data?
}

nonisolated enum NativeVectorDrawings {
    /// Opens the bytes of an SVG as a drawing of the core; `nil` for a
    /// file that the core does not draw. Set one time, when the app
    /// starts its first native page.
    nonisolated(unsafe) static var open: (@Sendable (Data) -> any NativeVectorDrawing?)?
}
