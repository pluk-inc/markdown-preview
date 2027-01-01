//
//  DocumentWindowController+DocumentOpening.swift
//  md-preview
//
//  Opening documents: tabs, windows, folders, and the open panel.
//

import Cocoa
import UniformTypeIdentifiers

extension DocumentWindowController {
    private struct ContextOpenPayload {
        let fileURL: URL
        let appURL: URL
    }

    /// `inBackground`: the tab opens behind this one, which stays the tab
    /// that shows (a link that the reader opens to read later).
    func openInNewTab(_ fileURL: URL, inBackground: Bool = false) {
        Self.markNextWindowAsTab()
        openDocumentWindow(for: fileURL) { [weak self] in
            // If the document was already open, no window was created and
            // the override wasn't consumed — don't let it leak to the next one.
            Self.nextWindowRequestsTab = false
            guard inBackground, let self else { return }
            // The new tab is in this window's group and is the one that
            // shows: this one comes back. A document that was open in
            // another window stays where it is, and comes to the front.
            if let group = self.documentWindow.tabGroup, group.windows.count > 1,
               group.selectedWindow !== self.documentWindow {
                group.selectedWindow = self.documentWindow
                self.documentWindow.makeKeyAndOrderFront(nil)
            }
        }
    }

    func openInNewWindow(_ fileURL: URL) {
        Self.markNextWindowAsSeparate()
        openDocumentWindow(for: fileURL) {
            // If the document was already open, no window was created and
            // the override wasn't consumed — don't let it leak to the next one.
            Self.nextWindowDeclinesTabbing = false
        }
    }

    private func openDocumentWindow(for fileURL: URL, completion: (() -> Void)? = nil) {
        Self.openDocument(fileURL) { [weak self] error in
            completion?()
            guard let self, let error else { return }
            NSAlert(error: error).beginSheetModal(for: self.documentWindow)
        }
    }

    /// Opens a Markdown file as a document, and shows the heading of the
    /// address's fragment when it has one.
    static func openDocument(_ fileURL: URL, completion: @escaping (any Error?) -> Void) {
        let fragment = fileURL.fragment?.removingPercentEncoding
        NSDocumentController.shared.openDocument(withContentsOf: fileURLWithoutFragment(fileURL),
                                                 display: true) { document, _, error in
            if let fragment,
               let controller = document?.windowControllers.first as? DocumentWindowController,
               let split = controller.documentWindow.contentViewController as? MainSplitViewController {
                split.scrollToAnchorWhenReady(fragment)
            }
            completion(error)
        }
    }

    /// Backs File > New Tab. Deliberately NOT the NSResponder
    /// `newWindowForTab(_:)` override: responding to that selector is what
    /// makes AppKit show the "+" button in the tab bar, and the app hides
    /// that button. New tabs remain file-backed, so prompt for a file and
    /// open it as a tab — an explicit tab request, unlike ⌘O.
    @objc func newDocumentTab(_ sender: Any?) {
        promptForDocument(openAsTab: true)
    }

    func openFolder(_ folderURL: URL) {
        let folderURL = folderURL.standardizedFileURL
        // The reader took a blank loading window for a folder; its
        // download opens elsewhere.
        releaseDownloadPlaceholder()
        if currentFileURL == nil {
            documentWindow.title = folderURL.lastPathComponent
            updateWindowSubtitle()
        }
        (documentWindow.contentViewController as? MainSplitViewController)?
            .openFolder(folderURL, selectedFileURL: currentFileURL)
        documentWindow.makeKeyAndOrderFront(nil)
        NSApp.activate()
        syncSidebarToolbarState()
    }

