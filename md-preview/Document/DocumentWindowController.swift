//
//  DocumentWindowController.swift
//  md-preview
//
//  Created by Fauzaan on 4/28/26.
//

import Cocoa
import os
import UniformTypeIdentifiers


// `NSMenuItemValidation` is load-bearing, not tidiness. `validateMenuItem` is only
// reachable from AppKit through an @objc entry point, and `NSWindowController` has
// no such method to override, so without this conformance the implementation below
// is never called: no menu item ever gets its state, and the failure is silent.
final class DocumentWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSSharingServicePickerToolbarItemDelegate, NSSearchFieldDelegate, NSMenuDelegate, NSMenuItemValidation, NSToolbarItemValidation, NSPopoverDelegate {

    var fileSearchPalette: FileSearchPanelController?

    enum NavigationIntent {
        case normal
        case back
        case forward
    }

    enum DiskFileState {
        case unchanged
        case modified(String)
        case missing
        case unreadable
    }

    enum EditedMarkdownSaveResult {
        case saved
        case reloaded(String)
        case cancelled
    }

    enum UnsavedEditResolution {
        case save
        case discard
        case cancel
    }

    enum AutoSaveFeedback: Equatable {
        case none
        case failed
    }

    struct HistoryEntry {
        let url: URL
        /// Scroll offset when the user navigated away; restored on back/forward.
        let scrollPosition: CGFloat
    }

    var currentFileURL: URL?
    var currentMarkdown: String?
    var backHistory: [HistoryEntry] = []
    var forwardHistory: [HistoryEntry] = []
    weak var navigationItem: NSToolbarItemGroup?
    private var fileWatcher: FileWatcher?
    private let fullscreenToolbarTheme = FullscreenToolbarTheme()
    var isInspectorToggleSelected = false
    weak var openActionsItem: NSMenuToolbarItem?
    weak var openWithItem: NSMenuToolbarItem?
    weak var openInLLMItem: NSMenuToolbarItem?
    weak var inspectorButton: NSButton?
    weak var alwaysOnTopButton: NSButton?
    weak var editButton: NSButton?
    var editorChangeRevision = 0
    // Coalesces keystrokes into periodic inspector updates.
    var pendingInspectorRefresh: DispatchWorkItem?
    var pendingInspectorComputation: DispatchWorkItem?
    // Serial execution avoids concurrent full-document parses of rapid edits.
    let inspectorComputationQueue = DispatchQueue(label: "MarkdownPreview.inspectorComputation",
                                                  qos: .userInitiated)
    var inspectorRefreshSessionID = UUID()
    static let inspectorRefreshInterval: TimeInterval = 0.10
    /// In-memory source shown by preview before the user saves it.
    var editorDraftMarkdown: String?
    /// Last known on-disk source, retained while preview displays a draft.
    var editorBaselineMarkdown: String?
    var isEditorCommitInFlight = false
    var pendingEditorCommitRequested = false
    var pendingCommitShouldExit = false
    var pendingCommitCompletions: [(Bool) -> Void] = []
    /// When sidebar navigation starts from edit mode, the newly loaded file
    /// should return to edit mode instead of dropping the user into preview.
    var pendingEditModeURL: URL?
    /// The file read that may show the sidebar's loading spinner, the
    /// newest read's request ID, and the delayed work that shows it. See
    /// `scheduleFileLoadIndicator(for:)`.
    var fileLoadIndicatorURL: URL?
    var fileLoadIndicatorRequestID: UUID?
    var fileLoadIndicatorWork: DispatchWorkItem?
    /// True for a blank window opened ahead of a download, until the
    /// reader puts something else in it. See `showDownloadFeedback()`.
    var isDownloadPlaceholder = false
    var searchOpenRequestID: UUID?
    var autoSaveTimer: Timer?
    var autoSaveTimerID: UUID?
    var isPerformingAutomaticSave = false
    var autoSaveFeedbackResetWork: DispatchWorkItem?
    var autoSaveFeedback = AutoSaveFeedback.none {
        didSet { updateWindowSubtitle() }
    }
    /// Drives the native titlebar subtitle while the editor contains changes
    /// that have not yet been written successfully.
    var hasUnsavedEditorChanges = false {
        didSet {
            guard oldValue != hasUnsavedEditorChanges else { return }
            if hasUnsavedEditorChanges {
                startAutoSaveTimerIfNeeded()
            } else if !isEditorCommitInFlight {
                stopAutoSaveTimer()
            }
            updateWindowSubtitle()
        }
    }
    /// The formatting bar shown while editing. Not a titlebar accessory:
    /// AppKit pins the native tab bar to the bottom of the titlebar, below
    /// every accessory, so a bar mounted there sits above the tabs and its
    /// mount/unmount shoves the tab bar up and down. Instead the bar is an
    /// overlay in the content host, pinned to the window's
    /// contentLayoutGuide — always directly below the tab bar (or the
    /// toolbar when no tabs are shown), and the tab bar never moves.
    weak var editBar: NSView?
    weak var copyItem: NSToolbarItem?
    var copyFeedbackWork: DispatchWorkItem?
    /// The Themes & Settings popover while it is on screen.
    var themesPopover: NSPopover?
    var formattingPopover: NSPopover?
    /// Armed only while the themes popover is open.
    let themesPopoverEscapeMonitor = EscapeKeyMonitor()
    weak var searchField: NSSearchField?
    /// The Table of Contents / Project Navigator picker in the toolbar.
    var sidebarModeItem: NSToolbarItemGroup?
    /// The original position and spacer while sidebar-only items are removed.
    var collapsedSidebarModePlacement: SidebarToolbarItemOrder.Placement?
    var sidebarToolbarSyncInProgress = false
    var toolbarItemOrderPersistenceReady = false
    var toolbarPreferenceObservations: [NSKeyValueObservation] = []
    /// Timestamp of the last click handled by the sidebar mode picker.
    var sidebarToolbarHandledEventTimestamp: TimeInterval?
    var findBar: FindBar?
    /// Toolbar menus are filled when they open (`menuNeedsUpdate`), keyed
    /// by menu identity, so building them — app icons included — never
    /// shares the launch turn with the first frame.
    var deferredToolbarMenuBuilders: [ObjectIdentifier: () -> NSMenu] = [:]
    private(set) var isToolbarAttached = false
    /// Container for the find bar. A content overlay like editBar — not a
    /// titlebar accessory — so showing it never pushes the tab bar down.
    /// Mounted once at setup and toggled via isHidden.
    weak var findBarOverlay: NSView?
    var searchMode: SearchMode = .contains
    var pendingFindWork: DispatchWorkItem?
    /// The query of the last find, run or pending. The search field sends
    /// its action again when focus moves in or out of it, and a repeat of
    /// the same query would advance to the next match.
    var lastFindQuery = ""
    static let findDebounceDelay: TimeInterval = 0.10

