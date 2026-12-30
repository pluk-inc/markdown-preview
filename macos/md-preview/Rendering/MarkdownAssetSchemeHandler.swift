//
//  MarkdownAssetSchemeHandler.swift
//  md-preview
//

import Foundation
import UniformTypeIdentifiers
import WebKit

/// Custom URL scheme handler that serves local files to the preview page.
/// Request URLs carry the file's absolute filesystem path (the page's
/// `<base>` mirrors the document folder — see `MarkdownAssetResolution`),
/// so links and images may reference parent folders. The host process has
/// read access, so FileManager reads succeed even though the WKWebView's
/// content process is sandboxed separately. That access covers the whole
/// disk, so user files go through `MarkdownAssetResolution.servableFile`.
nonisolated final class MarkdownAssetScheme: NSObject, WKURLSchemeHandler {

    nonisolated static let scheme = MarkdownAssetResolution.scheme
    /// URL path prefix reserved for app-bundled vendor scripts (lazy-loaded).
    nonisolated static let vendorPathPrefix = "/__vendor/"

    /// Builds an `md-asset:///__vendor/<filename>` URL string for use in
    /// `<script src=…>` tags emitted by the lazy renderer wirings.
    nonisolated static func vendorURL(_ filename: String) -> String {
        "\(scheme)://\(vendorPathPrefix)\(filename)"
    }

    /// Vendor-file byte cache. Populated lazily by `serve(...)` on first
    /// request — vendor bundles never change for the lifetime of the app
    /// process, and WKWebView's NSURLCache doesn't cover custom-scheme
    /// responses, so without this cache every `<script src>` re-reads its
    /// bundle (KaTeX, Pele, highlight.js) from disk.
    private nonisolated static let vendorDataCache = VendorDataCache()

    private let queue = DispatchQueue(label: "doc.md-preview.asset-scheme", qos: .userInitiated)
    private let lock = NSLock()
    private let tasks = TaskRegistry()
    private var _baseURL: URL?

    func setBaseURL(_ url: URL?) {
        lock.lock(); defer { lock.unlock() }
        _baseURL = url
    }

    private func currentBaseURL() -> URL? {
        lock.lock(); defer { lock.unlock() }
        return _baseURL
    }

    /// Resolves a `/__vendor/<file>` URL to a file inside the app bundle's
    /// `Vendor/<Renderer>/` subfolder. Returns `nil` if the filename isn't on
    /// the allow-list — keeps the scheme from leaking other bundle resources.
    nonisolated static func resolveVendor(_ url: URL) -> URL? {
        let path = url.path
        guard path.hasPrefix(vendorPathPrefix) else { return nil }
        let filename = String(path.dropFirst(vendorPathPrefix.count))

        // Allow-list mapping: <url filename> -> (resource name, ext, subdir)
        let mapping: [String: (name: String, ext: String, subdir: String)] = [
            "katex.min.css":    ("katex.min",     "css", "Vendor/KaTeX"),
            "katex.min.js":     ("katex.min",     "js",  "Vendor/KaTeX"),
            "copy-tex.min.js":  ("copy-tex.min",  "js",  "Vendor/KaTeX"),
            "pele.global.js":   ("pele.global",   "js",  "Vendor/Pele"),
            "highlight.min.js": ("highlight.min", "js",  "Vendor/Highlight"),
            "purify.min.js":    ("purify.min",    "js",  "Vendor/DOMPurify"),
        ]
        guard let entry = mapping[filename] else { return nil }

        let bundles = [Bundle.main, Bundle(for: MarkdownAssetScheme.self)]
        for bundle in bundles {
            if let url = bundle.url(forResource: entry.name,
                                    withExtension: entry.ext,
                                    subdirectory: entry.subdir) {
                return url
            }
            if let url = bundle.url(forResource: entry.name,
                                    withExtension: entry.ext) {
                return url
            }
        }
        return nil
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let request = urlSchemeTask.request
        let base = currentBaseURL()
        let wrapper = TaskWrapper(task: urlSchemeTask)
        let taskRegistry = tasks
        taskRegistry.insert(wrapper)

        queue.async {
            defer { taskRegistry.remove(wrapper) }
            guard let requestURL = request.url else {
                wrapper.fail(with: URLError(.badURL))
                return
            }

            // Vendor scripts are served from the app bundle and do not depend
            // on the user-file base URL — they must load even before/without
            // sandbox access to the user's folder.
            if let vendorURL = Self.resolveVendor(requestURL) {
                Self.serveVendor(vendorURL, requestURL: requestURL, task: wrapper)
                return
            }

            // User files are only served while a document with a real file
            // location is loaded — the base is nil for unsaved documents
            // and the warmup page.
            guard base != nil,
                  let media = MarkdownAssetResolution.servableFile(for: requestURL) else {
                wrapper.fail(with: URLError(.badURL))
                return
            }
            guard let data = try? Data(contentsOf: media.file.url) else {
                wrapper.fail(with: URLError(.fileDoesNotExist))
                return
            }
            Self.respond(with: data, mimeType: Self.mimeType(media.type), requestURL: requestURL, task: wrapper)
        }
    }

    private nonisolated static func serveVendor(_ file: URL, requestURL: URL, task: TaskWrapper) {
        let data: Data
        if let cached = vendorDataCache.data(for: file) {
            data = cached
        } else {
            guard let read = try? Data(contentsOf: file) else {
                task.fail(with: URLError(.fileDoesNotExist))
                return
            }
            vendorDataCache.set(read, for: file)
            data = read
        }
        respond(with: data, mimeType: mimeType(UTType(filenameExtension: file.pathExtension)),
                requestURL: requestURL, task: task)
    }

    private nonisolated static func respond(with data: Data,
                                            mimeType mime: String,
                                            requestURL: URL,
                                            task: TaskWrapper) {
        let response = HTTPURLResponse(
            url: requestURL,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": mime,
                "Content-Length": String(data.count),
                "Access-Control-Allow-Origin": "*"
            ]
        ) ?? URLResponse(url: requestURL,
                         mimeType: mime,
                         expectedContentLength: data.count,
                         textEncodingName: nil)
        task.receive(response)
        task.receive(data)
        task.finish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        tasks.stop(urlSchemeTask)
    }

    // `WKURLSchemeTask` is an Objective-C protocol without useful Sendable
    // annotations. The handler immediately moves work onto its private serial
    // queue and reports results for the same task from there, which matches
    // WKURLSchemeHandler's callback-style contract.
    private final class TaskWrapper: @unchecked Sendable {
        let task: any WKURLSchemeTask
        private let gate = URLSchemeTaskCallbackGate()

        init(task: any WKURLSchemeTask) {
            self.task = task
        }

        var identifier: ObjectIdentifier {
            ObjectIdentifier(task as AnyObject)
        }

        func receive(_ response: URLResponse) {
            gate.performIfActive { task.didReceive(response) }
        }

        func receive(_ data: Data) {
            gate.performIfActive { task.didReceive(data) }
        }

        func finish() {
            gate.performIfActive { task.didFinish() }
        }

        func fail(with error: Error) {
            gate.performIfActive { task.didFailWithError(error) }
        }

        func stop() {
            gate.stop()
        }
    }

    private final class TaskRegistry: @unchecked Sendable {
        private let lock = NSLock()
        private var tasks: [ObjectIdentifier: TaskWrapper] = [:]

        func insert(_ task: TaskWrapper) {
            lock.lock()
            tasks[task.identifier] = task
            lock.unlock()
        }

        func remove(_ task: TaskWrapper) {
            lock.lock()
            tasks.removeValue(forKey: task.identifier)
            lock.unlock()
        }

        func stop(_ task: any WKURLSchemeTask) {
            lock.lock()
            let wrapper = tasks[ObjectIdentifier(task as AnyObject)]
            lock.unlock()
            wrapper?.stop()
        }
    }

    // `NSCache` is internally synchronized but is not annotated Sendable by
    // Foundation. Keep that unchecked assumption behind a tiny value API so the
    // rest of the scheme handler never shares the cache object directly.
    private final class VendorDataCache: @unchecked Sendable {
        private let cache = NSCache<NSURL, NSData>()

        nonisolated func data(for url: URL) -> Data? {
            cache.object(forKey: url as NSURL) as Data?
        }

        nonisolated func set(_ data: Data, for url: URL) {
            cache.setObject(data as NSData, forKey: url as NSURL)
        }
    }

    private nonisolated static func mimeType(_ type: UTType?) -> String {
        type?.preferredMIMEType ?? "application/octet-stream"
    }
}
