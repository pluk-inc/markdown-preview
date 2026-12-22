//
//  ContentViewController.swift
//  md-preview
//

import Cocoa
import os
import WebKit

/// Where the preview should land after the next document render — a link
/// fragment or a restored history scroll offset.
enum NavigationScrollTarget {
    case anchor(String)
    case position(CGFloat)
}

final class ContentViewController: NSViewController {

    private static let pageZoomDefaultsKey = TextSizeSetting.defaultsKey

    /// The web view, once something needs it. A window that shows its
    /// document in the native renderer never makes one: a WKWebView starts
    /// WebKit and its helper processes, which made a cold launch about
    /// 0.1 s slower for a page that nobody sees.
    private var installedWebView: MarkdownWebView?
    /// The web view, made and installed the first time it is used: for
    /// the paths of the web renderer only. A path that the native page
    /// can reach reads `installedWebView`.
    private var webView: MarkdownWebView { installedWebView ?? installWebView() }
    private let toolbarPocketSpan = ToolbarPocketSpan()
    private var webViewTopConstraint: NSLayoutConstraint?
    private var webViewChromeTopConstraint: NSLayoutConstraint?
    private var webViewCenteredLeadingConstraint: NSLayoutConstraint?
    private var webViewCenteredConstraints: [NSLayoutConstraint] = []
    private var webViewFullWidthConstraints: [NSLayoutConstraint] = []
    private var pendingFlashWork: DispatchWorkItem?
    private var pendingPreviewScrollAnchor: SourceScrollAnchor?
    private var shouldApplyPendingAnchorOnHeight = false
    private var pendingNavigationScrollTarget: NavigationScrollTarget?
    private var shouldApplyNavigationTargetOnHeight = false
    private var exportSource: ExportSource?
    private var imageWatch: ImageWatches?
    private var imageLookup: Task<Void, Never>? { didSet { oldValue?.cancel() } }

    /// A received share waiting for its remote-content rules. A newer
    /// display or a clear cancels it, so it never renders over them.
    private var pendingShareDisplay: Task<Void, Never>?
    /// Early attempts run against the blanked page shown during a file
    /// switch, where the target can't resolve yet — retry on a short timer
    /// (height events accelerate it), giving up after ~2s.
    private var navigationTargetRetriesLeft = 0
    private static let navigationTargetMaxRetries = 25
    private static let navigationTargetRetryInterval: TimeInterval = 0.08

    private struct ExportSource {
        let markdown: String
        let sourceURL: URL?
        let assetBaseURL: URL?
    }

    // Heading top offsets in CSS pixels, indexed by heading id. Compared in
    // CSS units so page zoom doesn't invalidate them.
    private var headingOffsetsCSS: [CGFloat] = []
    private var lastActiveHeadingID: Int?
    private var pendingHeadingOffsetsRefresh: DispatchWorkItem?

    // Sidebar-click pin. Bounds events are ignored until `holdUntil`
    // (covers our own animation), then we measure scroll distance from
    // `anchor` (the click's target scroll position). Tiny moves —
    // rubber-band, small scrolls on near-fitting docs — stay below the
    // release threshold so the pin survives them. A doc that can't scroll
    // at all never even fires bounds events, so the pin sits forever.
    private var sticky: StickyPin?
    private struct StickyPin {
        let headingID: Int
        let holdUntil: DispatchTime
        let anchor: CGFloat
    }
    /// Covers `scrollDocument`'s 0.25s animation plus JS round-trip.
    private static let stickyHoldDuration: DispatchTimeInterval = .milliseconds(350)
    /// Viewport fraction the user must scroll past the pin's anchor to
    /// release it. ⅓ feels sticky enough for incidental moves but lets
    /// genuine page-scrolls take over.
    private static let stickyReleaseFraction: CGFloat = 1.0 / 3.0

    var activeHeadingDidChange: ((Int?) -> Void)?
    var selectedTextDidChange: ((String?) -> Void)?
    var zoomDidChange: ((CGFloat) -> Void)?
    var localMarkdownLinkActivated: ((URL) -> Void)?
    /// A link of the native page to another Markdown document, opened in
    /// a new tab behind this one.
    var localMarkdownLinkOpenedInNewTab: ((URL) -> Void)?
    /// Fires once after a pending source scroll anchor (prepared via
    /// `prepareToRestoreSourceScrollAnchor`) has been applied to a fresh
    /// render. The edit-mode overlay uses it to hold its visibility swap until
    /// the preview underneath is positioned.
    var pendingAnchorRestored: (() -> Void)?

    override func loadView() {
        let container = DocumentBackgroundView(frame: .zero)
        container.translatesAutoresizingMaskIntoConstraints = false
        view = container
        NotificationCenter.default.addObserver(self, selector: #selector(updatePointerTracking),
                                               name: UserDefaults.didChangeNotification, object: nil)
        container.appearanceDidChange = { [weak self] in
            self?.updateUnderPageBackgroundColor()
        }
        if RendererSetting.current == .web {
            installWebView()
        }
    }