    func contextMenuEditorItems(for fileURL: URL) -> [NSMenuItem] {
        let candidates = editorCandidates(for: fileURL)
        let defaultEditor = resolveDefaultEditor(among: candidates)

        var items: [NSMenuItem] = []

        let externalItem = NSMenuItem(
            title: NSLocalizedString("Open with External Editor", comment: "Context menu item"),
            action: #selector(contextLaunchEditor(_:)),
            keyEquivalent: ""
        )
        externalItem.image = NSImage(systemSymbolName: "arrow.up.right.square",
                                     accessibilityDescription: nil)
        if let defaultEditor {
            externalItem.target = self
            externalItem.representedObject = ContextOpenPayload(fileURL: fileURL, appURL: defaultEditor.url)
            externalItem.toolTip = localizedOpenIn(displayName(for: defaultEditor.url))
        } else {
            externalItem.isEnabled = false
        }
        items.append(externalItem)

        let openAs = NSMenuItem(
            title: NSLocalizedString("Open As", comment: "Context menu submenu"),
            action: nil,
            keyEquivalent: ""
        )
        let submenu = NSMenu()
        if candidates.isEmpty {
            submenu.addItem(disabledItem(NSLocalizedString("No editors available", comment: "Open As empty state")))
        } else {
            for candidate in candidates {
                let item = NSMenuItem(
                    title: displayName(for: candidate.url),
                    action: #selector(contextLaunchEditor(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = ContextOpenPayload(fileURL: fileURL, appURL: candidate.url)
                let icon = NSWorkspace.shared.icon(forFile: candidate.url.path)
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
                if let defaultEditor, sameEditor(candidate, defaultEditor) {
                    item.state = .on
                }
                submenu.addItem(item)
            }
        }
        openAs.submenu = submenu
        items.append(openAs)

        return items
    }

    @objc private func contextLaunchEditor(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? ContextOpenPayload else { return }
        launch(payload.fileURL, with: payload.appURL)
    }

    @IBAction func openDocument(_ sender: Any?) {
        promptForDocument(openAsTab: false)
    }

    private func promptForDocument(openAsTab: Bool) {
        let panel = makeOpenPanel()
        panel.beginSheetModal(for: documentWindow) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            if url.isExistingDirectory {
                self.openFolder(url)
                return
            }
            if openAsTab {
                self.openInNewTab(url)
            } else {
                // Plain open: tab placement follows the system
                // "Prefer tabs" setting via attachToExistingTabGroupIfNeeded.
                self.openDocumentWindow(for: url)
            }
        }
    }

