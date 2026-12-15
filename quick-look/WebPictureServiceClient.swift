//
//  WebPictureServiceClient.swift
//  quick-look
//

import Foundation

/// The connection of the extension to its service, made for the first
/// load and made again after the system stopped the service.
nonisolated final class WebPictureServiceClient: @unchecked Sendable {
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

    /// The service has the id of the extension, with this end.
    private static let serviceName = (Bundle.main.bundleIdentifier ?? "") + ".web-pictures"

    private func cancel(_ request: String) {
        let open = lock.withLock { connection }
        (open?.remoteObjectProxy as? WebPictureService)?.cancel(request)
    }

    func download(_ url: URL, first limit: Int?) async -> WebPictureDownload.Loaded? {
        let connection = connection(to: Self.serviceName)
        let request = UUID().uuidString
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // The system calls one of the two: the answer, or this for
                // a connection that failed.
                let service = connection.remoteObjectProxyWithErrorHandler { _ in
                    continuation.resume(returning: nil)
                } as? WebPictureService
                guard let service else { return continuation.resume(returning: nil) }
                service.download(url.absoluteString, first: limit ?? 0, request: request) { data, whole, isDrawing in
                    continuation.resume(returning: data.map { .init(data: $0, whole: whole, isDrawing: isDrawing) })
                }
            }
        } onCancel: {
            // The page of the load is gone: the service stops the load,
            // and its answer of no picture ends the wait.
            self.cancel(request)
        }
    }
}
