//
//  NativeImageLoader.swift
//  md-preview
//
//  What the native page needs of the picture of an image, read from its
//  file or from the web, off the main thread.
//

import AppKit
import ImageIO

/// The core reads no file and no address: it asks for the picture of an
/// image by the address that the image has in the source
/// (`mdcore_image_wanted`), and the view answers from here.
///
/// An address is one of three things. A file of the document's folder is
/// the one that the web page loads for it: resolved against that folder,
/// and only a file that the page may load (`MarkdownAssetResolution`). An
/// address of the web (`http`, `https`) is loaded with the cache of the
/// system for such loads, so a picture that was seen comes from the disk
/// the next time. And an address can have the picture in it (`data:`).
///
/// A picture is pixels (PNG, JPEG, and what else the system reads) or a
/// drawing of lines and curves (SVG), which has no pixels of its own: it
/// is drawn at each size that the page asks for.
nonisolated enum NativeImageLoader {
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
    }

    /// The pixels of a few pictures at one time, so a page of many
    /// pictures does not start a thread for each.
    private static let pixelQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "sh.pluk.md-preview.native-image-pixels"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 4
        return queue
    }()

    // MARK: - Where the bytes of a picture are

    private enum Source {
        case file(URL)
        case web(URL)
        case bytes(Data)
    }

    /// A picture of the web larger than this is not kept: the page shows
    /// its box.
    private static let largestDownload = 64 * 1024 * 1024

    /// Loads of the web: with the system's cache for them on the disk,
    /// and with no cookie, so a server of pictures cannot follow a reader
    /// from one document to the next.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 30
        configuration.urlCache = URLCache(memoryCapacity: 16 * 1024 * 1024, diskCapacity: 256 * 1024 * 1024,
                                          directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
                                              .first?.appendingPathComponent("NativeImages", isDirectory: true))
        return URLSession(configuration: configuration)
    }()

    /// The bytes of the pictures of the web that the page asked for a
    /// short time ago: the size of a picture and then its pixels are two
    /// asks, and one load.
    /// The system's cache takes calls from each thread.
    nonisolated(unsafe) private static let downloads: NSCache<NSURL, NSData> = {
        let cache = NSCache<NSURL, NSData>()
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    private static func source(ofImageAt address: String, assetBase: URL?) -> Source? {
        guard let url = MarkdownLinkTarget.url(forHref: address, assetBase: assetBase) else { return nil }
        switch url.scheme?.lowercased() {
        case "http", "https":
            return .web(url)
        case "data":
            // The system reads the address: its type and its bytes.
            return (try? Data(contentsOf: url)).map(Source.bytes)
        case MarkdownAssetResolution.scheme:
            // A document with no folder has no files, as in the web page.
            guard assetBase != nil, let file = MarkdownAssetResolution.servableFile(for: url) else { return nil }
            return .file(file.url)
        default:
            return nil
        }
    }

    /// The bytes of a picture of the web, from the short list or from a
    /// load. `nil` for a load that failed, an answer that is no success,
    /// and a picture that is too large.
    private static func download(_ url: URL) async -> Data? {
        if let known = downloads.object(forKey: url as NSURL) { return known as Data }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
              !data.isEmpty, data.count <= largestDownload else { return nil }
        downloads.setObject(data as NSData, forKey: url as NSURL, cost: data.count)
        return data
    }

    // MARK: - A picture from its bytes

    /// A picture that is read: pixels, or a drawing.
    private enum Picture: @unchecked Sendable {
        case pixels(CGImageSource)
        case drawing(NSImage)

        init?(file: URL) {
            // A file of pixels is read from the disk as far as an ask
            // needs it: its start for its size.
            if let pixels = CGImageSourceCreateWithURL(file as CFURL, nil), CGImageSourceGetCount(pixels) > 0 {
                self = .pixels(pixels)
            } else if let data = try? Data(contentsOf: file), let drawing = Self.drawing(data) {
                self = .drawing(drawing)
            } else {
                return nil
            }
        }

        init?(bytes: Data) {
            if let pixels = CGImageSourceCreateWithData(bytes as CFData, nil), CGImageSourceGetCount(pixels) > 0 {
                self = .pixels(pixels)
            } else if let drawing = Self.drawing(bytes) {
                self = .drawing(drawing)
            } else {
                return nil
            }
        }

        /// An SVG drawing from its bytes. Only bytes that start as one:
        /// the system would read other formats here too (a PDF), which
        /// the web page does not show as a picture.
        private static func drawing(_ data: Data) -> NSImage? {
            let start = String(decoding: data.prefix(2048), as: UTF8.self)
            guard start.contains("<svg"), let image = NSImage(data: data),
                  image.size.width > 0, image.size.height > 0 else { return nil }
            return image
        }

        var size: Size? {
            switch self {
            case .drawing(let image):
                return Size(width: image.size.width, height: image.size.height, pixelsWide: 0)
            case .pixels(let source):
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
        }

        /// The picture at a size in pixels, upright. A file of pixels is
        /// decoded at that size, not at its own and then made smaller, so
        /// a large photo costs the memory of what the page shows. An
        /// image with more than one picture (an animation) gives its
        /// first one.
        func pixels(width: Int, height: Int) -> Pixels? {
            guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            var image: CGImage?
            var wide = width, high = height
            if case .pixels(let source) = self {
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: max(width, height),
                ]
                guard let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
                // The decoder gives the size that it has for the limit,
                // with the proportions of the file.
                image = decoded
                wide = decoded.width
                high = decoded.height
            }
            let bytesPerRow = wide * 4
            var bytes = Data(count: bytesPerRow * high)
            let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(
                    data: buffer.baseAddress, width: wide, height: high, bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
                ) else { return false }
                let all = CGRect(x: 0, y: 0, width: wide, height: high)
                if let image {
                    // The same size: each pixel is copied, in the form
                    // that the core takes.
                    context.interpolationQuality = .none
                    context.draw(image, in: all)
                } else if case .drawing(let drawing) = self {
                    // A drawing is drawn at the size that is asked for.
                    let graphics = NSGraphicsContext(cgContext: context, flipped: false)
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = graphics
                    drawing.draw(in: all, from: .zero, operation: .sourceOver, fraction: 1)
                    NSGraphicsContext.restoreGraphicsState()
                }
                return true
            }
            return drawn ? Pixels(bytes: bytes, width: wide, height: high, bytesPerRow: bytesPerRow) : nil
        }
    }

    /// The picture of an address: read from its file, or loaded.
    private static func picture(ofImageAt address: String, assetBase: URL?) async -> Picture? {
        switch source(ofImageAt: address, assetBase: assetBase) {
        case .file(let file):
            return Picture(file: file)
        case .bytes(let data):
            return Picture(bytes: data)
        case .web(let url):
            return await download(url).flatMap { Picture(bytes: $0) }
        case nil:
            return nil
        }
    }

    // MARK: - What the view asks for

    /// Reads the sizes of the pictures of some addresses and gives them
    /// to `completion` on the main thread: the ones of files in one call,
    /// in the order of the addresses, so the page gets one new layout for
    /// all of them; then the one of each picture of the web in a call of
    /// its own, when its load ends. `nil` for an address with no picture.
    static func loadSizes(ofImagesAt addresses: [String], assetBase: URL?,
                          completion: @escaping @MainActor @Sendable ([(address: String, size: Size?)]) -> Void) {
        Task.detached(priority: .userInitiated) {
            var local: [(address: String, size: Size?)] = []
            var remote: [String] = []
            for address in addresses {
                if case .web = source(ofImageAt: address, assetBase: assetBase) {
                    remote.append(address)
                } else {
                    local.append((address, await picture(ofImageAt: address, assetBase: assetBase)?.size))
                }
            }
            if !local.isEmpty {
                let answers = local
                await MainActor.run { completion(answers) }
            }
            await withTaskGroup(of: Void.self) { group in
                for address in remote {
                    group.addTask {
                        let size = await picture(ofImageAt: address, assetBase: assetBase)?.size
                        await MainActor.run { completion([(address, size)]) }
                    }
                }
            }
        }
    }

    /// Reads the pixels of the picture of an address at a size and gives
    /// them to `completion` on the main thread.
    static func loadPixels(ofImageAt address: String, assetBase: URL?, width: Int, height: Int,
                           completion: @escaping @MainActor @Sendable (Pixels?) -> Void) {
        Task.detached(priority: .userInitiated) {
            let picture = await picture(ofImageAt: address, assetBase: assetBase)
            // The decode on the queue with a limit, not on a thread of
            // the tasks, which has few.
            pixelQueue.addOperation {
                let pixels = picture?.pixels(width: width, height: height)
                DispatchQueue.main.async { completion(pixels) }
            }
        }
    }
}