    private func makeOpenPanel() -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.message = NSLocalizedString(
            "Choose a Markdown file or folder",
            comment: "Open panel prompt"
        )
        panel.allowedContentTypes = Self.markdownFileExtensions
            .compactMap { UTType(filenameExtension: $0) }
        return panel
    }

    func loadFile(at url: URL, silentOnFailure: Bool = false) {
        let indicatorRequestID = scheduleFileLoadIndicator(for: url)
        Task { @concurrent [weak self] in
            do {
                let text = try String(contentsOf: url, encoding: .utf8)
                await self?.applyLoadedMarkdown(text, fileURL: url,
                                                indicatorRequestID: indicatorRequestID)
            } catch {
                // Wrap as NSError (Sendable) so the original presentation —
                // localizedDescription + recovery suggestion — survives the
                // hop back to MainActor.
                let nsError = error as NSError
                await self?.applyLoadFailure(error: nsError,
                                             fileURL: url,
                                             indicatorRequestID: indicatorRequestID,
                                             silentOnFailure: silentOnFailure)
            }
        }
    }

    /// Reading a cloud file that isn't on disk yet blocks until macOS
    /// downloads it. The sidebar keeps highlighting the previous file until
    /// the new one displays, so a read still running after this delay
    /// shows a spinner on the file's row. Local reads finish well inside
    /// it, so they never flash one.
    private static let fileLoadIndicatorDelay: TimeInterval = 0.2

    /// Returns this read's request ID; the newest read owns the spinner.
    private func scheduleFileLoadIndicator(for url: URL) -> UUID {
        let url = url.standardizedFileURL
        let requestID = UUID()
        fileLoadIndicatorRequestID = requestID
        // A reload of the file already loading keeps its spinner; a new
        // file drops the abandoned one's straight away.
        guard fileLoadIndicatorURL != url else { return requestID }
        fileLoadIndicatorWork?.cancel()
        mainSplit?.setLoadingFile(nil)
        fileLoadIndicatorURL = url
        let work = DispatchWorkItem { [weak self] in
            self?.mainSplit?.setLoadingFile(url)
        }
        fileLoadIndicatorWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fileLoadIndicatorDelay, execute: work)
        return requestID
    }

    /// For a window opened ahead of a document that is still downloading
    /// (a shared link, the release notes): the same delayed Loading panel
    /// over its blank page. The read of the downloaded file clears it.
    func showDownloadFeedback() {
        isDownloadPlaceholder = true
        fileLoadIndicatorWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.mainSplit?.showLoadingPanel()
        }
        fileLoadIndicatorWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fileLoadIndicatorDelay, execute: work)
    }

    /// Still the blank window `showDownloadFeedback` was called on: no
    /// file, no folder, no text, no editing session.
    var isUnusedDownloadPlaceholder: Bool {
        isDownloadPlaceholder && currentFileURL == nil && (currentMarkdown ?? "").isEmpty
            && !isEditing && !hasPendingEditorChanges
    }

    /// The reader put something of their own in the loading window, or its
    /// download ended: the window stops being the download's.
    func releaseDownloadPlaceholder() {
        guard isDownloadPlaceholder else { return }
        isDownloadPlaceholder = false
        // A file the reader opened here owns the feedback now.
        if currentFileURL == nil {
            cancelFileLoadIndicator()
        }
    }

    func cancelFileLoadIndicator() {
        fileLoadIndicatorWork?.cancel()
        fileLoadIndicatorWork = nil
        fileLoadIndicatorURL = nil
        fileLoadIndicatorRequestID = nil
        mainSplit?.setLoadingFile(nil)
    }

    /// `loadFile` passes its read's request ID. A read that a newer one has
    /// superseded is dropped, so it can neither put older text on screen
    /// nor clear the newer read's spinner.
    func applyLoadedMarkdown(_ text: String, fileURL: URL, indicatorRequestID: UUID? = nil) {
        guard currentFileURL?.standardizedFileURL == fileURL.standardizedFileURL else { return }
        if let indicatorRequestID, indicatorRequestID != fileLoadIndicatorRequestID { return }
        // The current file is on screen, so any other read in flight is
        // abandoned — including when Search for Document supplied the text.
        cancelFileLoadIndicator()
        currentMarkdown = text
        resetAutoSaveFeedback()
        updateWindowSubtitle()
        refreshOpenInLLMItem()
        updateEditToolbarItem()
        markdownDocument?.replaceContents(markdown: text, fileURL: fileURL)
        renderCurrentDocument(text: text, fileURL: fileURL)
        if pendingEditModeURL == fileURL.standardizedFileURL {
            pendingEditModeURL = nil
            enterEditMode()
        }
    }

    /// Only the newest read may report a failure: an older read failing
    /// late — even of the same file — must not clear the newer read's
    /// spinner, cancel its pending edit mode, or alert over the file now
    /// on screen.
    private func applyLoadFailure(error: NSError, fileURL: URL,
                                  indicatorRequestID: UUID, silentOnFailure: Bool) {
        guard indicatorRequestID == fileLoadIndicatorRequestID else { return }
        cancelFileLoadIndicator()
        if pendingEditModeURL == fileURL.standardizedFileURL {
            pendingEditModeURL = nil
            dismissEditChrome()
        }
        guard !silentOnFailure else { return }
        NSAlert(error: error).beginSheetModal(for: documentWindow)
    }

    func renderCurrentDocument(text: String, fileURL: URL?, renderImmediately: Bool = false) {
        (documentWindow.contentViewController as? MainSplitViewController)?
            .display(markdown: text,
                     fileName: ReleaseNotes.displayName(for: fileURL),
                     url: fileURL,
                     assetBaseURL: fileURL?.deletingLastPathComponent(),
                     renderImmediately: renderImmediately)
    }
}
