//
//  FileWatcher.swift
//  md-preview
//
//  Watches a document or a local image for changes, renames, and deletion.
//

import Foundation

@MainActor
final class FileWatcher {
    private static let moveResolutionDelay: TimeInterval = 0.20

    private let url: URL
    fileprivate let image: AssetFile?
    private let onChange: () -> Void
    /// Fired when the watched file is renamed or moved (in Finder, by an
    /// editor, etc.). Detected via `F_GETPATH` on the still-open FD —
    /// the inode follows the file, so the descriptor resolves to the
    /// new path. Plain deletes don't fire this (path unchanged).
    var onRename: ((URL) -> Void)?
    private var source: any DispatchSourceFileSystemObject?
    private var debounce: DispatchWorkItem?
    /// The pending move resolution or reopen retry. Only one is pending at
    /// a time, and `cancel()` stops it, so no descriptor opens after cancel.
    private var pendingWork: DispatchWorkItem?
    /// Failed tries to open the file since it went missing; back to 0 once
    /// it opens. Tests wait on it.
    private(set) var failedReopenCount = 0

    fileprivate static let closingImages = DispatchGroup()
    fileprivate var isWatching: Bool { source != nil }
    fileprivate private(set) var imageLimitReached = false

    init(url: URL, image: AssetFile? = nil, onChange: @escaping () -> Void) {
        self.url = url
        self.image = image
        self.onChange = onChange
        if !open(), image == nil {
            reopenWhenAvailable(attempt: 0)
        }
    }

    /// Opens the path and arms one source on it. Returns false when the
    /// file is not there (yet).
    @discardableResult
    private func open() -> Bool {
        let fd = Darwin.open(url.path, image == nil ? O_EVTONLY : O_EVTONLY | O_SYMLINK)
        guard fd >= 0 else { return false }
        if let image {
            var info = stat()
            imageLimitReached = fd >= min(256, sysconf(_SC_OPEN_MAX) / 2)
            guard !imageLimitReached, fstat(fd, &info) == 0,
                  info.st_dev == image.device, info.st_ino == image.inode,
                  [mode_t(S_IFREG), mode_t(S_IFLNK)].contains(info.st_mode & mode_t(S_IFMT)) else {
                Darwin.close(fd)
                return false
            }
        }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .delete, .rename, .revoke],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            guard let self, let source = self.source else { return }
            let event = source.data
            // Atomic-rename saves (Vim, VS Code, etc.) replace the inode;
            // re-open the watcher against the path so we keep tracking.
            // For an actual user-visible rename, the FD's resolved path
            // differs from the watcher's URL — surface that to the host.
            if !event.intersection([.delete, .rename, .revoke]).isEmpty {
                self.resolveMove(afterSettlingAt: self.image == nil ? Self.currentPath(of: fd) : nil)
                return
            }
            self.scheduleChange()
        }
        // Close the descriptor this source was made with, never a shared
        // one: closing a newer descriptor here left this one open on the
        // old inode.
        let closing = image == nil ? nil : Self.closingImages
        source.setCancelHandler {
            Darwin.close(fd)
            closing?.leave()
        }
        self.source = source
        source.resume()
        return true
    }

    private func resolveMove(afterSettlingAt movedURL: URL?) {
        cancel()
        schedulePending(after: Self.moveResolutionDelay) { [weak self] in
            guard let self else { return }
            if self.image != nil {
                self.onChange()
            } else if let newURL = FileWatcherMoveResolution.renameTarget(
                originalURL: self.url,
                movedURL: movedURL,
                fileExists: { FileManager.default.fileExists(atPath: $0.path) }
            ) {
                self.onRename?(newURL)
            } else {
                // A save that deletes the file and writes it again can
                // leave the path empty for a moment, or for as long as the
                // writer takes. Keep trying the original path.
                self.reopenWhenAvailable(attempt: 0)
            }
        }
    }

    /// Re-arms the watcher on the original path and reloads, or tries
    /// again later while the path has no file.
    private func reopenWhenAvailable(attempt: Int) {
        if open() {
            failedReopenCount = 0
            scheduleChange()
            return
        }
        failedReopenCount += 1
        schedulePending(after: FileWatcherMoveResolution.reopenDelay(attempt: attempt)) { [weak self] in
            self?.reopenWhenAvailable(attempt: attempt + 1)
        }
    }

    private func schedulePending(after delay: TimeInterval, _ body: @escaping () -> Void) {
        pendingWork?.cancel()
        let work = DispatchWorkItem(block: body)
        pendingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private static func currentPath(of fd: Int32) -> URL? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &buffer) == 0 else { return nil }
        return URL(fileURLWithFileSystemRepresentation: buffer,
                   isDirectory: false,
                   relativeTo: nil)
    }

    private func scheduleChange() {
        debounce?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange() }
        debounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    func cancel() {
        debounce?.cancel()
        pendingWork?.cancel()
        if image != nil, source != nil { Self.closingImages.enter() }
        source?.cancel()
        source = nil
    }

    isolated deinit { cancel() }
}

@MainActor
final class ImageWatches {
    private var watchers: [URL: FileWatcher] = [:]
    private(set) var addresses: [URL: Set<String>] = [:]
    private let onChange: (Set<String>) -> Void
    private var pending = Set<String>()

    init(onChange: @escaping (Set<String>) -> Void) { self.onChange = onChange }

    @discardableResult
    func watch(_ files: [String: [AssetFile]], removing removed: Set<String> = []) -> ImageWatchRetry? {
        pending.subtract(removed)
        for (address, paths) in files where paths.isEmpty { pending.remove(address) }
        for (file, links) in addresses {
            guard let image = watchers[file]?.image else { continue }
            for address in links where removed.contains(address) || files[address]?.contains(image) == false {
                addresses[file]?.remove(address)
            }
            if addresses[file]?.isEmpty == true {
                addresses[file] = nil
                watchers[file] = nil
            }
        }
        let closing = FileWatcher.closingImages
        lazy var releasing = closing.wait(timeout: .now()) == .timedOut
        var retry = Set<String>()
        var full = false
        for (address, paths) in files {
            for asset in paths {
                let file = asset.url
                if watchers[file]?.image != asset {
                    if full {
                        if releasing { retry.insert(address) }
                        continue
                    }
                    let watcher = FileWatcher(url: file, image: asset) { [weak self] in self?.changed(file) }
                    full = watcher.imageLimitReached
                    guard watcher.isWatching else {
                        if !full || releasing { retry.insert(address) }
                        continue
                    }
                    if watchers[file] != nil { changed(file) }
                    watchers[file] = watcher
                }
                addresses[file, default: []].insert(address)
            }
        }
        return retry.isEmpty ? nil : (retry, closing)
    }

    private func changed(_ file: URL) {
        guard let watcher = watchers[file], let links = addresses[file] else { return }
        if !watcher.isWatching { watch([:], removing: links) }
        let scheduled = !pending.isEmpty
        pending.formUnion(links)
        guard !scheduled else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.pending.isEmpty else { return }
            self.onChange(self.pending)
            self.pending = []
        }
    }
}