    var documentWindow: NSWindow {
        guard let window else {
            fatalError("DocumentWindowController accessed before its window was loaded")
        }
        return window
    }

    var markdownDocument: MarkdownDocument? {
        document as? MarkdownDocument
    }

    init() {
        let signpost = LaunchSignposts.begin("makeWindow")
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 360),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Markdown Preview"
        window.animationBehavior = .default
        window.allowsToolTipsWhenApplicationIsInactive = false
        super.init(window: window)
        setupWindow()
        observeShareLinks()
        LaunchSignposts.end(signpost)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// One-shot override consumed by the next window's setup: "Open in
    /// New Window" needs that window to skip the native tab group during
    /// its first order-front (when AppKit decides tab placement).
    static var nextWindowDeclinesTabbing = false
    /// One-shot for explicit tab requests (Open in New Tab, ⌘T, the tab
    /// bar's "+"): the next window joins the frontmost window's tab group
    /// even when the system tabbing preference wouldn't put it there.
    static var nextWindowRequestsTab = false

    static func markNextWindowAsSeparate() {
        nextWindowDeclinesTabbing = true
    }

    static func markNextWindowAsTab() {
        nextWindowRequestsTab = true
    }

    /// Whether this window was created by an explicit tab request; consumed
    /// by attachToExistingTabGroupIfNeeded on first show.
    private var joinsTabGroupOnFirstShow = false

