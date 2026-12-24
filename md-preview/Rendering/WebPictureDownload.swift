//
//  WebPictureDownload.swift
//  md-preview
//
//  The load of a picture of the web for the native page. The app runs it
//  in its own process. The system gives a Quick Look extension no
//  network, so a preview asks the service of the extension
//  (`quick-look-web-pictures`), which runs it.
//

import Foundation

nonisolated enum WebPictureDownload {
    /// `whole`: the bytes are all of the picture (also for a server that
    /// gives all of it when only its start is asked for). `isDrawing`:
    /// the type of the answer says that the bytes are SVG.
    struct Loaded: Sendable {
        let data: Data
        let whole: Bool
        let isDrawing: Bool
    }

    /// A picture of the web larger than this is not loaded: the page
    /// shows its box.
    static let largest = 64 * 1024 * 1024

    /// With the system's cache for loads on the disk, and with no cookie,
    /// so a server of pictures cannot follow a reader from one document
    /// to the next.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 30
        // On the disk only: the store keeps what it uses in memory.
        configuration.urlCache = URLCache(memoryCapacity: 0, diskCapacity: 256 * 1024 * 1024,
                                          directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
                                              .first?.appendingPathComponent("NativeImages", isDirectory: true))
        return URLSession(configuration: configuration)
    }()

    /// The bytes of an address of the web, or only its first `limit`
    /// bytes. `nil` for a load that failed, an answer that is no
    /// success, and a picture that is too large; the body of such an
    /// answer is not read.
    static func load(_ url: URL, first limit: Int? = nil) async -> Loaded? {
        var request = URLRequest(url: url)
        if let limit { request.setValue("bytes=0-\(limit - 1)", forHTTPHeaderField: "Range") }
        guard let (bytes, response) = try? await session.bytes(for: request) else { return nil }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(status), response.expectedContentLength <= Int64(largest) else { return nil }
        var data = Data()
        data.reserveCapacity(max(0, min(Int(response.expectedContentLength), largest)))
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > largest { return nil }
            }
        } catch {
            return nil
        }
        guard !data.isEmpty else { return nil }
        // 206: the server gave the part that was asked for.
        return Loaded(data: data, whole: status != 206, isDrawing: response.mimeType?.lowercased() == "image/svg+xml")
    }
}

/// What the service of the Quick Look extension does: `WebPictureDownload.load`
/// for an `https` address. `limit` 0: all of the picture. The answer is
/// the bytes (nil for no picture), `whole`, and `isDrawing`. `request`
/// names the load for `cancel`, which stops a load that no page waits
/// for (the reader went to the next preview).
@objc nonisolated protocol WebPictureService {
    func download(_ address: String, first limit: Int, request: String,
                  reply: @escaping @Sendable (Data?, Bool, Bool) -> Void)
    func cancel(_ request: String)
}
