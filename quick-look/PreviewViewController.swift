//
//  PreviewViewController.swift
//  quick-look
//
//  Created by Fauzaan on 4/28/26.
//

import Cocoa
import Metal
import Quartz
import WebKit

private final class CursorRegionMessageProxy: NSObject, WKScriptMessageHandler {
    weak var owner: QuickLookWebView?

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.frameInfo.isMainFrame else { return }
        owner?.updateCursorRegions(from: message.body)
    }
}

/// Receives `copyCode` messages from the code-block Copy button. The Quick
/// Look page has no `mdPreviewHost` bridge (that would also enable task
/// checkbox and table editing), and `navigator.clipboard` is rejected inside
/// the extension sandbox, so the page posts here and the extension writes to
/// the pasteboard natively — the same path the floating Copy button uses.
private final class CopyCodeMessageProxy: NSObject, WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.frameInfo.isMainFrame,
              let text = message.body as? String else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

private final class QuickLookWebView: WKWebView {
    private struct CursorRegion {
        let rect: NSRect
        let cursor: NSCursor
    }

    private static let cursorRegionMessageName = "mdPreviewCursorRegions"
    static let copyCodeMessageName = "mdPreviewCopyCode"
    private static let maximumVisibleCursorRegions = 4_096
    private var cursorRegions: [CursorRegion] = []

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        let messageProxy = CursorRegionMessageProxy()
        configuration.userContentController.add(
            messageProxy,
            name: Self.cursorRegionMessageName
        )
        configuration.userContentController.add(
            CopyCodeMessageProxy(),
            name: Self.copyCodeMessageName
        )
        configuration.userContentController.addUserScript(WKUserScript(
            source: Self.cursorRegionReportingScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        super.init(frame: frame, configuration: configuration)
        messageProxy.owner = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // The Quick Look host has no Edit menu, so ⌘A/⌘C never arrive as menu
    // key equivalents — claim them here and hand them to WebKit's standard
    // responder actions, which act on the page's DOM selection. This only
    // runs once the preview has keyboard focus, i.e. after the user has
    // clicked into it; see QuickLookFirstResponderPolicy.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown,
           let command = QuickLookEditingCommands.command(
               forCharactersIgnoringModifiers: event.charactersIgnoringModifiers,
               modifierFlags: event.modifierFlags.rawValue
           ) {
            let action: Selector
            switch command {
            case .selectAll:
                action = #selector(NSResponder.selectAll(_:))
            case .copy:
                action = #selector(NSText.copy(_:))
            }
            if NSApp.sendAction(action, to: self, from: nil) {
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        for region in cursorRegions {
            let rect = region.rect.intersection(visibleRect)
            guard !rect.isNull, !rect.isEmpty else { continue }
            addCursorRect(rect, cursor: region.cursor)
        }
    }

    fileprivate func updateCursorRegions(from body: Any) {
        guard let rows = body as? [Any] else { return }

        cursorRegions = rows.prefix(Self.maximumVisibleCursorRegions).compactMap { row in
            guard let values = row as? [Any],
                  values.count == 5,
                  let kind = values[0] as? String,
                  let x = (values[1] as? NSNumber)?.doubleValue,
                  let y = (values[2] as? NSNumber)?.doubleValue,
                  let width = (values[3] as? NSNumber)?.doubleValue,
                  let height = (values[4] as? NSNumber)?.doubleValue,
                  [x, y, width, height].allSatisfy(\.isFinite),
                  width > 0,
                  height > 0 else { return nil }

            let localX = bounds.minX + x
            let localY = isFlipped ? bounds.minY + y : bounds.maxY - y - height
            let rect = NSRect(x: localX, y: localY, width: width, height: height)
                .intersection(bounds)
            guard !rect.isNull, !rect.isEmpty else { return nil }

            let cursor: NSCursor
            switch kind {
            case "text":
                cursor = .iBeam
            case "pointer":
                cursor = .pointingHand
            default:
                return nil
            }
            return CursorRegion(rect: rect, cursor: cursor)
        }

        window?.invalidateCursorRects(for: self)
    }

    fileprivate func clearCursorRegions() {
        cursorRegions = []
        window?.invalidateCursorRects(for: self)
    }

    // A Quick Look preview is hosted through ViewBridge. WebKit's direct
    // cursor update is not forwarded reliably across that remote-window
    // boundary, while AppKit cursor rects are. Cache DOM layout rectangles
    // when layout changes, then only project that cache while scrolling; no
    // mouse-move listener or per-hover DOM hit testing is involved.
    private static let cursorRegionReportingScript = """
    (() => {
        const handler = window.webkit?.messageHandlers?.mdPreviewCursorRegions;
        if (!handler) return;

        const pointerSelector = [
            'a[href]',
            'button:not([disabled])',
            'summary',
            '[role="button"]',
            'input[type="checkbox"]:not([disabled])',
            'input[type="radio"]:not([disabled])',
            '.md-code-copy'
        ].join(',');
        const textExclusionSelector = [
            'a', 'button', 'input', 'select', 'textarea', 'summary',
            '[role="button"]', '.md-code-copy', '.mermaid-stage'
        ].join(',');

        let cachedRegions = [];
        let layoutFrame = null;
        let viewportFrame = null;
        let resizeObserver = null;
        let observedArticle = null;
        const maximumVisibleRegions = 4096;

        const isRenderable = (element) => {
            const style = getComputedStyle(element);
            return style.display !== 'none'
                && style.visibility !== 'hidden'
                && style.pointerEvents !== 'none';
        };

        const documentRect = (rect, scrollX, scrollY) => [
            rect.left + scrollX,
            rect.top + scrollY,
            rect.width,
            rect.height
        ];

        const clipsOverflow = (value) => [
            'auto', 'scroll', 'hidden', 'clip', 'overlay'
        ].includes(value);

        const clipToAncestors = (rect, startElement, article) => {
            let left = rect.left;
            let top = rect.top;
            let right = rect.right;
            let bottom = rect.bottom;

            for (let element = startElement; element; element = element.parentElement) {
                const style = getComputedStyle(element);
                const clipsX = clipsOverflow(style.overflowX);
                const clipsY = clipsOverflow(style.overflowY);
                if (clipsX || clipsY) {
                    const bounds = element.getBoundingClientRect();
                    const clipLeft = bounds.left + element.clientLeft;
                    const clipTop = bounds.top + element.clientTop;
                    const clipRight = clipLeft + element.clientWidth;
                    const clipBottom = clipTop + element.clientHeight;
                    if (clipsX) {
                        left = Math.max(left, clipLeft);
                        right = Math.min(right, clipRight);
                    }
                    if (clipsY) {
                        top = Math.max(top, clipTop);
                        bottom = Math.min(bottom, clipBottom);
                    }
                    if (right <= left || bottom <= top) return null;
                }
                if (element === article) break;
            }

            return {
                left,
                top,
                right,
                bottom,
                width: right - left,
                height: bottom - top
            };
        };

        const subtractRect = (rect, cut) => {
            const rectRight = rect[0] + rect[2];
            const rectBottom = rect[1] + rect[3];
            const cutRight = cut[0] + cut[2];
            const cutBottom = cut[1] + cut[3];
            const overlapLeft = Math.max(rect[0], cut[0]);
            const overlapTop = Math.max(rect[1], cut[1]);
            const overlapRight = Math.min(rectRight, cutRight);
            const overlapBottom = Math.min(rectBottom, cutBottom);
            if (overlapRight <= overlapLeft || overlapBottom <= overlapTop) {
                return [rect];
            }

            const pieces = [];
            if (overlapTop > rect[1]) {
                pieces.push([rect[0], rect[1], rect[2], overlapTop - rect[1]]);
            }
            if (overlapBottom < rectBottom) {
                pieces.push([rect[0], overlapBottom, rect[2], rectBottom - overlapBottom]);
            }
            if (overlapLeft > rect[0]) {
                pieces.push([
                    rect[0], overlapTop,
                    overlapLeft - rect[0], overlapBottom - overlapTop
                ]);
            }
            if (overlapRight < rectRight) {
                pieces.push([
                    overlapRight, overlapTop,
                    rectRight - overlapRight, overlapBottom - overlapTop
                ]);
            }
            return pieces;
        };

        const subtractRects = (rect, cuts) => {
            let pieces = [rect];
            for (const cut of cuts) {
                pieces = pieces.flatMap((piece) => subtractRect(piece, cut));
                if (pieces.length === 0) break;
            }
            return pieces;
        };

        const postVisibleRegions = () => {
            viewportFrame = null;
            const scrollX = window.scrollX;
            const scrollY = window.scrollY;
            const viewportWidth = document.documentElement.clientWidth;
            const viewportHeight = document.documentElement.clientHeight;
            const visiblePointerRects = [];
            const visibleTextRects = [];

            for (const [kind, documentX, documentY, width, height] of cachedRegions) {
                const x = documentX - scrollX;
                const y = documentY - scrollY;
                if (x + width <= 0 || y + height <= 0
                    || x >= viewportWidth || y >= viewportHeight) continue;

                const rect = [x, y, width, height];
                if (kind === 'pointer') {
                    visiblePointerRects.push(...subtractRects(rect, visiblePointerRects));
                } else {
                    visibleTextRects.push(rect);
                }
            }

            const visible = visiblePointerRects
                .slice(0, maximumVisibleRegions)
                .map((rect) => ['pointer', ...rect]);
            textRegions: for (const rect of visibleTextRects) {
                for (const piece of subtractRects(rect, visiblePointerRects)) {
                    if (visible.length >= maximumVisibleRegions) break textRegions;
                    visible.push(['text', ...piece]);
                }
            }
            handler.postMessage(visible);
        };

        const scheduleViewportProjection = () => {
            if (viewportFrame !== null) return;
            viewportFrame = requestAnimationFrame(postVisibleRegions);
        };

        const rebuildLayoutCache = () => {
            layoutFrame = null;
            if (viewportFrame !== null) {
                cancelAnimationFrame(viewportFrame);
                viewportFrame = null;
            }
            const article = document.querySelector('article.markdown-body');
            cachedRegions = [];
            if (!article) {
                handler.postMessage([]);
                return;
            }

            if (observedArticle !== article && window.ResizeObserver) {
                resizeObserver?.disconnect();
                resizeObserver = new ResizeObserver(scheduleLayoutRebuild);
                resizeObserver.observe(article);
                observedArticle = article;
            }

            const scrollX = window.scrollX;
            const scrollY = window.scrollY;

            for (const element of article.querySelectorAll(pointerSelector)) {
                if (!isRenderable(element) || element.getAttribute('aria-disabled') === 'true') {
                    continue;
                }
                for (const rect of element.getClientRects()) {
                    const clipped = clipToAncestors(rect, element.parentElement, article);
                    if (!clipped) continue;
                    cachedRegions.push([
                        'pointer',
                        ...documentRect(clipped, scrollX, scrollY)
                    ]);
                }
            }

            const walker = document.createTreeWalker(article, NodeFilter.SHOW_TEXT);
            let node;
            while ((node = walker.nextNode())) {
                if (!node.nodeValue || !node.nodeValue.trim()) continue;
                const parent = node.parentElement;
                if (!parent || parent.closest(textExclusionSelector) || !isRenderable(parent)) {
                    continue;
                }

                const style = getComputedStyle(parent);
                if (style.userSelect === 'none' || style.webkitUserSelect === 'none') continue;

                const range = document.createRange();
                range.selectNodeContents(node);
                for (const rect of range.getClientRects()) {
                    const clipped = clipToAncestors(rect, parent, article);
                    if (!clipped) continue;
                    cachedRegions.push([
                        'text',
                        ...documentRect(clipped, scrollX, scrollY)
                    ]);
                }
            }

            postVisibleRegions();
        };

        function scheduleLayoutRebuild() {
            if (layoutFrame !== null) return;
            layoutFrame = requestAnimationFrame(rebuildLayoutCache);
        }

        const handleScroll = (event) => {
            const target = event.target;
            const rootScroll = target === window
                || target === document
                || target === document.scrollingElement
                || target === document.documentElement
                || target === document.body;
            if (rootScroll) {
                scheduleViewportProjection();
            } else {
                scheduleLayoutRebuild();
            }
        };

        addEventListener('scroll', handleScroll, true);
        addEventListener('resize', scheduleLayoutRebuild);
        document.addEventListener('DOMContentLoaded', scheduleLayoutRebuild, { once: true });
        document.addEventListener('load', scheduleLayoutRebuild, true);
        document.addEventListener('error', scheduleLayoutRebuild, true);
        document.addEventListener('toggle', scheduleLayoutRebuild, true);
        for (const eventName of [
            'md-preview-math-rendered',
            'md-preview-hljs-rendered',
            'md-preview-mermaid-rendered'
        ]) {
            addEventListener(eventName, scheduleLayoutRebuild);
        }
        document.fonts?.ready.then(scheduleLayoutRebuild);
        scheduleLayoutRebuild();
    })();
    """
}

final class PreviewViewController: NSViewController, QLPreviewingController, WKNavigationDelegate {
    /// Injectable dispatch keeps navigation tests from launching external apps.
    var openExternalLink: @MainActor (URL, NSWindow?) -> Void = ExternalLinkOpener.open

    private static let copyFeedbackDuration: TimeInterval = 1.0
    private static let floatingButtonMinimumWidth: CGFloat = 70
    private static let floatingButtonHeight: CGFloat = 26
    private static let floatingButtonTrailingInset: CGFloat = 12
    private static let floatingButtonBottomInset: CGFloat = 10
    // Reserve bottom space for the overlay without narrowing the whole page.
    private static let floatingButtonVerticalClearance: CGFloat = 44

    /// The web page, made for the first preview that it draws: a preview
    /// in the native page starts no WebKit process.
    private var webView: QuickLookWebView?
    // The test package compiles this file with no core (`MDCore`), so it
    // has the web page only.
    #if canImport(MDCore)
    /// The page of the native renderer, made for the first preview with
    /// the renderer setting of the app at native.
    private var nativeRenderer: NativeRendererView?
    #endif
    private var copyButton: NSButton!
    private var copyFeedbackWork: DispatchWorkItem?
    private var currentNavigation: WKNavigation?
    private var markdownSource: String?
    private var isPreviewReady = false
    private var isPreviewVisible = false

    override func loadView() {
        let rootView = NSView()

        copyButton = makeCopyButton()
        rootView.addSubview(copyButton)

        NSLayoutConstraint.activate([
            copyButton.trailingAnchor.constraint(
                equalTo: rootView.safeAreaLayoutGuide.trailingAnchor,
                constant: -Self.floatingButtonTrailingInset
            ),
            copyButton.bottomAnchor.constraint(
                equalTo: rootView.safeAreaLayoutGuide.bottomAnchor,
                constant: -Self.floatingButtonBottomInset
            ),
            copyButton.widthAnchor.constraint(
                greaterThanOrEqualToConstant: Self.floatingButtonMinimumWidth
            ),
            copyButton.heightAnchor.constraint(equalToConstant: Self.floatingButtonHeight)
        ])

        view = rootView
        preferredContentSize = NSSize(
            width: MarkdownHTML.preferredPageWidth,
            height: MarkdownHTML.preferredPageWidth
        )
    }

    private func installedWebView() -> QuickLookWebView {
        if let webView { return webView }
        let made = QuickLookWebView(
            frame: .zero,
            configuration: WKWebViewConfiguration()
        )
        made.translatesAutoresizingMaskIntoConstraints = false
        made.navigationDelegate = self
        view.addSubview(made, positioned: .below, relativeTo: copyButton)
        NSLayoutConstraint.activate([
            made.topAnchor.constraint(equalTo: view.topAnchor),
            made.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            made.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            made.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        webView = made
        return made
    }

    private func makeCopyButton() -> NSButton {
        let copyTitle = NSLocalizedString("Copy", comment: "Quick Look copy button")
        let button = NSButton(
            image: copyButtonImage(symbolName: "document.on.document", description: copyTitle),
            target: self,
            action: #selector(copyMarkdownSource(_:))
        )
        button.translatesAutoresizingMaskIntoConstraints = false
        button.identifier = NSUserInterfaceItemIdentifier("QuickLookCopyMarkdown")
        button.title = copyTitle
        button.imagePosition = .imageLeading
        button.imageHugsTitle = false
        button.imageScaling = .scaleProportionallyDown
        button.controlSize = .small
        button.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        button.showsBorderOnlyWhileMouseInside = false
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.bezelStyle = .accessoryBarAction
        // Xcode 16 CI compiles this controller through the test and benchmark
        // targets. Runtime availability alone cannot hide newer SDK symbols.
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            button.bezelStyle = .glass
            button.borderShape = .capsule
            button.tintProminence = .none
        }
        #endif
        button.isEnabled = false
        let copyMarkdownHelp = NSLocalizedString(
            "Copy Markdown source to clipboard",
            comment: "Quick Look copy-all accessibility help"
        )
        button.setAccessibilityLabel(copyTitle)
        button.setAccessibilityHelp(copyMarkdownHelp)

        return button
    }

    private func copyButtonImage(symbolName: String, description: String) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 10, weight: .regular)
        return NSImage(systemSymbolName: symbolName, accessibilityDescription: description)?
            .withSymbolConfiguration(configuration) ?? NSImage()
    }

    @objc private func copyMarkdownSource(_ _: NSButton) {
        guard isPreviewVisible, isPreviewReady, let markdownSource else {
            NSSound.beep()
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setString(markdownSource, forType: .string) else {
            NSSound.beep()
            return
        }
        flashCopyConfirmation()
    }

    private func flashCopyConfirmation() {
        copyFeedbackWork?.cancel()
        let copied = NSLocalizedString("Copied", comment: "Quick Look copy confirmation")
        copyButton.title = copied
        copyButton.displayIfNeeded()
        NSAccessibility.post(
            element: NSApplication.shared,
            notification: .announcementRequested,
            userInfo: [
                .announcement: copied,
                .priority: NSAccessibilityPriorityLevel.medium.rawValue
            ]
        )

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.resetCopyButton()
        }
        copyFeedbackWork = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + Self.copyFeedbackDuration,
            execute: work
        )
    }

    private func resetCopyButton() {
        copyFeedbackWork?.cancel()
        copyFeedbackWork = nil
        let copyTitle = NSLocalizedString("Copy", comment: "Quick Look copy button")
        copyButton.title = copyTitle
        copyButton.setAccessibilityLabel(copyTitle)
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        isPreviewVisible = true
        activatePreviewIfReady()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        isPreviewVisible = false
        copyButton.isEnabled = false
        resetCopyButton()
    }

    private func activatePreviewIfReady() {
        guard isPreviewVisible, isPreviewReady else { return }
        copyButton.isEnabled = true
        // Deliberately no `makeFirstResponder(webView)` here: the Quick Look
        // host owns keyboard navigation, and stealing focus on load breaks
        // arrow-key file navigation. See QuickLookFirstResponderPolicy.
        assert(QuickLookFirstResponderPolicy.claimsFirstResponderOnLoad == false)
    }

    private func addingCopyButtonClearance(to html: String) -> String {
        // Placement is subtle and load-bearing — see CopyButtonClearance.
        CopyButtonClearance.applying(
            to: html,
            vertical: Int(Self.floatingButtonVerticalClearance)
        )
    }

    func preparePreviewOfFile(at url: URL) async throws {
        let text = try String(contentsOf: url, encoding: .utf8)
        let appearanceMode = AppearanceMode.current
        // The renderer that the reader chose in the app draws the preview
        // too (Settings > Advanced). A Mac with no Metal device keeps the
        // web page.
        #if canImport(MDCore)
        if RendererSetting.current == .native, MTLCreateSystemDefaultDevice() != nil {
            showNativePreview(of: text, at: url, appearanceMode: appearanceMode)
            return
        }
        nativeRenderer?.isHidden = true
        #endif
        let colorScheme: MarkdownHTML.ColorScheme
        switch appearanceMode {
        case .automatic:
            let appearance = NSApplication.shared.effectiveAppearance
            let systemIsDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            colorScheme = appearanceMode.resolvedColorScheme(systemIsDark: systemIsDark)
        case .light:
            colorScheme = .light
        case .dark:
            colorScheme = .dark
        }

        let renderedHTML = addingCopyButtonClearance(to: MarkdownHTML.makeHTML(
            from: text,
            allowsScroll: true,
            colorScheme: colorScheme
        ))
        let baseDirectory = url.deletingLastPathComponent()
        let rewrite = InlineLocalAssets.rewriteRelativeImages(
            html: renderedHTML,
            baseDirectory: baseDirectory,
            reader: { try Data(contentsOf: $0) }
        )

        loadViewIfNeeded()
        let webView = installedWebView()
        webView.isHidden = false
        markdownSource = text
        isPreviewReady = false
        resetCopyButton()
        copyButton.isEnabled = false
        webView.clearCursorRegions()
        currentNavigation = webView.loadHTMLString(
            InlineLocalAssets.dataURLHTML(from: rewrite),
            // Admitted local images are already data URLs. A directory base
            // would let WebKit fetch rejected or over-budget relative images.
            baseURL: nil
        )
    }

    #if canImport(MDCore)
    /// Shows the document in the native page, in the place of the web
    /// page. The page only shows: no task is checked and no table or code
    /// block changes, as the web page of a preview has no edits.
    private func showNativePreview(of text: String, at url: URL, appearanceMode: AppearanceMode) {
        loadViewIfNeeded()
        let renderer = nativeRenderer ?? makeNativeRenderer()
        // The setting of the app; `nil` follows the system.
        switch appearanceMode {
        case .automatic: renderer.appearance = nil
        case .light: renderer.appearance = NSAppearance(named: .aqua)
        case .dark: renderer.appearance = NSAppearance(named: .darkAqua)
        }
        let folder = url.deletingLastPathComponent()
        renderer.assetBaseURL = folder
        renderer.documentURL = url
        renderer.linkActivated = { [weak self] href, _ in
            self?.activateNativeLink(href, assetBase: folder)
        }
        webView?.isHidden = true
        webView?.clearCursorRegions()
        currentNavigation = nil
        renderer.isHidden = false
        renderer.open(text, keepsScroll: false)
        markdownSource = text
        resetCopyButton()
        isPreviewReady = true
        activatePreviewIfReady()
    }

    private func makeNativeRenderer() -> NativeRendererView {
        let renderer = NativeRendererView(frame: view.bounds)
        renderer.changesDocument = false
        renderer.windowIsInAnotherProcess = true
        renderer.bottomInset = Self.floatingButtonVerticalClearance
        renderer.expandsTables = false
        renderer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(renderer, positioned: .below, relativeTo: copyButton)
        NSLayoutConstraint.activate([
            renderer.topAnchor.constraint(equalTo: view.topAnchor),
            renderer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            renderer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            renderer.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        nativeRenderer = renderer
        return renderer
    }

    /// A click on a link of the native page: a place of the page scrolls
    /// to it, and each other address opens as from the web page.
    private func activateNativeLink(_ href: String, assetBase: URL) {
        guard let renderer = nativeRenderer,
              let url = MarkdownLinkTarget.url(forHref: href, assetBase: assetBase),
              let target = MarkdownLinkTarget.resolve(url, assetBase: assetBase) else { return }
        switch target {
        case .fragment(let fragment):
            let titles = renderer.outlineHeadings().map(\.title)
            if let heading = MarkdownLinkTarget.headingIndex(forFragment: fragment, titles: titles) {
                _ = renderer.scroll(toHeading: heading)
            } else if fragment.isEmpty || MarkdownLinkTarget.isTopFragment(fragment) {
                renderer.scrollToTop()
            }
        case .markdownFile(let file), .file(let file): openExternalLink(file, view.window)
        case .external(let address): openExternalLink(address, view.window)
        }
    }
    #endif

    // Quick Look opens with keyboard focus in the host (Finder), and it
    // stays there: the host handles arrows (file navigation) and space
    // (close panel), and the preview only becomes first responder once the
    // user clicks into it — matching Apple's text and PDF previews, and
    // keeping arrow-key file navigation working (pluk-inc/markdown-preview#292).
    //
    // The cost is that ⌘A/⌘C need that click first. Key events reach this
    // extension only while its view holds focus in the host, so until the
    // user clicks, those chords never reach the preview and copy nothing
    // from it. Apple's text and PDF previews behave the same way.
    // Claiming focus on load (#288) is what made them work immediately, and
    // it is also what took the arrow keys away. The Copy button still copies
    // the Markdown source without any click into the page.
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let navigation, navigation === currentNavigation else { return }
        currentNavigation = nil
        isPreviewReady = true
        activatePreviewIfReady()
    }

    /// The page is `about:blank`, so `#x` links resolve to `about:blank#x`.
    /// WebKit can hand that over with the `#` percent-encoded
    /// (`about:blank%23x`), which leaves `URL.fragment` nil. Returns an
    /// empty string for a bare `#` link.
    nonisolated static func pageFragment(of url: URL) -> String? {
        let string = url.absoluteString
        guard let prefix = ["about:blank#", "about:blank%23"].first(where: string.hasPrefix) else { return nil }
        let fragment = String(string.dropFirst(prefix.count))
        return fragment.removingPercentEncoding ?? fragment
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        guard navigationAction.navigationType == .linkActivated else {
            decisionHandler(.allow)
            return
        }
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }

        if let fragment = Self.pageFragment(of: url) {
            // Headings have no slug ids, so a plain fragment navigation finds
            // nothing. Resolve the target the way the app does instead.
            decisionHandler(.cancel)
            webView.evaluateJavaScript("""
            (() => {
                const el = \(MarkdownHTML.fragmentTargetScript(id: fragment));
                if (el) el.scrollIntoView({ block: 'start' });
            })();
            """)
            return
        }

        decisionHandler(.cancel)
        openExternalLink(url, webView.window)
    }
}