    private func setupWindow() {
        documentWindow.styleMask.insert(.fullSizeContentView)
        // Declared explicitly rather than left to AppKit's implicit default,
        // because Always on Top raises the window above the normal level and a
        // window that has not stated its full-screen capability is the first
        // thing AppKit stops offering Enter Full Screen to.
        documentWindow.collectionBehavior.insert(.fullScreenPrimary)
        applyAlwaysOnTopLevel(isFullScreen: false)
        documentWindow.delegate = self
        documentWindow.tabbingIdentifier = "MarkdownDocumentWindow"
        documentWindow.tabbingMode = Self.nextWindowDeclinesTabbing ? .disallowed : .automatic
        joinsTabGroupOnFirstShow = Self.nextWindowRequestsTab && !Self.nextWindowDeclinesTabbing
        Self.nextWindowDeclinesTabbing = false
        Self.nextWindowRequestsTab = false
        let split = MainSplitViewController()
        split.onSelectFile = { [weak self] url in
            self?.present(url: url)
        }
        split.onOpenMarkdownLink = { [weak self] url in
            // "Previous releases" at the end of a version's notes: the
            // history has to be downloaded before it can open.
            if ReleaseNotes.isHistoryFile(url) {
                appDelegate?.openReleaseNotes()
                return
            }
            if SettingsModel.shared.opensMarkdownLinksInNewWindows {
                self?.openInNewWindow(url)
            } else {
                self?.present(url: url)
            }
        }
        split.onOpenMarkdownLinkInNewTab = { [weak self] url in
            if ReleaseNotes.isHistoryFile(url) {
                appDelegate?.openReleaseNotes()
                return
            }
            self?.openInNewTab(url, inBackground: true)
        }
        documentWindow.contentViewController = split
        if let updates = appDelegate?.updaterController.model, updates.phase != .idle {
            split.installUpdatePill(updates)
        }
        documentWindow.setContentSize(NSSize(width: 1100, height: 720))
        documentWindow.center()
        documentWindow.setFrameAutosaveName("MainWindow")
        applyWindowBackgroundTheme()
    }

    /// The toolbar is attached by `display(markdown:fileURL:)`, after the
    /// document's render has been handed to WebKit, so the ~100 ms of item
    /// construction overlaps the web process starting up instead of
    /// preceding it. It also runs with `currentFileURL` set, so the Open
    /// item resolves its default app once instead of twice.
    func attachToolbarIfNeeded() {
        guard !isToolbarAttached else { return }
        isToolbarAttached = true
        LaunchSignposts.interval("attachToolbar") {
            // AppKit broadcasts item mutations between toolbars with a shared ID.
            // Collapse is per-window, so share saved preferences, not live items.
            let toolbar = NSToolbar(identifier: "MainToolbar-\(UUID().uuidString)")
            toolbar.delegate = self
            toolbar.displayMode = .iconOnly
            toolbar.allowsUserCustomization = true
            toolbar.autosavesConfiguration = false
            documentWindow.toolbar = toolbar
            if let saved = UserDefaults.standard.dictionary(forKey: "MainToolbar.configuration")
                ?? UserDefaults.standard.dictionary(forKey: "NSToolbar Configuration MainToolbar") {
                toolbar.setConfiguration(saved)
            }
            documentWindow.toolbarStyle = .automatic
            restoreToolbarItemOrder(toolbar)
            replaceZoomToolbarItemIfNeeded(in: toolbar)
            migrateLegacySidebarToolbarIfNeeded(in: toolbar)
            observeAndPersistToolbarPreferences(toolbar)
            // A sidebar hidden before the toolbar existed (untitled
            // documents) has not collapsed its toolbar items yet.
            syncSidebarToolbarState()
        }
    }

    /// Applies the user's theme colors to this window: the native window
    /// background plus the preview and editor pages. Also run at setup so
    /// new windows start themed.

    func applyThemeColorsSetting() {
        applyWindowBackgroundTheme()
        mainSplit?.applyThemeColors()
        // The bars paint the page backgrounds; a theme edit changes those
        // colors without an appearance flip, so force a redraw.
        editBar?.needsDisplay = true
        findBarOverlay?.needsDisplay = true
    }

