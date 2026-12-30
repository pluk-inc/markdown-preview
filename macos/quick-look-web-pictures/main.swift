//
//  main.swift
//  quick-look-web-pictures
//
//  The service of the Quick Look extension that loads the pictures of the
//  web for a preview in the native page. The system gives a Quick Look
//  extension no network, also with the entitlement for it; this service
//  has a sandbox of its own, with the network and no files. It only loads
//  the bytes of an `https` address, with the limits of the app
//  (`WebPictureDownload`).
//

import Foundation

final class WebPictureLoader: NSObject, NSXPCListenerDelegate, WebPictureService, @unchecked Sendable {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: WebPictureService.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    private let lock = NSLock()
    private var loads: [String: Task<Void, Never>] = [:]

    func download(_ address: String, first limit: Int, request: String,
                  reply: @escaping @Sendable (Data?, Bool, Bool) -> Void) {
        guard let url = SecureWebAddress.url(address) else { return reply(nil, false, false) }
        // Made inside the lock: the load takes itself off the list only
        // after it is on it.
        lock.withLock {
            loads[request] = Task {
                let loaded = await WebPictureDownload.load(url, first: limit > 0 ? limit : nil)
                self.lock.withLock { _ = self.loads.removeValue(forKey: request) }
                reply(loaded?.data, loaded?.whole ?? false, loaded?.isDrawing ?? false)
            }
        }
    }

    func cancel(_ request: String) {
        lock.withLock { loads.removeValue(forKey: request) }?.cancel()
    }
}

let loader = WebPictureLoader()
let listener = NSXPCListener.service()
listener.delegate = loader
listener.resume()