    /// Makes the web view and puts it in the page, with the zoom, the
    /// width, and the insets that it would have had from the start.
    @discardableResult
    private func installWebView() -> MarkdownWebView {
        // First: loading the view can install the web view (`loadView`).
        let container = view as! DocumentBackgroundView
        if let installedWebView { return installedWebView }
        // The text size of the window, which the native page had until now.
        let zoom = pageZoom
        let webView = SpareReaderPool.shared.takeReader()
        installedWebView = webView
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.suppressesPageLoads = RendererSetting.current == .native
        // Not visible under a native page: a visible WKWebView keeps
        // WebKit's GPU process busy for nothing.
        webView.isHidden = isShowingNativeRenderer
        webView.heightDidChange = { [weak self] _ in
            guard let self else { return }
            // Image load / font reflow shifted layout — re-measure offsets.
            self.scheduleHeadingOffsetsRefresh()
            self.applyPendingScrollAnchorIfNeeded()
            if self.shouldApplyNavigationTargetOnHeight,
               let target = self.pendingNavigationScrollTarget {
                self.shouldApplyNavigationTargetOnHeight = false
                self.attemptNavigationScrollTarget(target)
            }
        }
        webView.contentDidReplace = { [weak self] in
            // The fresh article is in the DOM; a same-height render never
            // fires heightDidChange, so this is the reliable signal.
            self?.applyPendingScrollAnchorIfNeeded()
            self?.updatePointerTracking()
            guard let self, self.webView.hasRequestedDocument else { return }
            if !self.isShowingNativeRenderer { self.watchWebImages() }
            LaunchSignposts.event("domReady")
            self.handleFirstDocumentPaint()
            SpareReaderPool.shared.documentDidPaint()
        }
        webView.taskCheckboxToggled = { [weak self] line, checked in
            self?.toggleTaskCheckbox(onLine: line, checked: checked)
        }
        webView.fragmentLinkActivated = { [weak self] fragment in
            self?.scrollToElement(id: fragment)
        }
        webView.selectedTextDidChange = { [weak self] text in
            self?.selectedTextDidChange?(text)
        }
        webView.pointerDocumentYDidChange = { [weak self] y in
            guard let self,
                  UserDefaults.standard.bool(forKey: "MarkdownPreview.outlineFollowsPointer") else { return }
            self.pointerHeadingID = self.headingOffsetsCSS.lastIndex(where: { $0 <= y })
            self.sticky = nil
            self.notifyActiveHeading(self.pointerHeadingID)
        }
        webView.localMarkdownLinkActivated = { [weak self] url in
            self?.localMarkdownLinkActivated?(url)
        }
        webView.zoomDidChange = { [weak self] zoom in
            // The page relayouts for the new zoom asynchronously. Moving the
            // column now shows the old layout at the new position for a
            // frame before the new layout paints, so wait for that paint.
            // Reads pageZoom then, so a burst of steps lands on the last.
            self?.webView.afterNextPagePaint { [weak self] in
                guard let self else { return }
                // `self.`: the web view of this function would stay alive
                // in its own closure.
                webViewCenteredLeadingConstraint?.constant =
                    -MarkdownHTML.preferredPageWidth * self.webView.pageZoom / 2
            }
            self?.zoomChanged(to: zoom)
        }
        webView.scrollDidChange = { [weak self] in
            self?.evaluateActiveHeading()
        }
        webView.webViewDidAddSubview = { [weak self] in
            self?.spanToolbarPocket()
        }
        webView.enablePersistentZoom(defaultsKey: Self.pageZoomDefaultsKey)
        webView.applyPageZoom(zoom)

        // Under the native renderer's view, when that view is there.
        container.addSubview(webView, positioned: .below, relativeTo: nil)
        // In normal-width mode the web view starts at the centered article's
        // leading edge, leaving a native gutter between it and the split-view
        // divider. Keep that gutter part of the page's scrolling surface.
        container.scrollWheelTarget = webView.webView


        // Normal (centered) mode positions the web view in AppKit rather
        // than letting CSS auto-margins center the column inside the web
        // view. A sidebar/inspector reveal then *moves* the column —
        // applied synchronously with each animation frame — instead of
        // re-centering it, which forces the web process to re-run layout
        // asynchronously and made the column jitter for the duration of
        // the animation (#162). Only the leading edge is placed at the
        // centered column's position; the trailing edge always reaches the
        // container so WebKit's native overlay scrollbar sits at the
        // preview edge. The rendered article is leading-anchored
        // (ContentWidth.hostCentered), so the width the web view gains on
        // the trailing side is inert gutter and mid-animation width
        // changes cannot move the text. The leading constant tracks
        // pageZoom (zoomDidChange above) so the column keeps its 820
        // CSS-px measure at every zoom level.
        let centeredLeading = webView.leadingAnchor.constraint(
            equalTo: container.centerXAnchor,
            constant: -MarkdownHTML.preferredPageWidth * webView.pageZoom / 2)
        // Stay below the split items' holding priorities (content 250,
        // sidebar 260) so window resizing breaks this page-width preference
        // before AppKit changes the user's chosen sidebar width.
        centeredLeading.priority = .init(249)
        webViewCenteredLeadingConstraint = centeredLeading
        webViewCenteredConstraints = [
            centeredLeading,
            webView.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor)
        ]
        webViewFullWidthConstraints = [
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor)
        ]

        // Keep the WKWebView viewport-sized and let WebKit own vertical
        // scrolling. Expanding it to the full document height creates an
        // enormous backing surface that loses Retina resolution on long docs.
        // Pinned to the container's top so macOS 26 can scroll content
        // under the frosted titlebar. Pre-Tahoe the page must stop below
        // the opaque bar instead, so the top moves to the window's chrome
        // boundary once there is a window — see pinWebViewBelowChrome().
        let webViewTop = webView.topAnchor.constraint(equalTo: container.topAnchor)
        webViewTopConstraint = webViewTop
        NSLayoutConstraint.activate([

            webViewTop,
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor)
        ])
        applyContentWidthMode()
        updateUnderPageBackgroundColor()
        if view.window != nil {
            updateObscuredContentInsets()
        }
        return webView
    }

    func display(
        markdown: String,
        sourceURL: URL?,
        assetBaseURL: URL? = nil,
        renderImmediately: Bool = false
    ) {
        displayedInNativeRenderer = false
        // A received share renders only once its remote content is blocked;
        // the rules compile asynchronously the first time.
        pendingShareDisplay?.cancel()
        pendingShareDisplay = nil
        if !ShareLinkOpener.isReceivedCopy(sourceURL) {
            installedWebView?.remoteContentBlocker = nil
        } else if renderer(for: markdown) == .web, webView.remoteContentBlocker == nil {
            // The rules are for the web page; the native page has none.
            // By the renderer of this document, not the setting: a share
            // that starts with the release notes marker is a web page.
            pendingShareDisplay = Task { @MainActor [weak self] in
                guard let blocker = await ShareLinkOpener.remoteContentBlocker(),
                      !Task.isCancelled, let self else { return }
                self.webView.remoteContentBlocker = blocker
                self.display(markdown: markdown, sourceURL: sourceURL,
                             assetBaseURL: assetBaseURL, renderImmediately: renderImmediately)
            }
            return
        }
        if installedWebView?.hasRequestedDocument != true, let sourceURL {
            snapshotSource = (sourceURL, DocumentSnapshotCache.hash(markdown))
        }
        // The same document again (a task was checked, another app saved
        // it): the native reader stays at its place. A window shows one
        // document, so a second text with no file is its draft again.
        let isSameFile = exportSource != nil && exportSource?.sourceURL == sourceURL
        let useNative = renderer(for: markdown) == .native
        imageLookup = nil
        if !isSameFile || assetBaseURL != exportSource?.assetBaseURL || useNative != isShowingNativeRenderer {
            imageWatch = assetBaseURL == nil ? nil : makeImageWatch()
        }
        exportSource = ExportSource(
            markdown: markdown,
            sourceURL: sourceURL,
            assetBaseURL: assetBaseURL
        )
        if pendingPreviewScrollAnchor != nil {
            shouldApplyPendingAnchorOnHeight = true
        }
        if pendingNavigationScrollTarget != nil {
            shouldApplyNavigationTargetOnHeight = true
            // Height events don't re-fire when the new document lays out at
            // the same height — the timer guarantees an attempt.
            scheduleNavigationTargetAttempt()
        }
        resetScrollspy()
        if useNative {
            // The saved picture of the web page is not this renderer's page.
            removeSnapshotOverlay()
            showNativeRenderer(markdown: markdown, keepsScroll: isSameFile)
            // Nothing waits for the web page: the launch pump can stop.
            hasPaintedFirstDocument = true
            return
        }
        removeNativeRenderer()
        webView.display(markdown: markdown, assetBaseURL: assetBaseURL,
                        renderImmediately: renderImmediately)
        scheduleHeadingOffsetsRefresh()
    }

    /// A click on a task's check box, in either renderer.
    private func toggleTaskCheckbox(onLine line: Int, checked: Bool) {
        (view.window?.windowController as? DocumentWindowController)?
            .toggleTaskCheckbox(onLine: line, checked: checked)
    }

    // MARK: - Experimental native renderer

    /// The native renderer's view while it shows the document. In Edit
    /// mode it is the editor too (`MainSplitViewController`).
    private(set) var nativeRenderer: NativeRendererView?
    /// The document the native renderer draws right after the window's
    /// first frame. Its parse, layout and Metal setup would otherwise hold
    /// that frame back.
    private var deferredNativeMarkdown: (markdown: String, keepsScroll: Bool)?

    private func showNativeRenderer(markdown: String, keepsScroll: Bool) {
        displayedInNativeRenderer = true
        installedWebView?.suppressesPageLoads = true
        // A visible WKWebView keeps WebKit's GPU process busy for nothing.
        installedWebView?.isHidden = true
        guard view.window?.isVisible == true else {
            deferredNativeMarkdown = (markdown, keepsScroll)
            // The window controller draws it right after its first frame.
            // This is for a window that comes on screen another way.
            DispatchQueue.main.async { [weak self] in self?.showDeferredNativeRenderer() }
            return
        }
        drawNativeRenderer(markdown: markdown, keepsScroll: keepsScroll)
    }

    /// Draws the document that waited for the window's first frame.
    /// Returns false when nothing waited.
    @discardableResult
    func showDeferredNativeRenderer() -> Bool {
        guard let deferred = deferredNativeMarkdown else { return false }
        deferredNativeMarkdown = nil
        drawNativeRenderer(markdown: deferred.markdown, keepsScroll: deferred.keepsScroll)
        return true
    }

    private func drawNativeRenderer(markdown: String, keepsScroll: Bool) {
        if nativeRenderer == nil {
            let renderer = NativeRendererView(frame: view.bounds)
            renderer.textZoom = pageZoom
            renderer.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(renderer)
            // Under the toolbar on macOS 26, where the page shows through
            // it; the view gets the height of that strip, as the web view
            // does (`updateObscuredContentInsets`). Below the toolbar before
            // that: it is opaque there.
            let top: NSLayoutYAxisAnchor
            if #available(macOS 26.0, *) {
                top = view.topAnchor
                renderer.topInset = fullChromeTopInset
            } else {
                top = view.safeAreaLayoutGuide.topAnchor
            }
            NSLayoutConstraint.activate([
                renderer.topAnchor.constraint(equalTo: top),
                renderer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                renderer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                renderer.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            nativeRenderer = renderer
            renderer.pinchZoomed = { [weak self] zoom, ended in
                self?.pinchZoom(to: zoom, ended: ended)
            }
            #if DEBUG
            renderer.runPinchCheckIfAsked()
            #endif
            renderer.taskCheckboxToggled = { [weak self] line, checked in
                self?.toggleTaskCheckbox(onLine: line, checked: checked)
            }
            renderer.documentChangedInReadMode = { [weak self] markdown in
                (self?.view.window?.windowController as? DocumentWindowController)?.saveReadModeChange(markdown)
            }
            // A large document opens in two steps (`StagedOpen`): its
            // outline after the first one is of its first part.
            renderer.documentDidLoadRest = { [weak self] in
                self?.nativeDocumentDidOpen?()
                // A link to a heading after the first part waited for it.
                self?.applyPendingNavigationTargetToNativePage()
            }
            renderer.linkActivated = { [weak self] href, inNewTab in
                self?.activateNativeLink(href, inNewTab: inNewTab)
            }
            renderer.markdownFileOpened = { [weak self] file, inNewTab in
                guard let self else { return false }
                if inNewTab { localMarkdownLinkOpenedInNewTab?(file) } else { localMarkdownLinkActivated?(file) }
                return true
            }
            renderer.linkMenu = { [weak self] href in
                self?.nativeLinkMenu(for: href)
            }
            renderer.scrollDidChange = { [weak self] in
                self?.evaluateActiveHeading()
            }
            renderer.linkDestination = { [weak self] href in
                self?.nativeLinkDestination(href)
            }
            renderer.imageFileChooser = { [weak self] completion in
                guard let controller = self?.view.window?.windowController as? DocumentWindowController else {
                    completion(nil)
                    return
                }
                controller.chooseReplacementImage(completion)
            }
            renderer.pastedImageSaver = { [weak self] pasteboard, insert in
                (self?.view.window?.windowController as? DocumentWindowController)?
                    .savePastedImages(from: pasteboard, insert: insert)
            }
            // The scroll keys must work without a click first, as they do
            // in the web view. Leave a sidebar or field selection alone.
            let responderIsInWebView = installedWebView.flatMap {
                (view.window?.firstResponder as? NSView)?.isDescendant(of: $0)
            } ?? false
            if let window = view.window, window.firstResponder === window || responderIsInWebView {
                window.makeFirstResponder(renderer)
            }
        }
        nativeRenderer?.imageFilesChanged = { [weak imageWatch] in imageWatch?.watch($0, removing: $1) }
        nativeRenderer?.assetBaseURL = exportSource?.assetBaseURL
        nativeRenderer?.documentURL = exportSource?.sourceURL
        nativeRenderer?.open(markdown, keepsScroll: keepsScroll)
        // The frame is drawn, and goes to the screen with the other changes
        // of this turn of the run loop: "nativePaint" is their commit.
        // `markdown-core/bench/app.py` reads the two.
        LaunchSignposts.event("nativeDraw")
        LaunchSignposts.eventAfterCommit("nativePaint")
        nativeDocumentDidOpen?()
        applyPendingNavigationTargetToNativePage()
        // The outline shows where the reader is in the new document.
        sticky = nil
        evaluateActiveHeading()
    }

    /// The native renderer has the document that `display` gave it: the
    /// core parsed it, so it has its headings (`currentOutline`). For a
    /// large document two times: with its first part, and with all of it
    /// (`StagedOpen`).
    var nativeDocumentDidOpen: (() -> Void)?

    /// True when the last `display` gave its document to the native
    /// renderer. False for the web renderer, and for a document that
    /// waits before it is shown (a received share, which comes with a
    /// later `display`): a native renderer that is there then has the
    /// document before.
    private(set) var displayedInNativeRenderer = false

    /// The document is shown again with the other renderer, after a change
    /// of that setting: with its text and its file.
    var documentRendererDidChange: ((_ markdown: String, _ url: URL?) -> Void)?

    /// The native renderer with the document open in it. Nil for the web
    /// renderer, and while the document waits for the window's first
    /// frame (`nativeDocumentDidOpen` comes then).
    var openNativeRenderer: NativeRendererView? {
        deferredNativeMarkdown == nil ? nativeRenderer : nil
    }

    /// The renderer that shows a document. The release notes are a page
    /// that the web view's stylesheet lays out (`releaseNotesCSS`), so the
    /// web view shows them with either setting.
    private func renderer(for markdown: String) -> RendererSetting {
        MarkdownHTML.isReleaseNotes(markdown) ? .web : RendererSetting.current
    }

    private func removeNativeRenderer() {
        deferredNativeMarkdown = nil
        webView.suppressesPageLoads = false
        webView.isHidden = false
        nativeRenderer?.removeFromSuperview()
        nativeRenderer = nil
    }

    /// True while the native renderer shows, or is about to show, the document.
    private var isShowingNativeRenderer: Bool {
        nativeRenderer != nil || deferredNativeMarkdown != nil
    }

    /// True once the first document's frame has been presented: for the
    /// web view two animation frames after it reached the DOM, for the
    /// native renderer when its first frame is drawn. The launch pump in
    /// DocumentWindowController stops on it.
    private(set) var hasPaintedFirstDocument = false

    func stopWatchingImages() {
        // A pending display could start watching again after the window closed.
        pendingShareDisplay?.cancel()
        pendingShareDisplay = nil
        imageLookup = nil
        imageWatch = nil
    }

    func clearContent() {
        stopWatchingImages()
        exportSource = nil
        resetScrollspy()
        installedWebView?.clearContent()
        deferredNativeMarkdown = nil
        nativeRenderer?.assetBaseURL = nil
        nativeRenderer?.documentURL = nil
        nativeRenderer?.open("", keepsScroll: false)
    }

    private var loadingOverlay: DocumentLoadingOverlayView?

    /// The centered "Loading…" panel for a slow file read. Only over a
    /// blank page: a slow reload of the document already on screen keeps
    /// it readable and leaves the feedback to the sidebar's row spinner.
    func setLoading(_ isLoading: Bool) {
        if isLoading {
            guard loadingOverlay == nil, exportSource == nil else { return }
            let overlay = DocumentLoadingOverlayView()
            overlay.alphaValue = 0
            view.addSubview(overlay)
            NSLayoutConstraint.activate([
                overlay.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
                overlay.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor)
            ])
            loadingOverlay = overlay
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                overlay.animator().alphaValue = 1
            }
        } else {
            loadingOverlay?.removeFromSuperview()
            loadingOverlay = nil
        }
    }

    func sourceFileURLDidChange(_ sourceURL: URL) {
        guard let source = exportSource else { return }
        exportSource = ExportSource(
            markdown: source.markdown,
            sourceURL: sourceURL,
            assetBaseURL: sourceURL.deletingLastPathComponent()
        )
        if source.assetBaseURL != exportSource?.assetBaseURL {
            imageLookup = nil
            imageWatch = makeImageWatch()
            nativeRenderer?.imageFilesChanged = { [weak imageWatch] in imageWatch?.watch($0, removing: $1) }
            if !isShowingNativeRenderer {
                installedWebView?.display(markdown: source.markdown, assetBaseURL: exportSource?.assetBaseURL)
            }
        }
        nativeRenderer?.assetBaseURL = exportSource?.assetBaseURL
        nativeRenderer?.documentURL = exportSource?.sourceURL
        nativeRenderer?.reloadImagesOfAnotherFolder()
    }

    deinit { imageLookup?.cancel() }

    private func makeImageWatch() -> ImageWatches {
        ImageWatches { [weak self] changed in
            if let renderer = self?.nativeRenderer { renderer.reloadImages(changed) }
            else if let watch = self?.imageWatch {
                Task { [weak self, weak watch] in
                    guard let self, let watch, self.imageWatch === watch else { return }
                    _ = await self.webImages(Array(changed))
                }
            }
        }
    }

    private func watchWebImages() {
        guard let imageWatch else { return }
        let known = imageWatch.addresses
        imageLookup = Task { @concurrent [weak self, weak imageWatch] in
            guard !Task.isCancelled, let sources = await self?.webImages([]) else { return }
            var files: [String: URL] = [:]
            for src in sources {
                guard !Task.isCancelled else { return }
                guard let url = URL(string: src) else { continue }
                if let file = MarkdownAssetResolution.servableFile(for: url) {
                    files[src] = file.url
                } else if let file = MarkdownAssetResolution.fileURL(for: url),
                          known[file]?.contains(src) == true {
                    files[src] = file // Temporarily missing during a save.
                }
            }
            await imageWatch?.watch(files, replacing: true)
        }
    }

    private func webImages(_ reload: [String]) async -> [String]? {
        let result = try? await installedWebView?.webView.callAsyncJavaScript(#"""
            const sources = new Set(), changed = new Set(reload);
            const version = Date.now(), base = document.baseURI;
            function image(src) {
                let href = src;
                if (!href.startsWith('md-asset:')) {
                    try { href = new URL(src, base).href; } catch { return src; }
                    if (!href.startsWith('md-asset:')) return src;
                }
                // Our token is always last, before the fragment. Leave other query bytes alone.
                const key = href.includes('mdp-reload=') ?
                    href.replace(/^([^#]*)[?&]mdp-reload=\d+(?=#|$)/, '$1') : href;
                if (!changed.size) sources.add(key);
                if (!changed.has(key)) return src;
                return key.replace(/^[^#]*/, path =>
                    path + (path.includes('?') ? '&' : '?') + 'mdp-reload=' + version);
            }
            for (const el of document.querySelectorAll('img, picture source')) {
                const src = el.tagName === 'IMG' && el.src;
                if (src && src.startsWith('md-asset:')) {
                    const next = image(src);
                    if (next !== src) el.src = next;
                }
                // Keep the density/width descriptors and commas in data URLs.
                const set = el.srcset?.replace(/(\S+),(?=\s|$)|(\S+)[^,]*,?/g,
                    (part, bare, sized) => image(bare || sized) + part.slice((bare || sized).length));
                if (set && set !== el.srcset) el.srcset = set;
            }
            return Array.from(sources);
            """#, arguments: ["reload": reload], in: nil, contentWorld: .page)
        return result as? [String]
    }

    /// Drops scrollspy state before a doc swap so the previous doc's
    /// heading doesn't briefly stay marked.
    @objc private func updatePointerTracking() {
        let enabled = UserDefaults.standard.bool(forKey: "MarkdownPreview.outlineFollowsPointer")
        installedWebView?.webView.evaluateJavaScript("window.mdPreviewPointerTracking = \(enabled ? "true" : "false");", completionHandler: nil)
        if !enabled {
            pointerHeadingID = nil
            evaluateActiveHeading()
        }
    }

    private var pointerHeadingID: Int?

    private func resetScrollspy() {
        pointerHeadingID = nil
        headingOffsetsCSS = []
        sticky = nil
        notifyActiveHeading(nil)
    }

    /// The outline has new rows (another document, or a heading that the
    /// reader typed): the row of the heading that the reader is in is
    /// said again, also when it has the number that it had, and the pin
    /// of a click is of the rows before.
    func refreshActiveHeadingOfNativePage() {
        guard openNativeRenderer != nil else { return }
        sticky = nil
        lastActiveHeadingID = Int.min
        evaluateActiveHeading()
    }

    private func notifyActiveHeading(_ headingID: Int?) {
        guard headingID != lastActiveHeadingID else { return }
        lastActiveHeadingID = headingID
        activeHeadingDidChange?(headingID)
    }

    func find(_ query: String,
              backwards: Bool = false,
              mode: SearchMode = .contains,
              completion: ((FindResult) -> Void)? = nil) {
        let pasteboard = NSPasteboard(name: .find)
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString(query, forType: .string)
        pendingFlashWork?.cancel()
        // The native page has no web page to search: the core finds the
        // matches, and its view scrolls to the one the reader is at.
        if let native = openNativeRenderer {
            // The find bar shows the count again after a change of the text.
            native.findCountDidChange = completion
            // Not as the argument of the call: with no completion, the
            // search would not run.
            let result = native.find(query, backwards: backwards, mode: mode)
            completion?(result)
            return
        }
        // A native page that waits for the window's first frame.
        guard !isShowingNativeRenderer else {
            completion?(.none)
            return
        }
        webView.find(query, backwards: backwards, mode: mode) { [weak self] result in
            guard let self else {
                completion?(result)
                return
            }
            if let top = result.top, let bottom = result.bottom {
                let needsScroll = !self.isMatchVisible(top: top, bottom: bottom)
                if needsScroll {
                    self.webView.scrollDocument(to: top)
                }
                let delay: TimeInterval = needsScroll ? 0.18 : 0
                let work = DispatchWorkItem { [weak self] in
                    self?.webView.flashCurrentMatch()
                }
                self.pendingFlashWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            }
            completion?(result)
        }
    }

    private func isMatchVisible(top: CGFloat, bottom: CGFloat) -> Bool {
        let metrics = webView.scrollMetrics
        let visibleTop = metrics.position
        let visibleBottom = metrics.position + metrics.viewportHeight
        return top >= visibleTop && bottom <= visibleBottom
    }

    func printDocument(completion: ((Bool) -> Void)? = nil) {
        // Finder's Print and `open -p` come here without the menu's check.
        guard canPrintDocument, let window = view.window, let source = exportSource else {
            completion?(false)
            return
        }
        if let nativeRenderer {
            // The native page prints its own pages of paper, with the
            // text as the reader has it now.
            Task {
                let didPrint = await NativePaperPrint.run(for: nativeRenderer, assetBase: source.assetBaseURL, from: window)
                completion?(didPrint)
            }
            return
        }
        webView.printDocument(assetBaseURL: source.assetBaseURL, from: window, completion: completion)
    }

    /// Print reads the web page, or the native renderer's paper. Not while
    /// a native page waits for its first frame: it has no text yet.
    var canPrintDocument: Bool {
        exportSource != nil && (!isShowingNativeRenderer || nativeRenderer != nil)
    }

    /// Export reads the web page, or the native renderer's text, as Print
    /// does.
    var hasExportableDocument: Bool { canPrintDocument }

    func exportDocument() {
        guard hasExportableDocument, let window = view.window, let source = exportSource else { return }
        if exportNative(opensOnPDF: false, from: window) { return }
        webView.exportDocument(
            markdown: source.markdown,
            sourceURL: source.sourceURL,
            assetBaseURL: source.assetBaseURL,
            from: window
        )
    }

    func exportPDF() {
        guard hasExportableDocument, let window = view.window, let source = exportSource else { return }
        if exportNative(opensOnPDF: true, from: window) { return }
        webView.exportPDF(
            markdown: source.markdown,
            sourceURL: source.sourceURL,
            assetBaseURL: source.assetBaseURL,
            from: window
        )
    }

    /// The export panel of the native page. False for a web page.
    private func exportNative(opensOnPDF: Bool, from window: NSWindow) -> Bool {
        guard let nativeRenderer else { return false }
        let source = exportSource
        Task {
            await NativePaperPrint.export(nativeRenderer, sourceURL: source?.sourceURL, assetBase: source?.assetBaseURL,
                                          opensOnPDF: opensOnPDF, from: window)
        }
        return true
    }

    func zoomIn() { stepZoom(increasing: true) }
    func zoomOut() { stepZoom(increasing: false) }

    func resetZoom() {
        guard let installedWebView else { return setZoomWithoutWebView(1.0) }
        installedWebView.resetZoom()
    }

    /// The text size of the window. The web view has it when there is one,
    /// and the native page when there is none.
    var pageZoom: CGFloat {
        installedWebView?.pageZoom ?? nativeRenderer?.textZoom ?? TextSizeSetting.currentZoom
    }

    private func stepZoom(increasing: Bool) {
        guard let installedWebView else {
            return setZoomWithoutWebView(MarkdownWebView.nextZoomStep(from: pageZoom, increasing: increasing))
        }
        if increasing { installedWebView.zoomIn() } else { installedWebView.zoomOut() }
    }

    /// A zoom step of a window with no web view, with the rules of the web
    /// view's (`MarkdownWebView.setPageZoom`).
    private func setZoomWithoutWebView(_ value: CGFloat, persist: Bool = true) {
        let zoom = MarkdownWebView.clampedZoom(value)
        guard abs(zoom - pageZoom) > 0.001 else { return }
        if persist {
            MarkdownWebView.storeZoom(zoom, forKey: Self.pageZoomDefaultsKey)
        }
        zoomChanged(to: zoom)
    }

    /// A pinch on the native page, with the rules of a pinch on the web
    /// view (`MarkdownWebView.magnifyPreview`): the same limits, no save
    /// during the gesture, and one save at its end.
    private func pinchZoom(to value: CGFloat, ended: Bool) {
        if ended {
            MarkdownWebView.storeZoom(pageZoom, forKey: Self.pageZoomDefaultsKey)
        } else if let installedWebView {
            installedWebView.applyPageZoom(value)
        } else {
            setZoomWithoutWebView(value, persist: false)
        }
    }

    /// The window has a new text size: the native page takes it, and the
    /// toolbar shows it.
    private func zoomChanged(to zoom: CGFloat) {
        nativeRenderer?.textZoom = zoom
        zoomDidChange?(zoom)
    }

    /// Normalized top-of-viewport position used when handing the document to
    /// the editor, whose content height differs slightly from the preview.
    var scrollProgress: CGFloat {
        guard let metrics = installedWebView?.scrollMetrics else { return 0 }
        let maxY = max(metrics.documentHeight - metrics.viewportHeight, 0)
        guard maxY > 0 else { return 0 }
        return min(max(metrics.position / maxY, 0), 1)
    }

    func sourceScrollAnchor(completion: @escaping (SourceScrollAnchor?) -> Void) {
        guard let webView = installedWebView else { return completion(nil) }
        let visibleTop = webView.scrollMetrics.position
        webView.sourceAnchor(atDocumentY: visibleTop / webView.pageZoom, completion: completion)
    }

    func prepareToRestoreSourceScrollAnchor(_ anchor: SourceScrollAnchor?) {
        pendingPreviewScrollAnchor = anchor
    }

    func restoreSourceScrollAnchor(_ anchor: SourceScrollAnchor,
                                   completion: (() -> Void)? = nil) {
        guard let webView = installedWebView else {
            completion?()
            return
        }
        webView.sourceOffset(forPosition: anchor.sourcePosition) { [weak self] sourceTop in
            guard let self, let sourceTop else {
                completion?()
                return
            }
            // topGap re-creates a viewport that sat inside the page padding
            // above the anchor's rendered top (document-top case).
            let target = max((sourceTop - anchor.topGap) * self.webView.pageZoom, 0)
            // A mode switch is a position hand-off, not a navigation: land
            // instantly. An animated scroll here reads as jitter when the
            // editor overlay is hidden.
            self.webView.scrollDocument(to: target, topMargin: 0, duration: 0)
            completion?()
        }
    }

    /// Applies the scroll anchor captured from the editor once the fresh
    /// article is in place, then reports it so the views can swap visibility.
    private func applyPendingScrollAnchorIfNeeded() {
        guard shouldApplyPendingAnchorOnHeight,
              let anchor = pendingPreviewScrollAnchor else { return }
        shouldApplyPendingAnchorOnHeight = false
        pendingPreviewScrollAnchor = nil
        restoreSourceScrollAnchor(anchor) { [weak self] in
            guard let self else { return }
            self.pendingAnchorRestored?()
            self.pendingAnchorRestored = nil
        }
    }

    private var didHandleFirstDocumentPaint = false
    private var snapshotOverlay: DocumentSnapshotOverlayView?
    private var snapshotWebViewFrame: NSRect?
    /// The file and content hash of the first document, for its snapshot.
    private var snapshotSource: (url: URL, contentHash: String)?
    private var shownSnapshotMetadata: DocumentSnapshotCache.Metadata?

    /// Covers the reader with the saved image of this document, if it
    /// matches what the page will look like. Call before the window shows.
    func showSnapshot(_ prefetch: DocumentSnapshotCache.Prefetch) {
        guard RendererSetting.current == .web,
              snapshotOverlay == nil,
              let expected = snapshotMetadata(contentHash: prefetch.contentHash),
              let image = DocumentSnapshotCache.shared.image(for: prefetch, expected: expected),
              let container = webView.superview else { return }
        var frame = webView.frame
        let inset = CGFloat(expected.topInset)
        frame.size.height -= inset
        if container.isFlipped { frame.origin.y += inset }
        let overlay = DocumentSnapshotOverlayView(image: image, frame: frame,
                                                  scale: view.window?.backingScaleFactor ?? 2)
        container.addSubview(overlay, positioned: .above, relativeTo: webView)
        snapshotOverlay = overlay
        snapshotWebViewFrame = webView.frame
        shownSnapshotMetadata = expected
    }

    private func removeSnapshotOverlay() {
        snapshotOverlay?.removeFromSuperview()
        snapshotOverlay = nil
    }

    /// The inset the page will use, even before the window has applied it.
    private var snapshotTopInset: CGFloat {
        if #available(macOS 26.0, *) {
            return fullChromeTopInset
        }
        return 0
    }

    private func snapshotMetadata(contentHash: String) -> DocumentSnapshotCache.Metadata? {
        let size = webView.bounds.size
        guard size.width > 0, size.height > 0,
              let scale = view.window?.backingScaleFactor else { return nil }
        let isDark = view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return DocumentSnapshotCache.Metadata(
            contentHash: contentHash,
            pixelWidth: Int((size.width * scale).rounded()),
            pixelHeight: Int((size.height * scale).rounded()),
            isDark: isDark,
            settings: ReaderRenderSettings.current.fingerprint,
            zoom: Double(webView.pageZoom),
            topInset: Double(snapshotTopInset)
        )
    }

    /// Two animation frames after the first document reached the DOM, its
    /// frame is on screen: the snapshot can go, and a new one can be saved.
    private func handleFirstDocumentPaint() {
        guard !didHandleFirstDocumentPaint else { return }
        didHandleFirstDocumentPaint = true
        webView.webView.callAsyncJavaScript(
            "await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));",
            arguments: [:], in: nil, in: .page
        ) { [weak self] result in
            // A failed wait (the page went away, a script error) is not a
            // paint: keep the first-window pump waiting for its deadline and
            // save no image of an unpainted page. The snapshot still comes
            // off, as it always did, so the page is not hidden behind it.
            guard case .success = result else {
                self?.removeSnapshotOverlay()
                return
            }
            #if DEBUG
            Logger.perf.debug(
                "[mdp-perf-open] painted t=\(DispatchTime.now().uptimeNanoseconds, privacy: .public) wall=\(Date().timeIntervalSince1970, privacy: .public) snapshot=\(self?.snapshotOverlay != nil, privacy: .public)"
            )
            #endif
            // The page says that it painted; "webPaint" is the commit of
            // a frame of it in this process, as "nativePaint" is.
            // `markdown-core/bench/app.py` reads the two.
            LaunchSignposts.event("webDraw")
            self?.webView.afterNextPagePaint { LaunchSignposts.event("webPaint") }
            self?.hasPaintedFirstDocument = true
            self?.removeSnapshotOverlay()
            self?.saveSnapshotIfNeeded()
        }
    }

    /// True while the displayed document is still the one `snapshotSource`
    /// describes. A later display can replace it before its first paint.
    private func isShowingSnapshotSource(_ source: (url: URL, contentHash: String)) -> Bool {
        guard let shown = exportSource else { return false }
        return shown.sourceURL == source.url
            && DocumentSnapshotCache.hash(shown.markdown) == source.contentHash
    }

    private func saveSnapshotIfNeeded() {
        guard let source = snapshotSource,
              isShowingSnapshotSource(source),
              !webView.lastDisplayMayChangeAfterFirstPaint,
              currentScrollPosition == 0,
              let metadata = snapshotMetadata(contentHash: source.contentHash),
              metadata != shownSnapshotMetadata else { return }
        webView.webView.takeSnapshot(with: nil) { [weak self] image, _ in
            // The capture is asynchronous: drop it if the document, size,
            // appearance or settings changed before WebKit took the image.
            guard let self, self.isShowingSnapshotSource(source),
                  self.snapshotMetadata(contentHash: source.contentHash) == metadata,
                  let cgImage = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            DocumentSnapshotCache.shared.store(cgImage, fileURL: source.url, metadata: metadata)
        }
    }

    func reloadPreviewForSettingChange() {
        applyContentWidthMode()
        // The renderer itself changed: show the document again with it.
        if let source = exportSource, (renderer(for: source.markdown) == .native) != isShowingNativeRenderer {
            display(markdown: source.markdown, sourceURL: source.sourceURL, assetBaseURL: source.assetBaseURL)
            documentRendererDidChange?(source.markdown, source.sourceURL)
            return
        }
        nativeRenderer?.applyStyle()
        installedWebView?.reloadPreviewForSettingChange()
    }

    /// Repaints the native page background and restyles the loaded preview
    /// page after a theme color change in Settings.

    func applyReaderLayout() {
        nativeRenderer?.applyStyle()
        installedWebView?.applyReaderLayout()
    }

    func applyThemeColors() {
        view.needsDisplay = true
        updateUnderPageBackgroundColor()
        updateObscuredContentInsets()
        nativeRenderer?.applyStyle()
        installedWebView?.applyThemeColors()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        if snapshotOverlay != nil, webView.frame != snapshotWebViewFrame {
            removeSnapshotOverlay()
        }
        updateObscuredContentInsets()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        // The chrome (toolbar, accessories) is final here; layout passes
        // before it attaches see a smaller contentLayoutRect.
        updateObscuredContentInsets()
        observeWindowChrome()
    }

    private var contentLayoutObservation: NSKeyValueObservation?

    /// Showing or hiding the native tab bar can change the content area
    /// without laying out this full-height view. Follow the window's chrome
    /// directly, as the editor does, without forcing a nested layout pass.
    private func observeWindowChrome() {
        contentLayoutObservation = view.window?.observe(\.contentLayoutRect) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.updateObscuredContentInsets()
            }
        }
    }

    /// The search row sits in the content host beneath the native toolbar.
    weak var findOverlay: NSView?

    /// The formatting controls. The preview is hidden while editing; legacy
    /// rows still affect page padding during the exit hand-off, while the
    /// macOS 26 floating controls intentionally do not.
    weak var formattingBar: NSView?

    func chromeOverlaysDidChange() {
        updateObscuredContentInsets()
    }

    /// The whole obscured strip, including the native tab bar. AppKit
    /// exposes the tab bar as a bottom titlebar accessory; subtracting its
    /// height would let it consume the page's top padding.
    private var fullChromeTopInset: CGFloat {
        guard let window = view.window, let contentView = window.contentView else {
            return view.safeAreaInsets.top
        }
        var inset = contentView.bounds.height - window.contentLayoutRect.maxY
        if MainSplitViewController.usesNativeChromeAccessories {
            // Measured from the bars, not `view.safeAreaInsets`: the safe
            // area follows an accessory show, hide, or removal only on the
            // next layout pass, and this view may not get one — the frost
            // then lagged one step behind the strip (missing while it was
            // shown, still covering the page after it was gone).
            inset += MainSplitViewController.nativeAccessoryHeight(findOverlay, in: window)
            if !MainSplitViewController.usesFloatingFormattingBar {
                inset += MainSplitViewController.nativeAccessoryHeight(formattingBar, in: window)
            }
            return max(0, inset)
        }
        if #available(macOS 26.0, *),
           let find = findOverlay, find.window === window, !find.isHidden {
            inset += find.fittingSize.height - MainSplitViewController.tabBarOverlap(for: window)
        }
        return max(0, inset)
    }

    /// Pre-Tahoe there is no frost and no `obscuredContentInsets`, so the
    /// page must not run under the opaque titlebar: the toolbar's effect
    /// views blend within the window and would composite whatever scrolls
    /// beneath them. The web view hangs off the window's contentLayoutGuide
    /// — the bottom of all titlebar chrome, native tab bar included — the
    /// same anchor the chrome overlays use, so the boundary tracks the
    /// chrome instead of a measured constant that goes stale the moment
    /// nothing forces another layout pass. Full screen follows for free:
    /// the guide reaches the top of the screen there, so the page runs full
    /// height and the revealed toolbar floats over it, the way it floats
    /// over content in every native app.
    ///
    /// The window keeps .fullSizeContentView, so only the web view moves —
    /// the sidebar still spans full height, the way Finder and Preview do.
    private func pinWebViewBelowChrome() {
        guard let webView = installedWebView else { return }
        if webViewChromeTopConstraint == nil,
           let guide = view.window?.contentLayoutGuide as? NSLayoutGuide {
            webViewTopConstraint?.isActive = false
            let top = webView.topAnchor.constraint(equalTo: guide.topAnchor)
            top.isActive = true
            webViewChromeTopConstraint = top
        }
        let findHeight: CGFloat
        if let find = findOverlay, find.window === view.window, !find.isHidden {
            findHeight = max(0, find.fittingSize.height - MainSplitViewController.tabBarOverlap(for: view.window))
        } else {
            findHeight = 0
        }
        webViewChromeTopConstraint?.constant = findHeight
    }

    private func updateObscuredContentInsets() {
        guard #available(macOS 26.0, *) else {
            pinWebViewBelowChrome()
            return
        }
        // Theme-independent, and never 0: WebKit adopts the titlebar inset
        // automatically on macOS 26 and an explicit 0 stomps that for the
        // web view's lifetime — the page then collides with the toolbar
        // until the window is recreated. Keeping the explicit value equal
        // to the chrome strip matches the automatic behavior exactly.
        let inset = fullChromeTopInset
        guard view.window != nil else { return }
        // Zero too (full screen): the native view has no inset of its own
        // to fall back on, as the web view has.
        nativeRenderer?.topInset = inset
        (findOverlay as? DocumentWindowController.EditAccessoryContainerView)?.isOverNativePage = nativeRenderer != nil
        // The find bar is closed by a line, as it is over the web page.
        if #available(macOS 27.0, *) {
            nativeRenderer?.showsTopEdgeLine = findOverlay?.isHidden == false && findOverlay?.window === view.window
        }
        guard inset > 0, let webView = installedWebView else { return }
        if webView.webView.obscuredContentInsets.top != inset {
            webView.webView.obscuredContentInsets = NSEdgeInsets(
                top: inset, left: 0, bottom: 0, right: 0
            )
        }
        spanToolbarPocket()
    }

    /// In centered mode the web view starts at the article's leading edge,
    /// and with it the toolbar strip WebKit draws for the obscured inset.
    /// Carry that strip across the gutter so the toolbar has one backing.
    private func spanToolbarPocket() {
        guard let installedWebView else { return }
        toolbarPocketSpan.update(pocketIn: installedWebView.webView, spanning: view)
    }

    /// The scroll pocket WebKit draws for the obscured strip takes its color
    /// from underPageBackgroundColor, not from the page CSS. Set on theme
    /// and appearance changes only — a system appearance change need not
    /// trigger layout, and assigning every layout pass repaints transitions.
    private func updateUnderPageBackgroundColor() {
        guard #available(macOS 26.0, *) else { return }
        // WebKit snapshots a CGColor in the setter. Resolve even the system
        // fallback against this view's appearance, then reassign when it changes.
        let isDark = view.effectiveAppearance
            .bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let color = ThemeColorsSetting.current.color(
            .windowBackground, isDark ? .dark : .light
        ) ?? .clear
        guard let webView = installedWebView else { return }
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            webView.webView.underPageBackgroundColor = color.usingColorSpace(.sRGB) ?? color
        }
    }

    func applyTextSizeSetting() {
        guard let installedWebView else {
            return setZoomWithoutWebView(TextSizeSetting.currentZoom, persist: false)
        }
        installedWebView.applyPersistedZoom()
    }

    /// Swaps the web view between the AppKit-centered page column and a
    /// full-bleed layout. See the loadView comment for why centering lives
    /// at the constraint layer instead of CSS.
    private func applyContentWidthMode() {
        switch ContentWidthSetting.current {
        case .normal:
            NSLayoutConstraint.deactivate(webViewFullWidthConstraints)
            NSLayoutConstraint.activate(webViewCenteredConstraints)
        case .fullWidth:
            NSLayoutConstraint.deactivate(webViewCenteredConstraints)
            NSLayoutConstraint.activate(webViewFullWidthConstraints)
        }
    }

    func scrollToHeading(index: Int) {
        // The native page has its headings in the core, in the order of
        // the outline.
        if let native = openNativeRenderer {
            guard native.scroll(toHeading: index) else { return }
            // The pin of the click (`markHeadingActiveFromClick`, which
            // comes before this) is at the place that the page went to,
            // with no time to wait: the native page is there at once.
            if sticky?.headingID == index {
                sticky = StickyPin(headingID: index, holdUntil: .now(), anchor: native.scrollMetrics.position)
            }
            return
        }
        guard !isShowingNativeRenderer else { return }
        webView.headingOffset(index: index) { [weak self] offset in
            guard let self, let offset else { return }
            self.webView.scrollDocument(to: offset)
        }
    }

    /// Pin a heading active immediately so even a no-op scroll (last
    /// heading on a short doc) gives feedback. The pin survives small
    /// scroll movements; only a viewport-fraction scroll away from where
    /// the click landed releases it.
    func markHeadingActiveFromClick(_ headingID: Int) {
        let anchor = expectedScrollPosition(forHeading: headingID)
            ?? currentScrollPosition
        sticky = StickyPin(headingID: headingID,
                           holdUntil: .now() + Self.stickyHoldDuration,
                           anchor: anchor)
        notifyActiveHeading(headingID)
    }

    /// Where `scrollDocument` would land for `headingID` — the same
    /// clamped target the click animation aims at. Used as the pin's
    /// distance reference.
    private func expectedScrollPosition(forHeading headingID: Int) -> CGFloat? {
        guard headingID >= 0,
              headingID < headingOffsetsCSS.count else { return nil }
        let metrics = webView.scrollMetrics
        let zoom = max(webView.pageZoom, 0.001)
        let topMargin: CGFloat = 12
        let y = headingOffsetsCSS[headingID] * zoom
        let maxY = max(metrics.documentHeight - metrics.viewportHeight, 0)
        return max(0, min(y - topMargin, maxY))
    }

    /// Scroll target applied once the next `display()` has rendered;
    /// `nil` drops a stale target.
    func prepareToScrollAfterNavigation(to target: NavigationScrollTarget?) {
        pendingNavigationScrollTarget = target
        shouldApplyNavigationTargetOnHeight = false
        navigationTargetRetriesLeft = target == nil ? 0 : Self.navigationTargetMaxRetries
    }

    /// Document opening can finish after display() has already started.
    /// Arm the target immediately and retry until the new page has geometry.
    func scrollToAnchorWhenReady(_ fragment: String) {
        prepareToScrollAfterNavigation(to: .anchor(fragment))
        // The native page that has the document goes there now.
        if openNativeRenderer != nil, displayedInNativeRenderer {
            applyPendingNavigationTargetToNativePage()
            return
        }
        shouldApplyNavigationTargetOnHeight = true
        scheduleNavigationTargetAttempt()
    }

    /// Immediate fragment scroll within the already-rendered document.
    func scrollToAnchor(_ fragment: String) {
        if openNativeRenderer != nil {
            scrollNativePage(toFragment: fragment)
            return
        }
        scrollToElement(id: fragment)
    }

    var currentScrollPosition: CGFloat {
        installedWebView?.scrollMetrics.position ?? 0
    }

    private func attemptNavigationScrollTarget(_ target: NavigationScrollTarget) {
        // The document is the native page's: the target waits for that
        // page (it can come later, with the window) and not for the web
        // view, which has no page then.
        if displayedInNativeRenderer {
            applyPendingNavigationTargetToNativePage()
            return
        }
        guard webView.isScrollGeometrySynced else {
            retryNavigationTarget()
            return
        }
        switch target {
        case .anchor(let fragment):
            webView.elementOffset(id: fragment) { [weak self] offset in
                guard let self,
                      self.pendingNavigationScrollTarget != nil else { return }
                guard let offset else {
                    self.retryNavigationTarget()
                    return
                }
                self.pendingNavigationScrollTarget = nil
                self.webView.scrollDocument(to: offset)
            }
        case .position(let y):
            // Synced geometry can still be the blank page — hold out until
            // the offset is reachable, clamping only as a last resort.
            let metrics = webView.scrollMetrics
            let reachable = max(metrics.documentHeight - metrics.viewportHeight, 0)
            guard y <= reachable || navigationTargetRetriesLeft <= 0 else {
                retryNavigationTarget()
                return
            }
            pendingNavigationScrollTarget = nil
            // Exact restore: no top margin, no animation.
            webView.scrollDocument(to: y, topMargin: 0, duration: 0)
        }
    }

    private func retryNavigationTarget() {
        guard navigationTargetRetriesLeft > 0 else {
            pendingNavigationScrollTarget = nil
            return
        }
        navigationTargetRetriesLeft -= 1
        shouldApplyNavigationTargetOnHeight = true
        scheduleNavigationTargetAttempt()
    }

    private func scheduleNavigationTargetAttempt() {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.navigationTargetRetryInterval) { [weak self] in
            guard let self, let target = self.pendingNavigationScrollTarget else { return }
            self.attemptNavigationScrollTarget(target)
        }
    }

    /// Where a link of the native page goes, as text for the reader: the
    /// address that a click opens, with a relative path as the file that
    /// it names. The target as it is for one that goes nowhere.
    private func nativeLinkDestination(_ href: String) -> String? {
        // The home folder of the reader, not the app's container.
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { String(cString: $0) } ?? NSHomeDirectory()
        return nativeLinkTarget(href)?.displayText(home: home) ?? href
    }

    /// Where a link of the native page goes, from its target as the
    /// document has it: resolved against the folder of the document.
    private func nativeLinkTarget(_ href: String) -> MarkdownLinkTarget? {
        MarkdownLinkTarget.resolve(href: href, assetBase: exportSource?.assetBaseURL)
    }

    /// The menu of a link of the native page: the items of the web page's
    /// link menu, and one for a new tab. `nil` for a link that goes
    /// nowhere.
    private func nativeLinkMenu(for href: String) -> NSMenu? {
        guard let target = nativeLinkTarget(href) else { return nil }
        // No menu for an address that a click does not open, as the web
        // page has none for it (`MarkdownWebView.showLinkContextMenu`).
        if case .external(let address) = target,
           !["https", "http", "mailto", "file"].contains(address.scheme?.lowercased() ?? ""),
           !ExternalLinkPolicy.isExternal(address) { return nil }
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ object: Any) {
            let item = NSMenuItem(title: NSLocalizedString(title, comment: "Link context menu"),
                                  action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = object
            menu.addItem(item)
        }
        add("Open Link", #selector(openNativeMenuLink(_:)), href)
        let copied: String
        switch target {
        case .markdownFile(let file):
            add("Open Link in New Tab", #selector(openNativeMenuLinkInNewTab(_:)), file)
            add("Open Link in New Window", #selector(openNativeMenuLinkInNewWindow(_:)), file)
            copied = file.absoluteString
        case .file(let file): copied = file.absoluteString
        case .external(let address): copied = address.absoluteString
        case .fragment(let fragment): copied = "#" + fragment
        }
        add("Copy Link", #selector(copyNativeMenuLink(_:)), copied)
        return menu
    }

    @objc private func openNativeMenuLink(_ sender: NSMenuItem) {
        guard let href = sender.representedObject as? String else { return }
        activateNativeLink(href)
    }

    @objc private func openNativeMenuLinkInNewTab(_ sender: NSMenuItem) {
        guard let file = sender.representedObject as? URL else { return }
        localMarkdownLinkOpenedInNewTab?(file)
    }

    @objc private func openNativeMenuLinkInNewWindow(_ sender: NSMenuItem) {
        guard let file = sender.representedObject as? URL else { return }
        // "Previous releases" at the end of a version's notes: the
        // history is downloaded before it opens, as for a click.
        if ReleaseNotes.isHistoryFile(file) {
            (NSApp.delegate as? AppDelegate)?.openReleaseNotes()
            return
        }
        (view.window?.windowController as? DocumentWindowController)?.openInNewWindow(file)
    }

    @objc private func copyNativeMenuLink(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Goes to the place of the native page that a fragment names: a
    /// heading, by its text as an address has it, or the top of the
    /// page. False for a fragment of no place, and with no native page.
    @discardableResult
    private func scrollNativePage(toFragment fragment: String) -> Bool {
        openNativeRenderer?.scroll(toFragment: fragment) ?? false
    }

    /// The place that a navigation asked for, in the native page that has
    /// the document now (a link to a place of another document). The web
    /// page waits for its layout; the native page has its headings as
    /// soon as it has the document.
    private func applyPendingNavigationTargetToNativePage() {
        guard let renderer = openNativeRenderer, displayedInNativeRenderer,
              let target = pendingNavigationScrollTarget else { return }
        // A heading can be in the rest of a large document, which the
        // core does not have yet (`StagedOpen`): the target waits for it
        // (`documentDidLoadRest`).
        if case .anchor = target, renderer.isLoadingRest { return }
        pendingNavigationScrollTarget = nil
        shouldApplyNavigationTargetOnHeight = false
        navigationTargetRetriesLeft = 0
        // An offset of the web page (the way back to a place) is no
        // offset of this page: it goes, so that it is not there for a
        // later document.
        if case .anchor(let fragment) = target { scrollNativePage(toFragment: fragment) }
    }

    /// A click on a link of the native page: the same places as a click
    /// on that link of the web page (`MarkdownWebView.activateLink`).
    /// `inNewTab`: another Markdown document opens in a tab behind this
    /// one; each other kind of link goes where it goes with a click.
    private func activateNativeLink(_ href: String, inNewTab: Bool = false) {
        switch nativeLinkTarget(href) {
        case .fragment(let fragment): scrollNativePage(toFragment: fragment)
        case .markdownFile(let file):
            if inNewTab { localMarkdownLinkOpenedInNewTab?(file) } else { localMarkdownLinkActivated?(file) }
        case .file(let file): NSWorkspace.shared.open(file)
        case .external(let address): ExternalLinkOpener.open(address, window: view.window)
        case nil: break
        }
    }

    private func scrollToElement(id: String) {
        // Not for a native page that waits for the window's first frame.
        guard !isShowingNativeRenderer else { return }
        webView.elementOffset(id: id) { [weak self] offset in
            guard let self, let offset else { return }
            self.webView.scrollDocument(to: offset)
        }
    }

    // MARK: - Scrollspy

    private static let headingOffsetsRefreshDelay: TimeInterval = 0.05
    /// CSS-px window from the doc top in which a heading counts as the
    /// "lead" — close enough that body padding alone is what kept it
    /// below the activation line at scroll-top. Past this, the heading
    /// must earn its highlight by being scrolled past.
    private static let leadHeadingThreshold: CGFloat = 80

    private func scheduleHeadingOffsetsRefresh() {
        pendingHeadingOffsetsRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.refreshHeadingOffsets()
        }
        pendingHeadingOffsetsRefresh = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + Self.headingOffsetsRefreshDelay, execute: work
        )
    }

    private func refreshHeadingOffsets() {
        webView.collectHeadingOffsets { [weak self] offsets in
            guard let self else { return }
            self.headingOffsetsCSS = offsets
            self.evaluateActiveHeading()
        }
    }

    private func evaluateActiveHeading() {
        // The pointer's heading comes from the web page only.
        if openNativeRenderer == nil,
           UserDefaults.standard.bool(forKey: "MarkdownPreview.outlineFollowsPointer"),
           let pointerHeadingID, sticky == nil {
            notifyActiveHeading(pointerHeadingID)
            return
        }
        if let pin = sticky {
            if DispatchTime.now() < pin.holdUntil { return }
            if !hasMovedFar(from: pin.anchor) { return }
            sticky = nil
        }
        if let native = openNativeRenderer {
            switch native.activeHeading() {
            case .heading(let index): notifyActiveHeading(index)
            case .none: notifyActiveHeading(nil)
            case .busy where !activeHeadingRetryScheduled:
                // No answer while the core works on a frame: the outline
                // keeps its row, and one later call asks again, so the
                // last step of a scroll is not lost.
                activeHeadingRetryScheduled = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    self?.activeHeadingRetryScheduled = false
                    self?.evaluateActiveHeading()
                }
            case .busy: break
            }
            return
        }
        notifyActiveHeading(computeActiveHeadingID())
    }

    private var activeHeadingRetryScheduled = false

    private func hasMovedFar(from anchor: CGFloat) -> Bool {
        let position, viewportHeight: CGFloat
        if let native = openNativeRenderer {
            (position, viewportHeight) = native.scrollMetrics
        } else {
            guard let metrics = installedWebView?.scrollMetrics else { return false }
            (position, viewportHeight) = (metrics.position, metrics.viewportHeight)
        }
        return abs(position - anchor) >= viewportHeight * Self.stickyReleaseFraction
    }

    /// Last heading whose top has scrolled above the activation line.
    /// Lead-heading bump handles the doc-starts-with-a-heading case;
    /// short-doc-last-heading is handled by `markHeadingActiveFromClick`.
    private func computeActiveHeadingID() -> Int? {
        guard !headingOffsetsCSS.isEmpty else { return nil }
        let metrics = webView.scrollMetrics
        let zoom = max(webView.pageZoom, 0.001)
        let topMargin: CGFloat = 12
        var activationLine = (metrics.position + topMargin + 8) / zoom

        if let firstOffset = headingOffsetsCSS.first,
           firstOffset <= Self.leadHeadingThreshold,
           activationLine < firstOffset + 1 {
            activationLine = firstOffset + 1
        }

        var active: Int?
        for (index, offset) in headingOffsetsCSS.enumerated() {
            if offset <= activationLine { active = index } else { break }
        }
        return active
    }
}

/// The light-mode page white. The preview web view is non-opaque and the
/// rendered page paints no background of its own, so the whole reading surface
/// composites onto whatever sits behind it — and that used to be the window,
/// whose `windowBackgroundColor` is grey on macOS 15 and white on 26, leaving
/// code blocks barely distinguishable from the page on the older systems
/// (#251). Painting it here covers the page and, in centered mode, the gutter
/// the web view's leading edge leaves beside the column.
///
/// Original dark mode leaves the native window background visible, including
/// the centered-layout margin. Custom themes explicitly paint both surfaces.
private final class DocumentBackgroundView: NSView {

    weak var scrollWheelTarget: NSView?
    var appearanceDidChange: (() -> Void)?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        appearanceDidChange?()
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    /// Layer-backed so the fill costs a compositor rect rather than a
    /// full-window CPU redraw on every resize frame. AppKit re-invokes
    /// `updateLayer` when the effective appearance changes.
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        // A user theme color wins over both stock fills; it covers the page
        // and the centered-mode gutters, so the whole content area follows.
        if let custom = ThemeColorsSetting.current.color(
            .windowBackground, isDark ? .dark : .light
        ) {
            layer?.backgroundColor = custom.cgColor
            return
        }
        layer?.backgroundColor = isDark ? nil : NSColor.white.cgColor
    }

    override func scrollWheel(with event: NSEvent) {
        guard let scrollWheelTarget else {
            super.scrollWheel(with: event)
            return
        }
        scrollWheelTarget.scrollWheel(with: event)
    }
}
