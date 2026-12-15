//
//  WebPictureDownload.swift
//  md-preview
//
//  The load of a picture of the web for the native page: in the app in
//  its own process, and in a Quick Look preview in the service of the
//  extension (`quick-look-web-pictures`), as the system gives the
//  extension no network.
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

    /// The service that loads for this process: the one of the Quick
    /// Look extension. Nil in the app, which loads itself.
    private static let serviceName: String? = Bundle.main.bundleURL.pathExtension == "appex"
        ? Bundle.main.bundleIdentifier.map { $0 + ".web-pictures" } : nil

    /// The bytes of an address of the web, or only its first `limit`
    /// bytes. `nil` for a load that failed, an answer that is no
    /// success, and a picture that is too large.
    static func download(_ url: URL, first limit: Int? = nil) async -> Loaded? {
        guard let serviceName else { return await load(url, first: limit) }
        return await WebPictureServiceClient.shared.download(url, first: limit, from: serviceName)
    }

    /// `download` in this process. The body of an answer that is no
    /// success or too large is not read.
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
/// the bytes (nil for no picture), `whole`, and `isDrawing`.
@objc nonisolated protocol WebPictureService {
    func download(_ address: String, first limit: Int, reply: @escaping @Sendable (Data?, Bool, Bool) -> Void)
}

/// The connection of the extension to its service, made for the first
/// load and made again after the system stopped the service.
private nonisolated final class WebPictureServiceClient: @unchecked Sendable {
    static let shared = WebPictureServiceClient()
    private let lock = NSLock()
    private var connection: NSXPCConnection?

    private func connection(to name: String) -> NSXPCConnection {
        lock.lock()
        defer { lock.unlock() }
        if let connection { return connection }
        let made = NSXPCConnection(serviceName: name)
        made.remoteObjectInterface = NSXPCInterface(with: WebPictureService.self)
        made.invalidationHandler = { [weak self] in
            guard let self else { return }
            lock.lock()
            connection = nil
            lock.unlock()
        }
        made.resume()
        connection = made
        return made
    }

    func download(_ url: URL, first limit: Int?, from name: String) async -> WebPictureDownload.Loaded? {
        let connection = connection(to: name)
        return await withCheckedContinuation { continuation in
            // The system calls one of the two: the answer, or this for a
            // connection that failed.
            let service = connection.remoteObjectProxyWithErrorHandler { _ in
                continuation.resume(returning: nil)
            } as? WebPictureService
            guard let service else { return continuation.resume(returning: nil) }
            service.download(url.absoluteString, first: limit ?? 0) { data, whole, isDrawing in
                continuation.resume(returning: data.map { .init(data: $0, whole: whole, isDrawing: isDrawing) })
            }
        }
    }
}