    /// Tint the window using the current theme while preserving native chrome.
    private func applyWindowBackgroundTheme() {
        // This colors the document window. AppKit moves the full-screen
        // toolbar to a separate window, which needs its own theme treatment.
        documentWindow.backgroundColor = NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return ThemeColorsSetting.current.color(
                .windowBackground, isDark ? .dark : .light
            ) ?? (isDark ? ThemeColorsSetting.defaultColor(.windowBackground, .dark) : .windowBackgroundColor)
        }
        // Preserve native titlebar backing so WebKit can supply the scroll
        // edge on macOS 26+. Earlier systems also use native window chrome.
        documentWindow.titlebarSeparatorStyle = .automatic
        documentWindow.titlebarAppearsTransparent = false
        if #available(macOS 26.0, *) {
            if #unavailable(macOS 27.0) {
                documentWindow.titlebarAppearsTransparent = true
            }
        }
        (editBar as? EditAccessoryContainerView)?.updateFullscreenBackground()
        (findBarOverlay as? EditAccessoryContainerView)?.updateFullscreenBackground()
        updateFullscreenToolbarTheme()
    }

    private func updateFullscreenToolbarTheme() {
        let scheme: ThemeColorScheme = documentWindow.effectiveAppearance
            .bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
        fullscreenToolbarTheme.update(
            window: documentWindow,
            color: ThemeColorsSetting.current.color(.windowBackground, scheme)
        )
    }

    func windowDidUpdate(_ notification: Notification) {
        // AppKit can create or replace the detached toolbar after the full-screen
        // notification. Refresh at window updates, with no timer or global scan.
        updateFullscreenToolbarTheme()
    }

    /// `NSDocument.showWindows()` calls this after `display(markdown:fileURL:)`
    /// has already ordered the window front. AppKit's implementation would
    /// still run its tab-placement search (a window-server query, ~30 ms on
    /// the launch turn) and the Quick Look seamless-open check for a window
    /// that is already on screen.
    override func showWindow(_ sender: Any?) {
        if let window, window.isVisible {
            window.makeKeyAndOrderFront(sender)
            return
        }
        super.showWindow(sender)
    }

    /// AppKit's automatic tab placement runs when NSDocument shows its
    /// windows — but this controller orders the window front itself (from
    /// makeWindowControllers, before showWindows), so the window is already
    /// visible and placement never happens on its own. Join the frontmost
    /// document window's tab group explicitly on first show instead — but
    /// only when the open was an explicit tab request, when this app's own
    /// "Open documents in tabs" preference is on, or when the system
    /// "Prefer tabs when opening documents" setting asks for it. Plain
    /// opens (Finder, ⌘O, recents) otherwise get their own window.
    func attachToExistingTabGroupIfNeeded() {
        guard !documentWindow.isVisible,
              documentWindow.tabbingMode != .disallowed,
              // `orderedWindows` asks the window server; `windows` does not.
              // The first window of a launch has no host to join.
              NSApp.windows.contains(where: {
                  $0 !== documentWindow && $0.isVisible
                      && $0.tabbingIdentifier == documentWindow.tabbingIdentifier
              }),
              let host = ([NSApp.mainWindow] + NSApp.orderedWindows)
                  .compactMap({ $0 })
                  .first(where: {
                      $0 !== documentWindow
                          && $0.isVisible
                          && $0.tabbingIdentifier == documentWindow.tabbingIdentifier
                  }) else { return }

        let systemPreference: TabOpeningPolicy.SystemPreference
        switch NSWindow.userTabbingPreference {
        case .always: systemPreference = .always
        case .inFullScreen: systemPreference = .inFullScreen
        case .manual: systemPreference = .manual
        @unknown default: systemPreference = .manual
        }

        guard TabOpeningPolicy.joinsExistingTabGroup(
            isExplicitTabRequest: joinsTabGroupOnFirstShow,
            opensDocumentsInTabs: TabOpeningPolicy.isEnabled,
            systemPreference: systemPreference,
            hostIsFullScreen: host.styleMask.contains(.fullScreen)
        ) else { return }
        host.addTabbedWindow(documentWindow, ordered: .above)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // An edit that waits in the editor counts as a change (see
        // `requestEndEditing`).
        if isEditing { mainSplit?.documentEditor?.commitPendingEdits() }
        guard hasPendingEditorChanges else { return true }
        requestEndEditing { [weak self] success in
            guard success else { return }
            // close() skips windowShouldClose, so no re-entry loop.
            self?.documentWindow.close()
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        searchOpenRequestID = nil
        fullscreenToolbarTheme.restore()
        fileWatcher?.cancel()
        fileWatcher = nil
        themesPopoverEscapeMonitor.stop()
        stopAutoSaveTimer()
        autoSaveFeedbackResetWork?.cancel()
        autoSaveFeedbackResetWork = nil
        // The reader of this window is gone, and a spare one may have gone
        // into it, so the next window, or a reopen from the Dock, would
        // wait for WebKit to start.
        DispatchQueue.main.async {
            SpareReaderPool.shared.prepareSpareIfNeeded()
        }
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        applyAlwaysOnTopLevel(isFullScreen: true)
        // Keep fullSizeContentView so the reveal bar floats over the content.
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        // The toolbar now has a separate AppKit host window.
        applyWindowBackgroundTheme()
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        applyAlwaysOnTopLevel(isFullScreen: false)
        // Back to the themed chrome.
        applyWindowBackgroundTheme()
    }

    /// A saved image of the document, decoding while the window is built.
    var pendingSnapshot: DocumentSnapshotCache.Prefetch?

    /// First show of a window. Ordered for the first frame: the document's
    /// HTML goes to WebKit first (so the web process starts while the
    /// toolbar is built), the toolbar is attached, the window is ordered
    /// front and its frame committed at once, and everything the frame does
    /// not show waits for the next run-loop turn.
    func display(markdown: String, fileURL: URL?) {
        currentFileURL = fileURL
        currentMarkdown = markdown
        resetAutoSaveFeedback()
        if fileURL == nil {
            stopAutoSaveTimer()
        }
        documentWindow.title = ReleaseNotes.displayName(for: fileURL)
        updateWindowSubtitle()
        showOutlineForReadOnlyDocument()
        if let fileURL {
            LaunchSignposts.interval("renderBeforeShow") {
                renderCurrentDocument(text: markdown, fileURL: fileURL, renderImmediately: true)
            }
        }
        attachToolbarIfNeeded()
        attachToExistingTabGroupIfNeeded()
        if let pendingSnapshot {
            self.pendingSnapshot = nil
            (documentWindow.contentViewController as? MainSplitViewController)?
                .showSnapshot(pendingSnapshot)
        }
        LaunchSignposts.interval("orderFront") {
            documentWindow.makeKeyAndOrderFront(nil)
        }
        // The rest of this run-loop turn (the document controller finishing
        // the open, applicationDidFinishLaunching on a Finder launch) would
        // otherwise hold the frame back by 150–250 ms.
        LaunchSignposts.interval("commitFirstFrame") {
            CATransaction.flush()
        }
        // The native renderer draws now, in the turn that showed the window,
        // and its frame is committed at once: the window does not wait for
        // the document, and the document does not wait for the launch turn.
        if (documentWindow.contentViewController as? MainSplitViewController)?.showDeferredNativeRenderer() == true {
            CATransaction.flush()
            LaunchSignposts.emitCommittedEvents()
        }
        #if DEBUG
        Logger.perf.debug(
            "[mdp-perf-open] window-shown t=\(DispatchTime.now().uptimeNanoseconds, privacy: .public)"
        )
        #endif
        // Tab placement is settled once the window is shown; a window opened
        // via "Open in New Window" goes back to normal tabbing afterwards
        // (it can host or join tabs on explicit request, but plain opens no
        // longer recapture it).
        documentWindow.tabbingMode = .automatic
        NSApp.activate()
        if let fileURL {
            // Before the pump: a save that lands while the first window
            // waits for WebKit must still reach the preview, and the watcher
            // only reports changes made after it starts.
            startWatching(fileURL)
            LaunchSignposts.interval("pumpWebKit") { pumpRunLoopForWebKitStartup() }
        }
        DispatchQueue.main.async { [weak self] in
            self?.finishFirstShow(fileURL: fileURL)
        }
    }

    private static var didPumpForFirstWindow = false

    /// Runs the main run loop in place until the first page has painted or
    /// 450 ms have passed. Deliberate, and a hack.
    ///
    /// The document's HTML went to WebKit before the toolbar was built, and
    /// WebKit's helper processes are up ~55 ms later. But every step after
    /// that — their ready messages, the RunningBoard assertions WebKit takes
    /// for each of them, the navigation policy round trip — is delivered to
    /// the main run loop, and the launch turn that created this window
    /// still has 150–250 ms to go (the document controller's completion,
    /// applicationDidFinishLaunching, the rest of AppKit's launch sequence).
    /// Running the loop here lets WebKit use that time instead of waiting
    /// for it. The frame is already committed, so nothing visible waits;
    /// input is not read because AppKit pulls events itself, outside the
    /// run loop sources. Only the first window of a launch does this.
    ///
    /// Only while the launch turn is still running, though. A window AppKit
    /// restores is created after `applicationDidFinishLaunching`, while
    /// restoration still holds every window off screen: WebKit cannot paint
    /// an invisible page, so the wait ran to its 450 ms deadline on the main
    /// thread and pushed the restored windows out by that much (about
    /// 1.25 s to the first window instead of 0.9 s, measured on macOS 27).
    private func pumpRunLoopForWebKitStartup() {
        // Checked first, so a window created after launch never claims the
        // one-time pump from one the launch itself is about to open.
        guard (NSApp.delegate as? AppDelegate)?.hasFinishedLaunching == false,
              !Self.didPumpForFirstWindow else { return }
        Self.didPumpForFirstWindow = true
        guard (NSApp.delegate as? AppDelegate)?.hasFinishedLaunching == false else { return }
        guard let split = documentWindow.contentViewController as? MainSplitViewController else { return }
        let deadline = CFAbsoluteTimeGetCurrent() + 0.45
        while !split.hasPaintedFirstDocument {
            let remaining = deadline - CFAbsoluteTimeGetCurrent()
            guard remaining > 0 else { break }
            let result = CFRunLoopRunInMode(.defaultMode, min(0.05, remaining), true)
            if result == .stopped || result == .finished { break }
        }
    }

    /// Work that follows the first frame: nothing here changes what the
    /// frame already shows (the toolbar items were built with the file URL
    /// in hand), so it can take the next turn.
    private func finishFirstShow(fileURL: URL?) {
        LaunchSignposts.interval("postShow") {
            updateEditToolbarItem()
            // Folder and untitled windows count too.
            ReleaseNotes.announceUpdateIfNeeded()
            if let fileURL {
                NSDocumentController.shared.noteNewRecentDocumentURL(fileURL)
                offerToBecomeDefaultHandlerIfNeeded()
            }
        }
    }

    func present(url: URL) {
        present(url: url, intent: .normal)
    }

    func present(url: URL, intent: NavigationIntent) {
        searchOpenRequestID = nil
        let fragment = url.fragment?.removingPercentEncoding
        let url = Self.fileURLWithoutFragment(url)
        let preserveEditMode = isEditing || pendingEditModeURL != nil
        if isEditing || hasPendingEditorChanges {
            requestEndEditing(keepAccessoryMounted: true) { [weak self] success in
                guard success else { return }
                self?.present(url: url, preservingEditMode: preserveEditMode,
                              intent: intent, fragment: fragment)
            }
            return
        }
        present(url: url, preservingEditMode: preserveEditMode, intent: intent, fragment: fragment)
    }

    func present(url: URL, preservingEditMode: Bool,
                         intent: NavigationIntent, fragment: String?, loadedMarkdown: String? = nil) {
        if url.isExistingDirectory {
            pendingEditModeURL = nil
            openFolder(url)
            return
        }

        let split = documentWindow.contentViewController as? MainSplitViewController
        guard currentFileURL?.standardizedFileURL != url.standardizedFileURL else {
            // Link into the already-open document — just scroll.
            if let fragment { split?.scrollToAnchor(fragment) }
            return
        }
        let restoredScrollPosition = commitNavigation(to: url, intent: intent)

        // Switching to a different file blanks the preview so the previous
        // doc doesn't linger on screen during sheet dismissal + load.
        let isFileSwitch = currentFileURL != nil && currentFileURL != url
        currentFileURL = url
        currentMarkdown = nil
        // The new page has no highlights, so the same query searches again.
        lastFindQuery = ""
        pendingEditModeURL = preservingEditMode ? url.standardizedFileURL : nil
        markdownDocument?.replaceFileURL(url)
        documentWindow.title = ReleaseNotes.displayName(for: url)
        resetAutoSaveFeedback()
        updateWindowSubtitle()
        showOutlineForReadOnlyDocument()
        if isFileSwitch {
            split?.clearContent()
        }
        documentWindow.makeKeyAndOrderFront(nil)
        NSApp.activate()
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        refreshOpenWithItem()
        refreshOpenInLLMItem()
        refreshOpenActionsItem()
        updateEditToolbarItem()
        // History restore wins over the link fragment — back/forward returns
        // to where the user actually was.
        if let restoredScrollPosition {
            split?.prepareToScrollAfterNavigation(to: .position(restoredScrollPosition))
        } else if let fragment {
            split?.prepareToScrollAfterNavigation(to: .anchor(fragment))
        } else {
            split?.prepareToScrollAfterNavigation(to: nil)
        }
        if let loadedMarkdown {
            applyLoadedMarkdown(loadedMarkdown, fileURL: url)
        } else {
            loadFile(at: url)
        }
        startWatching(url)
        offerToBecomeDefaultHandlerIfNeeded()
    }

    /// Records the navigation in history, capturing the departing scroll
    /// offset. Returns the position to restore for back/forward, nil otherwise.
    private func commitNavigation(to url: URL, intent: NavigationIntent) -> CGFloat? {
        guard let currentFileURL else { return nil }
        let departed = HistoryEntry(
            url: currentFileURL.standardizedFileURL,
            scrollPosition: (documentWindow.contentViewController as? MainSplitViewController)?
                .previewScrollPosition ?? 0
        )
        defer { updateNavigationItem() }
        switch intent {
        case .normal:
            Self.appendHistory(departed, to: &backHistory)
            forwardHistory.removeAll()
            return nil
        case .back:
            guard let target = backHistory.last,
                  target.url == url.standardizedFileURL else { return nil }
            backHistory.removeLast()
            Self.appendHistory(departed, to: &forwardHistory)
            return target.scrollPosition
        case .forward:
            guard let target = forwardHistory.last,
                  target.url == url.standardizedFileURL else { return nil }
            forwardHistory.removeLast()
            Self.appendHistory(departed, to: &backHistory)
            return target.scrollPosition
        }
    }

    private static func appendHistory(_ entry: HistoryEntry, to history: inout [HistoryEntry]) {
        if history.last?.url == entry.url {
            // Same document again — keep one entry with the latest scroll.
            history[history.count - 1] = entry
        } else {
            history.append(entry)
        }
    }

    static func fileURLWithoutFragment(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.fragment != nil else { return url }
        components.fragment = nil
        return components.url ?? url
    }

    func startWatching(_ url: URL) {
        fileWatcher?.cancel()
        let watcher = FileWatcher(url: url) { [weak self] in
            // While editing, disk changes (including our own ⌘S writes)
            // must not re-render or clobber the in-progress session. Every
            // commit revalidates the disk contents before writing, so an
            // external edit is either reloaded or resolved explicitly.
            guard let self, self.currentFileURL == url,
                  !self.isEditing, !self.hasPendingEditorChanges else { return }
            self.loadFile(at: url, silentOnFailure: true)
        }
        watcher.onRename = { [weak self] newURL in
            self?.handleRename(to: newURL)
        }
        fileWatcher = watcher
    }

    /// The currently-open file moved (Finder rename, editor save-as, etc).
    /// Update the open URL and propagate it to the title, recent docs,
    /// Open With list, sidebar selection, and inspector — without
    /// re-rendering the WebView, since the markdown content didn't change.
    func handleRename(to newURL: URL) {
        guard currentFileURL != nil else { return }
        currentFileURL = newURL
        markdownDocument?.replaceFileURL(newURL)
        documentWindow.title = ReleaseNotes.displayName(for: newURL)
        updateWindowSubtitle()
        NSDocumentController.shared.noteNewRecentDocumentURL(newURL)
        refreshOpenWithItem()
        refreshOpenActionsItem()
        startWatching(newURL)
        if let markdown = currentMarkdown {
            // No new read starts here, and a reload still in flight for the
            // old URL won't apply, so nothing else would clear its spinner.
            cancelFileLoadIndicator()
            (documentWindow.contentViewController as? MainSplitViewController)?
                .openFileURLDidChange(newURL, markdown: markdown)
        } else {
            loadFile(at: newURL, silentOnFailure: true)
        }
        if isEditing { refreshInspectorAfterRename() }
    }

    /// Also read by `ReleaseNotes` as a sign of earlier use.
    static let didOfferDefaultHandlerKey = "MarkdownPreview.didOfferAsDefaultHandler"

    private func offerToBecomeDefaultHandlerIfNeeded() {
        let key = Self.didOfferDefaultHandlerKey
        guard !UserDefaults.standard.bool(forKey: key) else { return }

        guard let markdownType = UTType("net.daringfireball.markdown")
                ?? UTType(filenameExtension: "md") else { return }

        let currentDefaultID = NSWorkspace.shared.urlForApplication(toOpen: markdownType)
            .flatMap { Bundle(url: $0)?.bundleIdentifier }
        if currentDefaultID == Bundle.main.bundleIdentifier {
            UserDefaults.standard.set(true, forKey: key)
            return
        }

        UserDefaults.standard.set(true, forKey: key)
        Task { @concurrent in
            try? await NSWorkspace.shared.setDefaultApplication(
                at: Bundle.main.bundleURL,
                toOpen: markdownType
            )
        }
    }

    /// The chrome-overlay container (formatting bar, find bar) floats over
    /// the web views, whose cursor tracking (I-beam over text, hand over
    /// links) otherwise fights the bar's buttons. The bar region always
    /// shows the plain arrow.
    ///
    /// Sequoia rows use the native titlebar material with unthemed controls.
    /// On macOS 26+, a formatting container can instead remain transparent
    /// around its native Liquid Glass groups.
    final class EditAccessoryContainerView: NSView {
        private let usesFloatingGlass: Bool
        weak var cursorContentView: NSView?

        private var cursorRegion: NSRect {
            guard usesFloatingGlass else { return bounds }
            guard let cursorContentView else { return .zero }
            return convert(cursorContentView.bounds, from: cursorContentView).intersection(bounds)
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            let hit = super.hitTest(point)
            guard usesFloatingGlass, let superview else { return hit }
            return cursorRegion.contains(convert(point, from: superview)) ? hit : nil
        }
        private var fullscreenBackdrop: NSVisualEffectView?
        private var fullscreenThemeFill: NSView?

        convenience init(floatingGlass: Bool = false) {
            self.init(frame: .zero, floatingGlass: floatingGlass)
        }

        private init(frame frameRect: NSRect, floatingGlass: Bool) {
            usesFloatingGlass = floatingGlass
            super.init(frame: frameRect)
            installLegacyBackdropIfNeeded()
        }

        /// True while the page under the row is the native one. Its scroll
        /// view has the system's edge under all of the header, also in
        /// full screen, so the row paints nothing: with the fill, the row
        /// was a darker color than the toolbar above it.
        var isOverNativePage = false {
            didSet { if isOverNativePage != oldValue { updateFullscreenBackground() } }
        }

        /// Full screen on macOS 26 and later draws the toolbar on an opaque
        /// native strip instead of frosting the page, so the rows below it
        /// use the same solid theme color as the toolbar workaround. Without a
        /// custom background, retain the native titlebar material. Over the
        /// web page only (`isOverNativePage`).
        func updateFullscreenBackground() {
            guard #available(macOS 26.0, *) else { return }
            guard !usesFloatingGlass else { return }
            if window?.styleMask.contains(.fullScreen) == true, !isOverNativePage {
                let scheme: ThemeColorScheme = effectiveAppearance
                    .bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
                if let color = ThemeColorsSetting.current.color(.windowBackground, scheme) {
                    if fullscreenThemeFill == nil {
                        let fill = NSView(frame: bounds)
                        fill.wantsLayer = true
                        fill.autoresizingMask = [.width, .height]
                        addSubview(fill, positioned: .below, relativeTo: subviews.first)
                        fullscreenThemeFill = fill
                    }
                    fullscreenThemeFill?.layer?.backgroundColor = color.cgColor
                    fullscreenThemeFill?.isHidden = false
                    fullscreenBackdrop?.isHidden = true
                    return
                }
                fullscreenThemeFill?.isHidden = true
                if fullscreenBackdrop == nil {
                    let backdrop = NSVisualEffectView(frame: bounds)
                    backdrop.material = .titlebar
                    backdrop.blendingMode = .withinWindow
                    backdrop.state = .followsWindowActiveState
                    backdrop.autoresizingMask = [.width, .height]
                    addSubview(backdrop, positioned: .below, relativeTo: subviews.first)
                    fullscreenBackdrop = backdrop
                }
                fullscreenBackdrop?.isHidden = false
            } else {
                fullscreenBackdrop?.isHidden = true
                fullscreenThemeFill?.isHidden = true
            }
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            updateFullscreenBackground()
        }

        override init(frame frameRect: NSRect) {
            usesFloatingGlass = false
            super.init(frame: frameRect)
            installLegacyBackdropIfNeeded()
        }

        required init?(coder: NSCoder) {
            usesFloatingGlass = false
            super.init(coder: coder)
            installLegacyBackdropIfNeeded()
        }

        private func installLegacyBackdropIfNeeded() {
            if #unavailable(macOS 26.0), fullscreenBackdrop == nil {
                let backdrop = NSVisualEffectView(frame: bounds)
                backdrop.material = .titlebar
                backdrop.blendingMode = .withinWindow
                backdrop.state = .followsWindowActiveState
                backdrop.autoresizingMask = [.width, .height]
                addSubview(backdrop)
            }
        }

        override func resetCursorRects() {
            super.resetCursorRects()
            // Only the controls and their inter-group gaps own the cursor.
            // The remaining transparent row belongs to the document.
            addCursorRect(cursorRegion, cursor: .arrow)
        }

        // First install: the cursor rect is computed while the accessory
        // has no frame yet and nothing re-invalidates it, so the web view's
        // cursor wins between the buttons until the bar is reinstalled.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            updateFullscreenBackground()
            window?.invalidateCursorRects(for: self)
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            window?.invalidateCursorRects(for: self)
        }

        override func cursorUpdate(with event: NSEvent) {
            if cursorRegion.contains(convert(event.locationInWindow, from: nil)) {
                NSCursor.arrow.set()
            }
        }

        override func mouseEntered(with event: NSEvent) {
            super.mouseEntered(with: event)
            cursorUpdate(with: event)
        }

        override func mouseMoved(with event: NSEvent) {
            super.mouseMoved(with: event)
            cursorUpdate(with: event)
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            for area in trackingAreas where area.owner === self {
                removeTrackingArea(area)
            }
            addTrackingArea(NSTrackingArea(
                rect: cursorRegion,
                options: [.cursorUpdate, .mouseEnteredAndExited, .mouseMoved,
                          .activeInKeyWindow, .enabledDuringMouseDrag],
                owner: self
            ))
        }
    }

}
