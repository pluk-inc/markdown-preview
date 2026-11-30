//
//  NativeImageLoader.swift
//  md-preview
//
//  What the native page needs of the picture of an image, read from its
//  file off the main thread.
//

import Foundation
import ImageIO

/// The core reads no file: it asks for the picture of an image by the
/// address that the image has in the source (`mdcore_image_wanted`), and
/// the view answers from here. The file of an address is the one that the
/// web page loads for it: resolved against the folder of the document,
/// and only a file that the page may load (`MarkdownAssetResolution`).
nonisolated enum NativeImageLoader {
    /// The sizes of the pictures of a document, one after the other:
    /// each is one small read of the start of a file.
    private static let sizeQueue = DispatchQueue(label: "sh.pluk.md-preview.native-image-sizes",
                                                 qos: .userInitiated)
    /// The pixels of a few pictures at one time, so a page of many
    /// pictures does not start a thread for each.
    private static let pixelQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "sh.pluk.md-preview.native-image-pixels"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 4
        return queue
    }()

    /// The size of the picture of an address, in pixels of its file as it
    /// shows (a photo that the camera held on its side is upright). `nil`
    /// for an address with no picture: no file of the document's folder,
    /// a file that is no image, or an address of the web, which the
    /// native page does not load yet.
    static func size(ofImageAt address: String, assetBase: URL?) -> CGSize? {
        // A document with no folder has no files, as in the web page.
        guard let source = source(ofImageAt: address, assetBase: assetBase),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0
        else { return nil }
        // The orientations 5 to 8 turn the picture by a quarter.
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        return (5...8).contains(orientation) ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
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

    /// The file of an address that the page may load, as an image source.
    private static func source(ofImageAt address: String, assetBase: URL?) -> CGImageSource? {
        guard assetBase != nil,
              let url = MarkdownLinkTarget.url(forHref: address, assetBase: assetBase),
              let file = MarkdownAssetResolution.servableFile(for: url)
        else { return nil }
        return CGImageSourceCreateWithURL(file.url as CFURL, nil)
    }

    /// The picture of an address at a size in pixels, upright. The file
    /// is decoded at that size, not at its own and then made smaller, so
    /// a large photo costs the memory of what the page shows. An image
    /// with more than one picture (an animation) gives its first one.
    static func pixels(ofImageAt address: String, assetBase: URL?, width: Int, height: Int) -> Pixels? {
        guard width > 0, height > 0, let source = source(ofImageAt: address, assetBase: assetBase) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        // The decoder gives the size that it has for the limit, with the
        // proportions of the file: that is the size of the pixels.
        let wide = image.width, high = image.height
        let bytesPerRow = wide * 4
        var bytes = Data(count: bytesPerRow * high)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: wide, height: high, bitsPerComponent: 8,
                bytesPerRow: bytesPerRow, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) else { return false }
            // The same size: each pixel is copied, in the form that the
            // core takes.
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: wide, height: high))
            return true
        }
        return drawn ? Pixels(bytes: bytes, width: wide, height: high, bytesPerRow: bytesPerRow) : nil
    }

    /// Reads the pixels of the picture of an address and gives them to
    /// `completion` on the main thread.
    static func loadPixels(ofImageAt address: String, assetBase: URL?, width: Int, height: Int,
                           completion: @escaping @MainActor @Sendable (Pixels?) -> Void) {
        pixelQueue.addOperation {
            let pixels = pixels(ofImageAt: address, assetBase: assetBase, width: width, height: height)
            DispatchQueue.main.async { completion(pixels) }
        }
    }

    /// Reads the sizes of the pictures of some addresses and gives them
    /// to `completion` on the main thread, in the order of the addresses
    /// and all at one time: the page then gets one new layout for all
    /// of them.
    static func loadSizes(ofImagesAt addresses: [String], assetBase: URL?,
                          completion: @escaping @MainActor @Sendable ([CGSize?]) -> Void) {
        sizeQueue.async {
            let sizes = addresses.map { size(ofImageAt: $0, assetBase: assetBase) }
            DispatchQueue.main.async { completion(sizes) }
        }
    }
}
